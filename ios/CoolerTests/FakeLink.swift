import Foundation
@testable import Cooler

@MainActor
final class FakeLink: Link {
    var events: (@MainActor (LinkEvent) -> Void)?
    var renames: [String] = []
    var configs: [DeviceSettings] = []
    var accept = true

    func start(target: UUID?) {}
    func choose(_ target: UUID?) {}
    func refresh() {}

    func send(_ command: Command) -> Bool {
        false
    }

    func rename(_ name: String) -> Bool {
        renames.append(name)
        return accept
    }

    func configure(_ settings: DeviceSettings) -> Bool {
        configs.append(settings)
        return accept
    }
}
