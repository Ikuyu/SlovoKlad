#include "harfbuzz_freetype_renderer.h"

#include <hb.h>
#include <hb-ft.h>
#include <ft2build.h>
#include FT_FREETYPE_H

#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SK_MAX_GLYPHS 10000u
#define SK_MAX_WIDTH 16384
#define SK_MAX_HEIGHT 4096
#define SK_PADDING 2
#define SK_FT_LOAD_FLAGS (FT_LOAD_DEFAULT | FT_LOAD_NO_BITMAP)

struct SKRenderer {
    FT_Library library;
    FT_Face face;
    hb_font_t *font;
};

struct SKRenderResult {
    uint32_t width;
    uint32_t height;
    uint8_t *pixels;
    size_t pixel_bytes;
    size_t glyph_count;
    SKGlyphInfo *glyphs;
};

typedef struct {
    uint8_t *pixels;
    uint32_t width;
    uint32_t rows;
    int32_t x;
    int32_t y;
    uint8_t pixel_mode;
} SKGlyphBitmap;

static void sk_set_error(char *destination, size_t capacity, const char *message) {
    if (!destination || capacity == 0) return;
    snprintf(destination, capacity, "%s", message ? message : "Unknown renderer error.");
}

static int32_t sk_floor_26_6(int64_t value) {
    double pixels = floor((double)value / 64.0);
    if (pixels < INT32_MIN) return INT32_MIN;
    if (pixels > INT32_MAX) return INT32_MAX;
    return (int32_t)pixels;
}

static uint8_t sk_bitmap_coverage(const SKGlyphBitmap *glyph,
                                  uint32_t x, uint32_t y) {
    const uint8_t *row = glyph->pixels + (size_t)y * glyph->width;
    if (glyph->pixel_mode == FT_PIXEL_MODE_MONO) {
        return (row[x >> 3] & (0x80u >> (x & 7u))) ? 255 : 0;
    }
    return row[x];
}

SKRenderer *sk_renderer_create(const char *font_path, uint32_t pixel_size,
                               char *error_message, size_t error_capacity) {
    if (!font_path || !font_path[0]) {
        sk_set_error(error_message, error_capacity, "A font path is required.");
        return NULL;
    }
    if (pixel_size < 8 || pixel_size > 256) {
        sk_set_error(error_message, error_capacity, "Pixel size must be between 8 and 256.");
        return NULL;
    }

    SKRenderer *renderer = calloc(1, sizeof(*renderer));
    if (!renderer) {
        sk_set_error(error_message, error_capacity, "Could not allocate renderer state.");
        return NULL;
    }

    if (FT_Init_FreeType(&renderer->library)) {
        sk_set_error(error_message, error_capacity, "Could not initialize FreeType.");
        goto failure;
    }
    if (FT_New_Face(renderer->library, font_path, 0, &renderer->face)) {
        sk_set_error(error_message, error_capacity, "Could not load the font with FreeType.");
        goto failure;
    }
    if (FT_Set_Pixel_Sizes(renderer->face, 0, pixel_size)) {
        sk_set_error(error_message, error_capacity, "Could not set the FreeType font size.");
        goto failure;
    }

    renderer->font = hb_ft_font_create_referenced(renderer->face);
    if (!renderer->font || hb_font_get_empty() == renderer->font) {
        sk_set_error(error_message, error_capacity, "Could not create the HarfBuzz FreeType font.");
        goto failure;
    }
    hb_ft_font_set_load_flags(renderer->font, SK_FT_LOAD_FLAGS);
    sk_set_error(error_message, error_capacity, "");
    return renderer;

failure:
    sk_renderer_destroy(renderer);
    return NULL;
}

void sk_renderer_destroy(SKRenderer *renderer) {
    if (!renderer) return;
    if (renderer->font) hb_font_destroy(renderer->font);
    if (renderer->face) FT_Done_Face(renderer->face);
    if (renderer->library) FT_Done_FreeType(renderer->library);
    free(renderer);
}

void sk_render_result_destroy(SKRenderResult *result) {
    if (!result) return;
    free(result->pixels);
    free(result->glyphs);
    free(result);
}

int sk_renderer_render(SKRenderer *renderer, const char *utf8,
                       size_t utf8_length, const char *script,
                       const char *direction, const char *language,
                       uint32_t pixel_size, uint32_t hinting_mode,
                       uint8_t red, uint8_t green,
                       uint8_t blue, SKRenderResult **result_out,
                       char *error_message, size_t error_capacity) {
    hb_buffer_t *buffer = NULL;
    SKGlyphBitmap *bitmaps = NULL;
    SKRenderResult *result = NULL;
    int status = 0;
    unsigned int bitmap_count = 0;
    int min_x = 0, min_y = 0, max_x = 0, max_y = 0;
    int have_ink = 0;
    int64_t pen_x = 0, pen_y = 0;
    FT_Int32 load_flags = SK_FT_LOAD_FLAGS;

    if (result_out) *result_out = NULL;
    if (!renderer || !utf8 || !script || !direction || !language || !result_out) {
        sk_set_error(error_message, error_capacity, "Renderer, text, script, direction, language, and result output are required.");
        return 0;
    }
    if (utf8_length > INT_MAX) {
        sk_set_error(error_message, error_capacity, "UTF-8 run is too long.");
        return 0;
    }
    if (pixel_size < 8 || pixel_size > 256) {
        sk_set_error(error_message, error_capacity, "Pixel size must be between 8 and 256.");
        return 0;
    }
    if (hinting_mode > 2) {
        sk_set_error(error_message, error_capacity, "Hinting mode must be 0 (normal), 1 (light), or 2 (none).");
        return 0;
    }
    if (hinting_mode == 1) load_flags = FT_LOAD_NO_BITMAP | FT_LOAD_TARGET_LIGHT;
    if (hinting_mode == 2) load_flags = FT_LOAD_NO_BITMAP | FT_LOAD_NO_HINTING;
    if (strcmp(direction, "rtl") != 0 && strcmp(direction, "ltr") != 0) {
        sk_set_error(error_message, error_capacity, "Direction must be 'rtl' or 'ltr'.");
        return 0;
    }

    if (FT_Set_Pixel_Sizes(renderer->face, 0, pixel_size)) {
        sk_set_error(error_message, error_capacity, "Could not set the FreeType font size.");
        return 0;
    }
    hb_ft_font_set_load_flags(renderer->font, load_flags);
    hb_ft_font_changed(renderer->font);

    buffer = hb_buffer_create();
    if (!buffer || !hb_buffer_allocation_successful(buffer)) {
        sk_set_error(error_message, error_capacity, "Could not allocate a HarfBuzz buffer.");
        goto cleanup;
    }

    hb_buffer_add_utf8(buffer, utf8, (int)utf8_length, 0, (int)utf8_length);
    hb_buffer_set_direction(buffer, strcmp(direction, "rtl") == 0
                                      ? HB_DIRECTION_RTL : HB_DIRECTION_LTR);
    hb_buffer_set_script(buffer, hb_script_from_string(script, -1));
    hb_buffer_set_language(buffer, hb_language_from_string(language, -1));
    hb_shape(renderer->font, buffer, NULL, 0);

    unsigned int glyph_count = 0;
    hb_glyph_info_t *infos = hb_buffer_get_glyph_infos(buffer, &glyph_count);
    hb_glyph_position_t *positions = hb_buffer_get_glyph_positions(buffer, &glyph_count);
    if (!infos || !positions || glyph_count == 0 || glyph_count > SK_MAX_GLYPHS) {
        sk_set_error(error_message, error_capacity, "HarfBuzz returned no glyphs or an unreasonable glyph count.");
        goto cleanup;
    }

    result = calloc(1, sizeof(*result));
    bitmaps = calloc(glyph_count, sizeof(*bitmaps));
    if (!result || !bitmaps) {
        sk_set_error(error_message, error_capacity, "Could not allocate render result.");
        goto cleanup;
    }
    bitmap_count = glyph_count;
    result->glyphs = calloc(glyph_count, sizeof(*result->glyphs));
    if (!result->glyphs) {
        sk_set_error(error_message, error_capacity, "Could not allocate glyph metadata.");
        goto cleanup;
    }
    result->glyph_count = glyph_count;

    for (unsigned int i = 0; i < glyph_count; i++) {
        if (FT_Load_Glyph(renderer->face, infos[i].codepoint, load_flags) ||
            FT_Render_Glyph(renderer->face->glyph, FT_RENDER_MODE_NORMAL)) {
            sk_set_error(error_message, error_capacity, "FreeType could not rasterize a shaped glyph.");
            goto cleanup;
        }

        FT_Bitmap *bitmap = &renderer->face->glyph->bitmap;
        SKGlyphBitmap *entry = &bitmaps[i];
        SKGlyphInfo *info = &result->glyphs[i];

        info->glyph_id = infos[i].codepoint;
        info->cluster = infos[i].cluster;
        info->x_advance = positions[i].x_advance;
        info->y_advance = positions[i].y_advance;
        info->x_offset = positions[i].x_offset;
        info->y_offset = positions[i].y_offset;
        info->bitmap_left = renderer->face->glyph->bitmap_left;
        info->bitmap_top = renderer->face->glyph->bitmap_top;
        info->bitmap_width = bitmap->width;
        info->bitmap_rows = bitmap->rows;

        int32_t origin_x = sk_floor_26_6(pen_x + positions[i].x_offset);
        int32_t origin_y = sk_floor_26_6(pen_y + positions[i].y_offset);
        int64_t glyph_x = (int64_t)origin_x + info->bitmap_left;
        int64_t glyph_y = -(int64_t)origin_y - info->bitmap_top;
        if (glyph_x < INT32_MIN || glyph_x > INT32_MAX ||
            glyph_y < INT32_MIN || glyph_y > INT32_MAX) {
            sk_set_error(error_message, error_capacity, "Glyph position exceeds supported coordinates.");
            goto cleanup;
        }
        entry->x = (int32_t)glyph_x;
        entry->y = (int32_t)glyph_y;
        entry->width = bitmap->width;
        entry->rows = bitmap->rows;
        entry->pixel_mode = bitmap->pixel_mode;
        info->x = entry->x;
        info->y = entry->y;

        if (entry->width && entry->rows) {
            if (bitmap->pixel_mode != FT_PIXEL_MODE_GRAY &&
                bitmap->pixel_mode != FT_PIXEL_MODE_MONO) {
                sk_set_error(error_message, error_capacity, "Only grayscale and monochrome glyph bitmaps are supported.");
                goto cleanup;
            }

            size_t bytes = (size_t)entry->width * entry->rows;
            entry->pixels = malloc(bytes);
            if (!entry->pixels) {
                sk_set_error(error_message, error_capacity, "Could not allocate a glyph bitmap.");
                goto cleanup;
            }

            for (uint32_t row = 0; row < entry->rows; row++) {
                const uint8_t *source;
                if (bitmap->pitch >= 0) {
                    source = bitmap->buffer + (size_t)row * (uint32_t)bitmap->pitch;
                } else {
                    source = bitmap->buffer +
                        (size_t)(entry->rows - 1 - row) * (uint32_t)(-bitmap->pitch);
                }

                if (entry->pixel_mode == FT_PIXEL_MODE_GRAY) {
                    for (uint32_t col = 0; col < entry->width; col++) {
                        unsigned int value = source[col];
                        if (bitmap->num_grays > 1 && bitmap->num_grays != 256) {
                            value = value * 255u / (bitmap->num_grays - 1u);
                        }
                        entry->pixels[(size_t)row * entry->width + col] = (uint8_t)value;
                    }
                } else {
                    memcpy(entry->pixels + (size_t)row * entry->width,
                           source, (entry->width + 7u) / 8u);
                }
            }

            int gx0 = entry->x, gy0 = entry->y;
            int gx1 = gx0 + (int)entry->width;
            int gy1 = gy0 + (int)entry->rows;
            if (!have_ink) {
                min_x = gx0; min_y = gy0; max_x = gx1; max_y = gy1;
                have_ink = 1;
            } else {
                if (gx0 < min_x) min_x = gx0;
                if (gy0 < min_y) min_y = gy0;
                if (gx1 > max_x) max_x = gx1;
                if (gy1 > max_y) max_y = gy1;
            }
        }

        pen_x += positions[i].x_advance;
        pen_y += positions[i].y_advance;
    }

    if (!have_ink) {
        sk_set_error(error_message, error_capacity, "The shaped run contains no visible glyph pixels.");
        goto cleanup;
    }

    int width = max_x - min_x + SK_PADDING * 2;
    int height = max_y - min_y + SK_PADDING * 2;
    if (width <= 0 || height <= 0 || width > SK_MAX_WIDTH || height > SK_MAX_HEIGHT) {
        sk_set_error(error_message, error_capacity, "Rendered image dimensions exceed supported limits.");
        goto cleanup;
    }

    result->width = (uint32_t)width;
    result->height = (uint32_t)height;
    result->pixel_bytes = (size_t)result->width * result->height * 4u;
    result->pixels = calloc(1, result->pixel_bytes);
    if (!result->pixels) {
        sk_set_error(error_message, error_capacity, "Could not allocate RGBA canvas.");
        goto cleanup;
    }

    for (unsigned int i = 0; i < glyph_count; i++) {
        SKGlyphBitmap *glyph = &bitmaps[i];
        SKGlyphInfo *info = &result->glyphs[i];
        info->x = glyph->x - min_x + SK_PADDING;
        info->y = glyph->y - min_y + SK_PADDING;
        if (!glyph->pixels) continue;

        int start_x = info->x;
        int start_y = info->y;
        for (uint32_t y = 0; y < glyph->rows; y++) {
            for (uint32_t x = 0; x < glyph->width; x++) {
                uint8_t coverage = sk_bitmap_coverage(glyph, x, y);
                if (!coverage) continue;
                size_t offset = ((size_t)(start_y + (int)y) * result->width +
                                 (size_t)(start_x + (int)x)) * 4u;
                unsigned int old_alpha = result->pixels[offset + 3];
                unsigned int alpha = coverage + old_alpha * (255u - coverage) / 255u;
                result->pixels[offset] = red;
                result->pixels[offset + 1] = green;
                result->pixels[offset + 2] = blue;
                result->pixels[offset + 3] = (uint8_t)alpha;
            }
        }
    }

    *result_out = result;
    result = NULL;
    sk_set_error(error_message, error_capacity, "");
    status = 1;

cleanup:
    if (bitmaps) {
        for (unsigned int i = 0; i < bitmap_count; i++) free(bitmaps[i].pixels);
        free(bitmaps);
    }
    if (buffer) hb_buffer_destroy(buffer);
    sk_render_result_destroy(result);
    return status;
}

uint32_t sk_render_result_width(const SKRenderResult *result) {
    return result ? result->width : 0;
}
uint32_t sk_render_result_height(const SKRenderResult *result) {
    return result ? result->height : 0;
}
const uint8_t *sk_render_result_pixels(const SKRenderResult *result) {
    return result ? result->pixels : NULL;
}
size_t sk_render_result_pixel_bytes(const SKRenderResult *result) {
    return result ? result->pixel_bytes : 0;
}
size_t sk_render_result_glyph_count(const SKRenderResult *result) {
    return result ? result->glyph_count : 0;
}
const SKGlyphInfo *sk_render_result_glyphs(const SKRenderResult *result) {
    return result ? result->glyphs : NULL;
}
