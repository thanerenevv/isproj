#include <Preferences.h>
#include "app_config.h"
#include "store.h"

namespace {

constexpr const char *kSpace = "cooler";
constexpr const char *kSettingsKey = "settings";
constexpr const char *kLevelKey = "level";
constexpr const char *kAdvFanKey = "adv_fan";
constexpr const char *kAdvPelKey = "adv_pel";

}

void store_load(Settings &settings, uint8_t &level, uint8_t &adv_fan, uint8_t &adv_peltier) {
    Preferences prefs;
    if (!prefs.begin(kSpace, false)) return;
    if (prefs.isKey(kSettingsKey)) {
        size_t len = prefs.getBytesLength(kSettingsKey);
        if (len == SETTINGS_LEN) {
            uint8_t buf[SETTINGS_LEN] = {};
            if (prefs.getBytes(kSettingsKey, buf, sizeof(buf)) == SETTINGS_LEN) {
                Settings loaded;
                if (settings_decode(buf, sizeof(buf), loaded)) settings = loaded;
            }
        } else if (len == SETTINGS_V1_LEN) {
            uint8_t buf[SETTINGS_V1_LEN] = {};
            if (prefs.getBytes(kSettingsKey, buf, sizeof(buf)) == SETTINGS_V1_LEN) {
                Settings loaded;
                if (settings_decode_legacy(buf, sizeof(buf), loaded)) settings = loaded;
            }
        }
    }
    uint8_t stored = prefs.isKey(kLevelKey) ? prefs.getUChar(kLevelKey, 0) : 0;
    if (stored >= 1 && stored <= LEVEL_MAX) level = stored;
    if (prefs.isKey(kAdvFanKey)) {
        uint8_t v = prefs.getUChar(kAdvFanKey, adv_fan);
        if (v <= 100) adv_fan = v;
    }
    if (prefs.isKey(kAdvPelKey)) {
        uint8_t v = prefs.getUChar(kAdvPelKey, adv_peltier);
        if (v <= 100) adv_peltier = v;
    }
    prefs.end();
}

void store_save_settings(const Settings &settings) {
    uint8_t buf[SETTINGS_LEN];
    settings_encode(settings, buf);
    Preferences prefs;
    if (!prefs.begin(kSpace, false)) return;
    prefs.putBytes(kSettingsKey, buf, sizeof(buf));
    prefs.end();
}

void store_save_level(uint8_t level) {
    Preferences prefs;
    if (!prefs.begin(kSpace, false)) return;
    prefs.putUChar(kLevelKey, level);
    prefs.end();
}

void store_save_advanced(uint8_t fan_target, uint8_t peltier_target) {
    Preferences prefs;
    if (!prefs.begin(kSpace, false)) return;
    prefs.putUChar(kAdvFanKey, fan_target);
    prefs.putUChar(kAdvPelKey, peltier_target);
    prefs.end();
}
