// Claude-Nutzung: Tokens aus den lokalen Logs, Limits über die Claude-CLI.

import SwiftUI

/// Eingabe zählt neu gesendete und neu im Cache abgelegte Tokens, aber keine aus dem Cache gelesenen.
struct Tokens: Equatable {
    var input = 0
    var output = 0
    var total: Int { input + output }
}

/// Die benötigten Felder einer Zeile im Claude-Code-Log.
struct LogLine: Decodable {
    struct Message: Decodable {
        let id: String
        let usage: Usage
    }
    struct Usage: Decodable {
        let input_tokens: Int
        let output_tokens: Int
        let cache_creation_input_tokens: Int?
    }
    let timestamp: String
    let message: Message
}

/// Claude Code schreibt dieselbe Antwort mehrfach ins Log, daher zählt pro Message-ID nur der letzte Eintrag.
func collect(_ data: Data, since: String, into seen: inout [String: (time: String, tokens: Tokens)]) {
    let marker = Data("\"usage\"".utf8)
    let decoder = JSONDecoder()
    for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
        // ISO-Zeitstempel in UTC lassen sich als Text vergleichen.
        guard let entry = try? decoder.decode(LogLine.self, from: line), entry.timestamp >= since else { continue }
        let usage = entry.message.usage
        seen[entry.message.id] = (entry.timestamp, Tokens(
            input: usage.input_tokens + (usage.cache_creation_input_tokens ?? 0),
            output: usage.output_tokens))
    }
}

/// Zählt die Tokens der letzten sieben Tage und merkt sich Gelesenes: Eine Woche Logs hat schnell mehrere hundert MB.
// shortcut: liest geänderte Logs jedes Mal ganz, bei sehr großen Logs ab Datei-Offset weiterlesen
actor TokenLog {
    private var seen: [String: (time: String, tokens: Tokens)] = [:]
    private var lastScan = Date.distantPast

    /// Tokens pro Kalendertag (Ortszeit), heute zuletzt; nil, wenn es keine Claude-Code-Logs gibt.
    func week(in root: URL = .homeDirectory.appending(path: ".claude/projects"), now: Date = .now) -> [Tokens]? {
        guard FileManager.default.fileExists(atPath: root.path),
              let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return nil }

        let calendar = Calendar.current
        let midnights = (-6...0).map { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now))! }
        let starts = midnights.map { $0.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
        let changedSince = max(midnights[0], lastScan)
        lastScan = now
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified >= changedSince else { continue }
            autoreleasepool {
                if let data = try? Data(contentsOf: file) { collect(data, since: starts[0], into: &seen) }
            }
        }
        seen = seen.filter { $0.value.time >= starts[0] }
        return seen.values.reduce(into: Array(repeating: Tokens(), count: 7)) { week, entry in
            let day = starts.lastIndex { $0 <= entry.time }!
            week[day].input += entry.tokens.input
            week[day].output += entry.tokens.output
        }
    }
}

/// Etwa "Stärkster Tag: Samstag, 1,5M"; nil, wenn es in der ganzen Woche keine Tokens gab. Der letzte Wert ist heute.
func busiestDay(_ week: [Tokens], today: Date) -> String? {
    guard let best = week.indices.max(by: { week[$0].total < week[$1].total }), week[best].total > 0 else { return nil }
    let date = Calendar.current.date(byAdding: .day, value: best - week.count + 1, to: today)!
    let name = best == week.count - 1 ? "heute" : date.formatted(Date.FormatStyle(locale: german).weekday(.wide))
    return "Stärkster Tag: \(name), \(short(week[best].total))"
}

/// Verbrauchter Anteil der Abo-Limits in Prozent.
struct Limits {
    /// Das laufende 5-Stunden-Fenster.
    let session: Double
    /// Die Woche über alle Modelle.
    let week: Double
    /// Zeitpunkte der Zurücksetzung; nil, wenn die CLI keine nennt.
    let sessionReset: Date?
    let weekReset: String?

    /// Wann das Fenster neu beginnt, etwa "neu in 1 Std 20 Min".
    func sessionText(now: Date) -> String? {
        sessionReset.map { $0 > now ? "neu in \(durationText($0.timeIntervalSince(now)))" : "gleich neu" }
    }

    /// Orange ab 80 %, rot ab 95 %, sonst nil.
    static func warning(_ percent: Double) -> Color? {
        percent >= 95 ? .critical : percent >= 80 ? .warning : nil
    }

    /// Liest die Textausgabe von "claude -p /usage"; nil, wenn die beiden Prozentwerte fehlen.
    init?(_ text: String, now: Date = .now) {
        guard let session = text.firstMatch(of: #/Current session: ([\d.]+)%/#).flatMap({ Double($0.1) }),
              let week = text.firstMatch(of: #/Current week \(all models\): ([\d.]+)%/#).flatMap({ Double($0.1) })
        else { return nil }
        self.session = session
        self.week = week
        sessionReset = Self.reset(in: text, after: "Current session").flatMap { reset in
            let next = Calendar.current.nextDate(after: now, matching: DateComponents(hour: reset.hour, minute: reset.minute), matchingPolicy: .nextTime)
            // Das Fenster dauert fünf Stunden. Liegt die Uhrzeit weiter weg, ist sie gerade erst vorbei.
            return next.map { $0.timeIntervalSince(now) > 6 * 3600 ? now : $0 }
        }
        weekReset = Self.reset(in: text, after: "Current week (all models)").map {
            "\($0.day)\($0.hour):\(String(format: "%02d", $0.minute))"
        }
    }

    /// Macht aus "resets Jan 1, 2027 at 1am" den Tag "neu am 1.1., " und die Uhrzeit; ohne Datum steht dort "neu um ".
    private static func reset(in text: String, after label: String) -> (day: String, hour: Int, minute: Int)? {
        guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix(label) }),
              let match = line.firstMatch(of: #/resets (?:([A-Z][a-z]{2}) (\d+)(?:, \d+)? at )?(\d+)(?::(\d+))?([ap])m/#),
              let hour = Int(match.3) else { return nil }
        // 12am ist 0 Uhr, 12pm ist 12 Uhr.
        let (hour24, minute) = (hour % 12 + (match.5 == "p" ? 12 : 0), match.4.flatMap { Int($0) } ?? 0)
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard let name = match.1, let day = match.2, let month = months.firstIndex(of: String(name)) else { return ("neu um ", hour24, minute) }
        return ("neu am \(day).\(month + 1)., ", hour24, minute)
    }
}

/// Warum es keine Limits gibt, als Text für die Seite.
enum LimitsProblem: String, Error {
    case notInstalled = "Claude nicht gefunden"
    case noAnswer = "Claude antwortet nicht"
    /// Abgemeldet oder mit API-Schlüssel; die Ausgabe ist in beiden Fällen dieselbe.
    case noPlan = "Nicht mit Abo angemeldet"
    case unreadable = "Antwort nicht lesbar"
}

/// Abo-Limits über die Claude-CLI: kostet keine Tokens, und die App braucht keinen Zugriff auf die Anmeldedaten.
// shortcut: nur der Standardpfad des Installers, bei Homebrew- oder npm-Installation anpassen
func claudeLimits(_ program: URL = .homeDirectory.appending(path: ".local/bin/claude")) -> Result<Limits, LimitsProblem> {
    guard FileManager.default.fileExists(atPath: program.path) else { return .failure(.notInstalled) }
    guard let text = run(program, ["-p", "/usage", "--safe-mode", "--no-session-persistence"]) else { return .failure(.noAnswer) }
    if let limits = Limits(text) { return .success(limits) }
    // Ohne Abo nennt die CLI statt der Limits nur die Kosten der Sitzung.
    return .failure(text.contains("Estimated cost:") ? .noPlan : .unreadable)
}

/// Ausgabe eines Programms; nil, wenn es fehlt, scheitert oder länger als 30 Sekunden braucht.
func run(_ program: URL, _ arguments: [String]) -> String? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = program
    process.arguments = arguments
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if process.isRunning { process.terminate() } }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return process.terminationStatus == 0 ? String(decoding: output, as: UTF8.self) : nil
}
