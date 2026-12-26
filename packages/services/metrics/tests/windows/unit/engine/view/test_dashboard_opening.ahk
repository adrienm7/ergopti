; tests/unit/metrics/engine/view/test_dashboard_opening.ahk

; ==============================================================================
; MODULE: Dashboard Opening Tests
; DESCRIPTION:
; Opening a dashboard shows a window and starts a browser, so both ways of doing
; it, in the driver's own window or in a browser of its own, are followed in a
; child process whose window, browser and processes are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Dashboard opening: the window is placed, wired and unwound step by step (opening-window)", ChildCases_Run.Bind("dashboard_open_body.ahk", 8))
Test("Dashboard opening: without WebView2 the page opens in a browser of its own (opening-browser)", ChildCases_Run.Bind("dashboard_edge_body.ahk", 10))
