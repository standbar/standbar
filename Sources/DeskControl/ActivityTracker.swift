import AppKit
import CoreGraphics
import Foundation

struct DayRecord: Codable, Equatable {
    var stand: TimeInterval = 0   // seconds
    var walk: TimeInterval = 0    // seconds
}

/// Counts standing time (from the desk height) and walking time (from the stopwatch), per day.
final class ActivityTracker: ObservableObject {
    let desk: DeskController
    private let defaults = UserDefaults.standard

    // Daily history, keyed "yyyy-MM-dd" (local time). Kept for a year.
    @Published private(set) var days: [String: DayRecord]

    // Goals (minutes a day)
    @Published var standGoalMin: Int { didSet { defaults.set(standGoalMin, forKey: "standGoalMin") } }
    @Published var walkGoalMin: Int  { didSet { defaults.set(walkGoalMin, forKey: "walkGoalMin") } }

    // Standing detection
    @Published var autoThreshold: Bool     { didSet { defaults.set(autoThreshold, forKey: "autoThreshold") } }
    @Published var manualThreshold: Double { didSet { defaults.set(manualThreshold, forKey: "manualThreshold") } }

    // Pause standing when nobody is at the Mac
    @Published var idlePauseMin: Int { didSet { defaults.set(idlePauseMin, forKey: "idlePauseMin") } }   // 0 = off
    @Published private(set) var screenAsleep = false
    @Published private(set) var screenLocked = false
    @Published private(set) var userIdle = false

    // Walking stopwatch
    @Published private(set) var watchRunning: Bool
    @Published private(set) var watchElapsed: TimeInterval
    private var watchLast: Date

    private var lastTick = Date()
    private var ticksSinceSave = 0
    private var timer: Timer?

    init(desk: DeskController) {
        self.desk = desk
        if let data = defaults.data(forKey: "days"), let d = try? JSONDecoder().decode([String: DayRecord].self, from: data) {
            days = d
        } else {
            days = [:]
        }
        standGoalMin = defaults.object(forKey: "standGoalMin") as? Int ?? 120
        walkGoalMin = defaults.object(forKey: "walkGoalMin") as? Int ?? 30
        autoThreshold = defaults.object(forKey: "autoThreshold") as? Bool ?? true
        manualThreshold = defaults.object(forKey: "manualThreshold") as? Double ?? 95
        idlePauseMin = defaults.object(forKey: "idlePauseMin") as? Int ?? 5
        watchRunning = defaults.bool(forKey: "watchRunning")
        watchElapsed = defaults.double(forKey: "watchElapsed")
        watchLast = defaults.object(forKey: "watchLast") as? Date ?? Date()

        // App was quit while walking: credit the gap if it's short, otherwise just pause.
        if watchRunning, Date().timeIntervalSince(watchLast) > 2 * 3600 {
            watchRunning = false
            saveWatch()
        }

        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.tick()
            if self.watchRunning { self.pauseWatch() }   // don't count walking while the Mac sleeps
        }
        // Display off / lid closed, and fast user switching
        nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.screenAsleep = true }
        nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.screenAsleep = false }
        nc.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.screenLocked = true }
        nc.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.screenLocked = false }
        // Screen locked
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.screenLocked = true }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.screenLocked = false }

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.tick()
            self?.saveDays()
        }
    }

    // MARK: Derived

    var threshold: Double {
        if !autoThreshold { return manualThreshold }
        if let s = desk.sit, let t = desk.stand { return (s + t) / 2 }
        return 95
    }

    /// The desk is up (whether or not anyone is there).
    var isStanding: Bool {
        desk.state == .connected && (desk.heightCm ?? 0) >= threshold
    }

    /// Nobody seems to be at the Mac: screen off or locked, or no input for a while.
    var isAway: Bool { screenAsleep || screenLocked || userIdle }

    /// Standing time is being counted right now.
    var isCountingStand: Bool { isStanding && !isAway }

    var awayReason: String? {
        if screenLocked { return "screen is locked" }
        if screenAsleep { return "screen is asleep" }
        if userIdle { return "no activity for \(idlePauseMin) min" }
        return nil
    }

    /// Seconds since the last keyboard, mouse or trackpad input.
    private var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    var today: DayRecord { days[Self.key(for: Date())] ?? DayRecord() }
    var standGoal: TimeInterval { TimeInterval(standGoalMin * 60) }
    var walkGoal: TimeInterval { TimeInterval(walkGoalMin * 60) }

    func record(for date: Date) -> DayRecord { days[Self.key(for: date)] ?? DayRecord() }

    static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar.current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func key(for date: Date) -> String { keyFormatter.string(from: date) }

    // MARK: Clock

    private func tick() {
        let now = Date()
        let key = Self.key(for: now)
        var rec = days[key] ?? DayRecord()

        if watchRunning {
            let d = max(0, now.timeIntervalSince(watchLast))
            watchElapsed += d
            watchLast = now
            rec.walk += d
        }
        let idle = idlePauseMin > 0 && idleSeconds >= TimeInterval(idlePauseMin * 60)
        if idle != userIdle {
            userIdle = idle
            // Take back the idle minutes that were counted before we noticed nobody was there.
            if idle, isStanding { rec.stand = max(0, rec.stand - min(idleSeconds, TimeInterval(idlePauseMin * 60))) }
        }
        let gap = now.timeIntervalSince(lastTick)
        if isCountingStand, gap > 0, gap < 90 { rec.stand += gap }   // ignore sleep gaps
        lastTick = now

        if rec != days[key] { days[key] = rec }
        ticksSinceSave += 1
        if ticksSinceSave >= 15 { saveDays(); if watchRunning { saveWatch() } }
    }

    private func saveDays() {
        ticksSinceSave = 0
        if days.count > 366 {
            for k in days.keys.sorted().dropLast(366) { days.removeValue(forKey: k) }
        }
        if let data = try? JSONEncoder().encode(days) { defaults.set(data, forKey: "days") }
    }

    private func saveWatch() {
        defaults.set(watchRunning, forKey: "watchRunning")
        defaults.set(watchElapsed, forKey: "watchElapsed")
        defaults.set(watchLast, forKey: "watchLast")
    }

    // MARK: Stopwatch

    func startWatch() {
        guard !watchRunning else { return }
        watchRunning = true
        watchLast = Date()
        saveWatch()
    }

    func pauseWatch() {
        guard watchRunning else { return }
        tick()
        watchRunning = false
        saveWatch()
        saveDays()
    }

    func toggleWatch() { watchRunning ? pauseWatch() : startWatch() }

    func resetWatch() {
        if watchRunning { tick() }
        watchRunning = false
        watchElapsed = 0
        saveWatch()
        saveDays()
    }

    func resetToday() {
        days[Self.key(for: Date())] = DayRecord()
        saveDays()
    }
}

// MARK: - Formatting

func formatMinutes(_ seconds: TimeInterval) -> String {
    let m = Int(seconds / 60)
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
}

func formatClock(_ seconds: TimeInterval) -> String {
    let s = Int(seconds)
    return String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
}
