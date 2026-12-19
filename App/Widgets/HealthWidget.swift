import AppIntents
import LoggerCore
import SwiftUI
import WidgetKit

struct HealthMoment: TimelineEntry {
    let date: Date
    /// Nil until Health access is allowed.
    let week: Week?
    var metric = Metric.sleep
    var selected = 6

    static func sample(_ now: Date = Date()) -> HealthMoment {
        let cal = Calendar.current
        let days = WeekBuilder.days(endingOn: now, calendar: cal)
        func at(_ day: Int, _ hour: Double) -> Int64 { days[day].addingTimeInterval(hour * 3600).ms }
        let asleep: [Int64] = [430, 465, 380, 402, 441, 372, 407]
        let runs: [(Int, Int64)] = [(0, 45), (2, 32), (4, 30)]
        let steps: [Int64] = [6200, 9100, 7400, 10500, 8300, 9900, 6210]
        let calories: [Int64] = [2150, 2480, 2260, 2510, 2300, 2440, 1620]
        return HealthMoment(date: now, week: WeekBuilder.build(
            today: now, calendar: cal,
            sleeps: asleep.enumerated().map { SleepSpan(start: at($0, 6.5) - ($1 + 20) * 60_000, end: at($0, 6.5), asleepMin: $1) },
            workouts: runs.map { WorkoutInfo(uuid: "", name: "Run", start: at($0.0, 7), end: at($0.0, 7) + $0.1 * 60_000, source: "") },
            steps: Dictionary(uniqueKeysWithValues: zip(days, steps)),
            calories: Dictionary(uniqueKeysWithValues: zip(days, calories))))
    }
}

struct HealthProvider: TimelineProvider {
    func placeholder(in context: Context) -> HealthMoment { .sample() }

    func getSnapshot(in context: Context, completion: @escaping (HealthMoment) -> Void) {
        if context.isPreview { return completion(.sample()) }
        Task { completion(await current()) }
    }

    /// Read again in half an hour; new sleep and workouts also redraw it when they arrive.
    func getTimeline(in context: Context, completion: @escaping (WidgetKit.Timeline<HealthMoment>) -> Void) {
        Task {
            let moment = await current()
            completion(WidgetKit.Timeline(entries: [moment], policy: .after(moment.date.addingTimeInterval(30 * 60))))
        }
    }

    private func current() async -> HealthMoment {
        let now = Date()
        let week = await HealthWeekSource.load(now: now)
        return HealthMoment(date: now, week: week, metric: HealthWeekSource.metric,
                            selected: week.map { HealthWeekSource.selectedIndex(in: $0, now: now) } ?? 0)
    }
}

struct HealthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.health, provider: HealthProvider()) { moment in
            HealthWidgetView(moment: moment)
        }
        .configurationDisplayName("Health")
        .description("Your last seven days of sleep, workouts, steps and calories.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct HealthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let moment: HealthMoment

    var body: some View {
        HealthPanel(moment: moment, large: family == .systemLarge).containerBackground(Palette.card, for: .widget)
    }
}

/// Large: all four metrics. Medium: one at a time, with tabs.
struct HealthPanel: View {
    let moment: HealthMoment
    let large: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let week = moment.week {
                if large { rows(week) } else { tabbed(week) }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Health this week").font(.system(size: 16, weight: .bold))
                    Text("Open Daily Logger and allow Health access.").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .lineLimit(1)
        .padding(12)
    }

    private func rows(_ week: Week) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("This week").font(.system(size: 15, weight: .bold))
                Spacer(minLength: 0)
                Text(WeekText.dayName(week, moment.selected, .current)).font(.system(size: 12)).foregroundStyle(.secondary)
                RefreshButton()
            }
            ForEach(Metric.allCases, id: \.self) { m in
                VStack(spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        MetricName(metric: m, size: 13)
                        Text(WeekText.summary(m, week)).font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text(WeekText.value(m, week, moment.selected)).font(.system(size: 13, weight: .bold))
                    }
                    Bars(week: week, metric: m, selected: moment.selected)
                }
            }
            VStack(spacing: 4) {
                DayLetters(week: week, selected: moment.selected)
                Text(WeekText.detail(.sleep, week, moment.selected, .current))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, -5)
        }
    }

    private func tabbed(_ week: Week) -> some View {
        let metric = moment.metric
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Metric.allCases, id: \.self) { m in
                    Button(intent: SelectMetricIntent(m)) { tab(m, on: m == metric) }.buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Palette.tile, in: .rect(cornerRadius: 9, style: .continuous))
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    MetricName(metric: metric, size: 12)
                    Text(bigNumber(WeekText.value(metric, week, moment.selected))).minimumScaleFactor(0.7)
                    Text(WeekText.detail(metric, week, moment.selected, .current))
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        Text(WeekText.summary(metric, week)).font(.system(size: 12)).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        RefreshButton()
                    }
                }
                .frame(width: 130)
                VStack(spacing: 2) {
                    Bars(week: week, metric: metric, selected: moment.selected)
                    DayLetters(week: week, selected: moment.selected)
                }
            }
        }
    }

    /// Like an iOS segmented control.
    private func tab(_ m: Metric, on: Bool) -> some View {
        Text(m.label)
            .font(.system(size: 11, weight: on ? .semibold : .regular))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background { if on { SolidFill(color: scheme == .dark ? Color(.systemGray2) : .white, radius: 7) } }
            .contentShape(Rectangle())
    }

    /// "6h 47m" with the letters smaller, as the Health app writes it.
    private func bigNumber(_ s: String) -> AttributedString {
        let hasUnits = s.first?.isNumber == true
        return s.reduce(into: AttributedString()) { out, c in
            var part = AttributedString(String(c))
            let unit = hasUnits && c.isLetter
            part.font = .system(size: unit ? 14 : 25, weight: .bold)
            if unit { part.foregroundColor = .secondary }
            out += part
        }
    }
}

private extension Metric {
    var color: Color {
        switch self {
        case .sleep: return .indigo
        case .workouts: return .green
        case .steps: return .orange
        case .calories: return .pink
        }
    }

    var symbol: String {
        switch self {
        case .sleep: return "bed.double.fill"
        case .workouts: return "figure.run"
        case .steps: return "figure.walk"
        case .calories: return "flame.fill"
        }
    }
}

/// "Sleep" with its symbol, in its colour.
private struct MetricName: View {
    let metric: Metric
    let size: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: metric.symbol).font(.system(size: size - 2, weight: .semibold))
            Text(metric.label).font(.system(size: size, weight: .bold))
        }
        .foregroundStyle(metric.color)
    }
}

/// Seven bars, oldest first. The chosen day is full colour; tap a bar to choose its day.
private struct Bars: View {
    let week: Week
    let metric: Metric
    let selected: Int

    var body: some View {
        let values = week.days.indices.map { WeekText.barValue(metric, week, $0) }
        let top = max(values.max() ?? 0, 1)
        HStack(spacing: 5) {
            ForEach(week.days.indices, id: \.self) { i in
                Button(intent: SelectDayIntent(week.days[i])) {
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(metric.color.opacity(i == selected ? 1 : 0.32))
                            .frame(height: values[i] > 0 ? max(4, g.size.height * values[i] / top) : 3)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(WeekText.dayName(week, i, .current)), \(metric.label) \(WeekText.value(metric, week, i))")
            }
        }
    }
}

private struct DayLetters: View {
    let week: Week
    let selected: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(week.days.indices, id: \.self) { i in
                Text(WeekText.dayLetter(week.days[i], .current))
                    .font(.system(size: 10.5, weight: i == selected ? .bold : .regular))
                    .foregroundStyle(i == selected ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct RefreshButton: View {
    var body: some View {
        Button(intent: RefreshHealthIntent()) {
            Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Palette.tile, in: Capsule())
                .accessibilityLabel("Refresh")
        }
        .buttonStyle(.plain)
    }
}
