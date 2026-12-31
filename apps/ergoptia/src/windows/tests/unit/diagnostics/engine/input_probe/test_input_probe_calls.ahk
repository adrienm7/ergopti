; tests/unit/diagnostics/engine/input_probe/test_input_probe_calls.ahk

; ==============================================================================
; MODULE: Input Probe Call Tests (Windows)
; DESCRIPTION:
; Everything the two checks do to the window, the keyboard, the clipboard and the
; hook, in order; and what they still do when the driver is paused, or the window
; loses the focus or is closed, at each of these steps. The child
; (platform_child_input_probe.ahk) replaces every one of them, so nothing is sent.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Whole Checks =======
; ===============================
; ===============================

_IPC_Expect(Scenario, Lines) {
	PlatformChildExpect("input_probe.ahk", Scenario, StrSplit(Lines, "`n")*)
}

global _IPC_SEND := "
(LTrim
	start InputProbe Send comparison started (1 repetition(s) per scenario).
	gui <input_probe.title>
	text w560 [field_check.scratch.instruction]
	text w560 [input_probe.field_label]
	edit w560 r6
	text w560 []
	text w560 [field_check.scratch.skip]
	font underline
	on Close 1
	on Click 1
	show w600
	present
	wait 3
	focus
	focus?
	evidence InputProbe send_compare context  key_delay=10 send_level=0 reps=1
	plan 1000/3
	status
	focus?
	clipboard take
	clipboard write
	focus?
	write
	caret 0 0
	focus? x2
	clock
	focus? x2
	level 0
	type Input held
	level 0
	clock
	focus?
	clock
	focus?
	read
	clock
	focus?
	read
	focus? x2
	write
	caret 0 0
	focus? x2
	clock
	focus? x2
	level 0
	type Input held
	level 0
	clock
	focus?
	clock
	focus?
	read
	clock
	focus?
	read
	focus?
	status
	evidence InputProbe send_compare scenario=paste mode=Input n=1 exact=1 lost=0 interleaved=0 garbled=0 timeout=0 return_med_us=10000 settle_med_us=30000 settle_p95_us=30000 settle_max_us=30000
	status
	clipboard restore
	focus? x2
	write
	caret 5 5
	focus? x2
	clock
	focus?
	timer -1
	focus?
	level 0
	type Input
	focus?
	type Event
	level 0
	clock
	focus?
	clock
	focus?
	read
	clock
	focus?
	read
	focus?
	timer 0
	focus?
	write
	caret 5 5
	focus? x2
	clock
	focus?
	timer -1
	focus?
	level 0
	type Input
	focus?
	type Event
	level 0
	clock
	focus?
	clock
	focus?
	read
	clock
	focus?
	read
	focus?
	timer 0
	status
	evidence InputProbe send_compare scenario=rival mode=Input n=1 exact=1 lost=0 interleaved=0 garbled=0 timeout=0 return_med_us=10000 settle_med_us=30000 settle_p95_us=30000 settle_max_us=30000
	status
	focus? x2
	write
	caret 0 0
	focus? x2
	clock
	focus? x2
	funnel input probe 1
	type Input held
	clock
	focus?
	clock
	focus?
	read
	clock
	focus?
	read
	focus? x2
	write
	caret 0 0
	focus? x2
	clock
	focus? x2
	funnel input probe 1
	type Input held
	clock
	focus?
	clock
	focus?
	read
	clock
	focus?
	read
	focus?
	status
	evidence InputProbe send_compare scenario=prediction mode=Input n=1 exact=1 lost=0 interleaved=0 garbled=0 timeout=0 return_med_us=10000 settle_med_us=30000 settle_p95_us=30000 settle_max_us=30000
	status
	success InputProbe Send comparison finished (pass=1).
	on Close 0
	on Click 0
	destroy
	done::1 rows 3 of 1, rival sent 1
	adapters.input_probe_send_estimate_ms
)"
Test("input probe calls: the send comparison, act by act (input-probe-calls)", _IPC_Expect.Bind("send", _IPC_SEND))

global _IPC_HOOK := "
(LTrim
	start InputProbe Hook order check started.
	gui <input_probe.title>
	text w560 [field_check.scratch.instruction]
	text w560 [input_probe.field_label]
	edit w560 r6
	text w560 []
	text w560 [field_check.scratch.skip]
	font underline
	on Close 1
	on Click 1
	show w600
	present
	wait 3
	focus
	focus?
	hotkey on
	callback _IP_HookProc Fast 3
	focus?
	hook on
	plan 1000/4
	status
	focus?
	level 1
	focus?
	inject Event at 1
	level 0
	clock
	focus?
	sleep 1000
	focus?
	status
	focus?
	level 1
	focus?
	inject Input at 1
	level 0
	clock x2
	focus?
	sleep 1000
	clock
	focus?
	sleep 1000
	clock
	focus?
	sleep 1000
	clock
	focus?
	sleep 1000
	clock
	focus?
	sleep 1000
	clock
	focus?
	sleep 1000
	focus?
	status
	focus?
	level 1
	focus?
	inject Event at 1
	level 0
	clock
	focus?
	sleep 1000
	focus?
	status
	hook off 50
	focus?
	hook on
	focus?
	level 1
	focus?
	inject Event at 1
	level 0
	clock
	focus?
	sleep 1000
	focus?
	status
	evidence InputProbe hook_order before=test_first(seen=1,fired=1) during_input(seen=0,fired=0) after=ahk_first(seen=0,fired=1) control=test_first(seen=1,fired=1) changed=yes rehook=yes conclusive=1
	focus?
	success InputProbe Hook order check finished (conclusive=1).
	focus?
	hook off 50
	free 40
	hotkey off
	on Close 0
	on Click 0
	destroy
	done::1 recorded
	adapters.input_probe_hook_estimate_ms
	adapters.input_probe_settle_ms
	adapters.input_probe_step_ms
	adapters.input_probe_step_ms
	adapters.input_probe_step_ms
	adapters.input_probe_step_ms
	adapters.input_probe_step_ms
	adapters.input_probe_settle_ms
	adapters.input_probe_settle_ms
	adapters.input_probe_settle_ms
)"
Test("input probe calls: the hook check, act by act (input-probe-calls)", _IPC_Expect.Bind("hook", _IPC_HOOK))





; =================================
; =================================
; ======= 2/ Stopped Midway =======
; =================================
; =================================

; Each line: how the check ends, what it still does, and after which acts.
global _IPC_OPEN_PAUSE := "
(LTrim
	[0]: build, closed < build
	[0]: closed < build, show w600, present, wait 3, focus, focus?
	[open]: on Click 0, destroy < on Close 0
	[open]: destroy < on Click 0
	[open]:  < destroy
)"
Test("input probe calls: a driver paused while its window opens types nothing (input-probe-calls)", _IPC_Expect.Bind("open_pause", _IPC_OPEN_PAUSE))

global _IPC_OPEN_UNFOCUS := "
(LTrim
	[0]: build, show w600, present, wait 3, focus, focus?, closed < build
	[0]: show w600, present, wait 3, focus, focus?, closed < build
	[0]: present, wait 3, focus, focus?, closed < show w600
	[0]: wait 3, focus, focus?, closed < present
	[0]: focus, focus?, closed < wait 3
	[0]: focus?, closed < focus
	[0]: closed < focus?
	[open]: on Click 0, destroy < on Close 0
	[open]: destroy < on Click 0
	[open]:  < destroy
)"
Test("input probe calls: a window that never gets the focus is given up (input-probe-calls)", _IPC_Expect.Bind("open_unfocus", _IPC_OPEN_UNFOCUS))

global _IPC_OPEN_CLOSE := "
(LTrim
	[open]: build, show w600, present, wait 3, focus, focus?, closed < build
	[0]: hide, build, closed < build
	[0]: hide, closed < build, show w600, present, wait 3, focus, focus?
	[open]: on Click 0, destroy < on Close 0
	[open]: destroy < on Click 0
	[open]:  < destroy
)"
Test("input probe calls: a window closed while it opens is given up (input-probe-calls)", _IPC_Expect.Bind("open_close", _IPC_OPEN_CLOSE))

global _IPC_SEND_PAUSE := "
(LTrim
	aborted:paused:0: log < log
	aborted:paused:0: build, closed, log < build
	aborted:paused:0: closed, log < build, show w600, present, wait 3, focus, focus?
	aborted:paused:0: plan 1000/2, status, closed < log
	aborted:paused:0: status, closed < plan 1000/2
	aborted:paused:0: closed < status, focus?, clipboard restore, clock
	aborted:paused:0: clipboard write, clipboard restore, closed < clipboard take
	aborted:paused:0: clipboard restore, closed < clipboard write, focus?, clock, read, status
	aborted:paused:0: caret 0 0, focus?, clipboard restore, closed < write
	aborted:paused:0: focus?, clipboard restore, closed < caret 0 0
	aborted:paused:0: type Input held, level, clock, clipboard restore, closed < level
	aborted:paused:0: level, clock, clipboard restore, closed < type Input held
	aborted:paused:0: clock, clipboard restore, closed < level, read
	aborted:paused:0: log, clipboard restore, closed < focus?, clock, read
	aborted:paused:0: caret 0 0, focus?, log, clipboard restore, closed < write
	aborted:paused:0: focus?, log, clipboard restore, closed < caret 0 0
	aborted:paused:0: type Input held, level, clock, log, clipboard restore, closed < level
	aborted:paused:0: level, clock, log, clipboard restore, closed < type Input held
	aborted:paused:0: clock, log, clipboard restore, closed < level, read
	aborted:paused:0: log, status, clipboard restore, closed < status
	aborted:paused:0: status, clipboard restore, closed < log
	aborted:paused:0: caret 5 5, focus?, closed < write
	aborted:paused:0: focus?, closed < caret 5 5
	aborted:paused:0: timer 0, closed < timer -1, focus?, clock, read
	aborted:paused:0: type Input, level, clock, timer 0, closed < level
	aborted:paused:0: level, clock, timer 0, closed < type Input, focus?, type Event
	aborted:paused:0: clock, timer 0, closed < level, read
	aborted:paused:0: log, closed < timer 0, focus?, clock
	aborted:paused:0: caret 5 5, focus?, log, closed < write
	aborted:paused:0: focus?, log, closed < caret 5 5
	aborted:paused:0: timer 0, log, closed < timer -1, focus?, clock, read
	aborted:paused:0: type Input, level, clock, timer 0, log, closed < level
	aborted:paused:0: level, clock, timer 0, log, closed < type Input, focus?, type Event
	aborted:paused:0: clock, timer 0, log, closed < level, read
	done::1:  < timer 0, status, log, on Close 0, on Click 0, destroy
)"
Test("input probe calls: a send comparison paused anywhere stops, and gives everything back (input-probe-calls)", _IPC_Expect.Bind("send_pause", _IPC_SEND_PAUSE))

global _IPC_SEND_SKIP := "
(LTrim
	done::1:  < log, build, timer 0, status, on Close 0, on Click 0, destroy
	aborted:skipped:0: log, closed, log < build, show w600, present, wait 3, focus, focus?
	aborted:skipped:0: log, plan 1000/2, status, closed < log
	aborted:skipped:0: log, status, closed < plan 1000/2
	aborted:skipped:0: log, closed < status, focus?, clipboard restore, clock, timer 0
	aborted:skipped:0: log, clipboard write, clipboard restore, closed < clipboard take
	aborted:skipped:0: log, clipboard restore, closed < clipboard write, focus?, clock, read, status
	aborted:skipped:0: log, caret 0 0, focus?, clipboard restore, closed < write
	aborted:skipped:0: log, focus?, clipboard restore, closed < caret 0 0
	aborted:skipped:0: log, type Input held, level, clock, clipboard restore, closed < level
	aborted:skipped:0: log, level, clock, clipboard restore, closed < type Input held
	aborted:skipped:0: log, clock, clipboard restore, closed < level, read
	aborted:skipped:0: log, caret 0 0, focus?, log, clipboard restore, closed < write
	aborted:skipped:0: log, focus?, log, clipboard restore, closed < caret 0 0
	aborted:skipped:0: log, type Input held, level, clock, log, clipboard restore, closed < level
	aborted:skipped:0: log, level, clock, log, clipboard restore, closed < type Input held
	aborted:skipped:0: log, clock, log, clipboard restore, closed < level, read
	aborted:skipped:0: log, status, clipboard restore, closed < status, log
	aborted:skipped:0: log, caret 5 5, focus?, closed < write
	aborted:skipped:0: log, focus?, closed < caret 5 5
	aborted:skipped:0: log, timer 0, closed < timer -1, focus?, clock, read
	aborted:skipped:0: log, type Input, level, clock, timer 0, closed < level
	aborted:skipped:0: log, level, clock, timer 0, closed < type Input, focus?, type Event
	aborted:skipped:0: log, clock, timer 0, closed < level, read
	aborted:skipped:0: log, caret 5 5, focus?, log, closed < write
	aborted:skipped:0: log, focus?, log, closed < caret 5 5
	aborted:skipped:0: log, timer 0, log, closed < timer -1, focus?, clock, read
	aborted:skipped:0: log, type Input, level, clock, timer 0, log, closed < level
	aborted:skipped:0: log, level, clock, timer 0, log, closed < type Input, focus?, type Event
	aborted:skipped:0: log, clock, timer 0, log, closed < level, read
)"
Test("input probe calls: a send comparison skipped anywhere is told as skipped (input-probe-calls)", _IPC_Expect.Bind("send_skip", _IPC_SEND_SKIP))

global _IPC_HOOK_SKIP := "
(LTrim
	done::1:  < log, build, hook off 50, free 40, hotkey off, on Close 0, on Click 0, destroy
	aborted:skipped:0: log, closed, log < build, show w600, present, wait 3, focus, focus?
	aborted:skipped:0: log, callback _IP_HookProc Fast 3, free 40, hotkey off, closed < hotkey on
	aborted:skipped:0: log, free 40, hotkey off, closed < callback _IP_HookProc Fast 3, focus?, hook off 50
	aborted:skipped:0: log, plan 1000/4, status, hook off 50, free 40, hotkey off, closed < hook on
	aborted:skipped:0: log, status, hook off 50, free 40, hotkey off, closed < plan 1000/4
	aborted:skipped:0: log, hook off 50, free 40, hotkey off, closed < status, focus?, clock, sleep 1000, hook on, log
	aborted:skipped:0: log, level, hook off 50, free 40, hotkey off, closed < level, focus?
	aborted:skipped:0: log, level, clock, hook off 50, free 40, hotkey off, closed < inject Event at 1, inject Input at 1
	aborted:skipped:0: log, clock, hook off 50, free 40, hotkey off, closed < level, clock
)"
Test("input probe calls: a hook check skipped anywhere is told as skipped (input-probe-calls)", _IPC_Expect.Bind("hook_skip", _IPC_HOOK_SKIP))

global _IPC_HOOK_PAUSE := "
(LTrim
	aborted:paused:0:  < log
	aborted:paused:0: build, closed, log < build
	aborted:paused:0: closed, log < build, show w600, present, wait 3, focus, focus?
	aborted:paused:0: callback _IP_HookProc Fast 3, free 40, hotkey off, closed < hotkey on
	aborted:paused:0: free 40, hotkey off, closed < callback _IP_HookProc Fast 3, focus?, hook off 50
	aborted:paused:0: plan 1000/4, status, hook off 50, free 40, hotkey off, closed < hook on
	aborted:paused:0: status, hook off 50, free 40, hotkey off, closed < plan 1000/4
	aborted:paused:0: hook off 50, free 40, hotkey off, closed < status, focus?, clock, sleep 1000, hook on, log
	aborted:paused:0: level, hook off 50, free 40, hotkey off, closed < level, focus?
	aborted:paused:0: level, clock, hook off 50, free 40, hotkey off, closed < inject Event at 1, inject Input at 1
	aborted:paused:0: clock, hook off 50, free 40, hotkey off, closed < level, clock
	aborted:paused:0: log, hook off 50, free 40, hotkey off, closed < status
	done::1:  < hook off 50, free 40, hotkey off, on Close 0, on Click 0, destroy
)"
Test("input probe calls: a hook check paused anywhere stops, and gives everything back (input-probe-calls)", _IPC_Expect.Bind("hook_pause", _IPC_HOOK_PAUSE))





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

global _IPC_NO_WINDOW := "
(LTrim
	gui: no window left: start InputProbe Send comparison started (1 repetition(s) per scenario)., gui <input_probe.title>
	gui: no window left: start InputProbe Hook order check started., gui <input_probe.title>
)"
Test("input probe calls: a window that cannot be made is the failure told (input-probe-calls)", _IPC_Expect.Bind("no_window", _IPC_NO_WINDOW))

global _IPC_NO_FOCUS := "
(LTrim
	focus: aborted:foreground:0: present, wait 3, on Close 0, on Click 0, destroy, warn InputProbe Send comparison aborted: the check window could not take the focus.
	focus: aborted:foreground:0: present, wait 3, on Close 0, on Click 0, destroy, warn InputProbe Hook order check aborted: the check window could not take the focus.
)"
Test("input probe calls: no focus, no key (input-probe-calls)", _IPC_Expect.Bind("no_focus", _IPC_NO_FOCUS))

global _IPC_REMOVAL := "
(LTrim
	removal: done::1: evidence InputProbe send_compare scenario=rival mode=Event n=1 exact=1 lost=0 interleaved=0 garbled=0 timeout=0 return_med_us=10000 settle_med_us=30000 settle_p95_us=30000 settle_max_us=30000, status, success InputProbe Send comparison finished (pass=1)., on Close 0, on Click 0, destroy
	removal: Input probe hook removal failed; callback retained: hook off 50, error InputProbe Hook removal failed; retaining its callback: still in use., hotkey off, on Close 0, on Click 0, destroy
)"
Test("input probe calls: a hook that stays keeps its callback (input-probe-calls)", _IPC_Expect.Bind("removal", _IPC_REMOVAL))

global _IPC_SILENT := "
(LTrim
	silent: done::1: focus?, timer 0, status, evidence InputProbe send_compare scenario=rival mode=Event n=1 exact=1 lost=0 interleaved=0 garbled=0 timeout=0 return_med_us=10000 settle_med_us=30000 settle_p95_us=30000 settle_max_us=30000, status, success InputProbe Send comparison finished (pass=1)., on Close 0, on Click 0, destroy
	silent: done::0: focus?, success InputProbe Hook order check finished (conclusive=0)., focus?, hook off 50, free 40, hotkey off, on Close 0, on Click 0, destroy
)"
Test("input probe calls: a hotkey that never fires proves nothing (input-probe-calls)", _IPC_Expect.Bind("silent", _IPC_SILENT))

global _IPC_BUSY := "
(LTrim
	busy: aborted:busy:0 still busy: warn InputProbe Send comparison not run: busy.
	busy: aborted:busy:0 still busy: warn InputProbe Hook order check not run: busy.
	Map []
)"
Test("input probe calls: a second check is refused as busy (input-probe-calls)", _IPC_Expect.Bind("busy", _IPC_BUSY))

global _IPC_KEYS := "
(LTrim
	Ctrl: aborted:keys_held:0: warn InputProbe Send comparison not run: keys_held.
	Ctrl: aborted:keys_held:0: warn InputProbe Hook order check not run: keys_held.
	Alt: aborted:keys_held:0: warn InputProbe Send comparison not run: keys_held.
	Alt: aborted:keys_held:0: warn InputProbe Hook order check not run: keys_held.
	Shift: aborted:keys_held:0: warn InputProbe Send comparison not run: keys_held.
	Shift: aborted:keys_held:0: warn InputProbe Hook order check not run: keys_held.
	LWin: aborted:keys_held:0: warn InputProbe Send comparison not run: keys_held.
	LWin: aborted:keys_held:0: warn InputProbe Hook order check not run: keys_held.
	RWin: aborted:keys_held:0: warn InputProbe Send comparison not run: keys_held.
	RWin: aborted:keys_held:0: warn InputProbe Hook order check not run: keys_held.
	SC138: aborted:keys_held:0: warn InputProbe Send comparison not run: keys_held.
	SC138: aborted:keys_held:0: warn InputProbe Hook order check not run: keys_held.
	caps: aborted:keys_held:0: warn InputProbe Send comparison not run: keys_held.
	caps: aborted:keys_held:0: warn InputProbe Hook order check not run: keys_held.
)"
Test("input probe calls: a held key refuses both checks (input-probe-calls)", _IPC_Expect.Bind("keys", _IPC_KEYS))

global _IPC_SETTLING := "
(LTrim
	send_compare scenario=paste mode=Input n=1 exact=0 lost=33 interleaved=0 garbled=0 timeout=1 return_med_us=10000 settle_med_us=0 settle_p95_us=0 settle_max_us=0
	sleep -1
	send_compare scenario=paste mode=Input n=1 exact=1 lost=0 interleaved=0 garbled=0 timeout=0 return_med_us=0 settle_med_us=0 settle_p95_us=0 settle_max_us=0
)"
Test("input probe calls: a burst that never lands and one that lands at once (input-probe-calls)", _IPC_Expect.Bind("settling", _IPC_SETTLING))

global _IPC_COMMANDS := "
(LTrim
	No
	box input_probe.confirm | input_probe.title | YesNo Icon?
	Yes
	box input_probe.confirm | input_probe.title | YesNo Icon?
	box input_probe.pass/input_probe.send_line/input_probe.send_line//input_probe.evidence | input_probe.title | Iconi
	focus
	box input_probe.confirm | input_probe.title | YesNo Icon?
	box input_probe.aborted | input_probe.title | Icon!
	No
	box input_probe.confirm | input_probe.title | YesNo Icon?
	Yes
	box input_probe.confirm | input_probe.title | YesNo Icon?
	box input_probe.pass/input_probe.hook_line/input_probe.hook_line/input_probe.hook_changed_yes//input_probe.evidence | input_probe.title | Iconi
	focus
	box input_probe.confirm | input_probe.title | YesNo Icon?
	box input_probe.aborted | input_probe.title | Icon!
)"
Test("input probe calls: the two menu rows ask, then tell (input-probe-calls)", _IPC_Expect.Bind("commands", _IPC_COMMANDS))
