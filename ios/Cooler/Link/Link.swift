import Foundation

enum Radio: Equatable, Sendable {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case off
    case on
}

enum Session: Equatable, Sendable {
    case idle
    case connecting
    case ready
    case incompatible(UInt8)
}

struct Sighting: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var bars: Int
    var isDummy = false

    static func bars(rssi: Int) -> Int {
        if rssi >= -62 { return 3 }
        if rssi >= -76 { return 2 }
        return 1
    }
}

enum LinkEvent: Sendable {
    case radio(Radio)
    case sightings([Sighting])
    case session(Session)
    case named(String)
    case info(DeviceInfo)
    case state(DeviceState)
    case wrote(UInt8, Bool)
    case renamed(Bool)
    case settings(DeviceSettings)
    case configured(Bool)
}

@MainActor
protocol Link: AnyObject {
    var events: (@MainActor (LinkEvent) -> Void)? { get set }
    var supportsDummies: Bool { get }
    func start(target: UUID?)
    func choose(_ target: UUID?)
    func refresh()
    func send(_ command: Command) -> Bool
    func rename(_ name: String) -> Bool
    func configure(_ settings: DeviceSettings) -> Bool
    func isDummy(_ id: UUID) -> Bool
    func addDummy() -> Sighting?
    func removeDummy(_ id: UUID)
}

extension Link {
    var supportsDummies: Bool { false }
    func isDummy(_ id: UUID) -> Bool { false }
    func addDummy() -> Sighting? { nil }
    func removeDummy(_ id: UUID) {}
}
