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

After step 2 the runtime graph alone (`ai_graph` group, the include line of
`ai/graph.ahk`) is 1.15 MB of code of 8.3 MB. Twelve interleaved rounds on
2026-12-13: full entry 1,487 / 1,597 ms (min / median), without the runtime
graph 1,292 / 1,334 ms, 277 ms saved in the paired median. The same run:
without `modules/` 323 ms, `hotstrings/` 206 ms, `ui/` 103 ms, `vendor/` 87 ms.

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
2. **Done.** `ai/catalogue.ahk` loads before the graph what the rest reads
   with the AI off: the built-in profile order and option validation, the
   display policy, the remote formats, the profile table, and the prompt,
   tone, screen and translation ports, which now hold their action lists. The
   download progress window the updater shares loads before the graph; the
   prompt editor, reachable from the IA menu only, loads inside it. A scanner
   bug (a one-line doc comment blanked the code after it) had hidden eleven
   references; with it fixed the ledger holds 57 symbols, 66 references.
3. **Done.** **An off port.** `ai/graph_off.ahk` defines each remaining ledger symbol
   with its AI-off answer (no prediction shown, nothing to stop, the switch
   reads off), with the same parameters; a test compares the two files'
   signatures so the off port cannot drift from the runtime. The ratchet then
   requires every unguarded reference to name a symbol the port defines. The
   66 references (2026-12-13) fall in five answers (the ledger of unanswered
   references is empty since the port landed):
   - **Nothing runs, nothing to stop:** the lifecycle's pause, resume and quit
     steps (`LLM_Tooltip_Hide`, `LLM_Engine_LiveStop`, `CancelTimer`,
     `StopGeneration`, `LLM_OllamaCancelWarmupRetry`, `_LLM_PointerWatch_*`,
     `LLM_Deps_PrepareShutdown`), the bridge hooks of the matcher, the editor
     replacement and the automation adapter (`_LLM_Bridge_Active` false,
     `_LLM_Bridge_ApplyBufferEdit`, `_LLM_Bridge_RecoverInjectedState`,
     `LLM_Bridge_Stop`), and the Tab criterion (`LLM_Tooltip_GetText` returns
     "", `TryAcceptTab` and `FireTabOrAccept` fall through to a plain Tab).
   - **The switch reads off:** `LLM_Menu_AiEnabled` false, `_LLM_Menu` a map
     with `enabled` false, `LLM_Agent_Setting(agent_mode)` "off",
     `_LLM_Menu_RuntimeActivated` set true by `LLM_Menu_ActivateRuntime` so
     the startup commands are released, `_LLM_Menu_FirstRestoreHotkeysDeferred`
     false.
   - **Refused, because the action gate refuses first:** the gesture triggers
     (`LLM_Menu_TriggerPrediction*`, `LLM_*_Trigger`, live mode, agent
     actions, `LLM_ModelBrowser_Show`) throw; `AiActionBlocked` already stops
     every `llm_` action while the AI is off, so a call is a bug.
   - **From the snapshot:** the action picker's and the parameter prompts'
     lists (`LLM_Menu_PromptChoices`, `LLM_Vision_BackendChoices`, their text
     forms, `n_predictions`) and the menus of step 4. The provider table
     behind the vision back ends is in the runtime (`remote.ahk`, 137 KB), so
     the full driver writes these lists with the menus.
   - **Diagnostics and boot:** the snapshot report's Ollama identity rows and
     the health probe's Ollama URL report the runtime as not loaded;
     `LLMApiLoadTimings` and `LLM_Ollama_LoadDefaults` are not called. The
     scope reset (`_LLM_Menu_ScopeResetOperations`) is pure and moves to the
     catalogue instead.
4. **Done.** **The off-state menus.** The full driver writes a snapshot of the IA and
   agent submenus once its tray is published (labels, separators, nesting and check
   marks, read back through `GetMenuItemCount`, `GetMenuString`,
   `GetMenuState` and `GetSubMenu` on the published handles). The off variant
   renders the same rows greyed, with the AI switch and the agent mode live;
   using either saves the choice and reloads. On Windows the agent row is a
   greyed leaf (manifest `disabled`, « not ready »), so only the IA submenu
   is a snapshot today; the agent rows are recorded when the manifest enables
   them. The snapshot (`_generated/ai_off_menus.txt`) names its version,
   locale and menu manifest; the smoke compares the variant's menus with the
   full boot's (95 rows, 2026-12-13).
5. **Done for source runs** (`ai/off_variant.ahk`). **Selection.** The off variant needs the AI switch off **and** the agent
   mode off: the agent watches the typing with the AI switch off
   (`LLM_Agent_OnSuspend` in the lifecycle), so it lives in the runtime too.
   The boot writes or removes `_generated/ai_off/` for the next start, and
   only once a snapshot for the running version exists, so the first start
   after an install or update runs the full graph. Turning a switch on from
   the off variant saves it and reloads. The startup smoke's `ai-and-agent-off`
   fixture (in place since 2026-12-13) must pass on the off variant before
   the selection ships: it boots full, which writes the snapshot and the
   forwarder, then boots the variant from the same seed. The full driver
   settles the selection 1.5 s after its tray is published and after every
   committed AI setting; the variant reloads into the full graph when the
   configuration or a stale snapshot no longer allows it.
6. **The compiled variant.** `ErgoptiPlus.exe` keeps the full graph; a second
   exe, `ErgoptiPlus_ai_off.exe` (`app.exe_ai_off`), compiles the entry with
   `ai/graph_off.ahk`, and the launch picks one from the same two switches.
   - **6a, done:** `tools/build/build-ai-off-entry.cjs` derives that entry
     (`test-ai-off-entry.cjs` pins the one-line swap and parses it);
     `ci-windows.yml` compiles both, checks both version resources and both
     antivirus surfaces (same policy: same bundle, a subset of the script),
     uploads the second exe in `assets-windows` and smokes it in the launch
     job (receipt, clean exit, no error, the off port's boot line). It is not
     a release asset yet.
   - **6b, done:** `AiOffVariant_LaunchExe` names the exe of every
     successor: the off exe when the configuration wants it, a snapshot
     serves the start and `ErgoptiPlus_ai_off.exe` stands beside the full exe
     with the same file version; the full exe otherwise. The reload
     successor, the off exe's switches (a reload) and the login shortcut
     (`StartAtLoginFollowSelection`, retargeted under its own name so Startup
     Apps keeps its approval) run it. The compiled snapshot lives in the
     LocalAppData cache and records the full exe's path, which a download may
     have renamed. A compiled driver's hidden window is titled with its exe's
     path, and `/restart` or `#SingleInstance` close only the instance titled
     with their own exe (checked on 2.0.26 with two compiled copies): the off
     exe carries the full exe's title from its boot, so starting the full exe
     replaces it, and a reload into the other exe lends that exe's title just
     before the launch, given back on a refusal. The updater replaces and
     relaunches the full exe even from the off exe; a new version's first
     start runs the full graph, since the off exe's version differs until 6c
     ships both. The bundle sweep counts either image as a live owner (same
     bundle folder and stamp). Workers re-run the running exe, which holds
     their code. Left: the registry cache's identity hashes the running exe,
     so it is rebuilt once at each switch between the exes.
   - **6c, signing, release and uninstall: done** (`0ae8bee00e`, 2026-12-13).
     The SignPath configuration (`ergoptiplus-exe`, to paste again in
     SignPath: it now names both exes) and the PFX branch sign and verify
     both; `release-sign` writes `ErgoptiPlus_ai_off.exe.sig`; the unsigned
     stable receipt (schema 2) binds both digests. The release requires both
     exes and both signatures and lists the AI-off exe in the notes. The
     uninstaller names the other exe of the pair (`UninstallTwinExecutable`),
     hashes it at confirmation, and the worker refuses a changed twin before
     authorization, then recycles it with its login shortcuts after the
     running exe.
   - **6c, updater: done.** `_Updater_NewTwinPlan` finds
     `Identifiers.App.EXE_AI_OFF` with `_Updater_FindAsset` and
     `AssetSignature_AllowsInstall` like the full exe; the parent allocates it
     as a third staged file (`NewTwin`, `STAGED_TWIN_ID`), and the staging
     worker downloads and verifies it last, through a private capture. The swap
     worker (`-TwinExe`, `-NewTwin`, `-TwinSha256`) checks its digest again,
     replaces the twin with a `.bak` just after the full exe, and its rollback
     restores the twin from that `.bak`. A twin that is missing from the
     release, refused, or fails its download or digest never fails the update:
     the stale twin is retired and the full exe runs alone. A feed release
     skips the twin (it would need a second verifying download in the driver
     thread). Left: a twin download still shares the transfer's absolute
     deadline, so a deadline reached during it fails the whole update.
   - **6d:** the field point `ai_off_exe_pair` (TODO-tests-windows.md) checks
     a release's two exes by hand; the field run drives a source run and has
     no compiled pair, and the launch job of `ci-windows.yml` boots the AI-off
     exe on every run. The live check `ai-off-variant-switch-on-compiled`
     compiles the private copy into the pair with the local Ahk2Exe (a session
     started with `compiled`): the full exe records the snapshot with its path,
     the AI-off exe boots the off graph (both checked on 2026-12-13 beside the
     maintainer's driver), and its switch must reload into the full exe, which
     needs a desktop with no other driver.

7. **Measure** live reloads with the AI off, before and after, interleaved.
   First figures, 2026-12-13, the maintainer's configuration on his PC
   (`tools/dev/bench-ahk-startup.cjs --ai-off-interleave --samples=6`, private
   copies, other agents running): full graph 4,506 / 4,748 ms (min / median
   process lifetime), AI-off variant 4,106 / 4,444 ms, 158 ms saved in the
   paired median. The live driver's reloads (one full boot selects the
   variant, the next one loads it) are still to be timed.

**Resume here:** run `ai-off-variant-switch-on-compiled` and its source twin
with no other driver on the desktop
(`node tools/maintainer/windows-live-checks.cjs --only ai-off-variant-switch-on,ai-off-variant-switch-on-compiled`),
then the live reload timing of step 7: with the AI and the agent mode off on
the installed driver, run
`powershell -ExecutionPolicy Bypass -File tools/dev/collect-windows-field-report.ps1 -NoPush`
twice in a row (the first reload settles the variant, the second loads it)
and compare the `driver_reload` durations with a run whose AI is on; for the
isolated figure, `node tools/dev/bench-ahk-startup.cjs --ai-off-interleave --samples=6`
on a quiet PC.

## Decisions

Settled by the maintainer on 2026-12-13
(`docs/memory/maintainer-decisions.md`): the off variant ships, turning the AI
on from it reloads (the action gate's "no reload" note changes with step 5),
the off-state submenus come from the full driver's snapshot, and the release
ships a second compiled variant.

## Next cuts after the AI

The same mechanism applies to any subsystem that is off in the configuration:
the metrics Studio windows and readers under `modules/keystats`, the layout
manager windows, and `vendor/UIA.ahk` (about 260 ms with the vendor group, used
by two features). Each gets its own graph file, ledger and off port.
