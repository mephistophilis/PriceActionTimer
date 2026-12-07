//
//  TimerProfile.swift
//  PriceActionTimer
//
//  Created by Mephisto Mephisto on 2025/12/21.
//

import Foundation

nonisolated enum DurationFormatting {
    /// Human-readable cycle/remaining duration, e.g. `45s`, `5m`, `1m 30s`, `2h 15m`.
    static func humanReadable(_ seconds: TimeInterval, compactSpacing: Bool = false) -> String {
        let totalSeconds = Int(max(seconds, 0))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        let sep = compactSpacing ? "" : " "

        if hours > 0 {
            if minutes == 0 && secs == 0 {
                return "\(hours)h"
            }
            if secs == 0 {
                return "\(hours)h\(sep)\(minutes)m"
            }
            return "\(hours)h\(sep)\(minutes)m\(sep)\(secs)s"
        }
        if minutes == 0 {
            return "\(secs)s"
        }
        if secs == 0 {
            return "\(minutes)m"
        }
        return "\(minutes)m\(sep)\(secs)s"
    }

    /// Digital countdown label, e.g. `04:55` or `1:05:00` when >= 1 hour.
    static func digitalCountdown(_ seconds: TimeInterval) -> String {
        let totalSeconds = Int(ceil(max(seconds, 0)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    /// Relative wait duration until next market open, e.g. `42m`, `1h 15m`, `2d 1h`.
    static func relativeWait(_ seconds: TimeInterval) -> String {
        let totalSeconds = max(0, Int(ceil(seconds)))
        if totalSeconds < 60 {
            return "\(totalSeconds)s"
        }
        let totalMinutes = (totalSeconds + 59) / 60
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        }
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
    }
}

nonisolated enum MarketSchedulePreset: String, CaseIterable, Identifiable, Sendable {
    case usFutures23h
    case usEquities23h
    case usRegular

    var id: String { rawValue }

    var title: String {
        switch self {
        case .usFutures23h:
            return "US Futures 23h (CME)"
        case .usEquities23h:
            return "US Equities 23h"
        case .usRegular:
            return "US Regular (RTH)"
        }
    }

    var subtitle: String {
        switch self {
        case .usFutures23h:
            return "Sun 18:00 – Fri 17:00 ET · daily break 17:00–18:00"
        case .usEquities23h:
            return "Sun 21:00 – Fri 20:00 ET · daily break 20:00–21:00"
        case .usRegular:
            return "Mon–Fri 09:30 – 16:00 ET"
        }
    }

    var timezoneIdentifier: String {
        "America/New_York"
    }

    var enabledWeekdays: Set<Int> {
        switch self {
        case .usFutures23h, .usEquities23h:
            return [1, 2, 3, 4, 5] // Sun–Thu open days (runs through Fri close)
        case .usRegular:
            return [2, 3, 4, 5, 6] // Mon–Fri
        }
    }

    var watchStart: DateComponents {
        switch self {
        case .usFutures23h:
            return DateComponents(hour: 18, minute: 0)
        case .usEquities23h:
            return DateComponents(hour: 21, minute: 0)
        case .usRegular:
            return DateComponents(hour: 9, minute: 30)
        }
    }

    var watchEnd: DateComponents {
        switch self {
        case .usFutures23h:
            return DateComponents(hour: 17, minute: 0)
        case .usEquities23h:
            return DateComponents(hour: 20, minute: 0)
        case .usRegular:
            return DateComponents(hour: 16, minute: 0)
        }
    }

    static func matching(_ profile: TimerProfile) -> MarketSchedulePreset? {
        allCases.first { preset in
            profile.timezoneIdentifier == preset.timezoneIdentifier
                && profile.enabledWeekdays == preset.enabledWeekdays
                && TimerProfile.minutesSinceMidnight(profile.watchStart) == TimerProfile.minutesSinceMidnight(preset.watchStart)
                && TimerProfile.minutesSinceMidnight(profile.watchEnd) == TimerProfile.minutesSinceMidnight(preset.watchEnd)
        }
    }
}

nonisolated struct TimerProfile: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    var cycleDuration: TimeInterval
    var warningLeadTime: TimeInterval
    var isEnabled: Bool
    var watchStart: DateComponents
    var watchEnd: DateComponents
    var enabledWeekdays: Set<Int> // 1 = Sunday, 2 = Monday, ..., 7 = Saturday
    var timezoneIdentifier: String // Timezone identifier, e.g., "America/New_York"

    var timezone: TimeZone {
        TimeZone(identifier: timezoneIdentifier) ?? .current
    }

    static func minutesSinceMidnight(_ components: DateComponents) -> Int? {
        guard let hour = components.hour,
              let minute = components.minute,
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return nil
        }
        return hour * 60 + minute
    }

    var isOvernightWindow: Bool {
        guard let startMinutes = Self.minutesSinceMidnight(watchStart),
              let endMinutes = Self.minutesSinceMidnight(watchEnd) else {
            return false
        }
        return startMinutes > endMinutes
    }

    var hasValidWindow: Bool {
        guard let startMinutes = Self.minutesSinceMidnight(watchStart),
              let endMinutes = Self.minutesSinceMidnight(watchEnd) else {
            return false
        }
        return startMinutes != endMinutes
    }

    var schedulePreset: MarketSchedulePreset? {
        MarketSchedulePreset.matching(self)
    }

    mutating func apply(preset: MarketSchedulePreset) {
        timezoneIdentifier = preset.timezoneIdentifier
        enabledWeekdays = preset.enabledWeekdays
        watchStart = preset.watchStart
        watchEnd = preset.watchEnd
    }

    init(
        id: UUID = UUID(),
        cycleDuration: TimeInterval,
        warningLeadTime: TimeInterval,
        isEnabled: Bool = true,
        watchStart: DateComponents = DateComponents(hour: 9, minute: 30),
        watchEnd: DateComponents = DateComponents(hour: 16, minute: 0),
        enabledWeekdays: Set<Int> = [2, 3, 4, 5, 6], // Mon-Fri by default
        timezoneIdentifier: String = TimeZone.current.identifier
    ) {
        self.id = id
        self.cycleDuration = cycleDuration
        self.warningLeadTime = warningLeadTime
        self.isEnabled = isEnabled
        self.watchStart = watchStart
        self.watchEnd = watchEnd
        self.enabledWeekdays = enabledWeekdays
        self.timezoneIdentifier = timezoneIdentifier
    }

    static let initial = TimerProfile(
        cycleDuration: 60,
        warningLeadTime: 10,
        isEnabled: true,
        watchStart: DateComponents(hour: 9, minute: 30),
        watchEnd: DateComponents(hour: 16, minute: 0),
        enabledWeekdays: [2, 3, 4, 5, 6], // Mon-Fri
        timezoneIdentifier: TimeZone.current.identifier
    )

    func normalized() -> TimerProfile {
        var profile = self
        profile.cycleDuration = cycleDuration.isFinite ? min(max(60, cycleDuration), 86400) : 60
        profile.warningLeadTime = warningLeadTime.isFinite ? min(max(3, warningLeadTime), profile.cycleDuration) : 10
        return profile
    }

    var cycleLabel: String {
        DurationFormatting.humanReadable(cycleDuration, compactSpacing: true)
    }

    func timeRangeDescription(calendar: Calendar = .current) -> String {
        guard let startMinutes = Self.minutesSinceMidnight(watchStart),
              let endMinutes = Self.minutesSinceMidnight(watchEnd) else {
            return "No window set"
        }

        let startStr = String(format: "%02d:%02d", startMinutes / 60, startMinutes % 60)
        let endStr = String(format: "%02d:%02d", endMinutes / 60, endMinutes % 60)
        let nextDaySuffix = startMinutes > endMinutes ? " +1d" : ""

        // Show timezone abbreviation if not local
        if timezone.identifier != TimeZone.current.identifier {
            let tzAbbr = timezone.abbreviation() ?? timezone.identifier
            return "Open \(startStr) · Close \(endStr)\(nextDaySuffix) (\(tzAbbr))"
        }

        return "Open \(startStr) · Close \(endStr)\(nextDaySuffix)"
    }

    func generatedName(calendar: Calendar = .current) -> String {
        let timeRange = timeRangeDescription(calendar: calendar)
        return "\(cycleLabel) · Warn \(Int(warningLeadTime))s · \(timeRange)"
    }
}
