import CoreBluetooth
import Foundation

@MainActor
final class BluetoothLink: NSObject, Link {
    var events: (@MainActor (LinkEvent) -> Void)?

    private let serviceID = CBUUID(string: Wire.serviceID)
    private let infoID = CBUUID(string: Wire.infoID)
    private let stateID = CBUUID(string: Wire.stateID)
    private let commandID = CBUUID(string: Wire.commandID)
    private let nameID = CBUUID(string: Wire.nameID)
    private let settingsID = CBUUID(string: Wire.settingsID)

    private var central: CBCentralManager?
    private var target: UUID?
    private var peripheral: CBPeripheral?
    private var commandChar: CBCharacteristic?
    private var stateChar: CBCharacteristic?
    private var nameChar: CBCharacteristic?
    private var settingsChar: CBCharacteristic?
    private var renaming = false
    private var configuring = false
    private var hasInfo = false
    private var hasState = false
    private var writes: [UInt8] = []
    private var failures = 0
    private var scanning = false
    private var found: [UUID: Sighting] = [:]
    private var order: [UUID] = []
    private var lastSeen: [UUID: Date] = [:]
    private var setupTimer: Task<Void, Never>?
    private var retryTimer: Task<Void, Never>?
    private var sweepTimer: Task<Void, Never>?
    private var session: Session = .idle {
        didSet {
            if session != oldValue { events?(.session(session)) }
        }
    }

    func start(target: UUID?) {
        self.target = target
        if let central {
            reconcile(central)
        } else {
            central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
    }

    func choose(_ target: UUID?) {
        guard target != self.target else { return }
        disconnect()
        self.target = target
        failures = 0
        clearSightings()
        session = target == nil ? .idle : .connecting
        if let central { reconcile(central) }
    }

    func refresh() {
        guard session == .ready, let peripheral, peripheral.state == .connected, let stateChar else { return }
        peripheral.readValue(for: stateChar)
    }

    func send(_ command: Command) -> Bool {
        guard session == .ready, let peripheral, peripheral.state == .connected, let commandChar else { return false }
        peripheral.writeValue(command.data, for: commandChar, type: .withResponse)
        writes.append(command.seq)
        return true
    }

    func rename(_ name: String) -> Bool {
        guard session == .ready, !renaming, let peripheral, peripheral.state == .connected, let nameChar,
              Wire.isValidName(name)
        else { return false }
        peripheral.writeValue(Data(name.utf8), for: nameChar, type: .withResponse)
        renaming = true
        return true
    }

    func configure(_ settings: DeviceSettings) -> Bool {
        guard session == .ready, !configuring, let peripheral, peripheral.state == .connected, let settingsChar,
              settings.isValid
        else { return false }
        peripheral.writeValue(settings.data, for: settingsChar, type: .withResponse)
        configuring = true
        return true
    }

    private var powered: Bool {
        central?.state == .poweredOn
    }

    private func reconcile(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        retryTimer?.cancel()
        guard let target else {
            session = .idle
            setScanning(true)
            return
        }
        if case .incompatible = session {
            setScanning(false)
            return
        }
        if session == .idle { session = .connecting }
        if peripheral == nil, let known = central.retrievePeripherals(withIdentifiers: [target]).first {
            connect(known)
        }
        setScanning(peripheral?.state != .connected)
    }

    private func setScanning(_ on: Bool) {
        guard let central, powered else {
            scanning = false
            stopSweep()
            return
        }
        if on {
            let finding = target == nil
            central.scanForPeripherals(withServices: [serviceID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: finding])
            scanning = true
            if finding { startSweep() } else { stopSweep() }
        } else if scanning {
            central.stopScan()
            scanning = false
            stopSweep()
        }
    }

    private func connect(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        commandChar = nil
        stateChar = nil
        nameChar = nil
        settingsChar = nil
        hasInfo = false
        hasState = false
        writes.removeAll()
        central?.connect(p, options: nil)
    }

    private func disconnect() {
        setupTimer?.cancel()
        retryTimer?.cancel()
        if let peripheral {
            peripheral.delegate = nil
            if powered { central?.cancelPeripheralConnection(peripheral) }
        }
        peripheral = nil
        commandChar = nil
        stateChar = nil
        nameChar = nil
        settingsChar = nil
        hasInfo = false
        hasState = false
        let pending = writes
        writes.removeAll()
        for seq in pending { events?(.wrote(seq, false)) }
        if renaming {
            renaming = false
            events?(.renamed(false))
        }
        if configuring {
            configuring = false
            events?(.configured(false))
        }
    }

    private func lost(wasReady: Bool) {
        disconnect()
        guard target != nil else { return }
        if case .incompatible = session { return }
        session = .connecting
        failures = wasReady ? 0 : failures + 1
        let delay = wasReady ? 0.3 : min(0.5 * pow(2, Double(max(failures - 1, 0))), 8)
        retryTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let central = self.central else { return }
            self.reconcile(central)
        }
    }

    private func abort() {
        lost(wasReady: false)
    }

    private func refuse(_ version: UInt8) {
        disconnect()
        setScanning(false)
        session = .incompatible(version)
    }

    private func armSetupTimer() {
        setupTimer?.cancel()
        setupTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled, let self, self.session != .ready else { return }
            self.abort()
        }
    }

    private func checkReady() {
        guard hasInfo, hasState, session != .ready else { return }
        setupTimer?.cancel()
        failures = 0
        session = .ready
    }

    private func startSweep() {
        guard sweepTimer == nil else { return }
        sweepTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                self.sweep()
            }
        }
    }

    private func stopSweep() {
        sweepTimer?.cancel()
        sweepTimer = nil
    }

    private func sweep() {
        let cutoff = Date().addingTimeInterval(-8)
        let stale = lastSeen.filter { $0.value < cutoff }.map(\.key)
        guard !stale.isEmpty else { return }
        for id in stale {
            found[id] = nil
            lastSeen[id] = nil
            order.removeAll { $0 == id }
        }
        publishSightings()
    }

    private func clearSightings() {
        found.removeAll()
        lastSeen.removeAll()
        order.removeAll()
        publishSightings()
    }

    private func publishSightings() {
        events?(.sightings(order.compactMap { found[$0] }))
    }
}

extension BluetoothLink: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        events?(.radio(Radio(central.state)))
        if central.state == .poweredOn {
            reconcile(central)
            return
        }
        scanning = false
        stopSweep()
        disconnect()
        clearSightings()
        if session == .ready { session = .connecting }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "Cooler"
        if let target {
            guard peripheral.identifier == target else { return }
            events?(.named(name))
            if self.peripheral == nil { connect(peripheral) }
            return
        }
        let rssi = RSSI.intValue
        guard rssi < 0 else { return }
        let sighting = Sighting(id: peripheral.identifier, name: name, bars: Sighting.bars(rssi: rssi))
        lastSeen[sighting.id] = Date()
        guard found[sighting.id] != sighting else { return }
        if found[sighting.id] == nil { order.append(sighting.id) }
        found[sighting.id] = sighting
        publishSightings()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral == self.peripheral else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        setScanning(false)
        armSetupTimer()
        peripheral.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral, !peripheral.isLinking else { return }
        lost(wasReady: false)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral == self.peripheral, !peripheral.isLinking else { return }
        lost(wasReady: session == .ready)
    }
}

extension BluetoothLink: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == self.peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == serviceID }) else { return abort() }
        peripheral.discoverCharacteristics([infoID, stateID, commandID, nameID, settingsID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral == self.peripheral, service.uuid == serviceID else { return }
        let all = service.characteristics ?? []
        guard error == nil,
              let info = all.first(where: { $0.uuid == infoID }),
              let state = all.first(where: { $0.uuid == stateID }),
              let command = all.first(where: { $0.uuid == commandID })
        else { return abort() }
        commandChar = command
        stateChar = state
        nameChar = all.first(where: { $0.uuid == nameID && $0.properties.contains(.write) })
        if let nameChar {
            peripheral.readValue(for: nameChar)
            if nameChar.properties.contains(.notify) { peripheral.setNotifyValue(true, for: nameChar) }
        }
        settingsChar = all.first(where: { $0.uuid == settingsID && $0.properties.isSuperset(of: [.read, .write]) })
        if let settingsChar {
            peripheral.readValue(for: settingsChar)
            if settingsChar.properties.contains(.notify) { peripheral.setNotifyValue(true, for: settingsChar) }
        }
        peripheral.readValue(for: info)
        peripheral.setNotifyValue(true, for: state)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral, characteristic.uuid == stateID else { return }
        guard error == nil, characteristic.isNotifying else { return abort() }
        peripheral.readValue(for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral else { return }
        switch characteristic.uuid {
        case infoID:
            guard error == nil, let data = characteristic.value, let version = Wire.version(of: data) else { return abort() }
            guard version == Wire.version else { return refuse(version) }
            guard var info = DeviceInfo(data) else { return abort() }
            info.canRename = nameChar != nil
            info.canConfigure = settingsChar != nil
            hasInfo = true
            events?(.info(info))
            checkReady()
        case stateID:
            guard error == nil, let data = characteristic.value, let state = DeviceState(data) else { return }
            hasState = true
            events?(.state(state))
            checkReady()
        case nameID:
            guard error == nil, let data = characteristic.value, let name = Wire.name(from: data) else { return }
            events?(.named(name))
        case settingsID:
            guard error == nil, let data = characteristic.value, let settings = DeviceSettings(data) else { return }
            events?(.settings(settings))
        default:
            break
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == self.peripheral else { return }
        switch characteristic.uuid {
        case commandID:
            guard !writes.isEmpty else { return }
            events?(.wrote(writes.removeFirst(), error == nil))
        case nameID:
            guard renaming else { return }
            renaming = false
            events?(.renamed(error == nil))
        case settingsID:
            guard configuring else { return }
            configuring = false
            events?(.configured(error == nil))
        default:
            break
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard peripheral == self.peripheral, invalidatedServices.contains(where: { $0.uuid == serviceID }) else { return }
        abort()
    }
}

private extension CBPeripheral {
    var isLinking: Bool {
        state == .connecting || state == .connected
    }
}

private extension Radio {
    init(_ state: CBManagerState) {
        switch state {
        case .poweredOn: self = .on
        case .poweredOff: self = .off
        case .unauthorized: self = .unauthorized
        case .unsupported: self = .unsupported
        case .resetting: self = .resetting
        default: self = .unknown
        }
    }
}
