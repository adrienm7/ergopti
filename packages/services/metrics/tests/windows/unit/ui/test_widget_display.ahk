; tests/unit/metrics/ui/test_widget_display.ahk

; ==============================================================================
; MODULE: Widget Process Tests
; DESCRIPTION:
; The files of the widget this process cannot load, or that would show a window or
; a tray icon, each in a process whose surroundings are recorded doubles
; (fixtures/metrics/widget/widget_*_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Widget display: samples, colors, show and hide (widget-display)", ChildCases_Run.Bind("widget\widget_display_body.ahk", 14))
Test("Widget display: what a tick paints and hides (widget-tick)", ChildCases_Run.Bind("widget\widget_tick_body.ahk", 9))
Test("Widget edit: size, place and the bar above it (widget-edit)", ChildCases_Run.Bind("widget\widget_edit_body.ahk", 10))
Test("Notification-area readout: choices, worker and frames (widget-readout)", ChildCases_Run.Bind("widget\widget_readout_body.ahk", 14))
Test("Widget entry file: every part is loaded and idle (widget-entry)", ChildCases_Run.Bind("widget\widget_init_body.ahk", 2))
