import SwiftUI

/// The menu bar dropdown, styled with the design system (see Theme.swift).
/// One main action per state: the desk's next move when a desk is connected, Start/Stop standing
/// when not. Walking is a chrome play control.
struct DeskView: View {
    @ObservedObject var desk: DeskController
    @ObservedObject var tracker: ActivityTracker

    @State private var keyMonitor: Any?
    @State private var heldKey: UInt16?
    @State private var pillHovered = false
    @AppStorage(GoalsHint.dismissedStorageKey) private var goalsHintDismissed = false

    private var on: Bool { desk.state == .connected }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !desk.noDesk, !on { connectionDetails }

            if on { deskSection } else { manualStandingCard }

            todayCard
            walkingCard

            Text(on ? "Hold ↑↓ to move · Space walks · Esc stops" : "S to stand · Space to walk")
                .font(Theme.font(14))
                .foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity)

            footer
        }
        .padding(20)
        .frame(width: 340)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { g in FitMenuWindow(height: g.size.height) })
        .onAppear(perform: startKeyboard)
        .onDisappear(perform: stopKeyboard)
    }

    // MARK: Header and connection

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 28, height: 28)
            Text("Standbar").font(Theme.font(18, .heavy)).fixedSize()
            Spacer(minLength: 8)
            if !desk.noDesk { connectionPill }
        }
    }

    @ViewBuilder private var connectionPill: some View {
        switch desk.state {
        case .connected:
            // Hovering turns the green dot into a red cross; clicking disconnects.
            Button { desk.disconnect() } label: {
                pill {
                    ZStack {
                        if pillHovered {
                            Icon.x.view(size: 12).foregroundStyle(Theme.danger)
                        } else {
                            Circle().fill(Theme.chrome).frame(width: 8, height: 8)
                        }
                    }
                    .frame(width: 12, height: 12)
                    Text(desk.deviceName).lineLimit(1).truncationMode(.tail)
                }
            }
            .buttonStyle(.plain)
            .help("Click to disconnect")
            .accessibilityLabel("Disconnect \(desk.deviceName)")
            .onHover { pillHovered = $0 }
            .onDisappear { pillHovered = false }
        case .connecting:
            pill { ProgressView().controlSize(.mini); Text("Connecting…") }
        case .scanning:
            pill { ProgressView().controlSize(.mini); Text("Searching…") }
        case .idle:
            Button { desk.connect() } label: {
                pill(color: Theme.link) { Icon.bluetooth.view(size: 16); Text("Connect desk") }
            }
            .buttonStyle(.plain)
        case .bluetoothOff, .unauthorized:
            pill { Text(desk.state == .bluetoothOff ? "Bluetooth off" : "No Bluetooth access") }
        }
    }

    private func pill<C: View>(color: Color = Theme.textSecondary, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 6) { content() }
            .font(Theme.font(14, .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Capsule().fill(Theme.surfaceQuiet))
    }

    /// Desks found by a search, and what went wrong if connecting failed.
    @ViewBuilder private var connectionDetails: some View {
        let showStatus = desk.status != "Not connected" && desk.state != .connecting && desk.state != .scanning
        if showStatus || !desk.found.isEmpty || desk.showPairingHint {
            VStack(alignment: .leading, spacing: 8) {
                if showStatus {
                    Text(desk.status).font(Theme.font(14)).foregroundStyle(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if desk.showPairingHint { pairingHint }
                if !desk.found.isEmpty {
                    Card(padding: EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16)) {
                        VStack(spacing: 0) {
                            ForEach(Array(desk.found.enumerated()), id: \.element.id) { i, d in
                                if i > 0 { Rectangle().fill(Theme.border).frame(height: 1) }
                                Button { desk.connect(to: d.peripheral) } label: {
                                    HStack {
                                        Text(d.name).font(Theme.font(16, .bold))
                                        Spacer()
                                        Text(d.brand).font(Theme.font(14)).foregroundStyle(Theme.textMuted)
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if desk.state == .idle {
                        Button("Search again") { desk.startScan() }.buttonStyle(TextButtonStyle())
                    }
                }
            }
        }
    }

    /// A desk only shows up, or connects the first time, while it's in pairing mode.
    private var pairingHint: some View {
        HStack(alignment: .top, spacing: 12) {
            Icon.bluetooth.view(size: 20).foregroundStyle(Theme.link)
            VStack(alignment: .leading, spacing: 6) {
                (Text("Desk not showing up? ").font(Theme.font(14, .bold)).foregroundColor(Theme.text)
                 + Text("Press the Bluetooth button on your desk's control until its light flashes blue."))
                // Most desks take one connection at a time.
                Text("If it's connected to another device, like your phone or another Mac, disconnect it there first.")
            }
            .font(Theme.font(14))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surfaceQuiet))
        .accessibilityElement(children: .combine)
    }

    // MARK: Desk

    /// Two columns: the height and hold-to-move buttons on the start side; the saved Stand and
    /// Sit heights on the end side, each a button that moves the desk there plus a save button.
    private var deskSection: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(spacing: 12) {
                VStack(spacing: 2) {
                    (Text(desk.heightCm.map { String(format: "%.1f", $0) } ?? "--.-").font(Theme.font(36, .heavy))
                     + Text(" cm").font(Theme.font(16, .bold)).foregroundColor(Theme.textMuted))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    HStack(spacing: 4) {
                        (tracker.isStanding ? Icon.personStanding : Icon.chair).view(size: 16)
                        Text(tracker.isStanding ? "Standing" : "Sitting").font(Theme.font(14))
                    }
                    .foregroundStyle(Theme.textMuted)
                }
                HStack(spacing: 12) {
                    HoldCircle(icon: .chevronDown, label: "Hold to move down") { desk.startHold(up: false) } onRelease: { desk.endHold() }
                    HoldCircle(icon: .chevronUp, label: "Hold to move up") { desk.startHold(up: true) } onRelease: { desk.endHold() }
                }
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 8) {
                presetRow(standing: true)
                presetRow(standing: false)
            }
            .frame(width: 152)
        }
    }

    /// One saved position. The position you would move to next is the main (primary) button;
    /// while the desk moves, that button becomes Stop.
    private func presetRow(standing: Bool) -> some View {
        let target = standing ? desk.stand : desk.sit
        let isNext = standing != tracker.isStanding
        let name = standing ? "Stand" : "Sit"
        return HStack(spacing: 4) {
            Button { standing ? desk.saveStand() : desk.saveSit() } label: { Icon.save.view(size: 18) }
                .buttonStyle(IconButtonStyle())
                .disabled(desk.heightCm == nil)
                .help("Save the current height as \(name)")
                .accessibilityLabel("Save as \(name)")
            if isNext && desk.isMoving {
                Button { desk.stopAll() } label: { Text("Stop") }
                    .buttonStyle(MoveButtonStyle(prominent: true))
                    .accessibilityLabel("Stop the desk")
            } else {
                Button { if let t = target { desk.move(to: t) } } label: {
                    HStack(spacing: 6) {
                        (standing ? Icon.personStanding : Icon.chair).view(size: 20)
                        Text(target.map { String(format: "%.1f", $0) } ?? "—").monospacedDigit()
                    }
                }
                .buttonStyle(MoveButtonStyle(prominent: isNext))
                .disabled(target == nil || !desk.canMoveToHeight)
                .help(target == nil ? "No \(name.lowercased()) height saved yet" : "Move to \(name.lowercased()) height")
                .accessibilityLabel(target.map { String(format: "Move to \(name.lowercased()) height, %.1f centimetres", $0) } ?? "\(name) height not saved")
            }
        }
    }

    // MARK: Standing by hand

    private var manualStandingCard: some View {
        let counting = tracker.isCountingStand
        return Card(padding: EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16)) {
            VStack(spacing: 4) {
                Icon.personStanding.view(size: 28)
                    .foregroundStyle(tracker.manualStanding ? Theme.chrome : Theme.textMuted)
                Text(formatClock(tracker.manualStanding ? tracker.manualElapsed : 0))
                    .font(Theme.font(36, .heavy)).monospacedDigit()
                    .foregroundStyle(tracker.manualStanding && !counting ? Theme.textMuted : Theme.text)
                Text(manualCaption)
                    .font(Theme.font(14)).foregroundStyle(Theme.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 12)
                Button(tracker.manualStanding ? "Stop standing" : "Start standing") { tracker.toggleManualStanding() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var manualCaption: String {
        if !tracker.manualStanding { return desk.noDesk ? "Press Start standing when you stand up" : "No desk connected" }
        if let why = tracker.awayReason { return "Paused: \(why)" }
        return "Standing, counting"
    }

    // MARK: Today

    private var todayCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Today").font(Theme.font(18, .heavy))
                GoalBar(title: "Standing", done: tracker.today.stand, goal: tracker.standGoal, active: tracker.isCountingStand)
                GoalBar(title: "Walking", done: tracker.today.walk, goal: tracker.walkGoal, active: tracker.watchRunning)
                if on, tracker.isStanding, let why = tracker.awayReason {
                    HStack(spacing: 8) {
                        Icon.pause.view(size: 16).foregroundStyle(Theme.warnIcon)
                        Text("Standing paused: \(why)").font(Theme.font(14, .bold)).foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.sunTint))
                } else if on {
                    Text(String(format: "Standing counts above %.1f cm", tracker.threshold))
                        .font(Theme.font(14)).foregroundStyle(Theme.textMuted)
                }
                if GoalsHint.isVisible(dismissed: goalsHintDismissed) { goalsHint }
            }
        }
    }

    /// Points new users to their goals. Opening Settings or the × dismisses it for good.
    private var goalsHint: some View {
        HStack(spacing: 0) {
            Text("Set your goals in").font(Theme.font(14)).foregroundStyle(Theme.textSecondary)
            OpenWindowButton(title: "Settings", systemImage: "slider.horizontal.3", id: "settings",
                             windowTitle: SettingsView.windowTitle, showsIcon: false)
                .buttonStyle(TextButtonStyle())
            Spacer(minLength: 0)
            Button { withAnimation(.easeOut(duration: 0.2)) { goalsHintDismissed = true } } label: {
                Icon.x.view(size: 14)
            }
            .buttonStyle(IconButtonStyle())
            .help("Dismiss")
            .accessibilityLabel("Dismiss tip")
        }
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surfaceQuiet))
    }

    // MARK: Walking

    private var walkingCard: some View {
        Card(padding: EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)) {
            HStack(spacing: 12) {
                Button { tracker.toggleWatch() } label: {
                    (tracker.watchRunning ? Icon.pause : Icon.play).view(size: 22, filled: true)
                }
                .buttonStyle(ChromeCircleButtonStyle())
                .accessibilityLabel(tracker.watchRunning ? "Pause walking" : "Start walking")

                VStack(alignment: .leading, spacing: 0) {
                    Text(formatClock(tracker.watchElapsed)).font(Theme.font(22, .heavy)).monospacedDigit()
                        .foregroundStyle(tracker.watchRunning ? Theme.chrome : Theme.text)
                    Text(tracker.watchRunning ? "Walking" : tracker.watchElapsed > 0 ? "Walking, paused" : "Start walking")
                        .font(Theme.font(14)).foregroundStyle(Theme.textMuted)
                }
                Spacer()
                if tracker.watchElapsed > 0 {
                    Button("Reset") { tracker.resetWatch() }.buttonStyle(TextButtonStyle())
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 8) {
            Rectangle().fill(Theme.border).frame(height: 1)
            HStack(spacing: 4) {
                OpenWindowButton(title: "History", systemImage: "chart.bar", id: "history", windowTitle: HistoryView.windowTitle)
                OpenWindowButton(title: "Settings", systemImage: "slider.horizontal.3", id: "settings", windowTitle: SettingsView.windowTitle)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .buttonStyle(TextButtonStyle(color: Theme.textMuted, size: 16))
            }
            .buttonStyle(TextButtonStyle(color: Theme.textSecondary, size: 16))
        }
    }

    // MARK: Keyboard: hold ↑/↓ to move the desk, Space to start/pause walking, Esc to stop,
    // S to start/stop standing when no desk is connected

    private static let keyUp: UInt16 = 126, keyDown: UInt16 = 125, keySpace: UInt16 = 49, keyS: UInt16 = 1, keyEsc: UInt16 = 53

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
            case Self.keyS where !on:
                if event.type == .keyDown, !event.isARepeat { tracker.toggleManualStanding() }
                return nil
            case Self.keyEsc where on:
                if event.type == .keyDown { desk.stopAll() }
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
}

// MARK: - Goal bar

struct GoalBar: View {
    let title: String
    let done: TimeInterval
    let goal: TimeInterval
    var active = false   // counting right now

    private var reached: Bool { goal > 0 && done >= goal }
    private var extra: TimeInterval { max(0, done - goal) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(Theme.font(16, .bold))
                if active {
                    PulsingDot(color: Theme.chrome).accessibilityLabel("counting")
                }
                Spacer()
                Text(label)
                    .font(Theme.font(14, .bold)).monospacedDigit()
                    .foregroundStyle(reached ? Theme.chrome : Theme.textSecondary)
            }
            bar.frame(height: 10)
        }
    }

    private var label: String {
        guard goal > 0 else { return formatMinutes(done) }
        var t = "\(formatMinutes(done)) / \(formatMinutes(goal))"
        if extra >= 60 { t += " · +\(Int(extra / 60))" }
        return t
    }

    /// Below the goal: progress fills toward it. Past it: the bar is today's total,
    /// progress up to the goal and `extra` beyond. Stripes run while counting.
    private var bar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let fillWidth: CGFloat = goal <= 0 ? 0
                : reached ? w
                : max(done > 0 || active ? 10 : 0, w * done / goal)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceQuiet)
                Group {
                    if reached {
                        HStack(spacing: 0) {
                            Rectangle().fill(Theme.progress).frame(width: w * goal / done)
                            Rectangle().fill(Theme.extra)
                        }
                    } else {
                        Rectangle().fill(Theme.progress)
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

// MARK: - Hold-to-move button

/// A round button that fires on press and on release, for hold-to-move. Sits on an edge and sinks in.
/// The menu bar window grows when its content does but never shrinks back (macOS keeps the
/// larger size and pins the content to the bottom, leaving a gap at the top). This sets the
/// window's height to the content's, keeping its top edge where it is.
private struct FitMenuWindow: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let height = height
        DispatchQueue.main.async {
            guard let window = view.window, height > 0 else { return }
            let content = window.contentRect(forFrameRect: window.frame)
            guard abs(content.height - height) > 0.5 else { return }
            var frame = window.frameRect(forContentRect: NSRect(x: content.minX, y: content.minY,
                                                                width: content.width, height: height))
            frame.origin.y = window.frame.maxY - frame.height
            window.setFrame(frame, display: true)
        }
    }
}

struct HoldCircle: View {
    let icon: Icon
    let label: String
    let onPress: () -> Void
    let onRelease: () -> Void
    @State private var pressed = false
    private let size: CGFloat = 56, edge: CGFloat = 4

    var body: some View {
        icon.view(size: 24)
            .foregroundStyle(pressed ? Theme.onChrome : Theme.textSecondary)
            .frame(width: size, height: size)
            .background(Circle().fill(pressed ? Theme.chrome : Theme.surface))
            .overlay(Circle().strokeBorder(pressed ? Theme.chrome : Theme.border, lineWidth: 2))
            .background(Circle().fill(pressed ? Theme.chromeEdge : Theme.border).offset(y: pressed ? 0 : edge))
            .offset(y: pressed ? edge : 0)
            .padding(.bottom, edge)
            .contentShape(Circle())
            .animation(.easeOut(duration: 0.12), value: pressed)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        onPress()
                    }
                    .onEnded { _ in
                        guard pressed else { return }
                        pressed = false
                        onRelease()
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Icons

/// The few Lucide icons the menu uses, drawn on Lucide's 24 × 24 grid with stroke 2.5.
enum Icon {
    case chevronUp, chevronDown, play, pause, bluetooth, personStanding, x, chair, save

    func view(size: CGFloat, filled: Bool = false) -> some View {
        IconShape(icon: self)
            .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .background(filled ? IconShape(icon: self).fill() : nil)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct IconShape: Shape {
    let icon: Icon

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        func line(_ pts: [(CGFloat, CGFloat)], close: Bool = false) {
            path.move(to: p(pts[0].0, pts[0].1))
            for q in pts.dropFirst() { path.addLine(to: p(q.0, q.1)) }
            if close { path.closeSubpath() }
        }
        switch icon {
        case .chevronUp: line([(18, 15), (12, 9), (6, 15)])
        case .chevronDown: line([(6, 9), (12, 15), (18, 9)])
        case .play: line([(7, 4), (19, 12), (7, 20)], close: true)
        case .pause:
            path.addRoundedRect(in: CGRect(origin: p(6, 4), size: CGSize(width: 4 * s, height: 16 * s)), cornerSize: CGSize(width: s, height: s))
            path.addRoundedRect(in: CGRect(origin: p(14, 4), size: CGSize(width: 4 * s, height: 16 * s)), cornerSize: CGSize(width: s, height: s))
        case .bluetooth: line([(7, 7), (17, 17), (12, 22), (12, 2), (17, 7), (7, 17)])
        case .chair:
            // Lucide "armchair": backrest, armrests and seat, two feet.
            func quad(_ to: (CGFloat, CGFloat), _ c: (CGFloat, CGFloat)) { path.addQuadCurve(to: p(to.0, to.1), control: p(c.0, c.1)) }
            path.move(to: p(5, 9)); path.addLine(to: p(5, 6)); quad((7, 4), (5, 4))
            path.addLine(to: p(17, 4)); quad((19, 6), (19, 4)); path.addLine(to: p(19, 9))
            path.move(to: p(3, 16)); path.addLine(to: p(3, 11)); quad((5, 9), (3, 9)); quad((7, 11), (7, 9))
            path.addLine(to: p(7, 13)); path.addLine(to: p(17, 13)); path.addLine(to: p(17, 11))
            quad((19, 9), (17, 9)); quad((21, 11), (21, 9)); path.addLine(to: p(21, 16))
            quad((19, 18), (21, 18)); path.addLine(to: p(5, 18)); quad((3, 16), (3, 18))
            line([(5, 18), (5, 20)])
            line([(19, 18), (19, 20)])
        case .save:
            // Lucide "save" (floppy disk).
            line([(15, 3), (21, 9), (21, 19), (19, 21), (5, 21), (3, 19), (3, 5), (5, 3)], close: true)
            line([(17, 21), (17, 13), (7, 13), (7, 21)])
            line([(7, 3), (7, 8), (15, 8)])
        case .x:
            line([(18, 6), (6, 18)])
            line([(6, 6), (18, 18)])
        case .personStanding:
            path.addEllipse(in: CGRect(origin: p(11, 4), size: CGSize(width: 2 * s, height: 2 * s)))
            line([(9, 20), (12, 14), (15, 20)])
            line([(6, 8), (12, 10), (18, 8)])
            line([(12, 10), (12, 14)])
        }
        return path
    }
}
