import AppIntents
import LoggerCore
import WidgetKit

// What the widgets' buttons do. iOS redraws the tapped widget when each one
// finishes. They're hidden from the Shortcuts app.

struct LogTileIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a tile"
    static var isDiscoverable = false

    @Parameter(title: "Tile") var tileID: String

    init() {}
    init(_ tileID: String) { self.tileID = tileID }

    func perform() async throws -> some IntentResult {
        await QuickLogger.shared.tap(tileID: tileID)
        return .result()
    }
}

struct UndoLogIntent: AppIntent {
    static var title: LocalizedStringResource = "Undo a log"
    static var isDiscoverable = false

    @Parameter(title: "Entry") var entryID: String

    init() {}
    init(_ entryID: String) { self.entryID = entryID }

    func perform() async throws -> some IntentResult {
        await QuickLogger.shared.delete(entryID)
        return .result()
    }
}

struct SelectMetricIntent: AppIntent {
    static var title: LocalizedStringResource = "Show a health metric"
    static var isDiscoverable = false

    @Parameter(title: "Metric") var metric: String

    init() {}
    init(_ metric: Metric) { self.metric = metric.rawValue }

    func perform() async throws -> some IntentResult {
        if let m = Metric(rawValue: metric) { HealthWeekSource.metric = m }
        return .result()
    }
}

struct SelectDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Show a day"
    static var isDiscoverable = false

    /// The start of the day, in seconds since 1970.
    @Parameter(title: "Day") var day: Double

    init() {}
    init(_ day: Date) { self.day = day.timeIntervalSince1970 }

    func perform() async throws -> some IntentResult {
        HealthWeekSource.select(day: Date(timeIntervalSince1970: day))
        return .result()
    }
}

/// The redraw that follows any tap reads Apple Health again.
struct RefreshHealthIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh the Health widget"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult { .result() }
}
