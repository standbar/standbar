import Charts
import SwiftUI

struct HistoryView: View {
    static let windowTitle = "History"
    @ObservedObject var tracker: ActivityTracker
    @State private var range = 7

    private struct Day: Identifiable {
        let date: Date
        let rec: DayRecord
        var id: Date { date }
    }

    /// The last `range` days, oldest first, including today.
    private var entries: [Day] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<range).reversed().compactMap { back in
            cal.date(byAdding: .day, value: -back, to: today).map { Day(date: $0, rec: tracker.record(for: $0)) }
        }
    }

    var body: some View {
        let days = entries
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Period", selection: $range) {
                    Text("7 days").tag(7)
                    Text("14 days").tag(14)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                summary(days)

                chart(title: "Standing", days: days, value: \.stand, goal: tracker.standGoal, byHand: \.manualStand)
                chart(title: "Walking", days: days, value: \.walk, goal: tracker.walkGoal)

                table(days)
            }
            .padding(20)
        }
        .frame(minWidth: 480, minHeight: 480)
    }

    // MARK: Summary

    private func summary(_ days: [Day]) -> some View {
        // Averages count days you used the desk; today counts only once it has any activity.
        let active = days.filter { $0.rec.stand > 0 || $0.rec.walk > 0 }
        let n = Double(max(active.count, 1))
        let avgStand = active.reduce(0) { $0 + $1.rec.stand } / n
        let avgWalk = active.reduce(0) { $0 + $1.rec.walk } / n
        let standMet = days.filter { tracker.standGoal > 0 && $0.rec.stand >= tracker.standGoal }.count
        let walkMet = days.filter { tracker.walkGoal > 0 && $0.rec.walk >= tracker.walkGoal }.count

        return Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                StatTile(label: "Avg standing / day", value: formatMinutes(avgStand))
                StatTile(label: "Avg walking / day", value: formatMinutes(avgWalk))
                StatTile(label: "Standing streak", value: "\(streak()) days")
            }
            GridRow {
                StatTile(label: "Stand goal met", value: "\(standMet) of \(days.count) days")
                StatTile(label: "Walk goal met", value: "\(walkMet) of \(days.count) days")
                StatTile(label: "Total walked", value: formatMinutes(days.reduce(0) { $0 + $1.rec.walk }))
            }
        }
    }

    /// Consecutive days the standing goal was met, ending today (or yesterday, if today isn't done yet).
    private func streak() -> Int {
        guard tracker.standGoal > 0 else { return 0 }
        let cal = Calendar.current
        var day = cal.startOfDay(for: Date())
        if tracker.record(for: day).stand < tracker.standGoal {
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        var count = 0
        while tracker.record(for: day).stand >= tracker.standGoal, count < 366 {
            count += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    // MARK: Charts

    /// `byHand`: the part of `value` tracked by hand rather than by the desk, drawn lighter on top.
    private func chart(title: String, days: [Day], value: KeyPath<DayRecord, TimeInterval>, goal: TimeInterval,
                       byHand: KeyPath<DayRecord, TimeInterval>? = nil) -> some View {
        let anyByHand = byHand.map { k in days.contains { $0.rec[keyPath: k] > 0 } } ?? false
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if anyByHand {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(Color.accentColor.opacity(0.4)).frame(width: 10, height: 10)
                        Text("Tracked by hand").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Chart {
                ForEach(days) { d in
                    let v = d.rec[keyPath: value]
                    let hand = byHand.map { min(v, d.rec[keyPath: $0]) } ?? 0
                    let color = goal > 0 && v >= goal ? Color.green : Color.accentColor
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Minutes", (v - hand) / 60))
                        .foregroundStyle(color)
                        .cornerRadius(3)
                    if hand > 0 {
                        BarMark(x: .value("Day", d.date, unit: .day), y: .value("Minutes", hand / 60))
                            .foregroundStyle(color.opacity(0.4))
                            .cornerRadius(3)
                    }
                }
                if goal > 0 {
                    RuleMark(y: .value("Goal", goal / 60))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .leading) {
                            Text("Goal \(formatMinutes(goal))").font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .chartYAxisLabel("min")
            .chartXAxis {
                if range <= 14 {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: range == 7 ? .dateTime.weekday(.abbreviated) : .dateTime.day(), centered: true)
                    }
                } else {
                    AxisMarks(values: .stride(by: .day, count: range == 30 ? 7 : 14)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
            }
            .frame(height: 160)
        }
    }

    // MARK: Table

    private func table(_ days: [Day]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("By day").font(.headline).padding(.bottom, 8)
            HStack {
                Text("Day").frame(maxWidth: .infinity, alignment: .leading)
                Text("Standing").frame(width: 120, alignment: .trailing)
                Text("Walking").frame(width: 120, alignment: .trailing)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.vertical, 4)
            Divider()
            ForEach(days.reversed()) { d in
                HStack {
                    Text(Calendar.current.isDateInToday(d.date) ? "Today" : d.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    cell(d.rec.stand, goal: tracker.standGoal, byHand: d.rec.manualStand)
                    cell(d.rec.walk, goal: tracker.walkGoal)
                }
                .padding(.vertical, 5)
                Divider()
            }
            if days.contains(where: { $0.rec.manualStand >= 60 }) {
                Text("* includes time tracked by hand, without the desk. Hover for details.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
        }
    }

    private func cell(_ v: TimeInterval, goal: TimeInterval, byHand: TimeInterval = 0) -> some View {
        let met = goal > 0 && v >= goal
        let hand = byHand >= 60
        return Text(v > 0 ? formatMinutes(v) + (hand ? "*" : "") + (met ? " ✓" : "") : "–")
            .monospacedDigit()
            .foregroundStyle(met ? Color.green : v > 0 ? .primary : .secondary)
            .frame(width: 120, alignment: .trailing)
            .help(hand ? "\(formatMinutes(min(byHand, v))) of this was tracked by hand" : "")
    }
}

struct StatTile: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}
