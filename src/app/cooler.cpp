#include "cooler.h"
#include "app_config.h"

namespace {

constexpr uint16_t kTimerMinutes[] = {0, 30, 60, 120, 240};
constexpr uint8_t kTimerCount = sizeof(kTimerMinutes) / sizeof(kTimerMinutes[0]);

Settings cfg = settings_defaults();
CoolStatus s;
uint8_t adv_fan = 70;
uint8_t adv_peltier = 60;
float fan_level = 0;
uint32_t fan_on_at = 0;
uint32_t kick_until = 0;
uint32_t last_ms = 0;
bool have_last = false;
bool spun_up = false;
bool peltier_ran = false;

float approach(float cur, float target, float max_step) {
    if (cur < target) return (target - cur > max_step) ? cur + max_step : target;
    if (cur > target) return (cur - target > max_step) ? cur - max_step : target;
    return cur;
}

uint8_t clamp_level(int level) {
    if (level < 1) return 1;
    if (level > LEVEL_MAX) return LEVEL_MAX;
    return (uint8_t)level;
}

uint8_t clamp_pct(int pct, uint8_t hi) {
    if (pct <= 0) return 0;
    if (pct > (int)hi) return hi;
    return (uint8_t)pct;
}

uint8_t round_pct(float v) {
    if (v <= 0.0f) return 0;
    if (v >= 100.0f) return 100;
    return (uint8_t)(v + 0.5f);
}

float fan_floor() {
    float floor = (float)cfg.fan_min;
    if (floor > (float)cfg.fan_max) floor = (float)cfg.fan_max;
    return floor;
}

float fan_target_for(uint8_t level) {
    float f = 30.0f + 70.0f * level / LEVEL_MAX;
    if (f < fan_floor()) f = fan_floor();
    if (f > (float)cfg.fan_max) f = (float)cfg.fan_max;
    return f;
}

float peltier_target_for(uint8_t level) {
    float p = (float)cfg.peltier_max * level / LEVEL_MAX;
    if (p > (float)cfg.peltier_max) p = (float)cfg.peltier_max;
    return p;
}

float dry_fan() {
    float f = DRY_RUN_FAN_PCT > fan_floor() ? (float)DRY_RUN_FAN_PCT : fan_floor();
    if (f > (float)cfg.fan_max) f = (float)cfg.fan_max;
    return f;
}

bool elapsed(uint32_t now, uint32_t since, uint32_t ms) {
    return (uint32_t)(now - since) >= ms;
}

void start_cooling() {
    if (cfg.advanced) {
        if (s.fan_target == 0 && s.peltier_target == 0) {
            if (adv_fan == 0 && adv_peltier == 0) {
                adv_fan = round_pct(fan_target_for(s.level));
                adv_peltier = round_pct(peltier_target_for(s.level));
            }
            s.fan_target = clamp_pct(adv_fan, cfg.fan_max);
            s.peltier_target = clamp_pct(adv_peltier, cfg.peltier_max);
        }
    }
    s.phase = CoolPhase::Cooling;
    s.dry_left_ms = 0;
    s.timer_left_ms = (uint32_t)kTimerMinutes[s.timer_idx] * 60000UL;
}

void stop_cooling() {
    s.timer_left_ms = 0;
    s.fan_target = 0;
    s.peltier_target = 0;
    if (peltier_ran && cfg.dry_s > 0) {
        s.phase = CoolPhase::Drying;
        s.dry_left_ms = (uint32_t)cfg.dry_s * 1000UL;
    } else {
        s.phase = CoolPhase::Off;
        peltier_ran = false;
    }
}

}

void cooler_configure(const Settings &settings) {
    if (!settings_valid(settings)) return;
    bool was_advanced = cfg.advanced;
    cfg = settings;
    uint32_t dry_ms = (uint32_t)cfg.dry_s * 1000UL;
    if (s.phase == CoolPhase::Drying && s.dry_left_ms > dry_ms) s.dry_left_ms = dry_ms;

    adv_fan = clamp_pct(adv_fan, cfg.fan_max);
    adv_peltier = clamp_pct(adv_peltier, cfg.peltier_max);

    if (!was_advanced && cfg.advanced) {
        if (s.phase == CoolPhase::Cooling) {
            s.fan_target = round_pct(fan_target_for(s.level));
            s.peltier_target = round_pct(peltier_target_for(s.level));
            adv_fan = s.fan_target;
            adv_peltier = s.peltier_target;
        } else {
            s.fan_target = 0;
            s.peltier_target = 0;
        }
    } else if (cfg.advanced) {
        s.fan_target = clamp_pct(s.fan_target, cfg.fan_max);
        s.peltier_target = clamp_pct(s.peltier_target, cfg.peltier_max);
    }
}

void cooler_init(bool start, uint8_t level, uint8_t init_adv_fan, uint8_t init_adv_peltier) {
    adv_fan = clamp_pct(init_adv_fan, cfg.fan_max);
    adv_peltier = clamp_pct(init_adv_peltier, cfg.peltier_max);
    s = CoolStatus{CoolPhase::Off, clamp_level(level), 0, 0, 0, 0, 0, 0, 0};
    fan_level = 0;
    fan_on_at = 0;
    kick_until = 0;
    have_last = false;
    spun_up = false;
    peltier_ran = false;
    hal_set_outputs(0, 0);
    if (start) start_cooling();
}

void cooler_tick(uint32_t now_ms) {
    uint32_t dt = have_last ? now_ms - last_ms : 0;
    have_last = true;
    last_ms = now_ms;
    if (dt > 1000) dt = 1000;
    float dts = dt / 1000.0f;

    if (s.phase == CoolPhase::Cooling && s.timer_idx != 0) {
        if (s.timer_left_ms <= dt) {
            s.timer_idx = 0;
            stop_cooling();
        } else {
            s.timer_left_ms -= dt;
        }
    }

    if (s.phase == CoolPhase::Drying) {
        if (s.dry_left_ms <= dt) {
            s.dry_left_ms = 0;
            s.phase = CoolPhase::Off;
            peltier_ran = false;
        } else {
            s.dry_left_ms -= dt;
        }
    }

    float fan_target = 0;
    float pel_target = 0;

    if (cfg.advanced) {
        if (s.phase == CoolPhase::Cooling) {
            s.fan_target = clamp_pct(s.fan_target, cfg.fan_max);
            s.peltier_target = clamp_pct(s.peltier_target, cfg.peltier_max);
            fan_target = (float)s.fan_target;
            pel_target = (float)s.peltier_target;
        } else if (s.phase == CoolPhase::Drying) {
            s.fan_target = 0;
            s.peltier_target = 0;
            fan_target = dry_fan();
        } else {
            s.fan_target = 0;
            s.peltier_target = 0;
        }
    } else {
        if (s.phase == CoolPhase::Cooling) {
            fan_target = fan_target_for(s.level);
            s.fan_target = round_pct(fan_target);
            s.peltier_target = round_pct(peltier_target_for(s.level));
        } else if (s.phase == CoolPhase::Drying) {
            fan_target = dry_fan();
            s.fan_target = 0;
            s.peltier_target = 0;
        } else {
            s.fan_target = 0;
            s.peltier_target = 0;
        }
    }

    if (fan_target <= 0.0f) {
        fan_level = 0;
        kick_until = now_ms;
        spun_up = false;
    } else {
        if (fan_level <= 0.0f) {
            fan_level = cfg.advanced ? fan_target : fan_floor();
            fan_on_at = now_ms;
            kick_until = now_ms + FAN_KICK_MS;
            spun_up = false;
        }
        fan_level = approach(fan_level, fan_target, FAN_RAMP_PCT_PER_S * dts);
        if (!cfg.advanced && fan_level < fan_floor()) fan_level = fan_floor();
        if (fan_level > (float)cfg.fan_max) fan_level = (float)cfg.fan_max;
        if (!spun_up && elapsed(now_ms, fan_on_at, FAN_SPINUP_MS)) spun_up = true;
    }

    if (!cfg.advanced) {
        if (s.phase == CoolPhase::Cooling && spun_up) pel_target = peltier_target_for(s.level);
        else pel_target = 0;
    }

    if (pel_target < s.peltier) s.peltier = pel_target;
    else s.peltier = approach(s.peltier, pel_target, 100.0f / cfg.ramp_s * dts);
    if (s.peltier > (float)cfg.peltier_max) s.peltier = (float)cfg.peltier_max;
    if (s.peltier > 0.0f) peltier_ran = true;

    bool kicking = (int32_t)(kick_until - now_ms) > 0;
    s.fan = kicking ? (float)cfg.fan_max : fan_level;

    hal_set_outputs(s.fan, s.peltier);
}

void cooler_set_running(bool on) {
    if (on && s.phase != CoolPhase::Cooling) start_cooling();
    else if (!on && s.phase == CoolPhase::Cooling) stop_cooling();
}

void cooler_set_level(uint8_t level) {
    s.level = clamp_level(level);
}

void cooler_set_fan(uint8_t pct) {
    if (!cfg.advanced) return;
    uint8_t v = clamp_pct(pct, cfg.fan_max);
    if (v > 0) {
        if (s.phase != CoolPhase::Cooling) {
            s.peltier_target = 0;
            s.fan_target = v;
            s.phase = CoolPhase::Cooling;
            s.dry_left_ms = 0;
            s.timer_left_ms = (uint32_t)kTimerMinutes[s.timer_idx] * 60000UL;
        } else {
            s.fan_target = v;
        }
        adv_fan = s.fan_target;
        adv_peltier = s.peltier_target;
    } else {
        s.fan_target = 0;
        if (s.phase == CoolPhase::Drying) {
            s.dry_left_ms = 0;
            s.phase = CoolPhase::Off;
            peltier_ran = false;
        } else if (s.phase == CoolPhase::Cooling) {
            if (s.peltier_target > 0) {
                adv_fan = 0;
                adv_peltier = s.peltier_target;
            } else {
                s.phase = CoolPhase::Off;
                s.timer_left_ms = 0;
                peltier_ran = false;
            }
        }
    }
}

void cooler_set_peltier(uint8_t pct) {
    if (!cfg.advanced) return;
    uint8_t v = clamp_pct(pct, cfg.peltier_max);
    if (v > 0) {
        if (s.phase != CoolPhase::Cooling) {
            s.fan_target = 0;
            s.peltier_target = v;
            s.phase = CoolPhase::Cooling;
            s.dry_left_ms = 0;
            s.timer_left_ms = (uint32_t)kTimerMinutes[s.timer_idx] * 60000UL;
        } else {
            s.peltier_target = v;
        }
        adv_fan = s.fan_target;
        adv_peltier = s.peltier_target;
    } else {
        s.peltier_target = 0;
        if (s.phase == CoolPhase::Cooling) {
            if (s.fan_target > 0) {
                adv_fan = s.fan_target;
                adv_peltier = 0;
            } else {
                s.phase = CoolPhase::Off;
                s.timer_left_ms = 0;
                peltier_ran = false;
            }
        }
    }
}

void cooler_set_timer(uint8_t idx) {
    if (idx >= kTimerCount) return;
    s.timer_idx = idx;
    if (s.phase == CoolPhase::Cooling) s.timer_left_ms = (uint32_t)kTimerMinutes[idx] * 60000UL;
}

void cooler_toggle() {
    cooler_set_running(s.phase != CoolPhase::Cooling);
}

void cooler_step(int8_t delta) {
    if (!cfg.advanced) {
        cooler_set_level(clamp_level((int)s.level + delta));
        return;
    }
    int step = (int)delta * 5;
    if (s.phase != CoolPhase::Cooling) {
        if (delta > 0) cooler_set_fan(clamp_pct(adv_fan > 0 ? adv_fan : 50, cfg.fan_max));
        return;
    }
    if (s.fan_target > 0) cooler_set_fan(clamp_pct((int)s.fan_target + step, cfg.fan_max));
    if (s.peltier_target > 0) cooler_set_peltier(clamp_pct((int)s.peltier_target + step, cfg.peltier_max));
}

void cooler_saved_advanced(uint8_t &fan, uint8_t &peltier) {
    fan = adv_fan;
    peltier = adv_peltier;
}

void cooler_cycle_timer() {
    cooler_set_timer((uint8_t)((s.timer_idx + 1) % kTimerCount));
}

uint8_t cooler_timer_count() {
    return kTimerCount;
}

uint16_t cooler_timer_minutes(uint8_t idx) {
    return idx < kTimerCount ? kTimerMinutes[idx] : 0;
}

const CoolStatus &cooler_status() {
    return s;
}

const Settings &cooler_settings() {
    return cfg;
}
