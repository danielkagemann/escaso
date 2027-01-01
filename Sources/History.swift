// An diesem Tag: ein historisches Ereignis aus der deutschen Wikipedia. Gesendet wird nur das Datum.

import Foundation

struct HistoryEvent: Decodable {
    struct Article: Decodable {
        struct Links: Decodable { let desktop: Desktop }
        struct Desktop: Decodable { let page: String }
        let content_urls: Links
    }
    let text: String
    let year: Int?
    let pages: [Article]?

    /// Der erste Artikel zum Ereignis, sonst die Startseite. Die Adresse kommt von außen, deshalb nur Wikipedia zulassen.
    var url: URL {
        pages?.first.flatMap { URL(string: $0.content_urls.desktop.page) }.flatMap { $0.scheme == "https" && $0.host() == "de.wikipedia.org" ? $0 : nil }
            ?? URL(string: "https://de.wikipedia.org/")!
    }

    /// Jahre vor Christus liefert der Dienst als negative Zahl.
    var yearText: String? {
        year.map { $0 < 0 ? "\(-$0) v. Chr." : "\($0)" }
    }
}

struct HistoryReply: Decodable {
    let events: [HistoryEvent]

    /// Bleibt den ganzen Tag gleich und wechselt von Jahr zu Jahr. Nur Texte, die in drei Zeilen passen, sonst der kürzeste.
    func pick(year: Int) -> HistoryEvent? {
        let short = events.filter { $0.text.count <= 95 }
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
