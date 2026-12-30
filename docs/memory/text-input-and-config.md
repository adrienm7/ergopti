<!-- docs/memory/text-input-and-config.md -->

# Text input and configuration memory

## Expansion ownership and ordering

### project-typing-order-and-atomicity

macOS consumes the completing event in its event tap; Windows and Linux observe
physical input and must compensate for characters that already reached the
application. Do not copy replay logic across drivers without accounting for that
ownership difference.

An expansion is one ordered transaction: deletion, replacement, and canonical
tail. Provenance filtering, not a timing window, prevents self-observation.

Windows' Enter and Tab are the exception to compensation: they submit a line or
move the focus, so nothing can be erased after them, and OnKeyDown wipes the word
before OnChar brings their character. `HotstringEndKeyCompletes` asks the engine
on the press; only a press that fires is held back (a `#HotIf` hotkey, or
`TapHoldDispatchTap` for a tap typing them), and the burst erases the trigger
alone (`event_on_screen` false) with the key as its tail. Every other press stays
native. The Notepad worker verifies the end character it erases, so that host
keeps the native key and no expansion. `(hotstring-end-keys)` pins it.

Some terminal/TUI renderers compute rapid repeated deletions from stale state.
On Windows, schedule the edit after the visible `OnChar` callback returns, expand
the count into explicit `{BackSpace}` tokens, and send the complete edit through
one `SendEvent` under `BlockInput("Send")`. Separate sends allow physical text to
interleave; `BSCount - 1` leaves a trigger character behind; `{BackSpace N}` does
not apply `SetKeyDelay` between repetitions. The shared terminal delay is 20 ms.

macOS already owns the completing event and sends tagged deletion pairs to the
exact application with the shared pacing delay. Keep terminal pacing off normal
GUI applications.

Terminal capture admission (`LLM_NavEventOwner_BeginTerminalCapture`) runs
inside the completing key's `OnChar`, so it must stay one native call. A
terminal-route registration (`LLM_NavEventOwner_RefreshTerminalRoutes`)
re-checks the whole canonical layout source at every custody guard and measured
300-900 ms per call in a live session (2026-10-18). Running it there made every
terminal expansion slow and let typed keys interleave ("cc'était"). Register
routes at Start or off the keystroke path, never in admission;
`(hsfix-terminal-admission)` fails if admission registers anything.

### project-windows-notepad-garbles-typed-text

Windows 11's Notepad (`RichEditD2DPT`) loses the characters of a text typed
as Unicode key events (`{Text}`, `KEYEVENTF_UNICODE`) and types the last one
of the batch in their place: « général de l’histoire militaire » arrives as
« général eeee », or as 32 « e ». It is the application, not the driver: one
raw `SendInput` from a separate process reproduces it, a classic Edit control
receives every character, and `SendEvent` with no key delay or one character
every 10 ms still drops some (20 ms passed once). Backspace followed by Ctrl+V
also produced `v` and incomplete replacements in the receiving Notepad. Primitive
emission is not evidence that the editor consumed the intended replacement.

The Notepad host rule now selects the native editor worker for `TextSend` auto
mode and literal HSE output. Keep the exact deleted suffix and final admission;
worker startup and READY cannot publish mirrors, accepted rows or fire logs.
Only complete document/caret verification followed by native thread retirement
permits completion. Uncertain effects invalidate mirrors without retrying.

On the actual `RichEditD2DPT` receiver, WM_GETTEXT spells line breaks as CRLF
while EM_GETSEL counts each break as one native coordinate. Normalize the read
image and both replacement strings together; UTF-16 surrogate pairs still count
as two units. Use pointer DWORD selection results past 65535. InputHook may see
the completing character before the editor stores it; a visibility wait may
accept only that independently predicted scalar with the rest of the document
and original caret unchanged. It must never accept arbitrary later text.

The worker edits a few 10 ms polls after the completing key, longer when the
AHK thread is busy (the error window's WebView2 creation took 1.5 s). Until
2026-10-18 the HSE Notepad owner held no keyboard capture, so a key typed in
that span reached Notepad and HSE: before the decision it canceled the
expansion (« output admission rejected »), during the edit it made the effect
indeterminate, after the verified edit it revoked the commit (« completed after
its admission changed »); each was an ERROR and an error window in plain
typing, and the first one's window caused the next. The owner now admits
`LLM_NavEventOwner_BeginTerminalCapture` at dispatch and releases it in
`_HSE_CompleteNotepadOwner`, so held keys replay after the commit or refusal.
A key that passed the hook before admission is already on screen and fed; the
worker refuses to edit around it, which is logged as a warning (« yielded »),
not an error. `(hsfix-notepad-interleave)` and `(hsfix-notepad-capture)` pin it.

### project-insertion-policy

`packages/features/hotstrings/catalog/common/insertion_policy.json` decides, per
application and per text, whether an expansion is typed, typed one key at a time
(« paced ») or pasted once. It is projected (`codegen:insertion-policy`) into Lua
and AutoHotkey data, planned by `matcher/insertion_policy.lua` and its Windows
twin, and replayed by `insertion_policy_vectors.json`. Each host carries its
sources in `evidence`. What to know before changing it:

- An output stores each of its line breaks as an Enter KEY (`send_input.parse_output`,
  and the editor writes `{Enter}` for a new line), so a multi-line expansion used to
  send a chat message line by line. `line_breaks: "soft"` (the chat applications)
  makes every Enter of an output a line break, the last one included; elsewhere only
  an Enter with text on both sides is one, so `ls{Enter}` still runs. The Enter the
  user types to complete a trigger is theirs and is always pressed. To send from a
  chat application on purpose, a template writes `{key:enter}`; `{enter}` is a line
  break (`line_break` on its operation).
- The paste is a plan, never a promise: a clipboard another family borrows, an
  image, or formats that cannot be put back refuse it (decision of 6 November 2026),
  and the text is typed with the application's own line-break chord. That chord is
  per system: WhatsApp for Mac takes Option+Enter and SENDS on Shift+Enter (May
  2026), Telegram sends on Option+Enter. Never use one chord for all.
- WhatsApp pastes before it has finished deleting: `pre_paste_ms` separates the
  erase and the paste there, which are one burst everywhere else.
- The policy also owns the terminal lists and the Notepad rule. A terminal and a
  remote desktop keep `line_breaks: "enter"` and are never pasted into for a length
  or a line break (macOS terminals keep their 50-character paste).
- Windows plays a plan in the deferred output owner (`insertion_output.ahk`), whose
  native capture holds the keys typed meanwhile; an action entry keeps its atomic
  burst and only takes the soft line breaks. Linux plays it in the injector's
  transaction, macOS in `emit_tokens` with the whole batch paced.

### project-hotstring-engine-internals

Each physical character enters the custom engine exactly once. Windows and macOS
word-boundary framing differ intentionally because their event ownership differs.

### project-backspace-word-start

The word-start flag (`HSE_StartIsWordBoundary`, Lua `_start_is_boundary`,
macOS `start_is_word_boundary`) describes the left edge of the buffer, and the
Windows and macOS buffers keep terminators, so a Backspace that empties the
buffer is back where the typing began: it sets the flag (2026-10-21, all three
drivers; Windows only for the user's Backspace, `HSE_FeedBackspace(true, true)`,
never the driver's probe Space). A Backspace on an empty buffer flips it
unknown, except at a known empty line (`HSE_StartIsLineStart`, Lua
`reset(true, true)`, macOS `start_is_line_start`): a bare Enter in a terminal,
Ctrl/Cmd+A outside a terminal, Ctrl/Cmd+L in a browser. Every reset that moves
the caret must clear that line-start flag. The proven incident (typing ledger,
Windows Terminal running Claude Code): Enter, a pause, `c★` fired, six
Backspaces over the five characters of « c’est », then `C★` was not offered;
the sixth Backspace hit the empty prompt. Two more rules ship with it: the idle
reset never throws away the word a following Backspace edits (Windows restores
it through `_PrefixRestoreIdleForgottenWord`, macOS skips the wipe for a bare
Backspace, Linux never idle-resets on a control key), and Ctrl+Backspace
(Option+Backspace on macOS) starts a word. The ledger's `typing` rows are
batched about every 200 ms, so a sequence must be rebuilt across rows from the
per-key delays, never read row by row. Known limits, not bugs: after a
browser's inline autocompletion the first Backspace deletes the suggestion, not
a typed letter, so the buffer runs one character ahead (no driver reads the
field's text); Linux sees no modifiers on a typed newline, so Shift+Enter in a
terminal TUI also reads as submitting the line.

### project-focus-change-starts-a-word

A change of focused window starts the next run at a KNOWN word start on the
three drivers (2026-12-07): Windows `_PrefixEnsureInputContext` (new focused
control), macOS `invalidate_window_context` (focus or title generation) and
Linux `onFocusChange` (`engine:reset(true)`). macOS and Linux used an unknown
start, where a word-start mask cannot match (`collision_priority_vectors`
`mask-at-an-unknown-word-start-does-not-apply`), so the mid-word repeat
correction `rrê` > `rru` beat its mask `arrê` and « arrête » typed after a
window or title change became « arrute ». A reset that may land mid-word (a
paused script, a stale or unreadable event, a failed output) keeps the unknown
start. So does a context change that keeps the window: a title, a focused
element, the macOS classification TTL, the ignore rules (macOS
`focus_moved_since`, Linux `onFocusChange`'s `moved`). A browser's address bar
raises them while a word is typed; a known start there made « ab », reset,
« c★ » offer and type « c’est » mid-word (maintainer, macOS, 2026-12-09). A
focus change right after Tab, Shift+Tab, Return or a word-starting click is
that navigation landing in the next field and starts a word (macOS
`_last_input_navigated`, Linux `_navigation`); Tab itself empties the macOS
buffer at a word start. A title change alone keeps the typed buffer and its
start (2026-12-13): emptying it lost « ab » of « abc★ » in an address bar.
macOS keeps it when `field_changed_since` is false (only a `title` source or a
title-only probe advanced) and the key saw a clean classification; Linux when
`word_reset.focus_change_effect` answers `kept` (same window, no navigation,
unprotected title, text admitted), skipping the engine reset and the focus
guard's `prime`; Windows keys the buffer on the focused HWND, never the title.
`test_word_reset_policy.lua`, `test_focus_moved_since.lua` (macOS),
`test_lifecycle.lua`, `test_word_reset.lua` and `test_daemon_smoke.lua` (Linux)
and `test_idle_click_reset.ahk` (Windows) pin it.

### project-backspace-steps-per-host

One Backspace does not erase the same span in every Windows host (measured
2026-11-17, `packages/features/hotstrings/tests/common/unit/backspace_step_vectors.json`): a
Win32 EDIT erases one code point, a RichEdit (the Store Notepad's
RichEditD2DPT, WordPad) erases a combining accent or one regional indicator
alone but a skin tone, ZWJ sequence or VS16 with its base, and Chromium erases
the accent alone but a whole emoji, flag or ZWJ cluster. The Backspace undo
counts its steps with `HSE_BackspaceSegments` and the family of the focused
control (`HSE_BackspaceFamilyOfFocus`); any other Backspace count over text the
driver typed, which may hold emoji, must do the same rather than count code
points with `_TextCodepointLength`. The GTK count of Linux `injector.caret_steps()` is a
different table and is wrong in an EDIT. Add a host by measuring it into the
vector file first.

### project-browser-inline-completion-erase

A browser's address bar selects its inline completion after the caret
(« abc|def.com »), and the first Backspace of an expansion only clears it, so
the trigger kept a character. macOS (`Expander.erase_count_for_field`),
Windows (`inline_completion.ahk`) and Linux (`injector.erase_count_for_field`)
read the focused browser field's selection when a replacement fires and send
one more Backspace (`inline_completion_erase_vectors.json`). Linux asks the
resident AT-SPI focus worker with an `S<n>` request (an `R<n>` barrier reads
no selection); it answers the selected length from offsets, never text, and
the injector's `send_backspaces` is the one erase choke-point of every
replacement, templates included. Windows templates ask through
`_HsTplInlineCompletion` before their executor's erase. Windows never reads it in the key
callback: the UIA worker answers and the deferred output owner of dispatch.ahk
(the terminal one, unpaced, with its native capture) types the expansion. A
Chromium page (`Chrome_RenderWidgetHostHWND`) is not read. On Windows a typed
★ replaces the completion, so only a trigger ending on a still-completing
character lost one. Action: any new erase path counts through the same
vectors rather than the trigger length alone.

### project-hotstring-cascade

`hotstrings.cascade_max_arrows` (1 to 10, default 3) lets the text a hotstring
produced complete further hotstrings: `chatg` > `chatgpt` > `ChatGPT`. It counts
ARROWS: 1 is a single expansion (no cascading), 2 allows `a` > `b` > `c`. It
replaced `cascade_depth` (0 = off, n = n more links) in config schema v14, which
maps an old n to n + 1 and renames the leaf (`map_value` refuses overlapping
from/to sets, so the value goes integer > text > integer). The bounds live in the
manifest presets, the schema, the shared Lua engine and the Windows engine;
`test-cascade-arrow-bounds.cjs` pins them together.

The chain is resolved BEFORE anything is typed, on a virtual copy of the buffer,
and goes out as ONE edit (one SendInput burst on Windows, one replacement
transaction on macOS, one `injector.inject` on Linux). That is the in-engine
re-feed the SendInput contract (`hotstring-output-is-final`) needs: no output
ever returns through the watcher, no keystroke can land between two bursts, no
intermediate text shows, and the Linux Undo restores what was typed (the net
result's `trigger` is the erased typed text, not the first rule's). The shared
`cascade_vectors.json` corpus pins "one expansion per chain" on the three
drivers. Do not turn it into a second burst sent after the first; that
reintroduces the interleave the atomic burst removed.

Each link is chosen by the same matcher a typed key goes through (shared engine
`select_match`, Windows `HSE_FindMatchAtEnd` + `_HSE_PrepareDispatchDecision`,
macOS `would_fire`/`resolve_terminator_match`), so word boundary, case mode and
no-op rules apply unchanged. Rules, identical on the three drivers: a rule fires
at most once per chain, keyed on its trigger case-folded plus its completion
kind (this is what ends the 124-odd shipped replacements that end with their own
trigger); a `final_result` link ends the chain and a `final_result` first rule
starts none; only plain literal text is a link (a replacement with Send syntax
or key directives, a raw callback, the repeat rule and every private
personal-information hotstring are not). A link whose reference character was
produced by an earlier link is inside any expansion delay; one reaching back
into typed text keeps its delay (Windows gates it with the real time of the
typed key, Linux and macOS with the buffer times and the keystroke pause). The
tooltip preview still shows only the first rule's output.

End character: the character that completed the first rule (Space, Enter...) is
carried through the whole chain whatever its delimiter's "consumed" choice
(`[hotstrings.terminator_consume]`), so the chain gives the same text either way.
An end-character link takes it as its own terminator; a link that would swallow
it (an auto link whose trigger reaches it) ends the chain, so the typed
character always lands after the final text. It is then typed once, or
swallowed once when its delimiter is consumed (the magic key ships consumed:
`fb` + magic key gives `Facebook` with nothing after). `fb` + Space with the
abbreviation and brand packs gives `Facebook ` (consumed Space: `Facebook`).
An auto first rule has no end character, so only auto links follow it. The
Lua drivers keep the carried character in `cascade` (shared engine) and
`plan_cascade` (macOS), Windows in `_HSE_PlanCascade`.

Word boundary, measured 2026-10-25: `is_word` is a per-entry flag (the TOML
field and the editor's "only at word start" box). A trigger with it set never
fires after a word character, in a chain or typed; one without it (the default
of a new personal entry) may fire mid-word, again in a chain or typed. So a
user's own `ok` > `OK` fires inside `facebook` only when it is auto AND not
word-start-only, exactly as when `facebook` is typed by hand; the shipped `ok`
is `is_word = true` and end-character, so it never does. The cascade adds no
firing a typed word would not already have. The shipped catalogue measured
2026-10-25 (2994 loaded mappings): 145 outputs end with their own trigger, case
aside (the guard), and 147 distinct (rule, other trigger) pairs end with another
trigger, but 141 of those triggers need an end character AND a word boundary
before them (`Docker` ends with the word-bound trigger `r`), and the other 6 are
identity masks (`prochaine` > `prochaine`) that never fire.

### project-hotstring-output-templates

`template = true` on a personal hotstring turns its `output` into a template
(`{clipboard}`, `{date:YYYY-MM-DD}`, `{key:mod+v}`, filters, blocks); every other
entry keeps literal braces. `packages/features/hotstrings/catalog/common/template_variables.json` is
the one registry (variables, filters, limits, key names, refusal vocabulary,
per-OS availability, preview samples, examples) read by the Lua engine
(`packages/features/hotstrings/src/common/template/`), the JavaScript port of the editor
(`common/ui/hotstring_template*.js`, registry script generated by
`codegen:hotstring-template-registry`) and the AutoHotkey port
(`packages/features/hotstrings/src/windows/engine/template/`); all replay
`template_vectors.json`, so a grammar change starts with a vector. The registry's
`locales` section (dates and numbers per language) is written by that codegen
from the pinned Node's CLDR data: a Node bump can change it, so regenerate it
with the bump and never edit it by hand. Three traps:
`common/ui/*.js` classic scripts are ES modules under `require` (load them in a
`vm` context); the editor script is cut at the `15/ Event Wiring` marker by the
model tests, so template helpers `saveEntry` and `initData` call stay above it
and read the page's globals lazily; the personal TOML reader returns a FIXED
field set, so a new entry key must be added to `parse_entry`, the writer and
`personal_model.lua` (`OWNED`, `OWNED_ORDER`, `REMOVABLE`, `same_entry`) or it is
silently dropped on the next editor save. Drivers refuse a template entry with
`executor_missing` until their loader sets `LINUX_TEMPLATE_EXECUTOR` (Linux: set,
`hotstrings/engine/template/runner.lua`) or `MACOS_TEMPLATE_EXECUTOR`;
`packages/features/hotstrings/docs/hotstring-templates.md` holds the provider, env and executor
contract. A render refusal (an empty `{clipboard}` is `empty_value`) types
nothing and shows the translated `hotstring_template.refusal.*` notice on all
three drivers; macOS once only logged it, so a new refusal path must reach the
notice, not just the log. Linux traps: the daemon's `main()` is at LuaJIT's
upvalue budget and
`tests/support/main_startup_fixture.lua` allows only listed `require`s while
`main` runs, so the template runner is required inline in the fire branch and
never from the startup or shutdown path (pending waits die with
`TimerScheduler.cancelAll`); `behaviors.json` pins `ergopti_hotstrings.lua` by
hash, so a daemon edit needs the owner receipt reviewed and regenerated
(`codegen:feature-inventory`).

### project-final-result-leaves-the-matcher

A `final_result` entry stays final on every driver, three separate rules
(`final_result_vectors.json`, 216 combinations plus explicit vectors). One: its
output leaves the matcher: Windows `_HSE_ForgetFinalOutput` at all three commit
sites (`HSE_ApplyExpansion`, the terminal and Notepad owners), macOS
`commit_suppress_rescan`, Linux `engine:reset`. Windows alone kept the output, so
a personal `sru` > `SRU` was matched case-insensitively by the bundled `sru` on
the next Space. Two: a final entry whose output equals the typed text wins with no
edit and claims that text against the very next end character only
(`HSE_FinalNoOpPending`, `_final_noop_pending`, macOS `final_noop_buffer`); a
longer word typed on still completes its own trigger, so never wipe here. Three:
an immediate entry yields to a final end-character entry of strictly higher
priority that is not shorter (`final_end_outranks`), or it fires first and priority
never applies. A non-final end-character entry still loses that race on purpose.
A case-sensitive personal entry is an exact match: a typed `SRU` does not match a
checked `sru`, so the bundled correction still applies to that typing.

### project-hotstring-collision-order

Maintainer decisions 2026-12-04 and 2026-12-24, identical on the three engines and the Studio
port (`shortcut_typing.js`), pinned by `collision_priority_vectors.json` and the
`collision_vectors` of `vectors.json`:

- Order of the candidates of one path: trigger length descending, then effective
  priority (entry > section > file > source tier of `priority.json`) descending,
  then group order, then registration order. Windows `_HSE_Beats`
  and `HSE_MappingsForTail`, the shared bucket sort in `matcher/init.lua`
  (`seq` is the registration order, which the loaders build in group order) and
  the macOS `registry.sort_mappings`. `is_word` is a filter, never a tie-break:
  macOS had an extra `is_word` key between priority and group order, removed.
- Across the two paths of one keystroke: an end-character winner beats the
  immediate winner by a strictly longer trigger, or at equal length by a
  strictly higher priority; a full tie stays immediate (`_HSE_EndCharBeats`,
  shared `end_beats_auto`, used by macOS `expand_typed`, `resolve_magic_action`
  and `pick_cascade_step`). The immediate entry fires on its last letter before
  the end character exists, so the only reach priority has over it is the
  hold-back of `project-final-result-leaves-the-matcher`.
- Across keys: a hotstring fires at once and the letters typed are kept while a
  longer one that contains it can still complete on them
  (`matcher/longer_match.lua`). That one is then matched on those letters, and its
  edit erases what the screen shows since they diverged. The record is `_raw` in
  `matcher/init.lua` (Linux), `matcher/longer_over.lua` (macOS, from the
  registry's own arbitration) and `expander/longer_match.ahk` (Windows). It ends
  when the buffer no longer reads what the last key left. Only a hotstring that
  fires pays for it: 35 of the 3,371 immediate ones of the recommended catalogue
  have a longer one. The text they are searched in is built once per registry:
  15 ms under Wine for 12,000 triggers, which the first hotstring of a session
  paid with its key held. Windows makes it between two keys
  (`HSE_LongerIndexPrepare`), where a key interrupts it. Lua takes 6 to 9 ms and
  nothing interrupts it there, so moving it would only move the pause. Windows used to hold an end-character rule back for good as
  soon as an immediate trigger could follow it; that rule and its prefix index are
  gone. A result that cannot be taken back (action, pressed key, template) waits
  instead: `_held`, `longer_over.lua` `wait`, `longer_match.ahk`
  `HSE_LongerWait`. The key that rules the longer ones out fires it, and what was
  typed since is typed back after its output. Lower layers (repeat, dictionary,
  typography, reminder) stay out meanwhile.
- Two traps of that rule. The macOS magic key has its own path
  (`Expander.expand_magic`), so a corpus replayed only through `expand_typed`
  proved nothing for « coeur★ »: the macOS replay runs each vector a second time
  with the longer trigger's last letter as the magic key. A Windows preview
  simulates a key on the live state: whatever record a key changes must be cloned
  and restored in `HSE_PreviewNextDecision`. Every engine's replay now asks the
  preview before each key and compares.
- Masks: the winner whose replacement equals the typed text (`prochaine` >
  `prochaine`, `accuei` > `accuei`) wins with no edit and blocks every lower
  candidate, typed or in a cascade link. Only an immediate FINAL mask claims its
  text against the next end character. macOS returns the reason `noop` (or
  `noop_final`) and every caller stops on `Expander.is_mask_reason`; the shared
  `best_match_at` returns the mask with `is_noop`. A word-start mask at an unknown
  buffer start cannot match, so a lower mid-word rule fires there on every OS.
- Collision report (2026-12-07): every load logs one info line naming the
  overrides (one folded trigger and completion kind, different outputs, two
  sections) and the masks, winner and reason first, through
  `packages/features/hotstrings/src/common/matcher/collisions.lua` (Linux after the catalogue
  load, macOS after the boot's final sort) and its Windows port
  `matcher/collisions.ahk` (a one-shot timer after registration or the last
  deferred slice); private entries never reach it. All three and the CI gate
  `test-hotstring-catalogue-collisions.cjs` replay
  `collision_report_vectors.json`. A shipped override fails CI unless
  `catalogue/collision_allowlist.json` lists it with its reason.
- Known residual difference: Windows treats an identity end-character rule
  completed by a CONSUMED delimiter as an edit (it eats the delimiter,
  `_HSE_IsLiteralNoOp`); the Lua engines treat it as a mask and leave the
  delimiter. Both block the lower rules.

### project-hotstring-output-tokens

A TOML output is a small grammar (`{Left}`, `{Left 2}`, `{U+27C3}`, `{{}`), one
shared rule read by `common/platform/input` `parse_output` and Windows
`SendKeysParseOutput`, pinned by `output_token_vectors.json`, over the keys of
`send_keys.json`. It is not AutoHotkey Send syntax: `+ ^ ! #` and `{Ctrl down}` stay
text on purpose, or one OS would run what another prints. Registration resolves
it: an output with no key becomes its characters (so the matcher, casing and
cascade see them), one with a key stays a key output. Windows' one owner is
`HSE_RegisterFromTomlFlags`; `{Text}` covers the rest of a Send, so text beside a
key goes out through `SendEscapeLiteral`, and so does a replayed end character,
where `!` would otherwise press Alt. Linux keeps `injector.inject` text-only and
plays key outputs through `inject_tokens`, because a prediction holding the
characters `{Left}` must type them. After a key output each driver forgets its
buffer and the AI context, and Linux drops its Undo. Every driver previews a key
output's typed text; on Windows the decision carries it as `PreviewOutput`, since
its Replacement is a Send string. Withholding that row hid the time gate too: the
maintainer's `gcm★` showed nothing, and a magic key pressed while waiting for the
bubble was refused past the delay (`preview-key-output`).

### project-hotstring-delay-architecture

Typing delays live in shared timing constants with explicit per-driver
interpretation. Do not introduce a second driver-local default.

### project-hotstring-expansion-delay-definition

The expansion delay is the time between the LAST LETTER OF THE INPUT and the
EXPANDER, to decide whether to give the output. The expander is the magic key
when the trigger ends with it (the last letter is then the one before it),
otherwise the end character that completes the trigger; for the Space tap-hold
the expander is the key's press, not the release that decides the tap. The
reference is always the character typed immediately before the expander, with
its key-down tick as the start and the expander's key-down tick as the end.
Windows builds it with `HSE_TimeGateReferenceChar` and passes the press tick
(`TapHoldRollTapDownTick`); macOS measures the preceding-key interval; Linux
reports `expander_gap_ms`. The vectors in
`packages/features/hotstrings/tests/common/unit/time_gate_vectors.json` are replayed by all
three drivers. Parity pinned by those vectors: the configured seconds are rounded
to whole milliseconds and compared with the elapsed whole milliseconds, the exact
deadline instant fires and one millisecond later does not, a delay of 0 is no
gate, and a missing reference time fails closed. Where a registered rule uses
that gate, all three owners support the shared complex-key multiplier and carry
policy (`complex_key_delay_multiplier`, `complex_key_carry_ms` in the shared
timings catalogue). The expander's own complexity widens its gate; complexity of
the preceding reference only carries within the configured interval. Do not
restore the obsolete claim that this widening exists only on macOS.

The pure time-gate and repeat corpora do not establish every caller's timing
policy. Windows' transient repeat has no `TimeActivationSeconds`; Linux tries
repeat after rejecting an expired ordinary result; macOS separately bounds its
fallback through `STAR_TRIGGER` while validated explicit star mappings bypass
the speed gate. The intended common repeat policy is not established by those
implementation choices. A timing change must inspect public admission and
candidate-refusal/fallback ordering, not just rerun the pure helper vectors.

### project-hotstring-case-flags-are-orthogonal

Case conformity, case sensitivity, and ending-character behavior are independent
flags. Preserve them independently through parsing, caching, and dispatch.

`is_case_sensitive` alone registers a literal that still folds case on every
driver. Two such literals that differ only in case (`"êé"` = `œ`, `"êÉ"` = `Œ`)
are one rule there: the first written answers both casings. A case pair that
means two outputs needs `is_case_sensitive_strict = true` on both halves, as
the Windows dead-key registrar's `C` flag gives it. The Linux test
`test_circumflex_dead_key_case.lua` refuses any such fold pair in the shipped
catalogue.

### project-shifted-comma-case-variants

The uppercase form of comma/apostrophe/period variants uses the configured
non-breaking-space prefix, never a plain ASCII space; the prefix is part of
matching semantics and protects emoticons such as `:D`.

### project-hotstring-deferred-rank

Equal-length, equal-priority collisions fall back to the registration sequence
(`Spec.Seq`, `_HSE_Beats`), never to the insertion time. Windows registers the
autocorrection and the emoji and symbol sections after ready through
`HSE_DeferRegistration`: one call per segment, each reserving its own sequence
block at its boot position, so the text expansion, the dynamic hotstrings, the
repeat key and the personal files keep losing the ties they lose inline. A slice
(`[hotstrings] deferred_registration_slice_ms`) reads the clock after every row
and runs as one registry transition: per-spec projection invalidation after
ready (a tooltip hide and a render per spec) made the emoji slices 4-5 times
slower than inline and 40-50 ms long. A queued item must stay small: a Windows
companion registers one row per item (the elision guards one letter each), and a
slice is timed up to its Critical release, not after it, or a timer queued
meanwhile is billed to it. Action: anything else moved after ready
must reserve its block the same way; a registry clear drops every block, so a
pending job stops instead of registering into the new registry;
`(hotstring-deferred-rank)`, `(hotstring-deferred-slice)` and
`(autocorrection-deferred)` pin rank, budget and table equality. The prefix
catalogue is built from the cache, not the registry, so it is complete before
the rows land.

### project-hotstring-live-rebuild

Section and category toggles rebuild the custom hotstring registry in-process,
with no reload-only exception: the Ê dead key and the « … » rule are HSE
raw-callback hotstrings `RegisterAllHotstrings` re-registers, and its
`UserHotstringsInit` follows the published gate for the programmable hotstrings
(the conservative blocklist that still reloaded them went on 2026-12-12). A new
section that registers outside `RegisterAllHotstrings` must be made rebuildable,
not given a reload path back. A submenu's « check all » / « uncheck all » follows the
same rule (Windows `_ConfigCommitHotstringIntent` + `_HS_SelectionAppliesLive`):
until 2026-10-17 every bulk click reloaded the Windows driver through the scope
journal, which takes minutes on a real setup, and every click queued behind it
was refused. A bulk selection switches only the sections its own submenu draws:
never an extension's bound section (Ergopti's magic-key `replace` and repeat
corrections), never the programmable `hotstrings.dynamic.user_code`, and the
Hotstrings menu has no whole-tree « all sections » row (it enabled every
language pack at once).

### project-personal-folder-skips-writer-backups

Every `.toml` under the personal hotstrings folder is a source, but the scoped
writers back up each owned file beside itself as `<stem>.backup-<stamp>.toml`.
Discovery skips that reserved name on all three drivers through the generated
`PersonalFileIsBackup` / `personal_files.is_backup` (single source:
`personal_files.json` `backup_infix`); a scan that misses it loads each copy as
a duplicate source and the next reset backs up the backups.

### project-hotstrings-master-tick-reads-the-engine-gate

The Hotstrings switch's tick must read the state the engine gates expansion
on, never « every category on »: the wizard's recommendation opens one section
of one category. Windows reads `category_enabled.hotstrings`; macOS reads
`hotstrings.enabled` (`state.keymap`), which starts or stops the typing engine
through `KeymapLifecycle.ensure_started`/`ensure_stopped`, so off silences
personal and dynamic hotstrings too, and AI predictions ride the same taps;
Linux stores no flag, so its tick is `hotstrings_config.any_enabled()` or the
dynamic master, and off closes every gate plus the dynamic master (on is
`enable_all`). On Windows and macOS the categories keep their choices under
the master, and each submenu's « check all » is the row that switches them.

### project-hotstring-language-packs-and-opt-in

Language-specific hotstrings live in `packages/features/hotstrings/catalog/common/catalogue/<language>/`
and are declared in `_index.toml [languages]`; each file loads as the group
`<language>_<stem>` (config, manifest and menu key). Resolve bundled TOML paths
through the driver's single helper, never by concatenating `<cat>.toml`. Every
bundled section ships disabled, so an absent per-section state means "manifest
default": macOS and Linux persist an explicit `true` on enable rather than
clearing the key.

### project-hotstring-typed-languages-and-disabled-entries

« Je tape aussi en » (`hotstrings.typed_languages`, per application
`typed_languages_apps`) and « Ne plus jamais corriger » (`disabled_entries`)
have one owner, `packages/features/hotstrings/src/common/language_conflicts.lua` (Windows
twin `language_conflicts.ahk`), and shared vectors in
`packages/features/hotstrings/tests/common/unit/language_conflicts_vectors.json`. A catalogue
entry tagged `conflicts = [...]` is skipped by the matcher while one of its
languages is typed in the window in front: the mask is read again only when the
foreground window changes, so a language change needs no reload. The tags
come from `tools/build/tag-hotstring-conflicts.cjs`; a word list that declares `forms`
(English) also counts possessives, contractions, closing punctuation, capitals and
frequent names. A dictionary alone missed « ship's » → « shicts » and « president's » →
« presiden't s » until 2026-12-23: `test-hotstring-english-words.cjs` types whole books. A
mask saves a rule only when it completes on the same key (`iraqi` over `qi`, never `qatar`
over `qa`). Windows hand-codes some rolls (`nt'`), which carry no tag: the generated masks
of `rolls.english_words` reach them, a tag does not. A disabled
entry is keyed `group/section/trigger`, with the trigger as written in the
catalogue (`source_trigger`, not a case variant), and is skipped by the loader,
so turning one off or back on must reload its group (Windows
`RebuildHotstringsLive`, macOS `reload_toml`, Linux `config.reload`). Only ids
matching `^[a-z0-9_]+$` form a key: personal and extension-pack entries are never
offered. The menu rows come from `language_menu.lua` (Windows
`menu/ui/builder/language_rows.ahk`); the hotstring settings window turns an
entry back on through the same write path (`enable_entry`). macOS publishes the
settings before the groups load at boot (`init.lua`), otherwise the first load
ignores the disabled list.

An entry its languages keep out fires again where the sentence is in another one
(`matcher/sentence_language.lua`, Windows twin `expander/sentence_language.ahk`): two function
words of French before it, or one right before it, and none of English
(`function_words.json`, written by hand). It is asked only of an entry that matched and
is kept out. Measured on the corpus texts (`test_sentence_language_texts.lua`): of
68,000 English words at risk, one is released, in a French book title; 77 % of the
French corrections come back. One word further back is not enough: « Las Vegas hotel ».
A word in capitals is no evidence: « UN operations ». The macOS gate test replays the
shared `match` cases since 2026-12-24; before, only Windows and Linux did.

### project-hotstring-application-scope

`hotstrings.disabled_apps` (nothing fires) and `hotstrings.personal_only_apps`
(only what the user wrote fires, as Circut's « Packs exclus ») have one rule,
`packages/features/hotstrings/src/common/catalogue/app_scope.lua` (Windows twin
`hotstrings/engine/catalogue/app_scope.ahk`), and shared vectors in
`packages/features/hotstrings/tests/common/unit/app_scope_vectors.json`. Personal means the
user's hotstring files, `personal_info.toml` tags and prefixes, and their code
rules; the catalogue, the language and extension packs, the dates and the repeat
key are not. The stricter list wins. The question is asked of each candidate, so
a silenced pack entry leaves its place to a personal one. Dates, `@` tags, user code
and the repeat key are no mapping and never pass the matcher's gate: each asks the
scope itself, or it keeps firing in a listed application, as macOS did until
2026-12-22. The dictionary has its own list. Both keys are additive with an empty
default, so no migration step exists.

### project-layout-extension-bound-hotstrings

Distance reduction, SFB reduction, rolls and the magic key's `repeat_corrections` section live in
the Ergopti layout extension (`packages/layout/layouts/catalog/common/ergopti/hotstrings/`),
bound by `[extension.hotstring_bindings.<stem>]` to their historical category,
feature section and common tier, so preference ids never change. Binding
`source = "common"` identifies the historical priority, not the directory.
The separate `french/distancesreduction.toml` stays a bundled language category.
Resolve their
file through the bound-source owner (`HotstringsBoundTomlPath`, macOS
`ExtensionPacks.route`, Linux `route_bound_sources`), never the shared folder;
the Windows TSV cache must not compile them. "Installed" is discovery: the
manager's committed generations plus the shipped Ergopti `{ pack = dir }` root,
placed after them so a stale generation cannot hide the bindings. Every install
shape must therefore carry `packages/layout/layouts/catalog/common/` below the driver root: a
Linux checkout install copies it through `install/layout_registry.sh` and the
Nix flake copies it too; any new packager needs the same step. A binding
replaces only the driver's own file: the user's same-stem copy (Linux user
folder, macOS configured hotstrings folder) keeps the category, or each bound
section it declares, so route with the source's origin, never by stem alone.

### project-word-delimiters-are-config-leaves

All three drivers keep word delimiters in config.toml:
`[hotstrings.terminator_states]` maps a delimiter key to its state (an absent
key is the shared catalogue default; only differences are written),
`[hotstrings.terminator_consume]` does the same for whether a shipped delimiter
is consumed (swallowed by the expansion; only the magic-key slot ships
consumed), and `hotstrings.terminators` is an inline list of
`{ key, char, label, consume }` records for the user's own delimiters, which
carry their consume choice in the record. A consume leaf for a user's own key is
outdated configuration. Linux reads and writes them through
`modules/hotstrings/terminator_settings` (storage.json is imported once): a
save writes only what differs from the catalogue at the last sync, so hand
edits and outdated entries survive, and the Hotstrings scope resets only the
shipped delimiters' leaves (state and consume), keeping the user's own.
Windows derives its two engine strings (`HSE_WORD_TERMINATORS`,
`HSE_CONSUMED_DELIMITERS`) from those leaves and records
(`HotstringsTerminatorStrings`, terminator_records.ahk); a built-in click writes
its leaf through the live configuration writer (`ConfigCommitUpdates`, no
reload) and the strings follow only from the writer's publication callback,
while record edits keep their conditional WAL and reload. The word and consumed
strings an earlier Windows build kept in `[__global__]` of the override file are
moved once at boot (`HotstringsDelimitersBoot`): leaves where a shipped
delimiter differed, records for every other character, then the override file is
rewritten without them; a leaf already stored wins. No driver writes a
`[__global__]` key any more. The shared writer cannot address one
`[[array-of-tables]]` element; both Lua drivers can replace the whole custom
delimiter list through the shared writer, including quoted table-array headers.

### project-hotstrings-self-healing-cache

Grouped hotstrings are canonical TOML plus a gitignored TSV runtime cache, not
versioned generated AHK. Validate freshness and rebuild from TOML when stale.

### project-prefix-index-rebuild-cost-is-cold-disk

Prefix-index rebuild cost is dominated by cold TOML reads. Build from the
already-loaded hotstring cache rows rather than reparsing disk.

### project-the-preview-index-is-file-driven-only

Preview/search indexes are derived only from canonical source files. Runtime
caches must not become an additional content source.

### project-the-bubble-never-offers-a-doubling

The maintainer ruled that no driver previews the magic key's doubling (the
repeat fallback, `x★` → `xx`): it is available after almost every mid-word
letter, so its row was constant noise. It still fires. Windows keeps it in
`HSE_PreviewNextDecision`, so no lower candidate is promoted in its place, and
`_PrefixCollectCandidates` withholds any decision whose Spec carries
`IsRepeat`. macOS and Linux preview only registry mappings, and the doubling
is an engine fallback outside the registry: never fold it into their preview.
`repeat_corrections` entries (ê → u after a doubled letter) are not doublings.

### project-the-windows-time-gate-times-every-observed-key

Every Windows hotstring loaded from TOML is time-gated: `LoadHotstringsSection`
applies `HotstringsResolve().Delay`, which falls back to the shared 0.75 s
when the section declares no delay.
`_HSE_PrepareDispatchDecision` fails closed when `LastSentCharacterKeyTime`
has no entry for the trigger's previous key, for the preview oracle and for
dispatch alike. Only the layout emulation stamped that map, so with the
emulation off (the W1 neutral layout setting) nothing delayed fired or
previewed. The ungated repeat doubling was the only bubble left, then none
once it was withheld. The prefix watcher now stamps each observed character
through `AppState_TouchLastSentKey` (`hotstrings/engine/matcher/send.ahk`)
before feeding the engine. Action: a new path that feeds the engine a
character already on screen stamps it through that owner. Never write the map
elsewhere, and never push the ring (`_LSCPush`) from the watcher: the emulation
has already pushed that character. A hotstring callback therefore reads what was
typed from `HSE_Buffer`, never from the ring: without the emulation the ring
holds only what the last expansion wrote, and the « ê » key judged « même » on
it (« m✅e »).

### project-a-driver-that-types-also-types-into-its-own-keystats

Synthetic text can re-enter metrics and preview hooks. Filter by owned provenance
at the shared injection choke point.

### project-dictionary-layer-is-pre-indexed-and-lowest

The offline dictionary layer (`apps/ergoptia/docs/design/dictionary-autocorrect.md`) runs
under the hotstrings and the AI on the three OS: macOS and Linux through
`packages/features/dictionary/src/common/engine/`, Windows through its port
`packages/features/dictionary/src/windows/engine/dictionary.ahk`, both held to
`packages/features/dictionary/tests/common/unit/dictionary_vectors.json`. Its data files are
generated by `tools/build/build-dictionaries.cjs` (`npm run dictionaries:build`,
gate `test-dictionaries.cjs`); never edit `fr.txt`, `en.txt` or
`keyboard_neighbours.txt` by hand, and rebuild French with `--lexique` pointing
at the pinned Lexique4.1.tsv (not committed, 33 MB). Every decision that does
not depend on the typed word is made by the build (frequencies, unambiguous
accent restorations, completion buckets), so a threshold change in
`constants.toml [build]` needs a rebuild and new vectors. Only `@frequent`
words are hashed at load; `@lexicon` shards and completion buckets stay strings
until first use: hashing all 165k French forms cost about a second in Lua 5.4
on the maintainer's machine. A word of any typed language is never corrected,
and a typed language without a dictionary turns autocorrection off in that
window: do not relax this to "guess", a wrong correction of a real word is the
failure users notice.

### project-computers-run-the-phone-word-engine

The phones' word engine (Java WordEngine, its Swift port) runs on the computers
as one Lua port, `packages/features/dictionary/src/common/engine/words/`, held
to the same shared cases (`npm run test:word-context`, `test:word-engine-host`)
on Lua 5.4 (macOS), LuaJIT (Linux) and the Windows words host
(`words_host.c`, built by CI from the pinned Lua; `vendor/words_host.exe`).
A rule changes in Java first (the corrector session owns it), then here; a
replay answer that differs fails. The computers download the same packed word
files a release publishes for the phone (`word_downloads.json`, size and
SHA-256 checked, `packed.lua`); a build no release published downloads
nothing, so the shipped dictionaries above keep answering until every
language written has its words. Mistakes are weighed by the keys of the
layout in use: a layout the driver types by its id in `word_keyboards.json`
(generated from the layout sources and `physical_keys.json`), else what each key
of the system's own layout types now, read once per change of layout. An unlisted
layout of the driver gives no neighbor at all rather than a guessed one. A correction taken back by Backspace keeps the typed word
(`undo_record.undone`).

Windows asks the host on a named pipe (`words_host.ahk`), because ShellRunner
gives a running child no stdin. Three rules keep typing safe there:

- The key only queues the request; the answer comes on a timer turn, about 10 to
  40 ms later under Wine, and is typed only if the buffer still reads the text
  asked about plus the end character (typography may have put its no-break space
  before it) in the same input context. Nothing on the key path waits.
- The pipe is non-blocking on both sides of a request: a host busy loading a
  language (1 to 2 s) takes no bytes, and a blocking write would freeze typing.
- The client believes the pipe only when its server is the process it started,
  and the host serves only the driver's process id.

A key that sends waits for its answer (`WordsHost.AnswerWithin`, at most
`[adapters] word_host_send_wait_ms`), the only wait on the key path: after Enter
nothing can be erased. A Backspace after it gives back the word without the
Enter, which could send the text again. On the three drivers the hold is refused
first by what is cheap to read (setting, trigger, preview, completion), so a key
with nothing to correct keeps its native path.

The old dictionaries still load and answer until every language written is
loaded; what must happen before they go is in
`{ergoptia.docs}/design/dictionary-autocorrect.md`, « Retiring the dictionaries ».

### project-grammar-rules-are-shared-data

A verb's agreement with its subject is data, not code: the `conjugation_`
lines of a language in `packages/features/dictionary/catalog/languages/context.toml`
(subjects by person, whole verbs, endings with the lemma or stem they need,
and when a subject is none). `Conjugations.java`, `Conjugations.swift` and
`grammar/conjugations.lua` read them alike; a language without those lines is
left alone, so adding one is a data change plus cases. The engines decide only
once the next word is known and answer the kind `grammar`; a slip that wrote
another word wins over it (« s’il vois plaît »). The phones judge ended words
again, then the last one once more when an earlier one changed (« les voiture
son rouge. »); the computers' service asks the word before the last one again
at each end of word and takes a `grammar` answer or one between words that
sound alike (`is_alike`), then the last one once more as the phones do. A dot
or a colon waits there for the space or the line after it. After « / » a line gives
the second mood (« fasses »), which `conjugation_second_after` calls for;
`noun_subjects` reads « la voiture » as « elle »; `bound_by` names up to four
words, `^` for the start of a sentence. What only the rules find right stays
however seldom it is written (« il faut que je voie », « les photos que j’ai
prises »): without that, a rare right form lost to a frequent one. Each engine port must take every
rule: corrector-2 reached Java and Lua but not Swift, and the iOS replay stayed
red until it was ported. A Linux container replays Swift too with the
swift.org toolchain on PATH (`test:word-context` uses it when `swift` runs).

Windows asks the host on a named pipe (`words_host.ahk`), because ShellRunner
gives a running child no stdin. Three rules keep typing safe there:

- The key only queues the request; the answer comes on a timer turn, about 10 to
  40 ms later under Wine, and is typed only if the buffer still reads the text
  asked about plus the end character (typography may have put its no-break space
  before it) in the same input context. Nothing on the key path waits.
- The pipe is non-blocking on both sides of a request: a host busy loading a
  language (1 to 2 s) takes no bytes, and a blocking write would freeze typing.
- The client believes the pipe only when its server is the process it started,
  and the host serves only the driver's process id.

The old dictionaries still load and answer until every language written is
loaded; what must happen before they go is in
`{ergoptia.docs}/design/dictionary-autocorrect.md`, « Retiring the dictionaries ».

### project-hotstring-reminder-is-memory-only

`hotstrings.reminder_mode` (off, reminder, strict; off by default) names the
trigger of a text typed by hand, and in strict mode erases that text. Rules that
must hold on the three systems:

- The reverse index and the policy are shared
  (`packages/features/hotstrings/src/common/matcher/opportunity.lua` and
  `reminder.lua`); Windows ports them (`opportunity.ahk`, `reminder.ahk`). The
  vectors `opportunity_vectors.json` are replayed by the three suites.
- The index is asked only when white space ends the text, never at a letter, and
  is built only when the setting is on.
- Only an unbroken run of typed keys counts. An expansion, a paste, a caret move
  or any buffer change the driver did not see typed ends the run.
- The typed text lives in memory only: never logged, stored, or sent to a
  notification history. That is why the notice is a banner (or a transient
  private `notify-send` on Linux) and not a Notification Center entry. The typing
  tooltip was refused because the next key closes it.
- Strict erases only where the count and the undo are known. Terminals (Ctrl+Z
  suspends the program), Enter and Tab, the Windows 11 Notepad editor and a
  browser address bar with inline completion get the reminder alone. An unread
  field gets nothing.
- An erase the user undoes (Backspace at once, or the application's own undo)
  pauses that trigger, otherwise strict mode would fight the user.

### project-typography-is-asked-last-and-keeps-its-own-text

Typography while typing (`docs/design/typography.md`) is one engine with ports,
not catalogue entries: Lua in `common/hotstrings/engine/dynamic/typography/`, AutoHotkey in
`packages/features/hotstrings/src/windows/engine/dynamic/typography/`, TypeScript in `hotstrings-web`, all held
to `typography_vectors.json`. A driver asks it after the hotstrings, the repeat key
and the dictionary, and sends its edit as an ordinary hotstring result. Two traps:
the hotstring buffer forgets text while the caret stays (three seconds' pause, a
final hotstring, Enter), so every such reset calls the layer's `hold`, and every
caret move its `forget`; and a no-break space counts as a letter for the matchers,
so after `«` and its space the buffer restarts at a word start (`opens_word`). The
settings leaf is `active`, because Windows reads a section with an `enabled` leaf
as one alpha feature. A rule change goes to the three engines with a vector. The marks
are data, per language: “ closes in German, so never test a quote against a fixed
set, use the engine's `before_opening` and `before_closing`.

### project-magic-key-space-lives-in-the-undo-record

The space after a hotstring the magic key expanded (`hotstrings.magic_key_space_enabled`)
is one shared rule: `src/common/matcher/automatic_space.lua`, its AutoHotkey port
`expander/magic_key_space.ahk` and the phone keyboard's, all held to
`automatic_space_vectors.json`. Traps:

- It ends the expansion's own output (Linux: the replayed terminator; macOS and
  Windows: the text of the plan), never a second burst. The hotstring's own text
  and the fire log stay without it.
- What the next key does to it is kept on the Backspace undo record
  (`_undoable`, `HSE_Undoable`), present even with the undo off. So whatever voids
  the undo voids it: a new event that moves the caret has nothing else to clear.
- The first Backspace removes the space and restarts the undo's window; the next
  one undoes the expansion.
- Enter submits the line, so the space goes before the application reads the key:
  Linux erases while the hook holds it (`on_consume`), Windows through the end-key
  hotkey, macOS by the terminator replay. Windows 11 Notepad keeps the space.
- A computer reads neither the text after the caret nor the kind of field: the
  cases of the shared file that need them are left out by name, and terminals and
  code editors by the dictionary's list. The language of the signs is
  `hotstrings.typography.language`.

## Configuration and serialization

### project-config-v2-refactor

The v2 configuration schema is canonical. Driver-prefixed legacy sections such
as `[ahk.layout]` are invalid; migration must remove them after preserving valid
canonical values, not keep logging the same startup error forever.

### project-config-versioning

`config.toml` carries `[_meta] schema_version`, read at boot by every driver
against `common/settings/data/config_schema/migrations.toml` (ADR-009). Renaming,
moving or retyping a config key ships a registry step in the same commit, with
a corpus case each named driver replays. Retired keys reported by the explicit
cleanup remain on disk until that cleanup; boot migrations and ordinary saves
preserve them (ADR-009's retirement exception). Readers drop the old spelling
at once. Invalid schema stamps retain strict boot and session-write refusal, and so does
a stamp below the registry's `oldest_version` (v20, what 1.0.9 wrote; the
v12 of 1.0.0 to 1.0.6 and the v16 of 1.0.7 and 1.0.8 climb through 1.0.9,
which the notice names). Raise it only to the schema of a public release that
still climbs every older public schema, and point the
`config.read_only.older_schema` bridge and the compiled-upgrade pin
(`tools/test/fixtures/windows-upgrade-prior.json`) at that release. A file
with no stamp is treated as current (maintainer decision 2026-11-01, so a
hand-written file keeps working): no step runs and the next save stamps it.
Otherwise a writer stamps only a file it creates; an existing file
keeps the stamp the boot migration gave it, or its remaining steps are skipped.
The Windows full save is the one exception: it always writes the current
version, which is safe only because it runs after the boot migration and never
in a read-only session.

### project-slot-rename-carries-its-parameters

An action parameter is keyed by its binding, `keyboard__<slot>__<action>`, in
each driver's own section: macOS `[gestures.action_parameters]`, Linux
`[gesture_parameters]` and the still-read `[linux.action_parameters]`. Renaming
a slot id therefore orphans its parameters unless the same step renames the
keys too. Schema v15 did it (squashed since) with one section-wide
`rename_prefix` per retired slot family and section; a prefix op must never let one prefix extend the
other, and an occupied target refuses the migration rather than dropping a
value. Action: any later slot or binding-id rename adds the matching
`rename_prefix` ops, and Windows `config_migrate.ahk` learns a new op kind in
an earlier commit than the first registry step that uses it, because it
refuses an unknown op at boot.

### project-action-id-migration-is-per-key

Retiring an action id stored in config.toml needs one `map_value` op per key
that can hold it, since the op set has no section-wide map. Every driver
parses the whole registry at every boot: measured with the pure-Lua
`toml_codec` (Lua 5.4), the 17 KB registry took 36 ms and v5_to_v6's 42 ops
of six pairs doubled it to 77 ms; listing macOS's 200 keyboard-slot keys as
well would have added about 250 ms. v5_to_v6 (squashed since) therefore
covered gesture slots, tap keys and script-control keys only, and a keyboard
slot naming a retired id is reported as outdated. Action: before retiring more stored ids, add a
section-wide map op to all three interpreters (with Windows runtime tests)
rather than enumerating keys.

### project-a-shipped-per-key-default-becomes-the-users-choice

The Windows tap-hold writer rewrites the whole user file from the merged
in-memory model, and the Linux scope restore writes the preset explicitly, so
any value the shared defaults ship per key is copied into the user's
tap_hold.toml by the first unrelated edit and then reads as the user's own
choice, frozen against later changes of the shared value. That is why no key
ships a tap-hold delay (`[tap_hold.keys.*]` has no `time_activation_seconds`;
every key follows the global delay, the registry's
`tap_hold.default_activation_ms`) and why `[tap_hold.retired_delays]` exists:
tap_hold.toml carries `[_meta] schema_version`, and step `v0_to_v1` of
`packages/features/tap-hold/catalog/common/migrations.toml` (its own registry: the config.toml one
cannot express a delete-if-equal and Windows validates it at every boot)
removes exactly the retired values, once, from a file that was never stamped
and does not carry the old `explicit_delays = true` flag, then stamps it. The
boot edit is line-preserving (Linux: explicit `delete`/`set_if_absent` ops
through `config_migrate.plan_operations`; Windows:
`TOML_BuildConfigDocumentCandidate`), so the user's comments and formatting
stay. Action: do not ship a
per-key default for anything the user can also override; ship a global one, and
when retiring a shipped per-key value, record it as retired and add a migration
step instead of a marker.

### project-outdated-config-entries-warn-never-refuse

An unknown, retired or outdated config.toml entry (a removed key, a value
naming a gone hotkey, action, slot, section or mode, an old-shape value) is
never an ERROR, a refusal, a crash or a rolled-back sync on any driver (the
maintainer rule behind dev.146's `at_hash`). Lua readers route it through
`common/settings/engine/migration/outdated.lua` (`report`, `partition`, `settings_table`,
`manifest_value_fits` with the owner's own rule): one WARNING per entry and
reason, read as absent, left unmarked. The cleanup offers every reported path
even when another reader marks it, and cuts an outdated inline-table member
alone. Windows shares `TomlConfigOutdatedReason` between the loader and
`ConfigUnusedKeysFind`, never counts such a value as a rejected override, and
full saves keep boot-outdated entries on disk for the cleanup. Judge
"retired" only against a published catalogue; before one exists, keep every
choice. Real failures stay fail-closed: an unreadable or malformed file, a
native refusal, and a scope's own post-write candidate still refuse.
Other files (layers.toml, tap_hold.toml, installed.json, storage.json,
api_keys.json, hotstrings_overrides.toml) follow the
same rule through `config_outdated.report_in_file`: one WARNING naming the
file and the entry to fix by hand, since only config.toml has a cleanup, and
never recorded by a cleanup scan. The entry is ignored and the rest of the
file kept; a record the app writes back (installed.json, api_keys.json)
carries such an entry over unchanged, never deleting it. One exception: a key
the app itself wrote and then retired in such a file gets a remedy in the
window. `cleanup_session` takes `companions`, one per file with its owner's
collector; the owner warns through `report_cleanable`. macOS does it for
`[karabiner] enabled` of tap_hold.toml (`tap_hold/engine/retired_integration.lua`,
issue 122), and marks everything else as used: the file is shared, so an entry
one driver does not read may be another's. A file its owner
refuses as a whole must still not stop a driver's startup: the installed
layouts' packs are skipped with an ERROR on all three drivers.

### project-batch-writer-addresses-every-spelling

A macOS menu save sends the whole preference state as one sparse batch, so a
key the shared writer cannot address fails every menu action, not one feature.
A manifest `map` (typed*languages_apps, game_keys_apps, game_chat*\*) is keyed
by a bundle identifier, so the batch carries it as one whole value: a row per
member wrote `com.apple.Safari` as a bare dotted key, read back as nested
tables and reported outdated (macOS 1.1.3), and never removed a member.
Older macOS builds wrote config.toml whole through `codec.encode`, which gives
every empty map its own header (`[hotstrings.delays]`,
`[llm.models.user_models]`), and today's saves still write structured values
(`[metrics.shortcut]`) as headers. `toml_codec/writer.prepare_batch` therefore
replaces a header-held key as one value (header lines and assignments go,
comments stay), leaves a value already held in any spelling untouched, and
matches quoted keys; only a changed key inside an inline table or a root
entry is refused, naming its path. Action: a new writer shape must stay
addressable by the batch, and a whole-table reset in `Preferences.save` must
keep the load-outdated entries below it (`reset_keeping_outdated`). The Lua
codec resolves dotted assignment keys with the same strict quoted-segment
identity as headers. A quoted dot stays literal, while a bare dot defines a
nested table. Dotted parents can extend implicit header parents, but scalar,
array, explicit inline and explicitly declared header values stay closed. A
no-op batch over an unaddressable dotted leaf preserves the exact source; a
changed leaf stays refused until its physical record has a writing owner.
Windows document/config readers still use their flat section model; their
inline-table reader independently supports the common dotted-key contract.

The macOS `[features]` override layer is retired: every declared feature has one
canonical leaf, and a leftover `[features]` table is neither applied nor marked
read, so the unused-key cleanup offers it. `[script]` projects its scalar leaves
through `script_override_projection`; it stays a flat scalar section, tables and
arrays stay unconsumed, and only the `log_level` spelling reaches the logger.

### project-configuration-noop-preserves-the-live-inode

Windows queues a boot full save to settle normalization and schema obligations;
that is not evidence that 347 collected operations changed 347 settings. Its
batch writer must not materialize a missing section for a neutral-value deletion.
After rendering, a byte-identical canonical UTF-8 image is acknowledged without
staging or replacing the live file, and the read cache is invalidated normally.
The existing full-save generation owner still records that acknowledgment.

Both Lua drivers share the fallback no-op check in `toml_codec/writer`: re-read
the exact source before acknowledging identical bytes. macOS performs the same
check inside its native cooperative writer lock and revalidates the symlink
route; lock acquisition and release remain mandatory even without staging.
Explicit writes without a source precondition still publish normally. Source
changes and session fences remain failures. The common typed operations live in
`common/tests/corpus/config_noop/vectors.json` and run in all three suites;
Windows also checks retained modification time, and macOS checks the native
lock and absence of staging/publication.

### project-toml-source-memo-is-pure-and-private

`toml_codec/source_memo.lua` keeps the newest results of
`Codec.decode_with_shapes` and `RecordScanner.scan_records` because one
preferences save used to decode the same config text 17 times and scan it 10
times. Its whole invalidation contract is that the result is a pure function of
the exact text and the listed variant (the header grammar for scans). Adding an
option, global or file read that changes the result requires adding it to the
variant key, or bypassing the memo. Callers always receive a deep copy whose
identity-keyed receipts are re-bound; never return the stored value.

### project-toml-cache-returns-real-booleans

TOML caches return native booleans. Do not compare their values to string
spellings such as `"true"`.

### project-init-json-decode-of-toml

Do not probe TOML by calling `hs.json.decode` under `pcall`; LuaSkin may print the
native decoding error even when Lua catches it.

### project-locale-parity-test

`en.json` is the canonical locale key set. The AHK locale meta-test enforces key
parity, and `tools/locale/check_locales.py --fix` performs manual backfill.

### project-locale-fast-cache

Windows locale TSV is a gitignored, self-repairing cache generated from canonical
JSON. Never edit or version it as source.

### project-config-toml-spacing-is-five-and-three

Five blank lines before a top-level `config.toml` header and three before a
nested one is the house style of both codecs (`EnsureTrailingBlankLines(5)` in
`toml_helpers.ahk`, `codec.lua`), decided by the maintainer on 2026-10-20. Runs
of five blank lines are not accumulation.
`windows/_generated/config_template.toml` follows the same spacing and changes
only through `npm run build:manifest`.

### project-newer-schema-is-read-only

A configuration saved by a newer schema is never downgraded and its unknown keys
are never offered for cleanup: boot keeps the migration refusal, refuses session
writes and posts `config.read_only.newer_schema` (once after boot on macOS and
Linux, on each refused save on Windows).

### project-hotstring-delays-are-offsets-of-the-base

`hotstrings.expansion_delay` (config.toml, default 0.75 s declared once) is the
base a hotstring waits when its section declares no delay; a built-in section
waits its manifest `time_activation_seconds` first (rung 3 of
`delay_resolver.resolve`, see maintainer-decisions.md). The override file stores a category or section delay
as `delay_offset` (signed seconds added to the base) or `delay_unlimited = true`,
never as an absolute `delay`: moving the base moves every override with it. The
UI still reads and writes effective seconds (`delay_resolver.offset_for` and
`effective_delay` convert). Zero cannot be an offset (it means unlimited), and an
offset that cancels the base is clamped to 1 ms, never to 0. The absolute
`delay` and the `[_global]` default of earlier builds are migrated once, keeping
each user's effective delay; shipped `_meta` delays stay absolute. Windows parses
the overrides before config.toml exists, so offsets stay pending until
`HotstringsOverridesBoot`. Pinned by `base_delay_vectors.json`, replayed by all
three drivers.

### project-hotstring-restore-plans-only-inventoried-gates

The « Restaurer les valeurs conseillées » of the Hotstrings menu writes a static
manifest row when a `[scopes.hotstrings]` prefix covers it, but a dynamic
identity (`category_enabled.<group>` without a row of its own,
`hotstrings.groups.*`, `hotstrings.modules.*`) only when the driver's runtime
inventory names it. Windows names the category gates in
`HotstringsUndeclaredCategoryGates`, from the same menu groups and language
packs `HotstringsSeedLanguageCategoryGates` seeds; until 2026-12-21 the restore
listed the language packs alone, and `category_enabled.french_distancesreduction`
stayed off after it. The loader of config.toml kept that shorter list until
2026-12-30: at every start it opened « Unused settings » and offered to delete
this gate, so both now ask the same function. The Lua drivers inventory every
loaded category.
Action: a new hotstring category needs no scope edit, but a new kind of gate
goes through that inventory; `test-hotstrings-restore-recommended-ticks.cjs`
holds what a restore must leave ticked.

### project-wizard-rerun-keeps-user-keys

A wizard rerun reads each folder's existing tap-hold keys: user-owned keys are
locked, backed up and never overwritten, a changed folder retires the prior
intent, and Finish waits for the exact read response. A category created by a
personal-hotstring editor save is enabled; it once took the neutral-off default
of an undeclared section and never loaded (issue #96).

### project-user-llm-profiles-one-envelope

The user's prompt profiles live at `llm.user_profiles` on every OS: the "v1:" +
base64(JSON array) envelope of `packages/services/ai/src/common/engine/settings/profile_registry_codec.lua`
(Windows writes the same bytes). macOS keeps the list decoded in its state and
crosses the disk boundary in `scalar_units` through the KEY_MAP `codec` field,
so its menus never see the string. Its older `[llm.profiles] user_profiles`
array reached the envelope through step `v16_to_v17` of the config registry
(the `encode_value` op, which all three interpreters still know), squashed
since: a file that old is refused, and 1.0.9 converts it. Action: add another
encoded preference through a `codec` on its KEY_MAP row, never a nested map.

## Gestures and keymaps

### project-gestures-reversal-detection

Gesture reversal thresholds differ between x1 and incremental modes. Preserve
the mode-specific accumulated-distance semantics when changing direction logic.

### project-gestures-startup-design

The macOS gesture primer is a wake signal, not a burst benchmark. Do not replace
it with repeated synthetic probes.

### keymap-module-architecture-and-refactor-decisions

Keymap defaults live in the owning keymap module and flow through explicit
injection. Menus and bridges consume those defaults rather than redeclaring them.

### project-magic-key-is-a-character

The magic key is the configured `hotstrings.trigger_char`, never a physical
key (maintainer's decisions of 2026-11-21 and 2026-11-22,
`maintainer-decisions.md`). No key is remapped to it: never reintroduce a
user-chosen, detected or layout-declared physical source. Its layout default and its « ★ (ù) » display live in
`packages/features/hotstrings/catalog/common/magic_key.json`; a driver that shows the magic key
calls the shared display rule instead of substituting ★ itself.

## Personal hotstring editor

### project-hotstring-editor-host-requests

Besides its data and its saves, the shared page asks its host for the clipboard
of a new hotstring, a place to save an export, its own file and, on macOS, the
files of an import. macOS and Linux answer through
`hotstrings/engine/catalogue/editor_requests.lua`, Windows through
`personal_toml_editor_webview.ahk`; each request gets one answer through a page
function. Action: add a request to both, with its case in
`editor_requests_contract.lua` and `test_editor_requests.ahk`.

A clipboard shown to the user goes through `read_for_display()` /
`CB_ReadForDisplay()`, never `read()`: they refuse a password manager's content
before reading it, by the markers the drivers put on their own payloads, and
check again after the read.

Drafts and earlier versions live in `<personal file>.editor.json`, which no
engine loads. Never put a draft in the TOML: engines refuse an empty trigger.

### project-selected-text-opens-a-new-hotstring

`open_hotstrings_editor` reads the selected text before the editor takes the
focus and hands it to the page as an intent with `source: "selection"`. Each
driver reads it with its existing selection owner, never a second capture path:
`hotstrings/adapters/editor_selection.lua` on macOS and Linux,
`hotstrings/ui/hotstring_editor_shortcut.ahk` on Windows. Any failure is
« nothing selected »; with nothing to propose the form opens empty (`source:
"none"`), and an editor already open is toggled.

On Linux PRIMARY outlives its selection and may belong to another window. Take
it only when the focused field confirms a selection through AT-SPI, or when the
field cannot answer and X11 says the focused application owns PRIMARY. Wayland
does not name the owner, so an unconfirmed text there is no selection.

With nothing selected the word at the caret takes its place (`source: "word"`),
read only through accessibility, never with keys. The rule is
`hotstrings/engine/catalogue/caret_word.lua`, mirrored by `caret_word.ahk`, with
one corpus for the three.

Failing that, the last word typed (`source: "typed"`,
`hotstrings/engine/catalogue/typed_word.lua`, mirrored by `typed_word.ahk`). It is
read from the matcher's buffer, which a shortcut or a click empties: every place
that empties it says what that means for the word (`here`, `elsewhere`,
`unsure`, `word_deleted`, `gone`). Action: a new reset passes that argument, and
one whose buffer still holds an erased trigger passes `gone`, or the trigger is
proposed as a word. A text typed in a field nobody classified is withheld. On
Windows the matcher's buffer also holds what is typed in a password field (only
the expansion is withheld there), so never read `HSE_Buffer` for anything shown
or kept without the field's verdict (`SFD_SetVerdictListener`).

VS Code and its forks copy the whole line when nothing is selected, and show an
empty field to accessibility until a screen reader runs. So a field that says
« nothing selected » is believed only when it gives some text, and a copy marked
`"isFromEmptySelection":true` in Chromium's own clipboard format is refused.
