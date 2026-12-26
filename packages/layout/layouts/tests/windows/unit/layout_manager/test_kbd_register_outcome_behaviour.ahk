; tests/unit/layouts/layout_manager/test_kbd_register_outcome_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Registration Outcome Behavior
; DESCRIPTION:
; A successful uninstall carries no error code and no detail, and the elevated
; entry reads its own command line when none is given.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Outcomes =======
; ===========================
; ===========================

_KROB_Success() {
	State := _KBR_Machine()
	_LRB_Own(State, "kbdmine", "a003040c")
	AssertEqual("1||a003040c|", _LRB_Show(KbdRegister_Uninstall("kbdmine", State.Ports)),
		"no code and no detail to report")
}
Test("kbd register outcome: a successful uninstall reports no error", _KROB_Success)

_KROB_OwnCommandLine() {
	AssertFalse(KbdRegister_IsInvocation(), "the suite was not started to register a layout")
}
Test("kbd register outcome: the command line of this process is read by default", _KROB_OwnCommandLine)
