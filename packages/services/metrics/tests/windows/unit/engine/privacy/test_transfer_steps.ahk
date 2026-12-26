; tests/unit/metrics/engine/privacy/test_transfer_steps.ahk

; ==============================================================================
; MODULE: Statistics Transfer Step Tests
; DESCRIPTION:
; The transfer to another computer and the daily copy, step by step, in processes
; whose archiver is a double, so that every step runs without the system's tar.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Transfer steps: what leaves one computer comes back whole on another (transfer-steps)",
	ChildCases_Run.Bind("transfer/transfer_body.ahk", 8))
Test("Transfer steps: the copy of the day, when it is due and why it is refused (transfer-steps)",
	ChildCases_Run.Bind("transfer/copies_body.ahk", 11))
