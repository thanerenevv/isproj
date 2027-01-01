#pragma once

#include <stdint.h>
#include "settings.h"

void store_load(Settings &settings, uint8_t &level, uint8_t &adv_fan, uint8_t &adv_peltier);
void store_save_settings(const Settings &settings);
void store_save_level(uint8_t level);
void store_save_advanced(uint8_t fan_target, uint8_t peltier_target);
