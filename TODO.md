<!-- TODO.md -->

# ErgoptiPlus continuation checklist

Open work only. Latest stable: [v1.1.3](https://github.com/adrienm7/ergopti/releases/tag/v1.1.3). Conventions and
tags: [workflow and verification memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).
Finished items and their history stay in Git: `git show e20edbf92b:TODO.md` is the long form before the 2026-11-17
pruning.

This file lists features and fixes. The checks only real hardware can answer are in
[TODO-tests-macos.md](TODO-tests-macos.md), [TODO-tests-windows.md](TODO-tests-windows.md) and
[TODO-tests-linux.md](TODO-tests-linux.md).

## Handover 2026-12-08 (Windows session, read first; checked 2026-12-09 09:40 Paris)

State: v1.1.3 is the latest release (published 2026-12-09 02:07 Paris). Branch `a11y/tool-limits-plain-language` holds
3 local commits (the site palette at 7:1 among them): rebase on `dev` and push.

Landed on `dev` from the 2026-12-08 requests (finished items leave this file; history in Git): the macOS capture →
Karabiner chain (b387d80db6), the dictionary switches' TOML save (1ce7538f19, Windows 4f5bf1be32), the macOS
auto-click (c0f623a9a6, c21da3b203), the retired hotstring section migration (ee09b506ce), the slow ignored-window
probe and pathwatcher (7834cab6a6, e6c81e61c5), the Windows bundle workspace leak (82b927faa7, b8653f8b73, 4c611d370c),
Right Ctrl, Left Alt and Win held as themselves (17c495468e, a10c94f9fd) and the firmware Ctrl+V macro under a roll
(9b1f313471, d3cee21065). The macro still typed « V » under every Shift in v1.1.3: the emulation now registers its
Ctrl+Shift and Alt+Shift chords exact, so the hook keeps the macro's Ctrl at key-down (`macro-ctrl-shift-v`). Left
open: a left Ctrl (or Caps Lock) whose hold is a synthetic Ctrl presses it only when its thread runs, so a macro's V
struck within that delay still finds no Ctrl. Their real-machine checks are in TODO-tests-windows.md (« From the 2026-12-08 handover ») and
in the Mac item below.
From the 2026-12-09 requests: Escape during a macOS screenshot is a silent cancel (08b1163d20) and an empty
auto-click app list clicks in every app on the three OS (25f1cb9bb6); field checks `screenshot_escape_silent` and
`keep_awake_empty_apps` in TODO-tests-macos.md.
The 69 CodeQL alerts #107 to #175 are fixed in code on `dev`, none dismissed (maintainer decision of 2026-12-09):
shared escapers (`tools/lib/text-escape.cjs`), one HTML strip scanner (`tools/lib/html-strip.cjs`), bash scripts run
from a file (`spawnBashScript`), the site test server redirecting to its own directories only, bounded mock LLM
requests, a per-run container API key, the relay hop accepting only an offered SOCKS method, and the archived refusal
probe made linear. They close on the first `main` analysis that holds the fixes.

- [x] **[macOS, release-blocking for v1.1.4] Every reload refuses the capture owner** (maintainer field log
      2026-12-09 10:53–11:04, v1.1.3): 15 × 1 s retries then capture_lost and « Ergopti Karabiner lease preparation
      failed » at every reload of the session. Root cause: the native module's owner is process-global and only a
      strict retirement released it (capture child exit 0, 74 or 77, after a final shutdown). A child of an earlier
      VM that ended otherwise (exit 70 or a signal) or blocked on its unread stdout kept it forever, and every refusal
      was the same reasonless nil. Fix: each Lua VM is stamped with a generation, a collected owner is orphaned (its
      pipes closed, SIGTERM), acquisition reclaims an earlier VM's owner once its exact child (pid + birth time) is
      gone (SIGKILL on that exact child after 5 s), each refusal is named and only `retiring` is retried;
      hs.shutdownCallback asks for the final retirement. Needs the rebuilt native module (next release), then the
      `owned_karabiner_runtime` reload-takeover steps in TODO-tests-macos.md. The 10:53:54 lines (no retry warning,
      outdated hotstring keys) match v1.1.2 code still running then.
- [x] **[macOS] `hotstrings.typed_languages_apps` reported outdated** (same field log, 10:53:52): the sparse preferences
      save split app-keyed maps into one row per app and wrote the bundle id bare (`com.apple.Safari = ["en"]`), a
      dotted key read back as nested tables; removing an app or emptying the map never persisted either (also
      `layout.game_keys_apps` and `game_chat_*`). Manifest maps are now saved as one value, as on Linux and Windows
      (Windows quotes its keys). The retired `hotstrings.modules.*` keys of that boot were reported by v1.1.2 (no v27
      step yet): v27 migrates the macOS header shape, no reload of v1.1.3 reported them.

## Resume here

Any agent can continue from this file alone. Follow [AGENTS.md](AGENTS.md) and the skills it routes; report to the
maintainer in French with Paris times, ask questions as multiple choice with the recommended option first, and record
every maintainer request here.

- **Push.** `dev` only, linear: `git fetch origin dev && git rebase origin/dev`, then
  `git push origin HEAD:refs/heads/dev`. Never force-push, never a merge commit (rebase branches, do not merge `dev`
  into them), never `main`, a tag, a release or a `Dev-Prerelease: yes` trailer. Do not touch
  `remap-runtime-v16.3.0-ergopti.6` or the ci-seed tags. `vendor/remap-runtime/manifest.json` moves only with a
  published runtime build (the maintainer authorised the 16.3.0-ergopti.8 pin of the Ergoptia rename on 2026-12-14).
- **Branches** (maintainer, 2026-12-06): land every finished branch on `dev` at once (rebase, reseal, push), then
  delete its worktree and branch; GitHub keeps only `main`, `dev`, `gh-pages`, `sparkle-appcasts` and `mutation`
  (never touch `mutation`). Helper tools go in the repository; nothing large on C: (WSL Debian lives in
  `D:\WSL\Debian`; never copy the repository into WSL `/root`).
- **Identity.** Every commit is authored and committed as the maintainer (skill `commit-and-push`), with no AI
  trailer (`tools/lint/check-commit-identity.cjs` checks it in the `commit-msg` hook and over each pushed range in
  CI); in a fresh container set the repository's local `user.name` and `user.email` first.
- **Gates** before each commit: `node tools/lint/format.cjs --check` (Ruff 0.15.8 on `PATH`),
  `node tools/lint/lint-conventions.js --fail-on-violations` and the tests of the change; never bypass the hook.
- **Done** means local gates pass and CI on the three OS (ci.yml, `os_lanes=all`) shows no new red. Each push cancels
  the previous dev run: space the pushes so a full run completes, then read its reds by name.
- **Landing someone else's branch:**
  `git rebase origin/dev --exec 'git commit --amend --no-edit --reset-author --no-verify -q'`, then
  `node tools/dev/coordinator/renumber-suite-ordinals.cjs`, `node tools/test/test-js-feature-inventory.cjs`,
  `node tools/lint/check-commit-identity.cjs --range origin/dev..HEAD`, format and lint, push.
- **Site deploy.** Once a dev run completes with its 5 site jobs green:
  `gh workflow run deploy-site.yml --repo adrienm7/ergopti --ref dev -f run_id=<id>`.
- **New design questions:** pick the safest option that follows AGENTS.md, note « decided by the agent on <date>,
  to review by the maintainer » under « Maintainer decisions pending », and keep going.
- **Delete what you finish** in the same commit, naming it and its proof in the commit message; real-machine checks
  live only in the TODO-tests files. Never commit a non-anonymized field report, never cancel a CI run you did not
  start, never use `git stash`, `reset` or `clean` as shortcuts.

## Open since the 2026-11-17 pass

- [ ] **Studio speed bounds on a quiet PC (maintainer: « ces tests avec seuil magic value c'est vraiment
      mauvais »).** The exact-count ceilings are gone: the antivirus surface names every site
      (`tools/ci/windows-exe-av-sites.json`), the API save names every comparison owner with its unit per journal call
      (`_WAPO_CALL_COMPARE_OWNERS`). On 2026-12-13 the two Studio speed bounds became twice the highest measured ratio:
      65 table walks (`SPEED_WALKS_BOUND`, CI 24.4 to 26.7, this PC 32.3) and 2570 (`SCORES_WALKS_BOUND`, CI up to
      1283.1, this PC 1071.6), but this PC never dropped below 40 % load (other agents ran; minimum of seven runs).
      Left: with no other agent running, run `node tools/test/test-layout-analysis-engine.cjs` and
      `node tools/test/test-analyser-scores.cjs` three times each; if the lowest `MEASURED (bound input):` ratio of
      either exceeds half its bound, set the bound to twice it and record the figure beside it.
- [ ] **Read the known-reader fixtures' observation in Windows CI.** The paste race against Windows' clipboard
      readers is closed as far as a driver can close it: since 2026-12-13 every paste chord (TextSend, SendInstant,
      the plain paste gesture) first waits out a reader of another process still holding the lock
      (`CB_AwaitPasteReaders`, bound `CB_PASTE_READER_WAIT_MS`, refused and logged with the holder past it), checked
      against a real reader woken by the write (`tests/fixtures/clipboard/update_reader.ahk`); a reader opening after
      the chord still races the target's single open, and no process can reserve the lock for another. Left: read
      `known_reader_pastes=1` from the `gesture-transform-native-render-focus` and `wrap-native-render-focus`
      fixtures in the next Windows CI runs; the field check is `paste_woken_readers` in TODO-tests-windows.md.

## Full accessibility (maintainer request, 2026-11-16, very important)

The goal is a totally accessible project: the site (ergopti.fr), Ergopti Studio (editor, Comparer, Optimiser,
benchmarks) on the site and inside the app, and Ergopti+ itself (menus, windows, dialogs, tooltips, onboarding) on
Windows, macOS and Linux. Target WCAG 2.2 level AAA everywhere (maintainer, 2026-11-23: the latest WCAG, AAA on the
site, Ergopti+ and every app window); every new page or window is held to it from now on.

- [ ] **[CODE] AAA findings down to zero (maintainer, 2026-11-23).** axe-core's AAA rules (`wcag2aaa`,
      `wcag21aaa`, `wcag22aaa`, one list in `tools/test/lib/wcag-tags.cjs`) run in the site, Studio and app-window
      gates: any new finding fails CI. `color-contrast-enhanced` is at zero in both baselines since 2026-11-24
      (thirteenth pass of the [audit](docs/audits/accessibility/README.md)), the 44 px targets of 2.5.5
      (`target-size-enhanced`, measured by both gates themselves in `tools/test/lib/target-size.cjs`) since
      2026-11-25 (sixteenth pass, one 44 px rule in `theme.css` and the site's `accessibility.css`). The tool survey
      and every AAA criterion no tool measures, with its check, are in
      [aaa-criteria.md](docs/audits/accessibility/aaa-criteria.md); those checks
      belong to the manual audit below. HTML_CodeSniffer's AAA errors (its own ratchet, fifteenth pass of the audit)
      now measure what axe skipped: the contrast it read as « NaN:1 » is measured through the browser's colours, and
      the real failures it then found (one-letter key chips, the typing dashboard's errors, chips and badges, the
      diagnostics' « checking ») hold 7:1. Since 2026-12-07 (nineteenth pass) the tool's limits are gone: release
      bodies build their headings as the tags they are read at (G141), the model browser's groups are headings in
      data cells (H43), and the contrast it could not compute (text over a gradient or an image, translucent layers
      over one, glyphs painted by a gradient) is measured on the pixels (`.Pixels`); the app windows' baseline is
      empty. The site texts that then failed on their pixels, all from the site's palette (1,132 in English and 1,140
      in French on the Linux runner), read at 7:1 locally since 2026-12-09 with the palette the maintainer approved
      (twentieth pass, docs/memory/maintainer-decisions.md). Since 2026-12-12 both locales' baselines hold the counts the
      CI run of 2026-12-10 measured (`c5e6306327`, both site lots agreeing): the errors outside the unrendered rows fell from 1,132 to 4 per
      locale (9,742 errors to 8,602), the Studio’s 49 clipped texts at 400 % went with them, and only their unrendered rows are left.
      Since 2026-12-12 (twenty-first pass) the last pixel error is fixed: the Ergopti+ version line read 7.08:1 at
      0.7 white and fell under 7:1 on the runner on a page per locale (it now uses the page's faint ink); the FAQ
      is scanned with its answers open (`UNFOLDED_DISCLOSURES`, all measured at 7:1); and the Studio frames' and
      app pages' hidden controls are named (file inputs, the info popover's « Close », the pasted-text fields, the
      fieldsets' legends, the hidden headings and install button of the Versions page, the hotstring editor's
      move list and warning heading). Since 2026-12-13 (twenty-second pass) the hotstrings page's 4,269 cells of
      the folded text-replacement tables (`TextReplacements.svelte`) are scanned open too: the pixel measure,
      sped up with no visual change (maintainer's choice), took 34 minutes for that page in one scheme and one
      locale on the maintainer's PC and now takes under 4; every cell holds 7:1 and both HTML_CodeSniffer
      baselines are empty. Left: the first CI run's confirmation of the removed rows (and its time for the
      page).
- [x] **[CODE] Visible labels in the metrics window (2026-12-08).** The typing metrics window's period list, pause
      threshold list and word search showed no visible label (`visible-label`, WCAG 3.3.2 and 2.5.3). Since
      2026-12-12 each shows one, in the 21 locales, and the app windows gate measures none left in any of its eight
      states (its baseline rows are gone, so they cannot come back). The site scan measured its
      `/ergopti-plus/fonctionnalites` frame rows at 0 in both languages (CI run 49099859554): they are gone. The window's rows of the zoom and
      reading baselines are gone since the twenty-third pass (« Dyslexia and reading » below).

The site and the Studio pages are scanned by axe-core in CI (tools/test/browser/site-accessibility.playwright.cjs,
ratchet baseline beside it, findings in [docs/audits/accessibility/](docs/audits/accessibility/README.md)); lower the
baseline as violations go.

- [ ] **[CI] Manual audit, automated (maintainer, 2026-12-07).** The hand checks are gates since the [nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-the-hand-checks-automated-2026-12-07-paris-time):
      NVDA, VoiceOver and Orca read the site, the Studio and the 24 app windows through Guidepup in
      `.github/workflows/accessibility.yml` (headings, landmarks, Tab stops with name, role and state, live regions,
      and NVDA hears the Windows preview notice), against `tools/test/screen-reader/baseline.json`; 400 % zoom and
      320 px reflow on every page, Studio frame and app window; the Windows native windows read through UI
      Automation and MSAA (JAWS's view; JAWS cannot run in CI). State on 2026-12-13 ([twenty-fourth
      pass](docs/audits/accessibility/README.md#twenty-fourth-pass-the-reader-walks-say-the-same-thing-twice-2026-12-13-paris-time)):
      two NVDA runs of one commit report the same 20 rows, two Orca runs the same rows but for two live states
      Orca could not reach on one run each (now reached again); both baselines are seeded from those runs (NVDA
      19 rows, Orca 356, down from 481). Since 2026-12-13 ([twenty-fifth
      pass](docs/audits/accessibility/README.md#twenty-fifth-pass-live-regions-that-exist-before-their-text-2026-12-13-paris-time))
      the polite regions NVDA did not say (download window, config cleanup, install failure, metrics banners,
      hotstring editor « 1 selected ») stay rendered while empty, and the tree walk fails on a region shown with
      its text; the action picker's search field is read as itself; VoiceOver is heard through the same polled
      transcript. Two runs of each reader confirmed it: NVDA 19 rows to 9, Orca 356 to 345, and
      VoiceOver's baseline is seeded (40 rows; its two walks differ by one). Since the [twenty-sixth pass](docs/audits/accessibility/README.md#twenty-sixth-pass-what-the-readers-transcripts-can-hear-2026-12-13-paris-time),
      each walk calibrates its reader on a served status and alert: VoiceOver's last phrase never holds a
      live-region announcement (a 20 ms capture of a polite region, a status, an alert and an assertive region,
      in Chromium and WebKit, heard none), so its live states are reported as not measured instead of 23 rows
      (two walks agree: 40 rows to 17), and NVDA or Orca deaf to the calibration fails the run; the typing
      dashboard's period status is written once the page has left the app filter's inert state, and the tree
      walk fails on a region given its text as it leaves one. Orca says the heading role with the first
      heading only: its web speech generator chooses that from its own context, which no markup changes. Left:
      VoiceOver's live regions, which only a person can hear; then only
      the person-only checks the pass lists (a reader's voice and order beyond the tree, VoiceOver and Orca on
      the running drivers' menus and previews).
- [x] **Colour vision.** The onboarding, download window and hotstring palette review is done (fourth pass,
      [audit](docs/audits/accessibility/README.md#colour-vision-review)). The preview rows now carry a glyph per
      category beside the trigger label on the three drivers (✓ autocorrection, ✦ magic key, ✎ personal, • other;
      the maintainer's decision of 2026-11-19 in docs/memory/maintainer-decisions.md), read by the screen-reader
      notice and hidden by `hotstrings.preview_category_glyphs`. The Windows bubble is measured on its pixels
      (`test_preview_bubble_pixels.ahk`: each glyph inked, not a missing-glyph box, 7:1 on its chip; the shared chip
      grey went to 0.82 for the three drivers, [nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-the-hand-checks-automated-2026-12-07-paris-time)). Since 2026-12-13 the Linux
      (cairo) bubble is measured on its pixels too (`tests/hardware/run_preview_bubble_pixels.lua`, Linux E2E
      desktop-webview row: the window's own paint off screen, the plain panel and a tint every 30°): its ✎ read
      4.8:1 to 6.9:1, DejaVu Sans drawing it thinner than a pixel, and the chip's glyph is now outlined by 0.6 px
      (7.36:1 or more, twenty-third pass). Since 2026-12-13 the macOS (hs.canvas) glyph is filled and outlined
      the same way, from one shared constant (`[layout] glyph_outline`), and measured on its pixels in the macOS
      « Tooltip canvas » job ([twenty-sixth pass](docs/audits/accessibility/README.md#twenty-sixth-pass-what-the-readers-transcripts-can-hear-2026-12-13-paris-time)): the probe draws the production preview with
      each glyph on the plain panel and every 30° tint, and the observer asks 7:1 on each chip. It found the
      yellow to cyan tints under 7:1 (✓ 5.82:1), hs.canvas showing the sRGB tint lighter; the glyph is now inked
      in the colour that shows as the sRGB tint, 7.66:1 or more.
- [ ] **Dyslexia and reading, what is left.** Every site page and every Studio frame it holds (the Comparer, the
      editor, the Optimiser, the model browser and the release notes) is measured at 200 % zoom with the WCAG 1.4.12
      spacing and at the site's 200 % text with wide spacing (`tools/test/browser/site-reading.cjs`, in the site
      accessibility gate, ratchet `site-reading-baseline.json` per page, mode, frame and check, empty): no clipped,
      overlapping or justified text, no prose line over 80 characters, nothing slid under the sticky header, no
      sideways scroll on a 320 or 375 px phone, and no sentence of 30 words or more in a page's running text
      (`long-sentence`, WCAG 3.1.5; the 64 left on the other pages were cut)
      ([eleventh pass](docs/audits/accessibility/README.md#eleventh-pass-reading-in-the-frames-plain-language-and-help-text-2026-11-20-paris-time)).
      The app's windows take the reader's font and spacing from the Configuration menu on the three OS
      (`script.reading_font`, `script.reading_spacing`): Windows seeds them beside each locale seed and loads the
      font from `_shared/ui/fonts/`, macOS and Linux inline it (`_shared/core/ui/engine/webview/reading_preferences.lua`);
      proof `test-reading-preferences-seed.cjs`, `reading_preferences_contract.lua` on both Lua runners and
      `test_reading_preferences.ahk`. Field report of 2026-11-24 (macOS, dev.178): with OpenDyslexic every window
      read « M é t r i q u e s » and the metrics toolbar wrapped, and a change reached only the windows opened after
      it. The OpenDyslexic faces carry side bearings and a space far wider than the system font's: theme.css and the
      site's accessibility.css now give back the page's spacing with « Par défaut » and add the WCAG 1.4.12
      increments on top of it with « Aéré » (now labelled « Aéré (lignes, lettres et mots plus espacés) » in the 21
      locales, paragraph spacing 2 em included); a saved choice is pushed into every open window on the three OS
      (`a11y_prefs.js` `receiveHost`: macOS `builder.push_reading_preferences`, Linux
      `webview_manager.push_reading_preferences`, Windows `ReadingPrefs_Track` and `ReadingPrefs_PushToOpen`); the
      setup wizard offers both lists above the languages from its first screen and saves through the menu's writer.
      Proof `tools/test/browser/app-windows-reading.playwright.cjs` (computed font, spacing, toolbar rows, live push
      and the wizard, as the Windows and the inline hosts deliver them). The tray menus take the reading font too (maintainer decision
      2026-11-24): macOS restyles the titles in faces the launcher registers for the session, Windows owner-draws
      the rows, Linux cannot (dbusmenu carries no font) and its row says so; proof `test_reading_font_titles.lua`,
      `MenuFontRegistrationTests`, `test_menu_font.ahk`, `test-menu-font-faces.cjs`. Every app window and state
      is now drawn in OpenDyslexic with the wide spacing and measured (face really drawn, 1.4.12 increments,
      clipping ratcheted, screenshots kept as the CI artifact `app-windows-reading-shots`), and the Windows tray rows
      in the reading fonts are painted and measured on their pixels (`test_menu_font_pixels.ahk`), [nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-the-hand-checks-automated-2026-12-07-paris-time).
      Since 2026-12-13 (twenty-third pass) the two metrics dashboards, the anti-sleep library, the workflow editor
      and the hotstring editor's template list and bulk bar reflow at 320 px and 400 %: the reading baseline holds
      60 elements instead of 468 and the zoom baseline 38 instead of 2 059; since the twenty-fifth pass the
      action picker's title and headings wrap, the prompt editor's help no longer covers its prompt and the
      health check and the model browser reflow, the hotstring editor's saved notice has its own line, and the
      overlap measure sees the dialog that an inert page lies under: the reading baseline holds 11 elements and
      the zoom baseline 1. Since the twenty-sixth pass the action picker's contents drawer opens in the flow
      instead of over the list, and the field report's and model browser's rows, at 0 in CI (run 49072900948)
      and locally, are gone: both baselines are empty. Left: the macOS menu-bar menu in the
      reading font on a Mac (AppKit draws it; TODO-tests-macos.md `tray_reading_font`). The Studio's own strings are measured
      now (`npm run test:studio-plain-language`, WCAG 3.1.5 on the 21 locales' catalogue): since 2026-11-25 no spaced
      locale has a sentence of 30 words or more (the 224 rows the other 17 pinned were cut at their natural
      boundaries; `tools/test/studio-plain-language-baseline.json` is empty). Japanese and Chinese, which a word count
      cannot measure, are measured in units calibrated on the English (2.60 and 1.59 per word) over their whole
      catalogue, sentences and clauses, since 2026-12-07; the 63 strings it found were rewritten and the earlier cuts
      spot-checked (two mended), [eighteenth pass](docs/audits/accessibility/README.md#eighteenth-pass-japanese-and-chinese-plain-language-2026-12-07-paris-time).
      Left: a native speaker's read of the Japanese and Chinese catalogue as a whole.
- [ ] **Blind and low-vision users.** The Optimiser's result boards have a table view of their own (each key's
      place, what it types on both layouts, whether it changed). Heading order and landmarks are a gate
      (`tools/test/lib/heading-landmarks.cjs`: one h1, no skipped level, one main, every other landmark named): the
      three Studio pages in the Studio keyboard walk, which they pass, and the 21 app windows in their scan's
      ratchet, which they all pass since the apps dashboard's tabs became tab panels with their own headings
      ([tenth pass](docs/audits/accessibility/README.md#tenth-pass-semantic-markup-and-keyboard-operability-of-the-app-windows-2026-11-19-paris-time)).
      Screen-reader runs are automated (« Manual audit, automated » above). Left: their first green run, which
      waits for the walks to repeat their findings (« Manual audit, automated », state on 2026-12-13).
- [ ] **Keyboard and motor.** The Studio, the 24 app WebView windows, the Windows driver's 9 native windows and,
      since 2026-11-25, the Linux driver's owned GTK dialogs (`tests/hardware/run_dialog_keyboard_walk.lua`, real
      Tab, Shift+Tab and Escape on Xvfb) are walked in CI; none traps the keyboard
      ([audit](docs/audits/accessibility/README.md#keyboard-walk-of-the-native-windows-linux-2026-11-25-paris-time)).
      Left: macOS, whose one native window of its own is the Swift update panel (the others are AppKit's and
      Hammerspoon's system dialogs): it closes with Escape as its close button does (« no choice », no download;
      `testEscapeClosesThePromptAsItsCloseButtonDoes`, proved by the macOS launcher XCTest CI cell), and its walk
      with Full Keyboard Access and its accessibility tree are an XCTest too
      (`UpdatePromptAccessibilityTests.swift`, [nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-the-hand-checks-automated-2026-12-07-paris-time)). Left: that XCTest's first green macOS CI cell.
- [ ] **Cognitive.** Consistent navigation, visible labels and timed notices are gates since the nineteenth pass
      (`tools/test/lib/cognitive-checks.cjs` in the site and app window gates); since 2026-12-13 (twenty-third
      pass) every app window field shows its label and the app windows' baseline is empty; the site's
      `visible-label` rows are ratcheted, to bring down (16 per language since the frames of the metrics window,
      the hotstring editor and the model browser measured 0 in CI run 49099859554; the rest are the site's own
      pages). Every metric and setting has its help text. Error messages: the
      about 60 shown on Windows or in the shared pages without a next step now say one, 63 of them pinned by
      `tools/test/test-error-messages-say-how-to-recover.cjs`
      ([audit](docs/audits/accessibility/README.md#error-messages-wcag-333)); the `layout_editor.error.*` codes
      are done too: 8 more end with their step and the 32 others are classified, each with its reason, so a new
      code fails the test until it has one or the other. Every card of the typing dashboard says what it counts
      behind its « i » (the AI and hotstring cards had `title` attributes only;
      `npm run test:metrics-cards-explained`), and the Studio's 37 metrics all have their definition. The tray
      settings were reviewed on 2026-11-25: each of the 87 setting rows of menu.toml is classified in
      `docs/audits/accessibility/tray-settings-help-review.json` (`npm run test:menu-settings-help-review` refuses an unreviewed
      row); 70 say their effect in their label, 17 needed a help text. Since 2026-11-25 each of the 17 says its
      effect in its own label in the 21 locales (« Words per minute (WPM) in menu bar », « Type AI suggestions
      automatically (no key to accept them) »…), the same on the three trays, and the review records the old
      label per locale: the test refuses a row whose label still reads as before in any locale. Left: the
      maintainer's review of that choice (« Where a tray setting shows its help », « Maintainer decisions
      pending »).

## Ergopti Studio

Design: [layout-editor.md](docs/design/layout-editor.md), [layout-analysis.md](docs/design/layout-analysis.md),
[analyser-scores.md](docs/design/analyser-scores.md), [layout-optimizer.md](docs/design/layout-optimizer.md); the
analyser study is [docs/audits/layout-analysers/report.md](docs/audits/layout-analysers/report.md) (its section 15
waits for the maintainer's review).

## Touches de jeu (maintainer decision, 2026-11-26, for v1.0.10)

Held emulated keys and the « Touches de jeu » choice (`layout.game_keys`, `layout.game_keys_apps`) are delivered on
the three OS ([decision](docs/memory/maintainer-decisions.md#touches-de-jeu-held-keys-a-choice-per-game-2026-11-26)).
Left open, by OS:

- [ ] **[Windows] Field check of the split event** (unproven, `GameKeys_TryHold` with `physical`): with the
      emulation over AZERTY, a probe window logging `WM_INPUT` MakeCode and VKey, the `WM_KEYDOWN` lParam scan code,
      `WM_CHAR` and a DirectInput8 device reads the physical scan code, the Ergopti letter's VK and the Ergopti
      character for one `{vkXXscYYY}` event. If a game or an API sees the VK and the scan code disagree, the
      report's fallback is the installed Ergopti layout per game window (`GameKeys_PassThrough`, already wired when
      it is installed); say which titles need it. Details in [TODO-tests-windows.md](TODO-tests-windows.md).
- [ ] **[Windows] Field check of the held keys:** in a scan-code game (DirectInput or raw input) over AZERTY with
      the emulation, WASD-like movement holds and stops on release, Shift+key (sprint) holds too, binding a key
      records it, a pause releases a held key, chat types Ergopti, ★ and typographic signs still type; in a game
      listed with « physical » and the Ergopti system layout installed, the window switches to it and back
      (the first key after a focus change may still be emulated). The AHK suite runs `test_game_keys.ahk` and the
      `_RemapHeldEmit` serialization meta-test, never run (no AutoHotkey in the cloud container).
- [ ] **[Linux] Field check (Arch, KDE Plasma Wayland):** with the emulation over us or fr, a held key in Unciv or
      an SDL game moves until release with no runaway repeat, a repeat stops with the key; an application listed
      « physical » with the Ergopti XKB layout installed switches to it while focused and back after; its tap-holds
      are skipped while it has the focus. Greyed row without the installed layout.
- [ ] **[macOS] Field check:** « letters » rewrites the key code a keyCode game (SDL) binds, down, repeat and up
      alike, over the emulation and over the installed Ergopti layout; « physical » leaves it; GameController games
      keep the physical place (the greyed note).

## Layout repeat and magic keys (maintainer choice, 2026-11-25)

Design: [docs/design/magic-and-repeat-keys.md](docs/design/magic-and-repeat-keys.md). Done: the analysis (the
`context` and `magic` records of a layout, `contextOutput` and its shared vectors
`_shared/tests/corpus/layouts/magic_vectors.json`, the context tokens of the best typing, `context_key_usage`, the
typing paths, the trace and the boards' labels; `tools/test/test-layout-context-keys.cjs`).

- [ ] **Field checks of the drivers' emulation.** Built on 2026-11-25: the layout source's `repeat` and `magic`
      mappings and `magic[]` record, the emulation table carrying them (`context_source.toml`,
      `context_emulation.json`, `context_vectors.json`), the web, Lua (macOS, Linux) and AutoHotkey engines typing
      them from each driver's hotstring buffer (`CoreState.buffer`, `engine:current_buffer()`, `HSE_Buffer`), the
      exports listing them as `context_key_not_in_<format>`, and the editor reading them into the Studio. Left: a
      look on each OS at a real layout with a repeat and a magic key (the AutoHotkey cases are written from source,
      never run here; the buffer is what each driver last saw typed, so a click or a navigation key that resets it
      makes the key type nothing until a character is typed).

## Layout generator from an Ergopti TOML source

Kalamine and KbdEdit give ideas, never code: every generator is written from the formats' own documentation
([layout-source-format.md](docs/design/layout-source-format.md),
[layout-windows-dll.md](docs/design/layout-windows-dll.md)).

- [ ] **[RELEASE] Sign the generated Windows layout DLLs.** The four DLLs, the uninstaller, `<dll>-setup.exe` and
      the editor's generic installer (`ergopti-layout-setup.exe`, `_generated/kbd_setup_stub.js`), SHA-256 with an
      RFC 3161 timestamp, once SignPath or the release PFX is on (`layout-windows-dll.md` « Signing »);
      `tools/kbd-dll.cjs` reports `signed: false` until then, and the job wiring is [CODE] once it exists.

## Parity audit

The [coverage and remaining-work register](docs/platform-parity-audit.md#review-status-at-pause--november-5-2026)
and the campaign reports under [docs/audits/platform-parity/](docs/audits/platform-parity/) record what is done.
Native receiving stays unqualified everywhere; the real-machine scenarios are in the TODO-tests files.

- [x] **[CODE] Parity audit continuation.** Closed 2026-12-13: every unit of the
      [2026-11-19 census](docs/audits/platform-parity/2026-11-19-census/report.md) is covered, its nine campaigns, the
      timing engines and the re-campaigns for drift are done, and every finding is fixed or decided
      (`docs/memory/maintainer-decisions.md`), the last ones in the
      [2026-12-12 report](docs/audits/platform-parity/2026-12-12-parity-continuation/report.md) (TAIL-01: Windows
      sends an empty TAIL empty; AI-03: macOS MLX switches reasoning off by its request option alone; macOS keeps
      `hs.http` for corpus texts, why stated there). Not parity work and kept where it belongs: SFC-06 has no fix by
      process name (field path only), the Linux note settings stay `not_yet`, OLL-06 is a field check in the
      TODO-tests files, the Swift logger retention replay runs in macOS CI only. Only follow-up: a new census when
      the code drifts.
- [x] **[CODE] Pin the unpacked Ollama sizes.** Closed 2026-12-13: `ollama_release.json` holds the measured unpacked
      sizes of the five v0.40.6 archives (`pin-ollama-release.cjs --write`, every pinned digest and size checked first),
      and `.github/workflows/ollama-release-pin.yml` downloads them and runs its `--check` on each catalogue or tool
      change.
- [ ] **[RELEASE] Windows/Linux feed-only update fallback.** Built: the Versions window's feed-only list installs the
      channel's newest release through its required detached signature on both (`feed-only-install` tests, throwaway
      key in `feed_install_vectors.json`); without a key every feed row keeps the no-details refusal. Left, at release
      time once `public_key_spki_base64` is provisioned: the step-4 check of
      [update-signing](docs/tooling/update-signing.md) (a real feed-only install on Windows and Linux, the log saying
      the signature verified, an older row refused), then enforcement `required`.

## Carried over from the 1.0.9 requests

- [ ] **Slowness, Windows boot.** The passes of 17 to 22 November cut the configuration, AI catalogue, JSON,
      InputHook table and logger redaction stages (`tools/dev/bench-ahk-startup.cjs`; each pass's figures are in
      `git log -p -- TODO.md`). The tray menu is built before readiness by decision (« Windows boot: keyboard before
      tray » in `docs/memory/maintainer-decisions.md`). 2026-12-12: AutoHotkey re-manifests every hotkey after each
      enabled `Hotkey()` call, so the layout stage's ~1,500 dynamic variants cost the square of their number; the
      stage now creates them suspended and lifts the suspension once (`BootHotkeyWindowOpen`). Live reloads on the
      maintainer's PC (loaded, interleaved): `layout_and_remaps` 1,578-1,719 ms → 657-735 ms, the 517 emulation
      variants 200-314 ms → 51-56 ms, boot 7.8-8.0 s → 5.9-6.7 s. The isolated bench and the startup smoke boot
      quarantined (suspended), so they never saw this cost: read layout figures from a live reload. The ★ broker now
      starts inside the window too (`StarSlotPaused` does not read the window's own suspension as a pause): its 36
      activations 31-78 ms → 9-43 ms, the whole `StarSlotStart` 95-110 → 68-90 ms quiet and 221-270 → 173-220 ms
      loaded; the rest is its source probe and the registrar's per-variant bookkeeping and DEBUG lines. Measured and
      left, largest first: the script parse, 1.3-1.9 s quiet and 3.3-4.3 s loaded to the auto-execute, linear in
      code volume (about 0.18 ms per KB; dead code is about 46 KB). Of the 12.2 MB of production `.ahk`,
      `modules/` holds 2.3 MB, `ai/` 2.0 MB, `core/` 1.8 MB, `hotstrings/` 1.4 MB: 2026-12-13: measured by
      `tools/dev/bench-ahk-parse.cjs` (`/validate` without one include group, interleaved), the AI runtime (83 files,
      1.8 MB, now behind `ai/graph.ahk`) costs 300 ms quiet, a fifth of the parse; `modules/`, `ui/`, `hotstrings/` and
      `vendor/` 220-280 ms each. Design in `docs/design/windows-ai-parse-split.md`: a worker process is rejected for the
      keyboard path (synchronous Tab criterion and bridge calls); the chosen cut is an include variant without the AI
      runtime when the AI is off (`#Include *i` of a generated folder; environment variables do not expand in
      `#Include`). The catalogue now loads before the graph (`ai/catalogue.ahk`); the graph alone is 1.15 MB of code
      and 277 ms of the parse (paired median, 12 rounds). Its boundary is frozen by
      `test-ahk-ai-runtime-boundary.cjs`. The maintainer decided on 2026-12-13
      (off variant, reload on enabling, greyed submenus from a snapshot; the second compiled exe was dropped on 2026-12-14, so the release keeps one exe with the full graph). Steps 3-5 landed on
      2026-12-13 for source runs (`ai/graph_off.ahk` answers all 66 references, `ai/off_variant.ahk` writes the IA menu
      snapshot and selects the variant; the smoke's `ai-and-agent-off` fixture boots both graphs and compares their menus).
      Step 6 (the compiled AI-off exe) was built on 2026-12-13 and removed on 2026-12-14; next, step 7's live reload timing on a source run and the field run. Hotstring registration, 0.7-1.5 s (HSE, no AutoHotkey
      hotkeys): generated loaders, so no TOML parse, and the cost is spread over `HSE_Register` (« Trimming per-row
      work in the Windows hotstring registrars » and « Typed disk caches for decoded boot data » in
      `docs/memory/rejected_proposals.md`); the French circumflex section alone takes about 240 ms. The emoji and
      symbol sections (1,573 rows) register after ready at their boot rank (`HSE_DeferRegistration`), and since
      2026-12-12 the autocorrection too (maintainer decision: about a second without it after each load; table
      equality pinned by `(autocorrection-deferred)`). Live reloads on the maintainer's PC: the `hotstrings` stage
      750-1,484 ms → 359-625 ms, the autocorrection complete 1.0-1.2 s after ready, the longest slice 16.8-19.1 ms
      (it was 40-50 ms: the clock was read every 32 rows and each spec registered after ready refreshed the input
      watcher's projection; the 26 elision guards were one 130-spec item). Emoji and autocorrection together cost
      670-724 ms of slice work, against 1,775-2,493 ms for the emoji alone before. One reload of that series ended
      with an AutoHotkey 2.0.26 access violation (0xc0000005, offset 0xdbbd) while registering the Shift layer,
      before the hotstring stage: not reproduced on 6 further reloads, to watch. The reload handover, 300-500 ms from the old instance's last log line to the
      successor's first: the old OnExit 79-148 ms (keystats final ingest about 23 ms, the 14 mouse hotkeys turned
      off one by one in `HookDispatcher.Stop` about 15 ms, the WebView warm-up controller close about 18 ms, the
      exit counters about 18 ms); then AutoHotkey itself: the old process releases every global and static object
      before it destroys its window, and the successor polls that window every 20 ms then sleeps a fixed 100 ms
      before its auto-execute (230-377 ms from the old last line to the successor's auto-execute; the hotkey count
      does not change the old exit, measured). The two
      `.keylayout` parses, about 130 ms; each additional personal hotstring file, a full `TOML_ParseDocument` at
      discovery (60-120 ms for 37 KB) and about 140 ms of registration; the boot full save just after the ready
      line (`_SaveFullConfigDeferred`); the AI catalogue (deferring it means a lazy accessor for its 184 readers).
      The PC timings and the macOS field points `rerun_2026_11_02` and `main_thread_holds` are in the TODO-tests
      files. Also left from the 2026-12-04 handover: the config-transition journal check (needs the guarded file
      access owner's review); the metrics-stage wait; the reload gap (the successor boots paused and takes over at
      ready; two-writer and hook-order risks noted).
- [ ] **[RELEASE] Before publishing.** On a quiet PC with no resident driver: the whole AHK suite,
      `npm run test:ahk-tray-rows-read-as-text`, every live check including `quit-over-a-log-flush`, the JS, macOS and
      Linux suites, and a Windows field report with a driver.

## Remaining code work

### macOS

- **Ergoptia rename, macOS (maintainer decision, 2026-12-14; every identifier moved with the maintainer's
  authorisation).** Done in code: `fr.ergopti.*` bundle, signing and launchd identifiers, `Ergoptia.app`, the owned
  runtime under `/Library/Application Support/Ergopti` with its per-user `karabiner` home in the Ergopti support
  folder (runtime 16.3.0-ergopti.8), the first-start rename of a Sparkle-updated `ErgoptiPlus.app`, the copy of the
  former preferences, the one-time re-grant notice, the retirement of the former runtime in the first install's
  administrator shell, the `ErgoptiPlus.app.*` asset aliases feeding Sparkle, and the Homebrew `cask_renames.json`.
  Left: field check of the 1.1.x to 1.2.0 path on a real Mac (TODO-tests-macos.md); retire the aliases, switch the
  appcast to `Ergoptia.app.tar.xz` and drop `macos_former` once two stable releases after 1.2.0 have shipped and
  2027-02-12 has passed.

### Windows

- **Typing latency and leaked native keys (tester's field report, 2026-12-09, v1.1.3 AZERTY with the Ergopti
  emulation).** « :p » for p, often right after a window switch: the native key passed while AutoHotkey still sent
  the remapped one, the signature of a keyboard hook held past Windows' LowLevelHooksTimeout. Fixed: since v1.0.10
  every tap-hold criterion and every layout-row criterion decided a new foreground window inside its `#HotIf` (the
  process name, the installed layout, a layout switch); that decision now runs from the foreground WinEvent or a
  one-shot timer (`GameKeys_OnForeground`), and an undecided window stays emulated. Measured in an isolated driver
  booted on the maintainer's configuration: 0.12 to 0.34 ms per criterion, so the field machine's slow query was not
  reproduced here; `GameKeys.ForegroundDecide` now logs it when slow. A stall the profiler cannot see (a `#HotIf`
  criterion, a Critical section, a native call) is now caught by the keyboard hook guard's watchdog: a tick late by
  more than LowLevelHooksTimeout logs `[HotPath] Keyboard hook stall` with the culprit segment and reinstalls the hook
  at the first idle moment. Left: the tester's logs after the fix.
- **Tray submenu builds of 474 to 668 ms (maintainer's logs, 2026-12-14).** Every slow `Menu.deferred_build` of the
  day was a `navigation` build at the first open of a submenu after a rebuild. Done 2026-12-15 on the maintainer's
  configuration (startup-smoke profile): `keyboard_slots` 186 → 8 ms (an absent action parameter no longer rebuilds
  the slot catalogue) and the `personal_shortcuts` frame 215 → about 90 ms (owner and source checks reused between
  foreign calls). `shortcuts_menu` still takes about 390 ms: the frame's remaining full checks after each of its ~8
  foreign calls (deep receipts of the whole menu definition, under Critical), `key_combination_rows_left/right` and
  their render (about 160 ms), `extensions_shortcuts` (28 ms) and 54 smaller rows (about 150 ms). Left, toward no
  build over about 50 ms: make `MenuRenderer_Build` resumable per manifest row (a builder object whose `Step()`
  renders one row), prewarm the deferred submenus with it in the background after each rebuild and stop between
  rows while input is pending (GetQueueStatus), so navigation finds them built; defer the key-combination group
  like the other leaf pickers. A yield inside WM_INITMENUPOPUP itself stays excluded: it would pump the menu
  loop's own key messages from a nested loop.
- **Ergopti+ ★ key (maintainer, 2026-12-09).** Fixed: the emulated Ergopti+ typed Ergopti's j on its ★ key since
  the ★ remap was removed on 2026-11-22; its base level now comes from `ergopti_plus.keylayout` too (★ on KeyC, j on
  the ¨ key, ¨ on AltGr+Shift).
- **SendInput to 0 in the compiled script (maintainer choice, 2026-11-25: after the v1.0.10 release).** The exe
  AV surface counts 73 `SendInput` occurrences (`tools/ci/windows-exe-av-surface.json`). Rewrite the `SendInput()`
  calls as `Send()` where no other `SendMode` is active, rename the internal wrappers (`_AHK_SendInput`,
  `_TextSenderSendInput`, `SendInputFn`, `_LLM_TerminalOutputSendInput*`) and lower the ceiling to 0, in a dedicated
  pass with Windows field checks. Cosmetic for antivirus engines (the AutoHotkey runtime imports the API anyway).
- **Tests.** Source assertions left to convert to behaviour (3,672 `_Driver*` source reads in 995 files; 67 meta
  files still name `A_IsSuspended`, 56 of them outside comments; `tools/test/source-read-baseline.json` may only
  shrink). Counted over `windows/tests/**/*.ahk` as calls to
  `_DriverFuncBody`, `_DriverFuncBodyOrEmpty`, `_DriverSourceConcat`, `_DriverSourceNoComments`, `_DriverDirConcat`,
  `_DriverDirsConcat` and `_DriverFileSource`, and as `tests/meta` files containing `A_IsSuspended`. Guards that
  would send keys, paste or move the cursor when broken (text sender, inline auto-type, tap-hold, dead keys,
  `SimulateActivity`, the keep-awake start, the bridge start) need a seam first. Guarded a second time downstream,
  so a behaviour test of their own guard could not fail: the ROI half-life tick, the click handlers, the updater
  background tick, the ShellRunner pollers, the ingest tick and the click-hold key watcher (its paused branch does
  what the running one does). Owners outside the headless runner (`Ergopti_OnSuspendEnter`/`Resume`, the layout
  poll, the model browser bridge, the WPM display module that only a `WPMWidget` double stands for) stay source reads
  until they get a harness.
- **Signing follow-ups (maintainer).** The workflows and scripts are ready; only these steps are left. SignPath:
  after acceptance, set the secrets `SIGNPATH_API_TOKEN` and `WINDOWS_SIGNER_SUBJECT` and the variables
  `SIGNPATH_ORGANIZATION_ID`, `SIGNPATH_PROJECT_SLUG` and `SIGNPATH_SIGNING_POLICY_SLUG`, approve the first stable
  request, then delete `.github/ci/stable_windows_signing_exception.json` alone in a commit
  ([steps](docs/tooling/signpath-foundation-application.md)). Update assets: the key pair, the
  `UPDATE_SIGNING_KEY` secret and the public key are in place (2026-11-24); cut one `off` release and check both
  `.sig` files, then set `enforcement` to `required` alone in a commit ([steps](docs/tooling/update-signing.md)). The relay exe and the vendor binaries stay unsigned
  (a second SignPath request).
- **Older findings** ([the 2026-10-28 Windows audit](docs/audits/windows-2026-10-28/README.md)). Findings 1 to 4
  and 6 to 8 are fixed. Left: finding 5's native binaries and manifests, rebuilt in the official MSVC environment
  (the maintainer's step: the PAC source fingerprint covers the builder scripts). Item 36, the updater production
  coupling: the inactive « original23 » collector (`tools/ci/run-windows-updater-original-diagnostic-cohort.cjs`)
  needs a first trusted PowerShell host, which a PowerShell script cannot acquire for itself before it runs. It
  needs a native pre-host launcher with an approved image contract, which is a maintainer decision (which signed
  `powershell.exe` image, checked how) and a new tracked binary from the same MSVC build.

### macOS

- [ ] **Field report follow-ups (2026-11-03).** Decide from the next report which half of the 230 ms cold
      `karabiner.layout_actions` phase to reduce (`karabiner_layout_actions` in TODO-tests-macos.md; the
      regeneration itself stays synchronous, see the rejected proposals).
- [ ] **One folder name for Ergopti on the three OS.** Remove the boot migration only once the maintainer's
      machines pass the checks of the TODO-tests files
      ([handoff](docs/tooling/one-folder-name-handoff.md)).
- [ ] **Item 31, owned Karabiner runtime** ([ADR 011](static/ergopti_plus/docs/adr/011-owned-karabiner-runtime.md),
      [handoff](docs/tooling/next-release-handoff.md)). After the maintainer's WP9 pass (`owned_runtime_wp9` in
      TODO-tests-macos.md), delete the shared mode and set the three macOS `follow_up` rows of
      `_shared/core/network/data/owned_runtimes.json` to done. [BLOCKED] on that pass.

### All drivers

- **Provider flags inferred, not read.** Only provable with a live key: SambaNova's `enable_thinking: false` (off is
  its default, the docs show only `true`) and the Chutes Qwen `enable_thinking` field; a refusal is dropped and
  remembered either way.
- **108. Per-device physical bindings.** Deferred until designed: the collision, source, modifier and output joins of
  a shortcut bound to a key position on one device; `keyboard_hook.capture_position` hands only `native_code` and
  `mods`.

- [ ] **« Lancer le field report (tous les tests) » (maintainer requests, 2026-11-24).** Débogage's row just before «
      Tests » runs the driver's own field run in-app: on the three drivers the menu hands the field run session its
      field check steps in-process (`Session:submit_in_app`, shared by macOS and Linux in
      `_shared/diagnostics/engine/field_run/in_app.lua`; `SubmitInApp` in `field_run.ahk`), with no clone and no
      collector, and follows it in the shared progress window (`_shared/ui/field_report/`; hosts
      `macos/diagnostics/ui/field_check/field_report_window.lua` over `field_report_progress.lua`,
      `linux/diagnostics/ui/field_check/field_report.lua`, `FieldReportWindow` in `field_report.ahk`): each step as it
      goes, Stop cancelling the run and Close or the close box asking first, then one report
      (`_shared/diagnostics/engine/field_check/field_report.lua`), its folder in Finder, Explorer or the file manager,
      the report on the clipboard and « Create a GitHub issue » (the shared runner's `report_field_run` on macOS and
      Linux, `HealthCheck_ReportFieldRun` on Windows: the bug form with the version, OS, driver and the run's evidence
      line, the redacted report on the clipboard); a window that cannot open stops the run, whose report opens in the
      one-click dialog. The
      real windows are the « Field report progress window » lines of the three TODO-tests files. The report holds the
      verdict counts, each step with its TODO-tests field points, the steps not run here with their reason (guided: a
      person; reload, AI downloads, diagnostics, signed install: the collector), the Tests rows run separately and the
      folder of the result files to attach to an issue. An installed Mac app or Windows driver starts its session on demand on `folder.macos`
      or `folder.windows` of the shared protocol. Left:
  - **Field report window vanished, run stopped silently (maintainer's Mac, v1.1.3, 2026-12-09).** Fixed on the
    three drivers: Close or the close box during a run now asks first (one key on the focused « Fermer » button cancelled
    the run and closed the window with nothing said), continuing opens the window again at the same place, a window
    that cannot open stops the run (it never goes on unseen), each step brings the window back in front (macOS,
    except the typing steps), and a run its driver died under (reload, quit, crash) is told at the next start with
    its step, cause and partial report folder (`InApp.take_interrupted`, done file marked `reported`). Every step of
    the three drivers has a `field_report.step_title.<id>` and every literal step value a `field_check.value.*` in
    every locale (`tools/test/test-field-report-row.cjs`). The typing steps' scratch window says what it types,
    counts down and has « Passer ce test ». Windows (`field_report.ahk`, its own controller): Close, Escape and the
    close box ask while the window stays in place, a window closed otherwise opens again, each step but the input
    probes raises it, the teardown writes the shared `cause` (`FieldRun_ShutdownCause`) and the next start tells the
    run (`FieldRun_TakeInterruptedInApp`, `FieldReport_ShowInterruptedRun`); the input probe window says what it
    types and has « Passer ce test » (`skipped_by_person`). Left: `hotstring_roundtrip` failed on the maintainer's Mac while
    hotstrings worked by hand: the step now reports the keymap gate's refusal (`selftest_gate`: another window had
    the focus, no field report running, no typing step published, duplicate delivery or the keymap's check raised)
    and `field_empty` in plain words in every locale (`test_step_labels.lua`); read them from the next report before
    changing the gate.

### Linux

- [ ] **[CI] Intermittent double free at AppImage boot on ubuntu:24.04** (CI run 47882699395, job
      « Linux / Install and launch (AppImage package) », 2026-12-07; the same job passed on runs 47912132713 and
      47846037748). The boot logged « Dynamic hotstrings initialised (29 rule(s)). » then glibc aborted with
      `free(): double free detected in tcache 2`, and the harness reported « The AppImage exited before its status
      window appeared. »; the other ten images (Arch, Fedora, openSUSE, Debian, ubuntu:26.04…) passed. Just before,
      `adapters.keyboard_layout` could not enumerate the keymap (`xkbcomp -xkb "$DISPLAY"` unavailable in the
      container), so the suspects are the next boot stages after the dynamic hotstrings: the native keymap/XKB
      bindings (libxkbcommon FFI handles freed twice when the layout is unresolved) and the bundled lgi/GLib objects
      on glibc 2.39. Reproduce by looping the AppImage boot in an ubuntu:24.04 container with `MALLOC_CHECK_=3` and
      a core dump, then fix the owner that frees twice.
      Investigated 2026-12-08, not reproduced, cause not pinned. It is the only occurrence in the last 200 workflow
      runs (every « Install and launch » failure log and the Linux job logs of the last eight CI runs searched). The
      v1.1.2 AppImage, run in an ubuntu:24.04 chroot with the CI's packages, Xvfb and stalonetray, takes the CI path
      exactly (layout unresolved with « inverse-desktop-source-unavailable », since the image has `xkbcomp` but not
      `libxkbcommon-x11.so.0`; the same « Cannot enumerate » line), and 1,070 fresh-home boots there plus 40 on
      Debian 13 never aborted. A boot under valgrind memcheck had no invalid free through the tray and seven idle
      minutes, and 60 boots with an `LD_PRELOAD` quarantine (every `free` held back and re-checked) found no double
      free. What this rules out: luajit has one thread until the tray starts GTK (`pool-spawner`, `gmain`, `gdbus`
      appear afterwards), so no thread races at the abort point; the AppImage runtime is static musl and cannot print
      a glibc message; `xkb_capture.lua` frees its `identity` string once per load. What remains: a glibc process in
      that chain (luajit, `su`, `dbus-run-session`, `dbus-daemon`) frees twice on a path that depends on the run, e.g.
      a finaliser whose timing follows address-hashed table order under ASLR, or the runner's host (Docker
      overlayfs, kernel, CPU count). Do not try `MALLOC_CHECK_=3`: it needs `libc_malloc_debug.so`, which
      crashes on the first legitimate free of a libxkbcommon string. Next step: make the next occurrence name its
      process and native stack. Build a 20-line `SIGABRT` handler that prints the pid, `comm` and
      `backtrace_symbols_fd`, compile it on the runner, `LD_PRELOAD` it in `appimage-distro-check.sh`, and print the
      whole `app.log`, not its last 25 lines.

- [ ] **[FIELD] Arch Linux, KDE Plasma 6 Wayland: « rien ne marche à part le tray » (Discord report, 2026-11-25).**
      User system: Arch, Plasma 6.8.3, Frameworks 6.32, Qt 6.12, kernel 7.3.5, ThinkPad X270 (HD 520), AppImage and
      the GitHub install, stable v1.0.9. Fixed on `fix/linux-arch-core-inactive-v2`: the AppImage carries its own
      LuaJIT lgi (their `lua-lgi` is a Lua 5.4 build); a tray launch of the AppImage now runs `install/launch.sh`,
      which asks once (pkexec) to create the `input` and `uinput` groups, install the uinput udev rule and load the
      module (AppRun used to skip it); each missing part stays as a 🔴 row at the top of the tray and as a notice that
      stays up (KDE dropped the timed one). Ask the user to rerun on the next dev prerelease, in this order. (a)
      Download the new `ErgoptiPlus-x86_64.AppImage`, make it executable, quit any running Ergopti+ and launch it
      from the file manager; one administrator prompt is expected: accept it. (b) If the tray then shows « Accès au
      clavier indisponible », log out and back in (group membership applies to new sessions), then relaunch. (c)
      Check that `adn ` typed in a text editor gives `ADN`, that Réglages and Statistiques open and that the tray has
      no 🔴 row; if one remains, click it and copy its text. (d) Send the logs folder `~/.local/state/ergopti/logs/`
      as a zip (each `[diagnosis] code=` line names a problem), the output of `id`, `ls -l /dev/uinput`,
      `lsmod | grep uinput` and `ls /etc/udev/rules.d/`, and the field report: tray « Débogage » › « Lancer le field
      report (tous les tests) », then « Copier » in its window. Its files are in `$XDG_RUNTIME_DIR/ergopti/field-run/`
      (`/run/user/<uid>/…`), which logout clears: copy them first. (e) For the GitHub install on the same machine,
      `pacman -Q lua51-lgi webkit2gtk-4.1 libayatana-appindicator` must list all three packages. Unproved here: the
      pkexec prompt under KDE's polkit agent, `sg` acquiring the new groups in the same session, and KWin Wayland's
      layout read (a failure shows « Disposition clavier non lue »).
- [ ] **Linux keys never wait for the accessibility focus (maintainer decision, 2026-11-25; reverted 2026-11-26).**
      Reverted before the v1.0.10 release: a control that turns into a password field on the same object sends no
      focus event, so keys read a stale receipt and typed into it (`run_secure_focus_watch.py`, « same native object
      changes to password role »). To re-land: have the focus worker report role and state changes of the focused
      object (AT-SPI `object:state-changed` / role property events), then read the receipt again. Original item: Arch,
      KDE Plasma Wayland, Brave and Discord: every key waited the 20 ms barrier (`focus_barrier_timeout_ms`) for a
      fresh AT-SPI answer, twice per character (`Slow input.char 21.44 ms own`, `input.dispatch` about 21 ms).
      Decided: a key reads the last receipt the focus worker already sent (`watch.snapshot()`), never a barrier; the
      password-manager list, the private-window filter and the password-field latch still close it. Proof:
      `test_focus_guard_input_latency.lua` (no barrier step, no query, with a silent or slow worker; a latched password
      field stays closed). Left: on the tester's machine, type a paragraph in Brave and in Discord and check the log has
      no `Slow input.char` or `Slow input.dispatch` line of about 20 ms; then Tab into a password field and check that
      a hotstring trigger typed there does not expand. macOS and Windows have no such wait (their key paths read a
      cached field verdict).
- [ ] **[FIELD] A layout install keeps the layout manager open (maintainer decision, 2026-11-25).** Arch, KDE Plasma
      Wayland: installing Ergopti from the layout manager restarted the daemon and closed the window, and logged a
      spurious « WebKit process for 'layout_manager' terminated » ERROR. Linux now reloads the layout's hotstring
      extension, the emulation and the tray in place (`layouts/ui/layout_manager/change.lua`); macOS reloads only when
      the extension packs on disk changed. Left: (a) on the tester's machine, install then uninstall Ergopti from the
      layout manager: the window stays open with the result line, the tray follows, Ergopti's hotstrings still expand
      and the log has no « Restarting the daemon » line; (b) Windows still reloads after installing a layout with an
      extension or the emulated one (`_LayMgrWeb_After`, `windows/layouts/ui/layout_manager/init.ahk`): apply the same rule
      there (compare the packs found now with `_HotstringExtensionPacks`, reload the emulation in place), which needs
      a Windows session to run the AHK suite.
- [ ] **[CODE] Windows and macOS silent-failure findings (audit of 2026-11-25), field checks.** The code is on
      `dev`: the Windows error and diagnostics delivery without WebView2, its 🔴 keyboard core row for a failed
      `ergopti_nav_owner.dll` (`HealthCheck_FormatPlain`, uncalled, was removed), the macOS red Hotstrings dot for a
      keymap tap that cannot restart, the macOS windowless diagnostics and error delivery, and the macOS window mode
      for an unread focused element. Left: the Windows run in TODO-tests-windows.md (« Silent component failures »)
      and the macOS ones in TODO-tests-macos.md; the hook Windows removes in silence is a pending decision below.

- [ ] **[LATER] Legacy Linux updater probes.** `tools/build/add-linux-legacy-update-probes.sh` adds
      `_shared/data/locales/en.json` and an empty `_shared/lua/` to the release tarball so pre-move updaters (v1.0.9
      … v1.0.10-dev.175) admit it. Remove that step, its call, `test-linux-legacy-update-probes.cjs` and the frozen
      helpers of `tools/test/fixtures/linux-pre-move-ownership` once the first release whose updater finds a staged
      shared root by `build_stamp.txt` has been out for one full release cycle. The structure step that moves
      `linux/updater/engine/version.lua` (also required by v1.0.9) must add that probe too.

## Ergopti's own fields: emulation and hotstrings everywhere, recording fields raw (maintainer decision, 2026-11-25)

The decision is in [maintainer decisions](docs/memory/maintainer-decisions.md) (« Ergopti's own fields type like any
other »). The hotstring editor page reports only its trigger field's focus (`_shared/ui/hotstring_editor/script.js`):
Linux holds the capture gate, macOS the keymap's per-field claim (`set_recording_field`, the editor's
`publish_focus`), Windows `platform/input/recording_field.ahk` (read by the layout rows, the dead keys, the number
row and the hotstring watcher, next to the game mode gate). The Linux magic key prompt is asynchronous
(`text_prompt.ask_async`), and so is every other tray text prompt since 2026-12-09 (`text_prompt.run` and
`await` for the multi-dialog ones), so the emulation and the hotstrings type in them. Still blocking, outside the
tray: the application dashboard's category and score prompts (`metrics/ui/metrics_apps/bridge.lua`, answered inside the
flush-guarded request) and the AI agent's command dialog (`ergopti_hotstrings.lua` `ask_text`). Open:

- macOS field check: the recording claim withholds the keymap tap (hotstrings, magic key, tap emulation); confirm
  on the Mac that a Karabiner-driven layout does not remap the trigger field's keys either.

## Anti-sleep auto-clicker (maintainer request, 2026-11-25)

The decisions are in [maintainer decisions](docs/memory/maintainer-decisions.md) (« The anti-sleep mode gains an
optional auto-clicker », « Ctrl+O is the OCR capture »). Done: the screen vision service on the three OS
([docs/design/screen-vision.md](docs/design/screen-vision.md)), the shared matcher, text targets, policy, presets and
session with their corpora (replayed by the three suites), the « Anti-veille » submenu (presets as a radio group, the
switches, the click counter, the reasons), Ctrl+M running the active preset on the three OS. Done on 2026-12-07: the
library window's « Ajouter » (empty lists were sent as `{}` on macOS and Linux and the page's redraw failed, so an added
target never showed; every list is now a JSON array and every failure reaches the status line); the macOS
ScreenCaptureKit capture from macOS 14 (compiled and its matcher XCTest green on the hosted macOS 15 and 26 cells, run
47759100333); the Linux region cascade (`platform/system/region_capture.lua`: the desktop's screenshot portal first
under Wayland, each tool a logged step, Escape ends it, no tool is `capture_tool_missing`); the Linux red tray rows
for a missing tesseract or X11 capture, reported before a refusal and cleared once the part works; the first hosted
runs (the macOS launcher and its XCTest, the Windows C# assembly and its corpus replay, the AHK units, all green in run
47759100333).

What is left needs a real machine; each check is in the field file of its OS: TODO-tests-macos.md
(`keep_awake_library_add`, `keep_awake_screencapturekit`, `keep_awake_library_window`, `keep_awake_ocr_capture`,
`keep_awake_auto_click`), TODO-tests-linux.md (`keep_awake_wayland_region`, `keep_awake_component_status`, and the same
three window, Ctrl+O and auto-click points) and TODO-tests-windows.md (« Anti-sleep auto-clicker »: the PowerShell
vision worker's first live run, which no CI step runs, the window, Ctrl+O and auto-click).

## CI acceptance

Each closes on a named green hosted or native run, recorded here. Closed on 2026-12-09: the first `main` pushes after
1.0.9 (v1.0.10 to v1.1.2 released; the dev site deploys, gh-pages `dev/editeur.html`), the all-green three-OS
checkpoint (`dev` run 48154770855 on dd5cec9f19: 112 jobs, Linux updater E2E and AppImage launch included), the
Windows CI reds of 2026-12-01 (« Unit tests (core) », « Driver startup », « Native cohorts and contracts », same run)
and the AHK report-sharing tests (`report.ahk`, `configuration.ahk`, `issue_link.ahk`, in the same run's Windows units).

- [ ] **Restructure batches after v1.2.0** (maintainer, 2026-12-15; restructure plan section 6; folders named
      by their `manifest/paths.json` ids). Done on 2026-12-15: M1 (`site` into the site folder, a1e9c51538), the
      remote-contract mirrors (6000f5be26), the site public map (ecb17734d9) and M2 for `site_media`,
      `site_documents` and `site_demo` (b53168ecb2), then `site_img`, `site.cname` and `site.favicon` (2026-12-16).
      Left, each one move-folder run with its own green commit: M3: `layouts.registry` into the shared folder; the
      2026-12-15 dry run rewrites 97 files, many in the app (`kbdergop.c/.h/.rc`, so a reseal; the Linux install
      scripts; the AHK registry; the `build-windows` action); its mirror is 600 KB. `corpus` (44 MB), decided on
      2026-12-16: move it last, with no mirror in Git; the site's public map keeps every old corpus URL and the
      app and the Lab read the new folder. M4: `ergopti` (24 MB), with the 1.3 MB mirror of `ergopti.linux`, the
      folder the pasted install.sh clones. M5: split the Lab UI (`lab.ui`) out of the app. M6: the app root once
      the rename has landed (reseal in the same commit). M7: remove the empty `site_static` folder.
- [ ] **Rename drill on every root and every OS** (maintainer, 2026-12-15). `tools/ci/rename-drill.cjs` runs in
      the Common integration lot and moves only the movable roots no file spells any more (`--list` shows which).
      Done on 2026-12-16: every Markdown file and the two bundle manifests are literal holders; `site_media`,
      `site_img` and `corpus` joined `benchmarks`, `site_documents` and `site_demo` (a served root moves inside the
      folder that serves it, and the corpus URLs come from the public map); `.github/workflows/rename-drill.yml`
      moves on Linux nightly and on `dev` pushes that touch `manifest/`, `tools/maintainer/` or the drill, then
      runs the Windows gates (PowerShell native builds, AutoHotkey load gate and meta group) and the macOS gates
      (Lua meta group, launcher `swift build`) in the moved tree. Left: `ergopti` (68 literals: the release
      actions, `pyproject.toml`, the XKB Python tests that climb out of the root, `install.sh`), `layouts` (~185:
      `layout_library.json`, the codegens and tests), `site` (~444, 305 of them in
      `site-semantic-html-allowlist.json`) and the app root (~5,070); `--list` gives the current counts. Runtime
      lookups relative to a base folder (the macOS `base_dir .. "../../img/logo/"`) are invisible to the counter.
- [ ] **[RELEASE] macOS release cells.** The Ollama Go cell (cda1e10c5e) passes on the release candidate's own
      source; item 31's lane runs once its runtime build is green; item 40, the eight Karabiner
      default/recommended/switch variants, runs on a Developer ID signed build (the ad hoc signed receipt passed in
      run 42929436137).
- [ ] **[RELEASE] CodeQL Go.** CodeQL is GitHub's default setup, a repository setting: re-enable Go once the
      `native_http` Go module is published, then check that the analysis lists the root package (it imports
      `golang.org/x/sys/unix` on Linux and macOS); pin x/sys v0.37.0 there only if it does not (no `require` is added
      meanwhile, since CI runs with `GOPROXY=off`).
- [ ] **[CI] Intermittent fixtures.** Close each once it stays green over further runs; no known code is left. Both
      were green in run 48154770855, the only complete green `dev` run of 2026-12-08 (the runs before it failed or were
      cancelled): read the next ones.
  - Linux: desktop-webview's COSMIC toplevel fake, « the worker kept running after the compositor finished » (run
    45119239568): its exit wait is bounded in wall-clock time since 2026-11-24 (`tests/hardware/lib/child_exit.lua`);
  - Windows: the `config` group, including the config-transition timer custody (bound 2048,
    `test-windows-config-timer-custody-bound.cjs`) and one `run_llm_model_browser` watchdog on
    `model-browser-native-json` (43347126427, not reproduced).
- [ ] **[CI] Dev prerelease numbering after a new core.** No `v1.1.x-dev.*` tag exists yet (dev prereleases are opt-in
      through the `Dev-Prerelease: yes` trailer, the newest is v1.0.10-dev.179). The first one after a release must tag
      `v<next>-dev.1` (the counter restarts with each new core); the two macOS dev tools pick the newest tag by core
      then counter (`test-ci-release-reruns.cjs`). Close on that first tag.

## Maintainer decisions pending

None open. The answers of 2026-12-01 are in [maintainer decisions](docs/memory/maintainer-decisions.md).
Coverage and mutation gates are no longer tracked here (the maintainer handles them separately, 2026-12-01).

## Coordination: the cloud agent and the Windows agent (set up on 2026-12-01)

Two agents work on `dev` at once: the cloud agent (Linux container: Node, Lua 5.4, LuaJIT, no AutoHotkey, Swift or
PowerShell) and the Windows agent (a real Windows machine). The 2026-12-01 log and the Windows agent's review list
were closed on 2026-12-09 (history in Git: `git log -p -- TODO.md`).

**Rules for both agents**

- `dev` is linear: `git fetch origin dev && git rebase origin/dev`, never a merge commit, never a force push, never
  `main`, never a tag, never a release. The cloud agent alone publishes releases and moves `main`.
- Hosted CI does not cancel the run in progress when you push to `dev` (`cancel-in-progress` is false there), but only
  the newest waiting run survives. So push when a batch is whole, not after every commit, and read the finished run
  before you push again. « Done » means the CI run of your pushed tip is green on the three OS, not your local gates.
- Stage exact paths. Never `git add -A`: a `node_modules` link once went to `dev` that way. Commit as the maintainer,
  with no AI trailer (`tools/lint/check-commit-identity.cjs --range origin/dev..HEAD`).
- The suite ordinals collide when both agents add a test: after each rebase run
  `node tools/dev/coordinator/renumber-suite-ordinals.cjs`, keep both sides' entries in the `suite.json` files, then
  `node tools/test/test-js-feature-inventory.cjs`.
- Format before every push, with Ruff 0.15.8 (the repository pins it; a newer Ruff reformats differently):
  `python -m venv /tmp/rv && /tmp/rv/bin/pip install ruff==0.15.8`, then `PATH=/tmp/rv/bin:$PATH node tools/lint/format.cjs --write`
  and `--check`. A line of Markdown that wraps an inline code span breaks Prettier's idempotence: keep spans on one line.
- Hosted CI gates that broke this week, so check them locally: `find-false-greens` (a scan loop must assert it matched),
  `audit-translations` (no unused key), `test-config-key-literals` (read the generated constant), the shared literal
  inventory (a hand-typed constant that is a file name, a limit or an enum word belongs in `identifiers.json` or
  `constants.toml`), `test-duplicate-constant-names`, `test-no-pinned-source-reads`, the AHK gates `test-ahk-loop-capture`
  (no loop variable read in a closure: use `.Bind`) and `test-ahk-local-same-as-global`, no dynamic `%Name%` read of a
  global inside a function, and `npm run gen` (a generated file must match its source).
- Windows source seal: after a reviewed change to a sealed AHK file, reseal with
  `node tools/ci/seal-windows-updater-original-source.cjs --ref <HEAD> --write` (see its header).

## Field checks of this pass (need a real machine)

- [ ] **[macOS] Config folder** `~/.config/ergopti` and its one-time migration (only for the default path; a custom
      `ConfigDirPath` must do nothing). The Swift launcher gets only a regenerated constant (`kMacOSConfigHomeRelativePath`):
      compile it. Boot a Mac with the old folder and read the log lines and the marker
      `<support>/config-moved-to-dot-config.txt`.
- [ ] **[Linux] AppImage self-update** on a real AppImage and a real release (FUSE, `$APPIMAGE`, the new daemon reports
      its pid, rollback to `<file>.old` and `<file>.failed-<pid>`) (the Wayland screenshot portal is `keep_awake_wayland_region` in TODO-tests-linux.md);
      the display scale read (`GDK_SCALE`, `Xft.dpi`: GNOME text scaling moves `Xft.dpi`, a wrong read means a
      template that never matches, no fallback after a miss: decide whether to add one).
- [ ] **[All] Repeat/magic key text bound (256):** a long rule text typed through the macOS event tap (disabled when a
      callback overruns its deadline) and the Linux uinput burst; lower `types_max` in `analysis_model.json` if a
      driver drops input.
