import SwiftUI

@main
struct StandbarApp: App {
    @StateObject private var desk: DeskController
    @StateObject private var tracker: ActivityTracker
    @StateObject private var reminders: Reminders
    @AppStorage("showHeightInMenuBar") private var showHeight = true

    init() {
        #if DEBUG
        DebugSnapshot.runIfRequested()
        #endif
        Self.migrateSettings()
        GoalsHint.recordFirstLaunch()
        let desk = DeskController()
        let tracker = ActivityTracker(desk: desk)
        _desk = StateObject(wrappedValue: desk)
        _tracker = StateObject(wrappedValue: tracker)
        _reminders = StateObject(wrappedValue: Reminders(tracker: tracker))
    }

    /// Earlier builds used other bundle IDs. Copy their settings and history once, newest first,
    /// without overwriting anything already set.
    private static let previousBundleIDs = ["com.standbar.app", "com.desk-control.app", "com.alidoost.deskcontrol", "local.deskcontrol.DeskControl"]

    private static func migrateSettings() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "migratedFromPreviousIDs") else { return }
        for id in previousBundleIDs {
            guard let old = d.persistentDomain(forName: id) else { continue }
            for (k, v) in old where d.object(forKey: k) == nil && !k.hasPrefix("migrated") { d.set(v, forKey: k) }
        }
        d.set(true, forKey: "migratedFromPreviousIDs")
    }

    var body: some Scene {
        MenuBarExtra {
            DeskView(desk: desk, tracker: tracker)
        } label: {
            if tracker.watchRunning {
                Image(systemName: "figure.walk")
                Text(formatClock(tracker.watchElapsed)).monospacedDigit()
            } else if tracker.manualStanding {
                Image(systemName: "figure.stand")
                Text(formatClock(tracker.manualElapsed)).monospacedDigit()
            } else if showHeight, desk.state == .connected, let h = desk.heightCm {
                Text(String(format: "↕ %.1f", h)).monospacedDigit()
            } else {
                Image(nsImage: MenuBarIcon.image(pace: reminders.pace))
            }
        }
        .menuBarExtraStyle(.window)

        Window(SettingsView.windowTitle, id: "settings") {
            SettingsView(desk: desk, tracker: tracker, reminders: reminders)
        }
        .defaultSize(width: 460, height: 560)
        .windowResizability(.contentSize)

        Window(HistoryView.windowTitle, id: "history") {
            HistoryView(tracker: tracker)
        }
        .defaultSize(width: 560, height: 640)
    }
}

/// Opens one of the app's windows and brings it to the front (the app has no Dock icon).
struct OpenWindowButton: View {
    let title: String
    let systemImage: String
    let id: String
    let windowTitle: String
    var showsIcon = true
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            // Opening Settings, from anywhere, means the "set your goals" hint has done its job.
            if id == "settings" { GoalsHint.dismiss() }
            // Close the menu bar dropdown first, otherwise it stays on top of the new window.
            let dropdown = NSApp.keyWindow
            dropdown?.close()
            for w in NSApp.windows where w.className.contains("MenuBarExtra") { w.close() }

            openWindow(id: id)
            NSApp.activate(ignoringOtherApps: true)
            // The window is created asynchronously; bring it forward once it exists.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                NSApp.activate(ignoringOtherApps: true)
                if let w = NSApp.windows.first(where: { $0.identifier?.rawValue == id || $0.title == windowTitle }) {
                    w.makeKeyAndOrderFront(nil)
                    w.orderFrontRegardless()
                }
            }
        } label: {
            if showsIcon { Label(title, systemImage: systemImage) } else { Text(title) }
        }
    }
}

/// "Set your goals in Settings", shown under Today until it's dismissed, Settings is opened,
/// or a day has passed since Standbar was first opened.
enum GoalsHint {
    private static let firstLaunchKey = "firstLaunch", dismissedKey = "goalsHintDismissed"
    static let dismissedStorageKey = dismissedKey

    static func recordFirstLaunch() {
        let d = UserDefaults.standard
        if d.object(forKey: firstLaunchKey) == nil { d.set(Date().timeIntervalSince1970, forKey: firstLaunchKey) }
    }

    static func dismiss() { UserDefaults.standard.set(true, forKey: dismissedKey) }

    static func isVisible(dismissed: Bool, now: Date = Date()) -> Bool {
        guard !dismissed else { return false }
        let first = UserDefaults.standard.object(forKey: firstLaunchKey) as? Double ?? now.timeIntervalSince1970
        return now.timeIntervalSince1970 - first < 24 * 60 * 60
    }
}

/// Diagonal stripes that slide to the right, like a "busy" progress bar.
struct MovingStripes: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { ctx in
            Canvas { g, size in
                let period: CGFloat = 12, stripe: CGFloat = 6, h = size.height
                let phase = reduceMotion ? 0 : CGFloat(ctx.date.timeIntervalSinceReferenceDate * 20)
                    .truncatingRemainder(dividingBy: period)
                var x = -h - period + phase
                while x < size.width {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: h))
                    p.addLine(to: CGPoint(x: x + stripe, y: h))
                    p.addLine(to: CGPoint(x: x + stripe + h, y: 0))
                    p.addLine(to: CGPoint(x: x + h, y: 0))
                    p.closeSubpath()
                    g.fill(p, with: .color(.white.opacity(0.35)))
                    x += period
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct PulsingDot: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .opacity(reduceMotion ? 1 : 0.35 + 0.65 * abs(sin(t * 2.5)))
        }
    }
}
