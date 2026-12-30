; tests/unit/metrics/engine/context/test_context_steps.ahk

; ==============================================================================
; MODULE: Window Step Tests
; DESCRIPTION:
; What the owner of the window times does when something changes in the middle of
; one of its steps. In its own process.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Window times: a change met in the middle of a step loses and misplaces nothing (context-steps)",
	ChildCases_Run.Bind("journal\context_steps_body.ahk", 11))
