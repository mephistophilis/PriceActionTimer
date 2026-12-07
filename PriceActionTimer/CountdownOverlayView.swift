import SwiftUI

nonisolated struct CountdownOverlayEntry: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let seconds: Int
    let isWarning: Bool
    let higherTimeframeBadge: String?

    init(
        id: String,
        title: String,
        seconds: Int,
        isWarning: Bool = true,
        higherTimeframeBadge: String? = nil
    ) {
        self.id = id
        self.title = title
        self.seconds = seconds
        self.isWarning = isWarning
        self.higherTimeframeBadge = higherTimeframeBadge
    }

    var countdown: String {
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
        }
        return seconds < 60 ? "\(seconds)s" : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

struct CountdownOverlayView: View {
    let entries: [CountdownOverlayEntry]
    var size: CountdownOverlaySize = .regular
    var opacity: Double = CountdownOverlaySettings.defaultOpacity

    static let baseWidth: CGFloat = 140
    static let baseRowHeight: CGFloat = 92
    static let spacing: CGFloat = 6
    static let inset: CGFloat = 4

    static func cardSize(for size: CountdownOverlaySize) -> CGSize {
        CGSize(
            width: (baseWidth * size.scale).rounded(),
            height: (baseRowHeight * size.scale).rounded()
        )
    }

    var body: some View {
        let dimensions = Self.cardSize(for: size)
        let scale = size.scale

        VStack(spacing: Self.spacing) {
            ForEach(entries) { entry in
                VStack(spacing: 2 * scale) {
                    HStack(spacing: 4 * scale) {
                        Text("\(entry.title) cycle")
                            .font(.system(size: 18 * scale, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(entry.isWarning ? 0.92 : 0.78))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        if let badge = entry.higherTimeframeBadge {
                            Text(badge)
                                .font(.system(size: 11 * scale, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5 * scale)
                                .padding(.vertical, 1.5 * scale)
                                .background(Color.accentColor.opacity(0.9), in: Capsule())
                        }
                    }
                    Text(entry.countdown)
                        .font(.system(size: 38 * scale, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText(countsDown: true))
                        .foregroundStyle(countdownColor(for: entry))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10 * scale)
                .frame(width: dimensions.width, height: dimensions.height)
                .background(
                    .black.opacity(entry.isWarning ? 0.56 : 0.42),
                    in: RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14 * scale, style: .continuous)
                        .strokeBorder(
                            borderColor(for: entry),
                            lineWidth: entry.higherTimeframeBadge != nil && entry.isWarning ? 1.5 : 1
                        )
                }
                .opacity(opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityLabel(for: entry))
            }
        }
        .padding(Self.inset)
        .fixedSize()
        .allowsHitTesting(false)
    }

    private func countdownColor(for entry: CountdownOverlayEntry) -> Color {
        guard entry.isWarning else { return .white.opacity(0.92) }
        return TimeInterval(entry.seconds) <= TimerWarning.finalSecondsThreshold ? Color.orange : .white
    }

    private func borderColor(for entry: CountdownOverlayEntry) -> Color {
        if entry.higherTimeframeBadge != nil && entry.isWarning {
            return Color.accentColor.opacity(0.75)
        }
        return .white.opacity(0.14)
    }

    private func accessibilityLabel(for entry: CountdownOverlayEntry) -> String {
        if let badge = entry.higherTimeframeBadge {
            return "\(entry.title) cycle closing \(badge), \(entry.seconds) seconds remaining"
        }
        return "\(entry.title) cycle, \(entry.seconds) seconds remaining"
    }
}

#Preview {
    CountdownOverlayView(entries: [
        CountdownOverlayEntry(id: "preview", title: "5m", seconds: 10, isWarning: true, higherTimeframeBadge: "15m")
    ])
    .padding(30)
}
