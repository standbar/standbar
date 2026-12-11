import ServiceManagement
import SwiftUI

struct SettingsView: View {
    static let windowTitle = "Standbar Settings"
    @ObservedObject var desk: DeskController
    @ObservedObject var tracker: ActivityTracker
    @ObservedObject var reminders: Reminders
    @AppStorage("showHeightInMenuBar") private var showHeight = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("Daily goals") {
                minutesField("Stand for", value: $tracker.standGoalMin)
                minutesField("Walk for", value: $tracker.walkGoalMin)
                Text(desk.noDesk
                     ? "Standing time is counted between Start standing and Stop standing. Walking time comes from the stopwatch."
                     : "Standing time is counted while the desk is connected and above the standing height. Without a desk connection, use Start standing in the menu. Walking time comes from the stopwatch.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if !desk.noDesk {
                Section("Standing detection") {
                    Toggle("Set standing height automatically", isOn: $tracker.autoThreshold)
                    if tracker.autoThreshold {
                        LabeledContent("Counts as standing above") {
                            Text(String(format: "%.1f cm", tracker.threshold)).monospacedDigit()
                        }
                        Text(desk.sit != nil && desk.stand != nil
                             ? "Halfway between your Sit and Stand heights."
                             : "95 cm until you save Sit and Stand heights.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Counts as standing above") {
                            HStack(spacing: 4) {
                                TextField("", value: $tracker.manualThreshold, format: .number.precision(.fractionLength(1)))
                                    .frame(width: 64).multilineTextAlignment(.trailing)
                                Text("cm")
                            }
                        }
                    }
                }
            }

            Section("Pause standing") {
                Picker("When there's no activity for", selection: $tracker.idlePauseMin) {
                    Text("Never").tag(0)
                    ForEach([2, 5, 10, 15, 30], id: \.self) { Text("\($0) min").tag($0) }
                }
                Text("Standing time also pauses while the screen is asleep or locked, even if the desk is up. Activity means keyboard, mouse or trackpad input. Standing started by hand stops when the Mac goes to sleep.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Reminders") {
                Toggle("Remind me when I'm behind on a goal", isOn: $reminders.enabled)
                if reminders.enabled {
                    if reminders.permission == .denied {
                        HStack {
                            Label("Notifications are turned off for Standbar.", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Open Settings") { reminders.openNotificationSettings() }
                        }
                    }
                    DatePicker("Active from", selection: timeBinding($reminders.startMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: timeBinding($reminders.endMinutes), displayedComponents: .hourAndMinute)
                    Toggle("Weekdays only", isOn: $reminders.weekdaysOnly)
                    Picker("Remind at most every", selection: $reminders.intervalMin) {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { Text(formatMinutes(TimeInterval($0 * 60))).tag($0) }
                    }
                    Text("Your goals are spread over your active hours. If you fall behind that pace, you'll get a notification with buttons to stand up or start walking. No reminders while you're already standing or walking.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Send a test reminder") { reminders.sendTest() }
                }
            }

            Section("General") {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if !desk.noDesk {
                    Toggle("Show height in menu bar", isOn: $showHeight)
                }
            }

            Section("Desk") {
                Toggle("I don't have a Bluetooth desk", isOn: $desk.noDesk)
                if desk.noDesk {
                    Text("Hides the desk controls and doesn't use Bluetooth. Track standing with Start standing in the menu, for example with a manual standing desk, a desk converter or a walking pad.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    LabeledContent("Desk type") {
                        Text(desk.brandName ?? "Not connected").foregroundStyle(.secondary)
                    }
                    if desk.usesBaseHeight {
                        LabeledContent("Lowest height of your desk") {
                            HStack(spacing: 4) {
                                TextField("", value: $desk.baseCm, format: .number.precision(.fractionLength(1)))
                                    .frame(width: 64).multilineTextAlignment(.trailing)
                                Text("cm")
                            }
                        }
                        Text("If the shown height doesn't match a tape measure, lower the desk all the way and enter what you measure.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Supported: Linak (IKEA Idåsen and others), and experimentally Jiecang-based desks with Bluetooth (Uplift with the Uplift Connect adapter, Desky and others).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    if !desk.noDesk {
                        if desk.state == .connected {
                            Button("Disconnect") { desk.disconnect() }
                        }
                        Button("Forget desk") { desk.forgetDesk() }
                    }
                    Spacer()
                    Button("Reset today's progress", role: .destructive) { confirmReset = true }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .frame(minHeight: 320, idealHeight: 560, maxHeight: 640)
        .onAppear {
            reminders.refreshPermission()
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
        .confirmationDialog("Reset today's standing and walking time?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { tracker.resetToday() }
        }
    }

    private func minutesField(_ title: String, value: Binding<Int>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("", value: value, format: .number)
                    .frame(width: 52).multilineTextAlignment(.trailing)
                Text("min a day")
                Stepper("", value: value, in: 0...720, step: 15).labelsHidden()
            }
        }
    }

    /// Bridges "minutes after midnight" to a Date for the time pickers.
    private func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date()
        } set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }
}
