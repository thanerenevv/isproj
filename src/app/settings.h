#pragma once

#include <stddef.h>
#include <stdint.h>

enum class FanDrive : uint8_t { Quiet = 0, Low = 1 };

struct Settings {
    uint8_t fan_min;
    uint8_t fan_max;
    uint8_t peltier_max;
    uint8_t ramp_s;
    uint16_t dry_s;
    bool autostart;
    bool advanced;
    FanDrive fan_drive;
};

constexpr uint8_t SETTINGS_VERSION = 2;
constexpr size_t SETTINGS_LEN = 9;
constexpr uint8_t SETTINGS_V1_VERSION = 1;
constexpr size_t SETTINGS_V1_LEN = 8;

constexpr uint8_t SET_FAN_MIN_LO = 20;
constexpr uint8_t SET_FAN_MIN_HI = 80;
constexpr uint8_t SET_FAN_MAX_LO = 20;
constexpr uint8_t SET_FAN_MAX_HI = 100;
constexpr uint8_t SET_PELTIER_MAX_LO = 20;
constexpr uint8_t SET_PELTIER_MAX_HI = 100;
constexpr uint8_t SET_FAN_CAUTION = 90;
constexpr uint8_t SET_PELTIER_CAUTION = 80;
constexpr uint8_t SET_RAMP_LO = 5;
constexpr uint8_t SET_RAMP_HI = 60;
constexpr uint16_t SET_DRY_HI = 600;

constexpr uint8_t SET_FLAG_AUTOSTART = 0x01;
constexpr uint8_t SET_FLAG_ADVANCED = 0x02;

Settings settings_defaults();
bool settings_valid(const Settings &s);
bool settings_equal(const Settings &a, const Settings &b);
bool settings_decode(const uint8_t *data, size_t len, Settings &out);
bool settings_decode_legacy(const uint8_t *data, size_t len, Settings &out);
void settings_encode(const Settings &s, uint8_t *out);

uint32_t drive_fan_hz(FanDrive drive);
float drive_shape(float pct, uint32_t hz, uint32_t min_pulse_us);
