#include "ui.h"
#include "app_config.h"
#include "cooler.h"
#include "keys.h"
#include "link.h"
#include "remote.h"
#include "settings.h"
#include "store.h"
#include <stdio.h>
#include <string.h>

namespace {

constexpr uint32_t C_BLACK = 0x000000;
constexpr uint32_t C_GRAPHITE = 0x1C2125;
constexpr uint32_t C_RIME = 0x58626A;
constexpr uint32_t C_STEEL = 0x8D979E;
constexpr uint32_t C_FROST = 0xE4EDF2;
constexpr uint32_t C_AMBER = 0xF2A33A;
constexpr uint32_t C_ORANGE = 0xF28C28;

constexpr int32_t kMarginX = 14;
constexpr int32_t kMarginY = 12;
constexpr int32_t kFinHeight = 5;
constexpr int32_t kFinGap = 7;
constexpr int32_t kPlateWidth = 6;
constexpr int32_t kAdvPlateWidth = 4;
constexpr int32_t kAdvPlatePad = 8;
constexpr int32_t kAdvBarHeight = 12;
constexpr int32_t kAdvBarWidth = SCREEN_WIDTH - 2 * kMarginX - kAdvPlateWidth - kAdvPlatePad;

lv_color_t col(uint32_t hex) {
    return lv_color_hex(hex);
}

lv_style_t st_screen;
lv_style_t st_group;
lv_style_t st_status;
lv_style_t st_small;
lv_style_t st_micro;
lv_style_t st_adv_val;
lv_style_t st_numeral;
lv_style_t st_fin;
lv_style_t st_fin_reserved;
lv_style_t st_fin_fill;
lv_style_t st_plate;
lv_style_t st_adv_card;

struct AdvChannelUi {
    lv_obj_t *card;
    lv_obj_t *limit_label;
    lv_obj_t *value_label;
    lv_obj_t *note_label;
    lv_obj_t *target_bar;
    lv_obj_t *actual_bar;
    lv_obj_t *limit_tick;
};

struct AdvChannelView {
    int actual;
    int target;
    uint8_t limit;
    bool caution;
    char value[8];
    char limit_txt[16];
    char note[16];
};

struct View {
    bool valid;
    bool advanced;
    CoolPhase phase;
    uint8_t level;
    uint8_t fill[LEVEL_MAX];
    bool cold;
    bool linked;
    uint32_t status_color;
    uint32_t sub_color;
    char status[16];
    char sub[24];
    char fan[8];
    char tec[8];
    bool fan_caution;
    bool tec_caution;
    AdvChannelView adv_fan;
    AdvChannelView adv_tec;
    char adv_foot[16];
    uint32_t adv_foot_color;
};

struct Ui {
    lv_obj_t *status;
    lv_obj_t *link;
    lv_obj_t *sub;
    lv_obj_t *std_stack;
    lv_obj_t *fins[LEVEL_MAX];
    lv_obj_t *plate;
    lv_obj_t *numeral;
    lv_obj_t *std_foot;
    lv_obj_t *fan_value;
    lv_obj_t *tec_value;
    lv_obj_t *adv_stack;
    AdvChannelUi adv_fan;
    AdvChannelUi adv_tec;
    lv_obj_t *adv_foot;
    lv_obj_t *adv_foot_val;
    View view;
} ui;

void init_styles() {
    lv_style_init(&st_screen);
    lv_style_set_bg_color(&st_screen, col(C_BLACK));
    lv_style_set_bg_opa(&st_screen, LV_OPA_COVER);
    lv_style_set_text_color(&st_screen, col(C_FROST));
    lv_style_set_text_font(&st_screen, &lv_font_montserrat_16);
    lv_style_set_pad_hor(&st_screen, kMarginX);
    lv_style_set_pad_ver(&st_screen, kMarginY);

    lv_style_init(&st_group);
    lv_style_set_width(&st_group, lv_pct(100));
    lv_style_set_height(&st_group, LV_SIZE_CONTENT);

    lv_style_init(&st_status);
    lv_style_set_text_font(&st_status, &lv_font_montserrat_20);

    lv_style_init(&st_small);
    lv_style_set_text_font(&st_small, &lv_font_montserrat_16);
    lv_style_set_text_color(&st_small, col(C_STEEL));

    lv_style_init(&st_micro);
    lv_style_set_text_font(&st_micro, &lv_font_montserrat_14);
    lv_style_set_text_color(&st_micro, col(C_STEEL));

    lv_style_init(&st_adv_val);
    lv_style_set_text_font(&st_adv_val, &lv_font_montserrat_28);
    lv_style_set_text_color(&st_adv_val, col(C_FROST));

    lv_style_init(&st_numeral);
    lv_style_set_text_font(&st_numeral, &lv_font_montserrat_48);

    lv_style_init(&st_fin);
    lv_style_set_width(&st_fin, lv_pct(100));
    lv_style_set_height(&st_fin, kFinHeight);
    lv_style_set_bg_opa(&st_fin, LV_OPA_COVER);
    lv_style_set_bg_color(&st_fin, col(C_GRAPHITE));
    lv_style_set_radius(&st_fin, 0);

    lv_style_init(&st_fin_reserved);
    lv_style_set_bg_color(&st_fin_reserved, col(C_RIME));

    lv_style_init(&st_fin_fill);
    lv_style_set_bg_opa(&st_fin_fill, LV_OPA_COVER);
    lv_style_set_bg_color(&st_fin_fill, col(C_FROST));
    lv_style_set_radius(&st_fin_fill, 0);

    lv_style_init(&st_plate);
    lv_style_set_border_side(&st_plate, LV_BORDER_SIDE_LEFT);
    lv_style_set_border_width(&st_plate, kPlateWidth);
    lv_style_set_border_color(&st_plate, col(C_RIME));
    lv_style_set_border_opa(&st_plate, LV_OPA_COVER);

    lv_style_init(&st_adv_card);
    lv_style_set_border_side(&st_adv_card, LV_BORDER_SIDE_LEFT);
    lv_style_set_border_width(&st_adv_card, kAdvPlateWidth);
    lv_style_set_border_color(&st_adv_card, col(C_RIME));
    lv_style_set_border_opa(&st_adv_card, LV_OPA_COVER);
    lv_style_set_pad_left(&st_adv_card, kAdvPlatePad);
}

lv_obj_t *group(lv_obj_t *parent, lv_flex_flow_t flow, int32_t gap) {
    lv_obj_t *o = lv_obj_create(parent);
    lv_obj_remove_style_all(o);
    lv_obj_add_style(o, &st_group, 0);
    lv_obj_set_scrollable(o, false);
    lv_obj_set_clickable(o, false);
    lv_obj_set_flex_flow(o, flow);
    lv_obj_set_style_pad_gap(o, gap, 0);
    return o;
}

lv_obj_t *label(lv_obj_t *parent, lv_style_t *style, const char *text) {
    lv_obj_t *l = lv_label_create(parent);
    lv_obj_add_style(l, style, 0);
    lv_label_set_long_mode(l, LV_LABEL_LONG_MODE_CLIP);
    lv_label_set_text(l, text);
    return l;
}

lv_obj_t *rect(lv_obj_t *parent, int32_t w, int32_t h, uint32_t hex) {
    lv_obj_t *r = lv_obj_create(parent);
    lv_obj_remove_style_all(r);
    lv_obj_set_scrollable(r, false);
    lv_obj_set_clickable(r, false);
    lv_obj_set_size(r, w, h);
    lv_obj_set_style_bg_opa(r, LV_OPA_COVER, 0);
    lv_obj_set_style_bg_color(r, col(hex), 0);
    lv_obj_set_style_radius(r, 0, 0);
    return r;
}

lv_obj_t *readout(lv_obj_t *parent, const char *name) {
    lv_obj_t *row = group(parent, LV_FLEX_FLOW_ROW, 0);
    lv_obj_set_flex_align(row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
    label(row, &st_small, name);
    lv_obj_t *value = label(row, &st_small, "");
    lv_obj_set_style_text_color(value, col(C_FROST), 0);
    return value;
}

AdvChannelUi build_adv_channel(lv_obj_t *parent, const char *name) {
    AdvChannelUi ch{};
    ch.card = group(parent, LV_FLEX_FLOW_COLUMN, 6);
    lv_obj_add_style(ch.card, &st_adv_card, 0);

    lv_obj_t *hdr = group(ch.card, LV_FLEX_FLOW_ROW, 4);
    lv_obj_set_flex_align(hdr, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
    label(hdr, &st_micro, name);
    ch.limit_label = label(hdr, &st_micro, "");

    lv_obj_t *val_row = group(ch.card, LV_FLEX_FLOW_ROW, 4);
    lv_obj_set_flex_align(val_row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_END, LV_FLEX_ALIGN_END);
    ch.value_label = label(val_row, &st_adv_val, "");
    ch.note_label = label(val_row, &st_micro, "");
    lv_obj_set_style_pad_bottom(ch.note_label, 3, 0);

    lv_obj_t *track = rect(ch.card, kAdvBarWidth, kAdvBarHeight, C_GRAPHITE);
    ch.target_bar = rect(track, 0, kAdvBarHeight, C_RIME);
    lv_obj_align(ch.target_bar, LV_ALIGN_LEFT_MID, 0, 0);
    ch.actual_bar = rect(track, 0, kAdvBarHeight, C_FROST);
    lv_obj_align(ch.actual_bar, LV_ALIGN_LEFT_MID, 0, 0);
    ch.limit_tick = rect(track, 2, kAdvBarHeight, C_STEEL);
    lv_obj_align(ch.limit_tick, LV_ALIGN_LEFT_MID, kAdvBarWidth - 2, 0);

    return ch;
}

void build(lv_obj_t *scr) {
    lv_obj_remove_style_all(scr);
    lv_obj_add_style(scr, &st_screen, 0);
    lv_obj_set_scrollable(scr, false);
    lv_obj_set_flex_flow(scr, LV_FLEX_FLOW_COLUMN);
    lv_obj_set_flex_align(scr, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_START, LV_FLEX_ALIGN_START);

    lv_obj_t *head = group(scr, LV_FLEX_FLOW_COLUMN, 4);
    lv_obj_t *top = group(head, LV_FLEX_FLOW_ROW, 8);
    lv_obj_set_flex_align(top, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
    ui.status = label(top, &st_status, "");
    lv_obj_set_flex_grow(ui.status, 1);
    ui.link = label(top, &st_small, LV_SYMBOL_BLUETOOTH);
    lv_obj_set_hidden(ui.link, true);
    ui.sub = label(head, &st_small, "");
    lv_obj_set_width(ui.sub, lv_pct(100));
    lv_obj_set_height(ui.sub, lv_font_get_line_height(&lv_font_montserrat_16));

    ui.std_stack = group(scr, LV_FLEX_FLOW_COLUMN, 12);
    lv_obj_t *fins = group(ui.std_stack, LV_FLEX_FLOW_COLUMN_REVERSE, kFinGap);
    lv_obj_add_style(fins, &st_plate, 0);
    ui.plate = fins;
    for (int i = 0; i < LEVEL_MAX; i++) {
        lv_obj_t *bar = lv_bar_create(fins);
        lv_obj_remove_style_all(bar);
        lv_obj_add_style(bar, &st_fin, LV_PART_MAIN);
        lv_obj_add_style(bar, &st_fin_reserved, (lv_style_selector_t)LV_PART_MAIN | (lv_style_selector_t)LV_STATE_CHECKED);
        lv_obj_add_style(bar, &st_fin_fill, LV_PART_INDICATOR);
        lv_bar_set_range(bar, 0, 100);
        ui.fins[i] = bar;
    }
    ui.numeral = label(ui.std_stack, &st_numeral, "");

    ui.std_foot = group(scr, LV_FLEX_FLOW_COLUMN, 6);
    ui.fan_value = readout(ui.std_foot, "Fan");
    ui.tec_value = readout(ui.std_foot, "Peltier");

    ui.adv_stack = group(scr, LV_FLEX_FLOW_COLUMN, 18);
    ui.adv_fan = build_adv_channel(ui.adv_stack, "FAN");
    ui.adv_tec = build_adv_channel(ui.adv_stack, "PELTIER");
    lv_obj_set_hidden(ui.adv_stack, true);

    ui.adv_foot = group(scr, LV_FLEX_FLOW_COLUMN, 8);
    rect(ui.adv_foot, lv_pct(100), 1, C_GRAPHITE);
    lv_obj_t *foot_row = group(ui.adv_foot, LV_FLEX_FLOW_ROW, 4);
    lv_obj_set_flex_align(foot_row, LV_FLEX_ALIGN_SPACE_BETWEEN, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
    label(foot_row, &st_micro, "MODE");
    ui.adv_foot_val = label(foot_row, &st_micro, "ADVANCED");
    lv_obj_set_hidden(ui.adv_foot, true);
}

void format_left(char *buf, size_t n, uint32_t ms) {
    uint32_t s = (ms + 999) / 1000;
    if (s < 60) {
        snprintf(buf, n, "%lus", (unsigned long)s);
        return;
    }
    uint32_t m = (s + 59) / 60;
    if (m < 60) snprintf(buf, n, "%lum", (unsigned long)m);
    else if (m % 60 == 0) snprintf(buf, n, "%luh", (unsigned long)(m / 60));
    else snprintf(buf, n, "%luh %lum", (unsigned long)(m / 60), (unsigned long)(m % 60));
}

void format_output(char *buf, size_t n, float pct) {
    int v = (int)(pct + 0.5f);
    if (v <= 0) snprintf(buf, n, "Off");
    else snprintf(buf, n, "%d%%", v);
}

void set_text(lv_obj_t *l, char *cache, size_t n, const char *text) {
    if (strncmp(cache, text, n) == 0) return;
    snprintf(cache, n, "%s", text);
    lv_label_set_text(l, text);
}

void set_value_color(lv_obj_t *l, float pct, bool caution) {
    uint32_t hex = pct > 0.0f ? (caution ? C_ORANGE : C_FROST) : C_STEEL;
    lv_obj_set_style_text_color(l, col(hex), 0);
}

int32_t bar_px(int pct) {
    if (pct <= 0) return 0;
    if (pct >= 100) return kAdvBarWidth;
    return (kAdvBarWidth * pct + 50) / 100;
}

void refresh_adv_channel(AdvChannelUi &ch, AdvChannelView &cv, bool force, float actual_f, uint8_t target, uint8_t limit, uint8_t caution_above) {
    int actual = (int)(actual_f + 0.5f);
    if (actual < 0) actual = 0;
    if (actual > 100) actual = 100;
    bool limit_caution = limit > caution_above;
    bool active_caution = actual > caution_above || target > caution_above;
    bool active = actual > 0 || target > 0;

    char buf[16];
    snprintf(buf, sizeof(buf), "MAX %u%%", (unsigned)limit);
    if (force || strncmp(cv.limit_txt, buf, sizeof(cv.limit_txt)) != 0 || cv.limit != limit) {
        set_text(ch.limit_label, cv.limit_txt, sizeof(cv.limit_txt), buf);
        lv_obj_set_style_text_color(ch.limit_label, col(limit_caution ? C_ORANGE : C_STEEL), 0);
        int32_t tx = (kAdvBarWidth - 2) * limit / 100;
        lv_obj_align(ch.limit_tick, LV_ALIGN_LEFT_MID, tx, 0);
        lv_obj_set_style_bg_color(ch.limit_tick, col(limit_caution ? C_ORANGE : C_STEEL), 0);
        cv.limit = limit;
    }

    format_output(buf, sizeof(buf), actual_f);
    if (force || strncmp(cv.value, buf, sizeof(cv.value)) != 0 || cv.caution != active_caution) {
        set_text(ch.value_label, cv.value, sizeof(cv.value), buf);
        uint32_t vcol = actual > 0 ? (active_caution ? C_ORANGE : C_FROST) : C_STEEL;
        lv_obj_set_style_text_color(ch.value_label, col(vcol), 0);
    }

    if (active_caution) snprintf(buf, sizeof(buf), "CAUTION");
    else if (target > 0 && target != actual) snprintf(buf, sizeof(buf), "SET %u%%", (unsigned)target);
    else buf[0] = '\0';
    if (force || strncmp(cv.note, buf, sizeof(cv.note)) != 0 || cv.caution != active_caution) {
        set_text(ch.note_label, cv.note, sizeof(cv.note), buf);
        lv_obj_set_style_text_color(ch.note_label, col(active_caution ? C_ORANGE : C_STEEL), 0);
    }

    if (force || cv.target != target) {
        cv.target = target;
        lv_obj_set_width(ch.target_bar, bar_px(target));
    }

    if (force || cv.actual != actual || cv.caution != active_caution) {
        cv.actual = actual;
        cv.caution = active_caution;
        lv_obj_set_width(ch.actual_bar, bar_px(actual));
        uint32_t accent = active ? (active_caution ? C_ORANGE : C_FROST) : C_RIME;
        lv_obj_set_style_bg_color(ch.actual_bar, col(active_caution ? C_ORANGE : C_FROST), 0);
        lv_obj_set_style_border_color(ch.card, col(accent), 0);
    }
}

void refresh() {
    const CoolStatus &st = cooler_status();
    const Settings &cfg = cooler_settings();
    View &v = ui.view;
    char buf[24];
    bool mode_changed = !v.valid || v.advanced != cfg.advanced;

    if (mode_changed) {
        v.advanced = cfg.advanced;
        lv_obj_set_hidden(ui.std_stack, cfg.advanced);
        lv_obj_set_hidden(ui.std_foot, cfg.advanced);
        lv_obj_set_hidden(ui.adv_stack, !cfg.advanced);
        lv_obj_set_hidden(ui.adv_foot, !cfg.advanced);
    }

    bool linked = link_peers() > 0;
    if (!v.valid || v.linked != linked) {
        v.linked = linked;
        lv_obj_set_hidden(ui.link, !linked);
    }

    const char *status_txt = "Off";
    uint32_t status_col = C_FROST;
    if (st.phase == CoolPhase::Drying) {
        status_txt = "Drying";
        status_col = C_AMBER;
    } else if (st.phase == CoolPhase::Cooling) {
        if (!cfg.advanced) {
            status_txt = "Cooling";
        } else if (st.fan_target > 0 && st.peltier_target > 0) {
            status_txt = "Manual";
        } else if (st.fan_target > 0) {
            status_txt = "Fan only";
        } else if (st.peltier_target > 0) {
            status_txt = "Peltier";
            status_col = C_ORANGE;
        } else {
            status_txt = "Off";
        }
    }

    if (!v.valid || strncmp(v.status, status_txt, sizeof(v.status)) != 0 || v.status_color != status_col) {
        set_text(ui.status, v.status, sizeof(v.status), status_txt);
        v.status_color = status_col;
        lv_obj_set_style_text_color(ui.status, col(status_col), 0);
    }

    buf[0] = '\0';
    uint32_t sub_col = C_STEEL;
    if (st.phase == CoolPhase::Drying) {
        char t[12];
        format_left(t, sizeof(t), st.dry_left_ms);
        snprintf(buf, sizeof(buf), "Off in %s", t);
    } else if (st.timer_idx != 0) {
        char t[12];
        if (st.phase == CoolPhase::Cooling) {
            format_left(t, sizeof(t), st.timer_left_ms);
            snprintf(buf, sizeof(buf), "Stops in %s", t);
        } else {
            format_left(t, sizeof(t), (uint32_t)cooler_timer_minutes(st.timer_idx) * 60000UL);
            snprintf(buf, sizeof(buf), "Timer %s", t);
        }
    } else if (cfg.advanced) {
        if (st.phase == CoolPhase::Cooling && st.peltier_target > 0 && st.fan_target == 0) {
            snprintf(buf, sizeof(buf), "Fan off");
            sub_col = C_ORANGE;
        } else {
            snprintf(buf, sizeof(buf), "Independent");
        }
    }
    if (!v.valid || strncmp(v.sub, buf, sizeof(v.sub)) != 0 || v.sub_color != sub_col) {
        set_text(ui.sub, v.sub, sizeof(v.sub), buf);
        v.sub_color = sub_col;
        lv_obj_set_style_text_color(ui.sub, col(sub_col), 0);
    }

    if (!cfg.advanced) {
        if (mode_changed || v.phase != st.phase) {
            lv_obj_set_style_text_color(ui.numeral, col(st.phase == CoolPhase::Cooling ? C_FROST : C_STEEL), 0);
        }

        if (mode_changed || v.level != st.level) {
            lv_label_set_text_fmt(ui.numeral, "%u", (unsigned)st.level);
            for (int i = 0; i < LEVEL_MAX; i++) {
                if (i < st.level) lv_obj_add_state(ui.fins[i], LV_STATE_CHECKED);
                else lv_obj_remove_state(ui.fins[i], LV_STATE_CHECKED);
            }
        }

        bool cold = st.peltier > 0.0f;
        if (mode_changed || v.cold != cold) {
            v.cold = cold;
            lv_obj_set_style_border_color(ui.plate, col(cold ? C_FROST : C_RIME), 0);
        }

        float per_fin = (float)cfg.peltier_max / LEVEL_MAX;
        for (int i = 0; i < LEVEL_MAX; i++) {
            float f = (st.peltier - i * per_fin) * (100.0f / per_fin);
            uint8_t fill = f <= 0.0f ? 0 : f >= 100.0f ? 100 : (uint8_t)(f + 0.5f);
            if (mode_changed || v.fill[i] != fill) {
                v.fill[i] = fill;
                lv_bar_set_value(ui.fins[i], fill, LV_ANIM_OFF);
            }
        }

        bool fan_caut = (int)(st.fan + 0.5f) > SET_FAN_CAUTION;
        format_output(buf, sizeof(buf), st.fan);
        if (mode_changed || strncmp(v.fan, buf, sizeof(v.fan)) != 0 || v.fan_caution != fan_caut) {
            v.fan_caution = fan_caut;
            set_value_color(ui.fan_value, st.fan, fan_caut);
        }
        set_text(ui.fan_value, v.fan, sizeof(v.fan), buf);

        bool tec_caut = (int)(st.peltier + 0.5f) > SET_PELTIER_CAUTION;
        format_output(buf, sizeof(buf), st.peltier);
        if (mode_changed || strncmp(v.tec, buf, sizeof(v.tec)) != 0 || v.tec_caution != tec_caut) {
            v.tec_caution = tec_caut;
            set_value_color(ui.tec_value, st.peltier, tec_caut);
        }
        set_text(ui.tec_value, v.tec, sizeof(v.tec), buf);
    } else {
        refresh_adv_channel(ui.adv_fan, v.adv_fan, mode_changed, st.fan, st.fan_target, cfg.fan_max, SET_FAN_CAUTION);
        refresh_adv_channel(ui.adv_tec, v.adv_tec, mode_changed, st.peltier, st.peltier_target, cfg.peltier_max, SET_PELTIER_CAUTION);

        bool any_caution = cfg.fan_max > SET_FAN_CAUTION || cfg.peltier_max > SET_PELTIER_CAUTION ||
                           (st.phase == CoolPhase::Cooling && st.peltier_target > 0 && st.fan_target == 0);
        const char *foot_txt = any_caution ? "CAUTION" : "ADVANCED";
        uint32_t foot_col = any_caution ? C_ORANGE : C_FROST;
        if (mode_changed || strncmp(v.adv_foot, foot_txt, sizeof(v.adv_foot)) != 0 || v.adv_foot_color != foot_col) {
            set_text(ui.adv_foot_val, v.adv_foot, sizeof(v.adv_foot), foot_txt);
            v.adv_foot_color = foot_col;
            lv_obj_set_style_text_color(ui.adv_foot_val, col(foot_col), 0);
        }
    }

    v.phase = st.phase;
    v.level = st.level;
    v.valid = true;
}

void on_key(KeyAction a) {
    switch (a) {
    case KeyAction::Down: cooler_step(-1); break;
    case KeyAction::Up: cooler_step(1); break;
    case KeyAction::Toggle: cooler_toggle(); break;
    case KeyAction::Timer: cooler_cycle_timer(); break;
    }
    cooler_tick(lv_tick_get());
    refresh();
}

void keys_cb(lv_timer_t *t) {
    (void)t;
    keys_poll(lv_tick_get());
}

void control_cb(lv_timer_t *t) {
    (void)t;
    cooler_tick(lv_tick_get());
}

void refresh_cb(lv_timer_t *t) {
    (void)t;
    refresh();
}

struct Saved {
    Settings settings;
    uint8_t level;
    uint8_t seen_level;
    uint32_t level_at;
    uint8_t adv_fan;
    uint8_t adv_peltier;
    uint8_t seen_adv_fan;
    uint8_t seen_adv_peltier;
    uint32_t adv_at;
    bool settings_dirty;
    uint32_t settings_at;
} saved;

void apply_settings(const Settings &next) {
    cooler_configure(next);
    hal_set_fan_drive(next.fan_drive);
    link_set_settings(next);
}

void link_cb(lv_timer_t *t) {
    (void)t;
    RemoteCmd cmd;
    bool applied = false;
    while (link_poll(cmd)) {
        remote_apply(cmd);
        applied = true;
    }
    Settings next;
    if (link_take_settings(next) && !settings_equal(next, cooler_settings())) {
        apply_settings(next);
        saved.settings_dirty = true;
        saved.settings_at = lv_tick_get();
        applied = true;
    }
    if (applied) {
        cooler_tick(lv_tick_get());
        refresh();
    }
    uint8_t state[REMOTE_STATE_LEN];
    remote_state(state);
    link_publish(state, applied);
}

void persist_cb(lv_timer_t *t) {
    (void)t;
    uint32_t now = lv_tick_get();
    uint8_t level = cooler_status().level;
    if (level != saved.seen_level) {
        saved.seen_level = level;
        saved.level_at = now;
    }
    if (saved.seen_level != saved.level && now - saved.level_at >= SAVE_DELAY_MS) {
        store_save_level(saved.seen_level);
        saved.level = saved.seen_level;
    }
    uint8_t af = 0, ap = 0;
    cooler_saved_advanced(af, ap);
    if (af != saved.seen_adv_fan || ap != saved.seen_adv_peltier) {
        saved.seen_adv_fan = af;
        saved.seen_adv_peltier = ap;
        saved.adv_at = now;
    }
    if ((saved.seen_adv_fan != saved.adv_fan || saved.seen_adv_peltier != saved.adv_peltier) &&
        now - saved.adv_at >= SAVE_DELAY_MS) {
        store_save_advanced(saved.seen_adv_fan, saved.seen_adv_peltier);
        saved.adv_fan = saved.seen_adv_fan;
        saved.adv_peltier = saved.seen_adv_peltier;
    }
    if (saved.settings_dirty && now - saved.settings_at >= SAVE_DELAY_MS) {
        saved.settings_dirty = false;
        const Settings &current = cooler_settings();
        if (!settings_equal(current, saved.settings)) {
            store_save_settings(current);
            saved.settings = current;
        }
    }
}

}

void app_start(key_read_fn read_key) {
    Settings settings = settings_defaults();
    uint8_t level = LEVEL_DEFAULT;
    uint8_t adv_fan = 70;
    uint8_t adv_peltier = 60;
    store_load(settings, level, adv_fan, adv_peltier);
    saved = Saved{settings, level, level, 0, adv_fan, adv_peltier, adv_fan, adv_peltier, 0, false, 0};

    init_styles();
    build(lv_screen_active());
    apply_settings(settings);
    cooler_init(settings.autostart, level, adv_fan, adv_peltier);
    keys_init(read_key, on_key);

    cooler_tick(lv_tick_get());
    refresh();
    lv_timer_create(keys_cb, 10, nullptr);
    lv_timer_create(control_cb, 50, nullptr);
    lv_timer_create(refresh_cb, 100, nullptr);
    lv_timer_create(link_cb, 20, nullptr);
    lv_timer_create(persist_cb, 250, nullptr);
}
