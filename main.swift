import AppKit
import CoreLocation
import SwiftUI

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

    init?(_ text: String) {
        guard let session = text.firstMatch(of: #/Current session: ([\d.]+%)/#),
              let week = text.firstMatch(of: #/Current week \(all models\): ([\d.]+%)/#) else { return nil }
        self.session = String(session.1)
        self.week = String(week.1)
    }
}

/// Abo-Limits über die Claude-CLI: kostet keine Tokens, und die App braucht keinen Zugriff auf die Anmeldedaten.
// shortcut: nur der Standardpfad des Installers, bei Homebrew- oder npm-Installation anpassen
func claudeLimits() -> Limits? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/claude")
    process.arguments = ["-p", "/usage", "--safe-mode", "--no-session-persistence"]
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if process.isRunning { process.terminate() } }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return Limits(String(decoding: output, as: UTF8.self))
}

/// Echte Zeit seit dem Start; ProcessInfo.systemUptime lässt den Ruhezustand aus.
func bootDate() -> Date {
    var time = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else {
        return Date(timeIntervalSinceNow: -ProcessInfo.processInfo.systemUptime)
    }
    return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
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

/// Auf 0,1 Grad (rund 10 km) gerundet, damit der genaue Standort den Mac nicht verlässt.
func areaURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = String(format: "%.1f/%.1f", here.latitude, here.longitude)
    return URL(string: "https://api.adsb.lol/v2/point/\(point)/50")!
}

func fetch(_ url: URL) async throws -> Data {
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.setValue("nearest-flight-widget", forHTTPHeaderField: "User-Agent")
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
    let airline: Airline?
    let origin: Airport
    let destination: Airport
}

/// Strecke zur Flugnummer; nil, wenn sie unbekannt ist (häufig bei Privat- und Militärflügen).
func flightRoute(_ callsign: String) async -> Route? {
    struct Reply: Decodable {
        struct Response: Decodable { let flightroute: Route }
        let response: Response
    }
    guard callsign.wholeMatch(of: #/[A-Z0-9]+/#) != nil,
          let data = try? await fetch(URL(string: "https://api.adsbdb.com/v0/callsign/\(callsign)")!) else { return nil }
    return try? JSONDecoder().decode(Reply.self, from: data).response.flightroute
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

@MainActor final class FlightFinder: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published var text = "–"
    @Published var kilometers: Int?
    @Published var details = ""
    private var manager: CLLocationManager?
    private var lastRequest = Date.distantPast

    /// Höchstens eine Abfrage pro Minute, auch wenn AUTO die Seite öfter zeigt.
    func refresh() {
        if manager == nil {
            // Erst hier, damit macOS nur beim Öffnen der Flugseite nach dem Standort fragt.
            manager = CLLocationManager()
            manager?.desiredAccuracy = kCLLocationAccuracyKilometer
            manager?.delegate = self
        }
        guard let manager else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            show("Standort erlauben?")
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            show("Standort nicht erlaubt")
        default:
            guard lastRequest.timeIntervalSinceNow < -55 else { return }
            lastRequest = .now
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined { refresh() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let here = locations.last else { return }
        Task { await load(here) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        show("Standort nicht verfügbar")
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
            show(cities ?? aircraft.name, kilometers: Int((meters / 1000).rounded()), details: details)
        } catch {
            show("Flugdaten nicht erreichbar")
        }
    }

    private func show(_ text: String, kilometers: Int? = nil, details: String = "") {
        self.details = details
        self.text = text
        self.kilometers = kilometers
    }
}

/// Von Hand, weil Apples deutsches Format ("4 Tg., 14 Std. und 30 Min.") zu lang für die Zeile ist.
func uptimeText(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds) / 60
    let days = minutes / 1440
    let time = "\(minutes / 60 % 24) Std \(minutes % 60) Min"
    return days == 0 ? time : "\(days) \(days == 1 ? "Tag" : "Tage") \(time)"
}

// MARK: - Ansicht

enum Page: String, CaseIterable {
    case clock = "Uhrzeit"
    case uptime = "Laufzeit"
    case limits = "Claude-Limit verbraucht"
    case tokens = "Claude-Tokens heute"
    case flight = "Nächster Flug"

    var icon: String {
        switch self {
        case .clock: "clock"
        case .uptime: "power"
        case .limits: "gauge.medium"
        case .tokens: "sparkles"
        case .flight: "airplane"
        }
    }
}

// Kein @State: das ist im aktuellen SDK ein Makro, dessen Plugin nur mit Xcode kommt.
@MainActor final class Usage: ObservableObject {
    @Published var tokens: Tokens?
    @Published var limits: Limits?
    @Published var page = Page.clock
    @Published var auto = false

    func nextPage() {
        let pages = Page.allCases
        page = pages[(pages.firstIndex(of: page)! + 1) % pages.count]
    }
}

struct OverlayView: View {
    @ObservedObject var usage: Usage
    @ObservedObject var flights: FlightFinder

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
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
            TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
                Text(value(now: context.date)).font(.title3.weight(.medium)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            if usage.page == .flight, !flights.details.isEmpty {
                Text(flights.details).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .frame(width: 296, alignment: .leading)
        .frame(minHeight: 60)
        .background(.black.opacity(0.85), in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .contextMenu { Button("Beenden") { NSApp.terminate(nil) } }
        // Das Fenster hat immer Platz für drei Zeilen; der freie Rest ist unsichtbar und lässt Klicks durch.
        .frame(height: 80, alignment: .top)
        .task(id: usage.page == .flight) {
            while usage.page == .flight, !Task.isCancelled {
                flights.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task(id: usage.auto) {
            while usage.auto {
                // Bricht ab, sobald auto umgeschaltet wird.
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                usage.nextPage()
            }
        }
        .task {
            while !Task.isCancelled {
                usage.tokens = await Task.detached(priority: .utility) { claudeTokensToday() }.value
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task {
            while !Task.isCancelled {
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
                .opacity(usage.page == page ? 1 : 0.5)
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(page.rawValue)
        .accessibilityLabel(page.rawValue)
        .accessibilityAddTraits(usage.page == page ? .isSelected : [])
    }

    private var title: String {
        guard usage.page == .flight, let kilometers = flights.kilometers else { return usage.page.rawValue }
        return "\(usage.page.rawValue) · \(kilometers) km"
    }

    private func value(now: Date) -> String {
        switch usage.page {
        case .clock: now.formatted(date: .omitted, time: .standard)
        case .uptime: uptimeText(now.timeIntervalSince(bootDate()))
        case .limits: usage.limits.map { "Jetzt \($0.session) · Woche \($0.week)" } ?? "–"
        case .tokens: usage.tokens.map { "↑ \(short($0.input))  ↓ \(short($0.output))" } ?? "–"
        case .flight: flights.text
        }
    }

    private func short(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US")))
    }
}

// MARK: - Fenster

/// Der erste Klick soll sofort wirken, obwohl das Overlay nie das aktive Fenster ist.
final class ClickThroughHostingView: NSHostingView<OverlayView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.contentView = ClickThroughHostingView(rootView: OverlayView(usage: Usage(), flights: FlightFinder()))
        moveToCorner()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(moveToCorner),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func moveToCorner() {
        guard let area = NSScreen.screens.first?.visibleFrame, let size = panel.contentView?.fittingSize else { return }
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
    precondition(uptimeText(59 * 60) == "0 Std 59 Min")
    precondition(uptimeText(86400) == "1 Tag 0 Std 0 Min")
    precondition(uptimeText(4 * 86400 + 14 * 3600 + 30 * 60) == "4 Tage 14 Std 30 Min")
    let limits = Limits("Current session: 2% used · 8m of 5h\nCurrent week (all models): 100% used · day 4 of 7")
    precondition(limits?.session == "2%" && limits?.week == "100%")
    precondition(Limits("Not logged in") == nil)
    let here = CLLocation(latitude: 50.0333, longitude: 8.5706)
    precondition(areaURL(here.coordinate).path == "/v2/point/50.0/8.6/50")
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
    print("ok, Limits:", claudeLimits() as Any, "heute:", claudeTokensToday() as Any, "Start:", bootDate())
}

if CommandLine.arguments.contains("--check") {
    selfCheck()
} else {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.run()
}
