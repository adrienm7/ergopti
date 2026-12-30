# Mutation lot: outside_lots_push_gates

What decides whether a push is green: 27 files of part D of `outside_lots_web_tools.md` (the other 23 went to another
session). Branch `mutation/outside_lots_push_gates`, configuration `outside_lots_push_gates.mutation.json`.
Tests: Node, in `tools/test/push_gates/`. Rules: [README.md](README.md).

## Left out on purpose

The general part of the selection moves into a package of its own (`tools/optitest`), so five files are not measured
here: `verify-change.cjs`, `lib/check-scans.cjs`, `lib/gate-evidence.cjs`, `lib/carried-evidence.cjs` and
`lib/change-verdict.cjs`. Their bugs are fixed and their tests are in the folder, but nothing says each of their mutants
is killed. The job slots and the watch of the reads have moved with their tests, and `optitest.mutation.json` measures
them. The configuration here names the 20 other files.

## How it is measured

The configuration names the tests of the folder and the eight direct ones that end within two seconds. The 145 checks
that merely name these files would take a minute for each survivor.

```bash
node tools/mutation/run.cjs tools/mutation/modules/outside_lots_push_gates.mutation.json --workers=4 --check-equivalents
```

`helpers/planner.cjs` loads `verify-change.cjs` over a repository, an inventory and programs of the test's own;
`helpers/gate_run.cjs` runs it whole and answers its exit status, its words and what it started.

## Score

100 % of the mutants of the 21 files, four of them equivalent. Each names one mutant with its own reason. A second reader
refuted two others, now killed. No broad entry.

## Bugs found, each fixed in its own commit

| File                | What was let through                                                                            |
| ------------------- | ----------------------------------------------------------------------------------------------- |
| `push-verdict.cjs`  | What a merge commit adds of its own reused the verdict of the patches                           |
| `push-verdict.cjs`  | A commit amended in its blanks only reused the verdict (`git patch-id --stable` ignores them)   |
| `verify-change.cjs` | A re-run that died before a red check counted it as « passed when re-run alone »                |
| `verify-change.cjs` | A JS run that died after its first red could be excused, its unstarted checks never named       |
| `verify-change.cjs` | A verdict vouched for the gates the host could not run and for those whose red the base shared  |
| `verify-change.cjs` | Three files a native Linux gate names had moved: a change of their successors did not run it    |
| `verify-change.cjs` | A static gate the JS suite covers was removed though the scoped JS gate did not run its check   |
| `push-verdict.cjs`  | Not a false green: a push was aborted after its gates when the base of its old verdict was gone |

## To know

- The identity of a patch changed: the next push of every branch runs its gates once.
- `verify_rules.test.cjs` holds that each file a native gate names exists, so a move cannot leave its gate behind.
- `git log --remerge-diff` needs Git 2.35, and `git patch-id --verbatim` Git 2.39. An older Git stops the planner, and the hook then refuses the push.
- To try on a real Windows: `verify-change` twice on one commit (the second run reuses the first), then Ctrl+C during a run,
  which must refuse the push and leave no process and no `node_modules` link behind.
