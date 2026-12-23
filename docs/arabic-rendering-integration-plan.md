# Arabic shaping integration plan

## Current state

The standalone HarfBuzz + FreeType RGBA prototype has been verified by the maintainer in both Ghostty and iTerm2. It shapes one UTF-8 run and displays the resulting RGBA bitmap through the Kitty Graphics Protocol.

The prototype is not an editor renderer:
- `harfbuzz_freetype_rgba_test.rb` compiles the C command-line renderer for each invocation and launches it as a subprocess.
- `harfbuzz_freetype_rgba.c` shapes one run with one script and direction. It does not return glyph-to-source cluster mappings.
- The prototype does not know the editor's viewport, cell geometry, cursor, selection, or line wrapping.

There is already a partial image-rendering hook in `RatatuiRubyApp#render_application`: it resets `@terminal_image_request`, draws the Ratatui frame, then calls `@terminal_image_renderer.display_terminal_image` when a request exists, otherwise it clears the image. `restore_terminal_state` also clears the image. However, the current branch has no `TerminalImageRenderer` implementation, no initialization of `@terminal_image_renderer`, and no code that assigns an image request. The hook is therefore not yet an integration.

## Required text pipeline

Keep the logical Unicode string as the source of truth.

1. Ask FriBidi for embedding levels and visual run order. Keep the mapping between logical source ranges and visual positions.
2. Segment the logical text into directional/script runs. Do not feed a FriBidi-reordered Arabic string to HarfBuzz: Arabic joining and mark attachment must be shaped from logical-order text.
3. Shape each run with HarfBuzz using its script, language, and direction. Retain HarfBuzz cluster values and glyph positions.
4. Rasterize the shaped glyphs with FreeType and compose the run bitmaps in visual run order.
5. Associate the resulting visual spans with the original logical ranges so editor navigation and hit-testing can still use the existing logical indices.

Hebrew and Arabic need separate script runs. Latin text embedded in Arabic text must remain a separate run and must not be shaped as Arabic.

## Integration stages

### 1. Turn the CLI prototype into a reusable native renderer

**Initial C API added; macOS and Linux build/runtime smoke tests passed.**

- `harfbuzz_freetype_renderer.h` declares the opaque renderer/result types and the public API.
- `harfbuzz_freetype_renderer.c` retains the FreeType library, face, and HarfBuzz font in an `SKRenderer`. Each render creates a fresh HarfBuzz buffer and returns an owned `SKRenderResult`.
- The API exposes create, render, renderer-destroy, and result-destroy operations, plus getters for RGBA pixels, dimensions, and per-glyph metadata.
- Each glyph record includes its glyph ID, HarfBuzz cluster, 26.6 advances/offsets, bitmap metrics, and pixel position in the returned image.
- Cluster values from `hb_buffer_add_utf8` are UTF-8 byte offsets within that input run. They are not yet editor character/grapheme indices or complete source ranges; the caller must derive ranges from the cluster sequence and map the run back to SlovoKlad's logical indices.
- The renderer is deliberately documented as not thread-safe. Calls that change the face size or render must be serialized.

The existing CLI test remains unchanged as a visual regression harness. The Ruby/Fiddle adapter and a two-call smoke test are in `lib/harfbuzz_freetype_renderer.rb` and `harfbuzz_freetype_renderer_test.rb`. The adapter compiles a temporary shared library by default, keeps one native renderer alive across calls, copies RGBA and glyph metadata into Ruby-owned values, and releases native resources with `close`. The smoke test checks two sequential Arabic renders, dimensions, non-transparent pixels, and cluster offsets.

**macOS validation (maintainer-run): passed.** Using `BloxwapMonoArabic-Regular.ttf`, the smoke test compiled and loaded the native library, then completed two sequential renders with the same renderer:

```text
render=1 size=655x64 glyphs=39 clusters=23 rgba_bytes=167680
render=2 size=252x62 glyphs=15 clusters=9 rgba_bytes=62496
PASS: one native renderer completed two sequential Arabic renders.
```

This validates the macOS build, Fiddle ABI calls, repeated rendering, returned RGBA data, and glyph metadata for these samples. The maintainer then ran the same test on Fedora Linux with the same font and received identical dimensions, glyph counts, cluster counts, and RGBA byte counts:

```text
render=1 size=655x64 glyphs=39 clusters=23 rgba_bytes=167680
render=2 size=252x62 glyphs=15 clusters=9 rgba_bytes=62496
PASS: one native renderer completed two sequential Arabic renders.
```

Stage 1 is therefore validated on both macOS and Linux. These smoke tests do not by themselves verify terminal display, mixed-script run segmentation, editor coordinate mapping, or application integration.

### 2. Add a terminal-image backend

**Initial isolated backend and unit tests added; maintainer-run unit tests pass; live terminal validation remains pending.**

`lib/terminal_image_renderer.rb` now provides a small Kitty Graphics Protocol backend independent of Ratatui. It accepts RGBA pixels plus explicit pixel dimensions and terminal-cell placement, chunks base64 payloads, saves/restores the terminal cursor, and deletes the previous image before replacement. `test/terminal_image_renderer_test.rb` covers disabled mode, cell positioning, replacement/clear, malformed pixel data, and environment-based enablement. These tests have been authored but have not yet been run in the maintainer's checkout.

The backend is enabled automatically for Kitty, Ghostty, and WezTerm environment markers, or explicitly with `SLOVOKLAD_KITTY_GRAPHICS=1`. This is an environment heuristic, not an active terminal capability query; iTerm2 and other terminals require explicit opt-in until verified. The maintainer ran `ruby -Itest test/terminal_image_renderer_test.rb`: **8 runs, 42 assertions, 0 failures, 0 errors, 0 skips**. These tests use `StringIO`; they validate emitted protocol sequences and request handling, not actual terminal rendering or cursor behavior. Live terminal checks remain outstanding.

The backend should:
- display a bitmap at an explicit terminal-cell position;
- clear or replace the previous image reliably;
- restore terminal cursor state after image output;
- detect Kitty Graphics support and leave ordinary text rendering available when unsupported;
- clean up images on resize, view changes, and application exit.

Do not assume the Kitty image's pixel dimensions equal terminal cell dimensions. Establish and test the terminal's cell-pixel geometry before positioning editor text.

### 3. Add a narrowly scoped editor experiment

**An opt-in, non-editable application preview is wired to the existing post-frame image hook; the maintainer has visually inspected it.**

Set `SLOVOKLAD_ARABIC_PREVIEW=1` to initialize the persistent HarfBuzz/FreeType renderer and Kitty image backend. The app renders one fixed Arabic sample and overlays it after each Ratatui frame at an initial fixed cell position (`x=2`, `y=3`). The preview is deliberately not connected to editable fields and does not change the existing FriBidi or terminal bidi handling. The font can be overridden with `SLOVOKLAD_ARABIC_FONT`.

The initial pixel-to-cell conversion uses approximate 8x16 cell dimensions and is a calibration placeholder, not a general geometry solution. Verify placement and frame stability in Ghostty before treating this as an editor region. The image is cleared during terminal restoration, and both renderer resources are closed on exit. The maintainer confirmed that the preview is displayed and compared the `normal`, `light`, and `none` hinting modes at a larger pixel size. No perceptible visual difference was observed, so `normal` remains the default; the other modes remain available only for controlled experiments.

Only after the preview is stable should the renderer be connected to editable fields. Cursor movement, selection, mouse hit-testing, wrapping, scrolling, zoom, and resize all need explicit logical-to-visual mapping.

### 4. Preserve a safe fallback

Use the existing Ratatui cell renderer for unsupported terminals and for text runs that are not handled by the shaping backend. Do not globally change terminal bidi mode or replace existing rendering until the new path has passed the regression tests.

## Initial regression cases

Keep each test short and include a final punctuation mark so visual reading order is easy to inspect.

- Arabic with multiple harakat and punctuation.
- Arabic with an embedded Latin word and digits.
- Arabic mixed with Hebrew.
- Arabic in a narrow region and after terminal resize.
- Repeated rendering after changing the text, to check that old image data is cleared.
- Fallback rendering when Kitty Graphics is unavailable.

## Current decision — text-first implementation

The raster preview is no longer part of the application. `app.rb` no longer requires or initializes the HarfBuzz/FreeType image renderer or the Kitty image backend, and the post-frame image overlay has been removed. The standalone renderer and Kitty backend files remain in the branch as historical experiments and are not loaded by the app.

The active editor path is text-based:
- FriBidi determines visual bidi order and the visual-to-logical codepoint map.
- FriBidi Arabic joining/shaping converts Arabic and Persian letters to Unicode presentation forms before they are projected into visual order.
- Mandatory ligatures remain disabled so each logical codepoint retains a corresponding visual codepoint position.
- The original logical Unicode string remains the source of truth for editing.
- Hebrew and Latin characters are not passed through Arabic shaping; FriBidi continues to handle their bidi ordering.

The maintainer has confirmed that the Arabic sample is joined and displayed correctly as text in the terminal. The focused Arabic shaping test has also passed in the maintainer's environment. Additional mixed-script, Persian, and cursor/selection regression tests have now been added, but have not yet been run.

### Next validation work

1. Run `ruby -Itest test/arabic_text_shaping_test.rb` after the new mixed-script tests are added.
2. Verify Arabic/Persian mixed with Hebrew, Latin text, digits, punctuation, and combining marks in both Ghostty and iTerm2.
3. Check cursor movement, selection, deletion, and mouse hit-testing around Arabic combining marks and mixed-direction runs.
4. Only then consider removing the unused raster prototype files and expanding script coverage.

The older sections below document the raster-rendering experiments for historical context; they are not the current implementation plan.


### Image scaling calibration follow-up

The preview now supplies only its intended column count to the Kitty placement command. The terminal derives the row count from the source image aspect ratio. The Kitty Graphics Protocol specifies that supplying both columns and rows scales the image into that cell rectangle, while supplying only one dimension preserves the source aspect ratio. This avoids forcing the bitmap into a guessed 8x16 cell geometry. It remains a raster preview; it does not turn the image into native terminal text or remove bitmap antialiasing.


### Native-pixel preview experiment

The app preview and smoke test now omit both Kitty placement dimensions (c and r). Per the Kitty Graphics Protocol, this displays the RGBA image at its source pixel dimensions rather than scaling it to a terminal-cell rectangle. The image remains anchored at the requested terminal cell, but its visible size is now determined by the raster's actual pixel dimensions. This is a sharper diagnostic baseline: if it still looks soft, the softness is in rasterization/font resolution or terminal compositing rather than cell-rectangle scaling. It is still an image overlay, not native terminal text.


### FreeType rasterization control

The native renderer now sets `FT_LOAD_NO_BITMAP` for both HarfBuzz's FreeType font and `FT_Load_Glyph`, so the preview consistently rasterizes outlines instead of selecting embedded bitmap strikes where present. FreeType continues to use normal grayscale antialiasing (`FT_RENDER_MODE_NORMAL`). The app preview pixel size can be overridden with `SLOVOKLAD_ARABIC_PIXEL_SIZE` (default 36) to calibrate against the terminal's actual cell-pixel height. This only changes the raster preview; it does not provide terminal-native glyph IDs or editable text behavior.


### Hinting comparison

The native render API supports three FreeType modes: `normal` (default grid-fitting), `light` (horizontal-only hinting), and `none` (unhinted outlines). The opt-in app preview selects a mode with `SLOVOKLAD_ARABIC_HINTING=normal|light|none`. The maintainer compared all three modes at a larger pixel size and reported no perceptible visual difference. Keep `normal` as the default; do not infer a quality ranking from pixel-difference statistics. This is a rasterization control, not a change to terminal text rendering. HarfBuzz and FreeType receive matching load flags for each mode.
