# Structure migration: resume point

This file is the single place to resume the phase 2 structure migration
(docs/design/structure-plan.md) from this branch alone. It is updated in the
same commit as each step or checkpoint. Times are Paris time.

## Where things stand (2026-12-14)

- S01 to S30 and S32 to S34 are on dev (S28 in `7c8ee55f6f..c478f09635`;
  S29 in `052508aeb8..2c47d145ff`; S30 step 5b87362ca5 and its follow-up;
  S33 step 85f3aa0e6b and its follow-up; S34 step b04f0b8cdc and its
  follow-up), and so is the `linux/install` split (f7d7034bef: the udev rule and the
  modules-load file in `install/uinput/`, 20 entries). S31 is gone as a step:
  the retired `linux/modules/README.md` now rides with the last step that
  moves a file out of its folder (S35, updater), and the Linux auto-click and
  OCR capture actions, which had no home, go to `shortcuts/engine/actions/`
  in S33. S35 emptied `modules/`, `ui/` and `infra/` in every driver and
  retired the Linux modules README. S38 was the last step: phase 2 is
  complete and its TODO item is closed. Step keys are names
  (`--from layouts --to layouts`), not S numbers.
- S35 to S38 are committed on `fix/todo-structure2` with their
  follow-ups; they land after the v1.1.5 qualification, since a dev push
  cancels its CI run.
- What S38 taught:
  - a local copy of the test runner's preamble (a scratch runner) carries
    the old support module names too: update it before reading a mass
    failure as step fallout;
  - test-owned literals under `tests/support/` name test files, so the
    pinned-read gate exempts them as it exempts `tests/fixtures/`.
- What S37 taught:
  - the Linux hardware runners find the driver from their own location
    (`dirname "$0"/../..`, `Path(__file__).parents[N]`, `__dirname`), so a
    move one folder deeper needs one more level in each; the step changes
    `.parent` to `.parent.parent` for the hardware root but leaves the
    driver and repository hops alone;
  - hardware-rooted joins (`HERE / "x.lua"`, `path.join(hardware, "x.py")`,
    `HARDWARE + "x.c"`) and fixture name lists carry bare names: the step
    misses them, and a scan of bare moved basenames must include one-letter
    extensions (`.c`, `.h`).
- What S36 taught:
  - a fixture moved one folder deeper keeps its `A_ScriptDir . "\..\.."`
    and `$PSScriptRoot` sibling paths: the step rewrites `#Include` lines
    only, so add the extra `..` by hand and run the fixture directly;
  - tests that join `"\tests\fixtures\" . Name` carry bare names the step
    cannot see, and renamed ones (`layout_row_*` became `layouts/row_*`):
    pass `fixtures\<feature>\<name>` and join from `tests\`, which also
    keeps the pinned-path gate from reading the feature segment as a driver
    source (that gate now exempts any literal under `fixtures/`).
- What S35 taught:
  - when a move empties a folder, the step rewrites the folder's own name to
    the new home of its last file: `windows/adapters` became
    `windows/updater/adapters` and `ui/menu` became `updater/ui` in comments,
    synthetic gate paths and the frozen menu census. Scan the added lines for
    a rewritten path that names a folder rather than a moved file, and
    rebuild the census from the exact file moves only;
  - a Lua test fixture that built a bridge module name as
    `"ui." .. app .. ".bridge"` now asks the webview manager
    (`_bridge_module_for_test`), so the next bridge move cannot strand it;
  - Lua doc comments start with `---`, so a `-U0` diff reader that skips
    `---` lines as file headers misses them: match `--- a/` instead.
- What S34 taught:
  - the plan sent the macOS one-shot Shift adapter to `tap_hold/` root, where
    the OS-purity ledger counts it, and a one-file `tap_hold/adapters/` breaks
    folder bounds: it lives in `keyboard/adapters/`, and the move map and
    rewrite records name that home;
  - a step can empty a top-level folder (S33 emptied `windows/infra` and
    `linux/adapters`): the tests that scan it by name throw, so drop the name
    and check that the files' new homes are scanned instead;
  - synthetic paths in a gate (`windows/ui/menu/f.ahk`) are rewritten like
    real ones; restore them when the folder they describe still exists.
- What S33 taught:
  - path fragments joined piecewise (`path.join(..., 'modules', 'shortcuts',
...)`) and renamed test files (`test_workflow_model.ahk` became
    `workflows/test_model.ahk`) escape the step; scan the old stems of every
    renamed source, comments excluded, before committing the follow-up;
  - a feature folder named like a layout-package path (`shortcuts/menu.ahk`)
    makes the pinned-path gates see temporary package fixtures as driver
    reads: those gates exempt the package path by name, with the reason;
  - the Windows test category regexes follow the move: Take note stays in
    keymap-gestures through a negative lookahead in hotstrings-shortcuts.
  - `windows/shortcuts/native/ergopti_lua_export.c` keeps its old header
    path: its bytes are the fingerprint of the committed export host, so the
    header changes with the next CI rebuild of that executable;
  - the step rewrites the native menu census oracle, so its magic editor
    rename follows the oracle's new spelling;
  - the folder gain appends the feature to any list that names two trees,
    values included: S29 and S33 had made `layouts` and `shortcuts` NUL
    modes of test_native_editor_completion.ahk, and S30 and S33 had widened
    two Linux config paths. Review every appended list in the step diff.
- What S30 taught:
  - a Lua prefix sweep over `modules.keystats` or `modules.shortcuts`
    becomes a `MODULE_FAMILIES` entry listing today's module names, which
    the step respells (helpers.in_module_family);
  - a file with no function (a constants class) is read with
    `_DriverClassFileSource`; a sibling include joined onto another owner's
    folder is a piecewise path the step cannot see;
  - shared Lua contracts read Windows files by hand
    (`clipboard_events_contract.lua`); tools named `infra/json.ahk`, stale
    since the core/text step;
  - macOS tests that spawn a child Lua (`hs274_persistence_test.py`) need
    the real runner's `LUA_PATH`: under a scratch runner they fail on
    `tests.lua.core.runner_home`; `test_reader_histogram_multiplicity.lua`
    fails alone before and after the step (its stub logger lacks `info`
    when it is the first to parse the timings registry).
- After every step, run the path-keyed ledger gates the runner does not run:
  `test-no-pinned-source-reads.cjs` (a rename shows as N fixed and N new
  entries: swap them), `test-ahk-ai-runtime-boundary.cjs` (its
  `--update-baseline` refuses renames: map the paths by hand),
  `test-driver-tree-parity-ledger.cjs` and `test-source-run-single-owner.cjs`.
- What S29 taught:
  - the Linux X11 group worker is spawned by a path joined onto
    `Paths.driver_root()`; its unit test and hardware runner spelled
    `adapters/` by hand;
  - `layouts` is a settings section too: SECTION_FOLDERS, not
    REQUIRES_PLATFORM;
  - the base names `layout.ahk`, `parser.ahk` and `catalogue.ahk` gain a
    second owner: read by a symbol the file defines
    (`_DriverSymbolFileSource`), before the step;
  - the macOS `test_registry.lua` takes more than five minutes on /mnt under
    WSL and passes (118 cases): not a hang.
- What S28 taught:
  - macOS fixtures gave the bridge config paths under
    `tests/unit/platform/remap/`, a folder the step emptied, and the bridge
    refused init on the missing prefix; the native Karabiner diagnostic read
    `data/` beside `runtime/config.lua` (fixed in 7dffd9d1bd);
  - a synthetic fixture path equal to a moved file is rewritten too: give
    fixtures names no real file owns;
  - `git status` in the worktree while a step applies takes the index lock
    and kills the apply half way: run no Git command there until the runner
    exits;
  - a dev commit can leave `npm run gen` dirty (e7cf1bea83 moved the AV
    patterns the corpus generator escapes to a `ledgered` list): fix the
    owner in its own commit before the step;
  - AHK tests joined `"\platform\remap\"` from pieces and matched
    `#Include remap/<key>.ahk` text: read the aggregate's includes by base
    name, never a folder spelling;
  - the folder gain added `keyboard` to the Windows `core` lot and to
    REQUIRES_PLATFORM; `keymap-gestures` kept naming `platform/remap`, and
    `[keyboard]` is a settings section (SECTION_FOLDERS);
  - the macOS `core` lot had its `tests/unit/infra/` entry replaced by
    `tests/unit/keyboard/engine/`, which missed the coexistence test moved to
    `tests/unit/keyboard/`;
  - reds of this host that are not step fallout: the Kana native tap-key
    probe (real OEM8 state), the Linux FIFO reload case on /mnt as root,
    `test-linux-ci-evidence` and `test-features-manifest-no-drift` (makensis).
- What S32 taught:
  - the folder gain put `onboarding` in REQUIRES_PLATFORM of
    `test-source-trees-are-scanned.cjs`; `[onboarding]` is a settings section
    (the feature manifest), so it goes to SECTION_FOLDERS instead;
  - the Windows `TEST_MODULE_GROUPS` gain put `unit/onboarding` in `core`;
    its tests were `ui` tests, so `ui` names it and `core` does not; the
    macOS `ui` lot names `tests/unit/onboarding/` (Linux `ui` is the
    catch-all);
  - `macos/data/` empties: the synthetic self-check of
    `test-hardening-b-no-user-data-under-driver-dir.cjs` spells a made-up
    `macos/data` folder and is restored after the step;
  - dev left `docs/platform-parity-table.md` stale twice before the step
    (regenerated in their own commits, 9543de0329 and ed69615ea0); a
    commit hook that fails on a dev red (a behavior owner's source review)
    blocks the step commit: reset to the fresh dev and run the step again
    rather than mixing dev's fix in;
  - S27 missed a Python hardware check that joins the launcher path from
    pieces (`run_managed_ollama_route_plan.py`, fixed in 6d389e9c51): grep
    the moved file's base name, not only its paths;
  - reds of this host that are not step fallout: the pinned-read offender
    `unit/layouts/engine/registry/test_emulation_hotkeys.ahk` (dev
    0840531043), the macOS field-run contract (needs python3), the Linux
    shell messages test (Git Bash quoting) and the macOS source guard read
    meta test, which exceeds five minutes on /mnt under WSL.
- What S27 taught:
  - `linux/bin/` stays: it is the gitignored native output folder
    (`libergopti_archive_publication.so`, the proxy relay) of the checkout,
    the build tree and every installed payload. The step's folder rewrites
    (`linux/bin` to `linux/install` in install.sh, the build scripts,
    .gitignore and the packaging tests) were dropped by hand: they would
    have moved a published payload layout and half of its readers
    (`${SRC_DRIVER}/bin` is not rewritten);
  - installed paths `<prefix>/bin/ergopti-hotstrings` name the standalone
    launcher an installer writes, not the moved file, and keep their
    spelling; only the checkout reads moved (start_at_login.sh's source-run
    branch, its test, the launcher guards, README and developer-mode.md);
  - `linux/install` now holds 21 entries, one over Rule B, and no later
    step moves a file out of it: the bounds ledger names it as oversized
    until a split (the native build helpers are the obvious group).
- History (2026-11-18): S01 to S25 are on dev (S23 clipboard, S24 diagnostics and S25 gestures
  landed on 2026-11-17). S26 (hotstrings) is built on
  `fix/windows-pc-2026-11-17` (2026-11-18, 16:40), with its preparation and
  follow-up commits, and waits for its CI proof; S27 (install) is next. The
  sections below are the history of S01–S20 and stay for their lessons.
- What S26 taught, on top of the S21/S22 list below:
  - the apply step refuses a base-name read (`_DriverFileSource("x.ahk")`)
    of a file the step renames into a name another file holds
    (hotstring_engine.ahk → engine.ahk, hotstrings_config.ahk → config.ahk,
    hotstring_registry.ahk → registry.ahk): read the owner of a symbol it
    defines instead, before the step;
  - a `^modules%.<feature>%.` sweep becomes a `MODULE_FAMILIES` entry in the
    driver's test helpers, read through `helpers.in_module_family`;
  - the folder gain adds the new top folder to the Windows `core` group, and
    the old nested alternation `unit/modules/(hotstrings|…)` matches nothing:
    rewrite the owning group by hand and drop the gain; the macOS lots
    (`modules`, `ui`) and the Linux dotted group assertions need the same;
  - JS checks that hold a Lua module or a dotted test name inside a larger
    string (`menu-native-personal-info-binding.cjs`,
    `test-hotstring-output-tokens.cjs`) and log-tag patterns in
    `sub_files.toml` are not rewritten;
  - `test_user_hotstrings.ahk:359` (DirDelete after the worker cancel) can
    fail under a parallel load and passes alone;
  - on a Windows PC shared with another clipboard user, the native
    `SendInstant native post-receipt copy` and `copy after snapshot` cases
    fail before the step as after it; under WSL without a display, Linux
    `test_colored_menu` and `test_prompt_cancel` wait on a real dialog
    host, and the FIFO and permission cases fail on /mnt as root.
- What the S26 CI proof (run 44387793851) added:
  - the folder gain puts a settings-section folder (hotstrings) into
    `REQUIRES_PLATFORM` of `test-source-trees-are-scanned.cjs`; take it out
    and add it to `SECTION_FOLDERS` (metrics and shortcuts next);
  - a gained folder the shared tree also holds makes AHK tests' shared
    relative paths read as Windows pins (`test-git-mv-resilience.cjs` now
    resolves file pins in both trees);
  - JS checks that join a path from pieces or a template literal are never
    rewritten: read the owner with `tools/lib/driver-source-owner.cjs`;
  - Lua patterns on a chunk's file name and made-up `package.loaded` keys
    under a sweep prefix are not rewritten either; compare with
    `helpers.driver_module_path(name)` and keep fixture keys under the
    current sweep prefix;
  - a step that splits an oversized test folder needs the Rule B baseline
    lowered (`--update-baseline`);
  - `test_plain_native_cas_owner.ahk` failed once on a hosted runner: S26
    touches neither the test, its fixture nor the clipboard owner, so it is
    the known clipboard race, not step fallout.
- Local proof of S26 (2026-11-18): strict lint, format, AHK parse and
  encoding, literal inventory, pinned reads, corpus fields, folder bounds,
  tree parity, module matrix; AHK filters over the moved files (about 2,600
  cases); every moved macOS module (lua5.4) and every moved Linux module
  (LuaJIT) under WSL. Not proven here: the full JS suite (the host Node is
  22.16, `.node-version` pins 22.22.2), the macOS launcher and E2E lanes,
  and the cohort requalifications named in the commits. Next: a proof
  branch `ci/verify-structure-<shortsha>` with `os_lanes=all`.
- Run each step on the Windows PC with
  `ERGOPTI_STRUCTURE_PHASE=2 node tools/audit/structure/run-phase2.cjs --from <key> --to <key>`
  in an own worktree (one step takes 15 to 25 minutes); the runner now passes
  paths to Git in batches and tolerates the domain build stopping at
  build:linux, the step the host alone cannot run.
- The runner refuses a tree that `npm run gen` changes before the step: when
  dev left a generated file stale (the native theme data on 2026-11-17),
  regenerate it in its own commit first. Never commit the appendices
  `npm run audit:structure-plan` writes while steps remain: `repin.cjs` finds
  files an earlier step moved through the committed move map, and a map
  regenerated on a stepped tree no longer lists them (derived pins then stop
  the runner on `_shared/go/native_http/go.mod`).
- Then push a proof branch (`ci/verify-structure-<shortsha>`, its own
  concurrency group), dispatch `ci.yml` with `os_lanes=all`, and fix what it
  finds in follow-up commits after the step before landing. A full dev
  baseline is a `ci/verify-<sha>` run of dev (44000968901 on 3cbd759da7,
  44026055910 on bf3d258699); compare failing names per job
  (scratchpad `compare.py`), not job conclusions. Dev reds at the S23–S25
  landing: Data and source contracts (the behavior owner
  `windows/layouts/engine/keylayout/emulation.ahk` needs its
  source review since dev 1bad3747cf; the steps keep dev's pin), Test
  infrastructure (`static/layouts/visualisation/ergopti_v2.2.json` missing
  from `.prettierignore` since dev c75c95f487), Distribution and updates
  (field report collectors), Linux E2E network-ai; Windows runners
  sometimes time out spawning PowerShell (ETIMEDOUT), a runner flake. Dev baseline reds at the S21/S22
  landing: Linux E2E platform-metrics; Common Data and source contracts
  (behavior owner `windows/hotstrings/engine/matcher/engine_main.ahk` needs
  its source review, from dev 6436cc2d6c); a racy Windows llm case
  (`test_ollama_streaming.ahk:861`, WaitForSingleObject 0 returns 258).
- What S21/S22 taught, to check after every later step:
  - folder joins onto a scattered folder are respelled to the nearest common
    folder (Windows managed bootstrap `Directory`, PowerShell test roots);
  - Lua patterns and runtime-built module names are never rewritten
    (`source:match(".../x%.lua$")`, `"modules.llm." .. name`, chunk names);
  - a bare sibling file name in a file that moves into a subfolder becomes
    `../name`, wrong in a join;
  - the folder-gain widening of ratchet lists (OS purity, pinned reads)
    counts files that were never counted; name the moved files' folder only;
  - the macOS and Linux CI lots (`tests/support/module_groups.lua`) must name
    the new test folders, or suites change process and order-dependent
    leaks appear;
  - log tags follow module names: check `_shared/core/logger/data/sub_files.toml`;
  - the plan split a shell cohort that sources siblings by `$SCRIPT_DIR`
    (fixed with a `keep` rule in `rules.cjs` SPLITS before the step);
  - the Windows `TEST_MODULE_GROUPS` alternations gain the new top folder in
    every group that named an old one; `ui` comes before `core`, so name
    only the sub-folder each group owned (S24: `diagnostics/ui` in ui);
  - a scan of the driver's top `adapters/` folder loses each adapter a step
    moves into a feature folder (S23: the Linux port adapter presence test
    now lists every `adapters/` folder; the macOS shell-quote scan still
    names the old roots and keeps working only while they hold files);
  - nested alternations are not rewritten: `modules/(keymap|gestures)` in
    `TEST_MODULE_GROUPS` matched nothing after S25 and every Windows runner
    refused the gesture suites;
  - names the step never sees: dotted Linux test module names held by JS
    checks (`tests.unit.modules.gestures.…`), `pgrep -f` patterns of a
    renamed worker, `"\\..\\ui\\…"` doubled-backslash AHK reads, Swift
    test fixtures that build the path from two pieces;
  - a dev commit that lands during a proof can still name an old module
    (two Linux hardware runners after S23/S24): after each rebase, scan the
    lines dev added for old paths and module names of the moved files;
  - a rebase that conflicts on `behaviors.json` must keep dev's pins of
    owners the steps did not touch; re-pin only files the steps rewrote;
  - the source-tree scan gate counts a feature folder named like a settings
    section (gestures; later hotstrings, metrics, shortcuts) as a tree, so
    those names are not triggers of its platform rule (decided by the agent
    on 2026-11-17, to review by the maintainer).

## History (2026-11-14, 17:20)

- Branch: `claude/ergopti-todo-structure-phase2-night2`, from dev
  `0604ff954`, fast-forward only. The `-night` branch could not fast-forward
  onto dev after the S03–S12 landing rebase and is frozen, as is the older
  `claude/ergopti-todo-structure-phase2`. Never merge dev into a branch:
  rebase it, so each block lands linear (dev refuses merge commits).
- Steps landed on dev: S01+S02 (dev `209540443..98a7b2ff7`); S03–S12 (dev
  `ce39e07e3..0604ff954`, 115 commits, landed 16:37; dev push CI run
  43611195865).
- Landing flow (the coordinator, 2026-11-14): prove a block until its CI
  shows only baseline names; tell the coordinator one line before the landing
  rebase (the other workers hold their dev pushes); rebase onto the dev of
  that moment and re-run the steps; land if the full local JS and both Lua
  suites still match the baseline; the dev push CI is the check after.
- Next block: S13–S17 (platform/\*), built cleanly on `a8ae41f9` (the
  platform-domain rule of the OS-purity ratchet); local suites, then a proof.
- History of the S03–S12 block follows.
- S03–S05, proof 16 (run 43481259457): reds beyond the baseline in 7 Common
  JS jobs, Windows unit core and meta, Linux E2E network-ai. Local triage
  (full JS suite and both Lua suites against the night tip, which matches the
  baseline exactly) found these causes, all fixed on the night branch:
  - tools that name their driver as `path.join(root, 'macos')`, a variable
    driver piece, a single driver, a regex-escaped module or a
    `rawget(<alias>, "a.b")` key (`f0501dbc`, `325e8497`, `5a2605ef`,
    `20195e69`, `5f420497`); Lua tools proved by their requires
    (`1b5bfed2`); module prefixes completed by test helpers refused
    (`902adaa3`);
  - folder-gain lists written one element per line or as `(?:a|b)`
    (`abd4e8c4`, `5d9ce9e2`); fixture mkdir ladders (`e269c4a3`);
  - an included AutoHotkey test's `A_ScriptDir . "\..\x"` climbs from
    windows/tests (`8ac047d6`);
  - listed edits for synthetic or piece-wise paths: config migration vectors,
    path resolver source and folder chain, hs.fs.dir wrapper, port wiring join,
    locale layouts, input probe includes, i18n boot folder, network runtime
    tree, OS-purity exemption (`82519f95`, `0d741678`, `4ca11e1d`, `13f0012f`,
    `ef39e799`, `bcc05405`, `eadf5853`, `968a7315`, `00fb8335`, `c6901bc1`);
  - small test-source changes in the same spirit as the predicate: adapter
    compliance names modules and ports (`b84c04d6`), the compile guard's
    roots are counted from its table (`4006af3b`), the read interlock child
    mirrors its include layout at any depth (`cc1bae45`);
  - the shared literal baseline moves with a step, named in its commit
    (`84cebf24`).
- Proof 19 (S03–S05 on the tip): both Lua suites match the baseline
  exactly (the logger order leak is gone). Windows AHK changes are
  unverified locally (no AutoHotkey here); CI is their proof.
- Proof 21 (`…-proof-21` at `86de9408`, run 43514443381, S03–S05 on dev
  `26d5b73e`): two reds beyond the baseline, both fixed on night since:
  - Data and source contracts: the path-forms check expected the OS-purity
    edit again on a tree where it had landed, because that edit appends to
    its own text (`3d0d23e2`);
  - Windows unit core: the read interlock child copied the reader's ports
    sibling by its old name, file_system_ports.ahk (listed edit `3838a95a`).
- S06–S08, built locally on the S05 tip: both Lua suites match the
  baseline (six Linux case names embed the moved module path). The JS suite
  had 14 new reds, all fixed on night (`93ec1adc`..`812b987b`):
  - tools naming the Windows driver now follow its .ahk paths;
  - a bare Python `Path(__file__).parents[n]` in a moving file is recounted;
  - regex-escaped tool paths (`infra\/x\.lua`) follow their unique tail;
  - a scan list gains each new home once, never nested under another;
  - a join onto a scattered folder no longer widens to the driver root;
  - listed edits: the opaque admission fixture, the flatpak probe's
    installed path (`/app/lib/ergopti/…`), its portable runtime fixture;
  - five Linux tests find the network probes by module name.
- Installed-tree paths (`lib/ergopti/<driver-relative>`) are not read by
  the plan; later steps that move `ui/dialog_host.lua` or
  `modules/updater/manager.lua` need listed edits for those sites.
- A second S03–S08 build found four more tool paths (a `windows\\x\.ahk`
  regex, an `#Include` string in a tool naming `'windows/…'`, a bare path
  one named Lua driver holds, the source-run owner's joined pieces), fixed
  in `943d30cb`.
- Proof 22 (S03–S08, `…-proof-22` at `51601507`, run 43538289052): not
  landable. New reds, all fixed on night since (`75849616`..`ef524691`):
  - Windows unit meta: base-name lookups of a renamed file
    (`_DriverFileSource("network_info.ahk")`), folder scans of a folder the
    step takes files out of (`_DriverDirConcat("infra")`, now expanded to
    `_DriverDirsConcat(folder, homes…)`); three more meta failures fell
    outside the 5000-line log window and the artifact host is blocked here;
  - Windows unit core: fixture writes into a folder no DirCreate makes, and
    an `A_LineFile` climb in a test that moved deeper;
  - Ai and network: the trusted guardian controls stage the receiver on a
    base the plan cannot read (listed edit). A local check red in the
    baseline hid it: compare error tails of baseline-red checks too.
- S09–S12 built locally on the S08 tip: 14 JS and 6 Lua reds, fixed on
  night (tool regex and suite paths, join shape, driver-keyed blocks, gain
  scope, listed edits, role-based UI and adapter partitions in macOS meta).
- Later steps need listed edits once their input text exists: S14 (the two
  AT-SPI workers in `literal_appdir_contract.py`), S30 (`wpm_surface` in
  the focus audit's overlay detector).
- Proof 22 also failed Linux E2E network-ai (the runtime probe staged in
  platform/network; listed edit `8b08555c`). Since then: published records
  are never rewritten (`1e0244e6`, worker I's v1.0.9 class), unbraced shell
  paths follow (`4312b039`), the updater cohort pin of test_framework.ahk is
  requalified (`a52d1ecc`).
- Proof 23 (S03–S12, run 43564272171, cancelled 08:25 as not landable).
  New failing names, all fixed on the night branch:
  - Windows core, hotstrings, meta: the UIA worker entry's `A_ScriptDir`
    includes (`58009acd`), AutoHotkey regexes over a driver path
    (`e4dfd923`), the TOML lot pattern (`1eb8ec4d`), suite-root climbs
    (`47fb5641`, `c57816e1`), OS-purity ratchets partitioned by role
    (`8f874d51`), whole-file reads by symbol (`21cabe84`), base-name
    shadowing refused (`51eba5b5`);
  - Linux E2E: the field-run collector and linux/install.sh still spelled
    the retired `$shared/lua` root, a latent S01 leftover on dev
    (`a7046bfa`); the AppImage staging ran the runtime probe at
    `$3/platform/network/` (`e94990ce`).
    The four Linux E2E jobs share their tests differently from run to run:
    compare the union of their failing names with the baseline union.
- Proof 24 (S03–S12 on dev `f7e93ced`, run 43581641357, cancelled at its
  last job): Windows core, hotstrings and Driver startup green. New names:
  the Windows OS-purity ratchet (modules+lib 247 to 249: S06's singleton
  pass folds windows/core/lifecycle/driver_control.ahk into core/lifecycle, fixed
  by naming it in the listed exemption, `6b2836cc`); the live updater
  `installed` check, which fails the same way on dev (worker G owns it; the
  coordinator counts it as baseline). Also fixed while rebasing: a file dev
  added after the move map is numbered by its step (`c3cde8ed`); a payload
  guard's quoted needles follow their reader (`96d8c756`).
- **Proof 25 (current): S03–S12 rebuilt on the latest dev with `6b2836cc`.**
- S14–S17 move Windows adapters into platform/<domain>/, which has no
  adapters/ folder: the OS-purity ratchet treats files under the driver's
  platform/<domain>/ as the OS isolation layer, by a rule with a regression
  test, not per-file exemptions (decided by the coordinator on 2026-11-14,
  to review by the maintainer).
- Rebasing night onto dev: dev and night both append JS suite checks, so
  each replayed commit's new checks are renumbered by name
  (scratchpad `fix-suite-ids.py`, `resolve-suite.py`), and a cohort pin
  conflict takes the merged file's sha256 (`resolve-pins.py`); then the
  steps are re-run on the rebased chain.
- Proof rule: for every red job, compare its failing names with the same job
  of baseline run 43309556011 (scratchpad `basefail/`, `fail-names.py`), not
  only the conclusion.
- Next: if only baseline names, land S03–S12 (rebase on origin/dev, 0
  merges and trailers, gates, `git push origin HEAD:refs/heads/dev`); then
  S13 onwards the same way.
- **The real dev baseline is run 43309556011** (dev `20954044`, all lanes).
  Its only reds: Common Shared ui; Linux E2E desktop-webview, updater,
  input-display, platform-metrics; Windows Integration Driver startup (and
  the verdicts). Any other red on a proof is the steps'.
- Proof 5 (S01+S02, run 43366970653): 13 red jobs, 7 of them the steps'.
  Fixed since: hotstrings tails (`9a4f62ce`, `b5e4b75a`), the PAC paths
  fixture (`607b4f91`), the Linux XI2 receiver (`d61082f5`), constant
  concatenation when the constant's own folder moves (`1d783d68`).
  Unexplained: Common Ai and network (`test-managed-ollama-protocol`, CI
  only), macOS Launcher XCTest (green on dev), macOS Archive update controls.
- Proof 6 (S01–S38, branch `…-proof-6` at `3270b5dd`, run 43396604286): 46
  red jobs, from two causes:
  - Windows: every AHK lane stops in `build_windows_nav_owner.ps1`, whose
    manifest fingerprint covers the moved sources' paths. Now a derived pin
    (`93ffa01c`).
  - macOS and Linux Lua: files that reach their driver root by naming or
    counting their folders (the menu manifest readers, the Karabiner lease
    helper, the Linux webview manager). Listed edits (`b0b78a2b`). Chains of
    `dir = NativePath.dirname(dir)` and nested `dirname(dirname(…))` were
    already followed by the tooling.
- Proof 7 (S01+S02, `3c4cf6ad`, run 43413113897): 16 red jobs, 5 outside
  the baseline, all fixed since:
  - Test infrastructure: the isolated platform gate lacked
    `tools/lib/driver-roots.cjs` and `_generated` markers (`dd48b0e7`);
  - Ai and network: the native HTTP worker's historical pin names the moved
    proxy policy (`119073d0`);
  - Linux E2E network-ai: a Python f-string LUA_PATH (`a523295c`), Go tests
    joining `..` from their package folder (`c1c66474`), the network fixture's
    staged modules (`1d9f811e`);
  - macOS Launcher XCTest and Archive update controls: a Ruby `require
"json"` respelled as a Lua module (`a8ebd6dc`), the locales climb in
    CatalogUpdateUserDriverTests (`7d880ab7`).
- Proof 9 (S01+S02 from `7d880ab7`, `…-proof-9` at `475a6374`, run
  43421949833): one red outside the baseline, Common Ai and network. The
  serve-command receiving test copies `_shared/python`, which S01 splits into
  the ai and network features; now a listed edit names both homes
  (`677fc455`). Every other red matched the baseline.
- Proof 10 (S01+S02 = `319d5efe..a1063539` on `677fc455`, run
  43430776650): Ai and network green; only extra reds were the macOS Intel
  managed Ollama build (Go test
  `TestCancellationAndConcurrentClosePhysicallyRetirePeer`, passed on proof 9
  with the same sources) and its runtime job. Attempt 2 (failed jobs re-run):
  both Intel jobs green; the only other red, macOS Install and launch "Cold
  native bootstrap", stalled 46 min in its build step with no log (job
  131947368406), while proof 9 passed it in 4 min (job 131893758591). Sent to
  the coordinator for the flake call and landing at 16:50.
- S01's output leaves two no-op sweep terms (`^dynamic_hotstrings%.` in
  Linux `test_dynamic_dry_run_dispatch.lua`, `^logger%.` in macOS
  `test_resolver_lifecycle_admission.lua`): clean them once S01 is on dev.
- Since proof 10: the prefix-sweep refusal (`585d7fe1`), the shared
  `is_driver_module` predicate in both drivers' test helpers with 35 sweeps
  converted (`1f56b340`; both Lua suites identical to the baseline), no live
  scope widened to the folder above a scattered one (`1035e4a4`: the CI shard
  groups' `tests/unit/infra`), and a shared file's path under a driver root
  follows its file (`6992c426`: the config migration's file-system adapter
  check, which refused every migration after S04).
- Proof 12 (S03–S05 on proof 10 plus those commits, in `wt-proof`): building,
  then both Lua suites against the baseline.
- Full chain locally (proof 8, S01–S38 from `267cc01a` in `wt-proof`), Lua
  suites against an unstepped tree (`scratchpad/{base,p8}-{macos,linux}-lua.log`):
  1,152 new failing macOS cases in 145 modules, 911 Linux cases in 92
  modules. Main classes: module-prefix sweeps and dissolved scan roots (see
  « Decisions to review »), a few unfollowed `require` names
  (`modules.shortcuts`), then a long tail to triage per module
  (`scratchpad/triage-{macos,linux}.txt`).
- Later steps, found on proof 6 locally (macOS and Linux Lua suites): init
  modules named with their stem (`3ef3fc4a`), the macOS keyboard data readers
  and the Linux tray source reader (`1b0998e0`), a climbing `Paths.shared`
  argument (`62e49843`), the flush bridge test (`267cc01a`).
- Proof 8 (S01–S38) is being built in `/home/user/wt-proof` from `267cc01a`
  (log `scratchpad/proof8-run.log`) for local Lua runs; rebuild it from the
  tip before its CI run.

### S01 CI failures (run 43311674550) and their state

Fixed on the branch (each with its commit):

- plan refs in source (`2bb32649`); dev-script and Linux field-report
  regexes (`6d807dcd`); package fixture mkdir (`224b6c89`);
- Windows proxy relay bundle: Go module path kept (`f7130e9c`, `40acfe64`)
  and its derived fingerprint (`efb60d94`); proxy policy reader
  `Path(__file__)` (`fe1cf7c5`); feature requirements driver keys
  (`40acfe64`); cohort frame pin chain across runner rounds (`29206850`);
- every Windows AHK unit group: backslash climbs (`\..\..\_shared\…`) were
  read as regex escapes or against the shared Lua root (`1c231ac1`); four
  fixtures listed their staging folders apart from their files (`67eb94ff`);
- contract vector ledger: contracts named by repository path (`a670f896`)
  and the family carried through S01 by a listed edit (`91b3a046`).
- Linux `native-locale-catalog`: the probe's stand-in for the order file
  no longer matched since `83ea401b` (a branch commit, not dev); fixed in
  `2627e45d`. Reproduce as a non-root user (`runuser -u nobody`).

Open, to check on the next proof:

- macOS E2E: Managed Ollama, Launcher XCTest, Archive update controls.
- Windows `control-cli-native-session` (core group) and Windows meta
  `hotif-globals-boot-safe`: probably dev reds; compare with a dev run.
- The `_shared` root successors (10 refusals if the driver-root rule is
  extended to `_shared`); kept as targeted listed edits for now.

### Next actions, in order

1. Proof 7 on CI; send the coordinator the S01–S02 range when only baseline
   reds remain, else fix in the tooling and rebuild.
2. Fix what the local Lua suites still find on the full chain, then build
   proof 8 (S01–S38) from the tip and run it with `os_lanes=all`.

### Baseline: the reds dev already has

A red outside this list is the step's (the coordinator, 2026-11-12 22:00).

- Seen in tap-hold run 43294939933 (also red on dev): Windows meta; Linux E2E
  desktop-webview, updater, platform-metrics, input-display; Common Shared ui
  (App Cloner); Common Packaging and boot.
- Seen in Windows run 43291765266: Windows Build AV-surface ceilings; App
  Cloner.

### Maintainer decisions

- 2026-11-13, via the coordinator: module-prefix sweeps
  (`name:match("^modules%.")`) and dissolved folders used as scan roots are
  refused by the tooling (fail fast). Each site gets a listed edit, and the
  repeated "every driver module" sweeps become one shared predicate over the
  driver's production roots, with a regression test that can fail. Found on
  the full chain (178 sweep sites in 71 files, about 131 scan-root sites);
  an exact rewrite is not viable (`^modules%.` on macOS alone becomes 20
  prefixes and 48 names).
- 2026-11-13: land in small blocks: S01+S02, then S03–S05 and so on, each
  once its CI shows only baseline reds. A flaky-looking red is reported with
  both run ids; the coordinator judges flake or real.

- 2026-11-13, approved: the navigation owner fingerprint is a derived pin
  (`93ffa01c`); the DLL byte-identity check is tracked in
  TODO-tests-windows.md.
- 2026-11-13, 22:06: I land my own green blocks on dev (rebase linear, tree
  check, no merges, no trailers, gates, `git push origin HEAD:refs/heads/dev`)
  and send the coordinator one line (range, CI run). Dev moves often: rebase
  onto origin/dev before each proof and re-run a step where its moves meet
  new files.
- Worker G owns the Linux updater's shared-root probe
  (`core/fs/engine/paths.lua` SHARED_PROBE_FILE, `install/ownership_schema.sh`
  OWNERSHIP_SHARED_SENTINEL, `_shared/data/locales/en.json` kept in the
  tarball): never change those here; if a step moves them, rebase over G's
  landing and keep G's behavior.

### Decisions to review by the maintainer

- The OS-purity ratchets exempt adapters/ by folder; S02 and S03 put three
  former adapters in core/ without one (core/crypto/crypto.ahk,
  core/events/boot_clock.ahk, core/events/timer_scheduler.ahk) while S03 adds
  core/ to the scan. A listed edit keeps their exemption by name (`c6901bc1`)
  instead of raising the baselines.
- The shared literal inventory (Rule A) baseline moves with a step under the
  runner, named in the commit like the folder bounds (`84cebf24`): S05 brought
  both drivers' i18n `scope_ready` to one spelling, an existing duplicate.

- C1, the Windows cohort requalification (decided by the coordinator on
  2026-11-12).
- Folder bounds may rise during a step, named in the commit (`5261cc0d`),
  decided without the coordinator.
- A scattered folder whose nearest home is a tree root (`476e929a`, for driver
  roots), decided without the coordinator:
  - a list element names each real new home;
  - elsewhere the name is kept while the folder keeps files;
  - otherwise the site is refused.
- A Go module path stays as written when its folder moves (`f7130e9c`):
  it names the module, and respelling it would change every committed binary.
- Files with driver sections (`DRIVER_SECTION_FILES`, `40acfe64`): keys of
  `[detection.<driver>.…]` resolve against that driver.
- The contract ledger's family is listed per folder, with names excluded
  where S01 mixes the family with its neighbours (`91b3a046`).
- Folder gains (`ffe92aff`, `1e98ba49`): a list or regex alternation of a
  driver's sibling folders that names the folder a step's file leaves also
  names the folder it moves into (adapters → core). This widens deliberately
  narrow scanners too (the OS-purity lists, the platform-only convention).
- The runner moves the I1 tree parity records (`57869cd5`) to the measured
  values at each step, named in the commit with the folder bounds.

## Next commands

Reproduce a step in a disposable worktree created from this branch's tip
(the runner commits each step there; never in the main checkout):

```bash
ERGOPTI_STRUCTURE_PHASE=2 node tools/audit/structure/run-phase2.cjs \
  --to _shared --receipt /tmp/s01-receipt.json
```

Then push that worktree's HEAD to a new proof branch and dispatch `ci.yml`
(workflow_dispatch, `os_lanes=all`). Compare its red jobs with the baseline
list above. Local JS and Lua runs help only for checks that are not already
red locally.

## Open work, besides the next actions above

- Side task approved by the maintainer: COSMIC `zcosmic_toplevel_info` v2+
  (ext-foreign-toplevel-list announcement) in
  `linux/platform/focus/cosmic_toplevel_worker.lua`, keeping v1 when only v1 is
  offered. The LuaJIT fake `tests/hardware/run_cosmic_toplevel_fake.lua`
  needs to cover v2+; update the TODO line and `maintainer-decisions.md`.

## Known traps

- `ERGOPTI_STRUCTURE_PHASE=2` is required: without it both `apply-step
--apply` and the runner refuse.
- Fix the tooling, never the stepped output. Every fix is an atomic commit
  with a regression test that fails on the previous tooling.
- `edits.cjs` texts are what files hold before their step, and its `to` texts
  hold the new spelling, since a placeholder blocks later rewrites inside them.
- A scattered folder whose nearest successor is a tree root must never widen
  a glob or scan scope to that tree. Driver roots follow the root-successor
  rule; `_shared` still widens (next action 1).
- Before reusing a worktree, stop every process still running in it: a stale
  measurement once wrote into a tree the next step was being applied to.
- Local Linux and macOS runs are root, with no `pwsh` and no Windows; about
  120 JS checks are red locally on dev itself, so they prove nothing there.
- `repin.cjs` re-pins whole-file hashes automatically. A hash of a derived
  value needs a `DERIVED_PINS` entry, and the runner records its pre-step value
  with the tree's own tools (`repin.cjs --derive-out`).
- The JavaScript CI lanes have no Ruff. A Python line that the formatter
  re-wraps after a step can only be checked by the gate that reads it.
- Some tools read Lua through `tools/lib/config-key-source-view.cjs`, which
  patches `fs.readFileSync`. A hash of such a source is a hash of the expanded
  view.
- The full Linux Lua suite takes longer than a two-minute shell timeout. Run
  it in the background, or filter it with `luajit tests/run.lua --only <name>`.

## Regenerating the move map

`docs/design/structure-plan/move-map.tsv` and the other appendices come from
the Git index:

```bash
npm run audit:structure-plan
```

Run it after every dev merge. A file that moved on dev, such as `check_notice`
now under `_shared/updater/engine`, otherwise keeps its old row.
