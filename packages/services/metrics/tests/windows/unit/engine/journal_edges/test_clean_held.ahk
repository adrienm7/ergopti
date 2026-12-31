; tests/unit/metrics/engine/journal_edges/test_clean_held.ahk

; ==============================================================================
; MODULE: Held File While Off Tests
; DESCRIPTION:
; With the metrics off, the start looks for a purge that was not finished. A file
; another program holds then stops neither the start nor, later, the purge.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Clean while off: a held file stops neither the start nor the purge (clean-held)",
	ChildCases_Run.Bind("journal\clean_held_body.ahk", 3))
