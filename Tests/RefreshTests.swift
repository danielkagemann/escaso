import CoreLocation
import Testing
@testable import Escaso

/// AUTO, gespeicherte Einstellungen und wann welcher Dienst gefragt wird.
// Nacheinander, weil sich die Tests die Einstellungen und die falschen Dienste teilen.
@MainActor @Suite(.serialized) struct RefreshTests {
    let here = CLLocation(latitude: 50.0333, longitude: 8.5706)
    let event = #"{"events":[{"text":"A","year":1911}]}"#
    let forecast = #"""
        {"current":{"temperature_2m":7.5,"apparent_temperature":4.0,"wind_speed_10m":13.9,"weather_code":3,"is_day":0},
         "hourly":{"time":[0],"precipitation":[0],"snowfall":[0]},
         "daily":{"sunrise":[0],"sunset":[0],"temperature_2m_max":[11.0],"temperature_2m_min":[4.7]}}
        """#

    init() {
        FakeServices.start()
        // Die Tests haben eigene Einstellungen, nicht die der App.
        for key in ["page", "auto", "hidden", "cat", "countdown", "autoSeconds", "look"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Tut so, als hätte macOS den Standort geliefert, und wartet auf die Antworten.
    private func load(_ sources: Set<Page>, into location: LocationInfo) async {
        let before = FakeServices.requests.count
        location.waiting = sources
        location.locationManager(CLLocationManager(), didUpdateLocations: [here])
        #expect(await eventually {
            FakeServices.requests.count == before + sources.count && sources.allSatisfy { location.isLoaded($0) || location.missing($0) != "–" }
        })
    }

    // MARK: AUTO

    @Test("AUTO überspringt leere Seiten, aber keine noch nicht geladenen") func autoSkips() {
        let usage = Usage(), overlay = OverlayView(usage: usage, location: LocationInfo())
        // Eine leere Terminseite würde beim Überspringen den echten Kalender fragen.
        usage.show(.appointment, false)
        overlay.advance()
        #expect(usage.page == .flight)
        usage.page = .clock
        usage.tokenWeek = [Tokens(input: 1, output: 1)]
        overlay.advance()
        #expect(usage.page == .tokens)
        // Ohne eingestellten Countdown geht es nach der Geschichte vorn weiter.
        usage.page = .history
        overlay.advance()
        #expect(usage.page == .clock)
    }

    @Test("Aussehen und AUTO-Tempo werden gemerkt, unbekannte Werte gelten nicht") func settings() {
        #expect(Usage().look == .dark)
        Usage().look = .glass
        #expect(Usage().look == .glass)
        #expect(Usage().autoSeconds == 8)
        Usage().autoSeconds = 30
        #expect(Usage().autoSeconds == 30)
        UserDefaults.standard.set(1, forKey: "autoSeconds")
        #expect(Usage().autoSeconds == 8)
    }

    @Test("AUTO bleibt stehen, wenn alle Seiten leer sind") func autoStays() {
        let usage = Usage(), overlay = OverlayView(usage: usage, location: LocationInfo())
        usage.page = .limits
        for page in Page.allCases where page != .limits && page != .tokens { usage.show(page, false) }
        overlay.advance()
        #expect(usage.page == .limits)
    }

    @Test("Eine gescheiterte Seite wird übersprungen, höchstens einmal pro Minute neu geladen und kommt zurück") func autoRetries() async {
        let usage = Usage(), overlay = OverlayView(usage: usage, location: LocationInfo())
        usage.refreshEvent()
        #expect(await eventually { usage.eventFailed })
        FakeServices.replies = ["wikipedia": event]
        usage.page = .launch
        overlay.advance()
        #expect(usage.page == .clock)
        #expect(await eventually { usage.event != nil })
        usage.page = .launch
        overlay.advance()
        #expect(usage.page == .history)

        let now = Date.now
        #expect(!usage.mayRetry(.history, now: now + 50))
        #expect(usage.mayRetry(.history, now: now + 60))
        #expect(usage.mayRetry(.launch, now: now))
    }

    @Test("Ein vergangener Countdown gilt als leer, der heutige nicht") func pastCountdown() throws {
        for (offset, empty) in [(-86400.0, true), (0, false), (86400, false)] {
            let countdown = Countdown(text: "", date: .now + offset)
            UserDefaults.standard.set(try JSONEncoder().encode(countdown), forKey: "countdown")
            #expect(Usage().isEmpty(.countdown) == empty)
        }
    }

    @Test("Ohne Termin oder Erlaubnis ist die Terminseite leer, ungeladen nicht") func noAppointment() {
        let usage = Usage()
        #expect(!usage.isEmpty(.appointment))
        usage.calendarDenied = true
        #expect(usage.isEmpty(.appointment))
        usage.appointments = []
        #expect(usage.isEmpty(.appointment))
        usage.appointments = [Appointment(title: "A", start: .now + 600, end: .now + 1200)]
        #expect(!usage.isEmpty(.appointment))
    }

    // MARK: Seitenauswahl

    @Test("Die Auswahl überdauert den Neustart, eine Seite bleibt immer übrig") func selection() {
        let usage = Usage()
        usage.page = .moon
        usage.show(.moon, false)
        #expect(usage.page == .iss)
        #expect(Usage().page == .iss)
        #expect(Usage().hidden == [.moon])
        for page in Page.allCases { usage.show(page, false) }
        #expect(usage.shownPages == [.countdown])
        #expect(usage.page == .countdown)
    }

    // MARK: Abfragen ohne Standort

    @Test("Raketenstarts: alle 15 Minuten, nach einem Fehler erst nach fünf") func launchRequests() async {
        let usage = Usage(), now = Date.now
        usage.refreshLaunches(now: now)
        #expect(await eventually { usage.launchesFailed })
        #expect(usage.isEmpty(.launch))
        // Kurz warten, sonst wäre eine unerlaubte Abfrage noch gar nicht angekommen.
        usage.refreshLaunches(now: now + 290)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(FakeServices.count("thespacedevs") == 1)
        FakeServices.replies = ["thespacedevs": #"{"results":[]}"#]
        usage.refreshLaunches(now: now + 300)
        #expect(await eventually { usage.launches != nil })
        #expect(!usage.launchesFailed)
        #expect(usage.isEmpty(.launch))
        #expect(FakeServices.count("thespacedevs") == 2)
        usage.refreshLaunches(now: now + 300 + 890)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(FakeServices.count("thespacedevs") == 2)
        usage.refreshLaunches(now: now + 300 + 900)
        #expect(await eventually { FakeServices.count("thespacedevs") == 3 })
    }

    @Test("Das Ereignis lädt einmal am Tag, nach einem Fehler erneut") func eventRequests() async {
        let usage = Usage()
        usage.refreshEvent()
        #expect(await eventually { usage.eventFailed })
        #expect(usage.isEmpty(.history))
        FakeServices.replies = ["wikipedia": event]
        usage.refreshEvent()
        usage.refreshEvent()
        #expect(await eventually { usage.event != nil })
        usage.refreshEvent()
        #expect(!usage.isEmpty(.history))
        #expect(FakeServices.count("wikipedia") == 2)
    }

    // MARK: Abfragen mit Standort

    @Test("Ein Ausfall leert die Seite und wird sofort wieder fällig, die Sonne hängt am Wetter") func outage() async {
        let location = LocationInfo()
        #expect(!location.isEmpty(.weather))
        FakeServices.replies = ["open-meteo": forecast]
        await load([.weather], into: location)
        #expect(!location.isEmpty(.weather))
        #expect(!location.isDue(.weather))
        FakeServices.replies = [:]
        await load([.weather], into: location)
        #expect(await eventually { location.weather == nil })
        #expect(location.isEmpty(.weather))
        #expect(location.isEmpty(.sun))
        #expect(location.missing(.weather) == "Daten nicht erreichbar")
        #expect(location.isDue(.weather))
    }

    @Test("Kein Flugzeug und kein kommender ISS-Überflug gelten als leer") func nothingToSee() async {
        let location = LocationInfo()
        FakeServices.replies = ["adsb.lol": #"{"ac":[]}"#, "g7vrd": #"{"passes":[]}"#]
        await load([.flight, .iss], into: location)
        #expect(location.flight?.text == Flight.nobody)
        #expect(location.isEmpty(.flight))
        #expect(location.isEmpty(.iss))
        #expect(!location.isEmpty(.moon))
    }

    @Test("Abstand der Abfragen und Verfall alter Daten") func ageLimits() async {
        let location = LocationInfo()
        FakeServices.replies = ["open-meteo": forecast, "adsb.lol": #"{"ac":[]}"#]
        await load([.weather, .flight], into: location)
        let now = Date.now
        #expect(!location.isDue(.flight, now: now + 50))
        #expect(location.isDue(.flight, now: now + 60))
        #expect(!location.isDue(.weather, now: now + 890))
        #expect(location.isDue(.weather, now: now + 900))
        location.discardOld(now: now + 140)
        #expect(location.flight != nil)
        location.discardOld(now: now + 160)
        #expect(location.flight == nil)
        #expect(location.weather != nil)
        location.discardOld(now: now + 3610)
        #expect(location.weather == nil)
    }

    @Test("Ohne Standort sind die Seiten leer, bis er wieder da ist") func noLocation() async {
        let location = LocationInfo()
        location.locationManager(CLLocationManager(), didFailWithError: CLError(.locationUnknown))
        #expect(location.isEmpty(.weather))
        #expect(location.missing(.weather) == "Standort nicht verfügbar")
        FakeServices.replies = ["open-meteo": forecast]
        await load([.weather], into: location)
        #expect(!location.isEmpty(.weather))
    }

    @Test("Ist der Standort verboten, führt die Seite zu den Einstellungen, bis er erlaubt wird") func denied() async {
        let location = LocationInfo(), manager = FakeManager()
        location.manager = manager
        location.refresh(.weather)
        for page in [Page.weather, .sun, .flight, .air, .iss, .moon] { #expect(location.needsPermission(page)) }
        #expect(!location.needsPermission(.clock))
        #expect(location.missing(.weather) == "Standort nicht erlaubt")
        manager.status = .authorizedAlways
        location.locationManagerDidChangeAuthorization(manager)
        #expect(manager.asked == 1)
        await load([.weather], into: location)
        #expect(!location.needsPermission(.weather))
    }
}

/// Fragt nicht nach dem echten Standort.
private final class FakeManager: CLLocationManager {
    var status = CLAuthorizationStatus.denied
    var asked = 0
    override var authorizationStatus: CLAuthorizationStatus { status }
    override func requestLocation() { asked += 1 }
}

private extension LocationInfo {
    func isLoaded(_ page: Page) -> Bool {
        switch page {
        case .flight: flight != nil
        case .weather: weather != nil
        case .air: air != nil
        case .iss: sightings != nil
        default: true
        }
    }
}
