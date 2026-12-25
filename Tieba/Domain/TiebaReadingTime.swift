import Foundation

nonisolated enum TiebaReadingTime {
    static var localGregorianCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    static func date(fromUnixSeconds seconds: TimeInterval) -> Date? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        return validDate(Date(timeIntervalSince1970: seconds))
    }

    static func validDate(_ date: Date?) -> Date? {
        guard let date, date.timeIntervalSince1970.isFinite,
              date.timeIntervalSince1970 > 0, date.timeIntervalSince1970 < 253_402_300_800 else { return nil }
        return date
    }

    static func display(_ date: Date?, now: Date = .now, calendar: Calendar = localGregorianCalendar) -> String? {
        guard let date = validDate(date) else { return nil }
        let seconds = now.timeIntervalSince(date)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard let year = components.year, let month = components.month, let day = components.day,
              let hour = components.hour, let minute = components.minute else { return nil }
        let clock = String(format: "%02d:%02d", hour, minute)
        if seconds >= -60, calendar.isDate(date, inSameDayAs: now) {
            if seconds < 60 { return "刚刚" }
            if seconds < 3_600 { return "\(Int(seconds / 60))分钟前" }
            if seconds < 21_600 { return "\(Int(seconds / 3_600))小时前" }
            return "今天 \(clock)"
        }
        if seconds >= 0, let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 \(clock)"
        }
        let monthDay = String(format: "%02d-%02d", month, day)
        return year == calendar.component(.year, from: now)
            ? "\(monthDay) \(clock)" : "\(year)-\(monthDay) \(clock)"
    }

    static func absolute(_ date: Date, calendar: Calendar = localGregorianCalendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return "\(c.year ?? 0)年\(c.month ?? 0)月\(c.day ?? 0)日 \(String(format: "%02d:%02d:%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0))"
    }
}

nonisolated enum TiebaTimestampKind {
    case publication, latestReply, reply, message, reading, recorded
    var label: String {
        switch self {
        case .publication: "发布"
        case .latestReply: "最后回复"
        case .reply: "回复"
        case .message: "消息"
        case .reading: "浏览"
        case .recorded: "记录时间"
        }
    }
}
