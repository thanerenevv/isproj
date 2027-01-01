import Foundation
import Testing
@testable import Cooler

struct SettingsWireTests {
    @Test func encodesDefaults() {
        #expect([UInt8](DeviceSettings.standard.data) == [2, 35, 80, 20, 60, 0, 0, 0, 90])
    }

    @Test func roundTrips() throws {
        let value = DeviceSettings(
            fanMin: 45,
            fanMax: 95,
            peltierMax: 70,
            rampSeconds: 40,
            drySeconds: 300,
            autostart: false,
            advanced: true,
            fanDrive: .low
        )
        let decoded = try #require(DeviceSettings(value.data))
        #expect(decoded == value)
        #expect([UInt8](value.data) == [2, 45, 70, 40, 0x2C, 0x01, 2, 1, 95])
    }

    @Test func decodesFromSlice() throws {
        let bytes: [UInt8] = [9, 9, 2, 35, 80, 20, 60, 0, 0, 0, 90]
        #expect(try #require(DeviceSettings(Data(bytes)[2...])) == .standard)
    }

    @Test func migratesLegacyV1() throws {
        let v1: [UInt8] = [1, 40, 75, 20, 60, 0, 1, 0]
        let decoded = try #require(DeviceSettings.decodeLegacy(Data(v1)))
        #expect(decoded.fanMin == 40)
        #expect(decoded.fanMax == 90)
        #expect(decoded.peltierMax == 75)
        #expect(decoded.autostart)
        #expect(!decoded.advanced)
    }

    @Test func cautionThresholds() {
        var s = DeviceSettings.standard
        s.fanMax = 90
        s.peltierMax = 80
        #expect(!s.fanInCaution)
        #expect(!s.peltierInCaution)

        s.fanMax = 91
        s.peltierMax = 81
        #expect(s.fanInCaution)
        #expect(s.peltierInCaution)
    }

    @Test(arguments: [
        [2, 35, 80, 20, 60, 0, 1, 0],
        [2, 35, 80, 20, 60, 0, 1, 0, 90, 0],
        [1, 35, 80, 20, 60, 0, 1, 0, 90],
        [2, 19, 80, 20, 60, 0, 1, 0, 90],
        [2, 81, 80, 20, 60, 0, 1, 0, 90],
        [2, 35, 19, 20, 60, 0, 1, 0, 90],
        [2, 35, 101, 20, 60, 0, 1, 0, 90],
        [2, 35, 80, 4, 60, 0, 1, 0, 90],
        [2, 35, 80, 61, 60, 0, 1, 0, 90],
        [2, 35, 80, 20, 0x59, 0x02, 1, 0, 90],
        [2, 35, 80, 20, 60, 0, 4, 0, 90],
        [2, 35, 80, 20, 60, 0, 1, 2, 90],
        [2, 35, 80, 20, 60, 0, 1, 0, 19],
        [2, 35, 80, 20, 60, 0, 1, 0, 101],
        [2, 60, 80, 20, 60, 0, 1, 0, 50],
    ] as [[UInt8]])
    func rejects(_ bytes: [UInt8]) {
        #expect(DeviceSettings(Data(bytes)) == nil)
    }

    @Test func acceptsBounds() {
        #expect(DeviceSettings(Data([2, 20, 20, 5, 0, 0, 0, 1, 20])) != nil)
        #expect(DeviceSettings(Data([2, 80, 100, 60, 0x58, 0x02, 3, 0, 100])) != nil)
    }

    @Test func formatsDryChoices() {
        #expect(DeviceSettings.dryChoices.map(Copy.timer(seconds:)) == ["Off", "30s", "1m", "2m", "5m"])
    }
}

@MainActor
struct ConfigureTests {
    private func connected(canConfigure: Bool = true, settings: DeviceSettings? = .standard) -> (Remote, FakeLink) {
        let store = UserDefaults(suiteName: "settings.\(UUID().uuidString)")!
        store.set(UUID().uuidString, forKey: "device.id")
        let link = FakeLink()
        let remote = Remote(link: link, store: store)
        link.events?(.radio(.on))
        link.events?(.session(.connecting))
        if let settings { link.events?(.settings(settings)) }
        link.events?(.info(DeviceInfo(levelMax: 10, timers: [0, 30], canRename: true, canConfigure: canConfigure)))
        link.events?(.state(DeviceState(ack: 0, phase: .off, level: 5, fan: 0, peltier: 0, timerIndex: 0, timerLeft: 0, dryLeft: 0)))
        link.events?(.session(.ready))
        return (remote, link)
    }

    private func edited(_ edit: (inout DeviceSettings) -> Void) -> DeviceSettings {
        var value = DeviceSettings.standard
        edit(&value)
        return value
    }

    @Test func loadsFromDevice() {
        let (remote, _) = connected()
        #expect(remote.canConfigure)
        #expect(remote.settings == .standard)
        #expect(remote.configuring == .idle)
    }

    @Test func savesChange() {
        let (remote, link) = connected()
        let next = edited { $0.fanMin = 40 }
        remote.configure(next)
        #expect(link.configs == [next])
        #expect(remote.shownSettings == next)
        #expect(remote.configuring == .saving)
        link.events?(.configured(true))
        #expect(remote.settings == next)
        #expect(remote.configuring == .idle)
    }

    @Test func coalescesRapidChanges() {
        let (remote, link) = connected()
        remote.configure(edited { $0.fanMin = 40 })
        remote.configure(edited { $0.fanMin = 45 })
        remote.configure(edited { $0.fanMin = 50 })
        #expect(link.configs.count == 1)
        #expect(remote.shownSettings?.fanMin == 50)
        link.events?(.configured(true))
        #expect(link.configs.map(\.fanMin) == [40, 50])
        link.events?(.settings(edited { $0.fanMin = 50 }))
        link.events?(.configured(true))
        #expect(remote.settings?.fanMin == 50)
        #expect(remote.configuring == .idle)
        #expect(link.configs.count == 2)
    }

    @Test func returningToSavedValueSendsNothingMore() {
        let (remote, link) = connected()
        remote.configure(edited { $0.peltierMax = 70 })
        remote.configure(edited { $0.peltierMax = 75 })
        remote.configure(.standard)
        link.events?(.configured(true))
        #expect(link.configs.map(\.peltierMax) == [70, 80])
        link.events?(.configured(true))
        #expect(remote.settings == .standard)
        #expect(remote.configuring == .idle)
    }

    @Test func revertsWhenRefused() {
        let (remote, link) = connected()
        remote.configure(edited { $0.drySeconds = 300 })
        link.events?(.configured(false))
        #expect(remote.configuring == .failed)
        #expect(remote.shownSettings == .standard)
        remote.configure(edited { $0.drySeconds = 0 })
        #expect(remote.configuring == .saving)
    }

    @Test func failsWhenWriteCannotStart() {
        let (remote, link) = connected()
        link.accept = false
        remote.configure(edited { $0.autostart = true })
        #expect(remote.configuring == .failed)
        #expect(remote.shownSettings == .standard)
    }

    @Test func failsWhenLinkDrops() {
        let (remote, link) = connected()
        remote.configure(edited { $0.rampSeconds = 30 })
        link.events?(.session(.connecting))
        #expect(remote.configuring == .failed)
        #expect(remote.settings == nil)
        #expect(!remote.canConfigure)
        link.events?(.configured(true))
        #expect(remote.settings == nil)
    }

    @Test func followsOtherPhones() {
        let (remote, link) = connected()
        let other = edited { $0.fanDrive = .low }
        link.events?(.settings(other))
        #expect(remote.shownSettings == other)
    }

    @Test func needsFirmwareSupport() {
        let (remote, link) = connected(canConfigure: false, settings: nil)
        #expect(!remote.supportsSettings)
        #expect(!remote.canConfigure)
        remote.configure(edited { $0.fanMin = 40 })
        #expect(link.configs.isEmpty)
    }

    @Test func ignoresInvalidAndUnchanged() {
        let (remote, link) = connected()
        remote.configure(.standard)
        remote.configure(edited { $0.fanMin = 90 })
        #expect(link.configs.isEmpty)
        #expect(remote.configuring == .idle)
    }

    @Test func forgetClearsSettings() {
        let (remote, link) = connected()
        remote.configure(edited { $0.fanMin = 40 })
        remote.forget()
        #expect(remote.settings == nil)
        #expect(remote.configuring == .idle)
        link.events?(.settings(.standard))
        #expect(remote.settings == nil)
    }
}
