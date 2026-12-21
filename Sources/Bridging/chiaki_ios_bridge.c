#include "chiaki_ios_bridge.h"

#include <chiaki/session.h>
#include <chiaki/discovery.h>
#include <chiaki/log.h>
#include <chiaki/controller.h>
#include <chiaki/audio.h>
#include <chiaki/opusdecoder.h>

#ifndef CHIAKI_LIB_ENABLE_MBEDTLS
#error "CHIAKI_LIB_ENABLE_MBEDTLS must be defined to match libchiaki.a ABI"
#endif

#if !CHIAKI_LIB_ENABLE_OPUS
#error "CHIAKI_LIB_ENABLE_OPUS must be defined to use ChiakiOpusDecoder"
#endif

_Static_assert(sizeof(ChiakiECDH) > 64, "ChiakiECDH ABI mismatch");

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <unistd.h>
#include <fcntl.h>
#include <time.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/select.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <stdatomic.h>

struct nh_ios_session_t {
    ChiakiLog log;
    ChiakiSession session;
    ChiakiOpusDecoder opus_dec;
    ChiakiControllerState ctrl;
    int8_t touch0_id;
    bool started;
    _Atomic bool stopping;
    nh_ios_video_cb_t video_cb;
    nh_ios_pcm_settings_cb_t pcm_settings_cb;
    nh_ios_pcm_frame_cb_t pcm_frame_cb;
    nh_ios_event_cb_t event_cb;
    nh_ios_log_cb_t log_cb;
    void *user;
};

static void ios_log_cb(ChiakiLogLevel level, const char *msg, void *user) {
    nh_ios_session_t *s = (nh_ios_session_t *)user;
    if (!msg) return;
    fprintf(stderr, "[chiaki-ios] %s\n", msg);
    if (!s || atomic_load(&s->stopping) || !s->log_cb || !msg[0]) return;
    if (strncmp(msg, "offset ", 7) == 0 || strncmp(msg, "    ", 4) == 0) return;
    s->log_cb((int)level, msg, s->user);
}

static void ios_event_cb(ChiakiEvent *event, void *user) {
    nh_ios_session_t *s = (nh_ios_session_t *)user;
    if (!s || atomic_load(&s->stopping) || !event || !s->event_cb) return;
    switch (event->type) {
        case CHIAKI_EVENT_CONNECTED:
            s->event_cb(1, 0, "connected", 0, 0, s->user);
            break;
        case CHIAKI_EVENT_QUIT: {
            const char *rstr = event->quit.reason_str ? event->quit.reason_str : chiaki_quit_reason_string(event->quit.reason);
            s->event_cb(2, (int)event->quit.reason, rstr ? rstr : "quit", 0, 0, s->user);
            break;
        }
        case CHIAKI_EVENT_RUMBLE:
            s->event_cb(3, 0, "rumble", event->rumble.left, event->rumble.right, s->user);
            break;
        case CHIAKI_EVENT_LOGIN_PIN_REQUEST:
            s->event_cb(4, event->login_pin_request.pin_incorrect ? 1 : 0, "pin", 0, 0, s->user);
            break;
        default:
            break;
    }
}

static bool ios_video_cb(uint8_t *buf, size_t buf_size, int32_t frames_lost, bool frame_recovered, void *user) {
    (void)frame_recovered;
    nh_ios_session_t *s = (nh_ios_session_t *)user;
    if (!s || atomic_load(&s->stopping) || !buf || buf_size == 0 || !s->video_cb) return true;
    s->video_cb(buf, buf_size, frames_lost, s->user);
    return true;
}

static void ios_pcm_settings_cb(uint32_t channels, uint32_t rate, void *user) {
    nh_ios_session_t *s = (nh_ios_session_t *)user;
    if (!s || atomic_load(&s->stopping) || !s->pcm_settings_cb) return;
    s->pcm_settings_cb(channels, rate, s->user);
}

static void ios_pcm_frame_cb(int16_t *pcm, size_t frames_count, void *user) {
    nh_ios_session_t *s = (nh_ios_session_t *)user;
    if (!s || atomic_load(&s->stopping) || !pcm || frames_count == 0 || !s->pcm_frame_cb) return;
    s->pcm_frame_cb(pcm, frames_count, s->user);
}

static void ios_cantdisplay_cb(void *user, bool cant_display) {
    (void)user;
    (void)cant_display;
}

int nh_ios_init(void) {
    return (int)chiaki_lib_init();
}

nh_ios_session_t *nh_ios_session_start(
    const char *host,
    const char *regist_key_ascii,
    const uint8_t *morning_16,
    uint32_t width,
    uint32_t height,
    uint32_t fps,
    uint32_t bitrate_kbps,
    bool is_ps5,
    nh_ios_video_cb_t video_cb,
    nh_ios_pcm_settings_cb_t pcm_settings_cb,
    nh_ios_pcm_frame_cb_t pcm_frame_cb,
    nh_ios_event_cb_t event_cb,
    nh_ios_log_cb_t log_cb,
    void *user,
    char *err_buf,
    size_t err_buf_len
) {
    nh_ios_session_t *s = (nh_ios_session_t *)calloc(1, sizeof(nh_ios_session_t));
    if (!s) {
        snprintf(err_buf, err_buf_len, "out of memory");
        return NULL;
    }
    s->touch0_id = -1;
    atomic_init(&s->stopping, false);
    s->video_cb = video_cb;
    s->pcm_settings_cb = pcm_settings_cb;
    s->pcm_frame_cb = pcm_frame_cb;
    s->event_cb = event_cb;
    s->log_cb = log_cb;
    s->user = user;

    chiaki_log_init(&s->log, CHIAKI_LOG_INFO | CHIAKI_LOG_WARNING | CHIAKI_LOG_ERROR, ios_log_cb, s);
    chiaki_controller_state_set_idle(&s->ctrl);

    ChiakiConnectInfo info;
    memset(&info, 0, sizeof(info));
    info.ps5 = is_ps5;
    info.host = host;
    if (regist_key_ascii) {
        size_t n = strlen(regist_key_ascii);
        if (n > CHIAKI_SESSION_AUTH_SIZE) n = CHIAKI_SESSION_AUTH_SIZE;
        memcpy(info.regist_key, regist_key_ascii, n);
    }
    if (morning_16) {
        memcpy(info.morning, morning_16, 16);
    }

    ChiakiVideoResolutionPreset res_preset = CHIAKI_VIDEO_RESOLUTION_PRESET_1080p;
    if (height <= 360) res_preset = CHIAKI_VIDEO_RESOLUTION_PRESET_360p;
    else if (height <= 540) res_preset = CHIAKI_VIDEO_RESOLUTION_PRESET_540p;
    else if (height <= 720) res_preset = CHIAKI_VIDEO_RESOLUTION_PRESET_720p;
    ChiakiVideoFPSPreset fps_preset = (fps <= 30) ? CHIAKI_VIDEO_FPS_PRESET_30 : CHIAKI_VIDEO_FPS_PRESET_60;

    chiaki_connect_video_profile_preset(&info.video_profile, res_preset, fps_preset);
    if (width > 0 && height > 0) {
        info.video_profile.width = width;
        info.video_profile.height = height;
    }
    if (bitrate_kbps > 0) {
        info.video_profile.bitrate = bitrate_kbps;
    }
    info.video_profile.codec = CHIAKI_CODEC_H264;
    info.video_profile_auto_downgrade = true;
    info.packet_loss_max = 0.05;
    info.enable_idr_on_fec_failure = true;

    ChiakiErrorCode err = chiaki_session_init(&s->session, &info, &s->log);
    if (err != CHIAKI_ERR_SUCCESS) {
        snprintf(err_buf, err_buf_len, "chiaki_session_init: %s", chiaki_error_string(err));
        free(s);
        return NULL;
    }

    chiaki_opus_decoder_init(&s->opus_dec, &s->log);
    chiaki_opus_decoder_set_cb(&s->opus_dec, ios_pcm_settings_cb, ios_pcm_frame_cb, s);

    chiaki_session_set_event_cb(&s->session, ios_event_cb, s);
    chiaki_session_set_video_sample_cb(&s->session, ios_video_cb, s);

    ChiakiAudioSink asink;
    memset(&asink, 0, sizeof(asink));
    chiaki_opus_decoder_get_sink(&s->opus_dec, &asink);
    chiaki_session_set_audio_sink(&s->session, &asink);

    ChiakiCtrlDisplaySink dsink;
    memset(&dsink, 0, sizeof(dsink));
    dsink.user = s;
    dsink.cantdisplay_cb = ios_cantdisplay_cb;
    chiaki_session_ctrl_set_display_sink(&s->session, &dsink);

    err = chiaki_session_start(&s->session);
    if (err != CHIAKI_ERR_SUCCESS) {
        snprintf(err_buf, err_buf_len, "chiaki_session_start: %s", chiaki_error_string(err));
        chiaki_session_fini(&s->session);
        chiaki_opus_decoder_fini(&s->opus_dec);
        free(s);
        return NULL;
    }
    s->started = true;
    return s;
}

void nh_ios_session_stop(nh_ios_session_t *s) {
    if (!s) return;
    atomic_store(&s->stopping, true);
    s->video_cb = NULL;
    s->pcm_settings_cb = NULL;
    s->pcm_frame_cb = NULL;
    s->event_cb = NULL;
    s->log_cb = NULL;
    if (s->started) {
        chiaki_session_stop(&s->session);
        chiaki_session_join(&s->session);
        chiaki_session_fini(&s->session);
        chiaki_opus_decoder_fini(&s->opus_dec);
        s->started = false;
    }
    free(s);
}

int nh_ios_session_request_idr(nh_ios_session_t *s) {
    if (!s || !s->started) return -1;
    return (int)chiaki_session_request_idr(&s->session);
}

int nh_ios_session_goto_bed(nh_ios_session_t *s) {
    if (!s || !s->started) return -1;
    return (int)chiaki_session_goto_bed(&s->session);
}

int nh_ios_session_set_controller(
    nh_ios_session_t *s,
    uint32_t buttons,
    uint8_t l2,
    uint8_t r2,
    int16_t lx,
    int16_t ly,
    int16_t rx,
    int16_t ry,
    bool touch0_active,
    uint16_t touch0_x,
    uint16_t touch0_y
) {
    if (!s || !s->started) return -1;
    s->ctrl.buttons = buttons;
    s->ctrl.l2_state = l2;
    s->ctrl.r2_state = r2;
    s->ctrl.left_x = lx;
    s->ctrl.left_y = ly;
    s->ctrl.right_x = rx;
    s->ctrl.right_y = ry;

    if (touch0_active) {
        if (s->touch0_id < 0) {
            s->touch0_id = chiaki_controller_state_start_touch(&s->ctrl, touch0_x, touch0_y);
        } else {
            chiaki_controller_state_set_touch_pos(&s->ctrl, (uint8_t)s->touch0_id, touch0_x, touch0_y);
        }
    } else if (s->touch0_id >= 0) {
        chiaki_controller_state_stop_touch(&s->ctrl, (uint8_t)s->touch0_id);
        s->touch0_id = -1;
    }
    return (int)chiaki_session_set_controller_state(&s->session, &s->ctrl);
}

static void sleep_ms(uint32_t ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000U;
    ts.tv_nsec = (long)(ms % 1000U) * 1000000L;
    nanosleep(&ts, NULL);
}

static size_t collect_ipv4_broadcasts(struct sockaddr_in *out, size_t max_out) {
    size_t count = 0;
    struct ifaddrs *ifap = NULL;
    if (getifaddrs(&ifap) == 0 && ifap) {
        for (struct ifaddrs *ifa = ifap; ifa && count < max_out; ifa = ifa->ifa_next) {
            if (!(ifa->ifa_flags & IFF_UP) || !(ifa->ifa_flags & IFF_BROADCAST)) continue;
            if (!ifa->ifa_broadaddr || ifa->ifa_broadaddr->sa_family != AF_INET) continue;
            struct sockaddr_in addr;
            memcpy(&addr, ifa->ifa_broadaddr, sizeof(addr));
            bool dup = false;
            for (size_t i = 0; i < count; i++) {
                if (out[i].sin_addr.s_addr == addr.sin_addr.s_addr) {
                    dup = true;
                    break;
                }
            }
            if (!dup) {
                out[count++] = addr;
            }
        }
        freeifaddrs(ifap);
    }
    return count;
}

static void build_wol_packet(const uint8_t mac[6], uint8_t out[102]) {
    memset(out, 0xff, 6);
    for (int i = 0; i < 16; i++) {
        memcpy(out + 6 + i * 6, mac, 6);
    }
}

int nh_ios_wake_ps4(const char *host, const char *regist_key_hex) {
    if (!regist_key_hex || !regist_key_hex[0]) return -1;
    uint64_t cred = strtoull(regist_key_hex, NULL, 16);

    if (host && host[0]) {
        ChiakiLog log;
        chiaki_log_init(&log, CHIAKI_LOG_ERROR, ios_log_cb, NULL);
        (void)chiaki_discovery_wakeup(&log, NULL, host, cred, false);
    }

    char pkt_v2[512];
    int len_v2 = snprintf(
        pkt_v2, sizeof(pkt_v2),
        "WAKEUP * HTTP/1.1\n"
        "client-type:vr\n"
        "auth-type:R\n"
        "model:w\n"
        "app-type:r\n"
        "user-credential:%llu\n"
        "device-discovery-protocol-version:00020020\n",
        (unsigned long long)cred
    );
    char pkt_v3[512];
    int len_v3 = snprintf(
        pkt_v3, sizeof(pkt_v3),
        "WAKEUP * HTTP/1.1\n"
        "user-credential:%llu\n"
        "client-type:vr\n"
        "auth-type:R\n"
        "model:w\n"
        "app-type:r\n"
        "device-discovery-protocol-version:00030010\n",
        (unsigned long long)cred
    );

    static const uint8_t mac_wifi[6] = {0x28, 0x66, 0xe3, 0xd4, 0xbb, 0x15};
    static const uint8_t mac_lan[6]  = {0x78, 0xc8, 0x81, 0x1b, 0x38, 0xf5};
    uint8_t wol_wifi[102], wol_lan[102];
    build_wol_packet(mac_wifi, wol_wifi);
    build_wol_packet(mac_lan, wol_lan);

    int sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock < 0) return -1;

    int bcast = 1;
    setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &bcast, sizeof(bcast));

    struct sockaddr_in unicast;
    bool has_unicast = false;
    memset(&unicast, 0, sizeof(unicast));
    if (host && host[0] && inet_pton(AF_INET, host, &unicast.sin_addr) == 1) {
        unicast.sin_family = AF_INET;
        unicast.sin_port = htons(987);
        has_unicast = true;
    }

    struct sockaddr_in bcasts[16];
    size_t nbcast = collect_ipv4_broadcasts(bcasts, 16);

    struct sockaddr_in global_bcast;
    memset(&global_bcast, 0, sizeof(global_bcast));
    global_bcast.sin_family = AF_INET;
    global_bcast.sin_addr.s_addr = htonl(INADDR_BROADCAST);

    for (int burst = 0; burst < 5; burst++) {
        if (len_v2 > 0 && (size_t)(len_v2 + 1) <= sizeof(pkt_v2)) {
            if (has_unicast) {
                sendto(sock, pkt_v2, (size_t)len_v2 + 1, 0, (struct sockaddr *)&unicast, sizeof(unicast));
                sendto(sock, pkt_v2, (size_t)len_v2, 0, (struct sockaddr *)&unicast, sizeof(unicast));
            }
            for (size_t i = 0; i < nbcast; i++) {
                bcasts[i].sin_port = htons(987);
                sendto(sock, pkt_v2, (size_t)len_v2 + 1, 0, (struct sockaddr *)&bcasts[i], sizeof(bcasts[i]));
                sendto(sock, pkt_v2, (size_t)len_v2, 0, (struct sockaddr *)&bcasts[i], sizeof(bcasts[i]));
            }
            global_bcast.sin_port = htons(987);
            sendto(sock, pkt_v2, (size_t)len_v2 + 1, 0, (struct sockaddr *)&global_bcast, sizeof(global_bcast));
            sendto(sock, pkt_v2, (size_t)len_v2, 0, (struct sockaddr *)&global_bcast, sizeof(global_bcast));
        }

        if (len_v3 > 0 && (size_t)len_v3 <= sizeof(pkt_v3)) {
            if (has_unicast) {
                sendto(sock, pkt_v3, (size_t)len_v3, 0, (struct sockaddr *)&unicast, sizeof(unicast));
            }
            for (size_t i = 0; i < nbcast; i++) {
                bcasts[i].sin_port = htons(987);
                sendto(sock, pkt_v3, (size_t)len_v3, 0, (struct sockaddr *)&bcasts[i], sizeof(bcasts[i]));
            }
            global_bcast.sin_port = htons(987);
            sendto(sock, pkt_v3, (size_t)len_v3, 0, (struct sockaddr *)&global_bcast, sizeof(global_bcast));
        }

        static const uint16_t wol_ports[2] = {9, 7};
        for (int p = 0; p < 2; p++) {
            uint16_t wport = htons(wol_ports[p]);
            for (size_t i = 0; i < nbcast; i++) {
                bcasts[i].sin_port = wport;
                sendto(sock, wol_wifi, sizeof(wol_wifi), 0, (struct sockaddr *)&bcasts[i], sizeof(bcasts[i]));
                sendto(sock, wol_lan, sizeof(wol_lan), 0, (struct sockaddr *)&bcasts[i], sizeof(bcasts[i]));
            }
            global_bcast.sin_port = wport;
            sendto(sock, wol_wifi, sizeof(wol_wifi), 0, (struct sockaddr *)&global_bcast, sizeof(global_bcast));
            sendto(sock, wol_lan, sizeof(wol_lan), 0, (struct sockaddr *)&global_bcast, sizeof(global_bcast));
        }

        if (burst < 4) sleep_ms(90);
    }

    close(sock);
    return 0;
}

static uint64_t now_ms_monotonic(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000ULL);
}

static void extract_ddp_header(const char *buf, const char *key_lower, char *out, size_t out_len) {
    if (!out || out_len == 0) return;
    out[0] = '\0';
    size_t klen = strlen(key_lower);
    const char *p = buf;
    while (*p) {
        const char *nl = strpbrk(p, "\r\n");
        size_t llen = nl ? (size_t)(nl - p) : strlen(p);
        if (llen > klen + 1) {
            bool match = true;
            for (size_t i = 0; i < klen; i++) {
                if (tolower((unsigned char)p[i]) != key_lower[i]) {
                    match = false;
                    break;
                }
            }
            if (match && p[klen] == ':') {
                const char *val = p + klen + 1;
                size_t rem = llen - (klen + 1);
                while (rem > 0 && (*val == ' ' || *val == '\t')) { val++; rem--; }
                size_t copy = rem < out_len - 1 ? rem : out_len - 1;
                memcpy(out, val, copy);
                out[copy] = '\0';
                return;
            }
        }
        if (!nl) break;
        p = nl;
        while (*p == '\r' || *p == '\n') p++;
    }
}

static void send_srch_beat(int sock, const char *preferred_ip, struct sockaddr_in *bcasts, size_t nbcast) {
    static const char req[] = "SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00020020\n";
    // Send both with trailing NUL (chiaki standard) and without NUL across unicast + subnet + global broadcast
    const size_t len_nul = sizeof(req);
    const size_t len_plain = sizeof(req) - 1;

    if (preferred_ip && preferred_ip[0]) {
        struct sockaddr_in pref;
        memset(&pref, 0, sizeof(pref));
        pref.sin_family = AF_INET;
        pref.sin_port = htons(987);
        if (inet_pton(AF_INET, preferred_ip, &pref.sin_addr) == 1) {
            sendto(sock, req, len_nul, 0, (struct sockaddr *)&pref, sizeof(pref));
            sendto(sock, req, len_plain, 0, (struct sockaddr *)&pref, sizeof(pref));
        }
    }

    for (size_t i = 0; i < nbcast; i++) {
        bcasts[i].sin_port = htons(987);
        sendto(sock, req, len_nul, 0, (struct sockaddr *)&bcasts[i], sizeof(bcasts[i]));
        sendto(sock, req, len_plain, 0, (struct sockaddr *)&bcasts[i], sizeof(bcasts[i]));
    }

    struct sockaddr_in global_bcast;
    memset(&global_bcast, 0, sizeof(global_bcast));
    global_bcast.sin_family = AF_INET;
    global_bcast.sin_port = htons(987);
    global_bcast.sin_addr.s_addr = htonl(INADDR_BROADCAST);
    sendto(sock, req, len_nul, 0, (struct sockaddr *)&global_bcast, sizeof(global_bcast));
    sendto(sock, req, len_plain, 0, (struct sockaddr *)&global_bcast, sizeof(global_bcast));
}

int nh_ios_discover_ps4_fast(const char *preferred_ip, uint32_t timeout_ms, char *ip_out, size_t ip_len, char *name_out, size_t name_len) {
    if (ip_out && ip_len > 0) ip_out[0] = '\0';
    if (name_out && name_len > 0) name_out[0] = '\0';
    if (timeout_ms < 80) timeout_ms = 80;

    int sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock < 0) return 0;

    int flags = fcntl(sock, F_GETFL, 0);
    if (flags >= 0) fcntl(sock, F_SETFL, flags | O_NONBLOCK);

    int bcast = 1;
    setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &bcast, sizeof(bcast));

    struct sockaddr_in bind_addr;
    memset(&bind_addr, 0, sizeof(bind_addr));
    bind_addr.sin_family = AF_INET;
    bind_addr.sin_addr.s_addr = htonl(INADDR_ANY);
    bind_addr.sin_port = htons(0);
    if (bind(sock, (struct sockaddr *)&bind_addr, sizeof(bind_addr)) < 0) {
        close(sock);
        return 0;
    }

    struct sockaddr_in bcasts[16];
    size_t nbcast = collect_ipv4_broadcasts(bcasts, 16);

    int best_code = 0;
    int max_beats = (timeout_ms <= 420) ? 1 : 2;
    uint64_t t0 = now_ms_monotonic();
    uint64_t total_deadline = t0 + (uint64_t)timeout_ms;
    for (int beat = 0; beat < max_beats && best_code == 0; beat++) {
        send_srch_beat(sock, preferred_ip, bcasts, nbcast);
        uint64_t phase_deadline = (max_beats == 2 && beat == 0) ? (t0 + (uint64_t)(timeout_ms / 3)) : total_deadline;

        while (true) {
            uint64_t now = now_ms_monotonic();
            if (now >= phase_deadline) break;
            uint64_t rem = phase_deadline - now;

            fd_set rfds;
            FD_ZERO(&rfds);
            FD_SET(sock, &rfds);
            struct timeval tv;
            tv.tv_sec = (time_t)(rem / 1000ULL);
            tv.tv_usec = (suseconds_t)((rem % 1000ULL) * 1000ULL);

            int r = select(sock + 1, &rfds, NULL, NULL, &tv);
            if (r <= 0) break;

            char buf[2048];
            struct sockaddr_in from;
            socklen_t from_len = sizeof(from);
            ssize_t n = recvfrom(sock, buf, sizeof(buf) - 1, 0, (struct sockaddr *)&from, &from_len);
            if (n <= 0) continue;
            buf[n] = '\0';

            int code = 0;
            if (strncmp(buf, "HTTP/1.1 200", 12) == 0) code = 200;
            else if (strncmp(buf, "HTTP/1.1 620", 12) == 0) code = 620;
            if (code == 0) continue;

            char host_type[64];
            extract_ddp_header(buf, "host-type", host_type, sizeof(host_type));
            if (host_type[0] && strcasecmp(host_type, "PS4") != 0) continue;

            best_code = code;
            if (ip_out && ip_len > 0) {
                inet_ntop(AF_INET, &from.sin_addr, ip_out, (socklen_t)ip_len);
            }
            if (name_out && name_len > 0) {
                extract_ddp_header(buf, "host-name", name_out, name_len);
            }
            break;
        }
    }

    close(sock);
    return best_code;
}

int nh_ios_discover_ps4(const char *preferred_ip, char *ip_out, size_t ip_len, char *name_out, size_t name_len) {
    return nh_ios_discover_ps4_fast(preferred_ip, 850, ip_out, ip_len, name_out, name_len);
}
