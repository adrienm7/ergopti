; tests/unit/platform/input/refusals/test_recording_field_transitions.ahk

; ==============================================================================
; MODULE: Recording Field Transitions
; DESCRIPTION:
; What platform/input/recording_field.ahk refuses and what it logs: an owner
; must be named and a claim must be a boolean, and the log says when the raw
; keys are withheld from emulation and hotstrings and when they are restored,
; once per change of the whole claim set, never per field. A release of a
; field that holds nothing changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\log_capture.ahk

; Runs Body with no claim held and puts the claims of the suite back after it.
_RFX_Isolated(Body) {
	Claims := _RecordingFieldClaims()
	Saved := Claims.Clone()
	Claims.Clear()
	try return Body.Call()
	finally {
		Claims.Clear()
		for Owner, Held in Saved
			Claims[Owner] := Held
	}
}

; The error one claim raises, or "" when it is accepted.
_RFX_Refusal(Owner, Held) {
	try RecordingFieldSet(Owner, Held)
	catch Error as Err
		return Type(Err) . " " . Err.What . ": " . Err.Message
	return ""
}

_RFX_Refusals() {
	OwnerRefusal := "ValueError RecordingFieldSet: RecordingFieldSet: the owner must be a non-empty string."
	HeldRefusal := "ValueError RecordingFieldSet: RecordingFieldSet: held must be a boolean."
	_RFX_Isolated(() => (
		AssertEqual(OwnerRefusal, _RFX_Refusal("", true), "an empty owner"),
		AssertEqual(OwnerRefusal, _RFX_Refusal(7, true), "an owner that is no text"),
		AssertEqual(HeldRefusal, _RFX_Refusal("hotstring_editor", 2), "a claim of 2 is no boolean"),
		AssertEqual(HeldRefusal, _RFX_Refusal("hotstring_editor", "yes"), "a claim of text is no boolean"),
		AssertFalse(RecordingFieldHeld(), "a refused claim takes no key"),
		AssertEqual(0, _RecordingFieldClaims().Count, "a refused claim records no field")))
}
Test("recording field: a claim needs a named owner and a boolean (recording-field-transitions)", _RFX_Refusals)

_RFX_Transitions() {
	Lines := TestCaptureLog(() => _RFX_Isolated(() => (
		RecordingFieldSet("shortcut_capture", false),
		AssertFalse(RecordingFieldHeld(), "releasing a field that holds nothing holds nothing"),
		RecordingFieldSet("hotstring_editor", true),
		RecordingFieldSet("shortcut_capture", true),
		RecordingFieldSet("hotstring_editor", true),
		RecordingFieldSet("hotstring_editor", false),
		RecordingFieldSet("hotstring_editor", false),
		AssertTrue(RecordingFieldHeld(), "the other field still holds the keys"),
		RecordingFieldSet("shortcut_capture", false),
		AssertFalse(RecordingFieldHeld(), "the last release frees the keys"))))
	Logged := ""
	for Line in Lines
		if InStr(Line, "[RecordingField]")
			Logged .= Line . "`n"
	AssertEqual("[DEBUG] [RecordingField] Recording field hotstring_editor: emulation and hotstrings withheld.`n"
		. "[DEBUG] [RecordingField] Recording field shortcut_capture: emulation and hotstrings restored.`n", Logged,
		"the log names the first claim and the last release only")
}
Test("recording field: the log tells when the raw keys are withheld and restored (recording-field-transitions)",
	_RFX_Transitions)
