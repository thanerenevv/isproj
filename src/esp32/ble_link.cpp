#include <Arduino.h>
#include <Preferences.h>
#include <esp32-hal-alloc-ble-mem.h>
#include <esp_mac.h>
#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>
#include <host/ble_hs.h>
#include <host/util/util.h>
#include <nimble/nimble_port.h>
#include <nimble/nimble_port_freertos.h>
#include <services/gap/ble_svc_gap.h>
#include <services/gatt/ble_svc_gatt.h>
#include <stdio.h>
#include <string.h>
#include "ble_link.h"
#include "link.h"

extern "C" void ble_store_config_init(void);

namespace {

constexpr ble_uuid128_t cooler_uuid(uint8_t n) {
    return ble_uuid128_t{{BLE_UUID_TYPE_128}, {0xC7, 0xB7, 0x2A, 0x2C, 0x35, 0x93, 0xDC, 0xB6, 0xA9, 0x42, 0x73, 0xC4, n, 0x00, 0x5D, 0x24}};
}

const ble_uuid128_t kServiceUuid = cooler_uuid(0x01);
const ble_uuid128_t kInfoUuid = cooler_uuid(0x02);
const ble_uuid128_t kStateUuid = cooler_uuid(0x03);
const ble_uuid128_t kCommandUuid = cooler_uuid(0x04);
const ble_uuid128_t kNameUuid = cooler_uuid(0x05);
const ble_uuid128_t kSettingsUuid = cooler_uuid(0x06);

constexpr uint8_t kAdvInstance = 0;
constexpr uint32_t kAdvInterval = 244;
constexpr int kMaxPeers = CONFIG_BT_NIMBLE_MAX_CONNECTIONS;
constexpr uint32_t kMinGapMs = 100;
constexpr uint32_t kAuditMs = 1000;
constexpr uint32_t kAdvRetryMs = 500;
constexpr UBaseType_t kInboxDepth = 8;

struct Peer {
    bool used;
    bool subscribed;
    bool fresh;
    uint16_t handle;
    uint32_t gen;
    uint8_t ack;
};

struct Incoming {
    uint16_t handle;
    RemoteCmd cmd;
};

struct Sent {
    uint32_t gen;
    bool valid;
    uint32_t at;
    uint8_t data[REMOTE_STATE_LEN];
};

struct Ack {
    uint32_t gen;
    bool set;
    uint8_t seq;
};

portMUX_TYPE lock = portMUX_INITIALIZER_UNLOCKED;
Peer peers[kMaxPeers];
uint32_t next_gen = 1;
uint8_t latest[REMOTE_STATE_LEN];

volatile bool started = false;
volatile bool synced = false;
volatile bool adv_wanted = true;
uint8_t own_addr_type = BLE_OWN_ADDR_PUBLIC;
QueueHandle_t inbox = nullptr;
uint16_t state_handle = 0;
uint16_t name_handle = 0;
uint16_t settings_handle = 0;
volatile bool name_dirty = false;
volatile bool settings_dirty = false;
uint8_t settings_now[SETTINGS_LEN];
Settings settings_wanted;
bool settings_waiting = false;

uint8_t info[REMOTE_INFO_MAX];
uint16_t info_len = 0;
char name[REMOTE_NAME_MAX + 1];
char fallback[16];
uint8_t adv_data[31];
uint8_t adv_len = 0;
uint8_t rsp_data[31];
uint8_t rsp_len = 0;

Sent sent[kMaxPeers];
Ack acks[kMaxPeers];
uint32_t last_audit = 0;
uint32_t adv_retry_at = 0;

int slot_of(uint16_t handle) {
    for (int i = 0; i < kMaxPeers; i++) {
        if (peers[i].used && peers[i].handle == handle) return i;
    }
    return -1;
}

int slot_for(uint16_t handle) {
    int i = slot_of(handle);
    if (i >= 0) return i;
    for (i = 0; i < kMaxPeers; i++) {
        if (!peers[i].used) {
            peers[i] = Peer{true, false, false, handle, next_gen++, 0};
            return i;
        }
    }
    return -1;
}

void peer_add(uint16_t handle) {
    portENTER_CRITICAL(&lock);
    slot_for(handle);
    portEXIT_CRITICAL(&lock);
}

void peer_remove(uint16_t handle) {
    portENTER_CRITICAL(&lock);
    int i = slot_of(handle);
    if (i >= 0) peers[i].used = false;
    portEXIT_CRITICAL(&lock);
}

void peer_subscribe(uint16_t handle, bool on) {
    portENTER_CRITICAL(&lock);
    int i = on ? slot_for(handle) : slot_of(handle);
    if (i >= 0) {
        peers[i].subscribed = on;
        peers[i].fresh = on;
    }
    portEXIT_CRITICAL(&lock);
}

uint8_t peer_count() {
    uint8_t n = 0;
    portENTER_CRITICAL(&lock);
    for (const Peer &p : peers) n += p.used ? 1 : 0;
    portEXIT_CRITICAL(&lock);
    return n;
}

int info_access(uint16_t conn, uint16_t attr, ble_gatt_access_ctxt *ctxt, void *arg) {
    (void)conn;
    (void)attr;
    (void)arg;
    if (ctxt->op != BLE_GATT_ACCESS_OP_READ_CHR) return BLE_ATT_ERR_UNLIKELY;
    return os_mbuf_append(ctxt->om, info, info_len) == 0 ? 0 : BLE_ATT_ERR_INSUFFICIENT_RES;
}

int state_access(uint16_t conn, uint16_t attr, ble_gatt_access_ctxt *ctxt, void *arg) {
    (void)attr;
    (void)arg;
    if (ctxt->op != BLE_GATT_ACCESS_OP_READ_CHR) return BLE_ATT_ERR_UNLIKELY;
    uint8_t buf[REMOTE_STATE_LEN];
    portENTER_CRITICAL(&lock);
    memcpy(buf, latest, sizeof(buf));
    int i = slot_of(conn);
    buf[1] = i >= 0 ? peers[i].ack : 0;
    portEXIT_CRITICAL(&lock);
    return os_mbuf_append(ctxt->om, buf, sizeof(buf)) == 0 ? 0 : BLE_ATT_ERR_INSUFFICIENT_RES;
}

int command_access(uint16_t conn, uint16_t attr, ble_gatt_access_ctxt *ctxt, void *arg) {
    (void)attr;
    (void)arg;
    if (ctxt->op != BLE_GATT_ACCESS_OP_WRITE_CHR) return BLE_ATT_ERR_UNLIKELY;
    if (OS_MBUF_PKTLEN(ctxt->om) != REMOTE_CMD_LEN) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
    uint8_t buf[REMOTE_CMD_LEN];
    uint16_t len = 0;
    if (ble_hs_mbuf_to_flat(ctxt->om, buf, sizeof(buf), &len) != 0 || len != REMOTE_CMD_LEN) {
        return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
    }
    Incoming in{conn, {}};
    if (!remote_parse(buf, len, in.cmd)) return BLE_ATT_ERR_VALUE_NOT_ALLOWED;
    if (xQueueSend(inbox, &in, 0) != pdTRUE) return BLE_ATT_ERR_INSUFFICIENT_RES;
    return 0;
}

void copy_name(char *out) {
    portENTER_CRITICAL(&lock);
    memcpy(out, name, sizeof(name));
    portEXIT_CRITICAL(&lock);
}

int name_access(uint16_t conn, uint16_t attr, ble_gatt_access_ctxt *ctxt, void *arg) {
    (void)conn;
    (void)attr;
    (void)arg;
    char buf[REMOTE_NAME_MAX + 1] = {};
    if (ctxt->op == BLE_GATT_ACCESS_OP_READ_CHR) {
        copy_name(buf);
        return os_mbuf_append(ctxt->om, buf, strlen(buf)) == 0 ? 0 : BLE_ATT_ERR_INSUFFICIENT_RES;
    }
    if (ctxt->op != BLE_GATT_ACCESS_OP_WRITE_CHR) return BLE_ATT_ERR_UNLIKELY;
    uint16_t total = OS_MBUF_PKTLEN(ctxt->om);
    if (total < 1 || total > REMOTE_NAME_MAX) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
    uint16_t len = 0;
    if (ble_hs_mbuf_to_flat(ctxt->om, buf, REMOTE_NAME_MAX, &len) != 0 || len != total) {
        return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
    }
    if (!remote_name_valid((const uint8_t *)buf, len)) return BLE_ATT_ERR_VALUE_NOT_ALLOWED;
    buf[len] = '\0';
    portENTER_CRITICAL(&lock);
    memcpy(name, buf, sizeof(name));
    portEXIT_CRITICAL(&lock);
    ble_svc_gap_device_name_set(buf);
    name_dirty = true;
    return 0;
}

int settings_access(uint16_t conn, uint16_t attr, ble_gatt_access_ctxt *ctxt, void *arg) {
    (void)conn;
    (void)attr;
    (void)arg;
    uint8_t buf[SETTINGS_LEN];
    if (ctxt->op == BLE_GATT_ACCESS_OP_READ_CHR) {
        portENTER_CRITICAL(&lock);
        memcpy(buf, settings_now, sizeof(buf));
        portEXIT_CRITICAL(&lock);
        return os_mbuf_append(ctxt->om, buf, sizeof(buf)) == 0 ? 0 : BLE_ATT_ERR_INSUFFICIENT_RES;
    }
    if (ctxt->op != BLE_GATT_ACCESS_OP_WRITE_CHR) return BLE_ATT_ERR_UNLIKELY;
    if (OS_MBUF_PKTLEN(ctxt->om) != SETTINGS_LEN) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
    uint16_t len = 0;
    if (ble_hs_mbuf_to_flat(ctxt->om, buf, sizeof(buf), &len) != 0 || len != SETTINGS_LEN) {
        return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
    }
    Settings next;
    if (!settings_decode(buf, len, next)) return BLE_ATT_ERR_VALUE_NOT_ALLOWED;
    settings_encode(next, buf);
    portENTER_CRITICAL(&lock);
    memcpy(settings_now, buf, sizeof(buf));
    settings_wanted = next;
    settings_waiting = true;
    portEXIT_CRITICAL(&lock);
    settings_dirty = true;
    return 0;
}

const ble_gatt_chr_def characteristics[] = {
    {&kInfoUuid.u, info_access, nullptr, nullptr, BLE_GATT_CHR_F_READ, 0, nullptr, nullptr},
    {&kStateUuid.u, state_access, nullptr, nullptr, BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_NOTIFY, 0, &state_handle, nullptr},
    {&kCommandUuid.u, command_access, nullptr, nullptr, BLE_GATT_CHR_F_WRITE, 0, nullptr, nullptr},
    {&kNameUuid.u, name_access, nullptr, nullptr, BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_WRITE | BLE_GATT_CHR_F_NOTIFY, 0, &name_handle, nullptr},
    {&kSettingsUuid.u, settings_access, nullptr, nullptr, BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_WRITE | BLE_GATT_CHR_F_NOTIFY, 0, &settings_handle, nullptr},
    {},
};

const ble_gatt_svc_def services[] = {
    {BLE_GATT_SVC_TYPE_PRIMARY, &kServiceUuid.u, nullptr, characteristics},
    {},
};

int gap_event(ble_gap_event *e, void *arg) {
    (void)arg;
    switch (e->type) {
    case BLE_GAP_EVENT_CONNECT:
        if (e->connect.status == 0) peer_add(e->connect.conn_handle);
        adv_wanted = true;
        break;
    case BLE_GAP_EVENT_LINK_ESTAB:
        if (e->link_estab.status != 0) peer_remove(e->link_estab.conn_handle);
        adv_wanted = true;
        break;
    case BLE_GAP_EVENT_DISCONNECT:
        peer_remove(e->disconnect.conn.conn_handle);
        adv_wanted = true;
        break;
    case BLE_GAP_EVENT_ADV_COMPLETE:
        adv_wanted = true;
        break;
    case BLE_GAP_EVENT_SUBSCRIBE:
        if (e->subscribe.attr_handle == state_handle) peer_subscribe(e->subscribe.conn_handle, e->subscribe.cur_notify);
        break;
    case BLE_GAP_EVENT_REPEAT_PAIRING: {
        ble_gap_conn_desc desc;
        if (ble_gap_conn_find(e->repeat_pairing.conn_handle, &desc) == 0) ble_store_util_delete_peer(&desc.peer_id_addr);
        return BLE_GAP_REPEAT_PAIRING_RETRY;
    }
    default:
        break;
    }
    return 0;
}

void on_sync() {
    if (ble_hs_util_ensure_addr(0) != 0) return;
    uint8_t type = BLE_OWN_ADDR_PUBLIC;
    if (ble_hs_id_infer_auto(0, &type) != 0) return;
    own_addr_type = type;
    adv_wanted = true;
    synced = true;
}

void on_reset(int reason) {
    (void)reason;
    synced = false;
    portENTER_CRITICAL(&lock);
    for (Peer &p : peers) p.used = false;
    portEXIT_CRITICAL(&lock);
}

void host_task(void *param) {
    (void)param;
    nimble_port_run();
    nimble_port_freertos_deinit();
}

void build_adv() {
    adv_len = 0;
    adv_data[adv_len++] = 2;
    adv_data[adv_len++] = BLE_HS_ADV_TYPE_FLAGS;
    adv_data[adv_len++] = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP;
    adv_data[adv_len++] = 17;
    adv_data[adv_len++] = BLE_HS_ADV_TYPE_COMP_UUIDS128;
    memcpy(adv_data + adv_len, kServiceUuid.value, 16);
    adv_len += 16;

    char buf[REMOTE_NAME_MAX + 1];
    copy_name(buf);
    size_t n = strlen(buf);
    rsp_len = 0;
    rsp_data[rsp_len++] = (uint8_t)(n + 1);
    rsp_data[rsp_len++] = BLE_HS_ADV_TYPE_COMP_NAME;
    memcpy(rsp_data + rsp_len, buf, n);
    rsp_len += (uint8_t)n;
}

void load_name() {
    memcpy(name, fallback, sizeof(fallback));
    Preferences prefs;
    if (!prefs.begin("cooler", false)) return;
    if (prefs.isKey("name")) {
        char buf[REMOTE_NAME_MAX + 1] = {};
        size_t got = prefs.getString("name", buf, sizeof(buf));
        size_t len = strnlen(buf, sizeof(buf) - 1);
        if (got > 0 && remote_name_valid((const uint8_t *)buf, len)) memcpy(name, buf, sizeof(buf));
    }
    prefs.end();
}

void save_name() {
    char buf[REMOTE_NAME_MAX + 1];
    copy_name(buf);
    Preferences prefs;
    if (!prefs.begin("cooler", false)) return;
    prefs.putString("name", buf);
    prefs.end();
}

bool advertise() {
    if (ble_gap_ext_adv_active(kAdvInstance)) return true;
    ble_gap_ext_adv_params p;
    memset(&p, 0, sizeof(p));
    p.connectable = 1;
    p.scannable = 1;
    p.legacy_pdu = 1;
    p.itvl_min = kAdvInterval;
    p.itvl_max = kAdvInterval;
    p.own_addr_type = own_addr_type;
    p.primary_phy = BLE_HCI_LE_PHY_1M;
    p.secondary_phy = BLE_HCI_LE_PHY_1M;
    p.tx_power = 127;
    if (ble_gap_ext_adv_configure(kAdvInstance, &p, nullptr, gap_event, nullptr) != 0) return false;
    os_mbuf *om = ble_hs_mbuf_from_flat(adv_data, adv_len);
    if (!om || ble_gap_ext_adv_set_data(kAdvInstance, om) != 0) return false;
    om = ble_hs_mbuf_from_flat(rsp_data, rsp_len);
    if (!om || ble_gap_ext_adv_rsp_set_data(kAdvInstance, om) != 0) return false;
    return ble_gap_ext_adv_start(kAdvInstance, 0, 0) == 0;
}

void audit(uint32_t now) {
    if ((uint32_t)(now - last_audit) < kAuditMs) return;
    last_audit = now;
    Peer snap[kMaxPeers];
    portENTER_CRITICAL(&lock);
    memcpy(snap, peers, sizeof(snap));
    portEXIT_CRITICAL(&lock);
    for (int i = 0; i < kMaxPeers; i++) {
        if (!snap[i].used || ble_gap_conn_find(snap[i].handle, nullptr) == 0) continue;
        portENTER_CRITICAL(&lock);
        if (peers[i].used && peers[i].gen == snap[i].gen) peers[i].used = false;
        portEXIT_CRITICAL(&lock);
    }
    adv_wanted = true;
}

void maintain(uint32_t now) {
    audit(now);
    if (settings_dirty) {
        settings_dirty = false;
        ble_gatts_chr_updated(settings_handle);
    }
    if (name_dirty) {
        name_dirty = false;
        ble_gatts_chr_updated(name_handle);
        save_name();
        build_adv();
        if (ble_gap_ext_adv_active(kAdvInstance)) ble_gap_ext_adv_stop(kAdvInstance);
        adv_wanted = true;
        adv_retry_at = now;
    }
    if (!adv_wanted || (int32_t)(now - adv_retry_at) < 0) return;
    adv_wanted = false;
    if (peer_count() >= kMaxPeers) return;
    if (!advertise()) {
        adv_wanted = true;
        adv_retry_at = now + kAdvRetryMs;
    }
}

}

bool link_begin() {
    if (started) return true;
    inbox = xQueueCreate(kInboxDepth, sizeof(Incoming));
    if (!inbox) return false;

    uint8_t mac[6] = {};
    esp_read_mac(mac, ESP_MAC_BT);
    snprintf(fallback, sizeof(fallback), "Cooler %02X%02X", mac[4], mac[5]);
    load_name();
    info_len = (uint16_t)remote_info(info, sizeof(info));
    remote_state(latest);
    build_adv();

    if (nimble_port_init() != ESP_OK) return false;
    ble_hs_cfg.sync_cb = on_sync;
    ble_hs_cfg.reset_cb = on_reset;
    ble_hs_cfg.store_status_cb = ble_store_util_status_rr;
    ble_hs_cfg.sm_io_cap = BLE_HS_IO_NO_INPUT_OUTPUT;
    ble_hs_cfg.sm_bonding = 0;
    ble_hs_cfg.sm_mitm = 0;
    ble_hs_cfg.sm_sc = 1;

    ble_svc_gap_init();
    ble_svc_gatt_init();
    if (ble_gatts_count_cfg(services) != 0 || ble_gatts_add_svcs(services) != 0 || ble_svc_gap_device_name_set(name) != 0) {
        nimble_port_deinit();
        return false;
    }
    ble_store_config_init();
    nimble_port_freertos_init(host_task);
    started = true;
    return true;
}

bool link_poll(RemoteCmd &cmd) {
    if (!started) return false;
    Incoming in;
    if (xQueueReceive(inbox, &in, 0) != pdTRUE) return false;
    portENTER_CRITICAL(&lock);
    int i = slot_of(in.handle);
    if (i >= 0) acks[i] = Ack{peers[i].gen, true, in.cmd.seq};
    portEXIT_CRITICAL(&lock);
    cmd = in.cmd;
    return true;
}

void link_publish(const uint8_t *state, bool urgent) {
    if (!started) return;
    uint32_t now = millis();
    Peer snap[kMaxPeers];
    portENTER_CRITICAL(&lock);
    memcpy(latest, state, REMOTE_STATE_LEN);
    for (int i = 0; i < kMaxPeers; i++) {
        if (acks[i].set && peers[i].used && peers[i].gen == acks[i].gen) peers[i].ack = acks[i].seq;
        acks[i].set = false;
    }
    memcpy(snap, peers, sizeof(snap));
    portEXIT_CRITICAL(&lock);

    if (!synced) return;
    maintain(now);

    for (int i = 0; i < kMaxPeers; i++) {
        const Peer &p = snap[i];
        if (!p.used || !p.subscribed) continue;
        Sent &s = sent[i];
        if (s.gen != p.gen) s = Sent{p.gen, false, 0, {}};
        uint8_t buf[REMOTE_STATE_LEN];
        memcpy(buf, state, sizeof(buf));
        buf[1] = p.ack;
        bool changed = !s.valid || memcmp(buf, s.data, sizeof(buf)) != 0;
        if (!p.fresh && !changed) continue;
        if (!p.fresh && !urgent && s.valid && (uint32_t)(now - s.at) < kMinGapMs) continue;
        os_mbuf *om = ble_hs_mbuf_from_flat(buf, sizeof(buf));
        if (!om) continue;
        if (ble_gatts_notify_custom(p.handle, state_handle, om) != 0) continue;
        memcpy(s.data, buf, sizeof(buf));
        s.valid = true;
        s.at = now;
        if (p.fresh) {
            portENTER_CRITICAL(&lock);
            if (peers[i].used && peers[i].gen == p.gen) peers[i].fresh = false;
            portEXIT_CRITICAL(&lock);
        }
    }
}

uint8_t link_peers() {
    return started ? peer_count() : 0;
}

void link_set_settings(const Settings &settings) {
    uint8_t buf[SETTINGS_LEN];
    settings_encode(settings, buf);
    portENTER_CRITICAL(&lock);
    bool changed = memcmp(settings_now, buf, sizeof(buf)) != 0;
    memcpy(settings_now, buf, sizeof(buf));
    portEXIT_CRITICAL(&lock);
    if (changed) settings_dirty = true;
}

bool link_take_settings(Settings &settings) {
    portENTER_CRITICAL(&lock);
    bool waiting = settings_waiting;
    if (waiting) {
        settings = settings_wanted;
        settings_waiting = false;
    }
    portEXIT_CRITICAL(&lock);
    return waiting;
}
