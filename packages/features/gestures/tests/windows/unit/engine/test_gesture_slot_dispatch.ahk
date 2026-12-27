; tests/unit/gestures/engine/test_gesture_slot_dispatch.ahk

; ==============================================================================
; MODULE: Gesture Slot Dispatch (Windows)
; DESCRIPTION:
; What a touchpad shortcut does: the slot's action runs once, unless gestures
; are off, the slot has none, the AI it needs is off, the moving touch already
; owns the swipe, or a held mouse button cannot be released first.
;
; FEATURES & RATIONALE:
; 1. The action catalogue and the assignments are fixtures; the dispatch and the
;    release of the held buttons and carrier modifiers are the module's own.
; 2. The mouse is replaced by a recorder, so no button is pressed on the desktop.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Harness ========
; ===========================
; ===========================

global _GSD_Calls := []

_GSD_Record(What, *) {
	global _GSD_Calls
	_GSD_Calls.Push(What)
}

_GSD_Boom(*) {
	throw Error("the action refused")
}

_GSD_Catalogue() => Map(
	"gsd_run", {Fn: (*) => _GSD_Record("ran")},
	"none", {Fn: (*) => _GSD_Record("none")},
	"llm_gsd", {Fn: (*) => _GSD_Record("ai")},
	"left_click_toggle", {Fn: (Binding) => _GSD_Record("left " . Binding)},
	"right_click_toggle", {Fn: (Binding) => _GSD_Record("right " . Binding)})

; Runs Body with gestures on, tap_3 bound to gsd_run and no click held, then
; puts every global back.
_GSD_With(Body) {
	global GestureAssignments, GESTURE_ACTIONS, Features, _LLM_Menu, _RawTouchpadOwner, _GSD_Calls
	global GestureLeftClickHeld, GestureRightClickHeld, GestureKeyboardHook
	Saved := {Assignments: GestureAssignments, Actions: GESTURE_ACTIONS, Enabled: Features["gestures"]["enabled"],
		Menu: _LLM_Menu, Raw: _RawTouchpadOwner, Left: GestureLeftClickHeld, Right: GestureRightClickHeld,
		Hook: GestureKeyboardHook}
	try {
		GestureAssignments := Map("tap_3", "gsd_run", "swipe_3_up", "gsd_run")
		GESTURE_ACTIONS := _GSD_Catalogue()
		Features["gestures"]["enabled"] := true
		_LLM_Menu := Map("enabled", false)
		_RawTouchpadOwner := ""
		GestureLeftClickHeld := false, GestureRightClickHeld := false, GestureKeyboardHook := 0
		_GSD_Calls := []
		Click.DefineProp("Call", {Call: (*) => 0})
		Body.Call()
	} finally {
		Click.DeleteProp("Call")
		GestureAssignments := Saved.Assignments
		GESTURE_ACTIONS := Saved.Actions
		Features["gestures"]["enabled"] := Saved.Enabled
		_LLM_Menu := Saved.Menu
		_RawTouchpadOwner := Saved.Raw
		GestureLeftClickHeld := Saved.Left, GestureRightClickHeld := Saved.Right, GestureKeyboardHook := Saved.Hook
	}
}

_GSD_Logged(Callback) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Callback()
	finally LoggerClearTestSink()
	Text := ""
	for _, Line in Lines
		Text .= Line . "`n"
	return Text
}

_GSD_CallsText() {
	global _GSD_Calls
	Text := ""
	for _, Call in _GSD_Calls
		Text .= (A_Index = 1 ? "" : ",") . Call
	return Text
}





; =============================
; =============================
; ======= 2/ Dispatch =========
; =============================
; =============================

_GSD_Runs() => _GSD_With(_GSD_RunsBody)
_GSD_RunsBody() {
	global GestureAssignments
	Result := ""
	Text := _GSD_Logged(() => Result := GestureRunSlotAction("tap_3"))
	AssertEqual("ran", _GSD_CallsText(), "the bound action runs once")
	AssertContains(Text, "Dispatching gesture: tap_3 -> gsd_run")
	AssertContains(Text, "Gesture tap_3 dispatched successfully")
	AssertTrue(GestureRunSlotAction("tap_3"), "and the start is reported")
	GestureDispatch("tap_3")
	AssertEqual("ran,ran,ran", _GSD_CallsText(), "the shortcut path runs it too")
	GestureInvokeAction.DefineProp("Call", {Call: (*) => _GSD_Boom()})
	try Text := _GSD_Logged(() => Result := GestureRunSlotAction("tap_3"))
	finally GestureInvokeAction.DeleteProp("Call")
	AssertFalse(Result, "an action that cannot be invoked is not reported as started")
	AssertContains(Text, "Gesture tap_3 action 'gsd_run' threw: the action refused")
}
Test("gesture dispatch: the slot's action runs once", _GSD_Runs)

_GSD_Nothing() => _GSD_With(_GSD_NothingBody)
_GSD_NothingBody() {
	global GestureAssignments, Features
	for _, Action in ["none", "gsd_unknown"] {
		GestureAssignments["tap_3"] := Action
		AssertFalse(GestureRunSlotAction("tap_3"), Action . " runs nothing")
	}
	AssertFalse(GestureRunSlotAction("swipe_4_up"), "a slot without an assignment runs nothing")
	GestureAssignments["tap_3"] := "gsd_run"
	Features["gestures"]["enabled"] := false
	AssertFalse(GestureRunSlotAction("tap_3"), "gestures off run nothing")
	AssertEqual("", _GSD_CallsText())
}
Test("gesture dispatch: nothing runs without an action or with gestures off", _GSD_Nothing)

_GSD_EarlyHotkey() => _GSD_With(_GSD_EarlyHotkeyBody)
_GSD_EarlyHotkeyBody() {
	global GestureAssignments, GESTURE_ACTIONS, Features
	Kept := GestureAssignments
	GestureAssignments := unset
	try AssertFalse(GestureRunSlotAction("tap_3"), "before the assignments are read")
	finally GestureAssignments := Kept
	Kept := GESTURE_ACTIONS
	GESTURE_ACTIONS := unset
	try AssertFalse(GestureRunSlotAction("tap_3"), "before the catalogue exists")
	finally GESTURE_ACTIONS := Kept
	Kept := Features
	Features := unset
	try AssertFalse(GestureRunSlotAction("tap_3"), "before the features are read")
	finally Features := Kept
	AssertEqual("", _GSD_CallsText())
}
Test("gesture dispatch: a shortcut arriving during start-up is ignored", _GSD_EarlyHotkey)

_GSD_AiOff() => _GSD_With(_GSD_AiOffBody)
_GSD_AiOffBody() {
	global GestureAssignments, _LLM_Menu
	GestureAssignments["tap_3"] := "llm_gsd"
	Result := ""
	Text := _GSD_Logged(() => Result := GestureRunSlotAction("tap_3"))
	AssertFalse(Result, "an AI action is held back while the AI is off")
	AssertContains(Text, "Gesture tap_3 -> llm_gsd held back: the AI is off")
	AssertEqual("", _GSD_CallsText())
	_LLM_Menu["enabled"] := true
	AssertTrue(GestureRunSlotAction("tap_3"), "and runs once it is on")
	AssertEqual("ai", _GSD_CallsText())
}
Test("gesture dispatch: an AI action waits for the AI", _GSD_AiOff)

_GSD_HeldButtons() => _GSD_With(_GSD_HeldButtonsBody)
_GSD_HeldButtonsBody() {
	global GestureAssignments, GestureLeftClickHeld, GestureRightClickHeld
	GestureLeftClickHeld := true, GestureRightClickHeld := true
	AssertTrue(GestureRunSlotAction("tap_3"))
	AssertFalse(GestureLeftClickHeld, "a held left button is released first")
	AssertFalse(GestureRightClickHeld, "so is the right one")
	for _, Button in ["left", "right"] {
		GestureLeftClickHeld := true, GestureRightClickHeld := true
		GestureAssignments["tap_3"] := Button . "_click_toggle"
		AssertTrue(GestureRunSlotAction("tap_3"))
		AssertTrue(GestureLeftClickHeld && GestureRightClickHeld, "a click toggle keeps the holds: " . Button)
	}
	AssertEqual("ran,left gesture__tap_3,right gesture__tap_3", _GSD_CallsText(), "the toggle learns its slot")
}
Test("gesture dispatch: a held button is released before any other action", _GSD_HeldButtons)

_GSD_PendingRelease() => _GSD_With(_GSD_PendingReleaseBody)
_GSD_PendingReleaseBody() {
	global GestureLeftClickHeld, GestureRightClickHeld, GestureKeyboardHook
	; A watcher that cannot be stopped leaves the release unsettled: of one
	; button when the other is held, of both otherwise.
	GestureKeyboardHook := "not an input hook"
	for _, Held in [[false, true], [true, false], [false, false]] {
		GestureLeftClickHeld := Held[1], GestureRightClickHeld := Held[2]
		Result := ""
		Text := _GSD_Logged(() => Result := GestureRunSlotAction("tap_3"))
		AssertFalse(Result, "refused while a release is pending")
		AssertContains(Text, "Gesture tap_3 was refused because a synthetic mouse button release remains pending")
	}
	AssertEqual("", _GSD_CallsText())
}
Test("gesture dispatch: no action over a button that may still be down", _GSD_PendingRelease)

_GSD_Claimed() => _GSD_With(_GSD_ClaimedBody)
_GSD_ClaimedBody() {
	global _RawTouchpadOwner
	Verdict := "swallow"
	_RawTouchpadOwner := {ClaimShortcut: (this, Slot, Tick) => Verdict}
	SendEvent("{LShift down}")
	try {
		GestureDispatch("swipe_3_up")
		AssertEqual("", _GSD_CallsText(), "a swipe the moving touch stepped is not run again")
		AssertFalse(GetKeyState("LShift"), "but its carrier modifiers are released")
	} finally SendEvent("{LShift up}")
	Verdict := "dispatch"
	GestureDispatch("swipe_3_up")
	AssertEqual("ran", _GSD_CallsText(), "a swipe it did not step runs")
	SendEvent("{LShift down}")
	try {
		AssertTrue(GestureRunSlotAction("tap_3"))
		AssertFalse(GetKeyState("LShift"), "the carrier is released before the action")
	} finally SendEvent("{LShift up}")
}
Test("gesture dispatch: a swipe the touch owns is not run twice", _GSD_Claimed)





; =======================================
; =======================================
; ======= 3/ Carrier modifiers ==========
; =======================================
; =======================================

_GSD_CarrierRelease() {
	Sent := []
	Emit := (Payload) => Sent.Push(Payload)
	AssertTrue(GestureReleaseOwnedCarrierModifiers((Key, Mode := "") => Mode != "P", Emit))
	AssertEqual("{Blind}{LControl Up}{RControl Up}{LShift Up}{RShift Up}{LWin Up}{RWin Up}", Sent[1],
		"every stuck Ctrl, Shift and Win is released")
	for _, Stuck in ["LControl", "RControl", "LShift", "RShift", "LWin", "RWin"] {
		Sent.Length := 0
		AssertTrue(GestureReleaseOwnedCarrierModifiers(
			((Want, Key, Mode := "") => Mode != "P" && Key = Want).Bind(Stuck), Emit))
		AssertEqual("{Blind}{" . Stuck . " Up}", Sent[1], Stuck . " alone")
	}
	Sent.Length := 0
	AssertTrue(GestureReleaseOwnedCarrierModifiers((Key, Mode := "") => false, Emit))
	AssertEqual(0, Sent.Length, "nothing held sends nothing")
	Result := ""
	Text := _GSD_Logged(() => Result := GestureReleaseOwnedCarrierModifiers((Key, Mode := "") => Mode != "P", _GSD_Boom))
	AssertFalse(Result, "a release Windows refused is reported")
	AssertContains(Text, "Carrier modifier release failed: the action refused")
}
Test("gesture dispatch: only stuck carrier modifiers are released", _GSD_CarrierRelease)

; A release Windows refuses stops the action and the shortcut, which would
; otherwise be sent on top of the stuck modifier.
_GSD_RefusedRelease() => _GSD_With(_GSD_RefusedReleaseBody)
_GSD_RefusedReleaseBody() {
	Sent := []
	SendEvent("{LShift down}")
	try {
		SendEvent.DefineProp("Call", {Call: (*) => _GSD_Boom()})
		try {
			AssertFalse(GestureRunSlotAction("tap_3"), "no action over a stuck modifier")
			global _AHK_SendBatch
			Saved := _AHK_SendBatch
			_AHK_SendBatch := (Keys) => Sent.Push(Keys)
			try GestureSendShortcut("!{Left}")
			finally _AHK_SendBatch := Saved
		} finally SendEvent.DeleteProp("Call")
	} finally SendEvent("{LShift up}")
	AssertEqual("", _GSD_CallsText())
	AssertEqual(0, Sent.Length, "and no shortcut")
}
Test("gesture dispatch: a modifier that cannot be released stops the gesture", _GSD_RefusedRelease)
