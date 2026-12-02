#ifndef COPENALPR_H
#define COPENALPR_H

/*
 * Tiny runtime loader for OpenALPR's C API (alpr_c.h).
 *
 * PlateScout does not link libopenalpr at build time. The library is opened
 * with dlopen() when the app starts, so the app builds and runs (with the
 * Apple Vision fallback engine) on machines where OpenALPR is not installed.
 */

#ifdef __cplusplus
extern "C" {
#endif

/// Opens libopenalpr at `path` and resolves its symbols.
/// Returns 1 on success, 0 on failure (with a message copied into `error`).
int psalpr_load_library(const char *path, char *error, int error_len);

/// 1 if a library is currently loaded.
int psalpr_library_loaded(void);

/// Creates an OpenALPR instance. Returns NULL if the library is not loaded.
void *psalpr_create(const char *country, const char *config_file, const char *runtime_dir);
int psalpr_is_loaded(void *instance);
void psalpr_set_country(void *instance, const char *country);
void psalpr_set_default_region(void *instance, const char *region);
void psalpr_set_detect_region(void *instance, int detect_region);
void psalpr_set_topn(void *instance, int topn);

/// Recognizes a tightly packed BGR (3 bytes per pixel) image.
/// Returns a JSON string that must be released with psalpr_free_string, or NULL.
char *psalpr_recognize_bgr(void *instance, const unsigned char *bgr, int width, int height,
                           int roi_x, int roi_y, int roi_width, int roi_height);

void psalpr_free_string(char *json);
void psalpr_destroy(void *instance);

#ifdef __cplusplus
}
#endif
#endif
