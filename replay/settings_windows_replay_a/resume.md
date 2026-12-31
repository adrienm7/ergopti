# Resume replay A of settings-windows

**Settled:** `transition.ahk` whole (imported by its owner). `migrate.ahk`: every kill in `migrate.jsonl.gz`, renewed about every three hours.
**Open:** `open.md`; the pass without the 60 s limit judges the 184 mutants the first pass left, about 7 an hour on four cores.

`migrate.ahk` and `rules/test_migrate_plan_refusals.ahk` were measured as they are in 9eea98a5f9 (same bytes, checked on GitHub), over the rest of 98c476cb6f.

1. Host: section 1 of `mutation-brief.md`, checkout of 98c476cb6f in /home/user/ergopti, then
   `git checkout 9eea98a5f9 -- apps/ergoptia/src/windows/settings/engine/migration/migrate.ahk apps/ergoptia/src/windows/tests/unit/settings/engine/migration/rules/test_migrate_plan_refusals.ahk`
2. Store, from this folder (`store.jsonl.gz` also holds the coverage; the second file adds the later kills):
   `mkdir -p /home/user/ergopti/.mutation-cache && zcat store.jsonl.gz migrate.jsonl.gz > /home/user/ergopti/.mutation-cache/9f0248aa6e5c1aee.jsonl`
3. As runner, in /home/user/ergopti:
   `BROWSER=/bin/true node tools/mutation/run.cjs tools/mutation/modules/settings-windows.mutation.json --file=apps/ergoptia/src/windows/settings/engine/migration/migrate.ahk --workers=4 --quick --report=<outside the checkout>/v2-full.json`

A stop with « reading 'replace' » is the race written in `open.md`: give the same command again (`measure.sh` does it by itself).
The survivors of a `--quick` run are never kept: they are judged again at each start.
