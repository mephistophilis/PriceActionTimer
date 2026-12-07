import Foundation

/// Full-day US market closure calendar (NYSE / Nasdaq holiday schedule).
/// Uses algorithmic date rules (including Meeus/Jones/Butcher Easter for Good Friday) so it works for any year.
nonisolated enum USMarketHolidays {
    struct Holiday: Equatable, Sendable {
        let name: String
        let year: Int
        let month: Int
        let day: Int
    }

    static func holidayName(for date: Date, in calendar: Calendar) -> String? {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else { return nil }
        return holidays(forYear: year).first { $0.month == month && $0.day == day }?.name
    }

    static func isHoliday(_ date: Date, in calendar: Calendar) -> Bool {
        holidayName(for: date, in: calendar) != nil
    }

    /// Returns the next upcoming holiday on or after `date` in Eastern Time (for Settings UI display).
    static func nextHoliday(after date: Date = Date()) -> (name: String, date: Date)? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let today = cal.startOfDay(for: date)
        let year = cal.component(.year, from: today)

        for candidateYear in [year, year + 1] {
            for holiday in holidays(forYear: candidateYear) {
                var comps = DateComponents()
                comps.year = holiday.year
                comps.month = holiday.month
                comps.day = holiday.day
                if let holidayDate = cal.date(from: comps), holidayDate >= today {
                    return (holiday.name, holidayDate)
                }
            }
        }
        return nil
    }

    static func holidays(forYear year: Int) -> [Holiday] {
        var result: [Holiday] = []

        // 1. New Year's Day (Jan 1; observed Mon Jan 2 if Sun. Per NYSE Rule 7.2, Sat Jan 1 is NOT observed on prior Fri.)
        if let observed = observedHoliday(year: year, month: 1, day: 1, observeSaturdayOnFriday: false) {
            result.append(Holiday(name: "New Year's Day", year: observed.year, month: observed.month, day: observed.day))
        }

        // 2. Martin Luther King Jr. Day (3rd Monday of January)
        if let mlk = nthWeekday(3, weekday: 2, month: 1, year: year) {
            result.append(Holiday(name: "MLK Jr. Day", year: year, month: 1, day: mlk))
        }

        // 3. Presidents' Day / Washington's Birthday (3rd Monday of February)
        if let pres = nthWeekday(3, weekday: 2, month: 2, year: year) {
            result.append(Holiday(name: "Presidents' Day", year: year, month: 2, day: pres))
        }

        // 4. Good Friday (2 days before Easter Sunday)
        if let gf = goodFriday(year: year) {
            result.append(Holiday(name: "Good Friday", year: year, month: gf.month, day: gf.day))
        }

        // 5. Memorial Day (last Monday of May)
        if let mem = lastWeekday(weekday: 2, month: 5, year: year) {
            result.append(Holiday(name: "Memorial Day", year: year, month: 5, day: mem))
        }

        // 6. Juneteenth National Independence Day (June 19, observed Fri if Sat, Mon if Sun; since 2022)
        if year >= 2022, let juneteenth = observedHoliday(year: year, month: 6, day: 19, observeSaturdayOnFriday: true) {
            result.append(Holiday(name: "Juneteenth", year: juneteenth.year, month: juneteenth.month, day: juneteenth.day))
        }

        // 7. Independence Day (July 4, observed Fri if Sat, Mon if Sun)
        if let july4 = observedHoliday(year: year, month: 7, day: 4, observeSaturdayOnFriday: true) {
            result.append(Holiday(name: "Independence Day", year: july4.year, month: july4.month, day: july4.day))
        }

        // 8. Labor Day (1st Monday of September)
        if let labor = nthWeekday(1, weekday: 2, month: 9, year: year) {
            result.append(Holiday(name: "Labor Day", year: year, month: 9, day: labor))
        }

        // 9. Thanksgiving Day (4th Thursday of November)
        if let thx = nthWeekday(4, weekday: 5, month: 11, year: year) {
            result.append(Holiday(name: "Thanksgiving", year: year, month: 11, day: thx))
        }

        // 10. Christmas Day (Dec 25, observed Fri if Sat, Mon if Sun)
        if let xmas = observedHoliday(year: year, month: 12, day: 25, observeSaturdayOnFriday: true) {
            result.append(Holiday(name: "Christmas Day", year: xmas.year, month: xmas.month, day: xmas.day))
        }

        return result.sorted { ($0.month, $0.day) < ($1.month, $1.day) }
    }

    private static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private static func observedHoliday(
        year: Int,
        month: Int,
        day: Int,
        observeSaturdayOnFriday: Bool
    ) -> (year: Int, month: Int, day: Int)? {
        let cal = utcCalendar
        guard let base = cal.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let weekday = cal.component(.weekday, from: base) // 1 = Sun, 7 = Sat
        if weekday == 7 {
            guard observeSaturdayOnFriday,
                  let friday = cal.date(byAdding: .day, value: -1, to: base) else { return nil }
            let comps = cal.dateComponents([.year, .month, .day], from: friday)
            return (comps.year!, comps.month!, comps.day!)
        }
        if weekday == 1 {
            guard let monday = cal.date(byAdding: .day, value: 1, to: base) else { return nil }
            let comps = cal.dateComponents([.year, .month, .day], from: monday)
            return (comps.year!, comps.month!, comps.day!)
        }
        return (year, month, day)
    }

    private static func nthWeekday(_ n: Int, weekday: Int, month: Int, year: Int) -> Int? {
        let cal = utcCalendar
        guard let first = cal.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
        let firstWeekday = cal.component(.weekday, from: first)
        let offset = (weekday - firstWeekday + 7) % 7
        return 1 + offset + (n - 1) * 7
    }

    private static func lastWeekday(weekday: Int, month: Int, year: Int) -> Int? {
        let cal = utcCalendar
        guard let firstOfMonth = cal.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = cal.range(of: .day, in: .month, for: firstOfMonth),
              let lastDate = cal.date(from: DateComponents(year: year, month: month, day: range.count)) else {
            return nil
        }
        let lastWeekday = cal.component(.weekday, from: lastDate)
        let offset = (lastWeekday - weekday + 7) % 7
        return range.count - offset
    }

    /// Anonymous Gregorian algorithm for Easter Sunday, minus 2 days for Good Friday.
    private static func goodFriday(year: Int) -> (month: Int, day: Int)? {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = ((h + l - 7 * m + 114) % 31) + 1

        let cal = utcCalendar
        guard let easter = cal.date(from: DateComponents(year: year, month: month, day: day)),
              let friday = cal.date(byAdding: .day, value: -2, to: easter) else {
            return nil
        }
        let comps = cal.dateComponents([.month, .day], from: friday)
        return (comps.month!, comps.day!)
    }
}
