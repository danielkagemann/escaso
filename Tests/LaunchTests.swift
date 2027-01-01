import Foundation
import Testing
@testable import Escaso

@Test("Vergangene und nur grob geplante Starts fallen weg, eine Uhrzeit steht nur bei festem Termin") func launches() throws {
    func launch(_ net: String, _ precision: Int) -> String {
        #"{"slug":"falcon-9-ussf-494","net":"\#(net)","net_precision":{"id":\#(precision)},"rocket":{"configuration":{"name":"Falcon 9"}},"mission":{"name":"USSF-494"},"pad":{"location":{"name":"Vandenberg SFB, CA, USA"}}}"#
    }
    let launches = try decode(LaunchReply.self, "{\"results\":[\(launch("2026-12-30T01:28:11Z", 0)),\(launch("2026-12-31T00:00:00Z", 7)),\(launch("2027-01-16T14:00:00Z", 2))]}")
    let (exact, vague) = (launches.results[0], launches.results[2])
    let liftoff = exact.date!
    #expect(launches.next(after: liftoff - 1)?.net == exact.net)
    #expect(launches.next(after: liftoff)?.net == vague.net)
    #expect(launches.next(after: vague.date!) == nil)
    #expect(exact.details == "Vandenberg SFB · USSF-494")
    #expect(exact.url?.absoluteString == "https://spacelaunchnow.app/launch/falcon-9-ussf-494/")
    #expect(exact.countdown(now: liftoff - 754) == "in 12:34 Min")
    #expect(exact.countdown(now: liftoff - 7260) == "\(clockText(liftoff)) · in 2 Std 1 Min")
    #expect(exact.countdown(now: liftoff - 4 * 86400).hasSuffix(" · in 4 Tagen"))
    #expect(vague.countdown(now: vague.date! - 60) == "heute")
}
