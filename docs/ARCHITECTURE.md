# Architecture

## Targets

| Target | Platform | Purpose |
|---|---|---|
| `PlateScout` | macOS 14+ | SwiftUI app: camera, engines, UI |
| `PlateScoutCore` | macOS + Linux | Plate logic, OpenALPR JSON + wrapper, MCP client, lookup service |
| `COpenALPR` | macOS + Linux | ~100 lines of C that `dlopen` libopenalpr and forward its C API |
| `PlateScoutCoreTests` | macOS + Linux | Unit tests, fixtures captured from real OpenALPR and biluppgifter.se output |

The core builds on Linux, so CI can run the real OpenALPR integration test there with the same install script used on the Mac.

## Frame path

1. **`CameraManager`** (AVFoundation) discovers `.builtInWideAngleCamera`, `.continuityCamera`, `.external` and `.deskViewCamera` devices. It listens for `wasConnected`/`wasDisconnected` notifications to auto-switch to an iPhone and to fall back when a camera disappears. It delivers 32BGRA frames on a background queue, with `alwaysDiscardsLateVideoFrames`. The live preview is a separate `AVCaptureVideoPreviewLayer`, so it stays smooth even while recognition is busy.
2. **`RecognitionPipeline`** drops frames to *Max fps*, then **`FrameConverter`** (vImage) downscales to *Analysis width* and converts BGRA→BGR in reused buffers.
3. **Engine:**
   - `OpenALPRPlateEngine` → `OpenALPRRecognizer` → `COpenALPR` → `openalpr_recognize_rawimage` (country `eu`, default region `se`, top 10 candidates, optional ROI). The JSON is parsed by `OpenALPRResponse`.
   - `VisionPlateEngine` → `VNRecognizeTextRequest`, merging split "ABC" + "123" fragments.
4. **`SwedishPlate.best`** scores every candidate: valid `ABC123`/`ABC12D` text keeps its confidence, and each OCR correction (`8→B`, `O→0`, `I→1`, …) costs 6 points. Personalised plates are optional.
5. **`PlateStabilizer`** confirms a plate after *N* reads within 2 s above *min confidence*, then mutes it for the cooldown.
6. Results go to the main actor as a `PipelineOutput`. When the viewfinder is open, this includes a copy of the analysed frame, plus a crop of each confirmed plate.

## Lookup path

`BiluppgifterService` (actor) → `MCPClient` (actor):

- Streamable HTTP transport: JSON-RPC `POST`, response as `application/json` or `text/event-stream` (SSE).
- Lazy `initialize` + `notifications/initialized`. Keeps the `Mcp-Session-Id` if issued, and re-initializes once on HTTP 404.
- Tools used, run in parallel:
  - `get_vehicle {regnrOrVin}` → `VehicleInfo` (name, modelYear, type, color, fuel, url)
  - The app only calls `get_vehicle` now. Owner and market tools are supported by the core library but disabled (privacy; market data was always empty).
- `PoliceChecker` reads the public vehicle page (hidden WebKit, no login) for the status items only (police flag, road-use status, theft notice) → `VehiclePageFacts`, translated by `SwedishTerms`.
- Results come from `structuredContent`. Tool errors (`isError: true`) become messages on the report.
- Reports are cached per plate (default 15 min), and concurrent lookups of the same plate share one request.

## State

- `AppModel` (`@MainActor @Observable`) owns everything and is injected with `.environment`.
- `PreferencesStore` keeps one `Codable` `Preferences` value in `UserDefaults`. Decoding is field by field, so new settings never wipe old ones.
- History (`ScanRecord`, including the full `VehicleReport` and a PNG crop) is stored as JSON in Application Support.

## Why `dlopen`?

- The app builds and runs without OpenALPR. It falls back to Vision.
- There's no link-time dependency on Homebrew paths, so upgrading OpenALPR doesn't require rebuilding the app.
- OpenALPR is AGPL. Keeping it a separately installed, dynamically loaded component keeps the boundary clear.
