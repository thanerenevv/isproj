import Foundation

enum Wire {
    static let serviceID = "245D0001-C473-42A9-B6DC-93352C2AB7C7"
    static let infoID = "245D0002-C473-42A9-B6DC-93352C2AB7C7"
    static let stateID = "245D0003-C473-42A9-B6DC-93352C2AB7C7"
    static let commandID = "245D0004-C473-42A9-B6DC-93352C2AB7C7"
    static let nameID = "245D0005-C473-42A9-B6DC-93352C2AB7C7"
    static let settingsID = "245D0006-C473-42A9-B6DC-93352C2AB7C7"
    static let version: UInt8 = 1
    static let nameLimit = 24

    static func version(of data: Data) -> UInt8? {
        data.first
    }

    static func name(from data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return isValidName(text) ? text : nil
    }

    static func cleanName(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return isValidName(text) ? text : nil
    }

    static func isValidName(_ text: String) -> Bool {
        let bytes = text.utf8.count
        guard bytes >= 1, bytes <= nameLimit, text.unicodeScalars.first != " ", text.unicodeScalars.last != " " else {
            return false
        }
        return !text.unicodeScalars.contains { scalar in
            scalar.properties.generalCategory == .control || [0x2028, 0x2029, 0xFEFF].contains(scalar.value)
        }
    }

    static func clip(_ raw: String) -> String {
        var out = ""
        for character in raw where !character.isNewline {
            let next = out + String(character)
            if next.utf8.count > nameLimit { break }
            out = next
        }
        return out
    }
}

enum Phase: UInt8, Sendable {
    case off = 0
    case cooling = 1
    case drying = 2
}

struct DeviceInfo: Equatable, Sendable {
    var levelMax: Int
    var timers: [Int]
    var canRename = false
    var canConfigure = false
}

extension DeviceInfo {
    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= 3, b[0] == Wire.version, b[1] >= 1 else { return nil }
        let count = Int(b[2])
        guard count >= 1, b.count >= 3 + count * 2 else { return nil }
        self.init(
            levelMax: Int(b[1]),
            timers: (0..<count).map { Int(b[3 + $0 * 2]) | Int(b[4 + $0 * 2]) << 8 }
        )
    }
}

struct DeviceState: Equatable, Sendable {
    var ack: UInt8
    var phase: Phase
    var level: Int
    var fan: Int
    var peltier: Int
    var timerIndex: Int
    var timerLeft: Int
    var dryLeft: Int
    var fanTarget: Int = 0
    var peltierTarget: Int = 0
}

extension DeviceState {
    static let size = 14
    static let fullSize = 16

    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= DeviceState.size, b[0] == Wire.version, let phase = Phase(rawValue: b[2]) else { return nil }
        let fan = Int(min(b[4], 100))
        let peltier = Int(min(b[5], 100))
        let fanTarget = b.count >= DeviceState.fullSize ? Int(min(b[14], 100)) : fan
        let peltierTarget = b.count >= DeviceState.fullSize ? Int(min(b[15], 100)) : peltier
        self.init(
            ack: b[1],
            phase: phase,
            level: Int(b[3]),
            fan: fan,
            peltier: peltier,
            timerIndex: Int(b[6]),
            timerLeft: Int(b[8]) | Int(b[9]) << 8 | Int(b[10]) << 16 | Int(b[11]) << 24,
            dryLeft: Int(b[12]) | Int(b[13]) << 8,
            fanTarget: fanTarget,
            peltierTarget: peltierTarget
        )
    }
}

struct DeviceSettings: Equatable, Sendable {
    enum FanDrive: UInt8, CaseIterable, Sendable {
        case quiet = 0
        case low = 1
    }

    static let version: UInt8 = 2
    static let size = 9
    static let legacyVersion: UInt8 = 1
    static let legacySize = 8
    static let fanMinRange = 20...80
    static let fanMaxRange = 20...100
    static let peltierMaxRange = 20...100
    static let fanCautionAbove = 90
    static let peltierCautionAbove = 80
    static let rampRange = 5...60
    static let dryRange = 0...600
    static let dryChoices = [0, 30, 60, 120, 300]
    static let standard = DeviceSettings(
        fanMin: 35,
        fanMax: 90,
        peltierMax: 80,
        rampSeconds: 20,
        drySeconds: 60,
        autostart: false,
        advanced: false,
        fanDrive: .quiet
    )

    var fanMin: Int
    var fanMax: Int
    var peltierMax: Int
    var rampSeconds: Int
    var drySeconds: Int
    var autostart: Bool
    var advanced: Bool
    var fanDrive: FanDrive

    var fanInCaution: Bool { fanMax > Self.fanCautionAbove }
    var peltierInCaution: Bool { peltierMax > Self.peltierCautionAbove }

    var isValid: Bool {
        Self.fanMinRange.contains(fanMin)
            && Self.fanMaxRange.contains(fanMax)
            && fanMin <= fanMax
            && Self.peltierMaxRange.contains(peltierMax)
            && Self.rampRange.contains(rampSeconds)
            && Self.dryRange.contains(drySeconds)
    }

    var data: Data {
        let flags: UInt8 = (autostart ? 0x01 : 0) | (advanced ? 0x02 : 0)
        return Data([
            Self.version,
            UInt8(clamping: fanMin),
            UInt8(clamping: peltierMax),
            UInt8(clamping: rampSeconds),
            UInt8(truncatingIfNeeded: drySeconds),
            UInt8(truncatingIfNeeded: drySeconds >> 8),
            flags,
            fanDrive.rawValue,
            UInt8(clamping: fanMax),
        ])
    }
}

extension DeviceSettings {
    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count == DeviceSettings.size, b[0] == DeviceSettings.version, b[6] & ~0x03 == 0,
              let drive = FanDrive(rawValue: b[7])
        else { return nil }
        let value = DeviceSettings(
            fanMin: Int(b[1]),
            fanMax: Int(b[8]),
            peltierMax: Int(b[2]),
            rampSeconds: Int(b[3]),
            drySeconds: Int(b[4]) | Int(b[5]) << 8,
            autostart: b[6] & 0x01 != 0,
            advanced: b[6] & 0x02 != 0,
            fanDrive: drive
        )
        guard value.isValid else { return nil }
        self = value
    }

    static func decodeLegacy(_ data: Data) -> DeviceSettings? {
        let b = [UInt8](data)
        guard b.count == legacySize, b[0] == legacyVersion, b[6] & ~0x01 == 0,
              let drive = FanDrive(rawValue: b[7])
        else { return nil }
        let fanMin = Int(b[1])
        let fanMax = max(standard.fanMax, fanMin)
        let value = DeviceSettings(
            fanMin: fanMin,
            fanMax: fanMax,
            peltierMax: Int(b[2]),
            rampSeconds: Int(b[3]),
            drySeconds: Int(b[4]) | Int(b[5]) << 8,
            autostart: b[6] & 0x01 != 0,
            advanced: false,
            fanDrive: drive
        )
        return value.isValid ? value : nil
    }
}

struct Command: Equatable, Sendable {
    enum Kind: UInt8, CaseIterable, Sendable {
        case power = 1
        case level = 2
        case timer = 3
        case fan = 4
        case peltier = 5
    }

    var kind: Kind
    var seq: UInt8
    var value: UInt8

    var data: Data {
        Data([kind.rawValue, seq, value])
    }
}

enum Copy {
    static func duration(seconds: Int) -> String {
        let s = max(seconds, 0)
        if s < 60 { return "\(s)s" }
        let m = (s + 59) / 60
        if m < 60 { return "\(m)m" }
        if m % 60 == 0 { return "\(m / 60)h" }
        return "\(m / 60)h \(m % 60)m"
    }

    static func timer(minutes: Int) -> String {
        minutes <= 0 ? "Off" : duration(seconds: minutes * 60)
    }

    static func timer(seconds: Int) -> String {
        seconds <= 0 ? "Off" : duration(seconds: seconds)
    }

    static func output(_ percent: Int) -> String {
        percent <= 0 ? "Off" : "\(percent)%"
    }
}
