# Mutation lot: tools-dev-bench

Developer, benchmark, locale and audit scripts. Branch `mutation/tools-dev-bench`. Tests: node + python. Rules: [README.md](README.md).

## Work to do

Measured on 29 files: **78.3 %** (8723 mutants judged, 424 survivors, 1466 no test reaches, 2533 not judged (time budget)). Survivors: [tools-dev-bench.survivors.tsv](tools-dev-bench.survivors.tsv).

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

### Files already done

21 files named by `tools-build.stryker.json` were dropped.

### Not judged: run these first

The Python lane ran out of time on `{tools}/dev/field-report/*` (the files that
strip personal data among them), `{tools}/locale/*`, `{tools}/lib/*.py`,
`dev/run-app/*.py` and `scrub-release-notes.py`: a 1200-mutant sample gave
figures for three of them only. Judge them with
`--file='tools/dev/field-report/*.py'` before writing.

### Unused files, proposed for deletion

- `{tools}/bench/linux-trigger-recognition.lua`: `git grep linux-trigger-recognition` finds no command, workflow, document or test.
- `{tools}/bench/linux-input-dispatch.lua`: only the lint baselines name it.
- `{tools}/bench/linux-metrics-reader.py` and `.lua`: nothing runs them but the Python one's own `linux_metrics_reader_mutation_test.py`.

`{tools}/bench/linux-hot-path.lua` and `linux-module-graph.lua` are kept: the Linux release memory note names them as measures run by hand.

### No test runs them (list of behaviors)

- The kept Lua benches: report only, never touch the user's data; a wrong repository root exits non-zero.
- `{tools}/lib/layout_export_host_step.lua`, `layout_source_export.lua` (run by the layout editor export tests): a refused layout or unreadable input exits non-zero with the shared reader's message and prints no result.
- `{tools}/bench/macos-metrics/init.lua` (Mac only, run by the bench workflow): no event tap, no personal data, errors reported in the result file.

### Tasks (six agents, each with its files and new test files)

New Node tests go in `{tools.test}/mutation/tools/dev/`, new Python tests beside the source as `<name>_cases_test.py` (imitate the `*_mutation_test.py` files already there).

1. **What leaves a user's machine** — `field-report-redact.py`, `field-log-scrub.py`, `scrub-release-notes.py`, `field-report-tidy.py`, `field-report-paths.py`. Every kind of personal data (user name, home path, email, machine name, typed text) is removed or the step fails; nothing outside the report is touched; a second pass changes nothing.
2. **Field report reading** — `field-log-analyse.py`, `field-report-facts.py`, `field-todo-summary.py`, `field-guided.py`, `field-ips-summary.py`, `hotstring-collisions.py`. Verdicts match the log's facts; a truncated or foreign log is refused or reported, never read as success; counts and times are right.
3. **CI and host helpers** — `ubuntu_apt.py`, `prepare_windows_key_combination_cohort_inputs.py`, `git_bash.py`, `host_capabilities.py`, `paths.py`, `macos_dev_go.py`, `stage-macos-dev-ollama-catalogue.py`, `source-areas.py`, `regen-staged.cjs`, the two coordinator scripts. Failures propagate with a non-zero exit, retries are bounded, a tampered input is refused, staged regeneration never loses unstaged work.
4. **Locales and flags** — `generate_flags.py`, `check_locales.py`, `fix_locale_control_chars.py`. A missing or extra key, a broken placeholder or a control character is reported; fixing changes only the bad characters; flag drawings keep size and colors.
5. **Measures and demo data** — `verify-analyser-scores.cjs`, `gen-demo-metrics.cjs`, `rank-graded-costs.cjs`, `linux-session-bench.py`, `linux_full_catalogue.py`, `macos-metrics/run.py`. A score off its reference fails; budgets fail above the limit; demo data is deterministic and holds no real typing.
6. **AutoHotkey developer tools and the keystroke bench** — `{tools}/dev/ahk/*`, `dev/lib/*`, `bench/ai-keystroke/*`, `bench/metrics-windows.cjs`, `deprecated-script.cjs`, `site/*`. Watchers install and uninstall only their own task; personal configuration is never published; a wrong flag is refused before anything runs.

### Suspected bugs

None in these files. In the mutation tool (lot tools-maintainer-mutation): the python lane crashes at exit (`EACCES` on `rmdir`) when a mutant leaves an unreadable folder, losing the report; a mutant killed by its time limit can leave its child process running (one spent 57 minutes of CPU).

### Per file

| File                                                          | Mutants |        Score | Survivors | Unreached | Not judged |
| ------------------------------------------------------------- | ------: | -----------: | --------: | --------: | ---------: |
| `{tools}/bench/linux-session-bench.py`                        |     723 |        4.3 % |       117 |       575 |            |
| `{tools}/bench/linux_full_catalogue.py`                       |     257 |        4.7 % |        64 |       181 |            |
| `{tools}/audit/source-areas.py`                               |     223 |        0.0 % |         0 |       223 |            |
| `{tools}/bench/macos-metrics/run.py`                          |     254 |       14.6 % |         4 |       213 |            |
| `{tools}/locale/check_locales.py`                             |     140 |        0.0 % |         0 |       140 |            |
| `{tools}/dev/field-report/field-log-analyse.py`               |    2170 |       92.5 % |       107 |        12 |        591 |
| `{tools}/dev/measure/verify-analyser-scores.cjs`              |    1923 |       95.9 % |        78 |         0 |            |
| `{tools}/dev/field-report/field-report-redact.py`             |     382 | not measured |         0 |        49 |        333 |
| `{tools.lib}/git_bash.py`                                     |      48 | not measured |         0 |        40 |          8 |
| `{tools}/bench/metrics-windows.cjs`                           |     173 |       84.4 % |         3 |        24 |            |
| `{tools.ci}/ubuntu_apt.py`                                    |     794 |       97.7 % |        18 |         0 |            |
| `{tools}/dev/ahk/bench-ahk-reload.cjs`                        |     311 |       96.8 % |         8 |         2 |            |
| `{tools}/dev/ahk/ahk-reload-trace.cjs`                        |     120 |       93.3 % |         8 |         0 |            |
| `{tools}/dev/ahk/place-baseline-scripts.cjs`                  |      26 |       73.1 % |         1 |         6 |            |
| `{tools.ci}/prepare_windows_key_combination_cohort_inputs.py` |     331 |       98.8 % |         4 |         0 |            |
| `{tools}/dev/field-report/field-ips-summary.py`               |     216 |       98.6 % |         3 |         0 |            |
| `{tools}/dev/field-report/field-guided.py`                    |     493 |       99.6 % |         2 |         0 |            |
| `{tools}/bench/linux-metrics-reader.py`                       |     109 |       98.2 % |         2 |         0 |            |
| `{tools}/dev/coordinator/renumber-suite-ordinals.cjs`         |      48 |       95.8 % |         2 |         0 |            |
| `{tools}/dev/field-report/field-todo-summary.py`              |     649 | not measured |         0 |         1 |        648 |
| `{tools}/dev/ahk/ahk-reload-report.cjs`                       |     243 |       99.6 % |         1 |         0 |            |
| `{tools}/dev/regen-staged.cjs`                                |      98 |       99.0 % |         1 |         0 |            |
| `{tools}/dev/lib/ahk-used-config.cjs`                         |      42 |       97.6 % |         1 |         0 |            |
| `{tools}/dev/field-report/field-report-facts.py`              |     888 | not measured |         0 |         0 |        164 |
| `{tools}/locale/generate_flags.py`                            |     722 | not measured |         0 |         0 |        133 |
| `{tools}/dev/run-app/stage-macos-dev-ollama-catalogue.py`     |     363 | not measured |         0 |         0 |        363 |
| `{tools}/bench/linux-input-dispatch.lua`                      |     279 | not measured |           |           |            |
| `{tools}/bench/linux-hot-path.lua`                            |     250 | not measured |           |           |            |
| `{tools}/bench/linux-module-graph.lua`                        |     238 | not measured |           |           |            |
| `{tools}/bench/ai-keystroke/lib/strategies.cjs`               |     213 |      100.0 % |         0 |         0 |            |
| `{tools}/dev/field-report/field-log-scrub.py`                 |     211 | not measured |         0 |         0 |         39 |
| `{tools}/locale/fix_locale_control_chars.py`                  |     160 | not measured |         0 |         0 |         29 |
| `{tools}/dev/run-app/macos_dev_go.py`                         |     147 | not measured |         0 |         0 |        147 |
| `{tools}/bench/macos-metrics/init.lua`                        |     136 | not measured |           |           |            |
| `{tools}/dev/field-report/field-report-paths.py`              |     118 | not measured |         0 |         0 |         21 |
| `{tools}/bench/linux-trigger-recognition.lua`                 |     114 | not measured |           |           |            |
| `{tools}/dev/ahk/try-ahk-exit-while-opening.cjs`              |     112 |      100.0 % |         0 |         0 |            |
| `{tools}/dev/field-report/field-report-tidy.py`               |     110 | not measured |         0 |         0 |         20 |
| `{tools}/bench/linux-metrics-reader.lua`                      |     102 | not measured |           |           |            |
| `{tools}/dev/scrub-release-notes.py`                          |      97 | not measured |         0 |         0 |         18 |
| `{tools}/dev/site/site-context.cjs`                           |      81 |      100.0 % |         0 |         0 |            |
| `{tools}/dev/field-report/hotstring-collisions.py`            |      58 | not measured |         0 |         0 |         10 |
| `{tools.lib}/layout_export_host_step.lua`                     |      56 | not measured |           |           |            |
| `{tools}/dev/ahk/watch-ahk.js`                                |      44 |      100.0 % |         0 |         0 |            |
| `{tools.lib}/host_capabilities.py`                            |      35 | not measured |         0 |         0 |          6 |
| `{tools.lib}/layout_source_export.lua`                        |      31 | not measured |           |           |            |
| `{tools}/dev/site/write-branch.js`                            |      20 |      100.0 % |         0 |         0 |            |
| `{tools}/dev/ahk/ahk-reload-scripts.cjs`                      |      17 |      100.0 % |         0 |         0 |            |
| `{tools}/dev/deprecated-script.cjs`                           |      16 |      100.0 % |         0 |         0 |            |
| `{tools}/dev/ahk/uninstall-ahk-watcher.js`                    |      15 |      100.0 % |         0 |         0 |            |
| `{tools.lib}/paths.py`                                        |      15 | not measured |         0 |         0 |          3 |
| `{tools}/dev/lib/demo-sequences.cjs`                          |      12 |      100.0 % |         0 |         0 |            |

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                        | Mutants |
| ----------------------------------------------------------- | ------: |
| `tools/dev/field-report/field-log-analyse.py`               |    2170 |
| `tools/dev/measure/verify-analyser-scores.cjs`              |    1923 |
| `tools/dev/site/gen-demo-metrics.cjs`                       |    1516 |
| `tools/dev/field-report/field-report-facts.py`              |     888 |
| `tools/ci/ubuntu_apt.py`                                    |     794 |
| `tools/bench/linux-session-bench.py`                        |     723 |
| `tools/locale/generate_flags.py`                            |     722 |
| `tools/dev/field-report/field-todo-summary.py`              |     649 |
| `tools/dev/field-report/field-guided.py`                    |     493 |
| `tools/bench/ai-keystroke/suite.cjs`                        |     488 |
| `tools/dev/field-report/field-report-redact.py`             |     382 |
| `tools/dev/ahk/bench-ahk-startup.cjs`                       |     379 |
| `tools/dev/run-app/stage-macos-dev-ollama-catalogue.py`     |     363 |
| `tools/bench/ai-keystroke/lib/mock-server.cjs`              |     349 |
| `tools/ci/prepare_windows_key_combination_cohort_inputs.py` |     331 |
| `tools/dev/ahk/bench-ahk-reload.cjs`                        |     311 |
| `tools/bench/linux-input-dispatch.lua`                      |     279 |
| `tools/bench/linux_full_catalogue.py`                       |     257 |
| `tools/bench/macos-metrics/run.py`                          |     254 |
| `tools/bench/linux-hot-path.lua`                            |     250 |
| `tools/dev/ahk/ahk-reload-report.cjs`                       |     243 |
| `tools/bench/linux-module-graph.lua`                        |     238 |
| `tools/dev/measure/rank-graded-costs.cjs`                   |     228 |
| `tools/audit/source-areas.py`                               |     223 |
| `tools/bench/ai-keystroke/bench.cjs`                        |     223 |
| `tools/bench/ai-keystroke/lib/report.cjs`                   |     220 |
| `tools/dev/field-report/field-ips-summary.py`               |     216 |
| `tools/dev/coordinator/backport-mount-edits.cjs`            |     215 |
| `tools/bench/ai-keystroke/lib/strategies.cjs`               |     213 |
| `tools/dev/field-report/field-log-scrub.py`                 |     211 |
| `tools/bench/ai-keystroke/lib/client.cjs`                   |     185 |
| `tools/bench/ai-keystroke/lib/phases.cjs`                   |     183 |
| `tools/bench/metrics-windows.cjs`                           |     173 |
| `tools/locale/fix_locale_control_chars.py`                  |     160 |
| `tools/dev/doctor.cjs`                                      |     156 |
| `tools/dev/ahk/bench-ahk-compare.cjs`                       |     149 |
| `tools/dev/run-app/macos_dev_go.py`                         |     147 |
| `tools/dev/ahk/bench-ahk-parse.cjs`                         |     146 |
| `tools/dev/ahk/bench-ahk-keystroke.cjs`                     |     141 |
| `tools/locale/check_locales.py`                             |     140 |
| `tools/bench/macos-metrics/init.lua`                        |     136 |
| `tools/dev/ahk/sync-private-ahk.js`                         |     122 |
| `tools/dev/ahk/ahk-reload-trace.cjs`                        |     120 |
| `tools/dev/field-report/field-report-paths.py`              |     118 |
| `tools/bench/linux-trigger-recognition.lua`                 |     114 |
| `tools/dev/ahk/try-ahk-exit-while-opening.cjs`              |     112 |
| `tools/dev/field-report/field-report-tidy.py`               |     110 |
| `tools/bench/linux-metrics-reader.py`                       |     109 |
| `tools/bench/linux-metrics-reader.lua`                      |     102 |
| `tools/dev/regen-staged.cjs`                                |      98 |
| `tools/dev/scrub-release-notes.py`                          |      97 |
| `tools/dev/lib/ahk-boot-profile.cjs`                        |      94 |
| `tools/bench/ai-keystroke/lib/app-request.cjs`              |      93 |
| `tools/dev/site/css-px-to-rem.cjs`                          |      89 |
| `tools/dev/ahk/install-ahk-watcher.js`                      |      86 |
| `tools/dev/site/site-context.cjs`                           |      81 |
| `tools/dev/measure/measure-issue-url-limits.cjs`            |      79 |
| `tools/dev/field-report/hotstring-collisions.py`            |      58 |
| `tools/lib/layout_export_host_step.lua`                     |      56 |
| `tools/dev/coordinator/renumber-suite-ordinals.cjs`         |      48 |
| `tools/lib/git_bash.py`                                     |      48 |
| `tools/dev/ahk/watch-ahk.js`                                |      44 |
| `tools/dev/lib/ahk-used-config.cjs`                         |      42 |
| `tools/lib/host_capabilities.py`                            |      35 |
| `tools/lib/layout_source_export.lua`                        |      31 |
| `tools/dev/ahk/place-baseline-scripts.cjs`                  |      26 |
| `tools/dev/ahk/remove_ahk_personal_configuration.js`        |      26 |
| `tools/dev/site/write-branch.js`                            |      20 |
| `tools/dev/ahk/ahk-reload-scripts.cjs`                      |      17 |
| `tools/dev/deprecated-script.cjs`                           |      16 |
| `tools/dev/ahk/uninstall-ahk-watcher.js`                    |      15 |
| `tools/lib/paths.py`                                        |      15 |
| `tools/dev/lib/demo-sequences.cjs`                          |      12 |
