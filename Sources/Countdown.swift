// Der eigene Countdown: ein Text und ein Tag, eingestellt in einem kleinen Fenster. Beides bleibt auf dem Mac.

import AppKit

struct Countdown: Codable {
    let text: String
    let date: Date

    /// Der eigene Text. Solange noch Tage übrig sind, stehen sie links im Bild. Gezählt werden Tage, keine Stunden.
    func headline(now: Date) -> String {
        let name = text.isEmpty ? "Countdown" : text
        return switch days(from: now, to: date) {
        case ..<0: "\(name) · vorbei"
        case 0: "\(name) · heute"
        default: name
        }
    }
}

/// Fragt nach Text und Tag; nil, wenn abgebrochen wurde.
@MainActor func askForCountdown(_ current: Countdown?) -> Countdown? {
    let field = NSTextField(string: current?.text ?? "")
    field.placeholderString = "Zum Beispiel Urlaub"
    field.setAccessibilityLabel("Text")

    let picker = NSDatePicker()
    picker.datePickerStyle = .clockAndCalendar
    picker.datePickerElements = .yearMonthDay
    picker.locale = german
    picker.minDate = Calendar.current.startOfDay(for: .now)
    picker.dateValue = max(current?.date ?? .now, .now)
    picker.setAccessibilityLabel("Datum")

    let stack = NSStackView(views: [field, picker])
    stack.orientation = .vertical
    stack.spacing = 12
    field.widthAnchor.constraint(equalToConstant: 220).isActive = true
    stack.frame.size = stack.fittingSize

    let alert = NSAlert()
    alert.messageText = "Countdown"
    alert.informativeText = "Worauf wartest du, und wann ist es so weit?"
    alert.accessoryView = stack
    alert.addButton(withTitle: "Sichern")
    alert.addButton(withTitle: "Abbrechen").keyEquivalent = "\u{1b}"
    alert.window.initialFirstResponder = field

    // Das Overlay selbst ist nie aktiv, zum Tippen muss die App es aber sein. Danach bekommt die vorige App den Fokus zurück.
    let previous = NSWorkspace.shared.frontmostApplication
    NSApp.activate()
    let answer = alert.runModal()
    if let previous, previous != .current {
        NSApp.yieldActivation(to: previous)
        previous.activate(from: .current)
    }
    guard answer == .alertFirstButtonReturn else { return nil }
    // Mittags, damit eine Reise in eine andere Zeitzone den Tag nicht verschiebt.
    let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: picker.dateValue)!
    return Countdown(text: field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), date: noon)
}

/// Ohne dieses unsichtbare Menü gingen im Textfeld ⌘C, ⌘V, ⌘A und ⌘Z nicht.
@MainActor func editMenu() -> NSMenu {
    let edit = NSMenu(title: "Bearbeiten")
    edit.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    let main = NSMenu()
    main.addItem(NSMenuItem()) // Der erste Eintrag gehört immer der App.
    main.addItem(withTitle: edit.title, action: nil, keyEquivalent: "").submenu = edit
    return main
}
