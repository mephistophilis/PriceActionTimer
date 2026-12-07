import Foundation

/// The shared calendar rules for starting timers and aligning their cycles.
struct TimerSchedule {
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

    func nextStart(after date: Date) -> Date? {
        if activeWindow(at: date) != nil { return date }

        let today = calendar.startOfDay(for: date)
        // Include the same weekday next week when today's window has closed.
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let window = window(startingOn: day), window.start > date else { continue }
            return window.start
        }
        return nil
    }

    func cycleDeadline(at date: Date, in window: DateInterval) -> Date {
        let elapsed = date.timeIntervalSince(window.start)
        let cycle = floor(elapsed / profile.cycleDuration) + 1
        return min(window.start.addingTimeInterval(cycle * profile.cycleDuration), window.end)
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

        var endComponents = calendar.dateComponents([.year, .month, .day], from: endDay)
        endComponents.hour = endMinutes / 60
        endComponents.minute = endMinutes % 60
        guard let end = calendar.date(from: endComponents), end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}
