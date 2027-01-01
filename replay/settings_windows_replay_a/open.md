# settings-windows, replay A: what stays open

`apps/ergoptia/src/windows/settings/engine/migration/migrate.ahk` on base 98c476cb6f with the owner's five uncommitted edits. The verdicts count only if its commit holds the same bytes:

- `03bd7551680861f16c9032dcddfea7b2de49901f482967310dc935f32a41ce00` `apps/ergoptia/src/windows/settings/engine/migration/migrate.ahk`
- `c55bc5a13eb0795cf93aff26420e5998b673e7183ce6cf747e10549a1a532aa3` `apps/ergoptia/src/windows/tests/unit/settings/engine/migration/rules/test_migrate_plan_refusals.ahk`

Parts judged: 3 of 16; only their mutants are listed here (until 16 of 16, the older list of capped mutants is in migrate.report.json.gz). Pass: without the 60 s limit, `--quick` (tests that only load beside the mutant left out). States: `{"killed":754,"invalid":1,"equivalent, not re-run":15,"not judged":1}`. Listed equivalents were not judged again.

## 0 survived


## 1 capped, not judged

- line 1355, occurrence 3: `0` becomes `1`, 17107 tests not run

## Seen and not repaired

- `tools/test/lib/wine-batch-results.cjs` line 41, called by `tools/mutation/ahk-process.cjs` line 132 at each poll: a run stops with « Cannot read properties of undefined (reading 'replace') » when plan.tsv is read while a line of it is still being written. Seen once after 75 minutes; the verdicts were kept.
