# Mutation lot: tools-structure-plan

One file, `{tools}/audit/structure/plan.cjs`, given by the lot `tools-structure`, which keeps the other
structure tools. Branch `mutation/tools-structure-plan-fin`, started from `4d61db442a`. Lane: node.
Configuration: `{tools}/mutation/modules/tools-structure.mutation.json`. Rules: [README.md](README.md).

## State

**Finished: 100 % of 4,611 mutants** (4,592 killed, 19 stopped by an endless loop), no equivalent. The file had
5,626 mutants: the rest went with checks that no input could decide.

    node tools/mutation/run.cjs tools/mutation/modules/tools-structure.mutation.json \
      --file=tools/audit/structure/plan.cjs --check-ceiling=3 --check-equivalents

The first full run left one survivor. The second, after its test, kept 4,297 verdicts of the first, whose
source and tests are the same. One check, `test-structure-shared-root-switch.cjs`, is over the ceiling and
judged nothing.

The engine is kept by decision of the maintainer ([restructure-final.md](../restructure-final.md), 5.1b): no
rule was removed. Its dead checks were.

## How it is tested

- The tests load the plan over a Git index held in memory
  (`{tools.test}/mutation/tools/lib/structure-plan-world.cjs`): one line in, one line out, 0.1 to 0.4 s a file.
  In the tables, `~/` is the folder of the trees and `{tools}`, `{docs}` are anchors of the paths manifest.
- `runPlan` of that file runs the command itself and keeps what it prints and writes.
- Each file `plan-*.test.js` states one theme; the configuration takes them all with its pattern.

## Coverage

On 31 December 2026 the checks run every line, function and branch of the eight tools of the folder. The
mutation run had left five branches unseen, because no mutant exists for the right side of `x || []`: three were
fallbacks no input reaches and are gone, two are real cases and have their test.

## How the simplifications were checked

Before and after each one, the original file and the new one planned two made-up move maps of the real
tree and scanned 7,457 of its files: the 17,400 rows had to be the same, and were, but for the bugs below.

## Bugs fixed

Each has its own commit and a test seen red first. The tool plans moves for the three systems and is part of
none of them.

- The depth of a tree was a literal from the time the trees stood one folder higher: a sentence naming a
  scattered folder was reduced to the name of its driver.
- The second of two short functions that wrap `require` was not seen, nor the second `require` stand-in.
- A Python path in pieces lost the `lua` of the old shared root before it was looked up; a retired one
  became an empty name.
- A climb written one folder per line was counted twice when the file moved below its own folder.
- A folder of the requirements file that left its driver was written with a piece of the driver's name.

## Seen, not fixed

None refuses the step, so a reader has to see them.

- `Paths.shared("folder/" .. name)` is left as written when the folder scatters; the whole folder is refused.
- `BASE + '../x/y.lua'` is left as written when `BASE` moves and the file does not.
- In a shell script, `$VAR/x` is left as written when the file retires or leaves the driver.
- A Lua constant that ends with a slash is not followed when the next piece has none.
- A folder name followed by the dot that ends a sentence is not read.
- A list of sibling folders is given the step of the first gain of the plan, not of its own.
