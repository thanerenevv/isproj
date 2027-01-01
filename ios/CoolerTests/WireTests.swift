import Foundation
import Testing
@testable import Cooler

struct WireTests {
    @Test func decodesState() throws {
        let bytes: [UInt8] = [1, 7, 1, 7, 79, 37, 4, 0, 0x2C, 0x1C, 0, 0, 0, 0]
        let state = try #require(DeviceState(Data(bytes)))
        #expect(state.ack == 7)
        #expect(state.phase == .cooling)
        #expect(state.level == 7)
        #expect(state.fan == 79)
        #expect(state.peltier == 37)
        #expect(state.timerIndex == 4)
        #expect(state.timerLeft == 7212)
        #expect(state.dryLeft == 0)
    }

    @Test func decodesDrying() throws {
        let bytes: [UInt8] = [1, 0, 2, 3, 60, 0, 0, 0, 0, 0, 0, 0, 0x3A, 0]
        let state = try #require(DeviceState(Data(bytes)))
        #expect(state.phase == .drying)
        #expect(state.dryLeft == 58)
    }

    @Test func decodesFromSlice() throws {
        let bytes: [UInt8] = [9, 9, 1, 3, 1, 4, 50, 20, 1, 0, 0, 0, 0, 0, 0, 0]
        let slice = Data(bytes)[2...]
        let state = try #require(DeviceState(slice))
        #expect(state.ack == 3)
        #expect(state.level == 4)
    }

    @Test func rejectsBadState() {
        #expect(DeviceState(Data([1, 0, 1, 7])) == nil)
        #expect(DeviceState(Data([2, 0, 1, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])) == nil)
        #expect(DeviceState(Data([1, 0, 9, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])) == nil)
    }

    @Test func clampsOutputs() throws {
        let state = try #require(DeviceState(Data([1, 0, 1, 7, 250, 101, 0, 0, 0, 0, 0, 0, 0, 0])))
        #expect(state.fan == 100)
        #expect(state.peltier == 100)
    }

    @Test func decodesInfo() throws {
        let info = try #require(DeviceInfo(Data([1, 10, 5, 0, 0, 30, 0, 60, 0, 120, 0, 240, 0])))
        #expect(info.levelMax == 10)
        #expect(info.timers == [0, 30, 60, 120, 240])
    }

    @Test func rejectsBadInfo() {
        #expect(DeviceInfo(Data([1, 10, 5, 0, 0])) == nil)
        #expect(DeviceInfo(Data([1, 0, 1, 0, 0])) == nil)
        #expect(DeviceInfo(Data([2, 10, 1, 0, 0])) == nil)
        #expect(Wire.version(of: Data([2, 10, 1, 0, 0])) == 2)
        #expect(Wire.version(of: Data()) == nil)
    }

    @Test func encodesCommands() {
        #expect(Command(kind: .power, seq: 1, value: 1).data == Data([1, 1, 1]))
        #expect(Command(kind: .level, seq: 9, value: 4).data == Data([2, 9, 4]))
        #expect(Command(kind: .timer, seq: 255, value: 3).data == Data([3, 255, 3]))
        #expect(Command(kind: .fan, seq: 4, value: 85).data == Data([4, 4, 85]))
        #expect(Command(kind: .peltier, seq: 5, value: 65).data == Data([5, 5, 65]))
    }

    @Test func decodesExtendedStateWithTargets() throws {
        let bytes: [UInt8] = [1, 3, 1, 7, 45, 20, 0, 1, 0, 0, 0, 0, 0, 0, 75, 60]
        let state = try #require(DeviceState(Data(bytes)))
        #expect(state.fan == 45)
        #expect(state.peltier == 20)
        #expect(state.fanTarget == 75)
        #expect(state.peltierTarget == 60)
    }

    @Test func formatsLikeTheDevice() {
        #expect(Copy.duration(seconds: 0) == "0s")
        #expect(Copy.duration(seconds: 45) == "45s")
        #expect(Copy.duration(seconds: 60) == "1m")
        #expect(Copy.duration(seconds: 61) == "2m")
        #expect(Copy.duration(seconds: 3540) == "59m")
        #expect(Copy.duration(seconds: 3541) == "1h")
        #expect(Copy.duration(seconds: 7140) == "1h 59m")
        #expect(Copy.timer(minutes: 0) == "Off")
        #expect(Copy.timer(minutes: 30) == "30m")
        #expect(Copy.timer(minutes: 60) == "1h")
        #expect(Copy.timer(minutes: 240) == "4h")
        #expect(Copy.output(0) == "Off")
        #expect(Copy.output(79) == "79%")
    }

    @Test func signalBars() {
        #expect(Sighting.bars(rssi: -50) == 3)
        #expect(Sighting.bars(rssi: -70) == 2)
        #expect(Sighting.bars(rssi: -90) == 1)
    }
}
