; tests/unit/gestures/engine/test_gesture_click_hold.ahk

; ==============================================================================
; MODULE: Gesture Click Hold (Windows)
; DESCRIPTION:
; A gesture holds a mouse button down until the next key or mouse press. What
; the user sees: the button goes down and up once, every release path stays
; armed while it may be down, and a failure is logged and never leaves a button
; held without an owner.
;
; FEATURES & RATIONALE:
; 1. The mouse and the keyboard watcher are stand-ins, so that no button is
;    pressed on the desktop and each native refusal can be produced.
; 2. The values the module loads with are read before any test runs.
; ==============================================================================

#Requires AutoHotkey v2.0

global _GCH_AtLoad := [GestureLeftClickHeld, GestureRightClickHeld, GestureKeyboardHook,
	GestureLeftClickOwner, GestureRightClickOwner]





; ===========================
; ===========================
; ======= 1/ Harness ========
; ===========================
; ===========================

class _GCH_World {
	static Clicks := []
	static Hooks := []
	static FailClick := Map()
	static FailStart := false
	static FailStop := false
	static FailUnregister := false
}

class _GCH_Hook {
	__New(Options) {
		this.Options := Options
		this.Keys := ""
		this.InProgress := false
		this.Stops := 0
		this.OnKeyDown := ""
	}
	KeyOpt(Keys, KeyOptions) {
		this.Keys := Keys . " " . KeyOptions
	}
	Start() {
		if _GCH_World.FailStart
			throw Error("start refused")
		this.InProgress := true
	}
	Stop() {
		if _GCH_World.FailStop
			throw Error("stop refused")
		this.Stops += 1
		this.InProgress := false
	}
}

_GCH_Click(this, Button, Edge) {
	_GCH_World.Clicks.Push(Button . " " . Edge . (A_IsCritical ? "" : " unguarded"))
	if _GCH_World.FailClick.Has(Edge)
		throw Error(Edge . " refused")
}

_GCH_NewHook(this, Options) {
	Hook := _GCH_Hook(Options)
	_GCH_World.Hooks.Push(Hook)
	return Hook
}

; Runs Body on a world with no held button, then puts every global back.
_GCH_With(Body) {
	global GestureLeftClickHeld, GestureRightClickHeld, GestureKeyboardHook
	global GestureLeftClickOwner, GestureRightClickOwner, GestureBindingWriteOwners
	Saved := [GestureLeftClickHeld, GestureRightClickHeld, GestureKeyboardHook,
		GestureLeftClickOwner, GestureRightClickOwner, GestureBindingWriteOwners]
	Unregister := HookDispatcher.GetOwnPropDesc("Unregister")
	; AutoHotkey's own constructor is a property of the class: deleting the
	; stand-in would leave no later test able to create a keyboard watcher.
	NewHook := InputHook.GetOwnPropDesc("Call")
	try {
		GestureLeftClickHeld := false, GestureRightClickHeld := false, GestureKeyboardHook := 0
		GestureLeftClickOwner := 0, GestureRightClickOwner := 0, GestureBindingWriteOwners := Map()
		_GCH_World.Clicks := [], _GCH_World.Hooks := [], _GCH_World.FailClick := Map()
		_GCH_World.FailStart := false, _GCH_World.FailStop := false
		Click.DefineProp("Call", {Call: _GCH_Click})
		InputHook.DefineProp("Call", {Call: _GCH_NewHook})
		Body.Call()
	} finally {
		HookDispatcher.DefineProp("Unregister", Unregister)
		for _, Release in [GestureReleaseLeftClick, GestureReleaseRightClick] {
			HookDispatcher.Unregister("mouse_rdown", Release)
			HookDispatcher.Unregister("mouse_ldown", Release)
		}
		Click.DeleteProp("Call")
		InputHook.DefineProp("Call", NewHook)
		GestureLeftClickHeld := Saved[1], GestureRightClickHeld := Saved[2], GestureKeyboardHook := Saved[3]
		GestureLeftClickOwner := Saved[4], GestureRightClickOwner := Saved[5], GestureBindingWriteOwners := Saved[6]
	}
}

_GCH_Test(Name, Body) => Test("gesture click hold: " . Name, _GCH_With.Bind(Body))

_GCH_GivesInputHookBack() {
	Inside := {}
	_GCH_With(() => Inside.Hook := InputHook("L0"))
	AssertTrue(Inside.Hook is _GCH_Hook, "the scenario works on the stand-in")
	AssertTrue(InputHook("L0") is InputHook, "the tests after it create real keyboard watchers")
}
Test("gesture click hold: the real keyboard watcher comes back after a scenario", _GCH_GivesInputHookBack)

; The same case for each button.
_GCH_TestSides(Name, Body) {
	for _, Side in _GCH_Sides()
		_GCH_Test(Side.Name . " button, " . Name, Body.Bind(Side))
}

_GCH_Logged(Callback) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Callback()
	finally LoggerClearTestSink()
	Text := ""
	for _, Line in Lines
		Text .= Line . "`n"
	return Text
}

_GCH_Clicks() {
	Text := ""
	for _, Entry in _GCH_World.Clicks
		Text .= (A_Index = 1 ? "" : ",") . Entry
	return Text
}

; Which mouse presses would release this button.
_GCH_Armed(Release) {
	Armed := ""
	for _, Event in ["mouse_ldown", "mouse_rdown"] {
		for _, Subscriber in HookDispatcher._subscribers.Get(Event, []) {
			if (Subscriber == Release)
				Armed .= Event . " "
		}
	}
	return Armed
}

_GCH_Other(Side) => _GCH_Sides()[Side.Name = "left" ? 2 : 1]

_GCH_Sides() => [
	{Name: "left", Button: "Left", Toggle: GestureToggleLeftClick, Release: GestureReleaseLeftClick,
		Action: "left_click_toggle"},
	{Name: "right", Button: "Right", Toggle: GestureToggleRightClick, Release: GestureReleaseRightClick,
		Action: "right_click_toggle"}]

_GCH_Held(Side) {
	global GestureLeftClickHeld, GestureRightClickHeld
	return Side.Name = "left" ? GestureLeftClickHeld : GestureRightClickHeld
}

_GCH_Hold(Side, Value) {
	global GestureLeftClickHeld, GestureRightClickHeld
	if (Side.Name = "left")
		GestureLeftClickHeld := Value
	else
		GestureRightClickHeld := Value
}

_GCH_Owner(Side) {
	global GestureLeftClickOwner, GestureRightClickOwner
	return Side.Name = "left" ? GestureLeftClickOwner : GestureRightClickOwner
}





; =================================
; =================================
; ======= 2/ Toggle ===============
; =================================
; =================================

_GCH_Loaded() {
	global _GCH_AtLoad
	for Index, Value in _GCH_AtLoad
		AssertTrue(Value is Integer && Value = 0, "nothing is held or watched at load: " . Index)
}
Test("gesture click hold: the module loads holding nothing", _GCH_Loaded)

_GCH_Cycle(Side) {
	global GestureKeyboardHook
	_GCH_World.Clicks := []
	Result := ""
	Text := _GCH_Logged(() => Result := Side.Toggle.Call("gesture__tap_3"))
	AssertTrue(Result, Side.Name . " is held")
	AssertContains(Text, "Enabling " . Side.Name . "-click hold mode…")
	AssertContains(Text, Side.Button . "-click hold mode enabled.")
	AssertEqual(Side.Button . " Down", _GCH_Clicks(), "one press, under Critical")
	AssertFalse(A_IsCritical, "Critical is given back")
	AssertTrue(_GCH_Held(Side))
	AssertEqual("gesture__tap_3", _GCH_Owner(Side).BindingId, "the hold knows its binding")
	AssertEqual("mouse_ldown mouse_rdown ", _GCH_Armed(Side.Release), "either mouse press releases it")
	Hook := GestureKeyboardHook
	AssertEqual("V L0", Hook.Options, "keys pass through and no text is kept")
	AssertEqual("{All} NI", Hook.Keys, "every key is reported")
	AssertTrue(Hook.OnKeyDown == GestureOnKeyDown, "and releases the button")
	AssertTrue(Hook.InProgress, "the watcher runs")
	Text := _GCH_Logged(() => Result := Side.Toggle.Call("gesture__tap_3"))
	AssertTrue(Result, Side.Name . " is released by the same gesture")
	AssertContains(Text, "Disabling " . Side.Name . "-click hold mode…")
	AssertContains(Text, Side.Button . "-click hold mode disabled.")
	AssertEqual(Side.Button . " Down," . Side.Button . " Up", _GCH_Clicks())
	AssertFalse(_GCH_Held(Side))
	AssertEqual(0, _GCH_Owner(Side), "no owner is left")
	AssertEqual("", _GCH_Armed(Side.Release), "the mouse presses are let go")
	AssertEqual(0, GestureKeyboardHook, "the watcher is stopped")
	AssertEqual(1, Hook.Stops)
	AssertFalse(A_IsCritical)
}
_GCH_TestSides("the same gesture presses and releases the button", _GCH_Cycle)

_GCH_Admission(Side) {
	global GestureBindingWriteOwners, GestureKeyboardHook
	GestureBindingWriteOwners := Map("gesture__tap_3", true)
	AssertFalse(Side.Toggle.Call("gesture__tap_3"), "a binding being rewritten holds nothing")
	AssertEqual("", _GCH_Clicks())
	AssertEqual(0, GestureKeyboardHook)
	GestureBindingWriteOwners := Map("", true)
	AssertTrue(Side.Toggle.Call(), "a toggle without binding is not one being rewritten")
	AssertEqual("", _GCH_Owner(Side).BindingId)
	AssertTrue(Side.Release.Call())
	_GCH_World.Clicks := []
	Suspend(true)
	try {
		AssertFalse(Side.Toggle.Call(), "a paused driver presses nothing")
		AssertEqual("", _GCH_Clicks())
		AssertEqual(0, GestureKeyboardHook)
		_GCH_Hold(Side, true)
		AssertTrue(Side.Toggle.Call(), "but still releases what it holds")
		AssertEqual(Side.Button . " Up", _GCH_Clicks())
	} finally Suspend(false)
	_GCH_World.Clicks := []
	AssertFalse(A_IsCritical)
}
_GCH_TestSides("a paused or rewritten binding holds nothing", _GCH_Admission)





; ===============================
; ===============================
; ======= 3/ Refusals ===========
; ===============================
; ===============================

_GCH_PressRefused(Side) {
	global GestureKeyboardHook
	Other := _GCH_Other(Side)
	for _, OtherHeld in [false, true] {
		_GCH_World.Clicks := [], GestureKeyboardHook := 0
		_GCH_Hold(Other, OtherHeld)
		_GCH_World.FailClick := Map("Down", true)
		Result := ""
		Text := _GCH_Logged(() => Result := Side.Toggle.Call("b"))
		AssertFalse(Result)
		AssertEqual(Side.Button . " Down," . Side.Button . " Up", _GCH_Clicks(), "the press is taken back")
		AssertFalse(_GCH_Held(Side))
		AssertEqual("", _GCH_Armed(Side.Release))
		AssertContains(Text, "Could not enable " . Side.Name . "-click hold mode: Down refused.")
		if OtherHeld
			AssertTrue(GestureKeyboardHook.InProgress, "the other hold keeps its watcher")
		else
			AssertEqual(0, GestureKeyboardHook, "no watcher without a hold")
		AssertFalse(A_IsCritical)
	}
	_GCH_Hold(Other, false)
}
_GCH_TestSides("a refused press leaves nothing held", _GCH_PressRefused)

_GCH_PressAndReleaseRefused(Side) {
	global GestureKeyboardHook
	_GCH_World.FailClick := Map("Down", true, "Up", true)
	Result := ""
	Text := _GCH_Logged(() => Result := Side.Toggle.Call("b"))
	AssertFalse(Result)
	AssertTrue(_GCH_Held(Side), "a button that may be down stays owned")
	AssertEqual("b", _GCH_Owner(Side).BindingId)
	AssertEqual("mouse_ldown mouse_rdown ", _GCH_Armed(Side.Release), "a mouse press can retry")
	AssertTrue(GestureKeyboardHook.InProgress, "so can a key")
	AssertContains(Text, "Could not release " . Side.Name . "-click hold after setup failure; recovery ownership was retained: Up refused.")
	AssertContains(Text, "Could not enable " . Side.Name . "-click hold mode: Down refused.")
	AssertFalse(A_IsCritical)
	Text := _GCH_Logged(() => Result := Side.Release.Call())
	AssertFalse(Result, "a refused release is reported")
	AssertContains(Text, "Could not release " . Side.Name . "-click hold; recovery ownership was retained: Up refused.")
	AssertTrue(_GCH_Held(Side))
	AssertTrue(GestureKeyboardHook.InProgress)
	AssertFalse(A_IsCritical)
	_GCH_World.FailClick := Map()
	AssertTrue(Side.Release.Call(), "the retry releases it")
	AssertFalse(_GCH_Held(Side))
	_GCH_World.Clicks := []
}
_GCH_TestSides("a button that may still be down keeps its owner", _GCH_PressAndReleaseRefused)

_GCH_CleanupRefused(Side) {
	global GestureKeyboardHook
	Unregister := HookDispatcher.GetOwnPropDesc("Unregister")
	HookDispatcher.DefineProp("Unregister", {Call: (this, Event, *) => _GCH_Refuse(Event)})
	try {
		_GCH_World.FailClick := Map("Down", true)
		Result := ""
		Text := _GCH_Logged(() => Result := Side.Toggle.Call())
		AssertFalse(Result)
		AssertContains(Text, "Could not remove " . Side.Name . "-click right-button cleanup: mouse_rdown kept.")
		AssertContains(Text, "Could not remove " . Side.Name . "-click left-button cleanup: mouse_ldown kept.")
		AssertEqual(0, GestureKeyboardHook, "the rollback finishes")
		_GCH_World.FailClick := Map()
		AssertTrue(Side.Toggle.Call())
		Text := _GCH_Logged(() => Result := Side.Release.Call())
		AssertTrue(Result, "the button is up whatever the cleanup says")
		AssertContains(Text, "Could not remove " . Side.Name . "-click right-button cleanup: mouse_rdown kept.")
		AssertContains(Text, "Could not remove " . Side.Name . "-click left-button cleanup: mouse_ldown kept.")
		AssertFalse(_GCH_Held(Side))
		AssertEqual(0, GestureKeyboardHook)
	} finally HookDispatcher.DefineProp("Unregister", Unregister)
	_GCH_World.Clicks := []
}
_GCH_Refuse(Event) {
	throw Error(Event . " kept")
}
_GCH_TestSides("a failed cleanup is logged and the release goes on", _GCH_CleanupRefused)

_GCH_WatcherRefused(Side) {
	global GestureKeyboardHook
	_GCH_World.FailStart := true
	Result := ""
	Text := _GCH_Logged(() => Result := Side.Toggle.Call())
	AssertFalse(Result)
	AssertEqual("", _GCH_Clicks(), "no press without a watcher to release it")
	AssertEqual(0, GestureKeyboardHook)
	AssertContains(Text, "Could not enable " . Side.Name . "-click hold mode: start refused.")
	AssertThrows(() => GestureStartKeyboardWatcher(), "the watcher reports its refused start")
	AssertEqual(0, GestureKeyboardHook, "and leaves no watcher behind")
	_GCH_World.FailStart := false
	AssertTrue(Side.Toggle.Call())
	_GCH_World.FailStop := true
	Text := _GCH_Logged(() => Result := Side.Release.Call())
	AssertFalse(Result, "a watcher still running is reported")
	AssertFalse(_GCH_Held(Side), "though the button is up")
	AssertFalse(InStr(Text, Side.Button . "-click hold mode disabled."), "no success is claimed")
	AssertContains(Text, "Could not stop the keyboard watcher; cleanup ownership was retained: stop refused.")
	AssertFalse(A_IsCritical)
	_GCH_World.FailStop := false
	AssertTrue(Side.Release.Call(), "releasing again stops it")
	AssertEqual(0, GestureKeyboardHook)
	_GCH_World.Clicks := []
}
_GCH_TestSides("no press without a watcher, and a stuck watcher is reported", _GCH_WatcherRefused)





; =============================================
; =============================================
; ======= 4/ Release paths ====================
; =============================================
; =============================================

_GCH_NothingHeld(Side) {
	global GestureKeyboardHook
	Other := _GCH_Other(Side)
	Hook := _GCH_Hook("x")
	GestureKeyboardHook := Hook
	_GCH_Hold(Other, true)
	AssertTrue(Side.Release.Call(), "nothing of its own to release")
	AssertTrue(GestureKeyboardHook == Hook, "the other hold keeps its watcher")
	_GCH_Hold(Other, false)
	AssertTrue(Side.Release.Call())
	AssertEqual(0, GestureKeyboardHook, "an idle watcher is stopped")
	AssertEqual("", _GCH_Clicks())
}
_GCH_TestSides("releasing nothing only retires an idle watcher", _GCH_NothingHeld)

_GCH_SharedWatcher() {
	global GestureKeyboardHook
	AssertTrue(GestureToggleLeftClick())
	First := GestureKeyboardHook
	AssertTrue(GestureToggleRightClick())
	AssertTrue(GestureKeyboardHook == First, "both holds share the watcher")
	AssertEqual(1, _GCH_World.Hooks.Length)
	AssertTrue(GestureReleaseLeftClick())
	AssertTrue(GestureKeyboardHook == First, "it stays for the other button")
	AssertTrue(GestureToggleLeftClick())
	AssertTrue(GestureReleaseRightClick())
	AssertTrue(GestureKeyboardHook == First, "and the other way round")
	AssertTrue(GestureReleaseLeftClick())
	AssertEqual(0, GestureKeyboardHook)
}
_GCH_Test("the two holds share one watcher until both are up", _GCH_SharedWatcher)

_GCH_Watcher() {
	global GestureKeyboardHook
	AssertTrue(GestureStopKeyboardWatcher(), "no watcher to stop")
	AssertTrue(GestureStartKeyboardWatcher())
	First := GestureKeyboardHook
	AssertTrue(GestureStartKeyboardWatcher(), "a running watcher is kept")
	AssertTrue(GestureKeyboardHook == First)
	First.InProgress := false
	AssertTrue(GestureStartKeyboardWatcher(), "an ended one is replaced")
	AssertFalse(GestureKeyboardHook == First)
	AssertEqual(1, First.Stops, "after being stopped")
	AssertFalse(A_IsCritical)
	Second := GestureKeyboardHook
	Second.InProgress := false
	_GCH_World.FailStop := true
	Raised := ""
	try GestureStartKeyboardWatcher()
	catch as Err
		Raised := Err.Message
	AssertEqual("the previous keyboard watcher still owns its native hook", Raised)
	AssertTrue(GestureKeyboardHook == Second, "the stuck one stays owned")
	AssertFalse(A_IsCritical)
	_GCH_World.FailStop := false
	Result := ""
	GestureKeyboardHook := "not a hook"
	Text := _GCH_Logged(() => Result := GestureStopKeyboardWatcher())
	AssertFalse(Result)
	AssertContains(Text, "Keyboard watcher state is not an owned InputHook object")
	; A watcher replaced while its predecessor stops is not forgotten.
	Successor := _GCH_Hook("x")
	GestureKeyboardHook := {Stop: (this) => GestureKeyboardHook := Successor}
	AssertTrue(GestureStopKeyboardWatcher())
	AssertTrue(GestureKeyboardHook == Successor)
}
_GCH_Test("the watcher is replaced only once its predecessor is stopped", _GCH_Watcher)

_GCH_AnyKey() {
	global GestureKeyboardHook
	for _, Paused in [false, true] {
		GestureToggleLeftClick(), GestureToggleRightClick()
		Hook := GestureKeyboardHook
		GestureOnKeyDown(_GCH_Hook("stale"), 65, 30)
		AssertTrue(_GCH_Held(_GCH_Sides()[1]) && _GCH_Held(_GCH_Sides()[2]), "a retired watcher releases nothing")
		_GCH_World.Clicks := []
		Suspend(Paused)
		try GestureOnKeyDown(Hook, 65, 30)
		finally Suspend(false)
		AssertEqual("Left Up,Right Up", _GCH_Clicks(), "any key releases both buttons, paused or not")
		AssertEqual(0, GestureKeyboardHook)
		AssertFalse(A_IsCritical)
	}
}
_GCH_Test("any key releases the held buttons", _GCH_AnyKey)

_GCH_BindingHold(Side) {
	global GestureKeyboardHook
	Other := _GCH_Other(Side)
	AssertEqual(0, GestureCaptureBindingHold("b", Side.Action), "nothing held yet")
	AssertTrue(Side.Toggle.Call("b"))
	Owner := GestureCaptureBindingHold("b", Side.Action)
	AssertTrue(Owner == _GCH_Owner(Side), "the binding's own hold")
	AssertEqual(0, GestureCaptureBindingHold("other", Side.Action), "another binding owns nothing")
	AssertEqual(0, GestureCaptureBindingHold("b", Other.Action), "nor another button")
	AssertEqual(0, GestureCaptureBindingHold("b", "copy"))
	AssertEqual(0, GestureCaptureBindingHold("", Side.Action))
	AssertEqual(0, GestureCaptureBindingHold(7, Side.Action))
	AssertTrue(GestureReleaseCapturedBindingHold(Side.Action, 0), "nothing captured")
	AssertTrue(GestureReleaseCapturedBindingHold(Side.Action, {BindingId: "b"}), "an older hold")
	AssertTrue(GestureReleaseCapturedBindingHold(Other.Action, Owner))
	AssertTrue(GestureReleaseCapturedBindingHold("copy", Owner))
	AssertTrue(_GCH_Held(Side), "none of those releases it")
	AssertFalse(A_IsCritical)
	AssertTrue(GestureReleaseCapturedBindingHold(Side.Action, Owner))
	AssertFalse(_GCH_Held(Side), "the captured hold is released")
	AssertFalse(A_IsCritical)
	AssertTrue(GestureReleaseCapturedBindingHold(Side.Action, Owner), "once")
}
_GCH_TestSides("an assignment change releases the hold its binding made", _GCH_BindingHold)

_GCH_EmptyBinding(Side) {
	AssertTrue(Side.Toggle.Call(""))
	AssertEqual(0, GestureCaptureBindingHold("", Side.Action), "a hold without a binding is nobody's")
	AssertTrue(Side.Release.Call())
}
_GCH_TestSides("a hold without a binding is never captured", _GCH_EmptyBinding)
