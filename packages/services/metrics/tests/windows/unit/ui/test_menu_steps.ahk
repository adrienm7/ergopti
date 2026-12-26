; tests/unit/metrics/ui/test_menu_steps.ahk

; ==============================================================================
; MODULE: Metrics Menu Step Tests
; DESCRIPTION:
; The rows of the Metrics submenu run to their end in processes of their own: the
; statistics that go to another computer, and the steps after a saved preference.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Menu steps: statistics leave and arrive through the vault rows (menu-steps)",
	ChildCases_Run.Bind("private\vault_rows_body.ahk", 6))
Test("Menu steps: a step that fails after a saved preference is said, and owns its window (menu-steps)",
	ChildCases_Run.Bind("private\actions_steps_body.ahk", 7))
