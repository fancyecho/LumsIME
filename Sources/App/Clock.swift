import Foundation

/// The clock Luma goes by wherever something depends on the time: which light 日出 is in, and whether a
/// flourish has played today.
enum LumaClock {
    /// The place chosen in Settings, or wherever the Mac is, also after it has moved.
    static var zone: TimeZone { LumaSettings.timeZone.flatMap(TimeZone.init(identifier:)) ?? .autoupdatingCurrent }

    /// The hour on the wall there, 0 to 23, summer time and all.
    static func hour(at date: Date = Date(), in zone: TimeZone = zone) -> Int { calendar(zone).component(.hour, from: date) }

    /// The day there, as "2026-3-8".
    static func day(at date: Date = Date(), in zone: TimeZone = zone) -> String {
        let parts = calendar(zone).dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}

extension LumaSettings {
    /// The place whose time Luma keeps, by its name in the time zone database ("America/New_York"); nil for the
    /// Mac's own. (A name and not a distance from Greenwich: the name knows when summer time comes and goes.)
    /// `--zone <name>` overrides it.
    static var timeZone: String? {
        get { argument("--zone") ?? UserDefaults.standard.string(forKey: "timeZone") }
        set { UserDefaults.standard.set(newValue, forKey: "timeZone") }
    }
}
