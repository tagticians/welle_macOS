# Changelog

All notable changes to DAB++ will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.0] - 2026-05-11

### Added
- **iOS support is now functional.** All the connection-path issues
  that made the iPhone build effectively unusable are fixed:
  - `NSLocalNetworkUsageDescription` + ATS exception so iOS allows
    plain TCP to local/Tailscale addresses.
  - `AVAudioSession` configured at launch so `AVAudioEngine` can
    actually emit audio on iOS (was silent before).
  - All blocking C calls moved to `Task.detached`, eliminating
    main-thread blocking that risked the iOS watchdog killing the app.
  - First-attempt retry: the iOS "Allow Local Network?" dialog fires
    *during* the first connect attempt, so the first attempt always
    failed silently. The app now retries once after 1 s.
- Hardened Runtime enabled (required for notarization and any
  non-direct-development distribution channel).
- Settings UX: input fields use `LabeledContent` for native iOS
  Settings row layout. Keyboard "Next"/"Go" submit labels.
  `host:port` pasted into the Host field auto-splits.
- Cancel button replaces the Connect button while connecting,
  with an inline spinner. Connection is interruptible at any point.

### Fixed
- `state.connection` flips to `.connected` the moment the rtl_tcp
  socket is established, not only when welle.io achieves DAB signal
  lock. Previously the "Connecting…" chip could be stuck for 10+ s
  on marginal channels even though the connection itself was fine.
- `set_input_rtl_tcp` is now idempotent. Auto-connect on launch and
  a manual Settings → Connect tap no longer fight over the receiver
  in a "connect → tear down → reconnect" loop.

## [0.1.0] - 2026-05-11

### Added
- Initial public release.
- macOS + iOS targets sharing the same SwiftUI codebase.
- rtl_tcp input, DAB+ playback via welle.io C++ backend.
- Channel scan across DAB Band III (5A–13F).
- Station list with favorites, search, per-channel color tags, filter for unnamed stations.
- Now Playing inspector (macOS) / mini-player + sheet (iOS) with MOT slideshow art.
- Persistent station database (UserDefaults).
- Auto-connect on launch.
- Focus mode (hide library, full-window player).
- GPL-2.0+ compliance: license text, source attribution, modification disclosure in
  Settings → About & Credits.

### Modified from upstream welle.io
- Patched `src/input/rtl_tcp.cpp` agcThread lifecycle to fix `std::terminate` race
  triggered on stop/restart.
