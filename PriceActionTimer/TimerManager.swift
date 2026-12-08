//
//  TimerManager.swift
//  PriceActionTimer
//
//  Created by Mephisto Mephisto on 2025/12/21.
//

import Foundation
import Combine

@MainActor
final class TimerManager: ObservableObject {
    nonisolated enum Phase: Equatable, Sendable {
        case idle
        case running
        case warning
    }

    @Published private(set) var profile: TimerProfile
    @Published private(set) var remainingTime: TimeInterval
    @Published private(set) var phase: Phase = .idle
    /// Whole seconds shown while active (`ceil(remainingTime)` when running/warning, `nil` when idle).
    @Published private(set) var displayedActiveSeconds: Int? = nil
    /// Whole seconds shown during warning (`ceil(remainingTime)` when warning, `nil` otherwise).
    @Published private(set) var displayedWarningSeconds: Int? = nil
    /// Largest configured higher timeframe (e.g. 15 or 60 minutes) closing on the current bar, if any.
    @Published private(set) var closingHigherTimeframeMinutes: Int? = nil

    var cycleDuration: TimeInterval { profile.cycleDuration }
    var warningLeadTime: TimeInterval { profile.warningLeadTime }

    private var warnedDeadline: Date?
    private var finalWarnedDeadline: Date?
    private let notify: (TimerWarning) -> Void

    init(profile: TimerProfile, notify: @escaping (TimerWarning) -> Void) {
        let profile = profile.normalized()
        self.profile = profile
        self.remainingTime = profile.cycleDuration
        self.notify = notify
    }

    func apply(profile: TimerProfile) {
        let profile = profile.normalized()
        guard self.profile != profile else { return }
        self.profile = profile
    }

    /// Recompute from wall time so edits, delayed ticks and wake-ups cannot retain a stale deadline.
    func update(at date: Date) {
        let schedule = TimerSchedule(profile: profile)
        guard let window = schedule.activeWindow(at: date) else {
            stop()
            return
        }

        let deadline = schedule.cycleDeadline(at: date, in: window)
        let nextRemaining = deadline.timeIntervalSince(date)
        if remainingTime != nextRemaining {
            remainingTime = nextRemaining
        }

        let nextHTF = schedule.closingHigherTimeframeMinutes(for: deadline, in: window)
        if closingHigherTimeframeMinutes != nextHTF {
            closingHigherTimeframeMinutes = nextHTF
        }

        let isFinalWarning = nextRemaining <= TimerWarning.finalSecondsThreshold
        let isWarning = nextRemaining <= max(warningLeadTime, TimerWarning.finalSecondsThreshold)
        // A warning withdrawn before its threshold can be requested at the new threshold.
        if !isWarning, warnedDeadline == deadline { warnedDeadline = nil }
        let nextPhase: Phase = isWarning ? .warning : .running
        if phase != nextPhase { phase = nextPhase }

        let nextActiveSeconds: Int? = nextRemaining > 0 ? Int(ceil(nextRemaining)) : nil
        if displayedActiveSeconds != nextActiveSeconds {
            displayedActiveSeconds = nextActiveSeconds
        }

        let nextWarningSeconds: Int? = (nextPhase == .warning && nextRemaining > 0) ? Int(ceil(nextRemaining)) : nil
        if displayedWarningSeconds != nextWarningSeconds {
            displayedWarningSeconds = nextWarningSeconds
        }

        let warningKind: TimerWarning.Kind?
        if isFinalWarning, finalWarnedDeadline != deadline {
            finalWarnedDeadline = deadline
            warnedDeadline = deadline
            warningKind = .finalSeconds
        } else if !isFinalWarning, isWarning, warnedDeadline != deadline {
            warnedDeadline = deadline
            warningKind = .initial
        } else {
            warningKind = nil
        }
        if let warningKind {
            notify(TimerWarning(profileID: profile.id, kind: warningKind, higherTimeframeMinutes: nextHTF))
        }
    }

    func stop() {
        if phase != .idle { phase = .idle }
        if remainingTime != cycleDuration { remainingTime = cycleDuration }
        if displayedActiveSeconds != nil { displayedActiveSeconds = nil }
        if displayedWarningSeconds != nil { displayedWarningSeconds = nil }
        if closingHigherTimeframeMinutes != nil { closingHigherTimeframeMinutes = nil }
        warnedDeadline = nil
        finalWarnedDeadline = nil
    }

    var higherTimeframeBadge: String? {
        guard let minutes = closingHigherTimeframeMinutes else { return nil }
        return DurationFormatting.humanReadable(TimeInterval(minutes * 60), compactSpacing: true)
    }

    func formattedRemainingTime() -> String {
        DurationFormatting.humanReadable(remainingTime)
    }

    func compactLabel() -> String {
        DurationFormatting.digitalCountdown(remainingTime)
    }

    func formattedCycleLength() -> String {
        DurationFormatting.humanReadable(cycleDuration)
    }

    func formattedWarningLength() -> String {
        "\(Int(warningLeadTime))s"
    }

    var statusText: String {
        switch phase {
        case .idle:
            return "Idle"
        case .running:
            return "Running"
        case .warning:
            return "Ending soon"
        }
    }
}
