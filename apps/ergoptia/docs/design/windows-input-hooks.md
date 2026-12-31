<!-- apps/ergoptia/docs/design/windows-input-hooks.md -->

# Windows input hooks: items 49 (hook order) and 50 (SendEvent against SendInput)

Status on 2026-10-23. Two Debug menu rows measure these questions on the real
machine. The native DLL (`ergopti_nav_owner.dll`) and its manifest are
regenerated through the official builder, pinned to Visual Studio Build Tools 2019
(MSVC 14.29.30133, SDK 10.0.19041.0), which reproduces a tracked DLL byte for byte
([windows-native-dll](../../../../docs/tooling/windows-native-dll.md)). See "Native hook-order
reassertion" below.

## The two checks

Both rows are in the shared Debug menu (`menu.debug_menu` in
`common/settings/data/features/manifest.toml`), declared for `ahk` only with the
reason `platform_reason.input_probe_is_autohotkey_specific` (no other driver has
SendInput or an AutoHotkey hook). Code: `windows/diagnostics/engine/field_run/input_probe.ahk`; pure
cores and menu declaration are pinned by
`windows/tests/unit/diagnostics/engine/input_probe/test_input_probe.ahk`.

Each click asks for a confirmation, opens a small window the check owns, types
only into it, shows pass or fail with one line per step (all text through i18n,
21 locales) and writes the evidence to today's log under the tag `InputProbe`.
The records hold counts, timings and enumerated states; no typed text. A check
refuses to start (and says why) while the driver is paused, a modifier key or
Caps Lock is on, another check runs, or its window cannot take the focus.

### "Measure SendEvent vs SendInput" (item 50)

For each scenario and each primitive: 1 unmeasured warm-up, then 8 repetitions.
Scenarios mirror the driver's real shapes: `expansion` (5 Backspaces then
`{Text}` replacement, under Critical like the hotstring burst), `paste` (clipboard
set under the clipboard owner, then Ctrl+V; the user's clipboard is restored,
skipped when the clipboard is busy or holds an image), `prediction` (the
TextSender funnel `_TextSenderSendBatch` with its `_AHK_SendBatch` primitive
swapped), `rival` (the burst while a timer sends a rival `#` as soon as the
thread is interruptible).

Record lines (`mode` names AutoHotkey's send mode: `Input` is SendInput, `Event`
is SendEvent):

```
send_compare context ahk=... os=... key_delay=... send_level=... reps=8
send_compare scenario=expansion mode=Input n=8 exact=8 lost=0 interleaved=0 garbled=0 timeout=0 return_med_us=... settle_med_us=... settle_p95_us=... settle_max_us=...
```

`settle` is the time until the target holds the exact text; `return` is the time
the Send call took. `lost`/`garbled`/`timeout` must be 0 for a pass; `rival` is
evidence only.

First measurement, standalone host on the maintainer's PC with the resident
driver running (so SendInput falls back to SendEvent, see below), SendKeyDelay 0:
expansion 152 ms (SendInput) against 262 ms (SendEvent), prediction 198 ms
against 386 ms, paste 16 ms against 9 ms; every repetition exact in both modes.
The rival key never interleaved under either primitive: a timer cannot interrupt
a Send, so an AutoHotkey-thread rival can only land after the burst. A genuine
OS-level interleave needs a second process (or a physical key): see the manual
list below.

### "Record keyboard hook order" (item 49)

A test low-level keyboard hook is installed on the main thread after the
driver's (so it is first in the chain, like `ergopti_nav_owner.dll` at boot),
with a hotkey on F24 (`*SC076`, no other use) whose job is to swallow the key.
Windows calls the newest hook first, so the test hook sees F24 only while it is
ahead of AutoHotkey's hook. Phases: `before` (SendEvent F24), `during_input`
(a real SendInput of F24, through `TextSender_SendBatch`), `after` (SendEvent F24 again), `control` (test hook
reinstalled, SendEvent F24: must see the key, otherwise the method is unsound).

Reading the record:

```
hook_order before=test_first(seen=1,fired=1) during_input(seen=1,fired=0) after=ahk_first(seen=0,fired=1) control=test_first(seen=1,fired=1) changed=yes rehook=yes conclusive=1
```

- `changed=yes rehook=yes`: SendInput removed and reinstalled AutoHotkey's hook,
  which moved it in front of a hook installed earlier. Confirms
  `project-ahk-sendinput-puts-its-hook-first`.
- `changed=no rehook=no`: `fired>=1` during SendInput means AutoHotkey's hook was
  never removed: SendInput fell back to SendEvent because another AutoHotkey
  keyboard hook runs (`SystemHasAnotherKeybdHook`). Nothing moved.
- `conclusive=0`: a phase without its hotkey firing, or a control that did not
  see the key. Resend the record; do not draw a conclusion.

Measured here from a standalone host while the resident driver ran:
`before=test_first after=test_first rehook=no` (the fallback case). The case
`rehook=yes` can only be produced by the check run INSIDE the driver when it is
the only AutoHotkey keyboard hook: that is the run the maintainer does from the
Debug menu.

Limit: the test hook stands for "a hook installed after AutoHotkey's". It does
not observe the native owner's own hook, whose order against AutoHotkey's can
only be deduced from the same Windows rule.

## Terminal capture consumers (read from the code, not measured)

What terminal capture does (`native/nav_event_owner/nav_event_owner.c`,
`NavCaptureTerminalEventLocked`, `NavBuildTerminalReplayBatchLocked`): while a
paced terminal output holds a capture, the native hook suppresses every
non-injected keyboard edge in a FIFO, then replays the accepted prefix with
`SendInput` using scan codes and `dwExtraInfo = ERGOPTI_NAV_TERMINAL_REPLAY_MARKER`
(`0x4552475054524D31`). Consequences for any AutoHotkey consumer, all from
AutoHotkey's documented rules plus `project-llm-automation-accepts`:

1. A replayed edge is injected and unmarked, so AutoHotkey ranks it at the highest
   level: every hotkey (`#InputLevel` 0 to 3) and every `I1` InputHook sees it.
2. It is not physical: `GetKeyState(.., "P")`, `A_TimeIdlePhysical`,
   `KS_GetPhysicalInputGeneration()` and anything built on them do not see it.
3. Its timing is the replay's, not the user's (tap and hold durations measured
   by `KeyWait` stretch by the capture's duration).
4. The native owner itself reclassifies the replay as physical for its own
   routing (`ERGOPTI_NAV_INJECTION_PHYSICAL`); AutoHotkey does not.

| Consumer                    | Entry in the code                                                                                                                                                                                                                              | State it trusts                                                                  | Exposure to a replayed edge (static reading)                                                                                                                                                                                                                                                                       | To verify on hardware                                                           |
| --------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------- |
| KLE (keylayout emulation)   | `layouts/engine/keylayout/emulation.ahk`: one hotkey per emulated scan code at `I2` (`input_level`), Alt variants `I3` (`KLE_ALT_INPUT_LEVEL`); shift read with `GetKeyState("Shift", "P")` at line 725                                        | Shift physical state at emit                                                     | Down and up fire (rule 1); a replayed Shift is not physical, so a held Shift replayed with the letter after it emits the unshifted layer. Repeat: a replayed repeat is an extra down.                                                                                                                              | letters with Shift held across a terminal expansion                             |
| Dead key                    | `layouts/engine/layout.ahk:778` `Hotkey(DeadSc, _DeadKeyDispatch..., "I2")` per registry entry                                                                                                                                                 | Pending-accent state in script memory (no physical read)                         | Fires on replay (rule 1); the pending accent is consumed by the replayed follower, so order is preserved only if the whole FIFO replays. A capture ended by pause or reload drops the FIFO with the accent pending.                                                                                                | accent key then letter typed during an expansion                                |
| Digit row                   | `layouts/engine/registry/shift_caps.ahk:212-215` (`_DigitRowDown`, `... Up`, `_DigitShiftSend`) at `I2`; swap `layout.ahk:750`                                                                                                                 | `DigitRowIsSwapped` per press, Shift in the hotkey name                          | Down and up both fire; the swap reads the foreground layout, not the key state, so it is unaffected by rule 2. Up edges replayed late can leave a digit held for the capture's duration.                                                                                                                           | digits typed during an expansion, release after it                              |
| Profile hotkeys (Ctrl+1..9) | `modules/llm` navigation (`_LLM_Menu_NavDigitRowKey`, VK_0..VK_9 with exact modifiers), native route first, `ai/ui/menu/tab_accept.ahk` hotkeys at `#InputLevel 1`                                                                             | Exact modifier state, accepted Tab gated physical (`_LLM_Accept_BareTabRefusal`) | A replayed Ctrl is a logical modifier but not physical: chords match by modifier state, so they fire; anything gated on a physical Tab (prediction accept) refuses a replayed Tab.                                                                                                                                 | Ctrl+digit and Tab with a prediction shown while a terminal output is in flight |
| Tap-hold                    | `platform/remap/*.ahk` (`#InputLevel 2`, `ErgoptiPlus.ahk:1142-1146`, `1392-1453`), `KeyWait("SC00F"/"SC02A"/"SC038"/"SC11D", "T<ms>")` in tab, lshift_lctrl, lalt, rctrl; roll decision from `GetKeyState(.., "P")` (`tap_hold_roll.ahk:366`) | `KeyWait` default mode (to confirm), physical state for rolls                    | The tap/hold duration includes the time the edge waited in the FIFO, so a hold can be judged long. A replayed rolled key is not physical, so `TapHoldRollOtherKey` answers "not down". Owner change while held: the replayed Up of a key whose Down was suppressed is swallowed by design (`TapHoldPressIsOwned`). | tap of Space/Tab/AltGr during an expansion; roll over a tap-hold                |
| Combination                 | `keyboard/engine/keys/combinations.ahk` registering `SC01D & ...`, `SC138 & ...` chords at `I2` through `hotkey_registrar.ahk:831`; AltGr prefix arms on `IsRealAltGrPress` (`layout_altgr.ahk:132`, `KS_IsDown` physical)                     | Physical state of the prefix                                                     | The prefix press is replayed injected, so `IsRealAltGrPress` answers false: the suffixes stay ineligible and the AltGr chord types the plain key. Highest exposure of the seven.                                                                                                                                   | AltGr+letter, Shift+AltGr, LCtrl+RAlt AZERTY and Kana, during an expansion      |
| Script shortcuts            | `keyboard/engine/script_altgr_hotkeys.ahk` (chords gated by `ScriptAltGrChordIsLive`, `GetKeyState("SC138","P")` at `layout_altgr.ahk:210/216`), slot output `SendEvent` Up at level 3 (`config_io.ahk:2102`)                                  | Physical AltGr                                                                   | Same as combinations for the AltGr chords; non-AltGr script chords fire on replay. A Down replayed without its Up would leave the latch the cleanup (`TapHoldReleaseUnlessOwned`) must undo.                                                                                                                       | script AltGr chord during an expansion                                          |

Down, repeat, up, owner change, pause and reload for every row share three
facts from the native code: the FIFO is drained in order or kept as debt
(`_LLM_NavEventOwnerHasTerminalDebt` blocks stop and reload until it settles,
`ai/adapters/nav_event_owner.ahk` 517-755); a pause suspends hotkeys but the
native hook keeps capturing and replaying (the native owner refuses plans while
paused, per `project-a-pause-guard-is-not-a-shutdown-debt`); a reload waits on
`terminal_debt`. What the table cannot say from reading is the user-visible
result per row: that needs the physical run below.

### Measured with the real hook (2026-10-23)

`windows/tests/hardware/replay_marker_consumers.ahk` injects raw key edges with
SendInput, with and without `ERGOPTI_NAV_TERMINAL_REPLAY_MARKER` in
`dwExtraInfo`, next to AutoHotkey's own `SendEvent` at levels 0 and 3, against
hotkeys on F13 to F16 at `#InputLevel` 0 to 3. The gate
`tools/test/test-windows-replay-consumers.cjs` runs it and pins the result:

| Source of the edge         | Hotkey levels that fired | Physical read at fire |
| -------------------------- | ------------------------ | --------------------- |
| raw SendInput, replay mark | 0, 1, 2, 3               | false                 |
| raw SendInput, no marker   | 0, 1, 2, 3               | false                 |
| AutoHotkey Send, level 0   | none                     | false                 |
| AutoHotkey Send, level 3   | 0, 1, 2                  | false                 |

So rules 1 and 2 above are measured, not read: a replayed edge reaches every
hotkey of every `#InputLevel` and is never physical. Two more facts, same run:
an injected Shift is `GetKeyState("LShift")` true and `GetKeyState("LShift",
"P")` false (the KLE shift read at line 725 sees an unshifted layer when the
Shift was replayed), and `A_TimeIdlePhysical` is not restarted by an injected
edge. AutoHotkey exposes no way to read `dwExtraInfo` from a hotkey, so no
consumer can recognize a replayed edge as physical by itself; the only holder of
that fact is the native owner, which already reclassifies the replay as
physical for its own routing. A consumer that must treat a replayed edge as
physical (the AltGr prefix, the KLE shift read, the tap-hold roll) needs a
native physical-state query; that is a new ABI and stays open (see "Left").

### Lifecycle claims and the native tests that pin them

The claims below are pinned by the hook-free native suite
(`nav_event_owner_test.c`, `terminal_capture_owned_test.c`); the gate checks
that every named case still exists, so a rename cannot orphan a claim.

| Event                   | Native claim                                                            | Cases that pin it                                                                                                                                                                                    |
| ----------------------- | ----------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| down and up             | one balancing UP per consumed DOWN, in order, never a stranded key      | `digit keyup latch`; `unmatched down latches pass across modifiers`; `terminal capture replays exact physical edges`                                                                                 |
| repeat                  | a repeat keeps the latch of its DOWN and is a separate FIFO edge        | `menu mask survives multiple Win holds`; `terminal route snapshots retain exact suffix (todo49-route-fifo)`                                                                                          |
| owner change while held | the owner that took the DOWN keeps the UP; a swap never splits a hold   | `A7 receipt survives B swap`; `acceptance claim linearizes navigation`; `terminal replay hands off held modifier (todo49-replay-modifiers)`                                                          |
| pause                   | a suspended owner passes every edge and keeps its holds balanced        | `suspend is fail-open`; `transition fence passes`                                                                                                                                                    |
| reload and stop         | Stop drains holds and capture debt before it returns; one release owner | `stop drain balances consumed holds`; `terminal release has one owner`; `capture-owned same-token legacy successor and Stop`; `terminal output custody preserves fault debt (todo49-output-custody)` |

## Manual list for the maintainer's PC

1. Reload the driver from the working tree, open the tray, Debug.
2. Click "Record keyboard hook order". Confirm. Do not touch the keyboard for
   about 5 seconds. Paste the `InputProbe` lines of today's log
   (`%LOCALAPPDATA%\Ergoptia\logs`, Debug > Open today's log file).
3. Click "Measure SendEvent vs SendInput", confirm, keep hands off for about 10
   seconds, paste the `InputProbe` lines.
4. Terminal capture rows (AltGr+letter, Shift+letter, digit, Tab with a
   prediction) while a paced terminal expansion runs in Windows Terminal: note
   which characters came out wrong and paste the `HSE`/`NavOwner` lines around
   them.

## Native hook-order reassertion (2026-10-23)

Windows calls the newest low-level keyboard hook first, and AutoHotkey reinstalls
its hook around every SendInput, so after the first text output AutoHotkey's
hotkeys decide before the native owner. The owner no longer depends on that
order: when its hook sees an injected edge stamped with an AutoHotkey Send
marker (`0xFFC3D44D - level`, the physical-ignore and all-except-modifier
markers up to `0xFFC3D44F`), it arms a high-resolution timer; 8 ms after the last
edge of the burst it installs a fresh hook (so it is first again) and removes
the old one, and it repeats once 64 ms later in case the sending thread was
descheduled before AutoHotkey's rehook. The owner's own replay carries another
marker and arms nothing. Nothing is polled and no AutoHotkey code changes.
`ErgoptiNav_GetHookOrderStats` exposes the counters (keys seen, bursts armed,
reinstalls, failures, last error, timer kind); the adapter logs them once per
native session under `KeyboardArbiter` (`stage=hook_order`).

Evidence: `tools/test/test-windows-native-hook-front.cjs` loads the tracked DLL in
a standalone host with a foreign hook installed after it, which swallows F24 and
stands for AutoHotkey after a rehook. Before any burst the owner counts 0 edges of
F24 (the foreign hook is first); one AutoHotkey-stamped F23 burst gives two
reinstalls and no failure; afterwards the owner counts both F24 edges and the
foreign hook still receives them (the owner is first and passes them on).

Residual window: between the end of a burst and the first reinstall (about 8 ms,
plus up to 64 ms if the settle pass is the one that matters), a physical key
reaches AutoHotkey's hook first. A reinstall is not seen by a callback in flight:
both hooks live only inside one non-pumping stretch of the hook thread.

## SendInput consumers: the decision per site (2026-10-30)

Question left by item 49: can a remaining SendInput consumer avoid SendInput, or
be made order-independent, without a new DLL? Answer: no site should change, and
the consumers that could have depended on the order no longer do. Nothing in
AutoHotkey is left to implement; `tools/test/test-windows-sendinput-consumers.cjs`
pins this list, so a new site needs a decision here first. Every site sends
through `TextSender_SendBatch` (`platform/input/text_sender.ahk`): Send in the
Input mode for that call only, since the driver's default mode is Event for the
gestures' `Click`. The compiled script names SendInput nowhere
(`tools/ci/security/windows-exe-av-surface.json` forbids it).

One key alone is no burst, so the text sender sends it in Event mode
(`TextSender_SendKeys`, 2026-12-30): the Input mode takes AutoHotkey's hook out, and
Caps Lock struck again as its own tap typed its key locked the capitals.

| Site                                           | Keeps SendInput because                                                                                                                                                                                                                                                |
| ---------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `platform/input/text_sender.ahk`               | Predictions and paste: measured 56 against 191 ms, and the burst is atomic, so a physical key cannot land inside an accepted text. SendEvent would trade that for nothing, since the order no longer decides anything.                                                 |
| `hotstrings/engine/matcher/send.ahk`           | The HSE dispatch: measured 51 against 137 ms, one atomic erase and replacement. The terminal burst stays SendEvent, for its pacing only.                                                                                                                               |
| `settings/engine/io.ahk`                       | One key given back when a script chord lost its action. It must stay: its hotkey is at a higher `#InputLevel` than a level-0 SendEvent, which could fire the chord again, while SendInput hides the key from this script's own hook. It is rare and outside any burst. |
| `clipboard/ui/clipboard_history.ahk`           | One Ctrl+V for a picture of the clipboard history, after its window closed and the former one is active again: the four events stay together, so a physical key cannot fall between Ctrl and V. It is outside any burst, and nothing else is typed with it.            |
| `diagnostics/engine/field_run/input_probe.ahk` | The measurements of items 49 and 50 themselves, in a window the check owns.                                                                                                                                                                                            |

Why the order no longer decides anything:

- Each key's decision belongs to one hook. The native owner never cycles (its two
  contract routes are parked on an impossible scan code) and the cycle chords are
  AutoHotkey's (`menu_llm/tab_accept.ahk`). A digit jump or an accepted Tab shares
  one committed plan: whichever hook runs first consumes the press, and the other
  never sees it. Neither order drops or doubles it.
- The physical key generation collapses the two InputHooks' callbacks for one
  key-down whichever runs first (`KS_RecordPhysicalKeyDown`).
- The owner reinstalls its hook after every burst (above), which only narrows the
  window in which AutoHotkey decides first; it no longer guards correctness.

### What needed a genuine MSVC DLL (item 91)

None of this can be done from AutoHotkey, which cannot read `dwExtraInfo`:

1. Done (2026-10-31): the native physical-state query, read by the AltGr prefix
   (`IsRealAltGrPress`), the KLE Shift read and the tap-hold roll. See "Native press
   ledger".
2. Done for the source and for first-key order, with AltGr hook provenance exposed
   but not consumed. Simultaneous input is built on it (`keyboard/engine/keys/combinations.ahk`
   section 6, `mod_combos`), in AutoHotkey: the hook decides nothing for a chord.
3. Open: event-specific capture, source pin, authenticated event stream, non-hook
   handler conversion and chained or repeat semantics.
4. Open: removing the parked cycle routes, which only the DLL's `NavPlanIsValid`
   requires. It changes the twelve-entry plan shape across the adapter and its
   tests, for no change of behavior.

### Native press ledger (2026-10-31)

`native/nav_event_owner/key_press_ledger.h` keeps the keys down now, per scan code,
and `ErgoptiNav_QueryKeyPress` reads one: real down, hidden from AutoHotkey, system
alias down, and a press number. It stores no history and no text: a key is forgotten
at its release.

| Edge at the hook                         | Effect                                                     |
| ---------------------------------------- | ---------------------------------------------------------- |
| Hardware, passed on                      | Real down with a press number; released by its up          |
| Hardware, consumed by navigation         | Also hidden; released by its up                            |
| Hardware, captured for a terminal output | Also hidden; a captured up waits for its replay            |
| Replay marker                            | Hidden down, and its up ends the hold                      |
| Raw scan above the byte (0x21D, 0x22A)   | System alias only: never touches the real key of that code |
| Any other injected edge                  | Ignored: AutoHotkey output and other programs press no key |

A captured up retires by itself once no capture holds edges, so a replay that can no
longer come strands nothing. A marker on lower-integrity input earns nothing.

**Why one hook and no RawInput.** Measured on this PC: with a low-level hook swallowing
an injected key, `WM_INPUT` did not arrive for it (2 swallowed, 0 `WM_INPUT`; 2 without
the hook, with `hDevice` 0). So on that path RawInput is no source upstream of the hook
chain: it would miss what the owner captures and what AutoHotkey swallows, while adding
`RegisterRawInputDevices` to a bundle corporate engines already distrust. A hardware
press was not measured; there is none to send from a harness.

**Consumers, and why each is safe.** `KS_IsHeld` is `GetKeyState(.., "P")` or "hidden in
the ledger". It differs from the physical read only for a press the owner took from
AutoHotkey, so with no owner running, or no capture, nothing changes:

- `IsRealAltGrPress`: standard AltGr asks about `RAlt`, Kana about `SC138`, and the
  ledger holds both as 0x138, by code, since a Kana layout gives `VK_RMENU` no scan code.
- `_KLE_OnAltGr` Shift and `_TapHoldRollScIsDown`.
- `KeyCombinationHeldFirstKey`: the key pressed first among those held. If any held key
  has no number (no owner running, or pressed while AutoHotkey's hook ran first and
  swallowed it) the order is unknown and the catalogue decides, as before.

The other rows of the terminal capture table are not switched.

**The owner runs for everyone** (maintainer decision, 2026-11-01): the boot starts it
whatever the AI's state, and a resume starts it for a driver booted paused, under the
same suspend and shutdown rules. A hook that cannot install, or a ledger that cannot be
read, is one log line: the physical state answers and the catalogue decides the order.
Measured on this PC (one injected F23, three thousand pairs, other hooks running):
about 750 us an event with the hook, against 470 to 520 without, nearly all of it the
system's call into a low-level hook; reading one key is about 3.4 us.

**A release no hook sees.** Ctrl+Alt+Del, UAC and the lock screen take the keyboard to
another desktop, and a hook sees none of the releases there. The ledger lets go of every
key on a physical Delete with Ctrl and Alt down (AltGr counts), and on each
`EVENT_SYSTEM_DESKTOPSWITCH` from a WinEvent watch on the hook thread. A key really still
down then has no slot: its release is ignored, its order reads unknown, and AutoHotkey's
physical state keeps answering. `ErgoptiNav_GetKeyLedgerHealth` says whether the watch is
installed and how many switches it saw (`stage=hook_order` in the log).

`KS_WaitReleased` is the one wait for a key's release. An ordinary press is exactly a
`KeyWait`, so no tap-hold duration changes. A press only the ledger holds (replayed after
a terminal expansion, where `KeyWait` answered at once and made every press a tap) is
polled there until the replayed release or a reset, within the same bound. Revert this
consumer alone with its commit: the others do not depend on it.

`TapHoldUserLCtrlHeld` reads the flag only under AltGr on a standard layout: real means
the user's Ctrl. A forgotten release cannot turn a later AltGr alone into the user's Ctrl,
and with no owner running the LCtrl under AltGr stays AltGr's, as before. Physical check:
that AltGr's fake LCtrl really arrives as raw 0x21D on the keyboard (see Left below).

The physical terminal capture list above stays open: it says what a user sees
during a capture, a separate question from the order.

## Handover patches (checked against the tree, 2026-10-23)

The four pending patches of the retired `docs/handovers/2026-10-12-dev-consolidation/` no
longer apply because their effect is already in the tree: the half-range clock
test (`>= 0x80000000u`), the owned Win32 payload serializer
(`OutputWin32UnitValid`, `ErgoptiNav_SerializeTerminalOutputAttempt`), the
effective-bit modifier planner. The zero-unit modifier consumer left with the unused
terminal output of the script on 2026-12-29.
Do not re-apply them.

## Left (needs more hardware or a design decision)

- Event-specific capture, source pin, authenticated event stream, non-hook handler
  conversion and chained/repeat semantics, on the press ledger.
- With a real keyboard: a fake LCtrl arriving as raw 0x21D (only the AutoHotkey source
  says so here), a key held alone then joined, AltGr on both families during a capture.
- Physical runs of the terminal capture list (below, item 4) on the
  maintainer's keyboard.
- A second-process rival injector for a true OS-level interleave measurement.

## Hotstring output and chaining (2026-10-23, real-engine evidence)

The decision recorded for item 50 ("hotstring output must be able to trigger
another hotstring, `SendMode("Event")` exists for that") describes the retired
native `Hotstring()` engine. Read from the code and reproduced on the real
engine with `tests/unit/hotstrings/engine/engine/test_output_is_final.ahk`
(`--interactive`: real `InputHook`, real keyboard, an owned window):

| Path                                             | Primitive and level                                                                          | Seen by the prefix watcher | Chain                                    |
| ------------------------------------------------ | -------------------------------------------------------------------------------------------- | -------------------------- | ---------------------------------------- |
| `HSE_DispatchMatch` atomic burst (GUI hosts)     | one `SendInput`, now at `TEXT_SENDER_SEND_LEVEL` (was the caller's level)                    | no (I1 ignores level 0)    | none; buffer set by `HSE_ApplyExpansion` |
| ellipsis and ê dead key raw callbacks            | `SendNewResult(..., Atomic)`: `SendInput` at level 0 (was `SendEvent` at the caller's level) | no                         | none                                     |
| terminal paced burst                             | `SendEvent` per key, `SendLevel(0)` (pacing needs `SetKeyDelay`)                             | no                         | none                                     |
| Notepad native edit                              | no key injected                                                                              | no                         | none                                     |
| `TextSender`                                     | `SendInput`, level 0; `SendEvent`, level 0, for one key alone                                | no                         | none by design                           |
| layout and keylayout emulation (`SendNewResult`) | `SendEvent`, hotkey level 2                                                                  | yes                        | this is how a typed trigger completes    |

So the 2.7 times faster primitive was already the one in use for every
expansion, and nothing chained through it. The one real dependency on the
primitive was accidental: a burst sent at level 2 (the Space tap-hold thread)
re-entered the watcher whenever `SendInput` fell back to `SendEvent` (another
AutoHotkey keyboard hook, such as a user's own script), cascaded A, B, C and
left `HSE_Buffer` out of step with the screen. Reproduced before the fix
(`foo qbar qzz` instead of `foo qzy `), gone after.

Measured in a standalone host with no keyboard hook, so `SendInput` is real
(median of 14, `SetKeyDelay(0)`): expansion shape 117.2 ms (`SendEvent`) against
81.5 ms (`SendInput`), dead key 30.3 against 24.7 ms, ellipsis 39.7 against
41.8 ms (within the noise of the Edit repaint). The expansion path did not
change primitive, so its before and after are the same; only the two raw
callbacks moved, for consistency and level safety more than for speed.

`SendMode("Event")` is kept: it governs `Send`, `Click` and `MouseMove`, and
`SendInput` would remove the mouse hook around the gestures' `Click`. Its
comment now says so.

Correction (2026-10-23): chaining exists and works. It is buffer continuity, not
a cascade through the keyboard: the engine commits every expansion to its
buffer, so the next typed character completes a trigger that spans the output
and the keystroke (`ab` gives `cd`, `cde` gives `xyz`, `abe` gives `xyz`). A
trigger wholly inside an output fires nothing alone, so no loop exists even for
the 124 of 2786 replacements that end with their own trigger. Pinned on the real
engine by `test_chaining.ahk` (SendEvent and SendInput, watcher, plain
and Space tap-hold paths, identical before and after the level-0 change).

Suspected separate defect, not touched: `_SpaceTap` (`keyboard/engine/keys/space.ahk`)
emits the space with `TextPressKey("Space", "")`, which the declaration channel
treats as an "edit" payload (`HS_SyntheticPayloadKind("{Space}")`) and resets
both buffers; the engine is then fed the space on an empty buffer, so an
end-character trigger cannot complete from the Space tap-hold. Observed in the
real-engine harness (`before buf=[qzs]`, after the press `buf=[ ]`, no match).
Needs a look on a machine with the Space tap-hold on.
