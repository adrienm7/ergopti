; tests/unit/gestures/adapters/test_raw_touchpad_reader.ahk

; ==============================================================================
; MODULE: Raw Touchpad Reader Lifecycle Tests
; DESCRIPTION:
; What the reader of gestures/adapters/raw_touchpad.ahk does from its start to
; its stop: what it subscribes to, which devices it reads, the actions a moving
; touch runs, the shortcuts it claims and the watchdog of a silent touch. The
; natives are recorded in a child process
; (fixtures/platform_child_raw_touchpad.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\..\..\apps\ergoptia\src\windows\tests\support\platform_child.ahk

; The lines of one start.
_RTR_Started(Extra*) {
	Lines := ["start Registering the touchpad's raw HID reports…", "refresh", "subscribe 5 RawTouchpadOwner",
		"success Touchpad raw reports registered; incremental swipes follow the fingers."]
	Lines.Push(Extra*)
	return Lines
}

; Appends lists and single lines into one list.
_RTR_Lines(Parts*) {
	Lines := []
	for Part in Parts {
		if (Part is Array)
			Lines.Push(Part*)
		else
			Lines.Push(Part)
	}
	return Lines
}

_RTR_Stopped(Result) {
	Lines := ["start Removing the touchpad's raw HID reports…", "timer _RawTouchpadWatchdog 0",
		"unsubscribe 5 RawTouchpadOwner"]
	if Result
		Lines.Push("success Touchpad raw reports removed.")
	Lines.Push("stop " . Result)
	return Lines
}

_RTR_StartAndStop() {
	Lines := _RTR_Lines("stop 1", "pause 1",
		"start Registering the touchpad's raw HID reports…", "refresh", "subscribe 5 RawTouchpadOwner",
		"error The touchpad's raw reports could not be registered (refused by Windows); incremental swipes fire once.",
		"start 0", "claim swipe_3_right 0", "stop 1",
		_RTR_Started("start 1"), "Error The raw touchpad reader is already started.",
		_RTR_Stopped(1), "stop 1", _RTR_Started(), _RTR_Stopped(0), "stop 1")
	PlatformChildExpect("raw_touchpad.ahk", "lifecycle", Lines*)
}
Test("raw touchpad reader: it starts once, stops once and survives a refusal (raw-touchpad)", _RTR_StartAndStop)

_RTR_OnlyATouchpadIsRead() {
	Refused(Handle, Reason) => "warn Device " . Handle . " is not read as a touchpad: " . Reason . "."
	Read := ["point 1000 40"]
	Learned := ["describe 10",
		"info Touchpad 10: 5 finger(s), 10.00 x 10.00 units per mm; incremental swipes count millimetres."]
	Lines := _RTR_Lines(_RTR_Started(), "---",
		"describe 20", Refused(20, "collection 0x1/0x5 is no touchpad"),
		"describe 30", Refused(30, "collection 0xD/0x2 is no touchpad"),
		"describe 40", Refused(40, "no descriptor"),
		Learned, Read, Read,
		"info Touchpad 10 removed; its descriptor is forgotten.", Learned, Read,
		"--- stopped", "start Removing the touchpad's raw HID reports…", "timer _RawTouchpadWatchdog 0",
		"unsubscribe 5 RawTouchpadOwner", "success Touchpad raw reports removed.")
	PlatformChildExpect("raw_touchpad.ahk", "devices", Lines*)
}
Test("raw touchpad reader: each device is described once and only a touchpad read (raw-touchpad)",
	_RTR_OnlyATouchpadIsRead)

_RTR_AMovingTouchRunsItsSlot() {
	Points := ["point 1000 40", "point 1040 40", "point 1080 40"]
	Stepped := "debug swipe_3_right: 3 step(s) while the fingers move."
	Lines := _RTR_Lines(_RTR_Started(), "---",
		"describe 10", "info Touchpad 10: 5 finger(s), 10.00 x 10.00 units per mm; incremental swipes count millimetres.",
		Points, "once 1", Stepped, "run swipe_3_right", "run swipe_3_right", "run swipe_3_right", "point 1000 40",
		"--- unrouted", Points, "point 1000 40",
		"--- pair", Points, "point 1000 40")
	; The drain is armed before the step count is logged.
	PlatformChildExpect("raw_touchpad.ahk", "swipe", Lines*)
}
Test("raw touchpad reader: a moving touch runs its routed slot, step by step (raw-touchpad)",
	_RTR_AMovingTouchRunsItsSlot)

_RTR_ShortcutsFollowTheTouch() {
	Points := ["point 1000 40", "point 1040 40", "point 1080 40"]
	Lines := _RTR_Lines("claim swipe_3_right 0", _RTR_Started(), "---", "claim swipe_3_right 0",
		"describe 10", "info Touchpad 10: 5 finger(s), 10.00 x 10.00 units per mm; incremental swipes count millimetres.",
		Points, "once 1", "debug swipe_3_right: 3 step(s) while the fingers move.", "claim tap_3 0",
		"debug swipe_3_right: shortcut swallowed by the moving touch.", "claim swipe_3_right 1",
		; The pause drops the queued steps (no action runs); the stepped swipe
		; still owns a shortcut that arrives right after.
		"pause 1", "debug swipe_3_right: shortcut swallowed by the moving touch.", "claim swipe_3_right 1",
		"--- still", "point 1000 40", "point 1040 40",
		"debug swipe_3_left: shortcut deferred by the moving touch.", "timer _RawTouchpadWatchdog 300",
		"claim swipe_3_left 1", "waited",
		"debug swipe_3_left: the touch did not step; its shortcut fires once.", "once 1",
		"timer _RawTouchpadWatchdog 0", "run swipe_3_left",
		"--- stopped", "start Removing the touchpad's raw HID reports…", "timer _RawTouchpadWatchdog 0",
		"unsubscribe 5 RawTouchpadOwner", "success Touchpad raw reports removed.", "timer _RawTouchpadWatchdog 0")
	PlatformChildExpect("raw_touchpad.ahk", "claims", Lines*)
}
Test("raw touchpad reader: a shortcut is swallowed, deferred or left to act (raw-touchpad)",
	_RTR_ShortcutsFollowTheTouch)
