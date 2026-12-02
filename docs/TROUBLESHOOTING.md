# Troubleshooting

Start with the **viewfinder** (⌥⌘V). Its *Log* and *Engine* tabs answer most questions.

## OpenALPR

**The status pill says "Apple Vision" or "No engine".**
OpenALPR wasn't found or failed to load. The log shows the reason. Common causes:

- Not installed. Run `make openalpr`.
- Installed to a custom prefix. Set *Settings › Recognition › OpenALPR prefix*.
- Homebrew libraries were upgraded after building (e.g. `brew upgrade opencv` changed the dylib version). The log then says *Library not loaded: …libopencv…*. Rebuild with `make openalpr`.
- After changing the prefix to a *different* library, restart the app. A process can only load one libopenalpr.

**`make openalpr` fails.**

- `no type named 'CascadeClassifier' in namespace 'cv'`: you're on an older copy of the script that didn't support OpenCV 5. Pull the latest version and re-run `make openalpr`.
- `Could not find a package configuration file provided by "OpenCV"`: run `brew reinstall opencv`, then retry.
- `Package 'tesseract' not found`: run `brew install pkgconf tesseract leptonica`.
- `Compatibility with CMake < 3.5 has been removed`: the script already passes `-DCMAKE_POLICY_VERSION_MINIMUM=3.5`. Make sure you're on the latest script, or `brew upgrade cmake`.
- To force an OpenCV version: `OPENCV=4 make openalpr` or `OPENCV=5 make openalpr`. OpenCV 4 gives better detection.
- Build output and sources are in `~/.platescout/build/openalpr`. You can delete that folder to start from scratch.

**Check OpenALPR by hand:**

```bash
~/.platescout/openalpr/bin/alpr --config ~/.platescout/openalpr/etc/openalpr/openalpr.conf -c eu -p se scripts/assets/sample-ABC12D.jpg
```

## Recognition quality

| Symptom in the viewfinder | Fix |
|---|---|
| No boxes at all | Plate too small or blurry. Use 4K + *Analysis width: Full* (defaults), set *Detection sensitivity* to High/Maximum, try 2× digital zoom (🔍 in the top bar), or check the ROI. |
| Orange box with garbage text | Glare or angle. Set *Contrast enhancement* to Strong, turn on *Expose and focus on the scan area*, reduce the angle, and avoid direct sunlight on the plate. |
| Correct text, never confirmed | Lower *Minimum confidence* or set *Confirm after* to 1 frame. |
| Correct plate looked up again and again | Raise the cooldown (*Ignore same plate for*). |
| Personalised plates ignored | Enable *Accept personalised plates*. Expect more false reads. |
| High CPU use | 4K at full width is demanding. Lower *Max frames analysed / s* (4–6 is plenty), or set *Analysis width* to 1920 (distant plates then need zoom). |

## Cameras

- **No prompt / black preview:** *System Settings › Privacy & Security › Camera* → enable PlateScout. If you ran it from Xcode or `swift run`, the permission belongs to that host app (Xcode/Terminal).
- **"Could not use … It may be in use by another app":** close FaceTime, Zoom, Photo Booth, browsers using the camera, etc.
- **iPhone missing:** same Apple ID, Wi-Fi and Bluetooth on, phone locked, nearby and not in use by another app. *Settings › General › AirPlay & Continuity › Continuity Camera* must be on. Click *Refresh* in the camera menu.
- **The app keeps switching to the iPhone:** turn off *Switch to iPhone automatically*.

## Lookups

- **"No vehicle found":** the plate doesn't exist (usually a misread) or isn't Swedish. Compare against the candidates in the viewfinder.
- **Network errors:** check that `https://biluppgifter.se/mcp/` is reachable. You can test with:

  ```bash
  curl -s -X POST https://biluppgifter.se/mcp/ -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
  ```

- **Stale data:** *Diagnostics › Clear Lookup Cache*, or *Refresh* on the vehicle card.
- **Owner names:** never available through the API by design. Use *Owner details (BankID)* to open biluppgifter.se.

## Police alert

- **Never triggers:** check *Settings › Lookup › Police alert* is on. The Viewfinder *Log* shows `Police check for … failed: timed out` if biluppgifter.se didn't load within 15 s.
- **"Needs a one-time verification":** Cloudflare wants a human check. Click *Verify…* and complete it once.
- **Test it:** type a plate biluppgifter.se flags as police (its vehicle page says *Kan tillhöra Polisen*) into the sidebar.

## Resetting

- Settings: *Settings › Lookup › Reset all settings*, or run:

  ```bash
  defaults delete app.platescout.PlateScout
  ```

- History: *Scanner › Clear History…* or delete `~/Library/Application Support/PlateScout/history.json`.
