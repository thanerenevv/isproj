import SwiftUI

struct DevicePanel: View {
    let remote: Remote
    let onSettings: () -> Void
    let onClose: () -> Void

    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var name: String {
        remote.deviceName ?? "Cooler"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if editing {
                editor
            } else {
                summary
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            Palette.black
                .overlay(alignment: .top) {
                    Rectangle().fill(Palette.graphite).frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { editing ? stopEditing() : onClose() }
        .onChange(of: remote.renaming) { old, new in
            if old == .saving, new == .idle { onClose() }
        }
        #if targetEnvironment(simulator)
        .task { await demo() }
        #endif
    }

    #if targetEnvironment(simulator)
    private func demo() async {
        guard UserDefaults.standard.string(forKey: "demo.panel") == "rename" else { return }
        try? await Task.sleep(for: .seconds(1))
        startEditing()
        guard let typed = UserDefaults.standard.string(forKey: "demo.draft") else { return }
        try? await Task.sleep(for: .milliseconds(400))
        draft = typed
        try? await Task.sleep(for: .milliseconds(200))
        save()
    }
    #endif

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                Image("UnitIcon")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 72, height: 72)
                    .padding(.leading, -10)
                    .accessibilityHidden(true)
                Heading(title: name, detail: remote.isLive ? "Connected" : "Not connected")
            }
            .padding(.top, 20)
            Key(title: "Rename", enabled: remote.canRename, action: startEditing)
                .padding(.top, 24)
                .accessibilityHint("Changes the name every phone sees for this cooler")
            Key(title: "Settings", enabled: remote.isLive && remote.supportsSettings, action: onSettings)
                .padding(.top, 12)
                .accessibilityHint("Fan, Peltier and power-up options stored on the cooler")
            if let reason = blocked {
                Text(reason)
                    .font(Typeface.body(15, relativeTo: .subheadline))
                    .foregroundStyle(Palette.steel)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            Key(title: "Forget this cooler", action: forget)
                .padding(.top, 12)
                .accessibilityHint("Disconnects and returns to the list of coolers")
            Button(action: onClose) {
                Text("Close")
                    .font(Typeface.text(17))
                    .foregroundStyle(Palette.steel)
                    .frame(maxWidth: .infinity, minHeight: Metrics.key)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .padding(.top, 8)
        }
    }

    private var editor: some View {
        let saving = remote.renaming == .saving
        return VStack(alignment: .leading, spacing: 0) {
            Heading(title: "Rename", detail: "The name is stored on the cooler, so every phone sees it.")
                .padding(.top, 28)
            TextField("Name", text: $draft)
                .font(Typeface.display(28, relativeTo: .title))
                .foregroundStyle(Palette.frost)
                .tint(Palette.frost)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused)
                .disabled(saving)
                .frame(minHeight: Metrics.key)
                .padding(.top, 20)
                .onSubmit(save)
                .onChange(of: draft) { _, new in
                    let clipped = Wire.clip(new)
                    if clipped != new { draft = clipped }
                    remote.dismissRename()
                }
                .accessibilityLabel("Cooler name")
            Rectangle()
                .fill(focused ? Palette.frost : Palette.rime)
                .frame(height: 1.5)
            Text(editorNote ?? " ")
                .font(Typeface.body(15, relativeTo: .subheadline))
                .foregroundStyle(remote.renaming == .failed ? Palette.frost : Palette.steel)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .accessibilityHidden(editorNote == nil)
            Key(title: saving ? "Saving" : "Save", filled: true, enabled: canSave || saving, pending: saving, action: save)
                .padding(.top, 20)
            Button(action: stopEditing) {
                Text("Cancel")
                    .font(Typeface.text(17))
                    .foregroundStyle(Palette.steel)
                    .frame(maxWidth: .infinity, minHeight: Metrics.key)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .padding(.top, 8)
        }
        .task { focused = true }
    }

    private var cleaned: String? {
        Wire.cleanName(draft)
    }

    private var canSave: Bool {
        guard remote.canRename, remote.renaming != .saving, let cleaned else { return false }
        return cleaned != remote.deviceName
    }

    private var blocked: String? {
        guard remote.isLive else { return "Connect to the cooler to rename it or change its settings." }
        switch (remote.canRename, remote.supportsSettings) {
        case (false, false): return "Update the cooler's firmware to rename it or change its settings."
        case (false, true): return "Update the cooler's firmware to rename it."
        case (true, false): return "Update the cooler's firmware to change its settings."
        case (true, true): return nil
        }
    }

    private var editorNote: String? {
        if remote.renaming == .failed { return "The cooler didn't save the name. Move closer and try again." }
        if !remote.canRename { return "Connect to the cooler to rename it." }
        if !draft.isEmpty && cleaned == nil { return "Enter a name." }
        return nil
    }

    private func startEditing() {
        draft = name
        remote.dismissRename()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            editing = true
        }
    }

    private func stopEditing() {
        focused = false
        remote.dismissRename()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            editing = false
        }
    }

    private func save() {
        guard canSave else {
            if cleaned == remote.deviceName { stopEditing() }
            return
        }
        remote.rename(to: draft)
    }

    private func forget() {
        onClose()
        remote.forget()
    }
}

struct Scrim: View {
    let onTap: () -> Void

    var body: some View {
        Palette.black.opacity(0.72)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .accessibilityHidden(true)
    }
}
