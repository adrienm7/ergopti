; tests/unit/layouts/engine/registry/test_emulation_hotkeys_behaviour.ahk

; ==============================================================================
; MODULE: Built-in Emulation Hotkeys Behaviour Tests
; DESCRIPTION:
; layouts/engine/registry/emulation_hotkeys.ahk around the live flip: the phases
; its owner goes through, a variant that cannot be turned back, and followers
; that refuse after the hotkeys were flipped. No real hotkey is created.
; ==============================================================================

#Requires AutoHotkey v2.0





_LEHB_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : " ") . Item
	return Text
}

; Runs Body(State) on the owner reset to Stage, then restores what it held.
_LEHB_WithStage(Stage, Body) {
	global RemappedList
	State := _LayoutEmulationState()
	Saved := State.Clone(), SavedList := RemappedList
	try {
		State["stage"] := Stage, State["on"] := false, State["criterion"] := 0
		State["variants"] := [], State["remapped"] := Map()
		Body.Call(State)
	} finally {
		State.Clear()
		for Key, Value in Saved
			State[Key] := Value
		RemappedList := SavedList
	}
}

_LEHB_Phases() => _LEHB_WithStage("idle", _LEHB_PhasesBody)
_LEHB_PhasesBody(State) {
	global RemappedList
	Letters := Map("a", "SC010")
	AssertThrows(() => LayoutEmulationHotkey("*SC010", (*) => 0), "nothing is recorded before the start")
	AssertThrows(() => LayoutEmulationHotkeysSeal(Letters), "nor sealed")
	LayoutEmulationHotkeysBegin(1)
	AssertTrue(LayoutEmulationIsOn(), "recorded on when the emulation starts on")
	AssertThrows(() => LayoutEmulationHotkeysBegin(true), "started once")
	AssertFalse(LayoutEmulationFollow(Map()), "a live switch waits for the seal")
	State["variants"].Push(Map("name", "*SC010", "criterion", 0), Map("name", "*SC011", "criterion", 0))
	AssertEqual(2, LayoutEmulationHotkeysSeal(Letters), "the seal counts the variants")
	AssertTrue(RemappedList == Letters && LayoutEmulationRemapped() == Letters, "the letters are published")
	AssertThrows(() => LayoutEmulationHotkeysSeal(Letters), "sealed once")
	AssertThrows(() => LayoutEmulationHotIf(), "no variant is recorded after the seal")
}
Test("layout emulation behaviour: the owner records once, then seals", _LEHB_Phases)

_LEHB_SealedOff() => _LEHB_WithStage("idle", _LEHB_SealedOffBody)
_LEHB_SealedOffBody(State) {
	global RemappedList
	State["variants"].Push(Map("name", "left over"))
	LayoutEmulationHotkeysBegin(false)
	AssertEqual(0, LayoutEmulationHotkeysSeal(Map("a", "SC010")), "a start forgets earlier variants")
	AssertFalse(LayoutEmulationIsOn())
	AssertEqual(0, RemappedList.Count, "no letter is published while the emulation is off")
	AssertEqual("SC010", LayoutEmulationRemapped()["a"], "the owner keeps them for the switch")
}
Test("layout emulation behaviour: a start with the emulation off publishes no letter", _LEHB_SealedOff)

; Follows the switch turned on with the given followers; returns the verdict.
_LEHB_Follow(State, Slots, Broker) {
	global Features
	State["on"] := false
	State["variants"] := [Map("name", "*SC010", "criterion", 0)]
	Saved := Features, Calls := []
	try {
		Features := Map("layout", Map(ConfigLeaf.ERGOPTI_BASE, true))
		Followed := LayoutEmulationFollow(Map("hotkey", (Name, Action) => Calls.Push(Name . "=" . Action), "hotif", (*) => 0,
			"slots", () => (Calls.Push("slots"), Slots), "broker", () => (Calls.Push("broker"), Broker)))
	} finally Features := Saved
	AssertEqual("*SC010=On slots broker", _LEHB_Join(Calls), "both followers run, whatever the first answers")
	AssertTrue(LayoutEmulationIsOn(), "the hotkeys are on")
	return Followed
}

_LEHB_Followers() => _LEHB_WithStage("ready", _LEHB_FollowersBody)
_LEHB_FollowersBody(State) {
	Critical("Off")
	AssertTrue(_LEHB_Follow(State, true, true))
	AssertEqual(0, A_IsCritical, "the flip gives the thread its interruptions back")
	AssertFalse(_LEHB_Follow(State, false, true), "the shortcuts could not follow: the caller reloads")
	AssertFalse(_LEHB_Follow(State, true, false), "nor could the Win broker")
	AssertFalse(_LEHB_Follow(State, "refused", true), "only true is a success")
}
Test("layout emulation behaviour: a follower that refuses asks for a reload", _LEHB_Followers)

; Three variants; the third refuses, and so does turning the first back.
_LEHB_BackRefused() {
	Calls := []
	Hot(Name, Action) {
		Calls.Push(Name . "=" . Action)
		if Name == "c" || (Name == "a" && Action == "On")
			throw Error("refused " . Name)
	}
	Live := (*) => true
	Select(Criterion := 0) {
		Calls.Push(Criterion == Live ? "live" : (Criterion ? "?" : "global"))
	}
	Variants := [Map("name", "a", "criterion", Live), Map("name", "b", "criterion", 0), Map("name", "c", "criterion", 0)]
	Message := ""
	try _LayoutEmulationFlip(Variants, false, Hot, Select)
	catch Error as Err
		Message := Err.Message
	AssertEqual("refused c", Message, "the refusal is the caller's")
	AssertEqual("live a=Off global b=Off global c=Off live a=On global b=On global", _LEHB_Join(Calls),
		"each variant already flipped is turned back under its own criterion, the last criterion released")
}
Test("layout emulation behaviour: a variant that cannot be turned back does not keep the others", _LEHB_BackRefused)
