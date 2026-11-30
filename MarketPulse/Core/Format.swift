import Foundation

/// The web app formats with Intl under zh-CN and Asia/Shanghai; these reproduce its output.
enum Format {
    private static let locale = Locale(identifier: "zh_CN")

    private static func formatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = pattern
        return formatter
    }

    private static let decimal: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    private static let full = formatter("yyyy/MM/dd HH:mm")
    private static let dayOnly = formatter("yyyy/MM/dd")
    private static let brief = formatter("MM/dd HH:mm")
    nonisolated(unsafe) private static let plainISO = ISO8601DateFormatter()
    nonisolated(unsafe) private static let fractionalISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let standardPeriods = ["1m", "3m", "5m", "10m", "15m", "20m", "30m", "45m", "60m", "90m", "120m",
                                  "1d", "2d", "3d", "5d", "1w", "2w", "3w", "1mo", "2mo", "3mo", "6mo", "12mo"]

    static func number(_ value: Double?) -> String {
        value.map { decimal.string(from: NSNumber(value: $0)) ?? "—" } ?? "—"
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return (value > 0 ? "+" : "") + number(value) + "%"
    }

    /// 万 and 亿 the way the readouts abbreviate volume and amounts.
    static func compact(_ value: Double?) -> String {
        guard let value else { return "—" }
        let magnitude = abs(value)
        if magnitude >= 100_000_000 { return number(value / 100_000_000) + "亿" }
        if magnitude >= 10_000 { return number(value / 10_000) + "万" }
        return number(magnitude < 0.005 ? 0 : value)
    }

    static func date(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        return fractionalISO.date(from: iso) ?? plainISO.date(from: iso)
    }

    static func clock(_ date: Date?) -> String {
        date.map { full.string(from: $0) } ?? "—"
    }

    static func clock(_ iso: String?) -> String { clock(date(iso)) }

    static func clock(epoch: Double?) -> String {
        epoch.map { clock(Date(timeIntervalSince1970: $0)) } ?? "—"
    }

    static func day(_ date: Date?) -> String {
        date.map { dayOnly.string(from: $0) } ?? "—"
    }

    static func day(_ iso: String?) -> String { day(date(iso)) }

    static func day(epoch: Double?) -> String {
        epoch.map { day(Date(timeIntervalSince1970: $0)) } ?? "—"
    }

    /// A short stamp for rows: today's entries show only the time.
    static func stamp(_ epoch: Double?) -> String {
        guard let epoch else { return "—" }
        return brief.string(from: Date(timeIntervalSince1970: epoch))
    }

    static func ago(_ date: Date?) -> String {
        guard let date else { return "—" }
        let seconds = -date.timeIntervalSinceNow
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86400 { return "\(Int(seconds / 3600)) 小时前" }
        return "\(Int(seconds / 86400)) 天前"
    }

    static func periodName(_ period: String) -> String {
        switch period {
        case "1d": return "日线"
        case "1w": return "周线"
        case "1mo": return "月线"
        case "3mo": return "季线"
        case "6mo": return "半年线"
        case "12mo": return "年线"
        default: break
        }
        let digits = period.hasSuffix("mo") ? period.dropLast(2) : period.dropLast()
        guard let count = Int(digits) else { return period }
        if period.hasSuffix("mo") { return "\(count)月" }
        if period.hasSuffix("m") { return "\(count)分钟" }
        if period.hasSuffix("d") { return "\(count)日" }
        if period.hasSuffix("w") { return "\(count)周" }
        return period
    }
}
