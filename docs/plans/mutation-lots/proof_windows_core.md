# Mutation lot: proof_windows_core

The four Windows core lots measured again from nothing, each kill confirmed alone in a fresh process. Branch
`mutation/proof_windows_core`, lane `windows` (Wine). Rules: [README.md](README.md).

- Files: every source of `core-windows-fs-text`, `core-windows-lifecycle`, `core-windows-net-logger` and
  `core-windows-ui`, but `failure_host.ahk` and `http_client.ahk`, which another session measures.
- `core-windows-fs-text` now selects every test of the packages; the three others, the package tests the former
  `core-windows` configuration was given after it was split.

## State on 31 December, 23:00 (Paris): under way

No survivor so far. A mutant stopped by a time limit counts as killed, but no test names it.

| Sources below `core`                  | Mutants | Killed | Time limit | Do not compile | Equivalents  | Not judged |
| ------------------------------------- | ------: | -----: | ---------: | -------------: | ------------ | ---------: |
| `fs/adapters/file_publication.ahk`    |     215 |    199 |          0 |              2 | 14 checked   |          0 |
| the five other adapters of `fs`       |     800 |    783 |          1 |              2 | 14 checked   |          0 |
| `fs/adapters/file_system.ahk`         |   3,164 |  2,966 |         41 |              2 | 155 to check |          0 |
| `fs/engine`                           |     771 |    745 |         10 |              0 | 16 to check  |          0 |
| `text/engine/toml`, at the last count |   8,735 |  2,428 |          0 |              0 | 386 to check |      5,921 |

## Open

- The rest of `text/engine/toml`, then `text/engine`, and all of `lifecycle`, `net-logger` and `ui`.
- The listed equivalents « to check », and those of the files not measured yet: each has to meet every test that
  reaches its line. This is the slow part.
- The mutants stopped by a time limit: find the test that names each.

## Resume

The last commit of the branch may hold the verdicts, `proof_windows_core.verdicts.jsonl.xz`. From the root:

```bash
mkdir -p .mutation-cache
xz -dc docs/plans/mutation-lots/proof_windows_core.verdicts.jsonl.xz > .mutation-cache/6509ae795bdfbde9.jsonl
```

That is the store of `core-windows-fs-text`. Then each group of files takes three passes, which share the store.

1. The tests of its folder alone. A kill there holds for the full list; a survivor meets the others in pass 2. A
   copy of the configuration would have a store of its own, so this preload, kept outside the checkout as
   `narrow.cjs`, narrows the tests:

   ```js
   const config = require(`${process.cwd()}/tools/mutation/config.cjs`);
   const read = config.readConfig;
   const keep = new RegExp(process.env.NARROW);
   config.readConfig = (file) => {
   	const own = read(file);
   	const near = (one) => ({ ...one, tests: (at) => keep.test(at) && one.tests(at) });
   	return { ...own, targets: own.targets.map(near) };
   };
   ```

   ```bash
   NARROW='/unit/(core/(fs|text)|platform/system)/' node -r <outside>/narrow.cjs tools/mutation/run.cjs \
     tools/mutation/modules/core-windows-fs-text.mutation.json \
     --file='apps/ergoptia/src/windows/core/text/engine/toml/*.ahk' \
     --rejudge-unnamed --workers=4 --report=<outside the checkout>.json
   ```

2. The same command without `NARROW` and the preload: every test, for what is left.
3. Pass 2 with `--check-equivalents`: the listed equivalents, with every test. Its report is the score.

`--budget=<seconds>` ends a run neatly before a limit of the host. For `ui/adapters/terminal_output_*.ahk`,
use `--workers=2`.
