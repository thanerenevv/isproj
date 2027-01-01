import SwiftUI

struct SettingsView: View {
    let remote: Remote
    let onClose: () -> Void

    private var current: DeviceSettings {
        remote.shownSettings ?? .standard
    }

    private var enabled: Bool {
        remote.canConfigure
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button(action: onClose) {
                    Text("Done")
                        .font(Typeface.text(17))
                        .foregroundStyle(Palette.frost)
                        .frame(minWidth: Metrics.target, minHeight: Metrics.target, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
            }
            ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Heading(title: "Settings", detail: status)
                        .padding(.top, 8)
                    group("Advanced Options") {
                        ChoiceRow(
                            title: nil,
                            options: ["Off", "On"],
                            selected: current.advanced ? 1 : 0,
                            caption: "Control fan speed and Peltier power separately, including running either one on its own. Updates the cooler's screen.",
                            onSelect: { index in update { $0.advanced = index == 1 } }
                        )
                    }
                    group("Fan") {
                        LimitSliderRow(
                            title: "Hard limit",
                            value: current.fanMax,
                            range: DeviceSettings.fanMaxRange,
                            cautionAbove: DeviceSettings.fanCautionAbove,
                            caption: "Maximum speed the fan is allowed to run.",
                            cautionCaption: "Caution: running the fan above 90% increases noise and wear.",
                            onCommit: { limit in
                                update {
                                    $0.fanMax = limit
                                    if $0.fanMin > limit { $0.fanMin = limit }
                                }
                            }
                        )
                        StepRow(
                            title: "Lowest speed",
                            value: "\(current.fanMin)%",
                            spoken: "\(current.fanMin) percent",
                            caption: "The fan never runs slower than this in standard mode.",
                            canLower: current.fanMin > DeviceSettings.fanMinRange.lowerBound,
                            canRaise: current.fanMin < DeviceSettings.fanMinRange.upperBound,
                            step: {
                                change(\.fanMin, by: $0, in: DeviceSettings.fanMinRange) { settings in
                                    if settings.fanMax < settings.fanMin { settings.fanMax = settings.fanMin }
                                }
                            }
                        )
                        ChoiceRow(
                            title: "PWM frequency",
                            options: ["25 kHz", "100 Hz"],
                            selected: current.fanDrive == .quiet ? 0 : 1,
                            caption: "25 kHz is silent. If the fan barely slows down at low levels, use 100 Hz.",
                            onSelect: { index in update { $0.fanDrive = index == 0 ? .quiet : .low } }
                        )
                    }
                    group("Peltier") {
                        LimitSliderRow(
                            title: "Hard limit",
                            value: current.peltierMax,
                            range: DeviceSettings.peltierMaxRange,
                            cautionAbove: DeviceSettings.peltierCautionAbove,
                            caption: "Maximum power the Peltier is allowed to draw.",
                            cautionCaption: "Caution: running the Peltier above 80% increases heat and current draw.",
                            onCommit: { limit in update { $0.peltierMax = limit } }
                        )
                        StepRow(
                            title: "Soft start",
                            value: "\(current.rampSeconds)s",
                            spoken: "\(current.rampSeconds) seconds",
                            caption: "Time to ramp from off to full power. Slower is gentler on the Peltier and the supply.",
                            canLower: current.rampSeconds > DeviceSettings.rampRange.lowerBound,
                            canRaise: current.rampSeconds < DeviceSettings.rampRange.upperBound,
                            step: { change(\.rampSeconds, by: $0, in: DeviceSettings.rampRange) }
                        )
                    }
                    group("After stopping") {
                        ChoiceRow(
                            title: nil,
                            spread: true,
                            options: DeviceSettings.dryChoices.map(Copy.timer(seconds:)),
                            selected: DeviceSettings.dryChoices.firstIndex(of: current.drySeconds),
                            caption: "The fan keeps running so condensation on the cold side dries.",
                            onSelect: { index in update { $0.drySeconds = DeviceSettings.dryChoices[index] } }
                        )
                    }
                    group("On power-up") {
                        ChoiceRow(
                            title: nil,
                            options: ["Start cooling", "Stay off"],
                            selected: current.autostart ? 0 : 1,
                            caption: nil,
                            onSelect: { index in update { $0.autostart = index == 0 } }
                        )
                    }
                    Key(title: "Restore defaults", enabled: enabled && current != .standard) {
                        remote.configure(.standard)
                    }
                    .padding(.top, 32)
                    .padding(.bottom, 24)
                    .id("end")
                }
                .disabled(!enabled)
            }
            .scrollIndicators(.hidden)
            #if targetEnvironment(simulator)
            .task {
                guard UserDefaults.standard.bool(forKey: "demo.scroll") else { return }
                try? await Task.sleep(for: .milliseconds(600))
                scroller.scrollTo("end", anchor: .bottom)
            }
            #endif
            }
        }
        .padding(.horizontal, Metrics.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.black.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
        .onDisappear(perform: remote.dismissSettingsFailure)
    }

    private var status: String {
        if remote.isLive && !remote.supportsSettings { return "Update the cooler's firmware to change its settings." }
        if !remote.isLive { return "Connect to the cooler to change its settings." }
        switch remote.configuring {
        case .failed: return "The cooler didn't take that change. Move closer and try again."
        case .saving: return "Saving"
        case .idle: return remote.settings == nil ? "Loading" : "Saved on the cooler."
        }
    }

    private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Rectangle()
                .fill(Palette.graphite)
                .frame(height: 1)
            Text(title)
                .font(Typeface.display(24, relativeTo: .title2))
                .foregroundStyle(Palette.frost)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(.top, 28)
        .opacity(enabled ? 1 : 0.4)
    }

    private func update(_ edit: (inout DeviceSettings) -> Void) {
        var next = current
        edit(&next)
        remote.configure(next)
    }

    private func change(
        _ field: WritableKeyPath<DeviceSettings, Int>,
        by direction: Int,
        in range: ClosedRange<Int>,
        after: ((inout DeviceSettings) -> Void)? = nil
    ) {
        update { settings in
            let stepped = settings[keyPath: field] + direction * 5
            let snapped = direction > 0 ? stepped - stepped % 5 : stepped + (5 - stepped % 5) % 5
            settings[keyPath: field] = min(max(snapped, range.lowerBound), range.upperBound)
            after?(&settings)
        }
    }
}

private struct LimitSliderRow: View {
    let title: String
    let value: Int
    let range: ClosedRange<Int>
    let cautionAbove: Int
    let caption: String
    let cautionCaption: String
    let onCommit: (Int) -> Void

    @State private var draft: Int?

    private var shown: Int {
        draft ?? value
    }

    private var inCaution: Bool {
        shown > cautionAbove
    }

    private var accent: Color {
        inCaution ? Palette.orange : Palette.frost
    }

    private var hapticBucket: Int {
        (shown / 5) * 2 + (inCaution ? 1 : 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Text(title)
                    .font(Typeface.text(17))
                    .foregroundStyle(Palette.frost)
                Spacer(minLength: 8)
                if inCaution {
                    Text("Caution")
                        .font(Typeface.text(13, relativeTo: .caption))
                        .foregroundStyle(Palette.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .overlay {
                            Rectangle().strokeBorder(Palette.orange, lineWidth: 1)
                        }
                }
                Text("\(shown)%")
                    .font(Typeface.display(28, relativeTo: .title2))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                    .contentTransition(.numericText(value: Double(shown)))
            }
            track
            Text(inCaution ? cautionCaption : caption)
                .font(Typeface.body(15, relativeTo: .subheadline))
                .foregroundStyle(inCaution ? Palette.orange : Palette.steel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sensoryFeedback(.selection, trigger: hapticBucket)
        .onChange(of: value) { _, _ in
            if draft != nil && draft == value { draft = nil }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(inCaution ? "\(shown) percent, Caution" : "\(shown) percent")
        .accessibilityHint(inCaution ? cautionCaption : caption)
        .accessibilityAdjustableAction { direction in
            let step = 5
            switch direction {
            case .increment:
                onCommit(min(value + step, range.upperBound))
            case .decrement:
                onCommit(max(value - step, range.lowerBound))
            @unknown default:
                break
            }
        }
    }

    private var track: some View {
        let thumbWidth: CGFloat = 10
        let span = CGFloat(max(range.upperBound - range.lowerBound, 1))
        let fraction = CGFloat(shown - range.lowerBound) / span
        let cautionFraction = CGFloat(cautionAbove - range.lowerBound) / span
        return GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let travel = max(width - thumbWidth, 1)
            let thumbX = travel * fraction
            let fillWidth = thumbX + thumbWidth / 2
            let cautionX = travel * cautionFraction + thumbWidth / 2
            let cautionWidth = max(width - cautionX, 0)
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Palette.graphite)
                    .frame(height: 6)
                if cautionWidth > 0 {
                    Rectangle()
                        .fill(Palette.orange.opacity(inCaution ? 0.28 : 0.16))
                        .frame(width: cautionWidth, height: 6)
                        .offset(x: cautionX)
                }
                Rectangle()
                    .fill(accent)
                    .frame(width: max(fillWidth, 0), height: 6)
                Rectangle()
                    .fill(inCaution ? Palette.orange : Palette.rime)
                    .frame(width: 1.5, height: 14)
                    .offset(x: cautionX - 0.75)
                Rectangle()
                    .fill(accent)
                    .frame(width: thumbWidth, height: 22)
                    .overlay {
                        Rectangle()
                            .fill(Palette.black)
                            .frame(width: 1.5, height: 10)
                    }
                    .offset(x: thumbX)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let clampedX = min(max(gesture.location.x - thumbWidth / 2, 0), travel)
                        let raw = Double(range.lowerBound) + Double(clampedX / travel) * Double(range.upperBound - range.lowerBound)
                        draft = min(max(Int(raw.rounded()), range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in
                        if let finalValue = draft {
                            draft = nil
                            onCommit(finalValue)
                        }
                    }
            )
        }
        .frame(height: Metrics.target)
    }
}

private struct StepRow: View {
    let title: String
    let value: String
    let spoken: String
    let caption: String
    let canLower: Bool
    let canRaise: Bool
    let step: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                Text(title)
                    .font(Typeface.text(17))
                    .foregroundStyle(Palette.frost)
                Spacer(minLength: 8)
                Text(value)
                    .font(Typeface.display(28, relativeTo: .title2))
                    .monospacedDigit()
                    .foregroundStyle(Palette.frost)
                    .contentTransition(.numericText())
                    .padding(.trailing, 6)
                StepKey(plus: false, enabled: canLower) { step(-1) }
                StepKey(plus: true, enabled: canRaise) { step(1) }
            }
            Text(caption)
                .font(Typeface.body(15, relativeTo: .subheadline))
                .foregroundStyle(Palette.steel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spoken)
        .accessibilityHint(caption)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if canRaise { step(1) }
            case .decrement: if canLower { step(-1) }
            @unknown default: break
            }
        }
    }
}

private struct StepKey: View {
    let plus: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Rectangle().frame(width: 14, height: 1.5)
                if plus { Rectangle().frame(width: 1.5, height: 14) }
            }
            .foregroundStyle(enabled ? Palette.frost : Palette.rime)
            .frame(width: Metrics.target, height: Metrics.target)
            .overlay { Rectangle().strokeBorder(Palette.rime, lineWidth: 1.5) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
    }
}

private struct ChoiceRow: View {
    let title: String?
    var spread = false
    let options: [String]
    let selected: Int?
    let caption: String?
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(Typeface.text(17))
                    .foregroundStyle(Palette.frost)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: spread ? 0 : 22) {
                ForEach(options.indices, id: \.self) { index in
                    option(index)
                }
            }
            if let caption {
                Text(caption)
                    .font(Typeface.body(15, relativeTo: .subheadline))
                    .foregroundStyle(Palette.steel)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func option(_ index: Int) -> some View {
        let on = index == selected
        return Button {
            onSelect(index)
        } label: {
            VStack(spacing: 7) {
                Text(options[index])
                    .font(Typeface.text(17))
                    .foregroundStyle(on ? Palette.frost : Palette.steel)
                Rectangle()
                    .fill(on ? Palette.frost : Color.clear)
                    .frame(height: 2)
            }
            .fixedSize()
            .padding(.top, 9)
            .frame(maxWidth: spread ? .infinity : nil, minHeight: Metrics.target, alignment: spread && index == 0 ? .leading : .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
