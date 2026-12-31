# Mutation lot: outside_lots_test_runners

The runners of the driver tests and the maintainer tools no lot held: parts E (54 files) and F (13 files) of
`outside_lots_web_tools`. Branch `mutation/outside_lots_test_runners`, from `dev` `d7adde559a`. Tests: Node. Rules:
[README.md](README.md). The files are those of `tools/mutation/modules/outside_lots_test_runners.mutation.json`.

## State (30 December)

| Files                                           | Score                                                       | Left                               |
| ----------------------------------------------- | ----------------------------------------------------------- | ---------------------------------- |
| 66 of the 67 files                              | 100 % (9,040 mutants, 93 equivalent)                        | nothing                            |
| `{tools}/dev/coordinator/merge-check-scans.cjs` | 82.61 % on this branch, 100 % with the test of its commands | 32 mutants that test already kills |

- The test of the commands of `merge-check-scans.cjs` is on `coverage-js-python`
  (`merge-check-scans-command.test.js`), and is not written twice. Once both branches are in `dev`, add
  `{tools.test}/mutation/tools/dev/merge-check-scans*.test.js` to the tests of the configuration: with a temporary copy,
  the whole lot measured 100 % of 9,225 mutants.
- A fresh reader tried to refute each equivalent. Three of the claims were given up for a test, the reasons of others
  were corrected.

## Bugs fixed: a run that was green without its proof

- **Wine suite, second run.** A red was cleared by a second run that never ran the test.
- **Wine suite, end of a process.** A process that crashed or hung after its last result left no trace.
- **Parallel Windows runner.** An empty suite, an `--only` that matches nothing, a rerun without a ledger or a plan that
  failed ended green; a process that died after its last result too.
- **HS-274 suites.** A suite that ran no test, or skipped all, was green.
- **In-memory mutation measure.** A mistyped `--file` measured nothing and ended with 0.
- **Screen readers.** A live problem was lost when its second run failed. A control said « not pressed » or « not
  selected » passed as pressed or checked, because those words hold « pressed » and « selected ».
- **Real Ollama cases (red, not green).** The case of the digest mismatch read a source file that had moved, so it could
  only fail. A start that failed left its fake servers open, and the command never ended.

## Seen, not fixed

- `ahk-parallel.cjs` resumes a ledger by commit alone: an edit that is not committed keeps the greens of before.
- In the screen reader walk, a live state whose steps fail is only told: nothing limits how many. A heading is accepted
  when its level is anywhere in the phrase, so « heading level 3, Step 2 » passes for level 2.
- `run-go-proxy-relay.cjs` and `run-go-route-plan.cjs` ask for 13 and 4 tests; the other Go tests may be skipped unseen.
- Under Wine, `unit/layouts/test_keyboard_layout_load_behaviour.ahk` fails after some other test and passes alone;
  `unit/menu/test_deferred_children.ahk` once crashed the process it shared.
- No script of the lot was proved unused.

## To try on a real machine

- **Windows:** a whole `node tools/test/ahk-parallel.cjs`, then `--rerun-failures`; `fetch-real-ollama.cjs` followed by
  `npm run test:windows-proxy-relay-e2e -- --only="real daemon"`; the NVDA walk.
- **macOS:** the VoiceOver walk; `run-macos-swift-launcher.cjs`.
- **Linux:** the Orca walk; `run-linux-window-switch-receipts.cjs` under its virtual X server.

Resume (as a normal user, one measure at a time, none during a push):

```bash
node tools/mutation/run.cjs tools/mutation/modules/outside_lots_test_runners.mutation.json --check-ceiling=40 --check-equivalents --report=/tmp/<name>.json
```
