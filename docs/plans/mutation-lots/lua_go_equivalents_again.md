# Mutation lot: lua_go_equivalents_again

The listed equivalents of the Go lane and of the Linux lane, judged again on 31 December 2026
with `d06cc7883d` and no kept verdict. Before that commit, a run of several tests that was red
without the mutant too left the tests behind the red one unasked, so an equivalent could pass
without meeting them.

| Lane, configuration     | Judged | Held | Fallen |
| ----------------------- | -----: | ---: | -----: |
| go, `go`                |     38 |   38 |      0 |
| `actions-workflows-lua` |     87 |   87 |      0 |
| `ai-common-policy`      |    101 |  101 |      0 |
| `ai-common-servers`     |    244 |  244 |      0 |
| `core-shared`           |    351 |  351 |      0 |
| `core-text-a`           |     11 |   11 |      0 |
| `core-text-b`           |     67 |   67 |      0 |
| `diagnostics`           |    179 |  179 |      0 |
| `gestures-linux`        |    188 |  188 |      0 |
| `gestures-macos`        |      2 |    2 |      0 |
| `keyboard-linux`        |    270 |  270 |      0 |
| `keyboard-lua`          |     20 |   20 |      0 |
| `layouts`               |    213 |  212 |      1 |
| `linux-process`         |     12 |   12 |      0 |
| `shortcuts-lua`         |    247 |  247 |      0 |
| `tools-dev-bench`       |     10 |   10 |      0 |
| `updater-lua`           |    639 |  625 |     14 |

- No run was refused in the whole pass, so no verdict here rests on the repaired path.
- The 15 fallen entries were wrong by their own reasons, not by the hole: tests that already
  stood in the repository kill them. Each fall was replayed alone (green, red twice, green).
  Most of these tests came after the entries, for other mutants, and nobody judged the list again.
- Control: 48 mutants no entry names, spread over 42 files of the Linux lane, went through the
  same run: 48 killed.
- 44 more entries of `core-shared` meet no Linux test: no Linux code loads the managed Ollama
  receipts, the terminal receipt or the native application switcher. The macOS lane alone
  judges them.
- Three entries held here and fell in the macOS lane, whose session removes them: a sort of
  `writer.lua` (`core-text-b`), `rsa_pkcs1.lua` and `owned_timer_slots.lua` (`core-shared`).
  The Linux pass ran the tests each configuration selects, not the whole suite of the lane.
- A sort whose `<` becomes `<=` is not equivalent because its keys differ: from four elements on,
  LuaJIT returns a wrong order and Lua 5.4 an error for half of the orders of four. It is one only
  for an input whose order is known, as in `conflicts.lua` and `keyboard_shortcuts.lua`, or that
  never holds four elements.
- `serve_environment.go`, `return refused`: no test reaches it. It holds by reading: the check
  before it already refuses every name and value that Linux refuses.
- Left out: the engines that move to Rust, the lots still open, and the Linux lane of `menu`,
  `settings` and `platform-lua`, judged by other sessions, as is the whole macOS lane.
- An entry's `occurrence` can drift when its source is edited: the place of the numbered entries
  above was compared with the commit that wrote each, and none had moved to another mutant.

## The Linux lane against its whole suite

The same Linux entries, judged on 31 December 2026 against every unit test of the lane that
reaches them, not only those their configuration selects.

| Lane, configurations                        | Listed | No Linux test |  Held | Fallen |
| ------------------------------------------- | -----: | ------------: | ----: | -----: |
| `core-shared`                               |    395 |            44 |   351 |      0 |
| `core-text-a`                               |     11 |             0 |    11 |      0 |
| `core-text-b`                               |     67 |             0 |    66 |      1 |
| the thirteen other Lua configurations above |  2,197 |             0 | 2,197 |      0 |
| all                                         |  2,670 |            44 | 2,625 |      1 |

- The one that fell: `record_scanner.lua`, `depth > 0` becoming `depth >= 0`, killed by
  `test_shared_module_contracts.lua` of `core/lifecycle`. `mutation/lua_equivalents_macos_d`
  removes the entry.
- **Not one mutant at a time.** Some lines are reached by almost every test, so that would take
  days. Up to 80 mutants were applied together, a red test file was followed by halves down to
  one mutant, and a kill counts only when it is red twice and green without the mutant. Two
  passes drew different groups, because one mutant can hide another. This is a little weaker
  than a verdict alone.
- Several groups were red with no mutant to blame. Each of those test files was then run against
  each mutant of its group it reaches, alone: 306 mutants, no other kill. The rest are
  mutants that only matter together, or tests that fail now and then.
- Control: 48 mutants no entry names were killed alone, and killed again inside a full group.

## Sorts listed as equivalent because their keys are unique

| Sort                                                      | Verdict                                     |
| --------------------------------------------------------- | ------------------------------------------- |
| core-macos, `file_system.lua`, lock paths                 | false: test with four paths                 |
| hotstrings-linux, `scope.lua`, categories                 | false: test over every choice of four       |
| hotstrings-common, `collisions.lua`, sources of a trigger | false: shared case, four sources            |
| hotstrings-common, `collisions.lua`, masks                | false: shared case, four masks              |
| shortcuts-lua, `keyboard_shortcuts.lua`                   | holds: six families in a fixed order        |
| shortcuts-macos, `keyboard_shortcuts.lua`                 | holds: five families in a fixed order       |
| shortcuts-macos, `bindings.lua`                           | holds: two shortcuts at most                |
| tap-hold, `migrate.lua`, steps                            | false reason, left: this code moves to Rust |

- `pairs` draws its order in each process, so a test that sorts what it gives can kill such a
  mutant in one run and miss it in the next.
- On LuaJIT the wrong sort always keeps the first element right: a test that only looks at the
  first one sees nothing.
