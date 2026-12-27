; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_hold_teardown.ahk

; ==============================================================================
; MODULE: Tap-Hold Teardown
; DESCRIPTION:
; What a pause, a reload or an exit does to the holds under way: everything the
; driver pressed goes up, except what the user holds too, the layer closes, the
; waiting presses are forgotten and no owner from before may act afterwards. A
; modifier left down here follows the user into every application.
; ==============================================================================

#Requires AutoHotkey v2.0

; Plays the teardown over these scenes, with the pieces it calls told as events.
_THTD_Play(Setup, Prepare := 0) {
	Scene := KTX_Scene(Setup)
	Tell := (Name) => (*) => (Scene.Say(Name), 1)
	Doors := Map("TapCopyCheckStop", Tell("copy stopped"), "HomeRowReleaseAll", Tell("home row up"), "TapDanceReleaseAll", Tell("dances up"),
		"NavLayerSyncPointerRows", Tell("pointer rows"), "UpdateCapsLockLED", Tell("light"))
	for Name, Door in Scene.Doors
		Doors[Name] := Door
	Scene.Doors := Doors
	return KTX_World(Scene, () => (IsObject(Prepare) ? Prepare.Call() : 0, KTX_Tell(Scene, TapHoldReleaseSyntheticKeys)))
}

_THTD_EverythingGoesUp() {
	global LayerEnabled
	AssertEqual("1 | copy stopped home row up dances up | ", _THTD_Play({}), "nothing held")
	AssertEqual("1 | copy stopped home row up dances up mask! -LAlt! -LCtrl! -LShift! | ", _THTD_Play({ Held: "LAlt:3 LCtrl", Pending: "LShift" }), "every key held or owed goes up once, a menu key masked first")
	AssertEqual("1 | copy stopped home row up dances up -LShift! | ", _THTD_Play({ Held: "LCtrl LShift", User: "LCtrl LShift", Down: "LCtrl/P" }), "a key the user holds is left to them")
	AssertEqual("1 | copy stopped home row up dances up -LCtrl! | ", _THTD_Play({ Held: "LCtrl", Pending: "LCtrl" }), "one both held and owed goes up once")
	AssertEqual("1 | copy stopped home row up dances up | owed LCtrl", _THTD_Play({ Held: "LCtrl", User: "LCtrl", Pending: "LCtrl", Down: "LCtrl/P" }), "and not at all while the user holds it")
	AssertEqual("0 | copy stopped home row up dances up mask! -LAlt?! -LAlt?! -LAlt?! -LCtrl! E<Lifecycle cleanup retained release-pending synthetic key(s) 'LAlt' after bounded retries.> | owed LAlt", _THTD_Play({ Held: "LAlt LCtrl", Refused: "1 2 3" }), "one that stays is told and owed")
	AssertEqual("1 | copy stopped home row up dances up -LAlt! E<Lifecycle cleanup could not mask the release of 'LAlt'; a menu may open.> | ", _THTD_Play({ Held: "LAlt", Doors: Map("TextSendMenuMask", false) }), "a mask that failed is told")
	AssertEqual("1 | copy stopped home row up dances up mask! -RAlt! -LCtrl! W<Released the LCtrl the synthetic AltGr left down; nothing owned it.> | ", _THTD_Play({ Held: "RAlt", Down: "LCtrl" }), "an AltGr takes its LCtrl with it")
	AssertEqual("0 | copy stopped home row up dances up mask! -RAlt! -LCtrl?! E<The LCtrl the synthetic AltGr left down could not be released.> E<Lifecycle cleanup retained release-pending synthetic key(s) 'LCtrl' after bounded retries.> | ", _THTD_Play({ Held: "RAlt", Down: "LCtrl", Refused: "2" }), "or says that it stays")
	AssertEqual("1 | copy stopped home row up dances up -LShift! | ", _THTD_Play({ Held: "LShift", Down: "LCtrl" }), "another modifier leaves LCtrl alone")
}
Test("tap-hold teardown: every key the driver holds goes up", _THTD_EverythingGoesUp)

_THTD_LayerCloses() {
	global LayerEnabled
	Open() {
		global LayerEnabled := true
	}
	AssertEqual("1 | copy stopped home row up dances up pointer rows light | ", _THTD_Play({}, Open), "the layer's pointer keys and its light go off")
	Fails := (*) => _THTD_Raise("no light")
	AssertEqual("1 | copy stopped home row up dances up E<Could not turn the navigation layer's pointer hotkeys off after input retirement: no light.> W<Could not refresh the navigation layer indicator after input retirement: no light.> | ", _THTD_Play({ Doors: Map("NavLayerSyncPointerRows", Fails, "UpdateCapsLockLED", Fails) }, Open), "a refusal of either is told, never fatal")
}
_THTD_Raise(Message) {
	throw Error(Message)
}
Test("tap-hold teardown: an open layer closes with its keys", _THTD_LayerCloses)

_THTD_OwnersAreRetired() {
	KTX_World(KTX_Scene(), _THTD_OwnersAreRetiredBody)
}
_THTD_OwnersAreRetiredBody() {
	global _TH_SyntheticEpoch, _TH_OwnedModifiers, _TH_ModifierOwners, _TH_AltGrLCtrlOwners, _TH_TabAltOwner, _TH_LayerOwner
	global LayerEnabled, NumberOfRepetitions
	Owner := TapHoldNewOwner(), Epoch := _TH_SyntheticEpoch
	_TH_OwnedModifiers["tab"] := "LAlt", _TH_ModifierOwners["tab"] := Owner, _TH_AltGrLCtrlOwners["left_ctrl"] := Owner
	_TH_TabAltOwner := Owner, _TH_LayerOwner := Owner, LayerEnabled := true, NumberOfRepetitions := 7
	KCX_Watch(Map("UpdateCapsLockLED", 0, "NavLayerSyncPointerRows", 0), (*) => TapHoldReleaseSyntheticKeys())
	AssertEqual("0 1", TapHoldOwnerCurrent(Owner) . " " . (_TH_SyntheticEpoch - Epoch), "a hold from before is over")
	AssertEqual("0 0 0 0 0 0 1", _TH_OwnedModifiers.Count . " " . _TH_ModifierOwners.Count . " " . _TH_AltGrLCtrlOwners.Count . " "
		. _TH_TabAltOwner . " " . _TH_LayerOwner . " " . LayerEnabled . " " . NumberOfRepetitions, "and nothing of it is kept")
	AssertEqual("1", TapHoldOwnerCurrent(TapHoldNewOwner()), "the next hold is a new one")
}
Test("tap-hold teardown: a hold from before the pause can no longer act", _THTD_OwnersAreRetired)

_THTD_Answer(Value, *) => Value

_THTD_ExitGate() {
	AssertEqual(1, TapHoldShutdownReleaseGate(() => true), "the driver may stop once every key is up")
	for Other in [false, "", "yes", 2]
		AssertEqual(0, TapHoldShutdownReleaseGate(_THTD_Answer.Bind(Other)), "not after « " . Other . " »")
	AssertEqual(0, TapHoldShutdownReleaseGate(() => _THTD_Raise("busy")), "nor after an error")
	for Answer in [true, false]
		AssertEqual(Answer . " | TapHoldReleaseSyntheticKeys()", KCX_Play(Map("TapHoldReleaseSyntheticKeys", Answer), TapHoldShutdownReleaseGate),
			"the real release is asked by default")
}
Test("tap-hold teardown: the driver stops only once every key is up", _THTD_ExitGate)
