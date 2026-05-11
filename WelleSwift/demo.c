// Spike driver: prove the expanded WelleCore API links and the basics work.
// Network/audio test deferred — would require a live rtl_tcp server.
#include <stdio.h>
#include "Sources/WelleCore/include/WelleCore.h"

static const char* mot_name(welle_mot_type_t t) {
    switch (t) {
        case WELLE_MOT_JPEG: return "JPEG";
        case WELLE_MOT_PNG:  return "PNG";
        default:             return "?";
    }
}

static void on_msg(void* ud, welle_msg_level_t lvl, const char* t, const char* t2) {
    (void)ud;
    printf("  msg[%s]: %s %s\n", lvl == WELLE_MSG_ERROR ? "ERR" : "INF", t, t2);
}

int main(void) {
    printf("=== WelleCore spike (expanded ABI) ===\n");
    printf("%s\n", welle_version());
    printf("DAB channels supported: %d\n", welle_dab_channel_count());
    printf("Sample channel freqs (Hz):\n");
    for (const char** n = (const char*[]){"5A","7D","11A","12B","12D",NULL}; *n; n++) {
        printf("  %-3s: %d Hz\n", *n, welle_dab_channel_frequency_hz(*n));
    }

    // Sanity: receiver lifecycle without an actual rtl_tcp server.
    printf("\nCreating receiver... ");
    welle_receiver_t* r = welle_receiver_create();
    printf("%s\n", r ? "ok" : "FAILED");

    welle_callbacks_t cb = {0};
    cb.on_message = on_msg;
    welle_receiver_set_callbacks(r, &cb);

    printf("Configuring rtl_tcp 127.0.0.1:1234 (loopback, no server)... ");
    bool ok = welle_receiver_set_input_rtl_tcp(r, "127.0.0.1", 1234);
    printf("%s\n", ok ? "ok" : "FAILED");

    int hz = welle_receiver_set_channel(r, "5A");
    printf("Channel 5A set to %d Hz (%.3f MHz)\n", hz, hz/1.0e6);

    printf("Querying service count before start: %d\n", welle_receiver_service_count(r));

    // sanity for MOT enum
    printf("MOT JPEG=%s, PNG=%s\n", mot_name(WELLE_MOT_JPEG), mot_name(WELLE_MOT_PNG));

    printf("Destroying receiver... ");
    welle_receiver_destroy(r);
    printf("ok\n");

    return 0;
}
