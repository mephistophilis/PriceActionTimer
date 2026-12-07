import AppKit
import Combine
import Foundation

nonisolated struct TimerWarning: Equatable, Sendable {
    nonisolated enum Kind: Equatable, Sendable {
        case initial
        case finalSeconds
    }

    static let finalSecondsThreshold: TimeInterval = 5

    let profileID: UUID
    let kind: Kind
    /// Largest configured higher timeframe (e.g. 15 or 60 minutes) closing on this bar, if any.
    let higherTimeframeMinutes: Int?

    init(profileID: UUID, kind: Kind = .initial, higherTimeframeMinutes: Int? = nil) {
        self.profileID = profileID
        self.kind = kind
        self.higherTimeframeMinutes = higherTimeframeMinutes
    }
}

nonisolated enum AlertSoundCatalog {
    static let silentOption = "None"
    static let defaultInitialSound = "Glass"
    static let defaultFinalSecondsSound = "Ping"
    static let defaultHigherTimeframeSound = "Hero"

    static let availableSounds: [String] = [
        silentOption,
        "Glass",
        "Ping",
        "Tink",
        "Pop",
        "Hero",
        "Submarine",
        "Blow",
        "Bottle",
        "Frog",
        "Funk",
        "Morse",
        "Purr",
        "Sosumi",
        "Basso"
    ]
}

@MainActor
final class TimerSoundSettings: ObservableObject {
    @Published var isMuted: Bool {
        didSet { userDefaults.set(isMuted, forKey: Self.isMutedKey) }
    }

    @Published var initialSoundName: String {
        didSet { userDefaults.set(initialSoundName, forKey: Self.initialSoundKey) }
    }

    @Published var finalSecondsSoundName: String {
        didSet { userDefaults.set(finalSecondsSoundName, forKey: Self.finalSecondsSoundKey) }
    }

    @Published var higherTimeframeSoundName: String {
        didSet { userDefaults.set(higherTimeframeSoundName, forKey: Self.higherTimeframeSoundKey) }
    }

    private let userDefaults: UserDefaults

    private static let isMutedKey = "com.m.PriceActionTimer.sound.isMuted"
    private static let initialSoundKey = "com.m.PriceActionTimer.sound.initialSound"
    private static let finalSecondsSoundKey = "com.m.PriceActionTimer.sound.finalSecondsSound"
    private static let higherTimeframeSoundKey = "com.m.PriceActionTimer.sound.higherTimeframeSound"

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.isMuted = userDefaults.bool(forKey: Self.isMutedKey)

        let storedInitial = userDefaults.string(forKey: Self.initialSoundKey)
        self.initialSoundName = storedInitial.flatMap { AlertSoundCatalog.availableSounds.contains($0) ? $0 : nil }
            ?? AlertSoundCatalog.defaultInitialSound

        let storedFinal = userDefaults.string(forKey: Self.finalSecondsSoundKey)
        self.finalSecondsSoundName = storedFinal.flatMap { AlertSoundCatalog.availableSounds.contains($0) ? $0 : nil }
            ?? AlertSoundCatalog.defaultFinalSecondsSound

        let storedHTF = userDefaults.string(forKey: Self.higherTimeframeSoundKey)
        self.higherTimeframeSoundName = storedHTF.flatMap { AlertSoundCatalog.availableSounds.contains($0) ? $0 : nil }
            ?? AlertSoundCatalog.defaultHigherTimeframeSound
    }

    func soundName(for warning: TimerWarning) -> String {
        switch warning.kind {
        case .initial:
            if warning.higherTimeframeMinutes != nil,
               higherTimeframeSoundName != AlertSoundCatalog.silentOption {
                return higherTimeframeSoundName
            }
            return initialSoundName
        case .finalSeconds:
            return finalSecondsSoundName
        }
    }
}

@MainActor
final class TimerSoundPlayer {
    let settings: TimerSoundSettings
    private let playHandler: (TimerWarning.Kind, String) -> Void

    init(
        settings: TimerSoundSettings? = nil,
        playSound: ((TimerWarning.Kind) -> Void)? = nil,
        playSystemSound: ((String) -> Void)? = nil
    ) {
        self.settings = settings ?? TimerSoundSettings()

        if let playSound {
            self.playHandler = { kind, _ in playSound(kind) }
        } else if let playSystemSound {
            self.playHandler = { _, name in playSystemSound(name) }
        } else {
            self.playHandler = { _, name in
                if let sound = NSSound(named: NSSound.Name(name)) {
                    sound.play()
                } else {
                    NSSound.beep()
                }
            }
        }
    }

    /// Plays the alert sound immediately (zero artificial delay) unless muted or set to None.
    func play(_ warning: TimerWarning) {
        guard !settings.isMuted else { return }
        let name = settings.soundName(for: warning)
        guard name != AlertSoundCatalog.silentOption else { return }
        playHandler(warning.kind, name)
    }

    func preview(soundName: String) {
        guard soundName != AlertSoundCatalog.silentOption else { return }
        playHandler(.initial, soundName)
    }
}
