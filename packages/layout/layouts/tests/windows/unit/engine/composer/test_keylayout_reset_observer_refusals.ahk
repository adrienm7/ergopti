; tests/unit/layouts/engine/composer/test_keylayout_reset_observer_refusals.ahk

; ==============================================================================
; MODULE: Captured Reset Observer Refusals
; DESCRIPTION:
; What a retained observer says when the edge it is handed cannot be read,
; over the registration harness of the AltGr characterization.
; ==============================================================================


; =====================================
; =====================================
; ======= 1/ HELPERS AND CASES ========
; =====================================
; =====================================

_KRO_Refused(Recipe, Event, State, Needle) {
	try Recipe.Call(Event, State)
	catch ValueError as Refusal {
		AssertTrue(InStr(Refusal.Message, Needle), "wrong refusal: " . Refusal.Message)
		return
	}
	AssertTrue(false, "the observer accepted an edge it cannot read")
}

_KRO_Recipe() {
	_KLTR_Register(_KLTR_Port())
	Recipe := KeylayoutEmulation_CaptureResetObserver("SC00E")
	AssertTrue(HasMethod(Recipe, "Call"), "the registration must supply an observer")
	return Recipe
}

_KRO_ForeignSource() {
	Recipe := _KRO_Recipe()
	_KRO_Refused(Recipe, _KLTR_Event("SC00E"), "other-state", "source is unavailable")
	_KRO_Refused(Recipe, "no event", "acute", "source is unavailable")
	_KRO_Refused(Recipe, _KLTR_Event("SC00E"), 0, "source is unavailable")
}

_KRO_Malformed() {
	Recipe := _KRO_Recipe()
	for Field in ["scan", "origin", "key_up", "repeat"] {
		Event := _KLTR_Event("SC00E")
		Event.Delete(Field)
		_KRO_Refused(Recipe, Event, "acute", "is malformed")
		Event[Field] := "1"
		_KRO_Refused(Recipe, Event, "acute", "is malformed")
	}
}

Test("captured reset observer: a foreign source is named as unavailable",
	_KLTR_WithObserver.Bind(_KRO_ForeignSource))
Test("captured reset observer: a missing or untyped field is named as malformed",
	_KLTR_WithObserver.Bind(_KRO_Malformed))
