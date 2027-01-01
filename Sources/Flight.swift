// Nächster Flug: Position von adsb.lol, Strecke und Airline von adsbdb.

import CoreLocation

/// Die drei Textzeilen der Flugseite und die Position für das Radar.
struct Flight {
    var title = Page.flight.rawValue
    /// Richtung vom Standort aus und Entfernung in Kilometern; nil, wenn kein Flugzeug in der Nähe ist.
    var position: (bearing: Double, kilometers: Double)?
    let text: String
    static let nobody = "Keiner in der Nähe"
    var details = ""
    /// Das Flugzeug auf der Karte von adsb.lol.
    var url: URL?
}

func nearestFlight(to here: CLLocation) async throws -> Flight {
    let reply = try await fetch(AircraftReply.self, from: areaURL(here.coordinate))
    guard let (aircraft, position) = nearestAircraft(reply.ac, to: here) else {
        return Flight(text: Flight.nobody)
    }
    let kilometers = position.distance(from: here) / 1000
    let distance = "\(Int(kilometers.rounded())) km"
    let bearing = bearing(from: here, to: position)
    let route = await flightRoute(aircraft.name)
    // Die Airline steht hinten, weil nur sie so lang ist, dass sie abgeschnitten werden kann.
    let details = [arrow(bearing) + " " + metersText(feet: aircraft.alt_baro?.feet ?? 0),
                   aircraft.gs.map(speedText), aircraft.t, route?.airline?.name].compactMap { $0 }.joined(separator: " · ")

    guard let route, isPlausible(from: route.origin.location, to: route.destination.location, plane: position) else {
        return Flight(title: "\(Page.flight.rawValue) · \(distance)", position: (bearing, kilometers), text: aircraft.name, details: details, url: aircraft.mapURL)
    }
    return Flight(title: "Flug \(route.callsign_iata ?? aircraft.name) · \(distance)", position: (bearing, kilometers),
                  text: "\(route.origin.municipality) → \(route.destination.municipality)", details: details, url: aircraft.mapURL)
}

// MARK: Flugzeuge in der Nähe

/// 50 Seemeilen, rund 90 km, um den gerundeten Standort.
func areaURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://api.adsb.lol/v2/point/\(point.lat)/\(point.lon)/50")!
}

struct AircraftReply: Decodable { let ac: [Aircraft] }

/// Feldnamen wie bei adsb.lol: r ist das Kennzeichen, t der Flugzeugtyp, gs das Tempo über Grund in Knoten.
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
    let gs: Double?

    var mapURL: URL? { URL(string: "https://adsb.lol/?icao=\(hex)") }

    /// Flugnummer, sonst Kennzeichen, sonst Transponder-Code.
    var name: String {
        [flight, r].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? hex
    }
}

/// Nächstes Flugzeug in der Luft. Einträge ohne Position oder Höhe zählen nicht.
func nearestAircraft(_ all: [Aircraft], to here: CLLocation) -> (aircraft: Aircraft, position: CLLocation)? {
    all.compactMap { plane in
        guard let lat = plane.lat, let lon = plane.lon, plane.alt_baro?.feet != nil else { return nil }
        return (plane, CLLocation(latitude: lat, longitude: lon))
    }.min { $0.position.distance(from: here) < $1.position.distance(from: here) }
}

// MARK: Strecke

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
    // Die Flugnummer kommt von außen, deshalb nur harmlose Zeichen in die Adresse lassen.
    guard callsign.wholeMatch(of: #/[A-Z0-9]+/#) != nil else { return nil }
    let url = URL(string: "https://api.adsbdb.com/v0/callsign/\(callsign)")!
    return try? await fetch(RouteReply.self, from: url).response.flightroute
}

// MARK: Texte

/// Richtung vom Standort zum Flugzeug im Bogenmaß, 0 ist Norden, positiv nach Osten.
func bearing(from here: CLLocation, to plane: CLLocation) -> Double {
    let (lat1, lat2) = (here.coordinate.latitude * .pi / 180, plane.coordinate.latitude * .pi / 180)
    let dLon = (plane.coordinate.longitude - here.coordinate.longitude) * .pi / 180
    return atan2(sin(dLon) * cos(lat2), cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon))
}

/// Die Richtung als Pfeil, Norden ist oben.
func arrow(_ bearing: Double) -> String {
    ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"][(Int((bearing / (.pi / 4)).rounded()) + 8) % 8]
}

/// Auf 100 m gerundet, denn die Druckhöhe weicht ohnehin wetterabhängig ab.
func metersText(feet: Double) -> String {
    let meters = Int((feet * 0.3048 / 100).rounded()) * 100
    return meters.formatted(.number.locale(german)) + " m"
}

/// Auf 10 km/h gerundet.
func speedText(knots: Double) -> String {
    "\(Int((knots * 1.852 / 10).rounded()) * 10) km/h"
}
