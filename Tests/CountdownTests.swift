import Foundation
import Testing
@testable import Escaso

@Test("Es zählt der Kalendertag, nicht die Uhrzeit") func countdown() {
    let july = Calendar.current.date(from: DateComponents(year: 2027, month: 7, day: 4))!
    let holiday = Countdown(text: "Urlaub", date: july + 12 * 3600)
    #expect(holiday.headline(now: july - 60) == "Urlaub")
    #expect(holiday.headline(now: july + 86340) == "Urlaub · heute")
    #expect(holiday.headline(now: july + 86400) == "Urlaub · vorbei")
    #expect(Countdown(text: "", date: july).headline(now: july) == "Countdown · heute")
}
