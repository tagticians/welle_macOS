# DAB++

Native macOS and iOS DAB+ radio receiver — Apple-platform UI on top of the [welle.io](https://github.com/AlbrechtL/welle.io) decoder backend.

Listen to DAB+ broadcasts via an `rtl_tcp` server (typically a low-cost RTL-SDR dongle sitting on a Raspberry Pi or NAS), with a SwiftUI interface that looks at home next to Apple Music or Mail.

## Status

Personal-use radio receiver. Builds and runs on Apple Silicon Macs and on iOS 17+. **Not on the App Store and never will be** — GPL-2.0 is incompatible with the App Store's distribution terms. Direct download only.

## Why this exists

[welle.io](https://github.com/AlbrechtL/welle.io) is the reference open-source DAB+ receiver, and its decoder backend is excellent. But its **macOS support stalled at v2.4 (October 2022) and the published `.dmg` is Intel-only** — there's no signed, notarized, Apple Silicon-native installer. Building from source on an M-series Mac works fine and the Qt-based GUI runs, but it doesn't feel like a Mac app, and there's no iOS/iPadOS build at all.

DAB++ exists to close that gap:

- A **native SwiftUI interface** that behaves like Apple Music or Mail, not like a Qt app squinting at macOS.
- **Apple Silicon native** (arm64) from day one — no Rosetta, no Intel binary.
- **Single codebase** for macOS, iOS, and iPadOS, sharing the same Swift views and the same welle.io decoder. (tvOS is plausible later — the architecture supports it.)
- The C++ DSP work (OFDM demodulation, FIC/MSC decoding, MOT, audio decoders) is reused verbatim from welle.io. All the credit for "it actually decodes DAB+" goes there; this project is the Apple-platform shell around it.

This is not a fork in the political sense — it's a complementary frontend. Upstream welle.io is still the place to go for the Qt GUI, Linux, Windows, Android, and the maintained codebase. If your platform isn't Apple, use welle.io directly.

## Features

- Connects to any `rtl_tcp` server over TCP (typically on a NAS or single-board computer with an RTL-SDR dongle).
- Full DAB+ decode: DAB (MP2) and DAB+ (AAC) audio, MOT slideshow album art, dynamic labels, ensemble + service metadata.
- Channel sweep across DAB Band III channels 5A–13F.
- Persistent station list — scan once, listen always.
- Favorites pinned to the top of the list.
- Per-channel color coding so the eye groups related stations.
- Search/filter by name or channel.
- Toggle to hide stations whose names haven't been decoded yet.
- Auto-reconnect on launch.
- Focus-mode that hides everything except the player.
- macOS: 3-column NavigationSplitView (sidebar / library / Now Playing inspector).
- iOS: TabView with mini-player above the tab bar, expand-to-sheet full player.

## Requirements

- macOS 14+ or iOS 17+.
- An `rtl_tcp` server reachable on your network. Common setups: RTL-SDR USB dongle on a Linux box (Pi, NAS) running `rtl_tcp -a 0.0.0.0`.
- Apple Silicon Mac (no Intel builds shipped).

## Install

### Download the macOS .dmg

Grab the latest `DAB++-x.y.dmg` from [Releases](../../releases). Open it, drag `DAB++.app` to Applications.

Because the app isn't notarized (intentional — GPL distribution doesn't go through Apple), macOS Gatekeeper will refuse to open it the first time. To open it once:

1. Right-click `DAB++.app` → **Open**
2. Click **Open** in the Gatekeeper dialog.

This permission persists; subsequent launches work normally.

### Build from source

Clone, open the Xcode project, build.

```bash
git clone https://github.com/tagticians/welle_macOS.git
cd welle_macOS
open WelleSwiftApp/WelleSwiftApp.xcodeproj
```

Then in Xcode:

- **macOS**: pick **My Mac** as the destination → ⌘R.
- **iOS Simulator**: pick e.g. **iPhone 15 Pro** → ⌘R.
- **iOS device**: see the [Apple docs on free signing](https://developer.apple.com/documentation/xcode/running-your-app-in-simulator-or-on-a-device). For a paid developer account you can run the app indefinitely; free signing expires after 7 days.

No external dependencies — the welle.io C++ backend (with its own bundled `faad2`, `mpg123`, `fec`, `kiss_fft`) is vendored in `welle.io/`.

## Architecture

```
DAB++/
├── welle.io/                # Vendored welle.io source (patched)
├── WelleSwift/              # Swift Package
│   └── Sources/
│       ├── WelleCore/       # C++ welle.io backend + C ABI shim
│       ├── WelleRadio/      # Swift wrapper (Observable state, AVAudioEngine sink, type-safe bridge)
│       └── WelleSwiftDemo/  # CLI smoke test
└── WelleSwiftApp/           # Xcode project (macOS + iOS targets)
    └── WelleApp/            # SwiftUI views
```

- **WelleCore** compiles welle.io's C++ DSP code into a static library and exposes a small C ABI (`welle_receiver_create`, `welle_receiver_play_service`, etc.).
- **WelleRadio** wraps that C ABI in Swift-idiomatic types — `RadioCore`, `RadioState` (an `@Observable`), `AudioPlayer` (AVAudioEngine sink).
- **WelleSwiftApp** is the SwiftUI app — views compose on top of `WelleRadio`.

## Source code modifications to welle.io

Per GPL-2.0 §2(a), modifications to upstream are disclosed:

- `welle.io/src/input/rtl_tcp.cpp` — Patched the `agcThread` lifecycle in `restart()` / `stop()` / `receiveAndReconnect()` to avoid a `std::terminate` race that triggered on stop-then-play sequences. Threads are now detached + flag-driven rather than joined.

## License

GPL-2.0-or-later.

DAB++ is a derivative work of [welle.io](https://github.com/AlbrechtL/welle.io), which is itself licensed GPL-2.0+. Per GPL §2(b), the combined work must be distributed under the same terms. See [LICENSE](LICENSE) for the full text.

This is why DAB++ can never be distributed via the Mac or iOS App Store: Apple's distribution terms (anti-tampering, copy restrictions) are "additional restrictions" that GPL forbids.

## Credits

- **[welle.io](https://github.com/AlbrechtL/welle.io)** — the DAB+ decoder this app is built on.
  Copyright © 2017–2025 Albrecht Lohofener, Matthias P. Braendli, Jan van Katwijk, and contributors.
- Welle.io itself is based on prior art including SDR-J (Jan van Katwijk), libfaad (Ahead Software AG), mpg123 (Michael Hipp), KISS FFT (Mark Borgerding), and libfec (Phil Karn). See `welle.io/AUTHORS` for the full list.

## Source for binary releases

The complete corresponding source for every `.dmg` shipped from this repo's [Releases](../../releases) page is the repository contents at the tag matching that release. GPL-2.0 §3(a) is satisfied by this co-location.

## Contributing

Issues and pull requests welcome. By contributing, you agree your contributions are licensed under GPL-2.0-or-later.
