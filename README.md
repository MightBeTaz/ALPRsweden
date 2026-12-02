<p align="center"><img src="docs/icon.png" width="128" alt="PlateScout icon"></p>

# PlateScout

A native macOS app for Apple Silicon (M1–M5) that reads Swedish licence plates in real time with **OpenALPR** and looks them up through the **biluppgifter.se MCP server** (`https://biluppgifter.se/mcp/`). Results show up in a clean "quick view" card.

- **Real-time recognition:** OpenALPR (native arm64 build), with Apple Vision as a fallback when OpenALPR isn't installed.
- **Instant lookup:** make/model, year, type, colour and fuel from the MCP API. The public vehicle page adds the status items, which appear a moment later: **road use** (registered or off the road), **stolen** and **police**. Everything is shown in English. **No owner details are ever fetched or shown.**
- **Police alert:** a red pulsing border around the window when biluppgifter.se flags the vehicle as *"Kan tillhöra Polisen"*. This covers marked **and unmarked** cars, without login or owner data (see [Police alert](#police-alert)).
- **Any camera:** built-in FaceTime camera, USB/external webcams, and **iPhone Continuity Camera**. It switches to the iPhone automatically when the phone connects and falls back when it disconnects.
- **Viewfinder (diagnostics):** shows the exact frame OpenALPR analysed, with detection boxes, the candidate list, confidence, timings, raw JSON and a log. Use it when a plate won't read.
- **Bold, dark, editorial UI:** oversized type, numbered sections and hairline rules. A slim custom top bar holds a **colour wheel** that sets the app's single accent colour. You also get a short launch intro, ASCII details, light animations, a collapsible and resizable sidebar, and a layout that adapts down to **phone-width windows** (the sidebar becomes a slide-over drawer).
- **Smart de-duplication:** a plate must be read in several frames before it counts, and a parked car won't trigger a lookup on every frame.
- **History:** recent scans with the camera's crop of each plate, saved locally. Times tick every second for the first minute, then in 5-second steps.

> Only Swedish registration numbers are supported by biluppgifter.se.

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
│ ▞▚ PLATESCOUT│  [S| ABC 12D]  POLICE          [camera crop]  │
│ ▶ live cam   │  Volvo XC60 II B5 AWD                         │
│ > look up…   │  2022 — PASSENGER CAR — BLACK — DIESEL        │
│              │  [01] VEHICLE ─────────────────────────────── │
│ [01] RECENT  │  MODEL YEAR                             2022  │
│ ABC 12D 5s   │  FUEL                                 Diesel  │
│ KLM 234 1m05s│  [02] STATUS ──────────────────────────────── │
│              │  ROAD USE            Registered for road use  │
│              │  STOLEN          No report on biluppgifter.se │
└──────────────┴───────────────────────────────────────────────┘
```

- **Top bar (32 pt, drag to move, double-click to zoom):** sidebar toggle, status pill, camera picker, Scan/Pause, **colour wheel** (accent colour), **Diagnostics** menu, Settings.
- **Phone-width windows (< 700 pt):** the sidebar turns into a slide-over drawer, the top bar shows icons only, and the vehicle view scales its type down.
- **Sidebar:** live preview (double-click opens the viewfinder), a manual plate lookup field, and history (right-click a row to look it up again or remove it). Drag its edge to resize (double-click resets), or hide it with ⌃⌘S.
- **Detail:** `[01] Vehicle` specs and `[02] Status` (road use, stolen, police). It scales to fit the window's width *and* height, so the whole list is visible without scrolling, even in fullscreen.

### Police alert

biluppgifter.se shows *"Kan tillhöra Polisen — Nuvarande ägare ser ut att vara Polismyndigheten"* on vehicles it believes belong to the police, marked or unmarked. Its MCP API doesn't expose that flag, so for each **confirmed** plate PlateScout:

1. opens the **public, logged-out** vehicle page in a hidden WebKit view (images, fonts, media and third-party scripts are blocked, so it's quick),
2. reads only the status items: the police banner, the road-use status and any explicit "reported stolen" notice, never the owner section,
3. caches the answer for 24 hours.

When the banner is present, the window gets a pulsing red border and a `[!] P O L I S [!]` banner (with an optional sound) for 20 s, adjustable in *Settings › Lookup*. The vehicle card shows a red **POLIS** badge, and the history row is tagged.

If Cloudflare ever asks for a human check, a *"Police check needs a one-time verification"* prompt appears. Click **Verify…**, complete the check once in the window that opens, and the cookie is reused afterwards.

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘R | Start or pause scanning |
| ⌃⌘S | Show or hide the sidebar |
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

## Range, contrast and IR

### Why distant plates were missed

Stock OpenALPR shrinks every frame to **1280×720 before looking for plates**, and ignores plates under **65 px wide** in that shrunken image. On a 4K frame, a plate had to be about 195 px wide (~5% of the frame) before it could trigger. PlateScout now generates a tuned OpenALPR config (`~/Library/Application Support/PlateScout/openalpr.tuned.conf`) that keeps the full resolution. It also captures in 4K and analyses at full width by default.

Synthetic benchmark (60 4K scenes, plates detected out of 10):

| Plate width in 4K frame | 60 px | 80 px | 100 px | 130 px | 160 px | 200 px |
|---|---|---|---|---|---|---|
| Before (1280 px, stock) | 0 | 0 | 0 | 0 | 0 | 0 |
| Full res + sensitivity *High* | 0 | 0 | 2 | **9** | **8** | 6 |
| + 2× digital zoom | 1 | **5** | 2 | 6 | 4 | 7 |

### What you can adjust (Settings › Recognition › Range & image, plus the 🔍 menu in the top bar)

- **Digital zoom (1×–3×):** crops around the scan area (your ROI, or the frame centre) and enlarges it before recognition, so distant plates clear the detector's minimum size. The preview zooms with it. Use it when plates appear in a known part of the view (e.g. a lane), because anything outside the crop is ignored.
- **Detection sensitivity:** *High* (default) finds smaller and fainter plates than stock OpenALPR. *Maximum* finds even more, with more false boxes.
- **Contrast enhancement:** before reading, compresses bright skies and reflections, lifts shadows, removes colour, adds contrast and sharpens small characters. Runs on the GPU. *Normal* by default; try *Strong* against low sun or at night.
- **Expose and focus on the scan area:** asks the camera to meter on the zoom/ROI centre instead of the whole scene, so a bright sky doesn't leave the plate dark. Works only on cameras that support it. The viewfinder shows *Metering: Scan area* or *Camera auto*.

### Can I use IR like real ALPR cameras?

Not with the iPhone or a normal webcam. Professional ALPR cameras use an **infrared illuminator (850 or 940 nm)** and an **IR-pass filter**. The retroreflective plate bounces the IR straight back, so the plate is bright while the rest of the scene goes dark. They also use a very short shutter to freeze moving cars. iPhones and webcams have an **IR-cut filter** that blocks exactly that light, and Continuity Camera doesn't expose the iPhone's Face ID/LiDAR IR hardware.

If you want that setup, use a **USB (UVC) camera** with built-in IR LEDs and a switchable IR-cut filter. PlateScout supports these as an *External* camera, with no changes needed. Look for:

- **UVC/USB, not IP-only.** Many "LPR cameras" only stream over the network (RTSP), which PlateScout doesn't read yet.
- **850 nm IR LEDs** (brighter than 940 nm, with a faint red glow) or a separate IR illuminator.
- A **varifocal lens** (e.g. 5–50 mm), so plates at your distance are at least ~130 px wide.
- A **fast shutter / global shutter** or a "WDR/BLC" mode, against motion blur and backlight.

## Settings

| Tab | What you can change |
|---|---|
| **Appearance** | Theme (Noir, Studio, Midnight, Paper, Nordic, Signal), Light/Dark/System, custom accent colour (picker or hex), typeface (standard, rounded, mono, serif), corner radius, compact layout, live preview |
| **Camera** | Camera, auto-switch to iPhone, resolution (720p/1080p/4K), mirror preview, plate boxes on preview |
| **Recognition** | Engine (Automatic / OpenALPR / Vision), OpenALPR prefix, country/region (`eu`/`se`), frames analysed per second, analysis width, minimum confidence, frames needed to confirm, cooldown per plate, personalised plates, region of interest |
| **Lookup** | MCP endpoint, auto lookup, sound, **police alert** (on/off, border duration, sound), cache time, history size, clear cache/history, reset |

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
   └─ get_vehicle
PoliceChecker (hidden WebKit, public vehicle page → police flag, road status, stolen)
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
- PlateScout never fetches or displays owner details. The police check reads a single public flag from the logged-out vehicle page.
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
