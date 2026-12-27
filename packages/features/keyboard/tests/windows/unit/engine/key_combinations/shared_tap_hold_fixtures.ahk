; packages/features/keyboard/tests/windows/unit/engine/key_combinations/shared_tap_hold_fixtures.ahk

; ==============================================================================
; MODULE: Shared Tap-Hold Fixtures
; DESCRIPTION:
; What the tests of the shared tap-hold code have in common: a keyboard that is
; only a list of keys, a sender that writes down what it is asked to press and
; may refuse, and one readable line for a scene, « answer | events | keys kept ».
; No key is sent and no key is read. An event that must not be interrupted ends
; with « ! ».
; ==============================================================================

#Requires AutoHotkey v2.0

; One scene of the shared tap-hold code. Any property a test sets replaces the
; usual one: keys are « Name » or « Name:count », and a key is down logically as
; « Name », physically as « Name/P ».
class KTX_Scene {
	Held := "", Pending := "", User := "", Down := ""
	; The sends refused, by their rank, and what happens during one of them.
	Refused := "", During := Map()
	; Answers of other functions (KCX_Watch), told as events.
	Doors := Map()
	; Whether AltGr comes with a LCtrl of its own, and whether it is a Kana key.
	Fake := true, Kana := false
	Sends := 0, Events := ""

	__New(Setup := 0) {
		if IsObject(Setup)
			for Name, Value in Setup.OwnProps()
				this.%Name% := Value
	}

	Say(Text) => this.Events .= " " . Text . (A_IsCritical ? "!" : "")

	KeyIsDown(Name, Mode) => InStr(" " . this.Down . " ", " " . Name . (Mode == "" ? "" : "/" . Mode) . " ") > 0

	; The sender: « +LCtrl » pressed, « -LCtrl » released, « ? » after a refusal.
	Press(Key, Way, LogFailure := true, Transition := 0) {
		this.Sends += 1
		Names := Key is Array ? Key : [Key], Text := ""
		for Name in Names
			Text .= (Way == "Down" ? "+" : Way == "Up" ? "-" : Way . " ") . Name
		Refused := InStr(" " . this.Refused . " ", " " . this.Sends . " ") > 0
		this.Say(Text . (LogFailure ? " logged" : "") . (Refused ? "?" : ""))
		if this.During.Has(this.Sends)
			this.During[this.Sends].Call(Transition)
		return !Refused
	}
}

_KTX_State() {
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _TH_SyntheticUserHeldKeys, _TH_SyntheticEpoch
	global _TH_ModifierOwners, _TH_OwnedModifiers, _TH_RetractedOwners, _TH_AltGrLCtrlOwners, _TH_AltGrPresses
	global _TH_AltGrFoundLCtrlDown, _TH_OwnedPresses, _TH_TabAltOwner, _TH_LayerOwner, _TH_TapHoldTrackState
	global _TH_PressesTakenByCombination, _TH_LastTapHoldCancelReason, _TH_LastTapHoldWheelCancelTick
	global _TapHoldKeyIsDown, _TapHoldModifierIsHeld, _TapHoldLCtrlPressIsReal, _TapHoldPriorKeyRead, _TapHoldTapInDispatch
	global TapHold, LayerEnabled, NumberOfRepetitions, CapsWordEnabled
	global TAP_MIN_DURATION_MS, KEY_REPEAT_INITIAL_DELAY_MS, KEY_REPEAT_INTERVAL_MS, ONE_SHOT_SHIFT_TIMEOUT_SEC
	global TAPHOLD_DEFAULT_ACTIVATION_SECONDS, TAP_HOLD_LONE_TAP_MAX_MS, TAP_COPY_VERIFY_MS, TAPHOLD_MAX_ACTIVATION_SECONDS
	global _TapCopyPending, _TapCopyGeneration, _TapCopyCounterFn, _TapCopyTimerFn, _TapCopyFocusFn
	global _TapCopyPhysicalTickFn, _TapCopyWarnFn, GESTURE_ACTIONS
	return [&_TH_SyntheticHeldKeys, &_TH_SyntheticReleasePendingKeys, &_TH_SyntheticUserHeldKeys, &_TH_SyntheticEpoch,
		&_TH_ModifierOwners, &_TH_OwnedModifiers, &_TH_RetractedOwners, &_TH_AltGrLCtrlOwners, &_TH_AltGrPresses,
		&_TH_AltGrFoundLCtrlDown, &_TH_OwnedPresses, &_TH_TabAltOwner, &_TH_LayerOwner, &_TH_TapHoldTrackState,
		&_TH_PressesTakenByCombination, &_TH_LastTapHoldCancelReason, &_TH_LastTapHoldWheelCancelTick,
		&_TapHoldKeyIsDown, &_TapHoldModifierIsHeld, &_TapHoldLCtrlPressIsReal, &_TapHoldPriorKeyRead, &_TapHoldTapInDispatch,
		&TapHold, &LayerEnabled, &NumberOfRepetitions, &CapsWordEnabled,
		&TAP_MIN_DURATION_MS, &KEY_REPEAT_INITIAL_DELAY_MS, &KEY_REPEAT_INTERVAL_MS, &ONE_SHOT_SHIFT_TIMEOUT_SEC,
		&TAPHOLD_DEFAULT_ACTIVATION_SECONDS, &TAP_HOLD_LONE_TAP_MAX_MS, &TAP_COPY_VERIFY_MS, &TAPHOLD_MAX_ACTIVATION_SECONDS,
		&_TapCopyPending, &_TapCopyGeneration, &_TapCopyCounterFn, &_TapCopyTimerFn, &_TapCopyFocusFn,
		&_TapCopyPhysicalTickFn, &_TapCopyWarnFn, &GESTURE_ACTIONS]
}

; Runs Body with the shared tap-hold state as Scene says, and puts it back.
KTX_World(Scene, Body) {
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _TH_SyntheticUserHeldKeys
	global _TH_ModifierOwners, _TH_OwnedModifiers, _TH_RetractedOwners, _TH_AltGrLCtrlOwners, _TH_AltGrPresses
	global _TH_AltGrFoundLCtrlDown, _TH_OwnedPresses, _TH_TabAltOwner, _TH_LayerOwner, _TH_TapHoldTrackState
	global _TH_PressesTakenByCombination, _TH_LastTapHoldCancelReason, _TapHoldKeyIsDown, TapHold, LayerEnabled
	Refs := _KTX_State(), Saved := []
	for Ref in Refs
		Saved.Push(IsSetRef(Ref) ? { Value: %Ref% } : 0)
	Family := _TestSetAltGrFamily(Scene.Kana, Scene.Fake)
	try {
		_TH_SyntheticHeldKeys := _KTX_Keys(Scene.Held), _TH_SyntheticReleasePendingKeys := _KTX_Keys(Scene.Pending)
		_TH_SyntheticUserHeldKeys := _KTX_Keys(Scene.User)
		_TH_ModifierOwners := Map(), _TH_OwnedModifiers := Map(), _TH_RetractedOwners := Map()
		_TH_AltGrLCtrlOwners := Map(), _TH_AltGrPresses := Map(), _TH_AltGrFoundLCtrlDown := false
		_TH_OwnedPresses := Map(), _TH_TabAltOwner := 0, _TH_LayerOwner := 0, _TH_TapHoldTrackState := Map()
		_TH_PressesTakenByCombination := Map(), _TH_LastTapHoldCancelReason := ""
		_TapHoldKeyIsDown := (Name, Mode) => Scene.KeyIsDown(Name, Mode)
		TapHold := Map("keys", Map(), "layers", Map()), LayerEnabled := false
		return Body.Call()
	} finally {
		_TestRestoreAltGrFamily(Family)
		for Index, Ref in Refs
			%Ref% := IsObject(Saved[Index]) ? Saved[Index].Value : unset
	}
}

; Plays Work in a scene: what it answers, the events, then the keys kept.
KTX_Play(Setup, Work) {
	Scene := Setup is KTX_Scene ? Setup : KTX_Scene(Setup)
	return KTX_World(Scene, () => KTX_Tell(Scene, Work))
}

; The same inside a world already open, for a scene of several steps.
KTX_Tell(Scene, Work) {
	Answer := "", Scene.Events := ""
	Log := (Level) => (Tag, Text, Values*) => Scene.Say(Level . "<" . Format(Text, Values*) . ">")
	Doors := Map("TextPressKey", ObjBindMethod(Scene, "Press"), "TextSendMenuMask", (*) => (Scene.Say("mask"), true),
		"LoggerDebug", Log("D"), "LoggerInfo", Log("I"), "LoggerWarn", Log("W"), "LoggerError", Log("E"),
		"LoggerIsDebugEnabled", true)
	for Name, Door in Scene.Doors
		Doors[Name] := Door
	KCX_Watch(Doors, (*) => Answer := Work.Call())
	return KCX_Told(Answer) . " |" . Scene.Events . " | " . KTX_Kept()
}

; The keys the synthetic ledger holds, owes a release for, and leaves to the user.
KTX_Kept() {
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _TH_SyntheticUserHeldKeys
	Text := ""
	for Name, Count in _TH_SyntheticHeldKeys
		Text .= Name . (Count == 1 ? "" : ":" . Count) . " "
	for Row in [["owed", _TH_SyntheticReleasePendingKeys], ["user's", _TH_SyntheticUserHeldKeys]]
		for Name, Kept in Row[2]
			Text .= Row[1] . " " . Name . (Kept ? "" : " (no)") . " "
	return RTrim(Text)
}

_KTX_Keys(Text) {
	Keys := Map()
	for Word in StrSplit(Trim(Text), " ")
		if (Word != "")
			Parts := StrSplit(Word, ":"), Keys[Parts[1]] := Parts.Has(2) ? Integer(Parts[2]) : 1
	return Keys
}
