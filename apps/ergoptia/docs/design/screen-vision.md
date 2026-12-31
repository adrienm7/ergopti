<!-- apps/ergoptia/docs/design/screen-vision.md -->

# Screen vision service (capture, image matching, text recognition)

Written on 2026-11-25 for the anti-sleep auto-clicker (Ctrl+M), the Ctrl+O text
capture and the user workflows. Those three features call only the interface
below, one implementation per driver. The matching and the text comparison are
shared code pinned by shared corpora, so a hit means the same thing on every OS.

## Data shapes

- **Image**: `{ width, height, pixels, scale, frame }`. `pixels` is a row-major
  array of `width × height` gray integers (0 to 255, ITU-R BT.601 weights
  rounded as `auto_click_matcher.gray`), index 1 at the top-left corner.
  `scale` is capture pixels per screen unit (2 on a Retina capture, 1 on X11
  and GDI). `frame` is `{ x, y, width, height }`, the captured area in screen
  coordinates, so a hit at `(hx, hy)` is clicked at
  `auto_click_matcher.click_point(frame, scale, hit)`.
  An image also carries `display_scale`, the display scale factor of the
  screen it was captured on (the monitor's DPI over 96 on Windows, 2 on
  Retina, the session's scale on X11; nil when unknown). It is not the click
  `scale`: Windows and X11 coordinates are physical pixels, so their `scale`
  stays 1 at 125 %.
- **Template**: `{ id, image, threshold, capture_scale }`, a library image
  already in gray. `capture_scale` is the display scale in effect when the
  image was captured (1, 1.25, 1.5, 1.75, 2, 2.5, 3), nil when unknown.
- **Image hit**: `{ id, x, y, width, height, score, scale }` in image pixels.
  `scale` is the factor the template was tried at. A factor p/q resizes to
  `floor(w*p/q)` by `floor(h*p/q)`, each pixel the integer mean of the q × q
  cells of the p-times pixel-copy enlargement (sum plus `floor(q²/2)`,
  floor-divided by `q²`), which gives the halving and doubling byte for byte.
  The allowed factors are the powers of two, 1.25 (5/4), 1.5 (3/2) and every
  ratio between two of the known display scales (`display_scales` of
  `auto_click_defaults.json`, the one registry: 1, 1.25, 1.5, 1.75, 2, 2.5,
  3), as a reduced fraction: 125 % to 150 % is 6/5, 125 % to 200 % is 8/5,
  150 % to 125 % is 5/6. Any other factor is refused.
- **Word**: `{ text, x, y, width, height, confidence, line }` in image pixels;
  `confidence` is 0 to 1 and `line` groups the words of one line, in reading
  order.
- **Text target**: `{ id, variants = { … }, max_distance }`; a **text hit** is
  `{ id, variant, text, x, y, width, height, distance }`.
- **Reason**: one word naming a refusal (`capture_unavailable`,
  `capture_permission_missing`, `capture_no_x_display`,
  `capture_wayland_region`, `capture_unsupported_visual`, `capture_refused`,
  `capture_empty`, `no_foreground_window`, `ocr_engine_missing`,
  `ocr_language_missing`, `ocr_timeout`, `ocr_failed`, `template_uniform`,
  `invalid_request` for scales no search can use).
  A caller shows it translated and never fails silently.

## Capture scale and matching ratio

A preset's image entry may carry `capture_scale` (validated by
`presets.lua`, carried by the plan's templates and by the export and import of
a preset file). The drawn button records the display scale at capture time; an
imported image file never does (its origin is unknown), nor does an image saved
before the field existed.

The matcher computes one ratio per image, `display_scale / capture_scale` as a
reduced fraction (`auto_click_matcher.ratio`), and resizes the template by it
alone: most ticks find nothing, so the five fixed factors would cost five passes
on every miss. Measured on the Lua replay (480 × 320 capture, 24 × 12 template,
a miss): 1 600 ms on Lua 5.4 and 157 ms on LuaJIT for the fixed list against
292 / 29 ms at ratio 1, 374 / 33 ms at 6/5, 534 / 45 ms at 8/5 and 647 / 60 ms
at 5/6, that is 2.5 to 5.5 times faster, and nothing is resized when both
scales are equal. The fixed `scales` list (1, 0.5, 2, 1.25, 1.5, best score
wins) is the fallback only for an image of unknown capture scale, a capture of
unknown display scale, or a scale outside the registry (a 135 % custom scale).

Where each driver reads the display scale:

- **macOS**: the worker's capture `scale` (Retina is 2). The scan halves a
  Retina capture, so its images are matched at 1 pixel per point and the ratio
  of a template captured at 2 is 1/2. A drawn button records the backing scale
  of the screen under the pointer (`adapters/screen_text_native.lua`, through `platform/system/screen_text_ports.lua`).
- **Linux** (`platform/system/vision/display_scale.lua`): `GDK_SCALE`,
  `QT_SCALE_FACTOR`, `gsettings … scaling-factor` (2 and above), then
  `Xft.dpi` from `xrdb -query` over 96 (no `Xft.dpi` is the X default, 1);
  nothing answering is unknown, never a guess. Read at service start and at
  each drawn button.
- **Windows**: the monitor's effective DPI over 96 under the middle of the
  capture (`GetDpiForMonitor`), answered by the worker as `display_scale`.

## Interface

Lua drivers (`platform/system/vision/screen_vision.lua`). Every call that captures,
matches or recognizes answers through a callback, so the macOS driver can run
it in the launcher; Linux calls back before returning.

| Call                                         | Answer                                                          |
| -------------------------------------------- | --------------------------------------------------------------- |
| `init(options)` / `stop()`                   | one owner; a second `init` is refused                           |
| `availability()`                             | `{ capture, region, ocr }`, each `{ ok, reason }`               |
| `capture_window(window, callback)`           | `callback(image)` or `callback(nil, reason)`                    |
| `capture_region(rect, callback)`             | the same for a screen rectangle                                 |
| `match(image, templates, options, callback)` | `callback(hits, refused)`, `refused` = `{ [id] = reason }`      |
| `recognize_text(image, options, callback)`   | `callback(words)` or `callback(nil, reason)`                    |
| `recognize_file(path, options, callback)`    | the same for an image file                                      |
| `scan_window(window, request, callback)`     | capture, match and text targets in one call: `callback(result)` |
| `find_text(words, targets)`                  | text hits, synchronously (pure)                                 |

`request` of `scan_window` is `{ templates, options, text_targets, ocr }`;
`result` is `{ image, hits, text_hits, refused, text_reason }`. It is the
auto-clicker's tick: on macOS one launcher run captures, matches and reads.

`options` of a recognition is `{ layout = "sparse" | "block", locale }`:
sparse finds scattered words such as a button caption, block keeps the reading
order of a region the user selected. The matcher options are the keys of
`packages/features/shortcuts/catalog/common/auto_click_defaults.json`.

An image returned by the macOS service keeps its pixels in the launcher: it
has no `pixels` field but a private `source` file, and is only ever passed
back to the service. A caller never reads `pixels` itself.

The Windows driver exposes the same calls as `ScreenVision*` functions
(`ScreenVisionAvailability()`, `ScreenVisionCaptureWindow(Hwnd, Callback)`, …),
with the shared matcher and text targets ported and replayed on the same
corpora.

## Per OS

- **Linux** (built): X11 GetImage through libxcb on the window's own drawable,
  so an XWayland window (VS Code's default) is captured under Wayland too; a
  given rectangle of the screen needs X11, so Ctrl+O and « Ajouter un bouton… »
  let the user draw the region through `platform/system/region_capture.lua`: under
  Wayland the desktop's screenshot portal first (through `gdbus`; it draws the selector
  on GNOME 42+ and Plasma 6), then grim and slurp, GNOME's and KDE's tools; under X11
  GNOME's, KDE's and maim. Each tool is one logged step; Escape ends the cascade, and
  no tool is `capture_tool_missing`, never a silent cancel. OCR is the optional `tesseract`
  command (TSV output), with the interface language and English when
  installed; without it the text options are grayed with `ocr_engine_missing`.
- **macOS**: capture, matching and Vision OCR run in the signed launcher
  (a headless worker mode, as the Keychain worker), since the shared Lua
  matcher takes about 0.8 s per scale on Lua 5.4 for an 800 × 600 window.
  Screen Recording permission missing is `capture_permission_missing`.
- **Windows**: GDI capture of the window rectangle, the matcher in C# for
  speed, and Windows.Media.Ocr through one long-lived bridge so the engine is
  created once. The C# (`windows/native/ergopti_screen_vision_*.cs`) is
  compiled at build time into `vendor/ergopti_screen_vision.dll` by
  `tools/build/windows/build_windows_screen_vision.ps1`; the worker loads it and never
  compiles at run time. A source run on Windows runs that builder once after a
  checkout or a change to the C# sources; without the assembly the service
  refuses with `capture_unavailable` and logs the missing file.

## The « Capture → texte » action (Ctrl+O)

`packages/features/actions/src/common/engine/ocr_capture.lua` (Windows twin
`shortcuts/engine/ocr_capture.ahk`) runs it through five ports: `select`
(the region, written to a file; reason `cancelled` on Escape), `recognize`,
`set_clipboard`, `notify` and `remove`. Its outcomes are `copied`,
`nothing_recognised` (the clipboard is left unchanged), `cancelled` (no
notice) and `failed`; the text is never logged, only its line and character
counts. The selection is screencapture's own on macOS, the region cascade
(`platform/system/region_capture.lua`) on Linux, and an overlay (`platform/system/vision/region_select.ahk`) on
Windows, whose rectangle `ScreenVisionCaptureRegion` captures. Pinned by
`packages/features/actions/tests/common/unit/ocr_capture_vectors.json`.

## Shared code and corpora

- `packages/features/shortcuts/src/common/engine/keep_awake/auto_click_matcher.lua`, pinned by
  `packages/features/shortcuts/tests/common/unit/keep_awake/auto_click_match_vectors.json`. The resize
  by 1.25 (5/4) and 1.5 (3/2) beside the powers of two is one integer rule
  (output floor(w \* p / q), each pixel the rounded mean of q x q cells of the
  p-times pixel copy), pinned by the corpus' `resize_vectors` and
  `fractional_vectors` (the ratio of any two known display scales, the early
  exit at the one exact ratio and its fallbacks, a `null` expect for no match)
  and `ratio_vectors` (every pair of the registry as a reduced fraction, the
  refusals as null), replayed by the Lua suites on Lua 5.4 and LuaJIT, the Swift
  tests, the Windows AHK suite, from the Windows CI through the C# assembly
  (`tools/test/test_screen_vision_matcher_replay.ps1`) and by the Node reference
  `tools/test/test-auto-click-resize-vectors.cjs`.
- `packages/features/shortcuts/src/common/engine/keep_awake/text_target.lua` and
  `common/core/text/data/text_fold.json`, pinned by
  `packages/features/shortcuts/tests/common/unit/keep_awake/text_target_vectors.json`.
- `packages/features/shortcuts/catalog/common/ocr_languages.json`: the OCR language of each
  interface locale, per engine.
