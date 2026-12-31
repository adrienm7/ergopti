# Mutation lot: outside_lots_ci_readers

The readers of the CI graph and of the test reports, and the tools that judge the tests: 23 files of `tools/test` and its
`lib/`, and `lib/workflow_lines.cjs`, taken out of `ci-pipeline.cjs`. Branch `mutation/outside_lots_ci_readers`.
Tests: `tools/test/ci_readers/` (check `ci-readers`, `npm run test:ci-readers`). Rules: [README.md](README.md).

## State (30 December)

100 % over 6,807 mutants: 6,760 killed, 43 stopped by the time limit, 2 that do not compile, 2 equivalent. Both
equivalents were run again (`--check-equivalents`) and read by a second reader told to refute them. Nothing is left.

```bash
node tools/mutation/run.cjs tools/mutation/modules/outside_lots_ci_readers.mutation.json --check-equivalents --report=<outside the checkout>.json
```

`test-ci-full-default.cjs` is not in the configuration: it is over the time
limit of a mutant, and `ci_readers/full_default_refusals.test.cjs` holds the same refusals directly.

## Seen, not fixed

- `ci-full-default.cjs` compares the conditions of the steps it lists. `if: false` on one of the 386 others is accepted
  by it; `test-ci-pipeline-wiring.cjs` guards some of them, the AutoHotkey suite among them.
- Nothing calls `scan-log-leaks.cjs`: no npm script, check, workflow or skill names it. To wire or to remove.
- `find-false-greens.cjs --update-baseline` can raise a count, though its skill says that a count only goes down.
