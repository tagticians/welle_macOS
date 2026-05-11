// WelleCore.h — Public C ABI bridging welle.io's C++ DAB+ backend to Swift.
//
// All strings are UTF-8. Pointer lifetimes:
//   - Strings and byte buffers passed to callbacks are valid for the duration
//     of the callback only. Callers must copy what they want to retain.
//   - welle_service_info_t.label points into an internal buffer that remains
//     valid until the next call to a welle_receiver_* function.
//
// Threading: callbacks fire on welle.io's worker threads, never on the thread
// that called the lifecycle functions. Swift consumers are expected to marshal
// to the main actor as needed.
#pragma once

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// === Identity =============================================================

const char* welle_version(void);
int  welle_dab_channel_count(void);
int  welle_dab_channel_frequency_hz(const char* channel_name);

// === Opaque types =========================================================

typedef struct welle_receiver_s welle_receiver_t;

// === Plain data structs ===================================================

typedef enum {
    WELLE_MSG_INFO  = 0,
    WELLE_MSG_ERROR = 1,
} welle_msg_level_t;

typedef enum {
    WELLE_AUDIO_DAB     = 0,   // MP2 audio
    WELLE_AUDIO_DABPLUS = 1,   // AAC audio
    WELLE_AUDIO_UNKNOWN = 2,
} welle_audio_type_t;

typedef enum {
    WELLE_MOT_UNKNOWN = 0,
    WELLE_MOT_JPEG    = 1,
    WELLE_MOT_PNG     = 3,
} welle_mot_type_t;

typedef struct {
    uint32_t service_id;
    const char* label;        // UTF-8; valid until next welle_receiver_* call
    int16_t programme_type;   // PTy code
    int16_t language;
    welle_audio_type_t audio_type;
} welle_service_info_t;

// === Callbacks ============================================================

typedef struct {
    void* user_data;          // opaque pointer passed back to every callback

    // --- Connection / signal events ---
    void (*on_signal_presence)(void* ud, bool present);
    void (*on_sync_change)(void* ud, bool in_sync);
    void (*on_snr)(void* ud, float snr_db);
    void (*on_input_failure)(void* ud);
    void (*on_message)(void* ud, welle_msg_level_t level,
                                  const char* text, const char* text2);

    // --- Ensemble events ---
    void (*on_ensemble_detected)(void* ud, uint16_t ensemble_id);
    void (*on_ensemble_label)(void* ud, uint16_t ensemble_id, const char* label);
    void (*on_service_detected)(void* ud, uint32_t service_id);
    void (*on_date_time)(void* ud, int year, int month, int day,
                                   int hour, int minute, int second);

    // --- Currently-playing service events ---
    void (*on_audio)(void* ud,
                     const int16_t* samples,   // interleaved L,R,L,R if stereo
                     int sample_count,          // number of int16 samples
                     int sample_rate,
                     bool is_stereo);
    void (*on_dynamic_label)(void* ud, const char* label);
    void (*on_mot_slide)(void* ud,
                         const uint8_t* data, int size,
                         welle_mot_type_t type);
    void (*on_frame_errors)(void* ud, int count);
    void (*on_aac_errors)(void* ud, int count);
} welle_callbacks_t;

// === Lifecycle ============================================================

welle_receiver_t* welle_receiver_create(void);
void welle_receiver_destroy(welle_receiver_t* recv);

// Wire up callbacks. The struct is copied; user_data is preserved.
void welle_receiver_set_callbacks(welle_receiver_t* recv,
                                  const welle_callbacks_t* callbacks);

// Configure rtl_tcp source. Must be called before welle_receiver_start.
bool welle_receiver_set_input_rtl_tcp(welle_receiver_t* recv,
                                      const char* host, int port);

// === Tuning ==============================================================

// Tune to a DAB channel by name (e.g. "5A", "12D").
// Returns the frequency in Hz, or 0 if the name is unknown.
int welle_receiver_set_channel(welle_receiver_t* recv, const char* channel_name);

// Like set_channel, but also clears the FIC/MSC decoder state so the new
// ensemble's service tables are decoded fresh. Use this for play-time retune;
// use set_channel for scan-time sweeps.
int welle_receiver_force_retune(welle_receiver_t* recv, const char* channel_name);

// Start receiving on the currently-set channel. Connects to rtl_tcp.
bool welle_receiver_start(welle_receiver_t* recv);

// Stop receiving and disconnect.
void welle_receiver_stop(welle_receiver_t* recv);

// === Service playback ====================================================

// Begin decoding audio for a service. on_audio, on_dynamic_label, on_mot_slide will fire.
bool welle_receiver_play_service(welle_receiver_t* recv, uint32_t service_id);

// Stop the currently-playing service without tearing down the receiver, so
// the user can switch to another station immediately.
void welle_receiver_stop_playback(welle_receiver_t* recv);

// === Queries =============================================================

int  welle_receiver_service_count(welle_receiver_t* recv);
bool welle_receiver_get_service_at(welle_receiver_t* recv, int index,
                                    welle_service_info_t* out);
bool welle_receiver_get_service_by_id(welle_receiver_t* recv, uint32_t service_id,
                                       welle_service_info_t* out);

#ifdef __cplusplus
}
#endif
