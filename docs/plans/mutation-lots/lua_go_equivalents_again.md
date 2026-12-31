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
  for an input whose order is known, as in `conflicts.lua` and `keyboard_shortcuts.lua`.
- `serve_environment.go`, `return refused`: no test reaches it. It holds by reading: the check
  before it already refuses every name and value that Linux refuses.
- Left out: the engines that move to Rust, the lots still open, and the Linux lane of `menu`,
  `settings` and `platform-lua`, judged by other sessions, as is the whole macOS lane.
- An entry's `occurrence` can drift when its source is edited: the place of the numbered entries
  above was compared with the commit that wrote each, and none had moved to another mutant.
