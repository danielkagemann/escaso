// Lädt alles, was vom Standort abhängt, und hält es für die Seiten bereit.
//
// Ablauf: Eine Seite ruft refresh() auf. Ist ihre Quelle fällig, wird der Standort angefragt.
// Trifft er ein, lädt load() die wartenden Quellen.

import CoreLocation
import SwiftUI

@MainActor final class LocationInfo: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var flight: Flight?
    @Published private(set) var weather: Weather?
    @Published private(set) var air: Air?
    @Published private(set) var sightings: [Sighting]?
    /// Für den Mondaufgang, der auf dem Mac berechnet wird.
    @Published private(set) var here: CLLocationCoordinate2D?

    /// Gesetzt, solange der Standort fehlt.
    @Published private var problem: String?
    /// Quellen, deren letzte Abfrage gescheitert ist.
    @Published private var failed: Set<Page> = []

    /// Mindestabstand zwischen zwei Abfragen in Sekunden, auch wenn AUTO die Seiten öfter zeigt.
    /// Etwas unter vollen Minuten, weil die Seiten im Minutentakt nachfragen.
    private let interval: [Page: TimeInterval] = [.flight: 55, .weather: 895, .air: 895, .moon: 895, .iss: 10800]
    /// Ab diesem Alter in Sekunden gelten Daten nicht mehr als aktuell und werden verworfen.
    private let maxAge: [Page: TimeInterval] = [.flight: 150, .weather: 3600, .air: 3600, .iss: 86400]

    var manager: CLLocationManager?
    private var lastLoad: [Page: Date] = [:]
    var waiting: Set<Page> = []

    private static let denied = "Standort nicht erlaubt"

    /// Ob der Seite Daten fehlen, weil der Standort in den Systemeinstellungen verboten ist.
    func needsPermission(_ page: Page) -> Bool {
        problem == Self.denied && (page == .moon ? here == nil : isEmpty(page))
    }

    /// Text für Seiten, die keine Daten haben.
    func missing(_ page: Page) -> String {
        problem ?? (failed.contains(page) ? "Daten nicht erreichbar" : "–")
    }

    /// Ob feststeht, dass die Seite nichts zu zeigen hat. Noch nicht Geladenes zählt nicht dazu.
    func isEmpty(_ page: Page) -> Bool {
        let source = page == .sun ? .weather : page
        let unavailable = problem != nil || failed.contains(source)
        return switch source {
        case .flight: flight.map { $0.text == Flight.nobody } ?? unavailable
        case .weather: weather == nil && unavailable
        case .air: air == nil && unavailable
        case .iss: sightings.map { !$0.contains { $0.end > .now } } ?? unavailable
        default: false // Die Mondphase braucht keinen Standort.
        }
    }

    func refresh(_ page: Page) {
        discardOld()
        // Die Sonnenzeiten stecken in der Wetterabfrage.
        waiting.insert(page == .sun ? .weather : page)
        if manager == nil {
            // Erst hier, damit macOS nur beim Öffnen einer solchen Seite nach dem Standort fragt.
            manager = CLLocationManager()
            manager?.desiredAccuracy = kCLLocationAccuracyKilometer
            manager?.delegate = self
        }
        requestLocationIfDue()
    }

    // Die Zeit ist hier und bei isDue() ein Parameter, damit die Tests nicht warten müssen.
    func discardOld(now: Date = .now) {
        for (source, limit) in maxAge where age(source, now) > limit { clear(source) }
    }

    func isDue(_ source: Page, now: Date = .now) -> Bool { age(source, now) > interval[source]! }

    private func requestLocationIfDue() {
        guard let manager else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            problem = "Standort erlauben?"
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            problem = Self.denied
        default:
            waiting = waiting.filter { isDue($0) }
            if !waiting.isEmpty { manager.requestLocation() }
        }
    }

    private func age(_ source: Page, _ now: Date) -> TimeInterval {
        now.timeIntervalSince(lastLoad[source] ?? .distantPast)
    }

    // MARK: Antworten von macOS

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // Kommt auch direkt nach dem Anlegen; ohne die Prüfung würde doppelt um Erlaubnis gefragt.
        if manager.authorizationStatus != .notDetermined { requestLocationIfDue() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let here = locations.last else { return }
        problem = nil
        self.here = here.coordinate
        for source in waiting {
            lastLoad[source] = .now
            Task { await load(source, at: here) }
        }
        waiting = []
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        problem = "Standort nicht verfügbar"
    }

    // MARK: Laden

    func load(_ source: Page, at here: CLLocation) async {
        do {
            switch source {
            case .flight: flight = try await nearestFlight(to: here)
            case .weather: weather = try await fetch(Weather.self, from: weatherURL(here.coordinate))
            case .air: air = try await fetch(Air.self, from: airURL(here.coordinate))
            case .iss:
                sightings = try await fetch(ISSReply.self, from: issURL(here.coordinate))
                    .passes.compactMap { $0.sighting(from: here.coordinate) }
            default: break // Der Mond braucht nur den Standort.
            }
            failed.remove(source)
        } catch {
            clear(source)
            failed.insert(source)
            // Ohne Zeitpunkt gilt die Quelle als fällig, der nächste Durchlauf versucht es also erneut.
            lastLoad[source] = nil
        }
    }

    private func clear(_ source: Page) {
        switch source {
        case .flight: flight = nil
        case .weather: weather = nil
        case .air: air = nil
        case .iss: sightings = nil
        default: break
        }
    }
}
