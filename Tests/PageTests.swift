import Testing
@testable import Escaso

@Test("Ausgeblendete Seiten werden übersprungen, nach der letzten geht es vorn weiter") func nextPage() {
    #expect(Page.clock.next(hidden: []) == .appointment)
    #expect(Page.clock.next(hidden: [.appointment, .limits, .tokens]) == .flight)
    #expect(Page.countdown.next(hidden: [.clock]) == .appointment)
    #expect(Page.clock.next(hidden: [.countdown, .history], backwards: true) == .launch)
    #expect(Page.flight.next(hidden: [.tokens], backwards: true) == .limits)
    #expect(Page.moon.next(hidden: Set(Page.allCases).subtracting([.moon])) == .moon)
}
