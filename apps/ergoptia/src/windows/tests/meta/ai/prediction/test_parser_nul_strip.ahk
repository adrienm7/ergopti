; tests/meta/ai/prediction/test_parser_nul_strip.ahk

; ==============================================================================
; MODULE: LLM Parser CleanModelOutput NUL Strip Guard
; DESCRIPTION:
; Regression guard for the _LLM_Parser_CleanModelOutput NUL-byte strip fix
; in ai/engine/api/parser.ahk.
;
; ROOT CAUSE ENCODED:
; Some models occasionally embed NUL bytes (0x00) or other non-printable ASCII
; control characters in their output. These characters pass through AHK string
; handling but corrupt downstream text injection — a NUL byte mid-string
; terminates the string in many Win32 calls, and other control chars (0x01-0x08,
; 0x0B, 0x0C, 0x0E-0x1F) cause undefined behaviour in text fields. The fix
; adds a RegExReplace pass at the end of _LLM_Parser_CleanModelOutput that
; strips all control characters in the ranges [\x00-\x08\x0B\x0C\x0E-\x1F],
; explicitly preserving \t (0x09), \n (0x0A), and \r (0x0D) which are valid.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================================================
; ====================================================================
; ======= 1/ _LLM_Parser_CleanModelOutput strips control chars =======
; ====================================================================
; ====================================================================

; AutoHotkey strings cannot carry an embedded NUL through a call, so the other
; stripped controls stand for the class; tab, newline and return survive.
_TLPNS_ControlCharStrip() {
	Dirty := "a"
	for Code in [1, 2, 7, 8, 0x0B, 0x0C, 0x0E, 0x1B, 0x1F]
		Dirty .= Chr(Code)
	Dirty .= "b" . Chr(9) . Chr(10) . Chr(13) . "c"
	AssertEqual("ab" . Chr(9) . Chr(10) . Chr(13) . "c", _LLM_Parser_CleanModelOutput(Dirty),
		"_LLM_Parser_CleanModelOutput must strip every non-printable control and keep tab, newline and return")
	AssertEqual("", _LLM_Parser_CleanModelOutput(0), "a non-string output cleans to nothing")
}
Test("llm/parser: _LLM_Parser_CleanModelOutput strips NUL and control chars via RegExReplace", _TLPNS_ControlCharStrip)

;
; F-11  TAIL_CORRECTED was captured unbounded and fed to an O(n^2) allocating diff.
; The word limit bounded it at first, and erased typed words when it was shorter than
; them: the shared byte and grid limits do it now, on the very texts that are compared.
_A0720B3_TailCorrectedIsBounded() {
	Body := _DriverFuncBody("_LLM_Parser_ProcessPredictionImpl")
	Bounded := RegExMatch(Body, 'if !_LLM_Parser_DiffWithinLimits\(orig_context, tc_norm\) \{\s*try LoggerWarn\([^\r\n]+\)\s*return ""')
	Compared := InStr(Body, "_LLM_Parser_TokenDiffOps(")
	Assert(Bounded > 0 && Compared > Bounded,
		"TAIL_CORRECTED must be refused past the shared diff limits before it reaches _LLM_Parser_TokenDiffOps — that diff is an O(n^2) dynamic program allocating per cell, and it runs on the thread that serves the keyboard hook, so an unbounded correction from a model in a repetition loop stalls typing with nothing logged")
}
Test("llm-parser: TAIL_CORRECTED is bounded before the token diff (F-11)",
	_A0720B3_TailCorrectedIsBounded)
