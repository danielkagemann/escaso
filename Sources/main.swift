// Einstieg und Fenster.

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Der erste Klick soll sofort wirken, obwohl das Overlay nie das aktive Fenster ist.
final class OverlayHostingView: NSHostingView<OverlayView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Legt das Fenster an und hält es oben rechts auf dem Hauptbildschirm.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var size = NSSize(width: 340, height: 135)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Über allen Fenstern und auf allen Spaces, außer bei Vollbild-Apps. Dort gilt es als nicht sichtbar und pausiert.
        // Nur .fullScreenAuxiliary wegzulassen reicht nicht, dann erscheint es trotzdem.
        // Knapp unter den Mitteilungen von macOS (gemessen: Menüleiste minus 1), damit diese lesbar bleiben.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .stationary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let view = OverlayHostingView(rootView: OverlayView(
            usage: Usage(), location: LocationInfo(),
            onResize: { [weak self] in self?.size = $0; self?.moveToCorner() },
            onHide: { [weak self] in self?.toggle() }))
        // Die Größe setzt moveToCorner(), sonst würde das Fenster nach oben statt nach unten wachsen.
        view.sizingOptions = []
        panel.contentView = view
        moveToCorner()
        panel.orderFrontRegardless()
        registerShortcut()
        NSApp.mainMenu = editMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(moveToCorner),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: panel)
    }

    /// Blendet das Overlay aus oder wieder ein. Ausgeblendet gilt es als nicht sichtbar und pausiert.
    private func toggle() {
        if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    /// Erneutes Öffnen der App holt das Overlay auch ohne Kurzbefehl zurück.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel.orderFrontRegardless()
        return false
    }

    /// Control-Option-E, egal welche App vorn ist. Die alte Carbon-Schnittstelle, weil nur sie ohne Freigabe der Bedienungshilfen auskommt.
    private func registerShortcut() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, delegate in
            MainActor.assumeIsolated { Unmanaged<AppDelegate>.fromOpaque(delegate!).takeUnretainedValue().toggle() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), nil)
        var shortcut: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_E), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0, id: 1),
                                         GetApplicationEventTarget(), 0, &shortcut)
        if status != noErr { NSLog("Kurzbefehl nicht verfügbar: %d", status) }
    }

    @objc private func visibilityChanged() {
        (panel.contentView as? OverlayHostingView)?.rootView.usage.visible = panel.occlusionState.contains(.visible)
    }

    @objc private func moveToCorner() {
        guard let area = NSScreen.screens.first?.visibleFrame else { return }
        panel.setFrame(NSRect(x: area.maxX - size.width - 10, y: area.maxY - size.height - 10,
                              width: size.width, height: size.height), display: true)
    }
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.run()
}
