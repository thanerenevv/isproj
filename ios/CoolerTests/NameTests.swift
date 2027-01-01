import Foundation
import Testing
@testable import Cooler

struct NameTests {
    @Test(arguments: ["Desk", "Cooler 3F2A", "Küche", "書斎のクーラー", "Desk ❄️", "🧊", String(repeating: "a", count: 24)])
    func acceptsNames(_ name: String) {
        #expect(Wire.isValidName(name))
    }

    @Test(arguments: [
        "", " Desk", "Desk ", " \u{301}Desk", "Desk\tCooler", "Desk\u{7F}", "Desk\u{85}",
        "Desk\u{2028}", "\u{FEFF}Desk", "Desk\u{0}", String(repeating: "a", count: 25),
    ])
    func rejectsNames(_ name: String) {
        #expect(!Wire.isValidName(name))
    }

    @Test func countsBytesNotCharacters() {
        #expect(Wire.isValidName(String(repeating: "é", count: 12)))
        #expect(!Wire.isValidName(String(repeating: "é", count: 13)))
    }

    @Test func cleansInput() {
        #expect(Wire.cleanName("  Desk cooler \n") == "Desk cooler")
        #expect(Wire.cleanName("   ") == nil)
        #expect(Wire.cleanName("") == nil)
    }

    @Test func clipsToLimit() {
        let clipped = Wire.clip("Living room cooler by the window")
        #expect(clipped == "Living room cooler by th")
        #expect(clipped.utf8.count == Wire.nameLimit)
        #expect(Wire.clip("Desk\ncooler") == "Deskcooler")
        #expect(Wire.clip(String(repeating: "🧊", count: 7)) == String(repeating: "🧊", count: 6))
    }

    @Test func decodesName() {
        #expect(Wire.name(from: Data("Desk".utf8)) == "Desk")
        #expect(Wire.name(from: Data([0xC0, 0xAF])) == nil)
        #expect(Wire.name(from: Data()) == nil)
        #expect(Wire.name(from: Data(" Desk".utf8)) == nil)
    }
}

@MainActor
struct RenameTests {
    private func connected(canRename: Bool = true) -> (Remote, FakeLink, UserDefaults) {
        let store = UserDefaults(suiteName: "rename.\(UUID().uuidString)")!
        store.set(UUID().uuidString, forKey: "device.id")
        store.set("Cooler 3F2A", forKey: "device.name")
        let link = FakeLink()
        let remote = Remote(link: link, store: store)
        link.events?(.radio(.on))
        link.events?(.session(.ready))
        link.events?(.info(DeviceInfo(levelMax: 10, timers: [0, 30], canRename: canRename)))
        link.events?(.state(DeviceState(ack: 0, phase: .off, level: 5, fan: 0, peltier: 0, timerIndex: 0, timerLeft: 0, dryLeft: 0)))
        return (remote, link, store)
    }

    @Test func savesName() {
        let (remote, link, store) = connected()
        remote.rename(to: "  Desk cooler ")
        #expect(link.renames == ["Desk cooler"])
        #expect(remote.renaming == .saving)
        link.events?(.renamed(true))
        #expect(remote.renaming == .idle)
        #expect(remote.deviceName == "Desk cooler")
        #expect(store.string(forKey: "device.name") == "Desk cooler")
    }

    @Test func keepsNameWhenRefused() {
        let (remote, link, store) = connected()
        remote.rename(to: "Desk")
        link.events?(.renamed(false))
        #expect(remote.renaming == .failed)
        #expect(remote.deviceName == "Cooler 3F2A")
        #expect(store.string(forKey: "device.name") == "Cooler 3F2A")
        remote.dismissRename()
        #expect(remote.renaming == .idle)
    }

    @Test func failsWhenLinkDrops() {
        let (remote, link, _) = connected()
        remote.rename(to: "Desk")
        link.events?(.session(.connecting))
        #expect(remote.renaming == .failed)
        link.events?(.renamed(true))
        #expect(remote.deviceName == "Cooler 3F2A")
    }

    @Test func failsWhenWriteCannotStart() {
        let (remote, link, _) = connected()
        link.accept = false
        remote.rename(to: "Desk")
        #expect(remote.renaming == .failed)
    }

    @Test func needsFirmwareSupport() {
        let (remote, link, _) = connected(canRename: false)
        #expect(!remote.canRename)
        remote.rename(to: "Desk")
        #expect(link.renames.isEmpty)
        #expect(remote.renaming == .idle)
    }

    @Test func skipsUnchangedOrInvalidNames() {
        let (remote, link, _) = connected()
        remote.rename(to: "Cooler 3F2A")
        remote.rename(to: "   ")
        #expect(link.renames.isEmpty)
        #expect(remote.renaming == .idle)
    }

    @Test func followsNameFromDevice() {
        let (remote, link, store) = connected()
        link.events?(.named("Kitchen"))
        #expect(remote.deviceName == "Kitchen")
        #expect(store.string(forKey: "device.name") == "Kitchen")
    }

    @Test func forgetClearsRename() {
        let (remote, link, _) = connected()
        remote.rename(to: "Desk")
        remote.forget()
        #expect(remote.renaming == .idle)
        link.events?(.renamed(true))
        #expect(remote.deviceName == nil)
    }
}
