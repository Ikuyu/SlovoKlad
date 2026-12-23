#ifndef SLOVOKLAD_HARFBUZZ_FREETYPE_RENDERER_H
#define SLOVOKLAD_HARFBUZZ_FREETYPE_RENDERER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SKRenderer SKRenderer;
typedef struct SKRenderResult SKRenderResult;

typedef struct {
    uint32_t glyph_id;
    uint32_t cluster;
    int32_t x_advance;
    int32_t y_advance;
    int32_t x_offset;
    int32_t y_offset;
    int32_t x;
    int32_t y;
    int32_t bitmap_left;
    int32_t bitmap_top;
    uint32_t bitmap_width;
    uint32_t bitmap_rows;
} SKGlyphInfo;

/*
 * Create one renderer and retain its FreeType library, face, and HarfBuzz font.
 * pixel_size is in pixels and must be between 8 and 256. Glyphs are loaded
 * from outlines (FT_LOAD_NO_BITMAP) and grayscale-rasterized by FreeType.
 * hinting_mode: 0=normal, 1=light, 2=none.
 * The renderer is not thread-safe; serialize calls to render/destroy.
 */
SKRenderer *sk_renderer_create(
    const char *font_path,
    uint32_t pixel_size,
    char *error_message,
    size_t error_capacity
);

/*
 * Shape and rasterize one logical-order UTF-8 run.
 * direction must be "ltr" or "rtl"; script/language use HarfBuzz tags
 * such as "Arab"/"ar" or "Hebr"/"he".
 * The returned result is owned by the caller and must be destroyed.
 */
int sk_renderer_render(
    SKRenderer *renderer,
    const char *utf8,
    size_t utf8_length,
    const char *script,
    const char *direction,
    const char *language,
    uint32_t pixel_size,
    uint32_t hinting_mode,
    uint8_t red,
    uint8_t green,
    uint8_t blue,
    SKRenderResult **result,
    char *error_message,
    size_t error_capacity
);

void sk_renderer_destroy(SKRenderer *renderer);
void sk_render_result_destroy(SKRenderResult *result);

uint32_t sk_render_result_width(const SKRenderResult *result);
uint32_t sk_render_result_height(const SKRenderResult *result);
const uint8_t *sk_render_result_pixels(const SKRenderResult *result);
size_t sk_render_result_pixel_bytes(const SKRenderResult *result);
size_t sk_render_result_glyph_count(const SKRenderResult *result);
const SKGlyphInfo *sk_render_result_glyphs(const SKRenderResult *result);

#ifdef __cplusplus
}
#endif

#endif
