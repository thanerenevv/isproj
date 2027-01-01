#include <Arduino.h>
#include <driver/gpio.h>
#include <lvgl.h>
#include "app_config.h"
#include "ble_link.h"
#include "cooler.h"
#include "keys.h"
#include "lgfx_panel.h"
#include "ui.h"

#if ESP_ARDUINO_VERSION_MAJOR < 3
#error "This project needs arduino-esp32 3.x or newer (ledcAttachChannel / pin-based ledcWrite)."
#endif

namespace {

LGFX gfx;

constexpr uint32_t kBufLines = 40;
constexpr uint8_t kChanFan = 0;
constexpr uint8_t kChanPeltier = 2;
constexpr uint32_t kDutyFull = 1u << PWM_RES_BITS;

alignas(LV_DRAW_BUF_ALIGN) uint8_t draw_buf[SCREEN_WIDTH * kBufLines * 2];

bool pwm_ready = false;
uint32_t fan_hz = FAN_PWM_HZ;
uint32_t last_fan_duty = UINT32_MAX;
uint32_t last_tec_duty = UINT32_MAX;

uint32_t tick_cb() {
    return millis();
}

void flush_cb(lv_display_t *disp, const lv_area_t *area, uint8_t *px_map) {
    uint32_t w = lv_area_get_width(area);
    uint32_t h = lv_area_get_height(area);
    gfx.startWrite();
    gfx.setAddrWindow(area->x1, area->y1, w, h);
    gfx.writePixels((lgfx::rgb565_t *)px_map, w * h);
    gfx.endWrite();
    lv_display_flush_ready(disp);
}

bool pressed(int pin) {
    return pin >= 0 && digitalRead(pin) == LOW;
}

bool read_key(KeyId id) {
    switch (id) {
    case KEY_LEFT: return pressed(PIN_BTN_LEFT);
    case KEY_RIGHT: return pressed(PIN_BTN_RIGHT);
    default: return pressed(PIN_BTN_OK);
    }
}

void key_pin(int pin) {
    if (pin >= 0) pinMode(pin, INPUT_PULLUP);
}

uint32_t duty(float pct) {
    if (pct <= 0.0f) return 0;
    if (pct >= 100.0f) return kDutyFull;
    return (uint32_t)(pct * kDutyFull / 100.0f + 0.5f);
}

void outputs_off() {
    pinMode(PIN_FAN_GATE, OUTPUT);
    pinMode(PIN_PELTIER_GATE, OUTPUT);
    digitalWrite(PIN_FAN_GATE, LOW);
    digitalWrite(PIN_PELTIER_GATE, LOW);
}

bool pwm_begin() {
    bool ok = ledcAttachChannel(PIN_FAN_GATE, fan_hz, PWM_RES_BITS, kChanFan);
    ok = ledcAttachChannel(PIN_PELTIER_GATE, PELTIER_PWM_HZ, PWM_RES_BITS, kChanPeltier) && ok;
    if (!ok) {
        ledcDetach(PIN_FAN_GATE);
        ledcDetach(PIN_PELTIER_GATE);
        outputs_off();
        return false;
    }
    ledcWrite(PIN_FAN_GATE, 0);
    ledcWrite(PIN_PELTIER_GATE, 0);
    gpio_set_drive_capability((gpio_num_t)PIN_FAN_GATE, GPIO_DRIVE_CAP_3);
    gpio_set_drive_capability((gpio_num_t)PIN_PELTIER_GATE, GPIO_DRIVE_CAP_3);
    return true;
}

}

void hal_set_fan_drive(FanDrive drive) {
    uint32_t hz = drive_fan_hz(drive);
    if (hz == fan_hz || !pwm_ready) return;
    ledcWrite(PIN_FAN_GATE, 0);
    if (ledcChangeFrequency(PIN_FAN_GATE, hz, PWM_RES_BITS) == 0) {
        ledcChangeFrequency(PIN_FAN_GATE, fan_hz, PWM_RES_BITS);
    } else {
        fan_hz = hz;
    }
    last_fan_duty = UINT32_MAX;
}

void hal_set_outputs(float fan_pct, float peltier_pct) {
    if (!pwm_ready) return;
    uint32_t fan = duty(drive_shape(fan_pct, fan_hz, FAN_MIN_PULSE_US));
    uint32_t tec = duty(drive_shape(peltier_pct, PELTIER_PWM_HZ, PELTIER_MIN_PULSE_US));
    if (fan != last_fan_duty) {
        ledcWrite(PIN_FAN_GATE, fan);
        last_fan_duty = fan;
    }
    if (tec != last_tec_duty) {
        ledcWrite(PIN_PELTIER_GATE, tec);
        last_tec_duty = tec;
    }
}

void setup() {
    outputs_off();
    pwm_ready = pwm_begin();

    if (PIN_VBAT_SENSE >= 0) pinMode(PIN_VBAT_SENSE, INPUT);
    key_pin(PIN_BTN_LEFT);
    key_pin(PIN_BTN_RIGHT);
    key_pin(PIN_BTN_OK);

    gfx.init();
    gfx.setRotation(2);
    gfx.setBrightness(255);
    gfx.fillScreen(TFT_BLACK);

    lv_init();
    lv_tick_set_cb(tick_cb);

    lv_display_t *disp = lv_display_create(SCREEN_WIDTH, SCREEN_HEIGHT);
    lv_display_set_color_format(disp, LV_COLOR_FORMAT_RGB565);
    lv_display_set_flush_cb(disp, flush_cb);
    lv_display_set_buffers(disp, draw_buf, nullptr, sizeof(draw_buf), LV_DISPLAY_RENDER_MODE_PARTIAL);

    app_start(read_key);
    link_begin();
    enableLoopWDT();
}

void loop() {
    uint32_t wait = lv_timer_handler();
    if (wait > 5) wait = 5;
    delay(wait);
}
