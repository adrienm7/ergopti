<!-- apps/ergoptia/docs/memory/windows-ahk.md -->

# Windows and AutoHotkey memory

## Source and parser hazards

### project-native-low-level-hook-process-context

A valid LoadLibrary handle and passing hook-free SDK tests do not prove that
`WH_KEYBOARD_LL` can install with that DLL as its module association: the
standalone owner returned Start6 / Win32126 despite the correct resident module.
The [low-level keyboard callback](https://learn.microsoft.com/en-us/windows/win32/winmsg/lowlevelkeyboardproc)
executes in the installing process/thread, without injection. Preserve the
process-context hook installation and receive real start/join through the
opt-in lifecycle fixture after native loader or build changes; keep the DLL
pinned until its actual hook thread has joined.

### project-keyboard-hook-silent-removal-guard

Windows 7 and later remove a low-level hook whose callback overruns
`LowLevelHooksTimeout` and report nothing. `KeyboardHookGuard_Start`
(`platform/input/keyboard_hook_guard.ahk`) reinstalls AutoHotkey's keyboard hook
with `InstallKeybdHook(true, true)` every `[adapters]
keyboard_hook_reinstall_interval_ms`, only when the physical idle time reached
`keyboard_hook_reinstall_idle_ms` (a held key repeats and resets that clock),
the driver holds no key synthetically (its tap-hold and game-key ledgers are
empty) and no dead key, expansion or suppressing input hook is in flight. The
guard must not poll the key state: every `GetAsyncKeyState` or `GetKeyState`
read is an antivirus keylogger signal, admitted only by name and reason in
`tools/ci/security/windows-exe-av-sites.json` (its `key_state_polling` family), and the guard has no reason to. The reinstall
rebuilds the hook's own key state, so never run it under a held key; a removed
hook sees no input, so its idle clock grows and the guard repairs it unaided.
The same guard owns the stall watchdog: every `keyboard_hook_watchdog_interval_ms`
it reads the performance counter, and a tick late by LowLevelHooksTimeout or more
measured a main thread that could not answer the hook (the `#HotIf` criteria run
there while the hook thread waits, outside `[HotPath]`). It logs `[HotPath]
Keyboard hook stall` naming `HotPath_TakeStallCulprit` (the slow segment with the
most own time over that interval) and, when input arrived, makes a reinstall due
at the first idle watchdog tick. Look for that line, not only `[HotPath] Slow`,
when a native key leaked.
It is unproven on a real Windows desktop (no AutoHotkey in the cloud
container): confirm that a held modifier survives a tick and that a hook
removed on purpose comes back.
The watchdog measures late timers, not the hook itself: AutoHotkey answers the
hook's `AHK_HOT_IF_EVAL` in the window procedure (v2.0 `script2.cpp`), so a
native menu's loop keeps serving the hook while no timer runs. The tray menu
reports its loop to `KeyboardHookGuard_NoteModalLoop` and a gap it explains is
logged as a menu, not a stall (#119). Repeating timers that can be slow are
wrapped in `HotPath_TimerSpan` so a stall names them.
A late timer is therefore no evidence of a held hook: a Critical section pumps
messages at its message check without running a timer (measured 2026-12-12: a
native TIMERPROC beat every 60-90 ms through a 600 ms Critical loop), and a
timer never runs while its own previous tick is suspended under another thread.
The stall is judged on the pump itself, a
`User32SetTimer` heartbeat with a fast `CallbackCreate` TIMERPROC that every
message loop dispatches; late timers behind a pumping thread are a
`Main thread busy` warning, not a stall. The watchdog clock starts with the
schedule under Critical and restarts when a tick ends: a thread interrupting the
start or the tick's own report (the error window it opens) was the two false
stalls after the 2026-12-12 17:01 reload. With no slow segment, the culprit is
`LoggerTakeLongestLifecycle` (the longest START to SUCCESS or ERROR of a tag),
bounded to twice the hold: a lifecycle the hold covers less than half of kept
the pump running (the tray menu's 20 s navigation was named for a 653 ms hold,
2026-12-21). A popup prepared in `WM_INITMENUPOPUP` holds the native menu's
loop until it is painted, so a submenu build is a hook stall waiting for a key;
the renderer calls `MenuRenderer_BetweenRows` (the boot installs
`KeyboardHookGuard_ServeHook`, a `PeekMessage` of sent messages only) before
each row. Action: a new long synchronous build path outside the renderer's row
loops calls the same serve.

### project-ahk-log-read-behind-an-interrupted-flush

A flush writes outside Critical, so any thread can interrupt it, and AutoHotkey
threads stack: the interrupted owner resumes only once the interrupting thread
returns. A menu click that reads today's log (export, open) and finds
`_LOGGER_FLUSH_ACTIVE` can therefore never see it end; refusing made « Export
the logs » fail when the click interrupted the watchdog's ERROR flush
(2026-12-21). Action: read the logs through `LoggerReadAfterFlush`, which
reschedules the read on a timer within `[logger] flush_for_read_attempts`; a
synchronous reader that cannot be rescheduled (the day-log attachment) still
refuses.

### project-no-system-wide-winevent-floods

Every out-of-context WinEvent a system-wide hook receives is delivered to the
main thread, ahead of the timers and among the sent messages that carry the
hook's `#HotIf` requests. A browser with its accessibility tree on (Chrome
enables it for the first UI Automation client, and the secure-field probe is
one) raises `EVENT_OBJECT_NAMECHANGE` by the thousand per second; a local
flood of 15,000 events a second with an empty callback delayed timers by
343 ms and a sent message by 64 ms (2026-12-12). The metrics focus cache
hooked that event system-wide; field report #119 (latency, native key before
the remapped one, worse through the day, worst in Chrome's address bar)
followed. Action: never hook a high-rate object event system-wide; read the
state at the moment it matters (the caption is compared at read time) or scope
the hook to one process.

### project-expansions-ask-the-field-when-they-fire

A hotstring expanded inside a password until 2026-12-22, unlike macOS and Linux.
`HSE_DispatchMatch` asks `SFD_WithholdsExpansion` when an expansion is about to
fire, never per key: a cached process name, one window class and one style, no
wait. Do not gate it on `SFD_IsSecureField`: that answers « secure » for a field
nobody read, which every browser field is after a focus change, so hotstrings
would die there (« window mode », maintainer 2026-11-25). An unread field expands,
except in a control whose last field read was a password (`SFD_PASSWORD_LATCH`,
moved only by a verdict that names its element). A focus change asks the UIA worker
for the new field once (`SFD_StartFieldWatch`), so a password field is usually known
before the first trigger; typing without the 250 ms pause the probe waits for stays
unread. No tray row names it: opening the tray menu moves the focus off the field.

### project-config-folder-io-is-on-the-hook-path

The configuration folder can be a network share (`ConfigDirPath`), and the
metrics journal (`<config>\metrics`) lives in it. Every timer runs on the
script thread that answers the hook's `#HotIf` requests, so each file call a
timer makes there (open, flush, rename, folder listing) holds keystrokes for a
server round trip. Measured on loopback SMB (`\\localhost\D$`, 2026-12-15):
the real ingest commit took 40 ms median, 131 ms max, against 8.5 ms locally,
and an idle re-read of `today.log` 11.6 ms, 102 ms max; over Wi-Fi each round
trip costs several times more (field report, Clem). Action: a recurring timer
touches a file only when it has new work, debounces flushes during typing
(`[keystats] typing_journal_interval_ms`), and commits in a thinking pause
(`INGEST_IDLE_MS`); `ConfigVolumeWarnIfRemote` tells the user at boot.

### project-ahk-tickcount-is-native64

AutoHotkey v2.0.26 implements `BIV_TickCount` with `GetTickCount64()` in
[upstream source/lib/vars.cpp](https://github.com/AutoHotkey/AutoHotkey/blob/v2.0.26/source/lib/vars.cpp).
An `A_TickCount` origin or filename component therefore has the native 64-bit
domain. Use `TickElapsed64` for those ages and validate the complete decimal
value before conversion. Keep the separate DWORD contracts of `GetMessageTime`,
clipboard sequence numbers and the physical-input epoch; their masks cannot be
removed by a blanket migration. A clock-port probe covers this numeric domain,
not an observed period of physical uptime.

### feedback-ahk-source-encoding

Every `.ahk` source file is UTF-8 with BOM and LF endings. Encoding drift can
stop parsing mid-file and look like missing tests; always run the encoding gate.

### project-ahk-native-fixture-caption-receipts

Tree-owned completion reads its stdout capture with `FileRead(path)` in
`_SR_TreeFinishClaim`, so decoding follows `A_FileEncoding`. A child writing
UTF-8 without a BOM can therefore produce mojibake under a test runner's native
code page. For native caption probes, write the actual `Gui.Title` to a private
UTF-8 receipt and read it with an explicit encoding; retain an ASCII completion
acknowledgment, the exact exit status and strict error checks. Do not change
the general process port's decoding contract to repair one fixture.

### project-ahk-unit-suite-runs-under-wine

On a Linux host without Windows, Ubuntu's Wine 9 (`wine`, `wine64`) plus
`xvfb` runs the headless unit suite with the official AutoHotkey 2.0.26 x64
zip. `tools/test/run-ahk-wine-suite.cjs` drives it (the gates of
`verify-change` use it): load check, batches over several desktops, replay of a
crashed file, one budget; `tools/test/lib/wine-host.cjs` owns the pin, the
prefixes and the displays. Without a display the first window creation fails and
the script exits silently. Two runs must never share a prefix (#SingleInstance
Force kills the first) nor a display (clipboard and focus belong to it).
On 2026-12-22 (4 cores, Wine 9.0) the load check took 9 s, the end-to-end corpus
31 s and the whole suite about half an hour. `tools/test/ahk-wine-ledger.json`
gives the cause of each test Wine cannot pass. It fell from 855 to 412 entries
that day, mostly through the prefix rather than the tests:

- Windows' own `curl.exe`, which Wine lacks, turned 55 tests green;
- the official `node.exe` turned 4 green and showed what the other tests that
  start it really lack: PowerShell, or a Wine dialog that answers as Windows';
- two time-zone exports kernel32 has on Windows and not in Wine 9 or 10 turned 340
  green. `tools/test/lib/wine-kernel32.cjs` forwards them to Wine's functions
  without the « Ex » suffix. Wine declares the « Ex » names in kernelbase too, but
  as stubs that abort: finding a name in a DLL does not prove it is implemented.
  The forward applies this year's daylight rules to every year, so a test of
  another year's rules still needs Windows.

The reader of `run_all.ahk` first missed the 233 test files another test file
includes. Measured the same day, they added 38 entries (450): tests that had
always been red under Wine, seen by a change's own run and not by `--all`.

On 2026-12-23 one more shared cause fell. Wine waits 2 s for a window manager when
it hides or closes a window, the virtual display has none, and the whole script
stands still meanwhile: no timer fires. The prefix now has Wine place windows
itself (registry value `Managed` = `N`). The suite, those 233 files included, takes
20 minutes instead of about 45, the end-to-end corpus 18 s instead of 34 s, and the
ledger is at 406 entries. A Wine test whose steps last 2.0 s waits for a program
the prefix lacks.

Look for such a shared cause before listing tests one by one. What is left needs
PowerShell, national layouts, mandatory file locks or UI Automation, hence a
Windows runner or the maintainer's PC. A newer Wine is no shortcut: Ubuntu 26.04
ships Wine 10 with the same gaps, and WineHQ's packages took half an hour to
download from a cloud host.

One process per batch of the runner's order also shows what the CI's split by
module hides: a fixture that left the configured locale behind broke nine
snapshot tests in another module's file.
`--isolate` runs each file in its own process: a red that disappears there is a
leak, not a Wine limit. That is how a deferred submenu left busy by a failed
diagnostic sample was found, a defect of the driver itself.

Debian's and Ubuntu's `wineserver` aborts with `free(): invalid pointer` when
`/run/user/<uid>` is missing (a container user): create it and export
`XDG_RUNTIME_DIR`. The whole driver boots there too, through the startup smoke's
`_DriverStartupSmokeInspect` seam; Wine has no Windows PowerShell, so the private
copy must leave out `ShellRunner_CheckWinPsAtStart`, which waits forever inside
the boot. `tools/dev/ahk/bench-ahk-keystroke.cjs --wine` does both. A native call
costs far more than on Windows (`GetKeyState` about 20 us): give the script time
and the number of native calls beside a Wine duration.

### project-ahk-session-tests-need-no-resident-driver

The session-exclusive phase of `ahk-parallel.cjs` shares the desktop with any
resident `ErgoptiPlus.ahk`. On 2026-11-18 the maintainer's driver turned six of
those tests red, at today's head and at the previous evening's commit alike.
Its keystats `OnClipboardChange` observer opens the clipboard right after each
write, and `_CB_PlainAuthenticate` refuses a lease another window holds, so
the SendInstant clipboard fixtures (`sendinstant-clipboard-owner`,
`-post-receipt-owner`, `-native-snapshot-copy`) refuse the paste. Which modes
fail varies from run to run. Its hook also takes an injected `vkDF`, the Kana
AltGr (`SC138`) on his layout, so the `tap-keys-kana-native` held modes never
see OEM8 down. The `current` post-receipt mode also once sent its Ctrl+V and
its Edit stayed empty. Action: before calling such a red a regression, look for
`ErgoptiPlus.ahk` in `Get-CimInstance Win32_Process`. A probe that records
`GetOpenClipboardWindow`'s PID at the refusal names the culprit.

The driver is not the only such reader. With Windows clipboard history on,
explorer.exe and the `cbdhsvc` service open the clipboard after every write,
so with no driver running the gesture render-focus child still failed 13 of
40 runs on 2026-11-18 (busy probe, silent CAS refusal, or a Ctrl+V the Edit
never pasted). A rerun that stays red with no driver is therefore not proof of
a regression either: name the opener first.

### project-ahk-listview-modify-suppresses-selection-events

On AutoHotkey v2.0.26, `Gui.ListView.Modify` deliberately suppresses the
`ItemSelect` script event, even when it selects a real row. A fixture that uses
it to stand in for a user click can leave selection-dependent editor fields
untouched. Integration tests that need the event should use the owned common
control's native state-message boundary and require both a notification receipt
and the expected editor fields. Keep direct handler tests explicit about their
narrower boundary.

### feedback-ahk-ui-syntax-validation

Some UI modules are outside the headless unit include graph. Validate the real
entry point or the dedicated startup/parse smoke after changing them.

### project-ahk-shared-test-helper-must-resolve-in-every-runner

`tests/test_framework.ahk` is included by `run_all.ahk`, `e2e/run_e2e.ahk`,
fixtures and the child probes some tests write to `%TEMP%`. A helper there that
names a function only `run_all.ahk` includes is an unset variable in the other
runners, and AHK v2's default `#Warn VarUnset, MsgBox` raises a hidden load-time
dialog: the child never exits and the suite hangs at the probe test with no
error. Put such helpers in a test file that `run_all.ahk` includes.

### project-ahk-source-owner-paths-must-be-canonical

`_DriverIsProductionSource` rejects excluded path components lexically, before
filesystem resolution. A `_DriverDir`-derived path retaining `tests/../../../`
can therefore reject a genuine production file. Follow the framework's census:
derive the Windows root from `A_ScriptDir`, enumerate files and filter canonical
`A_LoopFileFullPath` values before inspecting their code.

`_DriverProductionFileForSymbol` resolves free functions, not classes. For a
class-only owner, mask comments and strings with the genuine source masker,
require one top-level class definition across the authored census, then include
the entire unique owner. Do not invent a free export, relax the production
filter or substitute a test class to make the child composition pass.

### project-ahk-v2-semicolon-in-string

In AHK v2, a space followed by `;` can start a comment even inside a quoted
string. Build literal semicolons without that lexical sequence.

### project-ahk-keyword-as-variable-hangs-the-parser

Reserved words used as identifiers can make parser diagnostics misleading.
Avoid keyword-like local names and validate with the real v2 executable.

### project-ahk-parse-cost-and-include-selection

The parse before the first statement grows with code volume (0.15-0.25 ms per
KB of code; function order and comments barely matter), so only parsing less
shortens it. AutoHotkey 2.0.26 does not expand an environment variable in an
`#Include` path (the literal `%NAME%` stays), but `#Include *i <dir>` switches
the folder later relative includes resolve from and is skipped when the folder
is absent: that is the only parse-time switch between two include graphs.
Calls to a function the graph lacks are not load errors (`#Warn VarUnset` is
off), so a variant needs a static check of its references
(`test-ahk-ai-runtime-boundary.cjs`). Measure a cut with
`tools/dev/ahk/bench-ahk-parse.cjs`; the plan is
`apps/ergoptia/docs/design/windows-ai-parse-split.md`. Since 2026-12-13 a source run with
the AI and the agent off loads `ai/graph_off.ahk` through the ignored
`_generated/ai_off/` forwarder that `ai/off_variant.ahk` writes once its menu
snapshot exists; a symbol the rest of the driver reads from the runtime needs
an answer in that port with the same parameters (the boundary test fails
otherwise), and a change to the IA or agent menu is checked by the smoke's
`ai-and-agent-off` fixture, which boots both graphs and compares their menus.
`tools/dev/ahk/bench-ahk-startup.cjs --ai-off-interleave` pairs their boots.

About two thirds of the parse remains in the shipped executable: merging the
669 included files into one, as Ahk2Exe does, took `/validate` from 1,045 to
710 ms under Wine (110 ms for an empty script), and removing the comments took
another 20 ms (2026-12-22). The rest is the opening of the files.

On hosted Windows with warm caches the first key is served 1.07 to 1.35 s after the
start and the driver is ready 0.1 s later; the load is half of it, and no
subsystem is more than 15 % of that load. Wine and cold caches both mislead
(2026-12-22: a cold registry cache tripled one step, and three saved file reads,
75 ms under Wine, gave 22 ms there). Measure a start-up change with the bench
job's `baseline` input, which times both versions in turn on one machine: two
runs of the job differ by up to a factor of two.

### project-wine-times-that-are-not-the-driver

Three waits in a Wine measurement belong to the harness (2026-12-22):
`ShowWindow(SW_HIDE)` waited 2 s for a window manager the bare X server lacks,
so hiding a preview took 4 s (gone from the suite's own prefix since 2026-12-23); the startup smoke pumps for 650 ms in place of
the onboarding, inside « Tray reset + onboarding »; `SendInput` costs about
7 ms a character in a five-line script too. To time an expansion, stand in for
`_AHK_SendBatch` and measure up to its call. A thread that polls for a preview
must lower its priority below `PREVIEW_RENDER_TIMER_PRIORITY`, or the render
timer never runs.

### project-ahk-v2-static-unset-unreadable

An unset static is not a safe sentinel when reading it raises. Initialize
explicitly or guard the variable itself before access.

### project-ahk-exit-frees-statics-under-live-callbacks

After the last OnExit callback returns, AutoHotkey frees globals, then function
statics in declaration order, and still retrieves messages while it does. A
Fast `CallbackCreate` behind a WinEvent hook that is still installed runs then,
and a `static Owner := …; return Owner` it reaches raises « This static variable
has not been assigned a value » (measured on v2.0.26; issue #114, the metrics
focus hook calling `PerfCount`). An object's `__Delete` freed after the static it
uses fails the same way. Action: the terminal part of `Ergopti_OnShutdown`
retires every native hook; `test_exit_retires_native_hooks.ahk` makes a new
installer name its teardown step.

### project-ahk-isset-requires-variable-load-crash

`IsSet(obj.prop)` attempts to load the property and can fail at load time. Use a
map/key or object-own-property check appropriate to the value's representation.

### project-ahk-numeric-string-equals-false

AHK coercion makes numeric-looking strings surprising in boolean comparisons.
Use explicit string or numeric normalization at configuration boundaries.

### project-ahk-dllcall-wstr-is-a-pointer

`DllCall(..., "WStr", "1", ...)` passes the string's address. For a `WCHAR`
parameter (VkKeyScanExW) the callee then reads the address's low bits as the
character: the digit-row probe got -1 on every layout, whose high byte read
as Shift. Action: pass a character as `"UShort", Ord(Char)` and treat -1 as
"not on this layout" (`KS_LayoutDigitsAreShifted`).

### project-ahk-dllcall-reloads-a-library-nobody-holds

`DllCall("bcrypt\...")` loads a library that is not in the process and unloads it
when the call returns. A digest makes seven bcrypt calls: 13.4 ms against 0.03 ms
once bcrypt stays loaded (Wine 9, 2026-12-22), and the boot computes 28 digests.
An object or a function pointer such a call returned also dangles afterwards
(Oleacc). Action: a module calling a library AutoHotkey does not import declares
it with `#DllLoad "name.dll"`, unless a rare window owns its own load and release
(GDI+). To list the libraries nobody holds, ask `GetModuleHandleW` for each name
in a booted driver.

### project-ahk-map-delete-raises-on-missing-key

`Map.Delete` is not an idempotent cleanup operation. Check `Has` when absence is
an accepted state.

### project-ahk-equality-and-case-identity

Identity rules disagree across the language and were measured, not recalled,
on the shipped interpreter (AutoHotkey v2.0.26): the `==` operator compares
plain strings **case-sensitively** (v1 muscle memory says otherwise; there is
no `===` — writing one is a load-time `Missing operand` error), while
`StrCompare(a, b)` and `InStr` default to **case-insensitive**, and object
property names are always case-insensitive. `Map` adds two more splits: keys
are case-sensitive by default, and integer/string key types are distinct
slots (`m[1]` never finds `m["1"]`). Pick one identity rule per boundary and
pin it with a mixed-case test vector; rewriting a check from `==` onto
default `StrCompare`, or from a `Map` index onto property access, silently
loosens or tightens matching. Concrete near-miss: an audit refutation of a
duplicate-API-entry-ID wedge was argued from remembered v1-style `==`
semantics; measuring showed validator `Map.Has` dedup and consumer `==`
matching already agreed, killing the candidate.

### project-ahk-map-is-a-class-and-base-is-inheritance

On AutoHotkey 2.0.26 `Map` is a Class: retain `Map.Call` as the Func, not `Map`.
`BoundFunc.Name` is empty, and a Call-property observer receives the implicit
receiver as its first argument. An object initializer key named `Base` changes
inheritance (a Map or Array prototype then fails with "Invalid base"), so store
a captured prototype under another name such as `OriginalBase`. Map fixtures
must set `CaseSense` before inserting data, or the setting raises. A named
readonly Func cannot be an output variable, and an `Integer` in a spawn argv
slot is refused: pass strings.

### project-ahk-source-masker-consumes-quoted-runs

Source-scanning helpers that mask strings and comments must consume a quoted run
atomically: a regex that takes one PCRE frame per code unit overflows on a large
literal. `InStr` with a NUL needle fails on stored UTF-16 text, so never use it
to detect an embedded NUL.

### project-ahk-strreplace-stops-at-nul

`StrReplace` treats its haystack as ending at the first NUL: nothing after it
is replaced, while `RegExMatch` and `SubStr` honor the stored length. Bulk text
escaping should still use native `StrReplace` passes (a per-code-unit script
loop took 3 s on a 2 MB release list), but split the text on NUL with
`RegExMatch(text, "\x00")` first, as `JsonStringLiteral` does.

### project-ahk-wstr-invalidates-embedded-nul-length

`DllCall(..., "WStr", Variable)` invalidates the variable's cached string length
because the native callee may write through that pointer. On AutoHotkey 2.0.26,
even the read-only `lstrlenW` changed a 13-unit `prefix` + NUL + `suffix` variable
into a six-unit value for later script reads. A NUL rejection test that calls
that oracle first therefore submits a valid prefix instead of its malformed
fixture. Use `"Ptr", StrPtr(Value)` for an independent const-pointer oracle and
assert that the full stored length and NUL survive immediately before dispatch.
Reject unrepresentable text before passing it through the native string ABI.

### project-ahk-recursion-limit-is-about-1350-calls

Measured on AutoHotkey 2.0.26 (2026-12-01): a script stops with "Function
recursion limit exceeded" at about 1,350 nested calls, plain functions and
closures alike, and no `try` catches it (only `OnError` sees it, and the
headless runner then hangs on the error dialog). A recursive port of a Lua or
JavaScript algorithm whose own budget allows deeper nesting (the template
regex allows 1,000 `run` calls, several native frames each) therefore crashes
where the original refuses. Action: give such an algorithm an explicit stack
(`hotstrings/engine/template/regex.ahk` replays the Lua continuation-passing
matcher with a continuation chain and a choice-point stack, counting the same
steps and depth), and keep any remaining recursion bounded by a registry limit.

## Startup and callbacks

### project-ahk-entry-smoke-is-the-startup-proof

Unit includes and compiler parsing do not execute the resident auto-execute
thread. The full startup smoke must launch the real entry with isolated fresh
and existing configs, pump deferred timers, require readiness, and reject ERROR
logs after readiness.

The isolated startup fixture still installs the real native keyboard owner:
private code and configuration paths do not isolate desktop hooks. Receive it
with one active Ergoptia driver; another driver must not be assumed harmless
because the fixture lives under `%TEMP%`.

AHK v2's `Func` is a class, not the v1 string resolver: `Func("Callback")`
raises `ValueError: Invalid base`. Return a local wrapper's `.Bind()` when the
real callback is outside an isolated test include graph.

A boot builds no heavy submenu: the smoke opens every submenu of every fixture
through `MenuPopulation_OnInitPopup`, so an error in any row still fails it. A
full render's cost must be proved with the smoke's `realistic-hotstrings` fixture
(several 35 KB personal files, programmable hotstrings on), which bounds the
logged `Deferred submenu 'hotstrings_menu'` build and fails if none was logged.

### project-ahk-menu-submenus-build-at-first-open

Layout, Hotstrings, each hotstring category, Shortcuts, Tap-holds and AI are published
with one disabled placeholder row and built in `WM_INITMENUPOPUP`, before paint,
from the state of that moment (`MenuDeferred_*`, menu/engine/population.ahk). The
placeholder keeps the row a parent: a declared group with an empty child is not
drawn. Boots and full rebuilds share this path, so a toggle redraws only the
submenu opened next. Deferred children live in one global map because `SubMenus`
outlives a refused publication and reaches the tray through the updater's bare
`initMenu`. A log line a test reads must be `Format`ted first: the logger folds
repeats of one template, and the Hotstrings line vanished behind the category
builds. The AI handle is the published placeholder child itself
(`MenuDeferOrBuild(LLM_Menu_BuildSubmenu, ...)`), so a narrow AI repaint still
swaps that one row; its hotkeys belong to `LLM_Menu_ActivateRuntime`, not to the
rows. The Shortcuts menu's key-combination group is a nested deferred child
(`key_combinations_group`), built at its own open. Gestures and About stay eager: `BuildGesturesMenu` registers a menu watcher. A real popup can be
driven from a test through `WM_ENTERIDLE` (test_menu_deferred_children.ahk): keys
posted before `Show` are not consumed, and a bounded idle count must end the menu.

### project-ahk-menu-render-reads-admitted-snapshots

A tray render runs on the only AutoHotkey thread, so hotstring expansion waits
for it. Per-row questions must be answered from state admitted at registration,
never by re-reading or reparsing a source: personal-file owners keep the parse
discovery admitted (`Record["parsed"]`), and only a candidate patch reparses.
One TOML parse per section and field made the menu take 9-45 s (2026-10-17).
An AI submenu repaint swaps only its own row in a settled root
(`_LLM_Menu_ReplacePublishedRow`); re-staging the root re-renders every feature
menu. A module whose function the first render reaches must have its globals
initialized before tray staging: `user_code.ahk` is included early in
`ErgoptiPlus.ahk` for that reason. The declared DATA frames, whose checks alone
cost 232 ms of a 352 ms Shortcuts build (2026-12-16), are gone: a submenu whose
contents are runtime data is a `list` row, with `status_rows` where it needs them.
A row icon given as a file path is opened, decoded and scaled again by every
build: flags are loaded once per session (`I18nFlagMenuIcon`, `"HBITMAP:*"`),
as the Applications icons are (`BundledApps_MenuIcon`, `"HICON:*"`).

### project-boot-cost-is-counted-not-timed

Boot wall time on the maintainer's PC and on hosted runners moves by a factor
of two with machine load, so a boot regression is gated by owners, not by
wall time or counts: the driver publishes, for its first counter interval, who
parsed a text its reader had already parsed, who read the config.toml snapshot
and who deep-compared the migration registry (`[Perf] ... by owner (0 ms)`
records), and the full startup smoke fails on an owner `BOOT_WORK_OWNERS` does
not name, on a named owner doing its work twice, and on a named owner no boot
uses any more. Count ceilings moved with every shared constant and never said
which reader was new. A `ConfigTomlReadSnapshot`
hit compares the whole snapshot with its shadow twice, so a step that needs
several boot values reads it once (`ConfigTomlBootSnapshot`, then
`ConfigTomlBootSnapshotValue` per key). Within the boot read stretch
(`ConfigMigrateBootReadsOpen` to its close) `ConfigTomlBootSnapshot` serves every
consumer the one snapshot it admitted, and `ConfigTomlBootReadsRelease` proves
it once at the boot tail: a new boot consumer costs no read. A reader of the
unchanged config.toml text takes `ConfigTomlSourceDocument`, which serves the
admitted snapshot's own document instead of parsing it again. Action: name a
new owner in `BOOT_WORK_OWNERS` only with its reason, and compare boots by the summed
`process_cpu` of the BootProfile resource lines over interleaved baseline and
candidate runs on the smoke fixtures, never by one wall-clock run.

### project-boot-keys-before-metrics

The boot installs every keyboard owner, then starts the metrics, then builds the
menu. Metrics that start earlier cost the first key twice: their own recovery,
which grows with the history, and the timers they arm, which interrupt the
hotstring registration (60 to 75 ms under Wine for a 22 ms stage). A key struck
while they start is served and not counted. Action: put boot work that serves no
keystroke after `ReloadTimingKeysServed`, or after ready.

### project-ahk-dynamic-hotkeys-cost-their-square

AutoHotkey re-manifests every hotkey after each enabled `Hotkey()` call, so
creating N enabled variants costs O(N²): 1,500 took 3.7 s in a standalone
probe, 0.19 s created suspended plus 26 ms for the one manifest the lift does.
Off variants and suspended processes skip most of it, which is why the isolated
bench and the startup smoke (both quarantined, suspended) never showed the
layout stage's 1.6 s. Action: create a block of boot hotkeys inside
`BootHotkeyWindowOpen`/`Close` (core/lifecycle/engine/boot_hotkey_window.ahk);
a step inside it that records the pause must read it without the window's own
suspension (`BootHotkeyWindowHoldsSuspend`, as `StarSlotPaused` does), and judge hotkey registration cost from a live reload, not from the bench.

### project-compiled-first-launch-extraction-takes-seconds

The compiled exe's first launch expands its bundle of several hundred files
(with System32 `tar.exe` since 2026-10-22, `Expand-Archive` before), and only then commits the
staging tree that holds `.bundle-version`. With Defender scanning every file
on a hosted runner this takes seconds, so a fixed deadline on the marker failed
a healthy launch ("did not extract its runtime bundle within 20s", green on
re-run). Action: a launch check detects a blocking dialog by a `#32770` window
of the launched process, never by a wall clock. Before tightening the launch
smoke's hang bound, re-measure from the `OK: ... after N s` lines of recent
step logs; the `windows-launch-evidence` artifact expires after 7 days.

### project-compiled-boot-trusts-a-receipt

Every compiled launch once read and hashed the 800 files of its bundle (52 MB) and its
own 28 MB executable before it served a key; no source run shows such a cost. A
complete verification leaves the size and write time of each file
(`bundle_receipt.ahk`). A boot trusts the declared types on it, data and pages, and
reads their bytes later; whatever Windows runs, and any type nobody declared, stays
hashed before its first use. Take a file's path below a folder from `A_LoopFilePath`:
`A_LoopFileFullPath` spells a short folder name (`C:\Users\RUNNER~1`) in full, so no
prefix matched on a hosted Windows while Wine passed. Read a compiled boot from the
stages `bench-ahk-reload --compiled` prints.

### project-bundle-stamp-rewrites-every-placeholder-copy

The CI stamp replaces every literal `__BUNDLE_*__` in `bundle.ahk`, so a
comparison against a placeholder became `BUNDLE_VERSION == "<version>"` in
every release: the fast path never held, every launch and every detached
worker re-extracted, and each left a whole-bundle `bundle.workspace-<pid>-<tick>`
(79 GB in one field report) because the rollback held DLLs the running
driver mapped. Action: build a placeholder needle at runtime
(`_Bundle_IsStamped`), keep detached workers read-only (`Bundle_Init(ReadOnly)`),
and let the boot sweep reclaim workspaces of dead owners; the stamp-encoding
JS test rejects a second literal copy.

### project-compiled-exe-is-scanned-as-plain-text

Ahk2Exe stores the compiled script as an uncompressed RCDATA resource, so
proxy and antivirus engines read every string in it, and cloud sandboxes
detonate the first launch. v1.0.4 was blocked after an inline PowerShell
`Add-Type`/`DllImport` stage reached the script; v1.0.5, clean of it, was
still blocked as a new unsigned hash. Action: no inline P/Invoke, script host
unzip or other dropper-like stage in the compiled exe; do the work in process
(GDI+, `DllCall`) or in a bundled `-File` worker. `tools/ci/security/windows-exe-av-surface.json`
gates the built exe; lower a ceiling when a launcher goes, and never raise one
without a reason in the commit. Reputation comes only from signing (SignPath).
The compiled script carries code and strings, not comments or `#Include`
lines, so a comment mentioning `SendInput` costs nothing while an identifier
does; `test-windows-exe-av-surface.cjs` replays every script ceiling on the
sources stripped that way. A batch send is `TextSender_SendBatch` (Send in the
Input mode for that call only, since the driver's default mode is Event), never
a `SendInput()` call or a wrapper named after it: the compiled script names
`SendInput` nowhere. One key alone goes out in Event mode, through
`TextSender_SendKeys`
(`project-ahk-a-key-struck-during-sendinput-has-no-hotkey`). Build every PowerShell argv with
`ShellRunner_WinPsArgs` or `ShellRunner_WinPsArgv`
(`core/process/adapters/shell_runner.ahk`), the only spelling of the
execution policy: `RemoteSigned`, never `Bypass` (both ceilings are 0), so a
`-File` script must be one the exe ships or writes, never a downloaded one
still carrying its Mark-of-the-Web. Hide the console through the launcher
(`CREATE_NO_WINDOW`, the `Hide` show command), never `-WindowStyle Hidden`. The bundle's `Add-Type` count is textual: a comment or an `-AssemblyName`
load counts like a compile. Load a framework assembly by strong name
(`[Reflection.Assembly]::Load`), a prebuilt file with `LoadFrom`, and compile
new worker C# at build time like `tools/build/build_windows_screen_vision.ps1`
or `windows/platform/script_native/script_assemblies` (`assemblies.json`, one assembly per
script block, built by `tools/build/build_windows_script_assemblies.ps1`)
(a `built_by` required asset of the bundle manifest, built in every Windows
job that runs the AHK suites or writes the bundle; a Windows source run builds
it once).

### project-notifications-take-the-registered-app-identity

Windows names a TrayTip notification, the notification settings list and the
taskbar group after the process's explicit AppUserModelID, and shows a name
and icon for it only when the ID is registered (a Start menu shortcut carrying
it, or `HKCU\Software\Classes\AppUserModelId\<ID>` with `DisplayName` and
`IconUri`); without one it falls back to the executable's file description,
so a source run read « AutoHotkey 64-bit » (field report 2026-12-21). Action:
`platform/system/app_identity.ahk` sets the ID at the top of the entry and the
boot registers it beside the tray icon; a new process that shows UI runs that
entry, and the exe's file description stays the product name alone
(`tools/ci/windows/windows-exe-version-info.cjs`). Pinned by
`tools/test/test-windows-app-identity.cjs`; the header itself is a real
Windows check.

### project-system-programs-start-by-absolute-path

`Run`, `RunWait`, ShellExecute and `CreateProcess` resolve a bare `notepad.exe`
or `powershell.exe` through the search path, which looks in the portable exe's
folder and the current folder before System32, so a planted copy runs instead
(elevated behind `*RunAs`). Action: start a program Windows ships through
`ShellRunner_SystemProgramCommand`/`ShellRunner_SystemProgramPath`, or
`ShellRunner_WinPsPath` for PowerShell; the meta test
`system-program-absolute-path` scans every launch position.

### project-ahk-loop-capture-copy-freezes-nothing

Copying a loop variable into another outer local does not freeze it for a
closure. Bind the current value as an argument with `.Bind()`.

A closure never sees the `for` variable itself either, even when it runs inside
the same iteration: AutoHotkey 2.0 backs the loop variable up and rebinds it
away from the captured cell, so the closure reads the pre-loop value, usually
unset. Inside `AssertThrows` that UnsetError passes whatever the product does.
Move the loop body into a helper whose closure reads a parameter, or use
`.Bind()`. `tools/test/test-ahk-loop-capture.cjs` rejects both shapes.

### project-ahk-enclosed-function-identity-needs-local-isolation

Enclosing an existing function can silently turn it into a closure when its
assigned or loop locals overlap the enclosing owner's locals or statics. A
function without free variables keeps stable identity, but a capturing function
is recreated on later owner invocations: an identity roster can reject its own
genuine registrar and silently withhold the expected source lease. Compare both
complete local scopes before enclosing legacy code; use distinct owner names or
explicit child locals, then receive the actual default registrar across owner
invocations. A no-free-variable language probe cannot qualify a capturing body.

### project-ahk-settimer-reenters-during-file-io

AHK pumps messages during some blocking file operations. A timer that schedules
its next tick before committing state can re-enter; publish state first or use
an explicit in-flight guard.

### project-ahk-menu-dispatcher-error-swallow

Menu-dispatch bypasses must rethrow callback failures after logging. A local
catch that returns success destroys crash evidence.

### project-ahk-invariant-incomplete-application

When an invariant fixes one callback family, enumerate every sibling producer.
The recurring defect class is a correct guard applied to only one timer, hook,
menu, or async completion path.

### project-ahk-guard-tests-must-loop-the-class

Regression tests for cross-cutting guards must enumerate the whole callback
class and assert a nonzero subject count.

### project-ahk-reload-returns-before-onexit

`Reload()` starts `/restart` and returns in the same tick (measured, v2.0.26);
OnExit runs with reason "Reload" only once the successor has loaded (about a
second for the driver) and asks this window to close. A returned Reload is
therefore never a refusal: reading it as one logged "refused", rolled back the
paths editor, onboarding and reset, and dropped the pause on every successful
reload. If OnExit refuses, the successor keeps waiting and prompts "Could not
close the previous instance of this script. Keep waiting?" until answered.
`ExitApp` is the opposite: it runs OnExit before returning. Action: reload only
through `ReloadPreservingSuspend`; its hand-off launches the successor with an
owned handle, stays pending until OnExit claims it, and on a later refusal
stops the successor and returns the bundle through the caller's `RefusedFn`.
A successor launched without `/ErrorStdOut` stops on a modal load-error dialog
(a missing `#Include` or a syntax error, as in a checkout Git is still
rewriting) and stays alive without asking to close: one held the configuration
barrier for 40 minutes. `ReloadSuccessorCommand` passes `/ErrorStdOut`, which
makes such a successor exit with code 2 at once (measured on v2.0.26; OnError
still runs for runtime errors), and the refusal names that code. A successor
still silent after `[ui] reload_successor_deadline_ms` is stopped and the reload
refused: a close request queued at that moment finds the record no longer
pending, so OnExit refuses it and the old instance stays the driver with writes
reopened. Action: keep `/ErrorStdOut` on every successor command line and the
deadline as the wait's end state; never wait on a successor without a bound.
A refused reload also spends one of the process's
`LIFECYCLE_SHUTDOWN_VETO_MAX_ATTEMPTS` OnExit vetoes, and past the last honored
one the exit goes through the gate that refuses it. Action: a reload nobody
asked for (the layout poll) retries a refusal a few times with a doubling wait,
starts only while `LifecycleShutdownVetoHonored()`, and reports a refused stage
without the "save failed" notice.

### project-ahk-reload-handover-floor

After OnExit returns, AutoHotkey 2.0 releases every global and static object,
then removes the hotkeys and hooks, then destroys the main window
(`TerminateApp`). The successor's `/restart` waits for that window with
`IsWindow` every 20 ms, then sleeps a fixed 100 ms before its auto-execute: 230
to 377 ms from the old instance's last log line to the successor's
auto-execute on the maintainer's PC (2026-12-12), against an OnExit of 79 to
148 ms. Action: shorten a reload by cutting OnExit owners or the successor's
own work. Do not destroy the window or end the process from OnExit to skip the
release: the destructors, the hook removal, the tray icon removal and the
buffered-file flush would then race the successor or not run at all.

### project-ahk-exit-holds-the-keys-it-does-not-answer

OnExit runs on the thread that answers the hook's `#HotIf` questions. A key struck
during the teardown waited up to a second for each criterion and came out nowhere,
and `LLM_NavEventOwner_Stop`, which joins its hook thread, waited behind that key:
4 s in one Wine trace. Action:
nothing slow before `ExitKeyRelease` once the exit is accepted, and code that saves
during the exit asks `KL_CaptureHeld` or `ExitKeyReleaseHoldsSuspend`, never
`A_IsSuspended` alone. Measure with `tools/dev/ahk/bench-ahk-reload.cjs`.

### project-ahk-exit-loses-the-key-in-hand

An exit asked by a successor interrupts whatever runs, the hotkey of a key included, and
an accepted one ends that thread: the press comes out nowhere. A fast PC serves a key in
2 ms and hides it. Three traps on the way (hosted Windows, 100 ms per key, 2026-12-24):
that thread cannot be seen from OnExit, so only a retry from a timer lets it end; a cap
on the retries loses the key taken by the last one unless the hooks then stay out; and
`InstallMouseHook()` puts the keyboard hook back while hotkeys still ask for it
(hotkey.cpp, `sWhichHookNeeded`), so a hook already out must not be removed again. Wine
showed only the first. Action: after a change to the exit, start the benchmarks by hand
with `reload_losses`, and read losses with `lostPresses`: a plain count lets a doubled
character hide a lost press.

### project-ahk-reload-bench-late-press

« A press came out nowhere » also names a press that came out seconds late: the pairing
drops one that waits longer than the later ones can pay for. The last line of its
timeline, the driver's next one, tells them apart. On 2026-12-26 one hosted Windows held
the main thread six times for 0.6 to 4 s, mostly waiting. Two green runs had the same
driver and bench byte for byte, and none of 12 other complete runs held it past 0.4 s.
Both late presses stopped between the trace of a key-down and the send's return;
the trace wrote a file there and the send had no segment, so which one waited is not
known. Action: on the next such red, read `GameKeys.Send` in the stall's culprit. Named,
Windows held the send; not named, look outside the key's path.

### project-ahk-test-races-the-drivers-own-timers

A test that takes each step itself still shares the process with the timers the driver
armed: the retry of a refused handle (50 ms), the poll of the swap handshake (50 ms) and
the retry of a refused exit (100 ms). On a busy host they came due between two checks.
Two of them left through a real `ExitApp(0)`, which ended the whole run with no red test
named. A closed handle's value also goes to the next object any thread opens, so
« this handle is open » compares the object (`CompareObjectHandles`), never the value.
Action: double the function that arms the timer; `ERGOPTI_TEST_PACE_MS=70` shows such a
race every time.

### project-ahk-paste-delay-starts-after-the-chord

`SendInstant` arms the clipboard's return before the Ctrl+V, so that a failure cannot
keep the text there. The delay then also ran during the wait for clipboard readers
(up to 100 ms) and the injection: the application had what was left of 200 ms, and past
it pasted the user's old clipboard. Action: the timer is started again once the chord is
sent; keep both. The gesture's plain paste and macOS and Linux start theirs after it.

### project-ahk-key-before-the-first-statement

AutoHotkey 2.0.26 takes the keyboard for the hotkeys written with `::` on a thread of
its own, before the script's first statement and before the settings each new thread
copies are published. A key **press** struck in between is asked about at once: the hook
thread sends the `#HotIf` question, and the main thread counts one more thread, then
reads a null pointer (0xc0000005 at 0x14005F01E). Windows is expected to end the process
(0xC000041D, an exception inside a callback); not tried there. Wine ignores the fault and
the count stays one too high: the driver boots, may serve keys until its boot ends, then
runs no hotkey and no timer, or ends with exit code 0, without a line in the log. Seen in
about one reload in 400 under a typist striking every 15 ms on a loaded host, as « did
not complete its reloads before the deadline: 5 of 6 ». The first boot has it too.
Two ends as 0xC000041D had no known cause, a statistics worker on 2026-12-14 and a
compiled driver on 2026-12-24: that they are this fault is not proven.

Nothing the script runs comes early enough, `BootHotkeyWindowOpen` included. The cure
(maintainer, 2026-12-29) is to write no hotkey with `::`: each file creates its own in
one function, called once by the entry script before any other `Hotkey()` call, since
the first created variant wins. `test-ahk-written-hotkeys.cjs` finds a written hotkey,
and `test-start-under-keys.cjs` starts the real driver under the keys. Under
Wine, with keys struck during the start, 65 starts of 100 went wrong before the cure and
none of 720 died after. A user's own `personal_shortcuts.ahk` can still hold hotkeys
written with `::`; those under a `#HotIf` keep the fault.

What a harness needs to know:

- A dead start may exit with 0: ask the keyboard whether the driver still answers.
  `WINEDEBUG=err+all,fixme-all,+seh` prints `code=c0000005` for it.
- Chance alone hits one start in thirty: suspend the first thread by short slices once
  the hook thread appears, and more than half of the starts are hit.
- A small program that stands for the driver needs its settings. Without
  `A_MaxHotkeysPerInterval`, AutoHotkey's « 71 hotkeys have been received » window stops
  it; without `SendMode("Event")`, SendInput takes its hook out for each send. Both look
  like a start that serves nothing, about one in a hundred.

### project-ahk-reload-goes-silent-under-wine

The gate `ahk-reload-prepared` was red once on 2026-12-31, with no cause found: the driver
of an ordinary start (after a changed file) reached « ready », wrote its last line at the
layout registry watch, then nothing for 90 s, while two other Wine drivers ran. About 575
replays of that step were green, and the typist, which closes and names every dialog, named
none. Two candidates, neither proven: the timers never get their turn because a press comes
every 15 ms faster than it is served, or AutoHotkey waits for ever in its own wait for the
hook thread. Action: do not guess again from the log. A red run now ends with what became of
the keys (« 0 received » means frozen, keys still transformed means starved), the windows of
the desktop, and the calls each thread is in (`tools/dev/ahk/ahk-reload-desktop.cjs`, with
Wine's own `winedbg`). Read these first, and write the cause here.

### project-ahk-thread-ceiling-drops-com-references

AutoHotkey v2 has no `A_MaxThreads`: assigning it makes an ordinary variable, and the
driver ran at the default ceiling of 10 threads until 2026-12-26 while its code said 64.
Past the ceiling a `CallbackCreate` callback without `F` returns 0 and never runs. For
the `AddRef` of a COM object written in the script, the `Release` that follows then frees
an object still in use: a property that always exists goes missing, then « Invalid memory
read/write », anywhere. Seen in the published v1.1.5, whose update stopped when clicked
during a slow start; that the ceiling caused that one is likely, not proven. Action: raise
the ceiling with `#MaxThreads` only, and create every callback that counts references, or
answers without running user code, with `F`. A key callback is dropped the same way: with
callbacks of 60 ms and 10 threads, an InputHook gave 8 letters of 25. The test runners
declare the driver's ceiling too, or they fail on what the driver does not lose.

### project-webview-must-end-before-the-script-does

A WebView2 controller still being created when the driver exits crashes it.
AutoHotkey destroys the remaining windows after the script's objects; WebView2
answers `WM_NCDESTROY` by calling the completion handler, which runs into freed
memory (0xc0000005 in AutoHotkey64.exe under `NtUserDestroyWindow`). Windows Error
Reporting then keeps the process, all threads suspended, for 2 to 6 s: the mutex
stays held, the next driver used to give up after 3 s, and no driver was left. The
warm-up takes seconds on a cold machine, so only a first reload or quit showed it,
and it passed for an effect of fast typing until the two were run in the other
order. Action: destroy such a window inside OnExit (`WebViewBrowserWarmup.Retire`),
and compare two conditions in both orders on fresh machines.

### project-ahk-suspend-can-hang-the-next-hotkey-call

Suspending, or removing, the LAST hotkey that needs the hook can hang the script for
ever (AutoHotkey v2.0.26). `AddRemoveHooks(0)` waits 500 ms for the hook's thread; a
key that waits for a `#HotIf` answer holds that thread for up to 1 s, since the main
thread answers nothing while it waits. AutoHotkey gives up and keeps the handle of a
thread that ends later. The next `Hotkey()` that grows its table calls `WaitHookIdle`,
which waits for that dead thread without a limit: the place where it hangs looks
random. Seen in one prepared boot out of 45 with a key every 15 ms, by attaching
`winedbg` to the stuck process. An ordinary boot is safe because the hook dispatcher's
InputHook needs the hook before the registration window suspends anything. Action:
`KeyboardHookGuard_KeepHook()` before such a suspension; `KeyboardHookGuard_RemoveHooks()`
to end the hook.

### project-exempt-hotkeys-run-in-every-driver

Hotkeys registered with `S` (the script's AltGr chords, the game keys' releases) work
while a driver is suspended, and keep its hook installed. Two drivers side by side
would both run them, and an exiting one makes each key wait half a second for its busy
thread. Register them through `ReloadTakeOver_BindExempt`, never with `S` directly.

### project-ahk-restart-closes-the-newest-window-with-the-title

`/restart` and `#SingleInstance Force` ask ONE window to close: the newest one
whose class and title match the script's main window (`FindWindow`, top of the
Z-order). A detached worker that re-runs the driver entry owns that exact title
from the creation of its window to its first statement, where it retitles
itself: 22 to 34 ms measured on v2.0.26, because the hooks and hotkeys are
installed in between. A successor that finished loading inside that span
closed the worker (exit 0, « no output captured »), then waited
`DRIVER_MUTEX_WAIT_MS` on the mutex the live driver still held and left; the
driver reported « the successor exited without asking this instance to close ».
The two started in the same millisecond because the metrics warm-up chains its
next worker from a completion callback that runs while the reload launches.
Action: no worker starts while `ReloadTerminalHandoffActive()`, and
`LifecycleRetireWorkers` stops the live ones before the successor launches; a
new kind of worker that reuses the entry or the executable joins both. When
that refusal comes back, read `bootstrap.log` for the mutex line and look for
a worker that ended at the same second.

The same rule applies to `tests/run_all.ahk`: concurrent `--only` invocations
from the same checkout replace the earlier runner through `#SingleInstance
Force`. Its predecessor can exit0 with an unfinished test plan. Serialize these
invocations and require a complete manifest before accepting a zero exit, or run
them under the interpreter's `/force` switch, as
[the parallel runner](../tooling/windows-ahk-parallel-tests.md) does.

### project-ahk-a-renamed-copy-asks-the-mutex-owner

`#SingleInstance` finds a previous instance by its window title, which is its
path: a renamed or relocated copy finds none and reaches the mutex while the
owner lives. That launch reads the owner's process id from `session.json`
(former folders included), requires the same Windows session, a start older than
the file, and the driver's own product name or entry script, holds a process
handle meanwhile, then posts `WM_CLOSE` and waits `[ui] user_quit_deadline_ms`
plus `quit_handshake_margin_ms`
(`core/lifecycle/engine/reload/second_launch.ahk`). A reload successor and a
rollback recovery copy only wait: a reload successor that asked would end the
instance that started it, which then stops the successor. An App Cloner clone of
the driver is a second shortcut to the same executable on Windows, so opening it
is a second launch. Action: never search the owner by program name, never kill
it, and add every new bootstrap line to the patterns of
`_LoggerBootstrapMessage`, which withholds any other text: the line that named
the mutex was withheld in every compiled build until 2026-12-22.

### project-ahk-getmenustate-counts-rows-in-the-high-byte

For a row that opens a submenu, `GetMenuState` returns the row's flags in the
low byte and the submenu's row count in the high byte. `MF_SEPARATOR` (0x800)
is a bit of that count, so a submenu of 8 to 15 rows (24 to 31, ...) read as a
separator and `_MR_NormalizeSeparators` deleted it wherever it ended a menu or
followed a separator, with no log line: Hotstrings › Français lost its magic
key category (8 rows), « Combinaisons de touches » its three families, the
Gestures menu its system status row. Action: test `MF_POPUP` first, as
`TrayMenuIsSeparatorAt` does; when a row is missing from a tray and no
renderer warning names it, dump the live tree (the startup-smoke wrapper
exposes `_DriverStartupSmokeInspect`) before reading the builders.

### project-ahk-a-waiting-thread-cannot-outwait-the-one-it-interrupted

A hotkey or a tray click runs as a new thread that interrupts the current one,
and the interrupted thread resumes only when the new one returns. A thread
that needs something the interrupted one holds (the configuration lease during
a write) can therefore never get it by waiting or retrying in place. The
reload shortcut pressed during the start-up write of config.toml (2 360 ms on
a loaded machine) was refused with « another configuration transaction owns
config.toml » and an error window. Action: return and ask again from a
one-shot timer, as `ReloadDeferralQueue` does for a plain reload (bounded, one
queued at a time); never `Sleep` or loop on a lease inside the request. A
request with callbacks or a borrowed bundle is still refused at once.
A tray click meets this far more often than chance suggests: AutoHotkey runs
no timer while a menu is open, so a save that came due meanwhile (the
start-up full save, thirty seconds after a start) begins the moment the menu
closes and the clicked row's command interrupts it. A category toggle was
lost this way with « another configuration transaction is already in
progress » (2026-10-01). Every menu command, native or rescued by the retry,
now goes through `MenuCommandRun`, which waits for `ConfigWriteLeaseBusy()` to
clear on a one-shot timer (bounded, then the command runs and reports its own
refusal). A new dispatch path must go through it too.
A terminal bundle does not always last until exit: a scoped commit
(`ConfigScopeCommitOperations`) or a reload preflight holds one across durable
I/O before it launches a successor or releases, and the tray opens over it
(the private-browsing filter was refused this way on 2026-10-22). The
dispatcher therefore waits on `MenuCommandConfigBusy()`, which also counts an
active bundle while no successor is pending and no recovery barrier is
retained. A late command must not toggle relative to the state it finds: a
check row registers its checkmark predicate and each click records the state
it asked for, so a deferred, retained or replayed toggle that would only
re-apply it is skipped instead of flipping it back.

### project-ahk-reload-sees-the-long-script-path

AutoHotkey 2.0.26 expands an 8.3 script filename before `Reload`, so a successor
that compares its first script argument with the spelling it was launched with
sees a mismatch. Normalize both sides with `GetLongPathNameW` before comparing;
the same short/long split affects `A_Temp` (see
`project-ahk-temp-path-spelling`).

### project-ahk-fileappend-holds-the-transcript

`FileAppend` opens its target exclusively while it writes, so a CI reader that
tails an AHK transcript while the process runs gets ERROR_SHARING_VIOLATION
(32). Read the transcript only after the AHK process has exited.

### project-ahk-readiness-reads-once-per-admission

The driver readiness getter can turn false only while menus rebuild after
initialization. Read it once per admission or delivery decision; reading it
twice lets a rebuild in between produce two different answers for one event.

### project-ahk-same-entry-runs-replace-each-other

Two invocations of the same AHK entry script replace each other (single
instance), and the replaced one still exits 0, so exit 0 is not success.
Serialize same-entry test runs, and never run the startup smoke while the
maintainer's resident driver runs: it is not session-isolated.

## Input, suspension, and menus

### feedback-ahk-suspend-prefix-latch

AHK custom-combination prefix-down state can survive `Suspend`. Clear or avoid
the latch at its owner; synthetic key-up events do not reset internal prefix
state.

### project-suspend-pause-invariant

Native `Suspend` disables hotkeys but not InputHooks, timers, or `OnMessage`.
Every such callback that can type, display UI, record activity, or start network
work must explicitly honor `A_IsSuspended`. A configuration handler (an editor
page, a menu row, a settings writer) must not: a pause stops typing, not
configuration (EDD-1), and one that must wait calls `NotifyPausedRefusal`;
`test_paused_handlers_never_silent.ahk` fails on any other pause reader there.

A private API source receipt commits only in the pause state it was captured
in (`Held["paused"]`), so a view holding one cannot cross a pause: the local
server panel retires its view at the pause (`Pause`) and at the resume
(`ResumeRequested`) and a build prepares the next one. Its accepted sweep
verdicts must survive, so the local server owner's read ports
(`source_current`, `entry_bound`, `entries_bound`, `views_bound`) ignore the
pause fence (`_PausedReadPort`) while `Apply` keeps it; `LocalServersOwner`
splits `_Admitted` (views, receipts, writes) from `_NetworkAdmitted` (sweeps),
and a paused view does not age. Action: a new owner whose cache is bound to a
source receipt reads it through the paused read ports, or its cache dies with
every pause.

### project-a-pause-guard-is-not-a-shutdown-debt

A function that refuses to run under a pause returns the same `false` as one
that ran and found work left. A shutdown gate that calls it must tell the two
apart: the navigation owner's preflight took the paused receipt drain for a
debt and refused every reload or exit asked while paused, then « compensated »
by resuming the native hook the pause had suspended. Under a pause a gate
skips the paused step, keeps the proof that reads state (`CanStop`), and
compensates only the fence it took itself. Every refusal names the condition
that refused: the lifecycle line alone says only which owner did.

The same holds for work a pause defers to the resume: check that something
exists for the paused driver to keep. A reload asked while paused restores the
pause from the successor's first watchdog tick, which lands during the
deferred boot build of the tray root; « no rebuild under a pause » then
refused the first root and left the paused driver without its pause row. The
first root publishes under a pause and the watchdog serves it there
(`_TrayRootFirstPublicationPending`). Since 2026-11-15 every later rebuild
runs under the pause too (EDD-1: a pause stops typing, not configuration), and
the publication re-applies the pause state to the new root. That build then asks owners the pause has suspended: the AI hotkeys
need the native navigation owner, which refuses every plan while paused, so
the first build defers them and `LLM_Menu_OnResume` activates them.

Each gate fixed on this path uncovered the next (shutdown preflight, first
root, AI hotkeys, then the updater's resume step, which required `true` from a
function whose `false` means « nothing retained » and so failed every resume).
The startup smoke's `suspend-marker` fixture is the end-to-end check: it boots
paused, builds the tray root under the pause, lifts the pause and waits for
the deferred hotkeys, and any ERROR line fails it. Before 2026-10-01 it
skipped the build for that fixture, which hid all of the above; extend it
rather than a unit test when a new owner joins the paused boot or the resume.

### project-updater-nonblocking-http

Background HTTP must be asynchronous because a synchronous native call can
freeze the cooperative AHK thread and keyboard handling. User-initiated waits
may remain synchronous when their UI contract is explicit.

### project-ahk-updater-async-ownership

Updater ownership spans construction, dispatch, polling timer, terminal
callback, and epoch. Generation checks only at entry do not reject stale
completions.

### updater-download-suspend-guard

Background downloads are observable work and must not begin or publish UI while
paused. Recheck suspension at dispatch and completion boundaries.

### project-ahk-native-menus-are-square-until-styled

AutoHotkey builds plain `CreatePopupMenu` menus (`MNS_CHECKORBMP`, a `MIM_BACKGROUND` with its default brush, 32-bit
`MIIM_BITMAP` icons); Windows 11 draws such a popup square and light whatever the desktop theme, with or without
owner-drawn rows. `tray/adapters/menu_style.ahk` sets `DWMWA_WINDOW_CORNER_PREFERENCE` and `DWMWA_BORDER_COLOR` on each
`#32768` window from an `EVENT_SYSTEM_MENUPOPUPSTART` hook: a preference set at the window's creation is lost before
the menu shows. Dark menus come from uxtheme ordinals 135 (`SetPreferredAppMode`) and 136 (`FlushMenuThemes`), and an
owner-drawn row then paints with `DarkMode_ImmersiveStart::Menu`. Action: a new menu surface needs no styling of its
own; check its look on Windows 11 in dark mode, which a hosted runner cannot show.

### project-ahk-menu-dispatcher-drop

Raw AHK tray callbacks have historically dropped clicks on this driver. Every
actionable item goes through `RegisterMenuItem` and the menu dispatcher.

### project-ahk-owned-test-menu-tree-teardown

Deleting a test menu's top-level rows detaches its live submenus. Dispatcher
callbacks that capture those submenu/parent objects then survive until AHK exit
teardown, which can end with STATUS_HEAP_CORRUPTION after all assertions pass.
Release the owned descendants while holding their Menu objects, clear their
rows, and prune their registrations before clearing the parent; see
`_CTC_ReleaseMenu`. Preserve foreign detached registrations: the production
dispatcher deliberately uses ownership beyond tray reachability, so clearing
its global maps would hide a different bug.

A release must also retire each emptied menu's own `_MenuDispatchOwnerHandles`
entry, as `_HS_PersonalReleaseMenus` does. A left entry turns stale once the
Menu is freed, and the next prune anywhere (any release, any test) sweeps it,
so a later test that snapshots the dispatcher maps sees foreign entries vanish
only when run after the leaker. Many tests still `Rendered.Delete()` without
pruning; a test that asserts exact foreign preservation therefore settles dead
bookkeeping first (`MenuDispatcher_PruneMenu(Menu())`) before its snapshot.
Replay a suspected order with `run_all.ahk --list=<file>`.

### project-clipboard-delayed-rendering-and-image-custody

A clipboard sequence may change while a valid delayed image is materialized:
[GetClipboardSequenceNumber](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getclipboardsequencenumber)
explicitly defers its increment until rendering. Comparing it before and after
`Clipboard.GetImage()` can therefore reject the selected image. Admit the expected
sequence while holding `OpenClipboard`, acquire `GetClipboardData(CF_BITMAP)` and
make the detached `Image.FromHbitmap` copy before `CloseClipboard`. The requester
keeps that lock during `WM_RENDERFORMAT`; the rendering owner must call
`SetClipboardData` without reopening it. Never delete the clipboard's borrowed
HBITMAP. Serialize the detached copy after releasing the lock so later user
copies remain independent. The native region custody fixture includes an actual
hidden-window delayed renderer, a second-process lock probe and a pixel oracle.

Publish `CF_BITMAP` as a device-dependent bitmap (DDB).
[CreateDIBSection](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-createdibsection)
explicitly states: “You cannot paste a DIB section from one application into
another application.” `CB_WriteBitmapFile` must load with `LR_LOADFROMFILE`
alone; adding `LR_CREATEDIBSECTION` produces a process-local bitmap that the
external screenshot worker cannot read or copy. The native fixture checks that
the real publisher's `BITMAP.bmBits` is null, then verifies the red pixel through
the actual second-process worker. Retain the delayed-rendered DDB control.

While holding the admitted clipboard lock, use
[CopyImage](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-copyimage)
with `IMAGE_BITMAP`, zero dimensions and zero flags to detach the valid shared
bitmap into a private DDB. Keep `LR_COPYRETURNORG`, `LR_COPYDELETEORG` and
`LR_CREATEDIBSECTION` absent; delete only that private handle after making the
managed copy.

### project-clipboard-native-open-waits-for-readers

Windows clipboard history (and any clipboard manager) opens the clipboard right
after every change, which is exactly when a screenshot capture or a bitmap
publication's receipt reopen needs it. A single raw `OpenClipboard` then fails
at random; AutoHotkey's own clipboard calls hide this by waiting up to their
one-second ClipboardTimeout. Action: open native locks through
`CB_OpenClipboardWithin`, never a bare `DllCall("User32\OpenClipboard")` that
must succeed. The paste transport's own leases (`CB_IsBusy`, the plain CAS and
its authentication, the restore retry) outwait a reader of another process for
the shorter `CB_PASTE_READER_WAIT_MS`, each lease with its own bound, so a
Critical hotstring caller is not frozen for a second. A window of this process
is refused at once (it is a caller lower on the same stack); a windowless
holder is retried by the CAS and authentication, since some readers open
without a window. In tests, "the lock was released" means no window of this process
holds it; a foreign reader may already hold it again. The region custody suite
reproduces contention with a second-process holder released from the
capture's `contended` probe. `ClipboardAll()` already waits the same one second
(measured: a 600 ms foreign hold succeeds after ~440 ms, a 1.6 s hold fails at
1000 ms), so a failed snapshot means a holder kept the lock for over a second;
log `CB_DescribeClipboardHolder()` (GetOpenClipboardWindow's process, own flag,
data owner) with any such failure rather than retrying longer.

The transient-payload formats (`ExcludeClipboardContentFromMonitorProcessing`,
`CanIncludeInClipboardHistory` and `CanUploadToCloudClipboard` = 0, published
by `_CB_MarkTransientPublication` inside the payload's own lease) keep paste
payloads out of Win+V history and cloud sync, but they do not stop the readers:
measured on 2026-11-22, explorer.exe still opens the clipboard after about half
of the writes either way, and msrdc.exe (the WSLg/RDP bridge) renders every
delayed CF_UNICODETEXT, markers or not. A single application open made 0-140 ms
after a write failed about 1 time in 60-120 in both modes. So neither the markers
nor a delayed-rendering "the target has pasted" receipt (msrdc renders first)
can prove the target's own paste; do not rebuild the restore around either
without new evidence. What the driver can do is not send the chord into a held
lock: every paste chord passes `CB_AwaitPasteReaders` last, then rechecks its
target, and a new paste path must do the same.

### project-selection-capture-judged-by-physical-generation

A_TimeIdlePhysical moves for every physical event, key-ups included, so a
deferred action judged by it cancels itself when the user releases the chord
that started it: GetSelectionAsync compared it against a 20 ms grace and
copy_selected_path (Win+S) silently opened nothing whenever the copy outlasted
the key release. Action: judge "a newer user action" by
`KS_GetPhysicalInputGeneration()` (the dispatcher counts physical key-downs,
mouse-downs and wheels, never releases; its InputHook callback runs before the
hotkey thread, so the initiating key-down is already counted), and send any
synthetic chord such a capture needs through `_TextSenderAtSendLevel`: the Win
broker hotkeys run at #InputLevel 2, and a Ctrl+C sent at that level reaches the
driver's "I1" InputHooks as if typed (the keystats recorded it as "Win+C") and
advances the very generation the capture is judged by.

### project-ahk-sendinput-falls-back-to-sendevent

SendInput removes the script's own keyboard hook only while no other AutoHotkey
keyboard hook runs; with one, it falls back to SendEvent and the driver's own
InputHooks see its keys (AHK `SystemHasAnotherKeybdHook`). A hotkey thread's
SendLevel is its #InputLevel (2 for the tap-holds). Action: driver output that
is not a stand-in for a physical key goes out at SendLevel 0
(`TEXT_SENDER_SEND_LEVEL`), and observers use `I1`; the layout remap output
stays at level 2 because it is the only trace of the key its hotkey suppresses.
Every TextSender emission goes through `_TextSenderAtSendLevel`: the atomic
direct and clipboard outputs once called their primitive directly, so a
prediction accepted by the physical Tab (SC00F, #InputLevel 2) was typed at
level 2 (`test_llm_accept_injects_exact_text.ahk`,
`test-windows-llm-accept-injection.cjs`).

### project-hotstring-output-is-final

A hotstring's output is never read back from the keyboard, and no global
`SendMode("Event")` carries that: `HSE_DispatchMatch` sends one `SendInput`
(erase, text, end character), the engine commits the edit to `HSE_Buffer`
itself, and the prefix watcher and the hook dispatcher (`I1`) ignore SendLevel 0. The mode only governs plain `Send`, `Click` and `MouseMove` (the gestures
hold buttons with `Click`; `SendInput` would remove the mouse hook around
them). Layout output is the opposite case: `SendNewResult` is a `SendEvent` at
the hotkey's level 2 because it stands in for the key the user struck, and the
watcher must see it to complete a typed trigger.
Two hazards. A burst sent at the caller's level cascades: the Space tap-hold
completes a trigger from its #InputLevel 2 thread, and with another AutoHotkey
keyboard hook running `SendInput` falls back to `SendEvent`, so a level-2 burst
re-entered the watcher as typed input and fired A, B, C with an engine buffer
that no longer matched the screen. So every expansion burst goes through
`_TextSenderAtSendLevel` (and the ellipsis and ê dead-key callbacks through
`SendNewResult(..., Atomic := true)`). A thread that sends before its first
`Sleep` also hands its level to the callbacks that run inside the wait: a test
that sets `SendLevel(2)` in the auto-execute thread makes every InputHook
callback inherit it, so type from a timer thread.
Action: keep an expansion at TEXT_SENDER_SEND_LEVEL; never re-feed it.

Chaining nevertheless works, and has for years (`ab` gives `cd`, `cde` gives
`xyz`, so `abe` gives `xyz`; `at★`, `att★`, `attention★` give the sign by
typing the magic key three times). The mechanism is buffer continuity, not the
primitive: `HSE_ApplyExpansion` rewrites `HSE_Buffer` to what the screen now
holds (trigger stripped, replacement and re-emitted end character appended), so
the NEXT typed character is matched against the output plus the keystroke. The
shared Lua engine does the same in `apply_expansion`. A trigger wholly inside an
output fires nothing alone, which is also why no loop exists. Proven on the real
engine with SendEvent and SendInput, from the watcher, the plain path and the
Space tap-hold, on HEAD and on the sources before the level change: the level-0
change did not touch it (`test_chaining.ahk`, `--interactive`). Any
change that stops committing the expansion to the buffer, or that clears it
(`HSE_HardReset`, a wipe after a fire), breaks chaining. The earlier note that
chaining does not exist was wrong: it only looked for a re-feed of the output.
A final entry is the exception (see `project-final-result-leaves-the-matcher`
in `text-input-and-config.md`): its output leaves the buffer.

Layout emulation stays a `SendEvent` on purpose (decided 2026-10-23 with live
numbers): `_RemapEmit` measured mean 2.1 to 2.6 ms and max 5.7 ms per emitted key
over several hundred keystrokes in the maintainer's log (`SetKeyDelay(0)` is set
globally), so `SendInput` could win about 2 ms a key, below what typing can
feel, against real risks: the emit is the only trace of the key its level-2
hotkey suppresses and must reach the watcher in order under Critical,
`{Blind}`/AltGr/Kana modifier semantics are those of the hook path, every
`SendInput` reinstalls AutoHotkey's hook in front of the native owner, and with
another AutoHotkey hook it falls back to `SendEvent` anyway. The terminal paced
burst stays `SendEvent` for `SetKeyDelay` pacing (the live log's `HSE.Dispatch`
is 0.1 to 3.5 ms for GUI expansions, SendInput, and 20 to 64 ms for the paced
terminal and Notepad ones, which is the 20 ms key delay and the native edit, not
the primitive); modifier releases
(`config_io`, `error_net`, `lifecycle`) need the hook path. Expansions, the
ellipsis, the ê dead key, predictions, paste and the texts and chords of
TextSender already use `SendInput`; a lone key of TextSender goes out as a
`SendEvent` (`project-ahk-a-key-struck-during-sendinput-has-no-hotkey`).
`tests/unit/hotstrings/engine/engine/test_output_is_final.ahk` and
`test_chaining.ahk` (`--interactive` adds the real engine and keyboard).
A test of this contract pins `HSE_CascadeMaxArrows := 1`: with the default
three arrows the engine resolves a chain before sending, and the interactive
session's `foo bar final` (2026-11-17) was that cascade, not a level-0 burst
reaching the I1 watcher. A Backspace right after an expansion is the undo
(backspace-undo): it restores the trigger without its end character and leaves
`HSE_Buffer` empty, so a test that wants one character removed must type
something else first.

The SendEvent fallback is not atomic, and the driver made it slow: AutoHotkey
reverts with a key delay of -1 but a press duration of 0 whenever the script's
key delay is not -1 (keyboard_mouse.cpp SendKeys), and the global
`SetKeyDelay(0)` is not. Each key then yielded between its press and its
release, an eight-character burst took 80 to 90 ms beside a second hook
(measured 2026-11-18), and the next word's letters landed inside it (`asa`,
Space, `a` typed `AaSAASA`). `_HSE_SendBurstUnpaced` sends every expansion
burst under `SetKeyDelay(-1, -1)`: 10 to 15 ms. A key struck in those
milliseconds landed inside the burst, so the burst now restarts one InputHook
for its length (`_HSE_BurstCapture`, `I5 L1023 B0`, not visible; building one
per burst stalled 75 to 220 ms about three times in 2,000, a restart at most
9 ms with a median of 0.2 ms, and a restart clears its Input): it holds
the text the user types, and `_HSE_ReleaseBurstCapture` types it after the
burst with SendEvent at `TAPHOLD_ROLL_REPLAY_SEND_LEVEL`, which the I1 watchers
see, no hotkey takes and the capture's I5 lets through. It types while the
capture still runs and stops it only once it holds nothing: stopping first let
a key struck in between reach the window ahead of the held ones (the likely
cause of one « saa » for « asa » seen live on a loaded PC). SendEvent returns only once the script's own hook
has seen every key (a level-1 end key was always processed when it returned),
so nothing struck during the burst is still in flight at the stop.
Probed 2026-11-18 with keys from another process: a newer
non-visible InputHook hides a text key it collects from the older watchers
(neither OnChar nor OnKeyDown), so the replay is the only copy they see. A key
a remap hotkey suppresses reaches no InputHook (only what the hotkey sends
does, as the magic-key capture in `editors.ahk` records), and its thread runs
after the Critical burst anyway. That is AutoHotkey's own order, read in
hook.cpp (v2.0): a key reaches `CollectInput` only from `AllowIt`, once no
hotkey suppressed it, so a capture never holds a key a hotkey takes and the
replay cannot type it twice. Non-text keys are held too (2026-11-20): an
InputHook records no place for a non-text key among its text, so
`HSE_BURST_HELD_NON_TEXT_KEYS` (Backspace, Delete, arrows, Home, End, PgUp,
PgDn) are suppressed end keys of each capture, and `HSE_BURST_CAPTURE_STAGES`
(2) captures are started oldest first: the newest holds the text up to the
first such key and records it with `EndMods`, the next one holds what follows.
The release types each stage's text, then its key with its modifiers, at the
replay level; a key struck once every stage ended still lands inside the burst.
`(burst-holds-struck-keys)` and `(burst-holds-non-text-keys)` model the race,
the fake following CollectInputHook (newest running capture first, an
invisible key hidden from the older ones). Two rejected ways to hold such keys:
the roll block can capture them, but a `-1` timer that ends the hold runs
before their hotkey threads, and a capture whose thread finds the same hotkey
still running is discarded by `#MaxThreadsPerHotkey` (application.cpp
`PerformIsAllowed`), so a key was lost. AutoHotkey does not re-check a
`#HotIf` the hook already evaluated: it passes the variant in the message.
The roll block also stays eligible while a roll tap is typed, and that tap's
thread sends the keys struck meanwhile again after its output
(`asa-space-tap-interleave`). By default Space is not a tap-hold:
`asa-space-fast` completes through the prefix watcher.

### project-ahk-waiting-hotkey-drops-its-next-press

A tap that waits inside its hotkey thread (`OneShotShift`, `StickyModifier`: an
InputHook `Wait`) keeps that hotkey running, and `#MaxThreadsPerHotkey 1`
discards every press of the same key meanwhile, hold included. A second tap of
a one-shot Shift key was lost, so its time limit did not restart as on macOS
and Linux. The HookDispatcher tracker still sees the physical edges:
`TapHoldTrackKeyUpByScancode` restarts the wait (`OneShotShiftRestart`, which
assigns `InputHook.Timeout`; AutoHotkey restarts the timer of a hook in
progress). Raising the thread limit is not the fix: the hold's thread would sit
on top of the waiting one, and the captured letter would come out after the
letters typed under the hold. Action: act on such a press from the tracker,
never from the hotkey.

### project-ahk-hotif-variant-precedence

When several `#HotIf` variants of one hotkey are eligible, AutoHotkey fires the
earliest-created one, so a variant created later at run time through `Hotkey()`
can never win over a static one. The number-row tap keys
(`shortcuts/engine/tap_keys.ahk`) are static and `#Include`d before
`layouts/engine/layout.ahk`, whose digit-row emulation binds the same
scancodes; a `#HotIf` that answers false hands the key to the emulation or the
OS. `tools/test/test-tap-keys-single-source.cjs` pins that order.

### project-capsword-sees-only-what-the-inputhook-sees

CapsWord's auto-off (`shortcuts/engine/capsword_auto_off.ahk`) reads typed
delimiters from the HookDispatcher InputHook, whose `I1` ignores level-0
input: TextSender output, capsword.ahk's own Space/Enter sends and every
tap-hold tap are invisible to it, while the layout emulation (level 2) is
seen. So the Space/Enter hotkeys gate on `CapsWordAutoOffEndsOnNativeKey` in
their `#HotIf` (unchecked, the key stays native and the InputHook sees it) and
`_TapHoldTapEndsCapsWord` asks the same function for the tapped key id.
Action: a new path that types a delimiter at level 0 must ask
`CapsWordAutoOffEndsOnNativeKey` itself; the headless runner stubs
DisableCapsWord, so tests arm through `CapsWordAutoOffArm` with a recorder.

### project-ahk-scan-code-hotkey-shadows-the-key-name

One `SCnnn::` hotkey makes the hook resolve that physical key by its scan code
only (hook.cpp: ChangeHookState sets `sc_takes_precedence`; LowLevelCommon then
looks up Kscm alone and lets the key through when no variant is eligible). A
hotkey named by the virtual key (`Tab::`, `^Tab`, `vk09`) never fires for the
physical key, eligible SC variant or not. The prediction's `Tab::` accept was
dead from the day `remap/tab.ahk` declared SC00F: Tab accepted only inside the
Tab tap-hold, so the neutral configuration (tap-holds off) sent it to the
application. Action: bind a key the driver already binds by scan code through
that scan code, and let variant order decide precedence
(`test_llm_tab_accepts_visible_prediction.ahk`). The registrar resolves named
keys on the VK axis, so a user chord on Tab is exposed to the same shadow.
Any SC hotkey counts, whatever its modifiers or criterion (`^SC02F`, a combo
suffix `SC138 & SC017`), and the AltGr layer declares every character key, so
a hook hotkey named by a character (`~^v`, `$^x`, one under #HotIf or a
nonzero #InputLevel) is dead on every layout: the keystats's paste hotkey
never fired. A plain global `^!+i::` at #InputLevel 0 is a RegisterHotKey
hotkey, matched by the OS on its VK once the hook passes the key, and works.
Action: observe a chord through the HookDispatcher InputHook, which runs after
every hotkey decision (`KL_Clip_OnKeyDown`); an SC variant would compete with
the emulation's and the navigation layer's hotkeys of the key. The
hardening-c guard walks the include graph for each label's context.

### project-ahk-sendinput-puts-its-hook-first

Windows calls the most recently installed low-level keyboard hook first, and
AutoHotkey unhooks and rehooks its keyboard hook around every SendInput
(keyboard_mouse.cpp SendEventArray, `sHooksToRemoveDuringSendInput`; the rehook
calls SetWindowsHookEx again). A hook installed after AutoHotkey's, such as
`ergopti_nav_owner.dll` at boot, therefore runs first only until the driver's
next SendInput (a text or a chord of TextSender, a hotstring). The SendEvent fallback detects only
other AutoHotkey hooks, through their mutex. Action: never let correctness
depend on the order of the AutoHotkey hook and a native hook; give each
decision to one hook outright.

### project-ahk-a-key-struck-during-sendinput-has-no-hotkey

While a SendInput runs AutoHotkey's keyboard hook is out, so a key struck in that
instant reaches the system as itself, whatever hotkey it has. Caps Lock struck again as
its own tap typed Backspace locked the capitals: 5 presses of about 100 given right
after a tap under Wine, and every one struck from a hook that sees the Backspace pass
(`test-ahk-key-struck-in-a-tap.cjs`). One key has nothing to keep together, so
`TextSender_SendKeys` sends it in Event mode; the edges of a held modifier are such keys
too. A chord or a text stays one SendInput: in Event mode a letter struck between the
Ctrl and the key of a chord would become a shortcut. The instant therefore remains while
a chord, an expansion or a paste goes out. Linux keeps the keyboard grabbed for as long
as the daemon runs, and Karabiner on macOS keeps the device: neither lets a key by.

### project-ahk-llm-fixtures-leak-through-reloads-and-clones

Two shapes turned LLM tests red only in a whole-group run. `_LLMRemote_LoadCatalog`
publishes every catalogue global, including empty thinking families and local
identities when a fixture root lacks their files, so a test that reloads it must
use `_RemoteCatalog_SnapshotPublished` and `_RemoteCatalog_RestorePublished`,
which read the published names from the loaders. And `_LLM_Engine.Clone()` is
shallow: `request_plan` is shared with the real engine once any `LLM_Engine_Init`
test has planted it, so a fixture that sends must delete that key from its clone,
or one scenario's send holds the next automatic request behind the rate floor.

### project-llm-ollama-is-only-the-owned-runtime

The Windows engine talks only to the daemon `OllamaManagedBootstrap` started
(`llm_ollama_owned_port`, 11435): `_LLM_Deps_DoCheck_Result` and
`_LLM_Menu_EnableProbe` refuse any listener without a live owner, and the stock
port is refused as an override. That daemon dies with its driver, so the
auto-boot path restarts it silently (`Silent`: no window, no install, no pull),
and a READY flow follows only the AI intent, not the config bytes. Tests of the
real curl paths inject `OwnedFn`; never point them at the stock port.

### project-llm-nav-cycle-is-ahk-owned

The native owner's plan validation (NavPlanIsValid) requires one Up and one
Down cycle route that passes its key on, and changing it means rebuilding
`ergopti_nav_owner.dll` with MSVC. A first fix let the native owner cycle and
swallowed the passed arrow in AutoHotkey; once AutoHotkey's hook ran first
(`project-ahk-sendinput-puts-its-hook-first`), it swallowed every arrow before
any cycle. The `*Up`/`*Down`/`*Left`/`*Right` hotkeys in
`menu_llm/tab_accept.ahk` now cycle (`LLM_TooltipCycleActiveIdx`, whose repaint
republishes the slot to the owner) and consume the chord under
`LLM_Menu_NavCycleChordIsOwned` (#InputLevel 1, exact modifiers, owner routing
a multi-slot record). Left and Right share the chord and step of the Up and
Down routes (`LLM_NAV_CYCLE_KEYS`) and are never native routes; Shift+Tab is
`<+SC00F`/`>+SC00F` there, the most specific SC00F hotkey under that Shift, so
the hook falls back to the Tab key's other owners when its criterion refuses
(hotkey.cpp CriterionFiringIsCertain, the mNextHotkey list). The adapter parks both
native cycle routes on extended scan code zero
(`LLM_NAV_EVENT_OWNER_PARKED_CYCLE_ROUTES`), so no hook order cycles twice or
never (`test_llm_nav_cycle_windows.ahk`, `test-windows-llm-nav-cycle.cjs`).
Action: when the plan shape is next changed, drop the cycle routes from the DLL's
contract together with the parked table.

### project-native-press-ledger-is-the-held-state-ahk-cannot-see

A press the native owner captured, consumed or replayed never moves AutoHotkey's
physical state. `KS_IsHeld` adds exactly those presses (`key_press_ledger.h`,
`ErgoptiNav_QueryKeyPress`), and `KS_PressSequence` gives the press order, 0 when
the ledger did not see the press. Query right Alt by 0x138, never `GetKeySC("RAlt")`:
a layout mapping it to Kana gives that VK no scan code. RawInput is no alternative:
a key a low-level hook swallows raises no `WM_INPUT` (measured with injected input).
Action: a consumer that must treat a replayed edge as physical reads `KS_IsHeld`;
the DLL is published only through `-UpdateTracked` on the pinned toolset
(`docs/tooling/windows-native-dll.md`).

### project-lone-tap-reads-the-key-history

The tap-hold activity tracker reads the HookDispatcher InputHook, which never
sees a key a driver hotkey suppresses nor that hotkey's SendInput output: Caps
Lock held as Ctrl, then the Ergopti « % » zoom, typed Enter within the lone tap
window (issue #115). `TapHoldOwnImmediateModifier`'s default gate,
`TapHoldShouldCancelHeldTap`, therefore also requires `A_PriorKey` (the key
history, which records every key AutoHotkey's hook sees and leaves out the
script's own output) to be the key itself. A SendInput of RAlt leaves the fake
LCtrl untagged, so the history records it after the physical key; under a hold
that includes AltGr it counts as alone unless the native ledger holds a real
LCtrl. A key the native owner consumes before AutoHotkey's hook stays unseen by
both. Action: a release-decided modifier tap goes through this owner; tests
stand in for the history through `_TapHoldPriorKeyRead`
(`issue-115-key-history`).

### project-keyboard-core-failure-is-a-tray-row

A press-ledger owner that cannot start (DLL blocked, export missing, hook
refused) leaves the keyboard working on AutoHotkey's view alone. That was a
log warning only. `KeyboardArbiterEnsureForLedger` now records the failure in
`KS_LedgerFailure`, read from `LLM_NavEventOwner_LastStartFailure`, which a
start invalidated by a pause or a concurrent stop leaves unchanged: `false`
from `EnsureStarted` alone is no failure. The manifest's first top-level row
(`keyboard_core_status`, Windows only) is staged by `_MI_StageKeyboardCoreStatus`
only while a failure holds, with the `health_dot` "unreachable" glyph, and its
click explains it. `_MI_StageTopLevel` counts a builder that staged nothing as
no row, so the separator after it is not drawn. Action: a new tray status
row follows the same shape; the boot starts the owner before the configured
root, and a resume before the pause-state rebuild, so no extra rebuild is due.

### project-native-export-lookup-is-not-for-the-keystroke-path

`_LLM_NavEventOwnerNativeExport` re-proves the whole issued image on every call: about
280 us, against 3.4 us for the native call behind it. Through the ledger this put
that cost in `IsRealAltGrPress`, so in every AltGr `#HotIf`. Action: code reached from
a key press or a criterion takes the address once at the owner's start and passes it,
as the press ledger port does. Measure a new read with a QPC loop inside a booted
isolated driver: the `[HotPath]` lines do not see `#HotIf` criteria.

### project-nav-owner-start-registers-before-its-epoch

`LLM_NavEventOwner_EnsureStarted` publishes a new
`_LLM_NavEventOwnerRuntimeEpoch` only after the native start returned, and the
native start already registered the terminal routes. Anything stamped with the
runtime epoch during that start (the historical terminal rows) therefore holds
the previous epoch, and a strict `EpochCurrent` check withdraws it at the first
terminal hotstring capture. Start moves those rows to the published epoch
through the loader's `publish_start_epoch` request. Action: state created
inside Start that must outlive it joins the published epoch explicitly; test
it through a started owner (`start-epoch-custody`), not a bare refresh.

### project-boot-modal-freezes-auto-execute

A modal dialog (`MsgBox`, `Ui_MsgBox`) opened by a timer while
`_DriverBootPhase != "ready"` interrupts the auto-execute thread, which stays
frozen at whatever line it had reached until the dialog is answered. Boot logs
then point at an innocent stage (once `LLM_NavEventOwner_EnsureStarted`), and a
line sampler only shows idle timers. Action: defer every boot-time modal until
ready (`_ErrorDialog_Present`, `_UserHotstringsOfferRepair`); to find one,
list the probe's `#32770` windows rather than its hot lines.

### project-llm-tap-hold-tab-is-the-users-tab

The recommended AltGr taps Tab (`packages/features/tap-hold/catalog/common/defaults.toml`), and a
tap-hold's tap runs on its key's release, so Tab is never physically down and
the old "physical Tab" policy refused it as synthetic: the Tab was typed over
every prediction. `TapHoldDispatchTap` names the key whose tap it runs
(`TapHoldTapProvenance`), and `_LLM_Accept_BareTabRefusal` accepts that Tab only
while the same tap is still dispatched, bare and in the rendered control.
Action: give a new user-key Tab producer that provenance; never pass one from a
gesture, macro, timer or text send (`test_llm_menu_tab_source_hwnd.ahk`).

### project-llm-automation-accepts

A Tab injected by another process (SendInput) reaches the Tab hotkeys and the
I1 prefix watcher, because AutoHotkey ranks unmarked input at the highest
level, but it is never `GetKeyState("Tab", "P")`; the driver cannot tell it
from its own level-2+ Tabs (remap output, roll replay), so the physical gate
must stay. External tools (the `apps/video/` real capture) accept through the
registered message `Ergopti.LLM.AcceptPrediction.v1` instead, honored by
`LLM_Tooltip_TryAcceptAutomation` only while the bridge is active, with the
chord's focus and held-modifier gates. Injected Ctrl combinations are not
usable either: the LCtrl tap-hold turns them into a tap (Paste). Action: add
any new external trigger as a caller of that primitive, never by relaxing the
Tab policy (`test_llm_tab_accept_policy.ahk`).

### project-ahk-windows-held-win-chords-need-a-scan-variant

A textual Win chord is registered with RegisterHotKey when free. When Windows
holds it (Win+S, Win+E, Win+H) AutoHotkey falls back to its hook, and the hook
reads a key that has any scan-code hotkey from the scan-code table, so `#s` never
fires beside the inert `SC01F` of the layout tables and Windows keeps the chord.
Measured: `#j`, which Windows leaves free, fired; `#s` and `#e` did not; `#SC01F`
did. Keyboard slots therefore bind `KeyboardSlotWinScan`. Action: any other owner
of a Win chord (`Hotkey("#x")`, a frozen `#vkNN`) binds the `#SCnnn` variant and
tests it with a real press on a chord Windows holds.

### project-ahk-ai-off-disarms-ai-keys

A key bound to an `llm_*` action is unarmed while the AI is off, so it stays the
application's and the switch-on needs no reload: `AiActionBlocked`
(`ai/engine/action_gate.ahk`) is asked at each press by `TapHoldTapAction`, whose
blocked answer is the native tap, by `TapKeyShouldFire`,
`ScriptShortcutSlotRunsAction`, `KeyCombinationOwns`/`KeyCombinationFire`,
`GestureDispatch` and `_StarSlotBrokerWinner`. Native keyboard slots cannot ask,
so `KeyboardShortcutsFollowAiSwitch` releases and re-arms their handles at boot and
at the commit of the switch. Readers of what is stored (menu, writer) use
`TapHoldConfiguredTapAction`. Action: a new key-claiming layer asks
`AiActionBlocked`; extend `test_ai_action_gate.ahk`.
The agent's manual actions refuse with the AI off (`_LLM_Agent_ManualRefusal`, notice`n`llm.manual_prediction.disabled`) and the picker greys them from the `ai:on` token of`nthe generated catalogue, with `dialog.action_picker.requires_ai`, read at each open.
The automatic mode is disarmed too: `LLM_Agent_WatchesTyping` and `LLM_Agent_OnTyping`
arm no pause and the triage refuses while the AI is off, and`n`LLM_Agent_OnAiSwitchedOff` retires the pause, the feed and the flow in flight at the`nswitch-off; the first keystroke after the switch-on re-arms it. The agent-only typing`nfeed therefore only runs with the AI on and the prediction bridge stopped.
The menu's `LLM_Menu_TestPrediction` bypasses the engine on purpose: an engine answer is
a tooltip the user could accept into the focused document.

### project-llm-validation-digit-is-the-digit-row-key

The validation chord's native route was resolved by `VkKeyScanExW` of the digit
character, Shift+VK_1 on an AZERTY host, while the recommended digit-row
emulation (`direct_access_digits`) types 1 with the bare key: the chord never
matched and the digit was typed. `_LLM_Menu_NavDigitRowKey` binds digits to
VK_0..VK_9 with exactly the configured modifiers, like the macOS keycodes and
the Linux digit-row codes. The Ctrl+1..9 profile hotkeys still follow the
character. Action: keep the navigation plan layout-independent; a French
fixture must yield the same digit identities as a US one.

### project-ahk-unassigned-slot-leaves-the-key

A hotkey that runs a configurable slot must be ineligible in its `#HotIf`
while the slot holds no action. The script chords took AltGr+Enter anyway and
retyped a bare `{Enter}`, which drops the AltGr the user holds. In a
configuration without an assignment the chord did neither the action nor the
system's AltGr+Enter, and looked dead. Keyboard slots skip registration on
"none", tap keys gate on `TapKeyShouldFire`, and the script chords on
`ScriptShortcutSlotRunsAction` through `ScriptAltGrChordPlan`. Action: gate every
new slot-driven hotkey on its assignment in its criterion, never in its
callback (`test_script_chords_follow_their_slot.ahk`).

### project-ahk-probing-synthetic-input

Tests of injected input must prove provenance and destination, not merely that a
key-shaped event appeared in a hook.

### project-ahk-menu-release-after-terminal-shutdown

The installed app once crashed on File/Exit with `0xC0000374` (heap corruption).
Releasing the tray tree recursively did not fix it; releasing every owned `Menu`
flat, by exact owner, after the terminal shutdown is accepted did. Detached menu
rows (for example the AI menu) must keep their own native `Menu` target rather
than the published global handle, which a rebuild replaces.

## Tap-holds and synthetic modifiers

### project-ahk-computed-hotkey-identities

A hotkey name computed as `"~" . Key` has the same scan-code shadowing risk as
a literal. The registry emulation's reset loop hid five unreachable dead-key
cancel hotkeys from a literal-only source scan. Use physical scan-code identities
for all its cancel/navigation keys, and test the actual registrar boundary against
the shared registry, then drive its captured criterion and callback through a
pending accent. The source guard resolves literal-array/prefix loops only;
arbitrary computed registrations still need behavioral boundary tests.

### project-ahk-modifier-name-hotkey-shadows-scan-code

`RAlt::` (also with `~ * $`, or as `vkA5`) is its own hotkey identity, hooked on
the modifier's standard scan code. When none of its variants is eligible, AHK
does not fall back to the `SC138` variants of the same key, so the Kana-layout
AltGr tap-hold never fired (measured, v2.0.26). `$` and `~` do not form an
identity; `*` does. Action: declare modifier-key hotkeys by scan code only;
`test_modifier_hotkeys_single_identity.ahk` bans the name form, and the shared
registrar refuses a user-configured chord whose key names a modifier
(`HotkeyRegistrarKeyIsModifier`), since even an Off variant keeps the identity.

### project-ahk-a-priorkey-is-a-layout-name

`A_PriorKey` is `GetKeyName` of the recorded vk and sc through the active
layout: never `SCxxx`, `Backspace` rather than `BackSpace`, `^` for the Kana
AltGr, and `==` compares it case-sensitively. Action: guard taps with
`TapHoldPriorKeyIsSelf(KeyId)`, never a literal name.

### project-ahk-send-lifts-modifiers-it-did-not-press

Without `{Blind}`, a Send lifts every modifier held by another source (a
physical key, a `~` pass-through hold) around its key, but keeps the ones this
process pressed with `{X Down}` (measured). A bare tap output therefore dropped
a held Shift while CapsLock held as Ctrl survived. Action: send keystroke taps
through `TapHoldEmitKeyTap`, which adds `{Blind}` only when a modifier is down,
so the bare `{BackSpace}` the hotstring buffer matches is unchanged. Keep
`{Blind}` out of the shared gesture callbacks: gestures and shortcut slots fire
them while their own carrier modifier is held.

### project-ahk-hotkey-without-wildcard-ignores-held-modifiers

A hotkey without `*` does not fire while any extra modifier is logically down,
the script's own level-0 synthetic holds included (measured); the key then
performs its native function and the tap and hold are lost. Action: every
tap-hold variant on CapsLock and the modifier keys carries `*`
(`test_tap_hold_hotkeys_admit_held_modifiers.ahk`). Tab, Space, Enter, Escape,
Backspace and Delete stay the key itself under a held modifier on every driver
(Linux `NATIVE_UNDER_MODIFIER`, the macOS rules); none of their tap-hold
variants carries `*`. Their own auto-repeat then arrives under the modifier the
hold owns, matches no variant and reaches the application as that chord
(measured: Enter held as Ctrl typed Ctrl+Enter). Each owner claims its
suppressed press (`TapHoldPressIsOwned`; never a `~` pass-through press, whose
release a swallowed repeat would suppress), and every tap-hold key has a `*`
swallower gated on that claim. AHK falls back to it even when the exact hotkey
has no eligible variant, and it beats the layer's mapping of the same key only
because `nav_layer.ahk` is included last (first eligible variant wins).
A hotkey whose modifiers match exactly beats the wildcard, though: Space held
as Shift repeated the layout emulation's `+SC039` and typed « ------ », and
under a layer hold the bare repeat fell to the emulation's bare `SC039`. The
six keys therefore declare, under the same claim, the bare key and all fifteen
chords of `^ ! + #` as static labels: a static variant is created before every
`Hotkey()` one and fires first while its criterion holds (measured with F20).
Action: a module that registers an exact hotkey on a tap-hold key's scan code
needs no gate of its own, but a new native tap-hold key needs the sixteen
labels; `test_tap_hold_owned_repeat_identities.ahk` holds both.

### project-ahk-wildcard-blind-reads-modifiers-late

The hook picks a hotkey variant with the modifiers held at key-down, but a
`{Blind}` send in that variant's thread takes the modifiers held when it runs,
which can be several milliseconds later behind another hotkey thread (the
left Ctrl tap-hold's). A keyboard macro's Ctrl+V (Ctrl down, V down and up,
Ctrl up within a few ms) under a held Shift fell to the emulation's `*` variant
and typed « V »: by then the Ctrl was up. Action: a chord whose output must
keep a modifier is its own exact variant sending that modifier explicitly
(`LAYOUT_REMAP_CHORD_PREFIXES`, as the registry emulation's
`KLE_SHORTCUT_PREFIXES`); never rely on `{Blind}` to carry a short-lived
modifier (`macro-ctrl-shift-v`).

### project-ahk-synthetic-hold-starts-with-its-thread

A key held as another modifier (Caps Lock as Ctrl, left Ctrl as Alt) is
suppressed by the hook, and its thread presses the modifier. AutoHotkey runs
that thread when the main thread is free, never from the hook, so a key that
passes natively before it runs finds no modifier: a firmware macro that
presses the hold and V at once types « v ». A person leaves more time than
that. Left Ctrl held as Ctrl, its default, has no such gap: `~*$SC01D` lets
the physical edge through (`clipboard-history-lctrl-passthrough`). No script
closes the gap for the others, since only the hook could press the modifier
in time. Action: keep the native edge whenever the hold is the key itself,
and do not look for a repair of the rest in the driver.

### project-ahk-synthetic-hold-leaves-the-users-key

Windows keeps one down bit per key, so a synthetic hold's Up also lifts the
same key the user holds. A key logically and physically down before the first
owner presses it was delivered, and so will its release be; a press a hotkey
suppressed is physically down but logically up, and its Up is swallowed.
Action: the last owner skips the Up only for a key snapshotted as delivered at
acquire and still physically down (`_TH_SyntheticUserHeldKeys`); never skip on
the physical state alone, or a suppressed own press stays stuck down.

### project-ahk-lone-alt-win-release-needs-a-mask

Releasing a synthetic Alt or Win that no key followed puts classic windows in
menu mode or opens Start, and the next tap output lands there. Action: send
`TextSendMenuMask` (`{Blind}{vkff}`, the driver's `A_MenuMaskKey`) before the
release, as `_TapHoldReleaseOwnedModifier` does; Linux masks with KEY_F24.

### project-ahk-kana-altgr-is-sc138-not-ralt

On Kana-style layouts VK_RMENU has no scan code: a synthetic RAlt is a plain Alt
that enters menu mode, and the AltGr key is SC138 on another virtual key
(VK_OEM_8 on Ergopti). Action: identify AltGr through `KS_AltGrKeyName()`
(GetKeyState, KeyWait, hotkeys, the synthetic ledger), never a literal `RAlt`,
but send it by `KS_AltGrSendKey()` (`{Blind}{vkDF Down}`, as `TextPressKey`
does): Send reads a bare `SC138` as the right Alt modifier while it injects
VK_OEM_8, then presses the "missing" right Alt at the end of a SendInput and
leaves a plain Alt stuck (keyboard_mouse.cpp KeyToModifiersLR). The hook never
counts VK_OEM_8 as a modifier either, so tap-hold hotkeys without `*` still
match under it (`TapHoldKanaAltGrHeld` gates them), and a non-blind Send never
lifts it, so it modifies every character sent while it is down: send such
output through `TapHoldSendWithKeyUp` (hotstrings through
`_HSE_SendWithAltGrUp`), which lifts a held key and gives it back to whoever
held it; a raw `{SC138 Up}` ends a hold for good. A cleanup of a latched SC138
(the script AltGr chords) releases it through `TapHoldReleaseUnlessOwned`, and
only once the user has let go of it.

### project-ahk-altgr-family-follows-the-foreground-layout

The AltGr family (`_ALTGR_KANA_FIXUP`, `_ALTGR_LAYOUT_PROBE`) is not a boot
constant: with Windows' per-window input methods it follows the foreground
window's layout without a reload (`keyboard/engine/keys/altgr_family.ahk`: a foreground
WinEvent hook plus the one-second layout poll, one probe per HKL, held back
while `AltGrFamilyIsBusy`). Action: read the family through its readers at
the moment of use; a hotkey whose existence depends on the family is
registered unconditionally with the family in its live criterion
(`ScriptAltGrKanaChordIsLive`), never inside an `if` on the family
(`test_altgr_family_follows_layout.ahk` scans every registration). The
digit-row swap follows the same way, per press on the foreground layout
(`DigitRowIsSwapped`, `test_layout_digit_row_probe.ahk`). No key is
remapped to the magic key since 2026-11-22, so no OS-layout switch reloads the
driver for it.

### project-number-row-hotkeys-replay-headless

The number-row hotkeys of `layouts/engine/layout.ahk` register at load, so
neither runner includes that file; their handlers live in
`layout/number_row_send.ahk` and emit through `NumberRowSendEvent`, which a
harness's `_SendHook` records. `tests/e2e/test_e2e_number_row.ahk` replays
them on the machine's real layouts (AZERTY, US QWERTY, every installed one)
through the hotkeys' own criteria, pinned to the `#HotIf` lines. Action: a
new number-row handler goes in that module and its criterion carries
`!TapHoldKanaAltGrHeld()` (a Kana AltGr is no AutoHotkey modifier, so an
unguarded hotkey replaces the layout's AltGr level); pass
`NumberRowForegroundLayout` as `ForegroundFn` to the swap helpers in tests,
never let them read the real foreground window.

### project-ahk-altgr-family-setting-defaults-to-the-probe

`script.alt_gr_is_kana_remap` is a setting (`family = "setting"`,
default `"auto"`), not an activation. The neutral-configuration pass gave it
the neutral `false`, which is a forced override: every configuration that did
not name it took the standard family, the probe never decided, and on a
Kana-style layout `KS_LayoutHasAltGr()` was false, so the script chords were
dead while their menu showed them on (2026-09-30 to 2026-10-01). The tests
missed it because `_AGD_Init` substituted `"auto"` for « no override ».
Action: a setting that selects a detection mode keeps its detecting value in
an empty configuration; test the absent case with `ManifestDefaultFor`, never
a literal. When an AltGr feature is dead, read the boot `AltGrDetect` line
first: `source=override` against the layout's own verdict is now a WARNING.

### project-ahk-prefix-arms-before-physical-state

AutoHotkey decides whether a custom-combination prefix is armed while it
handles the prefix's own press (`PrefixHasEnabledSuffixes` evaluates the
suffixes' #HotIf), before it has recorded a modifier's physical state, and it
postpones a standalone variant without `~` of an armed, suppressed prefix to the
release (hook.cpp Case #1). A combination gated on its prefix's own physical
state never arms on a press, and a tap-hold on a prefix key fires on release.
Action: never gate arming on the prefix's own state; the always-eligible
`~SC138 & ~F24` anchor arms SC138 on every press and makes its standalone
hotkeys fire on the press, and every `SC01D &` combination carries `~` on the
prefix (`test_altgr_prefix_arms_on_press.ahk`, `test_altgr_takes_its_lctrl.ahk`).
That `~` never decided suppression: AHK reads SC138 as the RAlt modifier on
every layout and lets a modifier prefix's press through when no variant fires
(hook.cpp Case #1, `this_key.as_modifiersLR`), which is what keeps the
first-run wizard's AltGr native.
The anchor arms SC138 on QWERTY too, where it is a plain right Alt, so every
"SC138 & X" is reachable from a first-press RAlt+X there: a chord that must not
fire as an Alt chord (the script quit, reload and pause) also requires
`KS_LayoutHasAltGr()` (`ScriptAltGrChordIsLive`).

The anchor's arming authority is independent of a suffix's eligibility:
`IsRealAltGrPress` must query physical `SC138` on Kana, and physical `RAlt`
otherwise. A Kana family flag alone leaves suffixes eligible after release
when AHK retains a prefix latch. Rejecting in the output callback is too late
to preserve the captured native key. Keep the anchor unconditional when changing
the suffix gate; its first-press contract and the pressed/released native-query
cases guard these two separate hook decisions. Query through `KS_IsDown`,
which owns physical mode, rather than adding platform calls to the module.
Fixtures evaluating captured criteria must model the held key through
`_ALTGR_PHYSICAL_STATE_QUERY` and restore it in `finally`; the Kana family
alone never provides physical authority.

### project-ahk-altgr-fake-lctrl

On an AltGr layout every AltGr press is a fake LCtrl (scan code 0x21D, read as
SC01D and recorded as physical) then RAlt. Suppressing that RAlt in a hotkey
makes AHK send a blocked RAlt-up, which Windows answers with the fake LCtrl-up:
the SC01D prefix is cleared and every "SC138 & X" is dead for the hold. Action:
AltGr held as AltGr passes through (`altgr_criteria.ahk`), and so does a
combination that holds AltGr (Shift+AltGr...) on such a layout, its owner
pressing only the other members; a left_ctrl hold
that took the fake LCtrl is handed back when the RAlt arrives
(`TapHoldAltGrTakesItsLCtrl`); "LCtrl physically held" means
`TapHoldUserLCtrlHeld()`, which asks the native ledger's real flag under AltGr
(no owner: AltGr's). Only `KS_AltGrAddsFakeLCtrl()` layouts (not Kana,
and the boot probe found an AltGr level) have the fake LCtrl: on QWERTY and
Kana a physical LCtrl held with RAlt or SC138 is the user's Ctrl, so never read
"RAlt down" as "the Ctrl is AltGr's" without that predicate. Where right Alt
is a plain Alt (`!KS_LayoutHasAltGr()`), a physical RAlt held as itself is the
Alt the application receives (`KL_Watchers_DetectShortcut`). AHK keeps a modifier the driver pressed with
`{X Down}` around later non-blind Sends, so a tap-hold's synthetic AltGr is
lifted around output on every layout (`TapHoldSendWithOwnedKeyUp`).
The fake LCtrl of the driver's own synthetic RAlt is not the script's: AHK
tags it only for a keybd_event Send (keyboard_mouse.cpp `hookable_altgr`
requires `!put_event_into_array`), so after a SendInput it reaches every hook
as a foreign, injected LCtrl that no ledger owns. Issue #109 (LAlt tapped as
Backspace, held as AltGr) typed Ctrl+Backspace and left Ctrl down until a
restart. Action: every release of a synthetic AltGr, owner or lifecycle,
ends with `_TH_ReleaseStrayAltGrLCtrl`, which lifts an LCtrl nobody owns
(`test_altgr_hold_leaves_no_lctrl.ahk`).

### project-ahk-an-undecided-key-is-decided-by-the-thread-that-interrupts-it

A tap-hold owner waiting in KeyWait is interrupted by the hotkey thread of
the next key and cannot resume before that thread returns, so a decision
that depends on the next key (a typing key rolled over it is a tap, a key
let go under it is its hold) is taken in the interrupting thread, from the
physical key states (`TapHoldRollOtherKey`), and read by the owner when it
resumes. The next key must be a hotkey for that: `tap_hold_roll_keys.ahk`
declares every text key, static, under `#HotIf TapHoldRollUndecided()`,
bare, `*`, `+`, `^` and `^+` (an exact chord beats the wildcard, and the
emulation's Shift layer and Ctrl chords are exact), included before every key
file so it is the earliest-created variant. A queued key carries the
modifiers its hotkey's name requires (`TapHoldRollHotkeyModifiers`), not only
those still down when its thread runs. The waiting key is then sent again by scan code
with SendEvent at SendLevel 4, above every hotkey of the driver (the
emulation's Alt chords are at 3), as press and release: the hook
suppresses the release of a key whose press a hotkey suppressed. Never add
the arrows or another key the driver binds by name to that block
(`project-ahk-scan-code-hotkey-shadows-the-key-name`), nor a modifier key.
The test suites include `tap_hold_roll.ahk` (logic) and not the block, so
they hook no keyboard. Physical key state is not moved by injected events:
this path has no synthetic end-to-end test, only its logic driven through
ports in the order AutoHotkey runs the threads.

### project-ahk-worker-processes-inherit-driver-identity

AHK creates the tray icon, the main window and every load-time hotkey before a
script's first statement, so a worker re-running the entry looked like a second
driver and armed a second keyboard hook. Action: keep `#NoTrayIcon` at the
entry and reveal the icon on the driver path only; a worker suspends and
retitles itself first (`WinSetTitle` on the pure `A_ScriptHwnd` reaches the
hidden window without a DllCall).

### project-ahk-enabled-criterion-on-a-mouse-key-blocks-the-hook

AutoHotkey's hook thread evaluates an enabled `#HotIf`/`HotIf` variant's
criterion on the script thread and waits for the answer (up to
`#HotIfTimeout`) before it passes the event on. On a mouse key that is every
wheel notch and click, in every application: the navigation layer's
`*WheelUp`/`*WheelDown` rows made scrolling lag whenever the script thread was
busy (tester on 1.1.5; measured with a timing `WH_MOUSE_LL` installed after
the driver: p90 0.2 ms without the variant, 7 ms and spikes to 65 ms with it).
A disabled variant costs nothing, and a global `~*` variant never waits.
Action: a mouse hotkey under a criterion is registered Off and turned On only
while its state holds (`NavLayerSyncPointerRows`); measure a mouse-path change
with a hook installed after the driver that times `CallNextHookEx`. The same
holds for typing keys: the key-combination pair hotkeys sat enabled on Space,
Tab, Enter and Backspace for pairs that end on LAlt and CapsLock, and are now
switched per key by `KeyCombinationSyncHotkeys` (a static `#HotIf` variant is
selected with `HotIf` and its exact criterion text).

### project-ahk-altgr-ralt-needs-sendevent-on-fake-lctrl-layouts

On a layout whose AltGr adds a fake LCtrl (AZERTY, bépo), AutoHotkey owns that
LCtrl only when the RAlt goes out through `keybd_event` (SendEvent). From a
SendInput array it reaches the hook as someone else's Ctrl, and AutoHotkey
presses it again after its next Sends: LAlt held as AltGr then tapped typed
Ctrl+Backspace and left Ctrl down (1.1.5). The fake LCtrl's Up also arrives
just before the RAlt Up, which the tap-hold tracker read as another key during
AltGr. The Kana Ergopti layout adds no LCtrl, so it never shows there.
Action: reproduce AltGr bugs with `ActivateKeyboardLayout` on `0000040C` and a
timing `WH_KEYBOARD_LL` probe installed after the driver; the RAlt edges go
through `_TextSenderSustainedViaEvent`.

### project-ahk-injected-keys-are-never-physical

AutoHotkey counts any event with `LLKHF_INJECTED` as artificial
(hook.cpp `KeybdEventIsPhysical`), so a key another process sends with
SendInput never moves `GetKeyState(..., "P")` or `KeyWait`, and the native
ledger ignores it too. Both escapes fail (measured 2026-12-14): a
`KEY_PHYS_IGNORE` event is physical but ignored by every hotkey, and a later
`WH_KEYBOARD_LL` that clears the flag edits only its own copy of the
`KBDLLHOOKSTRUCT`. Action: test a layout-dependent owner as the layout
matrix does (`tests/unit/layout_matrix/`): the press through the owner's
ports, everything after it real (activated layout on a private foreground
Edit, real SendInput/SendEvent, AutoHotkey's hook, the OS keyboard state).
A remapper's key (PowerToys turning the Copilot key, Win+Shift+F23, into
Ctrl) is such a key: `KeyWait` answered at once, so a tap-hold measured a
0 ms press and dropped its tap while the passed-through hold worked. The
system's `GetAsyncKeyState` does hold it, and AutoHotkey's logical state
does too here (it read up inside a `~` hotkey thread in one probe), so it
cannot tell such a press from the driver's own hold. Action: release waits go
through `KS_WaitReleased`, which polls the system state only for a key
`KS_ForeignPressHeld` names (not physical, held by Windows, held by no
`_TH_SyntheticHeldKeys` entry). A press the driver suppresses never reaches
Windows, so a remapper's key on a suppressing variant still cannot be timed.

### project-copilot-key-is-a-firmware-chord

The Copilot key has no scan code of its own. Its firmware sends LWin
(SC15B), LShift (SC02A), then F23 (SC06E), about 1 ms apart, so the
low-level hook (the lowest level a user-mode program reads, AutoHotkey's
included) only ever sees those three keys; no AutoHotkey version gives it
another identity. Most keyboards hold F23 until the key is let go, then
release F23, LShift and LWin; some (reported on Dell laptops) send the
whole chord, releases included, at the press. Windows' « Customize Copilot
key » setting picks the app it opens, not what it sends; Microsoft's later
setting can make it Right Ctrl or the Menu key instead. Linux reads it the
same way: since kernel 6.14 atkbd maps scancode 0x6e to KEY_F23, after
leftmeta and leftshift. Sources (2026-12-21): github.com/dwedit/NoCopilotKey,
github.com/estereotipau/copilot-key-fix (`$*SC06E up`),
github.com/A-4-Atom/CopilotKeyRemap (`KeyWait("F23")`), Microsoft Learn
« Copilot key state » (press-and-hold states), Microsoft support
« Understand updates to the Copilot key », lemmy.world/comment/22014010
(the Dell case), the keyd guide. The AutoHotkey forum threads (t=134667,
t=133239, t=139806) answer 403 to automated clients and were not read.
Action: `keys/copilot/copilot.ahk` binds `*SC06E` only while LWin and LShift are
physically down, releases both logically behind the menu mask before the
action (`CopilotSwallowChord`), reads the hold from F23's release, and
logs a press under `tap_hold.copilot_instant_release_ms` once as a
WARNING: on such keyboards only the tap works. The Linux engine resolves
single evdev keys, so it has no Copilot row yet, only its reason row. To
see what a key sends, the Debug menu's « Historique des touches » opens
AutoHotkey's KeyHistory (vk, sc, up/down, elapsed).

### project-ahk-hotkey-variant-precedence

When several `HotIf` variants of one hotkey are eligible, AutoHotkey v2 fires the
one created EARLIEST, and the criterion-less (global) variant always loses
(`lib/Hotkey.htm` of the shipped help). Static `::` hotkeys are created at load,
before any `Hotkey()` call. A layer that must own keys another layer also binds
registers first: the registry layout emulation registers at boot, before
`layouts/engine/layout.ahk`. The AltGr comment in `layout.ahk` that says the
most recently defined variant wins is wrong; do not reason from it.

### project-ergopti-tables-come-from-the-keylayout

The Ergopti emulation has no hand-written character table: `layout_ergopti.ahk`
reads the shipped `packages/layout/layouts/catalog/common` Ergopti `.keylayout` files at boot
and every layer table is derived from that data. To change what a key types,
change the `.keylayout` (through its macOS bundle), never AHK source.
Windows-only behavior lives in the overlays and the two deviation tables of
that module; `tests/fixtures/ergopti_emulation_golden.json` freezes what the
emulation typed when the hand-written tables were retired, so an intended change
to Windows output updates that file in the same commit, and a deviation the
`.keylayout` catches up with must be deleted (a test fails while it lingers).
The compiled driver needs the registry folder in its bundle (the `required`
list of `tools/build/windows_bundle_manifest.json`), or boot fails.

## Files, configuration, and UI hosts

### project-windows-bundle-ships-only-the-manifest

The compiled exe reads its data from the zip that
`tools/build/windows_bundle_manifest.json` declares, while a source run reads the
checkout: a file an exclude group drops breaks only the shipped exe, and first
launch extracts every entry with Expand-Archive, so each shipped file costs
startup time. `test-windows-bundle-manifest.cjs` proves that every AutoHotkey
literal file name, root-anchored concatenation (`_SharedDir . "\x"`, runtime
parts as patterns), listed directory, page src/href closure and data-file path
ships. It cannot see a path assembled from data it does not model, such as a
helper joining folder names read from JSON. Action: before a new Windows read
of a file under an excluded group (`common/core`, `common/modules/**/*.js`,
`common/tray/data`, documentation, test vectors), move it out of the exclusion;
build such paths from a literal the gate can see.

### project-ahk-unreadable-config-persists-defaults

An unreadable config is not an empty config. Propagate read failure and suppress
saves; otherwise defaults can overwrite a temporarily locked user file.

### project-ahk-strict-toml-validation-needs-a-legacy-migration

Strict manifest literal validation without a migration path for the writer's
own legacy spellings bricks the installed base: every legacy key is skipped
AND the rejected-override latch then blocks all later saves, including the
toggle that would have canonicalized the file. Accept exact legacy spellings
with user intent, count them as migrated (never as rejected), and let the next
typed save canonicalize them. The 2026-09 legacy 0/1 boolean migration in
ApplyConfigToml is the reference case.

### project-ahk-a-features-group-can-hold-its-own-switch

`Features["hotstrings"]["dynamic"]` holds the dynamic families as Maps and, since
the shared master `hotstrings.dynamic.enabled` reached Windows, a scalar
`enabled` beside them. Three readers treated "a Map carrying `enabled`" as a
leaf feature: `_FeatureLocateParts` (it located `hotstrings.dynamic.date` as the
group itself), `_MG_DisableFeatureNode` (it zeroed the switch and returned, so
the Hotstrings master left every family on) and the dynamic gate in
`ApplyMasterGatesToFeatures`. They now walk on into a member when the next path
segment is a nested Map. Action: a new group switch beside nested features
needs the same rule in any reader that stops at `enabled`. Windows has no
`category_enabled.dynamichotstrings`: the retired spelling was renamed by the
v12 to v13 config step (squashed since; 1.0.9 runs it), which also wrote the
master on for a configuration without one so live families stayed live (its
neutral default is off).

### project-windows-at-rest-store-is-data-sql

Windows persists metrics in `data.sql`; `db.sqlite` is a rebuilt cache, not the
authoritative at-rest store.

### project-metrics-projection-is-restored-not-rebuilt

Every metrics projection runs in a disposable worker, so the reader cache is
cold unless the previous worker's image is restored from
`<metrics>/cache/reader.sqlite`. A full rebuild is O(all history) — 16 min on an
815 MB store, dominated by walking every raw event through the stateful walker —
so it must stay the fallback, never the normal path. Only the worker may write
the image: the resident driver's handle carries live-walker deltas that
`data.sql` alone cannot reproduce. A refresh clears and replays whole affected
app-days rather than folding in just the tail, because the persisted image does
not carry the walker's cross-event context; the cost of that choice is that
n-grams no longer chain across a day boundary. A worker scopes the replay to the
(device, day, app) the tail inserted into or deleted from, recorded by TEMP
triggers during the apply (`KLR_ReplayScopeBegin`): the n-gram context is keyed
by app, bursts, sessions and errors by app and day, and every row the logical
and window sweeps write carries the event's app. The system sweep writes per-day
rows without an app (`agg_system_day`), so a tail touching `events_system`, or
an event with no app, replays that device's whole day. Replaying less than an
app-day would need the walker's state at the consumed boundary persisted and a
flush that merges instead of replacing its JSON columns, and appended rows can
carry ids below the consumed ones, so the logical order would differ from a
cold build's; keep the app-day as the unit. Action: a new walker table keyed
without app, or a sweep that writes another app's rows, belongs in
`KLRReplayTables.WHOLE_DAY` and must widen the scope to the whole day.

A worker refreshing the shared read-only image writes through a copy-on-write
overlay of the file it validated (`SQLite_OpenCopyOnWrite`: a `PAGE_WRITECOPY`
view and a committed growth area in one placeholder range, served by
`sqlite3_deserialize`), never a copy of the whole image (6 to 20 s on 1.1 GB).
The file is never written, so readers never see a partial state and closing the
overlay undoes a failure; the save may replace the file while the overlay still
maps it. Past `WORKER_OVERLAY_SLACK_BYTES` SQLite reports SQLITE_FULL and the
refresh fails without publishing. macOS and Linux read `db.sqlite` read only and
have no worker image to copy, so they have no such step. JSON distributions must accumulate across
flushes even during cold replay: cold/warm equality alone can compare two equally
truncated distributions, so pin conservation across batch boundaries as well.

When the cold build is unavoidable on a store above 32 MB, a worker rebuilds
newest day first (`keystats_reader_rebuild.ahk`): it reads ledgers backward
from `-- === ingest batch` boundaries, keeps first-copy-wins for reused keys
with temporary BEFORE INSERT triggers, and rolls up a day once every batch
ingested on or after it has run. Rounds use the warm-refresh date-scoped
rollups, so the result has warm semantics (no n-gram chain across rounds).
Progress, partial snapshots (`<prefetch>.partial`) and a once-a-minute
checkpoint (`cache/rebuild.sqlite`) let the page show recent days within
seconds and let a worker killed by a driver reload resume. A leftover
main-schema payload table is dropped from a private copy (upgrade), never a
reason to rebuild.

A worker's writable candidate (cold build, refresh of the file-backed image,
upgrade copy, newest-first rebuild) is SQLite's private on-disk database with
a bounded page cache (`KLR_OpenCandidate`, `WORKER_PAGE_CACHE_KIB`), never
`:memory:`: there the whole image was the worker's memory (280 MB for a
234 MB image built from a 20 MB synthetic ledger, about 1 GB live).
`test_klr_worker_memory_bound.ahk` bounds SQLite's high-water mark on every
one of those paths. `temp_store=MEMORY` also keeps statement journals in
memory: one statement writing many rows under the newest-first build's
first-wins triggers journaled them all (63 MB for a 57 MB image), where the
ledger's one INSERT per row stays at the bound. Action: keep ledger writers at
one row per statement, and give memory fixtures that shape.

Clear ordered typing events belong only to the reader's MEMORY-only TEMP table,
which main-database backup excludes. Cache format 4 persists per-event numeric
character counts instead; SQL rollups can reuse them without decrypting old
history. A worker populates clear payloads only for replay dates, while a resident
delta needs counts for missing event identities. Older cache formats are closed
and discarded before rebuilding. Never fix a plaintext cache by writing clear
pages to a stage and deleting them afterward: failed stages would still expose
the payload. The native cache-encryption tests cover the saved file, warm scope,
obsolete-image rejection, and failed publication recovery.

### project-metrics-reserved-order-is-not-append-order

`KL_AllocEventId` and `KL_AssignStableEventId` preserve reserved screen order for
typing, accepted output and shortcuts. Wall-clock correction may move timestamps
backward; changing logical replay or latest category selection to timestamp
order breaks that contract. `test_keystats_llm_accepted_metrics.ahk` covers
cross-boundary input order; `test_klr_category_order.ahk` covers category retention
through cold replay and resident SQL refresh. This does not make IDs a journal
offset: delayed or imported tail rows can have IDs below the stored maximum.
Discover affected days from consumed tail SQL, never `id > max(id)`.

### project-file-write-buffer-is-not-an-os-receipt

AHK v2.0.26 buffers small `File.Write` **and `RawWrite`** calls. Their byte
counts can mean buffered acceptance, not an OS write; `Close` and `.Handle`
discard the subsequent buffer-flush failure. A successful native
`FlushFileBuffers(File.Handle)` can therefore bless an empty file. Use checked
`WriteFile` on the same freshly opened handle before any buffered writes, and
check both its Boolean result and byte count. Reject a non-UTF-8 effective file
encoding before native UTF-8 append: opening with `UTF-8-RAW` still detects an
existing UTF-16 BOM. Keep low-level writers logger-free. A shared `LockFileEx`
lock on a second real handle reproduces the false receipt without disk exhaustion
or a fake File object; pair it with unlocked multibyte controls. See vendor
`TextIO.cpp` (`TextStream::Write`) and `TextIO.h` (`FlushWriteBuffer`, `Handle`).

### project-ahk-child-inherits-every-inheritable-handle

`CreateProcessW` with `bInheritHandles` copies every inheritable handle the
driver holds at that instant, not just the STARTUPINFO streams. An AHK thread
can also be interrupted between lines: the interpreter checks its queue every
5 ms (`LONG_OPERATION_UPDATE`, v2.0.26 `defines.h`). A timer that started a
second task while the first task's capture handle was still open handed that
capture to an unrelated child. Symptom (2026-09-30, opening the versions
window): `tree-owned task N output deletion failed: (32)` after the whole job
had exited, because the leaked copy did not share delete access. Action: a
launch lists its streams in `PROC_THREAD_ATTRIBUTE_HANDLE_LIST` and keeps them
inside Critical (`_SR_TreeCreateSuspended`). Any other inheriting launch does
the same or is audited in `tools/test/test-windows-child-handle-inheritance.cjs`.
A scanner can also hold a file its writer has just closed after job accounting
reached zero, so capture removal retries a sharing refusal for
`SR_CAPTURE_LOCK_BUDGET_MS`, then warns once and leaves the folder to the next
process's sweep; it never logs an ERROR for it.

### project-webview2-bridge-gotchas

WebView2 hosts must retain message subscriptions, wait for navigation readiness,
serialize bridge payloads with the shared adapter, reject stale generations,
and release native handlers on teardown. A page loading is not proof that its
bridge is alive.

### project-webview-windows-refuse-never-substitute

A WebView window has no native form (maintainer decision 2026-11-21). It calls
`WebView_RequireAvailable(Surface)` before building any Gui and
`WebView_RefuseUnavailable(Surface, Reason)` when the controller cannot be
created, both in `core/ui/engine/webview/availability.ahk`; `WebViewHost.TryOpen`
and `_Build` already do. Each host file `#Include`s that owner itself, so a
private test child that includes the host by symbol gets the genuine admission
beside its fake `WebView2` class and loader marker. The unit suite never loads
the vendored binding: every WebView entry reached by a test refuses, and the
suite's `MsgBox` and `InputBox` stubs (`tests/test_framework.ahk`) keep that off
the desktop. Before this, each refusal path was a native fallback window that
appeared during agents' runs. `test_no_native_webview_fallback.ahk` refuses a
retired fallback symbol and a host that creates a controller without the
shared admission. Action: a new WebView window follows the same two calls and
gets a refusal test with WebView2 absent; never add a native substitute. Two
surfaces must not lose their content to a refusal: the error window keeps the
error in a modal box naming the errors file (`_ErrorDialog_AnnounceWithoutWindow`),
and the diagnostics write their report to an HTML file opened in the browser
(`HealthCheck_DeliverWithoutWindow`, through `_HC_WindowlessEffects` in tests,
so the suite neither writes a file nor starts a browser).

### project-webview2-fill-reads-the-parent-control

`Controller.Fill()` copies the client rect of the controller's parent window.
When that parent is a placeholder Text control (most hosts), Fill alone keeps
the page at the placeholder's opening size however the window is resized. A
Size handler calls `WebView_FitToWindow(Controller)`, which grows the parent
control to the window first; `test_webview_fit_to_window.ahk` refuses a Size
handler that fills without resizing its host control.

### project-webview2-retained-host-document-fence

A retained controller keeps native queues and virtual-host subresource caches
across navigation. AHK epochs alone cannot fence a message delivered through a
new subscription on the same controller. Give each document a distinct URL,
validate message source and script destination, and tag pushed metrics envelopes
with their document epoch. Fresh navigation alone, and even network-cache
disablement, served an old same-size JavaScript edit in a native fixture; use
the checked document-cache invalidation owner before navigation. Hidden HWND
existence must also bypass thread-dependent window search settings. Retention
revokes sessions before native teardown and disposes inactive hosts at shutdown.

### project-typing-latency-tooltip-coldstart

Do not move WebView2 creation or cold native window construction onto the typing
path. Reuse only resources whose lifecycle and stale-state behavior are proven.

### project-tooltip-units-and-coordmode

AHK `CoordMode` is per thread and defaults to `Client`, so every
`CaretGetPos`/`MouseGetPos` feeding a screen placement must set `Screen` in the
same function. Tooltip Guis are DPI-scaled: measure text in layout units
(`_TooltipMeasureTextSize` divides by DPI/96) and convert sizes and shared offsets
to driver pixels only at placement (`_TooltipPlaceOnScreen`).

### project-ahk-is-system-dpi-aware

AutoHotkey 2.0's manifest says `<dpiAware>true</dpiAware>`: the driver is system
DPI aware, not per-monitor aware. On a monitor of another scale than the primary
one Windows gives it scaled window and monitor coordinates and scales its windows
back, while UI Automation and MSAA answer physical pixels. Never multiply by
that monitor's DPI (its scale would count twice). Read accessibility rectangles
under a per-monitor thread context, set on each worker entry since a message
handler starts in its window's context, and map them once with
`CaretGeomToDriver`; `caret_monitor_vectors.json` pins mixed scales and negative
coordinates.

### project-ahk-suite-under-wine

AutoHotkey 2.0.19 runs on Linux under Wine 9 with `xvfb-run`: `/validate` parses
the whole driver and `tests/run_all.ahk --only <slug>` runs unit and meta tests,
which finds parse errors and broken source guards before CI. Not evidence there:
timing ratios, foreground ownership, `OBJID_CARET` (Wine's oleacc has none) and
caret location events (Wine raises none; announce them with `NotifyWinEvent`).

### project-metrics-ui-live-foreground-contract

Metrics UI snapshots must project the currently open foreground interval; disk
state alone lags the user's live session.

### project-gui-hidden-show-mode

AutoHotkey Gui.Show accepts one visibility mode: combining `Hide NoActivate`
selects a visible mode (`IsWindowVisible` returns 1). Use `Hide` alone when
sizing a prepared surface; keep the reveal explicit. A source assertion that
only finds `Show("Hide` cannot prove invisibility. Check the native window after
construction and after repositioning, as in the tooltip hidden-surface test.

### project-startup-probe-parse-time-isolation

Personal shortcut forwarders are parsed from both the driver's generated path
and LOCALAPPDATA before auto-execute can redirect configuration. A wrapper with
a temporary configuration alone can rewrite the live generated include. Copy
the driver code and isolate LOCALAPPDATA in the child's environment before
launch; detach any read-only junctions before removing the private fixture.

### project-native-menu-blocks-startup

An early native tray menu can suspend auto-execute and disables AHK timers until
navigation ends. Deferred construction cannot make progress behind that menu.
Retain context requests until the configured root publishes; even the first
bootstrap popup can add the user's reading interval to startup. A temporary
loading GUI was rejected by the user. Close construction timing stages before
releasing retained navigation. Menu publication and input readiness are distinct:
retain feature selections until their runtime owners exist, while lifecycle
commands retain their existing startup owner across root replacement. Restored
pause and pending lifecycle intent must take precedence over releasing feature
selections. The isolated full-startup smoke exercises both publication order and
selection admission, including inherited pause.

### project-tooltip-two-hwnd-zorder

`ShowWindow` with `SW_SHOWNOACTIVATE` reveals a window in the z-order slot it
already holds; it never raises it. The tooltip border is a second layered HWND
that must stack above the opaque content Gui, and pooled borders are older than
the content they are reused for. Place every tooltip surface explicitly at
reveal (`SetWindowPos` with `HWND_TOPMOST`, `SWP_SHOWWINDOW | SWP_NOACTIVATE`),
content first and border last. Check stacking with `GetWindow(GW_HWNDNEXT)` on
real windows, as in the tooltip border z-order test.

### project-tooltip-ring-shares-region

The tooltip border ring must be the `FrameRgn` of the same
`CreateRoundRectRgn` shape that clips the content window. A separately stroked
`RoundRect` uses its own arc rasterizer, so corner pixels can land outside the
clipped content or leave its edge unframed. `CreateRoundRectRgn` excludes one
extra right and bottom pixel, hence the `W + 1, H + 1` in the region owner.
Derive both surfaces from `_TooltipSurfaceGeometry`. The headless test harness
never loads the TOML corner radius, so tests that need arcs set it themselves.

### project-shell-notify-icon-runs-on-the-native-worker

Shell_NotifyIconW waits for Explorer; on the script thread one WPM readout tick
held the keyboard hook 1277 ms. The readout's icon is published only by the
worker thread in `ergopti_nav_owner.dll` (`tray_icon_worker.c`): the script
paints the HICON and hands it over, one pending slot keeps the newest frame, and
refusals come back as counters the next tick reads. `tray_icon_worker_test.c`
proves a 300 ms Explorer never delays the caller. Action: any other
notification-area call goes through that worker, never a direct DllCall.

### project-windows-native-dll-has-one-generator

The hardened x64 native DLL and its manifest change together and only through
the official MSVC builder (`-UpdateTracked`, then its drift check); never edit
either by hand or apply a saved patch to the binary. The hook-free build treats
a potentially uninitialized variable as an error (C4701 with C2220). The builder
must load `Get-FileHash` from the PowerShell host that executes it: a Node
launcher can leak a PowerShell 7 module path into Windows PowerShell 5.1 and
break hashing.

### project-ahk-test-runner-context

Under `tests/run_all.ahk`, `A_ScriptDir` is `windows/tests`, so read driver
sources through the central source-owner reader, not relative to `A_ScriptDir`.
There is no `AssertDeepEqual` (use `_LVS_DeepEqual` with `AssertEqual`),
`FeatureState` is not initialized by the runner, and a fixture must restore
every global it changes (caches, locale, `_SharedDir`, number-row protocol,
keyboard defaults) exactly. The suite watchdog is `_SUITE_MAX_TIMEOUT_MS` (120
min, pinned by `test-ahk-suite-manifest.cjs`): shard the suite rather than
raising it.

### project-windows-managed-transport-is-winhttp

The managed remote requests (`CurlAsyncRequest`, `vendor/ergopti_managed_http_worker.ps1`,
the updater artifact download and the Ollama archive download) use the Windows
system HTTP stack through `vendor/ergopti_winhttp_transport.ps1`, not
`System32\curl.exe`: Microsoft's curl 8.21.0 (hosted image 20261018) lists no
`NTLM`, so a curl transport refused an NTLM-only company proxy. WinHTTP answers
Negotiate and NTLM proxies with the signed-in session and trusts the Windows
store. curl.exe remains only for the loopback Ollama requests. Facts that cost
time and are not obvious from the code:

- WinHTTP never sends a loopback destination through a named proxy, so a
  fixture that must exercise CONNECT or a proxied request names a host (the
  owned proxy tunnels every CONNECT to its TLS service).
- `WINHTTP_OPTION_AUTOLOGON_POLICY` HIGH blocks the proxy logon too, and
  `WinHttpSetCredentials(NULL, NULL)` does not restore it; the origin server is
  protected instead by `WINHTTP_DISABLE_AUTHENTICATION` on DIRECT requests and
  by the default policy on proxied ones (an origin behind a proxy does not
  bypass it, so it gets no logon). `winhttp_transport_controls.ps1` proves both
  with an SSPI origin and proxy.
- `WinHttpAddRequestHeaders` with REPLACE and an empty value means "remove" and
  fails with 12150 on a fresh request; an empty header is added without REPLACE.
- An untrusted chain wins over a name or date flag when one status must be
  chosen (`untrusted_certificate`), and best-effort revocation retries only
  when the single flag is "revocation check failed".
- The native CA cases (`managed remote native`, `updater native`, the two
  `test_managed_remote_sspi.ahk` cases, the artifact staging case) install
  their root in CurrentUser, which raises the Windows security warning that
  needs a click, and `X509Store.Add` blocks behind it. A local run therefore
  reports them NOT EXECUTED at `ChangeTrust(true)`, after their untrusted part;
  `--interactive` lets a person click within the 10 s trust budget. Hosted CI
  runs them in the elevated LocalMachine scope, which asks nothing. Setting
  `ERGOPTI_MANAGED_FIXTURE_ROOT_SCOPE=LocalMachine` locally is refused by the
  hosted-context guard (`Machine root-store scope requires...`).
- `run_all.ahk` replaces a running copy of itself: launch a private,
  uniquely named copy, or two agents kill each other's runs with exit code 0.

### project-windows-tls-fixture-git-prefix

The native Windows TLS fixture takes OpenSSL tools from exactly one Git for
Windows prefix that contains `git.exe` (mingw64 or ucrt64), with no cross-prefix
fallback; Git 2.56 moved the SDK to ucrt64. A wrong prefix stops the fixture at
startup, before its `ready` receipt, so it cannot explain a trust install resting
at `before_add`: that step is the blocked `X509Store.Add` of a CurrentUser root,
behind the security warning (see `project-windows-managed-transport-is-winhttp`).
The seven trust cases pass on the hosted Git 2.56 lanes in LocalMachine scope.

## Keyboard slots bind after the layout

`KeyboardShortcutsBindAll` runs after `layouts/engine/layout.ahk` because a slot's
letter means the key that types it under the Ergopti emulation
(`KeyboardSlotLayoutScan` reads `RemappedList`), and before `StarSlotStart`
because a Win slot on such a key joins the physical broker, which acquires its
keys once. Moving the binding earlier silently returns every emulated letter to the
host layout's key; keep the order pinned by `test_keyboard_slot_neutral_roles.ahk`.

### project-job-accounting-counts-the-console-host

A console process started with `CREATE_NO_WINDOW` still gets a `conhost.exe`, created
as its child and inside its job, so `ActiveProcesses` of a ShellRunner tree-owned
PowerShell starts at 2. A "sole member of my job" check must enumerate the job
(class 3, not the accounting count) and exclude only its own host, by exact parent and
System32 image. Model tests that stub the observation class cannot see this: only a
real job can (`npm run test:windows-proxy-relay-e2e`).

### project-delete-lease-excludes-a-second-lease

A handle opened with DELETE access and without `FILE_SHARE_DELETE` (every managed
lease: `OpenDirectory(path, true)`, `Open-OllamaReadFile path true`) makes a second
open of the same file fail with a sharing violation, unless that open asks for no DELETE
and shares DELETE. A worker beside the running launcher, such as the pull worker,
therefore observes (`OpenObservedDirectory`, `OpenObservedFile`) and never leases.

### project-netonly-gives-sspi-a-known-identity

`CreateProcessWithLogonW` with `LOGON_NETCREDENTIALS_ONLY` starts a process whose local
identity stays the user's and whose outbound SSPI identity is any domain, user and
password given, unverified, with no administrator right. A fake server can then check a
real NTLMv2 proof against a known password (`tools/test/lib/windows-job-host.ps1`). Its
command line is limited to 1024 characters, and SSPI's Negotiate without a domain sends
raw NTLM and refuses an answer wrapped in SPNEGO (`SEC_E_INVALID_TOKEN`).

### project-config-save-holds-config-toml-exclusively

A settings save holds `config.toml` exclusively between its rename and its close,
so any reader in that window, typically a timer poll, gets
`ERROR_SHARING_VIOLATION` (Win32 32). A poll that revalidates the file treats 32
as "not readable yet, read it next tick" inside its own deadline and lets every
other error fail fast (`OllamaManagedBootstrap._Currency`, `managed-held-source`
tests). A one-shot callback step cannot wait and fails closed. POSIX drivers see
the old or the new inode, never a busy file.

### project-pnp-restart-cycles-only-the-topmost-device

Disabling a PnP device removes its child devnodes until it is enabled again,
so a worker that cycles a parent and its own child cannot enable the child
(« not present ») and reports a failure after a restart that worked. The
touchpad filter matches both the « I2C HID » bus device and the « Input
Configuration » collection under it on ELAN touchpads. Action: walk
`DEVPKEY_Device_Parent` and cycle only matches with no matching ancestor
(`_GestureRestartBuildPsScript`), and publish the PowerShell reason in the
result file, since the elevated console is hidden.

### project-ahk-keys-around-a-reload-figures

Measured on hosted Windows, 23 and 24 December 2026. A prepared reload (`script.prepared_reload`) serves its first key in
0.2 to 0.3 s, 0.63 s at worst over 143 compiled reloads; an ordinary one in 1.2 to 2.9 s. At a typing pace a reload loses
1 press in 2,800: the same key again while its first press is still served, since AutoHotkey runs one thread for each
hotkey. A press gives two characters when the main thread is held for more than the 300 ms Windows allows: 4 of 203
reloads. An exit of more than 2 s makes AutoHotkey ask « Could not close the previous instance »: 1 of 1,600 since the
exit waits less for the disk. A start from the sources is ready in 1.4 s; reading the script is its largest step and
follows the volume of code. One compiled driver died before its first reload (0xC000041D), cause unknown, not seen again
in 200: the compiled job of `bench.yml` keeps the dump of the next one. Action: compare a change of the start or the
reload with these figures, and turn the setting on by default only after the maintainer's PC has measured it.

### project-stalls-under-memory-pressure

A PC with 92 to 98 % of its memory in use logged 203 keyboard hook stalls in a day (17 December 2026), 175 naming no
segment: the thread waited for its pages and computed nothing. Two causes were ours and are repaired: a worker process
created while input was arriving (`UIASW_StartWhenQuiet` now waits for free memory and a pause), and a statistics worker
warmed up with no window open. That worker still maps the whole reader image (734 MB for an image of 1.13 GB), so it
runs at a low memory priority (`PLC_LowerMemoryPriority`): Windows takes its pages before the driver's. Not yet measured
on a PC short of memory. Action: create no process and warm nothing up above 85 % of memory, and read an unnamed stall
as paging before looking for slow code.
