#include "settings.h"
#include "app_config.h"

Settings settings_defaults() {
    return Settings{35, 90, 80, 20, 60, true, false, FanDrive::Quiet};
}

bool settings_valid(const Settings &s) {
    if (s.fan_min < SET_FAN_MIN_LO || s.fan_min > SET_FAN_MIN_HI) return false;
    if (s.fan_max < SET_FAN_MAX_LO || s.fan_max > SET_FAN_MAX_HI) return false;
    if (s.fan_min > s.fan_max) return false;
    if (s.peltier_max < SET_PELTIER_MAX_LO || s.peltier_max > SET_PELTIER_MAX_HI) return false;
    if (s.ramp_s < SET_RAMP_LO || s.ramp_s > SET_RAMP_HI) return false;
    if (s.dry_s > SET_DRY_HI) return false;
    return s.fan_drive == FanDrive::Quiet || s.fan_drive == FanDrive::Low;
}

bool settings_equal(const Settings &a, const Settings &b) {
    return a.fan_min == b.fan_min && a.fan_max == b.fan_max && a.peltier_max == b.peltier_max && a.ramp_s == b.ramp_s &&
           a.dry_s == b.dry_s && a.autostart == b.autostart && a.advanced == b.advanced && a.fan_drive == b.fan_drive;
}

bool settings_decode(const uint8_t *data, size_t len, Settings &out) {
    constexpr uint8_t kAllowedFlags = SET_FLAG_AUTOSTART | SET_FLAG_ADVANCED;
    if (!data || len != SETTINGS_LEN || data[0] != SETTINGS_VERSION) return false;
    if ((data[6] & ~kAllowedFlags) != 0 || data[7] > (uint8_t)FanDrive::Low) return false;
    Settings s{
        data[1],
        data[8],
        data[2],
        data[3],
        (uint16_t)(data[4] | (data[5] << 8)),
        (data[6] & SET_FLAG_AUTOSTART) != 0,
        (data[6] & SET_FLAG_ADVANCED) != 0,
        (FanDrive)data[7],
    };
    if (!settings_valid(s)) return false;
    out = s;
    return true;
}

bool settings_decode_legacy(const uint8_t *data, size_t len, Settings &out) {
    if (!data || len != SETTINGS_V1_LEN || data[0] != SETTINGS_V1_VERSION) return false;
    if ((data[6] & ~SET_FLAG_AUTOSTART) != 0 || data[7] > (uint8_t)FanDrive::Low) return false;
    Settings def = settings_defaults();
    uint8_t fan_min = data[1];
    uint8_t fan_max = def.fan_max;
    if (fan_min > fan_max) fan_max = fan_min;
    Settings s{
        fan_min,
        fan_max,
        data[2],
        data[3],
        (uint16_t)(data[4] | (data[5] << 8)),
        (data[6] & SET_FLAG_AUTOSTART) != 0,
        false,
        (FanDrive)data[7],
    };
    if (!settings_valid(s)) return false;
    out = s;
    return true;
}

void settings_encode(const Settings &s, uint8_t *out) {
    out[0] = SETTINGS_VERSION;
    out[1] = s.fan_min;
    out[2] = s.peltier_max;
    out[3] = s.ramp_s;
    out[4] = (uint8_t)(s.dry_s & 0xFF);
    out[5] = (uint8_t)(s.dry_s >> 8);
    out[6] = (s.autostart ? SET_FLAG_AUTOSTART : 0) | (s.advanced ? SET_FLAG_ADVANCED : 0);
    out[7] = (uint8_t)s.fan_drive;
    out[8] = s.fan_max;
}

uint32_t drive_fan_hz(FanDrive drive) {
    return drive == FanDrive::Low ? FAN_PWM_LOW_HZ : FAN_PWM_HZ;
}

float drive_shape(float pct, uint32_t hz, uint32_t min_pulse_us) {
    if (pct <= 0.0f) return 0.0f;
    if (pct >= 100.0f) return 100.0f;
    float edge = (float)min_pulse_us * (float)hz / 10000.0f;
    if (edge <= 0.0f) return pct;
    if (edge >= 50.0f) return pct >= 50.0f ? 100.0f : 0.0f;
    if (pct < edge) return pct * 2.0f >= edge ? edge : 0.0f;
    float room = 100.0f - pct;
    if (room < edge) return room * 2.0f >= edge ? 100.0f - edge : 100.0f;
    return pct;
}
