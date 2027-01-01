import SwiftUI

struct RootView: View {
    let remote: Remote

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Palette.black.ignoresSafeArea()
            switch remote.screen {
            case .blank:
                Color.clear
            case .notice(let notice):
                NoticeView(
                    notice: notice,
                    dummies: remote.dummySightings,
                    canAddDummy: remote.canManageDummies,
                    onForget: remote.forget,
                    onSelectDummy: remote.choose,
                    onRemoveDummy: remote.removeDummyFan,
                    onAddDummy: { remote.addDummyFan(connect: true) }
                )
            case .finder:
                FinderView(remote: remote)
            case .control:
                ControlView(remote: remote)
            }
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
        .background(Palette.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(Palette.frost)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { remote.resume() }
        }
    }
}
