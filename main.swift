import AppKit
import CoreLocation
import SwiftUI
import simd

// MARK: - Daten

struct Tokens: Equatable {
    var input = 0
    var output = 0
}

struct LogLine: Decodable {
    struct Message: Decodable {
        let id: String
        let usage: Usage
    }
    struct Usage: Decodable {
        let input_tokens: Int
        let output_tokens: Int
        let cache_creation_input_tokens: Int?
    }
    let timestamp: String
    let message: Message
}

/// Claude Code schreibt dieselbe Antwort mehrfach ins Log, daher zählt pro Message-ID nur der letzte Eintrag.
func collect(_ data: Data, since: String, into seen: inout [String: Tokens]) {
    let marker = Data("\"usage\"".utf8)
    let decoder = JSONDecoder()
    for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
        // ISO-Zeitstempel in UTC lassen sich als Text vergleichen.
        guard let entry = try? decoder.decode(LogLine.self, from: line), entry.timestamp >= since else { continue }
        let usage = entry.message.usage
        seen[entry.message.id] = Tokens(
            input: usage.input_tokens + (usage.cache_creation_input_tokens ?? 0),
            output: usage.output_tokens)
    }
}

/// Tokens seit Mitternacht (Ortszeit), nil wenn es keine Claude-Code-Logs gibt.
// shortcut: liest die heute geänderten Logs jedes Mal ganz, bei sehr großen Logs ab Datei-Offset weiterlesen
func claudeTokensToday() -> Tokens? {
    let root = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects")
    guard FileManager.default.fileExists(atPath: root.path),
          let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return nil }

    let midnight = Calendar.current.startOfDay(for: .now)
    let since = midnight.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    var seen: [String: Tokens] = [:]
    for case let file as URL in files where file.pathExtension == "jsonl" {
        guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              modified >= midnight else { continue }
        autoreleasepool {
            if let data = try? Data(contentsOf: file) { collect(data, since: since, into: &seen) }
        }
    }
    return seen.values.reduce(into: Tokens()) { $0.input += $1.input; $0.output += $1.output }
}

struct Limits: Equatable {
    let session: String
    let week: String
    /// Zeitpunkte der Zurücksetzung; leer, wenn die CLI keine nennt.
    let resets: String

    /// Anteil von 0 bis 1.
    static func fraction(_ percent: String) -> Double {
        min(1, (Double(percent.dropLast()) ?? 0) / 100)
    }

    /// Orange ab 80 %, rot ab 95 %.
    static func warning(_ percent: String) -> Color? {
        let fraction = fraction(percent)
        return fraction >= 0.95 ? .red : fraction >= 0.8 ? .orange : nil
    }

    /// Für das Symbol zählt der höhere der beiden Werte.
    var warning: Color? {
        Self.warning(Self.fraction(session) > Self.fraction(week) ? session : week)
    }

    init?(_ text: String) {
        guard let session = text.firstMatch(of: #/Current session: ([\d.]+%)/#),
              let week = text.firstMatch(of: #/Current week \(all models\): ([\d.]+%)/#) else { return nil }
        self.session = String(session.1)
        self.week = String(week.1)
        resets = [("Neu um", Self.reset(in: text, after: "Current session")),
                  ("Woche ab", Self.reset(in: text, after: "Current week (all models)"))]
            .compactMap { label, time in time.map { "\(label) \($0)" } }.joined(separator: " · ")
    }

    /// Macht aus "resets Jan 1, 2027 at 1am" ein "1.1., 1:00"; beim 5-Stunden-Fenster reicht die Uhrzeit.
    private static func reset(in text: String, after label: String) -> String? {
        guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix(label) }),
              let match = line.firstMatch(of: #/resets (?:([A-Z][a-z]{2}) (\d+)(?:, \d+)? at )?(\d+)(?::(\d+))?([ap])m/#),
              let hour = Int(match.3) else { return nil }
        let time = "\(hour % 12 + (match.5 == "p" ? 12 : 0)):\(match.4 ?? "00")"
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard label != "Current session", let name = match.1, let day = match.2,
              let month = months.firstIndex(of: String(name)) else { return time }
        return "\(day).\(month + 1)., \(time)"
    }
}

/// Abo-Limits über die Claude-CLI: kostet keine Tokens, und die App braucht keinen Zugriff auf die Anmeldedaten.
// shortcut: nur der Standardpfad des Installers, bei Homebrew- oder npm-Installation anpassen
func claudeLimits() -> Limits? {
    run(FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/claude"),
        ["-p", "/usage", "--safe-mode", "--no-session-persistence"]).flatMap { Limits($0) }
}

/// Ausgabe eines Programms; nil, wenn es fehlt, scheitert oder länger als 30 Sekunden braucht.
func run(_ program: URL, _ arguments: [String]) -> String? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = program
    process.arguments = arguments
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if process.isRunning { process.terminate() } }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(decoding: output, as: UTF8.self) : nil
}

struct Aircraft: Decodable {
    /// Höhe ist eine Zahl oder am Boden der Text "ground".
    struct Altitude: Decodable {
        let feet: Double?
        init(from decoder: Decoder) throws {
            feet = try? decoder.singleValueContainer().decode(Double.self)
        }
    }
    let hex: String
    let flight: String?
    let r: String?
    let t: String?
    let lat: Double?
    let lon: Double?
    let alt_baro: Altitude?

    /// Flugnummer, sonst Kennzeichen, sonst Transponder-Code.
    var name: String {
        [flight, r].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? hex
    }
}

/// Nächstes Flugzeug in der Luft mit Entfernung in Metern.
func nearestAircraft(_ data: Data, to here: CLLocation) throws -> (aircraft: Aircraft, position: CLLocation, meters: Double)? {
    struct Reply: Decodable { let ac: [Aircraft] }
    return try JSONDecoder().decode(Reply.self, from: data).ac.compactMap { plane in
        guard let lat = plane.lat, let lon = plane.lon, plane.alt_baro?.feet != nil else { return nil }
        let position = CLLocation(latitude: lat, longitude: lon)
        return (plane, position, position.distance(from: here))
    }.min { $0.meters < $1.meters }
}

/// Auf 0,1 Grad (rund 10 km) gerundet, damit der genaue Standort den Mac nicht verlässt. Jede Abfrage muss hier durch.
func rounded(_ here: CLLocationCoordinate2D) -> (lat: String, lon: String) {
    (String(format: "%.1f", here.latitude), String(format: "%.1f", here.longitude))
}

func areaURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://api.adsb.lol/v2/point/\(point.lat)/\(point.lon)/50")!
}

func weatherURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(point.lat)&longitude=\(point.lon)&current=temperature_2m,weather_code,is_day"
        + "&hourly=precipitation,snowfall&forecast_hours=13&daily=sunrise,sunset,temperature_2m_min,temperature_2m_max&forecast_days=2&timeformat=unixtime&timezone=auto")!
}

func clockText(_ date: Date) -> String {
    date.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).hour().minute())
}

func weekdayText(_ date: Date) -> String {
    date.formatted(Date.FormatStyle(locale: Locale(identifier: "de_DE")).weekday(.wide))
}

func dayText(_ date: Date, now: Date) -> String {
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
    return "\(days == 0 ? "heute" : days == 1 ? "morgen" : weekdayText(date)), \(clockText(date))"
}

struct Weather: Decodable {
    struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
    struct Hourly: Decodable { let time: [TimeInterval]; let precipitation: [Double?]; let snowfall: [Double?] }
    struct Daily: Decodable {
        let sunrise: [TimeInterval]
        let sunset: [TimeInterval]
        let temperature_2m_min: [Double]
        let temperature_2m_max: [Double]
    }
    let current: Current
    let hourly: Hourly
    let daily: Daily

    var range: String? {
        guard let low = daily.temperature_2m_min.first, let high = daily.temperature_2m_max.first else { return nil }
        return "Heute \(Int(low.rounded()))° bis \(Int(high.rounded()))°"
    }

    /// Symbol zum WMO-Wettercode.
    static func symbol(code: Int, day: Bool) -> String {
        switch code {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: "cloud.heavyrain.fill"
        case 95...: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    func summary(now: Date) -> String {
        let temperature = "\(Int(current.temperature_2m.rounded()))°"
        // Der aktuelle Wettercode kennt auch leichten Regen, der in den Stundenwerten als 0 erscheint.
        if current.weather_code >= 51 {
            return "\(temperature) · \([71, 73, 75, 77, 85, 86].contains(current.weather_code) ? "Schnee" : "Regen")"
        }
        // Jeder Stundenwert ist die Summe der Stunde davor.
        guard let hour = hourly.time.indices.first(where: {
            hourly.time[$0] > now.timeIntervalSince1970 && (hourly.precipitation[$0] ?? 0) >= 0.1
        }) else { return "\(temperature) · 12 Std trocken" }
        let kind = (hourly.snowfall[hour] ?? 0) > 0 ? "Schnee" : "Regen"
        let start = Date(timeIntervalSince1970: hourly.time[hour] - 3600)
        return start <= now ? "\(temperature) · \(kind)" : "\(temperature) · \(kind) ab \(clockText(start))"
    }

    // shortcut: in Polarnacht und Mitternachtssonne liefert Open-Meteo 0 Uhr als Platzhalter, bei Nutzung dort abfangen
    func nextSunEvent(now: Date) -> (name: String, date: Date)? {
        let events = daily.sunrise.map { (name: "Sonnenaufgang", date: Date(timeIntervalSince1970: $0)) }
            + daily.sunset.map { (name: "Sonnenuntergang", date: Date(timeIntervalSince1970: $0)) }
        return events.filter { $0.date > now }.min { $0.date < $1.date }
    }
}

func fetch(_ url: URL) async throws -> Data {
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.setValue("desktop-widget", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return data
}

/// Die Streckendaten sind teils veraltet: Liegt das Flugzeug weit abseits der Strecke, stimmt sie nicht.
// shortcut: grobe Umweg-Schwelle, erkennt falsche Strecken mit ähnlichem Verlauf nicht
func isPlausible(from: CLLocation, to: CLLocation, plane: CLLocation) -> Bool {
    from.distance(from: plane) + plane.distance(from: to) < from.distance(from: to) * 1.3 + 200_000
}

struct Route: Decodable {
    struct Airline: Decodable { let name: String }
    struct Airport: Decodable {
        let municipality: String
        let latitude: Double
        let longitude: Double
        var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
    }
    let callsign_iata: String?
    let airline: Airline?
    let origin: Airport
    let destination: Airport
}

struct RouteReply: Decodable {
    struct Response: Decodable { let flightroute: Route }
    let response: Response
}

/// Strecke zur Flugnummer; nil, wenn sie unbekannt ist (häufig bei Privat- und Militärflügen).
func flightRoute(_ callsign: String) async -> Route? {
    guard callsign.wholeMatch(of: #/[A-Z0-9]+/#) != nil,
          let data = try? await fetch(URL(string: "https://api.adsbdb.com/v0/callsign/\(callsign)")!) else { return nil }
    return try? JSONDecoder().decode(RouteReply.self, from: data).response.flightroute
}

/// Himmelsrichtung vom Standort zum Flugzeug als Pfeil, Norden ist oben.
func arrow(from here: CLLocation, to plane: CLLocation) -> String {
    let (lat1, lat2) = (here.coordinate.latitude * .pi / 180, plane.coordinate.latitude * .pi / 180)
    let dLon = (plane.coordinate.longitude - here.coordinate.longitude) * .pi / 180
    let bearing = atan2(sin(dLon) * cos(lat2), cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon))
    return ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"][(Int((bearing / (.pi / 4)).rounded()) + 8) % 8]
}

/// Auf 100 m gerundet, denn die Druckhöhe weicht ohnehin wetterabhängig ab.
func metersText(feet: Double) -> String {
    let meters = Int((feet * 0.3048 / 100).rounded()) * 100
    return meters.formatted(.number.locale(Locale(identifier: "de_DE"))) + " m"
}

// MARK: ISS

/// Der Dienst rechnet höchstens 72 Stunden voraus.
func issURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://api.g7vrd.co.uk/v1/satellite-passes/25544/\(point.lat)/\(point.lon).json?minelevation=10&hours=72")!
}

/// Einheitsvektor vom Erdmittelpunkt zu einem Ort, Winkel im Bogenmaß.
func unitVector(lat: Double, lon: Double) -> SIMD3<Double> {
    [cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat)]
}

/// Tage seit dem 1.1.2000, 12 Uhr UTC.
func daysSince2000(_ date: Date) -> Double {
    date.timeIntervalSince1970 / 86400 - 10957.5
}

/// Ekliptikale Länge der Sonne in Grad (Näherung aus dem Astronomical Almanac, auf rund 0,01 Grad genau).
func sunLongitude(_ date: Date) -> Double {
    let days = daysSince2000(date)
    let anomaly = (357.528 + 0.9856003 * days) * .pi / 180
    return 280.46 + 0.9856474 * days + 1.915 * sin(anomaly) + 0.02 * sin(2 * anomaly)
}

/// Ekliptikale Länge und Breite des Mondes in Grad (gleiche Quelle, auf rund 0,3 Grad genau).
func moonPosition(_ date: Date) -> (longitude: Double, latitude: Double) {
    let centuries = daysSince2000(date) / 36525
    func term(_ size: Double, _ start: Double, _ rate: Double) -> Double {
        size * sin((start + rate * centuries) * .pi / 180)
    }
    let longitude = 218.32 + 481267.881 * centuries
        + term(6.29, 135.0, 477198.87) - term(1.27, 259.3, -413335.36) + term(0.66, 235.7, 890534.22)
        + term(0.21, 269.9, 954397.74) - term(0.19, 357.5, 35999.05) - term(0.11, 186.5, 966404.03)
    let latitude = term(5.13, 93.3, 483202.02) + term(0.28, 228.2, 960400.89)
        - term(0.28, 318.3, 6003.15) - term(0.17, 217.6, -407332.21)
    return (longitude, latitude)
}

/// Rechnet eine ekliptikale Richtung in das erdfeste System um.
func earthFixed(longitude: Double, latitude: Double = 0, at date: Date) -> SIMD3<Double> {
    let rad = Double.pi / 180
    let sky = unitVector(lat: latitude * rad, lon: longitude * rad)
    let tilt = 23.439 * rad
    let y = cos(tilt) * sky.y - sin(tilt) * sky.z
    let z = sin(tilt) * sky.y + cos(tilt) * sky.z
    let siderealTime = (280.46062 + 360.98564737 * daysSince2000(date)) * rad
    return unitVector(lat: asin(z), lon: atan2(y, sky.x) - siderealTime)
}

func sunVector(_ date: Date) -> SIMD3<Double> {
    earthFixed(longitude: sunLongitude(date), at: date)
}

/// Mondphase als Name mit beleuchtetem Anteil und als Winkel: 0 Grad ist Neumond, 180 Grad Vollmond.
func moonPhase(_ date: Date) -> (text: String, angle: Double) {
    let angle = (moonPosition(date).longitude - sunLongitude(date)).truncatingRemainder(dividingBy: 360)
    let phase = angle < 0 ? angle + 360 : angle
    // Die vier Hauptphasen gelten einen halben Tag vor und nach dem genauen Zeitpunkt, der Mond schafft 6 Grad in dieser Zeit.
    let name = switch phase {
    case ..<6, 354...: "Neumond"
    case 84..<96: "Zunehmender Halbmond"
    case 174..<186: "Vollmond"
    case 264..<276: "Abnehmender Halbmond"
    case ..<90: "Zunehmende Sichel"
    case ..<180: "Zunehmender Mond"
    case ..<270: "Abnehmender Mond"
    default: "Abnehmende Sichel"
    }
    return ("\(name) · \(Int(((1 - cos(phase * .pi / 180)) * 50).rounded()))%", phase)
}

/// Nächster Mondaufgang, auf wenige Minuten genau. Nil, wenn der Mond in den nächsten 26 Stunden nicht aufgeht.
func nextMoonrise(after date: Date, at here: CLLocationCoordinate2D) -> Date? {
    let up = unitVector(lat: here.latitude * .pi / 180, lon: here.longitude * .pi / 180)
    // Parallaxe und Lichtbrechung zusammen: Der Mond geht auf, wenn sein Mittelpunkt rechnerisch 0,125 Grad hoch steht.
    func height(_ date: Date) -> Double {
        let moon = moonPosition(date)
        return dot(up, earthFixed(longitude: moon.longitude, latitude: moon.latitude, at: date)) - sin(0.125 * .pi / 180)
    }
    var before = height(date)
    for time in stride(from: date + 300, through: date + 26 * 3600, by: 300) {
        let after = height(time)
        if before < 0, after >= 0 { return time - 300 * after / (after - before) }
        before = after
    }
    return nil
}

// MARK: Luft

func airURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(point.lat)&longitude=\(point.lon)"
        + "&current=european_aqi,alder_pollen,birch_pollen,grass_pollen,mugwort_pollen,ragweed_pollen")!
}

struct Air: Decodable {
    struct Current: Decodable {
        var european_aqi: Double?
        var alder_pollen: Double?
        var birch_pollen: Double?
        var grass_pollen: Double?
        var mugwort_pollen: Double?
        var ragweed_pollen: Double?
    }
    let current: Current

    /// Stufen des europäischen Luftqualitätsindex.
    var quality: String {
        guard let index = current.european_aqi else { return "–" }
        let level = switch index {
        case ..<20: "gut"
        case ..<40: "ordentlich"
        case ..<60: "mäßig"
        case ..<80: "schlecht"
        case ..<100: "sehr schlecht"
        default: "extrem schlecht"
        }
        return "Luft \(level) · \(Int(index.rounded()))"
    }

    var color: Color {
        switch current.european_aqi ?? 0 {
        case ..<40: .green
        case ..<60: .yellow
        case ..<80: .orange
        default: .red
        }
    }

    /// Die zwei stärksten Pollenarten; außerhalb der Saison und Europas liefert der Dienst keine Werte.
    var pollen: String {
        let all = [("Erle", current.alder_pollen), ("Birke", current.birch_pollen), ("Gräser", current.grass_pollen),
                   ("Beifuß", current.mugwort_pollen), ("Ambrosia", current.ragweed_pollen)]
        if all.allSatisfy({ $0.1 == nil }) { return "Keine Pollendaten" }
        let top = all.map { (name: $0.0, count: Int(($0.1 ?? 0).rounded())) }.filter { $0.count > 0 }
            .sorted { $0.count > $1.count }.prefix(2)
        return top.isEmpty ? "Keine Pollen" : top.map { "\($0.name) \($0.count)" }.joined(separator: ", ") + " pro m³"
    }
}

// MARK: ISS-Sichtbarkeit

/// Sichtbarer Teil eines Überflugs; Winkel in Grad.
struct Sighting {
    let start: Date
    let end: Date
    let from: Double
    let to: Double
    let elevation: Double
}

struct ISSPass: Decodable {
    let start: String
    let end: String
    let aos_azimuth: Double
    let los_azimuth: Double

    /// Die ISS ist nur zu sehen, wenn sie selbst in der Sonne ist, es hier aber dunkel ist. Der Dienst prüft das nicht.
    func sighting(from here: CLLocationCoordinate2D) -> Sighting? {
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        guard let start = try? style.parse(start), let end = try? style.parse(end) else { return nil }
        let rad = Double.pi / 180
        let earth = 6371.0, orbit = earth + 420
        let up = unitVector(lat: here.latitude * rad, lon: here.longitude * rad)
        let east = SIMD3(-sin(here.longitude * rad), cos(here.longitude * rad), 0)
        let north = cross(up, east)
        // Am Horizont liegt die ISS genau diesen Winkel entfernt, und so weit reicht für sie auch die Sonne.
        let horizon = acos(earth / orbit)
        func position(_ azimuth: Double) -> SIMD3<Double> {
            up * cos(horizon) + (north * cos(azimuth * rad) + east * sin(azimuth * rad)) * sin(horizon)
        }
        let first = position(aos_azimuth), last = position(los_azimuth)
        let arc = acos(min(1, max(-1, dot(first, last))))
        guard arc > 0 else { return nil }

        var seen: [(date: Date, azimuth: Double, elevation: Double)] = []
        for date in stride(from: start, through: end, by: 10) {
            let part = date.timeIntervalSince(start) / end.timeIntervalSince(start)
            let iss = (first * sin((1 - part) * arc) + last * sin(part * arc)) / sin(arc)
            let sun = sunVector(date)
            let view = normalize(iss * orbit - up * earth)
            let elevation = asin(dot(view, up)) / rad
            guard asin(dot(iss, sun)) > -horizon, asin(dot(up, sun)) < -6 * rad, elevation >= 10 else { continue }
            seen.append((date, atan2(dot(view, east), dot(view, north)) / rad, elevation))
        }
        // Unter einer Minute lohnt das Rausgehen nicht.
        guard let begin = seen.first, let finish = seen.last, finish.date.timeIntervalSince(begin.date) >= 60 else { return nil }
        return Sighting(start: begin.date, end: finish.date, from: begin.azimuth, to: finish.azimuth,
                        elevation: seen.map(\.elevation).max()!)
    }
}

struct ISSReply: Decodable { let passes: [ISSPass] }

func compass(_ azimuth: Double) -> String {
    ["N", "NO", "O", "SO", "S", "SW", "W", "NW"][(Int((azimuth / 45).rounded()) % 8 + 8) % 8]
}

@MainActor final class LocationInfo: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    /// Gesetzt, solange der Standort fehlt; Seiten zeigen es nur, wenn sie keine aktuellen Daten haben.
    @Published var problem: String?
    @Published var text = "–"
    @Published var kilometers: Int?
    @Published var flightNumber: String?
    @Published var details = ""
    @Published var weather: Weather?
    @Published var air: Air?
    /// Nur für den Mondaufgang, der ohne Internet auf dem Mac berechnet wird.
    @Published var here: CLLocationCoordinate2D?
    @Published var sightings: [Sighting]?
    private var manager: CLLocationManager?
    private var requested: [Page: Date] = [:]
    private var waiting: Set<Page> = []
    @Published private var failed: Set<Page> = []

    /// Text für Seiten ohne Daten.
    func missing(_ page: Page) -> String {
        problem ?? (failed.contains(page) ? "Daten nicht erreichbar" : "–")
    }

    /// Verwirft, was zu alt ist, um noch als aktuell zu gelten, etwa nach langer Pause oder ohne Standort.
    private func dropOutdated() {
        func age(_ page: Page) -> TimeInterval { -(requested[page] ?? .distantPast).timeIntervalSinceNow }
        if age(.weather) > 3600 { weather = nil }
        if age(.air) > 3600 { air = nil }
        if age(.iss) > 86400 { sightings = nil }
        if age(.flight) > 150 { show("–") }
    }

    /// Fragt höchstens minütlich (Flug), viertelstündlich (Wetter, Luft, Sonne, Mond) oder alle drei Stunden (ISS) ab, auch wenn AUTO die Seiten öfter zeigt.
    func refresh(_ page: Page) {
        // Wetter und Sonne kommen aus derselben Abfrage.
        waiting.insert(page == .sun ? .weather : page)
        dropOutdated()
        if manager == nil {
            // Erst hier, damit macOS nur beim Öffnen einer solchen Seite nach dem Standort fragt.
            manager = CLLocationManager()
            manager?.desiredAccuracy = kCLLocationAccuracyKilometer
            manager?.delegate = self
        }
        requestIfDue()
    }

    private func requestIfDue() {
        guard let manager else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            problem = "Standort erlauben?"
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            problem = "Standort nicht erlaubt"
        default:
            let intervals: [Page: TimeInterval] = [.flight: 55, .weather: 895, .air: 895, .moon: 895, .iss: 10800]
            waiting = waiting.filter { -(requested[$0] ?? .distantPast).timeIntervalSinceNow > intervals[$0]! }
            if !waiting.isEmpty { manager.requestLocation() }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined { requestIfDue() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let here = locations.last else { return }
        problem = nil
        self.here = here.coordinate
        for source in waiting {
            requested[source] = .now
            Task {
                switch source {
                case .flight: await load(here)
                case .iss: await loadISS(here)
                case .air: await loadAir(here)
                case .weather: await loadWeather(here)
                default: break
                }
            }
        }
        waiting = []
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        problem = "Standort nicht verfügbar"
        show("–")
    }

    func loadISS(_ here: CLLocation) async {
        do {
            sightings = try JSONDecoder().decode(ISSReply.self, from: await fetch(issURL(here.coordinate)))
                .passes.compactMap { $0.sighting(from: here.coordinate) }
            failed.remove(.iss)
        } catch {
            sightings = nil
            fail(.iss)
        }
    }

    func loadAir(_ here: CLLocation) async {
        do {
            air = try JSONDecoder().decode(Air.self, from: await fetch(airURL(here.coordinate)))
            failed.remove(.air)
        } catch {
            air = nil
            fail(.air)
        }
    }

    func loadWeather(_ here: CLLocation) async {
        do {
            weather = try JSONDecoder().decode(Weather.self, from: await fetch(weatherURL(here.coordinate)))
            failed.remove(.weather)
        } catch {
            weather = nil
            fail(.weather)
        }
    }

    /// Ohne Zeitpunkt der letzten Abfrage versucht es der nächste Durchlauf gleich wieder.
    private func fail(_ page: Page) {
        failed.insert(page)
        requested[page] = nil
    }

    func load(_ here: CLLocation) async {
        do {
            guard let (aircraft, position, meters) = try nearestAircraft(await fetch(areaURL(here.coordinate)), to: here) else {
                return show("Keiner in der Nähe")
            }
            let route = await flightRoute(aircraft.name)
            let cities = route.flatMap {
                isPlausible(from: $0.origin.location, to: $0.destination.location, plane: position)
                    ? "\($0.origin.municipality) → \($0.destination.municipality)" : nil
            }
            // Die Airline steht hinten, weil nur sie so lang ist, dass sie abgeschnitten werden kann.
            let details = [arrow(from: here, to: position) + " " + metersText(feet: aircraft.alt_baro?.feet ?? 0),
                           aircraft.t, route?.airline?.name].compactMap { $0 }.joined(separator: " · ")
            show(cities ?? aircraft.name, kilometers: Int((meters / 1000).rounded()), details: details,
                 flightNumber: cities == nil ? nil : route?.callsign_iata ?? aircraft.name)
        } catch {
            show("Flugdaten nicht erreichbar")
        }
    }

    private func show(_ text: String, kilometers: Int? = nil, details: String = "", flightNumber: String? = nil) {
        self.flightNumber = flightNumber
        self.details = details
        self.text = text
        self.kilometers = kilometers
    }
}

func durationText(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds) / 60
    return "\(minutes / 60) Std \(minutes % 60) Min"
}

// MARK: - Ansicht

enum Page: String, CaseIterable {
    case clock = "Uhrzeit"
    case limits = "Claude-Limit verbraucht"
    case tokens = "Claude-Tokens heute"
    case flight = "Nächster Flug"
    case weather = "Wetter"
    case air = "Luft und Pollen"
    case sun = "Sonne"
    case moon = "Mond"
    case iss = "ISS sichtbar"

    var needsLocation: Bool { [.flight, .weather, .air, .sun, .moon, .iss].contains(self) }

    var icon: String {
        switch self {
        case .clock: "clock"
        case .limits: "gauge.medium"
        case .tokens: "sparkles"
        case .flight: "airplane"
        case .weather: "cloud.sun"
        case .air: "leaf"
        case .sun: "sunset"
        case .moon: "moon"
        case .iss: "binoculars"
        }
    }
}

// Kein @State: das ist im aktuellen SDK ein Makro, dessen Plugin nur mit Xcode kommt.
@MainActor final class Usage: ObservableObject {
    @Published var tokens: Tokens?
    @Published var limits: Limits?
    // Beide Einstellungen überdauern den Neustart.
    @Published var page = Page(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .clock {
        didSet { UserDefaults.standard.set(page.rawValue, forKey: "page") }
    }
    @Published var auto = UserDefaults.standard.bool(forKey: "auto") {
        didSet { UserDefaults.standard.set(auto, forKey: "auto") }
    }

    /// Falsch, solange das Overlay nicht zu sehen ist, etwa bei ausgeschaltetem Bildschirm. Dann ruhen alle Abfragen.
    @Published var visible = true

    func nextPage() {
        let pages = Page.allCases
        page = pages[(pages.firstIndex(of: page)! + 1) % pages.count]
    }
}

/// Uhrzeit wie auf einer Leuchtanzeige: Ziffern aus 5 x 7 Punkten, auch die dunklen Punkte sind schwach zu sehen.
struct MatrixClock: View {
    let text: String

    /// Eine Zahl je Zeile, jedes Bit ist ein Punkt.
    static let digits: [[Int]] = [
        [14, 17, 17, 17, 17, 17, 14], [4, 12, 4, 4, 4, 4, 14], [14, 17, 1, 2, 4, 8, 31], [31, 2, 4, 2, 1, 17, 14],
        [2, 6, 10, 18, 31, 2, 2], [31, 16, 30, 1, 1, 17, 14], [6, 8, 16, 30, 17, 17, 14], [31, 1, 2, 4, 8, 8, 8],
        [14, 17, 17, 14, 17, 17, 14], [14, 17, 17, 15, 1, 2, 12],
    ]

    var body: some View {
        Canvas { context, size in
            // HH:MM:SS sind sechs Ziffern zu 5, zwei Doppelpunkte zu 1 und sieben Lücken zu 1 Spalte.
            let pitch = size.width / 39
            var column = 0
            for character in text {
                let digit = character.wholeNumberValue
                let rows = digit.map { Self.digits[$0] } ?? [0, 0, 1, 0, 1, 0, 0]
                let width = digit == nil ? 1 : 5
                for (row, bits) in rows.enumerated() {
                    for x in 0..<width {
                        let lit = bits >> (width - 1 - x) & 1 == 1
                        guard lit || digit != nil else { continue }
                        let dot = CGRect(x: Double(column + x) * pitch, y: Double(row) * pitch, width: pitch, height: pitch)
                            .insetBy(dx: pitch * 0.1, dy: pitch * 0.1)
                        context.fill(Path(ellipseIn: dot), with: .color(lit ? .mint : .white.opacity(0.08)))
                    }
                }
                column += width + 1
            }
        }
        .aspectRatio(39 / 7, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// Der Mond mit genau dem beleuchteten Anteil. Die Systemsymbole zeigen die helle Seite auf dunklem Grund verkehrt herum.
// shortcut: Ansicht der Nordhalbkugel, auf der Südhalbkugel wäre sie gespiegelt
struct MoonSymbol: View {
    let angle: Double

    var body: some View {
        Canvas { context, size in
            let radius = size.width / 2
            // Zunehmend ist die rechte Seite hell, abnehmend die linke.
            let side = angle < 180 ? 1.0 : -1.0
            let edge = cos(angle * .pi / 180)
            func point(_ height: Double, _ width: Double) -> CGPoint {
                CGPoint(x: radius + side * width * radius * sqrt(1 - height * height), y: radius + height * radius)
            }
            let heights = stride(from: -1.0, through: 1.0, by: 0.05).map { min($0, 1) }
            var lit = Path()
            lit.addLines(heights.map { point($0, 1) } + heights.reversed().map { point($0, edge) })
            context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.15)))
            context.fill(lit, with: .color(Color(red: 1, green: 0.93, blue: 0.7)))
        }
        .frame(width: 30, height: 30)
    }
}

/// Schwebender Astronaut mit Sicherungsleine als weiße Silhouette, gezeichnet auf einem Feld von 44 x 38 Punkten.
struct AstronautSymbol: View {
    var body: some View {
        Canvas { context, _ in
            func limb(_ points: [CGPoint], _ width: Double) {
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double) {
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius), with: .color(.white))
            }
            var line = Path()
            line.move(to: CGPoint(x: 24, y: 23))
            line.addCurve(to: CGPoint(x: 43, y: 27), control1: CGPoint(x: 33, y: 40), control2: CGPoint(x: 36, y: 16))
            context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

            box(9.5, 13, 5, 11, 1.5)
            box(13, 13.5, 11.5, 12.5, 4)
            limb([CGPoint(x: 22, y: 17), CGPoint(x: 29, y: 18), CGPoint(x: 32.5, y: 11.5)], 4)
            limb([CGPoint(x: 15, y: 18), CGPoint(x: 8, y: 25), CGPoint(x: 3.5, y: 22)], 4)
            limb([CGPoint(x: 16, y: 24), CGPoint(x: 13.5, y: 30.5), CGPoint(x: 7, y: 33.5)], 4.6)
            limb([CGPoint(x: 21.5, y: 24), CGPoint(x: 24, y: 30), CGPoint(x: 21.5, y: 35)], 4.6)
            context.fill(Path(ellipseIn: CGRect(x: 12.5, y: 1, width: 13, height: 13)), with: .color(.white))
            // Das Visier ist ausgestanzt.
            context.blendMode = .destinationOut
            context.fill(Path(roundedRect: CGRect(x: 16.5, y: 4.2, width: 8, height: 6.2), cornerRadius: 3), with: .color(.black))
        }
        .frame(width: 44, height: 38)
    }
}

struct OverlayView: View {
    @ObservedObject var usage: Usage
    @ObservedObject var location: LocationInfo
    var onResize: (CGSize) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            navigation.padding(.horizontal, 8).padding(.vertical, 3)
            Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
            content.padding(.horizontal, 14).padding(.vertical, 8)
        }
        .frame(width: 280)
        .foregroundStyle(.white)
        .background(.black.opacity(0.85), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25)))
        .contentShape(.rect)
        .contextMenu { Button("Beenden") { NSApp.terminate(nil) } }
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
        // Jede Aufgabe startet neu, wenn das Overlay wieder zu sehen ist, und aktualisiert dann sofort.
        .task(id: "\(usage.page) \(usage.visible)") {
            while usage.visible, usage.page.needsLocation, !Task.isCancelled {
                location.refresh(usage.page)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task(id: "\(usage.auto) \(usage.visible)") {
            while usage.auto, usage.visible {
                // Bricht ab, sobald sich auto oder die Sichtbarkeit ändert.
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                usage.nextPage()
            }
        }
        .task(id: usage.visible) {
            while usage.visible, !Task.isCancelled {
                usage.tokens = await Task.detached(priority: .utility) { claudeTokensToday() }.value
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task(id: usage.visible) {
            while usage.visible, !Task.isCancelled {
                usage.limits = await Task.detached(priority: .utility) { claudeLimits() }.value
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    private func tab(_ page: Page) -> some View {
        Button {
            usage.auto = false
            usage.page = page
        } label: {
            Image(systemName: page.icon).font(.system(size: 11))
                .foregroundStyle(warning(for: page) ?? .white)
                .opacity(usage.page == page || warning(for: page) != nil ? 1 : 0.5)
                .frame(maxWidth: .infinity, minHeight: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(page.rawValue)
        .accessibilityLabel(page.rawValue)
        .accessibilityAddTraits(usage.page == page ? .isSelected : [])
    }

    /// Auch das Symbol färbt sich, damit die Warnung auf jeder Seite auffällt.
    private func warning(for page: Page) -> Color? {
        page == .limits ? usage.limits?.warning : nil
    }

    private var navigation: some View {
        HStack(spacing: 0) {
            Button { usage.auto = true } label: {
                Text("AUTO").font(.system(size: 9, weight: .bold))
                    .opacity(usage.auto ? 1 : 0.5)
                    .frame(width: 34, height: 22)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Automatisch wechseln")
            .accessibilityLabel("Automatisch wechseln")
            .accessibilityAddTraits(usage.auto ? .isSelected : [])
            ForEach(Page.allCases, id: \.self, content: tab)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            if usage.page == .clock {
                TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
                    VStack(alignment: .leading, spacing: 6) {
                        caption(context.date.formatted(german.weekday(.wide).day().month(.wide)))
                        MatrixClock(text: value(now: context.date))
                    }
                }
            } else if usage.page == .limits, let limits = usage.limits {
                caption(title)
                bar("Jetzt", limits.session)
                bar("Woche", limits.week)
            } else {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        caption(title)
                        TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
                            Text(value(now: context.date)).font(.title3.weight(.medium)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    Spacer(minLength: 0)
                    // Die Flugseite braucht die ganze Breite für lange Städtenamen.
                    if usage.page != .flight {
                        symbol.font(.system(size: 28)).frame(minWidth: 40).accessibilityHidden(true)
                    }
                }
            }
            Group {
                if usage.page == .limits, let resets = usage.limits?.resets, !resets.isEmpty {
                    Text(resets)
                } else if usage.page == .flight, !location.details.isEmpty {
                    Text(location.details)
                } else if usage.page == .iss, let next = nextSighting(now: .now) {
                    Text("\(compass(next.from)) → \(compass(next.to)) · bis \(Int(next.elevation.rounded()))° hoch")
                } else if usage.page == .moon {
                    Text(location.here.map { here in
                        nextMoonrise(after: .now, at: here).map { "Aufgang \(dayText($0, now: .now))" } ?? "Heute kein Aufgang"
                    } ?? location.missing(.moon))
                } else if let source = openMeteoText {
                    // Den Link verlangt die Lizenz von Open-Meteo überall, wo ihre Daten erscheinen.
                    Link("\(source)Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                }
            }
            .font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var german: Date.FormatStyle { Date.FormatStyle(locale: Locale(identifier: "de_DE")) }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
    }

    // Eigener Balken, weil macOS den ProgressView in nie aktiven Fenstern grau zeichnet.
    private func bar(_ name: String, _ percent: String) -> some View {
        let color = Limits.warning(percent) ?? .mint
        return HStack(spacing: 8) {
            Text(name).frame(width: 44, alignment: .leading)
            Capsule().fill(.white.opacity(0.15)).frame(height: 7).overlay(alignment: .leading) {
                GeometryReader { area in
                    Capsule().fill(color.gradient).frame(width: max(7, area.size.width * Limits.fraction(percent)))
                }
            }
            Text(percent).monospacedDigit().foregroundStyle(Limits.warning(percent) ?? .white)
                .frame(width: 38, alignment: .trailing)
        }
        .font(.callout.weight(.medium))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var symbol: some View {
        switch usage.page {
        case .clock, .limits, .flight: EmptyView()
        case .tokens: Image(systemName: "sparkles").foregroundStyle(.orange.gradient)
        case .weather:
            if let now = location.weather?.current {
                Image(systemName: Weather.symbol(code: now.weather_code, day: now.is_day == 1)).symbolRenderingMode(.multicolor)
            }
        case .air: Image(systemName: "leaf.fill").foregroundStyle((location.air?.color ?? .gray).gradient)
        case .sun:
            if let next = location.weather?.nextSunEvent(now: .now) {
                Image(systemName: next.name == "Sonnenaufgang" ? "sunrise.fill" : "sunset.fill").symbolRenderingMode(.multicolor)
            }
        case .moon: MoonSymbol(angle: moonPhase(.now).angle)
        case .iss: AstronautSymbol()
        }
    }

    private var title: String {
        switch usage.page {
        case .flight: location.kilometers.map {
            "\(location.flightNumber.map { "Flug \($0)" } ?? usage.page.rawValue) · \($0) km"
        } ?? usage.page.rawValue
        case .sun: location.weather?.nextSunEvent(now: .now)?.name ?? usage.page.rawValue
        default: usage.page.rawValue
        }
    }

    private func value(now: Date) -> String {
        switch usage.page {
        case .clock: now.formatted(german.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        case .limits: "–" // Mit Daten zeigt die Seite Balken.
        case .tokens: usage.tokens.map { "↑ \(short($0.input))  ↓ \(short($0.output))" } ?? "–"
        case .flight: location.text == "–" ? location.missing(.flight) : location.text
        case .weather: location.weather?.summary(now: now) ?? location.missing(.weather)
        case .sun: location.weather?.nextSunEvent(now: now).map {
            "\(clockText($0.date)) · in \(durationText($0.date.timeIntervalSince(now)))"
        } ?? location.missing(.weather)
        case .air: location.air?.quality ?? location.missing(.air)
        case .moon: moonPhase(now).text
        case .iss: issText(now: now)
        }
    }

    /// Text vor dem Quellenlink; nil auf Seiten ohne Daten von Open-Meteo.
    private var openMeteoText: String? {
        switch usage.page {
        case .weather: location.weather.map { $0.range.map { "\($0) · " } ?? "Daten: " }
        case .air: location.air.map { "\($0.pollen) · " }
        case .sun: location.weather.map { _ in "Daten: " }
        default: nil
        }
    }

    private func nextSighting(now: Date) -> Sighting? {
        location.sightings?.first { $0.end > now }
    }

    private func issText(now: Date) -> String {
        guard location.sightings != nil else { return location.missing(.iss) }
        guard let next = nextSighting(now: now) else { return "3 Tage nicht sichtbar" }
        if next.start <= now { return "Jetzt!" }
        if Calendar.current.isDate(next.start, inSameDayAs: now) {
            return "\(clockText(next.start)) · in \(durationText(next.start.timeIntervalSince(now)))"
        }
        return "\(weekdayText(next.start)), \(clockText(next.start))"
    }

    private func short(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US")))
    }
}

// MARK: - Fenster

/// Der erste Klick soll sofort wirken, obwohl das Overlay nie das aktive Fenster ist.
final class OverlayHostingView: NSHostingView<OverlayView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var size = NSSize(width: 280, height: 80)

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let view = OverlayHostingView(rootView: OverlayView(
            usage: Usage(), location: LocationInfo(),
            onResize: { [weak self] in self?.size = $0; self?.moveToCorner() }))
        view.sizingOptions = []
        panel.contentView = view
        moveToCorner()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(moveToCorner),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: panel)
    }

    @objc private func visibilityChanged() {
        (panel.contentView as? OverlayHostingView)?.rootView.usage.visible = panel.occlusionState.contains(.visible)
    }

    @objc private func moveToCorner() {
        guard let area = NSScreen.screens.first?.visibleFrame else { return }
        panel.setFrame(NSRect(x: area.maxX - size.width - 10, y: area.maxY - size.height - 10,
                              width: size.width, height: size.height), display: true)
    }
}

// MARK: - Start

func selfCheck() {
    func line(_ id: String, _ time: String, _ output: Int) -> String {
        #"{"timestamp":"\#(time)","message":{"id":"\#(id)","usage":{"input_tokens":2,"cache_creation_input_tokens":10,"cache_read_input_tokens":999,"output_tokens":\#(output)}}}"#
    }
    let log = [line("alt", "2026-01-01T23:59:59.999Z", 100),
               line("a", "2026-01-02T00:00:00.000Z", 1),
               line("a", "2026-01-02T00:00:01.000Z", 5),
               line("b", "2026-01-02T10:00:00.000Z", 7),
               #"{"usage" abgeschnitten"#].joined(separator: "\n")
    var seen: [String: Tokens] = [:]
    collect(Data(log.utf8), since: "2026-01-02T00:00:00.000Z", into: &seen)
    precondition(seen == ["a": Tokens(input: 12, output: 5), "b": Tokens(input: 12, output: 7)])
    precondition(durationText(59 * 60) == "0 Std 59 Min")
    precondition(durationText(14 * 3600 + 30 * 60) == "14 Std 30 Min")
    let limits = Limits("Current session: 2% used · 8m of 5h\nCurrent week (all models): 100% used · day 4 of 7")
    precondition(limits?.session == "2%" && limits?.week == "100%")
    precondition(limits?.resets == "")
    precondition(Limits("Not logged in") == nil)
    func warning(_ session: String, _ week: String) -> Color? {
        Limits("Current session: \(session)% used\nCurrent week (all models): \(week)% used")?.warning
    }
    precondition(warning("79", "10") == nil && warning("80", "10") == .orange && warning("5", "95") == .red)
    let resets = Limits("Current session: 5% used · 51m of 5h · resets Dec 29 at 2:20am (Europe/Berlin)\nCurrent week (all models): 9% used · day 4 of 7 · resets Jan 1, 2027 at 12pm (Europe/Berlin)")?.resets
    precondition(resets == "Neu um 2:20 · Woche ab 1.1., 12:00")
    func weather(_ rain: [Double], snow: Double = 0, code: Int = 3) -> Weather {
        Weather(current: .init(temperature_2m: 3.6, weather_code: code, is_day: 1),
                hourly: .init(time: [0, 3600, 7200], precipitation: rain, snowfall: [snow, snow, snow]),
                daily: .init(sunrise: [500, 90000], sunset: [50000, 140000], temperature_2m_min: [-2.6, 0], temperature_2m_max: [4.4, 0]))
    }
    let now = Date(timeIntervalSince1970: 1000)
    precondition(weather([5, 0, 0]).summary(now: now) == "4° · 12 Std trocken")
    precondition(weather([0, 1, 0]).summary(now: now) == "4° · Regen")
    precondition(weather([0, 0, 1], snow: 1).summary(now: now) == "4° · Schnee ab \(clockText(Date(timeIntervalSince1970: 3600)))")
    precondition(weather([0, 0, 0]).nextSunEvent(now: now)?.name == "Sonnenuntergang")
    precondition(weather([0, 0, 0]).nextSunEvent(now: Date(timeIntervalSince1970: 60000))?.date.timeIntervalSince1970 == 90000)
    let here = CLLocation(latitude: 50.0333, longitude: 8.5706)
    precondition(areaURL(here.coordinate).path == "/v2/point/50.0/8.6/50")
    for url in [areaURL, weatherURL, airURL, issURL].map({ $0(here.coordinate).absoluteString }) {
        precondition(url.contains("50.0") && url.contains("8.6") && !url.contains("50.03") && !url.contains("8.57"), "Ungerundet: \(url)")
    }
    let planes = #"""
        {"ac":[{"hex":"a","flight":"BODEN1","lat":50.0333,"lon":8.5706,"alt_baro":"ground"},
               {"hex":"b","flight":"FERN1","lat":51,"lon":9,"alt_baro":30000},
               {"hex":"c","flight":"NAH1    ","lat":50.1,"lon":8.6,"alt_baro":2000},
               {"hex":"d","flight":"OHNEPOS","alt_baro":2000}]}
        """#
    precondition((try? nearestAircraft(Data(planes.utf8), to: here))?.aircraft.name == "NAH1")
    let jfk = CLLocation(latitude: 40.64, longitude: -73.78)
    let teheran = CLLocation(latitude: 35.42, longitude: 51.15), istanbul = CLLocation(latitude: 41.26, longitude: 28.74)
    precondition(isPlausible(from: here, to: jfk, plane: here))
    precondition(!isPlausible(from: teheran, to: istanbul, plane: here))
    let north = CLLocation(latitude: 51, longitude: 8.5706), northWest = CLLocation(latitude: 50.5, longitude: 7.84)
    precondition(arrow(from: here, to: north) == "↑" && arrow(from: north, to: here) == "↓")
    precondition(arrow(from: here, to: northWest) == "↖" && arrow(from: here, to: istanbul) == "↘")
    precondition(metersText(feet: 10500) == "3.200 m")
    precondition(weather([0, 0, 0], code: 61).summary(now: now) == "4° · Regen")
    precondition(weather([0, 0, 0], code: 73).summary(now: now) == "4° · Schnee")
    let symbols = (0...99).flatMap { [Weather.symbol(code: $0, day: true), Weather.symbol(code: $0, day: false)] }
        + ["sunrise.fill", "sunset.fill", "leaf.fill"]
        + Page.allCases.map(\.icon)
    for name in Set(symbols) {
        precondition(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "Symbol fehlt: \(name)")
    }
    precondition(weather([0, 0, 0]).range == "Heute -3° bis 4°")
    precondition(Air(current: .init(european_aqi: 34, alder_pollen: 0, birch_pollen: 3, grass_pollen: 42.4, mugwort_pollen: 1)).pollen
        == "Gräser 42, Birke 3 pro m³")
    precondition(Air(current: .init(european_aqi: 34, grass_pollen: 0)).pollen == "Keine Pollen")
    precondition(Air(current: .init(european_aqi: 34)).pollen == "Keine Pollendaten")
    precondition(Air(current: .init(european_aqi: 34)).quality == "Luft ordentlich · 34")
    // Sonnenaufgang laut Open-Meteo: Die Sonne steht dann 0,83 Grad unter dem Horizont.
    let place = CLLocationCoordinate2D(latitude: 50, longitude: 8.6)
    let sunrise = Date(timeIntervalSince1970: 1798529039)
    let sunHeight = asin(dot(unitVector(lat: 50 * .pi / 180, lon: 8.6 * .pi / 180), sunVector(sunrise))) * 180 / .pi
    precondition(abs(sunHeight + 0.83) < 0.2)
    // Aufgänge und Phasen laut US Naval Observatory für 50,0 / 8,6, Zeiten in UTC.
    let utc = Date.ISO8601FormatStyle()
    for (day, rise, phase) in [("2026-12-29", "22:50", "Abnehmender Mond"), ("2027-01-07", "07:33", "Neumond"),
                               ("2027-01-15", "09:56", "Zunehmender Halbmond"), ("2027-01-22", "16:03", "Vollmond"),
                               ("2027-06-10", "10:04", "Zunehmende Sichel")] {
        let expected = try! utc.parse("\(day)T\(rise):00Z")
        let found = nextMoonrise(after: expected - 6 * 3600, at: place)!
        precondition(abs(found.timeIntervalSince(expected)) < 240, "Mondaufgang \(day): \(found)")
        precondition(moonPhase(try! utc.parse("\(day)T17:00:00Z")).text.hasPrefix(phase), "Mondphase \(day)")
    }
    // Gegen eine unabhängige Bahnrechnung geprüft: morgens am Ende sichtbar, nachts im Erdschatten.
    let morning = ISSPass(start: "2026-12-29T04:48:31.677Z", end: "2026-12-29T04:59:16.677Z", aos_azimuth: 287, los_azimuth: 128)
    let night = ISSPass(start: "2026-12-29T01:34:51.677Z", end: "2026-12-29T01:45:46.677Z", aos_azimuth: 259, los_azimuth: 77)
    precondition(morning.sighting(from: place) != nil && night.sighting(from: place) == nil)
    precondition(compass(-90) == "W" && compass(359) == "N" && compass(128) == "SO")
    let evening = Calendar.current.date(from: DateComponents(year: 2027, month: 12, day: 18, hour: 23))!
    precondition(dayText(evening + 1800, now: evening).hasPrefix("heute") && dayText(evening + 7200, now: evening).hasPrefix("morgen"))
    precondition(dayText(evening + 90000, now: evening).hasPrefix("Montag"))
    // Gekürzte echte Antworten: Ein falsch geschriebenes Feld fällt hier auf statt erst auf dem Bildschirm.
    func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T { try! JSONDecoder().decode(type, from: Data(json.utf8)) }
    let forecast = decode(Weather.self, #"""
        {"current":{"time":1798491600,"interval":900,"temperature_2m":7.5,"weather_code":3,"is_day":0},
         "hourly":{"time":[1798491600,1798495200],"precipitation":[0.00,0.40],"snowfall":[0.00,null]},
         "daily":{"time":[1798412400],"sunrise":[1798442632],"sunset":[1798471825],"temperature_2m_max":[11.0],"temperature_2m_min":[4.7]}}
        """#)
    precondition(forecast.summary(now: Date(timeIntervalSince1970: 1798492000)) == "8° · Regen" && forecast.range == "Heute 5° bis 11°")
    let air = decode(Air.self, #"""
        {"current":{"time":"2026-12-28T22:00","interval":3600,"european_aqi":34,"alder_pollen":1.0,"birch_pollen":2.0,
         "grass_pollen":3.0,"mugwort_pollen":4.0,"ragweed_pollen":5.0}}
        """#).current
    precondition([air.european_aqi, air.alder_pollen, air.birch_pollen, air.grass_pollen, air.mugwort_pollen, air.ragweed_pollen]
        == [34, 1, 2, 3, 4, 5])
    let route = decode(RouteReply.self, #"""
        {"response":{"flightroute":{"callsign":"DLH400","callsign_iata":"LH400","airline":{"name":"Lufthansa","icao":"DLH"},
         "origin":{"iata_code":"FRA","latitude":50.03333,"longitude":8.57056,"municipality":"Frankfurt am Main"},
         "destination":{"iata_code":"JFK","latitude":40.6398,"longitude":-73.7789,"municipality":"New York"}}}}
        """#).response.flightroute
    precondition(route.callsign_iata == "LH400" && route.airline?.name == "Lufthansa" && route.destination.municipality == "New York")
    let passes = decode(ISSReply.self, #"""
        {"norad_id":25544,"passes":[{"start":"2026-12-29T04:48:31.677Z","tca":"2026-12-29T04:54:01.677Z",
         "end":"2026-12-29T04:59:16.677Z","aos_azimuth":287,"los_azimuth":128,"max_elevation":45.0}]}
        """#).passes
    precondition(passes.first?.sighting(from: place) != nil)
    print("ok, Limits:", claudeLimits() as Any, "heute:", claudeTokensToday() as Any)
}

if CommandLine.arguments.contains("--check") {
    selfCheck()
} else {
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }
}
