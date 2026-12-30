; tests/unit/metrics/engine/privacy/test_trigger_steps.ahk

; ==============================================================================
; MODULE: Trigger Savings Tests
; DESCRIPTION:
; When a trigger is unused, from what Windows says to the last digit, in a process of
; its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Trigger steps: a trigger is unused after thirty days, not before (trigger-steps)",
	ChildCases_Run.Bind("private/trigger_steps_body.ahk", 5))
