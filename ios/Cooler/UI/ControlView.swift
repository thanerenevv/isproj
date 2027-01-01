import SwiftUI

struct ControlView: View {
    let remote: Remote

    @State private var panelOpen = false
    @State private var settingsOpen = false
    @ScaledMetric(relativeTo: .largeTitle) private var finHeight: CGFloat = 50
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                dashboard
                    .padding(.horizontal, Metrics.margin)
                    .padding(.bottom, 8)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .ignoresSafeArea(.keyboard)
            .accessibilityHidden(panelOpen || settingsOpen)
            if panelOpen {
                Scrim { setPanel(false) }
                    .transition(.opacity)
                    .zIndex(1)
                DevicePanel(remote: remote, onSettings: openSettings) { setPanel(false) }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(2)
            }
            if settingsOpen {
                SettingsView(remote: remote) { setSettings(false) }
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                    .zIndex(3)
            }
        }
        #if targetEnvironment(simulator)
        .task {
            switch UserDefaults.standard.string(forKey: "demo.panel") {
            case "settings": settingsOpen = true
            case .some: panelOpen = true
            case .none: break
            }
        }
        #endif
    }

    private var dashboard: some View {
        let live = remote.isLive
        let state = remote.state
        let advanced = remote.isAdvanced
        return VStack(alignment: .leading, spacing: 0) {
            DeviceBar(name: remote.deviceName ?? "Cooler") { setPanel(true) }
            Heading(title: title, detail: detail, tone: tone)
                .padding(.top, 8)
            UnitStage(
                phase: state?.phase,
                fan: state?.fan,
                peltier: state?.peltier,
                live: live,
                bleed: Metrics.margin
            )
            .frame(minHeight: advanced ? 150 : 180, maxHeight: .infinity)
            .padding(.top, 12)
            if advanced {
                AdvancedControls(
                    fanActual: state?.fan ?? 0,
                    fanTarget: remote.fanTarget,
                    fanMax: remote.fanMax,
                    peltierActual: state?.peltier ?? 0,
                    peltierTarget: remote.peltierTarget,
                    peltierMax: remote.peltierMax,
                    live: live,
                    onSetFan: remote.setFan,
                    onToggleFan: remote.toggleFan,
                    onSetPeltier: remote.setPeltier,
                    onTogglePeltier: remote.togglePeltier
                )
                .padding(.top, 12)
            } else {
                levelRow(live: live, state: state)
                    .padding(.top, 12)
            }
            TimerPicker(options: remote.timers, selected: remote.timerIndex, enabled: live, onSelect: remote.setTimer)
                .padding(.top, 14)
                .opacity(live ? 1 : 0.4)
            PowerKey(running: remote.running, pending: remote.powerPending, enabled: live, action: remote.togglePower)
                .padding(.top, 16)
                .opacity(live ? 1 : 0.4)
        }
    }

    private func levelRow(live: Bool, state: DeviceState?) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 22) {
            VStack(alignment: .leading, spacing: -6) {
                Text("Level")
                    .font(Typeface.text(15, relativeTo: .subheadline))
                    .foregroundStyle(Palette.steel)
                Text(remote.level > 0 ? "\(remote.level)" : "–")
                    .font(Typeface.display(72))
                    .monospacedDigit()
                    .foregroundStyle(live && state?.phase == .cooling ? Palette.frost : Palette.steel)
                    .contentTransition(.numericText(value: Double(remote.level)))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: remote.level)
            }
            .frame(minWidth: 72, alignment: .leading)
            .accessibilityHidden(true)
            FinRow(
                level: remote.level,
                levelMax: remote.levelMax,
                peltier: state?.peltier ?? 0,
                peltierMax: remote.peltierMax,
                live: live,
                onSet: remote.setLevel
            )
            .frame(height: finHeight)
            .alignmentGuide(.lastTextBaseline) { d in d[.bottom] }
        }
        .opacity(live ? 1 : 0.4)
    }

    private var title: String {
        guard remote.isLive, let state = remote.state else { return "Connecting" }
        if remote.isAdvanced {
            if state.phase == .drying && !remote.running { return "Drying" }
            let f = remote.fanTarget > 0
            let p = remote.peltierTarget > 0
            if f && p { return "Manual" }
            if f { return "Fan only" }
            if p { return "Peltier only" }
            return "Off"
        }
        switch state.phase {
        case .off: return "Off"
        case .drying: return "Drying"
        case .cooling: return "Cooling"
        }
    }

    private var detail: String {
        guard remote.isLive, let state = remote.state else {
            return remote.slow ? "Check that it's on and within range." : ""
        }
        if state.phase == .drying && !remote.running {
            return "Off in \(Copy.duration(seconds: state.dryLeft))"
        }
        if state.phase == .cooling && state.timerIndex != 0 {
            return "Stops in \(Copy.duration(seconds: state.timerLeft))"
        }
        if remote.isAdvanced {
            if remote.peltierTarget > 0 && remote.fanTarget == 0 {
                return "Fan is off — running Peltier without airflow."
            }
            if remote.running {
                return "Independent control"
            }
            return "Advanced options enabled"
        }
        return ""
    }

    private var tone: Color {
        guard remote.isLive, let state = remote.state else { return Palette.frost }
        if state.phase == .drying && !remote.running { return Palette.amber }
        if remote.isAdvanced && remote.peltierTarget > 0 && remote.fanTarget == 0 {
            return Palette.orange
        }
        return Palette.frost
    }

    private func setPanel(_ open: Bool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            panelOpen = open
        }
    }

    private func setSettings(_ open: Bool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            settingsOpen = open
        }
    }

    private func openSettings() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            panelOpen = false
            settingsOpen = true
        }
    }
}
