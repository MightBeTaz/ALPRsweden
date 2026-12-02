<p align="center"><img src="docs/icon.png" width="128" alt="PlateScout icon"></p>

# PlateScout

A native macOS app for Apple Silicon (M1–M5) that reads Swedish licence plates in real time with **OpenALPR** and looks them up through the **biluppgifter.se MCP server** (`https://biluppgifter.se/mcp/`). Results show up in a clean "quick view" card.

- **Real-time recognition:** OpenALPR (native arm64 build), with Apple Vision as a fallback when OpenALPR isn't installed.
- **Instant lookup:** make/model, year, type, colour, fuel, owner type and city, how long it has been owned, and whether it is **for sale right now** (price and market grade). Similar vehicles for sale are optional.
- **Any camera:** built-in FaceTime camera, USB/external webcams, and **iPhone Continuity Camera**. It switches to the iPhone automatically when the phone connects and falls back when it disconnects.
- **Viewfinder (diagnostics):** shows the exact frame OpenALPR analysed, with detection boxes, the candidate list, confidence, timings, raw JSON and a log. Use it when a plate won't read.
- **Modern, minimal UI:** five themes, light/dark/system mode, custom accent colour, corner radius, typeface and compact layout. Every colour comes from one token file, so it's easy to match a website.
- **Smart de-duplication:** a plate must be read in several frames before it counts, and a parked car won't trigger a lookup on every frame.
- **History:** recent scans with the camera's crop of each plate, saved locally.

> Only Swedish registration numbers are supported by biluppgifter.se. Owner **names and addresses are never returned** by the API; biluppgifter.se shows them only after BankID login on their site.

---

## Requirements

| | |
|---|---|
| Mac | Apple Silicon (M1, M2, M3, M4, M5) |
| macOS | 14 Sonoma or newer (Continuity Camera needs macOS 13+, and the app targets 14) |
| Tools | Xcode 16+ (or the Xcode Command Line Tools with Swift 5.10+), [Homebrew](https://brew.sh) |
| iPhone (optional) | iOS 16+ for Continuity Camera, same Apple ID, Wi-Fi and Bluetooth on |

## Quick start

```bash
git clone https://github.com/MightBeTaz/ALPRsweden.git
```

```bash
cd ALPRsweden
```

1. **Install OpenALPR** (native arm64, about 10–20 min the first time because Homebrew builds or downloads OpenCV):

   ```bash
   make openalpr
   ```

   This installs into `~/.platescout/openalpr` and finishes with a smoke test that should print `ABC12D`. Details are in [How OpenALPR is built](#how-openalpr-is-built).

2. **Build and launch the app:**

   ```bash
   make run
   ```

   This creates `build/PlateScout.app` and opens it. To copy it to `/Applications`, run:

   ```bash
   make install
   ```

3. Allow camera access when macOS asks. Point a camera at a plate. The vehicle card appears within a second or two.

You can skip step 1 to try the app first: it then uses Apple Vision. The toolbar shows which engine is running.

### Developing

```bash
open Package.swift          # opens in Xcode, then pick the "PlateScout" scheme and Run
```

```bash
make dev                    # swift run (debug)
```

```bash
make test                   # unit tests, plus the OpenALPR integration test if it is installed
```

```bash
make test-live              # also calls the real biluppgifter.se MCP server
```

The Info.plist is embedded in the executable, so camera permission also works under `swift run` and Xcode.

---

## Using PlateScout

### Main window

```
┌──────────────┬───────────────────────────────────────────────┐
│ ▶ live cam   │  [S| ABC 12D]                 [camera crop]   │
│ (boxes)      │  Volvo XC60 T6                                │
│              │  2021 · Personbil · svart · Laddhybrid        │
│ 🔍 look up   │                                               │
│              │  YEAR   TYPE   COLOUR   FUEL                  │
│ RECENT       │  OWNER  LOCATION  OWNED SINCE  MARKET         │
│ ABC 12D …    │                                               │
│ KLM 234 …    │  [Listed for sale: 539 900 kr · 7.2/10]       │
│              │  [Open on biluppgifter.se] [Owner (BankID)]   │
└──────────────┴───────────────────────────────────────────────┘
```

- **Toolbar:** status pill (Live/Paused and the engine), camera picker, Scan/Pause, **Diagnostics** menu, Settings.
- **Sidebar:** live preview (double-click opens the viewfinder), a manual plate lookup field, and history (right-click a row to look it up again, copy, open, or remove).
- **Detail:** everything biluppgifter.se returned, with buttons to open the vehicle page or the BankID owner page.

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘R | Start or pause scanning |
| ⌥⌘V | Open the viewfinder |
| ⌘, | Settings |

### Viewfinder (diagnostics sub-menu)

Open it from **Toolbar › Diagnostics › Open Viewfinder**, **Scanner › Diagnostics › Open Viewfinder**, ⌥⌘V, or by double-clicking the live preview.

It shows **the exact frame handed to OpenALPR** (after downscaling), so you can see what the engine sees:

- **Detections:** green boxes are valid Swedish plates. Orange boxes are plate-like regions whose text did not match a Swedish format.
- **Candidates:** every OCR alternative OpenALPR produced, with confidence, ✓ (valid format), 🪄 (valid after OCR correction such as `8→B` or `0→O`) and template-match markers.
- **Stats:** camera fps, analysed fps, frame time, engine time and analysis resolution.
- **Filters:** grayscale and high contrast, to judge glare and contrast.
- **Freeze:** holds a frame so you can inspect it. **Save frame…** exports a PNG.
- **Raw output:** OpenALPR's JSON for the last frame.
- **Log:** engine loading, camera switches, confirmations and lookup errors.
- **Engine:** library path, config, runtime data, country/region, and a reload button.

### iPhone as camera (Continuity Camera)

1. iPhone on iOS 16+, signed in to the same Apple ID as the Mac, with Wi-Fi and Bluetooth on.
2. Mount the phone in landscape, locked, with the rear camera facing the road (a MagSafe mount works well).
3. It appears in the camera menu as **"iPhone (Continuity)"**. With *Settings › Camera › Switch to iPhone automatically* on (the default), PlateScout switches to the phone as soon as it connects. If the phone disconnects, it falls back to another camera.

The iPhone's rear camera usually gives much better plate reads than a webcam: sharper, better exposure, and less motion blur.

USB and other external cameras appear as **External**. Use *Refresh* in the camera menu if a newly plugged camera does not show up right away.

---

## Settings

| Tab | What you can change |
|---|---|
| **Appearance** | Theme (Studio, Midnight, Paper, Nordic, Signal), Light/Dark/System, custom accent colour (picker or hex), typeface (standard, rounded, mono, serif), corner radius, compact layout, live preview |
| **Camera** | Camera, auto-switch to iPhone, resolution (720p/1080p/4K), mirror preview, plate boxes on preview |
| **Recognition** | Engine (Automatic / OpenALPR / Vision), OpenALPR prefix, country/region (`eu`/`se`), frames analysed per second, analysis width, minimum confidence, frames needed to confirm, cooldown per plate, personalised plates, region of interest |
| **Lookup** | MCP endpoint, auto lookup, sound, owner info, for-sale check, similar vehicles, cache time, history size, clear cache/history, reset |

Settings are stored in `UserDefaults` (`PlateScout.preferences.v1`). History is stored in `~/Library/Application Support/PlateScout/history.json`.

### Matching your website's look

All colours, radii and type come from **`Sources/PlateScout/Theme/Theme.swift`**. To match a website, edit the `studio` preset there (or add a new one) with your site's background, surface, border, text and accent colours. The steps are in [docs/THEMING.md](docs/THEMING.md).

---

## How it works

```
Camera (AVFoundation: built-in / USB / Continuity)
   │ BGRA frames
   ▼
RecognitionPipeline ── throttle (fps) ── vImage downscale + BGRA→BGR
   │
   ├─ OpenALPR (libopenalpr via dlopen, country eu, region se, top-10 candidates)
   └─ Apple Vision (fallback)
   │
   ▼
SwedishPlate  ── validate ABC123 / ABC12D, fix OCR confusions, pick best candidate
   ▼
PlateStabilizer ── N hits within 2 s, then a cooldown per plate
   ▼
BiluppgifterService (MCP over Streamable HTTP)
   ├─ get_vehicle
   ├─ get_vehicle_owner
   └─ search_vehicle_classifieds (regnr → is it for sale? / make → similar)
   ▼
SwiftUI quick view + history
```

More detail is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

### How OpenALPR is built

OpenALPR's last release predates Apple Silicon, Tesseract 5 and the 2019 Swedish plate format. `scripts/install-openalpr.sh` makes it work on modern macOS:

1. `brew install cmake pkgconf tesseract leptonica` plus **`opencv@4`** (keg-only, sits next to Homebrew's OpenCV 5). OpenALPR's plate detector finds noticeably fewer plates on OpenCV 5 (38/40 vs 25/40 on our synthetic benchmark), so OpenCV 4 is preferred. If `opencv@4` is unavailable (Homebrew plans to disable it in July 2027), the script falls back to OpenCV 5. Force either with `OPENCV=4` or `OPENCV=5`.
2. Clones OpenALPR at a pinned commit (`736ab0e`).
3. Applies `scripts/openalpr/patch-openalpr.sh`:
   - replaces the broken `FindTesseract.cmake`, which looked for headers Tesseract 4/5 no longer ship, with a pkg-config version;
   - builds as C++17, which Tesseract 5 headers need;
   - adds the **2019 Swedish format `ABC12D`** to `eu.patterns`. Without this, OpenALPR "corrects" `ABC12D` into `ABC120`;
   - OpenCV 5 support: uses `CascadeClassifier` from the contrib module `xobjdetect`, drops a removed C-API header, replaces the mixed-type `Mat_` comma initializers, and builds raw-pixel images directly (all guarded so OpenCV 4 still builds).
4. Builds native arm64 and installs to `~/.platescout/openalpr` (`lib/`, `etc/openalpr/openalpr.conf`, `share/openalpr/runtime_data`).
5. Runs a smoke test on `scripts/assets/sample-ABC12D.jpg`.

To install elsewhere, run the line below and then set the prefix in *Settings › Recognition*:

```bash
PREFIX=/opt/openalpr ./scripts/install-openalpr.sh
```

The app loads `libopenalpr` at runtime with `dlopen`, so it builds and runs without OpenALPR installed. It looks in this order: the custom prefix, `$PLATESCOUT_OPENALPR_PREFIX`, `~/.platescout/openalpr`, `PlateScout.app/Contents/Resources/openalpr`, `/opt/homebrew`, `/usr/local`.

---

## Troubleshooting

The full guide is [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md). The most common problems:

| Problem | Fix |
|---|---|
| Toolbar says **Apple Vision** instead of OpenALPR | Run `make openalpr`, then *Diagnostics › Reload Engine*. The viewfinder's *Engine* and *Log* tabs say why OpenALPR didn't load. |
| No camera prompt or black preview | *System Settings › Privacy & Security › Camera* → enable PlateScout. Quit any app that is using the camera. |
| iPhone not listed | Same Apple ID, Wi-Fi and Bluetooth on, phone locked and nearby. Check that Continuity Camera is enabled on the phone (*Settings › General › AirPlay & Continuity*). Then click *Refresh* in the camera menu. |
| Plates detected but not read | Open the viewfinder. If the text is under ~25 px tall, move closer or raise *Analysis width*. Orange boxes mean the text didn't match a Swedish format. |
| Same car keeps triggering | Raise *Ignore same plate for* (cooldown). |
| "No vehicle found" | Usually a misread. Check the candidates in the viewfinder, or type the plate in the sidebar. |

## Privacy and legal

- Video is processed **on your Mac**. Only the plate text is sent, to biluppgifter.se, when looking a vehicle up.
- Looking up vehicle and owner information falls under Swedish/EU privacy law (GDPR). Use the app for legitimate purposes only.
- **OpenALPR is licensed under AGPL-3.0.** PlateScout loads it dynamically and doesn't include its code in this repository. If you ever distribute PlateScout together with OpenALPR, AGPL obligations apply.

## Project layout

```
Package.swift                 SwiftPM package (macOS 14+, arm64)
Sources/
  PlateScout/                 SwiftUI app
    App/                      App entry, AppModel, Preferences
    Camera/                   AVFoundation capture + device discovery (Continuity, USB)
    Recognition/              Frame conversion, OpenALPR/Vision engines, pipeline
    Theme/                    Design tokens + styles
    Views/                    Main window, detail card, viewfinder, settings
  PlateScoutCore/             Platform-neutral logic (also builds on Linux)
    MCPClient.swift           Streamable-HTTP MCP client (JSON + SSE)
    BiluppgifterService.swift Combines MCP tools into a VehicleReport, with caching
    SwedishPlate.swift        Plate validation + OCR correction
    PlateStabilizer.swift     Multi-frame confirmation + cooldown
    OpenALPRResponse.swift    OpenALPR JSON model
    OpenALPREngine.swift      OpenALPR locator + Swift wrapper
  COpenALPR/                  C shim that dlopens libopenalpr
Tests/PlateScoutCoreTests/    Unit + integration tests with real OpenALPR/MCP fixtures
scripts/
  install-openalpr.sh         Build OpenALPR for Apple Silicon
  openalpr/                   Patches applied to OpenALPR
  build-app.sh                Build + sign PlateScout.app
Resources/                    Info.plist, entitlements, app icon
docs/                         Architecture, theming, troubleshooting
```
