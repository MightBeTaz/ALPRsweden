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

# 4. OpenCV 5: the Haar/LBP CascadeClassifier (OpenALPR's plate detector) moved
#    from objdetect to the contrib module xobjdetect (same cv:: names). Homebrew's
#    opencv formula ships contrib. Guarded on CV_VERSION_MAJOR so OpenCV 4 still works.
for h in "$SRC"/src/openalpr/detection/detector{cpu,morph,ocl,cuda}.h; do
  [[ -f "$h" ]] || continue
  grep -q "PlateScout: OpenCV 5" "$h" && continue
  perl -pi -e 's{^#include "opencv2/objdetect/objdetect.hpp"\s*$}{#include "opencv2/core/version.hpp"\n#if CV_VERSION_MAJOR >= 5  // PlateScout: OpenCV 5 moved CascadeClassifier to contrib\n#include "opencv2/xobjdetect.hpp"\n#else\n#include "opencv2/objdetect/objdetect.hpp"\n#endif\n}' "$h"
done

# 5. OpenCV 5 removed the legacy C API headers. linefinder.cpp includes core_c.h
#    but uses nothing from it.
perl -pi -e 's{^#include <opencv2/core/core_c.h>\s*$}{// PlateScout: core_c.h removed (unused; gone in OpenCV 5)\n}' \
  "$SRC/src/openalpr/textdetection/linefinder.cpp"

# 6. OpenCV 5 removed the mixed-type Mat_ comma initializer
#    (Mat_<double>(3,3) << 1, 0.5f, ...). prewarp.cpp uses it for its
#    projection matrices; rewrite those to an initializer-list helper that
#    works on OpenCV 4 and 5.
PW="$SRC/src/openalpr/prewarp.cpp"
if ! grep -q "ps_mat(" "$PW"; then
  perl -0pi -e 's{\(Mat_<double>\((\d+),\s*(\d+)\)\s*<<(.*?)\);}{ps_mat($1, $2, {$3});}gs' "$PW"
  perl -0pi -e 's{(namespace alpr\n\{\n)}{$1\n  // PlateScout: OpenCV 5 dropped the mixed-type Mat_ comma initializer.\n  static cv::Mat ps_mat(int rows, int cols, std::initializer_list<double> values)\n  {\n    return cv::Mat(cv::Mat_<double>(values)).reshape(1, rows).clone();\n  }\n}' "$PW"
fi

# 7. Raw-pixel API (used by PlateScout): OpenALPR wraps the buffer as an
#    N x 1 Mat and reshapes it, which yields the wrong geometry on OpenCV 5.
#    Construct the H x W x C Mat directly instead (identical on OpenCV 4).
perl -0pi -e 's{cv::Mat imgData = cv::Mat\(arraySize, 1, CV_8U, pixelData\);\s*cv::Mat (\w+) = imgData\.reshape\(bytesPerPixel, imgHeight\);}{cv::Mat $1(imgHeight, imgWidth, CV_MAKETYPE(CV_8U, bytesPerPixel), pixelData);  // PlateScout: OpenCV 5 safe}g' \
  "$SRC/src/openalpr/alpr_impl.cpp"

echo "OpenALPR patched: $SRC"
