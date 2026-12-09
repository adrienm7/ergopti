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
(9b1f313471, d3cee21065). Their real-machine checks are in TODO-tests-windows.md (« From the 2026-12-08 handover ») and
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
- [ ] **Config v27 misses hand-edited shapes**: retired hotstring switches stored as dotted keys under
      `[hotstrings.modules]` or `[hotstrings]`, inline tables or quoted header segments are stamped 27 without being
      moved (no driver writes them). Teach the migration ops those spellings, on all three interpreters.
- [ ] **Site former-address redirect, intermittent on WebKit** (main run 48182074123 and dev run 48154770855, both
      green on rerun): `site-structure` saw `/benchmarks` stay on `/benchmarks/` instead of `/ergopti/benchmarks`,
      and once logged eight « WebKit encountered an internal error » resource loads. Suspect: the redirect page keeps
      loading after its inline `location.replace`, SvelteKit boots and writes history (`history.replaceState`, the
      `trailingSlash: 'always'` slash), and WebKit cancels the pending navigation. Not reproduced on Windows WebKit
      with the target held back 3 s; reproduce on Linux WebKit first. Then have the console listener record
      `message.location().url`, and disable history writes once the page is leaving.
- [ ] **GitHub issues** (maintainer approval needed before posting): after v1.1.3, answer and close #114 (quit
      crash), #113 (`{clipboard}` exists; example `https://docs.google.com/spreadsheets/d/{clipboard|trim}/`, empty
      variable notice a7f3d7fbb9, macOS refused-template notice 3eb0fc590a) and #106 (already fixed). #115 is closed.
- [ ] **[PHYS-M] Mac checks not yet in TODO-tests-macos.md.** Next action: add each as a `field-point` line (with its
      `field_todo_coverage.json` entry) or run it on the Mac: reload Hammerspoon twice and confirm Karabiner is admitted
      (b387d80db6); refuse a save with Metrics ON, or toggle Metrics OFF right after a reload, and confirm keystats no
      longer logs « M.start() called while already running » (85cad81077: menu sync, scope restore and the queued boot
      start only start a stopped engine); toggle both « Dictionnaire » switches (1ce7538f19); one-shot Shift: tap the
      thumb Shift, wait 1 s, type « ab » → « Ab » (afc00662af, Karabiner's F20 carried the Fn flag); Encryptor on
      LibreSSL (the `main.scpt` recompile is field point `scpt_recompile`); MTPLX install and a model row (cf6cedf9cc);
      Debug › Tests › « Benchmark the AI runtimes » (9c8a1aeb5d, its MTP verdict); the dictionary layer (4a27909e2e).
      Older, from the v1.1.1 and dev.178 handovers: pause chord label, Debug menu order, header pill centring, swipe
      steps (« Restaurer » in Gestes once if a dev build migrated the tab slots), physical heatmap, no hammer icon in
      the menu bar, rounded Quick Look icon, Accessibility guidance naming ErgoptiPlus.app, greyed Tap-Holds submenu
      while the runtime is missing, AltGr and Shift+AltGr emulated, the update window's right margin, no « Aggregate
      cache recovery failed » or `%s` in the log.

## Resume here

Any agent can continue from this file alone. Follow [AGENTS.md](AGENTS.md) and the skills it routes; report to the
maintainer in French with Paris times, ask questions as multiple choice with the recommended option first, and record
every maintainer request here.

- **Push.** `dev` only, linear: `git fetch origin dev && git rebase origin/dev`, then
  `git push origin HEAD:refs/heads/dev`. Never force-push, never a merge commit (rebase branches, do not merge `dev`
  into them), never `main`, a tag, a release or a `Dev-Prerelease: yes` trailer. Do not touch
  `remap-runtime-v16.3.0-ergopti.6`, `vendor/remap-runtime/manifest.json` or the ci-seed tags.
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

- [ ] **Exact-count ceilings in tests (maintainer: « ces tests avec seuil magic value c'est vraiment mauvais »).**
      Replace exact operation counts and similar magic thresholds with budgets that mean something (time, order of
      magnitude, or a named single source), one ratchet at a time. Done from 2026-11-17 to 2026-11-22: the startup
      smoke names the owners of the boot's repeated work (`BOOT_WORK_OWNERS`), the Studio speed checks time the
      analysers against a reference table walk (`tools/test/lib/table-walk-speed.cjs`), row counts read their
      declaration, count ratchets compare named ledgers (`tools/test/lib/known-debt.cjs`) and the TOML cost tests
      compare two input sizes. On 2026-12-09 the antivirus surface names each key-state read by file and owner with
      its file's reason (`tools/ci/windows-exe-key-state-sites.json`, the exe gate only reports the total, formerly
      a ceiling of 58), and the Rule A literals (`shared-literal-inventory-ledger.json`, by constant name per driver
      and kind) and the Rule B folders (`structure-folder-bounds-ledger.json`, by folder) are named ledgers instead
      of nineteen and eighteen bare counts. Left, each needing a measurement or a design first:
  - The other script ceilings of `tools/ci/windows-exe-av-surface.json` (`send_input_api` 73, `powershell_mentions`
    44, `injection_wording` 11, the bundle's `send_input_api` 127 and `powershell_mentions` 10) are still bare
    counts; `ahkPatternSites` names script sites the same way, the bundle needs a per-member identity first.
  - `unit/ai/api/test_post_save_owner.ahk` still caps one API save at 400 registry deep compares for the owners
    its `_WAPO_GUARD_COMPARE_OWNERS` table does not name yet. Since 2026-11-24 the two anonymous transition guards
    (104 of the 152 compares measured 2026-11-22) are bounded by their traced unit instead,
    `ConfigTransitionGuardCompareBudget`: two per guard at its admission and first unproven check, two per guard
    and durable effect, none per journal read. Left: `check_write:ConfigMigrateBoot<ConfigSchemaCanPrepareWrite`
    (29, one per write-entry admission, `_ConfigSchemaEntryAdmitted` and `ConfigFullStateCanPersist`) and 19
    other compares, read from the `# api-save registry compares` lines of CI run 45495877427 (identical over its
    four single-save modes, doubled by the two-save ones): `check_write:ConfigMigrateBoot<Func.Prototype.Call` 1,
    `ClassifyImage<ConfigMigrateBoot` 2 per capture request and 1 per `prepare_owned` and `settle_owned`,
    `capture_*:ConfigMigrateBoot<_ConfigTransitionGuardedProductionPort` 1 (recovery) and 2 (transition),
    `prepare_owned:…<ConfigSchemaPrepareOwnedSource` 2, `settle_owned:…<ConfigSchemaSettleOwnedSource` 5 and
    `settle_owned:FinalAdmission<Func.Prototype.Call` 2. Left: count the `ConfigMigrateBoot` calls of each request
    apart from the reads, prove each owner's compares per call on a Windows run, then drop the ceiling.
  - The two Studio speed bounds (120 and 5000 table walks) rest on ratios measured with every core busy; set each
    bound to twice the highest of a quiet PC and CI. Since 2026-11-25 the JS runner echoes each passing check's
    `MEASURED (bound input):` line (`tools/test/lib/bound-measurements.cjs`), so the Shared ui lane of the next CI
    run shows both ratios; an idle 4-core Linux container measured 25.6 to 26.6 walks and 1006 to 1076 (three runs
    each). Left: read them in that lane and on the maintainer's quiet PC, then set the bounds.
  - Kept on purpose: order-of-magnitude bounds that state their reason (the Linux e2e 3000 tray rows against the
    former 103 058), loop-progress bounds a test chooses for its own loop, frozen historical references, corpus
    floors and non-vacuity floors.
- [ ] **The target's own paste can still lose to Windows' clipboard readers.** Since 7de36977ab (2026-11-22) the
      paste transport's leases (`CB_IsBusy`, the plain CAS and its authentication, the restore retry) outwait a
      reader of another process for `CB_PASTE_READER_WAIT_MS` (100 ms), a refused SendInstant publication is logged
      with the holder, and the payload carries the clipboard-history and cloud exclusion formats
      (`test_clipboard_reader_wait.ahk`); the TextSend payload (`CB_WriteTextWithReceipt`, LLM and diagnostics)
      carries them too since 2026-11-24 (`_CB_WriteTransientText`). Left: the application's own single
      `OpenClipboard` after Ctrl+V. explorer.exe, `cbdhsvc` and msrdc.exe (WSLg) still open the clipboard after
      writes, with or without the exclusion formats, and msrdc renders every delayed text format, so neither the
      formats nor a delayed-rendering receipt can prove the paste (a single open 0-140 ms after a write failed about
      1 time in 60-120), so that open stays the target application's own and no driver code can win it. The
      `gesture-transform-native-render-focus` and `wrap-native-render-focus` fixtures, which failed that way now
      and then (sends=1, Edit empty), paste through a known reader since 2026-11-25
      (`tests/fixtures/known_reader_paste_body.ahk`, A_Clipboard's retried open on the Edits' Ctrl+V); left: read
      their `known_reader_pastes=1` observation in the next Windows CI runs. macOS and Linux have no clipboard lock, so the race does not exist there; since
      2026-11-24 their paste payloads carry the clipboard-manager hints (`x-kde-passwordManagerHint` through the
      Linux multi-format owner, `test_clipboard_transient_hint.lua`; `org.nspasteboard.TransientType` and
      `ConcealedType` on macOS, `test_transient_markers.lua`), and the managers' own reading is a field check
      (`clipboard_manager_hint`).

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
      empty. Left: 1,122 texts on the site that fail on their pixels, all from the site's palette (next item).
- [ ] **[DECISION] The site's palette at 7:1 (2026-12-07).** The page's background gradient ends at
      hsl(207 100% 32%), where white reads 7.02:1 and no colour reaches 7:1, so every coloured text over that end
      fails: the gradient-filled `strong`, `em` and `.link` (`--gradient-blue`, `--gradient-purple`), the brand
      name's gradient (`.namecolor`), the header's and sub-navigation's gradient titles, the cyan call-to-action
      buttons under white text (1.0:1 to 2.8:1) and the keyboard drawings' white labels on the finger colours (4.7:1
      to 5.5:1) ([nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-what-html_codesniffer-could-not-measure-2026-12-07-paris-time)).
      Proposed: a darker end for the background (about hsl(207 100% 20%)), lighter text gradients (a luminance of
      0.57 or more, for example `#a3cfff` to `#8ff3ff`), dark ink on the cyan buttons, and black or white labels
      chosen per key colour as the typing heat map does (`readable_key_paint`); the rows in
      `site-htmlcs-baseline.json` then go to zero. A local proposal is on branch `a11y/tool-limits-plain-language`
      (6c8809725b « carry the site's palette to 7:1 », not on `dev` on 2026-12-09): the maintainer reviews it, then it
      lands after v1.1.3.

The site and the Studio pages are scanned by axe-core in CI (tools/test/browser/site-accessibility.playwright.cjs,
ratchet baseline beside it, findings in [docs/audits/accessibility/](docs/audits/accessibility/README.md)); lower the
baseline as violations go.

- [ ] **[CI] Manual audit, automated (maintainer, 2026-12-07).** The hand checks are gates since the [nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-the-hand-checks-automated-2026-12-07-paris-time):
      NVDA, VoiceOver and Orca read the site, the Studio and the 24 app windows through Guidepup in
      `.github/workflows/accessibility.yml` (headings, landmarks, Tab stops with name, role and state, live regions,
      and NVDA hears the Windows preview notice), against `tools/test/screen-reader/baseline.json`; 400 % zoom and
      320 px reflow on every page, Studio frame and app window; the Windows native windows read through UI
      Automation and MSAA (JAWS's view; JAWS cannot run in CI). Left: the first complete run of each reader on a
      hosted runner, its baseline seeded from the run's report, then its findings fixed; then only the person-only
      checks the pass lists (a reader's voice and order beyond the tree, VoiceOver and Orca on the running drivers'
      menus and previews).
- [ ] **Colour vision.** The onboarding, download window and hotstring palette review is done (fourth pass,
      [audit](docs/audits/accessibility/README.md#colour-vision-review)). The preview rows now carry a glyph per
      category beside the trigger label on the three drivers (✓ autocorrection, ✦ magic key, ✎ personal, • other;
      the maintainer's decision of 2026-11-19 in docs/memory/maintainer-decisions.md), read by the screen-reader
      notice and hidden by `hotstrings.preview_category_glyphs`. The Windows bubble is measured on its pixels
      (`test_preview_bubble_pixels.ahk`: each glyph inked, not a missing-glyph box, 7:1 on its chip; the shared chip
      grey went to 0.82 for the three drivers, [nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-the-hand-checks-automated-2026-12-07-paris-time)). Left: the macOS (hs.canvas) and Linux (cairo) bubbles,
      which a runner does not draw with the driver running; their glyph and chip colours come from the same shared
      constants.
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
      Left: the macOS menu-bar menu in the reading font on a Mac (AppKit draws it; TODO-tests-macos.md
      `tray_reading_font`), and the 468 clipped or overlapping elements of `app-windows-reading-baseline.json` and the
      2 059 of `app-windows-zoom-baseline.json` (1 926 in the two metrics dashboards) to bring down. The Studio's own strings are measured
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
      Screen-reader runs are automated (« Manual audit, automated » above). Left: their first green run.
- [ ] **Keyboard and motor.** The Studio, the 24 app WebView windows, the Windows driver's 9 native windows and,
      since 2026-11-25, the Linux driver's owned GTK dialogs (`tests/hardware/run_dialog_keyboard_walk.lua`, real
      Tab, Shift+Tab and Escape on Xvfb) are walked in CI; none traps the keyboard
      ([audit](docs/audits/accessibility/README.md#keyboard-walk-of-the-native-windows-linux-2026-11-25-paris-time)).
      Left: macOS, whose one native window of its own is the Swift update panel (the others are AppKit's and
      Hammerspoon's system dialogs): it closes with Escape as its close button does (« no choice », no download;
      `testEscapeClosesThePromptAsItsCloseButtonDoes`, proved by the macOS launcher XCTest CI cell), and its walk
      with Full Keyboard Access and its accessibility tree are an XCTest too
      (`UpdatePromptAccessibilityTests.swift`, [nineteenth pass](docs/audits/accessibility/README.md#nineteenth-pass-the-hand-checks-automated-2026-12-07-paris-time)). Left: that XCTest's first green macOS CI cell.
- [ ] **[CODE] French-only contrast rows of the site (2026-12-09).** Seeded in `site-htmlcs-baseline.fr.json` from a
      Windows run, each `.Pixels` row raised by the gap between that run and the Linux runner in English: lower
      them to the runner's counts with `--update-baseline --locale=fr` after the first CI run. The French text
      over gradients and images adds rows the English text does not have: « Des actions qui règlent de vraies
      galères. » (`/ergopti-plus/fonctionnalites`, G18, 1.19:1), the French model and provider cards of
      `/ergopti-plus/ia` (two more G17 rows), and one more G17 row each on `/ergopti-plus`,
      `/ergopti-plus/presentation` and `/accessibilite`; `/ergopti-plus/hotstrings` has fewer in French. They go
      with the palette and contrast work.
- [ ] **Cognitive.** Consistent navigation, visible labels and timed notices are gates since the nineteenth pass
      (`tools/test/lib/cognitive-checks.cjs` in the site and app window gates; 18 site controls and the app windows'
      `visible-label` rows ratcheted, to bring down); every metric and setting has its help text. Error messages: the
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

- [ ] **Layout formats, what is left (2026-11-19).** The ErgoDox model is complete (maintainer, « Complete the
      model »): 75 of the 91 files left out for its keys came in, the library holds 811 layouts
      (`docs/audits/layout-analysers/report.md` section 13, « Every ErgoDox key »). To review by the maintainer: the
      board-only codes, the Shift keys and AltGr's key read as QMK's mod-tap (`docs/design/layout-analysis.md`,
      « ErgoDox keys »; the thumb rule was settled on 2026-11-21, « The left thumb types on one key »). Since
      2026-11-25 KLAnext's VCKB and VCKB2 are in, complete on the ErgoDox: their d and l on AltGr's key read as
      its tapped character (`RightThumbOuter`, see « Maintainer decisions pending »).
- [ ] **[LATER] Layout library credits, what is left.** The credits were read on their authors' pages on 2026-11-17
      (`checked` and `evidence` in `layout_credits.json`). Still « knowledge »: QWERTY (US patent 207,559 is Sholes's,
      but its text names no letter order: read its drawings or another primary source) and KOY (neo-layout.org names
      no author, adnw.de has no page for it). The 53 « collection » credits come from KLA's « author » field, which
      can name the person who submitted the layout: check each against its author's page, first the doubtful ones
      (Klausler « Kaimakides »: deskthority's « Keyboard layouts » page names neither; CarpalxQ and QWERTY Wide Mod
      « Dave Ferree »: the CarpalxQ post, « jumpedthesynapse » 2007-07, names no author and credits Martin Krzywinski
      for « 75-85% of this layout »; Arensito, KLA's « Dave Ferree », at Håkon Hallingstad's pvv.ntnu.no page,
      which answered 502 on 2026-11-24). Neo 2 is credited from neo-layout.org's history since 2026-11-24. The
      Ergo-L family's credits were read again on 2026-11-25 (Erglace (Nuke) is Nuclear-Squid's, from ergol.org's
      Erglace page); Kazerty stays « knowledge » (Fabien Cazenave): its file names no author, and only the commit
      that added it (Nuclear-Squid/ergol #379) is his.
- [ ] **[LATER] Ergo-L family, what is left (2026-11-25).** The family is re-encoded from its upstreams by
      `tools/build/import-kalamine-layouts.cjs` (report section 13, inventory table). Left, each needing a source:
      Wismill's Erglace with the 1DK under a thumb (ergol.org names it, no file found), Hypergol (a Kanata and QMK
      configuration with combos and a magic key, no letter layout file), Adextre from its author (adextre.fr answered
      403; the library holds KLAnext's ErgoDox copy), a French Engram (none found), and x-keyboard's Brazilian,
      Swiss German, Italian, Norwegian, Portuguese and Swedish layouts (best read from xkeyboard-config once the
      Comparer lists their languages). Rerun the import when
      cmoinard/Erglace or the Ergo-L repository publishes a new version: bump the commit and SHA-256 in `LAYOUTS`.
- [ ] **[LATER] More Leipzig languages.** Google Books' French, English, German, Spanish and Italian 1-grams ship
      (`static/corpus/frequency/google_books`, pinned in `static/corpus/count_table_sources.json`). Left: Portuguese
      and Dutch (Leipzig `por_wikipedia_2021_1M` and `nld_wikipedia_2021_1M`, Google Books has no Dutch export) need
      a `layout_optimizer.language.<code>` string in the 21 locales and a library layout of the language before their
      corpus can be listed; then add each to `count_table_sources.json`, its register entry and corpus with a
      `title_key`, and run `tools/build/import-count-tables.cjs`.
- [ ] **« Ma frappe » saved read on macOS and Linux, field check (2026-11-21).** macOS and Linux now save each
      complete Studio read beside their store, in the Windows format (`_shared/metrics/data/studio_ngrams.json`,
      `snapshot`; vectors in `_shared/tests/corpus/metrics/studio_ngrams_snapshot_vectors.json`), show it at once and
      read the store on the next turn; the purge and the dashboard reset remove it. Left: the first open after a
      restart still reads the whole store on the main thread (the same SQL took 0.75 s warm and 4.5 s with a cold
      page cache on the maintainer's 1.1 GB image), now after the saved read is shown. Measure it on a large macOS
      store and on Linux (the « Ma frappe » at once checks of TODO-tests-macos.md and TODO-tests-linux.md) before
      moving the read off the main thread.
- [ ] **« Ma frappe » fresh read on Windows (2026-11-18).** The Studio now shows the saved read at once (its marker
      keys made every tab refuse it before) and its SQL projection takes 1.7 s instead of 3.8 s on the maintainer's
      1.1 GB reader image, and the read reaches the window as soon as the worker writes its stage, before the
      image save (`KLPF_PollStudioStage`). Measured in the store's own `prefetch.log` (8 Studio reads, 2026-11-17
      to 19): the save took 5.7 to 26 s (16 s in the 45 s read of 2026-11-18 20:00), now off the wait. Since
      2026-11-20 the catch-up no longer copies the image: a worker writes through a copy-on-write overlay of the
      shared file (`SQLite_OpenCopyOnWrite`), and replays only the app-days the tail changed, a whole day only when
      it touches `events_system` (`KLR_ReplayScopeBegin`). Measured on a synthetic 1.1 GB image of 595 days with
      a 53 KB tail of one app on a heavy day (3 runs, a loaded machine): the copy took 20 to 29 s, the overlay 9 to
      14 ms; the replay took 65 to 98 s for 167 rows, 30 to 35 s for that app's 75; the catch-up 94 to 140 s, now
      34 to 40 s. Left: the replay of each touched app-day, still whole (`docs/memory/windows-ahk.md`, « A refresh
      clears and replays whole affected app-days », says why less is not exact). Read the next Studio reads in the
      store's `prefetch.log` to confirm the gain on the real store.
- [ ] **Library layouts that lose their own characters, what is left (2026-11-22).** BEO is still Oxeylyzer's
      letter block, without è ê ç ù (0.99 % of Swann unsupported, with ; and ?): its `beo.dof` is the only file
      found (Oxeylyzer's forks copy it; no author page, no cmini or oxeylyzer-2 entry). Re-encode it once a fuller
      source appears, then empty `KNOWN_GAPS` of `test-layout-analysis-engine.cjs` (« library-block-own-letters »),
      which checks that every letter block types its language's letters (`docs/audits/layout-analysers/report.md`,
      « Layout library »). Not a loss: Russian JCUKEN's 80 % unsupported on a French text. Searched again on
      2026-11-25 (GitHub code search for `beo.dof`, its repositories, the web): no other source.
- [ ] **Neo-family levels on the installed and emulated layouts, what is left (2026-11-25), needs a Mac.** Built:
      every level on the Comparer's boards, the exports naming what they leave out, the editor's seven levels, and
      the drivers' emulation holding Mod3 and Mod4 on Caps Lock and AltGr on Windows and Linux, on AltGr on macOS
      (`docs/design/layout-analysis.md`, « Layout file formats »; `neo2_vectors.json`). Left, on a Mac: a generated
      Karabiner rule holding Mod3 on Caps Lock, which an event tap never sees held
      (`platform_reason.caps_lock_level_not_held_on_macos`). It changes Caps Lock for every user of the owned
      Karabiner runtime (`macos/platform/remap/generator.lua`, its leases and sentinels), so it is written and
      checked on a real Mac: the lock and its light off, a tap-hold on Caps Lock, CapsWord. The native files stay
      as they are by design: no `.keylayout` holds a custom modifier, XKB holds Mod3 and lists Mod4
      (`custom_modifier_not_in_xkb`), no lossless Neo KLC exists (50 chained dead-key states with an empty
      terminator, two DEADTRANS conflicts, four results of two UTF-16 units: probed on 2026-11-25), and the DLL
      package states its losses (`no_windows_column`). The real-machine checks are in the three TODO-tests files.
- [ ] **[RELEASE] Windows export step in native Lua.** The restricted host `windows/native/ergopti_lua_export.c`
      (pinned Lua 5.4.6, built by `tools/build/build_windows_lua_export.ps1` in package-windows) is done. Left: once a
      dev run builds « Windows / Build », commit its artifact `windows-lua-export-*` (`ergopti_lua_export.exe` and
      its `.json`) into `windows/vendor` with their `required` entries in `tools/build/windows_bundle_manifest.json`;
      then `test-windows-lua-export-identity.cjs` checks them and the Windows lane runs the byte-equality proof.

- [ ] **Layouts Wiki playground ideas, what is left (2026-11-25).** Every idea of
      `docs/audits/layout-analysers/layouts-wiki-playground.md` is built (its feature table says where), magic and
      repeat keys included since 2026-11-25 (`docs/design/magic-and-repeat-keys.md`; their field checks are under
      « Layout repeat and magic keys »), but dockable panes (not built, see the decision of 2026-11-25 there).
- [ ] **« Frappe avec les raccourcis Ergopti+ », what is left (maintainer request, 2026-11-26).** Built: the pure
      transform `_shared/ui/layout_analysis/shortcut_typing.js` (clean text to the keys typed, fewest keystrokes,
      undone misfires, `expand` giving the text back), the generated `_generated/hotstring_catalogue.js`, the
      Comparer's option beside the corpus picker with its report and per-layout magic key
      (`trigger_not_typeable`), the site reading the built-in texts, the 21 locales, and the gates
      (`npm run test:shortcut-typing`, studio-controls `plus-typing`); `docs/design/layout-analysis.md`, « Typed
      with the Ergopti+ shortcuts ». Left, in this order:
  - The app hosts' `LAYOUT_ANALYSIS_HOST.loadHotstrings()` on Windows, macOS and Linux: the sections enabled in the
    user's configuration and their personal hotstrings files, read by the loader each driver already uses. Until
    then the app window asks the user to tick the sections, as the site does.
  - Built-in corpora in the app: their texts are not shipped (the tables are), so the app refuses them as
    `corpus_text_unavailable`; ship or stream the texts, or let the host read them.
  - Word lists (`word_frequencies`) are not typed (each word would be typed alone, weighted by its count).
  - The same option in the editor's analysis panel and in the Optimiser.
  - Not modelled yet: the cascade of `cascade_max_arrows`, the collision priority tiers, the user's own end
    characters and `terminator_consume`, the dynamic hotstrings; a keystroke counted as one character, not as the
    presses of the analysed layout.
  - Run the transform off the main thread: about 1 s per 300,000 characters (Swann, every section).

## Layout analysis: best way of typing and bonuses (maintainer request, 2026-11-16)

Design: [docs/design/layout-analysis.md](docs/design/layout-analysis.md), « Ways of typing » and « Coverage and
simplicity bonuses ».

- [ ] **To review by the maintainer** (decided by the agent on 2026-11-16):
  - the choice of ways uses the default weights, not the user's, so live weight editing (`rescore`) stays exact;
  - a dead key closed by the space bar (any level) is never a context alternative: the pair metrics leave thumb keys
    out, so it hid SFBs behind an extra press (bépo typed « . » that way 6,936 times on Nemolivier);
  - `coverage_cap` 1,000 and the weights `coverage_bonus` 0.05, `simplicity` 0.03 (each bonus worth less than one
    point of SFB);
  - `char_coverage` (share of `reference_characters`, weight 0.1) is kept beside the new coverage bonus: retire it,
    or keep both;
  - simplicity rules left out as not objective: shifted sign related to its base sign, consistent layer logic, few
    mechanisms;
  - the trigram metrics of a layout with choices complete a fourth character as a Markov chain (SFS within 0.04
    points of the text’s own stream on Swann and Nemolivier).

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
- [ ] **chogalyzer's and the Layouts Wiki playground's formats, once licensed.** Built on 2026-11-25: Kawalyzer's
      « Clever Keys » file read into a magic table (GPL-3.0 `nbodinripert/kawalyzer`; `fromKawalyzerRules`) and the
      key panel's repeat and magic keys with their table of rules (`docs/design/magic-and-repeat-keys.md`,
      « Importers », « Key panel »). Left: chogalyzer (`Lenchog/chogalyzer`) and the playground publish no licence
      (checked on 2026-11-25), so their formats are not read; ask their authors, or wait for a licence.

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

- [ ] **[CODE] Parity audit continuation.** Take one bounded module at a time across Windows, macOS, Linux and shared;
      do not restart a finished campaign without source drift or a new hypothesis. The
      [2026-11-19 census](docs/audits/platform-parity/2026-11-19-census/report.md) (`b90ad8de`: 190 areas, 108
      drifted, 69 never campaigned; 316 units, 99 never campaigned) ranks what is left. Its nine proposed campaigns
      and the timing engines are taken, each report under
      [docs/audits/platform-parity/](docs/audits/platform-parity/) naming its fixes and proof: secure-field
      detection, logger engines, managed Ollama runtime, tray adapters, update and download windows, pickers and
      prompts, metrics views, small native units, layout tool pages (the census report's ninth section) and timing
      engines. Every finding they opened is fixed or decided (`docs/memory/maintainer-decisions.md`). Left:
  - SFC-06 (Credential Manager inside `explorer.exe`): field path only, no fix possible by process name;
  - the Linux note's folder and dated choice (`platform_reason.take_note_settings_are_windows`, `not_yet`);
  - OLL-06, one Ollama readiness bound once the cold start is measured on a quiet PC (field checks); the unpacked
    sizes of `ollama_release.json` are provisional (three times the archive): run
    `node tools/build/pin-ollama-release.cjs --archives <folder> --write` in CI on the five pinned archives and
    commit its values, then keep its `--check` in the job that downloads them;
  - boot profilers, phase stats and perf counters, taken on 2026-11-24
    ([report](docs/audits/platform-parity/2026-11-24-boot-profilers/report.md)): BPF-01 (the Linux boot total,
    budget and snapshot count the load phase, spawn to ready as on Windows), BPF-02 and BPF-03 (macOS names a stage
    left open and writes one boot summary), BPF-04 on macOS (a second `begin()` or `complete()` raises, as on Linux)
    and BPF-05 (Windows logs the boot's process CPU) fixed, and BPF-04 on Windows since 2026-11-25 (a second
    `BootProfile_Begin()` or a second recorded completion throws, `test_boot_profiler_single_owner.ahk`, first verified by the next Windows CI run).
    Left: the Swift logger retention replay runs in macOS CI only;
  - the census's re-campaigns for drift: `shared/layouts` (with S29), `shared/core`, `shared/ui/layout_editor` and
    the `ai` areas, then the remaining never-campaigned units of its table in rank order. Taken on 2026-11-25:
    `macos/core/text` and `linux/core/text` ([report](docs/audits/platform-parity/2026-11-25-core-text/report.md),
    TXT-01 fixed: every Linux TOML file parse is counted as `toml.parse`); left from it: compare the catalogue
    override writes of macOS and Linux on one hand-edited `config.toml`. Also taken on 2026-11-25: the application
    launch adapters ([report](docs/audits/platform-parity/2026-11-25-app-launchers/report.md), LCH-01 fixed: macOS
    logs every launch by program name only, as Windows), the permission guidance
    ([report](docs/audits/platform-parity/2026-11-25-permission-guidance/report.md), PRM-01 fixed: Enter answers
    the macOS permission dialog once, with the focused button) and the menu engine bindings with the macOS reload
    hold ([report](docs/audits/platform-parity/2026-11-25-menu-engine/report.md), no drift; the developer-run
    reload under an open window is under « Maintainer decisions pending »). Next in rank order:
    `macos/clipboard`, `linux/hotstrings/adapters` and `linux/ui/user_action_editor.lua` once today's hotstring and
    action work has landed, then `linux/platform`.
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
      tray » in `docs/memory/maintainer-decisions.md`). Measured and left, largest first: the script parse, linear in
      code volume (about 0.18 ms per KB, 11.9 MB over 577 files; dead code is about 46 KB, so only a smaller include
      graph or a worker helps); hotstring registration, about 0.5 ms per cached row with its case variants and no
      single hotspot (« Trimming per-row work in the Windows hotstring registrars » in
      `docs/memory/rejected_proposals.md`); the two `.keylayout` parses, about 130 ms, interpreter cost per tag and
      attribute; each additional personal hotstring file, a full `TOML_ParseDocument` at discovery (60-120 ms for
      37 KB, kept for the menu's metadata questions) and about 140 ms of registration; the boot full save just after
      the ready line (`_SaveFullConfigDeferred`, about 990 Mcycles, measured once); the AI catalogue (deferring it
      means a lazy accessor for its 184 readers). The PC timings and the macOS field points `rerun_2026_11_02` and
      `main_thread_holds` are in the TODO-tests files. Also left from the 2026-12-04 handover: the config-transition
      journal check, about 1.2 s per reload (needs the guarded file access owner's review); the metrics-stage wait
      (its step timing is logged since 77d72ec9de: read the maintainer's next boot log); the reload gap (the successor
      boots paused and takes over at ready; two-writer and hook-order risks noted).
- [ ] **[RELEASE] Before publishing.** On a quiet PC with no resident driver: the whole AHK suite,
      `npm run test:ahk-tray-rows-read-as-text`, every live check including `quit-over-a-log-flush`, the JS, macOS and
      Linux suites, and a Windows field report with a driver.

## Remaining code work

### Windows

- **SendInput to 0 in the compiled script (maintainer choice, 2026-11-25: after the v1.0.10 release).** The exe
  AV surface counts 73 `SendInput` occurrences (`tools/ci/windows-exe-av-surface.json`). Rewrite the `SendInput()`
  calls as `Send()` where no other `SendMode` is active, rename the internal wrappers (`_AHK_SendInput`,
  `_TextSenderSendInput`, `SendInputFn`, `_LLM_TerminalOutputSendInput*`) and lower the ceiling to 0, in a dedicated
  pass with Windows field checks. Cosmetic for antivirus engines (the AutoHotkey runtime imports the API anyway).
- **Tests.** Source assertions left to convert to behaviour (3,765 `_Driver*` source reads in 984 files; 68 meta
  files still name `A_IsSuspended`, 56 of them outside comments). Counted over `windows/tests/**/*.ahk` as calls to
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

- [ ] **[CODE] Live tray commands, the rest** (2026-12-04 branch `perf/menu-live-apply-*`; the keyboard slots, tap
      keys, key combinations, gesture slots and script chords apply live since 15a4518d0b..23bc9869aa; the rest not
      re-checked since). Convert the remaining reloading commands: restore/clear scope rows of the other categories
      through `ConfigScopeCommitLive`, feature and category switches, tap-hold commands, new Win and physical slots;
      keep reloads only for language, paths, factory reset, restore from backup and updater channel.
- [ ] **User workflows, what is left (maintainer request, 2026-11-25; branch `feat/user-workflows`).** On macOS and
      Linux the model, runner, `run_workflow` action and editor window are built
      ([data README](static/ergopti_plus/_shared/shortcuts/data/workflows/README.md)). Left, in this order:
  - Hotstring → action with the « effacer le déclencheur » option is built on the three drivers (reader,
    matcher, editor host and personal writer on Windows); left, a field check on a real Windows desktop of an
    entry that runs a workflow and of one that keeps its trigger.
  - Windows: the model, runner, `run_workflow`, the window and its Shortcuts row are ported
    (`windows/modules/shortcuts/workflows/`, `tests/unit/modules/shortcuts/workflows/`) and run first on the
    Windows CI; left, a field check of every step kind, Escape and the window on a real Windows desktop.
  - Screen steps on Windows run on `ScreenVision*` through `modules/shortcuts/workflows/screen.ahk`; left, a
    field check of wait_for, click_target, capture, ocr and « visible » on a real Windows desktop.
- [ ] **Structure plan, phase 2** ([plan](docs/design/structure-plan.md), resume point
      [docs/plans/structure-migration-resume.md](docs/plans/structure-migration-resume.md)). S01 to S26 are on dev.
      Left: S27 (install) to S38, one step per commit with `tools/audit/structure/run-phase2.cjs`, two or three per
      push after a CI proof.
      Paths that describe a published artifact (a prior release's payload, a historical pin) keep their old spelling.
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
      goes, Stop and the close box cancelling the run, then one report
      (`_shared/diagnostics/engine/field_check/field_report.lua`), its folder in Finder, Explorer or the file manager,
      the report on the clipboard and « Create a GitHub issue » (the shared runner's `report_field_run` on macOS and
      Linux, `HealthCheck_ReportFieldRun` on Windows: the bug form with the version, OS, driver and the run's evidence
      line, the redacted report on the clipboard); without a window the report opens in the one-click dialog. The
      real windows are the « Field report progress window » lines of the three TODO-tests files. The report holds the
      verdict counts, each step with its TODO-tests field points, the steps not run here with their reason (guided: a
      person; reload, AI downloads, diagnostics, signed install: the collector), the Tests rows run separately and the
      folder of the result files to attach to an issue. An installed Mac app or Windows driver starts its session on demand on `folder.macos`
      or `folder.windows` of the shared protocol. Left:
  - **Field report window vanished, run stopped silently (maintainer's Mac, v1.1.3, 2026-12-09).** Fixed on macOS
    and Linux: Close or the close box during a run now asks first (one key on the focused « Fermer » button cancelled
    the run and closed the window with nothing said), continuing opens the window again at the same place, a window
    that cannot open stops the run (it never goes on unseen), each step brings the window back in front (macOS,
    except the typing steps), and a run its driver died under (reload, quit, crash) is told at the next start with
    its step, cause and partial report folder (`InApp.take_interrupted`, done file marked `reported`). Every step of
    the three drivers has a `field_report.step_title.<id>` and every literal step value a `field_check.value.*` in
    every locale (`tools/test/test-field-report-row.cjs`). The typing steps' scratch window says what it types,
    counts down and has « Passer ce test ». Left: Windows shows the step titles but still cancels on Close without
    asking and has no next-start notice (AutoHotkey host `field_report.ahk`, its own controller; not done here
    because the AHK suite could not run in this pass); `hotstring_roundtrip` failed on the maintainer's Mac while
    hotstrings worked by hand: the step now reports the keymap gate's refusal (`selftest_gate`) and `field_empty`,
    read them from the next report before changing the gate.
  - **Field points still without an automatic driver step.** Linux: done. The collector's four probe steps are now
    the daemon's field run step `field_setup` (check `setup`, `linux/diagnostics/engine/field_check/setup_check.lua`:
    `/dev/uinput` writable, an evdev node readable, the systemd user unit enabled, a polkit agent running, the
    compositor focus source ready), so the in-app run and the collector both decide `physical_acceptance` and
    `wayland_focus` by it. Windows: `TODO-tests-windows.md`
    carries no `field-point` ids and no `field_todo_coverage.json`, so its report would name steps only. macOS: every
    literal step has its `field_check.step.*` label; the ids built at run time (`host_<name>`, `server_<id>`,
    `tap_<name>`, `idle_timer_<n>`, `memory_region_<n>`, `menu_slowest_<n>`, `app_crash_<process>`) keep their code,
    whose suffix names the subject.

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
      extension, the emulation and the tray in place (`ui/layout_manager/layout_change.lua`); macOS reloads only when
      the extension packs on disk changed. Left: (a) on the tester's machine, install then uninstall Ergopti from the
      layout manager: the window stays open with the result line, the tray follows, Ergopti's hotstrings still expand
      and the log has no « Restarting the daemon » line; (b) Windows still reloads after installing a layout with an
      extension or the emulated one (`_LayMgrWeb_After`, `windows/ui/layout_manager/init.ahk`): apply the same rule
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
      `linux/infra/version.lua` (also required by v1.0.9) must add that probe too.

## Ergopti's own fields: emulation and hotstrings everywhere, recording fields raw (maintainer decision, 2026-11-25)

The decision is in [maintainer decisions](docs/memory/maintainer-decisions.md) (« Ergopti's own fields type like any
other »). The hotstring editor page reports only its trigger field's focus (`_shared/ui/hotstring_editor/script.js`):
Linux holds the capture gate, macOS the keymap's per-field claim (`set_recording_field`, the editor's
`publish_focus`), Windows `platform/input/recording_field.ahk` (read by the layout rows, the dead keys, the number
row and the hotstring watcher, next to the game mode gate). The Linux magic key prompt is asynchronous
(`text_prompt.ask_async`), so the emulation and the hotstrings type in it. Open:

- Linux: the other tray prompts still use the blocking `text_prompt.ask` under `core/ui/ui/modal.lua` (the delay,
  idle reset, Backspace undo window, word expander delimiter, gesture action parameter, application exclusion,
  user code delay and AI prompts); move each to `ask_async` with its continuation.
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
