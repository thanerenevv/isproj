import SwiftUI

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

struct Heading: View {
    let title: String
    let detail: String
    var tone: Color = Palette.frost

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Typeface.display(34))
                .foregroundStyle(tone)
            Text(detail.isEmpty ? " " : detail)
                .font(Typeface.body(17))
                .foregroundStyle(Palette.steel)
                .monospacedDigit()
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct DeviceBar: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(name)
                    .font(Typeface.text(15, relativeTo: .subheadline))
                    .foregroundStyle(Palette.steel)
                Chevron()
                    .stroke(Palette.steel, style: StrokeStyle(lineWidth: 1.5, lineCap: .square))
                    .frame(width: 8, height: 4)
            }
            .frame(minHeight: Metrics.target, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
        .accessibilityHint("Shows options for this cooler")
    }
}

struct Chevron: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}

struct Readout: View {
    let name: String
    let percent: Int?

    var body: some View {
        HStack(spacing: 18) {
            Text(name)
                .foregroundStyle(Palette.steel)
            Text(percent.map(Copy.output) ?? "–")
                .foregroundStyle((percent ?? 0) > 0 ? Palette.frost : Palette.steel)
                .monospacedDigit()
                .frame(minWidth: 46, alignment: .trailing)
        }
        .font(Typeface.text(17))
        .accessibilityElement(children: .combine)
    }
}

struct TimerPicker: View {
    let options: [Int]
    let selected: Int?
    let enabled: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Text("Timer")
                .font(Typeface.body(17))
                .foregroundStyle(Palette.steel)
                .frame(width: 68, alignment: .leading)
                .accessibilityHidden(true)
            ForEach(options.indices, id: \.self) { index in
                option(index)
            }
        }
        .disabled(!enabled)
    }

    private func option(_ index: Int) -> some View {
        let on = index == selected
        return Button {
            onSelect(index)
        } label: {
            VStack(spacing: 7) {
                Text(Copy.timer(minutes: options[index]))
                    .font(Typeface.text(17))
                    .foregroundStyle(on ? Palette.frost : Palette.steel)
                Rectangle()
                    .fill(on ? Palette.frost : Color.clear)
                    .frame(height: 2)
            }
            .fixedSize()
            .padding(.top, 9)
            .frame(maxWidth: .infinity, minHeight: Metrics.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(spoken(options[index]))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func spoken(_ minutes: Int) -> String {
        if minutes <= 0 { return "Timer off" }
        if minutes < 60 { return "Stop after \(minutes) minutes" }
        let hours = minutes / 60
        let rest = minutes % 60
        let lead = hours == 1 ? "1 hour" : "\(hours) hours"
        return rest == 0 ? "Stop after \(lead)" : "Stop after \(lead) \(rest) minutes"
    }
}

struct PowerKey: View {
    let running: Bool
    let pending: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        let filled = enabled && !running
        Button(action: action) {
            Text(running ? "Stop" : "Start")
                .font(Typeface.text(20, relativeTo: .title3))
                .foregroundStyle(filled ? Palette.black : enabled ? Palette.frost : Palette.steel)
                .frame(maxWidth: .infinity, minHeight: Metrics.key)
                .background(filled ? Palette.frost : Palette.black)
                .overlay {
                    Rectangle().strokeBorder(filled ? Palette.frost : Palette.rime, lineWidth: 1.5)
                }
                .opacity(pending ? 0.6 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .accessibilityLabel(running ? "Stop cooling" : "Start cooling")
    }
}

struct Key: View {
    let title: String
    var filled = false
    var enabled = true
    var pending = false
    let action: () -> Void

    var body: some View {
        let solid = filled && enabled
        Button(action: action) {
            Text(title)
                .font(Typeface.text(17))
                .foregroundStyle(solid ? Palette.black : enabled ? Palette.frost : Palette.steel)
                .frame(maxWidth: .infinity, minHeight: Metrics.key)
                .background(solid ? Palette.frost : Palette.black)
                .overlay {
                    Rectangle().strokeBorder(solid ? Palette.frost : Palette.rime, lineWidth: 1.5)
                }
                .opacity(pending ? 0.6 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .allowsHitTesting(!pending)
    }
}

struct SignalBars: View {
    let bars: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...3, id: \.self) { index in
                Rectangle()
                    .fill(index <= bars ? Palette.frost : Palette.graphite)
                    .frame(width: 4, height: CGFloat(4 + index * 4))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(bars >= 3 ? "Strong signal" : bars == 2 ? "Fair signal" : "Weak signal")
    }
}

struct Sweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.graphite)
                if !reduceMotion {
                    TimelineView(.animation) { context in
                        let period = 1.8
                        let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                        Rectangle()
                            .fill(Palette.frost)
                            .frame(width: 56)
                            .offset(x: -56 + (geo.size.width + 56) * t)
                    }
                }
            }
            .clipped()
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

struct SightingRow: View {
    let sighting: Sighting
    let onSelect: () -> Void
    var onRemove: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: onSelect) {
                    HStack(spacing: 10) {
                        Image("UnitIcon")
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 52, height: 52)
                            .padding(.leading, -7)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sighting.name)
                                .font(Typeface.text(20, relativeTo: .title3))
                                .foregroundStyle(Palette.frost)
                            if sighting.isDummy {
                                Text("Dummy fan")
                                    .font(Typeface.body(13, relativeTo: .caption))
                                    .foregroundStyle(Palette.steel)
                            }
                        }
                        Spacer(minLength: 16)
                        SignalBars(bars: sighting.bars)
                    }
                    .frame(minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityHint("Connects to this cooler")
                if let onRemove {
                    Button(action: onRemove) {
                        ZStack {
                            Rectangle().frame(width: 12, height: 1.5).rotationEffect(.degrees(45))
                            Rectangle().frame(width: 12, height: 1.5).rotationEffect(.degrees(-45))
                        }
                        .foregroundStyle(Palette.steel)
                        .frame(width: Metrics.target, height: Metrics.target)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.leading, 6)
                    .accessibilityLabel("Remove \(sighting.name)")
                }
            }
            Rectangle()
                .fill(Palette.graphite)
                .frame(height: 1)
        }
    }
}
