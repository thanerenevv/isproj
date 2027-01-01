#pragma once

#include <stddef.h>
#include <stdint.h>

constexpr uint8_t REMOTE_VERSION = 1;
constexpr size_t REMOTE_STATE_LEN = 16;
constexpr size_t REMOTE_CMD_LEN = 3;
constexpr size_t REMOTE_INFO_MAX = 32;
constexpr size_t REMOTE_NAME_MAX = 24;

enum class RemoteOp : uint8_t { Power = 1, Level = 2, Timer = 3, Fan = 4, Peltier = 5 };

struct RemoteCmd {
    RemoteOp op;
    uint8_t seq;
    uint8_t arg;
};

bool remote_parse(const uint8_t *data, size_t len, RemoteCmd &out);
size_t remote_info(uint8_t *out, size_t cap);
void remote_state(uint8_t *out);
void remote_apply(const RemoteCmd &cmd);
bool remote_name_valid(const uint8_t *data, size_t len);
