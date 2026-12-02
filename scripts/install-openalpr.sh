#!/usr/bin/env bash
# Builds and installs OpenALPR for PlateScout on Apple Silicon (M1–M5).
#
#   ./scripts/install-openalpr.sh            # installs to ~/.platescout/openalpr
#   PREFIX=/opt/openalpr ./scripts/install-openalpr.sh
#
# What it does:
#   1. Installs build dependencies with Homebrew (cmake, pkgconf, opencv, tesseract, leptonica).
#   2. Clones OpenALPR at a pinned commit.
#   3. Applies PlateScout's patches (Tesseract 5 / C++17 / Swedish 2019 plate format).
#   4. Builds a native arm64 libopenalpr and installs it with its config + runtime data.
#   5. Runs a recognition smoke test on a sample Swedish plate.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
PREFIX="${PREFIX:-$HOME/.platescout/openalpr}"
WORK="${WORK:-$HOME/.platescout/build}"
OPENALPR_REPO="https://github.com/openalpr/openalpr.git"
OPENALPR_REF="736ab0e608cf9b20d92f36a873bb1152240daa98"   # master, 2020-07-30 (2.3.0)
JOBS="$( (sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4) )"

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

OS="$(uname -s)"
if [[ "$OS" == "Darwin" ]]; then
  [[ "$(uname -m)" == "arm64" ]] || say "Note: not running natively on Apple Silicon ($(uname -m)). Building for this machine's architecture."
  command -v brew >/dev/null || die "Homebrew is required. Install it from https://brew.sh and re-run."
  say "Installing build dependencies with Homebrew (OpenCV is large, this can take a while)…"
  brew install cmake pkgconf opencv tesseract leptonica
  BREW="$(brew --prefix)"
  EXTRA_CMAKE=(
    -DCMAKE_PREFIX_PATH="$BREW"
    -DOpenCV_DIR="$(brew --prefix opencv)/lib/cmake/opencv4"
    -DCMAKE_OSX_ARCHITECTURES="$(uname -m)"
    -DCMAKE_MACOSX_RPATH=ON
    -DCMAKE_INSTALL_NAME_DIR="$PREFIX/lib"
    -DCMAKE_INSTALL_RPATH="$PREFIX/lib"
  )
  export PKG_CONFIG_PATH="$BREW/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
elif [[ "$OS" == "Linux" ]]; then
  say "Linux detected (for development/tests). Expecting: cmake pkg-config libopencv-dev libtesseract-dev libleptonica-dev libcurl4-openssl-dev"
  EXTRA_CMAKE=(-DCMAKE_INSTALL_RPATH="$PREFIX/lib")
else
  die "Unsupported OS: $OS"
fi

mkdir -p "$WORK"
SRC="$WORK/openalpr"
if [[ ! -d "$SRC/.git" ]]; then
  say "Cloning OpenALPR…"
  git clone --quiet "$OPENALPR_REPO" "$SRC"
fi
say "Checking out pinned OpenALPR commit ${OPENALPR_REF:0:10}…"
git -C "$SRC" fetch --quiet origin "$OPENALPR_REF" 2>/dev/null || git -C "$SRC" fetch --quiet origin
git -C "$SRC" checkout --quiet --force "$OPENALPR_REF"
git -C "$SRC" clean -fdxq -e build

say "Applying PlateScout patches…"
"$HERE/openalpr/patch-openalpr.sh" "$SRC"

say "Configuring (prefix: $PREFIX)…"
rm -rf "${SRC:?}/build"
cmake -S "$SRC/src" -B "$SRC/build" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_INSTALL_SYSCONFDIR="$PREFIX/etc" \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DWITH_DAEMON=OFF -DWITH_TESTS=OFF -DWITH_UTILITIES=OFF \
  -DWITH_BINDING_JAVA=OFF -DWITH_BINDING_PYTHON=OFF -DWITH_BINDING_GO=OFF \
  -Wno-dev "${EXTRA_CMAKE[@]}"

say "Building with $JOBS jobs…"
cmake --build "$SRC/build" -j "$JOBS"

say "Installing…"
cmake --install "$SRC/build"

LIB="$(ls "$PREFIX"/lib/libopenalpr.{dylib,so} 2>/dev/null | head -1 || true)"
[[ -n "$LIB" ]] || die "Build finished but libopenalpr was not installed into $PREFIX/lib"

say "Smoke test: recognising scripts/assets/sample-ABC12D.jpg"
OUT="$("$PREFIX/bin/alpr" --config "$PREFIX/etc/openalpr/openalpr.conf" -c eu -p se -n 5 \
        "$HERE/assets/sample-ABC12D.jpg" 2>&1 || true)"
echo "$OUT" | head -8
if echo "$OUT" | grep -q "ABC12D"; then
  say "OpenALPR works ✅  ($LIB)"
else
  say "OpenALPR is installed but the smoke test did not read ABC12D. Check the output above."
fi

cat <<MSG

PlateScout will find OpenALPR automatically at:
  $PREFIX
If you used a custom PREFIX, set it in PlateScout › Settings › Recognition › OpenALPR prefix.
MSG
