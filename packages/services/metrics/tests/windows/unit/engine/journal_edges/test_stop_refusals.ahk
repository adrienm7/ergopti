; tests/unit/metrics/engine/journal_edges/test_stop_refusals.ahk

; ==============================================================================
; MODULE: Refused Stop Tests
; DESCRIPTION:
; A stop that would lose or tear a row is refused before anything is closed. The real
; journal owner runs in a process of its own, since the suite holds doubles of it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Refused stops: the journal stays open while a row is not whole (stop-refusals)",
	ChildCases_Run.Bind("journal\stop_refusals_body.ahk", 3))
