# Mutation lot: tools-structure

The structure-plan tools of `tools/audit/structure/`, kept for a later rearrangement
([restructure-final.md](../restructure-final.md), 5.1b). Branch `mutation/tools-structure-fin`, taken from
`tools-lint`, which keeps `census.cjs`. Tests: node. Rules: [README.md](README.md).

## Files

| File                  | Before | Now |                                      Score |
| --------------------- | -----: | --: | -----------------------------------------: |
| `rules.cjs`           |  1,429 | 733 |                                      100 % |
| `apply-step.cjs`      |  1,042 | 876 |                                      100 % |
| `run-phase2.cjs`      |    462 | 418 |                                      100 % |
| `repin.cjs`           |    368 | 279 |                                      100 % |
| `edits.cjs`           |    589 |  82 |                                      100 % |
| `migration.cjs` (new) |      — |  11 |                                      100 % |
| `plan.cjs`            |  5,626 |   — | given to a second container on 30 December |

Final run of 30 December, 15:05 to 15:19 (Paris), the tool's default limits: **100.00 %** of 2,399 mutants,
2,383 killed and 16 stopped for their time; 1,315 of these verdicts were kept from the runs before it. No mutant is listed as equivalent.

`node tools/mutation/run.cjs tools/mutation/modules/tools-structure.mutation.json "--file=tools/audit/structure/{apply-step,edits,migration,repin,rules,run-phase2}.cjs" --check-equivalents`

## What changed

- **The tables of the 2026-11 migration are data**: `docs/design/structure-plan/2026-11/rules.json` (the
  vocabulary) and `edits.json` (the exact edits), read by `migration.cjs`. Two files and not the one 5.1b
  names, because a step follows the files `rules.json` cites and never rewrites `edits.json`. Proof, before the
  first test was written: every exported table equal, the move map of every tracked file the same, the six
  generated appendices the same bytes.
- **Conditions that changed no answer are gone** from the rules, checked on the 25,772 paths of the move map
  and of the tree of the day.
- **Tests run on planted trees**, never on the live one: `tools/test/mutation/tools/structure/`, with the trees
  of `tools/test/mutation/tools/lib/structure-*.cjs`. `plantTools` copies the tools into a small repository,
  because each works on the checkout it stands in.

## Bugs fixed, each with a test seen red first

1. `rules.cjs`: a shared file in a sub-folder of `keymap`, `assets`, `ahk` or `python` lost its own name.
2. `run-phase2.cjs`: a last step with nothing left to move was missing from the receipt.
3. `apply-step.cjs`: a Windows fixture created the same new folder twice.
4. `apply-step.cjs`: the bundle guard kept quoting the old text of its readers since the tree left `static/`.
5. `apply-step.cjs`: a platform marker was refused only after the files had moved.
6. `apply-step.cjs`: `--check-all` did not see a stray file where a step needs its place.
7. `plan.cjs`: a step would have rewritten the tables of these tests (one line of `NEVER_REWRITTEN`).

## Left

- `plan.cjs`, in its own container. Its tests go beside these; the configuration selects them already.
- The tools still spell `_shared`, `windows`, `macos` and `linux` themselves: point 2 of 5.1b (the trees of the
  day read from the manifest) is not done.
- Nothing here needs a real Windows or Mac. A whole step was never applied to the live tree in this lot: the
  2026-11 steps are done, and the next migration will be the first real use of these changes.
