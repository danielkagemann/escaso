// Einstieg und Fenster.

import AppKit
import SwiftUI

/// Der erste Klick soll sofort wirken, obwohl das Overlay nie das aktive Fenster ist.
final class OverlayHostingView: NSHostingView<OverlayView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Legt das Fenster an und hält es oben rechts auf dem Hauptbildschirm.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var size = NSSize(width: 340, height: 100)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Über allen Fenstern und auf allen Spaces, außer bei Vollbild-Apps. Dort gilt es als nicht sichtbar und pausiert.
        // Nur .fullScreenAuxiliary wegzulassen reicht nicht, dann erscheint es trotzdem.
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .stationary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let view = OverlayHostingView(rootView: OverlayView(
            usage: Usage(), location: LocationInfo(),
            onResize: { [weak self] in self?.size = $0; self?.moveToCorner() }))
        // Die Größe setzt moveToCorner(), sonst würde das Fenster nach oben statt nach unten wachsen.
        view.sizingOptions = []
        panel.contentView = view
        moveToCorner()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(moveToCorner),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: panel)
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

if CommandLine.arguments.contains("--check") {
    selfCheck()
} else {
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }
}
