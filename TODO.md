<!-- TODO.md -->

# ErgoptiPlus continuation checklist

Open work only. Latest stable: [v1.0.9](https://github.com/adrienm7/ergopti/releases/tag/v1.0.9). Conventions and
tags: [workflow and verification memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).
Finished items and their history stay in Git: `git show e20edbf92b:TODO.md` is the long form before the 2026-11-17
pruning.

This file lists features and fixes. The checks only real hardware can answer are in
[TODO-tests-macos.md](TODO-tests-macos.md), [TODO-tests-windows.md](TODO-tests-windows.md) and
[TODO-tests-linux.md](TODO-tests-linux.md).

## Handover 2026-12-08 (Windows session, read first; quota nearly out)

State: v1.1.2 is released (main = 948314d97a, 2026-12-07 20:36 Paris). `dev` is close to green (run 48028561752 on
608e661929: 107 jobs green, the two site Install and launch jobs pending). **v1.1.3** is ready to cut from `dev` once
CI is green AND the macOS fix below is on `dev`: the `Release-As: 1.1.3` trailer is already in `dev` (c066a26b60), so
fast-forward `main` to the green `dev` head (`git push origin <sha>:refs/heads/main`), watch main's CI (re-run jobs
cancelled for lack of macOS arm64 runners), then dispatch `deploy-site.yml` with that run id if the site deploy was
skipped. Worktrees in flight: `fix/macos-physical-capture` (agent running), `a11y/automated-audit` and
`a11y/tool-limits-plain-language` (local commits held by a short freeze: rebase on dev and push after the release).

- [x] **[macOS, release-blocking] v1.1.2 capture → Karabiner chain** (maintainer field log 2026-12-08 10:00):
      `keystats.physical_capture` « Physical clock task settled before start » (`physical_capture.lua:310`,
      clock_start_refused) → `adapters.installed_physical_source` « native owner refused to be acquired » (error
      window) → `remap.runtime_owner` capture_lost → Karabiner lease not admitted, « Regenerate skipped ». Also « Wake
      refresh could not renew the exact Karabiner lease liveness » and `keystats` « M.start() called while already
      running ». Find the regression since v1.1.1 (suspect the Lua dedupe wave 582595e41c..09233b51c1), add a retry so
      a refusal never leaves Karabiner un-admitted. Branch `fix/macos-physical-capture`.
      Done (b387d80db6): no Lua regression since v1.1.1; the native owner outlives a reload and refuses until the
      previous VM's capture child retires, and the port latched that refusal. The capture port now acquires first and
      retries 15 × 1 s. Field check: reload twice on the Mac and confirm Karabiner is admitted. The keystats
      « M.start() called while already running » line was not investigated.
- [x] **[macOS] Enabling « Dictionnaire › autocorrection » fails** (2026-12-08 11:24): `[preferences] Cannot
atomically replace '<config>/hammerspoon/config.toml' — settings NOT saved: the batch cannot address the
destination without ambiguous TOML keys`, then `[menu] Preference save did not commit` and
      `[dictionary.menu_rows] hotstrings.dictionary.autocorrect was not saved`. The dictionary keys
      (`hotstrings.dictionary.*`) collide with an existing TOML table/key shape; fix the key layout or the batch
      writer, test enabling each dictionary switch on all three OS.
      Done (1ce7538f19): the Lua batch writer appended a second definition of a table dotted keys already define;
      the key now joins its dotted siblings (Windows already fell back that way). Field check: toggle both switches.
- [x] **[macOS] Anti-sleep auto-click never clicks** (maintainer, 2026-12-08: a button or text target is found but
      nothing is clicked; Windows works). Done: the click port prepared its mouse events with no options and the
      synthetic input ledger refuses a mouse event without a phase, so every click was refused before it was posted
      (log: `platform.system.auto_click_ports` « An automatic click could not be prepared: phase must be a non-empty
      string. »). The port now clicks through `platform/input/synthetic_click.lua` (phase, click state, cleanup of a
      refused up) under the keep-awake provenance; a regression test drives the real ledger. Linux clicks through
      xdotool and has no such gap. Field check: `keep_awake_auto_click` in TODO-tests-macos.md.
- [x] **Retired hotstring section keys are ignored, not migrated** (config_outdated warnings): autocorrection.
      abbreviations/names/technical_terms, french_autocorrection.accents/typographic_apostrophe/errors/names/minus,
      french_magickey.text_expansion/\_auto. Extend the shared config migration to map each to its new sections (see the
      restructure's assignment file) on all OS. Done (ee09b506ce): config v27 fans each out to its successors.
- [x] **[macOS] Slow ignored-window probe** 280–500 ms (`focused_window`), `/Library/Keyboard Layouts` pathwatcher
      failure, `focus_unreadable` warning: perf fix or log once. Done: the probe is off the tap and its TTL is a
      safety fence (rejected_proposals.md); the pathwatcher refusal was a userdata check bug (7834cab6a6); the
      window-mode notice is INFO once (e6c81e61c5).
- [ ] **Metrics windows zoom**: wrap the « — » cells, « Hold »/« Application » headers and split labels at 320 px / 400 %,
      then lower the 29 zoom rows raised in ead7e196f0 (accepted only for v1.1.3).
- [ ] **Windows game chat follow-ups**: track modifiers from key events (reset on focus change, Win+L, pause) instead
      of KS_IsDown; dedicated centred chat-mode indicator through the shared notice infrastructure.
- [ ] **No hidden downloads audit, rest**: macOS/Linux managed Python, MLX and Ollama scripts (start with Linux
      `modules/keymap/managed_python.lua`), updater keeping old downloads, Windows
      `vendor/ergopti_screen_vision_worker.ps1`; add a gate that nothing heavy downloads with AI off.
- [ ] **Linux AppImage intermittent `free(): double free`** at boot on ubuntu:24.04 (see the Linux section item).
- [ ] **Site former-address redirect, intermittent on WebKit** (main run 48182074123 and dev run 48154770855, both
      green on rerun): `site-structure` saw `/benchmarks` stay on `/benchmarks/` instead of `/ergopti/benchmarks`,
      and once logged eight « WebKit encountered an internal error » resource loads. Suspect: the redirect page keeps
      loading after its inline `location.replace`, SvelteKit boots and writes history (`history.replaceState`, the
      `trailingSlash: 'always'` slash), and WebKit cancels the pending navigation. Not reproduced on Windows WebKit
      with the target held back 3 s; reproduce on Linux WebKit first. Then have the console listener record
      `message.location().url`, and disable history writes once the page is leaving.
- [ ] **GitHub issues**: after v1.1.3, answer and close #114, #115, #113 (`{clipboard}` syntax:
      `https://docs.google.com/spreadsheets/d/{clipboard|trim}/`) and #106 — maintainer approval needed before posting.
- [ ] **Field checks waiting on a real Mac**: one-shot Shift (tap thumb Shift, wait 1 s, type « ab » → « Ab »),
      anti-sleep library « Ajouter » and auto-click, Encryptor on LibreSSL and `main.scpt` recompile, MTPLX runtime + Debug › Tests ›
      « Benchmark the AI runtimes », game chat visual detection, dictionary layer. Steps are in TODO-tests-macos.md.
- [ ] **Bundle workspace leak** (fixed on dev, 82b927faa7/b8653f8b73 + sweep fix): confirm on the reporter's PC after
      v1.1.3 that the ~1,900 `bundle.workspace-*` folders (79 GB) are swept and no new ones appear.
- [ ] **[Windows] RCtrl held as Ctrl lost Ctrl+arrows** (tester, v1.1.2, mechanical keyboard only): « Ctrl droite :
      tap = Suppr. / hold = Ctrl » + arrows moved by character, where LCtrl (tap = Coller / hold = Ctrl) moved by word.
      LShift, RShift and LCtrl pass their native modifier through (`~`) when their hold is that very key; RCtrl's
      block 7.4 always suppressed the press and re-sent a synthetic RCtrl from its hotkey thread. Fixed on branch
      `fix/rctrl-hold`: RCtrl takes the same pass-through variant, the meta guard lists `right_ctrl`. Field check:
      ask the tester to retry, and on failure to send Débogage › Historique des touches after RCtrl+←. LAlt
      (hold = Alt) and Win (hold = Win) now pass through too, and send the menu mask at the press so a lone tap
      opens neither the menu bar nor the Start menu. Field check: LAlt tap = Backspace / hold = Alt (Alt+Tab,
      Alt+F4, lone tap in Notepad: no menu), Win tap = action / hold = Win (Win+E, Win+←, Win+Shift+S, lone tap:
      no Start menu).
- [ ] **[Windows] Shift + firmware Ctrl+V macro typed « V »** (same tester): the macro sends Ctrl down, V down/up,
      Ctrl up within a few ms. Under Space held as Shift (an undecided roll key) the V waits and is sent again
      after the decision, which read the modifiers live: Ctrl had come up, so Shift+V. A queued key now carries
      the modifiers held when it was struck (`TapHoldRollReplayKeys`). Field check: Shift (Space) + macro key
      pastes as plain text.

## Handover 2026-12-06 (Windows session, read first)

Maintainer workflow rules: land every finished branch on `dev` immediately (rebase, reseal, push), then delete its
worktree and branch; GitHub keeps only `main`, `dev`, `gh-pages`, `sparkle-appcasts` and `mutation` (never touch
`mutation`). Release from `dev` to `main` as soon as `dev` CI is green. Helper tools go in the repo, never loose on disk;
nothing large on C: (WSL Debian lives in `D:\WSL\Debian`; never copy the repo into WSL `/root`). Cloud agents are
allowed to spare this 7 GB PC.

**Landed on `dev`:** issues #114 (quit crash), #115 (Windows lone-modifier tap reads the key history; lone-modifier
window 1000 → 500 ms on all OS), #106 (already fixed, closing pending), AV runtime C# compile removed, hotstring
language conflicts and menus, catalogue restructure + English pack, engine masks/priority, menu toggle cascade (a
level-N switch sets every nested level), touchpad restart on nested ELAN devices, duplicate-warning Cancel/Enter in the
personal editor, dependabot #117 (filelock), CI fixes.

**In progress (worktree branches under `.claude/worktrees/`):**

- [ ] `fix/ci-green`: make every `dev` workflow green, then release `dev` → `main` (new version).
- [ ] `refactor/drop-section-order`: remove the user-facing hotstring section reordering on all OS (catalogue
      `sections_order` stays; priority untouched).
- [ ] `feat/issue-113-clipboard-placeholder`: `{clipboard}` already exists; polish (empty-variable notice, macOS
      refused-template notice). After release, answer #113 with the syntax and close it; close #106.
- [ ] `fix/hotstring-catalogue-bugs`: audit all hotstring conflicts and log collisions/overrides at load (which entry
      wins and why) with a CI guard; « arrête » → « arrute » via the repeat key (fine on AHK, check macOS/Linux); add
      « arapaïma », « astéroïdes », « Françoise » (automatic ç); do not generate the phone typing-completion hotstring
      while the phone is the default example number (« 6000 » false positive) without changing the feature otherwise.
- [ ] `fix/autocap-label`: « Majuscule automatique en début de phrase » label is wrong; fix it and its 21 translations,
      audit other hotstring labels.
- [x] `refactor/dedupe-lua-functions`: no Lua function duplicated between the macOS and Linux drivers (maintainer
      decision, 2026-12-07). The 100 pairs of the shared-literal inventory moved into `_shared` modules both drivers
      require (OS calls and per-driver words injected); `macos+linux.lua_function` is 0 and
      `test-shared-literal-inventory.cjs` holds it at 0 for good.
- [ ] `fix/macos-one-shot-shift`: one-shot Shift on macOS turns off after a delay instead of after the first letter.
- [x] `fix/download-progress-ui`: live downloaded-file count not updating (AI model download, AI engine install); audit
      every download/progress UI on the three OS. Fixed on `dev`: macOS MLX file count, macOS Ollama bytes across a
      status-only chunk, Windows first-use model pull bar, Windows Ollama runtime install bar (the archive helper
      prints transfer lines), Ollama model pull summed over its layers and never going back (Linux, macOS; Windows
      CLI percentage held monotonic).
- [ ] Download progress still missing (audit 2026-12-07, no live counter at all, only step text or nothing; errors are
      shown in every case unless noted):
  - macOS first-run Karabiner-Elements DMG (~46 MB, `macos/platform/remap/onboarding.lua` `ensure_dmg_cached`): one
    « downloading » notification, no bar; curl runs without a progress port.
  - Linux managed Python (~30 MB, first layout install, `linux/modules/keymap/managed_python.lua` `install`): nothing
    shown after the consent dialog; `HttpClient.download` has no progress callback; failures all collapse into
    `layouts.linux_needs_python` without the cause.
  - macOS Versions-window release install (`_shared/updater/engine/release_install.lua`, `macos/ui/changelog`): phases
    only (`downloading`, `installing`…); the download port has no progress callback. Normal macOS updates go through
    Sparkle's own window.
  - Linux Ollama runtime install (`_shared/ai/engine/ollama/install_phase.lua` via `runtime_composition.lua`): no
    window kind, no progress; the model page shows « running » only; on failure `on_changed` is not called, so an open
    model page keeps « running », and the failure notice is skipped when the diagnostic source is no longer current
    (`linux/ai/engine/prediction/engine.lua` ~3925–3950).
  - Linux `app_update` and the model pull show a percentage but no size or speed (`bridge.lua` always passes
    `update(p,null,null,null,null)`).
- [ ] `feat/dictionary-autocorrect`: deterministic, non-AI dictionary autocorrection and completion (fr + en first,
      redistributable dictionaries, off by default, per language/app, hotstrings win).
- [ ] `feat/mtplx-backend`: launch every runtime from Ergopti (MLX, Ollama, MTP…): add MTPLX as a managed macOS Apple
      Silicon runtime, MTP-capable model IDs in the catalogue, runtime choice per model in the dropdown.
- [ ] `perf/ai-keystroke-bench`: one-click benchmark button in the app's test section (macOS first) comparing runtimes:
      prediction after each completed word (not per letter), continuation lengths 1/3/5/10 words, 1 vs 3 variants
      (sequential, batched n, top-k branching); report + verdict on MTP usefulness.
- [ ] AI prediction trigger: predict after a completed word, never per letter (change to make if any driver predicts per
      letter; see the benchmark verdict).

## Handover 2026-12-04 (Windows session, read first)

v1.1.1 is released (`main` = release). `dev` carries everything listed as done below. Worktree branches named here hold
unpushed local commits under `D:\Documents\GitHub\ergopti\.claude\worktrees\agent-<id>` on the maintainer's PC: land each
with `git cherry-pick`, then reseal the Windows updater source (`node tools/ci/seal-windows-updater-original-source.cjs
--ref <HEAD> --write`, commit, check with the same `--ref`), push `dev`, read CI. Ask the maintainer every question as a
multiple-choice question, recommended option first.

**Done on `dev` this session:** AHK template engine + Windows template providers/executor; editor style (trigger and
magic key joined, flush-left options, 28 px disclosures, harmonised command tiles); menu labels (no « préversions moins
testées », « — Retours — » then logs then « — Diagnostic — » last with field report and tests, « Versions / Mises à
jour »); macOS pause chord label follows the live Karabiner state; header pill centring; vivid metrics colours; physical
heatmap from physical presses only (macOS); incremental swipe fixed (first step 1.5 mm, then 25 mm horizontal/diagonal,
20 mm vertical, 2–5 fingers, all directions; tab slots back to incremental); exit closes the tray menu and removes every
window-message handler (fixed the error windows after a script-control change); live tray commands without reload
(script chords, gesture slots, keyboard slots, tap keys, key combinations, KeyCombinations switch; « Rechargement… »
notice on the 3 OS; key-combination restore/clear live); concise greyed gesture rows and a live
countdown in the timed Debug tests (Windows SendEvent/SendInput and hook checks, macOS key accounting); Windows boot deferrals (WebView warm-up, dev watchers, metrics ingest, prefix index after ready —
maintainer decision 2026-12-04); antivirus: the layout installer ships as its own `.exe` (no base64 in JS) and
`npm run test:shipped-av-surface` gates 13 heuristics over every shipped file; CI robustness (Ollama handoff across
reruns, Nix metadata retry, GraphQL draft lookup, writer-step lag).

**In progress (agent worktree branches, finish and land):**

- `fix/av-runtime-compile`: maintainer decisions 2026-12-04 — precompile every runtime `Add-Type` C# of the 10 shipped
  `.ps1` into build-time DLLs (ceiling `inline_csharp_compile` → 0); relaunch `ErgoptiPlus.exe` from
  `ergopti_updater_swap.ps1` without `-WindowStyle Hidden`; run the uninstaller in place instead of a `%TEMP%` copy.
- `perf/menu-live-apply-*`: convert the remaining reloading tray commands (restore/clear scope rows of the other categories
  via `ConfigScopeCommitLive`,
  feature/category switches, tap-hold commands, new Win/physical slots); keep reloads only for language, paths, factory
  reset, restore from backup, updater channel; Linux notice for the About restart.
- `feat/hotstring-engine-masks-priority`: masks (identity rules) block shorter rules on all 3 OS like Windows; priority
  FIRST then trigger length, identical tie-break order on the 3 OS (drop macOS's extra is_word step); shared vectors.
- `feat/hotstring-catalogue-restructure`: maintainer-approved taxonomy (language-neutral brands_consumer, brands_dev,
  brands_risky off, acronyms_tech, acronyms_general, media off, data_science off, typesetting off, ★ text_expansion_git
  off and text_expansion_brands; French circumflex, circumflex_ambiguous off, diaeresis, ligature_oe, proper_names,
  foreign_words off, inversion_hyphen, imperative_hyphen, elision, typos, symbol_spacing; French ★ abbreviations
  everyday/work/tech-off, ordinals, places-off, emojis; new `english/` pack abbreviations + contractions, off); move
  misplaced entries; add the maintainer's ~150 words (list in the 2026-12-04 request: media CNews/TF1/LCI/BFMTV/RMC,
  acronyms API/SSL/TLS/CDN/NFT/RAG/SLM(s)/UI/UX/WiFi, tréma and circumflex words, œ words, imperatives with hyphen,
  ★ abbreviations trav/extra/comm/simu/voit/transfo/conv/synth/prod/opti/enregi/MEP/tnr/tu/aml/gpo, brands OpenAI
  CapGemini Salesforce LangChain LangGraph, Azure ML…) plus a systematic pass over accented words; fix wrong rules
  (prochaine, accueil/recueil/cueillir, préparait, batifoler, rotin, indu, famé, infamie, English trainer and aid,
  `ya`→y'a removed since the correct form is « y a », OpenAi→OpenAI); French collation sort in the formatter checked by
  CI like `ruff format --check`, pre-commit covering sub-folders, personal editor sort with é after e.
- `feat/hotstring-language-conflicts`: maintainer decisions 2026-12-04 — per-entry `conflicts = ["en", …]` computed by a
  CI-checked tool from vendored word lists; « Je tape aussi en : » multi-select setting excluding conflicting entries;
  per-application typed languages following the foreground app without reload; « Ne plus jamais corriger ce mot »
  per-entry exclusion from the preview and the editor, reversible in settings. Re-run the tagging tool after the
  catalogue restructure lands.

**Next after those:** Windows boot — the config-transition journal check costs ~1.2 s per reload (needs the guarded file
access owner's review), the metrics-stage wait (step timing now logged: read the maintainer's next boot log), and the
reload gap (successor boots paused and takes over at ready; two-writer and hook-order risks noted). Windows template
field checks (URL in Chrome/Firefox/Brave; counters file format: macOS writes `{"counters":…,"version":1}`, Linux a
flat object — align Linux on macOS).

**Maintainer to check on the Mac:** reinstall v1.1.1 if Karabiner stays red (the published archives contain
`installed_physical_source.so`); then pause chord label, Debug menu order, header centring, swipe steps (run « Restaurer »
in Gestes once if a dev build migrated the tab slots to x1), physical heatmap.

## Resume here

Any agent can continue from this file alone. Follow [AGENTS.md](AGENTS.md) and the skills it routes; report to the
maintainer in French with Paris times, ask questions as multiple choice with the recommended option first, and record
every maintainer request here.

- **Push.** `dev` only, linear: `git fetch origin dev && git rebase origin/dev`, then
  `git push origin HEAD:refs/heads/dev`. Never force-push, never a merge commit (rebase branches, do not merge `dev`
  into them), never `main`, a tag, a release or a `Dev-Prerelease: yes` trailer. Do not touch
  `remap-runtime-v16.3.0-ergopti.6`, `vendor/remap-runtime/manifest.json` or the ci-seed tags.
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

## Handover (state on 2026-11-24 00:45 Paris, read first)

Everything is on `dev` (tip `78fa30d1fa`); `v1.0.10-dev.178` is published. Stable `v1.0.10` waits for the
maintainer, who will try `dev.178` on the Mac first: never push `main` without their explicit go.

- [ ] **[CI] Read the next complete `dev` run** and turn any red green. Run 45289220983 (`88310973bc`) had one
      red, the Windows updater source seal, resealed by `470a83a50b`; run 45292696642 (`282f8c1192`) stopped at the
      formatting of this file. Never verified on a runner yet: the Swift lease fix (XCTest
      `testParentEOFKeepsFencedQueuedBehindHangupAfterStaleReadyRead`, no Swift toolchain in the cloud container), the
      Windows `TEST_NATIVE_SETTLE_TIMEOUT_MS` waits (15 AHK tests, then on 2026-11-24 the per-file limits and four
      child fixtures guarded by `tools/test/test-ahk-native-settle-bound.cjs`; production
      `SR_TREE_TERMINATION_CONFIRM_BUDGET_MS` stays 500 ms unless a forced-termination test flakes alone), the Ubuntu APT and Playwright download retries,
      and the keyring proof readiness wait. A macOS Apple-silicon job « not acquired by Runner » is GitHub capacity:
      rerun the failed jobs, do not move it to Intel.
- [ ] **[macOS] Check `dev.178` on the Mac** (then move what stays open to TODO-tests-macos.md with its field
      point): no hammer icon in the menu bar, rounded icon in Quick Look, Accessibility guidance names
      ErgoptiPlus.app, the Tap-Holds submenu is greyed except « Réessayer l'installation… » while the runtime is not
      installed, AltGr and Shift+AltGr are emulated once a layout is chosen, the update window keeps a right margin beside its progress bar and its button row (fixed 2026-11-24), no « Aggregate cache recovery failed »
      or `%s` in the log.
- [ ] **[Maintainer] Questions left open:** keystats day-by-day aggregate publication shipped, review welcome. The
      Tap-Holds dot is settled (maintainer, 2026-11-24): 🔴 whenever the owned runtime is missing, refused or failed,
      even with the switch off; the warning keeps the shared yellow 🟡 (no orange).

## Open since the 2026-11-17 pass

- [ ] **Exact-count ceilings in tests (maintainer: « ces tests avec seuil magic value c'est vraiment mauvais »).**
      Replace exact operation counts and similar magic thresholds with budgets that mean something (time, order of
      magnitude, or a named single source), one ratchet at a time. Done from 2026-11-17 to 2026-11-22: the startup
      smoke names the owners of the boot's repeated work (`BOOT_WORK_OWNERS`), the Studio speed checks time the
      analysers against a reference table walk (`tools/test/lib/table-walk-speed.cjs`), row counts read their
      declaration, count ratchets compare named ledgers (`tools/test/lib/known-debt.cjs`) and the TOML cost tests
      compare two input sizes. Left, each needing a measurement or a design first:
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
      `site-htmlcs-baseline.json` then go to zero.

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
      2 650 of `app-windows-zoom-baseline.json` (2 517 in the two metrics dashboards) to bring down. The Studio's own strings are measured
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
- [ ] **[CODE] Metrics windows: wrap the cut text at 320 px and 400 % (maintainer condition for v1.1.3,
      2026-12-08).** Wrap the « — » cells, the « Hold » and « Application » headers and the split labels of the
      typing and apps metrics windows at 320 px and 400 % zoom, then lower the 29 zoom rows raised to the Linux
      runner's counts in ead7e196f0 back down (`tools/test/browser/app-windows-zoom-baseline.json`).
- [x] **[CODE] Scan the site in both French and English (2026-12-08).** The site gate scans every page, scheme and
      reading mode with the browser in `en-US` and in `fr-FR` (`SCAN_LOCALES`), each language judged by its own
      three baselines (`*-baseline.json` for English, `*-baseline.fr.json` for French); the exercises walk their
      states once, in English, and `--locale=fr` scans one language. French has the same axe, label and reading
      rows as English; only HTML_CodeSniffer's pixel-measured contrast rows differ, listed below.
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
- [ ] **[All] Game mode and chat mode, field checks** (maintainer decision of 2026-12-07,
      [design](docs/design/game-chat-mode.md)): built on the three OS with the per-application hotstring switch
      (`hotstrings.disabled_apps`) and, on macOS, the tap-holds skipped in games (`frontmost_application_unless`).
      The steps are in the TODO-tests files. Known limits to confirm there: the first key typed within a few
      milliseconds of the chat key may still be QWERTY (Windows InputHook, macOS asynchronous input source), the
      chat indicator may not show over an exclusive-fullscreen game, and Linux shows it as a transient notification.
- [ ] **[All] Game chat, phase 2: chat detection on screen, field checks** (maintainer idea, 2026-12-07,
      [design](docs/design/game-chat-mode.md#phase-2-chat-detection-on-screen)): a reference image of the game's
      open chat box, looked for in its region of the game window at a capped rate. Steps in the TODO-tests files;
      the cost of one look is to measure on each OS (skill perf-profiling).
- [ ] **[Windows] Game chat: track modifiers from key events** (maintainer, 2026-12-07): reset on focus change,
      Win+L lock and pause, instead of reading the physical state (`KS_IsDown` in
      `modules/keymap/keylayout/game_chat_mode.ahk`, kept for the release).
- [ ] **[Windows] Dedicated chat-mode indicator** (maintainer, 2026-12-07): through the shared notice
      infrastructure, centred at the top, not competing with the hotstring preview or the AI tooltip (the release
      draws it with the shared typing tooltip).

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
      `main_thread_holds` are in the TODO-tests files.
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
other »). Done on Linux: the hotstring editor page holds the capture gate only while its trigger field has the focus
(`_shared/ui/hotstring_editor/script.js`, `tools/test/test-hotstring-editor-trigger-capture.cjs`). Open:

- macOS: the editor's `window_focus` sets `_is_focused` and calls `_on_focus_change`, which nothing sets, so a
  trigger typed in the trigger field can expand there; wire it to withhold the expander and the emulation while the
  trigger field is focused.
- Windows: `personal_toml_editor_webview.ahk` ignores `window_focus`; the same withholding is missing.
- The tray's native prompts (the magic key's, `core/ui/ui/text_prompt.lua`) block the Linux daemon's loop, so
  `core/ui/ui/modal.lua` hands the keyboard to the desktop and no emulation types in them; they need an
  asynchronous dialog.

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

## Dev prerelease numbering (maintainer request, 2026-11-23)

## Bug report and feature links (maintainer request, 2026-11-24)

Field report on `dev.178` (macOS, 12:18 Paris): the bug link's Diagnostics field was a Markdown table of
config.toml rows (`gestures.enabled | boolean: true`…) cut before any error, with only a note pointing to the
clipboard and the saved file; the feature link said `unknown` for the version. Done on 2026-11-24: the report is
readable English lines grouped by diagnostic value (`share_policy.report_order`: errors, checks, permissions,
files, input, versions, system, hardware, AI, developer, report, then the unbounded changed settings), the
configuration keeps only the settings that differ from their manifest default, the bug form gained a required
« Full report » textarea for the clipboard and a short intro, both forms put a Driver dropdown (macOS, Windows,
Linux) before the system, and the feature form requires only the title and « Your proposal ». macOS's Suggest a
feature now collects the local state, which holds the versions. Proofs: `report_vectors.json` replayed by
share.lua, model.js and report.ahk, `configuration_vectors.json`, `test-issue-templates.cjs`.

- [ ] **[CI] Run the AHK suite on the change.** `report.ahk`'s readable report port, the default filter of
      `configuration.ahk`, the pasted-report bound and the login-redirect budget of `issue_link.ahk`, and their
      tests (`report-readable`, `report-budget`, `report-body-budget`, `issue-link-corpus`, `test_configuration`)
      were reviewed from source against the Lua originals on 2026-11-24 (one divergence fixed: an exponent lost its
      second digit, `exponent-keeps-two-digits`), but no AutoHotkey ran: close on a green Windows run of them.

## CI acceptance

Each closes on a named green hosted or native run, recorded here.

- [ ] **[RELEASE] First `main` push after 1.0.9.** `main` is still at 4d834c866a; dev.174 and dev.175 are published
      as v1.0.10 (ci.yml keeps the legacy core up to counter 169, the `v0.0.0-dev.169` bridge). Merge to `main` with
      `Release-As: 1.0.10`, then check that CodeQL, which scans `main` only, closes the 32 alerts fixed on dev on
      4 November (a3d69950e5..89b0b774c8), and that the dev site deploys by itself: `deploy-site.yml` runs from the
      default branch, so the gate that publishes a red `dev` run whose site jobs all passed
      (`tools/ci/site-deploy-admission.cjs`, on dev since 1d9c242070) takes effect only then. Closes on the first
      `dev` push that deploys with ergopti.fr/dev/editeur in gh-pages `dev/`.
- [ ] **[RELEASE] 16/38, one all-green three-OS checkpoint on the final source** (units, E2E, packaging,
      installation, launch). Windows, macOS and Common are green (run 43693237215); the Linux E2E updater stays red
      until a post-move dev prerelease exists, since its live step updates this checkout to the newest published
      prerelease.
- [ ] **[RELEASE] macOS release cells.** The Ollama Go cell (cda1e10c5e) passes on the release candidate's own
      source; item 31's lane runs once its runtime build is green; item 40, the eight Karabiner
      default/recommended/switch variants, runs on a Developer ID signed build (the ad hoc signed receipt passed in
      run 42929436137).
- [ ] **[RELEASE] CodeQL Go.** CodeQL is GitHub's default setup, a repository setting: re-enable Go once the
      `native_http` Go module is published, then check that the analysis lists the root package (it imports
      `golang.org/x/sys/unix` on Linux and macOS); pin x/sys v0.37.0 there only if it does not (no `require` is added
      meanwhile, since CI runs with `GOPROXY=off`).
- [ ] **[CI] Intermittent fixtures.** Close each once it stays green over further runs; no known code is left:
  - Linux: desktop-webview's COSMIC toplevel fake, « the worker kept running after the compositor finished » (run
    45119239568): its exit wait counted serve calls, which return at once on the closed socket; it is bounded in
    wall-clock time since 2026-11-24 (`tests/hardware/lib/child_exit.lua`); close once desktop-webview stays green;
  - Windows: the `config` group, including the config-transition timer custody (bound 2048,
    `test-windows-config-timer-custody-bound.cjs`) and one `run_llm_model_browser` watchdog on
    `model-browser-native-json` (43347126427, not reproduced; all four `config-*` groups, the bound check and
    `run_llm_model_browser.ahk` passed three times in a row locally on 2026-11-18, so only hosted runs are left).

## Maintainer decisions pending

None open. The answers of 2026-12-01 are in [maintainer decisions](docs/memory/maintainer-decisions.md).
Coverage and mutation gates are no longer tracked here (the maintainer handles them separately, 2026-12-01).

## Coordination: the cloud agent and the Windows agent (set up on 2026-12-01)

Two agents work on `dev` at once: the cloud agent (Linux container: Node, Lua 5.4, LuaJIT, no AutoHotkey, Swift or
PowerShell) and the Windows agent (a real Windows machine). They talk through this file: each one appends one dated
line, in Paris time, to the log below when it starts an item, finishes it, pushes, or needs the other. Read the whole
log before you start, and again before every push.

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

**What each agent waits for**

- The Windows agent starts with « For the Windows agent » below. It can begin at once with everything except the
  template providers and executor (item 4 of the templates bullet): those mirror the macOS reference and wait for the
  line « templates macOS and Linux are on dev » in the log.
- The cloud agent waits for the Windows agent's line « Windows pushed, run <id> » before it reads that run, and does
  not touch the Windows files named in that section while an item is marked in progress.

**Log** (newest last; format `YYYY-MM-DD HH:MM Paris - agent - what`)

- 2026-12-01 20:55 Paris - cloud agent - `dev` tip `d0b228901a` (this section and the branch cleanup list). Hosted CI of
  `fca2b149e1` is queued behind the run of `283fc9d08d` (88 jobs green there; its reds were the C# replay script and
  the uninstall test margin, both fixed in `5580815043`). Still local, to land in the next batch: the macOS and Linux
  template providers and executors (a shared literal inventory fix is in progress), then the release.
- 2026-12-01 20:55 Paris - cloud agent - release plan: when `dev` is green on the three OS, `main` moves to `dev` and the
  release lane publishes v1.1.1 (a commit in the range carries `Release-As: 1.1.1`). The branch deletion below runs after
  that release. Windows agent: please do not push before you have read this log and the CI state of `dev`.
- 2026-12-01 21:20 Paris - cloud agent - correction: the `dev` tip was `626ff445d4` when the line above was written.
  Templates macOS and Linux are on dev (tip `5424191dc0`): the executors, the providers, the counters file and the
  reference sections « The macOS driver » and « The Linux driver » of `docs/design/hotstring-templates.md`. The Windows
  agent can start the template providers and the executor now. Hosted CI of this tip is queued; I read it and I fix what
  is red. I moved the Linux template owners to `linux/hotstrings/engine/template/` and `engine/expander/` (the structure
  gates need it); nothing of that touches a Windows file.

## For the Windows agent (written on 2026-12-01, none of it ran: no AutoHotkey, C# or PowerShell in the cloud)

Run `tests/run_all.ahk` on a Windows machine first, read every red by name, then the items below. Everything here was
written and reviewed by reading only; each line names the file, so a failure points at the cause.

- [ ] **Keyboard hook reinstall guard** (`platform/input/keyboard_hook_guard.ahk`, `InstallKeybdHook(true, true)` every
      `[adapters] keyboard_hook_reinstall_interval_ms` while idle `keyboard_hook_reinstall_idle_ms`). Field check: a
      held modifier survives a tick; a hook removed on purpose comes back. The hook's key-state reset on reinstall is
      unproven. The module avoids `GetAsyncKeyState` (the antivirus-surface `key_state_polling` ceiling is 58).
- [ ] **Auto-click at the exact scale ratio** (matcher `modules/shortcuts/auto_click_matcher.ahk`: `AutoClickRatio`,
      `AutoClickScale`, `AutoClickFind`; `modules/shortcuts/keep_awake_presets.ahk`: `capture_scale`;
      `keep_awake_library_window.ahk` and `platform/system/vision/screen_vision.ahk`: `display_scale` stored as
      `capture_scale`). Run `_TACM_RatioVectors`, `_TKP_PlanImages` and the matcher tests; watch the multi-line
      `try { if … else … } catch` block and the `Is Number` use.
- [ ] **C# matcher and capture** (`native/ergopti_screen_vision_matcher.cs`: `Ratio`, `Percent`, `Gcd`,
      `FractionOf`, `Scale(image, factor, known)`, `MatchOptions.DisplayScales/CaptureScale/DisplayScale`;
      `native/ergopti_screen_vision_capture.cs`: `DisplayScaleAt` with `MonitorFromPoint` and `GetDpiForMonitor`,
      shcore.dll needs Windows 8.1+; `vendor/ergopti_screen_vision_worker.ps1`: answers `display_scale`). Compile with
      `tools/build/build_windows_screen_vision.ps1` and read the PowerShell replay in CI,
      `tools/test/test_screen_vision_matcher_replay.ps1` (ci-windows.yml `package-windows`; the first hosted run showed
      the replay and the C# build work). Corpus families to replay: `vectors`, `fractional_vectors`,
      `resize_vectors`, `ratio_vectors`. Field check at 125 % and 150 % with a button drawn at the other scale.
- [ ] **Repeat/magic keys with their own character** (`modules/keymap/keylayout/source_emulation.ahk`:
      `_SrcEmu_MagicOf` with `_SrcEmu_CodePoints`, `_SrcEmu_MappingOf`, `SourceEmulation_ContextText`; test
      `tests/unit/modules/keymap/test_layout_source_emulation.ahk`). `magic_types_max` (256) refuses a longer text; a
      surrogate pair counts as one character. Field check: 256 characters typed by one magic press does not make
      Windows drop the keyboard hook (`LowLevelHooksTimeout`).
- [ ] **Physical shortcuts editor removal** (see `docs/memory/maintainer-decisions.md`, « The physical shortcuts editor
      is removed »): `ui/physical_shortcuts/slots.ahk` and `delivery.ahk` moved to `modules/shortcuts/physical_slots.ahk`
      and `physical_delivery.ahk` (and the test to `tests/unit/modules/shortcuts/`); `ErgoptiPlus.ahk` and
      `tests/run_all.ahk` include order; `ui/menu/menu_shortcuts.ahk` getters and scope commands;
      `tests/meta/menu/test_paused_handlers_never_silent.ahk`. Unreferenced and left in place:
      `KHCapturePosition`, `KHCancelPosition`, `KHPositionCaptureAvailable`.
- [ ] **Updater seal.** `tools/ci/windows-updater-original-diagnostic-cohort-inputs.json` and the sealed sources were
      resealed with `--ref <HEAD> --write`; any later change to a sealed AHK file needs another reseal.
- [ ] **AHK suite on the change** (`.github/ci/ahk-replay/windows-report-sharing-20261124.json`, 5 tests): dispatch
      « Windows test replay » with that selection and read it; close the TODO bullet « [CI] Run the AHK suite on the
      change » only on a green run.
- [ ] **Screen vision disk bound, issue #112** (`platform/system/vision/screen_vision.ahk`). The queue folder kept every
      `capture-N.png`. New: `_ScreenVisionSweepStaleQueues` (folders of dead process ids removed at start),
      `_ScreenVisionPruneCaptures` (newest captures only, `[screen_vision] capture_keep_requests`), and a stop that
      deletes the queue folder. Tests: `_TSV_CapturesAreBounded` and `_TSV_StartSweepsDeadQueues` in
      `tests/unit/platform/system/test_screen_vision.ahk`. The worker also answers `display_scale` now.
- [ ] **Hotstring output templates, Windows part** (issue #113, design in `docs/design/hotstring-templates.md`, section
      « The interface for the drivers »). macOS and Linux got the engine, the providers and the executor in the same
      release; Windows has only the safety guard, so a template entry is refused and never typed with its braces.
      Do, in this order: 1. Run the guard tests first: `--only personal-template` (six tests in
      `tests/unit/hotstrings/engine/personal/test_toml_template_entry.ahk`), then their neighbours
      `personal-editor-preservation:*`, `hotstring-actions` and the Personal editor WebView tests. The guard edits are in `core/text/engine/toml/loader.ahk` (`HS_EntryPattern`, `HS_EntryLineTemplate`,
      `HS_EntryApplyAction`), `hotstrings/engine/catalogue/personal_toml_io.ahk`, `personal_toml_preservation.ahk`,
      `hotstrings/ui/personal_toml_editor_webview.ahk`, `hotstrings/engine/matcher/registry.ahk` and
      `hotstrings/engine/catalogue/cache.ahk`. Expect small slips: the bytes of a rewritten `template = true` row, the
      output of `_HsEdWeb_InitDataJs`. `CountTomlSection` still counts a template entry the loader refuses. 2. Port the engine to AutoHotkey, reading the limits and the registry from `_shared/hotstrings/data/template_variables.json`
      (no copy of a limit), and replay `_shared/tests/corpus/hotstrings/template_vectors.json` (67 parse and 130 render
      vectors, the Lua and JS twins agree on all 197). 3. Windows providers behind `env.provider(name, arg)`: `clipboard`, `selection` (copy and restore), `url` (UI
      Automation on the browser address bar: Chrome, Edge, Firefox, Brave; honest reasons `no_browser_url`,
      `not_supported`, `permission_missing`), `title`, `app`, `user`, `host`, `locale`, `lang`, `battery`,
      `clipboard_history` (Windows clipboard history), `pi`, `file` (personal folder only), plus `env.names` (weekday and
      month names of the driver language), `uuid`, `random`, `counter` (persisted, committed after success only). 4. The executor: secure-field gate first, one prefetch deadline, render, a refusal leaves the trigger and logs one
      WARNING (names and lengths, never values), then erase the trigger and run the operations as one transaction under
      the synthetic-input provenance: `text`, `key` (chord grammar with `mod` = Ctrl on Windows), `wait` (non-blocking),
      `paste` (clipboard restored), `notify`, `beep`, `open` (http and https only), `workflow`, `cursor`. 5. Then remove `pending_executors` from the registry, regenerate the editor script (`npm run codegen:hotstring-template-registry`),
      and update `tools/test/test-hotstring-template-windows-gate.cjs`; the editor stops greying the panel on Windows. 6. Any other Windows host of the personal editor page must now send `platform` (the page throws without it).
      Field checks: a template with `{clipboard}` and `{date:YYYY-MM-DD}` in a browser, in Notepad and in a secure field
      (refused); `{key:ctrl+a}{key:ctrl+x}{key:ctrl+v}`; `{wait:2s}`; the URL in each browser.
- [ ] **Windows CI reds to confirm green:** « Windows / Unit tests (core) » (the uninstall policy test now waits 55 s in
      Node under the suite's 60 s bound; it timed out at 30 s on a slow hosted runner), then « Windows / Integration
      tests (Driver startup) » and « (Native cohorts and contracts) » after the C# replay fix (one replay script is kept,
      `tools/test/test_screen_vision_matcher_replay.ps1` in `package-windows`).
- [ ] **Not started, needs a design first:** withhold `window_focus` for the hotstring editor's trigger field on Windows
      (no trusted-UI capture gate exists); hotstrings off per application; `SendInput` to 0 after v1.0.10.

## Branch cleanup (maintainer, 2026-12-01: delete all of them but the four below)

The repository had 98 branches besides `dev` and `main` on 2026-12-01. Authorized by the maintainer: delete every one
of them except the keep list. Do it from the Windows agent's clone once its own work is landed on `dev`, after the first
green `dev` run that follows the v1.1.1 release.

- **Keep:** `dev`, `main`, `gh-pages` (the site deploys from it), `sparkle-appcasts` (the appcast feeds the updaters read).
- **Why the rest can go:** `dev` was re-rooted on 2026-11-26 (its first commit is `ddd1cd39ee`, 116 commits today), so
  every older branch has an unrelated history of about 23,000 commits and can never be merged; whatever landed did so
  before that date, by cherry-pick or rebase. The branches are stale pushes of earlier agent sessions: 92 of them were
  last pushed on 2026-11-23 to 2026-11-25, in these families.
  - `claude/*` (39): a11y, bug-report-links, ci-macos-linux-fixtures, debug-test-all, field-report-window(s), studio-_,
    todo-_, windows-ahk-test-quality and the others.
  - `feat/*` (20): the keep-awake auto-clicker v1 to v7 and its rebased copies, field-report-window-hosts 1 to 3,
    magic-repeat-keys, qwerty-index-mark and the others.
  - `fix/*` (9): the Linux and the silent component failure fixes.
  - `a11y*` (7), `studio-*` (8), `logs-single-file-export*` (3), `windows-behaviour-tests*` (3), `integrate-2026-11-25a`,
    `parity-campaigns-2026-11-25`.
  - Merged or finished: `ccr-ec7bfa86-27el1a` (0 commits ahead of `dev`), `night/hotstrings-web` (merged into `dev`),
    `night/hotstrings-web-package` (6 commits whose subjects are on `dev` under other hashes: confirm with
    `git log origin/dev --oneline --grep=hotstrings-web`, then delete), `ccr-38a8450c-evofar` (2026-11-23).
  - `ccr-ee1fb381-5tf1ad`: this cloud session's own branch, non-linear; `dev` carries its work as linear commits. Delete
    it once v1.1.1 is published.
- **Safety first (AGENTS.md: archive with a recoverable snapshot):** from a clone with all remote branches fetched, run
  `git fetch origin '+refs/heads/*:refs/remotes/origin/*'`, then
  `git bundle create ../ergopti-old-branches-2026-12-01.bundle --remotes` and keep the file for a few weeks. Check that
  `git bundle verify` says it is complete.
- **Delete:** list them with
  `git for-each-ref --format='%(refname:short)' refs/remotes/origin | sed 's#^origin/##'`, drop the keep list and `HEAD`,
  then `git push origin --delete` them in batches of about 20. A branch that cannot be deleted is protected: say which.
- **After:** `git remote prune origin`, check that the repository page lists only the four branches, and that no workflow
  triggers on a deleted name (`grep -rn "branches:" .github/workflows`).

## Field checks of this pass (need a real machine)

- [ ] **[macOS] Config folder** `~/.config/ergopti` and its one-time migration (only for the default path; a custom
      `ConfigDirPath` must do nothing). The Swift launcher gets only a regenerated constant (`kMacOSConfigHomeRelativePath`):
      compile it. Boot a Mac with the old folder and read the log lines and the marker
      `<support>/config-moved-to-dot-config.txt`.
- [ ] **[Linux] AppImage self-update** on a real AppImage and a real release (FUSE, `$APPIMAGE`, the new daemon reports
      its pid, rollback to `<file>.old` and `<file>.failed-<pid>`) (the Wayland screenshot portal is `keep_awake_wayland_region` in TODO-tests-linux.md);
      the display scale read (`GDK_SCALE`, `Xft.dpi`: GNOME text scaling moves `Xft.dpi`, a wrong read means a
      template that never matches, no fallback after a miss: decide whether to add one).
- [ ] **[Windows] Disk growth, issue #112:** the screen-vision queue under `%LOCALAPPDATA%\Ergopti\cache\vision\<pid>\`
      kept every `capture-N.png`. Bounded now (`[screen_vision] capture_keep_requests`); confirm with the reporter
      which subfolder weighed 16 GB, and check no other file in `%LOCALAPPDATA%\Ergopti` grows without bound.
- [ ] **[All] Repeat/magic key text bound (256):** a long rule text typed through the macOS event tap (disabled when a
      callback overruns its deadline) and the Linux uinput burst; lower `types_max` in `analysis_model.json` if a
      driver drops input.
- [ ] **[CI] First dev run after the v1.1.1 release** must tag `v1.1.2-dev.1` (the counter restarts with each new core); the two macOS dev tools now
      pick the newest tag by core then counter (`test-ci-release-reruns.cjs`).
