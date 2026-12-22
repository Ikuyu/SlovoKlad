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

Replace the per-invocation command-line boundary with a small native library API. Create and retain the FreeType library, font face, and HarfBuzz font across calls. A render call should accept a UTF-8 run plus script, direction, language, size, and color, and return:
- RGBA pixels and image dimensions;
- glyph advances and offsets;
- HarfBuzz cluster/source-range information.

Expose explicit create, render, and destroy operations. Keep memory ownership and error reporting explicit. The current CLI test should remain available as a regression harness until the library API is validated.

### 2. Add a terminal-image backend

Implement the missing image renderer behind the existing `@terminal_image_renderer` hook. It should:
- display a bitmap at an explicit terminal-cell position;
- clear or replace the previous image reliably;
- restore terminal cursor state after image output;
- detect Kitty Graphics support and leave ordinary text rendering available when unsupported;
- clean up images on resize, view changes, and application exit.

Do not assume the Kitty image's pixel dimensions equal terminal cell dimensions. Establish and test the terminal's cell-pixel geometry before positioning editor text.

### 3. Add a narrowly scoped editor experiment

Start with one dedicated Arabic preview region, not all application views. Render one Arabic line from its logical source text, with a known font and fixed size. Compare its visual span and baseline against the existing cell-based rendering.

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

## Current decision

The next implementation task is Stage 1: a persistent native renderer with cluster metadata. Do not integrate the current one-shot CLI into the editor's frame loop; compiling and spawning a process for each frame would be unsuitable for interactive editing.
