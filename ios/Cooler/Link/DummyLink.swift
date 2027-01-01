import Foundation

/// Wraps a primary `Link` and adds user-created dummy fans simulated with `DemoCooler`.
@MainActor
final class DummyLink: Link {
    var events: (@MainActor (LinkEvent) -> Void)?
    var supportsDummies: Bool { true }

    private enum Keys {
        static let devices = "dummy.devices"
    }

    private struct DummyRecord: Codable, Equatable {
        let id: UUID
        var name: String
        var settingsData: Data
    }

    private struct DummyDevice {
        let id: UUID
        var name: String
        var cooler: DemoCooler
        var ack: UInt8 = 0

        var record: DummyRecord {
            DummyRecord(id: id, name: name, settingsData: cooler.settings.data)
        }

        var sighting: Sighting {
            Sighting(id: id, name: name, bars: 3, isDummy: true)
        }
    }

    private let base: any Link
    private let store: UserDefaults
    private let connectDelay: Duration
    private let writeDelay: Duration

    private var dummies: [DummyDevice] = []
    private var target: UUID?
    private var connectedID: UUID?
    private var baseSightings: [Sighting] = []
    private var lastState: DeviceState?
    private var lastSentAt: TimeInterval = 0
    private var connectTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?

    private var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    init(
        base: any Link,
        store: UserDefaults = .standard,
        connectDelay: Duration = .milliseconds(250),
        writeDelay: Duration = .milliseconds(40)
    ) {
        self.base = base
        self.store = store
        self.connectDelay = connectDelay
        self.writeDelay = writeDelay
        self.dummies = Self.load(from: store)
    }

    func start(target: UUID?) {
        self.target = target
        base.events = { [weak self] event in
            self?.handleBase(event)
        }
        if let target, isDummy(target) {
            base.start(target: nil)
            publishSightings()
            connectDummy(target)
        } else {
            base.start(target: target)
            publishSightings()
        }
    }

    func choose(_ target: UUID?) {
        let wasDummy = isTargetingDummy
        stopDummyTasks()
        connectedID = nil
        self.target = target
        if let target, isDummy(target) {
            base.choose(nil)
            connectDummy(target)
        } else {
            base.choose(target)
            if target == nil && wasDummy {
                events?(.session(.idle))
                publishSightings()
            }
        }
    }

    func refresh() {
        if let connectedID, let index = index(of: connectedID) {
            publishDummyState(index: index, force: true)
        } else if !isTargetingDummy {
            base.refresh()
        }
    }

    func send(_ command: Command) -> Bool {
        guard isTargetingDummy else { return base.send(command) }
        guard let id = connectedID, index(of: id) != nil else { return false }
        let delay = writeDelay
        Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard let self, self.connectedID == id, let index = self.index(of: id) else { return }
            self.dummies[index].cooler.apply(command)
            self.dummies[index].cooler.tick(self.now)
            self.dummies[index].ack = command.seq
            self.events?(.wrote(command.seq, true))
            self.publishDummyState(index: index, force: true)
        }
        return true
    }

    func rename(_ name: String) -> Bool {
        guard isTargetingDummy else { return base.rename(name) }
        guard let id = connectedID, index(of: id) != nil, Wire.isValidName(name) else { return false }
        let delay = writeDelay
        Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard let self, self.connectedID == id, let index = self.index(of: id) else { return }
            self.dummies[index].name = name
            self.save()
            self.events?(.named(name))
            self.events?(.renamed(true))
            self.publishSightings()
        }
        return true
    }

    func configure(_ settings: DeviceSettings) -> Bool {
        guard isTargetingDummy else { return base.configure(settings) }
        guard let id = connectedID, index(of: id) != nil, settings.isValid else { return false }
        let delay = writeDelay
        Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard let self, self.connectedID == id, let index = self.index(of: id) else { return }
            self.dummies[index].cooler.settings = settings
            self.save()
            self.events?(.settings(settings))
            self.events?(.configured(true))
        }
        return true
    }

    func isDummy(_ id: UUID) -> Bool {
        index(of: id) != nil
    }

    func addDummy() -> Sighting? {
        var settings = DeviceSettings.standard
        settings.autostart = true
        let device = DummyDevice(
            id: UUID(),
            name: nextDummyName(),
            cooler: DemoCooler(settings: settings, respectAutostart: true)
        )
        dummies.append(device)
        save()
        publishSightings()
        return device.sighting
    }

    func removeDummy(_ id: UUID) {
        guard index(of: id) != nil else { return }
        if target == id { choose(nil) }
        dummies.removeAll { $0.id == id }
        save()
        publishSightings()
    }

    private var isTargetingDummy: Bool {
        target.map(isDummy) ?? false
    }

    private func index(of id: UUID) -> Int? {
        dummies.firstIndex { $0.id == id }
    }

    private func handleBase(_ event: LinkEvent) {
        switch event {
        case .radio(let value):
            events?(.radio(value))
        case .sightings(let list):
            baseSightings = list
            publishSightings()
        case .session, .named, .info, .state, .wrote, .renamed, .configured, .settings:
            guard !isTargetingDummy else { return }
            events?(event)
        }
    }

    private func connectDummy(_ id: UUID) {
        events?(.session(.connecting))
        let delay = connectDelay
        connectTask = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, let self, self.target == id, let index = self.index(of: id) else { return }
            self.connectedID = id
            self.dummies[index].ack = 0
            self.lastState = nil
            self.lastSentAt = 0
            self.events?(.named(self.dummies[index].name))
            self.events?(.settings(self.dummies[index].cooler.settings))
            self.events?(.info(DeviceInfo(
                levelMax: DemoCooler.levelMax,
                timers: DemoCooler.timers,
                canRename: true,
                canConfigure: true
            )))
            self.publishDummyState(index: index, force: true)
            self.events?(.session(.ready))
            self.startTickLoop(for: id)
        }
    }

    private func startTickLoop(for id: UUID) {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.connectedID == id, let index = self.index(of: id) else { return }
                self.dummies[index].cooler.tick(self.now)
                self.publishDummyState(index: index, force: false)
            }
        }
    }

    private func stopDummyTasks() {
        connectTask?.cancel()
        connectTask = nil
        tickTask?.cancel()
        tickTask = nil
    }

    private func publishDummyState(index: Int, force: Bool) {
        var state = dummies[index].cooler.state
        state.ack = dummies[index].ack
        guard force || (state != lastState && now - lastSentAt >= 0.1) else { return }
        lastState = state
        lastSentAt = now
        events?(.state(state))
    }

    private func publishSightings() {
        events?(.sightings(baseSightings + dummies.map(\.sighting)))
    }

    private func nextDummyName() -> String {
        let existing = Set(dummies.map(\.name))
        if !existing.contains("Dummy Fan") { return "Dummy Fan" }
        var suffix = 2
        while existing.contains("Dummy Fan \(suffix)") { suffix += 1 }
        return "Dummy Fan \(suffix)"
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(dummies.map(\.record)) else { return }
        store.set(data, forKey: Keys.devices)
    }

    private static func load(from store: UserDefaults) -> [DummyDevice] {
        guard let data = store.data(forKey: Keys.devices),
              let records = try? JSONDecoder().decode([DummyRecord].self, from: data)
        else { return [] }
        return records.map { record in
            let settings = DeviceSettings(record.settingsData) ?? DeviceSettings.decodeLegacy(record.settingsData) ?? .standard
            let name = Wire.isValidName(record.name) ? record.name : "Dummy Fan"
            return DummyDevice(
                id: record.id,
                name: name,
                cooler: DemoCooler(settings: settings, respectAutostart: true)
            )
        }
    }
}
