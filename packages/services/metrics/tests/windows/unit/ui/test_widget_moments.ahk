; tests/unit/metrics/ui/test_widget_moments.ahk

; ==============================================================================
; MODULE: Widget Moments Tests
; DESCRIPTION:
; The edges of the live speed and of its colors, in a process of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Widget display: the edges of the speed and of its colors (widget-moments)",
	ChildCases_Run.Bind("widget\display_moments_body.ahk", 4))
