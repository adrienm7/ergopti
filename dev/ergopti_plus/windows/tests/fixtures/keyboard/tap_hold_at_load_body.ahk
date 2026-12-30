; tests/fixtures/keyboard/tap_hold_at_load_body.ahk

; ==============================================================================
; MODULE: Tap-Hold At Load
; DESCRIPTION:
; Reads the shared tap-hold file alone and tells what it declares before the
; timing registry is read: AutoHotkey asks the hotkey criteria from the first
; key struck while the driver starts. Then tracks, claims and lets go of a press
; with neither the tap dance, the home row nor the layers there to be told.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
OnError((Err, *) => (FileAppend("failed: " . Err.Message . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(1)))

KS_GetPhysicalInputEpoch() => 0
LoggerIsDebugEnabled() => false
GetKeyState(Name, Mode?) => Name . (IsSet(Mode) ? " asked for " . Mode : " asked")
#Include ..\..\..\keyboard\engine\keys\constants.ahk

Told(Values*) {
	Text := ""
	for Value in Values
		Text .= (A_Index > 1 ? " " : "") . (Value is Map ? Value.Count : Value == "" ? "''" : Value)
	return Text
}
Say(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
Say("delays", Told(TAP_MIN_DURATION_MS, KEY_REPEAT_INITIAL_DELAY_MS, KEY_REPEAT_INTERVAL_MS, ONE_SHOT_SHIFT_TIMEOUT_SEC,
	TAPHOLD_DEFAULT_ACTIVATION_SECONDS, TAP_COPY_VERIFY_MS))
Say("window", Told(TAP_HOLD_LONE_TAP_MAX_MS))
Say("bounds", Told(STUCK_MODIFIER_RELEASE_TIMEOUT_SEC, TAPHOLD_SYNTHETIC_RELEASE_MAX_ATTEMPTS))
Say("dispatch", Told(TapHoldTapInDispatch(), TapHoldTapProvenance(), _TH_LastTapHoldWheelCancelTick, _TH_AltGrFoundLCtrlDown, _TH_TabAltOwner, _TH_SyntheticEpoch, _TH_LastTapHoldCancelReason))
Say("reasons", TAPHOLD_CANCEL_BY_OTHER_KEY . ", " . TAPHOLD_CANCEL_BY_COMBINATION . ", " . TAPHOLD_CANCEL_BY_KEY_HISTORY)
Say("copy", Told(TAP_COPY_RETRIES, _TapCopyPending, _TapCopyGeneration))
Say("state", Told(_TH_TapHoldTrackState, _TH_SyntheticHeldKeys, _TH_ModifierOwners, _TH_SyntheticReleasePendingKeys, _TH_SyntheticUserHeldKeys,
	_TH_OwnedPresses, _TH_OwnedModifiers, _TH_RetractedOwners, _TH_AltGrLCtrlOwners, _TH_AltGrPresses, _TH_PressesTakenByCombination))

; What a step answers, or the error it raises.
Alone(Work) {
	try return "done " . Work.Call()
	catch as Err
		return Err.Message
}
KS_AltGrAddsFakeLCtrl() => false
global TapHold := Map("keys", Map(), "layers", Map())
Say("press", Alone(() => (TapHoldTrackKeyDownByScancode(0x14, 0x3A), _TH_TapHoldTrackState["caps_lock"]["down"])))
Say("click", Alone(() => (TapHoldTrackActivityCancel(), _TH_TapHoldTrackState["caps_lock"]["cancel_reason"])))
Say("wheel", Alone(() => (TapHoldTrackScrollCancel(), _TH_TapHoldTrackState["caps_lock"]["canceled_by_scroll"])))
Say("claim", Alone(() => (_TapHoldClaimPress("caps_lock"), TapHoldPressIsOwned("caps_lock"))))
Say("teardown", Alone(() => TapHoldReleaseSyntheticKeys()))
Say("keyboard", _TapHoldKeyIsDown.Call("LCtrl", "") . ", " . _TapHoldKeyIsDown.Call("LCtrl", "P"))
ExitApp()
