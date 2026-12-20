# Rewave

**A fast, local-first desktop media player and non-destructive editing studio.**

[![License: GPL-3.0-or-later](https://img.shields.io/badge/License-GPL--3.0--or--later-blue.svg)](LICENSE)
[![Platform: macOS Apple Silicon](https://img.shields.io/badge/macOS-Apple%20Silicon-black.svg)](#building-the-macos-app--dmg)
[![Qt 6 / PySide6](https://img.shields.io/badge/UI-Qt%206%20%2F%20PySide6-41cd52.svg)](requirements.txt)

No Electron. No accounts. No analytics or telemetry. No background library scanner. Original media files are never overwritten.

<p align="center">
  <img src="docs/screenshots/start-recents.png" alt="Rewave start screen with recent media shelf" width="49%" />
  <img src="docs/screenshots/music-lyrics.png" alt="Rewave music playback with artwork backdrop, lyrics panel, and 300% soft-limited volume boost" width="49%" />
</p>
<p align="center">
  <img src="docs/screenshots/video-controls.png" alt="Rewave video controls, Picture-in-Picture button, volume boost, and frosted right-click context menu" width="49%" />
  <img src="docs/screenshots/freeform-crop.png" alt="Rewave freeform video crop with edge handles and corner brackets" width="49%" />
</p>

---

## Why Rewave

- **Fast & lean:** ~0.5 s startup, ~0.003% idle CPU, ~100 MB unique RAM, zero webviews or polling daemons.
- **Zero-install macOS bundle:** Ships with self-contained static arm64 `ffmpeg`/`ffprobe` and tiny native Apple Swift helpers (~100–146 KB each, 0 MB bundled AI weights) for offline speech transcription, frame OCR, and system media keys.
- **Non-destructive by design:** Every edit — clip, cut, crop, join, audio mix, equalize, or format export — writes a new verified copy to `~/Downloads/Rewave/` and never touches source bytes.

---

## Features

### Playback & Sound
- **Broad format support:** MP4, MOV, MKV, WebM, AVI, TS/M2TS, ProRes, FLAC, MP3, M4A/AAC, WAV, AIFF, OGG, Opus, CUE sheets, and local M3U/PLS playlists.
- **Real-time 0–300% soft-limited volume boost:** Powered by macOS `Accelerate` (`vDSP` + `vvtanhf` soft-knee limiter at −1 dBFS) for +18 dB boost without harsh digital clipping; zero overhead at `≤ 100%` and automatic safety reset to `100%` on track change.
- **10-band parametric equalizer & pitch shift:** Per-band frequency/width/gain, channel routing, balance, saved presets, ReplayGain / loudness matching, waveform view, and vocal reduction.
- **True Picture-in-Picture (`P`):** Frameless always-on-top floating window that joins all macOS Spaces and full-screen apps, hiding 100% of controls and window chrome until hovered.
- **Native macOS integration:** Prevents display sleep (`IOKit`) while video plays, responds to MacBook media keys (`F7`/`F8`/`F9`), AirPods controls, and Control Center Now Playing (`MediaPlayer.framework`), remembers window size/position across monitors, and registers in Finder **Open With** across all video, audio, and playlist formats.
- **Start screen recents:** Sleek, compact recent strip with cached video frame thumbnails, playback progress, 1-click resume, hover dismiss, and 1-click clear.

### Non-Destructive Editing & Comparison
- **Clip & Cut:** Smooth drag-to-scrub filmstrip, `I`/`O` in/out markers, multi-section removal, speed/fade/rotation/flip/straighten controls, and reusable `.rewave` edit plans.
- **Freeform Crop:** Click and drag anywhere on the video to draw a crop box freely, pull any of the 4 edges or corner brackets, pick aspect presets (`Freeform`, `Full`, `16:9`, `9:16`, `4:5`, `1:1`), or enter exact pixel bounds.
- **Side-by-side Video Compare:** Synchronized Split, Stack, Wipe, Overlay, and RGB Difference layouts with linked zoom/pan up to 8× and pair export.
- **Export & Utilities:** Join 2–24 videos, mix/replace audio tracks, save still frames or copy the current frame to clipboard (`⇧⌘C`), export frame ranges (PNG/JPG + timestamp CSV), contact sheets, GIFs, smaller MP4 / fit-to-size target MB, batch queue conversion, MKV stream repack, and damaged-file recovery.

### Native On-Device AI & Subtitles (0 MB Bundled Models)
- **Offline speech transcription:** On macOS 26+, uses Apple's native `SpeechAnalyzer` via a ~142 KB Swift helper (`rewave-transcribe`) to generate synced `.srt` subtitles offline with zero model downloads (falls back cleanly to local `whisper-cli`).
- **On-device frame OCR (`Read text`):** Uses Apple's `Vision` (`VNRecognizeTextRequest`) via a ~146 KB Swift helper (`rewave-ocr`) to read text straight from paused video frames (falls back to `tesseract` on other platforms).
- **Subtitles, Lyrics & Study:** Dual captions, live delay/rate sync, waveform boundary snapping, batch SRT/VTT/LRC/ASS conversion, embedded track extraction, timed lyric search, and Anki (`.apkg`) study card export.

### Queue, Bookmarks & Local Connectivity
- **Queue & Library Tools:** Non-recursive folder import, live search, favourites, smart playlists, song tag editing, chapter & CUE navigation, intro/outro & silence skipping, and timestamped bookmarks with CSV / frame / contact-sheet export.
- **Streams, Podcasts, Discs & LAN Sharing:** Local M3U + XMLTV station guides, RSS/Atom podcast downloader, unencrypted ISO/disc browser, 4–6 video synchronized grid, and temporary local Wi-Fi / DLNA casting.

---

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `Space` | Play / Pause |
| `P` | Toggle Picture-in-Picture |
| `F` | Toggle Full Screen |
| `Right-click` | Context menu (Play, PiP, Clip, Crop, Copy frame, Bookmark, Tools) |
| `I` / `O` | Set clip start / end |
| `M` | Add bookmark at current timestamp |
| `⇧⌘C` | Copy current video frame to clipboard |
| `T` | Open Tools panel |
| `Q` | Toggle Queue sidebar |
| `⌥ + Scroll` | Adjust volume (0–300%) |
| `Scroll` (vertical / horizontal) | Zoom toward pointer (up to 8×) / Seek |

All shortcuts can be customized inside **Tools → Playback → Keyboard shortcuts**.

---

## Running from Source

### Requirements
- **Python 3.10+**
- **FFmpeg & FFprobe** (in `PATH`, or bundled in `src/bin/` via `./scripts/fetch-ffmpeg.sh` on macOS Apple Silicon)
- **macOS Xcode Command Line Tools** *(optional, macOS only)* to compile the three native Swift helpers (`rewave-transcribe`, `rewave-ocr`, `librewave_nowplaying.dylib`)

### Setup & Launch

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# Optional (macOS Apple Silicon): compile native Swift helpers
swiftc -O -parse-as-library -target arm64-apple-macos13.0 src/native/ocr_mac.swift -o src/rewave-ocr
swiftc -O -emit-library -parse-as-library -target arm64-apple-macos13.0 \
  -Xlinker -install_name -Xlinker @rpath/librewave_nowplaying.dylib \
  src/native/mac_nowplaying.swift -o src/librewave_nowplaying.dylib
# macOS 26+ SDK only:
swiftc -O -parse-as-library -target arm64-apple-macos26.0 src/native/transcribe_mac.swift -o src/rewave-transcribe

python3 src/rewave.py
```

---

## Building the macOS App & DMG

To create a self-contained, zero-install Apple Silicon `Rewave.app` and drag-to-Applications `Rewave.dmg`:

```bash
# 1. Fetch official static arm64 ffmpeg & ffprobe into src/bin/
./scripts/fetch-ffmpeg.sh

# 2. Build an ad-hoc signed local bundle
./build.sh --dmg

# Or build, Hardened Runtime Developer ID sign, Apple notarize, and staple:
export REWAVE_NOTARY_PROFILE="your-notarytool-keychain-profile"
./build.sh --sign "Developer ID Application: Your Name (TEAMID)" --notarize --dmg
```

`build.sh` automatically compiles the native Swift helpers when `swiftc` is present, packages `Rewave.app` via [Rewave.spec](Rewave.spec), signs all nested Mach-O binaries inside-out with [entitlements.plist](entitlements.plist), registers `Rewave.app` with Launch Services (`lsregister`), and builds/notarizes `Rewave.dmg` when `--dmg` is passed.

---

## Project Layout

```text
Rewave/
├── src/
│   ├── rewave.py              # Main entry point, Desk export engine, Qt app lifecycle
│   ├── boost.py               # Real-time 0–300% Accelerate vDSP soft-limited volume boost
│   ├── studio.py              # Settings, favourites, bookmarks, recents & async thumbnails
│   ├── artwork.py             # Universal embedded & sidecar album cover art extraction
│   ├── tools_bin.py           # Bundled-first binary resolver for ffmpeg/ffprobe
│   ├── macwindow.py           # Cocoa frameless titlebar, cross-Space PiP, IOKit keep-awake
│   ├── macnative.py           # MediaPlayer Now Playing bridge, window geometry, clipboard frame
│   ├── *.py                   # Focused backend modules (EQ, capture, join, mix, captions, etc.)
│   ├── qml/
│   │   ├── Main.qml           # Primary UI stage, controls, Crop, PiP, Recents, menus
│   │   ├── *.qml              # Modular frosted-glass panels (Equalizer, RangePanel, Capture, etc.)
│   │   └── *.frag / *.qsb     # Custom Qt 6 shaders (glass, RGB difference, tools)
│   └── native/
│       ├── transcribe_mac.swift   # Native macOS 26+ Apple SpeechAnalyzer offline transcriber
│       ├── ocr_mac.swift          # Native macOS 13+ Apple Vision OCR helper
│       └── mac_nowplaying.swift   # Native macOS 13+ MediaPlayer / hardware media keys library
├── scripts/
│   └── fetch-ffmpeg.sh        # Fetches static arm64 ffmpeg/ffprobe for standalone macOS builds
├── docs/
│   ├── screenshots/           # Current UI screenshots
│   ├── Study-licenses.txt     # Bundled third-party notices for study card export
│   └── pycdlib-LICENSE.txt    # LGPL-2.1 license notice for pycdlib
├── build.sh                   # macOS PyInstaller + codesign + notarytool + DMG build script
├── Rewave.spec                # PyInstaller bundle & Info.plist (UTI / Finder Open With) spec
├── entitlements.plist         # macOS Hardened Runtime entitlements
├── requirements.txt           # Python dependencies
├── CONTRIBUTING.md
└── LICENSE                    # GNU GPL v3.0 or later
```

---

## Privacy & Safety

- **Zero telemetry:** Rewave makes no background network connections. Network requests happen only when you explicitly invoke subtitle search, stream/podcast playback, or local Wi-Fi sharing.
- **Strict subprocess isolation:** Media probes and exports restrict FFmpeg inputs with `-protocol_whitelist file,pipe` and validate every output before moving it atomically into place.
- **Non-destructive:** Source files are opened read-only; all exports write to separate files under `~/Downloads/Rewave/`.

---

## License & Third-Party Notices

Rewave is licensed under the **GNU General Public License v3.0 or later** — see [LICENSE](LICENSE).

Third-party components and licenses:
- **Qt 6 / PySide6** — LGPL v3 / GPL v3
- **FFmpeg / FFprobe** — LGPL v2.1+ / GPL v3 (when bundling GPL static builds via `scripts/fetch-ffmpeg.sh`)
- **Mutagen** — GPL v2+
- **genanki** — MIT (see [docs/Study-licenses.txt](docs/Study-licenses.txt))
- **pycdlib** — LGPL v2.1 (see [docs/pycdlib-LICENSE.txt](docs/pycdlib-LICENSE.txt))
