import Foundation
import Testing
@testable import PriceActionTimer

@MainActor
struct PriceActionTimerTests {
    @Test func finalCycleEndsAtCloseAndWarnsBeforeClose() {
        let profile = makeProfile(cycle: 86400)
        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: profile, notify: { warnings.append($0) })

        manager.update(at: date("2026-09-02T15:59:55Z"))
        #expect(manager.remainingTime == 5)
        #expect(manager.displayedWarningSeconds == 5)
        #expect(manager.phase == .warning)
        #expect(warnings.count == 1)
        #expect(warnings.first?.kind == .finalSeconds)

        manager.update(at: date("2026-09-02T16:00:00Z"))
        #expect(manager.phase == .idle)
        #expect(warnings.count == 1)
    }

    @Test func partialFinalCycleIsTruncatedAtClose() {
        var profile = makeProfile(cycle: 300)
        profile.watchEnd = DateComponents(hour: 16, minute: 2)
        let manager = TimerManager(profile: profile, notify: { _ in })
        manager.update(at: date("2026-09-02T16:01:00Z"))
        #expect(manager.remainingTime == 60)
    }

    @Test func changingCycleImmediatelyRealignsDeadline() {
        var profile = makeProfile(cycle: 300)
        let manager = TimerManager(profile: profile, notify: { _ in })
        let now = date("2026-09-02T09:32:20Z")
        manager.update(at: now)
        #expect(manager.remainingTime == 160)

        profile.cycleDuration = 60
        manager.apply(profile: profile)
        manager.update(at: now)
        #expect(manager.cycleDuration == 60)
        #expect(manager.remainingTime == 40)
    }

    @Test func changingOpenTimeRealignsCycleAnchor() {
        var profile = makeProfile(cycle: 300)
        let manager = TimerManager(profile: profile, notify: { _ in })
        let now = date("2026-09-02T09:32:20Z")
        manager.update(at: now)
        profile.watchStart = DateComponents(hour: 9, minute: 31)
        manager.apply(profile: profile)
        manager.update(at: now)
        #expect(manager.remainingTime == 220)
    }

    @Test func warningIsEmittedOncePerDeadline() {
        let profile = makeProfile()
        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: profile, notify: { warnings.append($0) })
        manager.update(at: date("2026-09-02T09:30:50Z"))
        manager.apply(profile: profile)
        manager.update(at: date("2026-09-02T09:30:51Z"))
        #expect(warnings.count == 1)
        #expect(warnings.first?.kind == .initial)
        var edited = profile
        edited.warningLeadTime = 11
        manager.apply(profile: edited)
        manager.update(at: date("2026-09-02T09:30:52Z"))
        #expect(warnings.count == 1)
        manager.update(at: date("2026-09-02T09:31:00Z"))
        #expect(manager.remainingTime == 60)
        #expect(manager.phase == .running)
        #expect(warnings.count == 1)
        manager.update(at: date("2026-09-02T09:31:50Z"))
        #expect(warnings.count == 2)
        #expect(warnings.last?.kind == .initial)
    }

    @Test func warningMovesFromInitialToFinalSecondsOncePerDeadline() {
        let profile = makeProfile()
        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: profile, notify: { warnings.append($0) })

        manager.update(at: date("2026-09-02T09:30:50Z"))
        #expect(manager.remainingTime == 10)
        #expect(warnings.map(\.kind) == [.initial])

        manager.update(at: date("2026-09-02T09:30:54Z").addingTimeInterval(0.5))
        #expect(manager.remainingTime > 5)
        #expect(warnings.map(\.kind) == [.initial])

        manager.update(at: date("2026-09-02T09:30:55Z"))
        #expect(manager.remainingTime == 5)
        #expect(warnings.map(\.kind) == [.initial, .finalSeconds])

        for offset in [0.2, 0.8, 2.9, 4.9] {
            manager.update(at: date("2026-09-02T09:30:55Z").addingTimeInterval(offset))
        }
        var edited = profile
        edited.warningLeadTime = 20
        manager.apply(profile: edited)
        manager.update(at: date("2026-09-02T09:30:59Z").addingTimeInterval(0.9))
        #expect(warnings.map(\.kind) == [.initial, .finalSeconds])

        manager.update(at: date("2026-09-02T09:31:00Z"))
        #expect(manager.phase == .running)
        manager.update(at: date("2026-09-02T09:31:50Z"))
        manager.update(at: date("2026-09-02T09:31:55Z"))
        #expect(warnings.map(\.kind) == [.initial, .finalSeconds, .initial, .finalSeconds])
    }

    @Test func startingInsideFinalSecondsEmitsOnlyFinalWarning() {
        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: makeProfile(), notify: { warnings.append($0) })

        manager.update(at: date("2026-09-02T09:30:57Z"))

        #expect(manager.phase == .warning)
        #expect(warnings.map(\.kind) == [.finalSeconds])
        manager.update(at: date("2026-09-02T09:30:58Z"))
        #expect(warnings.map(\.kind) == [.finalSeconds])
    }

    @Test func shortWarningLeadStillEntersWarningAtFiveSeconds() {
        var profile = makeProfile()
        profile.warningLeadTime = 3
        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: profile, notify: { warnings.append($0) })

        manager.update(at: date("2026-09-02T09:30:54Z"))
        #expect(manager.remainingTime == 6)
        #expect(manager.phase == .running)
        #expect(warnings.isEmpty)

        manager.update(at: date("2026-09-02T09:30:55Z"))
        #expect(manager.phase == .warning)
        #expect(warnings.map(\.kind) == [.finalSeconds])
        manager.update(at: date("2026-09-02T09:30:56Z"))
        #expect(warnings.map(\.kind) == [.finalSeconds])
        manager.update(at: date("2026-09-02T09:30:57Z"))
        #expect(warnings.map(\.kind) == [.finalSeconds])
    }

    @Test func delayedTicksSkipExpiredWarnings() {
        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: makeProfile(), notify: { warnings.append($0) })
        manager.update(at: date("2026-09-02T09:30:49Z"))
        manager.update(at: date("2026-09-02T09:34:01Z"))
        #expect(manager.remainingTime == 59)
        #expect(manager.phase == .running)
        #expect(warnings.isEmpty)
        manager.update(at: date("2026-09-02T09:34:51Z"))
        #expect(warnings.count == 1)
        #expect(manager.displayedWarningSeconds == 9)
        #expect(warnings.first?.kind == .initial)
    }

    @Test func timezoneAndEnabledWeekdaysUseTheProfileCalendar() {
        var profile = makeProfile()
        profile.timezoneIdentifier = "America/New_York"
        let manager = TimerManager(profile: profile, notify: { _ in })
        manager.update(at: date("2026-09-02T13:30:00Z"))
        #expect(manager.phase == .running)
        #expect(manager.remainingTime == 60)
        manager.update(at: date("2026-09-05T13:30:00Z"))
        #expect(manager.phase == .idle)
    }

    @Test func nextStartIncludesTheSameWeekdayNextWeek() {
        var profile = makeProfile()
        profile.enabledWeekdays = [4]
        let next = TimerSchedule(profile: profile).nextStart(after: date("2026-09-02T16:00:00Z"))
        #expect(next == date("2026-09-09T09:30:00Z"))
    }

    @Test func nextStartPreservesLocalOpeningTimeAcrossDaylightSaving() {
        var profile = makeProfile()
        profile.timezoneIdentifier = "America/New_York"
        let next = TimerSchedule(profile: profile).nextStart(after: date("2026-03-06T21:00:00Z"))
        #expect(next == date("2026-03-09T13:30:00Z"))
    }

    @Test func invalidOrDisabledWindowsHaveNoScheduledStart() {
        var profile = makeProfile()
        let now = date("2026-09-02T09:30:00Z")
        profile.watchEnd = profile.watchStart
        #expect(TimerSchedule(profile: profile).nextStart(after: now) == nil)
        #expect(TimerSchedule(profile: profile).activeWindow(at: now) == nil)
        profile.watchEnd = DateComponents(hour: 25, minute: 0)
        #expect(TimerSchedule(profile: profile).nextStart(after: now) == nil)
        profile = makeProfile()
        profile.enabledWeekdays = []
        #expect(TimerSchedule(profile: profile).nextStart(after: now) == nil)
        profile = makeProfile()
        profile.isEnabled = false
        #expect(TimerSchedule(profile: profile).nextStart(after: now) == nil)
    }

    @Test func usFutures23HourScheduleRunsSundayOpenThroughFridayCloseWithDailyBreak() {
        var profile = makeProfile(cycle: 300)
        profile.apply(preset: .usFutures23h)
        let schedule = TimerSchedule(profile: profile)
        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: profile, notify: { warnings.append($0) })

        // Sunday 17:59:59 EDT (before open)
        manager.update(at: date("2026-09-06T21:59:59Z"))
        #expect(manager.phase == .idle)
        #expect(schedule.nextStart(after: date("2026-09-06T21:59:59Z")) == date("2026-09-06T22:00:00Z"))

        // Sunday 18:00:00 EDT open
        manager.update(at: date("2026-09-06T22:00:00Z"))
        #expect(manager.phase == .running)
        #expect(manager.remainingTime == 300)

        // Monday 00:00:00 EDT (midnight crossing inside Sunday's session)
        manager.update(at: date("2026-09-07T04:00:00Z"))
        #expect(manager.phase == .running)
        #expect(manager.remainingTime == 300)

        // Monday 16:59:55 EDT (5s before daily maintenance break)
        manager.update(at: date("2026-09-07T20:59:55Z"))
        #expect(manager.phase == .warning)
        #expect(manager.remainingTime == 5)
        #expect(warnings.last?.kind == .finalSeconds)

        // Monday 17:00:00 EDT (daily 1-hour maintenance pause 17:00-18:00 EDT)
        manager.update(at: date("2026-09-07T21:00:00Z"))
        #expect(manager.phase == .idle)
        #expect(schedule.nextStart(after: date("2026-09-07T21:00:00Z")) == date("2026-09-07T22:00:00Z"))

        // Monday 18:00:00 EDT reopen
        manager.update(at: date("2026-09-07T22:00:00Z"))
        #expect(manager.phase == .running)
        #expect(manager.remainingTime == 300)

        // Friday 09:30:00 EDT & 16:59:55 EDT (continuation of Thursday's session)
        manager.update(at: date("2026-09-11T13:30:00Z"))
        #expect(manager.phase == .running)
        manager.update(at: date("2026-09-11T20:59:55Z"))
        #expect(manager.phase == .warning)
        #expect(manager.remainingTime == 5)

        // Friday 17:00:00 EDT (weekend close) -> next open is Sunday 18:00 EDT
        manager.update(at: date("2026-09-11T21:00:00Z"))
        #expect(manager.phase == .idle)
        #expect(schedule.nextStart(after: date("2026-09-11T21:00:00Z")) == date("2026-09-13T22:00:00Z"))

        // Saturday remains closed
        manager.update(at: date("2026-09-12T16:00:00Z"))
        #expect(manager.phase == .idle)
        #expect(schedule.nextStart(after: date("2026-09-12T16:00:00Z")) == date("2026-09-13T22:00:00Z"))
    }

    @Test func usEquities23HourScheduleRunsSunday2100ThroughFriday2000ET() {
        var profile = makeProfile(cycle: 300)
        profile.apply(preset: .usEquities23h)
        let schedule = TimerSchedule(profile: profile)
        let manager = TimerManager(profile: profile, notify: { _ in })

        // Sunday 20:59:59 EDT (before 21:00 open)
        manager.update(at: date("2026-09-07T00:59:59Z"))
        #expect(manager.phase == .idle)
        #expect(schedule.nextStart(after: date("2026-09-07T00:59:59Z")) == date("2026-09-07T01:00:00Z"))

        // Sunday 21:00:00 EDT open
        manager.update(at: date("2026-09-07T01:00:00Z"))
        #expect(manager.phase == .running)
        #expect(manager.remainingTime == 300)

        // Monday 19:59:55 EDT (5s before 20:00 maintenance pause)
        manager.update(at: date("2026-09-07T23:59:55Z"))
        #expect(manager.phase == .warning)
        #expect(manager.remainingTime == 5)

        // Monday 20:00:00 EDT pause -> resumes Monday 21:00:00 EDT
        manager.update(at: date("2026-09-08T00:00:00Z"))
        #expect(manager.phase == .idle)
        #expect(schedule.nextStart(after: date("2026-09-08T00:00:00Z")) == date("2026-09-08T01:00:00Z"))

        // Friday 19:59:50 EDT (still in Thursday's session)
        manager.update(at: date("2026-09-11T23:59:50Z"))
        #expect(manager.phase == .warning)
        #expect(manager.remainingTime == 10)

        // Friday 20:00:00 EDT weekend close -> next open Sunday 21:00:00 EDT
        manager.update(at: date("2026-09-12T00:00:00Z"))
        #expect(manager.phase == .idle)
        #expect(schedule.nextStart(after: date("2026-09-12T00:00:00Z")) == date("2026-09-14T01:00:00Z"))
    }

    @Test func us23HourSchedulePreservesEasternTimeAcrossDSTTransitions() {
        var futures = makeProfile(cycle: 300)
        futures.apply(preset: .usFutures23h)
        let futuresSchedule = TimerSchedule(profile: futures)

        // Spring forward: Fri 2026-03-06 17:00 EST (22:00Z) -> Sun 2026-03-08 18:00 EDT (22:00Z, 48h later)
        #expect(futuresSchedule.nextStart(after: date("2026-03-06T22:00:00Z")) == date("2026-03-08T22:00:00Z"))
        // Fall back: Fri 2026-10-30 17:00 EDT (21:00Z) -> Sun 2026-11-01 18:00 EST (23:00Z, 50h later)
        #expect(futuresSchedule.nextStart(after: date("2026-10-30T21:00:00Z")) == date("2026-11-01T23:00:00Z"))

        var equities = makeProfile(cycle: 300)
        equities.apply(preset: .usEquities23h)
        let equitiesSchedule = TimerSchedule(profile: equities)

        // Spring forward: Fri 2026-03-06 20:00 EST (Mar 7 01:00Z) -> Sun 2026-03-08 21:00 EDT (Mar 9 01:00Z)
        #expect(equitiesSchedule.nextStart(after: date("2026-03-07T01:00:00Z")) == date("2026-03-09T01:00:00Z"))
        // Fall back: Fri 2026-10-30 20:00 EDT (Oct 31 00:00Z) -> Sun 2026-11-01 21:00 EST (Nov 2 02:00Z)
        #expect(equitiesSchedule.nextStart(after: date("2026-10-31T00:00:00Z")) == date("2026-11-02T02:00:00Z"))

        // Overnight session straddling a DST transition itself still closes at exact wall-clock 17:00 local time.
        var straddle = futures
        straddle.enabledWeekdays = [7] // Saturday
        let straddleSchedule = TimerSchedule(profile: straddle)
        let springWindow = straddleSchedule.activeWindow(at: date("2026-03-08T12:00:00Z"))
        #expect(springWindow == DateInterval(start: date("2026-03-07T23:00:00Z"), end: date("2026-03-08T21:00:00Z")))
        let fallWindow = straddleSchedule.activeWindow(at: date("2026-11-01T12:00:00Z"))
        #expect(fallWindow == DateInterval(start: date("2026-10-31T22:00:00Z"), end: date("2026-11-01T22:00:00Z")))
    }

    @Test func overnightCyclesRemainAnchoredToSessionOpenAcrossMidnight() {
        var profile = makeProfile(cycle: 420) // 7m does not divide 6h evenly
        profile.watchStart = DateComponents(hour: 18, minute: 0)
        profile.watchEnd = DateComponents(hour: 17, minute: 0)
        profile.enabledWeekdays = [1] // Sunday

        let manager = TimerManager(profile: profile, notify: { _ in })
        // 18:00Z + 52 * 7m = 00:04:00Z
        manager.update(at: date("2026-09-06T23:59:00Z"))
        #expect(manager.remainingTime == 300)
        manager.update(at: date("2026-09-07T00:00:00Z"))
        #expect(manager.remainingTime == 240)
        manager.update(at: date("2026-09-07T00:03:55Z"))
        #expect(manager.phase == .warning)
        #expect(manager.remainingTime == 5)
    }

    @Test func schedulePresetsApplyMatchAndFormatOvernightIndicator() {
        var profile = makeProfile(cycle: 300)
        #expect(profile.schedulePreset == nil)
        #expect(!profile.isOvernightWindow)
        #expect(!profile.timeRangeDescription().contains("+1d"))

        profile.apply(preset: .usFutures23h)
        #expect(profile.schedulePreset == .usFutures23h)
        #expect(profile.isOvernightWindow)
        #expect(profile.hasValidWindow)
        #expect(profile.cycleDuration == 300)
        #expect(profile.timeRangeDescription().contains("Open 18:00 · Close 17:00 +1d"))

        profile.apply(preset: .usEquities23h)
        #expect(profile.schedulePreset == .usEquities23h)
        #expect(profile.isOvernightWindow)
        #expect(profile.timeRangeDescription().contains("Open 21:00 · Close 20:00 +1d"))

        profile.apply(preset: .usRegular)
        #expect(profile.schedulePreset == .usRegular)
        #expect(!profile.isOvernightWindow)
        #expect(profile.timeRangeDescription().contains("Open 09:30 · Close 16:00"))
        #expect(!profile.timeRangeDescription().contains("+1d"))

        profile.watchEnd = DateComponents(hour: 16, minute: 30)
        #expect(profile.schedulePreset == nil)
    }

    @Test func profileNormalizationKeepsRuntimeAndStoredValuesConsistent() {
        var profile = makeProfile(cycle: 1)
        profile.warningLeadTime = 500
        let normalized = profile.normalized()
        #expect(normalized.cycleDuration == 60)
        #expect(normalized.warningLeadTime == 60)
        profile.cycleDuration = .infinity
        profile.warningLeadTime = .nan
        #expect(profile.normalized().cycleDuration == 60)
        #expect(profile.normalized().warningLeadTime == 10)
    }

    @Test func durationFormattingIsConsistentAcrossUnits() {
        #expect(DurationFormatting.humanReadable(45) == "45s")
        #expect(DurationFormatting.humanReadable(300) == "5m")
        #expect(DurationFormatting.humanReadable(90) == "1m 30s")
        #expect(DurationFormatting.humanReadable(90, compactSpacing: true) == "1m30s")
        #expect(DurationFormatting.humanReadable(3600) == "1h")
        #expect(DurationFormatting.humanReadable(5400) == "1h 30m")

        #expect(DurationFormatting.digitalCountdown(5) == "00:05")
        #expect(DurationFormatting.digitalCountdown(299.1) == "05:00")
        #expect(DurationFormatting.digitalCountdown(3665) == "1:01:05")

        #expect(DurationFormatting.relativeWait(45) == "45s")
        #expect(DurationFormatting.relativeWait(2520) == "42m")
        #expect(DurationFormatting.relativeWait(4500) == "1h 15m")
        #expect(DurationFormatting.relativeWait(49 * 3600) == "2d 1h")
    }

    @Test func nextTickDelayAlignsToSecondAndWarningBoundaries() throws {
        var profile = makeProfile(cycle: 300)
        profile.warningLeadTime = 10
        let schedule = TimerSchedule(profile: profile)
        let window = try #require(schedule.activeWindow(at: date("2026-09-02T09:30:00Z")))

        // Mid-second: aligns to next whole second (0.4s away + 5ms margin)
        let midSecond = date("2026-09-02T09:30:00Z").addingTimeInterval(0.6)
        let midDelay = schedule.nextTickDelay(at: midSecond, in: window)
        #expect(abs(midDelay - 0.405) < 0.001)

        // Exact whole second: next tick is 1.0s + 5ms away (not 250ms)
        let exactSecond = date("2026-09-02T09:30:05Z")
        let exactDelay = schedule.nextTickDelay(at: exactSecond, in: window)
        #expect(abs(exactDelay - 1.005) < 0.001)

        // Fractional distance to warning threshold (10.3s remaining -> wakes at 10.0s in 0.305s)
        let nearWarning = date("2026-09-02T09:34:49Z").addingTimeInterval(0.7)
        let warningDelay = schedule.nextTickDelay(at: nearWarning, in: window)
        #expect(abs(warningDelay - 0.305) < 0.001)

        // Fractional distance to deadline (0.2s remaining -> wakes at 0.205s)
        let nearEnd = date("2026-09-02T09:34:59Z").addingTimeInterval(0.8)
        let endDelay = schedule.nextTickDelay(at: nearEnd, in: window)
        #expect(abs(endDelay - 0.205) < 0.001)
    }

    @Test func menuBarIconQuantizesAndCachesByBucketStagePauseAndMute() {
        MenuBarCircleImage.clearCache()
        #expect(MenuBarCircleImage.bucket(for: -0.5) == 0)
        #expect(MenuBarCircleImage.bucket(for: 0.254) == 25)
        #expect(MenuBarCircleImage.bucket(for: 0.259) == 25)
        #expect(MenuBarCircleImage.bucket(for: 1.5) == 100)

        let first = MenuBarCircleImage.image(bucket: 25, stage: .running)
        let second = MenuBarCircleImage.image(bucket: 25, stage: .running)
        let differentStage = MenuBarCircleImage.image(bucket: 25, stage: .warning)
        let differentBucket = MenuBarCircleImage.image(bucket: 26, stage: .running)
        let muted = MenuBarCircleImage.image(bucket: 25, stage: .running, isPaused: false, isMuted: true)
        let paused = MenuBarCircleImage.image(bucket: nil, stage: .idle, isPaused: true, isMuted: false)
        #expect(first === second)
        #expect(first !== differentStage)
        #expect(first !== differentBucket)
        #expect(first !== muted)
        #expect(first !== paused)
    }

    @Test func usMarketHolidaysCoverAll2026ClosuresAndNYSENewYearsRule() {
        let holidays2026 = USMarketHolidays.holidays(forYear: 2026).map { ($0.month, $0.day, $0.name) }
        #expect(holidays2026.count == 10)
        #expect(holidays2026[0] == (1, 1, "New Year's Day"))
        #expect(holidays2026[1] == (1, 19, "MLK Jr. Day"))
        #expect(holidays2026[2] == (2, 16, "Presidents' Day"))
        #expect(holidays2026[3] == (4, 3, "Good Friday"))
        #expect(holidays2026[4] == (5, 25, "Memorial Day"))
        #expect(holidays2026[5] == (6, 19, "Juneteenth"))
        #expect(holidays2026[6] == (7, 3, "Independence Day")) // Jul 4 is Sat -> Fri Jul 3
        #expect(holidays2026[7] == (9, 7, "Labor Day"))
        #expect(holidays2026[8] == (11, 26, "Thanksgiving"))
        #expect(holidays2026[9] == (12, 25, "Christmas Day"))

        // NYSE Rule 7.2: Saturday Jan 1, 2028 is NOT observed on Friday Dec 31, 2027.
        var nyCal = Calendar(identifier: .gregorian)
        nyCal.timeZone = TimeZone(identifier: "America/New_York")!
        let dec31_2027 = nyCal.date(from: DateComponents(year: 2027, month: 12, day: 31, hour: 12))!
        #expect(!USMarketHolidays.isHoliday(dec31_2027, in: nyCal))
    }

    @Test func skipUSMarketHolidaysSkipsHolidayTradeDatesForBothRTHAnd23HourSessions() {
        // 1. US Equities 23h across Labor Day 2026 (Mon Sep 7):
        // Sun Sep 6 21:00 EDT -> Mon Sep 7 20:00 EDT has trade date Monday Sep 7 -> skipped!
        var eq23 = makeProfile(cycle: 300)
        eq23.apply(preset: .usEquities23h)
        eq23.skipUSMarketHolidays = true
        let eqSchedule = TimerSchedule(profile: eq23)

        // Sun Sep 6 22:00 EDT (2026-09-07T02:00:00Z) should be closed; next open is Mon Sep 7 21:00 EDT (2026-09-08T01:00:00Z)
        #expect(eqSchedule.activeWindow(at: date("2026-09-07T02:00:00Z")) == nil)
        #expect(eqSchedule.nextStart(after: date("2026-09-07T02:00:00Z")) == date("2026-09-08T01:00:00Z"))

        // Good Friday 2026 (Fri Apr 3): Thu Apr 2 21:00 EDT -> Fri Apr 3 20:00 EDT skipped -> next open Sun Apr 5 21:00 EDT (Apr 6 01:00Z)
        #expect(eqSchedule.activeWindow(at: date("2026-04-03T14:00:00Z")) == nil)
        #expect(eqSchedule.nextStart(after: date("2026-04-03T01:00:00Z")) == date("2026-04-06T01:00:00Z"))

        // 2. US Regular (RTH) across Thanksgiving 2026 (Thu Nov 26, EST = UTC-5)
        var rth = makeProfile(cycle: 300)
        rth.apply(preset: .usRegular)
        rth.skipUSMarketHolidays = true
        let rthSchedule = TimerSchedule(profile: rth)

        // Thu Nov 26 10:00 EST (15:00Z) is closed -> next open Fri Nov 27 09:30 EST (14:30Z)
        #expect(rthSchedule.activeWindow(at: date("2026-11-26T15:00:00Z")) == nil)
        #expect(rthSchedule.nextStart(after: date("2026-11-26T15:00:00Z")) == date("2026-11-27T14:30:00Z"))
    }

    @Test func higherTimeframeAlertsAnchorToOpenTimeAndRouteDistinctInitialSound() {
        var profile = makeProfile(cycle: 300) // 5m, default Open 09:30 UTC
        profile.higherTimeframeAlertMinutes = [15, 60]

        var warnings: [TimerWarning] = []
        let manager = TimerManager(profile: profile, notify: { warnings.append($0) })

        // Closing 09:35 (5m after 09:30 open -> regular 5m bar)
        manager.update(at: date("2026-09-02T09:34:50Z"))
        #expect(manager.closingHigherTimeframeMinutes == nil)
        #expect(manager.higherTimeframeBadge == nil)
        #expect(warnings.last?.higherTimeframeMinutes == nil)

        // Closing 09:45 (15m after 09:30 open)
        manager.update(at: date("2026-09-02T09:44:50Z"))
        #expect(manager.closingHigherTimeframeMinutes == 15)
        #expect(manager.higherTimeframeBadge == "15m")
        #expect(warnings.last?.higherTimeframeMinutes == 15)

        // Closing 10:00 (30m after 09:30 open -> 15m only, NOT 1h!)
        manager.update(at: date("2026-09-02T09:59:50Z"))
        #expect(manager.closingHigherTimeframeMinutes == 15)
        #expect(manager.higherTimeframeBadge == "15m")
        #expect(warnings.last?.higherTimeframeMinutes == 15)

        // Closing 10:30 (60m after 09:30 open -> 1h!)
        manager.update(at: date("2026-09-02T10:29:50Z"))
        #expect(manager.closingHigherTimeframeMinutes == 60)
        #expect(manager.higherTimeframeBadge == "1h")
        #expect(warnings.last?.higherTimeframeMinutes == 60)

        // Custom 10:30 open -> 11:00 is 15m, 11:30 is 1h; custom 10:05 open -> 10:20 is 15m, 11:05 is 1h
        var open1030 = makeProfile(cycle: 300)
        open1030.watchStart = DateComponents(hour: 10, minute: 30)
        open1030.higherTimeframeAlertMinutes = [15, 60]
        let m1030 = TimerManager(profile: open1030, notify: { _ in })
        m1030.update(at: date("2026-09-02T10:59:50Z"))
        #expect(m1030.closingHigherTimeframeMinutes == 15)
        m1030.update(at: date("2026-09-02T11:29:50Z"))
        #expect(m1030.closingHigherTimeframeMinutes == 60)

        var open1005 = makeProfile(cycle: 300)
        open1005.watchStart = DateComponents(hour: 10, minute: 5)
        open1005.higherTimeframeAlertMinutes = [15, 60]
        let m1005 = TimerManager(profile: open1005, notify: { _ in })
        m1005.update(at: date("2026-09-02T10:14:50Z")) // 10m after 10:05 -> not 15m
        #expect(m1005.closingHigherTimeframeMinutes == nil)
        m1005.update(at: date("2026-09-02T10:19:50Z")) // 15m after 10:05 -> 15m
        #expect(m1005.closingHigherTimeframeMinutes == 15)
        m1005.update(at: date("2026-09-02T11:04:50Z")) // 60m after 10:05 -> 1h
        #expect(m1005.closingHigherTimeframeMinutes == 60)

        // Verify sound routing uses higherTimeframeSoundName on initial warning and finalSecondsSoundName at 5s
        let suiteName = "HTFSoundTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var played: [String] = []
        let settings = TimerSoundSettings(userDefaults: defaults)
        settings.initialSoundName = "Glass"
        settings.finalSecondsSoundName = "Ping"
        settings.higherTimeframeSoundName = "Hero"
        let player = TimerSoundPlayer(settings: settings, playSystemSound: { played.append($0) })

        player.play(TimerWarning(profileID: profile.id, kind: .initial, higherTimeframeMinutes: nil))
        player.play(TimerWarning(profileID: profile.id, kind: .initial, higherTimeframeMinutes: 15))
        player.play(TimerWarning(profileID: profile.id, kind: .finalSeconds, higherTimeframeMinutes: 60))
        #expect(played == ["Glass", "Hero", "Ping"])
    }

    @Test func us23HourRegularOpenAnchorResets15mAnd1hAlignmentAt0930ET() {
        // CME 23h (18:00 - 17:00 +1d ET) with default regularOpen = 09:30 ET (EDT = UTC-4 in Sept)
        var profile5m = makeProfile(cycle: 300)
        profile5m.apply(preset: .usFutures23h)
        profile5m.higherTimeframeAlertMinutes = [15, 60]
        #expect(profile5m.regularOpen == DateComponents(hour: 9, minute: 30))

        let manager5m = TimerManager(profile: profile5m, notify: { _ in })

        // Overnight Globex anchored to 18:00 EDT: 19:00 EDT (23:00Z) closes 1h; 09:00 EDT (13:00Z) closes 1h
        manager5m.update(at: date("2026-09-06T22:59:50Z")) // Sun 18:59:50 EDT -> 19:00 EDT
        #expect(manager5m.closingHigherTimeframeMinutes == 60)
        manager5m.update(at: date("2026-09-07T12:59:50Z")) // Mon 08:59:50 EDT -> 09:00 EDT
        #expect(manager5m.closingHigherTimeframeMinutes == 60)
        // Last pre-open bar closing 09:30 EDT (15h30m from 18:00) -> 15m stub, not 1h
        manager5m.update(at: date("2026-09-07T13:29:50Z")) // Mon 09:29:50 EDT -> 09:30 EDT
        #expect(manager5m.closingHigherTimeframeMinutes == 15)

        // From 09:30 EDT official open onward: anchor resets to 09:30 EDT!
        manager5m.update(at: date("2026-09-07T13:44:50Z")) // Mon 09:44:50 EDT -> 09:45 EDT (15m)
        #expect(manager5m.closingHigherTimeframeMinutes == 15)
        manager5m.update(at: date("2026-09-07T13:59:50Z")) // Mon 09:59:50 EDT -> 10:00 EDT (30m -> 15m, NOT 1h!)
        #expect(manager5m.closingHigherTimeframeMinutes == 15)
        manager5m.update(at: date("2026-09-07T14:29:50Z")) // Mon 10:29:50 EDT -> 10:30 EDT (1h!)
        #expect(manager5m.closingHigherTimeframeMinutes == 60)
        manager5m.update(at: date("2026-09-07T15:29:50Z")) // Mon 11:29:50 EDT -> 11:30 EDT (1h!)
        #expect(manager5m.closingHigherTimeframeMinutes == 60)

        // Primary 1h cycle also resets at 09:30 EDT official open (09:00->09:30 stub, then 09:30->10:30->11:30)
        var profile1h = profile5m
        profile1h.cycleDuration = 3600
        let manager1h = TimerManager(profile: profile1h, notify: { _ in })
        manager1h.update(at: date("2026-09-07T12:30:00Z")) // Mon 08:30 EDT -> 30m until 09:00 EDT
        #expect(manager1h.remainingTime == 1800)
        manager1h.update(at: date("2026-09-07T13:10:00Z")) // Mon 09:10 EDT -> 20m until 09:30 EDT anchor
        #expect(manager1h.remainingTime == 1200)
        manager1h.update(at: date("2026-09-07T13:30:00Z")) // Mon 09:30 EDT -> full 60m until 10:30 EDT
        #expect(manager1h.remainingTime == 3600)
        manager1h.update(at: date("2026-09-07T14:30:00Z")) // Mon 10:30 EDT -> full 60m until 11:30 EDT
        #expect(manager1h.remainingTime == 3600)
    }

    @Test func legacyProfileJSONMigrates23hRegularOpenAndPreservesExplicitNil() throws {
        // Legacy CME 23h JSON (no regularOpen key) migrates to 09:30 ET regular open anchor
        let legacyJSON = """
        {
          "id": "EFCC4EE8-56A6-4535-9484-AFD13ECD4112",
          "cycleDuration": 300,
          "warningLeadTime": 10,
          "isEnabled": true,
          "watchStart": { "hour": 18, "minute": 0 },
          "watchEnd": { "hour": 17, "minute": 0 },
          "enabledWeekdays": [1, 2, 3, 4, 5],
          "timezoneIdentifier": "America/New_York"
        }
        """
        var decoded = try JSONDecoder().decode(TimerProfile.self, from: Data(legacyJSON.utf8))
        #expect(decoded.cycleDuration == 300)
        #expect(decoded.skipUSMarketHolidays == false)
        #expect(decoded.higherTimeframeAlertMinutes.isEmpty)
        #expect(decoded.isOvernightWindow)
        #expect(decoded.regularOpen == DateComponents(hour: 9, minute: 30))

        // Explicitly disabling regularOpen persists as null and does not re-migrate on reload
        decoded.regularOpen = nil
        let encoded = try JSONEncoder().encode(decoded)
        let reloaded = try JSONDecoder().decode(TimerProfile.self, from: encoded)
        #expect(reloaded.regularOpen == nil)
    }

    private func makeProfile(cycle: TimeInterval = 60) -> TimerProfile {
        TimerProfile(cycleDuration: cycle, warningLeadTime: 10, timezoneIdentifier: "UTC")
    }

    private func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }
}
