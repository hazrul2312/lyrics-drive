import SwiftUI

extension LyricsAppearance {
    var design: Font.Design {
        switch typeface {
        case .system: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }
    func font(size: Double? = nil) -> Font {
        .system(size: size ?? fontSize, weight: .bold, design: design)
    }
}

/// Same typography in the actual extension and the phone's settings preview.
struct LyricsCard: View {
    var title: String
    var current: String
    var next: String
    var appearance: LyricsAppearance
    var isEstimated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if appearance.showTitle {
                Text(title).font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            ZStack(alignment: .leading) {
                ViewThatFits(in: .vertical) {
                    words(size: appearance.fontSize)
                    words(size: appearance.fontSize * 0.85)
                    words(size: max(16, appearance.fontSize * 0.7))
                }
                .id(current)
                .transition(appearance.animate && !reduceMotion ? .push(from: .bottom) : .opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .clipped()
            .animation(appearance.animate && !reduceMotion ? .easeInOut(duration: 0.4) : nil, value: current)
            if appearance.showNextLine, !next.isEmpty {
                Text(next).font(.system(size: max(14, appearance.fontSize * 0.6), design: appearance.design))
                    .foregroundStyle(.secondary).lineLimit(2)
            }
            if isEstimated {
                Label("Saved · last position", systemImage: "wifi.slash")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func words(size: Double) -> some View {
        Text(current).font(appearance.font(size: size)).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Current lyric: \(current)")
    }
}
