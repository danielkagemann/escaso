import Foundation
import Testing
@testable import Escaso

private let noon = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 12))!

private func appointment(_ minutes: Double, length: Double = 30, location: String? = nil) -> Appointment {
    Appointment(title: "\(Int(minutes))", start: noon + minutes * 60, end: noon + (minutes + length) * 60, location: location)
}

@Test("Der nächste Termin; ein begonnener bleibt noch fünf Minuten") func nextAppointments() {
    #expect(nextAppointment([appointment(90), appointment(20)], now: noon)?.title == "20")
    #expect(nextAppointment([appointment(-4), appointment(20)], now: noon)?.title == "-4")
    #expect(nextAppointment([appointment(-5), appointment(20)], now: noon)?.title == "20")
    #expect(nextAppointment([appointment(-2, length: 1)], now: noon) == nil)
    #expect(nextAppointment([], now: noon) == nil)
}

@Test("Termin: Minuten unter einer Stunde, sonst Stunden, ab morgen nur der Tag") func appointmentTexts() {
    #expect(appointment(12).minutes(now: noon) == 12)
    #expect(appointment(0.2).minutes(now: noon) == 1)
    #expect(appointment(12).status(now: noon) == nil)
    #expect(appointment(60).minutes(now: noon) == nil)
    #expect(appointment(185).status(now: noon) == "in 3 Std 5 Min")
    #expect(appointment(0).minutes(now: noon) == nil)
    #expect(appointment(0).status(now: noon) == "hat begonnen")
    #expect(appointment(1440).status(now: noon) == nil)
    #expect(appointment(12, location: "Raum 3\n60547 Frankfurt").details(now: noon) == "heute, 12:12–12:42 · Raum 3")
    #expect(appointment(1440, length: 1440).details(now: noon) == "morgen, 12:00")
    #expect(appointment(4320, length: 0, location: "").details(now: noon) == "Donnerstag, 12:00")
}
