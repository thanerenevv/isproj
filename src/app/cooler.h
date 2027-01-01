#pragma once

#include <stdint.h>
#include "settings.h"

enum class CoolPhase : uint8_t { Off, Cooling, Drying };

struct CoolStatus {
    CoolPhase phase;
    uint8_t level;
    float fan;
    float peltier;
    uint8_t fan_target;
    uint8_t peltier_target;
    uint8_t timer_idx;
    uint32_t timer_left_ms;
    uint32_t dry_left_ms;
};

void cooler_configure(const Settings &settings);
void cooler_init(bool start, uint8_t level, uint8_t adv_fan, uint8_t adv_peltier);
void cooler_tick(uint32_t now_ms);
void cooler_toggle();
void cooler_step(int8_t delta);
void cooler_cycle_timer();
void cooler_set_running(bool on);
void cooler_set_level(uint8_t level);
void cooler_set_fan(uint8_t pct);
void cooler_set_peltier(uint8_t pct);
void cooler_set_timer(uint8_t idx);
void cooler_saved_advanced(uint8_t &fan, uint8_t &peltier);
uint8_t cooler_timer_count();
uint16_t cooler_timer_minutes(uint8_t idx);
const CoolStatus &cooler_status();
const Settings &cooler_settings();

void hal_set_outputs(float fan_pct, float peltier_pct);
void hal_set_fan_drive(FanDrive drive);
