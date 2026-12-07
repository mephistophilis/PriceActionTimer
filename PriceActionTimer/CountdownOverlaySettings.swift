//
//  CountdownOverlaySettings.swift
//  PriceActionTimer
//

import Combine
import Foundation

nonisolated enum CountdownCorner: String, CaseIterable, Identifiable, Sendable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .topLeft:
            return "Top Left"
        case .topRight:
            return "Top Right"
        case .bottomLeft:
            return "Bottom Left"
        case .bottomRight:
            return "Bottom Right"
        }
    }
}

nonisolated enum CountdownOverlayDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case warningOnly
    case alwaysWhenRunning

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warningOnly:
            return "Warning period only"
        case .alwaysWhenRunning:
            return "Always while open"
        }
    }
}

nonisolated enum CountdownOverlaySize: String, CaseIterable, Identifiable, Sendable {
    case compact
    case regular
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact:
            return "Compact"
        case .regular:
            return "Regular"
        case .large:
            return "Large"
        }
    }

    var scale: CGFloat {
        switch self {
        case .compact:
            return 0.8
        case .regular:
            return 1.0
        case .large:
            return 1.25
        }
    }
}

nonisolated enum CountdownDisplayTarget: Equatable, Hashable, Sendable {
    case main
    case cursor
    case screen(id: UInt32)

    var storageValue: String {
        switch self {
        case .main:
            return "main"
        case .cursor:
            return "cursor"
        case .screen(let id):
            return "screen:\(id)"
        }
    }

    init(storageValue: String?) {
        guard let storageValue else {
            self = .main
            return
        }
        switch storageValue {
        case "main":
            self = .main
        case "cursor":
            self = .cursor
        default:
            if storageValue.hasPrefix("screen:"),
               let id = UInt32(storageValue.dropFirst("screen:".count)) {
                self = .screen(id: id)
            } else {
                self = .main
            }
        }
    }
}

@MainActor
final class CountdownOverlaySettings: ObservableObject {
    static let opacityRange: ClosedRange<Double> = 0.25...1.0
    static let defaultOpacity: Double = 0.85

    @Published var isEnabled: Bool {
        didSet {
            userDefaults.set(isEnabled, forKey: Self.isEnabledKey)
        }
    }

    @Published var corner: CountdownCorner {
        didSet {
            userDefaults.set(corner.rawValue, forKey: Self.cornerKey)
        }
    }

    @Published var displayTarget: CountdownDisplayTarget {
        didSet {
            userDefaults.set(displayTarget.storageValue, forKey: Self.displayTargetKey)
        }
    }

    @Published var displayMode: CountdownOverlayDisplayMode {
        didSet {
            userDefaults.set(displayMode.rawValue, forKey: Self.displayModeKey)
        }
    }

    @Published var size: CountdownOverlaySize {
        didSet {
            userDefaults.set(size.rawValue, forKey: Self.sizeKey)
        }
    }

    @Published var opacity: Double {
        didSet {
            let clamped = Self.clampOpacity(opacity)
            if clamped != opacity {
                opacity = clamped
                return
            }
            userDefaults.set(clamped, forKey: Self.opacityKey)
        }
    }

    private let userDefaults: UserDefaults

    private static let isEnabledKey = "com.m.PriceActionTimer.overlay.isEnabled"
    private static let cornerKey = "com.m.PriceActionTimer.overlay.corner"
    private static let displayTargetKey = "com.m.PriceActionTimer.overlay.displayTarget"
    private static let displayModeKey = "com.m.PriceActionTimer.overlay.displayMode"
    private static let sizeKey = "com.m.PriceActionTimer.overlay.size"
    private static let opacityKey = "com.m.PriceActionTimer.overlay.opacity"

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults

        let storedIsEnabled = userDefaults.object(forKey: Self.isEnabledKey) == nil
            ? true
            : userDefaults.bool(forKey: Self.isEnabledKey)
        let storedCorner = userDefaults.string(forKey: Self.cornerKey)
            .flatMap(CountdownCorner.init(rawValue:))
            ?? .bottomRight
        let storedDisplayTarget = CountdownDisplayTarget(
            storageValue: userDefaults.string(forKey: Self.displayTargetKey)
        )
        let storedDisplayMode = userDefaults.string(forKey: Self.displayModeKey)
            .flatMap(CountdownOverlayDisplayMode.init(rawValue:))
            ?? .warningOnly
        let storedSize = userDefaults.string(forKey: Self.sizeKey)
            .flatMap(CountdownOverlaySize.init(rawValue:))
            ?? .regular
        let storedOpacity = userDefaults.object(forKey: Self.opacityKey) == nil
            ? Self.defaultOpacity
            : Self.clampOpacity(userDefaults.double(forKey: Self.opacityKey))

        self.isEnabled = storedIsEnabled
        self.corner = storedCorner
        self.displayTarget = storedDisplayTarget
        self.displayMode = storedDisplayMode
        self.size = storedSize
        self.opacity = storedOpacity
    }

    static func clampOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultOpacity }
        return min(max(value, opacityRange.lowerBound), opacityRange.upperBound)
    }
}
