import SwiftUI

@main
struct StandbarApp: App {
    @StateObject private var desk: DeskController
    @StateObject private var tracker: ActivityTracker
    @StateObject private var reminders: Reminders
    @AppStorage("showHeightInMenuBar") private var showHeight = true

    init() {
        Self.migrateSettings()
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
            } else if showHeight, desk.state == .connected, let h = desk.heightCm {
                Text(String(format: "↕ %.1f", h)).monospacedDigit()
            } else {
                Image(nsImage: MenuBarIcon.image(progress: tracker.today.stand / max(tracker.standGoal, 1)))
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
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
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
            Label(title, systemImage: systemImage)
        }
    }
}

struct DeskView: View {
    @ObservedObject var desk: DeskController
    @ObservedObject var tracker: ActivityTracker

    @State private var keyMonitor: Any?
    @State private var heldKey: UInt16?

    private var on: Bool { desk.state == .connected }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20)
                Text("Standbar").font(.headline)
            }
            Text(desk.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)

            connectionSection

            Text(desk.heightCm.map { String(format: "%.1f", $0) } ?? "--.-")
                .font(.system(size: 44, weight: .semibold)).monospacedDigit()
                + Text(" cm").font(.title3).foregroundColor(.secondary)

            HStack(spacing: 8) {
                HoldButton(title: "▲ Up", enabled: on) { desk.startHold(up: true) } onRelease: { desk.endHold() }
                HoldButton(title: "▼ Down", enabled: on) { desk.startHold(up: false) } onRelease: { desk.endHold() }
            }
            Button { desk.stopAll() } label: { Text("Stop").frame(maxWidth: .infinity) }
                .controlSize(.large).disabled(!on)
                .keyboardShortcut(.cancelAction)

            HStack(spacing: 8) {
                preset("Sit", desk.sit)
                preset("Stand", desk.stand)
            }
            HStack(spacing: 8) {
                Button { desk.saveSit() } label: { Text("Save as Sit").frame(maxWidth: .infinity) }
                Button { desk.saveStand() } label: { Text("Save as Stand").frame(maxWidth: .infinity) }
            }
            .disabled(!on || desk.heightCm == nil)

            Divider()
            todaySection
            Divider()
            stopwatchSection
            Text("Hold ↑ ↓ to move  ·  Space to walk  ·  Esc to stop")
                .font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            Divider()

            HStack {
                OpenWindowButton(title: "History", systemImage: "chart.bar", id: "history", windowTitle: HistoryView.windowTitle)
                OpenWindowButton(title: "Settings", systemImage: "gearshape", id: "settings", windowTitle: SettingsView.windowTitle)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 300)
        .onAppear(perform: startKeyboard)
        .onDisappear(perform: stopKeyboard)
    }

    // MARK: Keyboard: hold ↑/↓ to move the desk, Space to start/pause walking, Esc to stop

    private static let keyUp: UInt16 = 126, keyDown: UInt16 = 125, keySpace: UInt16 = 49

    private func startKeyboard() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            // Only while the dropdown is the active window (not Settings or History).
            if let w = event.window, w.title == SettingsView.windowTitle || w.title == HistoryView.windowTitle { return event }
            guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return event }

            switch event.keyCode {
            case Self.keyUp, Self.keyDown:
                if event.type == .keyDown {
                    if !event.isARepeat, heldKey == nil, on {
                        heldKey = event.keyCode
                        desk.startHold(up: event.keyCode == Self.keyUp)
                    }
                } else if heldKey == event.keyCode {
                    heldKey = nil
                    desk.endHold()
                }
                return nil
            case Self.keySpace:
                if event.type == .keyDown, !event.isARepeat { tracker.toggleWatch() }
                return nil
            default:
                return event
            }
        }
    }

    private func stopKeyboard() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
        if heldKey != nil { heldKey = nil; desk.endHold() }   // dropdown closed while a key was held
    }

    // MARK: Sections

    @ViewBuilder private var connectionSection: some View {
        switch desk.state {
        case .connected:
            Button("Disconnect") { desk.disconnect() }.frame(maxWidth: .infinity)
        case .connecting:
            HStack { ProgressView().controlSize(.small); Text("Connecting…").foregroundStyle(.secondary) }
        case .scanning, .idle:
            if desk.state == .scanning || !desk.found.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if desk.state == .scanning {
                        HStack { ProgressView().controlSize(.small); Text("Searching…").foregroundStyle(.secondary) }
                    }
                    ForEach(desk.found) { d in
                        Button { desk.connect(to: d.peripheral) } label: {
                            HStack {
                                Label(d.name, systemImage: "dot.radiowaves.left.and.right")
                                Spacer()
                                Text(d.brand).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if desk.state == .idle {
                        Button("Search again") { desk.startScan() }.buttonStyle(.link)
                    }
                }
            } else {
                Button { desk.connect() } label: { Text("Connect to desk").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        case .bluetoothOff, .unauthorized:
            EmptyView()
        }
    }

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TODAY").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            GoalBar(title: "Standing", done: tracker.today.stand, goal: tracker.standGoal, active: tracker.isCountingStand)
            GoalBar(title: "Walking", done: tracker.today.walk, goal: tracker.walkGoal, active: tracker.watchRunning)
            if tracker.isStanding, let why = tracker.awayReason {
                Label("Standing paused: \(why)", systemImage: "pause.circle")
                    .font(.caption2).foregroundStyle(.orange)
            } else {
                Text(String(format: "Standing counts above %.1f cm", tracker.threshold) + (on ? "." : " while connected."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var stopwatchSection: some View {
        HStack(spacing: 8) {
            Image(systemName: "figure.walk").foregroundStyle(tracker.watchRunning ? Color.accentColor : .secondary)
            Text(formatClock(tracker.watchElapsed))
                .font(.system(size: 22, weight: .semibold)).monospacedDigit()
                .foregroundStyle(tracker.watchRunning ? Color.accentColor : .primary)
            Spacer()
            Button(tracker.watchRunning ? "Pause" : (tracker.watchElapsed > 0 ? "Resume" : "Start walking")) {
                tracker.toggleWatch()
            }
            .buttonStyle(.borderedProminent)
            .tint(tracker.watchRunning ? .orange : .accentColor)
            if tracker.watchElapsed > 0 {
                Button("Reset") { tracker.resetWatch() }
            }
        }
    }

    private func preset(_ name: String, _ value: Double?) -> some View {
        VStack(spacing: 2) {
            Button { if let v = value { desk.move(to: v) } } label: { Text(name).frame(maxWidth: .infinity) }
                .controlSize(.large)
                .disabled(!on || value == nil || !desk.canMoveToHeight)
            Text(value.map { String(format: "%.1f cm", $0) } ?? "not set")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct GoalBar: View {
    let title: String
    let done: TimeInterval
    let goal: TimeInterval
    var active = false   // counting right now

    private var reached: Bool { goal > 0 && done >= goal }
    private var extra: TimeInterval { max(0, done - goal) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title).fontWeight(active ? .semibold : .regular)
                if active {
                    PulsingDot(color: reached ? .green : .blue)
                    Text("counting").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Text(label)
                    .monospacedDigit()
                    .foregroundStyle(reached ? Color.green : .secondary)
            }
            .font(.callout)
            bar.frame(height: active ? 9 : 6)
        }
        .animation(.easeOut(duration: 0.25), value: active)
    }

    private var label: String {
        guard goal > 0 else { return formatMinutes(done) }
        var t = "\(formatMinutes(done)) / \(formatMinutes(goal))"
        if reached { t += " ✓" }
        if extra >= 60 { t += " +\(formatMinutes(extra))" }
        return t
    }

    /// Below the goal: blue fill toward the goal.
    /// Past the goal: the full bar is today's total, green up to the goal and blue for the extra.
    /// While counting, moving stripes run over the filled part.
    private var bar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let fillWidth: CGFloat = goal <= 0 ? 0
                : reached ? w
                : max(done > 0 || active ? (active ? 14 : 6) : 0, w * done / goal)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Group {
                    if reached {
                        HStack(spacing: 0) {
                            Rectangle().fill(Color.green).frame(width: w * goal / done)
                            Rectangle().fill(Color.blue)
                        }
                    } else {
                        Rectangle().fill(Color.blue)
                    }
                }
                .overlay { if active { MovingStripes() } }
                .frame(width: fillWidth)
                .clipShape(Capsule())
            }
        }
        .animation(.easeOut(duration: 0.3), value: done)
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

/// A button that fires on press and on release, for hold-to-move.
struct HoldButton: View {
    let title: String
    let enabled: Bool
    let onPress: () -> Void
    let onRelease: () -> Void
    @State private var pressed = false

    var body: some View {
        Text(title)
            .font(.title3)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 8).fill(pressed ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12)))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard enabled, !pressed else { return }
                        pressed = true
                        onPress()
                    }
                    .onEnded { _ in
                        guard pressed else { return }
                        pressed = false
                        onRelease()
                    }
            )
    }
}
