; apps/ergoptia/src/windows/tests/unit/ai/api/test_enable_admission_boundaries.ahk

; ==============================================================================
; MODULE: Local AI Enable Admission Boundaries
; DESCRIPTION:
; Calls _shared/ai/data/enable_admission.ahk with one field at a time missing,
; mistyped or changed, and checks the reason each refused receipt gives.
;
; ROOT CAUSE ENCODED:
; The receipt decides what the user is told (server unreachable or answer
; unreadable) and whether a later state may still be enabled.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Receipt =======
; ==========================
; ==========================

; A copy of Base with one member replaced, or removed when Value is unset.
_LEAB_With(Base, Name, Value := unset) {
	Copy := Base.Clone()
	if IsSet(Value)
		Copy[Name] := Value
	else
		Copy.Delete(Name)
	return Copy
}

_LEAB_Receipts() {
	AssertEqual("/api/version", LLM_EnableVersionPath())
	AssertEqual(1, LLM_EnableRequiresProbe("ollama") ? 1 : 0)
	AssertEqual(0, LLM_EnableRequiresProbe("api") ? 1 : 0)
	Good := Map("ok", true, "status", 200, "body", '{"version":"1"}')
	for Result in [Good, _LEAB_With(Good, "body_truncated", false)] {
		Receipt := LLM_EnableReceipt(Result)
		AssertEqual(1, Receipt["admitted"])
		AssertFalse(Receipt.Has("reason"))
	}
	Down := "ollama_unreachable", Unread := "unreadable_ollama_receipt"
	Rows := [["", Down], [[], Down], [_LEAB_With(Good, "ok"), Down], [_LEAB_With(Good, "ok", false), Down],
		[_LEAB_With(Good, "ok", "1"), Down], [_LEAB_With(Good, "ok", 2), Down], [_LEAB_With(Good, "ok", 1.0), Down],
		[_LEAB_With(Good, "status"), Down], [_LEAB_With(Good, "status", "200"), Down],
		[_LEAB_With(Good, "status", 200.0), Down], [_LEAB_With(Good, "status", 201), Down],
		[_LEAB_With(Good, "status", 199), Down], [_LEAB_With(Good, "body"), Unread],
		[_LEAB_With(Good, "body", 5), Unread], [_LEAB_With(Good, "body_truncated", true), Unread],
		[_LEAB_With(Good, "body", "{"), Unread], [_LEAB_With(Good, "body", "[1]"), Unread],
		[_LEAB_With(Good, "body", "{}"), Unread], [_LEAB_With(Good, "body", '{"version":1}'), Unread],
		[_LEAB_With(Good, "body", '{"version":""}'), Unread]]
	for Row in Rows {
		Receipt := LLM_EnableReceipt(Row[1])
		AssertEqual(0, Receipt["admitted"], "row " . A_Index)
		AssertEqual(Row[2], Receipt["reason"], "row " . A_Index)
	}
}
Test("AI enable admission bounds: a version receipt is admitted whole or refused with its reason", _LEAB_Receipts)





; ================================
; ================================
; ======= 2/ Current state =======
; ================================
; ================================

_LEAB_Current(Captured, Live) {
	return LLM_EnableCurrent(Captured, Live) ? 1 : 0
}

_LEAB_CurrentState() {
	Captured := Map("backend", "ollama", "model", "m", "origin", "o", "generation", 1)
	Live := Captured.Clone()
	Live["enabled"] := false, Live["paused"] := false, Live["blocked"] := false
	AssertEqual(1, _LEAB_Current(Captured, Live))
	AssertEqual(1, _LEAB_Current(_LEAB_With(Captured, "generation", 0), _LEAB_With(Live, "generation", 0)))
	AssertEqual(1, _LEAB_Current(_LEAB_With(Captured, "model", ""), _LEAB_With(Live, "model", "")))
	AssertEqual(0, _LEAB_Current("", Live))
	AssertEqual(0, _LEAB_Current(Captured, ""))
	for Gate in ["enabled", "paused", "blocked"] {
		AssertEqual(0, _LEAB_Current(Captured, _LEAB_With(Live, Gate)), Gate . " unknown")
		for Value in [true, 2, "0", 0.0]
			AssertEqual(0, _LEAB_Current(Captured, _LEAB_With(Live, Gate, Value)), Gate . " <" . Value . ">")
	}
	for Key in ["backend", "model", "origin"] {
		AssertEqual(0, _LEAB_Current(_LEAB_With(Captured, Key), Live), Key . " not captured")
		AssertEqual(0, _LEAB_Current(Captured, _LEAB_With(Live, Key)), Key . " not live")
		AssertEqual(0, _LEAB_Current(_LEAB_With(Captured, Key, 1), _LEAB_With(Live, Key, 1)), Key . " number")
		AssertEqual(0, _LEAB_Current(Captured, _LEAB_With(Live, Key, "x")), Key . " changed")
	}
	AssertEqual(0, _LEAB_Current(_LEAB_With(Captured, "backend", "api"), _LEAB_With(Live, "backend", "api")))
	AssertEqual(0, _LEAB_Current(_LEAB_With(Captured, "origin", ""), _LEAB_With(Live, "origin", "")))
	AssertEqual(0, _LEAB_Current(_LEAB_With(Captured, "generation"), Live), "no captured generation")
	AssertEqual(0, _LEAB_Current(Captured, _LEAB_With(Live, "generation")), "no live generation")
	for Value in [-1, "1", 1.0]
		AssertEqual(0, _LEAB_Current(_LEAB_With(Captured, "generation", Value),
			_LEAB_With(Live, "generation", Value)), "generation <" . Value . ">")
	AssertEqual(0, _LEAB_Current(Captured, _LEAB_With(Live, "generation", 2)))
	AssertEqual(0, _LEAB_Current(Captured, _LEAB_With(Live, "generation", 1.0)))
}
Test("AI enable admission bounds: one missing or changed fact refuses the enable", _LEAB_CurrentState)
