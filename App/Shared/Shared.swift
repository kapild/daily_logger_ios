import Foundation
import WidgetKit

/// What the app and its widgets both read: they run as separate processes and
/// share an App Group's settings and files.
enum Shared {
    private static let groupID = Bundle.main.object(forInfoDictionaryKey: "DLAppGroup") as? String ?? ""
    static let defaults = UserDefaults(suiteName: groupID) ?? .standard

    /// A folder in the App Group, created if needed.
    static func folder(_ name: String) -> URL {
        let files = FileManager.default
        let root = files.containerURL(forSecurityApplicationGroupIdentifier: groupID)
            ?? files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? files.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The Logger calendar picked in Setup.
    static var calendarID: String? {
        get { defaults.string(forKey: "calendarID") }
        set { defaults.set(newValue, forKey: "calendarID") }
    }

    /// A different calendar for Quick log, if one was picked in the Log tab.
    static var quickLogCalendarID: String? {
        get { defaults.string(forKey: "quickLogCalendarID") }
        set { defaults.set(newValue, forKey: "quickLogCalendarID") }
    }

    /// Calendars switched off for the Next Up widget.
    static var nextUpHidden: Set<String> {
        get { Set(defaults.stringArray(forKey: "nextUpHidden") ?? []) }
        set { defaults.set(Array(newValue), forKey: "nextUpHidden") }
    }

    static func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    static func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

enum WidgetKind {
    static let quickLog = "QuickLog"
    static let nextUp = "NextUp"
    static let health = "Health"
}

/// Links from the widgets into the app.
enum AppLink {
    static let log = URL(string: "dailylogger://log")!
    static func edit(_ entryID: String) -> URL { URL(string: "dailylogger://log?entry=\(entryID)") ?? log }
    static func event(at ms: Int64) -> URL { URL(string: "dailylogger://event?at=\(ms)") ?? log }

    static func value(_ name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}

extension Date {
    var ms: Int64 { Int64(timeIntervalSince1970 * 1000) }
    init(ms: Int64) { self.init(timeIntervalSince1970: TimeInterval(ms) / 1000) }
}
