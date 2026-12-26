; tests/unit/metrics/engine/privacy_edges/test_filter_edges.ahk

; ==============================================================================
; MODULE: Privacy Filter Edge Tests
; DESCRIPTION:
; The limits of what is hidden from the statistics. The child body runs in a
; process of its own, over the real privacy filters.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Filter edges: the limits of what is hidden (filter-edges-limits)",
	ChildCases_Run.Bind("private\filters_edges_body.ahk", 5))
