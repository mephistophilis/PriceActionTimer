import AppKit
import Combine
import SwiftUI

nonisolated struct OverlayScreenDescriptor: Equatable, Identifiable, Sendable {
    let id: UInt32
    let name: String
    let frame: CGRect
    let visibleFrame: CGRect
}

@MainActor
final class CountdownOverlayController: ObservableObject {
    let settings: CountdownOverlaySettings
    private(set) var entries: [CountdownOverlayEntry] = []

    private let timerStore: TimerStore
    private let presentsWindows: Bool
    private let now: () -> Date
    private var panel: CountdownPanel?
    private var subscriptions: [AnyCancellable] = []
    private var timerSubscriptions: [UUID: AnyCancellable] = [:]
    private var subscribedDisplayMode: CountdownOverlayDisplayMode?
    private var refreshQueued = false
    private var isStopped = false
    private var previewDeadline: Date?
    private var previewTimer: DispatchSourceTimer?
    private var renderedEntries: [CountdownOverlayEntry] = []
    private var renderedSize: CountdownOverlaySize?
    private var renderedOpacity: Double?

    init(
        timerStore: TimerStore,
        settings: CountdownOverlaySettings,
        presentsWindows: Bool = true,
        now: @escaping () -> Date = Date.init
    ) {
        self.timerStore = timerStore
        self.settings = settings
        self.presentsWindows = presentsWindows
        self.now = now

        subscriptions = [
            timerStore.objectWillChange.sink { [weak self] _ in self?.queueRefresh() },
            settings.objectWillChange.sink { [weak self] _ in self?.queueRefresh() },
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.queueRefresh() },
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.queueRefresh() }
        ]
        // StateObject can initialize during a SwiftUI graph update; create windows on the next turn.
        queueRefresh()
    }

    func preview() {
        guard !isStopped, settings.isEnabled else { return }
        previewDeadline = now().addingTimeInterval(10)
        previewTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now(), repeating: .milliseconds(250))
        timer.setEventHandler { [weak self] in self?.refresh() }
        previewTimer = timer
        timer.resume()
        refresh()
    }

    func stop() {
        isStopped = true
        previewTimer?.cancel()
        previewTimer = nil
        subscriptions.removeAll()
        timerSubscriptions.removeAll()
        entries = []
        panel?.orderOut(nil)
        panel = nil
    }

    private func queueRefresh() {
        guard !refreshQueued, !isStopped else { return }
        refreshQueued = true
        // ObservableObject publishes before mutation; coalesce updates and read the completed state.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshQueued = false
            self.refresh()
        }
    }

    func refresh() {
        guard !isStopped else { return }
        syncTimerSubscriptions()
        var updated: [CountdownOverlayEntry] = []
        if settings.isEnabled,
           let profile = timerStore.activeProfile,
           let manager = timerStore.manager(for: profile.id) {
            let seconds: Int? = switch settings.displayMode {
            case .warningOnly:
                manager.displayedWarningSeconds
            case .alwaysWhenRunning:
                manager.displayedActiveSeconds
            }
            if let seconds, seconds > 0 {
                updated = [
                    CountdownOverlayEntry(
                        id: profile.id.uuidString,
                        title: manager.formattedCycleLength(),
                        seconds: seconds,
                        isWarning: manager.phase == .warning,
                        higherTimeframeBadge: manager.higherTimeframeBadge
                    )
                ]
            }
        }

        if let deadline = previewDeadline {
            let remaining = Int(ceil(deadline.timeIntervalSince(now())))
            if remaining <= 0 || !settings.isEnabled {
                previewDeadline = nil
                previewTimer?.cancel()
                previewTimer = nil
            } else if updated.isEmpty {
                let cycle = timerStore.activeManager?.formattedCycleLength() ?? "1m"
                updated = [CountdownOverlayEntry(id: "preview", title: cycle, seconds: remaining, isWarning: true)]
            }
        }

        entries = updated
        guard presentsWindows else { return }

        let screens = Self.connectedScreens()
        guard !entries.isEmpty,
              let visibleFrame = Self.resolveVisibleFrame(
                target: settings.displayTarget,
                screens: screens,
                cursorLocation: NSEvent.mouseLocation
              ) else {
            panel?.orderOut(nil)
            return
        }

        let panel = panel ?? makePanel()
        if renderedEntries != entries
            || renderedSize != settings.size
            || renderedOpacity != settings.opacity
            || panel.contentView == nil {
            let view = CountdownOverlayView(entries: entries, size: settings.size, opacity: settings.opacity)
            if let hostingView = panel.contentView as? NSHostingView<CountdownOverlayView> {
                hostingView.rootView = view
            } else {
                panel.contentView = NSHostingView(rootView: view)
            }
            renderedEntries = entries
            renderedSize = settings.size
            renderedOpacity = settings.opacity
        }
        let cardSize = CountdownOverlayView.cardSize(for: settings.size)
        let size = CGSize(
            width: cardSize.width + 2 * CountdownOverlayView.inset,
            height: CGFloat(entries.count) * cardSize.height
                + CGFloat(max(0, entries.count - 1)) * CountdownOverlayView.spacing
                + 2 * CountdownOverlayView.inset
        )
        let frame = Self.frame(for: size, in: visibleFrame, corner: settings.corner)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        panel.orderFrontRegardless()
    }

    static func connectedScreens() -> [OverlayScreenDescriptor] {
        NSScreen.screens.enumerated().map { index, screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? UInt32(index)
            return OverlayScreenDescriptor(
                id: id,
                name: screen.localizedName,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame
            )
        }
    }

    static func resolveVisibleFrame(
        target: CountdownDisplayTarget,
        screens: [OverlayScreenDescriptor],
        cursorLocation: CGPoint
    ) -> CGRect? {
        guard let fallback = screens.first else { return nil }
        switch target {
        case .main:
            return fallback.visibleFrame
        case .cursor:
            return (screens.first { $0.frame.contains(cursorLocation) } ?? fallback).visibleFrame
        case .screen(let id):
            return (screens.first { $0.id == id } ?? fallback).visibleFrame
        }
    }

    static func frame(for size: CGSize, in visibleFrame: CGRect, corner: CountdownCorner) -> CGRect {
        let margin: CGFloat = 24
        let isLeft = corner == .topLeft || corner == .bottomLeft
        let isTop = corner == .topLeft || corner == .topRight
        return CGRect(
            x: isLeft ? visibleFrame.minX + margin : visibleFrame.maxX - size.width - margin,
            y: isTop ? visibleFrame.maxY - size.height - margin : visibleFrame.minY + margin,
            width: size.width,
            height: size.height
        )
    }

    private func syncTimerSubscriptions() {
        let activeID = timerStore.activeProfile?.id
        if subscribedDisplayMode != settings.displayMode {
            timerSubscriptions.removeAll()
            subscribedDisplayMode = settings.displayMode
        }
        for id in timerSubscriptions.keys where id != activeID {
            timerSubscriptions[id] = nil
        }
        guard let activeID,
              timerSubscriptions[activeID] == nil,
              let manager = timerStore.manager(for: activeID) else { return }

        let secondsPublisher: AnyPublisher<Int?, Never> = switch settings.displayMode {
        case .warningOnly:
            manager.$displayedWarningSeconds.removeDuplicates().eraseToAnyPublisher()
        case .alwaysWhenRunning:
            manager.$displayedActiveSeconds.removeDuplicates().eraseToAnyPublisher()
        }

        timerSubscriptions[activeID] = Publishers.CombineLatest3(
            secondsPublisher,
            manager.$profile.map(\.cycleDuration).removeDuplicates(),
            manager.$closingHigherTimeframeMinutes.removeDuplicates()
        )
        .dropFirst()
        .sink { [weak self] _ in self?.queueRefresh() }
    }

    private func makePanel() -> CountdownPanel {
        let panel = CountdownPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.title = "Desktop countdown"
        self.panel = panel
        return panel
    }

    deinit {
        previewTimer?.cancel()
    }
}

private final class CountdownPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
