# Mutation lot: last-layouts-keyboard

The last pass over nine configurations. Tests: linux, macos and node. Rules: [README.md](README.md).

## Last pass, 30 December

Two groups were judged: the mutants the tool used to miss
([statement-hole.new-mutants.tsv](statement-hole.new-mutants.tsv)) and every mutant a broad equivalent named.
`node tools/mutation/broad-equivalents.cjs` lists none of these nine configurations any more.

| Configuration           | New mutants              | Broad entries, mutants | Named equivalents now    |
| ----------------------- | ------------------------ | ---------------------- | ------------------------ |
| layouts                 | 197: all killed          | 53, 160                | 87, the 73 others killed |
| keyboard-lua            | 61: all killed           | 15, 34                 | 14, the 20 others killed |
| keyboard-linux          | 22: all killed           | 7, 17                  | 13, the 4 others killed  |
| keyboard-macos-adapters | 25: all killed           | none                   | none                     |
| keyboard-macos-engine   | 7: all killed            | 2, 6                   | 3, the 3 others killed   |
| keyboard-macos-runtime  | 15: all killed           | none                   | none                     |
| gestures-linux          | 20: 19 killed, 1 timeout | none                   | none                     |
| gestures-macos          | 2: all killed            | none                   | none                     |
| keyviz                  | none                     | 7, 16                  | 7, the 9 others killed   |

None is invalid. Only these mutants were measured, not the whole configurations. The survivors of the measure
were then killed by new or completed tests, each run by hand against its mutant with the changed tests.

## Faults of the configurations, mended

- `layouts` mutated the mounted copies while its equivalents named the package sources, so 326 of its 361
  entries matched nothing. It now mutates the sources: the same 99 files, the same 37,835 mutants.
- `keyboard-lua` did not run the macOS tests of `onboarding_steps`, `regeneration` and `watchers_input`, so six
  mutants looked alive that these tests kill.

## Left

- The Node lane does not run a check registered with a pattern (`node --test …/*.test.js`): `nodeChecks`
  keeps the pattern as the name of the script, which no file names. So the unit tests of keyviz and the
  `mutation_*` tests of `packages/layout/layouts/tests/web` judge nothing there, and lines they cover read
  « uncovered ». The 16 mutants of keyviz were judged outside the tool, with all these tests (543, green).
  A full measure of `keyviz` is to be trusted only once this is mended in the tool.
- Nothing new to try on a real machine.
