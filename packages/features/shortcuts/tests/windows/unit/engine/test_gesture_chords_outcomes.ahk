; tests/unit/shortcuts/engine/test_gesture_chords_outcomes.ahk

; ==============================================================================
; MODULE: Gesture Modifier Chords and Wraps (Windows)
; DESCRIPTION:
; The actions made from the shared modifier chord file, what a damaged file
; leaves registered, and what the display mirror remembers.
; ==============================================================================

#Requires AutoHotkey v2.0

; Registers from the given file text into empty registries, then restores them.
_A4Chords(Raw, Body) {
	global GESTURE_ACTIONS, GESTURE_MODIFIER_ACTION_PARTS, GESTURE_MODIFIER_ACTION_GROUPS
	Saved := [GESTURE_ACTIONS, GESTURE_MODIFIER_ACTION_PARTS, GESTURE_MODIFIER_ACTION_GROUPS]
	Read := []
	try {
		GESTURE_ACTIONS := Map(), GESTURE_MODIFIER_ACTION_PARTS := Map(), GESTURE_MODIFIER_ACTION_GROUPS := []
		Records := _A4Logs()
		_A4Stub(FSRead, (Path) => (Read.Push(Path), Raw))
		_GestureRegisterModifierChords()
		Body.Call(Records, Read)
	} finally {
		_A4Unstub()
		GESTURE_ACTIONS := Saved[1], GESTURE_MODIFIER_ACTION_PARTS := Saved[2]
		GESTURE_MODIFIER_ACTION_GROUPS := Saved[3]
	}
}

_A4ChordsRegistered(Records, Read) {
	global _SharedDir, GESTURE_ACTIONS, GESTURE_MODIFIER_ACTION_PARTS, GESTURE_MODIFIER_ACTION_GROUPS
	AssertEqual(_SharedDir . "\shortcuts\data\actions\modifier_chords.json", Read[1])
	AssertEqual(9, GESTURE_ACTIONS.Count, "three combinations of three keys")
	AssertEqual(3, GESTURE_MODIFIER_ACTION_GROUPS.Length)
	Both := GESTURE_MODIFIER_ACTION_GROUPS[3]
	AssertEqual(2, Both.Modifiers.Length)
	AssertEqual("ctrl", Both.Modifiers[1])
	AssertEqual("shift", Both.Modifiers[2])
	AssertEqual("ctrl_shift_a", Both.Actions[1])
	AssertEqual("ctrl_shift_space", Both.Actions[2])
	AssertEqual("shift_a", GESTURE_MODIFIER_ACTION_GROUPS[2].Actions[1])
	Sent := []
	_A4Stub(GestureSendShortcut, (Keys) => Sent.Push(Keys))
	for Id in ["ctrl_a", "shift_space", "ctrl_shift_dot"]
		GESTURE_ACTIONS[Id].Fn.Call()
	AssertEqual("^a", Sent[1])
	AssertEqual("+{Space}", Sent[2])
	AssertEqual("^+.", Sent[3])
	AssertEqual("a", GESTURE_ACTIONS["ctrl_a"].Key)
	AssertEqual("Space", GESTURE_ACTIONS["shift_space"].Key, "a tap-hold types the bare key")
	AssertEqual(".", GESTURE_ACTIONS["ctrl_dot"].Key)
	AssertEqual("ctrl", GESTURE_ACTIONS["ctrl_a"].Mods[1])
	AssertEqual(1, GESTURE_ACTIONS["ctrl_a"].Mods.Length)
	AssertEqual("space", GESTURE_MODIFIER_ACTION_PARTS["ctrl_space"].KeyDef["id"])
	AssertEqual("ctrl", GESTURE_MODIFIER_ACTION_PARTS["ctrl_space"].Modifiers[1])
	AssertEqual(0, Records.Length)
}

_A4ChordsFile() {
	return '{"keys":[{"id":"a"},{"id":"space","windows_key":"{Space}","windows_hotkey_key":"Space"},'
		. '{"id":"dot","windows_key":"."}],"platforms":{"windows":{"modifiers":'
		. '[{"id":"ctrl","ahk_prefix":"^"},{"id":"shift","ahk_prefix":"+"}]}}}'
}
Test("gesture chords: every combination of modifiers and keys is an action (gesture-chords)",
	() => _A4Chords(_A4ChordsFile(), _A4ChordsRegistered))

_A4ChordsNothing(Warning, Records, Read) {
	global GESTURE_ACTIONS, GESTURE_MODIFIER_ACTION_GROUPS
	AssertEqual(0, GESTURE_ACTIONS.Count)
	AssertEqual(0, GESTURE_MODIFIER_ACTION_GROUPS.Length)
	if Warning == ""
		AssertEqual(0, Records.Length)
	else
		AssertContains(_A4LogText(Records), "warn gestures " . Warning)
}

_A4ChordsDamaged() {
	_A4Chords(false, _A4ChordsNothing.Bind("Cannot load shared modifier chords from '"))
	_A4Chords("{", _A4ChordsNothing.Bind("Cannot load shared modifier chords: "))
	for Raw in ["[]", '{"platforms":{"windows":{"modifiers":[]}}}', '{"keys":[{"id":"a"}]}',
		'{"keys":[{"id":"a"}],"platforms":{}}', '{"keys":[{"id":"a"}],"platforms":{"windows":{}}}',
		'{"keys":[{"id":"a"}],"platforms":{"windows":{"modifiers":"ctrl"}}}']
		_A4Chords(Raw, _A4ChordsNothing.Bind(""))
}
Test("gesture chords: a damaged file registers nothing (gesture-chords)", _A4ChordsDamaged)

class _A4MirrorSys {
	Count := 2
	Topology := 1
	Status := 0
	Applied := []
	Notices := []
	Suspends := ""
	Asked := []
	ConnectedDisplayCount() {
		this._Cross("count")
		return this.Count
	}
	DisplayTopology() {
		this._Cross("topology")
		return this.Topology
	}
	ApplyDisplayTopology(Target) {
		this.Applied.Push(Target)
		return this.Status
	}
	Notify(Text) => this.Notices.Push(Text)
	_Cross(Point) {
		global _LifecycleLatestTransition
		this.Asked.Push(Point)
		if this.Suspends == Point
			_LifecycleLatestTransition += 1
	}
}

_A4Mirror(Body) {
	global _GestureMirrorPriorTopology, _LifecycleLatestTransition
	Saved := [_GestureMirrorPriorTopology, _LifecycleLatestTransition]
	try {
		_GestureMirrorPriorTopology := 0
		Body.Call(_A4Logs())
	} finally {
		_A4Unstub()
		_GestureMirrorPriorTopology := Saved[1], _LifecycleLatestTransition := Saved[2]
	}
}

_A4MirrorRoundTrip(Records) {
	global _GestureMirrorPriorTopology
	for Prior in [1, 4, 8] {
		Sys := _A4MirrorSys(), Sys.Topology := Prior
		AssertTrue(GestureDisplayMirrorToggle(Sys) == true)
		AssertEqual(2, Sys.Applied[1], "topology " . Prior . " is mirrored")
		AssertEqual(Prior, _GestureMirrorPriorTopology)
		Sys.Topology := 2
		GestureDisplayMirrorToggle(Sys)
		AssertEqual(Prior, Sys.Applied[2], "and comes back")
		AssertEqual(0, _GestureMirrorPriorTopology)
	}
	Sys := _A4MirrorSys(), Sys.Topology := 2
	GestureDisplayMirrorToggle(Sys)
	AssertEqual(4, Sys.Applied[1], "a mirror this run did not make leaves for Extend")
	AssertContains(_A4LogText(Records), "info gestures display_mirror_toggle: topology 4 replaced 2.")
}
Test("gesture mirror: the arrangement comes back after a mirror (gesture-chords)",
	() => _A4Mirror(_A4MirrorRoundTrip))

_A4MirrorFailure(Sys) {
	try GestureDisplayMirrorToggle(Sys)
	catch Error as Err
		return Err
	return Error("nothing was raised")
}

_A4MirrorNativeSystem(Records) {
	Sys := _A4MirrorSys(), Given := []
	_A4Stub(_GestureSys, (Passed) => (Given.Push(Passed), Sys))
	AssertTrue(GestureDisplayMirrorToggle())
	AssertEqual(0, Given[1], "with no system given, the Windows one is asked for")
	AssertEqual(1, Sys.Applied.Length)
}
Test("gesture mirror: without a double it acts through Windows (gesture-chords)",
	() => _A4Mirror(_A4MirrorNativeSystem))

_A4MirrorRefusals(Records) {
	global _GestureMirrorPriorTopology
	for Count in [1, 0] {
		Sys := _A4MirrorSys(), Sys.Count := Count
		AssertTrue(GestureDisplayMirrorToggle(Sys) == false)
		AssertEqual(t("shortcuts.no_other_monitor"), Sys.Notices[1])
		AssertEqual(0, Sys.Applied.Length)
	}
	AssertContains(_A4LogText(Records), "info gestures display_mirror_toggle: one display is connected")
	for Point in ["count", "topology"] {
		Sys := _A4MirrorSys(), Sys.Suspends := Point
		AssertTrue(GestureDisplayMirrorToggle(Sys) == false, "a pause crossed at " . Point)
		AssertEqual(0, Sys.Applied.Length + Sys.Notices.Length)
	}
	Sys := _A4MirrorSys()
	Suspend(true)
	try AssertTrue(GestureDisplayMirrorToggle(Sys) == false)
	finally Suspend(false)
	AssertEqual(0, Sys.Applied.Length + Sys.Asked.Length, "a paused driver reads nothing")
	Sys := _A4MirrorSys(), Sys.Count := 1, Sys.Suspends := "count"
	AssertTrue(GestureDisplayMirrorToggle(Sys) == false)
	AssertEqual(0, Sys.Notices.Length, "a pause crossed while counting says nothing")
	AssertEqual(1, Sys.Asked.Length)
	Sys := _A4MirrorSys(), Sys.Topology := 16
	Failure := _A4MirrorFailure(Sys)
	AssertEqual("Windows reports an unknown display topology.", Failure.Message)
	AssertEqual("GestureDisplayMirrorToggle", Failure.What)
	AssertEqual(16, Failure.Extra)
	AssertEqual(0, Sys.Applied.Length)
	Sys := _A4MirrorSys(), Sys.Status := 5
	Failure := _A4MirrorFailure(Sys)
	AssertEqual(5, Failure.Number)
	AssertEqual("SetDisplayConfig", Failure.What)
	AssertEqual(0, _GestureMirrorPriorTopology, "a refused mirror remembers nothing")
}
Test("gesture mirror: nothing is applied without two displays or through a pause (gesture-chords)",
	() => _A4Mirror(_A4MirrorRefusals))
