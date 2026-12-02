# PlateScout replacement for OpenALPR's FindTesseract.cmake
#
# Tesseract 4/5 no longer install the internal headers (publictypes.h,
# thresholder.h, platform.h) that the original module looks for, so it always
# fails on modern Homebrew. This version asks pkg-config instead.
#
# Defines: Tesseract_FOUND, Tesseract_INCLUDE_DIRS, Tesseract_LIBRARIES

find_package(PkgConfig REQUIRED)
pkg_check_modules(TESSERACT_PC REQUIRED tesseract)
pkg_check_modules(LEPT_PC REQUIRED lept)

find_library(Tesseract_LIB NAMES tesseract HINTS ${TESSERACT_PC_LIBRARY_DIRS})
find_library(Leptonica_LIB NAMES leptonica lept HINTS ${LEPT_PC_LIBRARY_DIRS})

set(Tesseract_INCLUDE_DIRS ${TESSERACT_PC_INCLUDE_DIRS} ${LEPT_PC_INCLUDE_DIRS})
set(Tesseract_LIBRARIES ${Tesseract_LIB} ${Leptonica_LIB})

include(FindPackageHandleStandardArgs)
find_package_handle_standard_args(Tesseract DEFAULT_MSG Tesseract_LIB Leptonica_LIB)
mark_as_advanced(Tesseract_LIB Leptonica_LIB)
