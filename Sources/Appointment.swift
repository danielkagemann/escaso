// Der nächste Termin aus dem Kalender von macOS. Alles bleibt auf dem Mac.

import EventKit

struct Appointment {
    let title: String
    let start: Date
    let end: Date
    var location: String?

    /// Minuten bis zum Beginn, solange es weniger als 60 sind.
    func minutes(now: Date) -> Int? {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded())
        return start > now && minutes < 60 ? max(1, minutes) : nil
    }

    /// Wie lange noch, falls es nicht schon in Minuten dasteht; ab morgen genügt der Tag in den Details.
    func status(now: Date) -> String? {
        if start <= now { return "hat begonnen" }
        return minutes(now: now) == nil && days(from: now, to: start) == 0 ? "in \(durationText(start.timeIntervalSince(now)))" : nil
    }

    /// Etwa "heute, 10:00–10:30 · Raum 3".
    func details(now: Date) -> String {
        // Endet er an einem anderen Tag, wäre die Uhrzeit allein irreführend.
        let time = dayText(start, now: now) + (days(from: start, to: end) == 0 && end > start ? "–\(clockText(end))" : "")
        // Kalender speichern Adressen mehrzeilig.
        let place = location?.split(whereSeparator: \.isNewline).first.map(String.init)
        return [time, place].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Der nächste Termin. Ein begonnener bleibt noch fünf Minuten stehen, falls man spät dran ist.
func nextAppointment(_ all: [Appointment], now: Date) -> Appointment? {
    all.filter { $0.start > now || ($0.end > now && $0.start > now - 300) }.min { $0.start < $1.start }
}

@MainActor private let store = EKEventStore()

/// Termine bis zum Ende des sechsten Tages nach heute, damit jeder Wochentag eindeutig ist; nil, wenn der Kalender nicht erlaubt ist.
/// Beim ersten Mal fragt macOS um Erlaubnis.
@MainActor func loadAppointments() async -> [Appointment]? {
    guard (try? await store.requestFullAccessToEvents()) == true else { return nil }
    // Sonst kennt der Speicher weder die neue Erlaubnis noch Änderungen aus anderen Programmen.
    store.reset()
    let end = Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: .now))!
    return store.events(matching: store.predicateForEvents(withStart: .now, end: end, calendars: nil))
        // Ganztägiges wie Geburtstage und Feiertage würde den nächsten Termin den ganzen Tag lang verdecken.
        .filter { event in
            !event.isAllDay && event.status != .canceled && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true
        }
        .map { Appointment(title: $0.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Ohne Titel", start: $0.startDate, end: $0.endDate, location: $0.location) }
}
