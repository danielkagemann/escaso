// Claude-Nutzung: Tokens aus den lokalen Logs, Limits über die Claude-CLI.

import SwiftUI

/// Eingabe zählt neu gesendete und neu im Cache abgelegte Tokens, aber keine aus dem Cache gelesenen.
struct Tokens: Equatable {
    var input = 0
    var output = 0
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
func collect(_ data: Data, since: String, into seen: inout [String: Tokens]) {
    let marker = Data("\"usage\"".utf8)
    let decoder = JSONDecoder()
    for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
        // ISO-Zeitstempel in UTC lassen sich als Text vergleichen.
        guard let entry = try? decoder.decode(LogLine.self, from: line), entry.timestamp >= since else { continue }
        let usage = entry.message.usage
        seen[entry.message.id] = Tokens(
            input: usage.input_tokens + (usage.cache_creation_input_tokens ?? 0),
            output: usage.output_tokens)
    }
}

/// Tokens seit Mitternacht (Ortszeit), nil wenn es keine Claude-Code-Logs gibt.
// shortcut: liest die heute geänderten Logs jedes Mal ganz, bei sehr großen Logs ab Datei-Offset weiterlesen
func claudeTokensToday() -> Tokens? {
    let root = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects")
    guard FileManager.default.fileExists(atPath: root.path),
          let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return nil }

    let midnight = Calendar.current.startOfDay(for: .now)
    let since = midnight.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    var seen: [String: Tokens] = [:]
    for case let file as URL in files where file.pathExtension == "jsonl" {
        guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              modified >= midnight else { continue }
        autoreleasepool {
            if let data = try? Data(contentsOf: file) { collect(data, since: since, into: &seen) }
        }
    }
    return seen.values.reduce(into: Tokens()) { $0.input += $1.input; $0.output += $1.output }
}

/// Verbrauchter Anteil der Abo-Limits in Prozent.
struct Limits {
    /// Das laufende 5-Stunden-Fenster.
    let session: Double
    /// Die Woche über alle Modelle.
    let week: Double
    /// Zeitpunkte der Zurücksetzung; leer, wenn die CLI keine nennt.
    let resets: String

    /// Orange ab 80 %, rot ab 95 %, sonst nil.
    static func warning(_ percent: Double) -> Color? {
        percent >= 95 ? .red : percent >= 80 ? .orange : nil
    }

    /// Liest die Textausgabe von "claude -p /usage"; nil, wenn die beiden Prozentwerte fehlen.
    init?(_ text: String) {
        guard let session = text.firstMatch(of: #/Current session: ([\d.]+)%/#).flatMap({ Double($0.1) }),
              let week = text.firstMatch(of: #/Current week \(all models\): ([\d.]+)%/#).flatMap({ Double($0.1) })
        else { return nil }
        self.session = session
        self.week = week
        resets = [("Neu um", Self.reset(in: text, after: "Current session")),
                  ("Woche ab", Self.reset(in: text, after: "Current week (all models)"))]
            .compactMap { label, time in time.map { "\(label) \($0)" } }.joined(separator: " · ")
    }

    /// Macht aus "resets Jan 1, 2027 at 1am" ein "1.1., 1:00"; beim 5-Stunden-Fenster reicht die Uhrzeit.
    private static func reset(in text: String, after label: String) -> String? {
        guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix(label) }),
              let match = line.firstMatch(of: #/resets (?:([A-Z][a-z]{2}) (\d+)(?:, \d+)? at )?(\d+)(?::(\d+))?([ap])m/#),
              let hour = Int(match.3) else { return nil }
        // 12am ist 0 Uhr, 12pm ist 12 Uhr.
        let time = "\(hour % 12 + (match.5 == "p" ? 12 : 0)):\(match.4 ?? "00")"
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard label != "Current session", let name = match.1, let day = match.2,
              let month = months.firstIndex(of: String(name)) else { return time }
        return "\(day).\(month + 1)., \(time)"
    }
}

/// Abo-Limits über die Claude-CLI: kostet keine Tokens, und die App braucht keinen Zugriff auf die Anmeldedaten.
// shortcut: nur der Standardpfad des Installers, bei Homebrew- oder npm-Installation anpassen
func claudeLimits() -> Limits? {
    run(FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/claude"),
        ["-p", "/usage", "--safe-mode", "--no-session-persistence"]).flatMap { Limits($0) }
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
