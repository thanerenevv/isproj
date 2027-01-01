import Foundation

struct Intents: Sendable {
    static let staleAfter: TimeInterval = 3
    static let writeTimeout: TimeInterval = 5

    private struct Shown: Sendable {
        var value: UInt8
        var seq: UInt8?
        var since: TimeInterval
    }

    private var wanted: [Command.Kind: UInt8] = [:]
    private var shown: [Command.Kind: Shown] = [:]
    private var inFlight: Command?
    private var sentAt: TimeInterval = 0
    private var lastSeq: UInt8 = 0

    static func covers(ack: UInt8, seq: UInt8) -> Bool {
        Int8(bitPattern: ack &- seq) >= 0
    }

    func value(_ kind: Command.Kind) -> UInt8? {
        shown[kind]?.value
    }

    func isPending(_ kind: Command.Kind) -> Bool {
        wanted[kind] != nil || inFlight?.kind == kind
    }

    mutating func want(_ kind: Command.Kind, _ value: UInt8, now: TimeInterval) {
        wanted[kind] = value
        shown[kind] = Shown(value: value, seq: nil, since: now)
    }

    mutating func clear(_ kind: Command.Kind) {
        wanted[kind] = nil
        shown[kind] = nil
    }

    mutating func next(now: TimeInterval) -> Command? {
        if let cmd = inFlight {
            guard now - sentAt > Intents.writeTimeout else { return nil }
            inFlight = nil
            if shown[cmd.kind]?.seq == cmd.seq { shown[cmd.kind] = nil }
        }
        for kind in Command.Kind.allCases {
            guard let value = wanted.removeValue(forKey: kind) else { continue }
            lastSeq &+= 1
            if lastSeq == 0 { lastSeq = 1 }
            let cmd = Command(kind: kind, seq: lastSeq, value: value)
            inFlight = cmd
            sentAt = now
            shown[kind] = Shown(value: value, seq: cmd.seq, since: now)
            return cmd
        }
        return nil
    }

    mutating func wrote(seq: UInt8, ok: Bool) {
        guard let cmd = inFlight, cmd.seq == seq else { return }
        inFlight = nil
        if !ok, shown[cmd.kind]?.seq == seq { shown[cmd.kind] = nil }
    }

    mutating func received(ack: UInt8, now: TimeInterval) {
        for (kind, entry) in shown {
            if let seq = entry.seq, Intents.covers(ack: ack, seq: seq) {
                shown[kind] = nil
            } else if entry.seq != nil, now - entry.since > Intents.staleAfter, inFlight?.kind != kind {
                shown[kind] = nil
            }
        }
    }

    mutating func reset() {
        wanted.removeAll()
        shown.removeAll()
        inFlight = nil
        lastSeq = 0
    }
}
