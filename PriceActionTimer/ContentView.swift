//
//  ContentView.swift
//  PriceActionTimer
//
//  Created by Mephisto Mephisto on 2025/12/21.
//

import SwiftUI

struct ContentView: View {
    @ObservedObject var timerStore: TimerStore
    @ObservedObject var soundSettings: TimerSoundSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusCard

            quickActionsRow

            if !timerStore.profiles.isEmpty {
                Divider()
                timerSwitcherSection
            }

            Divider()

            footerRow
        }
        .padding(14)
        .frame(width: 300)
    }

    @ViewBuilder
    private var statusCard: some View {
        if let profile = timerStore.activeProfile,
           let manager = timerStore.manager(for: profile.id) {
            ActiveTimerStatusCard(
                timerStore: timerStore,
                profile: profile,
                manager: manager
            )
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("No enabled timer")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("Enable a timer below or create one in Settings.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var quickActionsRow: some View {
        HStack(spacing: 8) {
            Button {
                soundSettings.isMuted.toggle()
            } label: {
                Label(
                    soundSettings.isMuted ? "Muted" : "Sound On",
                    systemImage: soundSettings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
                )
                .font(.caption.weight(.medium))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(soundSettings.isMuted ? .orange : nil)

            if timerStore.isPaused {
                Button {
                    timerStore.resumeFromPause()
                } label: {
                    Label("Resume", systemImage: "play.fill")
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.accentColor)
            } else {
                Menu {
                    Button("Pause 30 minutes") {
                        timerStore.pause(for: 30 * 60)
                    }
                    Button("Pause 1 hour") {
                        timerStore.pause(for: 60 * 60)
                    }
                    Divider()
                    Button("Pause current session") {
                        timerStore.pauseSession()
                    }
                    .disabled(timerStore.activeProfile?.hasValidWindow != true)
                } label: {
                    Label("Pause", systemImage: "pause.fill")
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .menuStyle(.borderedButton)
                .disabled(timerStore.activeProfile == nil)
            }
        }
    }

    private var timerSwitcherSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Timers")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 4) {
                ForEach(timerStore.profiles) { profile in
                    Button {
                        timerStore.enableProfile(profile.id)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(profile.isEnabled ? Color.green : Color.gray.opacity(0.4))
                                .frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(profile.cycleLabel) cycle")
                                    .font(.subheadline.weight(profile.isEnabled ? .semibold : .regular))
                                    .foregroundStyle(.primary)
                                Text(profile.timeRangeDescription())
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if profile.isEnabled {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            profile.isEnabled ? Color.accentColor.opacity(0.12) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var footerRow: some View {
        HStack {
            #if os(macOS)
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
                    .font(.subheadline)
            }
            .buttonStyle(.plain)
            #endif

            Spacer()

            #if os(macOS)
            Button(role: .destructive) {
                NSApp.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
                    .font(.subheadline)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            #endif
        }
    }
}

private struct ActiveTimerStatusCard: View {
    @ObservedObject var timerStore: TimerStore
    let profile: TimerProfile
    @ObservedObject var manager: TimerManager

    private var isPaused: Bool {
        timerStore.isPaused
    }

    private var elapsedProgress: Double {
        guard !isPaused, manager.phase != .idle, manager.cycleDuration > 0 else { return 0 }
        let ratio = 1 - (manager.remainingTime / manager.cycleDuration)
        return min(max(ratio, 0), 1)
    }

    private var countdownColor: Color {
        guard !isPaused, manager.phase != .idle else { return .secondary }
        if manager.remainingTime <= TimerWarning.finalSecondsThreshold { return .red }
        if manager.phase == .warning { return .orange }
        return .primary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(profile.cycleLabel) cycle")
                    .font(.subheadline.weight(.semibold))
                if let badge = manager.higherTimeframeBadge, !isPaused, manager.phase != .idle {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.accentColor, in: Capsule())
                }
                Spacer()
                Text(statusBadge)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isPaused ? .orange : (manager.phase == .warning ? .orange : .secondary))
            }

            if !isPaused && manager.phase != .idle {
                Text(manager.compactLabel())
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(countdownColor)

                ProgressView(value: elapsedProgress, total: 1)
                    .progressViewStyle(.linear)
                    .tint(countdownColor == .primary ? .accentColor : countdownColor)
            } else {
                // Only ticks while the popover is visible and idle/paused, keeping background CPU at zero.
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    idleStatusBody(at: context.date)
                }
            }

            Text(profile.timeRangeDescription())
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func idleStatusBody(at referenceDate: Date) -> some View {
        let nextOpenDate = timerStore.nextOpenDate(after: referenceDate)
        if let pausedUntil = timerStore.pausedUntil, referenceDate < pausedUntil {
            VStack(alignment: .leading, spacing: 2) {
                Text("Paused until \(PopoverTimeFormatter.format(pausedUntil, in: profile.timezone))")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.orange)
                if let nextOpenDate {
                    Text(nextOpenDescription(nextOpenDate, from: referenceDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else if let nextOpenDate {
            Text(nextOpenDescription(nextOpenDate, from: referenceDate))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
        } else {
            Text("No upcoming open window")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var statusBadge: String {
        if isPaused { return "Paused" }
        switch manager.phase {
        case .idle: return "Closed"
        case .running: return "Running"
        case .warning: return "Ending soon"
        }
    }

    private func nextOpenDescription(_ openDate: Date, from referenceDate: Date) -> String {
        let wait = openDate.timeIntervalSince(referenceDate)
        let formatted = PopoverTimeFormatter.format(openDate, in: profile.timezone)
        if wait > 0 {
            return "Next open in \(DurationFormatting.relativeWait(wait)) · \(formatted)"
        }
        return "Opens \(formatted)"
    }
}

@MainActor
private enum PopoverTimeFormatter {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE HH:mm"
        return f
    }()

    static func format(_ date: Date, in timezone: TimeZone) -> String {
        formatter.timeZone = timezone
        let base = formatter.string(from: date)
        if let abbr = timezone.abbreviation(for: date) {
            return "\(base) \(abbr)"
        }
        return base
    }
}

#Preview {
    let store = TimerStore.preview
    ContentView(timerStore: store, soundSettings: store.soundPlayer.settings)
}
