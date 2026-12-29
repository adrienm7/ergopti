# Mutation lot core-windows-fs-text

Branch `mutation/core-windows-fs-text-fin`. Files: `{ergoptia.windows}/core/fs` and `core/text`, taken out of
[core-windows](core-windows.md). Lane `windows` (Wine), configuration
`tools/mutation/modules/core-windows-fs-text.mutation.json`: every equivalent names one mutant.

## Command

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-fs-text.mutation.json \
      --workers=4 --check-equivalents --rejudge-unnamed --file=<source> --report=<file outside the checkout>.json

One file at a time. Judging with the tests of `core/text` and `core/fs` alone first (a private `tests` list in a
measuring copy) settles nearly everything in minutes: a kill there is a kill. What is left then meets every test.

## State

| File below `core/text/engine/toml` | Mutants | Killed | Equivalent | Open |
| ---------------------------------- | ------: | -----: | ---------: | ---: |
| `document.ahk`                     |   2,914 |  2,760 |        153 |    1 |

`helpers.ahk` and `loader.ahk` are measured and their survivors have a test or a reason; they are to be measured
again. The other files are to be measured with this configuration.

## Traps

- **A mutant may take all the memory** (11.8 GB once: a loop that only grows a text). End any `mutation_*.ahk` process
  above 3 GB before the kernel chooses one.
- A second reader refuted 60 reasons that looked right. Try first: a byte order mark twice, half a character, a control
  character, `{} # flag = 1`, a trigger that starts with « # », a name TOML refuses, the count of characters read.
- The logger refuses a `_SharedDir` changed during a test: such a case goes in a fixture with a stand-in disk.

## To try on a real machine

- `_TOML_ReapStaleTemps("name.toml", 0)` with an abandoned `\name.toml.4294967295-1.tmp` in the root of the current
  drive must leave it there. Every caller gives a full path, and Wine refuses the private drive letter a test needs.
