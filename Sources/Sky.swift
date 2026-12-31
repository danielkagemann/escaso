// Mond und ISS. Der Mond wird ganz auf dem Mac berechnet, die Überflüge der ISS kommen von g7vrd.co.uk.

import CoreLocation
import simd

// MARK: Sonne und Mond am Himmel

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
    return ("\(name) · \(Int(((1 - cos(phase * .pi / 180)) * 50).rounded())) %", phase)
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

// MARK: ISS

/// Der Dienst rechnet höchstens 72 Stunden voraus.
func issURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://api.g7vrd.co.uk/v1/satellite-passes/25544/\(point.lat)/\(point.lon).json?minelevation=10&hours=72")!
}

/// Sichtbarer Teil eines Überflugs; Winkel in Grad.
struct Sighting {
    let start: Date
    let end: Date
    let from: Double
    let to: Double
    let elevation: Double
}

/// Ein Überflug von Horizont zu Horizont. aos ist die Richtung beim Auftauchen, los beim Verschwinden, in Grad.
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
        // Erdradius und Bahn der ISS in Kilometern.
        let earth = 6371.0, orbit = earth + 420
        // Die drei Richtungen am Standort: nach oben, Osten und Norden.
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

        // Den Weg von Horizont zu Horizont als Großkreis in Schritten von 10 Sekunden ablaufen
        // und die Punkte sammeln, an denen die ISS zu sehen ist.
        var seen: [(date: Date, azimuth: Double, elevation: Double)] = []
        for date in stride(from: start, through: end, by: 10) {
            let part = date.timeIntervalSince(start) / end.timeIntervalSince(start)
            let iss = (first * sin((1 - part) * arc) + last * sin(part * arc)) / sin(arc)
            let sun = sunVector(date)
            let view = normalize(iss * orbit - up * earth)
            let elevation = asin(dot(view, up)) / rad
            // ISS in der Sonne, hier dunkel (Sonne mindestens 6 Grad unter dem Horizont), hoch genug über Häusern und Bäumen.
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

/// Himmelsrichtung als Kürzel, 0 Grad ist Norden.
func compass(_ azimuth: Double) -> String {
    ["N", "NO", "O", "SO", "S", "SW", "W", "NW"][(Int((azimuth / 45).rounded()) % 8 + 8) % 8]
}
