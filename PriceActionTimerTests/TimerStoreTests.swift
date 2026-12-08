import Combine
import Foundation
import Testing
@testable import PriceActionTimer

@MainActor
struct TimerStoreTests {
    @Test(arguments: [true, false])
    func cloningPreservesSettingsWithAnIndependentIdentity(isEnabled: Bool) throws {
        let fixture = Fixture()
        defer { fixture.close() }
        var source = fixture.store.profiles[0]
        source.cycleDuration = 900
        source.warningLeadTime = 30
        source.isEnabled = isEnabled
        source.watchStart = DateComponents(hour: 8, minute: 15)
        source.watchEnd = DateComponents(hour: 17, minute: 45)
        source.regularOpen = DateComponents(hour: 9, minute: 30)
        source.enabledWeekdays = [2, 4, 6]
        source.timezoneIdentifier = "America/New_York"
        source.skipUSMarketHolidays = true
        source.higherTimeframeAlertMinutes = [60]
        fixture.store.updateProfile(source)
        let originalManager = try #require(fixture.store.manager(for: source.id))

        let cloneID = try #require(fixture.store.cloneProfile(source.id))
        var clone = try #require(fixture.store.profiles.first { $0.id == cloneID })
        let storedSource = try #require(fixture.store.profiles.first { $0.id == source.id })
        #expect(cloneID != source.id)
        #expect(fixture.store.profiles.count == 2)
        #expect(clone.cycleDuration == source.cycleDuration)
        #expect(clone.warningLeadTime == source.warningLeadTime)
        #expect(clone.isEnabled == source.isEnabled)
        #expect(clone.watchStart == source.watchStart)
        #expect(clone.watchEnd == source.watchEnd)
        #expect(clone.regularOpen == source.regularOpen)
        #expect(clone.enabledWeekdays == source.enabledWeekdays)
        #expect(clone.timezoneIdentifier == source.timezoneIdentifier)
        #expect(clone.skipUSMarketHolidays == source.skipUSMarketHolidays)
        #expect(clone.higherTimeframeAlertMinutes == source.higherTimeframeAlertMinutes)
        #expect(!storedSource.isEnabled)
        #expect(fixture.storage.loadProfiles() == [storedSource, clone])
        let clonedManager = try #require(fixture.store.manager(for: cloneID))
        #expect(clonedManager !== originalManager)
        #expect(clonedManager.profile == clone)
        if isEnabled {
            #expect(fixture.store.selectedProfileID == cloneID)
            #expect(fixture.storage.selectedProfileID == cloneID)
        }

        clone.cycleDuration = 300
        clone.enabledWeekdays.insert(3)
        fixture.store.updateProfile(clone)
        #expect(fixture.store.profiles.first == storedSource)
        #expect(originalManager.profile == storedSource)
        #expect(clonedManager.profile == clone)
        #expect(fixture.storage.loadProfiles() == [storedSource, clone])

        fixture.store.removeProfiles(at: IndexSet(integer: 1))
        #expect(fixture.store.profiles == [storedSource])
        #expect(fixture.store.manager(for: source.id) === originalManager)
        #expect(fixture.store.manager(for: cloneID) == nil)
    }

    @Test func cloningAMissingTimerLeavesProfilesAndSelectionUnchanged() {
        let fixture = Fixture()
        defer { fixture.close() }
        let profiles = fixture.store.profiles
        let selection = fixture.store.selectedProfileID
        let savedProfiles = fixture.storage.loadProfiles()
        #expect(fixture.store.cloneProfile(UUID()) == nil)
        #expect(fixture.store.profiles == profiles)
        #expect(fixture.store.selectedProfileID == selection)
        #expect(fixture.storage.loadProfiles() == savedProfiles)
    }

    @Test func profileEditsPersistAndUpdateTheExistingManager() throws {
        let fixture = Fixture()
        defer { fixture.close() }
        let original = fixture.store.profiles[0]
        let manager = try #require(fixture.store.manager(for: original.id))
        var edited = original
        edited.cycleDuration = 300
        fixture.store.updateProfile(edited)
        #expect(fixture.store.manager(for: original.id) === manager)
        #expect(manager.remainingTime == 160)
        #expect(fixture.storage.loadProfiles() == [edited])

        edited.cycleDuration = 1
        edited.warningLeadTime = 500
        fixture.store.updateProfile(edited)
        #expect(fixture.store.profiles[0].cycleDuration == manager.cycleDuration)
        #expect(fixture.store.profiles[0].warningLeadTime == manager.warningLeadTime)
        #expect(fixture.storage.loadProfiles() == fixture.store.profiles)
    }

    @Test func newProfilesStartDisabledAndEnablingKeepsOnlyOneEnabled() throws {
        let fixture = Fixture()
        defer { fixture.close() }
        let firstID = fixture.store.profiles[0].id

        fixture.store.addProfile()
        let secondID = try #require(fixture.store.profiles.last?.id)
        #expect(fixture.store.profiles.first { $0.id == firstID }?.isEnabled == true)
        #expect(fixture.store.profiles.first { $0.id == secondID }?.isEnabled == false)
        #expect(fixture.store.selectedProfileID == firstID)

        fixture.store.enableProfile(secondID)
        #expect(fixture.store.profiles.first { $0.id == firstID }?.isEnabled == false)
        #expect(fixture.store.profiles.first { $0.id == secondID }?.isEnabled == true)
        #expect(fixture.store.selectedProfileID == secondID)

        fixture.store.enableProfile(firstID)
        #expect(fixture.store.profiles.first { $0.id == firstID }?.isEnabled == true)
        #expect(fixture.store.profiles.first { $0.id == secondID }?.isEnabled == false)
        #expect(fixture.store.profiles.filter(\.isEnabled).map(\.id) == [firstID])
        #expect(fixture.store.selectedProfileID == firstID)
        #expect(fixture.storage.loadProfiles() == fixture.store.profiles)
    }

    @Test func startupRepairsPreviouslySavedMultipleEnabledProfiles() {
        let suiteName = "TimerStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = TimerProfileStorage(userDefaults: defaults, legacyFileURL: nil)
        let first = TimerProfile(cycleDuration: 60, warningLeadTime: 10)
        let second = TimerProfile(cycleDuration: 300, warningLeadTime: 10)
        storage.saveProfiles([first, second])
        storage.selectedProfileID = second.id

        let store = TimerStore(storage: storage, soundPlayer: TimerSoundPlayer(playSound: { _ in }), automaticallySchedules: false)
        defer { store.stop() }
        #expect(store.profiles.filter(\.isEnabled).map(\.id) == [second.id])
        #expect(storage.loadProfiles() == store.profiles)
        #expect(store.selectedProfileID == second.id)
    }

    @Test func disablingAndDeletingProfilesUpdatesManagersAndSelection() throws {
        let fixture = Fixture()
        defer { fixture.close() }
        let first = fixture.store.profiles[0]
        fixture.store.addProfile()
        let second = fixture.store.profiles[1]
        fixture.store.enableProfile(second.id)
        #expect(fixture.store.manager(for: first.id)?.phase == .idle)
        #expect(fixture.store.selectedProfileID == second.id)
        #expect(fixture.storage.selectedProfileID == second.id)

        let removed = try #require(fixture.store.manager(for: second.id))
        fixture.store.removeProfiles(at: IndexSet(integer: 1))
        #expect(fixture.store.manager(for: second.id) == nil)
        #expect(removed.phase == .idle)
        #expect(fixture.store.selectedProfileID == nil)
        #expect(fixture.storage.selectedProfileID == nil)
        fixture.store.removeProfiles(at: IndexSet(integer: 0))
        #expect(fixture.store.profiles.isEmpty)
        fixture.store.updateProfile(second)
        #expect(fixture.store.profiles.isEmpty)
    }

    @Test func deletingLastTimerPersistsEmptyStateAndAllowsAddingAgain() throws {
        let fixture = Fixture()
        defer { fixture.close() }
        let profile = fixture.store.profiles[0]
        let manager = try #require(fixture.store.manager(for: profile.id))

        fixture.store.removeProfiles(at: IndexSet(integer: 0))
        #expect(fixture.store.profiles.isEmpty)
        #expect(fixture.store.manager(for: profile.id) == nil)
        #expect(manager.phase == .idle)
        #expect(fixture.store.selectedProfileID == nil)
        #expect(fixture.storage.loadProfiles() == [])

        let restored = TimerStore(storage: fixture.storage, soundPlayer: TimerSoundPlayer(playSound: { _ in }), automaticallySchedules: false)
        defer { restored.stop() }
        #expect(restored.profiles.isEmpty)
        restored.addProfile()
        #expect(restored.profiles.count == 1)
        #expect(restored.profiles.first?.isEnabled == false)
        #expect(restored.selectedProfileID == nil)
    }

    @Test func deletingAllTimersDoesNotCreateAReplacement() {
        let fixture = Fixture()
        defer { fixture.close() }
        fixture.store.addProfile()
        fixture.store.removeProfiles(at: IndexSet(integersIn: 0..<2))
        #expect(fixture.store.profiles.isEmpty)
        #expect(fixture.storage.loadProfiles() == [])
    }

    @Test func refreshRecoversIdleTimersAfterWakeAndStopsOutsideWindow() {
        let fixture = Fixture(at: "2026-09-02T09:00:00Z")
        defer { fixture.close() }
        let manager = fixture.store.manager(for: fixture.store.profiles[0].id)
        #expect(manager?.phase == .idle)
        fixture.clock.date = date("2026-09-02T09:32:20Z")
        fixture.store.refresh()
        #expect(manager?.phase == .running)
        #expect(manager?.remainingTime == 40)
        fixture.clock.date = date("2026-09-02T16:00:00Z")
        fixture.store.refresh()
        #expect(manager?.phase == .idle)
        fixture.clock.date = date("2026-09-03T09:32:20Z")
        fixture.store.refresh()
        #expect(manager?.remainingTime == 40)
    }

    @Test func refreshHandlesOvernightSessionPauseAndReopen() throws {
        let fixture = Fixture(at: "2026-09-07T20:59:50Z") // Mon 16:59:50 EDT
        defer { fixture.close() }
        var profile = fixture.store.profiles[0]
        profile.cycleDuration = 300
        profile.apply(preset: .usFutures23h)
        fixture.store.updateProfile(profile)

        let manager = try #require(fixture.store.manager(for: profile.id))
        #expect(manager.phase == .warning)
        #expect(manager.remainingTime == 10)

        fixture.clock.date = date("2026-09-07T21:00:00Z") // Mon 17:00:00 EDT daily break
        fixture.store.refresh()
        #expect(manager.phase == .idle)

        fixture.clock.date = date("2026-09-07T22:00:00Z") // Mon 18:00:00 EDT reopen
        fixture.store.refresh()
        #expect(manager.phase == .running)
        #expect(manager.remainingTime == 300)
    }

    @Test func stopPreventsRefreshFromRestartingTimers() {
        let fixture = Fixture()
        defer { fixture.close() }
        fixture.store.stop()
        fixture.store.refresh()
        #expect(fixture.store.manager(for: fixture.store.profiles[0].id)?.phase == .idle)
    }

    @Test func schedulerStartsAtOpeningAndStaysStopped() async throws {
        let fixture = Fixture(at: "2026-09-02T09:29:59Z", automaticallySchedules: true)
        defer { fixture.close() }
        let manager = try #require(fixture.store.manager(for: fixture.store.profiles[0].id))
        #expect(manager.phase == .idle)

        fixture.clock.date = date("2026-09-02T09:30:10Z")
        try await Task.sleep(for: .milliseconds(1200))
        #expect(manager.phase == .running)
        #expect(manager.remainingTime == 50)

        fixture.store.stop()
        try await Task.sleep(for: .milliseconds(400))
        #expect(manager.phase == .idle)
    }

    @Test func selectionChangesDoNotRewriteProfiles() throws {
        let fixture = Fixture()
        defer { fixture.close() }
        fixture.store.addProfile()
        let savedData = try #require(fixture.defaults.data(forKey: "com.m.PriceActionTimer.profiles"))
        fixture.store.selectedProfileID = fixture.store.profiles[1].id
        #expect(fixture.defaults.data(forKey: "com.m.PriceActionTimer.profiles") == savedData)
        #expect(fixture.storage.selectedProfileID == fixture.store.profiles[0].id)
    }

    @Test func activeTimerPlaysOneSoundImmediatelyDuringWarning() {
        var playedKinds: [TimerWarning.Kind] = []
        let soundPlayer = makeSoundPlayer(playSound: { playedKinds.append($0) })
        let fixture = Fixture(at: "2026-09-02T09:30:50Z", soundPlayer: soundPlayer)
        defer { fixture.close() }
        #expect(playedKinds == [.initial])
        fixture.store.refresh()
        #expect(playedKinds == [.initial])
    }

    @Test func activeTimerPlaysFinalSecondsSoundOncePerCycleImmediately() {
        var playedKinds: [TimerWarning.Kind] = []
        let soundPlayer = makeSoundPlayer(playSound: { playedKinds.append($0) })
        let fixture = Fixture(at: "2026-09-02T09:30:50Z", soundPlayer: soundPlayer)
        defer { fixture.close() }

        #expect(playedKinds == [.initial])

        fixture.clock.date = date("2026-09-02T09:30:55Z")
        fixture.store.refresh()
        #expect(playedKinds == [.initial, .finalSeconds])

        fixture.clock.date = date("2026-09-02T09:30:59Z")
        fixture.store.refresh()
        #expect(playedKinds == [.initial, .finalSeconds])

        fixture.clock.date = date("2026-09-02T09:31:50Z")
        fixture.store.refresh()
        #expect(playedKinds == [.initial, .finalSeconds, .initial])
    }

    @Test func switchingEnabledTimerPlaysWarningForNewlyEnabledProfile() throws {
        var playedKinds: [TimerWarning.Kind] = []
        let soundPlayer = makeSoundPlayer(playSound: { playedKinds.append($0) })
        let fixture = Fixture(at: "2026-09-02T09:30:49Z", soundPlayer: soundPlayer)
        defer { fixture.close() }
        #expect(playedKinds.isEmpty)

        fixture.store.addProfile()
        var second = try #require(fixture.store.profiles.last)
        second.timezoneIdentifier = "UTC"
        fixture.store.updateProfile(second)

        fixture.clock.date = date("2026-09-02T09:30:50Z")
        fixture.store.enableProfile(second.id)
        #expect(fixture.store.manager(for: fixture.store.profiles[0].id)?.phase == .idle)
        #expect(fixture.store.manager(for: second.id)?.phase == .warning)
        #expect(playedKinds == [.initial])

        fixture.clock.date = date("2026-09-02T09:31:50Z")
        fixture.store.refresh()
        #expect(playedKinds == [.initial, .initial])
    }

    @Test func mutedSoundSettingsAndCustomSoundsAreRespected() {
        let suiteName = "TimerSoundSettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var playedNames: [String] = []
        let settings = TimerSoundSettings(userDefaults: defaults)
        settings.initialSoundName = "Tink"
        settings.finalSecondsSoundName = "Hero"
        let player = TimerSoundPlayer(settings: settings, playSystemSound: { playedNames.append($0) })

        let id = UUID()
        player.play(TimerWarning(profileID: id, kind: .initial))
        player.play(TimerWarning(profileID: id, kind: .finalSeconds))
        #expect(playedNames == ["Tink", "Hero"])

        settings.isMuted = true
        player.play(TimerWarning(profileID: id, kind: .finalSeconds))
        #expect(playedNames == ["Tink", "Hero"])

        settings.isMuted = false
        settings.initialSoundName = AlertSoundCatalog.silentOption
        player.play(TimerWarning(profileID: id, kind: .initial))
        #expect(playedNames == ["Tink", "Hero"])

        player.preview(soundName: "Pop")
        player.preview(soundName: AlertSoundCatalog.silentOption)
        #expect(playedNames == ["Tink", "Hero", "Pop"])

        let restored = TimerSoundSettings(userDefaults: defaults)
        #expect(restored.initialSoundName == AlertSoundCatalog.silentOption)
        #expect(restored.finalSecondsSoundName == "Hero")
        #expect(!restored.isMuted)
    }

    @Test func shorteningWarningLeadDefersWarningToNewThreshold() {
        var playedKinds: [TimerWarning.Kind] = []
        let soundPlayer = makeSoundPlayer(playSound: { playedKinds.append($0) })
        let fixture = Fixture(at: "2026-09-02T09:30:49Z", soundPlayer: soundPlayer)
        defer { fixture.close() }
        var profile = fixture.store.profiles[0]
        profile.warningLeadTime = 3
        fixture.store.updateProfile(profile)

        fixture.clock.date = date("2026-09-02T09:30:50Z")
        fixture.store.refresh()
        #expect(playedKinds.isEmpty)

        fixture.clock.date = date("2026-09-02T09:30:55Z")
        fixture.store.refresh()
        #expect(playedKinds == [.finalSeconds])
    }

    @Test func pauseSessionSilencesThroughCloseAndAutoResumesAtNextOpen() throws {
        var playedKinds: [TimerWarning.Kind] = []
        let soundPlayer = makeSoundPlayer(playSound: { playedKinds.append($0) })
        // Mon 16:59:50 EDT inside Sunday's CME 23h session (Sun 18:00 -> Mon 17:00 EDT)
        let fixture = Fixture(at: "2026-09-07T20:59:50Z", soundPlayer: soundPlayer)
        defer { fixture.close() }
        var profile = fixture.store.profiles[0]
        profile.cycleDuration = 300
        profile.apply(preset: .usFutures23h)
        fixture.store.updateProfile(profile)
        playedKinds.removeAll()

        fixture.store.pauseSession()
        #expect(fixture.store.isPaused)
        #expect(fixture.store.pausedUntil == date("2026-09-07T21:00:00Z")) // Mon 17:00 EDT
        #expect(fixture.storage.pausedUntil == date("2026-09-07T21:00:00Z"))
        #expect(fixture.store.activeManager?.phase == .idle)
        #expect(fixture.store.nextOpenDate() == date("2026-09-07T22:00:00Z")) // Mon 18:00 EDT

        // Stays silent through final seconds while paused
        fixture.clock.date = date("2026-09-07T20:59:55Z")
        fixture.store.refresh()
        #expect(fixture.store.activeManager?.phase == .idle)
        #expect(playedKinds.isEmpty)

        // Clears pause automatically at session close (17:00 EDT)
        fixture.clock.date = date("2026-09-07T21:00:00Z")
        fixture.store.refresh()
        #expect(!fixture.store.isPaused)
        #expect(fixture.store.pausedUntil == nil)
        #expect(fixture.storage.pausedUntil == nil)
        #expect(fixture.store.activeManager?.phase == .idle)

        // Resumes automatically at next open (18:00 EDT)
        fixture.clock.date = date("2026-09-07T22:00:00Z")
        fixture.store.refresh()
        #expect(fixture.store.activeManager?.phase == .running)
        #expect(fixture.store.activeManager?.remainingTime == 300)
    }

    @Test func pauseSessionWhileIdleSkipsUpcomingSessionAndResumeRestoresImmediately() {
        // Mon 17:30 EDT (daily break before Mon 18:00 -> Tue 17:00 EDT session)
        let fixture = Fixture(at: "2026-09-07T21:30:00Z")
        defer { fixture.close() }
        var profile = fixture.store.profiles[0]
        profile.cycleDuration = 300
        profile.apply(preset: .usFutures23h)
        fixture.store.updateProfile(profile)

        fixture.store.pauseSession()
        #expect(fixture.store.pausedUntil == date("2026-09-08T21:00:00Z")) // Tue 17:00 EDT
        #expect(fixture.store.nextOpenDate() == date("2026-09-08T22:00:00Z")) // Tue 18:00 EDT

        // Mon 18:00 EDT stays paused (skipped holiday session)
        fixture.clock.date = date("2026-09-07T22:00:00Z")
        fixture.store.refresh()
        #expect(fixture.store.activeManager?.phase == .idle)

        // Manual resume immediately activates the live session
        fixture.store.resumeFromPause()
        #expect(!fixture.store.isPaused)
        #expect(fixture.store.activeManager?.phase == .running)
    }

    @Test func timedPauseAndAntiAppNapActivityTrackActiveSessionLifecycle() {
        let activity = MockProcessActivityController()
        let fixture = Fixture(at: "2026-09-02T09:00:00Z", activityController: activity)
        defer { fixture.close() }

        // Closed before 09:30 -> App Nap allowed (activity inactive)
        #expect(!activity.isActive)
        #expect(!fixture.store.isKeepingAppAwake)

        // Open at 09:30 -> App Nap prevented while market is active
        fixture.clock.date = date("2026-09-02T09:30:00Z")
        fixture.store.refresh()
        #expect(activity.isActive)
        #expect(fixture.store.isKeepingAppAwake)

        // Timed 30m pause -> stops timer, persists pause, releases App Nap assertion
        fixture.store.pause(for: 30 * 60)
        #expect(fixture.store.isPaused)
        #expect(fixture.store.pausedUntil == date("2026-09-02T10:00:00Z"))
        #expect(fixture.storage.pausedUntil == date("2026-09-02T10:00:00Z"))
        #expect(fixture.store.activeManager?.phase == .idle)
        #expect(!activity.isActive)

        // Mid-pause at 09:45 -> still paused and inactive
        fixture.clock.date = date("2026-09-02T09:45:00Z")
        fixture.store.refresh()
        #expect(fixture.store.isPaused)
        #expect(!activity.isActive)

        // Pause expires at 10:00 -> resumes automatically and re-acquires activity assertion
        fixture.clock.date = date("2026-09-02T10:00:00Z")
        fixture.store.refresh()
        #expect(!fixture.store.isPaused)
        #expect(fixture.store.activeManager?.phase == .running)
        #expect(activity.isActive)

        // Stop releases assertion cleanly
        fixture.store.stop()
        #expect(!activity.isActive)
    }

    @Test func nextRefreshDelayAlignsToSecondBoundaryAndNextOpen() throws {
        let fixture = Fixture(at: "2026-09-02T09:30:05Z")
        defer { fixture.close() }

        let activeDelay = try #require(fixture.store.nextRefreshDelay(after: date("2026-09-02T09:30:05Z")))
        #expect(abs(activeDelay - 1.005) < 0.001)

        // Outside window: wakes at next open (30 minutes away)
        let idleDelay = try #require(fixture.store.nextRefreshDelay(after: date("2026-09-02T09:00:00Z")))
        #expect(abs(idleDelay - 1800.005) < 0.001)
    }

    private func makeSoundPlayer(playSound: @escaping (TimerWarning.Kind) -> Void) -> TimerSoundPlayer {
        let defaults = UserDefaults(suiteName: "TimerStoreTests.sound.\(UUID().uuidString)")!
        return TimerSoundPlayer(settings: TimerSoundSettings(userDefaults: defaults), playSound: playSound)
    }

    @Test func countdownDoesNotInvalidateTheWholeStore() {
        let fixture = Fixture()
        defer { fixture.close() }
        var changes = 0
        let subscription = fixture.store.objectWillChange.sink { changes += 1 }
        fixture.clock.date = date("2026-09-02T09:32:21Z")
        fixture.store.refresh()
        #expect(changes == 0)
        fixture.clock.date = date("2026-09-02T09:32:50Z")
        fixture.store.refresh()
        #expect(changes == 1)
        withExtendedLifetime(subscription) {}
    }

    @Test func startupDoesNotOverwriteUndecodableProfiles() {
        let fixture = Fixture()
        defer { fixture.close() }
        let invalid = Data("not-json".utf8)
        fixture.defaults.set(invalid, forKey: "com.m.PriceActionTimer.profiles")
        let store = TimerStore(storage: fixture.storage, soundPlayer: TimerSoundPlayer(playSound: { _ in }), automaticallySchedules: false)
        defer { store.stop() }
        #expect(!store.profiles.isEmpty)
        #expect(fixture.defaults.data(forKey: "com.m.PriceActionTimer.profiles") == invalid)
    }

    private func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }
}

@MainActor
private final class Fixture {
    let suiteName = "TimerStoreTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let storage: TimerProfileStorage
    let store: TimerStore
    let clock: TestClock

    init(
        at value: String = "2026-09-02T09:32:20Z",
        automaticallySchedules: Bool = false,
        soundPlayer: TimerSoundPlayer? = nil,
        activityController: (any ProcessActivityControlling)? = nil
    ) {
        defaults = UserDefaults(suiteName: suiteName)!
        storage = TimerProfileStorage(userDefaults: defaults, legacyFileURL: nil)
        let clock = TestClock(date: ISO8601DateFormatter().date(from: value)!)
        self.clock = clock
        let profile = TimerProfile(cycleDuration: 60, warningLeadTime: 10, timezoneIdentifier: "UTC")
        let resolvedSoundPlayer = soundPlayer ?? TimerSoundPlayer(
            settings: TimerSoundSettings(userDefaults: defaults),
            playSound: { _ in }
        )
        store = TimerStore(
            profiles: [profile],
            storage: storage,
            now: { clock.date },
            soundPlayer: resolvedSoundPlayer,
            automaticallySchedules: automaticallySchedules,
            activityController: activityController ?? MockProcessActivityController()
        )
    }

    func close() {
        store.stop()
        defaults.removePersistentDomain(forName: suiteName)
    }
}

@MainActor
private final class TestClock {
    var date: Date
    init(date: Date) { self.date = date }
}

@MainActor
private final class MockProcessActivityController: ProcessActivityControlling {
    private(set) var isActive = false
    func setActive(_ active: Bool) { isActive = active }
}
