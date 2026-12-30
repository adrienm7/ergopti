<!-- docs/plans/mutation-lots/codegen-touch-pen.md -->

# Mutation lot codegen-touch-pen

Branch `mutation/codegen-touch-pen-fin`, started from `6a44ee7417` of `mutation/tools-equivalents-fin`.
Lane `node`, configuration `tools/mutation/modules/codegen-touch-pen.mutation.json`.

Files, in `tools/codegen/touch-keyboard/`: `train-pen`, `arrange`, `pen-net`, `loops`, `thumb-model`,
`slide-errors`, `todays-keyboards`, `language-counts`, `pen-shapes`, and `annealing`, new here: the shuffle and the
falling temperature the two searches each had. The other files of the folder belong to the lot `codegen-touch-boards`.

## State

**100 %** of 1,375 mutants: 1,360 killed (24 of them by never ending), 15 equivalent, judged with

`node tools/mutation/run.cjs tools/mutation/modules/codegen-touch-pen.mutation.json --check-equivalents`

- A second reader tried to refute each equivalent. One fell, a whole turn added to an angle in `pen-net`: a drawing in
  200,000 comes out with another last bit. It is now killed by such a drawing.
- Two hold by measure, not by logic: the margin of 1e-9 between two costs, in `arrange` and in `loops`. Their reasons
  say what was counted.
- Nothing is left to try on a real machine: these files only run on the computer that builds the boards.

## What the tests hold

They are `tools/test/tools-codegen/t-z/touch-*.test.cjs`, one per source, and `touch-loops-kept.test.cjs`.

- The figures of the studies are written a second time, and each time or share is worked out from them.
- What a board or an arrangement costs is counted again from its definition after each swap, and the best one of a
  small problem is found by trying them all.
- The slopes of the training are compared with those measured on a net of a few weights; the whole training runs on
  fifteen letters in half a second.

## Pitfalls

- **The last digits decide.** The searches settle near ties by the rounding of their sums. Starting the search of the
  spread from 0 and 45 degrees in place of 1 and 45 moved letters of the honeycomb; adding the same terms in
  another order moved those of the loops. After any change here, run `build-boards.cjs` and compare the content of
  the files (their formatting differs from the committed one), then restore them. An offset that « cancels out »
  is no equivalent.
- `train-pen.cjs` cannot be run in full here: the file it learns from is not in the repository. Its rewrites were
  checked on a training of 108 small drawings, whose weights are the same to the last bit.
- `boards.test.js` and `pen.test.js` of the module touch-keyboard also run this code. They judge the committed
  boards.
