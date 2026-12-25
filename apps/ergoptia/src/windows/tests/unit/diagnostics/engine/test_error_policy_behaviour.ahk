; tests/unit/diagnostics/engine/test_error_policy_behaviour.ahk

; ==============================================================================
; MODULE: Error Window Policy Behaviour (Windows)
; DESCRIPTION:
; Threshold boundaries, verdict precedence and the session state the policy
; records.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Validation =======
; =============================
; =============================

_EPB_Policy() {
	return Map("signature_separator", "|", "max_dialogs", 1, "window_sec", 10, "present_delay_ms", 0)
}

_EPB_Refused(Key, Value) {
	Policy := _EPB_Policy()
	Policy[Key] := Value
	try ErrorPolicy_Validate(Policy)
	catch ValueError as Err
		return InStr(Err.Message, Key) > 0
	return false
}

_EPB_Validate() {
	Policy := _EPB_Policy()
	AssertTrue(ErrorPolicy_Validate(Policy) == Policy, "the minimal policy is accepted and returned")
	Policy["window_sec"] := 0.5
	AssertTrue(ErrorPolicy_Validate(Policy) == Policy, "a fraction of a second is a window")
	for Row in [["signature_separator", ""], ["signature_separator", 5], ["max_dialogs", 0], ["max_dialogs", 1.0],
			["max_dialogs", "1"], ["window_sec", 0], ["window_sec", -1], ["window_sec", "10"],
			["present_delay_ms", -1], ["present_delay_ms", 0.0]]
		AssertTrue(_EPB_Refused(Row[1], Row[2]), Row[1] . " = " . Row[2])
	for Key in ["signature_separator", "max_dialogs", "window_sec", "present_delay_ms"] {
		Partial := _EPB_Policy()
		Partial.Delete(Key)
		AssertThrows(ErrorPolicy_Validate.Bind(Partial), "missing " . Key)
	}
	AssertThrows(ErrorPolicy_Validate.Bind([]))
}
Test("error policy: each threshold is checked at its boundary", _EPB_Validate)





; ==============================
; ==============================
; ======= 2/ The Verdict =======
; ==============================
; ==============================

_EPB_Event(Template, At, Enabled := true, Open := false) {
	return Map("module", "m", "template", Template, "at", At, "enabled", Enabled, "open", Open)
}

_EPB_Verdict(State, Event) {
	return ErrorPolicy_Decide(State, _EPB_Policy(), Event)["verdict"]
}

_EPB_Window() {
	State := ErrorPolicy_NewState()
	First := ErrorPolicy_Decide(State, _EPB_Policy(), _EPB_Event("a", 100))
	AssertEqual("show", First["verdict"])
	AssertEqual("m|a", First["signature"])
	AssertEqual("rate_limited", _EPB_Verdict(State, _EPB_Event("b", 109)), "one second before the window ends")
	AssertEqual("show", _EPB_Verdict(State, _EPB_Event("b", 110)), "the window has elapsed, and b was not recorded")
	AssertEqual(1, State["shown"].Length, "the expired window left the budget")
	AssertEqual(110, State["shown"][1])
}
Test("error policy: a window leaves the budget exactly after window_sec", _EPB_Window)

_EPB_Precedence() {
	State := ErrorPolicy_NewState()
	AssertEqual("disabled", _EPB_Verdict(State, _EPB_Event("a", 0, false)))
	AssertEqual(0, State["seen"].Count, "a disabled event records nothing")
	AssertEqual("folded", _EPB_Verdict(State, _EPB_Event("a", 0, true, true)))
	AssertEqual(0, State["shown"].Length, "folding spends no budget")
	AssertEqual("duplicate", _EPB_Verdict(State, _EPB_Event("a", 1, true, true)), "seen wins over open")
	AssertEqual("duplicate", _EPB_Verdict(State, _EPB_Event("a", 1)))
	AssertEqual("disabled", _EPB_Verdict(State, _EPB_Event("a", 1, false)), "the setting wins over everything")
	AssertEqual("show", _EPB_Verdict(State, _EPB_Event("b", 1)))
}
Test("error policy: disabled, then duplicate, then folded", _EPB_Precedence)
