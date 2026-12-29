; tests/unit/metrics/ui/test_widget_steps.ahk

; ==============================================================================
; MODULE: Widget Step Tests
; DESCRIPTION:
; The typing speed widget in processes where nothing was read before: its colors,
; its first reading of the shared values, and each write of a click.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Widget steps: a category's own color comes first, its file otherwise (widget-steps)",
	ChildCases_Run.Bind("widget\category_color_body.ahk", 3))
Test("Widget steps: what is read at the start and written on a click (widget-steps)",
	ChildCases_Run.Bind("widget\config_steps_body.ahk", 12))
Test("Widget steps: the readout counts what Explorer refused since the last time (widget-steps)",
	ChildCases_Run.Bind("widget\readout_steps_body.ahk", 2))
Test("Widget steps: a surface is wired, drawn alone, and says once that it cannot be shown (widget-steps)",
	ChildCases_Run.Bind("widget\surface_steps_body.ahk", 12))
Test("Widget steps: a change in the middle of a step leaves the newer owner in place (widget-steps)",
	ChildCases_Run.Bind("widget\display_steps_body.ahk", 8))
Test("Widget steps: a refused call of the drawing library gives back what was given (widget-steps)",
	ChildCases_Run.Bind("widget\gdiplus_steps_body.ahk", 5))
