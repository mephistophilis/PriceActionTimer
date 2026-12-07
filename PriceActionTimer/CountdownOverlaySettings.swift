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

    private let userDefaults: UserDefaults

    private static let isEnabledKey = "com.m.PriceActionTimer.overlay.isEnabled"
    private static let cornerKey = "com.m.PriceActionTimer.overlay.corner"
    private static let displayTargetKey = "com.m.PriceActionTimer.overlay.displayTarget"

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

        self.isEnabled = storedIsEnabled
        self.corner = storedCorner
        self.displayTarget = storedDisplayTarget
    }
}
