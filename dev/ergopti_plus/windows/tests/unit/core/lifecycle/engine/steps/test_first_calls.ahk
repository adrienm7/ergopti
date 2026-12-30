; tests/unit/core/lifecycle/engine/steps/test_first_calls.ahk

; ==============================================================================
; MODULE: First Call Tests
; DESCRIPTION:
; What the lifecycle modules answer before anything was read or decided, which
; only a process of its own shows (first_calls_body.ahk). A line is the answer,
; then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_LFC_FirstCalls() {
	AssertChildReport([
		"quit asks", "1 |",
		"mutex word of a process that took none", "exempt |"
	], TestReportOfChild("fixtures\core\lifecycle\first_calls_body.ahk"))
}
Test("lifecycle: a process that has done nothing answers from its initial state (first-calls)", _LFC_FirstCalls)
