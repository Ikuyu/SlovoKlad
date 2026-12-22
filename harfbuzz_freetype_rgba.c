/*
 * SlovoKlad experimental HarfBuzz + FreeType rasterizer.
 *
 * Shapes one UTF-8 run and writes:
 *   uint32_t width (little-endian)
 *   uint32_t height (little-endian)
 *   width * height RGBA bytes (transparent background)
 *
 * This is a standalone prototype, not wired into the editor.
 */

#include <hb.h>
#include <hb-ft.h>
#include <ft2build.h>
#include FT_FREETYPE_H

#include <errno.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    unsigned char *pixels;
    unsigned int width;
    unsigned int rows;
    int left;
    int top;
    int x;
    int y;
    unsigned char pixel_mode;
} RenderedGlyph;

static void fail(const char *message) {
    fprintf(stderr, "%s\n", message);
}

static int parse_hex_rgb(const char *value, unsigned char rgb[3]) {
    const char *hex = value[0] == '#' ? value + 1 : value;
    if (strlen(hex) != 6) return 0;

    char *end = NULL;
    for (int i = 0; i < 3; i++) {
        char pair[3] = { hex[i * 2], hex[i * 2 + 1], '\0' };
        unsigned long component = strtoul(pair, &end, 16);
        if (end == pair || *end != '\0' || component > 255) return 0;
        rgb[i] = (unsigned char)component;
    }
    return 1;
}

static unsigned char bitmap_coverage(const RenderedGlyph *glyph,
                                     unsigned int x,
                                     unsigned int y) {
    const unsigned char *row = glyph->pixels + (size_t)y * glyph->width;

    if (glyph->pixel_mode == FT_PIXEL_MODE_MONO) {
        return (row[x >> 3] & (0x80u >> (x & 7u))) ? 255 : 0;
    }
    return row[x];
}

int main(int argc, char **argv) {
    if (argc != 8) {
        fail("Usage: renderer FONT TEXT PIXEL_SIZE SCRIPT DIRECTION LANGUAGE RRGGBB");
        return 2;
    }

    const char *font_path = argv[1];
    const char *text = argv[2];
    const char *script_name = argv[4];
    const char *direction_name = argv[5];
    const char *language_name = argv[6];
    unsigned char foreground[3];

    char *size_end = NULL;
    long pixel_size = strtol(argv[3], &size_end, 10);
    if (size_end == argv[3] || *size_end != '\0' ||
        pixel_size < 8 || pixel_size > 256) {
        fail("Pixel size must be between 8 and 256.");
        return 2;
    }
    if (!parse_hex_rgb(argv[7], foreground)) {
        fail("Foreground must be a six-digit RGB color.");
        return 2;
    }

    FT_Library library = NULL;
    FT_Face face = NULL;
    hb_font_t *font = NULL;
    hb_buffer_t *buffer = NULL;
    RenderedGlyph *glyphs = NULL;
    unsigned char *canvas = NULL;
    int exit_code = 1;

    if (FT_Init_FreeType(&library)) {
        fail("Could not initialize FreeType.");
        goto cleanup;
    }
    if (FT_New_Face(library, font_path, 0, &face)) {
        fail("Could not load the font with FreeType.");
        goto cleanup;
    }
    if (FT_Set_Pixel_Sizes(face, 0, (FT_UInt)pixel_size)) {
        fail("Could not set the FreeType font size.");
        goto cleanup;
    }

    font = hb_ft_font_create_referenced(face);
    if (!font) {
        fail("Could not create the HarfBuzz FreeType font.");
        goto cleanup;
    }
    hb_ft_font_set_load_flags(font, FT_LOAD_DEFAULT);

    buffer = hb_buffer_create();
    if (!buffer || !hb_buffer_allocation_successful(buffer)) {
        fail("Could not allocate a HarfBuzz buffer.");
        goto cleanup;
    }

    hb_buffer_add_utf8(buffer, text, -1, 0, -1);
    hb_buffer_set_direction(
        buffer,
        strcmp(direction_name, "rtl") == 0 ? HB_DIRECTION_RTL : HB_DIRECTION_LTR
    );
    hb_buffer_set_script(buffer, hb_script_from_string(script_name, -1));
    hb_buffer_set_language(buffer, hb_language_from_string(language_name, -1));
    hb_shape(font, buffer, NULL, 0);

    unsigned int glyph_count = 0;
    hb_glyph_info_t *infos = hb_buffer_get_glyph_infos(buffer, &glyph_count);
    hb_glyph_position_t *positions =
        hb_buffer_get_glyph_positions(buffer, &glyph_count);

    if (!infos || !positions || glyph_count == 0 || glyph_count > 10000) {
        fail("HarfBuzz returned no glyphs or an unreasonable glyph count.");
        goto cleanup;
    }

    glyphs = calloc(glyph_count, sizeof(*glyphs));
    if (!glyphs) {
        fail("Could not allocate glyph records.");
        goto cleanup;
    }

    int min_x = 0, min_y = 0, max_x = 0, max_y = 0;
    int have_ink = 0;
    int64_t pen_x = 0, pen_y = 0;

    for (unsigned int i = 0; i < glyph_count; i++) {
        if (FT_Load_Glyph(face, infos[i].codepoint, FT_LOAD_DEFAULT) ||
            FT_Render_Glyph(face->glyph, FT_RENDER_MODE_NORMAL)) {
            fail("FreeType could not rasterize a shaped glyph.");
            goto cleanup;
        }

        FT_Bitmap *bitmap = &face->glyph->bitmap;
        RenderedGlyph *glyph = &glyphs[i];
        glyph->width = bitmap->width;
        glyph->rows = bitmap->rows;
        glyph->left = face->glyph->bitmap_left;
        glyph->top = face->glyph->bitmap_top;
        glyph->pixel_mode = bitmap->pixel_mode;

        int origin_x = (int)floor((double)(pen_x + positions[i].x_offset) / 64.0);
        int origin_y = (int)floor((double)(pen_y + positions[i].y_offset) / 64.0);
        glyph->x = origin_x + glyph->left;
        glyph->y = -origin_y - glyph->top;

        if (glyph->width > 0 && glyph->rows > 0) {
            if (bitmap->pixel_mode != FT_PIXEL_MODE_GRAY &&
                bitmap->pixel_mode != FT_PIXEL_MODE_MONO) {
                fail("This prototype currently supports grayscale or monochrome glyph bitmaps.");
                goto cleanup;
            }

            size_t bytes = (size_t)glyph->width * glyph->rows;
            glyph->pixels = malloc(bytes);
            if (!glyph->pixels) {
                fail("Could not allocate a glyph bitmap.");
                goto cleanup;
            }

            for (unsigned int row = 0; row < glyph->rows; row++) {
                const unsigned char *src;
                if (bitmap->pitch >= 0) {
                    src = bitmap->buffer + (size_t)row * (unsigned int)bitmap->pitch;
                } else {
                    src = bitmap->buffer +
                          (size_t)(glyph->rows - 1 - row) * (unsigned int)(-bitmap->pitch);
                }

                if (glyph->pixel_mode == FT_PIXEL_MODE_GRAY) {
                    for (unsigned int col = 0; col < glyph->width; col++) {
                        unsigned int value = src[col];
                        if (bitmap->num_grays > 1 && bitmap->num_grays != 256) {
                            value = value * 255u / (bitmap->num_grays - 1u);
                        }
                        glyph->pixels[(size_t)row * glyph->width + col] =
                            (unsigned char)value;
                    }
                } else {
                    memcpy(glyph->pixels + (size_t)row * glyph->width,
                           src, (glyph->width + 7u) / 8u);
                }
            }

            int gx0 = glyph->x;
            int gy0 = glyph->y;
            int gx1 = gx0 + (int)glyph->width;
            int gy1 = gy0 + (int)glyph->rows;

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
        fail("The shaped run contains no visible glyph pixels.");
        goto cleanup;
    }

    const int padding = 2;
    int width_i = max_x - min_x + padding * 2;
    int height_i = max_y - min_y + padding * 2;
    if (width_i <= 0 || height_i <= 0 ||
        width_i > 16384 || height_i > 4096) {
        fail("The rendered image dimensions are outside the allowed range.");
        goto cleanup;
    }

    uint32_t width = (uint32_t)width_i;
    uint32_t height = (uint32_t)height_i;
    size_t canvas_size = (size_t)width * height * 4u;
    canvas = calloc(1, canvas_size);
    if (!canvas) {
        fail("Could not allocate the RGBA canvas.");
        goto cleanup;
    }

    for (unsigned int i = 0; i < glyph_count; i++) {
        RenderedGlyph *glyph = &glyphs[i];
        if (!glyph->pixels) continue;

        int start_x = glyph->x - min_x + padding;
        int start_y = glyph->y - min_y + padding;

        for (unsigned int y = 0; y < glyph->rows; y++) {
            for (unsigned int x = 0; x < glyph->width; x++) {
                unsigned char coverage = bitmap_coverage(glyph, x, y);
                if (!coverage) continue;

                size_t offset =
                    ((size_t)(start_y + (int)y) * width +
                     (size_t)(start_x + (int)x)) * 4u;

                unsigned int old_alpha = canvas[offset + 3];
                unsigned int new_alpha =
                    coverage + old_alpha * (255u - coverage) / 255u;

                canvas[offset] = foreground[0];
                canvas[offset + 1] = foreground[1];
                canvas[offset + 2] = foreground[2];
                canvas[offset + 3] = (unsigned char)new_alpha;
            }
        }
    }

    if (fwrite(&width, sizeof(width), 1, stdout) != 1 ||
        fwrite(&height, sizeof(height), 1, stdout) != 1 ||
        fwrite(canvas, 1, canvas_size, stdout) != canvas_size) {
        fail("Could not write the RGBA image to stdout.");
        goto cleanup;
    }

    exit_code = 0;

cleanup:
    if (glyphs) {
        unsigned int count = buffer ? hb_buffer_get_length(buffer) : 0;
        for (unsigned int i = 0; i < count; i++) free(glyphs[i].pixels);
        free(glyphs);
    }
    free(canvas);
    if (buffer) hb_buffer_destroy(buffer);
    if (font) hb_font_destroy(font);
    if (face) FT_Done_Face(face);
    if (library) FT_Done_FreeType(library);
    return exit_code;
}
