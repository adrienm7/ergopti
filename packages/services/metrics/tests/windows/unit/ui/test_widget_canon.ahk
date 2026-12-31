; tests/unit/metrics/ui/test_widget_canon.ahk

; ==============================================================================
; MODULE: Widget Canon Tests
; DESCRIPTION:
; What the widget holds before the shared canon is read, and what it does without a
; color or a surface, in a process of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Widget display: before the canon, and without a color or a surface (widget-canon)",
	ChildCases_Run.Bind("widget\display_canon_body.ahk", 4))
