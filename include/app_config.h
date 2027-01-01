#pragma once

#define SCREEN_WIDTH 172
#define SCREEN_HEIGHT 320

#define PIN_TFT_SCLK 6
#define PIN_TFT_MOSI 7
#define PIN_TFT_CS 10
#define PIN_TFT_DC 3
#define PIN_TFT_RST 1
#define PIN_TFT_BL -1

#define PIN_FAN_GATE 5
#define PIN_PELTIER_GATE 4
#define PIN_VBAT_SENSE 0

#define PIN_BTN_LEFT -1
#define PIN_BTN_RIGHT -1
#define PIN_BTN_OK 9

#define LEVEL_DEFAULT 7
#define LEVEL_MAX 10

#define FAN_PWM_HZ 25000
#define FAN_PWM_LOW_HZ 100
#define PELTIER_PWM_HZ 5000
#define PWM_RES_BITS 10
#define FAN_MIN_PULSE_US 4
#define PELTIER_MIN_PULSE_US 10

#define FAN_KICK_MS 1000
#define FAN_SPINUP_MS 1500
#define FAN_RAMP_PCT_PER_S 40
#define DRY_RUN_FAN_PCT 60

#define HOLD_MS 700
#define SAVE_DELAY_MS 3000
