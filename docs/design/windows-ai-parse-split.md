<!-- docs/design/windows-ai-parse-split.md -->

# Taking the AI runtime out of the Windows parse

AutoHotkey parses the whole include graph before the first statement runs. On
the maintainer's PC that parse is 1.3-1.9 s quiet and 3.3-4.3 s loaded, of a
4-6 s reload against a 2.5 s budget. It grows with the code: 0.15-0.25 ms per
kilobyte of code, whatever the code does. The only way to make it shorter is to
parse less. This note measures what each subsystem costs, chooses how the AI
runtime leaves the parse, and records the steps and the decisions they need.

## Measurements

`node tools/dev/bench-ahk-parse.cjs --rounds=10` times AutoHotkey's `/validate`
(load and parse, run nothing) on the real entry and on private copies without
one group of top-level includes, interleaved round by round. 2026-12-13, the
maintainer's PC with other agents running, so read the minimum as the quiet
figure and the paired median as the loaded one:

| variant             | min (ms) | median (ms) | saved per round, median (ms) |
| ------------------- | -------- | ----------- | ---------------------------- |
| full entry          | 1,208    | 1,613       |                              |
| without AI          | 895      | 1,304       | 322                          |
| without modules     | 888      | 1,166       | 219                          |
| without hotstrings  | 982      | 1,470       | 266                          |
| without ui          | 938      | 1,324       | 279                          |
| without diagnostics | 1,035    | 1,248       | 468                          |
| without vendor      | 951      | 1,354       | 260                          |

A trivial script validates in 31-57 ms. Two synthetic checks settle the cost
model: 12,000 one-line functions (1 MB) parse in 220-375 ms whether they are
defined in ascending, descending or random name order, so the function table is
not quadratic; and a copy of the tree with its comment lines removed (36% of the
bytes) parsed only about 10% faster over three noisy rounds, so code, not
comments, is what counts.

The AI runtime is the largest single subsystem: 83 files, 1.82 MB of the
12.7 MB include closure, all reached through one point that is now
`ai/graph.ahk`. Removing it saves 300 ms quiet and 320 ms in the paired median,
about a fifth of the parse. It is not enough on its own to reach 2.5 s; it is
the first of the cuts below.

## How the rest of the driver reads the AI runtime

`tools/test/test-ahk-ai-runtime-boundary.cjs` lists every symbol defined in the
graph that the rest of the driver reads without an `IsSet` guard. At the first
count: 76 symbols, 87 references, in four groups.

- **The keyboard path.** The hotstring matcher feeds the prediction bridge on
  every key (`LLM_Bridge_OnKeyActivity`, `FeedKeyDownIfActive`,
  `ApplyBufferEdit`, mostly already behind `IsSet`), and a `#HotIf` criterion
  in `platform/remap/tab.ahk` asks `LLM_Tooltip_GetText()` on every Tab press.
  The navigation event owner (`ai/adapters/nav_event_owner.ahk`, 207 KB) is
  shared with the tooltip core and stays outside the graph.
- **Lifecycle.** Pause, resume and quit call the runtime's stop and drain steps,
  half of them guarded.
- **The catalogue.** Gesture registration enumerates the tone and vision
  actions, gesture validation parses prompt, vision and translation
  parameters, and the action picker lists prompts, vision back ends and
  translation targets. These must answer the same with the AI off.
- **Menus and persistence.** The tray stages the IA and agent submenus, which
  with the AI off render the full menu greyed with only the switch live (the
  macOS parity rule in `ai/ui/menu/menu_main.ahk`). The full save skips the
  `[llm]` keys until the AI menu has loaded, and `TOML_BatchWrite` keeps keys
  it does not collect, so a variant without the menu loses no setting.

## Options

**(a) An AI worker process.** The runtime would run in its own AutoHotkey
process behind a small IPC facade. Rejected for the keyboard path: the Tab
criterion and the bridge calls answer synchronously inside the hook's budget
(Windows' `LowLevelHooksTimeout`), and a cross-process round trip per key is
the latency this driver works to avoid. It stays the right shape for cold
windows whose only boundary is an open command: the model browser, the Ollama
installer and the API entries editor, about 300 KB, a later step.

**(b) A variant of the include graph without the AI runtime, chosen when the AI
is off.** Chosen. The AI is off by default and on the maintainer's PC.
AutoHotkey has no conditional `#Include`, and an environment variable in an
`#Include` path is not expanded (tested on 2.0.26: the path keeps the literal
`%NAME%`). A directory include is: `#Include *i <dir>` switches the folder that
later relative includes resolve from, and is skipped without error when the
folder is absent. So the entry spells

```
#Include *i %A_ScriptDir%\_generated\ai_off
#Include ai\graph.ahk
#Include %A_ScriptDir%
```

and loads `ai/graph.ahk` (the runtime) unless the boot wrote
`_generated/ai_off/ai/graph.ahk`, a forwarder to the off variant. A missing
folder means the full graph, so a fresh checkout, a test fixture and the CI
build keep today's driver; the compiled exe keeps the full graph by wrapping
the directory include in `;@Ahk2Exe-IgnoreBegin/End`.

## Steps

1. **Done.** The runtime's 45 includes moved from the entry to
   `ai/graph.ahk`, in the same order (the resolved closure is identical);
   `test-ahk-ai-runtime-boundary.cjs` and its ledger freeze the boundary so it
   can only shrink; `bench-ahk-parse.cjs` measures the cut.
2. **Catalogue out of the runtime.** Move what the rest reads with the AI off
   into files included before the graph: the tone and vision action lists, the
   prompt, vision and translation parsers and choices, the built-in profile
   order and the profile table. About 110 KB stays parsed; the ledger loses the
   gesture and action-picker entries.
3. **An off port.** `ai/graph_off.ahk` defines each remaining ledger symbol
   with its AI-off answer (no prediction shown, nothing to stop, the switch
   reads off), with the same parameters; a test compares the two files'
   signatures so the off port cannot drift from the runtime.
4. **The off-state menus.** Needs a decision (below).
5. **Selection.** The boot writes or removes `_generated/ai_off/` from the AI
   switch for the next start; turning the AI on from the off variant saves the
   switch and reloads. A start whose variant disagrees with the switch reloads
   once before the keyboard is armed.
6. **Measure** live reloads with the AI off, before and after, interleaved.

## Decisions the next steps need

- **Turning the AI on reloads the driver** (4-6 s today) when the driver runs
  the off variant. `ai/engine/action_gate.ahk` documents the opposite today:
  switching the AI on arms its keys with no reload.
- **The IA and agent submenus with the AI off.** Either the off variant renders
  them from a snapshot the full driver writes when it builds them (same rows,
  greyed, only the switch live: macOS parity kept), or it shows the switch only
  (simpler, a visible difference from macOS).
- **The compiled release.** Source runs benefit first. The release needs a
  second compiled script for the off variant, or keeps the full graph.

## Next cuts after the AI

The same mechanism applies to any subsystem that is off in the configuration:
the metrics Studio windows and readers under `modules/keystats`, the layout
manager windows, and `vendor/UIA.ahk` (about 260 ms with the vendor group, used
by two features). Each gets its own graph file, ledger and off port.
