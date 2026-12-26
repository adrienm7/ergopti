; tests/unit/diagnostics/engine/input_probe/test_input_probe_flow.ahk

; ==============================================================================
; MODULE: Input Probe Flow Tests
; DESCRIPTION:
; Both public checks, start to finish, in a private child whose keyboard, focus,
; clipboard and hook are doubles (fixtures/core/input_probe_flow_body.ahk): what
; each run reports when everything is delivered, when a key is lost and when the
; focus goes at a given step.
; ==============================================================================

#Requires AutoHotkey v2.0

_IPFLT_Source() {
	global _DriverDir
	Owner := _DriverProductionFileForSymbol("InputProbe_RunHookOrder")
	Source := RegExReplace(FSReadStrict(Owner), "m)^#Include\s+\.\./\S+\R", "")
	Progress := _DriverProductionFileForSymbol("TestProgress_Text")
	AssertTrue(Owner != "" && Progress != "", "The child needs the real probe and progress owners")
	return '#Requires AutoHotkey v2.0' . "`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, StdOut`n#Warn VarUnset, Off`n"
		. "#Include " . Progress . "`n" . _IPET_Overlay(Source, &Count)
		. "`n#Include " . _DriverDir . "\tests\fixtures\core\input_probe_flow_body.ahk`n"
}

_IPFLT_Case(Mode) {
	_IPET_Case(Mode, _IPFLT_Source())
}

for _IPFLT_Mode in ["compare", "lossy", "warmup-focus", "repetition-focus", "clipboard", "open", "open-paused",
		"reset-refused", "late-rival", "hook", "hook-no-window", "hook-lost-before-install", "hook-lost-first",
		"hook-lost-during",
		"hook-lost-control", "hook-lost-evidence", "hook-lost-success"]
	Test("input probe flow: " . _IPFLT_Mode, _IPFLT_Case.Bind(_IPFLT_Mode))
