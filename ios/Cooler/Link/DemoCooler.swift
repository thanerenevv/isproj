import Foundation

struct DemoCooler {
    static let levelMax = 10
    static let timers = [0, 30, 60, 120, 240]

    private static let kick = 1.0
    private static let spinUp = 1.5
    private static let fanRamp = 40.0
    private static let dryFan = 60.0

    var settings: DeviceSettings {
        didSet {
            if phase == .drying { dryLeft = min(dryLeft, Double(settings.drySeconds)) }
            advFan = min(advFan, settings.fanMax)
            advPeltier = min(advPeltier, settings.peltierMax)
            if !oldValue.advanced && settings.advanced {
                if phase == .cooling {
                    fanTargetPct = Int(normalFanTarget.rounded())
                    peltierTargetPct = Int(normalPeltierGoal.rounded())
                    advFan = fanTargetPct
                    advPeltier = peltierTargetPct
                } else {
                    fanTargetPct = 0
                    peltierTargetPct = 0
                }
            } else if settings.advanced {
                fanTargetPct = min(fanTargetPct, settings.fanMax)
                peltierTargetPct = min(peltierTargetPct, settings.peltierMax)
            }
        }
    }

    private var fanMin: Double {
        min(Double(settings.fanMin), Double(settings.fanMax))
    }

    private var fanMax: Double {
        Double(settings.fanMax)
    }

    private var phase: Phase
    private var level = 7
    private var fan = 0.0
    private var fanLevel = 0.0
    private var peltier = 0.0
    private var fanTargetPct = 0
    private var peltierTargetPct = 0
    private var advFan = 70
    private var advPeltier = 60
    private var fanOnAt = 0.0
    private var kickUntil = 0.0
    private var last: Double?
    private var timerIndex = 0
    private var timerLeft = 0.0
    private var dryLeft = 0.0
    private var peltierRan = false

    init(settings: DeviceSettings, respectAutostart: Bool = false) {
        self.settings = settings
        self.advFan = min(70, settings.fanMax)
        self.advPeltier = min(60, settings.peltierMax)
        let shouldStart = !respectAutostart || settings.autostart
        self.phase = shouldStart ? .cooling : .off
        if shouldStart && settings.advanced {
            self.fanTargetPct = self.advFan
            self.peltierTargetPct = self.advPeltier
        }
    }

    var state: DeviceState {
        let reportedFanTarget: Int
        let reportedPeltierTarget: Int
        if settings.advanced {
            reportedFanTarget = phase == .cooling ? min(fanTargetPct, settings.fanMax) : 0
            reportedPeltierTarget = phase == .cooling ? min(peltierTargetPct, settings.peltierMax) : 0
        } else if phase == .cooling {
            reportedFanTarget = Int(normalFanTarget.rounded())
            reportedPeltierTarget = Int(normalPeltierGoal.rounded())
        } else {
            reportedFanTarget = 0
            reportedPeltierTarget = 0
        }
        return DeviceState(
            ack: 0,
            phase: phase,
            level: level,
            fan: Int(fan.rounded()),
            peltier: Int(peltier.rounded()),
            timerIndex: timerIndex,
            timerLeft: phase == .cooling && timerIndex != 0 ? Int(timerLeft.rounded(.up)) : 0,
            dryLeft: phase == .drying ? Int(dryLeft.rounded(.up)) : 0,
            fanTarget: reportedFanTarget,
            peltierTarget: reportedPeltierTarget
        )
    }

    mutating func prepare(_ scenario: String, now: Double) {
        switch scenario {
        case "idle":
            phase = .off
            level = 4
        case "drying":
            phase = .drying
            dryLeft = 58
            fanLevel = min(max(Self.dryFan, fanMin), fanMax)
            fan = fanLevel
            peltierRan = true
        case "steady":
            settle(level: 7, now: now)
        case "timer":
            settle(level: 6, now: now)
            timerIndex = 4
            timerLeft = 7140
        default:
            phase = .cooling
        }
    }

    private mutating func settle(level: Int, now: Double) {
        self.level = level
        phase = .cooling
        if settings.advanced {
            fanTargetPct = min(advFan, settings.fanMax)
            peltierTargetPct = min(advPeltier, settings.peltierMax)
        }
        fanLevel = activeFanTarget
        fan = fanLevel
        peltier = activePeltierGoal
        peltierRan = peltier > 0
        fanOnAt = now - 10
    }

    private var normalFanTarget: Double {
        min(max(30 + 70 * Double(level) / Double(Self.levelMax), fanMin), fanMax)
    }

    private var normalPeltierGoal: Double {
        min(Double(settings.peltierMax) * Double(level) / Double(Self.levelMax), Double(settings.peltierMax))
    }

    private var dryFanSpeed: Double {
        min(max(Self.dryFan, fanMin), fanMax)
    }

    private var activeFanTarget: Double {
        switch phase {
        case .cooling:
            return settings.advanced ? Double(min(fanTargetPct, settings.fanMax)) : normalFanTarget
        case .drying:
            return dryFanSpeed
        case .off:
            return 0
        }
    }

    private var activePeltierGoal: Double {
        guard phase == .cooling else { return 0 }
        return settings.advanced ? Double(min(peltierTargetPct, settings.peltierMax)) : normalPeltierGoal
    }

    mutating func tick(_ now: Double) {
        let dt = last.map { min(max(now - $0, 0), 1) } ?? 0
        last = now
        if phase == .cooling && timerIndex != 0 {
            if timerLeft <= dt {
                timerIndex = 0
                stop()
            } else {
                timerLeft -= dt
            }
        }
        if phase == .drying {
            if dryLeft <= dt {
                dryLeft = 0
                phase = .off
                peltierRan = false
            } else {
                dryLeft -= dt
            }
        }
        let target = activeFanTarget
        if target <= 0 {
            fanLevel = 0
            kickUntil = now
        } else {
            if fanLevel <= 0 {
                fanLevel = settings.advanced ? target : fanMin
                fanOnAt = now
                kickUntil = now + Self.kick
            }
            fanLevel = approach(fanLevel, target, Self.fanRamp * dt)
            if !settings.advanced {
                fanLevel = max(fanLevel, fanMin)
            }
            fanLevel = min(fanLevel, fanMax)
        }
        let spun = fanLevel > 0 && now - fanOnAt >= Self.spinUp
        let goal: Double
        if phase != .cooling {
            goal = 0
        } else if settings.advanced {
            goal = Double(min(peltierTargetPct, settings.peltierMax))
        } else {
            goal = spun ? normalPeltierGoal : 0
        }
        peltier = goal < peltier ? goal : approach(peltier, goal, 100 / Double(settings.rampSeconds) * dt)
        peltier = min(peltier, Double(settings.peltierMax))
        if peltier > 0 { peltierRan = true }
        fan = now < kickUntil ? fanMax : fanLevel
    }

    mutating func apply(_ command: Command) {
        switch command.kind {
        case .power:
            if command.value != 0, phase != .cooling { start() }
            if command.value == 0, phase == .cooling { stop() }
        case .level:
            level = min(max(Int(command.value), 1), Self.levelMax)
        case .timer:
            guard Int(command.value) < Self.timers.count else { return }
            timerIndex = Int(command.value)
            if phase == .cooling { timerLeft = Double(Self.timers[timerIndex] * 60) }
        case .fan:
            guard settings.advanced else { return }
            let v = min(max(Int(command.value), 0), settings.fanMax)
            if v > 0 {
                if phase != .cooling {
                    peltierTargetPct = 0
                    fanTargetPct = v
                    phase = .cooling
                    dryLeft = 0
                    timerLeft = Double(Self.timers[timerIndex] * 60)
                } else {
                    fanTargetPct = v
                }
                advFan = fanTargetPct
                advPeltier = peltierTargetPct
            } else {
                fanTargetPct = 0
                if phase == .drying {
                    dryLeft = 0
                    phase = .off
                    peltierRan = false
                } else if phase == .cooling {
                    if peltierTargetPct > 0 {
                        advFan = 0
                        advPeltier = peltierTargetPct
                    } else {
                        phase = .off
                        timerLeft = 0
                        peltierRan = false
                    }
                }
            }
        case .peltier:
            guard settings.advanced else { return }
            let v = min(max(Int(command.value), 0), settings.peltierMax)
            if v > 0 {
                if phase != .cooling {
                    fanTargetPct = 0
                    peltierTargetPct = v
                    phase = .cooling
                    dryLeft = 0
                    timerLeft = Double(Self.timers[timerIndex] * 60)
                } else {
                    peltierTargetPct = v
                }
                advFan = fanTargetPct
                advPeltier = peltierTargetPct
            } else {
                peltierTargetPct = 0
                if phase == .cooling {
                    if fanTargetPct > 0 {
                        advFan = fanTargetPct
                        advPeltier = 0
                    } else {
                        phase = .off
                        timerLeft = 0
                        peltierRan = false
                    }
                }
            }
        }
    }

    private mutating func start() {
        if settings.advanced && fanTargetPct == 0 && peltierTargetPct == 0 {
            if advFan == 0 && advPeltier == 0 {
                advFan = Int(normalFanTarget.rounded())
                advPeltier = Int(normalPeltierGoal.rounded())
            }
            fanTargetPct = min(advFan, settings.fanMax)
            peltierTargetPct = min(advPeltier, settings.peltierMax)
        }
        phase = .cooling
        dryLeft = 0
        timerLeft = Double(Self.timers[timerIndex] * 60)
    }

    private mutating func stop() {
        timerLeft = 0
        fanTargetPct = 0
        peltierTargetPct = 0
        if peltierRan && settings.drySeconds > 0 {
            phase = .drying
            dryLeft = Double(settings.drySeconds)
        } else {
            phase = .off
            peltierRan = false
        }
    }

    private func approach(_ current: Double, _ target: Double, _ step: Double) -> Double {
        if current < target { return min(current + step, target) }
        if current > target { return max(current - step, target) }
        return current
    }
}
