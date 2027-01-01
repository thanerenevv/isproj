import SwiftUI

@main
struct CoolerApp: App {
    @State private var remote: Remote

    init() {
        Typeface.register()
        #if targetEnvironment(simulator)
        _remote = State(initialValue: Remote(link: DummyLink(base: DemoLink())))
        #else
        _remote = State(initialValue: Remote(link: DummyLink(base: BluetoothLink())))
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView(remote: remote)
        }
    }
}
