; tests/unit/metrics/engine/privacy_edges/test_journal_edges.ahk

; ==============================================================================
; MODULE: Journal Edge Tests
; DESCRIPTION:
; The limits of what counts and stores typing. Each child body runs in a process
; of its own, over the real journal.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Journal edges: the limits of a row, of a file and of an exit (journal-edges-limits)",
	ChildCases_Run.Bind("journal\keystats_edges_body.ahk", 23))
Test("Journal edges: a journal without its neighbors still writes (journal-edges-alone)",
	ChildCases_Run.Bind("journal\keystats_alone_body.ahk", 2))
