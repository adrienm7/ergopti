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

| Lot                                                       | Tests                                 | Files | Mutants |
| --------------------------------------------------------- | ------------------------------------- | ----: | ------: |
| [keyboard-macos-adapters](keyboard-macos-adapters.md)     | macos                                 |    32 |  10,203 |
| [keyboard-macos-engine](keyboard-macos-engine.md)         | macos                                 |    12 |  11,399 |
| [keyboard-macos-runtime](keyboard-macos-runtime.md)       | macos                                 |    26 |  11,546 |
| [keyboard-linux](keyboard-linux.md)                       | linux                                 |    19 |   7,917 |
| [keyboard-windows](keyboard-windows.md)                   | windows                               |    46 |  13,561 |
| [tap-hold-windows](tap-hold-windows.md)                   | windows                               |    12 |   8,958 |
| [actions-macos-shortcuts](actions-macos-shortcuts.md)     | macos                                 |    12 |   9,205 |
| [actions-macos-engine](actions-macos-engine.md)           | macos                                 |    19 |   9,286 |
| [actions-workflows-windows](actions-workflows-windows.md) | windows                               |    24 |  10,858 |
| [actions-workflows-lua](actions-workflows-lua.md)         | linux + macos (shared files: both)    |    42 |   8,012 |
| [gestures-linux](gestures-linux.md)                       | linux                                 |    21 |   7,995 |
| [gestures-macos](gestures-macos.md)                       | macos (shared files: both Lua lanes)  |    19 |   6,255 |
| [gestures-windows](gestures-windows.md)                   | windows                               |    16 |   6,812 |
| [shortcuts-macos](shortcuts-macos.md)                     | macos                                 |    28 |  10,757 |
| [shortcuts-windows](shortcuts-windows.md)                 | windows                               |    22 |   9,308 |
| [shortcuts-lua](shortcuts-lua.md)                         | linux; common files in both Lua lanes |    41 |  11,551 |
| [entry-points](entry-points.md)                           | per file                              |    35 |  14,308 |
| [web-metrics](web-metrics.md)                             | JavaScript                            |    24 |  12,140 |
| [web-hotstring-editor](web-hotstring-editor.md)           | JavaScript                            |    25 |  10,987 |
| [web-imports-palette](web-imports-palette.md)             | JavaScript                            |   101 |   6,913 |
| [web-layout-editor](web-layout-editor.md)                 | JavaScript                            |    10 |   7,489 |
| [web-dialogs](web-dialogs.md)                             | JavaScript                            |    20 |   8,567 |
| [web-packages](web-packages.md)                           | JavaScript                            |    27 |   7,753 |
| [tools-build-python-a](tools-build-python-a.md)           | python                                |    22 |  15,735 |
| [tools-build-python-b](tools-build-python-b.md)           | python                                |    32 |   7,428 |
| [tools-build-node](tools-build-node.md)                   | node                                  |    67 |  14,913 |
| [tools-dev-bench](tools-dev-bench.md)                     | node + python                         |    73 |  19,600 |
| [tools-maintainer-mutation](tools-maintainer-mutation.md) | node                                  |   126 |  20,846 |
| [tools-diagnostics-python](tools-diagnostics-python.md)   | python                                |    93 |  37,259 |
| [tools-diagnostics-rest](tools-diagnostics-rest.md)       | node + lua + per file                 |    47 |  15,890 |

353,451 mutants in all.

## Lots to finish

Most of their mutants are killed; the page lists what is left.

| Lot                                           | Tests              | What is left                                                                                | Start from     |
| --------------------------------------------- | ------------------ | ------------------------------------------------------------------------------------------- | -------------- |
| [core-windows-b](core-windows-b.md)           | windows            | 44 files of `network` and `ui` never judged, 18,712 mutants                                 | `dev`          |
| [core-windows](core-windows.md)               | windows            | 3,482 mutants without a verdict, 882 to confirm                                             | `dev`          |
| [hotstrings-macos](hotstrings-macos.md)       | macos              | 43 files never measured in full, 12,680 mutants; 170 open                                   | `dev`          |
| [menu-windows](menu-windows.md)               | windows            | 718 open in `manifest_menu.ahk`; every other file to measure again, 20,628 mutants in all   | `dev`          |
| [updater-lua](updater-lua.md)                 | linux and macos    | 32 files never measured, about 25,000 mutants with the rest; 708 open                       | `dev`          |
| [tap-hold](tap-hold.md)                       | linux and macos    | 1,992 lines in the list, most in `engine.lua` and `manager.lua` of Linux                    | `dev`          |
| [ai-windows-engine](ai-windows-engine.md)     | windows            | 582 open at most, 1,971 without a verdict                                                   | `dev`          |
| [ai-windows-ui](ai-windows-ui.md)             | windows            | about 800 open, 15 files to run again                                                       | `dev`          |
| [ai-linux](ai-linux.md)                       | linux              | 361 open, 9 files never measured                                                            | `dev`          |
| [settings-windows](settings-windows.md)       | windows            | 323 open, 22 files never judged by the repaired tool                                        | `dev`          |
| [settings](settings.md)                       | linux and macos    | see the page                                                                                | `dev`          |
| [diagnostics-windows](diagnostics-windows.md) | windows            | 85.2 % on one mutant in sixteen; the rest to measure                                        | `dev`          |
| [layouts-windows](layouts-windows.md)         | windows            | 4,315 not run, 594 not judged, 45 open                                                      | `dev`          |
| [updater-windows](updater-windows.md)         | windows            | about 190 open, `shell_runner.ahk` to finish                                                | `dev`          |
| [hotstrings-linux](hotstrings-linux.md)       | linux              | the daemon entry; never judged: the windows and the daemon entry                            | `dev`          |
| [core-shared](core-shared.md)                 | JavaScript and Lua | `fs` and `lifecycle` to run again                                                           | `dev`          |
| [metrics-linux](metrics-linux.md)             | linux and macos    | 1,142 open                                                                                  | `dev`          |
| [hotstrings-windows](hotstrings-windows.md)   | windows            | 390 open, 1,022 not settled                                                                 | **its branch** |
| [metrics-macos](metrics-macos.md)             | macos              | the « Purge » work to bring in, then the open mutants                                       | **its branch** |
| [metrics-windows](metrics-windows.md)         | windows            | the « Purge » work to bring in, then the open mutants                                       | **its branch** |
| [swift](swift.md)                             | swift              | 7,967 open. **Its code goes to `dev` only after the test on a real Mac the page describes** | **its branch** |

« `dev` »: the work done so far is already there; create `mutation/<lot>-end` from the
latest `origin/dev`. « **its branch** »: `origin/mutation/<lot>` holds work `dev` does
not have, which touches shipped code that moved since. Create `mutation/<lot>-end` from
it, merge `origin/dev` first, resolve by reading both sides, get the checks green, and
hand that SHA to the coordinator before measuring anything.

« Purge » (the metrics and typed text of this computer are erased for good, the safety
copy included) is one feature on three systems: the shared rule and Linux are on `dev`.
The macOS and Windows lots replace their own workaround by the shared rule, and call the
shared refresh of the safety copy after they rewrite `data.sql`. **One container takes
both.** It also compares `origin/mutation/metrics-common-b` with `dev` and takes what is
missing.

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
name, kill what survives, and write the rest back with one mutant per entry. In `ai-linux`, 50 such
entries covered 382 places; they were taken out on 27 December.

| Configuration             | Entries | Mutants they name | Widest |
| ------------------------- | ------: | ----------------: | -----: |
| `ai-macos-models`         |     383 |             1,838 |    101 |
| `platform-lua`            |     418 |             1,392 |     45 |
| `ai-macos-api`            |     233 |             1,231 |     34 |
| `ai-windows-engine`       |     276 |               904 |     34 |
| `core-windows`            |     167 |               707 |     87 |
| `ai-windows-ui`           |     112 |               572 |     83 |
| `hotstrings-macos`        |     137 |               531 |     55 |
| `diagnostics`             |     105 |               379 |     95 |
| `hotstrings-linux`        |      84 |               315 |     28 |
| `hotstrings-linux-daemon` |      32 |               294 |     34 |
| `settings-windows`        |      48 |               251 |     54 |
| `core-shared`             |      86 |               237 |      9 |
| `settings`                |      60 |               218 |     19 |
| `core-macos`              |      52 |               200 |     24 |
| `hotstrings-common`       |      65 |               177 |     10 |
| `hotstrings-linux-ui`     |      48 |               166 |     10 |
| `layouts`                 |      53 |               160 |     17 |
| `menu-windows`            |      14 |               147 |     34 |
| `menu`                    |      49 |               130 |     14 |
| `metrics-windows`         |      49 |               127 |      6 |
| `metrics-common`          |      45 |               125 |      6 |
| `ai-common-servers`       |      46 |               118 |      6 |
| `tools-codegen`           |      49 |               113 |      5 |
| `ai-linux-servers`        |      37 |               108 |     10 |
| `ai-macos-menu`           |      16 |                98 |     51 |
| `python-drivers`          |       9 |                85 |     46 |
| `updater-lua`             |      30 |                83 |      7 |
| `python-ai`               |      19 |                80 |     24 |
| `tools-ci`                |      36 |                79 |      4 |
| `linux-install`           |      17 |                72 |      7 |
| `ai-macos-engine`         |      28 |                62 |      3 |
| `layouts-windows`         |      22 |                58 |      5 |
| `tap-hold`                |      13 |                36 |      4 |
| `keyboard-lua`            |      15 |                34 |      4 |
| `tools-lint`              |      16 |                32 |      2 |
| `tools-build-python-b`    |      15 |                30 |      2 |
| `tools-lib-a-l`           |      13 |                28 |      4 |
| `ai-common-policy`        |      12 |                26 |      3 |
| `keyboard-linux`          |       9 |                22 |      4 |
| `diagnostics-windows`     |       5 |                17 |      8 |
| `core-text-b`             |       7 |                16 |      3 |
| `keyviz`                  |       7 |                16 |      3 |
| `core-linux`              |       7 |                14 |      2 |
| `tools-lib-m-z`           |       4 |                 8 |      2 |
| `go`                      |       2 |                 4 |      2 |
| `tools-lib-m-z-menu`      |       1 |                 2 |      2 |

## Known faults of the tool

- **Node lane: false survivors.** A test that reads a script and runs it with `vm`
  never receives the mutant. `tools-build-node.md` gives the two lines that correct
  it. The container of `tools-maintainer-mutation` commits them, with a test, before
  anything else; the coordinator brings that commit to `dev` first, and the other
  JavaScript lots measured with this lane wait for it.
- Node then macOS lane in one run stops with `EISDIR coverage-<worker>`: run one lane
  at a time. A folder a test left unreadable (`EACCES`) loses the report.
- A mutant stopped for its time may leave a child process: look for old ones before
  a long run.

## Scripts nothing uses

The maintainer decided on 26 December: connect what is useful, delete the rest. The
pages of `tools-diagnostics-python`, `tools-diagnostics-rest`, `tools-dev-bench` and
`tools-build-python-b` name each script. Connected: `ahk-line-sampler.ahk`, the two
`run-windows-group7-*.ps1`, `notepad-callers.*`, the `hs274*` and native macOS
helpers, `linux-input-dispatch.lua`, `linux-trigger-recognition.lua`,
`linux-metrics-reader.*` (hardware checks, CI step or memory note). Deleted:
`packages/layout/generator/src/common/utilities/old/`,
`apple_shortcuts_cold_cli_probe.py`, the two `apple_shortcuts_probe` runners and
`vhd_daemon_report_xctest_receiver.py` with its tests. Nobody has done it yet.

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
