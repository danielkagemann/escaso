import CoreLocation
import Testing
import simd
@testable import Escaso

@Test("Sonnenaufgang laut Open-Meteo: Die Sonne steht dann 0,83 Grad unter dem Horizont") func sunHeight() {
    let sunrise = Date(timeIntervalSince1970: 1798529039)
    let sunHeight = asin(dot(unitVector(lat: 50 * .pi / 180, lon: 8.6 * .pi / 180), sunVector(sunrise))) * 180 / .pi
    #expect(abs(sunHeight + 0.83) < 0.2)
}

@Test("Mondaufgänge und Phasen laut US Naval Observatory für 50,0 / 8,6, Zeiten in UTC") func moon() throws {
    let place = CLLocationCoordinate2D(latitude: 50, longitude: 8.6)
    let utc = Date.ISO8601FormatStyle()
    for (day, rise, phase) in [("2026-12-29", "22:50", "Abnehmender Mond"), ("2027-01-07", "07:33", "Neumond"),
                               ("2027-01-15", "09:56", "Zunehmender Halbmond"), ("2027-01-22", "16:03", "Vollmond"),
                               ("2027-06-10", "10:04", "Zunehmende Sichel")] {
        let expected = try utc.parse("\(day)T\(rise):00Z")
        let found = nextMoonrise(after: expected - 6 * 3600, at: place)!
        #expect(abs(found.timeIntervalSince(expected)) < 240, "Mondaufgang \(day): \(found)")
        #expect(moonPhase(try utc.parse("\(day)T17:00:00Z")).text.hasPrefix(phase), "Mondphase \(day)")
    }
}

@Test("ISS, gegen eine unabhängige Bahnrechnung geprüft: morgens am Ende sichtbar, nachts im Erdschatten") func iss() {
    let place = CLLocationCoordinate2D(latitude: 50, longitude: 8.6)
    let morning = ISSPass(start: "2026-12-29T04:48:31.677Z", end: "2026-12-29T04:59:16.677Z", aos_azimuth: 287, los_azimuth: 128)
    let night = ISSPass(start: "2026-12-29T01:34:51.677Z", end: "2026-12-29T01:45:46.677Z", aos_azimuth: 259, los_azimuth: 77)
    #expect(morning.sighting(from: place) != nil)
    #expect(night.sighting(from: place) == nil)
}

@Test("Himmelsrichtungen") func directions() {
    #expect(compass(-90) == "W")
    #expect(compass(359) == "N")
    #expect(compass(128) == "SO")
}

@Test("Echte ISS-Antwort") func issReply() throws {
    let place = CLLocationCoordinate2D(latitude: 50, longitude: 8.6)
    let passes = try decode(ISSReply.self, #"""
        {"norad_id":25544,"passes":[{"start":"2026-12-29T04:48:31.677Z","tca":"2026-12-29T04:54:01.677Z",
         "end":"2026-12-29T04:59:16.677Z","aos_azimuth":287,"los_azimuth":128,"max_elevation":45.0}]}
        """#).passes
    #expect(passes.first?.sighting(from: place) != nil)
}
