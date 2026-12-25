; apps/ergoptia/src/windows/tests/unit/ai/menu/test_trigger_policy_admission.ahk

; ==============================================================================
; MODULE: Prediction Privacy Admission
; DESCRIPTION:
; Calls _shared/ai/data/trigger_policy.ahk directly: which snapshot admits a
; privacy checkbox, which drift between render and click refuses it, and the
; value an admitted click publishes.
;
; ROOT CAUSE ENCODED:
; A privacy check applied to another owner or backend turns a protection off
; where the user never saw it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

; A copy of Base with one member replaced, or removed when Value is unset.
_LTPA_With(Base, Name, Value := unset) {
	Copy := Base.Clone()
	if IsSet(Value)
		Copy[Name] := Value
	else
		Copy.Delete(Name)
	return Copy
}

_LTPA_Ready(Snapshot) {
	return LLM_TriggerPrivacyReady(Snapshot) ? 1 : 0
}

_LTPA_Snapshot() {
	return Map("owner", {}, "generation", 1, "backend", "ollama", "value", false, "enabled", true,
		"paused", false, "blocked", false)
}

_LTPA_Admission() {
	Base := _LTPA_Snapshot()
	AssertEqual(1, _LTPA_Ready(Base))
	AssertEqual(1, _LTPA_Ready(_LTPA_With(Base, "generation", 0)))
	AssertEqual(1, _LTPA_Ready(_LTPA_With(Base, "value", true)))
	AssertEqual(1, _LTPA_Ready(_LTPA_With(Base, "paused", true)), "a pause does not refuse")
	AssertEqual(0, _LTPA_Ready(""))
	AssertEqual(0, _LTPA_Ready([]))
	for Field in Base
		AssertEqual(0, _LTPA_Ready(_LTPA_With(Base, Field)), "missing " . Field)
	for Field in ["value", "enabled", "paused", "blocked"] {
		for Bad in [2, -1, "1", "", 1.0, 0.0]
			AssertEqual(0, _LTPA_Ready(_LTPA_With(Base, Field, Bad)), Field . " <" . Bad . ">")
	}
	for Row in [["owner", "menu"], ["owner", 1], ["generation", -1], ["generation", 1.5], ["generation", "1"],
		["backend", ""], ["backend", 1], ["enabled", false], ["blocked", true]]
		AssertEqual(0, _LTPA_Ready(_LTPA_With(Base, Row[1], Row[2])), Row[1] . " <" . Row[2] . ">")
}
Test("LLM privacy policy: only a whole live snapshot is admitted", _LTPA_Admission)





; ================================
; ================================
; ======= 2/ Held checkbox =======
; ================================
; ================================

_LTPA_Refused(Expected, Current, Label) {
	Decision := LLM_TriggerPrivacyIntent(Expected, Current)
	AssertEqual(0, Decision["admitted"], Label)
	AssertFalse(Decision.Has("value"), Label . ": a refusal publishes nothing")
}

_LTPA_Intent() {
	Base := _LTPA_Snapshot()
	Decision := LLM_TriggerPrivacyIntent(Base, Base.Clone())
	AssertEqual(1, Decision["admitted"])
	AssertEqual(1, Decision["value"])
	On := _LTPA_With(Base, "value", true)
	Decision := LLM_TriggerPrivacyIntent(On, On.Clone())
	AssertEqual(1, Decision["admitted"])
	AssertEqual(0, Decision["value"])
	Blocked := _LTPA_With(Base, "blocked", true)
	_LTPA_Refused(Blocked, Base, "rendered blocked")
	_LTPA_Refused(Base, Blocked, "blocked since")
	for Row in [["owner", {}], ["generation", 2], ["value", true], ["backend", "api"], ["backend", "Ollama"]]
		_LTPA_Refused(Base, _LTPA_With(Base, Row[1], Row[2]), Row[1] . " changed")
}
Test("LLM privacy policy: a held checkbox acts only on the source it showed", _LTPA_Intent)
