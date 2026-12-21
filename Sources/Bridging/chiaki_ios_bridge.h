#ifndef CHIAKI_IOS_BRIDGE_H
#define CHIAKI_IOS_BRIDGE_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct nh_ios_session_t nh_ios_session_t;

typedef void (*nh_ios_video_cb_t)(const uint8_t *buf, size_t size, int32_t frames_lost, void *user);
typedef void (*nh_ios_pcm_settings_cb_t)(uint32_t channels, uint32_t rate, void *user);
typedef void (*nh_ios_pcm_frame_cb_t)(const int16_t *pcm, size_t frames_count, void *user);
typedef void (*nh_ios_event_cb_t)(int event_type, int reason, const char *msg, uint8_t rumble_l, uint8_t rumble_r, void *user);
typedef void (*nh_ios_log_cb_t)(int level, const char *msg, void *user);

int nh_ios_init(void);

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
);

void nh_ios_session_stop(nh_ios_session_t *s);
int nh_ios_session_request_idr(nh_ios_session_t *s);
int nh_ios_session_goto_bed(nh_ios_session_t *s);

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
);

int nh_ios_wake_ps4(const char *host, const char *regist_key_hex);
int nh_ios_discover_ps4(const char *preferred_ip, char *ip_out, size_t ip_len, char *name_out, size_t name_len);
int nh_ios_discover_ps4_fast(const char *preferred_ip, uint32_t timeout_ms, char *ip_out, size_t ip_len, char *name_out, size_t name_len);

#ifdef __cplusplus
}
#endif

#endif
