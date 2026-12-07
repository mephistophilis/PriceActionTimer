//
//  CountdownOverlaySettingsTests.swift
//  PriceActionTimerTests
//

import Foundation
import Testing
@testable import PriceActionTimer

@MainActor
struct CountdownOverlaySettingsTests {
    @Test
    func defaultsToEnabledBottomRight() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = CountdownOverlaySettings(userDefaults: defaults)

        #expect(settings.isEnabled)
        #expect(settings.corner == .bottomRight)
        #expect(settings.displayTarget == .main)
        #expect(settings.displayMode == .warningOnly)
        #expect(settings.size == .regular)
        #expect(settings.opacity == CountdownOverlaySettings.defaultOpacity)
    }

    @Test
    func roundTripsDisabledCornerDisplayTargetAppearanceAndClampsOpacity() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = CountdownOverlaySettings(userDefaults: defaults)
        settings.isEnabled = false
        settings.corner = .topLeft
        settings.displayTarget = .screen(id: 42)
        settings.displayMode = .alwaysWhenRunning
        settings.size = .compact
        settings.opacity = 0.05 // Clamped to lower bound 0.25

        let restored = CountdownOverlaySettings(userDefaults: defaults)

        #expect(!restored.isEnabled)
        #expect(restored.corner == .topLeft)
        #expect(restored.displayTarget == .screen(id: 42))
        #expect(restored.displayMode == .alwaysWhenRunning)
        #expect(restored.size == .compact)
        #expect(restored.opacity == CountdownOverlaySettings.opacityRange.lowerBound)

        settings.displayTarget = .cursor
        #expect(CountdownOverlaySettings(userDefaults: defaults).displayTarget == .cursor)
    }

    @Test
    func invalidCornerAndDisplayTargetFallBackToDefaults() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("center", forKey: "com.m.PriceActionTimer.overlay.corner")
        defaults.set("screen:not-a-number", forKey: "com.m.PriceActionTimer.overlay.displayTarget")
        defaults.set("unknown", forKey: "com.m.PriceActionTimer.overlay.displayMode")
        defaults.set("giant", forKey: "com.m.PriceActionTimer.overlay.size")

        let settings = CountdownOverlaySettings(userDefaults: defaults)

        #expect(settings.corner == .bottomRight)
        #expect(settings.displayTarget == .main)
        #expect(settings.displayMode == .warningOnly)
        #expect(settings.size == .regular)
    }

    private func makeIsolatedUserDefaults() -> (UserDefaults, String) {
        let suiteName = "CountdownOverlaySettingsTests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suiteName)!, suiteName)
    }
}
