; tests/unit/metrics/ui/test_metrics_menu.ahk

; ==============================================================================
; MODULE: Metrics Submenu Tests
; DESCRIPTION:
; Which function each row of the Metrics submenu reaches, what it asks first, and
; what the master switch starts and stops, in a process whose menus, dialogs and
; captures are recorded doubles (fixtures/metrics/metrics_menu_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Metrics submenu: each row reaches its own command (metrics-menu)", ChildCases_Run.Bind("metrics_menu_body.ahk", 9))
