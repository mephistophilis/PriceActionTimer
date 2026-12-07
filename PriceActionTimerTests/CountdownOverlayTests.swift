import AppKit
import Foundation
import Testing
@testable import PriceActionTimer

@MainActor
struct CountdownOverlayTests {
    @Test func warningCountdownAppearsUpdatesAndDisappearsAtNextCycle() async throws {
        let fixture = OverlayFixture(at: "2026-09-02T09:30:49Z")
        defer { fixture.close() }
        #expect(fixture.overlay.entries.isEmpty)

        fixture.clock.date = date("2026-09-02T09:30:50Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.first?.seconds == 10)
        fixture.clock.date = date("2026-09-02T09:30:51Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.first?.seconds == 9)
        fixture.clock.date = date("2026-09-02T09:30:55Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.first?.seconds == 5)
        fixture.clock.date = date("2026-09-02T09:31:00Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.isEmpty)
    }

    @Test func overlayKeepsCycleLabelWhileEnteringFinalSeconds() async throws {
        let profile = TimerProfile(cycleDuration: 300, warningLeadTime: 10, timezoneIdentifier: "UTC")
        let fixture = OverlayFixture(at: "2026-09-02T09:34:50Z", profiles: [profile])
        defer { fixture.close() }
        try await settle()

        #expect(fixture.overlay.entries.first?.title == "5m")
        #expect(fixture.overlay.entries.first?.countdown == "10s")
        fixture.clock.date = date("2026-09-02T09:34:55Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.first?.title == "5m")
        #expect(fixture.overlay.entries.first?.countdown == "5s")
    }

    @Test func overlayUsesConfiguredWarningTimeAndRoundsSecondsUp() async throws {
        let profile = TimerProfile(cycleDuration: 60, warningLeadTime: 20, timezoneIdentifier: "UTC")
        let fixture = OverlayFixture(at: "2026-09-02T09:30:40Z", profiles: [profile])
        defer { fixture.close() }
        try await settle()
        #expect(fixture.overlay.entries.first?.seconds == 20)
        fixture.clock.date.addTimeInterval(0.25)
        fixture.store.refresh()
        fixture.overlay.refresh()
        #expect(fixture.overlay.entries.first?.seconds == 20)
    }

    @Test func disablingOverlayAndStoppingStoreHideTheCountdown() async throws {
        let fixture = OverlayFixture()
        defer { fixture.close() }
        try await settle()
        #expect(fixture.overlay.entries.count == 1)
        fixture.settings.isEnabled = false
        try await settle()
        #expect(fixture.overlay.entries.isEmpty)
        fixture.settings.isEnabled = true
        try await settle()
        #expect(fixture.overlay.entries.count == 1)
        fixture.store.stop()
        try await settle()
        #expect(fixture.overlay.entries.isEmpty)
    }

    @Test func overlayTracksOnlyTheEnabledTimer() async throws {
        let first = TimerProfile(cycleDuration: 60, warningLeadTime: 10, timezoneIdentifier: "UTC")
        let second = TimerProfile(cycleDuration: 120, warningLeadTime: 70, timezoneIdentifier: "UTC")
        let fixture = OverlayFixture(profiles: [first, second])
        defer { fixture.close() }
        try await settle()
        #expect(fixture.overlay.entries.map(\.id) == [first.id.uuidString])
        fixture.store.removeProfiles(at: IndexSet(integer: 0))
        try await settle()
        #expect(fixture.overlay.entries.isEmpty)

        fixture.store.addProfile()
        var added = try #require(fixture.store.profiles.last)
        added.timezoneIdentifier = "UTC"
        fixture.store.updateProfile(added)
        fixture.store.enableProfile(added.id)
        try await settle()
        #expect(fixture.overlay.entries.map(\.id) == [added.id.uuidString])
        fixture.clock.date = date("2026-09-02T09:30:51Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.last?.seconds == 9)
    }

    @Test func previewExpiresAndYieldsToRealWarnings() {
        let fixture = OverlayFixture(at: "2026-09-02T09:30:40Z")
        defer { fixture.close() }
        fixture.overlay.preview()
        #expect(fixture.overlay.entries.first?.id == "preview")
        #expect(fixture.overlay.entries.first?.seconds == 10)
        fixture.clock.date = date("2026-09-02T09:30:49Z")
        fixture.overlay.refresh()
        #expect(fixture.overlay.entries.first?.seconds == 1)
        fixture.clock.date = date("2026-09-02T09:30:50Z")
        fixture.overlay.refresh()
        #expect(fixture.overlay.entries.isEmpty)
        fixture.store.refresh()
        fixture.overlay.preview()
        #expect(fixture.overlay.entries.first?.id == fixture.store.profiles[0].id.uuidString)
        #expect(fixture.overlay.entries.first?.seconds == 10)
    }

    @Test(arguments: CountdownCorner.allCases)
    func cornerPlacementRespectsScreenOriginAndVisibleArea(corner: CountdownCorner) {
        let visible = CGRect(x: -1600, y: 40, width: 1600, height: 860)
        let size = CGSize(width: 264, height: 120)
        let frame = CountdownOverlayController.frame(for: size, in: visible, corner: corner)
        #expect(visible.contains(frame))
        let left = corner == .topLeft || corner == .bottomLeft
        let top = corner == .topLeft || corner == .topRight
        #expect(left ? frame.minX == visible.minX + 24 : frame.maxX == visible.maxX - 24)
        #expect(top ? frame.maxY == visible.maxY - 24 : frame.minY == visible.minY + 24)
    }

    @Test func resolveVisibleFrameSupportsMainCursorSpecificAndFallbackDisplay() {
        let main = OverlayScreenDescriptor(
            id: 1,
            name: "Built-in",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 945)
        )
        let external = OverlayScreenDescriptor(
            id: 2,
            name: "Trading Display",
            frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1512, y: 40, width: 2560, height: 1400)
        )
        let screens = [main, external]

        #expect(
            CountdownOverlayController.resolveVisibleFrame(target: .main, screens: screens, cursorLocation: CGPoint(x: 2000, y: 500))
            == main.visibleFrame
        )
        #expect(
            CountdownOverlayController.resolveVisibleFrame(target: .cursor, screens: screens, cursorLocation: CGPoint(x: 2000, y: 500))
            == external.visibleFrame
        )
        #expect(
            CountdownOverlayController.resolveVisibleFrame(target: .cursor, screens: screens, cursorLocation: CGPoint(x: -999, y: -999))
            == main.visibleFrame
        )
        #expect(
            CountdownOverlayController.resolveVisibleFrame(target: .screen(id: 2), screens: screens, cursorLocation: .zero)
            == external.visibleFrame
        )
        // Unplugged monitor gracefully falls back to main display.
        #expect(
            CountdownOverlayController.resolveVisibleFrame(target: .screen(id: 99), screens: screens, cursorLocation: .zero)
            == main.visibleFrame
        )
        #expect(
            CountdownOverlayController.resolveVisibleFrame(target: .main, screens: [], cursorLocation: .zero)
            == nil
        )
    }

    @Test func overlayIgnoresNonWarningRunningTicks() async throws {
        let fixture = OverlayFixture(at: "2026-09-02T09:30:10Z")
        defer { fixture.close() }
        try await settle()
        #expect(fixture.overlay.entries.isEmpty)

        // Advance several running ticks outside the 10s warning window: entries stay empty and displayedWarningSeconds stays nil.
        for second in 11...20 {
            fixture.clock.date = date(String(format: "2026-09-02T09:30:%02dZ", second))
            fixture.store.refresh()
            #expect(fixture.store.activeManager?.displayedWarningSeconds == nil)
        }
        try await settle()
        #expect(fixture.overlay.entries.isEmpty)

        // Entering the warning window triggers the overlay cleanly.
        fixture.clock.date = date("2026-09-02T09:30:50Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.first?.seconds == 10)
    }

    @Test func alwaysWhenRunningModeShowsRunningCountdownAndHTFBadge() async throws {
        var profile = TimerProfile(cycleDuration: 300, warningLeadTime: 10, timezoneIdentifier: "UTC")
        profile.higherTimeframeAlertMinutes = [15]
        let fixture = OverlayFixture(at: "2026-09-02T09:42:00Z", profiles: [profile])
        defer { fixture.close() }
        try await settle()

        // Default warningOnly hides during running phase
        #expect(fixture.overlay.entries.isEmpty)

        // Switching to alwaysWhenRunning immediately displays the running countdown + 15m HTF badge
        fixture.settings.displayMode = .alwaysWhenRunning
        try await settle()
        #expect(fixture.overlay.entries.first?.seconds == 180)
        #expect(fixture.overlay.entries.first?.countdown == "3:00")
        #expect(fixture.overlay.entries.first?.isWarning == false)
        #expect(fixture.overlay.entries.first?.higherTimeframeBadge == "15m")

        // Entering warning updates isWarning to true
        fixture.clock.date = date("2026-09-02T09:44:50Z")
        fixture.store.refresh()
        try await settle()
        #expect(fixture.overlay.entries.first?.seconds == 10)
        #expect(fixture.overlay.entries.first?.isWarning == true)
        #expect(fixture.overlay.entries.first?.higherTimeframeBadge == "15m")

        // Switching back to warningOnly outside warning hides again
        fixture.clock.date = date("2026-09-02T09:46:00Z")
        fixture.store.refresh()
        fixture.settings.displayMode = .warningOnly
        try await settle()
        #expect(fixture.overlay.entries.isEmpty)
    }

    @Test func desktopPanelIsTransparentClickThroughAndMovesLive() async throws {
        let fixture = OverlayFixture(presentsWindows: true)
        defer { fixture.close() }
        #expect(!NSApp.windows.contains { $0.title == "Desktop countdown" && $0.isVisible })
        try await settle()
        let panel = try #require(NSApp.windows.first { $0.title == "Desktop countdown" && $0.isVisible })
        #expect(!panel.isOpaque)
        #expect(panel.backgroundColor.alphaComponent == 0)
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(!panel.isKeyWindow)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        let screen = try #require(NSScreen.screens.first)
        for corner in CountdownCorner.allCases {
            fixture.settings.corner = corner
            try await settle()
            #expect(panel.frame == CountdownOverlayController.frame(for: panel.frame.size, in: screen.visibleFrame, corner: corner))
        }
        fixture.settings.isEnabled = false
        try await settle()
        #expect(!panel.isVisible)
    }

    private func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(30))
    }
}

@MainActor
private final class OverlayFixture {
    let suiteName = "CountdownOverlayTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let settings: CountdownOverlaySettings
    let store: TimerStore
    let overlay: CountdownOverlayController
    let clock: OverlayClock

    init(at value: String = "2026-09-02T09:30:50Z", profiles: [TimerProfile]? = nil, presentsWindows: Bool = false) {
        defaults = UserDefaults(suiteName: suiteName)!
        settings = CountdownOverlaySettings(userDefaults: defaults)
        let clock = OverlayClock(date: ISO8601DateFormatter().date(from: value)!)
        self.clock = clock
        store = TimerStore(
            profiles: profiles ?? [TimerProfile(cycleDuration: 60, warningLeadTime: 10, timezoneIdentifier: "UTC")],
            storage: TimerProfileStorage(userDefaults: defaults, legacyFileURL: nil),
            now: { clock.date },
            soundPlayer: TimerSoundPlayer(settings: TimerSoundSettings(userDefaults: defaults), playSound: { _ in }),
            automaticallySchedules: false
        )
        overlay = CountdownOverlayController(timerStore: store, settings: settings, presentsWindows: presentsWindows, now: { clock.date })
    }

    func close() {
        overlay.stop()
        store.stop()
        defaults.removePersistentDomain(forName: suiteName)
    }
}

@MainActor
private final class OverlayClock {
    var date: Date
    init(date: Date) { self.date = date }
}
