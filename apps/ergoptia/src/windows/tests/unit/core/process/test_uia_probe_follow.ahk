; tests/unit/core/process/test_uia_probe_follow.ahk

; ==============================================================================
; MODULE: UIA Probe Caret Feed Tests
; DESCRIPTION:
; The probe process sends the caret by itself each time Windows announces that it
; moved. Too many messages would slow typing, a missed one would leave a tooltip
; behind, and hooks left in place would follow an application nobody asks about.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk

; Runs Body over a feed at rest, its timer held, and puts everything back.
; @param Body {Func} Receives the timer requests, each as "period".
; @param Doubles {Array} More functions the test answers for.
_UPF_With(Body, Doubles := []) {
	SavedBusy := UIASWWorkerState.busy, SavedTick := UIASWFollowState.last_flush_tick
	SavedInterval := UIASWFollowState.interval_ms, SavedParent := UIASWFollowState.parent_hwnd
	Timers := []
	Arm(Fn, Period) {
		AssertTrue(Fn == UIASW_WorkerFlushFollow)
		Timers.Push(Period)
	}
	UIASW_WorkerStopFollow()
	try
		UpdaterDoubles_With([[SetTimer, Arm], Doubles*], () => Body.Call(Timers))
	finally {
		UIASW_WorkerStopFollow()
		UIASWFollowState.rescope := true
		UIASWWorkerState.busy := SavedBusy, UIASWFollowState.last_flush_tick := SavedTick
		UIASWFollowState.interval_ms := SavedInterval, UIASWFollowState.parent_hwnd := SavedParent
	}
}

; Runs Body with hooks that are only written down.
; @param Body {Func} Receives the timers and the hooks: "event process" or "-hook".
_UPF_WithHooks(Body, Refused := (Event) => false, Doubles := []) {
	Hooks := [], Serial := 500
	Hook(Kinds*) {
		AssertEqual(Kinds[2], Kinds[4], "one event a hook")
		AssertTrue(Kinds[8] == UIASWFollowState.callback && Kinds[8] != 0)
		AssertEqual("0 0 0", Kinds[6] . " " . Kinds[12] . " " . Kinds[14], "nothing is loaded into the application")
		Hooks.Push(Format("{:X} {}", Kinds[2], Kinds[10]))
		return Refused(Kinds[2]) ? 0 : ++Serial
	}
	NativeCalls_With([["User32\SetWinEventHook", Hook],
		["User32\UnhookWinEvent", (Kind, Handle, *) => (Hooks.Push("-" . Handle), 1)]],
		() => _UPF_With((Timers) => Body(Timers, Hooks), Doubles))
}

_UPF_Joined(Values) {
	Text := ""
	for Value in Values
		Text .= (A_Index == 1 ? "" : "|") . Value
	return Text
}





; ===================================
; ===================================
; ======= 1/ The subscription =======
; ===================================
; ===================================

_UPF_Subscribe(Timers, Hooks) {
	UIASWFollowState.rescope := false, UIASWFollowState.callback := 0
	UIASWFollowState.last_flush_tick := A_TickCount
	AssertEqual(0, UIASW_WorkerHandleFollow(900, 3, 60000, 0, 0))
	AssertEqual("900 3 60000", UIASWFollowState.parent_hwnd . " " . UIASWFollowState.generation . " " . UIASWFollowState.interval_ms)
	AssertEqual("3 0", _UPF_Joined(Hooks), "the window in front is followed in every application")
	AssertEqual("0|-1", _UPF_Joined(Timers), "the caret is read at once")
	AssertEqual(true, UIASWFollowState.rescope, "for the application that has the focus now")
	Callback := UIASWFollowState.callback
	UIASWFollowState.rescope := false
	; Windows calls it with the hook, the event, the window, its object and child, the thread and the time.
	DllCall(Callback, "Ptr", 0, "UInt", 0x3, "Ptr", 0, "Int", 0, "Int", 0, "UInt", 0, "UInt", 0)
	AssertEqual(true, UIASWFollowState.rescope, "Windows reaches the feed through it")
	UIASWFollowState.process_hooks := [88, 89], UIASWFollowState.process_id := 7, UIASWFollowState.sent := "old"
	AssertEqual(0, UIASW_WorkerHandleFollow(901, 4, 20, 0, 0))
	AssertEqual("3 0|-501|-88|-89|3 0", _UPF_Joined(Hooks), "a new subscription gives the former hooks back first")
	AssertEqual("0 0 ", UIASWFollowState.process_hooks.Length . " " . UIASWFollowState.process_id . " " . UIASWFollowState.sent)
	AssertEqual(Callback, UIASWFollowState.callback, "one entry point for the worker's life")
	for Ended in [[5, 0], [0, 16], [5, -1], [-1, 16]] {
		UIASW_WorkerHandleFollow(901, 4, 20, 0, 0)
		Hooks.Length := 0
		AssertEqual(0, UIASW_WorkerHandleFollow(901, Ended[1], Ended[2], 0, 0))
		AssertEqual(0, UIASWFollowState.generation, "the feed ends")
		AssertEqual(1, Hooks.Length, "its hook is given back, and none is taken")
		AssertEqual(0, UIASWFollowState.foreground_hook)
		AssertEqual(false, UIASWFollowState.armed)
	}
	UIASW_WorkerHandleFollow(901, 1, 1, 0, 0)
	AssertEqual("1 1", UIASWFollowState.generation . " " . UIASWFollowState.interval_ms, "the first subscription, at any rate")
	UIASW_WorkerStopFollow()
	Hooks.Length := 0
	UIASW_WorkerStopFollow()
	AssertEqual(0, Hooks.Length, "a feed at rest has nothing to give back")
}
Test("UIA caret feed: a subscription takes its hooks and gives them back", () => _UPF_WithHooks(_UPF_Subscribe))

_UPF_Scope(Timers, Hooks) {
	Control := A_ScriptHwnd
	Own := DllCall("GetCurrentProcessId", "UInt")
	UIASWFollowState.callback := UIASWFollowState.callback || CallbackCreate(UIASW_WorkerOnWinEvent, "F", 7)
	Follow() => UpdaterDoubles_With([[WIGetFocusedControlToken, () => Control]], UIASW_WorkerScopeFollow)
	Follow()
	AssertEqual("8005 " . Own . "|800B " . Own, _UPF_Joined(Hooks), "the focus and the caret of that application only")
	AssertEqual("501|502", _UPF_Joined(UIASWFollowState.process_hooks))
	AssertEqual(Own, UIASWFollowState.process_id)
	Follow()
	AssertEqual(2, Hooks.Length, "the same application keeps its hooks")
	Control := 0
	Follow()
	AssertEqual("-501|-502", Hooks[3] . "|" . Hooks[4], "without a focus nothing is followed")
	AssertEqual(4, Hooks.Length)
	AssertEqual("0 0", UIASWFollowState.process_hooks.Length . " " . UIASWFollowState.process_id)
	Follow()
	AssertEqual(4, Hooks.Length)
}
Test("UIA caret feed: only the application that has the focus is followed", () => _UPF_WithHooks(_UPF_Scope))

_UPF_ScopeRefused(Timers, Hooks) {
	UIASWFollowState.callback := UIASWFollowState.callback || CallbackCreate(UIASW_WorkerOnWinEvent, "F", 7)
	UpdaterDoubles_With([[WIGetFocusedControlToken, () => A_ScriptHwnd]], UIASW_WorkerScopeFollow)
	AssertEqual("501", _UPF_Joined(UIASWFollowState.process_hooks), "only the hooks Windows gave are kept")
}
Test("UIA caret feed: a hook Windows refuses is not kept", () => _UPF_WithHooks(_UPF_ScopeRefused, (Event) => Event == 0x8005))





; =============================
; =============================
; ======= 2/ The rhythm =======
; =============================
; =============================

_UPF_Events(Timers) {
	Foreground := 0x3, Focus := 0x8005, Moved := 0x800B, Caret := 0xFFFFFFF8
	Announce(Event, ObjectId) {
		UIASWFollowState.armed := false, UIASWFollowState.rescope := false
		Timers.Length := 0
		UIASW_WorkerOnWinEvent(0, Event, 0, ObjectId, 0, 0, 0)
		return Timers.Length . " " . UIASWFollowState.rescope
	}
	AssertEqual("0 0", Announce(Moved, Caret), "nobody follows the caret")
	UIASWFollowState.generation := 3, UIASWFollowState.interval_ms := 16
	UIASWFollowState.last_flush_tick := A_TickCount - 1000
	; Windows leaves anything in the upper half of these arguments.
	Garbage := 0x1200000000
	AssertEqual("1 0", Announce(Moved, Caret))
	AssertEqual("1 0", Announce(Moved + Garbage, Caret + Garbage))
	AssertEqual("0 0", Announce(Moved, 0), "a window that moves is not the caret")
	AssertEqual("0 0", Announce(Moved + Garbage, 0xFFFFFFF7), "nor is the pointer")
	AssertEqual("1 0", Announce(Focus, 0), "another field of the application")
	AssertEqual("1 1", Announce(Foreground, 0), "another window may be another application's")
	AssertEqual("1 1", Announce(Foreground + Garbage, 0))
}
Test("UIA caret feed: only what moves the caret is read", () => _UPF_With(_UPF_Events))

_UPF_Counted() {
	Counted := 0
	_UPF_With((Timers) => UIASW_WorkerOnWinEvent(0, 0x800B, 0, 0, 0, 0, 0), [[HotPath_NoteWinEvent, () => Counted += 1]])
	AssertEqual(1, Counted, "an event that is not the caret's still costs time, and is counted")
}
Test("UIA caret feed: every event of Windows is counted", _UPF_Counted)

_UPF_Rate(Timers) {
	UIASWFollowState.generation := 3, UIASWFollowState.interval_ms := 60000
	UIASWFollowState.last_flush_tick := A_TickCount
	UIASW_WorkerArmFollow()
	AssertTrue(Timers[1] <= -59000 && Timers[1] >= -60000, "the next read waits for the end of the interval")
	UIASW_WorkerArmFollow(), UIASW_WorkerArmFollow(5)
	AssertEqual(1, Timers.Length, "a burst of moves is one read")
	UIASWFollowState.armed := false
	UIASW_WorkerArmFollow(250)
	AssertEqual(-250, Timers[2], "a fixed delay is kept")
	UIASWFollowState.armed := false, UIASWFollowState.last_flush_tick := A_TickCount - 120000
	UIASW_WorkerArmFollow()
	AssertEqual(-1, Timers[3], "after a quiet time the caret is read at once")
	UIASWFollowState.armed := false, UIASWFollowState.generation := 0
	UIASW_WorkerArmFollow(5)
	AssertEqual(3, Timers.Length)
	AssertEqual(false, UIASWFollowState.armed)
}
Test("UIA caret feed: moves are read at the rate the driver asked", () => _UPF_With(_UPF_Rate))

_UPF_Flush() {
	global UIASW_CARET_PUSH_TAG
	State := {Payload: "first", Answer: 1, Sent: [], Scoped: 0, Read: 0, OnRead: 0}
	Read(Generation) {
		AssertEqual(3, Generation)
		State.Read += 1
		if State.OnRead
			State.OnRead.Call()
		return State.Payload
	}
	Send(Hwnd, Tag, Text) {
		AssertEqual("900 " . UIASW_CARET_PUSH_TAG, Hwnd . " " . Tag, "a push is no answer to a question")
		State.Sent.Push(Text)
		return State.Answer
	}
	Spaces := 0
	_UPF_With((Timers) => _UPF_FlushCase(State, Timers), [[UIASW_WorkerCaretPush, Read], [UIASW_WorkerSendText, Send],
		[UIASW_WorkerScopeFollow, () => State.Scoped += 1], [UIASW_WorkerUsePhysicalPixels, () => Spaces += 1]])
	AssertEqual(State.Read, Spaces, "each place is read in physical pixels")
}
_UPF_FlushCase(State, Timers) {
	global UIASW_FOLLOW_RETRY_MS
	Flush() {
		UIASWFollowState.armed := true
		UIASW_WorkerFlushFollow()
		return _UPF_Joined(State.Sent)
	}
	AssertEqual("", Flush(), "nobody follows the caret")
	AssertEqual("0 0", State.Read . " " . UIASWFollowState.armed)
	UIASWFollowState.parent_hwnd := 900, UIASWFollowState.generation := 3, UIASWFollowState.interval_ms := 60000
	UIASWFollowState.rescope := true, UIASWFollowState.last_flush_tick := 0
	Before := A_TickCount
	AssertEqual("first", Flush())
	AssertTrue(UIASWFollowState.last_flush_tick >= Before, "the interval starts at the read")
	AssertEqual("1 0", State.Scoped . " " . UIASWFollowState.rescope)
	AssertEqual("first", Flush(), "an unmoved caret is not sent again")
	AssertEqual(1, State.Scoped, "nor is the application looked for again")
	State.Payload := "FIRST"
	AssertEqual("first|FIRST", Flush())
	State.Payload := ""
	AssertEqual("first|FIRST", Flush(), "no answer is no place")
	AssertEqual("FIRST", UIASWFollowState.sent)
	Timers.Length := 0
	State.Payload := "third", State.Answer := -1
	AssertEqual("first|FIRST|third", Flush())
	AssertEqual("250 -250", UIASW_FOLLOW_RETRY_MS . " " . _UPF_Joined(Timers), "a push the driver missed is made again later")
	State.Answer := 0
	AssertEqual("first|FIRST|third|third", Flush())
	AssertEqual("third", UIASWFollowState.sent)
	UIASWWorkerState.busy := true
	Timers.Length := 0
	Was := State.Read
	State.Payload := "fourth"
	Flush()
	AssertEqual("0 1 1", State.Read - Was . " " . Timers.Length . " " . UIASWFollowState.armed, "a question being answered comes first")
	UIASWWorkerState.busy := false
	State.OnRead := () => UIASWFollowState.generation := 4
	AssertEqual("first|FIRST|third|third", Flush(), "a subscription that changed during the read gets its own push")
	UIASWFollowState.generation := 3, State.OnRead := 0
	State.Sent.DefineProp("Push", {Call: (List, Text) => (UIASWFollowState.generation := 5)})
	Flush()
	AssertEqual("third", UIASWFollowState.sent, "a new subscription starts without a former place")
}
Test("UIA caret feed: a caret that moved is sent once", _UPF_Flush)





; ============================
; ============================
; ======= 3/ The place =======
; ============================
; ============================

; Reads one push while window 11 and control 22 have the focus.
; @param Change {Object} What differs: Windows, Controls, Gui, Msaa, Gone.
_UPF_Push(Change := {}) {
	Take(Name, Usual) => Change.HasOwnProp(Name) ? Change.%Name% : Usual
	; Window 11 is a real one of 800 by 600, as its frame is read from Windows.
	Real := Gui("-Caption +ToolWindow -DPIScale")
	Real.Show("x0 y0 w800 h600 NoActivate")
	Eleven := Take("Gone", false) ? 0x7FFFFFF1 : Real.Hwnd
	Windows := Take("Windows", [11, 11]), Controls := Take("Controls", [22, 22])
	Msaa(Hwnd) {
		AssertEqual(Eleven, Hwnd)
		if !Change.HasOwnProp("Msaa")
			throw Error("no caret object")
		return Change.Msaa
	}
	Front(*) {
		Number := Windows.RemoveAt(1)
		return Number == 11 ? Eleven : Number
	}
	try Text := NativeCalls_With([["User32\GetForegroundWindow", Front]], () => UpdaterDoubles_With(
		[[WIGetFocusedControlToken, () => Controls.RemoveAt(1)], [UIASW_WorkerGuiCaret, () => Take("Gui", 0)],
			[UIASW_WorkerMsaaCaret, Msaa]],
		() => UIASW_WorkerCaretPush(3)))
	finally Real.Destroy()
	return StrReplace(StrReplace(Text, "`n", ","), "," . Eleven . ",", ",11,")
}

_UPF_Payload() {
	Caret := {X: 40, Y: 50, W: 0, H: 18}, Other := {X: 60, Y: 70, W: 2, H: 20}
	AssertEqual("1,3,11,22,40,50,41,68,gui_caret", _UPF_Push({Gui: Caret, Msaa: Other}), "the system's caret first")
	AssertEqual("1,3,11,22,60,70,62,90,msaa_caret", _UPF_Push({Msaa: Other}))
	AssertEqual("1,3,11,22,", _UPF_Push(), "a field without a caret says so")
	AssertEqual("1,3,11,22,", _UPF_Push({Gui: {X: 9000, Y: 50, W: 0, H: 18}}), "an impossible place is no caret")
	AssertEqual("1,3,11,22,", _UPF_Push({Gui: {X: 40, Y: 50, W: 0, H: 601}}))
	AssertEqual("1,3,11,22,", _UPF_Push({Gui: Caret, Gone: true}), "a window that is gone")
	for Focus in [{Windows: [0, 0]}, {Controls: [0, 0]}, {Windows: [11, 12]}, {Controls: [22, 23]}] {
		Focus.Gui := Caret
		AssertEqual("", _UPF_Push(Focus), "the focus moved: its own event brings the next place")
	}
}
Test("UIA caret feed: a push names its field and the caret's place", _UPF_Payload)

; Reads the system's caret: a window whose corner is at 1000,500, the caret at
; Left..Right by 20..38 inside of it.
_UPF_GuiCaret(Change := {}) {
	Take(Name, Usual) => Change.HasOwnProp(Name) ? Change.%Name% : Usual
	Info(Kinds*) {
		AssertEqual("0 " . (A_PtrSize == 8 ? 72 : 48), Kinds[2] . " " . NumGet(Kinds[4], "UInt"), "the thread in front is asked")
		NumPut("Ptr", Take("Window", 33), Kinds[4], 8 + 5 * A_PtrSize)
		NumPut("Int", Take("Left", 10), "Int", 20, "Int", Take("Right", 12), "Int", Take("Bottom", 38), Kinds[4], 8 + 6 * A_PtrSize)
		return Take("Info", 1)
	}
	Corners := 0
	Convert(Kinds*) {
		Corners += 1
		AssertEqual(33, Kinds[2])
		X := NumGet(Kinds[4], 0, "Int"), Y := NumGet(Kinds[4], 4, "Int")
		NumPut("Int", 1000 + X, "Int", 500 + Y, Kinds[4])
		return Corners != Take("Refused", 0)
	}
	Rect := NativeCalls_With([["User32\GetGUIThreadInfo", Info], ["User32\ClientToScreen", Convert]], UIASW_WorkerGuiCaret)
	return IsObject(Rect) ? Rect.X . "," . Rect.Y . "," . Rect.W . "," . Rect.H : Rect
}

_UPF_SystemCaret() {
	AssertEqual("1010,520,2,18", _UPF_GuiCaret())
	AssertEqual("1010,520,2,18", _UPF_GuiCaret({Left: 12, Right: 10}), "a right-to-left window gives its corners swapped")
	AssertEqual(0, _UPF_GuiCaret({Info: 0}))
	AssertEqual(0, _UPF_GuiCaret({Window: 0}), "an application without a system caret")
	AssertEqual(0, _UPF_GuiCaret({Refused: 1}))
	AssertEqual(0, _UPF_GuiCaret({Refused: 2}))
	AssertEqual(0, _UPF_GuiCaret({Bottom: 20}), "a caret without a height is not drawn")
}
Test("UIA caret feed: the system's caret in screen pixels", _UPF_SystemCaret)
