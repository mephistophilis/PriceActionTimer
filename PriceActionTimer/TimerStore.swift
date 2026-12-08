//
//  TimerStore.swift
//  PriceActionTimer
//
//  Created by Mephisto Mephisto on 2025/12/21.
//

import Foundation
import Combine
import AppKit

/// Prevents macOS App Nap from throttling bar-close timers while a market session is actively open,
/// while still allowing idle system sleep and releasing the assertion during breaks/weekends/pauses.
@MainActor
protocol ProcessActivityControlling: AnyObject {
    var isActive: Bool { get }
    func setActive(_ active: Bool)
}

@MainActor
final class SystemProcessActivityController: ProcessActivityControlling {
    private var token: NSObjectProtocol?

    var isActive: Bool {
        token != nil
    }

    func setActive(_ active: Bool) {
        if active {
            guard token == nil else { return }
            token = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Keep PriceActionTimer bar-close alerts accurate during active market sessions"
            )
        } else {
            guard let existing = token else { return }
            ProcessInfo.processInfo.endActivity(existing)
            token = nil
        }
    }

    deinit {
        if let existing = token {
            ProcessInfo.processInfo.endActivity(existing)
        }
    }
}

@MainActor
final class TimerStore: ObservableObject {
    @Published private(set) var profiles: [TimerProfile]
    @Published private(set) var pausedUntil: Date?
    @Published var selectedProfileID: UUID? {
        didSet {
            refreshSelectionAfterChange()
        }
    }

    let soundPlayer: TimerSoundPlayer

    private var managers: [UUID: TimerManager] = [:]
    private var managerSubscriptions: [UUID: AnyCancellable] = [:]
    private var clockSubscriptions: [AnyCancellable] = []
    private var schedulerTimer: DispatchSourceTimer?
    private let storage: TimerProfileStorage
    private let now: () -> Date
    private let automaticallySchedules: Bool
    private let activityController: any ProcessActivityControlling
    private var isStopped = false

    /// Canonical active profile (the single enabled profile, if any).
    var activeProfile: TimerProfile? {
        profiles.first(where: \.isEnabled)
    }

    var activeManager: TimerManager? {
        guard let activeProfile else { return nil }
        return managers[activeProfile.id]
    }

    /// Compatibility alias pointing to the single enabled profile.
    var selectedProfile: TimerProfile? {
        guard let selectedProfileID else { return nil }
        return profiles.first(where: { $0.id == selectedProfileID && $0.isEnabled })
    }

    var hasEnabledProfile: Bool {
        activeProfile != nil
    }

    var isPaused: Bool {
        guard let pausedUntil else { return false }
        return now() < pausedUntil
    }

    var isKeepingAppAwake: Bool {
        activityController.isActive
    }

    var currentDate: Date {
        now()
    }

    init(
        profiles: [TimerProfile]? = nil,
        storage: TimerProfileStorage? = nil,
        now: @escaping () -> Date = Date.init,
        soundPlayer: TimerSoundPlayer? = nil,
        automaticallySchedules: Bool = true,
        activityController: (any ProcessActivityControlling)? = nil
    ) {
        let storage = storage ?? TimerProfileStorage()
        let storedProfiles = profiles == nil ? storage.loadProfiles() : nil
        let loadedProfiles = profiles ?? storedProfiles ?? [.initial]
        let preferredEnabledID = storage.selectedProfileID
        self.storage = storage
        self.now = now
        self.soundPlayer = soundPlayer ?? TimerSoundPlayer()
        self.automaticallySchedules = automaticallySchedules
        self.activityController = activityController ?? SystemProcessActivityController()
        self.profiles = Self.withSingleEnabledProfile(loadedProfiles, preferredID: preferredEnabledID)
        self.selectedProfileID = preferredEnabledID
        self.pausedUntil = storage.pausedUntil

        if let storedProfiles, self.profiles != storedProfiles {
            storage.saveProfiles(self.profiles)
        }

        syncManagersWithProfiles()
        refreshSelectionAfterChange()
        if automaticallySchedules { observeClockChanges() }
        refresh()
    }

    func addProfile() {
        let profile = TimerProfile(cycleDuration: 60, warningLeadTime: 10, isEnabled: false)
        setProfiles(profiles + [profile])
    }

    @discardableResult
    func cloneProfile(_ id: UUID) -> UUID? {
        guard let source = profiles.first(where: { $0.id == id }) else { return nil }
        let clone = TimerProfile(
            cycleDuration: source.cycleDuration,
            warningLeadTime: source.warningLeadTime,
            isEnabled: source.isEnabled,
            watchStart: source.watchStart,
            watchEnd: source.watchEnd,
            regularOpen: source.regularOpen,
            enabledWeekdays: source.enabledWeekdays,
            timezoneIdentifier: source.timezoneIdentifier,
            skipUSMarketHolidays: source.skipUSMarketHolidays,
            higherTimeframeAlertMinutes: source.higherTimeframeAlertMinutes
        )
        setProfiles(profiles + [clone], preferredEnabledID: clone.isEnabled ? clone.id : nil)
        selectedProfileID = clone.id
        return clone.id
    }

    func updateProfile(_ profile: TimerProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        var updated = profiles
        updated[index] = profile.normalized()
        setProfiles(updated, preferredEnabledID: profile.isEnabled ? profile.id : nil)
    }

    func enableProfile(_ id: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == id }),
              !profiles[index].isEnabled else { return }
        var updated = profiles
        updated[index].isEnabled = true
        setProfiles(updated, preferredEnabledID: id)
    }

    func removeProfiles(at offsets: IndexSet) {
        let remaining = profiles.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        setProfiles(remaining)
    }

    /// Pauses alerts for a fixed interval (e.g. 30 minutes or 1 hour).
    func pause(for duration: TimeInterval) {
        guard duration > 0 else { return }
        let until = now().addingTimeInterval(duration)
        pausedUntil = until
        storage.pausedUntil = until
        refresh()
    }

    /// Pauses the active timer through the end of the current session (or skips the next upcoming session if idle).
    func pauseSession() {
        guard let profile = activeProfile else { return }
        let date = now()
        guard let targetWindow = TimerSchedule(profile: profile).nextWindow(after: date) else { return }
        pausedUntil = targetWindow.end
        storage.pausedUntil = targetWindow.end
        refresh()
    }

    /// Resumes scheduling immediately if paused.
    func resumeFromPause() {
        guard pausedUntil != nil else { return }
        pausedUntil = nil
        storage.pausedUntil = nil
        refresh()
    }

    /// Next scheduled open time for the active profile, accounting for any active session pause.
    func nextOpenDate(after referenceDate: Date? = nil) -> Date? {
        guard let profile = activeProfile else { return nil }
        let date = referenceDate ?? now()
        let effectiveStart = pausedUntil.map { max(date, $0) } ?? date
        let schedule = TimerSchedule(profile: profile)
        if let active = schedule.activeWindow(at: date), pausedUntil == nil || date >= pausedUntil! {
            return active.start
        }
        return schedule.nextStart(after: effectiveStart)
    }

    private func setProfiles(_ updated: [TimerProfile], preferredEnabledID: UUID? = nil) {
        let updated = Self.withSingleEnabledProfile(updated, preferredID: preferredEnabledID)
        guard profiles != updated else { return }
        profiles = updated
        storage.saveProfiles(profiles)
        syncManagersWithProfiles()
        refreshSelectionAfterChange()
        refresh()
    }

    private static func withSingleEnabledProfile(_ profiles: [TimerProfile], preferredID: UUID?) -> [TimerProfile] {
        let normalized = profiles.map { $0.normalized() }
        let enabledID = preferredID.flatMap { preferredID in
            normalized.first(where: { $0.id == preferredID && $0.isEnabled })?.id
        } ?? normalized.first(where: \.isEnabled)?.id

        return normalized.map { profile in
            var profile = profile
            profile.isEnabled = profile.id == enabledID
            return profile
        }
    }

    func manager(for id: UUID?) -> TimerManager? {
        guard let id else { return nil }
        return managers[id]
    }

    /// One clock sample drives every timer, including timers that were idle before a wake-up.
    func refresh() {
        guard !isStopped else { return }
        let date = now()

        if let until = pausedUntil {
            if date >= until {
                pausedUntil = nil
                storage.pausedUntil = nil
            } else {
                for manager in managers.values {
                    manager.stop()
                }
                activityController.setActive(false)
                scheduleNextRefresh(after: date)
                return
            }
        }

        for manager in managers.values {
            manager.update(at: date)
        }
        activityController.setActive(activeManager?.phase != .idle && activeManager != nil)
        scheduleNextRefresh(after: date)
    }

    /// Shut down this store's scheduler and release App Nap assertion.
    func stop() {
        isStopped = true
        schedulerTimer?.cancel()
        schedulerTimer = nil
        clockSubscriptions.removeAll()
        managers.values.forEach { $0.stop() }
        activityController.setActive(false)
    }

    /// Computes the next wall-clock delay so timers align to whole-second boundaries, warning thresholds,
    /// cycle deadlines, pause expiration, or the next market open.
    func nextRefreshDelay(after date: Date) -> TimeInterval? {
        if let until = pausedUntil, date < until {
            return max(0.02, until.timeIntervalSince(date) + 0.005)
        }

        if let profile = activeProfile {
            let schedule = TimerSchedule(profile: profile)
            if let window = schedule.activeWindow(at: date) {
                return schedule.nextTickDelay(at: date, in: window)
            }
            if let nextStart = schedule.nextStart(after: date) {
                return max(0.02, nextStart.timeIntervalSince(date) + 0.005)
            }
        }

        return nil
    }

    private func refreshSelectionAfterChange() {
        let selection = activeProfile?.id
        if selectedProfileID != selection {
            selectedProfileID = selection
            return
        }
        storage.selectedProfileID = selection
    }

    private func syncManagersWithProfiles() {
        let profileIDs = Set(profiles.map(\.id))
        let staleIDs = managers.keys.filter { !profileIDs.contains($0) }
        for id in staleIDs {
            managers[id]?.stop()
            managers[id] = nil
            managerSubscriptions[id] = nil
        }

        for profile in profiles {
            if let manager = managers[profile.id] {
                manager.apply(profile: profile)
            } else {
                let manager = TimerManager(profile: profile, notify: soundPlayer.play)
                managers[profile.id] = manager
                // Parent views need phase changes; countdown updates stay in each observer.
                managerSubscriptions[profile.id] = manager.$phase
                    .removeDuplicates()
                    .dropFirst()
                    .sink { [weak self] _ in self?.objectWillChange.send() }
            }
        }
    }

    private func scheduleNextRefresh(after date: Date) {
        schedulerTimer?.cancel()
        schedulerTimer = nil
        guard automaticallySchedules,
              let delay = nextRefreshDelay(after: date) else { return }

        let leeway: DispatchTimeInterval
        if activeManager?.phase == .warning {
            leeway = .milliseconds(15)
        } else if activeManager?.phase == .running {
            leeway = .milliseconds(40)
        } else {
            leeway = .milliseconds(250)
        }

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + delay, leeway: leeway)
        timer.setEventHandler { [weak self] in self?.refresh() }
        schedulerTimer = timer
        timer.resume()
    }

    private func observeClockChanges() {
        let wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        let clock = NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
        let timezone = NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)
        let dayChanged = NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
        clockSubscriptions = [wake, clock, timezone, dayChanged].map { publisher in
            publisher.receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.refresh() }
        }
    }

    static var preview: TimerStore {
        let defaults = UserDefaults(suiteName: "com.m.PriceActionTimer.preview")!
        return TimerStore(
            profiles: [.initial],
            storage: TimerProfileStorage(userDefaults: defaults, legacyFileURL: nil),
            soundPlayer: TimerSoundPlayer(
                settings: TimerSoundSettings(userDefaults: defaults),
                playSound: { _ in }
            ),
            automaticallySchedules: false
        )
    }

    deinit {
        schedulerTimer?.cancel()
    }
}
