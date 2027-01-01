import Foundation
import Testing
@testable import Escaso

@Test("Auswahl nach Jahr, zu lange Texte nur im Notfall") func pick() throws {
    let long = String(repeating: "x", count: 96)
    let history = try decode(HistoryReply.self, #"{"events":[{"text":"A","year":1911,"pages":[]},{"text":"\#(long)","year":1950},{"text":"B","year":-44}]}"#)
    #expect(history.pick(year: 2026)?.yearText == "1911")
    #expect(history.pick(year: 2027)?.yearText == "44 v. Chr.")
    #expect(HistoryReply(events: [history.events[1]]).pick(year: 2026)?.year == 1950)
    #expect(HistoryReply(events: []).pick(year: 2026) == nil)
    func link(_ page: String) throws -> String {
        try decode(HistoryEvent.self, #"{"text":"A","year":1,"pages":[{"content_urls":{"desktop":{"page":"\#(page)"}}}]}"#).url.absoluteString
    }
    #expect(try link("https://de.wikipedia.org/wiki/K%C3%B6ln") == "https://de.wikipedia.org/wiki/K%C3%B6ln")
    #expect(try link("https://example.com/") == "https://de.wikipedia.org/")
    #expect(try link("file:///Applications") == "https://de.wikipedia.org/")
    #expect(history.events[0].url.absoluteString == "https://de.wikipedia.org/")
    let july = Calendar.current.date(from: DateComponents(year: 2027, month: 7, day: 4))!
    #expect(historyURL(july).path.hasSuffix("/events/07/04"))
}
