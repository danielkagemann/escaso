import Foundation
import Testing
@testable import Escaso

@Test("Auswahl nach Jahr, zu lange Texte nur im Notfall") func pick() throws {
    let long = String(repeating: "x", count: 111)
    let history = try decode(HistoryReply.self, #"{"events":[{"text":"A","year":1911,"pages":[]},{"text":"\#(long)","year":1950},{"text":"B","year":-44}]}"#)
    #expect(history.pick(year: 2026)?.yearText == "1911")
    #expect(history.pick(year: 2027)?.yearText == "44 v. Chr.")
    #expect(HistoryReply(events: [history.events[1]]).pick(year: 2026)?.year == 1950)
    #expect(HistoryReply(events: []).pick(year: 2026) == nil)
    let july = Calendar.current.date(from: DateComponents(year: 2027, month: 7, day: 4))!
    #expect(historyURL(july).path.hasSuffix("/events/07/04"))
}
