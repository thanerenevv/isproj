import Foundation
import Testing
@testable import Cooler

struct IntentsTests {
    @Test func coalescesWhileAWriteIsInFlight() {
        var intents = Intents()
        intents.want(.level, 4, now: 0)
        #expect(intents.next(now: 0) == Command(kind: .level, seq: 1, value: 4))
        intents.want(.level, 5, now: 0.01)
        intents.want(.level, 8, now: 0.02)
        #expect(intents.next(now: 0.03) == nil)
        #expect(intents.value(.level) == 8)
        intents.wrote(seq: 1, ok: true)
        #expect(intents.next(now: 0.05) == Command(kind: .level, seq: 2, value: 8))
        intents.wrote(seq: 2, ok: true)
        #expect(intents.next(now: 0.06) == nil)
    }

    @Test func holdsTheShownValueUntilTheDeviceAcks() {
        var intents = Intents()
        intents.want(.level, 8, now: 0)
        _ = intents.next(now: 0)
        intents.wrote(seq: 1, ok: true)
        intents.received(ack: 0, now: 0.1)
        #expect(intents.value(.level) == 8)
        intents.received(ack: 1, now: 0.2)
        #expect(intents.value(.level) == nil)
    }

    @Test func olderAckDoesNotClearNewerIntent() {
        var intents = Intents()
        intents.want(.level, 4, now: 0)
        _ = intents.next(now: 0)
        intents.want(.level, 9, now: 0.01)
        intents.wrote(seq: 1, ok: true)
        _ = intents.next(now: 0.02)
        intents.received(ack: 1, now: 0.05)
        #expect(intents.value(.level) == 9)
        intents.received(ack: 2, now: 0.1)
        #expect(intents.value(.level) == nil)
    }

    @Test func dropsTheShownValueWhenAWriteFails() {
        var intents = Intents()
        intents.want(.timer, 2, now: 0)
        _ = intents.next(now: 0)
        intents.wrote(seq: 1, ok: false)
        #expect(intents.value(.timer) == nil)
        #expect(!intents.isPending(.timer))
    }

    @Test func expiresValuesTheDeviceNeverAcked() {
        var intents = Intents()
        intents.want(.level, 3, now: 0)
        _ = intents.next(now: 0)
        intents.wrote(seq: 1, ok: true)
        intents.received(ack: 0, now: 1)
        #expect(intents.value(.level) == 3)
        intents.received(ack: 0, now: 3.5)
        #expect(intents.value(.level) == nil)
    }

    @Test func recoversWhenAWriteNeverCompletes() {
        var intents = Intents()
        intents.want(.level, 3, now: 0)
        _ = intents.next(now: 0)
        intents.want(.timer, 1, now: 1)
        #expect(intents.next(now: 2) == nil)
        #expect(intents.next(now: 6) == Command(kind: .timer, seq: 2, value: 1))
        intents.wrote(seq: 1, ok: true)
        #expect(intents.isPending(.timer))
    }

    @Test func sendsPowerFirst() {
        var intents = Intents()
        intents.want(.timer, 1, now: 0)
        intents.want(.level, 5, now: 0)
        intents.want(.power, 1, now: 0)
        #expect(intents.next(now: 0)?.kind == .power)
        intents.wrote(seq: 1, ok: true)
        #expect(intents.next(now: 0)?.kind == .level)
        intents.wrote(seq: 2, ok: true)
        #expect(intents.next(now: 0)?.kind == .timer)
    }

    @Test func resetRestartsTheSequence() {
        var intents = Intents()
        intents.want(.level, 3, now: 0)
        _ = intents.next(now: 0)
        intents.reset()
        #expect(intents.value(.level) == nil)
        intents.want(.level, 4, now: 1)
        #expect(intents.next(now: 1)?.seq == 1)
    }

    @Test func sequenceSkipsZero() {
        var intents = Intents()
        var seqs: [UInt8] = []
        for step in 0..<300 {
            intents.want(.level, UInt8(step % 10 + 1), now: Double(step))
            if let command = intents.next(now: Double(step)) {
                seqs.append(command.seq)
                intents.wrote(seq: command.seq, ok: true)
            }
        }
        #expect(seqs.count == 300)
        #expect(!seqs.contains(0))
    }

    @Test func ackComparisonWraps() {
        #expect(Intents.covers(ack: 5, seq: 5))
        #expect(Intents.covers(ack: 6, seq: 5))
        #expect(!Intents.covers(ack: 4, seq: 5))
        #expect(Intents.covers(ack: 2, seq: 254))
        #expect(!Intents.covers(ack: 254, seq: 2))
        #expect(!Intents.covers(ack: 0, seq: 1))
    }
}
