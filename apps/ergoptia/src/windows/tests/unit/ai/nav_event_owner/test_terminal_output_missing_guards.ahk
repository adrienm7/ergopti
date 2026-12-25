; tests/unit/ai/nav_event_owner/test_terminal_output_missing_guards.ahk

; ==============================================================================
; MODULE: Terminal Output Missing Guard Fields
; DESCRIPTION:
; A handle, an attempt or a packet receipt that lost one of its two delivery
; guards is refused with the owner's own reason, exactly like one that raised it.
; The missing field was asked for a type with an integer default and then read
; directly, so the refusal was AutoHotkey's « Item has no value » instead.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with one field removed, then puts the field back.
_TOMG_Without(Record, Name, Body) {
	Saved := Record[Name]
	Record.Delete(Name)
	try Body.Call()
	finally Record[Name] := Saved
}

_TOMG_AssertRefusal(Expected, Call, Label) {
	Seen := ""
	try Call.Call()
	catch as Err
		Seen := Type(Err) . ": " . Err.Message
	AssertEqual("ValueError: " . Expected, Seen, Label)
}

_TOMG_Handle() {
	State := _LNTOC_State()
	Handle := LLM_NavEventOwner_PlanTerminalOutput(901, "none", State.Port)
	for Name in ["delivery_enabled", "cohort_complete"]
		_TOMG_Without(Handle, Name, _TOMG_AssertRefusal.Bind(
			"The terminal custody handle cannot authorize delivery.",
			() => LLM_NavEventOwner_BeginTerminalOutputAttempt(Handle), "a handle without " . Name))
	AssertEqual(0, State.Begins, "nothing reached the native owner")
	AssertTrue(LLM_NavEventOwner_CancelTerminalOutput(Handle), "the restored handle is still owned")
}

_TOMG_Attempt() {
	State := _LNTOC_State()
	Handle := LLM_NavEventOwner_PlanTerminalOutput(901, "none", State.Port)
	Attempt := LLM_NavEventOwner_BeginTerminalOutputAttempt(Handle)
	for Name in ["unit_count", "delivery_enabled", "cohort_complete"]
		_TOMG_Without(Attempt, Name, _TOMG_AssertRefusal.Bind(
			"The output attempt has an invalid suffix or delivery guard.",
			() => LLM_NavEventOwner_AcknowledgeTerminalOutput(Handle, Attempt, 1), "an attempt without " . Name))
	AssertEqual(0, State.Acks.Length, "nothing was acknowledged")
	AssertTrue(LLM_NavEventOwner_AcknowledgeTerminalOutput(Handle, Attempt, 2), "the restored attempt still settles")
	AssertTrue(LLM_NavEventOwner_ConsumeTerminalOutput(Handle))
}

Test("terminal output custody: a handle without a delivery guard names the refusal (terminal-missing-guards)",
	() => _LNTOC_WithState(_TOMG_Handle))
Test("terminal output custody: an attempt without a delivery guard names the refusal (terminal-missing-guards)",
	() => _LNTOC_WithState(_TOMG_Attempt))
