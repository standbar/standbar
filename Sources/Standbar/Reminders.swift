import AppKit
import Combine
import UserNotifications

/// How today's standing compares with the pace needed to reach the goal. Colors the menu bar icon.
enum Pace: Int {
    case behind, slightlyBehind, onTrack, reached

    var color: NSColor {
        switch self {
        case .behind: return .systemOrange
        case .slightlyBehind: return .systemYellow
        case .onTrack: return NSColor(calibratedRed: 0.6, green: 0.82, blue: 0.2, alpha: 1)   // yellow-green
        case .reached: return .systemGreen
        }
    }

    var label: String {
        switch self {
        case .behind: return "behind on standing"
        case .slightlyBehind: return "a little behind on standing"
        case .onTrack: return "on track for standing"
        case .reached: return "standing goal reached"
        }
    }
}

/// Sends a notification when you're behind on today's goals.
/// "Behind" = less done than you'd expect at this point of your active hours.
final class Reminders: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    private let tracker: ActivityTracker
    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()

    @Published var enabled: Bool       { didSet { defaults.set(enabled, forKey: "remindersOn"); if enabled { requestPermission() } } }
    @Published var startMinutes: Int   { didSet { defaults.set(startMinutes, forKey: "remindStart") } }   // minutes after midnight
    @Published var endMinutes: Int     { didSet { defaults.set(endMinutes, forKey: "remindEnd") } }
    @Published var weekdaysOnly: Bool  { didSet { defaults.set(weekdaysOnly, forKey: "remindWeekdays") } }
    @Published var intervalMin: Int    { didSet { defaults.set(intervalMin, forKey: "remindInterval") } }
    @Published private(set) var permission: UNAuthorizationStatus = .notDetermined
    @Published private(set) var pace: Pace = .onTrack

    private var lastSent: Date?
    private var timer: Timer?
    private var subs: Set<AnyCancellable> = []

    static let category = "BEHIND"
    static let actionStand = "STAND_UP"
    static let actionWalk = "START_WALK"

    init(tracker: ActivityTracker) {
        self.tracker = tracker
        enabled = defaults.bool(forKey: "remindersOn")
        startMinutes = defaults.object(forKey: "remindStart") as? Int ?? 9 * 60
        endMinutes = defaults.object(forKey: "remindEnd") as? Int ?? 17 * 60
        weekdaysOnly = defaults.object(forKey: "remindWeekdays") as? Bool ?? true
        intervalMin = defaults.object(forKey: "remindInterval") as? Int ?? 30
        super.init()

        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [
                UNNotificationAction(identifier: Self.actionStand, title: "Stand up"),
                UNNotificationAction(identifier: Self.actionWalk, title: "Start walking"),
            ], intentIdentifiers: [])
        ])
        refreshPermission()

        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.updatePace()
            self?.check()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // Also follow today's time, the goal and the active hours as they change.
        tracker.objectWillChange.merge(with: objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updatePace() }
            .store(in: &subs)
        updatePace()
    }

    // MARK: Pace

    /// Behind = standing expected by now (the goal spread over the active hours) minus standing done.
    func currentPace(at now: Date = Date()) -> Pace {
        let goal = tracker.standGoal
        let done = tracker.today.stand
        if goal <= 0 || done >= goal { return .reached }

        let cal = Calendar.current
        let frac: Double
        if weekdaysOnly, cal.isDateInWeekend(now) {
            frac = 0   // no pace to keep on days off
        } else {
            let c = cal.dateComponents([.hour, .minute], from: now)
            let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            frac = endMinutes > startMinutes
                ? min(max((m - Double(startMinutes)) / Double(endMinutes - startMinutes), 0), 1)
                : 0
        }
        let behind = goal * frac - done
        if behind <= 0 { return .onTrack }
        if behind <= max(5 * 60, goal * 0.1) { return .slightlyBehind }
        return .behind
    }

    private func updatePace() {
        let p = currentPace()
        if p != pace { pace = p }
    }

    // MARK: Permission

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            self?.refreshPermission()
        }
    }

    func refreshPermission() {
        center.getNotificationSettings { s in
            DispatchQueue.main.async { self.permission = s.authorizationStatus }
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Checking

    /// Fraction of today's active hours that has passed, or nil outside them.
    func activeFraction(at now: Date = Date()) -> Double? {
        let cal = Calendar.current
        if weekdaysOnly, cal.isDateInWeekend(now) { return nil }
        let c = cal.dateComponents([.hour, .minute], from: now)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        guard endMinutes > startMinutes, m >= startMinutes, m < endMinutes else { return nil }
        return Double(m - startMinutes) / Double(endMinutes - startMinutes)
    }

    /// Lines describing goals you're behind on right now.
    func behindLines(at now: Date = Date()) -> (stand: Bool, walk: Bool, lines: [String]) {
        guard let frac = activeFraction(at: now) else { return (false, false, []) }
        let t = tracker.today
        var lines: [String] = []
        var stand = false, walk = false

        func isBehind(done: TimeInterval, goal: TimeInterval) -> TimeInterval? {
            guard goal > 0, done < goal else { return nil }
            let expected = goal * frac
            let slack = max(5 * 60, goal * 0.1)
            return done < expected - slack ? expected : nil
        }
        if !tracker.isCountingStand, !tracker.watchRunning, let exp = isBehind(done: t.stand, goal: tracker.standGoal) {
            stand = true
            lines.append("Standing: \(formatMinutes(t.stand)) so far, \(formatMinutes(exp)) by now keeps you on track for \(formatMinutes(tracker.standGoal)).")
        }
        if !tracker.watchRunning, let exp = isBehind(done: t.walk, goal: tracker.walkGoal) {
            walk = true
            lines.append("Walking: \(formatMinutes(t.walk)) so far, \(formatMinutes(exp)) by now keeps you on track for \(formatMinutes(tracker.walkGoal)).")
        }
        return (stand, walk, lines)
    }

    private func check() {
        guard enabled, permission == .authorized || permission == .provisional else { return }
        if let last = lastSent, Date().timeIntervalSince(last) < TimeInterval(intervalMin * 60) { return }
        guard !tracker.isAway else { return }
        let b = behindLines()
        guard !b.lines.isEmpty else { return }
        send(title: b.stand && b.walk ? "You're behind on today's goals"
                   : b.stand ? "Time to stand up" : "Time for a walk",
             body: b.lines.joined(separator: "\n"))
        lastSent = Date()
    }

    func sendTest() {
        if permission == .notDetermined { requestPermission() }
        let b = behindLines()
        send(title: "Standbar reminder (test)",
             body: b.lines.isEmpty ? "You're on track right now. Reminders will look like this." : b.lines.joined(separator: "\n"))
    }

    private func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = Self.category
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        DispatchQueue.main.async {
            switch action {
            case Self.actionStand:
                let desk = self.tracker.desk
                if desk.state == .connected {
                    if let h = desk.stand { desk.move(to: h) }
                } else {
                    self.tracker.startManualStanding()   // no desk to move: count standing by hand
                }
            case Self.actionWalk:
                self.tracker.startWatch()
            default: break
            }
            completionHandler()
        }
    }
}
