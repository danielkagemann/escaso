// An diesem Tag: ein historisches Ereignis aus der deutschen Wikipedia. Gesendet wird nur das Datum.

import Foundation

struct HistoryEvent: Decodable {
    let text: String
    let year: Int?

    /// Jahre vor Christus liefert der Dienst als negative Zahl.
    var yearText: String? {
        year.map { $0 < 0 ? "\(-$0) v. Chr." : "\($0)" }
    }
}

struct HistoryReply: Decodable {
    let events: [HistoryEvent]

    /// Bleibt den ganzen Tag gleich und wechselt von Jahr zu Jahr. Nur Texte, die in drei Zeilen passen, sonst der kürzeste.
    func pick(year: Int) -> HistoryEvent? {
        let short = events.filter { $0.text.count <= 110 }
        return short.isEmpty ? events.min { $0.text.count < $1.text.count } : short[year % short.count]
    }
}

func historyURL(_ day: Date) -> URL {
    let date = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: day)
    return URL(string: "https://de.wikipedia.org/api/rest_v1/feed/onthisday/events/"
        + String(format: "%02d/%02d", date.month!, date.day!))!
}

func historyEvent(on day: Date) async throws -> HistoryEvent {
    let year = Calendar(identifier: .gregorian).component(.year, from: day)
    guard let event = try await fetch(HistoryReply.self, from: historyURL(day)).pick(year: year) else {
        throw URLError(.zeroByteResource)
    }
    return event
}
