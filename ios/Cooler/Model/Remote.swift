import Foundation
import Observation

@MainActor
@Observable
final class Remote {
    enum Screen: Equatable {
        case blank
        case notice(Notice)
        case finder
        case control
    }

    enum Notice: Equatable {
        case off
        case unauthorized
        case unsupported
        case incompatible(UInt8)
    }

    enum Saving: Equatable {
        case idle
        case saving
        case failed
    }

    private enum Keys {
        static let id = "device.id"
        static let name = "device.name"
    }

    private(set) var radio: Radio = .unknown
    private(set) var session: Session = .idle
    private(set) var sightings: [Sighting] = []
    private(set) var deviceID: UUID?
    private(set) var deviceName: String?
    private(set) var info: DeviceInfo?
    private(set) var state: DeviceState?
    private(set) var slow = false
    private(set) var renaming: Saving = .idle
    private(set) var settings: DeviceSettings?
    private var intents = Intents()
    private var proposedName: String?
    private var wantedSettings: DeviceSettings?
    private var sentSettings: DeviceSettings?
    private var settingsFailed = false
    private var lastNonZeroFan = 70
    private var lastNonZeroPeltier = 60

    private let link: any Link
    private let store: UserDefaults
    @ObservationIgnored private var slowTimer: Task<Void, Never>?

    init(link: any Link, store: UserDefaults = .standard) {
        self.link = link
        self.store = store
        deviceID = store.string(forKey: Keys.id).flatMap(UUID.init(uuidString:))
        deviceName = deviceID == nil ? nil : store.string(forKey: Keys.name)
        link.events = { [weak self] event in
            self?.handle(event)
        }
        link.start(target: deviceID)
    }

    var screen: Screen {
        if isDummyDevice { return .control }
        switch radio {
        case .unknown, .resetting: return deviceID == nil ? .blank : .control
        case .off: return .notice(.off)
        case .unauthorized: return .notice(.unauthorized)
        case .unsupported: return .notice(.unsupported)
        case .on: break
        }
        if case .incompatible(let version) = session { return .notice(.incompatible(version)) }
        return deviceID == nil ? .finder : .control
    }

    var canManageDummies: Bool {
        link.supportsDummies
    }

    var isDummyDevice: Bool {
        deviceID.map(link.isDummy) ?? false
    }

    var dummySightings: [Sighting] {
        sightings.filter(\.isDummy)
    }

    var isLive: Bool {
        session == .ready && state != nil && info != nil
    }

    var levelMax: Int {
        info?.levelMax ?? 10
    }

    var timers: [Int] {
        info?.timers ?? [0, 30, 60, 120, 240]
    }

    var level: Int {
        let value = intents.value(.level).map(Int.init) ?? state?.level ?? 0
        return min(max(value, 0), levelMax)
    }

    var timerIndex: Int? {
        intents.value(.timer).map(Int.init) ?? state?.timerIndex
    }

    var isAdvanced: Bool {
        shownSettings?.advanced == true
    }

    var fanMax: Int {
        shownSettings?.fanMax ?? DeviceSettings.standard.fanMax
    }

    var peltierMax: Int {
        shownSettings?.peltierMax ?? DeviceSettings.standard.peltierMax
    }

    var fanTarget: Int {
        if let wanted = intents.value(.fan) { return min(Int(wanted), fanMax) }
        if let power = intents.value(.power), power == 0 { return 0 }
        return min(state?.fanTarget ?? 0, fanMax)
    }

    var peltierTarget: Int {
        if let wanted = intents.value(.peltier) { return min(Int(wanted), peltierMax) }
        if let power = intents.value(.power), power == 0 { return 0 }
        return min(state?.peltierTarget ?? 0, peltierMax)
    }

    var running: Bool {
        if let wanted = intents.value(.power) { return wanted != 0 }
        if isAdvanced {
            return fanTarget > 0 || peltierTarget > 0
        }
        return state?.phase == .cooling
    }

    var powerPending: Bool {
        intents.isPending(.power)
    }

    var canRename: Bool {
        isLive && info?.canRename == true
    }

    func rename(to raw: String) {
        guard canRename, renaming != .saving, let name = Wire.cleanName(raw) else { return }
        guard name != deviceName else {
            renaming = .idle
            return
        }
        guard link.rename(name) else {
            renaming = .failed
            return
        }
        proposedName = name
        renaming = .saving
    }

    func dismissRename() {
        guard renaming == .failed else { return }
        renaming = .idle
    }

    var supportsSettings: Bool {
        info?.canConfigure == true
    }

    var canConfigure: Bool {
        isLive && supportsSettings && settings != nil
    }

    var shownSettings: DeviceSettings? {
        wantedSettings ?? settings
    }

    var configuring: Saving {
        if settingsFailed { return .failed }
        return wantedSettings != nil || sentSettings != nil ? .saving : .idle
    }

    func configure(_ next: DeviceSettings) {
        guard canConfigure, next.isValid, next != shownSettings else { return }
        settingsFailed = false
        wantedSettings = next == settings && sentSettings == nil ? nil : next
        pumpSettings()
    }

    func dismissSettingsFailure() {
        settingsFailed = false
    }

    func setLevel(_ value: Int) {
        guard isLive else { return }
        let clamped = min(max(value, 1), levelMax)
        guard clamped != level else { return }
        intents.want(.level, UInt8(clamped), now: clock)
        pump()
    }

    func setFan(_ value: Int) {
        guard isLive, isAdvanced else { return }
        let clamped = min(max(value, 0), fanMax)
        if clamped > 0 { lastNonZeroFan = clamped }
        guard clamped != fanTarget else { return }
        if clamped > 0 { intents.clear(.power) }
        intents.want(.fan, UInt8(clamped), now: clock)
        pump()
    }

    func setPeltier(_ value: Int) {
        guard isLive, isAdvanced else { return }
        let clamped = min(max(value, 0), peltierMax)
        if clamped > 0 { lastNonZeroPeltier = clamped }
        guard clamped != peltierTarget else { return }
        if clamped > 0 { intents.clear(.power) }
        intents.want(.peltier, UInt8(clamped), now: clock)
        pump()
    }

    func toggleFan() {
        guard isLive, isAdvanced else { return }
        if fanTarget > 0 {
            setFan(0)
        } else {
            let resume = min(max(lastNonZeroFan, DeviceSettings.fanMinRange.lowerBound), fanMax)
            setFan(resume)
        }
    }

    func togglePeltier() {
        guard isLive, isAdvanced else { return }
        if peltierTarget > 0 {
            setPeltier(0)
        } else {
            let resume = min(max(lastNonZeroPeltier, DeviceSettings.peltierMaxRange.lowerBound), peltierMax)
            setPeltier(resume)
        }
    }

    func togglePower() {
        guard isLive else { return }
        if running {
            intents.clear(.fan)
            intents.clear(.peltier)
        }
        intents.want(.power, running ? 0 : 1, now: clock)
        pump()
    }

    func setTimer(_ index: Int) {
        guard isLive, timers.indices.contains(index) else { return }
        intents.want(.timer, UInt8(index), now: clock)
        pump()
    }

    func resume() {
        link.refresh()
    }

    func choose(_ sighting: Sighting) {
        deviceID = sighting.id
        deviceName = sighting.name
        info = nil
        state = nil
        intents.reset()
        resetRename()
        resetSettings()
        store.set(sighting.id.uuidString, forKey: Keys.id)
        store.set(sighting.name, forKey: Keys.name)
        link.choose(sighting.id)
    }

    func forget() {
        deviceID = nil
        deviceName = nil
        info = nil
        state = nil
        intents.reset()
        resetRename()
        resetSettings()
        store.removeObject(forKey: Keys.id)
        store.removeObject(forKey: Keys.name)
        link.choose(nil)
    }

    @discardableResult
    func addDummyFan(connect: Bool = false) -> Sighting? {
        guard let sighting = link.addDummy() else { return nil }
        if connect { choose(sighting) }
        return sighting
    }

    func removeDummyFan(_ id: UUID) {
        guard link.isDummy(id) else { return }
        if deviceID == id { forget() }
        link.removeDummy(id)
    }

    private var clock: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    private func resetRename() {
        proposedName = nil
        renaming = .idle
    }

    private func resetSettings() {
        settings = nil
        wantedSettings = nil
        sentSettings = nil
        settingsFailed = false
    }

    private func pumpSettings() {
        guard sentSettings == nil, let wanted = wantedSettings else { return }
        guard wanted != settings else {
            wantedSettings = nil
            return
        }
        if link.configure(wanted) {
            sentSettings = wanted
        } else {
            failSettings()
        }
    }

    private func failSettings() {
        wantedSettings = nil
        sentSettings = nil
        settingsFailed = true
    }

    private func pump() {
        guard let command = intents.next(now: clock) else { return }
        if !link.send(command) { intents.wrote(seq: command.seq, ok: false) }
    }

    private func handle(_ event: LinkEvent) {
        switch event {
        case .radio(let value):
            radio = value
        case .sightings(let list):
            sightings = list
        case .session(let value):
            intents.reset()
            session = value
            if value != .ready, renaming == .saving {
                proposedName = nil
                renaming = .failed
            }
            if value != .ready {
                if sentSettings != nil || wantedSettings != nil { failSettings() }
                settings = nil
            }
            watchSlow()
        case .named(let name):
            guard deviceID != nil, name != deviceName else { return }
            deviceName = name
            store.set(name, forKey: Keys.name)
        case .info(let value):
            info = value
        case .state(let value):
            state = value
            intents.received(ack: value.ack, now: clock)
            pump()
        case .wrote(let seq, let ok):
            intents.wrote(seq: seq, ok: ok)
            pump()
        case .renamed(let ok):
            guard renaming == .saving else { return }
            if ok, let name = proposedName, deviceID != nil {
                deviceName = name
                store.set(name, forKey: Keys.name)
            }
            proposedName = nil
            renaming = ok ? .idle : .failed
        case .settings(let value):
            guard deviceID != nil else { return }
            settings = value
            if wantedSettings == value { wantedSettings = nil }
        case .configured(let ok):
            guard let sent = sentSettings else { return }
            sentSettings = nil
            guard ok else { return failSettings() }
            settings = sent
            if wantedSettings == sent { wantedSettings = nil }
            pumpSettings()
        }
    }

    private func watchSlow() {
        slowTimer?.cancel()
        slow = false
        guard session == .connecting else { return }
        slowTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.slow = true
        }
    }
}
