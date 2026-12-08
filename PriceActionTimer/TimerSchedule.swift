import Foundation

/// The shared calendar rules for starting timers and aligning their cycles.
nonisolated struct TimerSchedule: Sendable {
    let profile: TimerProfile

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = profile.timezone
        return calendar
    }

    func activeWindow(at date: Date) -> DateInterval? {
        let today = calendar.startOfDay(for: date)
        if let todayWindow = window(startingOn: today),
           date >= todayWindow.start, date < todayWindow.end {
            return todayWindow
        }

        // Cross-midnight sessions opened on the previous calendar day stay active until their next-day close.
        if profile.isOvernightWindow,
           let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
           let previousWindow = window(startingOn: yesterday),
           date >= previousWindow.start, date < previousWindow.end {
            return previousWindow
        }

        return nil
    }

    /// Returns the active window if currently open, otherwise the next upcoming session window.
    func nextWindow(after date: Date) -> DateInterval? {
        if let active = activeWindow(at: date) { return active }

        let today = calendar.startOfDay(for: date)
        // Scan up to 14 days so single-weekday schedules still find next open across holidays.
        for offset in 0...14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let window = window(startingOn: day), window.start > date else { continue }
            return window
        }
        return nil
    }

    func nextStart(after date: Date) -> Date? {
        if activeWindow(at: date) != nil { return date }
        return nextWindow(after: date)?.start
    }

    /// Official regular-session open timestamp strictly inside `window`, if configured.
    func regularOpenDate(in window: DateInterval) -> Date? {
        guard let anchor = profile.regularOpen,
              let anchorMinutes = TimerProfile.minutesSinceMidnight(anchor) else {
            return nil
        }

        let startDay = calendar.startOfDay(for: window.start)
        let candidateDays: [Date]
        if let nextDay = calendar.date(byAdding: .day, value: 1, to: startDay) {
            candidateDays = [startDay, nextDay]
        } else {
            candidateDays = [startDay]
        }

        for day in candidateDays {
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = anchorMinutes / 60
            comps.minute = anchorMinutes % 60
            if let candidate = calendar.date(from: comps),
               candidate > window.start, candidate < window.end {
                return candidate
            }
        }
        return nil
    }

    /// Splits `window` at `regularOpen` (if present) so overnight/pre-open runs from `window.start`
    /// and regular-session bars reset their alignment at the official open.
    private func activeSegment(at date: Date, in window: DateInterval) -> DateInterval {
        guard let anchor = regularOpenDate(in: window) else { return window }
        if date < anchor {
            return DateInterval(start: window.start, end: anchor)
        }
        return DateInterval(start: anchor, end: window.end)
    }

    private func activeSegment(forDeadline deadline: Date, in window: DateInterval) -> DateInterval {
        guard let anchor = regularOpenDate(in: window) else { return window }
        if deadline <= anchor {
            return DateInterval(start: window.start, end: anchor)
        }
        return DateInterval(start: anchor, end: window.end)
    }

    func cycleDeadline(at date: Date, in window: DateInterval) -> Date {
        let segment = activeSegment(at: date, in: window)
        let elapsed = date.timeIntervalSince(segment.start)
        let cycle = floor(elapsed / profile.cycleDuration) + 1
        return min(segment.start.addingTimeInterval(cycle * profile.cycleDuration), segment.end)
    }

    /// Returns the largest configured higher-timeframe (in minutes, e.g. 60 or 15) closed by `deadline`,
    /// anchored to the active segment's open (session open before `regularOpen`, and `regularOpen` thereafter).
    func closingHigherTimeframeMinutes(for deadline: Date, in window: DateInterval) -> Int? {
        let eligible = profile.higherTimeframeAlertMinutes
            .filter { TimeInterval($0 * 60) > profile.cycleDuration }
            .sorted(by: >)
        guard !eligible.isEmpty else { return nil }

        let segment = activeSegment(forDeadline: deadline, in: window)
        let elapsedSeconds = Int(round(deadline.timeIntervalSince(segment.start)))
        guard elapsedSeconds > 0 else { return nil }
        return eligible.first { elapsedSeconds % ($0 * 60) == 0 }
    }

    /// Computes the optimal delay until the next meaningful state change (integer-second boundary,
    /// warning threshold, final-5s threshold, or cycle close).
    func nextTickDelay(at date: Date, in window: DateInterval) -> TimeInterval {
        let deadline = cycleDeadline(at: date, in: window)
        let remaining = deadline.timeIntervalSince(date)
        guard remaining > 0 else { return 0.02 }

        let warningThreshold = max(profile.warningLeadTime, TimerWarning.finalSecondsThreshold)
        let finalThreshold = TimerWarning.finalSecondsThreshold

        var candidates: [TimeInterval] = [remaining]

        // Align to the next displayed whole-second boundary (where ceil(remaining) decrements).
        let fractional = remaining.truncatingRemainder(dividingBy: 1)
        let toNextSecond = fractional > 0.02 ? fractional : 1.0
        candidates.append(toNextSecond)

        if remaining > warningThreshold {
            candidates.append(remaining - warningThreshold)
        }
        if remaining > finalThreshold {
            candidates.append(remaining - finalThreshold)
        }

        let shortest = candidates.min() ?? remaining
        // Tiny 5ms margin ensures wall time has crossed the boundary when the timer fires.
        return max(0.02, shortest + 0.005)
    }

    private func window(startingOn day: Date) -> DateInterval? {
        guard profile.isEnabled,
              profile.enabledWeekdays.contains(calendar.component(.weekday, from: day)),
              let startMinutes = TimerProfile.minutesSinceMidnight(profile.watchStart),
              let endMinutes = TimerProfile.minutesSinceMidnight(profile.watchEnd),
              startMinutes != endMinutes else { return nil }

        var startComponents = calendar.dateComponents([.year, .month, .day], from: day)
        startComponents.hour = startMinutes / 60
        startComponents.minute = startMinutes % 60
        guard let start = calendar.date(from: startComponents) else { return nil }

        let endDay: Date
        if startMinutes > endMinutes {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            endDay = nextDay
        } else {
            endDay = day
        }

        // For overnight 23h sessions, the trading date is the closing calendar day (e.g. Sun 18:00 -> Mon 17:00 = Mon).
        if profile.skipUSMarketHolidays, USMarketHolidays.isHoliday(endDay, in: calendar) {
            return nil
        }

        var endComponents = calendar.dateComponents([.year, .month, .day], from: endDay)
        endComponents.hour = endMinutes / 60
        endComponents.minute = endMinutes % 60
        guard let end = calendar.date(from: endComponents), end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}
