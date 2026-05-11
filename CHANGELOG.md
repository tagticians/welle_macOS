# Changelog

All notable changes to DAB++ will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
