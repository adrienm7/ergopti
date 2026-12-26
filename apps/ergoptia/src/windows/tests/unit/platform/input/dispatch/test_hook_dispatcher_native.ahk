; apps/ergoptia/src/windows/tests/unit/platform/input/dispatch/test_hook_dispatcher_native.ahk

; ==============================================================================
; MODULE: HookDispatcher native events and faults
; DESCRIPTION:
; Which event each bound native callback publishes, what Start and Stop bind and
; release, how a failing subscriber or tracker is reported, and which wheel
; activity counts as recent. The natives are recorded in a child process
; (fixtures/platform_child_dispatcher.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk



_HDN_MouseNames() {
	return ["~*LButton", "~*LButton Up", "~*RButton", "~*RButton Up", "~*MButton", "~*MButton Up",
		"~*XButton1", "~*XButton1 Up", "~*XButton2", "~*XButton2 Up", "~*WheelUp", "~*WheelDown",
		"~*WheelRight", "~*WheelLeft"]
}

_HDN_Fired(Key, Event, Input, Reason := "") => Key . " ->" . (Event == "" ? "" : " " . Event)
	. " input=" . Input . " cancel=<" . Reason . ">"

_HDN_StartBindsAndStopReleases() {
	Held := "mouse button during hold", Released := "mouse button release during hold"
	Extra := "extra mouse button during hold", ExtraUp := "extra mouse button release during hold"
	Lines := ["1"]
	for Key in _HDN_MouseNames()
		Lines.Push("on " . Key . " On")
	for Sample in [["mouse_ldown", 1, Held], ["mouse_lup", 0, Released], ["mouse_rdown", 1, Held],
			["mouse_rup", 0, Released], ["mouse_mdown", 1, Held], ["mouse_mup", 0, Released],
			["mouse_x1down", 1, Extra], ["", 0, ExtraUp], ["mouse_x2down", 1, Extra], ["", 0, ExtraUp],
			["mouse_wup", 1, ""], ["mouse_wdn", 1, ""], ["mouse_wright", 1, ""], ["mouse_wleft", 1, ""]]
		Lines.Push(_HDN_Fired(_HDN_MouseNames()[A_Index], Sample*))
	Lines.Push("Start() called more than once — ignoring duplicate call.", "1", "2 11",
		_HDN_Fired("message", "", 1))
	for Key in _HDN_MouseNames()
		Lines.Push("off " . Key . " own")
	Lines.Push("message off 0x020A own", "message off 0x020E own", "10 0",
		"Mouse hotkey '~*NotAKey' could not be registered: no such key.")
	PlatformChildExpect("dispatcher.ahk", "mouse", Lines*)
}
Test("hook dispatcher: each mouse event is observed, published and released on stop",
	_HDN_StartBindsAndStopReleases)

_HDN_KeyEvents() {
	PlatformChildExpect("dispatcher.ahk", "keys", "1 1",
		"char -> keyboard_char input=0 cancel=<>",
		"down -> keyboard_down input=1 cancel=<>",
		"up -> keyboard_up input=0 cancel=<>",
		"sampled 1 of 8")
}
Test("hook dispatcher: the shared input hook publishes characters, presses and releases", _HDN_KeyEvents)

_HDN_TrackerFaults() {
	Lines := ["round 1"]
	for Label in ["KeyDownByScancode", "OtherKeyActivityByScancode", "AltGrLCtrl", "KeyUpByScancode"]
		Lines.Push("Tap-hold tracker 'TapHoldTrack" . Label . "' threw: tracker down.")
	for Label in ["ScrollCancel", "ActivityCancel"]
		Lines.Push("Tap-hold tracker 'TapHoldTrack" . Label . "' threw: tracker down.")
	Lines.Push("round 2")
	PlatformChildExpect("dispatcher.ahk", "faults", Lines*)
}
Test("hook dispatcher: a failing tap-hold tracker is named once, never per keystroke", _HDN_TrackerFaults)

_HDN_WheelMessageDelta() {
	Lines := []
	for Delta in [120, -120, 32767, -32768]
		Lines.Push("Mouse/trackpad wheel message msg=522, delta=" . Delta . ", lparam=7, hwnd=9.")
	PlatformChildExpect("dispatcher.ahk", "delta", Lines*)
}
Test("hook dispatcher: a wheel message reports its signed delta", _HDN_WheelMessageDelta)

_HDN_FailingSubscriber() {
	PlatformChildExpect("dispatcher.ahk", "errors",
		"Subscriber for 'probe' threw: subscriber down.", "escalated subscriber down Continue",
		"first -> survivor input=0 cancel=<>", "second -> survivor input=0 cancel=<>")
}
Test("hook dispatcher: a throwing subscriber is reported once and never starves the next",
	_HDN_FailingSubscriber)

_HDN_RecentWheel() {
	Saved := HookDispatcher._last_wheel_tick
	try {
		HookDispatcher._last_wheel_tick := 0
		AssertFalse(HookDispatcher.WasWheelRecently(), "no wheel was ever seen")
		AssertFalse(HookDispatcher.WasWheelSince(1))
		Now := A_TickCount
		HookDispatcher._last_wheel_tick := Now - 181
		AssertFalse(HookDispatcher.WasWheelRecently(), "past the default guard")
		AssertTrue(HookDispatcher.WasWheelRecently(100000))
		AssertTrue(HookDispatcher.WasWheelSince(Now - 1000, 100000), "scrolled after the press")
		AssertFalse(HookDispatcher.WasWheelSince(Now - 100, 100000), "scrolled before the press")
		AssertFalse(HookDispatcher.WasWheelSince(Now - 1000, 100), "the guard has passed")
		AssertFalse(HookDispatcher.WasWheelSince(0, 100000), "no press to compare with")
		AssertTrue(HookDispatcher.WasCtrlWheelRecently(100000))
	} finally
		HookDispatcher._last_wheel_tick := Saved
}
Test("hook dispatcher: only a wheel after the press and inside the guard counts", _HDN_RecentWheel)
