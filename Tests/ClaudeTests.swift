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
    var seen: [String: Tokens] = [:]
    collect(Data(log.utf8), since: "2026-01-02T00:00:00.000Z", into: &seen)
    #expect(seen == ["a": Tokens(input: 12, output: 5), "b": Tokens(input: 12, output: 7)])
}

@Test("Limits: Prozente, Warnfarben und Zeitpunkte aus dem Text der CLI") func limits() {
    let limits = Limits("Current session: 2% used · 8m of 5h\nCurrent week (all models): 100% used · day 4 of 7")
    #expect(limits?.session == 2)
    #expect(limits?.week == 100)
    #expect(limits?.resets == "")
    #expect(Limits("Not logged in") == nil)
    #expect(Limits.warning(79) == nil)
    #expect(Limits.warning(80) == .orange)
    #expect(Limits.warning(95) == .red)
    let resets = Limits("Current session: 5% used · 51m of 5h · resets Dec 29 at 2:20am (Europe/Berlin)\nCurrent week (all models): 9% used · day 4 of 7 · resets Jan 1, 2027 at 12pm (Europe/Berlin)")?.resets
    #expect(resets == "Neu um 2:20 · Woche ab 1.1., 12:00")
}
