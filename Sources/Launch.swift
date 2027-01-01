// Der nächste Raketenstart weltweit, von The Space Devs. Der Standort spielt keine Rolle und wird nicht gesendet.

import Foundation

struct Launch: Decodable {
    struct Named: Decodable { let name: String }
    struct Rocket: Decodable { let configuration: Named }
    struct Pad: Decodable { let location: Named }
    struct Precision: Decodable { let id: Int }

    /// Geplanter Start ("no earlier than").
    let net: String
    /// Wie genau der Termin feststeht: 0 Sekunde, 1 Minute, 2 bis 4 Tageszeit, 5 Tag, darüber nur Woche oder Monat.
    let net_precision: Precision?
    let rocket: Rocket
    let mission: Named?
    let pad: Pad
    let slug: String?

    /// Die Seite zum Start bei Space Launch Now, das dieselben Daten nutzt.
    var url: URL? { slug.flatMap { URL(string: "https://spacelaunchnow.app/launch/\($0)/") } }

    var date: Date? { try? Date(net, strategy: .iso8601) }

    /// Etwa "Vandenberg SFB · USSF-494"; Bundesstaat und Land fallen weg.
    var details: String {
        [pad.location.name.components(separatedBy: ",")[0], mission?.name].compactMap { $0 }.joined(separator: " · ")
    }

    /// Die Hauptzeile. Eine Uhrzeit nennt sie nur, wenn sie feststeht.
    func countdown(now: Date) -> String {
        guard let date else { return "–" }
        let exact = (net_precision?.id ?? 5) <= 1
        let left = date.timeIntervalSince(now)
        if exact, left < 3600 { return String(format: "in %d:%02d Min", Int(left) / 60, Int(left) % 60) }
        if exact, left < 86400 { return "\(clockText(date)) · in \(durationText(left))" }
        let days = days(from: now, to: date)
        if days < 2 { return exact ? dayText(date, now: now) : days == 0 ? "heute" : "morgen" }
        return "\(date.formatted(Date.FormatStyle(locale: german).day().month(.defaultDigits))) · in \(days) Tagen"
    }
}

struct LaunchReply: Decodable {
    let results: [Launch]

    /// Der nächste Start, dessen Tag feststeht.
    // shortcut: steht nur der Tag fest, ist der Start ab 0 Uhr UTC dieses Tages verschwunden
    func next(after now: Date) -> Launch? {
        results.first { ($0.net_precision?.id ?? 99) <= 5 && ($0.date ?? .distantPast) > now }
    }
}

/// Nur Starts mit Status "Go", "Hold" oder "noch zu bestätigen"; die übrigen haben noch keinen festen Termin.
/// Fünf davon, damit nach einem Start gleich der nächste erscheint.
let launchURL = URL(string: "https://ll.thespacedevs.com/2.3.0/launches/upcoming/?status__ids=1,5,8&limit=5")!
