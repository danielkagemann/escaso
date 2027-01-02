// Die Oberfläche: Seiten, ihr Zustand und das Overlay selbst.

import SwiftUI

/// Die Seiten in der Reihenfolge, in der man sie durchblättert. Der Text ist zugleich Titel und gespeicherte Auswahl.
enum Page: String, CaseIterable {
    case clock = "Uhrzeit"
    case appointment = "Nächster Termin"
    case limits = "Claude-Limit verbraucht"
    case tokens = "Claude-Tokens heute"
    case flight = "Nächster Flug"
    case weather = "Wetter"
    case air = "Luft und Pollen"
    case sun = "Sonne"
    case moon = "Mond"
    case iss = "ISS sichtbar"
    case launch = "Raketenstart"
    case history = "An diesem Tag"
    case countdown = "Countdown"

    /// Die nächste oder vorige nicht ausgeblendete Seite; am Ende geht es auf der anderen Seite weiter.
    func next(hidden: Set<Page>, backwards: Bool = false) -> Page {
        let pages = backwards ? Page.allCases.reversed() : Page.allCases
        let index = pages.firstIndex(of: self)!
        return (pages[(index + 1)...] + pages[...index]).first { !hidden.contains($0) } ?? self
    }
}

/// Das Aussehen des Overlays. Der Text ist zugleich Menüpunkt und gespeicherte Auswahl.
enum Look: String, CaseIterable {
    case dark = "Dunkel"
    case light = "Hell"
    case glass = "Glas"
}

/// Zustand der Oberfläche und alle Daten, die keinen Standort brauchen.
// Kein @State: das ist im aktuellen SDK ein Makro, dessen Plugin nur mit Xcode kommt.
@MainActor final class Usage: ObservableObject {
    /// Die letzten sieben Tage, heute zuletzt.
    @Published var tokenWeek: [Tokens]?
    var tokens: Tokens? { tokenWeek?.last }
    let tokenLog = TokenLog()
    @Published var limits: Limits?
    /// Warum Limits oder Tokens fehlen; nil, solange sie noch laden.
    @Published var limitsProblem: LimitsProblem?
    @Published var tokensMissing = false
    @Published private(set) var event: HistoryEvent?
    @Published private(set) var eventFailed = false
    /// Der Tag, für den das Ereignis geladen ist oder gerade lädt.
    private var eventDay: Date?
    // Diese Einstellungen überdauern den Neustart.
    @Published var page = Page(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .clock {
        didSet { UserDefaults.standard.set(page.rawValue, forKey: "page") }
    }
    @Published var auto = UserDefaults.standard.bool(forKey: "auto") {
        didSet { UserDefaults.standard.set(auto, forKey: "auto") }
    }
    @Published var look = Look(rawValue: UserDefaults.standard.string(forKey: "look") ?? "") ?? .dark {
        didSet { UserDefaults.standard.set(look.rawValue, forKey: "look") }
    }
    /// Wie viele Sekunden AUTO auf einer Seite bleibt.
    static let autoSpeeds = [5, 8, 30]
    @Published var autoSeconds = autoSpeeds.first { $0 == UserDefaults.standard.integer(forKey: "autoSeconds") } ?? 8 {
        didSet { UserDefaults.standard.set(autoSeconds, forKey: "autoSeconds") }
    }

    @Published private(set) var countdown = UserDefaults.standard.data(forKey: "countdown").flatMap { try? JSONDecoder().decode(Countdown.self, from: $0) } {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(countdown), forKey: "countdown") }
    }

    /// Fragt nach Text und Tag und zeigt danach die Seite, auch wenn sie abgewählt war.
    func editCountdown() {
        guard let new = askForCountdown(countdown) else { return }
        countdown = new
        show(.countdown, true)
        auto = false
        catStart = nil
        page = .countdown
    }

    /// Ob die Katze vorbeikommt; anfangs an.
    @Published var catEnabled = UserDefaults.standard.object(forKey: "cat") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(catEnabled, forKey: "cat")
            if !catEnabled { catStart = nil }
        }
    }

    /// Im Rechtsklick-Menü abgewählte Seiten. Gespeichert werden sie statt der gewählten, damit neue Seiten von selbst erscheinen.
    @Published private(set) var hidden = Set((UserDefaults.standard.stringArray(forKey: "hidden") ?? []).compactMap(Page.init)) {
        didSet { UserDefaults.standard.set(hidden.map(\.rawValue), forKey: "hidden") }
    }

    var shownPages: [Page] { Page.allCases.filter { !hidden.contains($0) } }

    /// Falsch, solange das Overlay nicht zu sehen ist, etwa bei ausgeschaltetem Bildschirm. Dann ruhen alle Abfragen.
    @Published var visible = true

    /// Lädt höchstens einmal am Tag; nach einem Fehler versucht es der nächste Aufruf erneut.
    func refreshEvent() {
        let today = Calendar.current.startOfDay(for: .now)
        guard eventDay != today else { return }
        eventDay = today
        event = nil
        // Eigene Aufgabe, damit AUTO den Download beim Weiterblättern nicht abbricht.
        Task {
            do {
                event = try await historyEvent(on: today)
                eventFailed = false
            } catch {
                eventFailed = true
                eventDay = nil
            }
        }
    }

    @Published private(set) var launches: LaunchReply?
    @Published private(set) var launchesFailed = false
    /// Ab wann wieder gefragt werden darf.
    private var launchesDue = Date.distantPast

    /// Alle 15 Minuten, weil sich Starts oft kurzfristig verschieben. Der Dienst erlaubt 15 Abfragen pro Stunde,
    /// deshalb wartet auch ein neuer Versuch nach einem Fehler fünf Minuten.
    func refreshLaunches(now: Date = .now) {
        guard launchesDue <= now else { return }
        launchesDue = now + 895
        // Eigene Aufgabe wie beim Ereignis.
        Task {
            do {
                launches = try await fetch(LaunchReply.self, from: launchURL)
                launchesFailed = false
            } catch {
                launches = nil
                launchesFailed = true
                launchesDue = now + 295
            }
        }
    }

    /// nil, solange sie noch laden oder der Kalender nicht erlaubt ist.
    @Published var appointments: [Appointment]?
    @Published var calendarDenied = false
    private var loadingAppointments = false

    func refreshAppointments() {
        // Solange macOS um Erlaubnis fragt, nicht noch einmal fragen.
        guard !loadingAppointments else { return }
        loadingAppointments = true
        Task {
            appointments = await loadAppointments()
            calendarDenied = appointments == nil
            loadingAppointments = false
        }
    }

    /// Wie bei LocationInfo: ob feststeht, dass die Seite nichts zu zeigen hat.
    func isEmpty(_ page: Page) -> Bool {
        switch page {
        case .appointment: appointments.map { nextAppointment($0, now: .now) == nil } ?? calendarDenied
        case .limits: limits == nil
        case .tokens: tokens == nil
        case .launch: launches.map { $0.next(after: .now) == nil } ?? launchesFailed
        case .history: event == nil && eventFailed
        case .countdown: countdown.map { days(from: .now, to: $0.date) < 0 } ?? true
        default: false
        }
    }

    private var lastRetry: [Page: Date] = [:]

    /// Übersprungene Seiten fragen höchstens einmal pro Minute nach, auch wenn AUTO nur wenige Seiten zeigt.
    func mayRetry(_ page: Page, now: Date = .now) -> Bool {
        guard now.timeIntervalSince(lastRetry[page] ?? .distantPast) > 55 else { return false }
        lastRetry[page] = now
        return true
    }

    /// Beginn des laufenden Katzenbesuchs.
    @Published var catStart: Date?

    func nextPage(backwards: Bool = false) { page = page.next(hidden: hidden, backwards: backwards) }

    func show(_ page: Page, _ shown: Bool) {
        // Eine Seite muss übrig bleiben.
        if !shown, shownPages == [page] { return }
        if shown { hidden.remove(page) } else { hidden.insert(page) }
        if hidden.contains(self.page) { nextPage() }
    }
}

/// Das ganze Overlay als Karte: links das Bild der Seite, dann ihre drei Textzeilen, rechts Blättern, AUTO und die Seitenmarken.
struct OverlayView: View {
    @ObservedObject var usage: Usage
    @ObservedObject var location: LocationInfo
    var onHide: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemScheme

    static let size = CGSize(width: 340, height: 64)
    private static let panelWidth = 72.0

    var body: some View {
        Group {
            if let start = usage.catStart {
                // Ein Klick schickt sie wieder weg.
                WalkingCat(start: start).padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect).onTapGesture { usage.catStart = nil }
            } else {
                HStack(spacing: 0) {
                    // Übereinander, damit beim Überblenden alte und neue Seite am selben Platz liegen.
                    ZStack { pageRow.id(usage.page).transition(.opacity) }
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: usage.page)
                    navigation
                }
                .overlay(alignment: .trailing) { pageMarks.padding(.vertical, 7).padding(.trailing, 3) }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(Color.ink)
        .background { background }
        .overlay { if usage.look == .dark { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.ink.opacity(0.25)) } }
        // Glas richtet sich nach dem Erscheinungsbild von macOS.
        .environment(\.colorScheme, usage.look == .dark ? .dark : usage.look == .light ? .light : systemScheme)
        .contentShape(.rect)
        .contextMenu {
            ForEach(Page.allCases, id: \.self) { page in
                Toggle(page.rawValue, isOn: Binding { !usage.hidden.contains(page) } set: { usage.show(page, $0) })
                    .disabled(usage.shownPages == [page])
            }
            Divider()
            Picker("Aussehen", selection: $usage.look) {
                ForEach(Look.allCases, id: \.self) { Text($0.rawValue) }
            }
            Picker("AUTO-Tempo", selection: $usage.autoSeconds) {
                ForEach(Usage.autoSpeeds, id: \.self) { Text("\($0) Sekunden") }
            }
            Button("Countdown einstellen …") { usage.editCountdown() }
            Toggle("Katze", isOn: $usage.catEnabled)
            Button("Ausblenden (⌃⌥E)", action: onHide)
            Button("Beenden") { NSApp.terminate(nil) }
        }
        // Jede Aufgabe startet neu, wenn das Overlay wieder zu sehen ist, und aktualisiert dann sofort.
        .task(id: "\(usage.page) \(usage.visible)") {
            while usage.visible, !Task.isCancelled {
                refresh(usage.page)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task(id: "\(usage.auto) \(usage.autoSeconds) \(usage.visible)") {
            while usage.auto, usage.visible {
                // Bricht ab, sobald sich auto, das Tempo oder die Sichtbarkeit ändert.
                guard (try? await Task.sleep(for: .seconds(usage.autoSeconds))) != nil else { return }
                advance()
            }
        }
        .task(id: "\(usage.visible) \(usage.catEnabled)") {
            while usage.visible, usage.catEnabled {
                guard (try? await Task.sleep(for: .seconds(300))) != nil else { return }
                usage.catStart = .now
            }
        }
        .task(id: usage.catStart) {
            guard usage.catStart != nil, (try? await Task.sleep(for: .seconds(Double(WalkingCat.end) * WalkingCat.frame))) != nil else { return }
            usage.catStart = nil
        }
        .task(id: "\(usage.visible) \(usage.hidden.contains(.tokens))") {
            while usage.visible, !usage.hidden.contains(.tokens), !Task.isCancelled {
                usage.tokenWeek = await Task.detached(priority: .utility) { [log = usage.tokenLog] in await log.week() }.value
                usage.tokensMissing = usage.tokens == nil
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task(id: "\(usage.visible) \(usage.hidden.contains(.limits))") {
            while usage.visible, !usage.hidden.contains(.limits), !Task.isCancelled {
                switch await Task.detached(priority: .utility, operation: { claudeLimits() }).value {
                case .success(let limits): (usage.limits, usage.limitsProblem) = (limits, nil)
                case .failure(let problem): (usage.limits, usage.limitsProblem) = (nil, problem)
                }
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    /// Limits und Tokens laden unabhängig von der gezeigten Seite, Uhr und Countdown brauchen nichts.
    private func refresh(_ page: Page) {
        switch page {
        case .clock, .limits, .tokens, .countdown: break
        case .appointment: usage.refreshAppointments()
        case .launch: usage.refreshLaunches()
        case .history: usage.refreshEvent()
        case .flight, .weather, .air, .sun, .moon, .iss: location.refresh(page)
        }
    }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        if usage.look == .dark {
            shape.fill(.black.opacity(0.85))
        } else if #available(macOS 26, *) {
            // Hell bekommt einen weißen Schleier, damit die Schrift über jedem Fenster lesbar bleibt.
            // Glas bleibt bei hellem Erscheinungsbild ohne Zutat: Der Kontrast liegt gemessen auch über Schwarz noch bei 7:1.
            // .clear wäre durchsichtiger, kommt dort aber nur auf 3:1. Weiße Schrift über einem weißen Fenster braucht dagegen Abdunklung.
            let veil: Color = usage.look == .light ? .white.opacity(0.4) : systemScheme == .dark ? .black.opacity(0.6) : .clear
            shape.fill(veil).glassEffect(.regular, in: shape)
        } else {
            // Vor macOS 26 gibt es kein Glas, dort ersetzt es der übliche durchscheinende Hintergrund.
            shape.fill(usage.look == .light ? .regularMaterial : .thinMaterial)
        }
    }

    /// AUTO: weiter zur nächsten Seite, die etwas zu zeigen hat. Übersprungene laden im Hintergrund neu und kommen so von selbst zurück.
    func advance() {
        var page = usage.page
        for _ in usage.shownPages {
            page = page.next(hidden: usage.hidden)
            guard usage.isEmpty(page) || location.isEmpty(page) else { break }
            if usage.mayRetry(page) { refresh(page) }
        }
        usage.page = page
    }

    // MARK: Navigation

    private var navigation: some View {
        HStack(spacing: 0) {
            // Erscheint erst ab 80 %, damit die Warnung auf jeder Seite auffällt. Der höhere der beiden Werte zählt.
            if usage.page != .limits, !usage.hidden.contains(.limits), let limits = usage.limits,
               let color = Limits.warning(max(limits.session, limits.week)) {
                Button { browse { usage.page = .limits } } label: {
                    Text(percent(max(limits.session, limits.week))).font(.system(size: 10.5, weight: .bold)).monospacedDigit()
                        .foregroundStyle(Color.onBadge)
                        .padding(.horizontal, 5).frame(height: 18)
                        .background(color, in: .capsule)
                }
                .buttonStyle(.plain)
                .help(Page.limits.rawValue)
                .accessibilityLabel("\(Page.limits.rawValue): \(percent(max(limits.session, limits.week)))")
                .padding(.leading, 6)
            }
            VStack(spacing: 0) {
                navigationButton("Vorherige Seite", Image(systemName: "chevron.up")) { browse { usage.nextPage(backwards: true) } }
                navigationButton("Automatisch wechseln", Text("AUTO").font(.system(size: 8.5, weight: .heavy))) { usage.auto.toggle() }
                    .foregroundStyle(usage.auto ? Color.accent : Color.ink.opacity(0.75))
                    .accessibilityAddTraits(usage.auto ? .isSelected : [])
                navigationButton("Nächste Seite", Image(systemName: "chevron.down")) { browse { usage.nextPage() } }
            }
            .padding(.vertical, 2).padding(.trailing, 7)
        }
    }

    /// Eine Marke pro gewählter Seite, die aktuelle leuchtet; grün, solange AUTO läuft.
    private var pageMarks: some View {
        VStack(spacing: 1.5) {
            ForEach(usage.shownPages, id: \.self) { page in
                Capsule().fill(page != usage.page ? Color.ink.opacity(0.2) : usage.auto ? .accent : Color.ink).frame(width: 2)
            }
        }
        .accessibilityHidden(true)
    }

    /// Wer selbst blättert, beendet AUTO und schickt die Katze weg.
    private func browse(_ action: () -> Void) {
        usage.auto = false
        usage.catStart = nil
        action()
    }

    private func navigationButton(_ name: String, _ label: some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label.font(.system(size: 11, weight: .semibold)).frame(width: 30).frame(maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    // MARK: Seiteninhalt

    /// Bild und Text. Nur Seiten mit Sekunden zeichnen sich jede Sekunde neu.
    private var pageRow: some View {
        let seconds = [.clock, .iss, .launch].contains(usage.page)
        return TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: seconds ? 1 : 60)) { context in
            HStack(spacing: 11) {
                picture(now: context.date)
                content(now: context.date).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Bild der Seite oder ihre wichtigste Zahl. Ein Klick öffnet das Seitenmenü.
    private func picture(now: Date) -> some View {
        let number = number(now: now)
        return ZStack {
            if let number {
                VStack(spacing: 0) {
                    Text(number.value).font(.system(size: usage.page == .history ? 20 : 26, weight: .bold)).monospacedDigit()
                        .foregroundStyle(usage.page == .countdown ? Color.rose : Color.ink)
                    small(number.unit).fontWeight(.semibold)
                }
                .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 4)
            } else {
                symbol(now: now).font(.system(size: 30))
            }
        }
        .frame(width: Self.panelWidth).frame(maxHeight: .infinity)
        .accessibilityHidden(true)
        // Das Menü liegt unsichtbar darüber, weil es als eigene Beschriftung nur Text und Bilder zeichnet.
        .overlay {
            Menu {
                ForEach(usage.shownPages, id: \.self) { page in
                    // Toggle statt Button, weil er die aktuelle Seite mit einem Haken zeigt.
                    Toggle(page.rawValue, isOn: Binding { usage.page == page } set: { _ in browse { usage.page = page } })
                }
            } label: {
                Color.clear.frame(width: Self.panelWidth).frame(maxHeight: .infinity).contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("\(usage.page.rawValue) – Seite wählen")
            .accessibilityLabel("Seite wählen")
            .accessibilityValue([usage.page.rawValue, number?.value, number?.unit].compactMap { $0 }.joined(separator: " "))
        }
    }

    private func number(now: Date) -> (value: String, unit: String)? {
        switch usage.page {
        case .clock:
            return (now.formatted(style.day()).filter(\.isNumber), now.formatted(style.weekday(.short)).uppercased().filter(\.isLetter))
        case .appointment: return appointment(now: now)?.minutes(now: now).map { ("\($0)", "Min") }
        case .history: return usage.event?.yearText.map { ($0, "Wikipedia") }
        case .countdown:
            guard let left = usage.countdown.map({ days(from: now, to: $0.date) }), left > 0 else { return nil }
            return ("\(left)", left == 1 ? "Tag" : "Tage")
        default: return nil
        }
    }

    @ViewBuilder private func symbol(now: Date) -> some View {
        switch usage.page {
        case .clock: EmptyView() // zeigt immer den Tag
        case .appointment: Image(systemName: "calendar.badge.clock").foregroundStyle(Color.accent.gradient)
        case .limits:
            if let limits = usage.limits { LimitRings(session: limits.session, week: limits.week) }
            else { Image(systemName: "gauge.medium") }
        case .tokens:
            if let week = usage.tokenWeek { WeekBars(values: week.map(\.total), today: now) }
            else { Image(systemName: "sparkles").foregroundStyle(Color.warning.gradient) }
        case .flight: Radar(plane: location.flight?.position)
        case .weather:
            let current = location.weather?.current
            Image(systemName: current.map { Weather.symbol(code: $0.weather_code, day: $0.is_day == 1) } ?? "cloud.fill").symbolRenderingMode(.multicolor)
                // Die Wolken sind immer weiß und wären auf hellem Grund sonst unsichtbar.
                .shadow(color: .black.opacity(usage.look == .dark ? 0 : 0.6), radius: 1)
        case .air:
            VStack(spacing: 4) {
                Image(systemName: "leaf.fill").font(.system(size: 24)).foregroundStyle((location.air?.color ?? .gray).gradient)
                if let index = location.air?.current.european_aqi { AirScale(index: index) }
            }
        case .sun:
            if let weather = location.weather { DayArc(progress: weather.dayProgress(now: now)) }
            else { Image(systemName: "sun.horizon.fill").symbolRenderingMode(.multicolor) }
        case .moon: MoonSymbol(angle: moonPhase(now).angle)
        case .iss: AstronautSymbol()
        case .launch: RocketSymbol()
        case .history: Image(systemName: "book.closed.fill")
        case .countdown: Image(systemName: "calendar").foregroundStyle(Color.rose.gradient)
        }
    }

    /// Uhr, Limits und Geschichte haben eine eigene Darstellung, alle anderen Seiten Titel, Hauptzeile und Detailzeile.
    @ViewBuilder private func content(now: Date) -> some View {
        if usage.page == .clock {
            VStack(alignment: .leading, spacing: 4) {
                MatrixClock(text: now.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))).frame(maxHeight: 35)
                small("\(now.formatted(style.month(.wide))) · Kalenderwoche \(calendarWeek(now))")
            }
        } else if usage.page == .limits, let limits = usage.limits {
            VStack(alignment: .leading, spacing: 5) {
                limitRow("Jetzt", limits.session, .accent, reset: limits.sessionText(now: now))
                limitRow("Woche", limits.week, LimitRings.weekColor, reset: limits.weekReset)
            }
        } else if usage.page == .history, let event = usage.event {
            // Der Text selbst ist der Link, denn die Lizenz verlangt die Quelle.
            Link(destination: event.url) {
                // Die Marke steht daneben, damit ein langer Text sie nicht abschneidet.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(event.text).font(.system(size: 12, weight: .medium)).lineLimit(3).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                    linkMark.accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(.rect)
            }
            .help(event.text)
        } else if let url = webPage(now: now) {
            Link(destination: url) { lines(now: now).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(.rect) }
        } else {
            lines(now: now)
        }
    }

    /// Zeigt, dass ein Klick auf den Text eine Webseite öffnet.
    private var linkMark: Text {
        Text(Image(systemName: "arrow.up.right.square")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.accent)
    }

    /// Die Webseite zum gezeigten Flug oder Start.
    private func webPage(now: Date) -> URL? {
        switch usage.page {
        case .flight: location.flight?.url
        case .launch: usage.launches?.next(after: now)?.url
        default: nil
        }
    }

    private func lines(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                small(title(now: now)).help(title(now: now))
                if webPage(now: now) != nil { linkMark.accessibilityHidden(true) }
            }
            Text(value(now: now)).font(.system(size: 16, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            details(now: now).font(.system(size: 10.5)).foregroundStyle(Color.ink.opacity(0.75)).monospacedDigit().lineLimit(1)
        }
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: german) }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5)).foregroundStyle(Color.ink.opacity(0.75)).lineLimit(1)
    }

    private func percent(_ value: Double) -> String { "\(Int(value.rounded())) %" }

    /// Der Farbpunkt gehört zum Ring gleicher Farbe im Bild.
    private func limitRow(_ name: String, _ value: Double, _ color: Color, reset: String?) -> some View {
        let warning = Limits.warning(value)
        return HStack(spacing: 6) {
            Circle().fill(warning ?? color).frame(width: 7, height: 7)
            Text(name).frame(width: 43, alignment: .leading)
            Text(percent(value)).monospacedDigit().foregroundStyle(warning ?? Color.ink).fixedSize().frame(width: 42, alignment: .leading)
            if let reset { small(reset).monospacedDigit() }
        }
        .font(.system(size: 13, weight: .semibold))
        .accessibilityElement(children: .combine)
    }

    /// Die kleine erste Zeile.
    private func title(now: Date) -> String {
        let extra: String? = switch usage.page {
        case .appointment: appointment(now: now)?.status(now: now)
        case .weather: location.weather?.feel
        case .air: location.air?.uv
        case .launch: usage.launches?.next(after: now)?.rocket.configuration.name
        default: nil
        }
        return switch usage.page {
        case .flight: location.flight?.title ?? usage.page.rawValue
        case .sun: location.weather?.nextSunEvent(now: now)?.name ?? usage.page.rawValue
        default: [usage.page.rawValue, extra].compactMap { $0 }.joined(separator: " · ")
        }
    }

    /// Die Hauptzeile.
    private func value(now: Date) -> String {
        switch usage.page {
        case .clock: "" // zeichnet sich selbst
        case .appointment: appointment(now: now)?.title ?? (usage.calendarDenied ? "Kalender nicht erlaubt" : usage.appointments == nil ? "–" : "Kein Termin")
        case .limits: usage.limitsProblem?.rawValue ?? "–" // Mit Daten zeigt die Seite beide Werte.
        case .tokens: usage.tokens.map { "↑ \(short($0.input))  ↓ \(short($0.output))" } ?? (usage.tokensMissing ? "Keine Claude-Logs" : "–")
        case .flight: location.flight?.text ?? location.missing(.flight)
        case .weather: location.weather?.summary(now: now) ?? location.missing(.weather)
        case .air: location.air?.quality ?? location.missing(.air)
        case .sun: location.weather?.nextSunEvent(now: now).map {
            "\(clockText($0.date)) · in \(durationText($0.date.timeIntervalSince(now)))"
        } ?? location.missing(.weather)
        case .moon: moonPhase(now).text
        case .iss: issText(now: now)
        case .launch:
            if let launches = usage.launches { launches.next(after: now)?.countdown(now: now) ?? "Kein Termin bekannt" }
            else { usage.launchesFailed ? "Daten nicht erreichbar" : "–" }
        case .history: usage.eventFailed ? "Daten nicht erreichbar" : "–"
        case .countdown: usage.countdown?.headline(now: now) ?? "Noch nichts eingestellt"
        }
    }

    /// Die kleine dritte Zeile; ohne Daten bleibt sie weg.
    @ViewBuilder private func details(now: Date) -> some View {
        let calendar = usage.page == .appointment && usage.calendarDenied
        if calendar || location.needsPermission(usage.page) {
            Link(destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(calendar ? "Calendars" : "LocationServices")")!) {
                Text("In den Einstellungen erlauben …").underline()
            }
        } else {
            switch usage.page {
            case .appointment where usage.appointments != nil:
                let text = appointment(now: now)?.details(now: now) ?? "in den nächsten 7 Tagen"
                Text(text).help(text)
            case .tokens: if let text = busiestDay(usage.tokenWeek ?? [], today: now) { Text(text) }
            case .flight where location.flight?.details.isEmpty == false: Text(location.flight!.details).help(location.flight!.details)
            case .weather where location.weather != nil:
                openMeteo(location.weather!.range.map { "\($0) · " } ?? "Daten: ")
            case .air where location.air != nil: openMeteo("\(location.air!.pollen) · ")
            case .sun where location.weather != nil: openMeteo("Daten: ")
            case .moon: Text(moonriseText)
            case .iss where nextSighting(now: now) != nil:
                let next = nextSighting(now: now)!
                Text("\(compass(next.from)) → \(compass(next.to)) · bis \(Int(next.elevation.rounded()))° hoch")
            case .iss where location.sightings != nil: Text("in den nächsten 3 Tagen")
            case .launch where usage.launches?.next(after: now) != nil:
                let text = usage.launches!.next(after: now)!.details
                Text(text).help(text)
            case .countdown:
                if let date = usage.countdown?.date { Text(date.formatted(style.weekday(.wide).day().month(.wide).year())) }
                else { Button { usage.editCountdown() } label: { Text("Text und Datum wählen …").underline() }.buttonStyle(.plain) }
            default: EmptyView()
            }
        }
    }

    /// Den Link verlangt die Lizenz von Open-Meteo überall, wo ihre Daten erscheinen. Deshalb kürzt Platzmangel nur den Text davor.
    private func openMeteo(_ text: String) -> some View {
        HStack(spacing: 0) {
            Text(text).help(text)
            Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).fixedSize()
        }
    }

    // MARK: Texte

    private func appointment(now: Date) -> Appointment? { nextAppointment(usage.appointments ?? [], now: now) }

    private var moonriseText: String {
        guard let here = location.here else { return location.missing(.moon) }
        guard let rise = nextMoonrise(after: .now, at: here) else { return "Heute kein Aufgang" }
        return "Aufgang \(dayText(rise, now: .now))"
    }

    private func nextSighting(now: Date) -> Sighting? {
        location.sightings?.first { $0.end > now }
    }

    private func issText(now: Date) -> String {
        guard location.sightings != nil else { return location.missing(.iss) }
        guard let next = nextSighting(now: now) else { return "Kein Überflug" }
        if next.start <= now { return "Jetzt!" }
        if Calendar.current.isDate(next.start, inSameDayAs: now) {
            return "\(clockText(next.start)) · in \(durationText(next.start.timeIntervalSince(now)))"
        }
        return dayText(next.start, now: now)
    }
}
