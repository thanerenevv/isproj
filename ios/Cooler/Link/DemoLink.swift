#if targetEnvironment(simulator)
import Foundation

@MainActor
final class DemoLink: Link {
    var events: (@MainActor (LinkEvent) -> Void)?

    private let id = UUID(uuidString: "6F1C0D2E-3A4B-4C5D-8E9F-0A1B2C3D4E5F")!
    private var name = UserDefaults.standard.string(forKey: "demo.name") ?? "Cooler 3F2A"
    private let scenario = UserDefaults.standard.string(forKey: "demo") ?? ""
    private var cooler = DemoCooler(settings: UserDefaults.standard.data(forKey: "demo.settings").flatMap { DeviceSettings($0) ?? DeviceSettings.decodeLegacy($0) } ?? .standard)
    private var target: UUID?
    private var connected = false
    private var ack: UInt8 = 0
    private var last: DeviceState?
    private var lastSentAt: TimeInterval = 0
    private var loop: Task<Void, Never>?
    private var pending: Task<Void, Never>?

    private var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    func start(target: UUID?) {
        self.target = target
        switch scenario {
        case "off":
            events?(.radio(.off))
            return
        case "unauthorized":
            events?(.radio(.unauthorized))
            return
        default:
            events?(.radio(.on))
        }
        cooler.prepare(scenario, now: now)
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                self?.tick()
            }
        }
        route()
    }

    func choose(_ target: UUID?) {
        self.target = target
        connected = false
        route()
    }

    func refresh() {
        if connected { publish(force: true) }
    }

    func rename(_ name: String) -> Bool {
        guard connected, Wire.isValidName(name) else { return false }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, self.connected else { return }
            guard self.scenario != "renamefail" else {
                self.events?(.renamed(false))
                return
            }
            self.name = name
            UserDefaults.standard.set(name, forKey: "demo.name")
            self.events?(.named(name))
            self.events?(.renamed(true))
        }
        return true
    }

    func configure(_ settings: DeviceSettings) -> Bool {
        guard connected, scenario != "legacy", settings.isValid else { return false }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, self.connected else { return }
            guard self.scenario != "configfail" else {
                self.events?(.configured(false))
                return
            }
            self.cooler.settings = settings
            UserDefaults.standard.set(settings.data, forKey: "demo.settings")
            self.events?(.settings(settings))
            self.events?(.configured(true))
        }
        return true
    }

    func send(_ command: Command) -> Bool {
        guard connected else { return false }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self, self.connected else { return }
            self.cooler.apply(command)
            self.cooler.tick(self.now)
            self.ack = command.seq
            self.events?(.wrote(command.seq, true))
            self.publish(force: true)
        }
        return true
    }

    private func route() {
        pending?.cancel()
        guard target != nil else {
            events?(.session(.idle))
            events?(.sightings([]))
            pending = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled, let self else { return }
                self.events?(.sightings([Sighting(id: self.id, name: self.name, bars: 3)]))
            }
            return
        }
        events?(.session(.connecting))
        guard scenario != "connecting" else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            self.connected = true
            self.ack = 0
            self.events?(.named(self.name))
            if self.scenario != "legacy" { self.events?(.settings(self.cooler.settings)) }
            self.events?(.info(DeviceInfo(
                levelMax: DemoCooler.levelMax,
                timers: DemoCooler.timers,
                canRename: self.scenario != "legacy",
                canConfigure: self.scenario != "legacy"
            )))
            self.publish(force: true)
            self.events?(.session(.ready))
        }
    }

    private func tick() {
        cooler.tick(now)
        if connected { publish(force: false) }
    }

    private func publish(force: Bool) {
        var state = cooler.state
        state.ack = ack
        guard force || (state != last && now - lastSentAt >= 0.1) else { return }
        last = state
        lastSentAt = now
        events?(.state(state))
    }
}
#endif
