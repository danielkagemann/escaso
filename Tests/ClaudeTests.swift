import Foundation
import SwiftUI
import Testing
@testable import Escaso

@Test("Logs: doppelte Einträge, Einträge von gestern und abgeschnittene Zeilen") func tokenLogs() {
    func line(_ id: String, _ time: String, _ output: Int) -> String {
        #"{"timestamp":"\#(time)","message":{"id":"\#(id)","usage":{"input_tokens":2,"cache_creation_input_tokens":10,"cache_read_input_tokens":999,"output_tokens":\#(output)}}}"#
    }
    let log = [line("alt", "2026-01-01T23:59:59.999Z", 100),
               line("a", "2026-01-02T00:00:00.000Z", 1),
               line("a", "2026-01-02T00:00:01.000Z", 5),
               line("b", "2026-01-02T10:00:00.000Z", 7),
               #"{"usage" abgeschnitten"#].joined(separator: "\n")
    var seen: [String: (time: String, tokens: Tokens)] = [:]
    collect(Data(log.utf8), since: "2026-01-02T00:00:00.000Z", into: &seen)
    #expect(seen.mapValues(\.tokens) == ["a": Tokens(input: 12, output: 5), "b": Tokens(input: 12, output: 7)])
}

@Test("Tokens der Woche: nach Tagen sortiert, neue Einträge kommen dazu, alte fallen heraus") func tokenWeek() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "escaso-\(UUID())")
    defer { try? FileManager.default.removeItem(at: root) }
    let log = TokenLog()
    #expect(await log.week(in: root) == nil)

    let calendar = Calendar.current
    let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12))!
    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: noon)! }
    func write(_ name: String, changed: Date, _ entries: [(id: String, date: Date, output: Int)]) throws {
        let lines = entries.map {
            #"{"timestamp":"\#($0.date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))","message":{"id":"\#($0.id)","usage":{"input_tokens":0,"output_tokens":\#($0.output)}}}"#
        }
        let file = root.appending(path: "projekt/\(name).jsonl")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: changed], ofItemAtPath: file.path)
    }
    let midnight = calendar.startOfDay(for: noon)
    try write("alt", changed: day(-3), [("a", day(-7), 1000), ("b", day(-6), 1), ("c", day(-3), 2)])
    try write("neu", changed: noon - 60, [("d", midnight - 1, 4), ("e", midnight, 8)])
    #expect(await log.week(in: root, now: noon)?.map(\.output) == [1, 0, 0, 2, 0, 4, 8])

    // Eine gewachsene Datei zählt nicht doppelt, die übrigen bleiben gemerkt.
    try write("neu", changed: noon + 30, [("d", midnight - 1, 4), ("e", midnight, 9), ("f", noon + 20, 16)])
    #expect(await log.week(in: root, now: noon + 60)?.map(\.output) == [1, 0, 0, 2, 0, 4, 25])
    #expect(await log.week(in: root, now: day(1))?.map(\.output) == [0, 0, 2, 0, 4, 25, 0])
}

@Test("Limits: Prozente, Warnfarben und Zeitpunkte aus dem Text der CLI") func limits() {
    let limits = Limits("Current session: 2% used · 8m of 5h\nCurrent week (all models): 100% used · day 4 of 7")
    #expect(limits?.session == 2)
    #expect(limits?.week == 100)
    #expect(limits?.resets(now: .now) == "")
    #expect(Limits("Not logged in") == nil)
    #expect(Limits.warning(79) == nil)
    #expect(Limits.warning(80) == .orange)
    #expect(Limits.warning(95) == .red)
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 58))!
    let resets = Limits("Current session: 5% used · 51m of 5h · resets Dec 29 at 2:20am (Europe/Berlin)\nCurrent week (all models): 9% used · day 4 of 7 · resets Jan 1, 2027 at 12pm (Europe/Berlin)", now: now)
    #expect(resets?.resets(now: now) == "Neu in 1 Std 22 Min · Woche ab 1.1., 12:00")
    #expect(resets?.resets(now: now + 2 * 3600) == "Gleich neu · Woche ab 1.1., 12:00")
    // Die Uhrzeit ist beim Lesen schon vorbei: nicht erst morgen wieder.
    let late = Limits("Current session: 5% used · resets 12:57am\nCurrent week (all models): 9% used", now: now)
    #expect(late?.resets(now: now) == "Gleich neu")
    // Über Mitternacht hinweg
    let evening = Limits("Current session: 5% used · resets 1am\nCurrent week (all models): 9% used", now: now - 2 * 3600)
    #expect(evening?.resets(now: now - 2 * 3600) == "Neu in 2 Std 2 Min")
}

@Test("Fehlende Limits nennen den Grund") func limitsProblems() throws {
    func problem(_ program: URL) -> LimitsProblem? {
        if case .failure(let problem) = claudeLimits(program) { problem } else { nil }
    }
    let script = FileManager.default.temporaryDirectory.appending(path: "escaso-\(UUID())")
    defer { try? FileManager.default.removeItem(at: script) }
    #expect(problem(script) == .notInstalled)
    #expect(problem(URL(filePath: "/usr/bin/false")) == .noAnswer)
    for (answer, expected) in [("Estimated cost:        $0.0000", LimitsProblem.noPlan), ("Something new", .unreadable),
                               ("Current session: 3% used\nCurrent week (all models): 14% used", nil)] {
        try "#!/bin/sh\ncat <<'END'\n\(answer)\nEND\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        #expect(problem(script) == expected)
    }
}
