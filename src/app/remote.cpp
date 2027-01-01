#include "remote.h"
#include "app_config.h"
#include "cooler.h"

namespace {

uint8_t percent(float v) {
    if (v <= 0.0f) return 0;
    if (v >= 100.0f) return 100;
    return (uint8_t)(v + 0.5f);
}

uint32_t seconds_up(uint32_t ms) {
    return ms / 1000 + (ms % 1000 != 0 ? 1 : 0);
}

void put16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)(v >> 8);
}

void put32(uint8_t *p, uint32_t v) {
    for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i));
}

}

bool remote_parse(const uint8_t *data, size_t len, RemoteCmd &out) {
    if (!data || len != REMOTE_CMD_LEN) return false;
    uint8_t arg = data[2];
    switch (data[0]) {
    case (uint8_t)RemoteOp::Power:
        if (arg > 1) return false;
        break;
    case (uint8_t)RemoteOp::Level:
        if (arg < 1 || arg > LEVEL_MAX) return false;
        break;
    case (uint8_t)RemoteOp::Timer:
        if (arg >= cooler_timer_count()) return false;
        break;
    case (uint8_t)RemoteOp::Fan:
    case (uint8_t)RemoteOp::Peltier:
        if (arg > 100) return false;
        break;
    default:
        return false;
    }
    out = RemoteCmd{(RemoteOp)data[0], data[1], arg};
    return true;
}

size_t remote_info(uint8_t *out, size_t cap) {
    uint8_t n = cooler_timer_count();
    size_t len = 3 + 2 * (size_t)n;
    if (!out || cap < len) return 0;
    out[0] = REMOTE_VERSION;
    out[1] = LEVEL_MAX;
    out[2] = n;
    for (uint8_t i = 0; i < n; i++) put16(out + 3 + 2 * i, cooler_timer_minutes(i));
    return len;
}

void remote_state(uint8_t *out) {
    const CoolStatus &s = cooler_status();
    uint32_t timer_s = (s.phase == CoolPhase::Cooling && s.timer_idx != 0) ? seconds_up(s.timer_left_ms) : 0;
    uint32_t dry_s = s.phase == CoolPhase::Drying ? seconds_up(s.dry_left_ms) : 0;
    if (dry_s > 0xFFFF) dry_s = 0xFFFF;
    out[0] = REMOTE_VERSION;
    out[1] = 0;
    out[2] = (uint8_t)s.phase;
    out[3] = s.level;
    out[4] = percent(s.fan);
    out[5] = percent(s.peltier);
    out[6] = s.timer_idx;
    out[7] = cooler_settings().advanced ? 1 : 0;
    put32(out + 8, timer_s);
    put16(out + 12, (uint16_t)dry_s);
    out[14] = s.fan_target;
    out[15] = s.peltier_target;
}

void remote_apply(const RemoteCmd &cmd) {
    switch (cmd.op) {
    case RemoteOp::Power: cooler_set_running(cmd.arg != 0); break;
    case RemoteOp::Level: cooler_set_level(cmd.arg); break;
    case RemoteOp::Timer: cooler_set_timer(cmd.arg); break;
    case RemoteOp::Fan: cooler_set_fan(cmd.arg); break;
    case RemoteOp::Peltier: cooler_set_peltier(cmd.arg); break;
    }
}

bool remote_name_valid(const uint8_t *data, size_t len) {
    if (!data || len < 1 || len > REMOTE_NAME_MAX) return false;
    if (data[0] == ' ' || data[len - 1] == ' ') return false;
    size_t i = 0;
    while (i < len) {
        uint8_t c = data[i];
        if (c < 0x80) {
            if (c < 0x20 || c == 0x7F) return false;
            i++;
            continue;
        }
        size_t n;
        uint32_t cp;
        if ((c & 0xE0) == 0xC0) {
            n = 2;
            cp = c & 0x1F;
        } else if ((c & 0xF0) == 0xE0) {
            n = 3;
            cp = c & 0x0F;
        } else if ((c & 0xF8) == 0xF0) {
            n = 4;
            cp = c & 0x07;
        } else {
            return false;
        }
        if (i + n > len) return false;
        for (size_t k = 1; k < n; k++) {
            uint8_t cc = data[i + k];
            if ((cc & 0xC0) != 0x80) return false;
            cp = (cp << 6) | (cc & 0x3F);
        }
        if ((n == 2 && cp < 0x80) || (n == 3 && cp < 0x800) || (n == 4 && cp < 0x10000)) return false;
        if (cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF) || (cp >= 0x80 && cp <= 0x9F)) return false;
        if (cp == 0x2028 || cp == 0x2029 || cp == 0xFEFF) return false;
        i += n;
    }
    return true;
}
