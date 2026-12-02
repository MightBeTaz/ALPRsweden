#include "copenalpr.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Mirrors struct AlprCRegionOfInterest from OpenALPR's alpr_c.h. */
struct AlprCRegionOfInterest { int x; int y; int width; int height; };

typedef void *(*init_fn)(const char *, const char *, const char *);
typedef int (*is_loaded_fn)(void *);
typedef void (*set_str_fn)(void *, const char *);
typedef void (*set_int_fn)(void *, int);
typedef char *(*recognize_raw_fn)(void *, unsigned char *, int, int, int, struct AlprCRegionOfInterest);
typedef void (*free_str_fn)(char *);
typedef void (*cleanup_fn)(void *);

static void *g_handle = NULL;
static init_fn p_init;
static is_loaded_fn p_is_loaded;
static set_str_fn p_set_country, p_set_default_region;
static set_int_fn p_set_detect_region, p_set_topn;
static recognize_raw_fn p_recognize_raw;
static free_str_fn p_free_str;
static cleanup_fn p_cleanup;

static void set_error(char *error, int len, const char *msg) {
    if (error && len > 0) { snprintf(error, (size_t)len, "%s", msg ? msg : "unknown error"); }
}

int psalpr_load_library(const char *path, char *error, int error_len) {
    if (g_handle) { return 1; }
    void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!h) { set_error(error, error_len, dlerror()); return 0; }

#define RESOLVE(var, type, name) \
    var = (type)dlsym(h, name); \
    if (!var) { set_error(error, error_len, "missing symbol " name); dlclose(h); return 0; }

    RESOLVE(p_init, init_fn, "openalpr_init")
    RESOLVE(p_is_loaded, is_loaded_fn, "openalpr_is_loaded")
    RESOLVE(p_set_country, set_str_fn, "openalpr_set_country")
    RESOLVE(p_set_default_region, set_str_fn, "openalpr_set_default_region")
    RESOLVE(p_set_detect_region, set_int_fn, "openalpr_set_detect_region")
    RESOLVE(p_set_topn, set_int_fn, "openalpr_set_topn")
    RESOLVE(p_recognize_raw, recognize_raw_fn, "openalpr_recognize_rawimage")
    RESOLVE(p_free_str, free_str_fn, "openalpr_free_response_string")
    RESOLVE(p_cleanup, cleanup_fn, "openalpr_cleanup")
#undef RESOLVE

    g_handle = h;
    return 1;
}

int psalpr_library_loaded(void) { return g_handle != NULL; }

void *psalpr_create(const char *country, const char *config_file, const char *runtime_dir) {
    if (!g_handle) { return NULL; }
    return p_init(country, config_file, runtime_dir);
}

int psalpr_is_loaded(void *instance) { return (g_handle && instance) ? p_is_loaded(instance) : 0; }
void psalpr_set_country(void *instance, const char *country) { if (g_handle && instance) p_set_country(instance, country); }
void psalpr_set_default_region(void *instance, const char *region) { if (g_handle && instance) p_set_default_region(instance, region); }
void psalpr_set_detect_region(void *instance, int detect_region) { if (g_handle && instance) p_set_detect_region(instance, detect_region); }
void psalpr_set_topn(void *instance, int topn) { if (g_handle && instance) p_set_topn(instance, topn); }

char *psalpr_recognize_bgr(void *instance, const unsigned char *bgr, int width, int height,
                           int roi_x, int roi_y, int roi_width, int roi_height) {
    if (!g_handle || !instance || !bgr) { return NULL; }
    struct AlprCRegionOfInterest roi = { roi_x, roi_y, roi_width, roi_height };
    return p_recognize_raw(instance, (unsigned char *)bgr, 3, width, height, roi);
}

void psalpr_free_string(char *json) {
    if (!json) { return; }
    /* OpenALPR allocates with malloc; its own free helper is preferred when present. */
    if (g_handle && p_free_str) { p_free_str(json); } else { free(json); }
}

void psalpr_destroy(void *instance) { if (g_handle && instance) p_cleanup(instance); }
