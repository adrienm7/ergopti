; tests/unit/metrics/engine/privacy_edges/test_transfer_edges.ahk

; ==============================================================================
; MODULE: Transfer and Copy Edge Tests
; DESCRIPTION:
; Whose an old temporary file is to the very tick, what the copy is owed after a purge
; and when the user hears of it, and the same with the metrics off, each in a process
; of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Transfer edges: a file is left by its owner to the very tick (transfer-edges)",
	ChildCases_Run.Bind("transfer/adapters_body.ahk", 5))
Test("Transfer edges: what a purge owes to the copy is said once and remembered (transfer-edges)",
	ChildCases_Run.Bind("transfer/copy_refresh_body.ahk", 10))
Test("Transfer edges: with the metrics off the copy opens what it needs (transfer-edges)",
	ChildCases_Run.Bind("transfer/copy_off_body.ahk", 4))
