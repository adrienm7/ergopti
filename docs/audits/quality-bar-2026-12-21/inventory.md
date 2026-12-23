<!-- docs/audits/quality-bar-2026-12-21/inventory.md -->

# Quality bar: repository-wide inventory (2026-12-21)

The maintainer extended the website's quality rules to the whole repository on
2026-12-21 (skill `quality-bar`). This inventory is the measurement every later
cleanup is checked against. Each number is produced by a committed gate, not by
hand, so it can be reproduced at any commit:

- Stylesheets: `node tools/test/test-css-quality-ratchet.cjs --report`
  (definitions in `tools/lib/quality/css.cjs`, baseline
  `tools/lint/css-quality-baseline.json`).
- JavaScript, TypeScript and Lua: `node tools/test/test-code-quality-ratchet.cjs --report`
  (definitions in `tools/lib/quality/code.cjs`, baseline
  `tools/lint/code-quality-baseline.json`).

Both gates are always-run ratchets (`"always": true` in
`tools/test/features/data-and-source-contracts/suite.json`): every file's count
may only go down, a new file starts at zero, and a fall must be committed with
`--shrink` in the same commit. Measured on `origin/dev` + `docs-site-rules`
at 8d5e40d2.

## Stylesheets

Every tracked `.css` file and every `<style>` block of an `.html` or
`.svelte` file, except generated outputs (their generator is the source),
vendored sheets, font bundles and the icon font's demo files.

| Kind        | Counted when                                                                                                                                                                                                               |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| colour      | a hex literal, a colour function of literal channels (`rgb(0 0 0 / 50%)`) or a named colour in a colour property; a channel read from `var()`, relative colour syntax and `color-mix()` of tokens are derived, not counted |
| px          | any `px` length, media queries included                                                                                                                                                                                    |
| important   | any `!important`                                                                                                                                                                                                           |
| id_selector | a selector with an ID                                                                                                                                                                                                      |
| specificity | a selector without an ID but heavier than (0,2,1) (Selectors Level 4 weights)                                                                                                                                              |
| unlayered   | a style rule outside every `@layer`                                                                                                                                                                                        |

| Surface                       |  Files |   colour |       px | important | id_selector | specificity | unlayered |
| ----------------------------- | -----: | -------: | -------: | --------: | ----------: | ----------: | --------: |
| App windows (shared WebViews) |     26 |      511 |     1868 |        49 |         404 |         101 |      1503 |
| Lab / Studio                  |      2 |        2 |      256 |         0 |           0 |          23 |       215 |
| keyviz                        |      1 |      125 |       79 |         0 |           0 |          56 |       115 |
| Trainer (ErgoType)            |      1 |        0 |       36 |         0 |           1 |          19 |        71 |
| Analyzer / optimizer          |      7 |        2 |      659 |         0 |           2 |          41 |       711 |
| Website                       |     60 |      745 |     1922 |        77 |          52 |         139 |      1244 |
| Hotstrings web                |      1 |        0 |        2 |         0 |           0 |           1 |         4 |
| **Total**                     | **98** | **1385** | **4822** |   **126** |     **459** |     **380** |  **3863** |

Largest single files:

- colour: `apps/ergoptia/_shared/ui/theme.css` 303 (the palette itself),
  `apps/site/src/web/lib/css/orb.css` 300, `packages/layout/keyviz/src/web/keyviz.css` 125,
  `apps/ergoptia/_shared/ui/metrics_typing/style.css` 100.
- px: `apps/site/src/web/lib/css/orb.css` 906, `packages/analysis/analyzer/src/web/style.css` 393,
  `apps/ergoptia/_shared/ui/hotstring_editor/style.css` 309.
- important: `apps/site/src/web/lib/css/accessibility.css` 38,
  `apps/ergoptia/_shared/ui/metrics_typing/style.css` 21, `apps/ergoptia/_shared/ui/theme.css` 20.
- id_selector: `apps/ergoptia/_shared/ui/changelog/style.css` 113,
  `action_picker/style.css` 58, `download_window/style.css` 53 (all under `_shared/ui`).

The Lab's mounts inside the app (`_shared/ui/layout_analysis`, `layout_try`,
`layout_editor`, `layout_optimizer`, `ergotype`, `keyviz.css`) are generated
copies; they are measured once, at their package source.

## JavaScript, TypeScript and Lua

Every tracked `.js`, `.cjs`, `.mjs` and `.ts` file (parsed by
`@babel/parser`) and every `.lua` file (tokenized), tests and tooling
included, except generated outputs, vendored code, `old/` and minified
bundles. Thresholds are named once in `tools/lib/quality/limits.cjs`.

| Kind             | Counted when                                                                                                          |
| ---------------- | --------------------------------------------------------------------------------------------------------------------- |
| long_file        | once per started 100 lines above 500                                                                                  |
| long_function    | a function longer than 80 lines; a module wrapper invoked at the top of a file is the file (long_file)                |
| complex_function | a function of McCabe complexity above 15                                                                              |
| duplicate_block  | a run of 80 or more tokens that also occurs elsewhere (one per run)                                                   |
| import_cycle     | the file is on a cycle of relative `require`/`import` (JS) or `require("a.b")` (Lua, resolved within the file's tree) |
| dead_export      | an exported name (ESM, CommonJS, or a Lua module table field) that no other tracked file spells                       |

| Surface                                    |    Files | long_file | long_function | complex_function | duplicate_block | import_cycle | dead_export |
| ------------------------------------------ | -------: | --------: | ------------: | ---------------: | --------------: | -----------: | ----------: |
| App windows (shared WebViews)              |       45 |       188 |            92 |               83 |              28 |            0 |           0 |
| Drivers: shared engines (\_shared, non-UI) |      356 |       145 |           357 |              326 |             125 |           20 |         136 |
| macOS driver                               |     1739 |      1731 |          2340 |              889 |            1537 |           93 |         247 |
| Linux driver                               |     1108 |      1111 |          1271 |              724 |            1101 |          129 |         174 |
| Lab / Studio                               |        4 |        58 |            20 |                5 |               0 |            0 |           0 |
| keyviz                                     |        8 |         7 |             6 |               11 |               0 |            0 |           0 |
| Trainer (ErgoType)                         |        3 |        12 |             3 |                2 |               2 |            0 |           0 |
| Analyzer / optimizer                       |       20 |       298 |            87 |               96 |              17 |            0 |           0 |
| Website                                    |        9 |         7 |             0 |                4 |               2 |            0 |           8 |
| Hotstrings web                             |        5 |         0 |             5 |                0 |               2 |            0 |           0 |
| Other packages                             |      235 |       379 |           231 |              455 |              85 |            0 |         114 |
| Video                                      |        3 |         1 |             1 |                0 |               0 |            0 |           3 |
| Tooling and tests (tools/)                 |      666 |      1894 |           648 |              587 |             559 |           11 |         233 |
| Other                                      |      169 |         0 |             3 |                5 |             192 |            0 |           0 |
| **Total**                                  | **4370** |  **5831** |      **5064** |         **3187** |        **3650** |      **253** |     **915** |

Notable findings behind the numbers:

- Duplication between `apps/ergoptia/_shared/ai/engine` and its package copy
  under `packages/services/ai/src/common/engine` (e.g. `api/base_url.lua` is
  the same file twice).
- The two heaviest functions are the input hooks: `linux/platform/input/keyboard_hook.lua`
  (48 complex functions) and `macos/keyboard/engine/init.lua` (43); these are
  hot paths, so any split goes through skill `perf-profiling` first.
- Test suites dominate `long_file` and `duplicate_block` (`tools/test/test-menu-manifest.cjs`
  alone is 6,500 lines over the limit and holds 34 clones).

Not measured yet: AutoHotkey (no maintained parser for Node; the convention
lint already bounds its structure), the `<script>` blocks of Svelte files,
and dead CSS.

## Oldest WebView engines

The app windows run in the operating system's WebView, so a CSS feature is
usable only once the oldest supported engine of every driver has it.

| Driver  | Engine              | Floor                               | Source                                                                           |
| ------- | ------------------- | ----------------------------------- | -------------------------------------------------------------------------------- |
| Windows | WebView2 (Chromium) | 87.0.664.8                          | `WEBVIEW_MIN_RUNTIME_VERSION`, `windows/core/ui/engine/webview/availability.ahk` |
| macOS   | WKWebView (WebKit)  | macOS 11 Big Sur, Safari 14 engine  | `LSMinimumSystemVersion` 11.0, `tools/build/build_macos_app.sh`                  |
| Linux   | WebKitGTK 4.1 API   | 2.32 (first release of the 4.1 API) | `linux/core/ui/engine/gui_stack.lua`                                             |

| Feature                                              | Chromium | WebKit / Safari | Usable at the floor |
| ---------------------------------------------------- | -------- | --------------- | ------------------- |
| `rem`, `em`, `%`, `ch`, `clamp()`, custom properties | 79       | 13.1            | yes                 |
| `:is()`, `:where()`                                  | 88       | 14              | no (WebView2 87)    |
| `@layer`                                             | 99       | 15.4            | no                  |
| `color-mix()`                                        | 111      | 16.2            | no                  |
| `oklch()`, `oklab()`                                 | 111      | 15.4            | no                  |
| relative colour syntax                               | 119      | 16.4            | no                  |

Consequences for the app windows (the website and the Lab in a browser are not
bound by these floors):

1. Colours: the token source states the base hues and lightness steps; a
   generator computes plain hex values from them at build, so the shipped CSS
   needs no modern colour function. Never typed by hand.
2. `@layer`: an engine without it drops every rule inside the block, so the
   window would render unstyled. Until the floors reach Chromium 99,
   Safari 15.4 and WebKitGTK 2.36, the app windows flatten their cascade by
   low specificity (classes instead of IDs, no qualified selectors) and keep
   their rules unlayered; the `unlayered` count stays visible in the ratchet.
   Raising the floors is the maintainer's decision.
3. `!important`: the 20 in `theme.css` are the reader's preferences (reduced
   motion, reading font, spacing), which must beat every page rule. Without
   `@layer` they are the only way to do it, so they stay until the floor
   moves; the others are removed by fixing the specificity they fight.
4. `:where()` cannot lower specificity on WebView2 87 either.

What the declared floors ran before this pass, checked on 2026-12-22:

- Broken, fixed: `Object.hasOwn` and `Array.at` threw in both dashboards, the
  hotstring editor, the action picker and the layout windows (Chromium 87 to
  91 or 92, WebKit before 15.4), and a regular expression lookbehind made the
  trainer's drills unreadable to WebKit before 16.4. The gate
  `tools/test/test-app-windows-engine-floor.cjs` parses every app window script
  for them.
- Degraded, kept: an engine without `:where()`, `:is()` or `:has()` drops the
  rules of `theme.css` that use them. The page keeps the browser's own focus
  ring and loses the 44 px target sizes and the framed Studio's reading
  settings; nothing it says or does is lost.
- Degraded, kept: the Studio's `color-mix()` and `@container` rules
  (Chromium 111 and 105, Safari 16.2 and 16) leave its heat keys uncoloured
  and its panels in one column. The dashboards no longer use `color-mix()`.

## Progress

| Date       | Change                                                                                                                                                                                                                           | Effect                                                                                                         |
| ---------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| 2026-12-22 | px to rem in the 26 shared app window sheets (`tools/dev/css-px-to-rem.cjs`)                                                                                                                                                     | px 1,868 → 0 on that surface; browser zoom, reading and accessibility suites unchanged                         |
| 2026-12-22 | Colour scale generated from two base hues (`_shared/core/ui/data/web_theme_scale.toml` → `_shared/ui/_generated/theme_scale.css`), hue-sweep test `tools/test/test-web-theme-scale.cjs`; the dialog look of `theme.css` reads it | colour −25 in `theme.css`; dialog text AAA in both appearances for every hue                                   |
| 2026-12-22 | ID selectors of the app windows become classes, one window per commit; `test-shared-ui-classes-survive-scripts.cjs` refuses a script that erases them                                                                            | id_selector 404 → 0 on that surface (459 → 55 in all)                                                          |
| 2026-12-22 | The metrics, system and onboarding looks read the generated scale; fifteen category hues with contracts measured on their own tint                                                                                               | colour 486 → 296 on that surface (1,360 → 1,170 in all), of which 226 are the palette of `theme.css`           |
| 2026-12-22 | px to rem in the Lab, the trainer, the analyzer and the optimizer; `keyviz.css` stays in px, since the website loads it on a root of 14 to 18 px, where its 44 px targets would shrink to 41 px on a phone                       | px 2,954 → 2,003 in all: the website 1,922, `keyviz.css` 79, `HotstringEditor.svelte` 2                        |
| 2026-12-22 | The dialogs, prompts, editors and the changelog read the scale; the charts' validated palettes are pairs of its source; `keyviz.css` writes each colour once; `theme.css` loses 69 tokens and all its dark blocks                | colour 1,170 → 922, of which 745 on the website; `theme.css` 226 → 94, `keyviz.css` 125 → 69, changelog 29 → 0 |
| 2026-12-22 | `@layer` leaves the app windows until their floors rise: six sheets unwrapped, refused by `test-app-windows-engine-floor.cjs`; the ratchet counts unlayered rules on the website only                                            | unlayered 3,852 → 1,248, by the rule's new reach, not by a cleanup                                             |
