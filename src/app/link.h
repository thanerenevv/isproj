#pragma once

#include <stdint.h>
#include "remote.h"
#include "settings.h"

bool link_poll(RemoteCmd &cmd);
void link_publish(const uint8_t *state, bool urgent);
uint8_t link_peers();
void link_set_settings(const Settings &settings);
bool link_take_settings(Settings &settings);
