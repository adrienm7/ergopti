; tests/unit/shortcuts/engine/sequences/test_sequences_grammar_refusals.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Grammar Refusals (Windows)
; DESCRIPTION:
; What the grammar answers for a step, a trigger, a release or a leader it
; refuses, and for the values at the edge of what it accepts.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Steps =======
; ========================
; ========================

_SQGR_Steps() {
	for Given in ["", 7]
		AssertEqual("empty step", ShortcutSequenceParseStep(Given).Get("refusal", "accepted"), "no step: " . Type(Given))
	for Given, Kind in Map("leader", "leader", "shift", "modifier", "k", "key", "primary_k", "slot") {
		Part := ShortcutSequenceParseStep(Given)
		AssertEqual(Kind, Part["kind"], Given)
		AssertEqual(Given, Part["step"], "the step is given back: " . Given)
	}
	AssertEqual("k", ShortcutSequenceParseStep("primary_k")["key"])
	AssertEqual("k", ShortcutSequenceParseStep("k")["key"])
	AssertEqual("the cancel key is never a step", ShortcutSequenceParseStep("escape")["refusal"])
	AssertEqual("unknown step zz: " . SlotRoleParse("zz")["reason"], ShortcutSequenceParseStep("zz")["refusal"])
	AssertEqual("unknown key f5", ShortcutSequenceParseStep("primary_f5")["refusal"])
}
Test("shortcut sequences: each refused step says why (sequences-grammar)", _SQGR_Steps)





; ===========================
; ===========================
; ======= 2/ Triggers =======
; ===========================
; ===========================

_SQGR_Refusal(Trigger) => ShortcutSequenceParse(Trigger).Get("refusal", "accepted")

_SQGR_Triggers() {
	for Given in ["", 5]
		AssertEqual("not a string", _SQGR_Refusal(Given), "no trigger: " . Type(Given))
	AssertEqual("two keys are released together", _SQGR_Refusal("release-left_ctrl"))
	AssertEqual("two keys are released together", _SQGR_Refusal("release-left_ctrl-left_shift-right_shift"))
	AssertEqual("unknown released key nope", _SQGR_Refusal("release-left_ctrl-nope"))
	AssertEqual("unknown released key nope", _SQGR_Refusal("release-nope-left_ctrl"))
	for Given in ["release-left_shift-left_ctrl", "release-left_ctrl-left_ctrl"]
		AssertEqual("released keys out of order or repeated", _SQGR_Refusal(Given), Given)
	AssertEqual("a key counts up to 5 taps", _SQGR_Refusal("tap9-primary_a"))
	AssertEqual("unknown kind foo", _SQGR_Refusal("foo-primary_a-primary_b"))
	AssertEqual("a repeated tap has exactly one step", _SQGR_Refusal("double-primary_a-primary_b"))
	for Given in ["seq-primary_k", "seq-primary_k-a-b-c-d"]
		AssertEqual("a sequence has 2 to 4 steps", _SQGR_Refusal(Given), Given)
	for Given in ["double-leader", "seq-primary_k-leader"]
		AssertEqual("the leader only starts a sequence", _SQGR_Refusal(Given), Given)
	AssertEqual("a bare key cannot start a trigger: it would fire while typing", _SQGR_Refusal("double-a"))
	AssertEqual("a lone modifier only starts a trigger", _SQGR_Refusal("seq-primary_a-shift"))
	AssertTrue(ShortcutSequenceTooManyTaps("tap9-primary_a"))
	AssertFalse(ShortcutSequenceTooManyTaps("tap5-primary_a"), "the longest count is accepted")
	AssertFalse(ShortcutSequenceTooManyTaps("xtap9-primary_a"), "only the head of a trigger counts taps")
}
Test("shortcut sequences: each refused trigger says why (sequences-grammar)", _SQGR_Triggers)

_SQGR_Ids() {
	AssertEqual("seq-primary_a-primary_b", ShortcutSequenceId("sequence", ["primary_a", "primary_b"], 3),
		"a sequence has no tap count")
	AssertEqual("", ShortcutSequenceId("nope", ["primary_a", "primary_b"]), "an unknown kind builds nothing")
	AssertEqual("", ShortcutSequenceId("taps", ["a"], 2), "a refused trigger is not handed out")
	AssertEqual("", ShortcutSequenceId("taps", ["primary_a"], 6), "more taps than a key counts")
}
Test("shortcut sequences: a trigger id is built only when the grammar accepts it (sequences-grammar)", _SQGR_Ids)





; ======================================
; ======================================
; ======= 3/ Leader and reserves =======
; ======================================
; ======================================

_SQGR_Leader() {
	AssertEqual("the leader is a shortcut or a lone modifier, not key", ShortcutSequenceLeader("s")["refusal"])
	try ShortcutSequenceCheck([], Map("leader", "s"))
	catch as Err {
		AssertEqual("sequences: invalid leader s: the leader is a shortcut or a lone modifier, not key", Err.Message)
		AssertEqual("ShortcutSequenceCheck", Err.What, "the error names the check")
		return
	}
	Assert(false, "an invalid leader is refused")
}
Test("shortcut sequences: an invalid leader stops the check and says why (sequences-grammar)", _SQGR_Leader)

_SQGR_Driver() {
	AssertTrue(ShortcutSequenceOsReserved("windows", "meta_l"))
	AssertFalse(ShortcutSequenceOsReserved("windows", "primary_q"))
	try ShortcutSequenceOsReserved("beos", "meta_l")
	catch as Err {
		AssertEqual("sequences: unknown driver beos", Err.Message)
		AssertEqual("ShortcutSequenceOsReserved", Err.What)
		return
	}
	Assert(false, "an unknown driver is refused")
}
Test("shortcut sequences: the reserved chords are those of the named driver (sequences-grammar)", _SQGR_Driver)





; =========================================
; =========================================
; ======= 4/ Settings of the engine =======
; =========================================
; =========================================

; The message and source of the refusal of an engine built with these options.
_SQGR_Refused(Opts) {
	try ShortcutSequenceEngine(Opts)
	catch as Err
		return Err.What . ": " . Err.Message
	return "accepted"
}

_SQGR_Settings() {
	Base := Map("double_window_ms", 300, "step_wait_ms", 1500, "unknown", "pass")
	for Name in ["double_window_ms", "step_wait_ms"] {
		Opts := Base.Clone()
		Opts[Name] := 1
		AssertEqual("accepted", _SQGR_Refused(Opts), Name . " of one millisecond is a positive whole number")
		Opts[Name] := 0
		Expected := "sequences: " . Name . " must be a positive whole number of milliseconds, got "
		AssertContains(_SQGR_Refused(Opts), "__New: " . Expected . "0", Name)
		Opts.Delete(Name)
		AssertEqual(Expected, SubStr(_SQGR_Refused(Opts), InStr(_SQGR_Refused(Opts), "sequences:")), Name . " absent")
	}
	Opts := Base.Clone()
	Opts["unknown"] := "beep"
	AssertContains(_SQGR_Refused(Opts), "__New: sequences: unknown continuation must be pass or report, got beep")
	Opts.Delete("unknown")
	Answer := _SQGR_Refused(Opts)
	AssertEqual("sequences: unknown continuation must be pass or report, got ",
		SubStr(Answer, InStr(Answer, "sequences:")))
}
Test("shortcut sequences: the engine refuses an unusable setting by its name (sequences-grammar)", _SQGR_Settings)
