; tests/fixtures/platform_child_tap_dance.ahk

; ==============================================================================
; MODULE: First Tap Dance Fixture
; DESCRIPTION:
; Loads tap_dance.ahk as the driver does at its start and gives it its first
; event. The suite cannot: a pause, which every one of its tests ends with,
; rewrites the state the driver starts from. What the settings, the key ledger
; and the timers answer is this script's; what the dance sends is written down.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk

global LayerEnabled := false, TAPHOLD_ROLL_KEYS := Map()
; Caps Lock: Enter tapped, Escape tapped twice, held as Ctrl.
global TapHold := Map("keys", Map("caps_lock", Map("tap_action_2", "escape")))
global Clock := 0, Due := 0

TapHoldIsActive(Settings, KeyId) => Settings["keys"].Has(KeyId)
TapDanceEntryHasSlot(Entry) => true
TapDanceTapFields() => ["tap_action_2"]
TapDanceHoldFields() => []
TapDanceSlotValue(Entry, Field) => Entry.Get(Field, "")
TapDanceMaxCount() => 5
TapDanceIsAtOnce(KeyId) => false
TapDanceEarlyTaps(Taps, Holds) => Map()
TapHoldDuration(Settings, KeyId) => 0.2
TapHoldTapMaxMs(KeyId, Seconds) => Seconds * 1000
TapMinDurationMs() => 0
TapHoldTapAction(Settings, KeyId) => "enter"
TapHoldHoldModifier(Settings, KeyId) => "ctrl"
TapHoldHoldLayer(Settings, KeyId) => ""
ResolveHoldModifierKey(Value, KeyId) => "LCtrl"
TapHoldNewOwner() => {}
TimerCancel(Handle) => true

_TapHoldHoldModifierParts(Value, &Invalid) {
	Invalid := []
	return [["ctrl", false]]
}

; The driver's one timer: kept, and run by the scenario.
TimerAfter(Seconds, Callback) {
	global Due
	Out("wait " . Round(Seconds * 1000))
	Due := Callback
	return Map()
}

#Include %A_LineFile%\..\..\..\tap_hold\engine\tap_dance.ahk

; The ports that reach the keyboard, replaced once the module has set them.
Record_Sends() {
	global _TapDanceTickNow, _TapDanceUnderPartner, _TapDancePressTouched
	global _TapDancePressKeys, _TapDanceReleaseKeys, _TapDanceTapSink
	_TapDanceTickNow := () => Clock
	_TapDanceUnderPartner := (KeyId) => false
	_TapDancePressTouched := (Dance) => false
	_TapDancePressKeys := (Keys, Owner) => (Out("press " . Keys[1]), true)
	_TapDanceReleaseKeys := (Keys, Owner) => (Out("release " . Keys[1]), true)
	_TapDanceTapSink := (Dance, Slot, ActionId) => Out("tap " . ActionId)
}

; The first thing the driver hears is a key with a dance, tapped once.
First_Tap() {
	global Clock
	Record_Sends()
	TapDanceKeyDown("caps_lock")
	Clock := 60, TapDanceKeyUp("caps_lock")
	Clock := 261, Due.Call()
}

; The first thing it hears is another key: every key asks the dance.
Other_Key_First() {
	Record_Sends()
	Out("waits " . TapDanceHoldsKeysBack())
	TapDanceInterrupt(), TapDanceOnActivity(), TapDanceKeyUp("caps_lock")
	Out("held " . TapDanceHeldKeys("caps_lock").Length)
	Out("taken " . TapDanceKeyEligible("caps_lock"))
}

ChildMain(Map("first_tap", First_Tap, "other_key", Other_Key_First))
