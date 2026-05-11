// WelleCore.cpp — bridge from welle.io's C++ backend to a C ABI.
//
// Owns: ControllerBridge (RadioControllerInterface impl),
//       ProgrammeBridge (ProgrammeHandlerInterface impl),
//       CRTL_TCP_Client input,
//       RadioReceiver.
//
// Forwards welle.io callbacks (on worker threads) to function pointers in a
// welle_callbacks_t supplied by the caller. Swift consumers marshal to the
// main actor.

#include "include/WelleCore.h"

#include "channels.h"
#include "dab-constants.h"
#include "radio-controller.h"
#include "radio-receiver.h"
#include "radio-receiver-options.h"
#include "rtl_tcp.h"

#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {

class ControllerBridge : public RadioControllerInterface {
public:
    welle_callbacks_t cb {};
    std::string last_ensemble_label;

    void onSNR(float snr) override {
        if (cb.on_snr) cb.on_snr(cb.user_data, snr);
    }
    void onFrequencyCorrectorChange(int /*fine*/, int /*coarse*/) override {}
    void onSyncChange(char isSync) override {
        if (cb.on_sync_change) cb.on_sync_change(cb.user_data, isSync != 0);
    }
    void onSignalPresence(bool isSignal) override {
        if (cb.on_signal_presence) cb.on_signal_presence(cb.user_data, isSignal);
    }
    void onServiceDetected(uint32_t sId) override {
        if (cb.on_service_detected) cb.on_service_detected(cb.user_data, sId);
    }
    void onNewEnsemble(uint16_t eId) override {
        if (cb.on_ensemble_detected) cb.on_ensemble_detected(cb.user_data, eId);
    }
    void onSetEnsembleLabel(DabLabel& label) override {
        last_ensemble_label = label.utf8_label();
        if (cb.on_ensemble_label) {
            cb.on_ensemble_label(cb.user_data, 0, last_ensemble_label.c_str());
        }
    }
    void onDateTimeUpdate(const dab_date_time_t& dt) override {
        if (cb.on_date_time) {
            cb.on_date_time(cb.user_data, dt.year, dt.month, dt.day,
                            dt.hour, dt.minutes, dt.seconds);
        }
    }
    void onFIBDecodeSuccess(bool, const uint8_t*) override {}
    void onNewImpulseResponse(std::vector<float>&&) override {}
    void onConstellationPoints(std::vector<DSPCOMPLEX>&&) override {}
    void onNewNullSymbol(std::vector<DSPCOMPLEX>&&) override {}
    void onTIIMeasurement(tii_measurement_t&&) override {}
    void onMessage(message_level_t level, const std::string& text,
                   const std::string& text2) override {
        if (cb.on_message) {
            cb.on_message(cb.user_data,
                          level == message_level_t::Error ? WELLE_MSG_ERROR : WELLE_MSG_INFO,
                          text.c_str(), text2.c_str());
        }
    }
    void onInputFailure(void) override {
        if (cb.on_input_failure) cb.on_input_failure(cb.user_data);
    }
};

class ProgrammeBridge : public ProgrammeHandlerInterface {
public:
    welle_callbacks_t cb {};

    void onFrameErrors(int n) override {
        if (cb.on_frame_errors) cb.on_frame_errors(cb.user_data, n);
    }
    void onNewAudio(std::vector<int16_t>&& data, int sampleRate,
                    const std::string& mode) override {
        const bool stereo = (mode.find("stereo") != std::string::npos ||
                             mode.find("Stereo") != std::string::npos);
        if (cb.on_audio) {
            cb.on_audio(cb.user_data, data.data(),
                        static_cast<int>(data.size()), sampleRate, stereo);
        }
    }
    void onRsErrors(bool, int) override {}
    void onAacErrors(int n) override {
        if (cb.on_aac_errors) cb.on_aac_errors(cb.user_data, n);
    }
    void onNewDynamicLabel(const std::string& label) override {
        if (cb.on_dynamic_label) cb.on_dynamic_label(cb.user_data, label.c_str());
    }
    void onMOT(const mot_file_t& mot) override {
        if (!cb.on_mot_slide) return;
        welle_mot_type_t t = WELLE_MOT_UNKNOWN;
        if (mot.content_sub_type == 0x01) t = WELLE_MOT_JPEG;
        else if (mot.content_sub_type == 0x03) t = WELLE_MOT_PNG;
        cb.on_mot_slide(cb.user_data, mot.data.data(),
                        static_cast<int>(mot.data.size()), t);
    }
    void onPADLengthError(size_t, size_t) override {}
};

welle_audio_type_t audioTypeFromComponents(const std::list<ServiceComponent>& comps) {
    for (const auto& c : comps) {
        auto t = c.audioType();
        if (t == AudioServiceComponentType::DAB)     return WELLE_AUDIO_DAB;
        if (t == AudioServiceComponentType::DABPlus) return WELLE_AUDIO_DABPLUS;
    }
    return WELLE_AUDIO_UNKNOWN;
}

} // anonymous namespace

struct welle_receiver_s {
    ControllerBridge controller;
    ProgrammeBridge  programme;
    std::unique_ptr<CRTL_TCP_Client> input;
    std::unique_ptr<RadioReceiver>   receiver;
    std::string                      label_scratch;   // backing for welle_service_info_t.label
    std::mutex                       lifecycle_mtx;
    uint32_t                         current_playing_id = 0;
    std::string                      current_host;
    int                              current_port = 0;
};

// === Identity ===

extern "C" const char* welle_version(void) {
    return "WelleCore 0.2 (welle.io 2.7 backend, arm64)";
}

extern "C" int welle_dab_channel_count(void) { return NUMBEROFCHANNELS; }

extern "C" int welle_dab_channel_frequency_hz(const char* channel_name) {
    if (!channel_name) return 0;
    Channels chs;
    return chs.getFrequency(std::string(channel_name));
}

// === Lifecycle ===

extern "C" welle_receiver_t* welle_receiver_create(void) {
    return new welle_receiver_s();
}

extern "C" void welle_receiver_destroy(welle_receiver_t* r) {
    if (!r) return;
    {
        std::lock_guard<std::mutex> g(r->lifecycle_mtx);
        if (r->receiver) r->receiver->stop();
        r->receiver.reset();   // destroy receiver before input it references
        r->input.reset();      // CRTL_TCP_Client's private stop runs in its dtor
    }
    delete r;
}

extern "C" void welle_receiver_set_callbacks(welle_receiver_t* r,
                                              const welle_callbacks_t* cb) {
    if (!r || !cb) return;
    r->controller.cb = *cb;
    r->programme.cb  = *cb;
}

extern "C" bool welle_receiver_set_input_rtl_tcp(welle_receiver_t* r,
                                                  const char* host, int port) {
    if (!r || !host) return false;
    std::lock_guard<std::mutex> g(r->lifecycle_mtx);

    // Idempotency: if the caller is asking for the same host:port we're
    // already configured for AND we have a live input, do nothing. Avoids
    // tearing the receiver down repeatedly when auto-connect + manual
    // connect (or two manual connects) overlap.
    if (r->input && r->current_host == host && r->current_port == port) {
        return true;
    }

    // Tear down the receiver before replacing the input — RadioReceiver
    // holds a reference to *r->input, so swapping it would leave a dangling
    // ref and the next call into the receiver would access freed memory.
    if (r->receiver) {
        r->receiver->stop();
        r->receiver.reset();
    }
    auto client = std::make_unique<CRTL_TCP_Client>(r->controller);
    client->setServerAddress(host);
    client->setPort(static_cast<uint16_t>(port));
    r->input = std::move(client);
    r->current_host = host;
    r->current_port = port;
    return true;
}

// === Tuning ===

extern "C" int welle_receiver_set_channel(welle_receiver_t* r, const char* name) {
    if (!r || !name || !r->input) return 0;
    Channels chs;
    int hz = chs.getFrequency(std::string(name));
    if (hz <= 0) return 0;
    r->input->setFrequency(hz);
    return hz;
}

// Full receiver rebuild for channel switching. `restart_decoder()` was leaving
// the OFDM processor in a half-locked state (slow lock followed by immediate
// sync loss with a large fineCorrector offset). A clean tear-down + rebuild
// resets all of welle.io's internal state and re-acquires sync from scratch.
extern "C" int welle_receiver_force_retune(welle_receiver_t* r, const char* name) {
    if (!r || !name || !r->input) return 0;
    Channels chs;
    int hz = chs.getFrequency(std::string(name));
    if (hz <= 0) return 0;

    std::lock_guard<std::mutex> g(r->lifecycle_mtx);

    // Tear down only the receiver. Keep the rtl_tcp input alive so we don't
    // have to renegotiate the TCP handshake.
    if (r->receiver) {
        r->receiver->stop();
        r->receiver.reset();
    }
    r->current_playing_id = 0;

    r->input->setFrequency(hz);

    RadioReceiverOptions opts;
    r->receiver = std::make_unique<RadioReceiver>(r->controller, *r->input, opts);
    r->receiver->restart(false);
    return hz;
}

extern "C" bool welle_receiver_start(welle_receiver_t* r) {
    if (!r || !r->input) return false;
    std::lock_guard<std::mutex> g(r->lifecycle_mtx);
    if (!r->receiver) {
        RadioReceiverOptions opts;
        r->receiver = std::make_unique<RadioReceiver>(r->controller, *r->input, opts);
    }
    if (!r->input->restart()) return false;
    r->receiver->restart(false);
    return true;
}

extern "C" void welle_receiver_stop(welle_receiver_t* r) {
    if (!r) return;
    std::lock_guard<std::mutex> g(r->lifecycle_mtx);
    // Stop the decoder; the rtl_tcp client keeps its TCP connection until
    // welle_receiver_destroy() runs its destructor (the public API has no
    // way to halt the input without destroying it).
    if (r->receiver) r->receiver->stop();
    r->receiver.reset();
}

// === Service playback ===

extern "C" bool welle_receiver_play_service(welle_receiver_t* r, uint32_t sId) {
    if (!r || !r->receiver) {
        std::clog << "WelleCore: play_service: no receiver" << std::endl;
        return false;
    }
    Service s = r->receiver->getService(sId);
    if (s.serviceId == 0) {
        std::clog << "WelleCore: play_service: getService(0x"
                  << std::hex << sId << std::dec << ") returned sid=0 (FIC not yet decoded)"
                  << std::endl;
        return false;
    }
    bool ok = r->receiver->playSingleProgramme(r->programme, std::string{}, s);
    if (ok) {
        r->current_playing_id = sId;
        std::clog << "WelleCore: now playing \"" << s.serviceLabel.utf8_label()
                  << "\" (sid=0x" << std::hex << sId << std::dec << ")" << std::endl;
    } else {
        std::clog << "WelleCore: playSingleProgramme failed for sid=0x"
                  << std::hex << sId << std::dec << std::endl;
    }
    return ok;
}

// Stop only the currently-playing service. Keeps the receiver alive so the
// user can immediately tap a different station without re-establishing TCP.
extern "C" void welle_receiver_stop_playback(welle_receiver_t* r) {
    if (!r || !r->receiver || r->current_playing_id == 0) return;
    Service s = r->receiver->getService(r->current_playing_id);
    if (s.serviceId != 0) {
        r->receiver->removeServiceToDecode(s);
    }
    r->current_playing_id = 0;
}

// === Queries ===

extern "C" int welle_receiver_service_count(welle_receiver_t* r) {
    if (!r || !r->receiver) return 0;
    return static_cast<int>(r->receiver->getServiceList().size());
}

static void fill_service_info(welle_receiver_s* r, const Service& s,
                              welle_service_info_t* out) {
    // Pass through welle.io's label as-is. If FIB-1 hasn't decoded yet it'll
    // be empty — the Swift UI handles the "pending label" state with proper
    // typography rather than displaying a raw hex ID.
    r->label_scratch     = s.serviceLabel.utf8_label();
    out->service_id      = s.serviceId;
    out->label           = r->label_scratch.c_str();
    out->programme_type  = s.programType;
    out->language        = s.language;
    out->audio_type      = audioTypeFromComponents(r->receiver->getComponents(s));
}

extern "C" bool welle_receiver_get_service_at(welle_receiver_t* r, int index,
                                              welle_service_info_t* out) {
    if (!r || !r->receiver || !out) return false;
    auto list = r->receiver->getServiceList();
    if (index < 0 || index >= static_cast<int>(list.size())) return false;
    fill_service_info(r, list[index], out);
    return true;
}

extern "C" bool welle_receiver_get_service_by_id(welle_receiver_t* r,
                                                  uint32_t sId,
                                                  welle_service_info_t* out) {
    if (!r || !r->receiver || !out) return false;
    Service s = r->receiver->getService(sId);
    if (s.serviceId == 0) return false;
    fill_service_info(r, s, out);
    return true;
}
