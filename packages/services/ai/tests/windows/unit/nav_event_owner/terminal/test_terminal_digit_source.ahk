; tests/unit/ai/nav_event_owner/terminal/test_terminal_digit_source.ahk

; ==============================================================================
; MODULE: Terminal Refresh Sources
; DESCRIPTION:
; What one refresh of the terminal routes reads by itself: the number row and
; the loaded layout, with every accessor of the shipped driver.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Digit source =======
; ===============================
; ===============================
; Runs ``Body`` with the number row set to ``Mode`` on a layout whose symbols are
; unshifted, the one shape on which the choice applies.
_LNQO_WithRow(Mode, Body) {
	global Features, CategoryEnabled, _DigitRowProfiles, _NumberRowForegroundLayout
	Saved := [Features, CategoryEnabled, _DigitRowProfiles, _NumberRowForegroundLayout]
	Plain := Map(), Shifted := Map(), Hkl := 0x7E57040C
	for Index, Key in KS_DIGIT_ROW_KEYS
		Plain[Key[2]] := "&", Shifted[Key[2]] := Mod(Index, 10) . ""
	try {
		Features := Map("layout", Map("direct_access_digits", Mode))
		CategoryEnabled := Map("Layout", true)
		_DigitRowProfiles := _LNQF_Copy(_DigitRowProfiles, Hkl,
			Map("shifted", true, "symbols", Plain, "shift_symbols", Shifted))
		_NumberRowForegroundLayout := Hkl
		Body.Call()
	} finally Features := Saved[1], CategoryEnabled := Saved[2],
		_DigitRowProfiles := Saved[3], _NumberRowForegroundLayout := Saved[4]
}

_LNQO_DigitSourceCase() {
	global Features
	for Mode in ["native", "digits"]
		_LNQO_WithRow(Mode, Captured)
	Captured() {
		Mode := Features["layout"]["direct_access_digits"]
		Issued := _LLM_NavEventOwnerCaptureDigitSource()
		AssertEqual(3, Issued.Count)
		Cell := Issued["source"]
		AssertEqual(3, Cell.Count)
		AssertEqual(Mode, Cell["mode"])
		AssertEqual(0, Cell["factory"], "no digit binding was registered")
		AssertEqual(0, Cell["rows"].Count)
		AssertCurrent(1, 1, "an untouched source")
		Cell["mode"] := StrUpper(Mode), AssertCurrent(0, 0, "a recased mode"), Cell["mode"] := Mode
		Cell["factory"] := "0", AssertCurrent(0, 0, "a retyped factory"), Cell["factory"] := 0
		Cell["rows"][2] := Map(), AssertCurrent(0, 0, "an invented row"), Cell["rows"].Delete(2)
		Cell["rows"] := Map(), AssertCurrent(0, 0, "other rows")
		Issued := _LLM_NavEventOwnerCaptureDigitSource()
		Features["layout"]["direct_access_digits"] := Mode == "native" ? "digits" : "native"
		AssertCurrent(1, 0, "another choice")
		Features["layout"]["direct_access_digits"] := Mode
		AssertCurrent(1, 1, "the first choice again")
		for Target in [DigitRow_BindingSource, DigitRow_CaptureBinding, NumberRowEffectiveMode,
				_LLM_NavEventOwnerTerminalRegistrationPlainMap, _LLM_NavEventOwnerTerminalRegistrationRefsCurrent]
			_LNQF_WhileReplaced(Target, (*) => "digits", () => (
				AssertCurrent(0, 0, "a replaced accessor"),
				_LNQF_AssertRefused("The original direct-digit source accessor was withdrawn.", _LLM_NavEventOwnerCaptureDigitSource)))
		AssertCurrent(Pure, Policy, Message) {
			AssertEqual(Pure, Issued["current"].Call(), Mode . ": " . Message)
			AssertEqual(Policy, Issued["mode_current"].Call(), Mode . " policy: " . Message)
		}
	}
}
Test("terminal refresh: an unregistered digit row owns no binding", _LNQO_DigitSourceCase)

_LNQO_LiveSourceCase() {
	global KLE_Model, KLE_Id, KLE_KeyCodes, KLE_State, Features
	SavedFeatures := Features
	Caps := GetKeyState("CapsLock", "T") ? 1 : 0
	try {
		for Active in [0, 1] {
			Features := _LNQF_Copy(SavedFeatures, "layout",
				_LNQF_Copy(SavedFeatures["layout"], ConfigLeaf.ERGOPTI_BASE, Active == 1))
			AssertEqual(Active, _LLM_NavEventOwnerTerminalRouteSource()["active"], "the base layer decides")
		}
	} finally Features := SavedFeatures
	Source := _LLM_NavEventOwnerTerminalRouteSource()
	AssertEqual(8, Source.Count)
	for Name, Value in Map("caps", Caps, "model", KLE_Model, "layout_name", KLE_Id, "composition_state", KLE_State,
			"capture", KeylayoutEmulation_CaptureReplayRoute, "eligible", _KLE_BaseCriterion)
		AssertEqual(Value, Source[Name], Name)
	AssertTrue(Source["keys"] != KLE_KeyCodes, "the keys are a copy")
	AssertTrue(_LLM_NavEventOwnerTerminalRegistrationRefsCurrent(Source["keys"], KLE_KeyCodes))
	_LNQF_With(&KLE_Model, 0, Inactive)
	Inactive() {
		Source := _LLM_NavEventOwnerTerminalRouteSource()
		AssertEqual(2, Source.Count, "no layout, no keys")
		AssertEqual(0, Source["active"])
		AssertEqual(Caps, Source["caps"])
	}
}
Test("terminal refresh: the live source names the loaded layout", () => _LNQF_WithState(_LNQO_LiveSourceCase))
