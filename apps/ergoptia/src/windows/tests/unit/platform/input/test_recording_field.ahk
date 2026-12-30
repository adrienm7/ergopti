; tests/unit/platform/input/test_recording_field.ahk

; ==============================================================================
; MODULE: Recording Field Claim Tests (Windows)
; DESCRIPTION:
; Ergopti's own fields type like any other application, except a field that
; records a trigger, a key or a shortcut (maintainer decision of 2026-11-25).
; Proves the per-field claim (platform/input/recording_field.ahk), that the
; hotstring editor's trigger field takes it from its window_focus message and
; gives it back on close, and that Ergopti's layers read it where every press
; reads the game mode gate.
; ==============================================================================

#Requires AutoHotkey v2.0

; A WebView2 message argument carrying one JSON payload.
_RFT_Message(Json) => { TryGetWebMessageAsString: (*) => Json }

; Empties the claims for one case and returns what they held, for _RFT_Restore.
_RFT_Isolate() {
	Claims := _RecordingFieldClaims()
	Saved := Claims.Clone()
	Claims.Clear()
	return Saved
}

; Puts back the claims _RFT_Isolate saved.
_RFT_Restore(Saved) {
	Claims := _RecordingFieldClaims()
	Claims.Clear()
	for Owner, Held in Saved
		Claims[Owner] := Held
}

_RFT_ClaimPerField() {
	Saved := _RFT_Isolate()
	try {
		AssertFalse(RecordingFieldHeld(), "no field records at first")
		RecordingFieldSet("hotstring_editor", true)
		RecordingFieldSet("shortcut_capture", true)
		RecordingFieldSet("hotstring_editor", false)
		AssertTrue(RecordingFieldHeld(), "one field losing the focus never frees another's keys")
		RecordingFieldSet("shortcut_capture", false)
		AssertFalse(RecordingFieldHeld())
		Threw := false
		try RecordingFieldSet("", true)
		catch ValueError
			Threw := true
		AssertTrue(Threw, "a claim without an owner is refused")
	} finally {
		_RFT_Restore(Saved)
	}
}
Test("recording field: each field holds its own claim (own-fields-recording)", _RFT_ClaimPerField)

_RFT_EditorTriggerField() {
	global _HsEdWeb_SessionEpoch, _HsEdWeb_ResetDone, _HsEdWeb_Gui, _HsEdWeb_OpeningSource
	Saved := _RFT_Isolate()
	SavedEpoch := _HsEdWeb_SessionEpoch, SavedDone := _HsEdWeb_ResetDone
	SavedGui := _HsEdWeb_Gui, SavedSource := _HsEdWeb_OpeningSource
	try {
		_HsEdWeb_ResetDone := false
		_HsEdWeb_OnWebMessage(_HsEdWeb_SessionEpoch, 0,
			_RFT_Message('{"action":"window_focus","data":{"focused":true}}'))
		AssertTrue(RecordingFieldHeld(), "the focused trigger field takes the raw keys at once")
		_HsEdWeb_OnWebMessage(_HsEdWeb_SessionEpoch, 0,
			_RFT_Message('{"action":"window_focus","data":{"focused":false}}'))
		AssertFalse(RecordingFieldHeld(), "the other fields of the editor type like any application")
		_HsEdWeb_OnWebMessage(_HsEdWeb_SessionEpoch - 1, 0,
			_RFT_Message('{"action":"window_focus","data":{"focused":true}}'))
		AssertFalse(RecordingFieldHeld(), "a retired editor session claims nothing")
		_HsEdWeb_OnWebMessage(_HsEdWeb_SessionEpoch, 0,
			_RFT_Message('{"action":"window_focus","data":{"focused":true}}'))
		AssertTrue(_HsEdWeb_Reset(), "the editor tears down")
		AssertFalse(RecordingFieldHeld(), "a closed editor gives the keys back")
	} finally {
		_RFT_Restore(Saved)
		_HsEdWeb_SessionEpoch := SavedEpoch, _HsEdWeb_ResetDone := SavedDone
		_HsEdWeb_Gui := SavedGui, _HsEdWeb_OpeningSource := SavedSource
	}
}
Test("recording field: the hotstring editor's trigger field records raw (own-fields-recording)", _RFT_EditorTriggerField)

; The gate sits where every press reads the game mode gate. Source scans, each
; guarded against a renamed function that would make them pass vacuously.
_RFT_GatesAreWired() {
	for Name in ["LayoutRowIsEmulated", "_KLE_BaseCriterion", "NumberRowEffectiveMode", "_OnPrefixChar",
			"HotstringEndKeyCompletes", "DictionaryLayer_HoldsEndKey"] {
		Body := _DriverFuncBody(Name)
		Assert(Body != "", Name . " exists")
		AssertTrue(InStr(Body, "RecordingFieldHeld()") > 0, Name . " reads RecordingFieldHeld()")
	}
}
Test("recording field: Ergopti's layers read the recording claim (own-fields-recording)", _RFT_GatesAreWired)
