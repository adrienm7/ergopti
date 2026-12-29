# Mutation lot: tools-maintainer-mutation

Maintainer scripts, the mutation tool itself, search-engine and preview scripts. Branch `mutation/tools-maintainer-mutation`. Tests: node. Rules: [README.md](README.md).

## Progress (29 December, branch `mutation/tools-maintainer-mutation-fin`)

- **Confirmed with `--check-equivalents`:** the 22 files of the list below. `python_mutants.py`
  and `python_coverage.py` 100 % of 418; the 20 Node files 99.90 % of 2,911, their last three
  survivors handled since (one test, one simplification, one entry a second reader refuted and
  a test replaced). Left out as over the ceiling of 30 s: `test-ci-pipeline-wiring.cjs`,
  `test-ci-part-plan.cjs`, `test-check-scans.cjs`.
- **Confirmed at 100 % with `--check-equivalents`:** `python_server.py` (332), `mutants.cjs`
  (858), `run.cjs` (448).
- **Measured, survivors to answer:** the live checks with `update-nixpkgs-pin.cjs` and
  `check-competitor-links.cjs`, 99.37 % of 4,750 (28 survivors, 2 not reached).
- **Under way:** `go-lane.cjs` (73 of 244 judged, stopped for the repair below), `ahk-*.cjs` with
  `broad-equivalents.cjs`, `modules/**`.
- **Repaired on request:** statements the lister left out, see
  [statement-hole.md](statement-hole.md).
- **Repaired in the tool, each with a test seen red:** the AutoHotkey coverage reddened tests by
  itself; the initializer of an AutoHotkey `static` was credited to the first test alone; a cut
  list of Python mutants read as whole; a configuration of thousands of plain paths took 40 s to
  read; `--file` hid the stale equivalents of the file it names; a mutant of `python_server.py`
  (`self.running = 0` to `1`) sent SIGKILL to every process of the user (`kill(-1)`): it ended
  two measures, and would have ended a desktop session.
- **Repaired in the maintainer tools:** `windows-live-checks.cjs` `driverSourcesBefore` stops when
  `git log`, `git diff-tree` or `git show` fails.
- **Lua lane:** its order already is the one `nearest-killers.cjs` gives; nothing to change.
- **Known limit:** an AutoHotkey `static` whose owner is outside the configured sources is not
  credited to every test.
- **To try on a real machine:** the Windows live checks, which no container can run.

## Progress (27 December, evening, container of `mutation/tools-maintainer-mutation-end`)

Rebased on dev `2b372e41df`. Measured one at a time with `--workers=2 --check-ceiling=30`
(`test-ci-pipeline-wiring.cjs` is over that ceiling), then every survivor killed by a test
or listed in the configuration with its reason (49 entries, each read by a second session):

- At 100 % of what can be observed: `verdicts`, `python-mutants`, `lanes`, `node-hook`,
  `process-tree`, `kill-order`, `python_coverage.py`, `config`, `node-checks`, `sandbox`,
  `cache`, `equivalents`, `tokens`, `node-coverage`, `node-sandbox`, `node-mutants`,
  `shell-mutants`, `shell-lane`, `node-lane`, `python-lane`, `python_mutants.py`, `lua-lane`
  (each measured before its new tests: the final run with `--check-equivalents` is still to do).
- Still to measure: `python_server.py`, `mutants.cjs`, `run.cjs`; `go-lane.cjs` needs
  `--check-ceiling=120` (stopped at 60 of 244 by the one-hour limit); the `ahk-*.cjs`,
  `modules/*`, maintainer, site and preview files as below.
- **Fixed in the tool:** the sandbox kept a file named like the packages folder
  (`node_modules.log`) and every empty folder a check made between two mutants; the Lua
  load check took answers cut at its buffer size for whole ones (Node says `ENOBUFS` with
  status 0 when the child ends as it is cut). `python-mutants.cjs` reads its list the same
  way and is not fixed: no test can give it a Python of its own.
- **Fixed in the maintainer tools:** `rename-product.cjs` went on with a cut `git status`
  for the same reason (the test « a state of the tree longer than 256 MiB » was red two
  times out of three under load). Not fixed, no test loads it:
  `windows-live-checks.cjs` `driverSourcesBefore` reads `git log` and `git diff-tree`
  without looking at their status or error.
- The branch `mutation/tools-equivalents-check` is inside this one.

## Earlier progress (27 December, stopped for lack of quota)

- **Tool repairs on the branch, each with its test:** node lane (scripts evaluated with `vm`, by a
  bare path, a `sourceURL` or a `?query`; on disk only then; a truncated V8 report), `EISDIR`,
  `EACCES`, processes left behind, linked `node_modules`, `@scope` packages a mutant could
  empty, the Lua lane (constant tables, killers of long runs), a Python server that hung, the
  AutoHotkey lane (`%A_ScriptDir%` includes, left-out module tests, continuation sections, red
  files named, a kill confirmed before it counts, `--rejudge-unnamed`), and broad equivalents:
  an entry without `occurrence` now holds only if every mutant it names survives.
- **Still to repair in the tool:** `web-lots.measure.cjs` (branch `mutation/measure-web`) calls
  `readNodeCoverage` without `log` and `root`; a killed AutoHotkey run leaves a locked session
  folder; about 3,000 broad entries in 47 configurations must be narrowed
  (`tools/mutation/broad-equivalents.cjs` lists them).
- **Scores last measured** (tests added after most of them are not measured; the last agents
  were stopped before their report, so these can only be low):

| Task                         | Files and score                                                                                                                                                                                                                   |
| ---------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| scaffolds and pins           | 97.56 of 861, the 21 left judged equivalent. Done                                                                                                                                                                                 |
| `site-seo`, `social-preview` | only mutants judged equivalent are left. Done                                                                                                                                                                                     |
| live checks                  | tray 100, typing 100, entry 99.42, list 99.41, session 98.93, steps 98.47, use 98.46, config 96.30; only equivalents left but in `list`                                                                                           |
| folder movers                | split 97.73 (equivalents), rename 96.26, move-folder 93.49, move-to-package 82.74                                                                                                                                                 |
| verdicts and listers         | verdicts 100, equivalents 98.15, kill-order 96.77, node-mutants 96.09, python_mutants 95.99, config 95.65, mutants 95.28, lanes 94.44, shell-mutants 93.98, tokens 93.94, cache 88.46, python-mutants 57.14, run.cjs not finished |
| lanes                        | node-coverage 99.10, node-hook 95.83, node-lane 91.98, node-checks 90.00, sandbox 86.96, lua-lane 83.40, node-sandbox 82.80; the others not reported                                                                              |

- **Left to do:** measure every file again, one at a time; write the equivalents into the
  configuration (none is listed yet) and judge them with `--check-equivalents`; `ahk-*.cjs`
  and `modules/*` are not measured. The Go lane's checks need `--check-ceiling=120`.
- **Known and not fixed:** a prepared `README.fr.md` with the wrong number of prints stops a
  package move after the files moved; the splitter accepts `--range a...b` then fails; a
  `../` chain ending in a slash is not re-pointed.
- **Resume:** `node tools/mutation/run.cjs tools/mutation/modules/tools-maintainer-mutation.mutation.json --file=<path> --workers=1 --check-ceiling=30 --report=<outside the checkout>`.

The paragraphs below describe the state before this work.

## Work to do

Measured on 32 files: **29.9 %** (8461 mutants judged, 303 survivors, 5631 no test reaches, 151 not judged (time budget)). Survivors: [tools-maintainer-mutation.survivors.tsv](tools-maintainer-mutation.survivors.tsv).

### Read first: the node lane and tests that use `vm`

The mutation tool serves a mutant through a module hook. A test that reads a
script and evaluates it with `vm` (most loaders under `{tools.test}/mutation`)
never receives it, so the tool as it stands reports **false survivors**: one of
them fails two tests when applied by hand. These figures were measured with a
private copy of the tool that writes every mutant to the sandbox's disk
(`const disk = true` in `node-lane.cjs`, `attack`) and counts `vm` scripts in
the coverage (`node-coverage.cjs`, `scriptsOf`: keep absolute-path URLs). Apply
the same two lines before believing a run; they are not committed (the tool is
being changed elsewhere).

The runs left out the checks longer than the ceiling (8 to 30 s): the
repository-wide gates, which judge no behavior of these files.

### Files left out

`{tools}/mutation/ahk-*.cjs` is being changed elsewhere: not measured, not to be touched. 14 files named by `tools-build.stryker.json` were dropped. The `mutation` sources measured are those of the newer tool (commit `fd41cb60dc`).

### Unused files

None proposed. The `modules/*.stryker.*` and harness files are run by hand (`npx stryker run`), the Go files are compiled by `go-lane.cjs`; all of them are the campaign's own tooling.

### Not measured: the mutation tool itself

`{tools}/mutation/*.cjs` and `*.py` have no score. The sources are newer than
this base, some of their checks are red against them and the others are slower
than the run's ceiling, so the run said nothing usable. Measure them on a base
that holds the newer tool and its checks, without `--check-ceiling`.

### No test runs them (list of behaviors)

- `{tools}/maintainer/windows-live-checks*.cjs` (about 4600 mutants, the list file alone 3381): no test loads them. They drive a real Windows session: the list is data (every check names steps that exist, identifiers unique); the steps, session, config and tray modules must restore the user's configuration and running applications after each check, also after a failure; an unknown check or a wrong flag is refused before anything is started.
- `{tools}/maintainer/update-nixpkgs-pin.cjs`: the pin and its hash change together or not at all.

- `{tools}/mutation/go/*.go`: the mutants listed and woven compile and change one operator at a time.
- `coverage.lua`, `failfast.lua`, `loads.lua` (run inside the Lua lane): a red test stops the run; executed lines are the ones recorded.
- `modules/` harnesses and Stryker configurations: a failing suite must end non-zero (a harness that swallows it would report 100 %).

### Tasks (six agents)

New tests go in `{tools.test}/mutation/tools/` (imitate `site-seo/gate.test.js`).

1. **Repository rewrites** — `move-folder.cjs`, `move-to-package.cjs`, `split-folder.cjs`, `rename-product.cjs`: a refused move changes nothing, every reference follows, the manifest records the former path.
2. **Windows live checks** — `windows-live-checks*.cjs`: the list, steps and session never act on the user's live configuration without restoring it; an unknown check is refused.
3. **Scaffolds and pins** — `new-*.cjs`, `scaffold-lib.cjs`, `update-nixpkgs-pin.cjs`, `check-competitor-links.cjs`: an existing target is never overwritten; a bad name is refused.
4. **Site** — `{tools}/site-seo/*`, `{tools}/social-preview/*`: a page over budget or with a missing tag fails; generated feeds, sitemap and JSON-LD are valid.
5. **Mutation verdicts** — `run.cjs`, `verdicts.cjs`, `equivalents.cjs`, `cache.cjs`, `config.cjs`, the mutant listers: a sample, a shard or a budget never passes; a stale equivalent fails; a cached verdict dies with its source.
6. **Mutation lanes** — `node-*`, `lua-lane.cjs`, `python-*`, `go-lane.cjs`, `sandbox.cjs`, with the four bugs below.

### Suspected bugs (mutation tool)

1. Node lane: a test that evaluates a script with `vm` never gets the mutant (false survivors).
2. A `node` lane followed by a `macos` lane crashes (`EISDIR` on `coverage-<worker>`).
3. Python lane: `dispose` crashes (`EACCES`) on an unreadable folder a mutant left, losing the report.
4. A mutant killed by its time limit can leave its child process running.

### Per file

| File                                                       | Mutants |        Score | Survivors | Unreached | Not judged |
| ---------------------------------------------------------- | ------: | -----------: | --------: | --------: | ---------: |
| `{tools.maintainer}/windows-live-checks-list.cjs`          |    3381 |        0.0 % |         0 |      3381 |            |
| `{tools.maintainer}/move-to-package.cjs`                   |     389 |        0.8 % |        22 |       364 |            |
| `{tools.maintainer}/windows-live-checks-session.cjs`       |     374 |        0.0 % |         0 |       374 |            |
| `{tools.maintainer}/windows-live-checks-steps.cjs`         |     327 |        0.0 % |         0 |       327 |            |
| `{tools.maintainer}/move-folder.cjs`                       |     505 |       52.3 % |        84 |       157 |            |
| `{tools.maintainer}/windows-live-checks.cjs`               |     173 |        0.0 % |         0 |       173 |            |
| `{tools.maintainer}/windows-live-checks-tray.cjs`          |     169 |        0.0 % |         0 |       169 |            |
| `{tools.maintainer}/split-folder.cjs`                      |     167 |        0.0 % |         0 |       167 |            |
| `{tools.maintainer}/windows-live-checks-use.cjs`           |     130 |        0.0 % |         0 |       130 |            |
| `{tools.maintainer}/rename-product.cjs`                    |     287 |       30.1 % |        13 |        82 |        151 |
| `{tools.maintainer}/check-competitor-links.cjs`            |      88 |        0.0 % |         0 |        88 |            |
| `{tools.maintainer}/new-hotstring.cjs`                     |     143 |       51.7 % |        50 |        19 |            |
| `{tools.maintainer}/new-geometry.cjs`                      |     154 |       61.7 % |        40 |        19 |            |
| `{tools.maintainer}/new-action.cjs`                        |     162 |       64.8 % |        33 |        24 |            |
| `{tools.maintainer}/scaffold-lib.cjs`                      |     120 |       59.2 % |        13 |        36 |            |
| `{tools.maintainer}/new-module.cjs`                        |     133 |       64.7 % |        36 |        11 |            |
| `{tools.maintainer}/windows-live-checks-typing.cjs`        |      38 |        0.0 % |         0 |        38 |            |
| `{tools.maintainer}/update-nixpkgs-pin.cjs`                |      30 |        0.0 % |         0 |        30 |            |
| `{tools.maintainer}/windows-live-checks-config.cjs`        |      27 |        0.0 % |         0 |        27 |            |
| `{tools.maintainer}/new-locale-key.cjs`                    |      19 |       15.8 % |         1 |        15 |            |
| `{tools}/site-seo/lib/llms.js`                             |     338 |       98.5 % |         5 |         0 |            |
| `{tools}/site-seo/lib/config.js`                           |     368 |       98.9 % |         4 |         0 |            |
| `{tools}/site-seo/lib/jsonld.js`                           |     371 |       99.7 % |         1 |         0 |            |
| `{tools}/social-preview/page.cjs`                          |     115 |       99.1 % |         1 |         0 |            |
| `{tools}/mutation/mutants.cjs`                             |     822 | not measured |           |           |            |
| `{tools}/mutation/ahk-batch.cjs`                           |     451 | not measured |           |           |            |
| `{tools}/mutation/ahk-weave.cjs`                           |     388 | not measured |           |           |            |
| `{tools}/mutation/python_mutants.py`                       |     374 | not measured |           |           |            |
| `{tools}/mutation/run.cjs`                                 |     369 | not measured |           |           |            |
| `{tools}/mutation/ahk-coverage.cjs`                        |     328 | not measured |           |           |            |
| `{tools}/mutation/python_server.py`                        |     316 | not measured |           |           |            |
| `{tools}/mutation/node-mutants.cjs`                        |     307 | not measured |           |           |            |
| `{tools}/social-preview/content.cjs`                       |     306 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/go/operators.go`                         |     290 | not measured |           |           |            |
| `{tools}/mutation/ahk-lane.cjs`                            |     275 | not measured |           |           |            |
| `{tools}/mutation/python-lane.cjs`                         |     255 | not measured |           |           |            |
| `{tools}/mutation/go-lane.cjs`                             |     252 | not measured |           |           |            |
| `{tools}/mutation/lua-lane.cjs`                            |     247 | not measured |           |           |            |
| `{tools}/mutation/ahk-syntax.cjs`                          |     221 | not measured |           |           |            |
| `{tools}/mutation/ahk-kill-state.cjs`                      |     218 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/glob.mjs`            |     193 | not measured |           |           |            |
| `{tools}/mutation/node-lane.cjs`                           |     193 | not measured |           |           |            |
| `{tools}/mutation/go/weave.go`                             |     186 | not measured |           |           |            |
| `{tools}/mutation/modules/optimizer.harness.cjs`           |     180 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/browser.mjs`         |     179 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/bundle.mjs`          |     178 | not measured |           |           |            |
| `{tools}/mutation/ahk-runner.cjs`                          |     167 | not measured |           |           |            |
| `{tools}/mutation/tokens.cjs`                              |     165 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/hooks.mjs`           |     158 | not measured |           |           |            |
| `{tools}/mutation/node-sandbox.cjs`                        |     155 | not measured |           |           |            |
| `{tools}/mutation/modules/analyzer-comparer.stryker.cjs`   |     140 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/compile.mjs`         |     128 | not measured |           |           |            |
| `{tools}/mutation/ahk-process.cjs`                         |     125 | not measured |           |           |            |
| `{tools}/mutation/ahk-fitness.cjs`                         |     123 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/run-tests.mjs`       |     118 | not measured |           |           |            |
| `{tools}/mutation/modules/ui-pages.stryker.mjs`            |     115 | not measured |           |           |            |
| `{tools}/mutation/config.cjs`                              |     114 | not measured |           |           |            |
| `{tools}/mutation/modules/analyzer-scores.harness.cjs`     |     105 | not measured |           |           |            |
| `{tools}/mutation/modules/analyzer-scores.stryker.mjs`     |      96 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/values.mjs`          |      96 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/index.mjs`           |      87 | not measured |           |           |            |
| `{tools}/social-preview/small_boards.cjs`                  |      87 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/node-coverage.cjs`                       |      86 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/stubs.mjs`           |      81 | not measured |           |           |            |
| `{tools}/mutation/cache.cjs`                               |      78 | not measured |           |           |            |
| `{tools}/mutation/go/module.go`                            |      74 | not measured |           |           |            |
| `{tools}/mutation/coverage.lua`                            |      72 | not measured |           |           |            |
| `{tools}/mutation/modules/video-presentation-ignorer.mjs`  |      71 | not measured |           |           |            |
| `{tools}/mutation/modules/optimizer.preload.cjs`           |      67 | not measured |           |           |            |
| `{tools}/mutation/node-checks.cjs`                         |      60 | not measured |           |           |            |
| `{tools}/social-preview/pictures.cjs`                      |      59 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/modules/ui-pages.check.cjs`              |      57 | not measured |           |           |            |
| `{tools}/mutation/verdicts.cjs`                            |      55 | not measured |           |           |            |
| `{tools}/mutation/equivalents.cjs`                         |      54 | not measured |           |           |            |
| `{tools}/social-preview/render.cjs`                        |      54 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/ahk-compose.cjs`                         |      53 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/app/page.svelte.js`  |      53 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/paths.mjs`           |      53 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/markup.mjs`          |      52 | not measured |           |           |            |
| `{tools}/mutation/go/main.go`                              |      48 | not measured |           |           |            |
| `{tools}/mutation/sandbox.cjs`                             |      48 | not measured |           |           |            |
| `{tools}/mutation/modules/generator.harness.cjs`           |      47 | not measured |           |           |            |
| `{tools}/mutation/python_coverage.py`                      |      44 | not measured |           |           |            |
| `{tools}/mutation/modules/analyzer-formats.harness.cjs`    |      42 | not measured |           |           |            |
| `{tools}/mutation/modules/generator.stryker.cjs`           |      41 | not measured |           |           |            |
| `{tools}/mutation/modules/analyzer-formats.targets.cjs`    |      40 | not measured |           |           |            |
| `{tools}/mutation/modules/optimizer.stryker.mjs`           |      40 | not measured |           |           |            |
| `{tools}/mutation/modules/video.stryker.mjs`               |      39 | not measured |           |           |            |
| `{tools}/site-seo/lib/indexnow.js`                         |      39 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/modules/svelte-site.stryker.mjs`         |      36 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/instrumenter.mjs`    |      36 | not measured |           |           |            |
| `{tools}/mutation/modules/analyzer-formats.stryker.mjs`    |      33 | not measured |           |           |            |
| `{tools}/mutation/kill-order.cjs`                          |      31 | not measured |           |           |            |
| `{tools}/social-preview/icons.cjs`                         |      30 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/modules/svelte-site/trace.mjs`           |      28 | not measured |           |           |            |
| `{tools}/mutation/modules/editor.stryker.mjs`              |      25 | not measured |           |           |            |
| `{tools}/mutation/node-hook.cjs`                           |      24 | not measured |           |           |            |
| `{tools}/mutation/ahk-tree.cjs`                            |      23 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/app/paths.js`        |      21 | not measured |           |           |            |
| `{tools}/mutation/failfast.lua`                            |      19 | not measured |           |           |            |
| `{tools}/mutation/lanes.cjs`                               |      17 | not measured |           |           |            |
| `{tools}/social-preview/markup.cjs`                        |      16 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/ahk-judge.cjs`                           |      14 | not measured |           |           |            |
| `{tools}/mutation/python-mutants.cjs`                      |      14 | not measured |           |           |            |
| `{tools}/site-seo/lib/statistics.js`                       |      13 |      100.0 % |         0 |         0 |            |
| `{tools}/mutation/modules/svelte-site/app/navigation.js`   |      12 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/app/state.svelte.js` |      11 | not measured |           |           |            |
| `{tools}/mutation/ahk-child.cjs`                           |      10 | not measured |           |           |            |
| `{tools}/mutation/loads.lua`                               |       7 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/infrastructure.mjs`  |       6 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/app/host.js`         |       4 | not measured |           |           |            |
| `{tools}/mutation/modules/svelte-site/app/environment.js`  |       3 | not measured |           |           |            |

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                     | Mutants |
| -------------------------------------------------------- | ------: |
| `tools/maintainer/windows-live-checks-list.cjs`          |    3381 |
| `tools/mutation/mutants.cjs`                             |     822 |
| `tools/maintainer/move-folder.cjs`                       |     505 |
| `tools/mutation/ahk-batch.cjs`                           |     451 |
| `tools/site-seo/lib/gate.js`                             |     438 |
| `tools/maintainer/move-to-package.cjs`                   |     389 |
| `tools/mutation/ahk-weave.cjs`                           |     388 |
| `tools/maintainer/windows-live-checks-session.cjs`       |     374 |
| `tools/mutation/python_mutants.py`                       |     374 |
| `tools/site-seo/lib/jsonld.js`                           |     371 |
| `tools/mutation/run.cjs`                                 |     369 |
| `tools/site-seo/lib/config.js`                           |     368 |
| `tools/site-seo/lib/llms.js`                             |     338 |
| `tools/mutation/ahk-coverage.cjs`                        |     328 |
| `tools/maintainer/windows-live-checks-steps.cjs`         |     327 |
| `tools/mutation/python_server.py`                        |     316 |
| `tools/mutation/node-mutants.cjs`                        |     307 |
| `tools/social-preview/content.cjs`                       |     306 |
| `tools/mutation/go/operators.go`                         |     290 |
| `tools/maintainer/rename-product.cjs`                    |     287 |
| `tools/mutation/ahk-lane.cjs`                            |     275 |
| `tools/site-seo/lib/html.js`                             |     268 |
| `tools/mutation/python-lane.cjs`                         |     255 |
| `tools/mutation/go-lane.cjs`                             |     252 |
| `tools/social-preview/board.cjs`                         |     249 |
| `tools/mutation/lua-lane.cjs`                            |     247 |
| `tools/site-seo/lib/browser-budget.js`                   |     235 |
| `tools/mutation/ahk-syntax.cjs`                          |     221 |
| `tools/mutation/ahk-kill-state.cjs`                      |     218 |
| `tools/site-seo/lib/site-pages.js`                       |     215 |
| `tools/mutation/modules/svelte-site/glob.mjs`            |     193 |
| `tools/mutation/node-lane.cjs`                           |     193 |
| `tools/mutation/go/weave.go`                             |     186 |
| `tools/social-preview/misfits.js`                        |     183 |
| `tools/mutation/modules/optimizer.harness.cjs`           |     180 |
| `tools/mutation/modules/svelte-site/browser.mjs`         |     179 |
| `tools/mutation/modules/svelte-site/bundle.mjs`          |     178 |
| `tools/maintainer/windows-live-checks.cjs`               |     173 |
| `tools/maintainer/windows-live-checks-tray.cjs`          |     169 |
| `tools/maintainer/split-folder.cjs`                      |     167 |
| `tools/mutation/ahk-runner.cjs`                          |     167 |
| `tools/mutation/tokens.cjs`                              |     165 |
| `tools/maintainer/new-action.cjs`                        |     162 |
| `tools/mutation/modules/svelte-site/hooks.mjs`           |     158 |
| `tools/mutation/node-sandbox.cjs`                        |     155 |
| `tools/maintainer/new-geometry.cjs`                      |     154 |
| `tools/site-seo/lib/head.js`                             |     152 |
| `tools/maintainer/new-hotstring.cjs`                     |     143 |
| `tools/mutation/modules/analyzer-comparer.stryker.cjs`   |     140 |
| `tools/maintainer/new-module.cjs`                        |     133 |
| `tools/maintainer/windows-live-checks-use.cjs`           |     130 |
| `tools/mutation/modules/svelte-site/compile.mjs`         |     128 |
| `tools/mutation/ahk-process.cjs`                         |     125 |
| `tools/mutation/ahk-fitness.cjs`                         |     123 |
| `tools/site-seo/lib/feed.js`                             |     121 |
| `tools/maintainer/scaffold-lib.cjs`                      |     120 |
| `tools/mutation/modules/svelte-site/run-tests.mjs`       |     118 |
| `tools/site-seo/cli.js`                                  |     118 |
| `tools/site-seo/lib/sitemap.js`                          |     118 |
| `tools/mutation/modules/ui-pages.stryker.mjs`            |     115 |
| `tools/site-seo/lib/share-image.js`                      |     115 |
| `tools/social-preview/page.cjs`                          |     115 |
| `tools/mutation/config.cjs`                              |     114 |
| `tools/mutation/modules/analyzer-scores.harness.cjs`     |     105 |
| `tools/mutation/modules/analyzer-scores.stryker.mjs`     |      96 |
| `tools/mutation/modules/svelte-site/values.mjs`          |      96 |
| `tools/maintainer/check-competitor-links.cjs`            |      88 |
| `tools/mutation/modules/svelte-site/index.mjs`           |      87 |
| `tools/social-preview/small_boards.cjs`                  |      87 |
| `tools/mutation/node-coverage.cjs`                       |      86 |
| `tools/site-seo/lib/csp.js`                              |      82 |
| `tools/mutation/modules/svelte-site/stubs.mjs`           |      81 |
| `tools/mutation/cache.cjs`                               |      78 |
| `tools/mutation/go/module.go`                            |      74 |
| `tools/mutation/coverage.lua`                            |      72 |
| `tools/mutation/modules/video-presentation-ignorer.mjs`  |      71 |
| `tools/mutation/modules/optimizer.preload.cjs`           |      67 |
| `tools/mutation/node-checks.cjs`                         |      60 |
| `tools/social-preview/pictures.cjs`                      |      59 |
| `tools/mutation/modules/ui-pages.check.cjs`              |      57 |
| `tools/mutation/verdicts.cjs`                            |      55 |
| `tools/mutation/equivalents.cjs`                         |      54 |
| `tools/social-preview/published.cjs`                     |      54 |
| `tools/social-preview/render.cjs`                        |      54 |
| `tools/mutation/ahk-compose.cjs`                         |      53 |
| `tools/mutation/modules/svelte-site/app/page.svelte.js`  |      53 |
| `tools/mutation/modules/svelte-site/paths.mjs`           |      53 |
| `tools/mutation/modules/svelte-site/markup.mjs`          |      52 |
| `tools/mutation/go/main.go`                              |      48 |
| `tools/mutation/sandbox.cjs`                             |      48 |
| `tools/mutation/modules/generator.harness.cjs`           |      47 |
| `tools/mutation/python_coverage.py`                      |      44 |
| `tools/site-seo/lib/generate.js`                         |      43 |
| `tools/mutation/modules/analyzer-formats.harness.cjs`    |      42 |
| `tools/mutation/modules/generator.stryker.cjs`           |      41 |
| `tools/mutation/modules/analyzer-formats.targets.cjs`    |      40 |
| `tools/mutation/modules/optimizer.stryker.mjs`           |      40 |
| `tools/mutation/modules/video.stryker.mjs`               |      39 |
| `tools/site-seo/lib/indexnow.js`                         |      39 |
| `tools/maintainer/windows-live-checks-typing.cjs`        |      38 |
| `tools/mutation/modules/svelte-site.stryker.mjs`         |      36 |
| `tools/mutation/modules/svelte-site/instrumenter.mjs`    |      36 |
| `tools/mutation/modules/analyzer-formats.stryker.mjs`    |      33 |
| `tools/mutation/kill-order.cjs`                          |      31 |
| `tools/maintainer/update-nixpkgs-pin.cjs`                |      30 |
| `tools/social-preview/icons.cjs`                         |      30 |
| `tools/mutation/modules/svelte-site/trace.mjs`           |      28 |
| `tools/maintainer/windows-live-checks-config.cjs`        |      27 |
| `tools/mutation/modules/editor.stryker.mjs`              |      25 |
| `tools/mutation/node-hook.cjs`                           |      24 |
| `tools/mutation/ahk-tree.cjs`                            |      23 |
| `tools/mutation/modules/svelte-site/app/paths.js`        |      21 |
| `tools/maintainer/new-locale-key.cjs`                    |      19 |
| `tools/mutation/failfast.lua`                            |      19 |
| `tools/mutation/lanes.cjs`                               |      17 |
| `tools/social-preview/markup.cjs`                        |      16 |
| `tools/mutation/ahk-judge.cjs`                           |      14 |
| `tools/mutation/python-mutants.cjs`                      |      14 |
| `tools/site-seo/lib/statistics.js`                       |      13 |
| `tools/mutation/modules/svelte-site/app/navigation.js`   |      12 |
| `tools/mutation/modules/svelte-site/app/state.svelte.js` |      11 |
| `tools/mutation/ahk-child.cjs`                           |      10 |
| `tools/mutation/loads.lua`                               |       7 |
| `tools/mutation/modules/svelte-site/infrastructure.mjs`  |       6 |
| `tools/mutation/modules/svelte-site/app/host.js`         |       4 |
| `tools/mutation/modules/svelte-site/app/environment.js`  |       3 |
