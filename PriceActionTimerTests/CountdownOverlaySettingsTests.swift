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
    }

    @Test
    func roundTripsDisabledCornerAndDisplayTarget() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = CountdownOverlaySettings(userDefaults: defaults)
        settings.isEnabled = false
        settings.corner = .topLeft
        settings.displayTarget = .screen(id: 42)

        let restored = CountdownOverlaySettings(userDefaults: defaults)

        #expect(!restored.isEnabled)
        #expect(restored.corner == .topLeft)
        #expect(restored.displayTarget == .screen(id: 42))

        settings.displayTarget = .cursor
        #expect(CountdownOverlaySettings(userDefaults: defaults).displayTarget == .cursor)
    }

    @Test
    func invalidCornerAndDisplayTargetFallBackToDefaults() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("center", forKey: "com.m.PriceActionTimer.overlay.corner")
        defaults.set("screen:not-a-number", forKey: "com.m.PriceActionTimer.overlay.displayTarget")

        let settings = CountdownOverlaySettings(userDefaults: defaults)

        #expect(settings.corner == .bottomRight)
        #expect(settings.displayTarget == .main)
    }

    private func makeIsolatedUserDefaults() -> (UserDefaults, String) {
        let suiteName = "CountdownOverlaySettingsTests.\(UUID().uuidString)"
        return (UserDefaults(suiteName: suiteName)!, suiteName)
    }
}
