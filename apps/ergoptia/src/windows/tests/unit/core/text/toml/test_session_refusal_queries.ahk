; tests/unit/core/text/toml/test_session_refusal_queries.ahk

; ==============================================================================
; MODULE: Session Refusal Query Tests
; DESCRIPTION:
; Which paths a half-published write is reported for. The writes a session
; refuses are in read_write_rules/test_batch_write_admission.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_TSRQ_OnlyAPathIsAnswered() {
	Refusals := _TOML_WriteRefusals(), Saved := Refusals.Clone()
	try {
		Refusals.Clear()
		_TOML_RecordPartialPublication("mutated", {renamed: true, durable: false})
		AssertEqual(1, _TOML_SessionHasPartialPublication("mutated"), "any name of a file is a path")
		for NoPath in ["", 5, Map()]
			AssertEqual(0, _TOML_SessionHasPartialPublication(NoPath), "what is no path has published nothing")
	} finally {
		Refusals.Clear()
		for Key, Value in Saved
			Refusals[Key] := Value
	}
}
Test("toml refusals: only a path is answered for a half-published write (session-refusal-queries)",
	_TSRQ_OnlyAPathIsAnswered)
