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
CodeQL alerts #178 to #181 are fixed on `dev` (2026-12-16: the Python test TLS servers refuse TLS 1.0 and 1.1, regexes
take literals through `escapeRegExp`, the dev banner check strips through `html-strip.cjs`); #177 (relay hop SOCKS
method, RFC 1928) is dismissed as a false positive with its reason. CodeQL Go (default setup) analyses the
`native_http` root package and resolves `golang.org/x/sys/unix`: no pin is needed.
The 2026-12-16 release broke three times on lanes only `main` runs: every other ref now runs a « Mutation rehearsal »
lot (`tools/ci/mutation-rehearsal.cjs`) and the macOS release launch observer's unit tests on every build.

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

## Remap engine install loop (field report 2026-12-18, v1.2.1-dev.2, maintainer's Mac)

Fixed on `dev` (2026-12-18): the reload every ~40 s after a capture refused before any session (the activation rule
counted the admission as a spent capture), the restart after every install (it now admits in place), the install
offered again at every launch (an attempt journal explains the last attempt with the log path and stops offering
after 3), the empty log area of the install window (live step log), the fs_dir ERROR on a RemapRuntime folder not
downloaded yet, the boot budget counting the Accessibility wait, start at login refused after an in-place update
(`SMAppService` `.notFound`), and the managed HTTP worker killed by its own watchdog before naming its stage.

- [ ] **Which stage takes the managed HTTP budget on the maintainer's Mac:** the next failed update check logs the
      route and proxy-fallback stage tokens (`managed_http_worker.lua` stage trail); fix that stage (proxy
      auto-discovery is the likeliest, unconfirmed).
- [ ] **Why the runtime 1.2.0 left fails the capture's identity proof (`failed proof: runtime`):** admission passed
      (files and jobs present), so the tree under `/Library/Application Support/Ergoptia/Runtime` is stale or partial.
      Since 2026-12-20 the driver names the node itself: on the first « runtime » refusal of a launch it logs every
      node that breaks the custody rules (owner, group or other write, ACL, link, hard links;
      `keyboard/adapters/runtime/custody_diagnostic.lua`), and the field report's `runtime_custody` step says
      `clean` or `broken_<n>`. Left: read that log line in the next field report and fix the cause it names.
- [ ] **Show the owner's admission in the install step log:** the log ends at the install's outcome; the in-place
      admission that follows (or the driver approval it waits for) is only in the menu bar and the Tap-Holds title.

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
  Before each push: `node tools/test/verify-change.cjs --range=origin/dev..HEAD` (the `pre-push` hook runs it and
  refuses a red; `VERIFY_CHANGE_MAINTAINER_SKIP=1` is the maintainer's escape only).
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

## Offline update checks and the install prompt (maintainer reports, 2026-12-18)

Reported: with the Internet cut, « Rechercher les mises à jour » showed an error although no part of the app had failed.
The two cases had to be told apart. Second report: after choosing to install, a second prompt still asked « Installer
et relancer » or « Installer à la fermeture ».

Done on the three OS: a failed check is now `offline` (a calm notice, no Report, no log line, nothing in the errors
file), `unavailable` (HTTP 5xx, rate limit, timeout: try later) or `error` (the previous path). The network causes
carry their kind in `_shared/core/network/data/managed_network.json` (new causes `unreachable` and `timeout`), read
by `check_result.classify_failure` and `UpdateCheck_ClassifyFailure`. The Sparkle driver installs and relaunches
once the user chose Install, with no ready-to-install prompt. Windows and Linux had no second prompt. Field checks:
`offline_update_check` (three TODO-tests files), `install_without_reprompt` (macOS). Left:

- [ ] **The Versions window does not name an offline PC.** Its pages (`_shared/updater/engine/release_sources.lua`,
      `windows/updater/ui/changelog/init.ahk`) already show an in-page network sentence without Report. But
      `release_sources` logs WARNING « Release sources exhausted » for an offline PC, and the macOS and Linux
      transports drop the receipt. Pass the receipt to `release_sources` and pick `changelog_window.error_network`
      at INFO when its kind is offline.
- [ ] **The macOS background check cannot classify its failure.** It runs over `hs.http`, which gives no native
      receipt, and logs WARNING « Background check failed » offline. Move it to the launcher worker
      (`managed_http_worker`), as the manual check does, then log offline at INFO.
- [ ] **Other network features still log offline as an error:** the LLM model downloads and API tests (Windows
      `ai/ui/menu/api_entries.ahk`, Linux `ai/engine/remote`), the layout catalogue update (`installed_update_manager`)
      and the Ollama install. They show the managed-network page, which now names `unreachable` and `timeout`. Make
      them pick their surface from the cause's kind.
- [ ] **Sparkle still asks « Installer / Plus tard » after the update window's « Mettre à jour ».** Every Sparkle
      check starts from a URL command, and the router refuses an `install` command on purpose
      (`UpdaterCommandRouterTests`): another process could otherwise install without the user. Skipping that offer
      needs a consent token the launcher can verify (for example a nonce Lua gets from the launcher), not a new URL
      verb. Decided by the agent on 2026-12-18, to review by the maintainer.

## Requests of 2026-12-21 (cloud session, Windows 11 field tests; resume here)

The maintainer's requests of 2026-12-21 and their state. Each branch starts from integration commit 92ce9eaa6f. The
cloud session lands finished branches on `dev`. When a branch named here exists on `origin`, rebase it on `dev` and
land it; otherwise redo the item from this description.

- **Release:** « fix tous les rouges de la CI et publie une release sur main ». Steps:
  1. Push the integration (92ce9eaa6f: CI fixes, restructure-app, Linux resolver, Ergotype, keyviz everywhere) to
     `dev`.
  2. Fix every red of the `dev` CI.
  3. Fast-forward `main` to `dev` (`ci-release.yml` publishes only when every lane is green).
- **Ergotype** (landed in the integration): focus in the typing field on open, keyviz keyboard, aligned options row,
  Ergopti+ hotstrings and ★ accepted.
- **Every keyboard display uses keyviz**, the Lab included (landed). The gate is
  `tools/test/test-keyboards-use-keyviz.cjs`.
- **Lab custom layout** (`ergopti_custom.toml`) missing from « Disposition à émuler ». Branch
  `fix-custom-layout-emulation`.
- **Copilot key.**
  - Branch `feat-copilot-key-remap`.
  - Its Tap-Holds row goes right after « Ctrl droite ».
  - AHK remaps it at a low level. The key sends LWin+LShift+F23, with F23 at scan code 0x06E.
  - Report by clem3109: the right-hand tap-holds need a tap action on Ctrl droite, and AltGr hold needs Maj.
- **Personal shortcuts.** Branch `feat-personal-shortcuts-submenu`.
  - « Raccourcis personnels › » becomes a submenu in the same group as « Combinaisons de touches › » and
    « Raccourcis de gestion du script › », with no separator.
  - « ↳ Éditer le fichier… » becomes a child row under it.
  - Counts of enabled items in parentheses on:
    - Raccourcis Alt, Ctrl, Ctrl+Maj and Win;
    - Raccourcis personnels;
    - ↳ Symboles encadrant la sélection;
    - Combinaisons de touches;
    - Raccourcis de gestion du script.
- **Gestures menu.** Branch `fix-gesture-sync-label`, done, not landed.
  - « Synchronisation des gestes système » (no « du »), in 21 locales.
  - « Réglages des gestes système… ».
  - An info dialog « Ergoptia — Informations sur les gestes Windows » with paragraphs and bullets. Its buttons are
    automatic setup (registry) and the manual tutorial.
- **Hotstrings « Restaurer les valeurs conseillées »** leaves Autocorrection and Hotstrings dynamiques unticked.
  Branch `fix-hotstrings-restore-recommended`.
- **Metrics label** « Ignorer des applications… ». Branch `fix-metrics-ignore-apps-label`, done, not landed.
- **Hide AutoHotkey and Hammerspoon** from every user-visible text (toasts, windows): everything reads Ergoptia.
  Branch `fix-hide-runtime-names`.
- **Field report.** Branch `feat-field-report-aggregate`.
  - One aggregated file per run (`report.json` plus a readable version).
  - « Copier le rapport » copies everything; « Afficher dans l'Explorateur » selects that file.
  - The window shows each failed step's reason.
  - His run failed step 1 (startup time) and step 2 (network: PAC, proxy, download). Diagnose these from the new
    report.
- **macOS menu shortcut hints** (« AltGr + Entrée »…) right-aligned like Windows, not a few spaces after the label.
  Branch `fix-macos-menu-shortcut-align`.
- **Windows tray menu style.** Branch `feat-windows-menu-style`; the maintainer chose the native polish.
  - Win11 rounded corners (DWM ROUNDSMALL on `#32768`) and a thin border.
  - Dark mode that follows Windows (uxtheme 135/136), and dark owner-draw rows.
  - Windows 10 keeps square corners, with the reason logged.
  - The menu is square even with the default reading font: find the real cause.
- **Menu builds, hook stall, log export** (his error log of 15:32 Paris). Branch `fix-menu-stall-logexport`.
  - Slow `Menu.deferred_build`: hotstrings 160 ms, llm 84 ms, layout 58 ms, locales.
  - A keyboard hook stall of 553-653 ms blamed on native menu navigation.
  - `[LogExport] today's log could not be flushed before it is read`.
- **Follow-ups found on 2026-12-21:**
  - The Lab's home library lists only bundled layouts, not saved ones. Only « Ouvrir… » reaches a saved file.
  - Windows « Personnels » hotstrings row still ticks by "every section on", not by the family rule.
  - Decision needed: recommend the three date families (`date`, `date_fr`, `date_long_fr`) on, so that
    « Hotstrings dynamiques » reads ticked after a restore.
  - The slow `Menu.deferred_build` of the AI and layout submenus has no known cause yet. The Windows log
    lines `Deferred submenu '<list>' probe:` name the slowest parts.
- **Runtime names still visible to users (left by `fix-hide-runtime-names`):**
  - macOS launcher error dialogs (Swift `fail()`, `EmbeddedFatalReport`) still say Hammerspoon or ErgoptiPlus.
    They need a Swift rebuild.
  - The macOS embedded bundle and binary are still named Hammerspoon.app in Activity Monitor and in the
    permission lists.
  - The macOS console title and About credits still name Hammerspoon.
  - The login shortcut's description is « Ergopti login startup ».
  - The site's Compare and Platforms pages still name AutoHotkey and Hammerspoon. The maintainer decides
    whether they stay.
- **Shortcut menu follow-ups (from `feat-personal-shortcuts-submenu`):**
  - The personal shortcuts template (`windows/menu/ui/builder/actions.ahk`) shows
    `RegisterPersonalFeature("lock_screen", true, …)`. That reads as « on by default », but every personal
    part starts off.
  - More submenus could show a count: CapsWord auto-off, Anti-veille, the per-extension submenus and each
    wrap-symbol family.
- **Metrics vault, ledger parity, backup:** deferred, see the section below.

## Metrics vault, ledger parity and backup (maintainer decisions, 2026-12-21; deferred for quota)

Research of 2026-12-21. Nothing is implemented. The maintainer chose all three items and deferred them.

- **Ledger row parity first.** The typing ledger (`by_device/<id>/data.sql`) is written differently on each OS.
  The maintainer requires total parity, and says it should already hold.
  - Windows writes a row every 200 ms (`hook_flush_period_ms`): about 400 bytes a keystroke, 10 GB a year at
    100k keys a day.
  - macOS cuts rows on Enter, Tab, Esc or navigation, but writes about 95 bytes of meta per key. `r` and `d` repeat
    the char and the delay, and false booleans are written.
  - Linux cuts rows on the 5 s tick.
  - The fix: define one segmentation rule and one compact meta schema in `packages/services/metrics`, used by all
    three drivers. Readers keep reading old rows as an explicit format version.
  - Add a cross-driver parity test and a bytes-per-keystroke bound.
  - Update the sizes in `keystats_spec.md`; its "5-10 MB/month, Git-friendly" claim is obsolete.
- **Always-on encryption vault** (option « Coffre + code »), replacing `features.metrics.encrypt`. Today's key is
  derived from the machine id, so it does not protect a stolen disk and is lost on a reinstall.
  - Keys: one random folder key wrapped by a recovery code shown once, plus a random key per device. Both are held
    in the OS secure store: DPAPI, Keychain, secret-tool.
  - Envelope: a v2 envelope with a key id and an HMAC.
  - Menu: « Afficher un nouveau code de secours… », « Transférer mes statistiques vers un nouvel ordinateur… »
    (compressed, then encrypted) and « Importer… ».
  - Word candidates and hotstring history are encrypted too, and still collected.
  - Migration: a v1 or plaintext → v2 migration. macOS must also rewrite its `data.sql`.
  - macOS needs native AES in the launcher, in place of one `openssl` process per value with the key in argv.
  - Effort: about 5 to 8 weeks.
- **Backup:** « Garder une copie de mes statistiques dans… », pointing at a synced folder (OneDrive, iCloud,
  Dropbox). Today, metrics are excluded from every backup.

## Open since the 2026-11-17 pass

- [ ] **Re-record the Real scene clips after a visible UI change (maintainer decision, 2026-12-20).** The promotional
      film's Real scene plays committed recordings (`apps/video/catalog/common/real/`), so a release film keeps the
      older UI until they are captured again: run `npm run capture:screen` in `apps/video` on Windows with the
      installed driver after any visible change of the Notepad tooltip, the prediction or the hotstring expansion.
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

Every automated part is a gate at zero since the [twenty-seventh
pass](docs/audits/accessibility/README.md#twenty-seventh-pass-every-baseline-at-zero-2026-12-16-paris-time): axe-core
(A to AAA), HTML_CodeSniffer's AAA, the 44 px targets, reading, zoom, reflow, plain language, cognitive checks and the
keyboard walks hold empty baselines on the site, the Studio and the app windows; NVDA, Orca and VoiceOver walk them in
`.github/workflows/accessibility.yml` against `tools/test/screen-reader/baseline.json`. A new finding fails CI. What
only a person can check is in the TODO-tests files (`accessibility_voiceover`, `tray_reading_font`, `screen_readers`,
the Orca rows of TODO-tests-linux.md).

- [ ] **Japanese and Chinese plain language, a native speaker's read.** The Studio catalogue is measured in units
      calibrated on the English (`npm run test:studio-plain-language`, [eighteenth
      pass](docs/audits/accessibility/README.md#eighteenth-pass-japanese-and-chinese-plain-language-2026-12-07-paris-time));
      a count cannot tell whether the rewritten sentences read naturally. Left: a native speaker's read of the
      Japanese and Chinese catalogue as a whole.
- [ ] **Where a tray setting shows its help.** Each of the 17 tray settings that needed a help text now says its
      effect in its own label in the 21 locales (`docs/audits/accessibility/tray-settings-help-review.json`,
      `npm run test:menu-settings-help-review`). Left: the maintainer's review of that choice.

## Keyboard display from a .keylayout (maintainer request, 2026-12-17)

The site's keyboard drawings read a hand-kept JSON that copies the layout badly (dead keys typed by hand, levels
missing, no diaeresis on AltGr). Start again: the only input that fills a keyboard is a `.keylayout`.

Done: `@ergopti/keyviz` (`packages/layout/keyviz`, an npm workspace, not published) reads any `.keylayout`, draws it on
fifteen geometries as an accessible SVG with a table view, and the site's keyboards use it; the hand-kept
`static/layouts/visualisation` JSON, its display patch and its codegen are retired. Left:

- [ ] **The Lab and the app WebViews on `@ergopti/keyviz`.** Serve the package to the shared web UI (a public
      entry for `packages/layout/keyviz/src`) and ship it in the app bundles, then draw the Lab's and the WebViews'
      keyboards with it; until then only the site uses it.
- [ ] **The « Virgule » and « Suffixes (À) » layers of the plus variant.** The retired display patch typed their
      contents by hand; read them from the hotstring catalogue (`suffixes_a_chaining`, the magic key rolls) and add
      them back to the layer select as overlays.
- [ ] **Tap-hold legends from their data.** `apps/site/src/web/lib/keyboard/siteKeyboard.js` lists the plus variant's
      tap-hold keys; derive them from `_shared/tap_hold/data/defaults.toml`.
- [ ] **The AZERTY home row** of `distance_doigts_touches.svelte` is drawn by keyviz from the eight letters the page
      gives (`KeyvizIllustration.svelte`): no AZERTY `.keylayout` ships. Vendor a licensed one (the AZERTY of
      xkeyboard-config converted, or another) and read the letters from it.
- [ ] **Fold `@ergopti/hotstrings-web` into the hotstrings module** (decided 2026-12-19, restructure plan section 9.2):
      once the package publish CI and changesets exist, `packages/features/hotstrings-web` becomes the `src/web/` part
      of `packages/features/hotstrings`, which since 2026-12-20 holds the shared engine, its vectors and the
      catalogue (`@ergopti/hotstrings-catalog`). Its vectors keep their `*_vectors.json` names until the drivers read
      them as `tests/common/unit/*.cases.json` instead of through the mount.
- [ ] **Older Ergopti versions (2.1, 2.0, 1.1) have no plus `.keylayout`:** their plus view is the standard layout
      with the plus tap-hold keys.
- [ ] **Every top-level module importable by other projects (maintainer wish, 2026-12-17).** Each part becomes an
      `@ergopti/<part>` scoped package of the npm workspace (`npm install @ergopti/keyviz` installs only that
      part), with its own `package.json` (`exports`, `files`, version), README, LICENSE and tests, and no import of
      repository internals. Python parts offer the same split as pip extras (`pip install ergopti[keyviz]`).
      Next candidates: `packages/features/hotstrings-web` (already `@ergopti/hotstrings-web`, not yet a
      workspace), the layout parsers of the Lab, the corpus.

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
([layout-source-format.md](packages/layout/format/schema/layout-source-format.md),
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
      2026-12-16, maintainer's configuration in the startup-smoke profile (loaded PC, 1 warm-up + 3 boots): process
      start to auto-execute 4.3-5.9 s (the parse), then pre-logger 1.0 s without the smoke's 650 ms pump (the
      configuration chain about 780 ms of CPU: schema source 156, migration 141, snapshot 109, the tray icon reveal 110
      and the menu manifest's first decode 140), then the stages 2.4 s (layout 840, hotstrings 700-1,400, tray 250-330, configuration 230,
      metrics 110-220). Fixed: the layer vocabulary was parsed twice at every boot with a layers.toml (18 ms). The
      maintainer's boot also re-parses three texts no smoke fixture produces, so `BOOT_WORK_OWNERS` never judged them:
      `_HotstringsOverrideReadDocument<_ParseOverrides`, `_TapHold_ParseFileInto<LoadTapHoldToml`,
      `TOML_ParseDocumentShared<ConfigTomlSourceDocument` (small files, a few ms each); next, a fixture with those files.
- [ ] **[RELEASE] Before publishing.** On a quiet PC with no resident driver: the whole AHK suite,
      `npm run test:ahk-tray-rows-read-as-text`, every live check including `quit-over-a-log-flush`, the JS, macOS and
      Linux suites, and a Windows field report with a driver.

## Remaining code work

### macOS

- **Visible remap engine install (maintainer report, macOS 1.2.0, 2026-12-16: « l'installation du moteur de
  remappage se fait en arrière-plan, on n'a aucune information de l'état d'avancement »).** Done in code: every part
  of the owned runtime install (artifact download and checks, administrator install, driver activation, driver
  approval, driver-only update) reports its step to `keyboard/engine/runtime/install_progress.lua`; the progress
  window names « étape N sur 5 », the menu bar shows `⚙︎ N/5` with a tooltip, the Tap-Holds dot turns orange, and a
  failure offers « Réessayer » with the log path. Windows: a managed Ollama model pull from the missing-model offer
  or a repair now shows the progress window when the model page is closed. Left: the real-Mac check
  `remap_install_progress` (TODO-tests-macos.md).
- **Owned runtime reinstall over a complete install (field log 2026-12-16, 1.2.0).** Fixed: the install's stale step
  now retires the VirtualHIDDevice job, its plist and its ledger too (the first-install helper refused a loaded job
  after publishing, so every reinstall ended `install_cleanup_pending`); the shell relays the helper's trail after a
  half-finished result, so the log names the step; the identity refusal names the failed proof (`runtime`,
  `app_signature`, `embedded_signature`, `module_signature`, `process_signature`, `launcher_image`...); the managed
  Ollama pull no longer writes `__pycache__` into the app bundle (`-I` ignored PYTHONDONTWRITEBYTECODE); the install
  dialogs and the progress window show a localized sentence per reason. Left: (1) once a field log names the failed proof, offer the runtime
  reinstall only for `runtime` and name an app reinstall for the bundle proofs (today every identity refusal offers
  the runtime reinstall); (2) the helper's `vhid-print-status-<n>` note ships with the next runtime build; (3) an i18n
  placeholder for the application name, derived from `manifest/products.json`, so no locale text spells it
  (tools/test/test-i18n-app-name.cjs guards the application-only keys meanwhile).
- **Localized-reason leftovers (2026-12-16).** The sweep moved every raw reason it found into the log
  (tools/test/test-i18n-no-raw-reasons.cjs guards the call sites). Left: the AI benchmark's progress banner still
  shows English labels (`%dw sequential`, `start`, `stop`, \_shared/ai/engine/benchmark_runner.lua); a
  `layout.game_chat_vision` map split by 1.1.3 on macOS is not rebuilt (its members are tables, which a nested path
  cannot tell from the bundle identifier) and keeps its outdated-entry warning.
- **Karabiner key ledger without its poll (2026-12-16, 46968a7770).** `karabiner_kc.log` is drained only by its
  FSEvents watcher (idle file opens 7,200 → 0 per hour; a burst over 200 lines drains in an immediate follow-up),
  with no Karabiner rule change. Left: confirm on a Mac whose configuration folder is on an SMB or NFS share that
  FSEvents reports this Mac's own appends (the Keycodes tab and heatmap still count physical keys); if not, the ledger
  needs a local path written by the generated rules.
- **Ergoptia rename, macOS (maintainer decision, 2026-12-14; every identifier moved with the maintainer's
  authorisation).** Done in code: `fr.ergopti.*` bundle, signing and launchd identifiers, `Ergoptia.app`, the owned
  runtime under `/Library/Application Support/Ergoptia` with its per-user `karabiner` home in the Ergopti support
  folder (runtime 16.3.0-ergopti.8), the first-start rename of a Sparkle-updated `ErgoptiPlus.app`, the copy of the
  former preferences, the one-time re-grant notice, the retirement of the former runtime in the first install's
  administrator shell, the `ErgoptiPlus.app.*` asset aliases feeding Sparkle, and the Homebrew `cask_renames.json`.
  Left: field check of the 1.1.x to 1.2.0 path on a real Mac (TODO-tests-macos.md); retire the aliases, switch the
  appcast to `Ergoptia.app.tar.xz` and drop `macos_former` once two stable releases after 1.2.0 have shipped and
  2027-02-12 has passed.
- **Runtime named after the application (maintainer decision, 2026-12-16).** Done in code: system folder
  `/Library/Application Support/Ergoptia` (from the products manifest), identifiers `fr.ergopti.ergoptia.remap.*`,
  `fr.ergopti.ergoptia.runtime.*` and `fr.ergopti.ergoptia.remap-guardian`, release `remap-runtime-v16.3.0-ergoptia.9`,
  and the retirement of the 1.1.x and dev runtimes in the first install. Left: the field check of the upgrade
  (TODO-tests-macos.md).

### Windows

- **Keyboard hook stalls on a PC out of memory (maintainer's field report, 2026-12-17, dev 04cdc7ca9).** The errors log
  of the day holds 203 « Keyboard hook stall » lines (9 errors, up to 8.8 s), 175 naming no segment, mostly « it waited
  rather than computed: paging » with 92-98 % of memory in use. Fixed: the one named culprit, « UIA.SelectionPoll
  (655.5 ms) » at 18:59:48, was the selection poll creating the UIA worker process 30 s after it missed its ready
  deadline; the spawn now waits for free memory and paused input (`UIASW_StartWhenQuiet`, timed as `UIA.WorkerSpawn`)
  and failed starts back off up to 10 min. The « keystats dashboard » child of 1.1 GB was the idle sidecar warm-up (42
  starts from 18:00 to 21:00, no window open): it no longer starts at 85 % of memory, and its worker no longer rewrites
  the 1.1 GB reader image each time (copy of the store: 1234 → 734 MB peak working set, 160 → 95 s). The stall line now
  names the network, sensor and ingest timers, says when the slowest segment covers less than half of the hold, and
  counts the window events dispatched over the gap. Left: (a) stalls came 15 s apart (71 of 179 gaps, 7 expected by
  chance), the Wi-Fi poll's cadence: read the next report's `KL.NetWifi` culprit before changing that poll
  (`WlanOpenHandle` is an RPC on the hook's thread); (b) the warm-up worker still maps the whole reader image (734 MB of
  working set, 1.7 GB of commit on a 1.13 GB image): the historical half of the projection could read the read-only
  image through its bounded page cache (199 MB when no new ledger byte exists) whenever the refresh touched today only.
  The exported diagnostics report of that day still opened with the former product name: the heading now comes from
  the products manifest on the three OS.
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
  configuration (startup-smoke profile): `keyboard_slots` 186 → 8 ms and the `personal_shortcuts` frame 215 → about
  90 ms. 2026-12-16, same profile, deferred builds probed after the boot settled: `shortcuts_menu` 352 ms → 83-113 ms
  (median 86): the personal frame counts as foreign only its provider and a replaced Fill (232 → 30 ms; its own
  pinned calls had re-run the deep checks eight times), and the key-combination group is a deferred child built at its
  own open (66-75 ms there). macOS and Linux have no frame guard; Linux fills a submenu at activation. Left, toward no
  build over about 50 ms: `hotstrings_menu` 384 ms, `layout_menu` 187 ms, `tap_holds_menu` 126 ms (one probe, during
  the deferred hotstring registration); make `MenuRenderer_Build` resumable per manifest row and prewarm the deferred
  submenus in the background after each rebuild, stopping between rows while input is pending (GetQueueStatus). A
  yield inside WM_INITMENUPOPUP itself stays excluded: it would pump the menu loop's own key messages from a nested
  loop.
- **Ergopti+ ★ key (maintainer, 2026-12-09).** Fixed: the emulated Ergopti+ typed Ergopti's j on its ★ key since
  the ★ remap was removed on 2026-11-22; its base level now comes from `ergopti_plus.keylayout` too (★ on KeyC, j on
  the ¨ key, ¨ on AltGr+Shift).
- **SendInput to 0 in the compiled script (maintainer choice, 2026-11-25: after the v1.0.10 release).** The exe
  AV surface counts 73 `SendInput` occurrences (`tools/ci/windows-exe-av-surface.json`). Rewrite the `SendInput()`
  calls as `Send()` where no other `SendMode` is active, rename the internal wrappers (`_AHK_SendInput`,
  `_TextSenderSendInput`, `SendInputFn`, `_LLM_TerminalOutputSendInput*`) and lower the ceiling to 0, in a dedicated
  pass with Windows field checks. Cosmetic for antivirus engines (the AutoHotkey runtime imports the API anyway).
- **Tests.** Maintainer request (2026-12-16, « fais la conversion des tests Windows »): convert the Windows tests that
  read driver source into behaviour tests, highest value first, each converted test seen failing once against a
  deliberately broken production line; 3,672 source reads when the request was made.
  Source assertions left to convert to behaviour (3,567 `_Driver*` source reads in 980 files; 67 meta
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
- [ ] **App-named folders on the three OS (1.2.1).** Every app-owned folder takes the application's name, moved at
      first start from every `app.former` folder name; the field checks are in the TODO-tests files
      ([handoff](docs/tooling/one-folder-name-handoff.md)).
- [ ] **Instant application rename.** One `manifest/products.json` value renames the application: code derives it,
      `literal_holders` are rewritten by `rename-product.cjs`, and the product rename drill proves it on the three OS.
      Left: the other literal spellings of the product-name ratchet (asset names, texts) still need deriving or a
      place in `literal_holders` before every surface follows a rename.
- [ ] **Item 31, owned Karabiner runtime** ([ADR 011](apps/ergoptia/docs/adr/011-owned-karabiner-runtime.md),
      [handoff](docs/tooling/next-release-handoff.md)). After the maintainer's WP9 pass (`owned_runtime_wp9` in
      TODO-tests-macos.md), delete the shared mode and set the three macOS `follow_up` rows of
      `_shared/core/network/data/owned_runtimes.json` to done. [BLOCKED] on that pass.

### All drivers

- [ ] **Menu commands and workflow steps: what is still unbound (follow-up of 2026-12-20).** The `menu_command`
      action and workflow step name a tray row by its manifest reference (`<menu_key>/<row>`, decision in
      docs/memory/maintainer-decisions.md « Several actions on one binding are a workflow »). Not bindable yet:
      rows drawn by `list` providers (each hotstring feature check, the LLM model rows…), `letter_picker` and
      `native_content` rows, and template rows drawn once per entry (one per file, profile, key or group: listed in
      `_shared/tests/corpus/menu/menu_item_ref_untagged.json`, refused with « per_entry »). Parameterised actions
      with no workflow step (`run_action` takes parameterless ids only): `run_program`, `run_workflow`,
      `run_apple_shortcut`, `search_web`, `wrap_selection`, `llm_prompt_prediction`, `llm_screen_region`,
      `llm_screen_full`, `llm_screen_error`, `llm_live_prompt_toggle`, `llm_translate_context`,
      `llm_translate_selection`. Next: decide whether these become steps (a `run_action` parameter, or one step each).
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

- [ ] **Remove a layout without WebKitGTK** (2026-12-20). Without WebKitGTK and lgi the layout manager window
      cannot open, and its window-less fallback (`linux/layouts/ui/layout_manager/tray_actions.lua`) offers only
      install and activate: `M.uninstall` exists, but the native dialog has two buttons, so offering Activate or
      Uninstall needs a three-way dialog rather than a second question chained after Cancel.
- [ ] **Generate the `v2_2_2` XKB folder for « Install for all users »** (2026-12-20). The catalogue's Ergopti is
      2.2.2 while `packages/layout/layouts/catalog/platforms/linux` holds `v2_2_0` and `v2_2_1`, so the pkexec install
      (`layouts/engine/registry/system_install.lua` `VERSION`) installs 2.2.1. Generate it with
      `xkb_generation/generate_xkb_files.py`, then bump `VERSION` with its test.
- [ ] **[CI] Confirm the luv 1.44.2 pin of the Linux private runtime** (root cause of the intermittent double free
      at AppImage boot, CI run 47882699395, 2026-12-07). Every Linux package carried Ubuntu 22.04's lua-luv
      1.36.0-0, which keys a directory handle by its address: a closed handle collected after the next `fs_opendir`
      reused that address closes the live directory, whose own closedir frees it again. Fixed on 2026-12-16:
      `appimage-oldest-lts.sh` builds luv from `native-source-pins.json` (luv 1.44.2) and the stager refuses a luv
      that aborts on that reuse (`LUV_DIRECTORY_REUSE_PROBE`). Not run locally (WSL could not start). Close on the
      first green `dev` run of the oldest-LTS AppImage build and « Install and launch (AppImage package) ».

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
      no 🔴 row; if one remains, click it and copy its text. (d) Send the logs folder `~/.local/state/ergoptia/logs/`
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

- [ ] **Local gates catch what CI catches (maintainer, 2026-12-16: « c'est pas normal qu'à chaque fois on se rende
      compte des problèmes que quand on lance la CI »).** Done: the pre-push hook runs verify-change over the pushed
      range; 14 `"always": true` checks run for every change; a feature folder change runs the three driver suites
      and the feature's JS checks; Windows sources select the exe antivirus surface. Left: (a) the Windows
      driver-startup smoke and the macOS-only Swift/Brew lanes have no local gate (CI only). Done on 2026-12-17: the
      runners take `--files=<list>` and verify-change runs only the touched features' tests on the three OS (a
      tap-hold change: 458 AHK tests in 4 min instead of 20,536), the JS checks that read a changed file instead of
      the whole `test:js`, the format of the changed files only, the Lua suites in WSL in the background, and an
      interrupted run aborts the push (the Lua e2e runners stay CI-only on Windows: 10 to 52 min through WSL). Left:
      (b) the Lua suites through WSL read the checkout over the slow Windows file bridge (Linux tap-hold: 25 modules
      in 13 min, macOS: 16 in 11 min on this PC); find a fast path that keeps no repository copy in WSL; (c) two
      Linux FIFO tests (`test_loader.lua:56`, `test_manager_lifecycle.lua:79`) give a child Lua 2 s to start, which a
      loaded WSL exceeds — measure the start-up there and widen the deadline or prepare the child. (d) Done on 2026-12-17: a red
      blocks only when the change introduced it (prerequisite probes, re-run alone, re-run on the base); declare
      `"requires"` on the other host-dependent checks (the Ahk2Exe resource check, the AppleEvent Homebrew fixtures).
- [ ] **Every app-meaning « Ergopti » takes the application's name** (maintainer, 2026-12-17: check every
      occurrence of the layout's name in the code base; about 90 % of them should name the application).
      `node tools/audit/product-name-occurrences.cjs` classifies each occurrence with the data rules of
      `tools/audit/product-name-occurrences.rules.json` (layout, Lab, domain, reverse DNS, repository, history, app);
      `--list app` lists what is left to rename and `docs/audits/product-name-occurrences.json` holds the counts.
      Order: user-visible texts first, then identifiers, file names, log tags and env vars by area, then the app root
      folder (M6 below). Done when the app class is 0 or each remaining rule states its `defer` reason.
- [ ] **Restructure batches after v1.2.0** (maintainer, 2026-12-15, target replaced on 2026-12-17; restructure plan
      section 9). Done: M1 (`site` into the site folder, a1e9c51538), the remote-contract mirrors (6000f5be26), the
      site public map (ecb17734d9), M2 (`site_media`, `site_documents`, `site_demo` in b53168ecb2, then `site_img`,
      `site.cname`, `site.favicon`) and M3 (`layouts.registry` into the shared folder with its 600 KB mirror at the
      frozen path, and `corpus` with no mirror) on 2026-12-15 and 2026-12-16, then batch 1 of section 9.8, `keyviz` into
      `packages/layout/keyviz` with the module template (63fd8216fa), on 2026-12-19, then on the same day `benchmarks`
      (old analyser screenshots and a PDF, no code) into `docs/audits/layout-analysers/benchmarks`, its path id retired
      (0b4b0933), and `analysis` (`analyzer` and `optimizer` in `packages/analysis/`, read by the app, the release and
      the site through the module mounts of plan section 9.12, 428c932a), and the `site` app into `apps/site`
      (0ae6cb8e) the same day: its code and public assets in `src/web/`, the built site unchanged; `site_static` stays
      the served `static/` root until its last product folder leaves. `layouts` went into `packages/layout/layouts`
      (8099bc7e3e): the registry in `catalog/common/<id>/` with each Ergopti source in its `sources/`, the KLA exports in
      `catalog/platforms/web/`, `0_old` in `docs/history/layouts/`; both former registry paths stay mirrored (a9c4c08977
      froze the `src/shared/layouts/registry` path the v1.2.1-dev prereleases read), then `format` (aef418e7f8: the
      loader and the format specification; the browser model joins it once packages reach the app bundles) and
      `generator` (412a12fc60: the Windows KLC generator and the keyboard layout DLL writer, then 9df76c7961: the macOS
      keylayout generator; the Linux XKB generator stayed with the installer in `static/ergopti/linux` until the app
      batch, then moved to `src/linux/xkb_generation`), then the first services package, `i18n` (`packages/services/i18n`, its driver code mounted byte-identical
      at the old paths, bb8f69ba), then `ai` (`packages/services/ai`, its menus and windows left in the app as views,
      cb48bbb3), and `updater` (`packages/services/updater`, its windows left in the app, 96a47cdd). The old M4 to M7
      are replaced by the
      apps-and-packages tree: `apps/{<app>,lab,site,video}` (`<app>` is the app's slug) and `packages/{layout,analysis,features,services}/*`,
      each module with its hand-edited files at the root and its code in `src/{common,<platform>}/`, published as
      `@ergopti/<name>`. Left, after the dev prerelease, one module per green batch, each first proven movable by the
      rename drill: `metrics` (an external consumer needs it), `corpus` (done 2026-12-19: `packages/analysis/corpus`
      in bb5e0174, its data under `catalog/` in 24186db6, its former URLs kept in 40232687), `layout/format` +
      `layout/layouts` + `layout/generator` (`static/ergopti` with the 1.3 MB mirror of `ergopti.linux`, the folder
      the pasted install.sh clones, and `static/layouts`), `features`,
      `services`, then the apps: `site`, `lab`, the app itself (its current root, reseal in the same commit). Each
      move also adds: the root npm workspaces `apps/*` and `packages/**`, the gates that refuse an app reaching into
      package internals or a package depending on an app, and the per-folder locales (a string lives beside the
      code that shows it) under a new no-duplicate-string-across-folders gate. Last, done without waiting for D8
      (maintainer decision of 2026-12-20): `src/` left with the registry mirrors and `static/` with
      `static/ergopti/linux` (plan section 9.8 part 3, 2026-12-21). Also done: `video` into
      `apps/video/` (82ba0c93, 2026-12-19), still an independent project with its own lockfile; `metrics` into
      `packages/services/metrics/` behind module mounts (07a1e783, 2026-12-20), its dashboards, shared tests and
      core helpers left for later steps (plan 9.8).
- [ ] **Choose the promotional video's best-of hotstrings** (maintainer decision; video repair, 2026-12-20). The film's
      « extreme hotstrings » scene showed the site's best-of abbreviations from
      `apps/site/src/web/routes/utilisation/magic_sample.toml`, a file the repository never held, on a page that is now a
      redirect. By default it now takes the ★ replacements the sales page's hotstrings section shows (2,119 entries,
      longest output per key first; the scene keeps the top few). Keep that, or name the triggers to show in
      `apps/video/catalog/common/demo-script.json`.
- [ ] **Site package imports, once the app batch empties the root** (maintainer, 2026-12-19; site batch 0ae6cb8e).
      `apps/site/package.json` opens a package scope over the site, so it declares `#lib/*` (also kept in the root
      `package.json`, which the mover rewrites and the rename drill needs when it moves the site out of `apps/site`)
      and `#manifest/*` with a `../../manifest/*` target that Vite accepts but Node's spec refuses. Settle both: one
      declaration of `#lib/*`, and a manifest import that stays inside the package.
- [ ] **Runtime module roots through the module mount** (maintainer, 2026-12-19; restructure plan section 9.8). The
      `hotstrings`, `ai`, `updater`, `i18n` and `lab.ui` anchors are clear of tool literals but stay out of `movable`:
      the drivers reach them as `_shared/<name>` through Lua module names, AHK includes and page URL hops. Once the
      module-mount mechanism resolves module roots in the drivers, add each id to `movable` in the commit where its
      Windows and macOS drill gates pass.
- [ ] **Discoverability** (maintainer, 2026-12-17; part of the restructure). Goal: a newcomer finds anything in under a
      minute. The maintainer validated all nine items on 2026-12-17. First, cheap and before the big moves: items 1,
      2, 3 and 7.
  - [x] 1. (first, done 2026-12-18: generated by `npm run gen:where` from the `where` list of `manifest/paths.json` and
       each `module.json`, linked from the root README, checked by `test-where-map.cjs`) `docs/WHERE.md`, a task-to-path map generated from `manifest/paths.json` and linked from the root
       README; a test checks that every path it names exists. Examples: add a French hotstring →
       `packages/features/hotstrings/catalog/languages/french/`, a keyboard geometry →
       `packages/layout/keyviz/src/common/geometries/`, a system action → `packages/features/actions/catalog/`, a Windows-only
       string → `<module>/src/windows/locales/`.
  - [ ] 2. (first) The same shape in every module (final shape, maintainer, 2026-12-17): code in
       `src/{common,windows,macos,linux,web}/`, then `tests/`, `package.json`, `README.md`; a feature's hand-edited data
       in a nested `catalog/` package published apart (`@ergopti/hotstrings-catalog`, `@ergopti/shortcuts-catalog`,
       `@ergopti/workflows-catalog`, `actions/catalog/`), with a gate that keeps the engine reading the catalog and
       never the reverse; `corpus` and `layouts` stay full data modules; other data in one named folder
       (keyviz's geometries are code, so they sit in `src/common/geometries/`: the structure gate allows no other
       module-root folder).
  - [x] 3. (first, done 2026-12-18: `docs/templates/module-readme.md`, required sections checked by
       `test-module-readmes.cjs` for every folder with a `module.json`) One README template for every module (purpose, public API, where its data lives, how to test,
       « how to add… » recipes), with a gate that checks the sections.
  - [ ] 4. Scaffolding commands `npm run new:hotstring`, `new:action`, `new:geometry` and `new:locale-key` that create
       the files, their tests and empty translations in the right place.
  - [ ] 5. Tests colocated in each module's `tests/`.
  - [ ] 6. (schema `manifest/module.schema.json`, registry `tools/lib/modules.cjs` and gate done 2026-12-18; each
       module gets its file when it moves; `keyviz` has its own since 63fd8216fa) A `module.json` per module (description, public entry, test command, platforms) feeding `docs/WHERE.md`,
       the README index and the publish CI.
  - [x] 7. (first, done 2026-12-18 as a generated block at the top of `docs/glossary.md`, since `GLOSSARY.md` beside it is
       the same file on Windows and macOS: names from `manifest/products.json`, terms from `manifest/glossary.json`)
       `docs/GLOSSARY.md`: the product names (from the manifest), tap-hold, magic key, repeat key,
       hotstring, workflow, roll, SFB, …
  - [ ] 8. `npm run i18n:missing`, then later a web translation platform (Weblate, for instance) so translators never
       touch code.
  - [ ] 9. `docs/howto/` short recipes: add a language, add a layout, publish a package, debug a Windows keyboard
       stall.
- [ ] **Per-package changelogs for the published packages** (maintainer, 2026-12-17; restructure plan section 9.5).
      Since 2026-12-20 `publish-packages.yml` releases every public package whose version npm or PyPI lacks, through
      trusted publishing with provenance and the repository LICENSE inside each package
      ([CI and releases](docs/tooling/ci-and-releases.md#package-publication)). Left: per-package changelogs
      (Changesets, item 2 of the engineering platform below), then drop `private` from each package once the
      maintainer has linked it on npm or PyPI (Maintainer's own tasks).
- [ ] **Expand the OS actions catalogue** (maintainer, 2026-12-17; restructure plan section 9.6). Move today's actions
      data (`_shared/shortcuts/data/actions/`) to `packages/features/actions` (`@ergopti/actions`): catalogue in the
      nested `catalog/` package, `src/common/` for the shared action ids and schema, `src/windows/`, `src/macos/`,
      `src/linux/` for the implementations. Then add as many native actions per OS as possible (brightness, volume,
      media, scrolling, window management, …): every action of the macOS Shortcuts app and the equivalent Windows and
      Linux sources. Make it ultra rich beyond OS actions: send a key, a key combination or shortcut, a text, run a
      workflow, emit a gesture, open an app, URL or file, run a script or command, chain actions. One action model
      (`src/common/` schema and ids) used by every binding: shortcuts, tap-holds, gestures, the magic key, hotstrings
      and menus.
- [ ] **Universal module template** (maintainer, 2026-12-18; restructure plan section 9.9). Every package and app uses
      `catalog/{common,languages/<lang>,platforms/<os>}/` and `defaults.toml`, `schema/`, `locales/`,
      `src/{common,windows,macos,linux,web}/` (pure `common`, per-OS `locales/` allowed), `tests/`, `module.json`,
      `package.json`, `CHANGELOG.md`, `README.md`, only the folders it needs; the shared folder is always `common`,
      never `core`. Tests: `tests/{common,windows,macos,linux,web}/{unit,integration,e2e}/`, no `cases/` folder; shared
      cross-implementation tables are `tests/common/unit/*.cases.json`, read by each platform's unit tests.
      `apps/<app>/catalog/` takes the menus (today's `menu.toml`) and the defaults. Gates to add: unknown folder at a
      module root refused; `src/common` purity (generalise the macOS OS-API purity ledger); OS parity declared in
      `module.json` with a written reason per gap; the `*.cases.json` tables replayed by every platform; entry points
      `src/common/index` and `src/<os>/index`; generated files only in `_generated/`. Add the `npm run new:module`
      scaffold. Done 2026-12-18: the structure gate (`test-module-structure.cjs`: unknown module-root folders, src/ and
      tests/ shapes, no `core`, unknown root and packages/ folders, shrinking `legacy` list in `manifest/paths.json`),
      `npm run new:module` and the root npm workspaces. Left: the purity, parity-reason use, cases-replay,
      entry-point and `_generated/` gates, and requiring a `module.json` in every `packages/<group>/` child, now
      that `keyviz` has one (63fd8216fa).
- [ ] **Mutation testing per module at 100 %** (maintainer, 2026-12-18; restructure plan section 9.9). A mutation
      config at each module root lists its code to mutate; the required score is 100 %. Extend beyond JavaScript
      (Stryker) with an in-house mutator for Lua (macOS, Linux) and AutoHotkey (Windows) that reruns that OS's unit
      tests, starting with `hotstrings`, `tapholds`, `updater` and `actions`.
- [ ] **Engineering platform** (maintainer, 2026-12-18; restructure plan section 9.10). All eleven items validated.
      First: 1, 2, 6 and 7; item 1 is the top priority right after the prerelease.
  - [ ] 1. (first, URGENT) A monorepo task runner with a dependency graph and a cache (Turborepo or Nx), so local runs
       and CI run only the affected modules (maintainer: « 2 h of CI each time is untenable »). Plan: section 9.11.
    - [x] Step 1 (2026-12-18): `tools/ci/change-impact.cjs` runs only the native lanes a dev push or a pull request
          affects, shared with verify-change; nightly full dev run (`ci-nightly.yml`); reasons in the run summary.
    - [ ] Check the first narrowed dev runs: the summary table, a skipped lane's Release preflight, and the first
          nightly dispatch (01:30 UTC).
    - [x] Pre-push verdict reuse (2026-12-18): a passing verdict is reused for the same patches rebased onto commits
          that leave their files alone, and a remote that moved during the run gets the rebased commits
          (`tools/test/push-verdict.cjs`).
    - [ ] Check the first real reuse: a push refused by a moved dev, then re-pushed, runs no gate.
    - [x] Step 2a (2026-12-18): a narrowed lane whose change is only feature sources and tests runs only the Unit
          rows holding those features' tests, each with the listed files (`tools/ci/unit-scope.cjs`; AHK `--files`,
          Lua `ERGOPTI_TEST_FILES`); Linux records scoped-out rows that `linux-ok` admits against the persisted plan.
          Integration, E2E, Build and Install still run whole.
    - [ ] Step 2a, JS gate: run only the touched features' checks in Common's Unit lots. Not done: Common's Unit
          stage (about 10 min) is off the critical path once the site chain is skipped, and
          `validate-js-feature-results.cjs` would need the same plan-bound admission per lot.
    - [x] Step 2b (2026-12-18): Common's site chain runs only when a changed file reaches a site page or a shared UI
          window, counted from the last green site judge; the Common verdict admits the skip against the persisted
          plan, and the site deployment publishes the site the named green run tested (`site-deploy-admission.cjs`).
    - [ ] Measure the first narrowed dev runs after step 2 (docs-only, driver-only, hotstrings-only) and record them
          in `docs/tooling/ci-timing.md`.
    - [ ] Step 3: Turborepo with a GitHub Actions cache once `keyviz`, `metrics` and `corpus` are packages.
  - [ ] 2. (first) Per-package versions and changelogs with Changesets, published to npm and PyPI from CI; the
       Conventional Commit scope is the module name, enforced.
  - [x] 2b. (first, with 2; done 2026-12-18: `manifest/commit-scopes.json` + `tools/lib/commit-scopes.cjs`, checked by the
        commit identity gate in commit-msg and CI and by verify-change over a pushed range; projected into
        `.commitlintrc.json`, `.vscode/settings.json` and `.zed/snippets/git-commit.json`. Until the areas are modules,
        transition scopes are derived from the folders the paths manifest names and vanish as they move; delete the
        transition block when none is left) A closed list of Conventional Commit scopes: exactly the repository's modules, every
        one and not one more, derived from the `module.json` files (no hand-kept list), plus a minimal explicit list
        of root scopes (`ci`, `repo`, `docs`, `deps`, `release`). The commit-msg hook and CI refuse any other scope. Several
        scopes are allowed, comma-separated (`feat(ci,docs,hotstrings): …`), each from the list, at most 3 and in
        alphabetical order (gate); atomic commits stay the rule. Generate from the same source a commitlint
        configuration and the VS Code and Zed conventional-commit scope lists, so editors offer a dropdown.
  - [ ] 3. A controlled public API: published types (TypeScript or typed JSDoc) and breaking-change detection that
       forces a major bump.
  - [ ] 4. Versioned formats (the Ergopti source format, the metrics journal, the catalogs) with written evolution and
       migration rules.
  - [ ] 5. A generated dependency graph, `docs/architecture.svg`, and a gate that refuses cycles and forbidden edges.
  - [ ] 6. (first) A reproducible toolchain pinned in one file (mise, for instance: Node, Python, Lua, LuaJIT) and
       `npm run doctor`, which reports missing host prerequisites (the Microsoft Store `python3` stub, `pwsh`,
       symlink rights).
  - [ ] 7. (first) Shared lint, format and TypeScript configuration at the root, which every module extends.
  - [ ] 8. A generated documentation site (ergopti.fr/docs) built from the module READMEs and how-tos.
  - [ ] 9. Supply chain: npm provenance, an SBOM per release, Dependabot grouped per module, the OpenSSF Scorecard
       badge.
  - [ ] 10. Contributor onboarding: issue and PR templates with module labels, good-first-issue, CODEOWNERS.
  - [ ] 11. A deprecation policy (a warning for at least one major version before removal), checked by a gate.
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
- [ ] **[CI] Intermittent fixtures.** Read on 2026-12-16 over the last 100 `ci.yml` runs (44 failed): the COSMIC
      toplevel fake (45119239568), the Windows `config` group and the `run_llm_model_browser` watchdog (43347126427)
      never failed again, so they are closed. Fixed: the GitHub API 502 inside CI scripts (the macOS build's managed
      Ollama handoff on `actions/runs/<id>/jobs`) now goes through `tools/ci/github-api-read.cjs`, which repeats a
      5xx or a dropped connection after 5, 15 and 30 s (`test-github-api-read.cjs`). Also fixed: the site redirect
      of run 49759306371 (main, 2026-12-16, « Install and launch (Stable site) » stayed on `/studio/`): the former
      pages' forwarding script came after `app.html`'s parser-blocking `a11y_prefs.js`, so a slow download held
      the visitor there; holding that download reproduced it on both engines. `apps/site/src/web/hooks.server.js` now
      writes the forward first in the head, and the structure walk holds every download of a former page until
      it forwards and names the engine and each hop on failure. Left, needing the run id of a failure first:
  - the Windows UIA flake and the artifact download timeouts: no occurrence among those 44 failed runs.

## Maintainer decisions pending

None open. The answers of 2026-12-01 are in [maintainer decisions](docs/memory/maintainer-decisions.md).
Coverage and mutation gates are no longer tracked here (the maintainer handles them separately, 2026-12-01).

## Maintainer's own tasks

- [ ] Create the `@ergopti` npm organisation and the PyPI projects of the packages, and link both to GitHub trusted
      publishing (2026-12-17; restructure plan section 9.5).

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

## Field report 2026-12-18 (v1.2.1-dev.2, Sparkle update in place, permissions assistant)

After the Sparkle update the maintainer's Mac kept running the app under its former bundle name; the assistant's
heading named that bundle, its rows stayed « Vérification… », « Autoriser… » opened Input Monitoring without the app
in the list (only karabiner_grabber/observer and Terminal) and no icon to drag appeared: « On n'y comprend rien… mettre
dans la pop-up de gauche l'icône à drag and drop ». Also asked: the granted row ticks in real time with a green check
mark and green « Autorisé » (AAA contrast, light and dark).

- [ ] **[macOS] Confirm on the Mac:** field point `permissions_assistant_rename_flow` in
      [TODO-tests-macos.md](TODO-tests-macos.md). The rename cause on that Mac is not proven from here: read
      `former bundle rename` in the launcher log (a copy already under the new name blocked the rename for good before
      this fix; an unwritable /Applications now leaves a notice).
- [ ] **[macOS] TCC attribution of Allow's request:** the request runs in a launcher child of the embedded runtime
      (`--privacy-access request`), so macOS files it under the runtime, whose bundle name is the app's. If the field
      check shows the entry still missing after the prompt, move the request into the running launcher itself
      (`project-macos-accessibility-grant-names-the-app`), with its own regression test.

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
