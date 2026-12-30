; tests/unit/metrics/ui/test_widget_hidden_tick.ahk

; ==============================================================================
; MODULE: Widget Hidden Meanwhile Tests
; DESCRIPTION:
; The speed widget the user hides while a display tick runs, in a process of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Widget display: hidden in the middle of a tick, it stays hidden (widget-hidden-tick)",
	ChildCases_Run.Bind("widget\display_hidden_body.ahk", 3))
