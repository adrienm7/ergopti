# Mutation lot: codegen-touch-boards

The boards of big keys of the phone keyboards, five files of `{tools.codegen}/touch-keyboard/`:
`board-designs.cjs`, `board-slots.cjs`, `build-boards.cjs`, `chords.cjs` and `nine-keys.cjs`. Branch
`mutation/codegen-touch-boards-fin`, started from `mutation/tools-equivalents-fin`. Tests: node.
Configuration: `codegen-touch-boards.mutation.json`. Rules: [README.md](README.md).

## Result

**100 %**, 30 December: 1,380 mutants, 1,369 killed, 10 stopped by a timeout, 1 equivalent, measured with

`node tools/mutation/run.cjs tools/mutation/modules/codegen-touch-boards.mutation.json --check-equivalents`

The equivalent (the first text of a private key in `nine-keys.cjs`) was read by a second reader. The lot had 1,485
mutants: the 105 others were in code nothing used, removed.

`build-boards.cjs` searches the letters of each board for about a minute, so its tests answer the two
searches with the committed boards and work everything else out again: places, figures, files. The boards
the generator writes were compared with the committed ones after each change of the sources: the data and
its order are the same.

## Notes

- **Never let a test start `build-boards.cjs` as a real process.** It starts itself once for each board, with
  `--one`; a mutant of that word makes every child start the whole run again, and the processes multiply
  until the host stops answering. It happened once, on 30 December. The tests now run the command in memory
  and refuse a real start.
- The order of some chords of equal cost comes from the rounding of their sums (« 14 » before « 234 »):
  writing the sum another way changes `chords.json`.
- `boards.test.js` of the package judges the committed files too, but the node lane of this branch does not
  run the checks registered with a pattern.
- The generator is not part of `npm run gen` and writes its lists on several lines: format the boards after a run.
