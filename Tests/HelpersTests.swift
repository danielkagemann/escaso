import CoreLocation
import Testing
@testable import Escaso

@Test("Dauer") func duration() {
    #expect(durationText(59 * 60) == "0 Std 59 Min")
    #expect(durationText(14 * 3600 + 30 * 60) == "14 Std 30 Min")
}

@Test("Übermorgen heißt nicht \"morgen\", auch kurz vor Mitternacht") func dayNames() {
    let evening = Calendar.current.date(from: DateComponents(year: 2027, month: 12, day: 18, hour: 23))!
    #expect(dayText(evening + 1800, now: evening).hasPrefix("heute"))
    #expect(dayText(evening + 7200, now: evening).hasPrefix("morgen"))
    #expect(dayText(evening + 90000, now: evening).hasPrefix("Montag"))
}

@Test("Keine Abfrage enthält den genauen Standort") func roundedLocation() {
    let here = CLLocation(latitude: 50.0333, longitude: 8.5706)
    #expect(areaURL(here.coordinate).path == "/v2/point/50.0/8.6/50")
    for url in [areaURL, weatherURL, airURL, issURL].map({ $0(here.coordinate).absoluteString }) {
        #expect(url.contains("50.0"))
        #expect(url.contains("8.6"))
        #expect(!url.contains("50.03"))
        #expect(!url.contains("8.57"), "Ungerundet: \(url)")
    }
}
