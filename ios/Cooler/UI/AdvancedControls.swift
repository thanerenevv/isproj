import SwiftUI

struct AdvancedControls: View {
    let fanActual: Int
    let fanTarget: Int
    let fanMax: Int
    let peltierActual: Int
    let peltierTarget: Int
    let peltierMax: Int
    let live: Bool
    let onSetFan: (Int) -> Void
    let onToggleFan: () -> Void
    let onSetPeltier: (Int) -> Void
    let onTogglePeltier: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ChannelSlider(
                name: "Fan",
                actual: fanActual,
                target: fanTarget,
                limit: fanMax,
                cautionAbove: DeviceSettings.fanCautionAbove,
                live: live,
                onSet: onSetFan,
                onToggle: onToggleFan
            )
            ChannelSlider(
                name: "Peltier",
                actual: peltierActual,
                target: peltierTarget,
                limit: peltierMax,
                cautionAbove: DeviceSettings.peltierCautionAbove,
                live: live,
                onSet: onSetPeltier,
                onToggle: onTogglePeltier
            )
        }
        .opacity(live ? 1 : 0.4)
    }
}

private struct ChannelSlider: View {
    let name: String
    let actual: Int
    let target: Int
    let limit: Int
    let cautionAbove: Int
    let live: Bool
    let onSet: (Int) -> Void
    let onToggle: () -> Void

    @State private var draft: Int?
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Int {
        draft ?? target
    }

    private var active: Bool {
        live && shown > 0
    }

    private var inCaution: Bool {
        live && (shown > cautionAbove || actual > cautionAbove)
    }

    private var limitCaution: Bool {
        limit > cautionAbove
    }

    private var accent: Color {
        inCaution ? Palette.orange : Palette.frost
    }

    private var hapticBucket: Int {
        (shown / 5) * 2 + (inCaution ? 1 : 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text(name)
                    .font(Typeface.text(15, relativeTo: .subheadline))
                    .foregroundStyle(Palette.steel)
                if inCaution {
                    Text("Caution")
                        .font(Typeface.text(12, relativeTo: .caption))
                        .foregroundStyle(Palette.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay {
                            Rectangle().strokeBorder(Palette.orange, lineWidth: 1)
                        }
                }
                Spacer(minLength: 8)
                Text("Max \(limit)%")
                    .font(Typeface.body(13, relativeTo: .caption))
                    .monospacedDigit()
                    .foregroundStyle(limitCaution ? Palette.orange : Palette.steel)
            }
            HStack(alignment: .center, spacing: 12) {
                Button(action: onToggle) {
                    Text(live ? Copy.output(shown) : "–")
                        .font(Typeface.display(22, relativeTo: .title3))
                        .monospacedDigit()
                        .foregroundStyle(active ? (inCaution ? Palette.orange : Palette.black) : Palette.steel)
                        .frame(width: 68, height: 38)
                        .background(active ? (inCaution ? Palette.black : Palette.frost) : Palette.black)
                        .overlay {
                            Rectangle().strokeBorder(
                                active ? (inCaution ? Palette.orange : Palette.frost) : Palette.rime,
                                lineWidth: 1.5
                            )
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .disabled(!live)
                .accessibilityLabel("Toggle \(name)")
                .accessibilityValue(active ? "\(shown) percent" : "Off")
                bar
            }
        }
        .sensoryFeedback(.selection, trigger: hapticBucket)
        .onChange(of: target) { _, new in
            if !dragging && draft == new { draft = nil }
        }
    }

    private var bar: some View {
        let thumbWidth: CGFloat = 6
        return GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let limitX = width * CGFloat(limit) / 100
            let cautionX = width * CGFloat(cautionAbove) / 100
            let targetW = width * CGFloat(shown) / 100
            let actualW = width * CGFloat(min(actual, limit)) / 100
            let thumbX = min(max(targetW - thumbWidth / 2, 0), max(limitX - thumbWidth / 2, 0))
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Palette.black)
                    .frame(height: 22)
                    .overlay {
                        Rectangle().strokeBorder(Palette.graphite, lineWidth: 1)
                    }
                Rectangle()
                    .fill(Palette.graphite)
                    .frame(width: max(limitX, 0), height: 22)
                if limit > cautionAbove {
                    Rectangle()
                        .fill(Palette.orange.opacity(inCaution ? 0.24 : 0.14))
                        .frame(width: max(limitX - cautionX, 0), height: 22)
                        .offset(x: cautionX)
                }
                Rectangle()
                    .fill(Palette.rime)
                    .frame(width: max(targetW, 0), height: 22)
                Rectangle()
                    .fill(accent)
                    .frame(width: max(dragging ? targetW : actualW, 0), height: 22)
                if limit > cautionAbove {
                    Rectangle()
                        .fill(inCaution ? Palette.orange : Palette.rime)
                        .frame(width: 1, height: 22)
                        .offset(x: cautionX)
                }
                if limit < 100 {
                    Rectangle()
                        .fill(limitCaution ? Palette.orange : Palette.steel)
                        .frame(width: 2, height: 26)
                        .offset(x: max(limitX - 1, 0))
                }
                Rectangle()
                    .fill(active ? accent : Palette.steel)
                    .frame(width: thumbWidth, height: 28)
                    .overlay {
                        Rectangle()
                            .fill(Palette.black)
                            .frame(width: 1.5, height: 12)
                    }
                    .offset(x: shown > 0 ? thumbX : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard live, width > 0 else { return }
                        dragging = true
                        let rawPct = Int((gesture.location.x / width * 100).rounded())
                        let snapped = rawPct <= 3 ? 0 : min(max(rawPct, 1), limit)
                        if draft != snapped {
                            draft = snapped
                            onSet(snapped)
                        }
                    }
                    .onEnded { _ in
                        dragging = false
                        if let finalValue = draft {
                            onSet(finalValue)
                            draft = nil
                        }
                    }
            )
        }
        .frame(height: Metrics.target)
        .animation(reduceMotion ? nil : .linear(duration: 0.2), value: actual)
        .accessibilityElement()
        .accessibilityLabel("\(name) power")
        .accessibilityValue(live ? (inCaution ? "\(shown) percent, Caution" : Copy.output(shown)) : "Not connected")
        .accessibilityAdjustableAction { direction in
            guard live else { return }
            switch direction {
            case .increment:
                onSet(min(target + 5, limit))
            case .decrement:
                onSet(max(target - 5, 0))
            @unknown default:
                break
            }
        }
    }
}
