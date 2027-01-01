import SwiftUI

struct UnitStage: View {
    let phase: Phase?
    let fan: Int?
    let peltier: Int?
    let live: Bool
    let bleed: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let aspect: CGFloat = 900.0 / 1260.0
    static let fanAnchor = CGPoint(x: 0.2519, y: 0.1884)
    static let peltierAnchor = CGPoint(x: 0.3391, y: 0.5417)
    static let calloutRoom: CGFloat = 120
    static let widest: CGFloat = 420

    var body: some View {
        GeometryReader { geo in
            let frame = Self.imageFrame(in: geo.size, bleed: bleed)
            ZStack(alignment: .topLeading) {
                unit
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .opacity(live ? 1 : 0.45)
                Callout(
                    name: "Fan",
                    percent: fan,
                    cautionAbove: DeviceSettings.fanCautionAbove,
                    live: live,
                    anchor: Self.point(Self.fanAnchor, in: frame)
                )
                Callout(
                    name: "Peltier",
                    percent: peltier,
                    cautionAbove: DeviceSettings.peltierCautionAbove,
                    live: live,
                    anchor: Self.point(Self.peltierAnchor, in: frame)
                )
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .accessibilityElement(children: .contain)
    }

    private var unit: some View {
        let spin: Double = live && (fan ?? 0) > 0 ? 1 : 0
        let cold: Double = live && phase == .cooling ? pow(Double(min(max(peltier ?? 0, 0), 100)) / 100, 0.6) : 0
        let dry: Double = live && phase == .drying ? 1 : 0
        return ZStack {
            layer("UnitOff", 1)
            layer("UnitSpin", spin)
            layer("UnitCold", cold)
            layer("UnitDry", dry)
        }
        .animation(reduceMotion ? .linear(duration: 0.2) : .easeInOut(duration: 0.7), value: spin)
        .animation(reduceMotion ? .linear(duration: 0.2) : .linear(duration: 0.6), value: cold)
        .animation(reduceMotion ? .linear(duration: 0.2) : .easeInOut(duration: 0.7), value: dry)
        .accessibilityHidden(true)
    }

    private func layer(_ name: String, _ amount: Double) -> some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .opacity(amount)
    }

    static func imageFrame(in size: CGSize, bleed: CGFloat) -> CGRect {
        let reach = size.width + bleed
        let roomy = (reach - calloutRoom) / (1 - fanAnchor.x)
        let width = max(min(size.height * aspect, roomy, widest), 0)
        let height = width / aspect
        return CGRect(x: reach - width, y: (size.height - height) / 2, width: width, height: height)
    }

    static func point(_ unit: CGPoint, in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + unit.x * frame.width, y: frame.minY + unit.y * frame.height)
    }
}

private struct Callout: View {
    let name: String
    let percent: Int?
    let cautionAbove: Int
    let live: Bool
    let anchor: CGPoint

    private static let dot: CGFloat = 6

    var body: some View {
        let active = live && (percent ?? 0) > 0
        let caution = live && (percent ?? 0) > cautionAbove
        let tone: Color = caution ? Palette.orange : active ? Palette.frost : Palette.steel
        let dotTone: Color = caution ? Palette.orange : active ? Palette.frost : Palette.rime
        let span = max(anchor.x + Self.dot / 2, 0)
        HStack(spacing: 10) {
            Text(live ? percent.map(Copy.output) ?? "–" : "–")
                .font(Typeface.display(30, relativeTo: .title))
                .monospacedDigit()
                .foregroundStyle(tone)
                .contentTransition(.numericText(value: Double(percent ?? 0)))
                .fixedSize()
            Rectangle()
                .fill(caution ? Palette.orange.opacity(0.6) : Palette.rime)
                .frame(height: 1)
            Circle()
                .fill(dotTone)
                .frame(width: Self.dot, height: Self.dot)
        }
        .overlay(alignment: .topLeading) {
            Text(name)
                .font(Typeface.text(15, relativeTo: .subheadline))
                .foregroundStyle(Palette.steel)
                .fixedSize()
                .alignmentGuide(.top) { d in d[.bottom] - 2 }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(width: span)
        .position(x: span / 2, y: anchor.y)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(spoken)
    }

    private var spoken: String {
        guard live, let percent else { return "Not connected" }
        return percent > 0 ? "\(percent) percent" : "Off"
    }
}
