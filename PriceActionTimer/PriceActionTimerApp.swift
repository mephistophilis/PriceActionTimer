//
//  PriceActionTimerApp.swift
//  PriceActionTimer
//
//  Created by Mephisto Mephisto on 2025/12/21.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct PriceActionTimerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var timerStore: TimerStore
    @StateObject private var countdownOverlay: CountdownOverlayController
    @StateObject private var launchAtLogin: LaunchAtLoginController

    init() {
        let defaults = Self.isTesting ? UserDefaults(suiteName: "com.m.PriceActionTimer.preview")! : .standard
        let store: TimerStore
        if Self.isTesting {
            store = TimerStore.preview
        } else {
            let soundSettings = TimerSoundSettings(userDefaults: defaults)
            store = TimerStore(
                storage: TimerProfileStorage(userDefaults: defaults),
                soundPlayer: TimerSoundPlayer(settings: soundSettings)
            )
        }
        _timerStore = StateObject(wrappedValue: store)
        _countdownOverlay = StateObject(wrappedValue: CountdownOverlayController(
            timerStore: store,
            settings: CountdownOverlaySettings(userDefaults: defaults),
            presentsWindows: !Self.isTesting
        ))
        _launchAtLogin = StateObject(wrappedValue: LaunchAtLoginController())
    }

    var body: some Scene {
        let overlay = countdownOverlay
        MenuBarExtra {
            ContentView(timerStore: timerStore, soundSettings: timerStore.soundPlayer.settings)
        } label: {
            MenuBarCountdownIcon(timerStore: timerStore)
        }
        .menuBarExtraStyle(.window)

        #if os(macOS)
        Settings {
            SettingsView(
                timerStore: timerStore,
                overlaySettings: overlay.settings,
                soundSettings: timerStore.soundPlayer.settings,
                launchAtLogin: launchAtLogin,
                previewCountdown: overlay.preview,
                previewSound: timerStore.soundPlayer.preview
            )
        }
        #endif
    }

    static var isTesting: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }
}

private struct MenuBarCountdownIcon: View {
    @ObservedObject var timerStore: TimerStore

    var body: some View {
        if let profile = timerStore.activeProfile,
           let manager = timerStore.manager(for: profile.id) {
            MenuBarCountdownCircle(manager: manager, isPaused: timerStore.isPaused)
        } else {
            Image(nsImage: MenuBarCircleImage.image(bucket: nil, stage: .idle))
                .resizable()
                .renderingMode(.original)
                .frame(width: 19, height: 19)
                .accessibilityLabel("PriceAction Timer")
                .accessibilityValue("No enabled timer")
        }
    }
}

private struct MenuBarCountdownCircle: View {
    @ObservedObject var manager: TimerManager
    let isPaused: Bool

    private var elapsedProgress: Double {
        guard !isPaused, manager.phase != .idle, manager.cycleDuration > 0 else { return 0 }
        let remaining = min(max(manager.remainingTime / manager.cycleDuration, 0), 1)
        return 1 - remaining
    }

    private var stage: MenuBarCountdownStage {
        guard !isPaused, manager.phase != .idle else { return .idle }
        if manager.remainingTime <= TimerWarning.finalSecondsThreshold { return .finalSeconds }
        if manager.phase == .warning { return .warning }
        return .running
    }

    private var bucket: Int? {
        guard stage != .idle else { return nil }
        return MenuBarCircleImage.bucket(for: elapsedProgress)
    }

    var body: some View {
        Image(nsImage: MenuBarCircleImage.image(bucket: bucket, stage: stage))
            .resizable()
            .renderingMode(.original)
            .frame(width: 19, height: 19)
            .accessibilityLabel("PriceAction Timer")
            .accessibilityValue(
                isPaused ? "Paused" : (manager.phase == .idle ? "Idle" : "\(stage.label), \(manager.compactLabel())")
            )
    }
}

nonisolated enum MenuBarCountdownStage: Hashable, Sendable {
    case idle
    case running
    case warning
    case finalSeconds

    var color: NSColor {
        switch self {
        case .idle: return .secondaryLabelColor
        case .running: return NSColor(srgbRed: 6 / 255, green: 124 / 255, blue: 253 / 255, alpha: 1)
        case .warning: return .systemOrange
        case .finalSeconds: return .systemRed
        }
    }

    var label: String {
        switch self {
        case .idle: return "Idle"
        case .running: return "Running"
        case .warning: return "Warning"
        case .finalSeconds: return "Final 5 seconds"
        }
    }
}

@MainActor
enum MenuBarCircleImage {
    private struct CacheKey: Hashable {
        let bucket: Int?
        let stage: MenuBarCountdownStage
    }

    private static var cache: [CacheKey: NSImage] = [:]

    /// Quantizes progress into 100 discrete 1% steps (ample for a 19×19px icon) to avoid redundant redraws.
    static func bucket(for progress: Double) -> Int {
        let clamped = min(max(progress, 0), 1)
        return Int((clamped * 100).rounded(.down))
    }

    static func image(bucket: Int?, stage: MenuBarCountdownStage) -> NSImage {
        let key = CacheKey(bucket: bucket, stage: stage)
        if let cached = cache[key] {
            return cached
        }
        let progress = bucket.map { Double($0) / 100.0 }
        let rendered = make(progress: progress, color: stage.color)
        cache[key] = rendered
        return rendered
    }

    static func clearCache() {
        cache.removeAll()
    }

    static func make(progress: Double? = nil, color: NSColor = .secondaryLabelColor) -> NSImage {
        let size = NSSize(width: 19, height: 19)
        let image = NSImage(size: size, flipped: false) { _ in
            let circleRect = NSRect(x: 1, y: 1, width: 17, height: 17)
            let background = NSBezierPath(ovalIn: circleRect)
            NSColor.white.withAlphaComponent(0.96).setFill()
            background.fill()
            background.lineWidth = 1.75
            color.setStroke()
            background.stroke()

            if let progress, progress > 0 {
                let sector = NSBezierPath()
                sector.move(to: NSPoint(x: 9.5, y: 9.5))
                sector.appendArc(
                    withCenter: NSPoint(x: 9.5, y: 9.5),
                    radius: 8.5,
                    startAngle: 90,
                    endAngle: 90 + 360 * min(max(progress, 0), 1),
                    clockwise: false
                )
                sector.close()
                color.setFill()
                sector.fill()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

#if os(macOS)
class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !PriceActionTimerApp.isTesting else { return }
        // Check if another instance is already running
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if runningApps.count > 1 {
            // Another instance is running, activate it and terminate this one
            for app in runningApps where app != NSRunningApplication.current {
                app.activate()
            }
            NSApp.terminate(nil)
            return
        }
    }
}
#endif
