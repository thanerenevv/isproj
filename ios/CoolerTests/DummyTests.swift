import Foundation
import Testing
@testable import Cooler

@MainActor
struct DummyTests {
    private func makeSuite() -> UserDefaults {
        UserDefaults(suiteName: "dummy.\(UUID().uuidString)")!
    }

    private func makeRemote(suite: UserDefaults? = nil) -> (Remote, FakeLink, UserDefaults) {
        let defaults = suite ?? makeSuite()
        let base = FakeLink()
        let link = DummyLink(base: base, store: defaults, connectDelay: .zero, writeDelay: .zero)
        let remote = Remote(link: link, store: defaults)
        return (remote, base, defaults)
    }

    private func waitUntil(_ check: @MainActor () -> Bool) async {
        for _ in 0..<50 {
            if check() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func addsUniqueDummySightingsAlongsideBaseSightings() {
        let (remote, base, _) = makeRemote()
        let real = Sighting(id: UUID(), name: "Cooler Real", bars: 2)
        base.events?(.radio(.on))
        base.events?(.sightings([real]))

        let first = remote.addDummyFan()
        let second = remote.addDummyFan()

        #expect(remote.canManageDummies)
        #expect(first?.name == "Dummy Fan")
        #expect(first?.isDummy == true)
        #expect(second?.name == "Dummy Fan 2")
        #expect(remote.sightings.map(\.name) == ["Cooler Real", "Dummy Fan", "Dummy Fan 2"])
    }

    @Test func dummyFanWorksEvenWhenRadioIsOff() async {
        let (remote, base, _) = makeRemote()
        base.events?(.radio(.off))
        #expect(remote.screen == .notice(.off))

        let dummy = remote.addDummyFan(connect: true)
        #expect(dummy != nil)
        #expect(remote.isDummyDevice)
        #expect(remote.screen == .control)

        await waitUntil { remote.isLive }
        #expect(remote.isLive)
        #expect(remote.canRename)
        #expect(remote.canConfigure)
        #expect(remote.state?.phase == .cooling)
    }

    @Test func controlsDummyFanState() async {
        let (remote, base, _) = makeRemote()
        base.events?(.radio(.on))
        _ = remote.addDummyFan(connect: true)
        await waitUntil { remote.isLive }

        remote.setLevel(9)
        await waitUntil { remote.state?.level == 9 }
        #expect(remote.state?.level == 9)

        remote.setTimer(2)
        await waitUntil { remote.state?.timerIndex == 2 }
        #expect(remote.state?.timerIndex == 2)

        remote.togglePower()
        await waitUntil { remote.state?.phase != .cooling }
        #expect(remote.state?.phase == .off || remote.state?.phase == .drying)
    }

    @Test func persistsDummyNameAndSettingsAcrossLaunches() async {
        let suite = makeSuite()
        let (remote1, base1, _) = makeRemote(suite: suite)
        base1.events?(.radio(.on))
        let dummy = remote1.addDummyFan(connect: true)
        await waitUntil { remote1.isLive }

        remote1.rename(to: "Bench Fan")
        await waitUntil { remote1.deviceName == "Bench Fan" && remote1.renaming == .idle }

        var nextSettings = DeviceSettings.standard
        nextSettings.fanMin = 50
        nextSettings.autostart = false
        remote1.configure(nextSettings)
        await waitUntil { remote1.settings == nextSettings && remote1.configuring == .idle }

        let (remote2, base2, _) = makeRemote(suite: suite)
        base2.events?(.radio(.on))
        await waitUntil { remote2.isLive }
        #expect(remote2.deviceID == dummy?.id)
        #expect(remote2.deviceName == "Bench Fan")
        #expect(remote2.settings == nextSettings)
        #expect(remote2.state?.phase == .off)
        #expect(remote2.dummySightings.map(\.name) == ["Bench Fan"])
    }

    @Test func removesDummyFanWhenIdleAndWhenActive() async {
        let (remote, base, _) = makeRemote()
        base.events?(.radio(.on))
        let first = remote.addDummyFan()!
        let second = remote.addDummyFan(connect: true)!
        await waitUntil { remote.isLive }

        remote.removeDummyFan(first.id)
        #expect(remote.isLive)
        #expect(remote.dummySightings.map(\.id) == [second.id])

        remote.removeDummyFan(second.id)
        #expect(remote.deviceID == nil)
        #expect(remote.dummySightings.isEmpty)
        #expect(remote.screen == .finder)
    }

    @Test func advancedModeControlsFanAndPeltierIndependently() async {
        let (remote, base, _) = makeRemote()
        base.events?(.radio(.on))
        _ = remote.addDummyFan(connect: true)
        await waitUntil { remote.isLive }

        var adv = remote.settings ?? .standard
        adv.advanced = true
        adv.fanMax = 75
        adv.peltierMax = 65
        adv.drySeconds = 0
        remote.configure(adv)
        await waitUntil { remote.isAdvanced && remote.configuring == .idle }

        // Stop both first
        remote.togglePower()
        await waitUntil { remote.state?.phase == .off }

        // Run Peltier WITHOUT Fan (clamped to peltierMax = 65)
        remote.setPeltier(90)
        await waitUntil { remote.state?.phase == .cooling && remote.state?.peltierTarget == 65 }
        #expect(remote.state?.fanTarget == 0)
        #expect(remote.state?.fan == 0)
        #expect(remote.state?.peltierTarget == 65)
        // Wait for Peltier to ramp up even with fan off
        await waitUntil { (remote.state?.peltier ?? 0) > 0 }
        #expect((remote.state?.peltier ?? 0) > 0)
        #expect(remote.state?.fan == 0)

        // Turn Peltier off and run Fan WITHOUT Peltier (clamped to fanMax = 75)
        remote.setPeltier(0)
        await waitUntil { remote.state?.phase == .off }
        remote.setFan(95)
        await waitUntil { remote.state?.phase == .cooling && remote.state?.fanTarget == 75 }
        #expect(remote.state?.fanTarget == 75)
        #expect((remote.state?.fan ?? 0) <= 75)
        #expect(remote.state?.peltierTarget == 0)
        #expect(remote.state?.peltier == 0)
    }
}
