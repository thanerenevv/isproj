#include "keys.h"
#include "app_config.h"

namespace {

constexpr uint32_t kDebounceMs = 20;
constexpr uint32_t kRepeatDelayMs = 450;
constexpr uint32_t kRepeatRateMs = 180;

struct KeyState {
    bool raw;
    bool stable;
    bool fired;
    uint32_t changed_at;
    uint32_t pressed_at;
    uint32_t next_repeat;
};

key_read_fn reader = nullptr;
key_action_fn handler = nullptr;
KeyState keys[KEY_COUNT];

bool debounce(KeyState &k, bool raw, uint32_t now) {
    if (raw != k.raw) {
        k.raw = raw;
        k.changed_at = now;
    }
    if (k.stable != k.raw && now - k.changed_at >= kDebounceMs) {
        k.stable = k.raw;
        return true;
    }
    return false;
}

void emit(KeyAction a) {
    if (handler) handler(a);
}

void poll_step(KeyId id, KeyAction action, uint32_t now) {
    KeyState &k = keys[id];
    bool edge = debounce(k, reader(id), now);
    if (!k.stable) return;
    if (edge) {
        k.next_repeat = now + kRepeatDelayMs;
        emit(action);
    } else if ((int32_t)(now - k.next_repeat) >= 0) {
        k.next_repeat = now + kRepeatRateMs;
        emit(action);
    }
}

void poll_ok(uint32_t now) {
    KeyState &k = keys[KEY_OK];
    bool edge = debounce(k, reader(KEY_OK), now);
    if (edge && k.stable) {
        k.pressed_at = now;
        k.fired = false;
        return;
    }
    if (edge && !k.stable) {
        if (!k.fired) emit(KeyAction::Toggle);
        return;
    }
    if (k.stable && !k.fired && now - k.pressed_at >= HOLD_MS) {
        k.fired = true;
        emit(KeyAction::Timer);
    }
}

}

void keys_init(key_read_fn read, key_action_fn on_action) {
    reader = read;
    handler = on_action;
    for (auto &k : keys) k = KeyState{false, false, true, 0, 0, 0};
}

void keys_poll(uint32_t now_ms) {
    if (!reader) return;
    poll_step(KEY_LEFT, KeyAction::Down, now_ms);
    poll_step(KEY_RIGHT, KeyAction::Up, now_ms);
    poll_ok(now_ms);
}
