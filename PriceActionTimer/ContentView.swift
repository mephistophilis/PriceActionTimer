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
                profile: profile,
                manager: manager,
                isPaused: timerStore.isPaused,
                pausedUntil: timerStore.pausedUntil,
                nextOpenDate: timerStore.nextOpenDate(),
                currentDate: timerStore.currentDate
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

            Button {
                if timerStore.isPaused {
                    timerStore.resumeFromPause()
                } else {
                    timerStore.pauseSession()
                }
            } label: {
                Label(
                    timerStore.isPaused ? "Resume" : "Pause Session",
                    systemImage: timerStore.isPaused ? "play.fill" : "pause.fill"
                )
                .font(.caption.weight(.medium))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(timerStore.isPaused ? .accentColor : nil)
            .disabled(!timerStore.isPaused && timerStore.activeProfile?.hasValidWindow != true)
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
    let profile: TimerProfile
    @ObservedObject var manager: TimerManager
    let isPaused: Bool
    let pausedUntil: Date?
    let nextOpenDate: Date?
    let currentDate: Date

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
            HStack(alignment: .firstTextBaseline) {
                Text("\(profile.cycleLabel) cycle")
                    .font(.subheadline.weight(.semibold))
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
            } else if isPaused, let pausedUntil {
                Text("Paused until \(formattedTime(pausedUntil, in: profile.timezone))")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.orange)
                if let nextOpenDate {
                    Text(nextOpenDescription(nextOpenDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let nextOpenDate {
                Text(nextOpenDescription(nextOpenDate))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            } else {
                Text("No upcoming open window")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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

    private var statusBadge: String {
        if isPaused { return "Paused" }
        switch manager.phase {
        case .idle: return "Closed"
        case .running: return "Running"
        case .warning: return "Ending soon"
        }
    }

    private func nextOpenDescription(_ openDate: Date) -> String {
        let wait = openDate.timeIntervalSince(currentDate)
        let formatted = formattedTime(openDate, in: profile.timezone)
        if wait > 0 {
            return "Next open in \(DurationFormatting.relativeWait(wait)) · \(formatted)"
        }
        return "Opens \(formatted)"
    }

    private func formattedTime(_ date: Date, in timezone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timezone
        formatter.dateFormat = "EEE HH:mm"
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
