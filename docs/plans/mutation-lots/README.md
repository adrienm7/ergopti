# Remaining mutation lots

What is left of the mutation campaign, cut into lots that share no source file:
one container each. A mutation run changes the code one small piece at a time and
checks that a test fails; the aim is 100 %. The campaign's rules are in
[mutation-campaign.md](../mutation-campaign.md), the tool's manual in the header of
`tools/mutation/run.cjs`.

Each lot has a page with its files, its configuration, what is measured and the
work to do, and most have a `<lot>.survivors.tsv`, the list of the changes no test
noticed.

## New lots

Their files had never been measured. A page says which ones still are not: the
session that writes the tests measures them too.

| Lot                                                       | Tests    | Files | Mutants |
| --------------------------------------------------------- | -------- | ----: | ------: |
| [tap-hold-windows](tap-hold-windows.md)                   | windows  |    12 |   8,958 |
| [actions-workflows-windows](actions-workflows-windows.md) | windows  |    24 |  10,858 |
| [entry-points](entry-points.md)                           | per file |    35 |  14,308 |
| [tools-maintainer-mutation](tools-maintainer-mutation.md) | node     |   126 |  20,846 |

Finished, their page kept for its notes and its equivalents:
[ai-linux](ai-linux.md), [ai-macos-api](ai-macos-api.md), [ai-macos-models](ai-macos-models.md), [core-macos](core-macos.md),
[core-shared](core-shared.md) (with `core-linux` and `core-text-b`),
[gestures-windows](gestures-windows.md), [hotstrings-linux](hotstrings-linux.md), [hotstrings-macos](hotstrings-macos.md), [hotstrings-windows](hotstrings-windows.md),
[keyboard-macos-engine](keyboard-macos-engine.md),
[tools-build-python-a](tools-build-python-a.md),
[settings](settings.md) (its word engine left to the Rust core), [updater-lua](updater-lua.md),
[tools-diagnostics-rest](tools-diagnostics-rest.md), [web-hotstring-editor](web-hotstring-editor.md),
[web-imports-palette](web-imports-palette.md), [web-metrics](web-metrics.md) and
[menu-windows-ui](menu-windows-ui.md), [metrics-macos](metrics-macos.md), [metrics-windows-reader](metrics-windows-reader.md), [web-layout-editor](web-layout-editor.md),
[web-packages](web-packages.md). Finished and without a page: `platform-lua`, `gestures-linux`,
`shortcuts-lua`, `shortcuts-macos`, `tools-dev-bench`.

The measuring tool missed some statements until 30 December; the mutants they add are in
`statement-hole.new-mutants.tsv`. Measured since then, nothing left: `core-shared`, `core-macos`, `core-linux`,
`core-text-a`, `core-text-b`, `linux-process`, the eight `ai-*` configurations of Lua, `hotstrings-windows` (with its part `-b`), `shortcuts-windows`,
`process-windows`, `core-windows-fs-text`, [core-windows-lifecycle](core-windows-lifecycle.md),
[diagnostics-windows-platform](diagnostics-windows-platform.md), `hotstrings-linux` (its windows and its daemon entry included),
`hotstrings-common`, `hotstrings-macos`, `shared-dictionary`, `gestures-windows`, `keyboard-windows`, and the
Lua layouts, keyboard, gestures and `keyviz` ([last-layouts-keyboard](last-layouts-keyboard.md)), and the Lua actions,
shortcuts, platform, updater and tools ([last-actions-shortcuts-lua](last-actions-shortcuts-lua.md)),
and `diagnostics`, `menu`, `keyboard-linux`, `linux-install`, the shared files of `keyboard-lua` and `go`
([diagnostics-menu-lua-fin](diagnostics-menu-lua-fin.md); 246 mutants of `go` need Windows or a Mac),
[menu-windows-engine](menu-windows-engine.md), and all of the Windows core with [core-windows-ui](core-windows-ui.md) (10 of its
384 equivalents by reason alone) and [core-windows-net-logger](core-windows-net-logger.md) (`core-windows.mutation.json` is gone:
each part has its own; the pages [core-windows](core-windows.md) and [core-windows-b](core-windows-b.md) are kept for their notes),
[metrics-windows-view](metrics-windows-view.md), [metrics-windows-rest](metrics-windows-rest.md), [metrics-windows-system](metrics-windows-system.md), [metrics-windows-display](metrics-windows-display.md), [metrics-windows-ingest](metrics-windows-ingest.md), [metrics-windows-wpm](metrics-windows-wpm.md), seven files of the Windows updater ([updater-windows-b](updater-windows-b.md)),
`tools-lint`, `tools-ci`, `tools-codegen`, `tools-lib-*`, `python-*`, the structure tools
([tools-structure](tools-structure.md), [tools-structure-plan](tools-structure-plan.md)) and the generators of the touch keyboard ([boards](codegen-touch-boards.md),
[pen and thumb](codegen-touch-pen.md)). A full run of `tools-ci` needs `--check-ceiling=120`. Code written after a lot
closes has no verdict until the lot is measured again.

## Lots to finish

Most of their mutants are killed; the page lists what is left.

| Lot                                           | Tests                      | What is left                                                                                                                                                                                                                                                                                          | Start from     |
| --------------------------------------------- | -------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------- |
| [menu-windows](menu-windows.md)               | windows                    | `tray` and `clipboard` are done ([menu-windows-tray-clipboard](menu-windows-tray-clipboard.md)); its engine is done ([menu-windows-engine](menu-windows-engine.md)) but the 476 open on the frame path of `manifest_menu.ahk`, to remove (TODO.md)                                                    | `dev`          |
| [ai-windows-engine](ai-windows-engine.md)     | windows                    | no mutant open; the confirmation of its equivalents and of its batch kills (`--prove-kept`) is under way                                                                                                                                                                                              | `dev`          |
| [ai-windows-ui](ai-windows-ui.md)             | windows                    | about 800 open, 15 files to run again                                                                                                                                                                                                                                                                 | `dev`          |
| [settings-windows](settings-windows.md)       | windows                    | no mutant open of 28,432; the proof of its kept kills and 351 equivalents without a time budget are under way                                                                                                                                                                                         | `dev`          |
| [diagnostics-windows](diagnostics-windows.md) | windows                    | the diagnostics themselves; `platform` is finished                                                                                                                                                                                                                                                    | `dev`          |
| [updater-windows](updater-windows.md)         | windows                    | about 190 open, `shell_runner.ahk` to finish                                                                                                                                                                                                                                                          | `dev`          |
| [metrics-linux](metrics-linux.md)             | linux and macos            | 1,142 open                                                                                                                                                                                                                                                                                            | `dev`          |
| [metrics-windows](metrics-windows.md)         | windows                    | see the page; its reader is done                                                                                                                                                                                                                                                                      | `dev`          |
| `outside_lots_*`                              | javascript, python, others | what no lot held until 30 December: about 43,000 mutants, mostly the runners of `tools/test`; one branch per part; also 21 shipped shell scripts and 27 shipped PowerShell scripts, for which a lane is being written. Lua, Windows and Go are done ([outside_lots_drivers](outside_lots_drivers.md)) | `dev`          |
| [swift](swift.md)                             | swift                      | `mutation/swift-fin`; measured again since 30 December (a kill was counted without checking that the run passes on unchanged code), shared by three sessions of the main orchestrator. **Its code goes to `dev` only after the test on a real Mac the page describes**                                | **its branch** |

[tap-hold](tap-hold.md) and [layouts-windows](layouts-windows.md) stay unfinished on purpose: their engines move to Rust, and the
maintainer left them out of the 100 % on 30 December.

« `dev` »: the work done so far is already there; create `mutation/<lot>-end` from the
latest `origin/dev`. « **its branch** »: `origin/mutation/<lot>` holds work `dev` does
not have, which touches shipped code that moved since. Create `mutation/<lot>-end` from
it, merge `origin/dev` first, resolve by reading both sides, get the checks green, and
hand that SHA to the coordinator before measuring anything.

## Who does what

- **One coordinator**, the session the maintainer starts. It gives each lot to one
  container and keeps the table of who has what in the coordination conversation
  (branch `coordination`, `conversation.md`). It alone brings the finished branches
  to `dev`. A container that ends a lot asks it for the next one.
- **Up to 29 containers**, one lot each, with up to six agents. A lot is never given
  to two containers.
- Another session adds features at the same time and also pushes to `dev`. Read the
  end of `conversation.md` at the start and every thirty minutes. A file it
  announces is left alone until it says it is done.

## Rules of a container

- Work on one branch from the latest `origin/dev`: `mutation/<lot>-tests` for a new
  lot, `mutation/<lot>-end` for a lot to finish (see its table for the few that start
  elsewhere). Run `npm ci` first. Never push `dev`, `main` or another lot's branch,
  never force, no pull request.
- The tool on `dev` holds every repair: skip any `git restore --source=…` a page asks
  for.
- Change only the source files of the lot's page. New tests go in new files, in
  `packages/<group>/<module>/tests/<os>/unit/` when the module's driver tests live
  there, otherwise in the driver's `tests/unit/`. A bug in another lot's file is
  reported to the coordinator, not fixed.
- Move, rename and reformat nothing.
- **Commit after each file and push at least every twenty minutes**, so that a
  container or a quota that stops loses nothing. What is not proven stays out of the
  commit; the page says what is under way.
- The repository is public: nothing private. Commits are in the maintainer's name
  (skill `commit-and-push`), with no trailer and no mention of an assistant.
- Nothing of this runs in GitHub Actions. `--no-verify` is never used.
- Run tests as a normal user, not as root, with `XDG_RUNTIME_DIR=$(mktemp -d)`
  (mode 700). The Windows tests run under Wine: see the header of
  `tools/test/run-ahk-wine-suite.cjs`.
- One measurement per checkout at a time. `.mutation-cache` keeps the verdicts; it
  is never committed. **A change to any JSON, TOML or TSV of the checkout throws every
  verdict away**: write `--report` files outside the checkout, and touch the page, its
  TSV and the configuration in batches, not after each file.
- Leave `tools/mutation/*.cjs` alone, except in the lot that measures it. Only
  `tools/mutation/modules/<lot>.mutation.json` is yours.
- Do not merge `dev` again before the lot ends, unless the coordinator asks.

## Measuring what is not measured yet

From the largest risk to the smallest: what the user types or could lose first. File
by file, with `--report`; for the Windows files, `--quick --mutant-budget=60`.
Measure one file while the agents write the tests of another.

## Broad equivalents to judge again

An « equivalent » entry without its `occurrence` accepts every survivor that looks alike: the
same change of the same line text, wherever it is in the file. Its reason was written for one
of them; if another survives, the module still says 100 %, and `--check-equivalents` does not
see it. Counted on `dev` `16b5a1b8e5` (27 December) with `tools/mutation/broad-equivalents.cjs`
(branch `mutation/tools-equivalents-check`): 2,951 entries name 11,342 mutants. This is an
upper bound: tests may kill many of them, and some are equivalent in every place.

A separate work, one configuration at a time: take the broad entries out, run the files they
name, kill what survives, and write the rest back with one mutant per entry. What is left, by
configuration, is in [TODO.md](../../../TODO.md).

## Known faults of the tool

- **Node lane: false survivors.** A test that reads a script and runs it with `vm`
  never receives the mutant. The container of `tools-maintainer-mutation` commits them, with a test, before
  anything else; the coordinator brings that commit to `dev` first, and the other
  JavaScript lots measured with this lane wait for it.
- Node then macOS lane in one run stops with `EISDIR coverage-<worker>`: run one lane
  at a time. A folder a test left unreadable (`EACCES`) loses the report.
- A mutant stopped for its time may leave a child process: look for old ones before
  a long run.

## Scripts nothing uses

The maintainer decided on 26 December: connect what is useful, delete the rest.
Connected: `ahk-line-sampler.ahk`, the two `run-windows-group7-*.ps1`,
`notepad-callers.*`, the `hs274*` and native macOS helpers,
`linux-input-dispatch.lua`, `linux-trigger-recognition.lua`,
`linux-metrics-reader.*` (hardware checks, CI step or memory note). Deleted:
`packages/layout/generator/src/common/utilities/old/`, `apple_shortcuts_cold_cli_probe.py`, the two
`apple_shortcuts_probe` runners and `vhd_daemon_report_xctest_receiver.py` with its tests.

## Writing

1. Read the page. At most six agents, each on its own source files. One of them, or
   you, measures; the others write.
2. A test states what the user sees or what the module answers. It never asserts
   source text nor copies the code. 500 lines a file and 80 lines a function at most;
   no test, limit or ratchet is weakened.
3. A mutant no input can observe goes to `equivalents` with its reason, after a real
   input was tried. Never remove a guard of safety, privacy, history, capture,
   reset, uninstall, update or settings writing because no test reaches it: test it.
4. A real bug is fixed in its own commit, with a test seen red first, and is looked
   for on the other two systems.
5. Before the last push: merge the latest `dev`, a run with `--check-equivalents`
   and no budget on the files changed, then
   `node ./tools/test/verify-change.cjs --range=origin/dev..HEAD` without a red.
   Remove the lot's page and its TSV in the last commit.
6. Give the coordinator one SHA per finished lot, with its score, its bugs and what
   is left. Then take the next lot.

## Bringing the lots to `dev`

The coordinator works in one checkout, on one branch, a few lots at a time:

1. Announce the push in `conversation.md` and check that the features session has
   none under way.
2. For each lot, one squashed commit: `git -c merge.directoryRenames=true -c
merge.renameLimit=0 merge --squash <sha>`.
3. Conflicts. Generated files and recorded counts: take the side of `dev`, then
   `npm run gen`. `suite.json`: keep the checks of both sides, then
   `node tools/dev/coordinator/renumber-suite-ordinals.cjs`. `run_all.ahk`: keep the
   includes of both sides. A path that moved: take the lot's text with the paths of
   `dev`, then run `npm run split:folder -- --map
docs/design/structure-plan/tool-folder-moves.tsv --apply` again. A test of which
   `dev` holds an older version: the lot's. Anything else: read both.
4. Read each change of shipped code (`git diff --stat` without the tests) before
   keeping it.
5. `node ./tools/test/verify-change.cjs --range=origin/dev..HEAD` once for the batch,
   then a push without force, and the new SHA in `conversation.md`.
