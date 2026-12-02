#!/usr/bin/env bash
# Applies PlateScout's compatibility patches to an OpenALPR source checkout.
#   usage: patch-openalpr.sh <path-to-openalpr-checkout>
# Idempotent: safe to run more than once. Uses perl (ships with macOS) so it
# behaves the same with BSD and GNU tools.
set -euo pipefail
SRC="${1:?usage: patch-openalpr.sh <openalpr-checkout>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$SRC/src/CMakeLists.txt" ]] || { echo "Not an OpenALPR checkout: $SRC" >&2; exit 1; }

# 1. Tesseract 4/5 dropped the internal headers the stock finder needs -> use pkg-config.
cp "$HERE/FindTesseract.cmake" "$SRC/src/cmake_modules/FindTesseract.cmake"

# 2. Tesseract 5 headers need C++17; the stock CMake pins C++11.
perl -pi -e 's/-std=c\+\+11/-std=c++17/g; s/CMAKE_CXX_STANDARD 11/CMAKE_CXX_STANDARD 17/g' "$SRC/src/CMakeLists.txt"

# 3. Swedish plates: OpenALPR only knows the pre-2019 format ABC123. Since 2019
#    the last character may also be a letter (ABC12D).
PAT="$SRC/runtime_data/postprocess/eu.patterns"
if ! grep -q "$(printf 'se\t@@@##@')" "$PAT"; then
  perl -0pi -e 's/^(se\t@@@###\n)/$1se\t\@\@\@##\@\n/m' "$PAT"
fi

echo "OpenALPR patched: $SRC"
