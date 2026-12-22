# Skills audit, 2026-12-21

Scope: `AGENTS.md`, every canonical skill under `.agents/skills/` (SKILL.md and
references), and the routing of `docs/memory/`. The `.claude/skills/` mirror is
regenerated with `node tools/agents/sync-skills.cjs write`. Every claim below
was checked against the tree at `origin/dev` 2026-12-21 (after the 2026-12
restructure into `apps/` and `packages/`).

## Summary

- A new always-run check, `tools/test/test-agent-skills-references.cjs`
  (`npm run test:agent-skills-references`, engine
  `tools/agents/audit-skills.cjs`), fails on any stale path, npm script,
  relative link, skill name or memory slug named by `AGENTS.md`, a skill or the
  memory index, and on an invalid front matter, a description over the
  1024-character Agent Skills budget or outside the plain YAML subset, or a
  SKILL.md body over 220 lines. It found 23 stale references on its first run.
- Every stale reference is fixed; the Hammerspoon and Linux skills were
  rewritten where their mechanism had moved, not only their paths.
- Every description now names what the skill covers and the French and
  English phrasings that should load it.
- Three recurring jobs had no skill and now have one
  (`coordinate-cloud-sessions`, `release-to-main`, `read-field-report`); two
  more are sections in their natural home (sealed updater sources in
  `ahk-driver`, JS check ordinals in `verify-change`).
- Duplicated guidance now has one canonical home and links elsewhere.

## Stale references found and fixed

| Skill                 | Stale claim                                                                                                                                                                                                          | Now                                                                                                                                                                                         |
| --------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `hammerspoon-driver`  | `adapters/shell_runner.lua:33`, `lib/logger.lua:994`, `lib/fs_dir.lua`, `ui/menu/menu_llm/models_manager_mlx.lua`, `platform/remap/watchers.lua`, `ui/menu/init.lua`, `modules/gestures/actions.lua`, `init.lua:198` | `core/process/adapters/shell_runner.lua`, `core/logger/engine/logger.lua`, `core/fs/engine/dir.lua`, `ai/ui/menu/models/manager_mlx.lua`, …; symbols instead of line numbers, which drift   |
| `hammerspoon-driver`  | "two quit paths both `os.exit`; replicate the teardown in three sites"                                                                                                                                               | every controlled exit goes through `TerminationCoordinator.request_user_exit`; a teardown step goes to `teardown_all_resources` (and `shutdown_all_resources` for an uncontrolled shutdown) |
| `hammerspoon-driver`  | crash-report guard `tests/unit/modules/diagnostics/…`                                                                                                                                                                | `tests/unit/diagnostics/engine/reports/test_crash_report_deferred_off_hot_path.lua`                                                                                                         |
| `linux-driver`        | tap-holds in `platform/remap/tap_hold_{engine,loader,writer,manager}.lua`                                                                                                                                            | `tap_hold/engine/{engine,loader,writer,manager}.lua`; the "what was fixed" history section is replaced by three settled decisions                                                           |
| `logger`              | `tests/meta/infra/logger/test_logger_pairing.ahk`                                                                                                                                                                    | `tools/test/test-logger-lifecycle-pairing.cjs` (every driver) and `tests/meta/core/logger/test_pairing.ahk`                                                                                 |
| `i18n`                | `tests/meta/infra/i18n/test_locale_json_valid.ahk`                                                                                                                                                                   | `tools/test/test-locale-catalogue-complete.cjs`, `tools/lint/audit-translations.cjs`, and `npm run gen` for the mount                                                                       |
| `cross-driver-parity` | `test:no-fallback-literals`                                                                                                                                                                                          | `test:no-fallbacks`                                                                                                                                                                         |
| `ship-fix`            | the guard example's `hotstrings_config.ahk` and `hotstrings/hotstrings.ahk`                                                                                                                                          | `hotstrings/engine/catalogue/config.ahk`, `hotstrings/ui/menu/hotstrings.ahk`, guard `test_config.ahk`                                                                                      |
| `verify-change`       | "fewer than 66 checks", `windows/tests/`, `e2e/run_e2e.ahk`                                                                                                                                                          | the `planned_count` of `--list-features` (837 on Linux), `apps/ergoptia/windows/tests/`, `tests/e2e/run_e2e.ahk`                                                                            |
| `false-green-tests`   | a scoreboard of 153 tautologies, 17 vacuous absences, 374 pcall-only                                                                                                                                                 | every baseline count is 0; any finding is new. `corpus-skip` and `unfloored-scan`, reported by the tool, are now documented                                                                 |
| `false-green-tests`   | `test_prediction_engine.lua`, `meta/test_fs_dir_iterator_contract.lua`                                                                                                                                               | `tests/unit/ai/engine/prediction/test_engine.lua`, `tests/meta/lua_safety/test_fs_dir_iterator_contract.lua`                                                                                |
| `meta-test`           | example `modules/foo/bar.lua`                                                                                                                                                                                        | a placeholder, and the reseal duty of `run_all.ahk`                                                                                                                                         |

## Contradictions and duplication resolved

- `website` restated half of `quality-bar` (choosing a solution, engineering
  principles, styling rules). It now keeps only the site's deltas (hosting,
  locales, content files, hue-sweep test, page budgets, old browsers, site
  gates) and points to `quality-bar` for the rest.
- `hammerspoon-driver` restated the absolute-command-path rule of
  `cross-driver-parity`; it now links there and keeps only the macOS
  specifics.
- `false-green-tests` was 272 lines; the pattern catalogue moved to
  `references/patterns.md` and the body keeps a one-line index, the ratchet
  and the regression-test checklist.
- The reseal of the Windows updater seal was documented only in two memory
  entries and `TODO.md`; `meta-test` told agents to add `#Include` lines to
  `run_all.ahk` without saying that file is sealed. The procedure now lives
  in `ahk-driver` ("Sealed updater sources"), and `meta-test` and
  `coordinate-cloud-sessions` link to it.

## Gaps filled

| Recurring work                                                       | Where                                                                                                                           |
| -------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| A parent orchestrating cloud child sessions and integration branches | new skill `coordinate-cloud-sessions` (+ `references/cloud-host.md`, the host recipe that made this audit's own gates runnable) |
| JS feature-inventory ordinals                                        | `verify-change`, "Adding a JS check"; collisions in `coordinate-cloud-sessions`                                                 |
| Windows updater reseal                                               | `ahk-driver`, "Sealed updater sources"                                                                                          |
| i18n mount rebuild order in merges                                   | `coordinate-cloud-sessions` (package first, then `npm run gen`, before `--continue`) and `i18n` step 4                          |
| Field-report reading                                                 | new skill `read-field-report`                                                                                                   |
| Release to main                                                      | new skill `release-to-main`                                                                                                     |

## Descriptions

Descriptions decide when a skill loads, so each now states its subject in
concrete terms and lists the user phrasings, in French and English, that
should trigger it ("corrige le driver macOS", "fais un audit AHK", "publie une
version stable", "lis le field report", …). Neighbouring skills name each
other where a request could match both (`orchestrate-pass` and
`coordinate-cloud-sessions`, `adversarial-audit` and `perf-profiling` and
`implement-audit-findings`).

## AGENTS.md and memory routing

`AGENTS.md` stays the small common contract: no procedure moved into it. The
memory index now states that procedures live in skills and knowledge in
memory, so a "how do I" question is routed to a skill rather than a topic.

## Not done, and why

- `adversarial-audit` and `perf-profiling` have no Linux scope reference, and
  `tools/audit/workflow.cjs` accepts only the AHK and Hammerspoon scopes. A
  Linux reference needs a measured audit of the daemon first; writing one from
  reading alone would repeat the stale-skill problem this audit fixes.
- The gate checks that a named path exists, not that the behaviour a skill
  describes is still true. The Hammerspoon and Linux rewrites were checked by
  reading the code; the other skills' behavioural claims were spot-checked.
