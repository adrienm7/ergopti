; tests/unit/metrics/engine/privacy_edges/test_journal_steps.ahk

; ==============================================================================
; MODULE: Journal Step Tests
; DESCRIPTION:
; What the journal asks its privacy filter, and what it does when something changes
; in the middle of one step. Each in its own process.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Journal steps: the filter is asked about what a row names, and nothing else (journal-steps-questions)",
	ChildCases_Run.Bind("journal\keystats_questions_body.ahk", 6))
Test("Journal steps: a file is replaced and a row numbered as they should (journal-steps)",
	ChildCases_Run.Bind("journal\keystats_steps_body.ahk", 14))
