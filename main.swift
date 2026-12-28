import AppKit
import SwiftUI

// MARK: - Daten

struct Tokens: Equatable {
    var input = 0
    var output = 0
}

struct LogLine: Decodable {
    struct Message: Decodable {
        let id: String
        let usage: Usage
    }
    struct Usage: Decodable {
        let input_tokens: Int
        let output_tokens: Int
        let cache_creation_input_tokens: Int?
    }
    let timestamp: String
    let message: Message
}

/// Claude Code schreibt dieselbe Antwort mehrfach ins Log, daher zählt pro Message-ID nur der letzte Eintrag.
func collect(_ data: Data, since: String, into seen: inout [String: Tokens]) {
    let marker = Data("\"usage\"".utf8)
    let decoder = JSONDecoder()
    for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
        // ISO-Zeitstempel in UTC lassen sich als Text vergleichen.
        guard let entry = try? decoder.decode(LogLine.self, from: line), entry.timestamp >= since else { continue }
        let usage = entry.message.usage
        seen[entry.message.id] = Tokens(
            input: usage.input_tokens + (usage.cache_creation_input_tokens ?? 0),
            output: usage.output_tokens)
    }
}

/// Tokens seit Mitternacht (Ortszeit), nil wenn es keine Claude-Code-Logs gibt.
// shortcut: liest die heute geänderten Logs jedes Mal ganz, bei sehr großen Logs ab Datei-Offset weiterlesen
func claudeTokensToday() -> Tokens? {
    let root = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects")
    guard FileManager.default.fileExists(atPath: root.path),
          let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return nil }

    let midnight = Calendar.current.startOfDay(for: .now)
    let since = midnight.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    var seen: [String: Tokens] = [:]
    for case let file as URL in files where file.pathExtension == "jsonl" {
        guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              modified >= midnight else { continue }
        autoreleasepool {
            if let data = try? Data(contentsOf: file) { collect(data, since: since, into: &seen) }
        }
    }
    return seen.values.reduce(into: Tokens()) { $0.input += $1.input; $0.output += $1.output }
}

struct Limits: Equatable {
    let session: String
    let week: String

    init?(_ text: String) {
        guard let session = text.firstMatch(of: #/Current session: ([\d.]+%)/#),
              let week = text.firstMatch(of: #/Current week \(all models\): ([\d.]+%)/#) else { return nil }
        self.session = String(session.1)
        self.week = String(week.1)
    }
}

/// Abo-Limits über die Claude-CLI: kostet keine Tokens, und die App braucht keinen Zugriff auf die Anmeldedaten.
// shortcut: nur der Standardpfad des Installers, bei Homebrew- oder npm-Installation anpassen
func claudeLimits() -> Limits? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/claude")
    process.arguments = ["-p", "/usage", "--safe-mode", "--no-session-persistence"]
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if process.isRunning { process.terminate() } }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return Limits(String(decoding: output, as: UTF8.self))
}

/// Echte Zeit seit dem Start; ProcessInfo.systemUptime lässt den Ruhezustand aus.
func bootDate() -> Date {
    var time = timeval()
    var size = MemoryLayout<timeval>.size
    guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else {
        return Date(timeIntervalSinceNow: -ProcessInfo.processInfo.systemUptime)
    }
    return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
}

/// Von Hand, weil Apples deutsches Format ("4 Tg., 14 Std. und 30 Min.") zu lang für die Zeile ist.
func uptimeText(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds) / 60
    let days = minutes / 1440
    let time = "\(minutes / 60 % 24) Std \(minutes % 60) Min"
    return days == 0 ? time : "\(days) \(days == 1 ? "Tag" : "Tage") \(time)"
}

// MARK: - Ansicht

// Kein @State: das ist im aktuellen SDK ein Makro, dessen Plugin nur mit Xcode kommt.
@MainActor final class Usage: ObservableObject {
    @Published var tokens: Tokens?
    @Published var limits: Limits?
}

struct OverlayView: View {
    static let secondsPerPage = 5.0
    @ObservedObject var usage: Usage

    var body: some View {
        TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
            let page = Int(context.date.timeIntervalSince1970 / Self.secondsPerPage) % 4
            ZStack {
                row(page, now: context.date).id(page).transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.4), value: page)
        }
        .frame(width: 240, height: 60)
        .background(.black.opacity(0.7), in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .contextMenu { Button("Beenden") { NSApp.terminate(nil) } }
        .task {
            while !Task.isCancelled {
                usage.tokens = await Task.detached(priority: .utility) { claudeTokensToday() }.value
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task {
            while !Task.isCancelled {
                usage.limits = await Task.detached(priority: .utility) { claudeLimits() }.value
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    @ViewBuilder private func row(_ page: Int, now: Date) -> some View {
        switch page {
        case 0:
            item("clock", "Uhrzeit", now.formatted(date: .omitted, time: .standard))
        case 1:
            item("power", "Laufzeit", uptimeText(now.timeIntervalSince(bootDate())))
        case 2:
            item("gauge.medium", "Claude-Limit verbraucht",
                 usage.limits.map { "Jetzt \($0.session) · Woche \($0.week)" } ?? "–")
        default:
            item("sparkles", "Claude-Tokens heute",
                 usage.tokens.map { "↑ \(short($0.input))  ↓ \(short($0.output))" } ?? "–")
        }
    }

    private func short(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US")))
    }

    private func item(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title2).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
                Text(value).font(.title3.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Fenster

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.contentView = NSHostingView(rootView: OverlayView(usage: Usage()))
        moveToCorner()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(moveToCorner),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func moveToCorner() {
        guard let area = NSScreen.screens.first?.visibleFrame, let size = panel.contentView?.fittingSize else { return }
        panel.setFrame(NSRect(x: area.maxX - size.width - 10, y: area.maxY - size.height - 10,
                              width: size.width, height: size.height), display: true)
    }
}

// MARK: - Start

func selfCheck() {
    func line(_ id: String, _ time: String, _ output: Int) -> String {
        #"{"timestamp":"\#(time)","message":{"id":"\#(id)","usage":{"input_tokens":2,"cache_creation_input_tokens":10,"cache_read_input_tokens":999,"output_tokens":\#(output)}}}"#
    }
    let log = [line("alt", "2026-01-01T23:59:59.999Z", 100),
               line("a", "2026-01-02T00:00:00.000Z", 1),
               line("a", "2026-01-02T00:00:01.000Z", 5),
               line("b", "2026-01-02T10:00:00.000Z", 7),
               #"{"usage" abgeschnitten"#].joined(separator: "\n")
    var seen: [String: Tokens] = [:]
    collect(Data(log.utf8), since: "2026-01-02T00:00:00.000Z", into: &seen)
    precondition(seen == ["a": Tokens(input: 12, output: 5), "b": Tokens(input: 12, output: 7)])
    precondition(uptimeText(59 * 60) == "0 Std 59 Min")
    precondition(uptimeText(86400) == "1 Tag 0 Std 0 Min")
    precondition(uptimeText(4 * 86400 + 14 * 3600 + 30 * 60) == "4 Tage 14 Std 30 Min")
    let limits = Limits("Current session: 2% used · 8m of 5h\nCurrent week (all models): 100% used · day 4 of 7")
    precondition(limits?.session == "2%" && limits?.week == "100%")
    precondition(Limits("Not logged in") == nil)
    print("ok, Limits:", claudeLimits() as Any, "heute:", claudeTokensToday() as Any, "Start:", bootDate())
}

if CommandLine.arguments.contains("--check") {
    selfCheck()
} else {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.run()
}
