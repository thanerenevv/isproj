#pragma once

#include <stdint.h>

enum KeyId : uint8_t { KEY_LEFT = 0, KEY_RIGHT = 1, KEY_OK = 2, KEY_COUNT = 3 };
enum class KeyAction : uint8_t { Down, Up, Toggle, Timer };

typedef bool (*key_read_fn)(KeyId key);
typedef void (*key_action_fn)(KeyAction action);

void keys_init(key_read_fn read, key_action_fn on_action);
void keys_poll(uint32_t now_ms);
