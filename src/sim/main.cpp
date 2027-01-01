#include <SDL.h>
#include <lvgl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "app_config.h"
#include "cooler.h"
#include "keys.h"
#include "link.h"
#include "store.h"
#include "ui.h"

namespace {

struct Press {
    KeyId key;
    uint32_t from;
    uint32_t to;
};

constexpr size_t kMaxPresses = 256;

const char *shot_path = nullptr;
bool linked = false;
bool advanced_flag = false;
int sim_adv_fan = -1;
int sim_adv_peltier = -1;
int sim_fan_max = 0;
uint32_t settle_ms = 1500;
uint32_t script_start = 0;
uint32_t script_len = 0;
Press presses[kMaxPresses];
size_t press_count = 0;
int last_fan = -1;
int last_tec = -1;
int cap = 0;

uint32_t tick_cb() {
    return SDL_GetTicks();
}

void parse_script(const char *s) {
    uint32_t t = 0;
    for (; *s && press_count < kMaxPresses; s++) {
        switch (*s) {
        case 'l': presses[press_count++] = Press{KEY_LEFT, t, t + 80}; t += 220; break;
        case 'r': presses[press_count++] = Press{KEY_RIGHT, t, t + 80}; t += 220; break;
        case 'o': presses[press_count++] = Press{KEY_OK, t, t + 80}; t += 220; break;
        case 'h': presses[press_count++] = Press{KEY_OK, t, t + HOLD_MS + 200}; t += HOLD_MS + 400; break;
        case 'w': t += 1000; break;
        default: break;
        }
    }
    script_len = t;
}

bool script_key(KeyId id) {
    uint32_t t = lv_tick_get() - script_start;
    for (size_t i = 0; i < press_count; i++) {
        if (presses[i].key == id && t >= presses[i].from && t < presses[i].to) return true;
    }
    return false;
}

bool read_key(KeyId id) {
    const Uint8 *ks = SDL_GetKeyboardState(nullptr);
    switch (id) {
    case KEY_LEFT: return ks[SDL_SCANCODE_LEFT] || ks[SDL_SCANCODE_DOWN] || script_key(id);
    case KEY_RIGHT: return ks[SDL_SCANCODE_RIGHT] || ks[SDL_SCANCODE_UP] || script_key(id);
    default: return ks[SDL_SCANCODE_RETURN] || ks[SDL_SCANCODE_SPACE] || script_key(id);
    }
}

bool save_bmp(const char *path) {
    lv_draw_buf_t *snap = lv_snapshot_take(lv_screen_active(), LV_COLOR_FORMAT_RGB565);
    if (!snap) return false;
    uint32_t w = snap->header.w;
    uint32_t h = snap->header.h;
    SDL_Surface *surf = SDL_CreateRGBSurfaceWithFormat(0, w, h, 32, SDL_PIXELFORMAT_ARGB8888);
    bool ok = surf != nullptr;
    for (uint32_t y = 0; ok && y < h; y++) {
        const uint16_t *src = (const uint16_t *)(snap->data + y * snap->header.stride);
        uint32_t *dst = (uint32_t *)((uint8_t *)surf->pixels + y * surf->pitch);
        for (uint32_t x = 0; x < w; x++) {
            uint16_t p = src[x];
            uint32_t r = ((p >> 11) & 0x1F) * 255 / 31;
            uint32_t g = ((p >> 5) & 0x3F) * 255 / 63;
            uint32_t b = (p & 0x1F) * 255 / 31;
            dst[x] = 0xFF000000u | (r << 16) | (g << 8) | b;
        }
    }
    if (ok) ok = SDL_SaveBMP(surf, path) == 0;
    if (surf) SDL_FreeSurface(surf);
    lv_draw_buf_destroy(snap);
    return ok;
}

}

void hal_set_outputs(float fan_pct, float peltier_pct) {
    int fan = (int)(fan_pct + 0.5f);
    int tec = (int)(peltier_pct + 0.5f);
    if (fan == last_fan && tec == last_tec) return;
    last_fan = fan;
    last_tec = tec;
    if (!shot_path) printf("fan %3d%%  peltier %3d%%\n", fan, tec);
}

bool link_poll(RemoteCmd &cmd) {
    (void)cmd;
    return false;
}

void link_publish(const uint8_t *state, bool urgent) {
    (void)state;
    (void)urgent;
}

uint8_t link_peers() {
    return linked ? 1 : 0;
}

void link_set_settings(const Settings &settings) {
    (void)settings;
}

bool link_take_settings(Settings &settings) {
    (void)settings;
    return false;
}

void hal_set_fan_drive(FanDrive drive) {
    if (!shot_path) printf("fan pwm %u Hz\n", (unsigned)drive_fan_hz(drive));
}

void store_load(Settings &settings, uint8_t &level, uint8_t &adv_fan, uint8_t &adv_peltier) {
    (void)level;
    if (cap >= SET_PELTIER_MAX_LO && cap <= SET_PELTIER_MAX_HI) settings.peltier_max = (uint8_t)cap;
    if (sim_fan_max >= SET_FAN_MAX_LO && sim_fan_max <= SET_FAN_MAX_HI) {
        settings.fan_max = (uint8_t)sim_fan_max;
        if (settings.fan_min > settings.fan_max) settings.fan_min = settings.fan_max;
    }
    if (advanced_flag) settings.advanced = true;
    if (sim_adv_fan >= 0 && sim_adv_fan <= 100) adv_fan = (uint8_t)sim_adv_fan;
    if (sim_adv_peltier >= 0 && sim_adv_peltier <= 100) adv_peltier = (uint8_t)sim_adv_peltier;
}

void store_save_settings(const Settings &settings) {
    (void)settings;
}

void store_save_level(uint8_t level) {
    if (!shot_path) printf("saved level %u\n", (unsigned)level);
}

void store_save_advanced(uint8_t fan_target, uint8_t peltier_target) {
    if (!shot_path) printf("saved adv fan %u%% peltier %u%%\n", (unsigned)fan_target, (unsigned)peltier_target);
}

int main(int argc, char **argv) {
    const char *script = "";
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--shot") && i + 1 < argc) shot_path = argv[++i];
        else if (!strcmp(argv[i], "--keys") && i + 1 < argc) script = argv[++i];
        else if (!strcmp(argv[i], "--settle") && i + 1 < argc) settle_ms = (uint32_t)atoi(argv[++i]);
        else if (!strcmp(argv[i], "--linked")) linked = true;
        else if (!strcmp(argv[i], "--advanced")) advanced_flag = true;
        else if (!strcmp(argv[i], "--fan") && i + 1 < argc) sim_adv_fan = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--peltier") && i + 1 < argc) sim_adv_peltier = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--fan-max") && i + 1 < argc) sim_fan_max = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--cap") && i + 1 < argc) cap = atoi(argv[++i]);
    }
    parse_script(script);

    lv_init();
    lv_tick_set_cb(tick_cb);

    lv_display_t *disp = lv_sdl_window_create(SCREEN_WIDTH, SCREEN_HEIGHT);
    lv_sdl_window_set_zoom(disp, 2);
    lv_sdl_window_set_title(disp, "Cooler  (left/right: level, enter: start/stop, hold enter: timer)");

    app_start(read_key);
    script_start = lv_tick_get();
    uint32_t done_at = script_start + script_len + settle_ms;

    while (true) {
        uint32_t wait = lv_timer_handler();
        if (shot_path && (int32_t)(lv_tick_get() - done_at) >= 0) {
            bool ok = save_bmp(shot_path);
            printf("%s %s\n", ok ? "saved" : "failed", shot_path);
            return ok ? 0 : 1;
        }
        if (wait > 10) wait = 10;
        SDL_Delay(wait);
    }
}
