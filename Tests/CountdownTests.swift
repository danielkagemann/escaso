import Foundation
import Testing
@testable import Escaso

@Test("Es zählt der Kalendertag, nicht die Uhrzeit") func countdown() {
    let july = Calendar.current.date(from: DateComponents(year: 2027, month: 7, day: 4))!
    let holiday = Countdown(text: "Urlaub", date: july + 12 * 3600)
    #expect(holiday.remaining(now: july - 60) == "morgen")
    #expect(holiday.remaining(now: july + 86340) == "heute")
    #expect(holiday.remaining(now: july - 23 * 86400) == "in 23 Tagen")
    #expect(holiday.remaining(now: july + 86400) == "vorbei")
}
