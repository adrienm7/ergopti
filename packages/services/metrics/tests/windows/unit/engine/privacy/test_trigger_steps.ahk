; tests/unit/metrics/engine/privacy/test_trigger_steps.ahk

; ==============================================================================
; MODULE: Trigger Savings and Copy Identity Tests
; DESCRIPTION:
; Two answers that depend on what Windows says to the last digit: when a trigger is
; unused, and whether two paths lead to one file. Both run in their own process.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Trigger steps: a trigger is unused after thirty days, not before (trigger-steps)",
	ChildCases_Run.Bind("private/trigger_steps_body.ahk", 4))
Test("Trigger steps: two files are one when all their numbers agree (trigger-steps)",
	ChildCases_Run.Bind("transfer/identity_body.ahk", 1))
