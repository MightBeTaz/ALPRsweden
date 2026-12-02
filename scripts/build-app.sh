#!/usr/bin/env bash
# Builds PlateScout.app (native arm64) into ./build/.
#
#   ./scripts/build-app.sh             # build ./build/PlateScout.app
#   ./scripts/build-app.sh --install   # ...and copy it to /Applications
#   ./scripts/build-app.sh --open      # ...and launch it
#
# Signing: ad-hoc by default (fine for your own Mac). To sign with a Developer
# ID, set CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)".
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
INSTALL=0; OPEN=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --open) OPEN=1 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

[[ "$(uname -s)" == "Darwin" ]] || { echo "PlateScout.app can only be built on macOS." >&2; exit 1; }
ARCH="$(uname -m)"   # arm64 on Apple Silicon

echo "==> Building release binary ($ARCH)…"
swift build -c release --arch "$ARCH" --product PlateScout
BIN_DIR="$(swift build -c release --arch "$ARCH" --show-bin-path)"

APP="$ROOT/build/PlateScout.app"
echo "==> Assembling $APP"
rm -rf "${APP:?}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/PlateScout" "$APP/Contents/MacOS/PlateScout"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# SwiftPM resource bundles, if any target ever gains resources.
find "$BIN_DIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$APP/Contents/Resources/" \;

IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "$IDENTITY" == "-" ]]; then
  echo "==> Signing (ad-hoc)…"
  codesign --force --sign - --entitlements "$ROOT/Resources/PlateScout.entitlements" "$APP"
else
  echo "==> Signing as $IDENTITY…"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" \
    --entitlements "$ROOT/Resources/PlateScout.entitlements" "$APP"
fi
codesign --verify --verbose=1 "$APP"

if [[ $INSTALL == 1 ]]; then
  DEST="/Applications/PlateScout.app"
  echo "==> Installing to $DEST"
  rm -rf "${DEST:?}"
  ditto "$APP" "$DEST"
  APP="$DEST"
fi

echo "✅ Built $APP"
if [[ $OPEN == 1 ]]; then open "$APP"; fi
