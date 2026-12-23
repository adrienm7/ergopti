<!-- docs/audits/accessibility/README.md -->

# Accessibility audit

Started on 2026-11-17 (Paris time) for the TODO section « Full accessibility »
(maintainer request of 2026-11-16). Target: WCAG 2.2 level AA on the site
(ergopti.fr), Ergopti Studio (editor, Comparer, Optimiser, benchmarks) and
Ergopti+ itself, raised to AAA on 2026-11-23 (what each AAA criterion is
checked by: [aaa-criteria.md](aaa-criteria.md)). The public statement is the site page `/accessibilite`
(`src/routes/accessibilite/+page.svelte`); its « known gaps » follow this file.

## Method and limits

- **Automated scan.** `tools/test/browser/site-accessibility.playwright.cjs`
  serves a built site on loopback and runs axe-core 4.14.0 (tags `wcag2a`,
  `wcag2aa`, `wcag21a`, `wcag21aa`, `wcag22a`, `wcag22aa`, and since
  2026-11-24 `wcag2aaa`, `wcag21aaa`, `wcag22aaa`, one list in
  `tools/test/lib/wcag-tags.cjs`) on every page of
  the site and inside every same-origin frame it embeds (the Studio pages and
  the Ergopti+ app windows shown as demos), in the light and dark colour
  schemes, with reduced motion emulated so that reveal animations do not hide
  content from the scan. Headless Chromium only.
- **Ratchet.** Each violation is counted in nodes per page, scheme, frame and
  rule in `tools/test/browser/site-accessibility-baseline.json`. Every page is
  scanned with the browser in English and in French (the Ergopti+ pages and
  the Studio frames follow its language); each language has its own three
  baselines, the French ones named `*-baseline.fr.json`. CI runs the
  scan on the received production site in parallel shards (`planShards`:
  each language's pages, and the slow text replacements page per language
  and scheme, each shard writing its raw results with `--shard`), then
  « Install and launch » requires every shard's file and judges them
  together (`judge`), as one whole scan. It fails
  on a new row or a higher count; a lower count asks for
  `--update-baseline`. `tools/test/test-site-accessibility-ratchet.cjs`
  proves, without a browser, that the comparison refuses regressions and that
  every page under `src/routes` is audited.
- **Behaviour checks** in the same gate, which a scan cannot see: the skip
  link is the first keyboard stop and moves the focus to the content, the
  settings dialog has no violation of its own, a setting applies to the page,
  reaches the Studio frame, survives a reload and resets, and the narrow-screen
  menu opens from the keyboard and hides its links when closed.
- **Readers, zoom, fonts and native windows** (nineteenth pass): real screen
  readers (NVDA, VoiceOver, Orca) read the site, the Studio and the app
  windows in CI (`.github/workflows/accessibility.yml`); 400 % zoom and
  320 px reflow are measured on every page, Studio frame and app window; every
  app window is drawn in OpenDyslexic and measured; the Windows native windows
  are read through UI Automation and MSAA, and its preview bubble and tray rows
  are measured on their pixels. What is left to a person is listed at the end
  of that pass. Non-text contrast (WCAG 1.4.11) is not checked by axe.

Local run: `npx vite build`, then
`node tools/test/browser/site-accessibility.playwright.cjs build ""`
(`--only=/studio,/` to scan a few pages, `--report=file.json` for every finding
with its first targets, `--update-baseline` after fixes). From Git Bash, set
`MSYS_NO_PATHCONV=1` so the route arguments are not rewritten as paths.

## Results per page

Violation nodes found by the scan, before this pass (the gate's first
baseline, commit « test(a11y): gate the site and Studio pages on an axe-core
ratchet ») and after it (2026-11-17, on dev after « test(ui): read the dark
theme block that yields to a chosen light theme »).

| Page                            |       Light before |       Light after | Dark before | Dark after |
| ------------------------------- | -----------------: | ----------------: | ----------: | ---------: |
| `/`                             |                  1 |                 0 |           1 |          0 |
| `/ergopti`                      |                  1 |                 0 |           1 |          0 |
| `/ergopti/presentation`         |                 15 |                 0 |          15 |          0 |
| `/ergopti/utilisation`          |                  3 |                 0 |           3 |          0 |
| `/ergopti/installation`         |                 12 |                 0 |          12 |          0 |
| `/ergopti/benchmarks`           |                136 |                 6 |         136 |          6 |
| `/ergopti/informations`         |                 20 |                 0 |          20 |          0 |
| `/ergopti-plus`                 |                  9 |                 0 |           9 |          0 |
| `/ergopti-plus/presentation`    |                  2 |                 0 |           2 |          0 |
| `/ergopti-plus/hotstrings`      |                 17 |                 0 |          17 |          0 |
| `/ergopti-plus/ia`              |                 15 |                 0 |          15 |          0 |
| `/ergopti-plus/fonctionnalites` |                  1 |                 0 |           1 |          0 |
| `/ergopti-plus/configuration`   |                  2 |                 0 |           2 |          0 |
| `/ergopti-plus/installation`    |                  1 |                 0 |           1 |          0 |
| `/ergopti-plus/faq`             |                  1 |                 0 |           1 |          0 |
| `/ergopti-plus-old`             |                 28 |                 6 |          28 |          6 |
| `/studio`                       |                  7 |                 0 |           6 |          0 |
| `/studio/comparer`              |                124 |                 7 |         124 |          7 |
| `/studio/optimiser`             |                  2 |                 0 |           2 |          0 |
| `/accessibilite`                |                new |                 0 |         new |          0 |
| **Total**                       | 793 (both schemes) | 38 (both schemes) |             |            |

## Findings

Severity is axe's impact. « Where » is the page for findings in the site's own
document, or the framed shared page. Owner is who should fix what is left:
other agents are rebuilding the Comparer's charts and heatmaps and the
Optimiser, so chart-internal findings stay with them.

| Severity | Where                                                                                                                                                                                                                                                                                                                                                                                                                                | Rule                          | Nodes before | Nodes after | Owner                           |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------- | -----------: | ----------: | ------------------------------- |
| Critical | `/ergopti/presentation`, `/ergopti/utilisation`, `/ergopti/benchmarks`, `/ergopti-plus/presentation`, `/ergopti-plus-old`                                                                                                                                                                                                                                                                                                            | `select-name`                 |           12 |           0 | Site                            |
| Critical | `hotstring_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                        | `label`                       |           12 |           0 | Ergopti+ shared UI              |
| Critical | `personal_info_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                    | `label`                       |           12 |           0 | Ergopti+ shared UI              |
| Critical | `layout_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                           | `aria-required-children`      |            2 |           0 | Studio editor                   |
| Critical | `layout_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                           | `aria-required-parent`        |            2 |           0 | Studio editor                   |
| Critical | `layout_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                           | `button-name`                 |            2 |           0 | Studio editor                   |
| Critical | `layout_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                           | `select-name`                 |            2 |           0 | Studio editor                   |
| Serious  | `layout_analysis/index.html`                                                                                                                                                                                                                                                                                                                                                                                                         | `target-size`                 |          462 |           0 | Comparer / evaluator agents     |
| Serious  | `/ergopti/presentation`, `/ergopti/installation`, `/ergopti/benchmarks`, `/ergopti/informations`, `/ergopti-plus-old`                                                                                                                                                                                                                                                                                                                | `target-size`                 |          146 |           0 | Site                            |
| Serious  | `/`, `/ergopti`, `/ergopti/presentation`, `/ergopti/utilisation`, `/ergopti/installation`, `/ergopti/benchmarks`, `/ergopti/informations`, `/ergopti-plus`, `/ergopti-plus/presentation`, `/ergopti-plus/hotstrings`, `/ergopti-plus/ia`, `/ergopti-plus/fonctionnalites`, `/ergopti-plus/configuration`, `/ergopti-plus/installation`, `/ergopti-plus/faq`, `/ergopti-plus-old`, `/studio`, `/studio/comparer`, `/studio/optimiser` | `label-content-name-mismatch` |           54 |           0 | Site                            |
| Serious  | `layout_analysis/index.html`                                                                                                                                                                                                                                                                                                                                                                                                         | `label-content-name-mismatch` |           26 |           0 | Studio (second pass)            |
| Serious  | `model_browser/index.html`                                                                                                                                                                                                                                                                                                                                                                                                           | `color-contrast`              |           18 |           0 | Ergopti+ shared UI              |
| Serious  | `/ergopti/installation`, `/ergopti-plus-old`                                                                                                                                                                                                                                                                                                                                                                                         | `list`                        |           14 |           0 | Site (legacy page: second pass) |
| Serious  | `/ergopti-plus/ia`                                                                                                                                                                                                                                                                                                                                                                                                                   | `color-contrast`              |           10 |           0 | Site                            |
| Serious  | `hotstring_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                        | `color-contrast`              |            6 |           0 | Ergopti+ shared UI              |
| Serious  | `layout_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                           | `color-contrast`              |            3 |           0 | Studio editor                   |
| Serious  | `/ergopti/presentation`                                                                                                                                                                                                                                                                                                                                                                                                              | `link-name`                   |            2 |           0 | Site                            |
| Serious  | `/ergopti/utilisation`                                                                                                                                                                                                                                                                                                                                                                                                               | `scrollable-region-focusable` |            2 |           0 | Site                            |
| Serious  | `personal_info_editor/index.html`                                                                                                                                                                                                                                                                                                                                                                                                    | `color-contrast`              |            2 |           0 | Ergopti+ shared UI              |
| Serious  | `changelog/index.html`                                                                                                                                                                                                                                                                                                                                                                                                               | `color-contrast`              |            2 |           0 | Ergopti+ shared UI              |
| Serious  | `layout_optimizer/index.html`                                                                                                                                                                                                                                                                                                                                                                                                        | `color-contrast`              |            2 |           0 | Optimiser agent                 |

## What the pass fixed

- **Site.** Skip link and a two-ring focus style on every page; the
  narrow-screen menu could not be opened from the keyboard (its checkbox was
  `display: none`) and its closed links took the focus invisibly; home links
  whose names did not contain their visible text; unnamed selects, scroll-down
  link and demo pager; a picture directly in a list; a scrolling table
  unreachable by keyboard whose sort headers answered only to the mouse;
  15 px table-of-contents targets; 1.9:1 to 4.1:1 greys in the AI tooltip
  demo; buttons nested in links on the installation page; the keyboard
  drawings are tables (a text view of the layout) and dead keys are named.
- **Reduced motion.** `prefers-reduced-motion` and the site's own setting stop
  AOS reveals, tocbot's and the page's smooth scrolling, CSS animations, the
  hero demo's cycling and the count-up figures, on the site and in the Studio
  frames (`theme.css`).
- **Shared pages.** Filled buttons were white on the Apple blue (4.0:1, 3.6:1
  in dark): a new `--theme-accent-fill` and a darker light accent
  (`#0062cc`) fix them everywhere; dim greys of the model browser and the
  changelog reach 4.5:1; the root `lang` follows the active locale instead of
  `fr` in every language; the editor's layout tabs are a named group (a
  tablist may hold only tabs) and its shortcut view a pressed toggle; unnamed
  hotstring checkboxes, personal-info fields, finger select and home button;
  24 px targets in the Comparer's layout list; the Optimiser's progress bar is
  named by its live status line (the Comparer and the Optimiser already had
  polite status regions).
- **Settings and statement.** A header dialog with reduced motion, Atkinson
  Hyperlegible (self-hosted under `static/fonts/`, SIL OFL 1.1), text size to
  200 %, WCAG 1.4.12 spacing and high contrast, stored per visitor through
  `static/ergopti_plus/_shared/ui/a11y_prefs.js`, tolerant of blocked storage
  and carried into the Studio frames; the statement page `/accessibilite`.

## Second pass (2026-11-17, Paris time)

Violation nodes: 38 before (the baseline after the first pass), 0 after on
every page and frame the scan opens. The gate now also unfolds what the scan
cannot reach and holds it at zero (`exerciseStudio`, `exerciseHeroPause`).

- **Comparer charts.** The score bars' names began with the rank, not the
  visible « name value » (axe `label-content-name-mismatch`, 6 and 7 nodes on
  `/ergopti/benchmarks` and `/studio/comparer`): the name now starts with the
  visible text in all 21 locales and the two cells are two words. Every bar
  figure of the details (classes, travel, modifiers, standing, contributions,
  finger load, hands and rows) and the editor panel's finger load read as a
  table (row header, cell, the drawn bar hidden, the ideal load said with
  the value); the heatmap has « the values as a table » (key, place, finger,
  value, largest first) and each key's name says where it is. The ranking
  table already is the score chart's text alternative. The look is unchanged.
- **Keyboard drawings.** The editor's keys are named by their visible legend,
  printed name, place (« rangée 2, touche 5 ») and what they do on every
  layer, dead keys named as such, the analysis colour's value in words; the
  layout has a table view under the board. The Optimiser's clickable keys say
  their character and place instead of a raw key code; the fingering editor's
  keys say their finger in words and their place.
- **Dragging (WCAG 2.5.7).** The only drags of the Studio are in the editor:
  a key onto a key (swap, Ctrl copies) and a character onto a key. A « Swap
  with the key » choice and button in the key inspector swap without a drag;
  Copy and Paste already copied, and a palette click already typed a
  character into the selected key's text.
- **Colour.** Palette checks with the dataviz validator (OKLab, CVD
  simulation) on the light (`#ffffff`) and dark (`#2c2c2e`) surfaces:
  gain / loss `#2a78d6` / `#eb6834` pass every check (worst colour-blind
  separation ΔE 24.7 protanopia, tritanopia 32.7) and `#3987e5` / `#d95926`
  in dark (26.8, 32.4); the heatmap ramps are one hue, monotone, with visible
  steps, but their light end is 1.16:1 (light) and 1.11:1 (dark) against the
  surface, so a key worth zero is told by its printed character, its name and
  the table, not by its shade (open, owner Comparer). Status text was below
  4.5:1 (system green 2.2:1, red 3.6:1 on white): `--theme-good-text` and
  `--theme-bad-text` (5.1:1 and 5.8:1 light, 6.9:1 and 4.9:1 dark) now colour
  the Studio's better / worse values and error messages. Colour-only
  information found and fixed: the editor panel's and the Optimiser's
  better / worse deltas (now ▲ ▼ and words) and the Optimiser's « key of the
  chosen character » border (now dashed as well). Windows high contrast
  (`forced-colors`) keeps the figures' colours instead of erasing the bars.
- **Reflow.** At 320 px the fingering editor's fixed-size board widened the
  Comparer page: it scrolls inside its own focusable box now; the result and
  heatmap tables scroll in focusable boxes.
- **Site.** A pause button for the Ergopti+ hero demo when it cycles
  (WCAG 2.2.2); the English Ergopti+ page sets `lang="en"` (WCAG 3.1.1); the
  buttons nested in links (installation, benchmarks, presentation: two focus
  stops each, which axe does not flag) are links styled as buttons, and a
  source check refuses a new one; the legacy `/ergopti-plus-old` page (still
  linked from the new one, so kept) holds its paragraphs and spacers inside
  list items.
- **Scan reliability.** The scan waits until no frame is `aria-busy`: a
  Comparer still computing dims its ranking, which once read as 66 contrast
  failures in one run.

## Third pass, Studio and site (2026-11-17, Paris time)

The axe gate stays at 0 nodes; it now also restores, undoes and scans the
Comparer's « Undo » lines.

- **Undo after a restore (WCAG 3.3.4).** The Comparer's four « Restore »
  buttons (weights, ideal load, shortcut letters, keyboard forms) and the
  fingering editor's reset still act at once, then a polite status line
  right after the button says « … : defaults restored. » with an « Undo »
  button one Tab away (`layout_analysis/undo_offer.js`, 21 locales). No
  timer (WCAG 2.2.1): the offer stays until the section is edited again or
  another restore replaces it; after an undo the focus returns to the
  restore button. A section already at its defaults offers nothing.
- **Heatmap keys (WCAG 1.4.11).** The ramp keeps its look; every key wears
  a 1 px edge of the ramp's hue (`--theme-chart-ramp-edge`, `#5f86bf` light,
  `#6d8fbd` dark) inside the surface gap: 3.7:1 and 4.2:1 against the
  surface, 3.2:1 and 3.8:1 against the light end, so a key worth zero keeps
  its shape. The dataviz validator (`--ordinal`) still reports the light end
  itself below 2:1, which the edge answers.
- **Fingering editor.** The four finger tints (30 % of the system red,
  orange, green and blue) failed every validator check (normal-vision ΔE
  7.7, colour-blind ΔE 3.3, 1.3:1 on the surface). The fingers now take the
  validator's first four categorical slots in their fixed order from the
  pinky (`--theme-chart-cat-1..4`): light `#2a78d6 #eb6834 #1baf7a #eda100`
  passes (worst adjacent colour-blind ΔE 9.1 protanopia, normal vision
  22.9; aqua and yellow 2.8:1 and 2.2:1 on white, answered by the finger
  printed on every key), dark `#3987e5 #d95926 #199e70 #c98500` passes every
  check (8.4, 19.8, all ≥ 3:1). The hue is the key's 2 px edge; the key is a
  22 % tint, so its printed finger stays above 4.5:1.
- **App windows.** The metrics dashboards' muted text (units, help, table
  headers) was the system tertiary grey `#86868b`, 3.3:1 to 3.6:1 in light:
  now `#636366` (5.5:1 on the page, 4.8:1 on the headers; dark was already
  above 4.5:1). The AI prediction tooltip's hint line and info bar were
  2.7:1 and 1.8:1 on its `#242424` panel: now `#999999` and `#8f8f8f`
  (5.5:1 and 4.8:1) on Windows and macOS, which read them from
  `_shared/core/ui/data/tooltip/constants.toml`; the Linux prediction
  tooltip draws neither line. The site's tooltip demo
  was fixed in the first pass.
- **Languages (WCAG 3.1.2).** Under the English Ergopti+ page, ten sections
  written only in French (hotstrings, AI, keyboard, metrics, trackpad,
  customization, Ergopti bonuses, the live typing demos) and five blocks
  of the installation page were read as English: they now say `lang="fr"`, their English example words
  `lang="en"`, and the interface languages' names their own language. Every
  literal `t()` key has an English entry (five words spelled alike).
- **Gates.** `tools/test/test-app-colour-contrast.cjs` (edge, finger hues,
  metrics text, both themes), `tools/test/test-ergopti-plus-languages.cjs`,
  a text-contrast rule in `test-tooltip-style-single-source.cjs`, and the
  undo walk in the axe gate (`exerciseUndo`).

## Native Ergopti+ UI (code audit, 2026-11-17)

A read of the three drivers, no screen reader yet. No native layer reads the
system's accessibility settings (Windows high contrast, animations or text
scale; macOS reduce motion, increase contrast or transparency; GNOME
`org.gnome.desktop.interface`) and none announces anything (no UI Automation
notification, NSAccessibility post or AT-SPI announcement); the WebView pages
follow `prefers-reduced-motion` and `forced-colors` through `theme.css`, but the
site's own settings (`a11y_prefs.js`) are kept in browser storage, which the
app's WebViews do not keep across restarts.

| OS      | Where                                                                                                   | Gap                                                                            | Fix                                                                 |
| ------- | ------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ | ------------------------------------------------------------------- |
| Windows | `core/lifecycle/engine/lifecycle.ahk` `UpdateTrayIcon`                                                  | the tray tooltip is never set; paused is told by the icon only                 | set `A_IconTip` to « Ergopti+ » / « Ergopti+ (paused) », translated |
| Windows | `ai/ui/menu/actions.ahk` (three `TrayTip`)                                                              | title and body swapped, read in the wrong order                                | swap the arguments                                                  |
| Windows | `core/ui/ui/editors.ahk` (GPT link), `modules/updater/changelog.ahk` (channel), `infra/input_probe.ahk` | an Edit or drop-down without a label before it                                 | a Text label before the control                                     |
| Windows | `hotstrings/ui/hotstrings_config_window/hcw_helpers.ahk`                                                | four « ↺ » buttons read as a symbol; a colour swatch read as a progress bar    | a translated word; a Text control painted with its colour           |
| Windows | `core/ui/ui/tooltip/helpers.ahk`, `llm.ahk`                                                             | previews and predictions never announced; colours fixed, high contrast ignored | opt-in UIA notification; system colours when high contrast is on    |
| macOS   | `menu/ui/init.lua`                                                                                      | the menu-bar item is an image with no title or tooltip                         | done: tooltip « Ergopti+ » / « Ergopti+ (paused) », 21 locales      |
| macOS   | `menu/ui/builder/canvas_badge.lua`                                                                      | the first menu row is an untitled canvas image                                 | done: the pill's text is its tooltip                                |
| macOS   | `launcher/Sources/ErgoptiPlus/UpdatePromptPanel.swift`                                                  | unlabelled progress bar                                                        | done: named by its step, each new step announced                    |
| macOS   | `core/ui/ui/tooltip/renderer.lua`, `ui/wpm/wpm_widget.lua`                                              | `hs.canvas` is invisible to VoiceOver                                          | done: previews, spotlight, WPM bursts, banners spoken by VoiceOver  |
| Linux   | `tray/adapters/appindicator.lua`                                                                        | empty accessible description; paused told by the icon only                     | done: the icon's description, paused or not, 21 locales             |
| Linux   | `core/ui/ui/dialog_host.lua`                                                                            | caption not bound to its entry or list; empty window title fallback            | done: caption bound to its field; « Ergopti+ » as fallback          |
| Linux   | `core/ui/adapters/graphics_renderer.lua`, `wpm_surface.lua`, `spotlight_overlay.lua`                    | cairo-drawn, no text for AT-SPI                                                | done: previews, spotlight (Orca notification), WPM window named     |

Third pass on macOS and Linux (2026-11-17): the rows marked « done » above,
and the system settings the previews follow. macOS reads Reduce transparency
and Increase contrast (`hs.screen.accessibilitySettings`, at most once a
second) and draws the hotstring and AI previews opaque under either; while
VoiceOver runs, each new preview is spoken once through VoiceOver's own
AppleScript `output` (allowed in VoiceOver Utility), never otherwise. Linux
reads `screen-reader-enabled`, `high-contrast` and `enable-animations` with
background `gsettings` children every five seconds (never on the keystroke
path): high contrast makes the previews opaque and, with the screen reader on,
the preview window is an AT-SPI notification Orca speaks, a tooltip otherwise.
Announcements follow the screen reader's state, with no setting of their own
(decided on 2026-11-17, to review by the maintainer). The WPM widgets, the
spotlight overlay, the `hs.alert` banners and the GNOME text scale followed in
the fifth pass below; Reduce motion is read, but no native preview animates.

The screen-reader checks only a real machine can answer are in
TODO-tests-windows.md, TODO-tests-macos.md and TODO-tests-linux.md
(« Accessibility » items).

The Swift update panel's XCTest (`CatalogUpdateUserDriverTests`: the bar
named by its step, a reused bar following its new step, the panel opening
and closing) runs in CI: the macOS « Launcher XCTest and native probes »
cell of dev run 45568762252 (commit 915ec5e8, 2026-11-25 08:54 Paris time)
passed its 15 cases among 778.

### Windows fixes (third pass, 2026-11-17)

Every Windows row of the table above is fixed, with the tests
`tests/unit/platform/system/test_accessibility.ahk` and
`tests/meta/platform/system/test_accessibility_sources.ahk` (slug
`a11y-native-2026-11-17`); `platform/system/accessibility.ahk` holds the
native calls.

- **Tray.** `A_IconTip` says « Ergopti+ » or « Ergopti+ (paused) » in the
  active language (`tray/state_tip.ahk`, from `UpdateTrayIcon`); a pause taken
  while the navigation layer shows its name there becomes the text the layer
  restores. The three swapped `TrayTip` calls of the AI menu take the text
  first; a source guard refuses a title key as the first argument anywhere.
- **Names.** Labels before the Win + G link field, the Releases window's
  channel picker and the input check's field; the release notes and the four
  « ↺ » buttons are named through dynamic annotation (`IAccPropServices`,
  « Restore default: Delay (ms) »…); the colour swatch is a painted Text, no
  longer a progress bar at 100 %.
- **High contrast and text size.** The hotstring and AI tooltips read
  `SPI_GETHIGHCONTRAST` and `TextScaleFactor` at boot and on
  `WM_SETTINGCHANGE` / `WM_SYSCOLORCHANGE`: under a contrast theme every
  text, rule and border takes `COLOR_INFOTEXT` on `COLOR_INFOBK` with no tint
  wash, and « Make text bigger » scales their fonts. No native Windows surface
  animates, and WebView2 gives the pages `prefers-reduced-motion` and
  `forced-colors` from the same settings, so `SPI_GETCLIENTAREAANIMATION` is
  not read.
- **Announcements.** While `SPI_GETSCREENREADER` says a screen reader runs,
  a presented tooltip becomes a polite live region named by its previews (not
  the struck-through alternates) or by the selected line of a finished
  prediction, then raises `EVENT_OBJECT_LIVEREGIONCHANGED`; the same text is
  not repeated within 3 s. A UI Automation notification was tried first and
  refused: releasing the host provider of a driver window blocked the window's
  own thread, which is the keyboard driver's. No setting: the screen reader's
  running flag is the opt-in (decision pending in TODO.md).
- **Left.** Whether Narrator, NVDA and JAWS speak the live region is a
  TODO-tests-windows.md check; native windows other than the tooltips keep
  fixed font sizes at a larger text size (fixed in the fourth pass below).

## Fourth pass, Windows and shared UI (2026-11-18, Paris time)

A code pass on the Windows maintainer's PC with no live check: no key
injection, no native window opened on purpose, headless Chromium only. The
axe gate was already at 0 nodes (`site-accessibility-baseline.json` is
empty), so it had nothing left to lower.

### Native window text size and screen readers (Windows)

- **Text size.** « Make text bigger » (Settings > Accessibility > Text size,
  the `TextScaleFactor` the tooltips already read) reaches the system fonts
  only: a window that asks for a size by number keeps it. Every native window
  of the driver now sets its sizes through `Gui_SetFont`
  (`core/ui/engine/font_scale.ahk`), which multiplies each « sN » by the scale
  read when the window is built: 19 calls in 12 files (update prompt and
  check, Versions window, hotstring settings, action and app pickers, path
  dialogs, model browser fallback, prompt dialog, gestures help, apps editor
  dialog, delimiter prompt, the bundled App Cloner and Encryptor). The display
  scale needs nothing: AutoHotkey turns points into pixels with the screen's
  DPI. Each window file includes the helper itself, so a test child that loads
  one window file gets it. A source guard refuses a size given straight to
  `SetFont` outside the tooltips (scaled through their style globals) and the
  WPM pill (the canon's fixed geometry, shared with macOS and Linux). A window
  already open keeps its size until reopened; fixed widths may wrap or clip at
  225 % (a TODO-tests-windows.md check).
- **Fixed greys.** Three status lines (update prompt date, update check log
  line, hotstring settings status) were painted « Gray », 3.4:1 on the dialog
  face and blind to a contrast theme: they take the system text colour, and a
  guard refuses a fixed text colour in a native window outside the tooltips
  and the WPM pill.
- **WPM widget.** The pill and the graph were nameless painted windows. While
  `SPI_GETSCREENREADER` says a screen reader runs, the shown surface is named
  by the value it draws (« 72 WPM », unit in the active language), set only
  when the value changes; nothing is announced, the value changing every
  second.
- **Spotlight.** While a screen reader runs, the shortcut's circle window
  says « Mouse pointer highlighted » (`accessibility.spotlight_shown`, 21
  locales) through the same polite live region as the tooltips.
- **Note.** `SPI_GETSCREENREADER` was on on the maintainer's PC: some
  programs set it without a screen reader. These names and notices, and the
  tooltip previews of the third pass, then reach Windows' accessibility tree
  without anyone hearing them; the test children that prove timers and
  surfaces read the flag as off instead of trusting the host.

Tests (slugs `a11y-text-scale-2026-11-18`, `a11y-readers-2026-11-18`,
`a11y-cvd-2026-11-18`): `tests/unit/platform/system/test_accessibility.ahk`
(the scaling arithmetic, a real control's font at the system scale, the WPM
names and the Spotlight notice through injected seams) and
`tests/meta/platform/system/test_accessibility_sources.ahk` (the two source
guards).

### Colour vision review

Checked with the dataviz validator (OKLab, Machado 2009 CVD simulation) and
WCAG contrast ratios computed from the resolved `theme.css` tokens.

| Surface                        | Finding                                                                                                                                                                                                                                                                                             | Fix                                                                                                                                                                                                                                                                                                    |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Hotstring palette (14 colours) | As swatches it fails the categorical checks (yellow off the lightness band, cyan, brown and grey below the chroma floor, grey and brown ΔE 3.2 under protanopia, 5.3 in normal vision; yellow 1.4:1, orange 2.4:1, lime 2.9:1 on white). Every swatch has its name beside it in the picker.         | None needed for the picker: the name is the identity, the swatch a hint.                                                                                                                                                                                                                               |
| Tooltip tint of the palette    | The tint keeps the hue at a fixed lightness and saturation: the grey `#6e6e73` (a faint blue, chroma 0.02) became a navy `#05053d` panel, beside the indigo's `#050e3d`, so the default « personal » category looked like the indigo one. Text on every tint is 11:1 or more, labels 4.8:1 or more. | Below a chroma of 0.05 an accent is grey and keeps the neutral panel, in the three drivers (`tint.js`, `tint.lua`, `_TooltipMixTintHex`), with a `near_gray` contract vector. Every other palette hue keeps its tint.                                                                                  |
| Onboarding                     | Step dots told done, current and to come by hue alone (pale grey 1.4:1, green 2.0:1 on the page); hints `#888` 3.3:1; white on the system blue 4.0:1 (primary button); blue selected language, chosen answer and separators 3.5:1 to 4.0:1; a refused trigger character was only a red edge.        | Dots by shape (ring, filled dot, wider bar, edges 5.3:1 and more) and a progress bar « Step 3 of 8 » for screen readers; hints `#636366` 5.5:1; `--theme-accent-fill` and `--theme-accent` (5.1:1 to 5.8:1); a written refusal « Enter 1 to {1} visible characters. » with `aria-invalid`, 21 locales. |
| Download window                | Statistics and detail line `#888` 4.4:1; the Cancel button's red 4.1:1 on its own wash. Progress and kinds are said in words beside their colours; the bars hold 3.3:1 and more against their track.                                                                                                | `#999` 5.4:1; Cancel `#ff8e85` 6.2:1.                                                                                                                                                                                                                                                                  |

Open: the tooltip tints of the other palette hues sit at one lightness by
design (13 %), so a colour-blind reader tells categories apart by the
preview's text, not by its wash; a category shown in words in the tooltip
would be a design change for the maintainer. A concrete proposal (a short
category label beside the trigger label, one resolver with a contract vector
on the three drivers, its own preview switch) waits in `TODO.md` under
« Colour vision ».

### Error messages (WCAG 3.3.3)

A survey of the English locale found 479 error-like keys, about 155 of them
already saying what to do. Of the about 60 shown on Windows or in the shared
pages without a next step, 30 now end with one, in the 21 locales, chosen
from what the calling code allows: try again and read today's log (updater
tag, update check, download window, screenshot, agent action), close the
program holding the file (update settings, proxy setting, personal
hotstrings, unused keys, emulated layout), free space or a writable folder
(onboarding, editor saves, Studio data folder, metrics export), the
clipboard (colour copy, editor copy), browser storage (editor tabs, Compare
hand-off), reload or reopen (Comparer store and corpus, metrics, apps
dashboard, Versions window), reinstall (missing or broken
`constants.toml`), the connection (healthcheck network), the AI model and
key (translation, agent). Left without a remedy on purpose: the Optimiser's
corpus and worker refusals (it already offers « Try again »), labels, titles
and the other codes of `layout_editor.error.*`, which this pass did not
trace to a caller.

The second batch (2026-11-18) traced 33 more to their callers and gave each
the step it allows: the bundled apps (choose the program or the file again,
the password used to encrypt, a writable folder), the Windows gesture rows
(« Auto-configure » in the same menu, reopen the menu), the layout manager
(« Refresh », wait for the running operation, move the foreign file, the
connection, today's log), the model browser (« Install Ollama », « Install
MLX ») and the editor codes shown after an action (the use named in
parentheses, wait for the save, reload the page, a supported browser, the
log). `tools/test/test-error-messages-say-how-to-recover.cjs` pins the
English step of these 63 messages and refuses a locale that keeps the
English text, changes a placeholder or does not quote its own label. Left
without a remedy on purpose: the other `layout_editor.error.*` codes, which
state a validation rule (the fix is the rule itself), and the layout
manager's « No catalogue available », always followed by the cause that
names the remedy.

The third batch (2026-11-19) went through the 40 editor codes left. Eight
were failures after all and now end with their step: a refused compile (undo
the last change), a refused Windows elevation (install again and accept the
prompt), the catalogue and the Studio hand-off (reload or reopen), the layer
file (the place in parentheses), a `.keylayout` that does not read (save it
again in Ukelele), a file that is not a layout source (one the editor
saved) and a newer source version (update Ergopti+). The test now lists the
other 32 with a kind and a reason, and fails on any `layout_editor.error.*`
key that is neither: 22 validation rules (the field is in parentheses), 7
that give their step inside the sentence (the step quoted and checked), one
label (`generic`), one fragment shown only inside « Your saved tabs could not
be restored » and `studio_unreadable`, which suggests nothing on purpose
because moving the damaged file aside would lose the user's Studio data.

### Keyboard walk of the Studio (WCAG 2.1.2, 2.4.3, 2.4.7)

`tools/test/browser/studio-keyboard.playwright.cjs` serves `static/` as the
site does and walks the editor, the Comparer (folded, then with its details
and settings open) and the Optimiser with Tab alone, then back with
Shift+Tab: the focus must leave the page at both ends, never meet a stop
twice, go down the page, land on visible elements, and retrace its way;
`tools/test/test-keyboard-walk.cjs` proves the analysis refuses each of these
failures. The first run found a trap: the editor's « Try » field simulated
every key, Tab included, so the keyboard could enter it but not leave
(WCAG 2.1.2). Tab and Shift+Tab now move the focus on from it. The walks:
editor 216 stops, Comparer 76 (256 unfolded), Optimiser 64, each out at both
ends. No Studio page has a time limit (WCAG 2.2.1): the third pass's undo
offers stay until replaced.

### Keyboard walk of the native windows (Windows, WCAG 2.1.1, 2.1.2, 2.4.3)

`tests/unit/platform/system/test_native_keyboard_walk.ahk` opens 14 native
windows of the driver through their real openers (the AI profile prompt,
the gesture backend picker and manual setup window, the composer check
report, the ChatGPT link editor, the application picker, the native
fallbacks of the hotstring settings, paths editor, action picker and update
prompt, the keyboard slot picker, the new delimiter prompt, the bundled
apps' question and the Encryptor drop window), off screen and without
activation, and walks each with Tab and back with Shift+Tab
(`tests/support/native_keyboard_walk.ahk`). The keys are posted to the
focused control of the driver's own thread, so AutoHotkey's message loop
handles them as a real key and nothing reaches another program. Every
focusable control (one stop per radio group) must be reached, no control may
keep the focus, no stop is met twice and Shift+Tab retraces Tab; the first
three tests prove it refuses a WantTab trap and a control without a tab
stop. No window trapped the keyboard. The update prompt's release notes sit
in a WebView2 that Tab does not enter (« Open on GitHub » shows them); WebView2 hands the focus back to the next native control on its own
when Tab leaves its last element. Not walked: the magic key captures (their
input hook takes the next key by design and says Escape cancels), the
system MsgBox and InputBox, and the WebView2-only windows (walked in the
browser, next section).

### Keyboard walk of the native windows (Linux, 2026-11-25, Paris time)

The Linux driver's native windows are its own GTK 3 dialogs
(`core/ui/ui/dialog_host.lua`); the tray menu is the desktop's and the
other windows are WebKitGTK pages, walked in the browser.
`tests/hardware/run_dialog_keyboard_walk.lua` builds each kind through the
module's own `main` (its binder seam wraps `Host.bind` and replaces only
`gtk_dialog_run`), shows it on an X server, gives its window the keyboard
and sends real Tab, Shift+Tab and Escape through XTest. The rules are the
Windows walk's: every mapped, sensitive, focusable control is reached (a
scrolled window that hands the focus to its list is not a stop), the round
comes back to its first stop with no stop met twice, Shift+Tab retraces
it, and Escape closes the dialog with no answer. The file and folder
choosers are GTK's own widget, whose Shift+Tab takes one stop Tab skips
(the path bar's scroll button): they are held to no trap either way and to
reaching the file list and the answer buttons. A window that swallows Tab
must be refused, and is. All seven kinds pass (52 checks); CI runs the
profile beside the dialog title profile, in the desktop-webview row.

### Keyboard walk of the native windows (macOS, 2026-11-25, Paris time)

The macOS driver draws one native window of its own, the Swift update
panel (`launcher/Sources/ErgoptiPlus/UpdatePromptPanel.swift`); its other
native windows are AppKit's (`NSAlert`, `NSOpenPanel`) or Hammerspoon's
wrappers of them (`hs.dialog`, `hs.chooser`), whose keyboard handling is
the system's, and its other windows are WKWebView pages, walked in the
browser. The panel's buttons are NSButtons in one stack, so Tab follows
the window's key view loop once Full Keyboard Access is on, and the first
button answers Return. Escape is not bound by the panel's code: no button
carries the Escape key equivalent and the panel has no
`cancelOperation(_:)`. Making Escape perform the close button (« no
choice », never a download) needs a Swift change proved by an XCTest on a
Mac; this pass ran on Linux, so it is left in TODO.md, and the walk with
Full Keyboard Access is a TODO-tests-macos.md check.

## Fifth pass, the app's WebView windows (2026-11-18, Paris time)

`tools/test/browser/app-windows-accessibility.playwright.cjs`
(`npm run test:browser:app-accessibility`, its own step of Core / js) opens
the 21 windows Ergopti+ shows in its own WebView, at their
`apps.manifest.json` size, from a loopback server that serves `static/`. A
fake host takes the page's bridge messages and answers them with fixture
data (`app-windows-fixtures/`), so every list, chart and table is filled;
each window also has the states a user opens (forms, dialogs, tabs, failure
views, onboarding steps): 65 states in all. Each state is scanned by axe in
both colour schemes and walked with Tab and Shift+Tab, as the Studio walk
does, and each stop must show a focus indicator of its own (its look
focused differs from its look blurred). Axe nodes and walk problems are
counted against `app-windows-accessibility-baseline.json`;
`tools/test/test-app-windows-accessibility-ratchet.cjs` proves, without a
browser, that the ratchet refuses a new row, that every page under
`_shared/ui/` is audited or exempt for a stated reason (the Studio pages and
the Studio window, scanned by the site gates), and that each fixture posts to
its page's bridge. The pages post over WebView2's `chrome.webview` by
default; `--bridge=webkit` posts over `webkit.messageHandlers`, the macOS and
Linux bridge, and gives the same counts.

Before the fixes, scanned on the previous commit's pages with the same
fixtures: at least 390 nodes. After: 35, all in the layout manager, whose
files another change owned at the time. Per window: onboarding 87 → 0,
changelog 56 → 0, metrics_apps 36 → 0, hotstring_editor 33 → 0,
hotstrings_config_window 28 → 0, metrics_typing 27 or more → 0,
action_picker 24 → 0, paths_editor 20 → 0, numeric_prompt 12 → 0,
healthcheck 10 → 0, model_browser 10 → 0, prompt_editor 9 → 0,
token_prompt 2 → 0, update_check 1 → 0; error_dialog, config_cleanup,
download_window, release_notes, personal_info_editor and physical_shortcuts
had none.

- **Contrast (1.4.3).** Hints, notes, tags, dates and KPI colours; white text
  on light metrics cards; the onboarding accent under a dark system; white
  labels on light accents (now the accent fill token); the speed and accuracy
  gradients of the typing tables.
- **Links (1.4.1).** Release-note links are underlined at rest.
- **Names (1.3.1, 4.1.2).** Labels bound to their fields, rich editors named
  as text boxes, document titles, scrolling boxes focusable and named,
  dialogs with their role and name.
- **Keyboard (2.1.1).** The changelog's release rows, the action picker's
  headings and contents, the hotstring editor's folds, titles and deletes,
  the onboarding's language choice, the metrics' app names and categories are
  buttons now.
- **Focus (2.4.3, 2.4.7).** The dialogs of the hotstring editor and the
  metrics windows keep the focus inside (the rest of the page is inert),
  Escape closes them and the focus returns to the opener; the hotstring
  editor's trigger and output fields no longer take Tab (Shift+Tab was
  trapped there, Tab jumped to Save); the hotstring settings and the bulk
  move list lost their `outline: none`.

Proof by reverting: the gate run on the previous commit's `static/`
(`--root=<copy>`) shows every row above again, or stops on the state
assertion that covers a fix the scan cannot see (a release row selected from
the keyboard, a heading folded with Enter, the focus entering a dialog, one
tab read as pressed).

Host paths checked: the fixes are HTML, CSS and page script, with no new
`<link>` or `<script>` tag (the macOS builder inlines only its exact
`<link rel="stylesheet" href>` and `<script src>` forms) and no new inline
event handler (the Linux document policy refuses them on nonce pages); no
host script queries a selector or calls a function the fixes renamed.
`inert` and `Array.prototype.at` need WebView2 102, Safari 15.5 and
WebKitGTK 2.36 or later. Not exercised: the Linux `document_bridge`
admission handshake, which the fake host skips by calling the pages' entry
points.

Left: the layout manager's 35 contrast nodes; the hotstring editor's section
reordering is drag only (2.5.7); the metrics tooltips open on hover only
(1.4.13); the action picker's list is not a listbox, so the arrow-key
highlight is not announced; the typing metrics' trend arrows have no text;
the physical shortcuts page declares English whatever its strings; a few
untranslated labels (the hotstring editor's search, the action picker's
« Table of contents »).

## Fifth pass, macOS and Linux drawn surfaces (2026-11-18, Paris time)

A code pass with unit tests only; the spoken results are the « Accessibility »
items of TODO-tests-macos.md and TODO-tests-linux.md.

- **macOS mechanism.** Hammerspoon has no NSAccessibilityPostNotification:
  `hs.axuielement` reads and observes other applications' elements and posts
  nothing, and an `hs.canvas` or `hs.alert` window has no accessibility
  element to name. Every drawn surface therefore speaks through VoiceOver's
  AppleScript `output`, the route the previews already took
  (`core/ui/adapters/system_accessibility.lua`). `announce_event` says one
  user-caused event while VoiceOver runs, and leaves the previews' repeat
  suppression as it was.
- **macOS surfaces.** The spotlight (and a screen teleport) says « Mouse
  pointer highlighted » once it is fully up; the keep-awake on and off banners
  are said when they are really shown; the WPM widget, which a canvas cannot
  name as Windows names its window, says the burst's last speed once when it
  hides, never per refresh, not for a burst at zero, not on a stop or a pause.
- **Linux surfaces.** While `screen-reader-enabled` is on, the spotlight ring
  window is an AT-SPI notification named « Mouse pointer highlighted », which
  Orca speaks when it is mapped (the crosses say nothing), and the WPM window
  is named by the speed it draws, renamed only when it changes, with nothing
  spoken, as on Windows. Off, neither window is touched. The settings reading
  starts with the first drawn surface that binds GTK, not only the preview.
- **GNOME text scale.** `org.gnome.desktop.interface text-scaling-factor` is
  read with the other settings (background `gsettings`, 0.5 to 3): GTK
  applies it to its own widgets and the dialogs, and the cairo previews, which
  set their Pango sizes themselves, now multiply every font size by it, as the
  Windows tooltips follow « Make text bigger ». The WPM pill keeps the canon's
  fixed geometry on every OS.

Tests (slugs `a11y-macos-event`, `a11y-macos-spotlight`, `a11y-macos-alert`,
`a11y-macos-wpm`, `a11y-linux-drawn`, `a11y-linux-text-scale`): macOS
`tests/unit/core/ui/test_system_accessibility.lua`,
`tests/unit/modules/shortcuts/system_actions/test_system_mouse_pause_ownership.lua`,
`test_keep_awake.lua`, `tests/unit/ui/wpm/test_wpm_widget_voiceover.lua`;
Linux `tests/unit/core/ui/test_system_accessibility.lua` and
`test_drawn_surfaces_for_atspi.lua`.

## Sixth pass, reading and languages of the site (2026-11-19, Paris time)

The TODO items « Dyslexia and reading » and « Languages », on the site only
(`src/`); the Studio pages framed by the site keep their own gates.

### Reading (WCAG 1.4.8, 1.4.10, 1.4.12)

`tools/test/browser/site-reading.cjs` measures each page of the site's own
document, in three reading modes, inside the axe gate
(`site-accessibility.playwright.cjs`, `--reading-only` to run it alone):

- **zoom**: a 200 % browser zoom of the scan's 1440 × 900 window (720 × 450
  CSS pixels, device scale 2) with the WCAG 1.4.12 user style sheet (line
  height 1.5, paragraph spacing 2 em, letter spacing 0.12 em, word spacing
  0.16 em);
- **text**: the site's own reading settings at their largest, 200 % text and
  wide spacing, in the full window;
- **default**: an unchanged visit.

Checks: `text-clipped`, a text line outside the padding box of an ancestor
that hides its overflow (up to the first one that scrolls);
`text-overlap`, two text lines of different elements sharing at least a
quarter of the shorter one's height, each cut to what its scrolling
ancestors show (rotated text, the corner banner, is left out: its client
rects are its upright bounding box); `justified-text`, a block laid out
justified that is not running text in a column of 28 rem or more, or any once
the reader aligns text to the start; `line-length`, a paragraph, list item or quote of 120 characters
or more with a line of more than 80 characters (counted per laid-out line).
Elements are counted per page, mode and check in
`site-reading-baseline.json`, ratcheted like the axe rows;
`test-site-accessibility-ratchet.cjs` checks the modes' values and the
baseline's rows without a browser, and keeps `text-align: justify` in its two
sheets (paragraphs on a wide screen, chosen by the maintainer on 2026-12-23).

| Mode and check          | Before | After |
| ----------------------- | -----: | ----: |
| default, justified text |    406 |     0 |
| default, line length    |    255 |     0 |
| zoom, justified text    |    406 |     0 |
| zoom, clipped text      |      6 |     0 |
| zoom, overlapping text  |      2 |     0 |
| text, justified text    |    406 |     0 |
| text, clipped text      |     29 |     0 |
| text, overlapping text  |     42 |     0 |
| **Total**               |   1552 |     0 |

« Before » is the base commit measured with the final checks; the first run
of the checks, before they cut lines to their scrolling boxes, counted 195
overlaps in the text mode, most of them a scrolled table's hidden rows.

What changed, at the root:

- **No justified text.** `typography.css` justified every paragraph and list
  above 600 px; prose now starts at the line's start. Its line height is
  unitless (1.5, not 1.5em), so a larger child gets its own height.
- **Line length.** The article pages' prose column is `58ch` wide and
  centred (`bloc-main main`), the Ergopti+ pages' paragraphs `55ch` (their
  font is narrower), and the components that set a wider `max-width` in
  pixels cap it at `55ch` too; the home and overview introductions likewise.
  70ch measured 84 to 91 characters per line. A block holding a keyboard
  drawing keeps the full width (`:not(:has(keyboard))`): the drawing is
  sized on the window and lost its last keys in a narrowed list.
- **Header.** It was `position: fixed` at `height: var(--header-height)` over
  a spacer of that height: at 200 % text its title wrapped out of the box,
  above the window and over the page. It is now sticky in the page's flow
  with that height as a minimum, a direct child of the page so it holds down
  to the footer, and the narrow-screen menu opens under it whatever its
  height.
- **Skip link.** Hidden at `top: -100px`, it hung over the header once taller
  than 100 px; it now moves up by its own height (`translateY(-100%)`).
- **Banner.** Its subtitle was pulled over its title by a negative margin;
  the two lines now stack in the flow.
- **Cards and grids.** The home products, the overview pages of Ergopti and
  Ergopti+, and the Ergopti+ tap-hold, navigation and power grids had fixed
  column counts or pixel minimums: they now fit as many columns as cards of
  at least a few rem, so larger text gives fewer columns instead of cut or
  overlapping names. Fixed pixel sizes became minimums (the WPM pill, the
  delegation bar, a glyph column), and the provider families and window
  titles wrap instead of ending in an ellipsis.
- **Code blocks** wrap their long lines (`white-space: break-spaces`): the
  article column hides what passes its edge.

Not measured: a plain-language review of the texts (only « trigger »,
« output » and « tracking » were replaced by French words), the table of
contents, which is
sticky at `--header-height` and slides under a header grown taller at 200 %
text, and the Studio frames. The seventh pass did the first two.

### Languages (WCAG 3.1.2)

`tools/test/test-site-languages.cjs` lists, in the markup of every Svelte
file under `src/`, the French text runs holding words at least 20 times more
frequent in English than in French subtitles (the tracked OpenSubtitles 2018
lists of `static/corpus/frequency/`), outside an element that declares a
language, code (`code`, `pre`, `samp`), addresses and identifiers. The
detector found 25 such words on 20 files; each was reviewed by hand:

- **Marked `lang="en"`:** the quoted terms « Same Finger Bigram(s) », « 1u
  Distance From Home » and « rolls », the example words (people, does, don't,
  won't, can't, TYPEWRITER, YOU, the OLD/COULD, AND, -ING, -OUGHT, ALLOW…,
  TWO/WOMAN… lists), « features », « Data Scientists », the « ● live » badge
  of the window frames, and the model catalog's provider labels (English data,
  « Other models » among them).
- **Reworded in French:** « un trigger connu » became « une abréviation
  connue », « les output » « les sorties », « pas de tracking » « pas de
  pistage » (twice, with its English key), and « La license MIT » « La
  licence MIT ».
- **Accepted without `lang`** (`ACCEPTED_TERMS`): the technical terms,
  key names and product or mode names WCAG 3.1.2 exempts (tap-hold, driver,
  layer, layout, bundle, Shift, Enter, Home, Windows, Sway, XKB Symbols, the
  Legacy method, Batch Avancé…), and four French words spelled like English
  ones (office, relatives, natives, replace).

The French site's header, footer, skip link and banner say `lang="fr"`: the
Ergopti+ pages read in English set `lang="en"` on the document, under which
the whole chrome was read as English. The test pins the 17 English passages,
the 6 French chrome texts and the provider label's attribute, refuses a new
English word without `lang` (ratchet `site-foreign-passages-baseline.json`,
empty) and asks to lower the baseline when one goes. Text built by
expressions (`{…}`) is out of its reach: the same detector run over the
built pages' HTML found « tracking » twice (reworded) and otherwise only
names (the model families, « Window Spy », the menu's « Dossier Logs »,
Slack) and a list of letter groups.

The accessibility statement and the settings dialog were kept French by this
pass; the maintainer had them translated through the Ergopti+ `t()` dictionary
on 2026-11-21 (`docs/memory/maintainer-decisions.md`, « The site reads in
English where Ergopti+ does »).

### Gates and host

`node tools/test/test-site-languages.cjs`,
`node tools/test/test-site-accessibility-ratchet.cjs`, and the browser gate
(`npx vite build`, then
`node tools/test/browser/site-accessibility.playwright.cjs build ""`). Each
fails on the base commit: the languages test on the 25 unmarked words, the
ratchet contract on `typography.css`'s justification, the reading gate on
its 1552 elements. On the Windows host of this pass the axe rows matched
the base (6 rows, all in Studio frames, the same counts), and the Comparer's
« fits a phone » check failed on the base as well as after the pass (its
compact tabs measure 327 px in a 320 px window with this host's fonts).

## Seventh pass, header offset, media and plain language (2026-11-19, Paris time)

The three items the sixth pass left on the site (`src/`): the sticky table
of contents, « Images and media », and a plain-language review.

### Nothing under the sticky header (WCAG 1.4.10, 1.4.12)

The header is sticky with `--header-height` as a minimum and grows with the
text. The boxes placed under it read that minimum: the sidebar table of
contents (`layout.css`), the narrow-screen banner (`banner.css`), the
keyboard reference (`+layout.svelte`), the anchored headings
(`scroll-padding-top`) and the narrow-screen menu. The header now measures
itself (a `ResizeObserver` in `Header.svelte`) and publishes its height as
`--header-offset`, which all of them read; the sidebar's `max-height` also
lost a missing space that made its `calc()` invalid.

The reading gate gained a `header-cover` check in the zoom and text modes:
each box positioned sticky or fixed at a nonzero `top` (so meant to sit
under the header) is measured where it starts to stick, the window scrolled
to the top of its parent, and must not start above the header's bottom edge
(a box pushed up by the end of its parent scrolls away, as it should).
`test-site-accessibility-ratchet.cjs` refuses `var(--header-height)` outside
the header itself.

| Mode and check     | Before | After |
| ------------------ | -----: | ----: |
| text, header cover |      6 |     0 |
| zoom, header cover |     20 |     0 |

Before, the table of contents started 71 px under the header at 200 % text
on the six pages that have one, and the dev banner 8 px under it at 200 %
zoom on the 20 pages scanned at that width. Left: the Studio shell
(`src/routes/studio/+layout.svelte`) still subtracts `--header-height` from
the window height; it was being changed elsewhere, so the ratchet lists it
as pending and it should read `--header-offset`.

### Images and media (WCAG 1.2.1 to 1.2.3)

The site has no `<video>` and no embedded player. Its demos (the Ergopti+
hero, the live session, the WPM widget) are animated text in the page, so
their words are in the DOM, and the hero has a pause button. The GIFs under
`static/media/ergopti_plus/` are shown only by the repository README on
GitHub, not by the site; the promo video under `video/` is not published
on it. Nothing needed captions. `tools/test/test-site-video-captions.cjs`
guards the next video: each `<video>` under `src/` holds a default
`<track kind="captions">` whose WebVTT file exists under `static/`, and each
video or embedded player is tied to a transcript (`aria-describedby`, or a
link marked `data-transcript-for`). Its self-test proves it refuses each
missing part.

### Plain language (WCAG 3.1.5)

Sentences of 30 words or more were listed on the main pages and edited,
not rewritten, one commit per page group: the layout presentation (10
sentences), the Linux installation (5, and a typo), the Ergopti+ overview
and presentation (« hotstrings » and « tap-holds » glossed as « expansions
de texte » and « touches à double fonction », « driver » and « layout »
replaced by « logiciel » and « disposition », « snippets de boilerplate »
dropped; the English dictionary follows), the home card of Ergopti+ and
the accessibility statement. The diffs are the evidence. The longer hero
subtitle then made an 86-character line in its 600 px box: the box is now
`min(600px, 55ch)` like the other Ergopti+ paragraphs. Left: the layout
use, information and benchmark pages and the other Ergopti+ pages.

### Gates and host

`node tools/test/test-site-accessibility-ratchet.cjs`,
`node tools/test/test-site-video-captions.cjs`,
`node tools/test/test-site-languages.cjs`,
`node tools/test/test-ergopti-plus-languages.cjs`, and the reading gate
(`node tools/test/browser/site-accessibility.playwright.cjs build ""
--reading-only`) on a fresh build: 0 reading elements, and the 26 above on
the base build. The full gate stops on the Comparer's « fits a phone »
check, on the base build as well, as in the sixth pass. `npm run test:js`
and `verify-change` refuse this host (Node 22.16, pinned 22.22.2).

## Eighth pass, reflow on a phone (2026-11-19, Paris time)

### No sideways scroll at 320 and 375 px (WCAG 1.4.10)

With the site's 200 % text on a 320 px phone every page was 390 px wide
(392 at 375 px): the header did not wrap and its title, a flex item, could
not shrink below its longest word, so the accessibility button and the
menu icon sat past the window's edge. The header now wraps: the title
takes the first row, the two controls a second one, right aligned, still
in the tab order and at 40 and 48 px (WCAG 2.5.8). Its tagline is a block
rather than a paragraph, so the wide spacing's 2 em under paragraphs no
longer makes it taller (258 px at 320 px, 269 before). The dev and release
banner's two lines became block labels for the same reason: under the
WCAG 1.4.12 spacing they spilled out of the banner's fixed height, under
the header.

Once the header fitted, four pages still scrolled sideways, each fixed at
its cause: a page-title word wider than the window (headings break such a
word), a phrase kept on one line (`.nowrap` wraps under 480 px), the
gradient name's half-em side padding when it ended a line (its gradient
keeps its stretch through its background size), and the legacy Ergopti+
cards, whose implicit grid track was as wide as their longest word.

The reading gate (`site-reading.cjs`) gained four phone modes, `text-320`,
`text-375` (the site's largest text settings) and `zoom-320`, `zoom-375`
(a 200 % zoom of a window twice as wide), with a `reflow` check: when the
page's scroll width passes the window's, the outermost boxes ending past
its right edge outside a box that scrolls or clips them sideways, or the
scroll width alone (a text node, a pseudo-element). Rows are ratcheted
with the other reading rows, and the baseline stays empty.

| Mode and check   | Before | After |
| ---------------- | -----: | ----: |
| text-320, reflow |     42 |     0 |
| text-375, reflow |     22 |     0 |
| zoom-375, reflow |      1 |     0 |

Before, on the base build with the gate added: 38 rows, every page
measured at both text widths (the header's two controls), and the four
pages above.
The Studio pages are left out of `text-320` by name (`PENDING_ROUTES`):
the Studio shell (`src/routes/studio/+layout.svelte`, changed elsewhere)
is at least 480 px tall under the header and its menu bar alone takes
about 500 px there, so the workspace is 0 px tall and the page never
shows. Fixed afterwards (2026-11-19, Paris time): below 24 em of its own
text the shell folds its tabs and « Apparence » into a menu button named
after the current tab, the open menu laid over the workspace, and the row
is removed. At 320 × 640 px with 200 % text the bar went from 503 to 83 px
and the workspace from 0 to 397 px; `exerciseStudioBar` in
`site-accessibility.playwright.cjs` opens that menu on every tab and
requires the workspace to outgrow the bar.

Gates: `node tools/test/test-site-accessibility-ratchet.cjs` and
`node tools/test/browser/site-accessibility.playwright.cjs build ""
--reading-only` on a fresh build (0 reading elements), format and
convention lints. `npm run test:js` and `verify-change` refuse this host
(Node 22.16, pinned 22.22.2).

## Eighth pass, outline, tables and error steps (2026-11-19, Paris time)

### Headings and landmarks (WCAG 1.3.1, 2.4.1, 2.4.6)

`tools/test/lib/heading-landmarks.cjs` reads a page as a screen reader moves
through it (hidden, unrendered and inert parts left out; inside an open
modal dialog, the dialog alone) and asks for one h1, no skipped level, one
main landmark, and a name on every navigation, region, complementary,
search and form landmark, never two of one kind under one name.
`tools/test/test-heading-landmarks.cjs` proves each refusal without a
browser. The Studio keyboard walk now fails on any of them: the editor had
no h1 and two unnamed complementary landmarks (the inspector column and the
magnifier inside it); it has a visually hidden h1 « Layout editor », the
column is « Key properties » and the magnifier a region named by its
heading. The app windows' scan counts them under `heading-landmarks` in its
ratchet. Its first run found problems in 50 states of 17 windows (a few of them open modal dialogs, which it now reads alone); the windows
now have one main each (a `main` element or `role="main"` on the existing
container, so no layout changes), an h1 (the visible title, or a visually
hidden one, `.theme-sr-only` in `theme.css`, where the title bar is the
title), release notes read from level 2 under it (`renderMarkdownInto`
`topLevel`, through `aria-level`, so the look stays) and the typing
dashboard's scrolling tables named once their card's heading is
translated. Left in the baseline: the apps dashboard's three chart tabs,
whose h3 chart titles follow the h1 while their h2 cards sit on another tab.

### The Optimiser's result as a table (WCAG 1.1.1, 1.3.1)

Under the two boards, « Show both layouts as a table » unfolds a focusable
region with a row per drawn key in reading order: its place (« row 2,
key 3 »), what it types on the start and the best layout (a dead key and
Space in words), and « Changed » or « Unchanged », with a glyph and a
dashed edge as the boards outline it. `exerciseResultTable` in
`layout-optimizer.playwright.cjs` checks it against both boards.

## Ninth pass, semantic markup, keyboard operability and reading choices (2026-11-19, Paris time)

Maintainer requests of 2026-11-19: no div or span where an element has the
meaning, blocking gates, and everything operable from the keyboard on the site
and in the WebView windows.

- **Semantic markup.** The site's Svelte files held 576 div and span
  elements (255 div, 321 span, counted by the compiler's parser); 451 are
  left (163 div, 288 span, three of them from the Studio shell's new menu),
  each justified. Cards and lists became ul / li
  (with article where a card stands alone), label and value pairs dl, steps
  of a page section with a heading, page tops header, captions figure /
  figcaption, the contact box address, the installation links a named nav,
  the filter row search, the corner banner a named aside, the footer links a
  named nav. What stays is listed in
  `tools/test/site-semantic-html-allowlist.json`, one entry per file and
  element (first class, id or none) with its exact count, a kind (layout,
  styling-hook, icon-layer, decorative, mount, aria-widget, dl-group,
  language) and a reason. Pixel screenshots of every page at 320 px and
  1280 px, light and dark, before and after: identical except the regions
  that differ between two runs of the same build (the framed Comparer, whose
  results and height settle at different times).
- **Gates.** `tools/test/test-site-semantic-html.cjs` (shared judgement
  `tools/test/lib/semantic-markup.cjs`, Svelte reader
  `tools/test/lib/svelte-markup.cjs`) fails on an unlisted div or span, on a
  count above or below its entry, on any interactive div or span (handler,
  interactive role, tabindex other than -1), on any Svelte a11y warning and
  on an unlisted svelte-ignore. `tools/test/test-site-image-alternatives.cjs`
  fails on an img without alt, an svg neither hidden nor a named image, and an
  icon-font glyph neither hidden nor named. On the code before this pass they
  report 2 interactive div, 3 Svelte a11y warnings and 55 unnamed icons.
- **Keyboard operability.** `tools/test/lib/keyboard-operability.cjs`
  records every pointer and key listener before the page's scripts and fails
  on a shown element the mouse can use that Tab cannot reach, that has no
  interactive role or that no key answers; it drives every disclosure (Enter
  opens and closes), popup (Escape closes and gives the focus back) and
  composite widget (arrow keys move the focus). The site runner
  `tools/test/browser/keyboard-operability.playwright.cjs` (CI, on the
  received site, after the axe gate) also walks each page with Tab and
  Shift+Tab, refusing a stop without a visible indicator (2.4.7) or hidden
  under another box (2.4.11). The app windows gate counts the same problems
  under the rule `keyboard-operability` of its ratchet: 673 nodes on
  2026-11-19 (sortable table headers and chart canvases of the metrics
  windows, the action picker's rows, the hotstring editor's command
  references and drag handles, the category titles of the hotstring settings),
  a higher count fails.
- **Fixes.** The narrow-screen menu is a button with `aria-expanded` that
  Escape closes (it was a checkbox, focusable but invisible on a wide
  screen); the table of contents' click catcher is no longer a div with a
  handler; the reference keyboard's button says whether it is open and Escape
  closes it; the SFB definition, shown on hover only and hidden from screen
  readers, is a toggletip (a button described by a role="tooltip", shown on
  focus, Escape hides it); the keyboard drawings' toggle buttons no longer
  hold a p; the Ergopti+ metrics tabs follow the tabs pattern (arrows, Home,
  End); each drawn key says its finger (`aria-description`), which only its
  colour told (1.4.1).
- **Reading choices.** The settings dialog adds OpenDyslexic (SIL OFL 1.1,
  `static/fonts/opendyslexic/`, served by the site), shorter lines (50
  characters), all text aligned to the start, and colours for colour-blind
  readers (Okabe-Ito finger colours and a one-hue frequency map on the
  keyboard drawings, blue instead of green in the AI demo, blue and orange
  status text in the Studio, 5.5:1 and more). All apply before the first
  paint through `a11y_prefs.js`.

## Tenth pass, semantic markup and keyboard operability of the app windows (2026-11-19, Paris time)

The maintainer asked for windows with no non-semantic tag (« no span or div
if possible »), for blocking tests, and for everything to work from the
keyboard alone. Scope: the 20 app windows outside the Studio and the shared
helpers they load.

### Gates (all blocking)

- **`tools/test/test-app-windows-semantic-markup.cjs`** (`npm run
test:app-windows-semantic-markup`, shared-ui suite). Static, so it reads
  every branch of the scripts: each `<div`/`<span` in HTML, strings and
  templates, each `createElement('div')` and `el('span')` call. Every one must
  be claimed by an entry of the window's list,
  `tools/test/app-windows-semantic-markup/<window>.json`: the part of its
  opening tag that finds it, its exact count and the reason no element
  carries its meaning (« layout » or « wrapper » alone refused). A new div needs its own reason, a removed one lowers its count in
  the same change. Refused whatever the list says: a div or span with an
  interactive role or a pointer handler (in its tag, or a listener added to
  the created element), an img without alt, an svg neither hidden nor named
  as an image. Its source scanner (HTML and the scripts that build DOM) is
  a section of the shared `tools/test/lib/semantic-markup.cjs`, beside the
  site's Svelte judgement.
- **The app windows scan** (`app-windows-accessibility.playwright.cjs`)
  counts, besides the shared `keyboard-operability` rule of the ninth pass,
  two rules of its own (`tools/test/lib/app-window-checks.cjs`) per state,
  in the same ratchet: `keyboard-operable`
  (an element with a click or hover listener, recorded before the page's
  scripts run, that the keyboard cannot reach; a control role without focus;
  a tab list, list box, menu, grid, tree or radio group whose arrow key moves
  neither the focus nor the active descendant; an open modal dialog that
  Escape leaves open) and `text-alternatives` (an image, drawing or chart
  canvas neither named nor hidden). A self check proves each detection on a
  small page before any window is read (`--self-check` runs it alone).

### Results

The first run of the two rules counted 506 nodes (action picker 42,
hotstring editor 8, hotstring settings 2, apps dashboard 64, typing
dashboard 390), and the shared `keyboard-operability` rule held 673. After:
none; the baseline keeps only the layout manager's contrast rows (a Studio
page). The last ones were the chart canvases (a shared Chart.js plugin,
`metrics_chart_values.js`, now writes next to each chart a disclosure of
the values its tooltips show, in the tooltips' own words, out of sight
until the focus enters it, and names it as the canvas's keyboard
equivalent), the model browser's sortable header cells (buttons now), and
two readings of the shared judgement: the options a combobox drives through
`aria-activedescendant` and the rich editors, which Tab reaches although
Chromium reports `tabIndex -1` for them. div and span, before → after (each one left
is listed with its reason):

| Window                   | Before | After |
| ------------------------ | -----: | ----: |
| metrics_typing           |    542 |   207 |
| metrics_apps             |    277 |    22 |
| hotstring_editor         |    101 |    27 |
| changelog                |     35 |     1 |
| model_browser            |     34 |     0 |
| hotstrings_config_window |     27 |     0 |
| download_window          |     26 |     3 |
| onboarding               |     22 |    11 |
| action_picker            |     22 |     0 |
| prompt_editor            |     15 |     2 |
| paths_editor             |     13 |     0 |
| healthcheck              |     11 |     0 |
| numeric_prompt           |      6 |     0 |
| token_prompt             |      6 |     1 |
| config_cleanup           |      5 |     1 |
| update_check             |      3 |     0 |
| personal_info_editor     |      3 |     0 |
| physical_shortcuts       |      3 |     0 |
| error_dialog             |      1 |     1 |
| release_notes            |      0 |     0 |
| shared helpers           |      7 |     0 |
| **Total**                |   1162 |   276 |

What stays: the boxes Chart.js needs to size a canvas, horizontal scroll
boxes, grid rows and cells with no element of their own, the rich text
editors (a contenteditable box named as a text box), dialog backdrops,
`div` groups inside a `dl`, and label text whose style follows the checked
state of its input.

- **Apps dashboard outline.** The five tabs are a tab list (roving tab
  stop, arrows, Home, End); each tab's blocks sit in their own tab panel
  named by the tab, under a hidden h2, with h3 card and chart titles. Its
  three heading rows left the baseline. The overview's two charts showed on
  every tab (an inline `display: flex` beat the hiding rule); they no longer
  do.
- **Keyboard.** Tooltips of both dashboards open on focus too, stay while
  hovered and close with Escape (1.4.13); the typing dashboard's 19 table
  tabs are one tab list and every sortable header is a button; the hotstring
  editor's sections move with the arrow keys on their handle, the focus
  follows and a status says the new place (2.5.7); the action picker's
  search is a combobox over list boxes, so the highlight is announced; the
  prompt editor's and hotstring editor's suggestions are list boxes; the
  changelog's releases are buttons the arrows move through; folds are native
  buttons.
- **Text alternatives.** Chart canvases and svgs are named images (their
  title and largest entries); the typing trend arrows say rising, falling or
  stable; flags and glyphs are hidden.
- **Semantics.** Headers, footers, mains, named sections and searches,
  fieldsets with legends, lists, description lists, `progress`, `output`,
  `time`, `kbd`, `samp`, `data`, `mark`, `bdi` where they fit.

Proof by reverting: the semantic gate on the old pages refuses every pending
element (the apps dashboard's old `index.html` alone gives 314 lines); the
browser scan with `--root=` on the old tree fails on the new fixture states
(a tab read as selected, the keyboard section move, the card tooltip on
focus, the announced picker highlight, the arrows of the release list).

### Reading preferences in the app windows

Every app window loads `a11y_prefs.js` first in its head. A host may seed
`window.__ergopti_reading` (the same names and values as the site's
preferences: `font`, `spacing`, `motion`, `text`, `contrast`) next to
`window._i18n_locale`; the seed wins over storage and is sanitized
(`test-site-accessibility-ratchet.cjs`). theme.css then applies the
hyperlegible font stack, the WCAG 1.4.12 spacing and reduced motion. Until
the eleventh pass (« Reading preferences in the app windows, done »), no
driver wrote the seed: there was no setting for it in
`_shared/settings/data/features/manifest.toml` (its `[sections.ui]` is
macOS only). What each host needs:

- **Windows (WebView2).** The seed goes in `Seed` beside `_i18n_locale`
  (`windows/core/ui/engine/webview/utils.ahk`, about line 622). The system's
  « Show animations » setting already reaches `prefers-reduced-motion`.
  The font: the page is served from the `_shared` virtual host, so a copy of
  the woff2 files under `_shared/ui/fonts/` would load by URL;
  `static/fonts/` is not in `windows_bundle_manifest.json`.
- **macOS (hs.webview).** The page is an inline string without a base URL
  (`macos/core/ui/ui/builder.lua`): the seed joins `i18n_boot`, and the
  HTML cache key must include the preference. A font file cannot load by
  URL there; it must be inlined as a `data:` URL, or the page loaded with a
  base URL. Reduce Motion reaching WKWebView is not verified here.
- **Linux (WebKitGTK).** The seed joins the boot script in
  `webkit_host.lua` (`build_i18n_boot_script` pattern, JSON encoded, before
  the CSP pass that adds the nonce); a file:// fetch is refused, the policy
  allows `font-src data:`, so the font is a `data:` URL too.
- **All.** The font is outside every package today (`static/fonts/`); the
  physical shortcuts page does not load theme.css, so the seed has no style
  to apply there.

## Tenth pass, the Studio's markup and keyboard (2026-11-19, Paris time)

The same requests on the Studio pages under `static/ergopti_plus/_shared/ui/`
(the Comparer and its panels, the editor and its app window, the Optimiser,
the layout manager, the composer and the layer editor), counted in their HTML
and in the DOM their scripts build.

| Folder                 | div and span before |   After | Interactive before |
| ---------------------- | ------------------: | ------: | -----------------: |
| `layout_analysis`      |                 263 |      76 |                 16 |
| `layout_editor`        |                  76 |      22 |                  2 |
| `layout_editor_window` |                   5 |       0 |                  0 |
| `layout_optimizer`     |                  82 |      45 |                  0 |
| `layout_manager`       |                  18 |       0 |                  0 |
| **Total**              |             **444** | **143** |             **18** |

« Interactive » counts the divs and spans the shared judgement refuses
outright (a pointer handler, an interactive or computed role, a tabindex):
the Comparer's chart rows played buttons, its tables' scroll boxes and heat
keys took the focus. In the rendered pages the Comparer went from 376 div and
3074 span to 41 and 984, the editor from 102 and 287 to 75 and 358 (the
analysis panel's table cells), the Optimiser from 44 and 22 to 30 and 0.

- **Markup.** Sections with their heading, header and footer, lists, dl
  tiles, native tables for every bar figure (their rows laid out as grids,
  their roles kept for WebKit), fieldset and legend, output for live values,
  data for shares, kbd for keys, b, small and strong for inline text, a
  `<dialog>` for the editor's question and the « i » popover, `main` for the
  layout manager. Every UA style a new tag adds is reset by class, and
  screenshots in light and dark at 320 and 1280 px match before and after
  (run-time text and timings aside).
- **Keyboard.** The Comparer's chart rows and table rows open a layout from
  a native name button; its tabs, the editor's tool, layer and document tabs
  and the Optimiser's tabs follow the tabs pattern (one stop, arrows, Home,
  End); the editor's board, the fingering map and the Optimiser's boards are
  toolbars of key buttons walked with the arrows, a key swapped without a
  drag (2.5.7); the « i » popovers open with Enter inside a row, close with
  Escape and give the focus back even after the panel redraws; renders keep
  the focus on the same control.
- **Reading.** The app's Studio window and the layout manager now load
  `a11y_prefs.js` after the theme, as the site's Studio pages did, so the
  hyperlegible font, the larger text, the wider spacing and reduced motion
  reach them. The layout manager's muted text, links and filled buttons
  reach AA in both themes (35 axe nodes, removed from the app windows
  baseline).
- **Gates.** `tools/test/test-studio-semantic-html.cjs` is the Studio scope
  of the shared judgement (`lib/semantic-markup.cjs`), with its reader
  `lib/studio-markup.cjs` (HTML, template strings and builder calls,
  followed through their variable) and `studio-semantic-html-allowlist.json`
  (97 entries, 143 elements, each with its kind and reason).
  `tools/test/browser/studio-keyboard.playwright.cjs` now opens every tab of
  each page's main tab list (the Comparer's on a link naming four layouts, a
  fresh visit ranking some 650 rows) and on each runs the shared operability
  judgement and widget driver, a focus indicator at every stop, the rendered
  images check (`lib/page-images.cjs`) and its tab lists' single stop, Home
  and End. `tools/test/test-studio-reading-preferences.cjs` requires the
  preferences script on the five Studio pages.
- **Proof by revert.** On the pages before this pass the semantic gate finds
  444 unjustified elements, 18 of them interactive; the keyboard gate's
  report lists the chart rows answering to the pointer only, the editor's
  nine-stop tool tabs, the Optimiser's End key and the « i » popovers'
  focus return; the reading check fails on the Studio window.

Left: the Comparer's ranking table on a fresh visit offers some 11,000 Tab
stops (650 rows of percentile chips), one grid stop with arrow keys would
fit it; the heat board's keys are images read in their table, no longer
stops; the editor's « + level » buttons sit inside its levels tab list; the
board's arrow keys have no visible hint (a new string in 21 locales); the
fingering map's scroll box is a stop of its own beside the map.

## Eleventh pass, reading in the frames, plain language and help text (2026-11-20, Paris time)

### The Studio frames in the reading gate (WCAG 1.4.8, 1.4.10, 1.4.12)

The reading gate (`site-reading.cjs`, run by
`site-accessibility.playwright.cjs`) now measures every same-origin frame of
a page as well as the page: the Comparer, the editor and the Optimiser of
the Studio pages and the benchmarks, the model browser of the AI page and
the release notes of the configuration page. A frame reads the same stored
settings (it loads `a11y_prefs.js`) and gets the same style sheet; it has
no site header, so « header-cover » is left to the page. Rows are counted
per page, mode, frame and check (`route | mode | frame | check`); the
baseline stays empty.

The clip check compared a box's client size, in the box's own CSS pixels,
with text rectangles in the window's. The shared theme's larger text zooms
the body (`theme.css`), so in a frame every text past half a box read as
cut; the box is now scaled by its rectangle over its own size.

| Frame, before the fixes                    | Rows |
| ------------------------------------------ | ---: |
| layout_editor, text-clipped (zoom, text)   |   81 |
| layout_editor, reflow (text-320, text-375) |   49 |
| layout_optimizer, reflow                   |   25 |
| layout_optimizer, line-length              |    4 |
| layout_editor, line-length                 |    2 |
| layout_analysis, Studio Comparer           |    4 |
| layout_analysis, benchmarks page           |   59 |
| model_browser, text-clipped and overlap    |  268 |
| changelog, text-clipped                    |    1 |

The Studio page counts come from the base build with the frames measured
and the old clip box; the model browser, benchmarks and changelog rows from
the same gate with the corrected box. Fixed at their cause: grid minimums
became `min(N, 100%)`, toolbars, tool tabs, drop-down labels, tab lists and
n-gram rows wrap, the analysis panel's tables wrap their cells below 300 px
of panel, long names (layout tabs, chart and leader names, model names, the
layouts summary, key names) wrap instead of being cut by an ellipsis,
`fitLegends` fits a key's legend to its height as well as its width, prose
is held to 60ch, and the release header wraps. The editor's « Import a
fingering » showed the browser's own file control beside its button (the
rule that hid it was scoped to the Comparer's root); it moved to
`fingering_editor.css`. Left, named with its reason in
`PENDING_FRAME_ELEMENTS`: the names of five one-unit keys of the editor's
navigation block, which still pass their key's edge by a pixel or two under
the WCAG 1.4.12 spacing.

### Plain language, the other pages (WCAG 3.1.5)

The default reading mode counts every sentence of 30 words or more in the
running text of a page (`long-sentence`: p, li, dd, blockquote, figcaption
of main; a sentence ends at a full stop, a question or exclamation mark or
an ellipsis before a capital, a digit or a quote). The Studio frames are
left out: their words are the 21 locales' catalogue. On the pages before
this pass it found 64: the layout presentation (9) and installation (9),
the benchmarks (9), the information pages (25), the Ergopti+ features and
configuration pages (1 each), the legacy Ergopti+ page (9) and the
accessibility statement (1). Each was cut or lost its filler, without a
rewrite, and two typos went with them; the diffs are the evidence. The
layout use page renders its text in the browser and had none.

### Plain language, the Studio's catalogue (2026-11-25, Paris time)

The frames' words are now measured in the catalogue itself:
`tools/test/test-studio-plain-language.cjs` cuts every string of the
`layout_analysis`, `layout_editor`, `layout_optimizer` and `layout_try`
namespaces into sentences by the reading gate's rule (widened to scripts
without capitals) and counts those of 30 words or more. English had 28 and
French 36; each was cut in two or three, without a rewrite, and the test
refuses an English or French row. The other spaced locales had 315 rows;
91 were cut the same way, at the semicolons of the long sentence only (a
danda in Hindi), wherever that left no long sentence. The 224 left are
pinned in `studio-plain-language-baseline.json`, which only shrinks; formulas are not
prose, and Japanese and Chinese, which put no space between words, are left
to the manual review.

### Help text of the typing dashboard (WCAG 3.3.5)

Every card of the typing dashboard says what it counts behind its « i »,
except the AI and hotstring cards: their figures were explained by `title`
attributes, which neither the keyboard nor a touch screen reaches, and their
unit was written in English. Both have their « i » now, in 21 locales, in
the cards' own labels. `test-metrics-cards-explained.cjs` (`npm run
test:metrics-cards-explained`) requires help text on every card and fails
on the page before. The Studio's 37 metrics all have their definition
(`layout_analysis.info.<id>`).

### Help text of the tray settings (WCAG 3.3.5, 2026-11-25, Paris time)

A tray row has no help line: Win32 menus have no item tooltips and dbusmenu
carries none, only macOS could show one. Every setting row of menu.toml
(87 checks, choices and toggles) was read for whether its label says its
effect; the verdict and its reason per row are in
[tray-settings-help-review.json](tray-settings-help-review.json), and
`tools/test/test-menu-settings-help-review.cjs` refuses a setting row that
has none, or an entry whose row is gone. 70 rows say their effect (a master
switch, a row nested under the one it changes, a value among its siblings,
a label with its own parenthesis); 17 do not: an abbreviation never
expanded (« WPM », twice), a community term (« CapsWord »), another
product's name as the explanation (« Copilot-style », twice), jargon
(« temperature », « ROI »), a symbol or a diagram instead of words (« ★
Preview », « a → b → c », « x1 »), or a label that names a place and no
effect (« Number row », « Karabiner virtual keyboard », the edge keys, the
update channel, the personal file's tooltip, the suggestion's
indentation). Where their help goes is a maintainer decision (TODO.md).
On 2026-12-03 the maintainer removed the update channel's pre-release aside
from its label, as too long for the row: its entry now reads self-explained,
the channel name (« Stable », « Dev ») saying how tested its versions are.

### Reading preferences in the app windows, done

The fonts moved from `static/fonts/` to `_shared/ui/fonts/`, beside the
pages: the site serves them from there and every driver package ships them
(`test-studio-reading-preferences.cjs` asks the Windows bundle builder for
each file). The Configuration menu offers `script.reading_font` (default,
hyperlegible, dyslexic) and `script.reading_spacing` (default, wide) on the
three drivers, kept in config.toml like the other script rows. Every
Windows window seeds `window.__ergopti_reading` (13 seed sites,
`ReadingPrefs_SeedScript`) and the font loads by URL from the virtual host.
macOS (`builder.lua`, whose page cache key includes the choices) and Linux
(`webkit_host.lua`) add the shared fragment of
`_shared/core/ui/engine/webview/reading_preferences.lua`: the seed and the
chosen font's faces as `data:` URLs, which the document policy allows. The
physical shortcuts window now links theme.css. Gates:
`test-reading-preferences-seed.cjs`, which fails on the previous tree with
« script.reading_font is not a feature »; the shared Lua contract with each
builder's real page; `test_reading_preferences.ahk`. Left: a change reaches
only the windows opened after it; OpenDyslexic was not looked at in a real
WKWebView or WebKitGTK window; Reduce Motion reaching WKWebView is still
unverified.

### Gates and host

`node tools/test/browser/site-accessibility.playwright.cjs build ""
--reading-only` on a fresh build: 0 reading elements on every page and
frame. `test-site-accessibility-ratchet`, `test-studio-reading-preferences`,
`test-metrics-cards-explained`, `studio-keyboard.playwright.cjs`, the
semantic markup gates, the locale gates, format and convention lints.
`npm run test:js` and `verify-change` refuse this host (Node 22.16, pinned
22.22.2).

## Twelfth pass, AAA in the gates (2026-11-24, Paris time)

The maintainer raised the target to WCAG 2.2 AAA on 2026-11-23. The tools
surveyed and every AAA criterion, measured or checked by hand, are in
[aaa-criteria.md](aaa-criteria.md).

- **Gates.** The site and Studio scan and the app windows' scan run axe-core's
  AAA tags (`wcag2aaa`, `wcag21aaa`, `wcag22aaa`) beside the A and AA ones,
  from one list (`tools/test/lib/wcag-tags.cjs`); both ratchet contracts fail
  if an AAA tag leaves it. The settings dialog and the Comparer's panels keep
  their zero assertions, now at AAA.
- **First measure.** 1,505 app-window nodes and 686 site nodes of
  `color-contrast-enhanced` (1.4.6, 7:1), nothing else at AAA.
- **Fixed through the shared tokens of `theme.css`**, in both themes: the
  accent (`#0062cc` to `#004a99` in light and under white text, `#4a9eff` to
  `#9ccaff` in dark), the secondary and muted greys (`#6e6e73`, `#636366`,
  `#666`, `#555` to `#48484c`; dark ones to `#c8c8c8`, `rgba(235, 235, 245,
0.8)` and `#c4c4ca`), the dialog and status colours. Section 7 of
  `tools/test/test-app-colour-contrast.cjs` holds every shared text token to
  7:1 on its grounds without a browser. The site's own settings dialog and the
  AI demo of `/ergopti-plus` were raised too.
- **Left in the baselines:** 4 site nodes (the changelog frame) and 402
  app-window nodes, all colours a page spells itself: the changelog's dark
  palette, the download window, the metrics dashboards' tints, the hotstring
  and prompt editors' chips, the paths, token and physical-shortcut editors.
- **Also fixed:** the diagnostics window's day-log checkbox was 13 px, below
  the AA 24 px target of 2.5.8 (axe `target-size`, state `day-log`).

## Thirteenth pass, enhanced contrast to zero (2026-11-24, Paris time)

- **`color-contrast-enhanced` (1.4.6) at zero** in both gates, light and dark:
  the 4 site nodes (the changelog frame) and the 389 app-window nodes left by
  the twelfth pass are gone; both baselines hold no contrast row.
- **What changed**, all colours a page spelled itself, each now 7:1 on its
  ground: the changelog's dark palette (blue `#4da6ff` to `#a8d8ff`, purple
  `#bf7af0` to `#d9b3f7`, greys `#999` and `#aaa` to `#c8c8cc` and `#ccc`,
  green to `#9ae6ac`); the download window's greys and reds; the hotstring
  editor's tags (`#005cc5` to `#0a3a6e` in light, `#64b5f6` to `#a8d8ff` in
  dark), hints, bulk delete and the confirmation's filled button (`#b3261e`
  and `#9a6700` under white to `#8a1a14` and `#5c3800`); the hotstrings
  window's and layout manager's danger buttons, badges, meta greys and links;
  the apps dashboard's drill-down tiles and the light chart cards (a dark veil
  had turned the page grey under their headings); the typing dashboard's
  hotstring and AI figures; the paths, token and numeric prompts; the prompt
  editor's chips; the onboarding consent note; the release notes' links; the
  physical-shortcut editor's buttons and list, which kept the browser's dark
  `#6b6b6b`.
- The tokens no page uses any more left `theme.css`, and
  `native_theme_data.lua` was regenerated from it.
- **Target size (enhanced), 2.5.5.** axe's `target-size` measures the AA 24 px
  of 2.5.8 only; both gates now measure the 44 px themselves
  (`tools/test/lib/target-size.cjs`, rule `target-size-enhanced` in their
  ratchets, proved on a small page by the app windows' self check). A link in
  a sentence, a field together with its labels and an unstyled range or
  colour field are the exceptions a page can show; a target is counted once
  per kind (tag, classes, role and type), so one more row of data does not
  move the count (the benchmarks' Comparer alone draws 13,597 small nodes).
  First measure: 220 kinds on the site and its frames, 391 in the app
  windows' states.
- **The public statement** `/accessibilite` names AAA as the target in its
  text and description, and lists the small targets among its known gaps;
  `test-site-accessibility-ratchet.cjs` holds it to the level the gates run.

## Fourteenth pass, no made-up element on the site (2026-11-25, Paris time)

- **The last 34 made-up elements** of the site's markup (WCAG 4.1.1 and
  1.3.1: a custom element name means no more than a div) are standard
  elements: the keyboard drawings' `<keyboard>`, `<keyboard-row>` and
  `<keyboard-key>` became `div.keyboard-drawing`, `div.keyboard-row` and
  `div.keyboard-key` (their `role="table"`, `row` and `cell` kept), the
  home-row drawings' legend a `p.keyboard-legend`, the controls' wrappers
  `div.keyboard-controls` and `div.keyboard-control-*`, the brand names
  `span.name-ergopti` and `span.name-ergopti-plus`, and the drawn narrow
  no-break space of the macOS installation page a `span.nbsp` (the layouts'
  generated key contents keep their `<nbsp>`, drawn by the same rule). The
  drawing is `.keyboard-drawing` because `.keyboard` already names sections
  of the Ergopti+ page. Keyboard.css, the controls' stylesheet, the shared
  site stylesheets, `Keyboard.js` (which kept the key's class when it clears
  a key) and the site structure test select them by class.
- **Gate.** `npm run test:site-semantic-html` refuses any made-up element in
  the site's list, so none can come back through a reviewed entry: 460
  justified divs and spans, none made up.

## Fourteenth pass, HTML_CodeSniffer beside axe (2026-11-25, Paris time)

The maintainer added HTML_CodeSniffer to the AAA audit on 2026-11-24
([aaa-criteria.md](aaa-criteria.md), « Tools surveyed »).

- **Gates.** `html_codesniffer` 2.5.1 is an exactly pinned devDependency; its
  `build/HTMLCS.js` is read from `node_modules` (no network) and run with the
  `WCAG2AAA` standard in every page, frame, state and scheme the two axe gates
  already open, right after axe (`tools/test/lib/htmlcs.cjs`). Its errors are
  counted per page (or window), scheme, frame (or state) and code in
  `site-htmlcs-baseline.json` and `app-windows-htmlcs-baseline.json`, under
  the same ratchet as axe; its warnings and notices only go to the
  `--report` file (`htmlcs.warningsAndNotices`). Both ratchet contracts check
  the exact pin, the injected bundle's version, the standard and that each
  gate runs the scan.
- **First measure** on `origin/dev` of 2026-11-25: the site and its frames,
  220 rows and 18,420 error nodes, of which 18,232 are contrasts it could not
  compute (`.Unmeasured`: HTML_CodeSniffer 2.5.1 reads only `rgb()` and hex
  colours, not the `color(srgb …)` and `oklab(…)` Chromium computes for
  `color-mix()` and `oklch()`), 2 a measured 6.24:1 (`b.mark.on` in the model
  browser shown on `/ergopti-plus/ia`) and 186 markup errors (mostly
  `1_3_1_AAA.G141` heading levels, `1_1_1.H30.2` image links without text,
  `4_1_2.H91` unnamed buttons and fields); the app windows, 346 rows and
  10,698 nodes, of which 8,695 unmeasured, 1,605 measured contrasts below
  7:1 that axe's `color-contrast-enhanced` does not report, and 398 markup
  errors.
- **Also fixed:** the action picker's second focus try on its search field
  took the focus back from a control reached within its 60 ms, which failed
  the app windows' `keyboard-fold` state whenever its steps fell inside it;
  the state now reproduces the race.

## Fifteenth pass, HTML_CodeSniffer measures what it read as NaN (2026-11-25, Paris time)

- **The tool, first.** HTML_CodeSniffer 2.5.1 parses only integer `rgb()` and
  hex colours and gives up on any alpha below 1, so nearly all of its contrast
  errors read « NaN:1 » (18,232 of the site's and 8,695 of the app windows'
  errors). `tools/test/lib/htmlcs.cjs` now hands its parser the browser's own
  conversion (a one-pixel canvas) and its style reader each translucent
  background or text colour composited over what is behind it, down to the
  page's `Canvas` colour, as axe does. A layer over a background image or
  gradient, and SVG text (painted over sibling shapes the tool never sees),
  stay `.Unmeasured`. An error on an element the page does not render (inside
  a `hidden` screen or a closed dialog) goes to the report, not the count: the
  state that shows it is scanned with it rendered (to review, TODO
  « Maintainer decisions pending »). The app windows gate's `--self-check`
  proves each case on a small page and fails on the previous scanner.
- **What it then found, which axe passed or skipped.** axe-core 4.14 reported
  a measured 2.11:1 as a pass in the typing dashboard and skips one-character
  text as « too short »; both were real. Fixed at their source, 7:1 in both
  appearances: the key chips' blue (5.2:1) and the control keys' red (3.0:1),
  the modifier chips (2.0:1 to 5.3:1, now the table's ink rule:
  `--hue-ink-base` and `--hue-ink-shade`), the speed and accuracy gradient
  (shaded 65 % black, or 60 % white on dark), the error table's pink (2.3:1),
  the cards' precision, distance, repetition and speed inks (3.6:1 to 6.9:1),
  the speed chart's yellow title (2.1:1, `--chart-wpm-ink`), the app badges'
  white initials (1.5:1 to 4.1:1, shaded 60 %), the diagnostics' « checking »
  amber (4.9:1 light, 6.5:1 dark), the dashboards' muted grey on the red split
  boxes (6.99:1) and the AI page's shortcut chips (6.5:1).
- **Markup.** The action picker's search field and the typing dashboard's two
  search fields are named (a placeholder vanishes as one types); the
  onboarding's folder field is named by its description; groups that had no
  legend are named ARIA groups (the onboarding's languages and checklist, the
  action picker's program editor, the info editor's rows) or keep a fieldset
  with a visually hidden legend (the Comparer's filters); filter bars and
  editors that never submit are no longer forms (the apps dashboard, the paths
  and info editors, the analysis panel's settings); the analysers table's
  column headers carry `scope`; the release header's empty heading is hidden
  until a release names it; the site logo's link is named by the logo's `alt`.
- **Counts.** App windows: 344 rows and 10,694 errors to 16 rows and 1,240
  (1,232 SVG key labels left unmeasured, 4 `G141` and 4 `H43`). Site: 218 rows
  and 18,418 errors to 76 rows and 6,386, all contrast over a gradient or an
  image left unmeasured.
- **Left, each a limit of the tool.** `G141`: a release body's « ### » is read
  at level 2 through `aria-level`, which the tool ignores (the tags keep their
  look by design). `H43`: the model browser's backend and provider headers use
  `scope="rowgroup"`; the tool expects every backend's header on every cell,
  which would misname the rows for a screen reader, so the `headers` it asks
  for were not added. The `.Unmeasured` rows need a pixel measure of the
  backdrop.

## Sixteenth pass, 44 px targets to zero (2026-11-25, Paris time)

- **The maintainer's answer** (option 1 of the pending decision): a 44 by
  44 px minimum for every control. One zero-specificity rule in `theme.css`
  (`--theme-target-min`) for the app windows and the Studio frames, its twin
  in `src/lib/css/accessibility.css` (`--site-target-min`) for the site. A
  minimum size beats a page's own height; a native checkbox or radio button
  keeps its size and its label, around it or right after it, takes the
  44 px; a link inside a sentence keeps its line (the inline exception).
- **Rows lowered to zero:** `target-size-enhanced`, 391 kinds in the app
  windows' states and 219 on the site and in its frames. Both baselines are
  now empty.
- **Pages that wrote a smaller minimum** of their own (24 to 40 px, from the
  AA work of 2.5.8) now read the token: the Studio's buttons, fields, tabs,
  percentile pills, row buttons and layout checkboxes, the editor's tab
  icons, the site's table of contents, settings dialog and hero toggle.
  The hotstring editor's row checkbox gained a label (a click on it selects
  the row and opens nothing), the typing heatmap's keys are 44 px tall on a
  48 px row pitch, the Optimiser's key boards draw 44 px keys where they have
  the room (a 47 px unit; a board narrower than 14 units still shrinks them,
  as reflow comes first), and a lone link in a table cell or a paragraph
  (the changelog's downloads, the hero's installation link) is no link
  inside a sentence.
- **Window sizes** (`apps.manifest.json`, read by the three hosts, and the
  Windows literals that mirror it): the download window 380 to 420 px tall
  (its minimum too), the changelog 580 to 620, the hotstring editor 640 to
  660, so the fixture states scroll no more than before. The hotstrings
  delay window kept its size: its fields gave the 44 px reset buttons the
  width they gained.
- **Visually hidden controls** (the `*-sr-only` classes, `.visually-hidden`,
  the Comparer's file inputs inside their button labels) write a zero minimum
  of their own to keep their 1 px; a file picker's label carries the 44 px.
- **The Studio's own checks followed:** the editor's tab strip is 50 px tall
  (the 44 px icon buttons 2 px inside the tab's border), the ranking's metric
  columns are 14em wide so a header stays on two lines beside its 44 px
  « i », and `studio-headers.cjs` counts a header's line boxes instead of
  dividing a 44 px button by its line height.
- **Side effect watched:** a `min-inline-size` replaces a flex item's own
  content minimum, so a control in a squeezed flex row could shrink under its
  text. The reading gates found one (the hero's OS toggle at 200 % text,
  given back `min-inline-size: min-content`); the app windows' reading gate
  passes.

## Seventeenth pass, hidden screens and SVG labels counted (2026-12-01, Paris time)

- **The maintainer's choice** (TODO « What HTML_CodeSniffer's ratchet counts »,
  option 2): the HTML_CodeSniffer ratchet counts what it had left out.
  `.Unrendered`: an error on an element the page does not render counts unless
  another state of the same window and scheme renders it (`settleUnrendered`);
  the app windows' states already showed every hidden screen but one, so the
  hotstring editor gained « duplicate trigger » (the confirmation's warning
  heading). `.SvgPixels`: SVG text is measured on the pixels (a shot with the
  labels and one without, 7:1, 4.5:1 for large text); a label in an `inert`
  subtree is an inactive component and is not read. The app windows gate's
  `--self-check` proves each case: a pale label, a grey one on a dark key and a
  white one over a gradient fail, black on white, white on a dark key, a
  large 4.5:1 label and an inert one pass, and an empty heading in a hidden
  section counts until a scan that renders it settles it in its own scheme.
- **What the pixels found, which the tool never saw** (all fixed): the typing
  dashboard's heat maps drew grey ink on an empty key (2.2:1) and white ink on
  the orange and red keys; each key now takes a black or white ink that reads
  at 7:1, its fill moving out of the band no ink reads on
  (`readable_key_paint`). The apps dashboard's axis and name labels were fixed
  greys (3:1 on the light page, 1:1 for the sankey's names): they follow the
  metrics text tokens. The hotstring editor's confirmation heading was the
  bright orange (`--warning-text`, deep orange now).
- **A false positive fixed in the gate:** the Escape check read two stacked
  dialogs of one class as one dialog that Escape left open; a dialog without an
  id is now named by the overlay that holds it.
- **The site follows.** The site gate pools a page's scans with the states its
  exercises walk (the settings dialog, the narrow menu, the Comparer's tabs
  and unfolded panels, the editor's board table) and with the settings dialog
  opened on every page; a Studio frame is one app whichever route embeds it, so
  its states pool across routes. An option of a closed list is rendered when
  its select is (it was read as hidden, and so skipped). No SVG label of the
  site fails on its pixels. What no state shows yet stays counted as
  `.Unrendered`, the backlog of fixture states: the Comparer's and the
  Optimiser's text areas, legends and popover close buttons, the editor's
  file inputs and tap-hold heading, the hotstring editor's confirmation and
  bulk bar, the changelog's release heading and install button, the
  hotstrings page's table (4,229 cells) and an FAQ paragraph group.
- **Counts.** App windows: 1,240 HTML_CodeSniffer errors in 16 rows to 8 in 8
  rows (4 `G141`, 4 `H43`). Site: 6,396 errors in 76 rows to 15,016 in 120,
  because the hidden elements and the options now count (8,458 of them are the
  hotstrings page's hidden table, unmeasured).
- **Left, each a limit of the tool** (as in the fifteenth pass), and what it
  would take: `G141` would need the release body's headings built as the tags
  they are read at (and the look carried by classes); `H43` expects every
  backend's header on every cell of the model browser's table (the tool lists
  all the table's headers for each cell), which would misname the rows.
- **Left, not measured by any tool:** the Chart.js canvases of the apps
  dashboard draw their ticks and legends with fixed greys (`ThemeTokens`
  `grey-ccc`, `grey-888`), which no pixel check reads here.

## Eighteenth pass, Japanese and Chinese plain language (2026-12-07, Paris time)

- **The measure.** A word count cannot read Japanese or Chinese, which put no
  space between words, so `npm run test:studio-plain-language` now measures
  them in units: each Han or kana character is one, and so is each run of
  Latin, Greek or Cyrillic letters and digits (a product name, a number) and
  each placeholder. A sentence ends at « 。！？ », at a Latin stop followed by
  a space (« config.toml » is not cut) and at a line break; a clause ends at
  any pause (« 、，：；— », a bracket or a quote). The two locales' whole
  catalogues are read, the Studio's strings and the app's (windows, menus,
  messages), not only the Studio's.
- **Calibrated on the catalogue.** Over the 6,000 keys whose English holds 4
  words or more, Japanese spends 2.60 units per English word (median per key
  2.58) and Chinese 1.59 (1.58). The English thresholds are carried over with
  these ratios (`CJK_UNITS_PER_WORD`): a sentence of 78 units in Japanese or
  48 in Chinese is as long as the 30 English words the reading gate refuses,
  and a clause of 47 or 29 units is as long as 18 English words, which one
  English clause in a thousand reaches in the catalogue (the longest has 24).
  The test re-measures both ratios on every run and fails if either drifts
  by more than 0.15, so the calibration cannot go stale silently.
- **What it found, rewritten by hand** (63 strings: 14 in Japanese, 49 in
  Chinese, about half of them the app's « reason » rows and menu notes, the
  rest the Studio's help and captions). Each was cut at its natural
  boundaries and reread as a whole, keeping every placeholder, tag, number
  and name; where a cut needed a subject or a connective, it was added
  (« そのため », « 因此 », « 这五类是 »). Three rewrites also mend the
  meaning: the Japanese same-finger travel help no longer reads the weight
  0.26 « together with » the SFB's 5 (it is beside it), the Chinese Linux
  status rows say that a row is used because a notification alone vanishes
  (it read as if the rows vanished), and the Chinese tap-hold note names
  « those two systems » instead of an unclear « there ». The baseline stays
  empty: any new long sentence or clause in either locale fails the test.
- **The earlier cuts, looked at again.** The 315 cuts of 2026-11-25 in the 17
  other locales were compared word by word with what they replaced: 250
  changed punctuation only, 65 also reworded. Every cut that dropped a word
  of five letters or more, a number or a placeholder (15) was read in full
  beside the English, and so were 12 cuts drawn at random among the others
  (German, Spanish, Italian, Portuguese, Dutch, Polish, Czech, Russian). None
  lost a fact. Two were mended: the German tabu search said « es sperrt
  dessen zwei Tasten » with no noun for « es » (now « die Suche sperrt die
  zwei Tasten dieses Tauschs »), and the Arabic shortcut help read « the keys
  of the left hand and of the right hand on the mouse », a mistranslation the
  cut had kept (now « while the right hand is on the mouse »).
- **Left.** A native speaker's read of the Japanese and Chinese catalogue as a
  whole; the measure bounds the length of what they read, not its words.

## Nineteenth pass, what HTML_CodeSniffer could not measure (2026-12-07, Paris time)

- **Headings at the level they are read (G141).** A release body's headings
  were read at their level through `aria-level`, which the tool ignores.
  `markdown.js` now builds each heading as the tag it is read at (a « ### »
  under the window's h1 is an `h2`) and keeps its Markdown level as a class
  (`md-h1` to `md-h6`) that the changelog, release notes and update windows
  style, so each heading keeps its look.
- **The model browser's groups (H43).** Its backend and provider headers were
  rows of `th scope="rowgroup"`; the tool reads every header above a cell as
  one of its headers and asked for `headers` naming every backend on every
  row. Each header row now holds a data cell with a heading (backends at
  level 2 under the window's h1, providers at 3), which a screen reader lists
  and jumps to. App windows: the 4 `G141` and 4 `H43` rows are gone and
  `app-windows-htmlcs-baseline.json` is empty.
- **Contrast measured on the pixels.** HTML_CodeSniffer read « NaN:1 » for
  text over a gradient or an image, and for a translucent layer over a
  gradient it compared the text with the layer's colour alone and passed it.
  `tools/test/lib/htmlcs.cjs` (`measureOnPixels`) now measures every rendered
  text with an image or a gradient behind it, and every element of the tool's
  « NaN:1 » rows, the way the SVG labels already were: the page is shot with
  the glyphs and with them hidden, and the text's colour is compared with
  every pixel its glyphs cover (7:1, 4.5:1 for large text; failures count
  under `.Pixels`). Glyphs painted by a `background-clip: text` gradient are
  read from a third shot that paints the gradient over its whole box; an
  emoji is a picture and a visually hidden heading or the options of a
  closed list are not shown, so none is held to a ratio. The measure scrolls
  instantly, waits for the fade a scroll starts, holds endless animations at
  their start, re-reads a frame's place on the page at each step and shoots a
  batch again when the page moved; a target clipped by an overflow is not
  read against the page showing through. The app windows gate's
  `--self-check` proves each case (a darkening gradient fails, a light one
  passes, a pale link is read on its own glyphs, pale and dark gradient
  glyphs, white glyphs over their own clipped gradient, an emoji, a closed
  list, a label an overflow clips). Two full local scans gave the same count
  on every row.
- **Fixed at their source:** the Ergopti+ pages' soft and faint inks (white
  at 74 % and 52 %, 6.7:1 and 4.6:1 on their lightest blue) are 92 % and
  88 %, the hero's « → » no longer fades to 55 %, the comparison tables' « — »
  takes the faint ink, and the dev banner's gradient is deep red to burnt
  orange (its orange end read 2.8:1 under white).
- **Counts.** Site: the 6,516 rendered elements left « unmeasured » are
  measured; 2 are left unread (the sticky download bar's version tag on the
  FAQ, covered at its centre). 1,122 texts fail on their pixels, now counted
  per page, scheme and frame in `site-htmlcs-baseline.json` (9,734 errors in
  114 rows, of which 8,562 are hidden elements, nearly all the hotstrings
  page's folded table, unrendered and so still unmeasured, as before).
- **What the 1,122 are, left for a palette decision.** The site's background
  gradient ends at hsl(207 100% 32%), where white reads 7.02:1 and no other
  colour reaches 7:1, so every coloured text over that end fails: the
  gradient-filled `strong`, `em` and `.link` (`--gradient-blue`,
  `--gradient-purple`, 4.2:1 to 5.8:1 on the darker blue), the brand name's
  gradient (`.namecolor`, down to 1.2:1), the header's and sub-navigation's
  gradient titles, the cyan call-to-action buttons under white text (1.0:1
  to 2.8:1), and the keyboard
  drawings' white labels on the finger colours (4.7:1 to 5.5:1). Reaching
  7:1 needs a darker background end and lighter text gradients (or dark ink
  on the cyan buttons): a change of the site's look, proposed in TODO.md.

## Nineteenth pass, the hand checks automated (2026-12-07, Paris time)

The maintainer asked (2026-12-07) for the remaining hand checks of « Full
accessibility » to be automated: he is neither blind nor dyslexic and cannot
judge a screen-reader run or the dyslexia font by eye. Each check below is a
gate; where a run needs a CI host, it is named.

### Real screen readers (WCAG 1.3.1, 2.4.6, 2.4.10, 4.1.2, 4.1.3)

`tools/test/screen-reader/run.cjs` starts a real screen reader through
Guidepup (0.40.0, MIT; the last release that runs on the pinned Node 22)
beside a headed browser: NVDA with Chromium on the Windows runner, VoiceOver
with Chromium on the macOS 15 runner, Orca with Firefox on the Ubuntu 26.04
runner (Guidepup's Orca build needs it; the locked Playwright's 24.04
Firefox runs there). It walks the four Studio pages, the 24 WebView windows of
Ergopti+ (fake host, fixture data, English) and every page of the built site,
and judges what the reader SAID against the page's accessibility tree
(Playwright's aria snapshot; `tools/test/screen-reader/phrases.cjs`):

- the next-heading walk announces each heading with its level and name, in
  order (a heading the reader adds, a frame's, is allowed);
- the next-landmark walk announces each landmark with its name (not on
  VoiceOver, whose command is the auto web spot);
- the first 12 Tab stops are announced with their name, a role word and their
  checked, expanded, pressed or disabled state;
- each fixture state that changes a live region (status, alert, progress line)
  is said without a focus move;
- NVDA also hears the Windows driver's own notice of a hotstring preview,
  through the production `A11ySystem_Announce`
  (`tools/test/screen-reader/windows-live-region.ahk`), and Windows must report
  the reader as running, since the driver announces nothing otherwise.

The three readers word one fact differently, so a phrase is matched on its
words: it holds the name (or its first 48 characters) and one of the reader's
words for the role and state; `test-screen-reader-phrases.cjs` (JS suite)
proves a wrong name, level, role, state or order and a silent live region
are refused. Problems are ratcheted per reader and target in
`tools/test/screen-reader/baseline.json`; a new row must come back on a
second walk of the target, so a reader's timing hiccup does not fail the
run, and a target where the reader says nothing fails outright. A tree reader
(`--reader=dry`, which speaks the aria snapshot) runs the same walk first on
any host: locally it walked the 28 targets in 5 minutes and found one row, the
hotstring editor's template count (`#tpl-count`, a status region filled
while its panel is still hidden, so no reader hears it).

The readers run in their own workflow, not in CI's lanes: a run takes tens of
minutes and depends on the reader builds Guidepup publishes, so it neither
lengthens nor gates a release; a red run is still the branch's red. JAWS
cannot run on a CI runner (licence, no automation API); its share is held by
the UI Automation and MSAA reads below, which are what JAWS reads on Win32
controls, and by the aria snapshot for web content.

### Native windows and tray menus

- **Windows.** The keyboard walk (`test_native_keyboard_walk.ahk`) reads each
  of the nine native windows it opens (gesture backend picker, manual gesture
  setup, composer check report, ChatGPT link editor, application picker,
  keyboard slot picker, new delimiter prompt, bundled app question, Encryptor
  drop window) through UI Automation (Narrator's view) and MSAA (NVDA's and
  JAWS's), from a helper process (`tests/support/native_a11y_reader.ahk`: a read
  from the windows' own thread hangs). Every reachable control has a name in
  both views that holds its visible label, a type and role matching its class,
  and the states of the control; the window is named by its title; two cases
  prove a nameless control and a name that is not the label are refused. It
  found two nameless read-only boxes (the manual gesture instructions and the
  composer check report), which now have a caption. The tray rows in the
  reading fonts are painted by the production owner-draw routine into a
  bitmap (`test_menu_font_pixels.ahk`): the face asked for is the face drawn,
  no ink leaves the row, text holds 7:1 normal (19.95:1) and highlighted
  (12.40:1).
- **macOS.** The update panel, the one native window the driver draws, is read
  through AppKit's accessibility tree and walked with Full Keyboard Access on
  (`UpdatePromptAccessibilityTests.swift`, the launcher XCTest cell): window
  named by its caption, message as static text, each answer a button named by
  its label, the progress bar named by its step; Tab meets each button once in
  order and comes back, Shift+Tab retraces it. The menu-bar menu is AppKit's
  and is not drawn on a runner.
- **Linux.** The GTK dialogs keep their real-key walk on Xvfb (2026-11-25);
  Orca reads the web content above. The tray menu is the desktop's
  (dbusmenu), which carries no font and no drawing of ours.

### Zoom and reflow (WCAG 1.4.4, 1.4.10)

`site-reading.cjs` has a 400 % mode (320 × 256 CSS px at device scale 4, the
1280 × 1024 window 1.4.10 names) measuring reflow, clipped and overlapping
text and the sticky header's cover on every page and Studio frame; it found
50 elements (the editor's key legends and the Homebrew command, now wrapped).
`app-windows-zoom.playwright.cjs` (`npm run test:browser:app-zoom`, Core /
js) opens each app window in each fixture state at 320 px, at a 400 % zoom of
its manifest size (never below 320 × 256) and with the 1.4.12 spacing sheet;
drawings, charts and data tables may scroll both ways, as 1.4.10 allows, and
a box that scrolls sideways for text is a reflow failure. It found 2 797
elements; five windows (changelog, action picker, download, hotstring
settings, prompt editor) now grow and scroll below their opening size and
wrap their rows, and the baseline holds 2 650, 2 517 of them in the two
metrics dashboards (their fixed toolbars, cards and tables at 320 px).

### The dyslexia font in every window (WCAG 1.4.8, 1.4.12)

`app-windows-reading.playwright.cjs` now draws every window and fixture state
in OpenDyslexic with the wide spacing, as the Windows host links it and as the
macOS and Linux builders inline it: every visible text is in that face, a
loaded face serves each weight and style in use and a probe in it measures
unlike the fallback faces (a face the browser replaced fails), each text gets
the 1.4.12 increments over the font's own base, paragraphs 2 em apart, and
clipped or overlapping text is ratcheted (468 elements, most in the metrics
dashboards). CI keeps a screenshot of each window and state with an index
(artifact `app-windows-reading-shots`) for a visual review; the assertions
are the gate. The preview bubble's category glyphs are measured on the
Windows pixels (`test_preview_bubble_pixels.ahk`): each chip where the layout
puts it, glyph ink that is not the missing-glyph box, and 7:1 between ink and
chip. The ✓ glyph measured 5.39:1; the shared chip grey
(`glyph_badge_white`, all three drivers) went from 0.667 to 0.82, and the
four glyphs now measure 8.20, 11.21, 10.17 and 10.46:1.

### Cognitive checks (WCAG 2.2.1, 2.2.3, 2.2.4, 2.5.3, 3.2.3, 3.2.4, 3.3.2)

`tools/test/lib/cognitive-checks.cjs` runs in the site and app window gates:
the header's and footer's links keep their order and names on every page of
one language; every control shows a label (a `<label>`, a visible
`aria-labelledby` target or the text beside it) that its accessible name
holds; a notice, alert, dialog or live region hidden by a timer of a second
or more, or a meta refresh, is counted. `test-cognitive-checks.cjs` proves
each judge fails and refuses a page script of the shared UI that hides,
closes or empties something on a timer unless a reviewed entry says why it
is no time limit. It found the hotstring editor's « Enregistré » notice
leaving after 1.4 s (it now stays until the reader's next key or click), the
onboarding's custom trigger field with no name (now named by its row's
words), and 18 site controls and 46 app window controls (counted per state) without a visible label,
ratcheted (the app windows' ones are gone since the twenty-third pass).

### What is left to a person

- How a reader's voice sounds and the order of what it says beyond names,
  roles, states, headings, landmarks and live regions; JAWS itself.
- VoiceOver reading the macOS menu-bar menu and the previews' AppleScript
  announcements, and Orca reading the Linux tray and previews: these need the
  running driver on a desktop session the runners do not offer.
- Whether a text is plain enough to read, beyond the sentence length gates;
  the Japanese and Chinese wording.
- Colour choices inside the app windows beyond contrast, and animations seen
  in motion (2.3.x).

## Twentieth pass, the site's palette at 7:1 (2026-12-08, Paris time)

- **The decision.** The maintainer approved on 2026-12-07 the palette
  proposed in the nineteenth pass (docs/memory/maintainer-decisions.md, « The
  site's palette reads at 7:1 »): the same hues and shapes, at values every
  text reads at 7:1 on.
- **The colours.** The page background ends at hsl(207 100% 20%) instead of
  32 %, where white read 7.02:1 and no colour reached 7:1. The text gradients
  are lighter (`--gradient-blue` #accff8 to #62dee9, `--gradient-purple`
  #f2dfff to #f1b9ff, the brand name `.namecolor` #a1d1ff to #ffbbbb), and the
  current tab they fill takes dark ink. The cyan call-to-action buttons take
  dark ink on a lighter gradient (#6cabf2 to #02c9db). The keyboard drawings
  keep their white labels and finger hues, the bright hues at a lower
  lightness; their mode colours (no colour, AZERTY, Ergopti, frequency) and
  the keyboard controls' gradient words follow. The Ergopti+ pages' accent
  words (section kickers, link blue, orange, pink and grey labels) are mixed
  with white or lightened, the hotstrings page's family counters too. The
  heat scale every count figure shares (the Studio editor's key colours among
  them) takes black ink and a lighter red
  end (#ff6e6e), and `test-heat-scale.cjs` holds every point of it to 7:1
  instead of 4.5:1; the editor's dead-key legends take the heat ink on a heat
  colour, and its score words the text colour.
- **What the measure also found, fixed at the source.** The benchmarks page
  grew after AOS had read where its sections stand (14,800 to 19,800 px), so
  several sections never faded in however far one scrolled: AOS now refreshes
  when the page's size changes. The header subtitle's glyphs ran 6 px into the
  bottom borders of the 44 px selects above it. Punctuation set right after a
  key glyph or inline code drew over their border, and a link on the
  Ergopti+ pages took the browser's own dark-scheme blue (#9e9eff, 6.6:1).
- **The measure, made to follow the page.** Fixing these showed where the
  pixel measure could misread, each now handled and most proved by the app
  windows gate's `--self-check`: a gradient clipped under another gradient's
  text, glyphs drawn by a sharp text-shadow over a transparent fill, an
  antialiased edge or a neighbour's glow spilling into a line's box, a
  fixed banner or bar over part of a line (only the uncovered strips are
  read, and none within reach of a fixed layer's shadow), sections that fade
  in on scroll (read once shown, never half-faded), a script typing between
  the shots (two shots with the glyphs, pixels that changed are not read; the
  targets are hidden by their place as well as by an attribute a rewrite
  drops), a border in `currentColor` (the glyphs are hidden by their fill), a
  fixed bar shown only past the hero or by keyboard focus, and the options of
  a closed list. Two full local scans agree on every row.
- **Counts.** Before, on the Linux runner: 1,132 contrast errors in 70 rows
  in English and 1,140 in 70 rows in French (`site-htmlcs-baseline.json`,
  `site-htmlcs-baseline.fr.json`). Two full local English scans then left
  none, and a local bilingual scan four, all on the hotstrings page (its
  family counters, fixed since, and two overlay timings). The local scans
  stopped finishing on this machine, so both locales' baselines are lowered
  from the first CI run's counts, not raised. App windows: no HTML_CodeSniffer
  error, the baseline stays empty. The scan now reaches the metrics window
  framed in the Ergopti+ features page, which loads lazily; its three settings
  lists have no visible label (`visible-label`, TODO.md).
- **Before and after.** Screenshots of the home, Ergopti, Ergopti+ and Studio
  pages at 1440 by 900, dark scheme, were taken from the local build before
  and after this pass (kept outside the repository).

## Twenty-first pass, the metrics window and the measured counts (2026-12-12, Paris time)

- **Visible labels.** The typing metrics window's period list, pause
  threshold list and word search were named only by a title or a hidden
  label (`visible-label`, WCAG 3.3.2 and 2.5.3). Each now shows its label,
  in the 21 locales; the app windows gate counts none in its eight states
  and its baseline rows are gone.
- **Reflow, found on the way.** At 320 px and at 400 % zoom the window
  scrolled sideways (the period fields did not wrap) and the filters that
  wrapped sat under the fixed header, out of reach: the page now scrolls as
  a whole on a narrow window, the filter buttons grow with their text, and
  the search label wraps beside the sequence heading instead of over it.
- **Counts.** The CI run of 2026-12-10 (`c5e6306327`, both site lots
  agreeing) measured the site's HTML_CodeSniffer rows the twentieth pass
  could not finish locally: 9,742 errors per locale fell to 8,602, all but
  four in unrendered rows, and the Studio's 49 clipped texts at 400 % to
  none. Both locales' baselines hold those counts.
- **The last pixel errors.** The four were one text: the Ergopti+ version
  line, white at 0.7, read 7.08:1 on its pixels locally and under 7:1 on the
  runner on `/ergopti-plus/installation` and, by locale, `fonctionnalites` or
  `ia` (where the page's gradient sits under it). It now uses the page's faint
  ink (0.88).
- **Hidden rows.** The FAQ is scanned with its answers open
  (`UNFOLDED_DISCLOSURES` in the site gate, pinned by the ratchet contract):
  they hold 7:1 and axe finds nothing there. The hidden controls the Studio
  frames and the app pages kept unnamed now have a name: the editor's file
  inputs (named as their buttons), the info popover's « Close » from the
  start, the pasted-text fields of the Comparer and the Optimiser
  (`data-i18n-aria-label`, their placeholder), the blend and column
  fieldsets' legends, the tap-hold heading, the Versions page's release
  heading and install button while hidden, the hotstring editor's move list
  and its warning heading. Local scans of every frame found none left, so
  both HTML_CodeSniffer baselines keep only the hotstrings page's 4,269
  cells of its folded text-replacement tables: opened, their pixel measure
  took over 15 minutes per scheme on the maintainer's PC (TODO.md).

## Twenty-second pass, the text replacement tables measured (2026-12-13, Paris time)

- **Choice.** The maintainer chose a faster pixel measure over an opaque
  table background: the site does not change.
- **Profile.** Scanned open, the hotstrings page holds 4,103 texts over its
  gradient. On the maintainer's PC the measure (`measureInk` in
  `tools/test/lib/htmlcs.cjs`) took 2,018 s of the page's 2,039 s in one
  scheme and one locale, over 305 viewports: two thirds placing the texts
  (each viewport hit-tested every text still to measure, and restyled each
  one to do so), a quarter the shots and the probe styles between them (a
  PNG shot took about 450 ms, mostly its compression, and each probe style
  named every text by its path, which restyled the whole page).
- **What changed, the measure kept exact.** A text after the first is
  hit-tested only when its first box lies in the viewport (elsewhere it
  cannot be hit, and the measure never shot it). Shots go through the
  DevTools protocol with `optimizeForSpeed`, a faster but still lossless PNG
  (pixel for pixel the same as `page.screenshot` on three pages). The
  probe style names by path only a text that lost its probe attribute, and
  paths resolve through the element found before while it still matches
  alone. The first text to measure stops near the top of the viewport
  instead of its centre (centred again when it is not shot whole there),
  and each shot looks for the next 400 texts. Then one shot without the
  glyphs proves every text in view whose colour holds its threshold against
  every pixel of its line boxes: each pixel's ratio depends on that shot
  alone and the measure reads a subset of them, so this bound is never
  above the measure, and only a text it does not prove is measured on its
  ink as before.
- **No false green.** Before trusting its counts, the site gate measures a
  page of 400 rows over a gradient under a sticky header and must fail
  exactly its three faint cells (on the first screen, past the first 400
  texts, on the last row) and a white cell whose backdrop turns light only
  along the end of its line (`checkPixelMeasure`). A bound that read half
  of each box, or proved every text, failed it; the app windows' pixel
  self-check still passes.
- **Result.** The page in one scheme and one locale: 206 s instead of
  2,039 s (the measure alone about 190 s); the whole route, both schemes,
  both locales and its reading checks, 659 s locally. Every cell holds 7:1:
  no HTML_CodeSniffer error is left on the page, and both locales'
  HTML_CodeSniffer baselines are empty.

## Twenty-third pass, the app windows reflow (2026-12-13, Paris time)

- **Typing dashboard.** Its table overflowed `.main-content`, which hides
  its sideways overflow: at 320 px, at 400 % and in the reading font its
  columns were cut (about 1,700 clipped texts over the states). The panel
  now scrolls the table sideways once it no longer fits
  (`.table-container-scrolls`, set by `main.js`) and then takes the focus;
  while the table fits, its column titles still stick to the page. The
  heatmap keyboards scroll in their own box (`.hm-drawing`) so their
  caption wraps at the row's width.
- **Apps dashboard.** Its filters wrap, and on a narrow window its cards
  and charts stack, a card's explanation opens in the card's flow (laid
  over the stacked cards it covered the next one), the drill-down tiles
  fit, an empty chart's canvas keeps to its box and the page scrolls.
- **Anti-sleep library and workflow editor.** On a narrow window the
  list sits above the editor, the window scrolls and the fields drop
  their fixed minimum widths; the workflow's nested fieldsets no longer
  take their content's width.
- **Hotstring editor.** The template list keeps one column within its
  panel (its tracks had the longest token's width) and the bulk bar
  wraps instead of being cut at both edges.
- **Result.** Measured locally, where every untouched row equals its
  CI count: the zoom baseline holds 38 elements instead of 2,059 and the
  reading baseline 60 instead of 468; the fixed windows' rows are gone,
  so they cannot come back.
- **The measure.** A line made inert under a dialog is not hit-tested:
  with a confirmation over the hotstring editor's entry dialog over the
  page, a page line and a dialog line counted as drawn over each other
  although neither shows. `site-reading.cjs` now treats such a pair as
  hidden when an opaque overlay holding neither covers the point; the
  zoom gate proves it first on a page with both cases (the old measure
  fails it).
- **Visible labels (WCAG 3.3.2, 2.5.3).** The hotstring editor's search
  and move list, the action picker's search and the model browser's
  search, model name and provider list were named for screen readers
  only; each now shows its label (« common.search » in the 21 locales).
  The hotstring editor's bulk bar takes its own row instead of floating
  over the last entries, and the action picker's contents drawer opens
  in the flow on a narrow window. The app windows' accessibility
  baseline is empty.

### The Linux preview glyphs on their pixels (WCAG 1.4.1, 1.4.6)

`linux/tests/hardware/run_preview_bubble_pixels.lua`, in the Linux E2E
job's desktop-webview row under Xvfb, is the twin of the Windows
`test_preview_bubble_pixels.ahk`: the renderer paints the bubble off
screen through the window's own path (`paint_offscreen`), one row per
catalogue glyph, on the plain panel and a tint of every 30° of hue, and
each chip is read back: Pango maps the glyph to a font, the chip's
corners are the chip grey, its ink stays inside its edges, and the
inkiest pixel reaches 7:1 against the chip. The personal category's ✎
read 4.84:1 to 6.91:1 on eight of the thirteen backgrounds: DejaVu Sans
draws it with strokes thinner than a pixel at the hint size, so no pixel
reached the knocked-out colour. The glyph is now filled and outlined by
0.6 px, and every glyph reaches 7.36:1 or more (the ceiling the 60° tint
sets). The macOS canvas is still unmeasured.

## Twenty-fourth pass, the reader walks say the same thing twice (2026-12-13, Paris time)

Every NVDA and Orca run of 2026-12-12 failed on findings that changed from
one run to the next with no change to the pages, and VoiceOver never
finished. The causes were the harness's, measured on the runs' reports:

- **Speech said outside a command was lost.** Guidepup's NVDA and Orca
  clients keep only what is said while one of their own commands captures,
  closed one second after its last utterance. A live region (said after a
  page action, no reader command) was never heard; Orca's late « Finished
  loading » and a heading's second utterance fell into the next move. The
  walk now taps each client's speech event into one transcript
  (`tools/test/screen-reader/transcript.cjs`): before a move the reader
  must be silent, and a move holds every utterance until 1.5 s of silence,
  each wait bounded (a reader that never settles throws and the target is
  walked again). `test-screen-reader-transcript.cjs` proves the bounds with
  a fake clock.
- **The reader's copy of the page was not checked.** A text marker is put
  first in the page and the walk waits to hear it at the top: NVDA's
  virtual buffer and Orca's document hold the page as loaded, and the first
  next-heading move reaches a heading that is the page's first line (it was
  skipped: the numeric prompt's only heading was never heard).
- **Orca's window had the focus by chance.** Its X server runs no window
  manager, so Alt+Tab did nothing and an app window smaller than the screen
  got the keyboard only under the pointer; it is now found by its title
  and given the focus with `xdotool`. The reader starts before the
  browser, and Guidepup's Orca build is compiled once installed (its cold
  start missed Guidepup's 10 s wait).
- **A page focusing its own field raced the walk.** The token prompt focuses
  its field 50 and 150 ms after load; on some runs after the walk's blur,
  and a reader in a field's focus mode moves to no heading. The walk now
  checks the focus after the reader settled and takes it back.
- **The walk stopped early.** It allowed the page's own count of headings
  and landmarks plus four moves, but the readers also walk the page's frames
  (the site's Studio demos): NVDA's walk of the benchmarks page stopped
  inside its frame. The cap counts the frames and doubles.
- **The judge did not know how a voice says a name.** NVDA says a symbol by
  its name (« 🛑 Cancel » is « stop sign Cancel », « Ergopti+ » « Ergopti
  plus », « dev.150 » « dev dot 150 ») and splits camel case (« GitHub »,
  « Git Hub »). A name's words must still all be said, whole and in order;
  extra words only where the name has a symbol. A name of symbols alone is
  refused: the hotstring settings' « ↺ » reset buttons are now named
  « Restore default », then the field and the category.
- **A focus move races a polite region.** Orca said the hotstring editor's
  « 1 selected » on one of two runs of one commit: the click's focus speech
  cuts it. A new live-region row now needs a second run of its state, as a
  new walk row already needed a second walk.

- **Orca stayed in a field's focus mode.** After the page's field lost the
  focus, Orca kept its focus mode and moved to no heading (the numeric prompt
  and the layout manager were heard with no heading on one run, fully on the
  next). The walk reads `DocumentPresenter.InFocusMode` and returns to browse
  mode; a page whose top Orca does not read is reached again, three times.

Measured on two runs of commit 0885119013
([49066277948](https://github.com/adrienm7/ergopti/actions/runs/49066277948),
[49066275358](https://github.com/adrienm7/ergopti/actions/runs/49066275358)):
NVDA reports the same 20 rows on both; Orca the same rows but for one live
state on each run that it could not reach (fixed since). The baselines are
seeded from them: NVDA 19 rows (one more matched, NVDA says a listbox
« list »), Orca 356, down from 481. VoiceOver completed its first walks
(about 130 min) on two other commits; they differ by five heading rows, so
its baseline waits for the same settling.

Found and fixed in the pages: the emulation picker's search field named the
active layout as its active descendant when it took the focus, so NVDA and
Orca read « Layout to emulate, list, Ergopti+ in use, 2 of 5 » and never
« Search for a layout »; the field now names the layout only once the arrows
or the search move it.

## Twenty-fifth pass, live regions that exist before their text (2026-12-13, Paris time)

- **NVDA said no polite region that appeared with its text.** The
  download window's done message, the config cleanup's status, the
  install panel's line, the typing dashboard's two banners and the
  hotstring editor's « 1 selected » were each hidden while empty
  (display none, a hidden panel or bar, a banner created on its first
  text) and shown together with their text. NVDA's live-region hook
  (`ia2LiveRegions.cpp`) reports a change only inside a region it
  already holds: a region new to the tree, whose parent is not live, is
  silent. This explained every « first text only » report: the « ❌ »
  NVDA said is the always-shown percentage. The regions now stay
  rendered while empty and flat; the install panel and the bulk bar,
  hidden until used, announce through a rendered status beside them,
  their own line hidden from the reader.
- **The tree walk fails on it.** CI's « Walk (tree reader) » now reports
  a polite region shown with its text (`live region shown with its
text`); it reported the six states before the fix. It also stops
  owing a text filled while its region was hidden (the template panel's
  « 94 items », read as text once the panel opens). Left: the typing
  dashboard's period status set as its app filter closes, while the
  page leaves the inert state it had under the filter (a region made
  live again is not judged by the walk; its reader rows stay).
- **The action picker's search field is read as itself.** It named the
  highlighted action as its active descendant from the start, so NVDA
  read « Taper un texte, current action, 1 of 3 » on focus. As for the
  emulation picker, it names the option only once the arrows or the
  search move it; the attribute stays, empty, so the keyboard walk still
  sees the field drive its list boxes.
- **VoiceOver through one transcript.** Its last phrase is polled from
  start to stop into the same transcript as NVDA's and Orca's speech
  (`pollSpeech`), with the same bounded settle; Guidepup's own capture
  cut a heading's phrases differently from run to run. Its two walks
  (runs 49106224695 and 49108217224) now agree but for one row, and its
  baseline is seeded (40 rows). Two walks of NVDA and Orca no longer show
  the live rows above nor the action picker's field: NVDA 19 rows to 9,
  Orca 356 to 345. VoiceOver still misses 23 live texts that the other
  two say; whether VoiceOver or the poll of its last phrase drops them is
  not yet told apart.
- **Reflow and reading.** The action picker's title and headings wrap
  instead of being cut (24 reading rows), the prompt editor's help no
  longer rises over its prompt (8), and the health check's collection
  controls take a row of their own at 320 px while a small window
  scrolls instead of pinning a toolbar of buttons (13 zoom rows, 8
  reading rows). The model browser's groups unfold at 400 % (its
  toolbar and footer left the table no height), and the hotstring
  editor's saved notice takes a line under the list instead of covering
  a row until the next key.
- **The overlap measure sees an inert page's dialog.** While a
  confirmation is open the hotstring editor makes its entry dialog and
  the page inert; no hit test reaches an inert box, so a dialog line and
  the list line under it both fell out of the stack and counted as drawn
  over each other (31 rows). The measure lifts the inert attributes
  while it hit-tests; its proof page gained the case the lift alone
  would have miscounted. Baselines: reading 11 elements, zoom 1.
- **The macOS preview glyph.** hs.canvas fills and outlines the chip's
  glyph as cairo does on Linux, from the shared `[layout] glyph_outline`;
  its pixels are still unmeasured.

## Twenty-sixth pass, what the readers' transcripts can hear (2026-12-13, Paris time)

- **VoiceOver's last phrase never holds a live region.** A probe on the
  macOS runner read `content of last phrase` every 20 ms from one
  AppleScript loop, eight seconds after the item chooser and its hint
  were done, while a polite region, a status, an alert and an assertive
  region were each filled with a sentence spoken for seconds, in
  Chromium and in WebKit (runs 49117604109 and 49121536627). None
  reached the phrase; the menus, the item chooser and typed letters did.
  The 100 ms poll was not missing a phrase: the 23 « live region not
  said » rows measured the transcript, not the pages.
- **Each walk calibrates its reader on a live region.** Before the
  first window's live states, the walk fills a served calibration page's
  status and alert. A reader that says either is judged on the windows;
  VoiceOver, whose transcript is known to miss them, then reports each
  live state as not measured (`liveSkipped`), never as a row; NVDA, Orca
  or the tree reader saying neither fails the run. Two VoiceOver walks
  of one commit (runs 49123191542 and 49123202668) were both deaf to the
  calibration and agree on every row but one: its baseline went from 40
  rows to 17.
- **The typing dashboard's period status.** Closing the app filter
  gave the page back to the readers and wrote « Reading the selected
  period… » in the same task: the region entered their tree with its
  text. The status now waits for the next frame when the page has just
  left its inert state. The tree walk counts an inert region as out of
  the tree, so it fails on a text written as the region returns; it
  reported this state before the fix.
- **Orca's heading role.** Orca says « heading 1 » with the first
  heading and only the names of the next ones. Its web speech generator
  (`scripts/web/speech_generator.py`) decides whether the role is spoken
  from the reader's own context (prior object, content position, the
  verbosity it was set to); the headings are plain `h2` and `h3`
  elements, and no markup changes that choice. The rows stay as Orca's.
- **The action picker's contents drawer** opened over the list at every
  size; it now opens in the flow above the search field, as it did in a
  narrow window. The zoom baseline is empty. The field report's and the
  model browser's reading rows, 0 in CI's Shared UI rendering run
  49072900948 and locally, are gone: the reading baseline is empty.
- **The macOS preview glyph on its pixels.** The macOS canvas probe
  (`tools/diagnostics/macos_tooltip_canvas.lua`) now draws the production
  stacked preview with each catalogue glyph on the plain panel and a tint
  every 30°, and the observer measures each chip (grey corners, ink
  inside, 7:1). Its first run found the glyph under 7:1 in the yellow to
  cyan tints (✓ 5.82:1 on the 60° tint): hs.canvas reads colours in the
  calibrated space (gamma 1.8) and shows the shared sRGB tint lighter.
  The glyph is now inked in the colour that shows as the row's sRGB
  tint: every glyph on every tint reads 7.66:1 or more (run 49128525632).

## Twenty-seventh pass, every baseline at zero (2026-12-16, Paris time)

- **The last visible labels.** Sixteen controls per language showed no
  label of their own: a name read by screen readers only, through
  `aria-label`, left speech and sighted users without one (WCAG 3.3.2,
  2.5.3). The header's layout and version lists (on every layout page),
  the keyboards' layer list, the roll list of the presentation page, the
  Ergo‑L variant list of the benchmarks page, the Studio editor's
  « Essayer » field and the fingering editor's finger list now show it,
  and each name starts with it: the editor's field is named by its
  section's title and described by the bar whose drawn placeholder says
  what to do. Both site baselines are empty, so none can come back.
- **CI confirmed the earlier passes.** CI run 49727490410 (2026-12-16)
  held every site baseline with the removed rows, the text replacement
  page scanned in about 3 minutes per language and scheme; its « Launcher
  XCTest and native probes » cell ran `UpdatePromptAccessibilityTests`
  green, the macOS update panel's Full Keyboard Access walk. The
  accessibility workflow of the same commit on `main` (run 49759306969)
  was green with the four readers: NVDA, Orca, VoiceOver and the tree walk.
- **Orca's period status.** Orca missed the typing dashboard's period
  status in both walks of run 49759306416, after five runs that heard it:
  the app-filter state reopened the filter at once, and the dialog's focus
  speech cut the polite status off. A reader's live action is now given
  `settle()`, and the state waits for the status, then for the reader,
  before it reopens the filter.

## What remains

The open items live in TODO.md, section « Full accessibility ». The rows of
the findings table with nodes left are their automated part.
