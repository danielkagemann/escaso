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

@Test("Kalenderwoche: der Jahreswechsel gehört zur Woche mit dem Donnerstag") func calendarWeek() {
    func text(_ year: Int, _ month: Int, _ day: Int) -> String {
        dateText(Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
    }
    #expect(text(2026, 12, 30) == "Mittwoch, 30. Dezember · KW 53")
    #expect(text(2027, 1, 3) == "Sonntag, 3. Januar · KW 53")
    #expect(text(2027, 1, 4) == "Montag, 4. Januar · KW 1")
    #expect(text(2024, 12, 30) == "Montag, 30. Dezember · KW 1")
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
