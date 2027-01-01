import SwiftUI

struct FinRow: View {
    let level: Int
    let levelMax: Int
    let peltier: Int
    var peltierMax = 100
    let live: Bool
    let onSet: (Int) -> Void

    @State private var touched: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var scale

    private var count: Int {
        max(levelMax, 1)
    }

    var body: some View {
        GeometryReader { geo in
            let n = CGFloat(count)
            let fin = snap(geo.size.width / (n + (n - 1) * Metrics.finGap))
            let gap = count > 1 ? (geo.size.width - fin * n) / (n - 1) : 0
            VStack(spacing: 0) {
                HStack(spacing: gap) {
                    ForEach(1...count, id: \.self) { index in
                        Fin(reserved: index <= level, fill: fill(index))
                            .frame(width: fin)
                    }
                }
                Rectangle()
                    .fill(live && peltier > 0 ? Palette.frost : Palette.rime)
                    .frame(height: Metrics.plate)
            }
            .contentShape(Rectangle())
            .gesture(drag(width: geo.size.width))
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: level)
        .animation(reduceMotion ? nil : .linear(duration: 0.3), value: peltier)
        .sensoryFeedback(.selection, trigger: touched) { _, new in new != nil }
        .accessibilityElement()
        .accessibilityLabel("Level")
        .accessibilityValue(live ? "\(level) of \(levelMax)" : "Not connected")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSet(level + 1)
            case .decrement: onSet(level - 1)
            @unknown default: break
            }
        }
    }

    private func fill(_ index: Int) -> Double {
        guard live else { return 0 }
        let share = Double(max(peltierMax, 1)) / Double(count)
        return min(max((Double(peltier) - Double(index - 1) * share) / share, 0), 1)
    }

    private func snap(_ value: CGFloat) -> CGFloat {
        guard scale > 0 else { return value }
        return max((value * scale).rounded(.down) / scale, 1 / scale)
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard live, width > 0 else { return }
                let slot = width / CGFloat(count)
                let picked = min(max(Int(value.location.x / slot) + 1, 1), count)
                guard picked != touched else { return }
                touched = picked
                onSet(picked)
            }
            .onEnded { _ in
                touched = nil
            }
    }
}

private struct Fin: View {
    let reserved: Bool
    let fill: Double

    var body: some View {
        Rectangle()
            .fill(reserved ? Palette.rime : Palette.graphite)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Palette.frost)
                    .scaleEffect(x: 1, y: fill, anchor: .bottom)
            }
    }
}
