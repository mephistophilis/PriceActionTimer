//
//  SettingsView.swift
//  PriceActionTimer
//
//  Created by Mephisto Mephisto on 2025/12/21.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

private enum SettingsSelection: Hashable {
    case general
    case timer(UUID)
}

struct SettingsView: View {
    @ObservedObject var timerStore: TimerStore
    @ObservedObject var overlaySettings: CountdownOverlaySettings
    @ObservedObject var soundSettings: TimerSoundSettings
    @ObservedObject var launchAtLogin: LaunchAtLoginController
    var previewCountdown: () -> Void = {}
    var previewSound: (String) -> Void = { _ in }
    @State private var selection: SettingsSelection?
    @State private var pendingDeletion: [TimerProfile]?
    @State private var connectedScreens: [OverlayScreenDescriptor] = CountdownOverlayController.connectedScreens()
    private let controlWidth: CGFloat = 220

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    Label("General", systemImage: "gearshape")
                        .tag(SettingsSelection.general)
                }

                Section {
                    if timerStore.profiles.isEmpty {
                        Button {
                            addAndSelectTimer()
                        } label: {
                            Label("New timer", systemImage: "plus")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    } else {
                        ForEach(timerStore.profiles) { profile in
                            SettingsListRow(
                                profile: profile,
                                isEnabled: profile.isEnabled
                            )
                            .contentShape(Rectangle())
                            .tag(SettingsSelection.timer(profile.id))
                            .highPriorityGesture(
                                TapGesture(count: 2).onEnded {
                                    selection = .timer(profile.id)
                                    timerStore.enableProfile(profile.id)
                                }
                            )
                            .contextMenu {
                                Button {
                                    cloneTimer(profileID: profile.id)
                                } label: {
                                    Label("Clone", systemImage: "doc.on.doc")
                                }
                                Button(role: .destructive) {
                                    requestDeletion(profileIDs: [profile.id])
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                        .onDelete { offsets in
                            let ids = timerStore.profiles.enumerated().compactMap {
                                offsets.contains($0.offset) ? $0.element.id : nil
                            }
                            requestDeletion(profileIDs: Set(ids))
                        }
                    }
                } header: {
                    HStack {
                        Text("Timers")
                        Spacer()
                        Button {
                            addAndSelectTimer()
                        } label: {
                            Image(systemName: "plus")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .help("New timer")
                    }
                }
            }
            .frame(minWidth: 230)
            .navigationTitle("Settings")
        } detail: {
            detailContent
        }
        .alert(
            pendingDeletion?.count == 1 ? "Delete timer?" : "Delete timers?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            presenting: pendingDeletion
        ) { profiles in
            Button("Cancel", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button("Delete", role: .destructive) {
                deleteTimers(profiles)
            }
        } message: { profiles in
            Text(profiles.map { $0.generatedName() }.joined(separator: "\n") + "\n\nThis cannot be undone.")
        }
        .onAppear {
            ensureSelection()
            launchAtLogin.refresh()
            connectedScreens = CountdownOverlayController.connectedScreens()
            // Bring settings window to front
            NSApp.activate()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            connectedScreens = CountdownOverlayController.connectedScreens()
        }
        .onChange(of: timerStore.profiles) { _, _ in ensureSelection() }
        .frame(minWidth: 740, minHeight: 500)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selection {
        case .general:
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Shared across all timers.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)

                    generalSettings
                    soundSettingsCard
                    desktopCountdownSettings
                }
                .padding(20)
            }
            .navigationTitle("General")
        case .timer(let id):
            if let binding = binding(for: id) {
                timerDetailEditor(for: binding)
            } else {
                emptyDetailView
            }
        case nil:
            emptyDetailView
        }
    }

    private var emptyDetailView: some View {
        VStack(spacing: 12) {
            Text(timerStore.profiles.isEmpty ? "No timers" : "Select a timer or app setting on the left")
                .font(.title3)
                .foregroundStyle(.secondary)
            if timerStore.profiles.isEmpty {
                Button("New timer") {
                    addAndSelectTimer()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Settings")
    }

    private var generalSettings: some View {
        SettingsCard(title: "General", systemImage: "gearshape") {
            SettingsRow(
                title: "Launch at login",
                subtitle: launchAtLogin.lastErrorMessage ?? "Start PriceActionTimer automatically when you log in"
            ) {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .frame(width: controlWidth, alignment: .trailing)
            }
        }
    }

    private var soundSettingsCard: some View {
        SettingsCard(title: "Sound", systemImage: "speaker.wave.2") {
            SettingsRow(title: "Mute alerts", subtitle: "Silence warning sounds without pausing the countdown") {
                Toggle("Mute alerts", isOn: $soundSettings.isMuted)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .frame(width: controlWidth, alignment: .trailing)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Initial warning", subtitle: "Played when entering the warning window") {
                HStack(spacing: 6) {
                    Picker("", selection: $soundSettings.initialSoundName) {
                        ForEach(AlertSoundCatalog.availableSounds, id: \.self) { sound in
                            Text(sound).tag(sound)
                        }
                    }
                    .labelsHidden()
                    .disabled(soundSettings.isMuted)

                    Button {
                        previewSound(soundSettings.initialSoundName)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(soundSettings.isMuted || soundSettings.initialSoundName == AlertSoundCatalog.silentOption)
                    .help("Preview sound")
                }
                .frame(width: controlWidth, alignment: .trailing)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Final 5 seconds", subtitle: "Played 5 seconds before the bar closes") {
                HStack(spacing: 6) {
                    Picker("", selection: $soundSettings.finalSecondsSoundName) {
                        ForEach(AlertSoundCatalog.availableSounds, id: \.self) { sound in
                            Text(sound).tag(sound)
                        }
                    }
                    .labelsHidden()
                    .disabled(soundSettings.isMuted)

                    Button {
                        previewSound(soundSettings.finalSecondsSoundName)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(soundSettings.isMuted || soundSettings.finalSecondsSoundName == AlertSoundCatalog.silentOption)
                    .help("Preview sound")
                }
                .frame(width: controlWidth, alignment: .trailing)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Higher timeframe", subtitle: "Used for initial warning when a 15m/1h bar also closes") {
                HStack(spacing: 6) {
                    Picker("", selection: $soundSettings.higherTimeframeSoundName) {
                        ForEach(AlertSoundCatalog.availableSounds, id: \.self) { sound in
                            Text(sound).tag(sound)
                        }
                    }
                    .labelsHidden()
                    .disabled(soundSettings.isMuted)

                    Button {
                        previewSound(soundSettings.higherTimeframeSoundName)
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(soundSettings.isMuted || soundSettings.higherTimeframeSoundName == AlertSoundCatalog.silentOption)
                    .help("Preview sound")
                }
                .frame(width: controlWidth, alignment: .trailing)
            }
        }
    }

    private var desktopCountdownSettings: some View {
        SettingsCard(title: "Desktop countdown", systemImage: "rectangle.on.rectangle") {
            SettingsRow(title: "Show countdown", subtitle: "Floating click-through countdown on your desktop") {
                Toggle("Show countdown", isOn: $overlaySettings.isEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .frame(width: controlWidth, alignment: .trailing)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Visibility", subtitle: "Show only during warning or keep visible while open") {
                Picker("Countdown visibility", selection: $overlaySettings.displayMode) {
                    ForEach(CountdownOverlayDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: controlWidth, alignment: .trailing)
                .disabled(!overlaySettings.isEnabled)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Display", subtitle: "Choose a specific monitor or follow the cursor") {
                Picker("Countdown display", selection: displayTargetSelection) {
                    Text("Main display").tag(CountdownDisplayTarget.main.storageValue)
                    Text("Screen with cursor").tag(CountdownDisplayTarget.cursor.storageValue)
                    if !connectedScreens.isEmpty {
                        Divider()
                        ForEach(connectedScreens) { screen in
                            Text(screen.name).tag(CountdownDisplayTarget.screen(id: screen.id).storageValue)
                        }
                    }
                }
                .labelsHidden()
                .frame(width: controlWidth, alignment: .trailing)
                .disabled(!overlaySettings.isEnabled)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Position", subtitle: "Clicks pass through to apps behind it") {
                Picker("Countdown position", selection: $overlaySettings.corner) {
                    ForEach(CountdownCorner.allCases) { corner in
                        Text(corner.title).tag(corner)
                    }
                }
                .labelsHidden()
                .frame(width: controlWidth, alignment: .trailing)
                .disabled(!overlaySettings.isEnabled)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Size") {
                Picker("Countdown size", selection: $overlaySettings.size) {
                    ForEach(CountdownOverlaySize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: controlWidth, alignment: .trailing)
                .disabled(!overlaySettings.isEnabled)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Opacity") {
                HStack(spacing: 8) {
                    Slider(value: $overlaySettings.opacity, in: CountdownOverlaySettings.opacityRange, step: 0.05)
                    Text("\(Int((overlaySettings.opacity * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
                .frame(width: controlWidth, alignment: .trailing)
                .disabled(!overlaySettings.isEnabled)
            }
            Divider().padding(.leading, 12)
            SettingsRow(title: "Preview", subtitle: "Show a 10-second sample") {
                Button("Preview countdown", action: previewCountdown)
                    .disabled(!overlaySettings.isEnabled)
                    .frame(width: controlWidth, alignment: .trailing)
            }
        }
    }

    private var displayTargetSelection: Binding<String> {
        Binding(
            get: {
                let target = overlaySettings.displayTarget
                if case .screen(let id) = target,
                   !connectedScreens.contains(where: { $0.id == id }) {
                    return CountdownDisplayTarget.main.storageValue
                }
                return target.storageValue
            },
            set: { newValue in
                overlaySettings.displayTarget = CountdownDisplayTarget(storageValue: newValue)
            }
        )
    }

    private func timerDetailEditor(for profile: Binding<TimerProfile>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Settings below apply only to this timer.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)

                SettingsCard(title: "Status", systemImage: "sparkles") {
                    SettingsRow(title: "Enabled", subtitle: "Only one timer can be enabled at a time") {
                        Toggle("", isOn: profile.isEnabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .frame(width: controlWidth, alignment: .trailing)
                    }
                    Divider().padding(.leading, 12)
                    SettingsRow(title: "Summary", subtitle: "Generated from this timer's settings") {
                        Text(profile.wrappedValue.generatedName())
                            .font(.callout)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.secondary)
                            .frame(width: controlWidth, alignment: .trailing)
                    }
                }

                let presets: [TimeInterval] = [60, 180, 300, 900]
                SettingsCard(title: "Timer", systemImage: "clock") {
                    SettingsRow(title: "Cycle") {
                        VStack(alignment: .trailing, spacing: 8) {
                            Picker("", selection: cycleSelection(for: profile, presets: presets)) {
                                ForEach(presets, id: \.self) { value in
                                    Text(DurationFormatting.humanReadable(value, compactSpacing: true)).tag(tag(for: value))
                                }
                                Text("Custom").tag("custom")
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: controlWidth, alignment: .trailing)

                            if cycleSelection(for: profile, presets: presets).wrappedValue == "custom" {
                                Stepper(value: Binding(
                                    get: { profile.wrappedValue.cycleDuration },
                                    set: { newValue in
                                        profile.wrappedValue.cycleDuration = newValue
                                    }
                                ), in: 60...86400, step: 60) {
                                    Text(DurationFormatting.humanReadable(profile.wrappedValue.cycleDuration))
                                }
                                .frame(width: controlWidth, alignment: .trailing)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    Divider().padding(.leading, 12)
                    SettingsRow(title: "Warn before end") {
                        Stepper(value: Binding(
                            get: { profile.wrappedValue.warningLeadTime },
                            set: { newValue in
                                profile.wrappedValue.warningLeadTime = newValue
                            }
                        ), in: 3...300, step: 1) {
                            Text("\(Int(profile.wrappedValue.warningLeadTime))s")
                        }
                        .frame(width: controlWidth, alignment: .trailing)
                    }

                    if !profile.wrappedValue.eligibleHigherTimeframeMinutes.isEmpty {
                        Divider().padding(.leading, 12)
                        SettingsRow(
                            title: "Accent on higher TF",
                            subtitle: "Distinct sound & badge when larger bars also close"
                        ) {
                            HStack(spacing: 6) {
                                ForEach(profile.wrappedValue.eligibleHigherTimeframeMinutes, id: \.self) { minutes in
                                    let isSelected = profile.wrappedValue.higherTimeframeAlertMinutes.contains(minutes)
                                    Button {
                                        var updated = profile.wrappedValue
                                        if isSelected {
                                            updated.higherTimeframeAlertMinutes.remove(minutes)
                                        } else {
                                            updated.higherTimeframeAlertMinutes.insert(minutes)
                                        }
                                        profile.wrappedValue = updated
                                    } label: {
                                        Text(DurationFormatting.humanReadable(TimeInterval(minutes * 60), compactSpacing: true))
                                            .font(.caption)
                                            .fontWeight(isSelected ? .semibold : .regular)
                                            .padding(.horizontal, 10)
                                            .frame(height: 28)
                                            .background(isSelected ? Color.accentColor : Color.gray.opacity(0.2))
                                            .foregroundColor(isSelected ? .white : .primary)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .frame(width: controlWidth, alignment: .trailing)
                        }
                    }
                }

                SettingsCard(title: "Schedule", systemImage: "calendar") {
                    SettingsRow(
                        title: "Market preset",
                        subtitle: profile.wrappedValue.schedulePreset?.subtitle ?? "Custom timezone, days, and hours"
                    ) {
                        Picker("", selection: schedulePresetSelection(for: profile)) {
                            ForEach(MarketSchedulePreset.allCases) { preset in
                                Text(preset.title).tag(preset.rawValue)
                            }
                            Text("Custom").tag("custom")
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .frame(width: controlWidth, alignment: .trailing)
                    }

                    Divider().padding(.leading, 12)
                    SettingsRow(title: "Timezone") {
                        TimezonePicker(selectedTimezone: Binding(
                            get: { profile.wrappedValue.timezoneIdentifier },
                            set: { profile.wrappedValue.timezoneIdentifier = $0 }
                        ))
                        .frame(width: controlWidth, alignment: .trailing)
                    }

                    Divider().padding(.leading, 12)
                    SettingsRow(
                        title: "Active days",
                        subtitle: profile.wrappedValue.isOvernightWindow ? "Session open days (closes next day)" : nil
                    ) {
                        VStack(alignment: .trailing, spacing: 8) {
                            WeekdayPicker(selectedWeekdays: Binding(
                                get: { profile.wrappedValue.enabledWeekdays },
                                set: { profile.wrappedValue.enabledWeekdays = $0 }
                            ))
                        }
                        .frame(width: controlWidth, alignment: .trailing)
                    }

                    Divider().padding(.leading, 12)
                    SettingsRow(title: "Open time") {
                        DatePicker(
                            "",
                            selection: dateBinding(for: profile.watchStart),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .frame(width: controlWidth, alignment: .trailing)
                    }

                    Divider().padding(.leading, 12)
                    SettingsRow(
                        title: "Close time",
                        subtitle: closeTimeSubtitle(for: profile.wrappedValue)
                    ) {
                        DatePicker(
                            "",
                            selection: dateBinding(for: profile.watchEnd),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .frame(width: controlWidth, alignment: .trailing)
                    }

                    Divider().padding(.leading, 12)
                    SettingsRow(
                        title: "Regular open anchor",
                        subtitle: profile.wrappedValue.regularOpen != nil
                            ? "Resets 15m / 1h bar alignment at official open"
                            : "Uses Open time as the bar alignment anchor"
                    ) {
                        HStack(spacing: 8) {
                            if profile.wrappedValue.regularOpen != nil {
                                DatePicker(
                                    "",
                                    selection: regularOpenDateBinding(for: profile),
                                    displayedComponents: .hourAndMinute
                                )
                                .labelsHidden()
                                .datePickerStyle(.compact)
                            }
                            Toggle(
                                "Regular open anchor",
                                isOn: Binding(
                                    get: { profile.wrappedValue.regularOpen != nil },
                                    set: { isEnabled in
                                        var updated = profile.wrappedValue
                                        updated.regularOpen = isEnabled ? DateComponents(hour: 9, minute: 30) : nil
                                        profile.wrappedValue = updated
                                    }
                                )
                            )
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                        .frame(width: controlWidth, alignment: .trailing)
                    }

                    Divider().padding(.leading, 12)
                    SettingsRow(
                        title: "Skip US market holidays",
                        subtitle: usHolidaySubtitle
                    ) {
                        Toggle("Skip US market holidays", isOn: profile.skipUSMarketHolidays)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .frame(width: controlWidth, alignment: .trailing)
                    }
                }

                HStack {
                    Button {
                        cloneTimer(profileID: profile.wrappedValue.id)
                    } label: {
                        Label("Clone Timer", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    Button(role: .destructive) {
                        requestDeletion(profileIDs: [profile.wrappedValue.id])
                    } label: {
                        Label("Delete Timer", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 4)
            }
            .padding(20)
        }
        .navigationTitle("\(profile.wrappedValue.cycleLabel) Timer")
    }

    private func binding(for id: UUID) -> Binding<TimerProfile>? {
        guard let profile = timerStore.profiles.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { timerStore.profiles.first(where: { $0.id == id }) ?? profile },
            set: { timerStore.updateProfile($0) }
        )
    }

    private func schedulePresetSelection(for profile: Binding<TimerProfile>) -> Binding<String> {
        Binding<String>(
            get: {
                profile.wrappedValue.schedulePreset?.rawValue ?? "custom"
            },
            set: { newValue in
                guard let preset = MarketSchedulePreset(rawValue: newValue) else { return }
                var updated = profile.wrappedValue
                updated.apply(preset: preset)
                profile.wrappedValue = updated
            }
        )
    }

    private var usHolidaySubtitle: String {
        guard let next = USMarketHolidays.nextHoliday() else {
            return "Skips NYSE/Nasdaq full-day closures"
        }
        return "Skips NYSE/Nasdaq full-day closures · Next: \(next.name) (\(HolidayDateFormatter.format(next.date)))"
    }

    private func closeTimeSubtitle(for profile: TimerProfile) -> String? {
        if !profile.hasValidWindow {
            return "Must differ from open time"
        }
        return profile.isOvernightWindow ? "Next day (+1d)" : nil
    }

    private func cycleSelection(for profile: Binding<TimerProfile>, presets: [TimeInterval]) -> Binding<String> {
        Binding<String>(
            get: {
                if let match = presets.first(where: { abs($0 - profile.wrappedValue.cycleDuration) < 0.1 }) {
                    return tag(for: match)
                }
                return "custom"
            },
            set: { newValue in
                if newValue == "custom" {
                    if let match = presets.first(where: { abs($0 - profile.wrappedValue.cycleDuration) < 0.1 }) {
                        profile.wrappedValue.cycleDuration = max(60, match + 60)
                    }
                    return
                }
                if let presetValue = Double(newValue), presets.contains(presetValue) {
                    profile.wrappedValue.cycleDuration = presetValue
                }
            }
        )
    }

    private func tag(for preset: TimeInterval) -> String {
        String(Int(preset))
    }

    private func addAndSelectTimer() {
        let previousSelection = selection
        timerStore.addProfile()
        if let added = timerStore.profiles.last {
            selection = .timer(added.id)
        } else {
            selection = previousSelection
        }
    }

    private func ensureSelection() {
        switch selection {
        case .general:
            return
        case .timer(let id):
            if timerStore.profiles.contains(where: { $0.id == id }) {
                return
            }
        case nil:
            break
        }

        if let preferredID = timerStore.activeProfile?.id ?? timerStore.profiles.first?.id {
            selection = .timer(preferredID)
        } else {
            selection = .general
        }
    }

    private func cloneTimer(profileID: UUID) {
        if let cloneID = timerStore.cloneProfile(profileID) {
            selection = .timer(cloneID)
        }
    }

    private func requestDeletion(profileIDs: Set<UUID>) {
        let profiles = timerStore.profiles.filter { profileIDs.contains($0.id) }
        guard !profiles.isEmpty else { return }
        pendingDeletion = profiles
    }

    private func deleteTimers(_ profiles: [TimerProfile]) {
        let ids = Set(profiles.map(\.id))
        let offsets = IndexSet(timerStore.profiles.enumerated().compactMap {
            ids.contains($0.element.id) ? $0.offset : nil
        })
        timerStore.removeProfiles(at: offsets)
        ensureSelection()
    }

    private func regularOpenDateBinding(for profile: Binding<TimerProfile>) -> Binding<Date> {
        Binding<Date>(
            get: {
                let comps = profile.wrappedValue.regularOpen ?? DateComponents(hour: 9, minute: 30)
                return Calendar.current.date(from: comps)
                    ?? Calendar.current.startOfDay(for: Date())
            },
            set: { newDate in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                var updated = profile.wrappedValue
                updated.regularOpen = DateComponents(hour: parts.hour, minute: parts.minute)
                profile.wrappedValue = updated
            }
        )
    }

    private func dateBinding(for components: Binding<DateComponents>) -> Binding<Date> {
        Binding<Date>(
            get: {
                Calendar.current.date(from: components.wrappedValue)
                ?? Calendar.current.startOfDay(for: Date())
            },
            set: { newDate in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                components.wrappedValue = DateComponents(hour: parts.hour, minute: parts.minute)
            }
        )
    }
}

#Preview {
    let defaults = UserDefaults(suiteName: "com.m.PriceActionTimer.preview")!
    let store = TimerStore.preview
    SettingsView(
        timerStore: store,
        overlaySettings: CountdownOverlaySettings(userDefaults: defaults),
        soundSettings: store.soundPlayer.settings,
        launchAtLogin: LaunchAtLoginController()
    )
}

private struct SettingsListRow: View {
    let profile: TimerProfile
    let isEnabled: Bool

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isEnabled ? Color.green : Color.gray)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(profile.cycleLabel) cycle")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(profile.timeRangeDescription())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    let systemImage: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .foregroundStyle(.primary)
                }
                Text(title)
                    .font(.headline)
            }
            VStack(spacing: 0) {
                content
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct SettingsRow<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            content
                .frame(maxWidth: 240, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
    }
}

private struct WeekdayPicker: View {
    @Binding var selectedWeekdays: Set<Int>

    private let weekdays: [(Int, String)] = [
        (2, "Mon"),
        (3, "Tue"),
        (4, "Wed"),
        (5, "Thu"),
        (6, "Fri"),
        (7, "Sat"),
        (1, "Sun")
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(weekdays, id: \.0) { weekday in
                WeekdayButton(
                    day: weekday.1,
                    isSelected: selectedWeekdays.contains(weekday.0)
                ) {
                    if selectedWeekdays.contains(weekday.0) {
                        selectedWeekdays.remove(weekday.0)
                    } else {
                        selectedWeekdays.insert(weekday.0)
                    }
                }
            }
        }
    }
}

private struct WeekdayButton: View {
    let day: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(day)
                .font(.caption)
                .fontWeight(isSelected ? .semibold : .regular)
                .frame(width: 30, height: 28)
                .background(isSelected ? Color.accentColor : Color.gray.opacity(0.2))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

@MainActor
private enum HolidayDateFormatter {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        f.dateFormat = "MMM d"
        return f
    }()

    static func format(_ date: Date) -> String {
        formatter.string(from: date)
    }
}

private enum TimezoneCatalog {
    struct Entry: Identifiable {
        let identifier: String
        let displayLabel: String
        let searchKey: String
        var id: String { identifier }
    }

    static let commonCities: [(String, String)] = [
        ("New York", "America/New_York"),
        ("Chicago", "America/Chicago"),
        ("Los Angeles", "America/Los_Angeles"),
        ("London", "Europe/London"),
        ("Frankfurt", "Europe/Berlin"),
        ("Hong Kong", "Asia/Hong_Kong"),
        ("Tokyo", "Asia/Tokyo"),
        ("Shanghai", "Asia/Shanghai"),
        ("Singapore", "Asia/Singapore"),
        ("Sydney", "Australia/Sydney"),
    ]

    /// Precomputed once to avoid constructing ~440 TimeZone instances on every search keystroke.
    static let allEntries: [Entry] = TimeZone.knownTimeZoneIdentifiers.map { identifier in
        let tz = TimeZone(identifier: identifier)
        let abbr = tz?.abbreviation() ?? ""
        let readable = identifier.replacingOccurrences(of: "_", with: " ")
        let label = abbr.isEmpty ? readable : "\(readable) (\(abbr))"
        return Entry(
            identifier: identifier,
            displayLabel: label,
            searchKey: "\(readable.lowercased()) \(abbr.lowercased())"
        )
    }
}

private struct TimezonePicker: View {
    @Binding var selectedTimezone: String
    @State private var showingPopover = false
    @State private var searchText = ""

    private var commonTimezones: [(String, String)] {
        let currentTZ = TimeZone.current.identifier
        var seen = Set<String>([currentTZ])
        var result: [(String, String)] = [("Local", currentTZ)]

        for (city, identifier) in TimezoneCatalog.commonCities {
            guard !seen.contains(identifier) else { continue }
            let abbr = TimeZone(identifier: identifier)?.abbreviation()
            let label = abbr.map { "\(city) (\($0))" } ?? city
            result.append((label, identifier))
            seen.insert(identifier)
        }

        return result
    }

    private var displayName: String {
        if selectedTimezone == TimeZone.current.identifier {
            return "Local"
        }
        if let match = TimezoneCatalog.commonCities.first(where: { $0.1 == selectedTimezone }) {
            let abbr = TimeZone(identifier: match.1)?.abbreviation()
            return abbr.map { "\(match.0) (\($0))" } ?? match.0
        }
        let tz = TimeZone(identifier: selectedTimezone)
        let abbr = tz?.abbreviation() ?? ""
        let name = selectedTimezone.replacingOccurrences(of: "_", with: " ")
        return abbr.isEmpty ? name : "\(name) (\(abbr))"
    }

    private var filteredTimezones: [TimezoneCatalog.Entry] {
        guard !searchText.isEmpty else { return [] }
        let query = searchText.lowercased()
        let commonIdentifiers = Set(commonTimezones.map(\.1))

        return Array(
            TimezoneCatalog.allEntries
                .lazy
                .filter { !commonIdentifiers.contains($0.identifier) && $0.searchKey.contains(query) }
                .prefix(20)
        )
    }

    var body: some View {
        Button {
            showingPopover = true
        } label: {
            HStack {
                Text(displayName)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showingPopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Search timezone...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 8)
                    .padding(.top, 8)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Text("Common")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 4)

                        ForEach(commonTimezones, id: \.1) { tz in
                            timezoneRow(label: tz.0, identifier: tz.1)
                        }

                        if !searchText.isEmpty {
                            if filteredTimezones.isEmpty {
                                Text("No results for \"\(searchText)\"")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                            } else {
                                Divider()
                                    .padding(.vertical, 4)

                                Text("Search Results")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)

                                ForEach(filteredTimezones) { entry in
                                    timezoneRow(label: entry.displayLabel, identifier: entry.identifier)
                                }
                            }
                        } else {
                            Text("Type to search all timezones")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
            .frame(width: 280)
            .padding(.bottom, 8)
        }
    }

    private func timezoneRow(label: String, identifier: String) -> some View {
        Button {
            selectedTimezone = identifier
            showingPopover = false
            searchText = ""
        } label: {
            HStack {
                Text(label)
                    .font(.subheadline)
                Spacer()
                if selectedTimezone == identifier {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.blue)
                        .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(selectedTimezone == identifier ? Color.accentColor.opacity(0.1) : Color.clear)
    }
}
