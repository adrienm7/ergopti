; tests/meta/ai/api/test_parse_billions_null_guard.ahk

; ==============================================================================
; MODULE: _LLM_ParseBillions JSON-null Guard Meta Test
; DESCRIPTION:
; Regression guard ensuring _LLM_ParseBillions rejects JSON_NULL sentinel
; objects before passing the value to RegExMatch.
;
; The bug: the guard `if (s == "" or not IsObject(s) and s == "N/A")` had
; wrong operator precedence.  When s is a JSON_NULL Object:
;   - s == ""       => false
;   - not IsObject(s) => false  (short-circuits the "and s == N/A" branch)
;   - full condition => false
; Control fell through to RegExMatch(s, ...) which requires a String and
; threw a TypeError.  Because LLM_GetModelIndex has no try wrapper, the
; exception propagated and the entire model index was lost — the prediction
; engine repeated the throw on every hot-path call once a null appeared in
; a Ollama model catalogue entry.
;
; The fix: change the guard to `if (s == "" or IsObject(s) or s == "N/A")`
; so any object (including JSON_NULL) returns 0.0 immediately.
;
; SCOPE: behavioural: the parser is called with null, object, text and sizes.
; ==============================================================================

#Requires AutoHotkey v2.0




; =================================================
; =================================================
; ======= 1/ Parser answers =======================
; =================================================
; =================================================

_LPBN_CheckGuardRejectsObjects() {
	global JSON_NULL
	Threw := false
	try Parsed := _LLM_ParseBillions(JSON_NULL)
	catch
		Threw := true
	AssertFalse(Threw, "a JSON null size must never reach RegExMatch and throw")
	AssertEqual(0.0, Parsed, "a JSON null size parses as unknown")
	AssertEqual(0.0, _LLM_ParseBillions(Map()), "any object parses as unknown")
	AssertEqual(0.0, _LLM_ParseBillions(""), "an empty size parses as unknown")
	AssertEqual(0.0, _LLM_ParseBillions("N/A"), "N/A parses as unknown")
	AssertEqual(0.0, _LLM_ParseBillions("about"), "text without a number parses as unknown")
}

_LPBN_CheckGuardComesBeforeRegExMatch() {
	AssertEqual(7, _LLM_ParseBillions("7B"), "billions keep their value")
	AssertEqual(1.5, _LLM_ParseBillions("1.5 b"), "a decimal size and a spaced unit parse")
	AssertEqual(0.5, _LLM_ParseBillions("500M"), "millions convert to billions")
	AssertEqual(0.0005, _LLM_ParseBillions("500K"), "thousands convert to billions")
	AssertEqual(3, _LLM_ParseBillions("3"), "a bare number is billions")
}


Test("meta llm-parse-billions: _LLM_ParseBillions uses correct guard to reject JSON_NULL objects",
	_LPBN_CheckGuardRejectsObjects)

Test("meta llm-parse-billions: _LLM_ParseBillions reads billions, decimals and millions",
	_LPBN_CheckGuardComesBeforeRegExMatch)
