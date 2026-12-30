// Die Oberfläche: Seiten, ihr Zustand und das Overlay selbst.

import SwiftUI

/// Die Seiten in der Reihenfolge, in der man sie durchblättert. Der Text ist zugleich Titel und gespeicherte Auswahl.
enum Page: String, CaseIterable {
    case clock = "Uhrzeit"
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

    /// Wie bei LocationInfo: ob feststeht, dass die Seite nichts zu zeigen hat.
    func isEmpty(_ page: Page) -> Bool {
        switch page {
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

/// Das ganze Overlay: oben AUTO und die Pfeile, darunter die gewählte Seite.
struct OverlayView: View {
    @ObservedObject var usage: Usage
    @ObservedObject var location: LocationInfo
    var onResize: (CGSize) -> Void = { _ in }
    var onHide: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            navigation.padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 6)
            Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
            // Übereinander, damit beim Überblenden alte und neue Seite am selben Platz liegen.
            ZStack {
                if let start = usage.catStart {
                    // Ein Klick schickt sie wieder weg.
                    WalkingCat(start: start).contentShape(.rect).onTapGesture { usage.catStart = nil }
                } else {
                    // Ohne fixedSize würde die feste Höhe die Hauptzeile mancher Seiten verkleinern.
                    content.fixedSize(horizontal: false, vertical: true).id(usage.page).transition(.opacity)
                }
            }
            // Für alle Seiten gleich, damit das Fenster nicht springt. Die Uhr und drei Zeilen Geschichte passen gerade hinein.
            .frame(height: 76)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: usage.page)
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .frame(width: 340)
        .foregroundStyle(.white)
        .background(.black.opacity(0.85), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25)))
        .contentShape(.rect)
        .contextMenu {
            ForEach(Page.allCases, id: \.self) { page in
                Toggle(page.rawValue, isOn: Binding { !usage.hidden.contains(page) } set: { usage.show(page, $0) })
                    .disabled(usage.shownPages == [page])
            }
            Divider()
            Picker("AUTO-Tempo", selection: $usage.autoSeconds) {
                ForEach(Usage.autoSpeeds, id: \.self) { Text("\($0) Sekunden") }
            }
            Button("Countdown einstellen …") { usage.editCountdown() }
            Toggle("Katze", isOn: $usage.catEnabled)
            Button("Ausblenden (⌃⌥E)", action: onHide)
            Button("Beenden") { NSApp.terminate(nil) }
        }
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onResize($0) }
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
        case .launch: usage.refreshLaunches()
        case .history: usage.refreshEvent()
        case .flight, .weather, .air, .sun, .moon, .iss: location.refresh(page)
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

    // MARK: Kopfzeile

    private var navigation: some View {
        HStack(spacing: 0) {
            Button { usage.auto = true } label: {
                Text("AUTO").font(.system(size: 9, weight: .bold))
                    .opacity(usage.auto ? 1 : 0.5)
                    .frame(width: 34, height: 22, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Automatisch wechseln")
            .accessibilityLabel("Automatisch wechseln")
            .accessibilityAddTraits(usage.auto ? .isSelected : [])
            Spacer()
            // Erscheint erst ab 80 %, damit die Warnung auf jeder Seite auffällt. Der höhere der beiden Werte zählt.
            if !usage.hidden.contains(.limits), let limits = usage.limits, let color = Limits.warning(max(limits.session, limits.week)) {
                headerButton("gauge.medium", Page.limits.rawValue) { usage.page = .limits }.foregroundStyle(color)
            }
            headerButton("chevron.left", "Vorherige Seite") { usage.nextPage(backwards: true) }
            headerButton("chevron.right", "Nächste Seite") { usage.nextPage() }
            Menu {
                ForEach(usage.shownPages, id: \.self) { page in
                    // Toggle statt Button, weil er die aktuelle Seite mit einem Haken zeigt.
                    Toggle(page.rawValue, isOn: Binding { usage.page == page } set: { _ in browse { usage.page = page } })
                }
            } label: {
                headerSymbol("ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Seite wählen")
            .accessibilityLabel("Seite wählen")
        }
    }

    /// Wer selbst blättert, beendet AUTO und schickt die Katze weg.
    private func browse(_ action: () -> Void) {
        usage.auto = false
        usage.catStart = nil
        action()
    }

    private func headerSymbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 11, weight: .semibold))
            .frame(width: 28, height: 22)
            .contentShape(.rect)
    }

    private func headerButton(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button { browse(action) } label: { headerSymbol(symbol) }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    // MARK: Seiteninhalt

    /// Uhr, Limits und Geschichte haben eine eigene Darstellung, alle anderen Seiten Titel, Hauptzeile und Symbol.
    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            if usage.page == .clock {
                TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
                    VStack(alignment: .leading, spacing: 6) {
                        caption(context.date.formatted(style.weekday(.wide).day().month(.wide)))
                        MatrixClock(text: value(now: context.date))
                    }
                }
            } else if usage.page == .limits, let limits = usage.limits {
                caption(title)
                bar("Jetzt", limits.session)
                bar("Woche", limits.week)
            } else if usage.page == .history {
                caption(title)
                Text(value(now: .now)).font(.callout).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        caption(title)
                        TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
                            Text(value(now: context.date)).font(.title3.weight(.medium)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    Spacer(minLength: 0)
                    // Die Flugseite braucht die ganze Breite für lange Städtenamen.
                    if usage.page != .flight {
                        symbol.font(.system(size: 28)).frame(minWidth: 40).accessibilityHidden(true)
                    }
                }
            }
            details.font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            if usage.page == .weather, let curve = location.weather?.curve {
                HStack(spacing: 8) {
                    Curve(heights: curve.heights).accessibilityHidden(true)
                    caption(curve.end)
                }
                .frame(height: 24)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: german) }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
    }

    // Eigener Balken, weil macOS den ProgressView in nie aktiven Fenstern grau zeichnet.
    private func bar(_ name: String, _ percent: Double) -> some View {
        let warning = Limits.warning(percent)
        return HStack(spacing: 8) {
            Text(name).frame(width: 44, alignment: .leading)
            Capsule().fill(.white.opacity(0.15)).frame(height: 7).overlay(alignment: .leading) {
                GeometryReader { area in
                    // Mindestens so breit wie hoch, sonst wäre der Balken bei 0 % kein Kreis mehr.
                    Capsule().fill((warning ?? .mint).gradient).frame(width: max(7, area.size.width * min(1, percent / 100)))
                }
            }
            Text("\(Int(percent.rounded()))%").monospacedDigit().foregroundStyle(warning ?? .white)
                .frame(width: 38, alignment: .trailing)
        }
        .font(.callout.weight(.medium))
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch usage.page {
        case .flight: location.flight?.title ?? usage.page.rawValue
        case .sun: location.weather?.nextSunEvent(now: .now)?.name ?? usage.page.rawValue
        case .weather: [usage.page.rawValue, location.weather?.feel].compactMap { $0 }.joined(separator: " · ")
        case .launch: [usage.page.rawValue, usage.launches?.next(after: .now)?.rocket.configuration.name].compactMap { $0 }.joined(separator: " · ")
        case .history: [usage.page.rawValue, usage.event?.yearText].compactMap { $0 }.joined(separator: " · ")
        case .countdown: [usage.page.rawValue, usage.countdown?.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        case .air: [usage.page.rawValue, location.air?.uv].compactMap { $0 }.joined(separator: " · ")
        default: usage.page.rawValue
        }
    }

    /// Die große Hauptzeile.
    private func value(now: Date) -> String {
        switch usage.page {
        case .clock: now.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        case .limits: usage.limitsProblem?.rawValue ?? "–" // Mit Daten zeigt die Seite Balken.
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
        case .history: usage.event?.text ?? (usage.eventFailed ? "Daten nicht erreichbar" : "–")
        case .countdown: usage.countdown?.remaining(now: now) ?? "Noch nichts eingestellt"
        }
    }

    /// Die kleine dritte Zeile.
    @ViewBuilder private var details: some View {
        if location.needsPermission(usage.page) {
            Link(destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!) {
                Text("Standort in den Einstellungen erlauben …").underline()
            }
        } else {
            pageDetails
        }
    }

    @ViewBuilder private var pageDetails: some View {
        switch usage.page {
        case .clock, .tokens: EmptyView()
        case .limits:
            if let limits = usage.limits, !limits.resets(now: .now).isEmpty {
                TimelineView(.everyMinute) { Text(limits.resets(now: $0.date)) }
            }
        case .flight: if let details = location.flight?.details, !details.isEmpty { Text(details) }
        case .weather: if let weather = location.weather { openMeteoLink(weather.range.map { "\($0) · " } ?? "Daten: ") }
        case .air: if let air = location.air { openMeteoLink("\(air.pollen) · ") }
        case .sun: if location.weather != nil { openMeteoLink("Daten: ") }
        case .moon: Text(moonriseText)
        case .iss:
            if let next = nextSighting(now: .now) {
                Text("\(compass(next.from)) → \(compass(next.to)) · bis \(Int(next.elevation.rounded()))° hoch")
            }
        case .launch: if let next = usage.launches?.next(after: .now) { Text(next.details) }
        case .countdown:
            if let date = usage.countdown?.date { Text(date.formatted(style.weekday(.wide).day().month(.wide).year())) }
            else { Button { usage.editCountdown() } label: { Text("Text und Datum wählen …").underline() }.buttonStyle(.plain) }
        case .history: if usage.event != nil { Link("Quelle: Wikipedia", destination: URL(string: "https://de.wikipedia.org/")!) }
        }
    }

    /// Den Link verlangt die Lizenz von Open-Meteo überall, wo ihre Daten erscheinen.
    private func openMeteoLink(_ prefix: String) -> some View {
        Link("\(prefix)Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
    }

    @ViewBuilder private var symbol: some View {
        switch usage.page {
        case .clock, .limits, .flight, .history: EmptyView()
        case .tokens:
            if let week = usage.tokenWeek { WeekBars(values: week.map(\.total), today: .now) }
            else { Image(systemName: "sparkles").foregroundStyle(.orange.gradient) }
        case .weather:
            if let now = location.weather?.current {
                Image(systemName: Weather.symbol(code: now.weather_code, day: now.is_day == 1)).symbolRenderingMode(.multicolor)
            }
        case .air: Image(systemName: "leaf.fill").foregroundStyle((location.air?.color ?? .gray).gradient)
        case .sun:
            if let next = location.weather?.nextSunEvent(now: .now) {
                Image(systemName: next.symbol).symbolRenderingMode(.multicolor)
            }
        case .moon: MoonSymbol(angle: moonPhase(.now).angle)
        case .iss: AstronautSymbol()
        case .launch: RocketSymbol()
        case .countdown: Image(systemName: "calendar").foregroundStyle(.pink.gradient)
        }
    }

    // MARK: Texte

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
        guard let next = nextSighting(now: now) else { return "3 Tage nicht sichtbar" }
        if next.start <= now { return "Jetzt!" }
        if Calendar.current.isDate(next.start, inSameDayAs: now) {
            return "\(clockText(next.start)) · in \(durationText(next.start.timeIntervalSince(now)))"
        }
        return dayText(next.start, now: now)
    }

    /// Große Zahlen kurz, etwa 93K. Englisch, weil Deutsch daraus "93.000" macht.
    private func short(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US")))
    }
}
