; tests/unit/metrics/engine/journal/test_journal_owner.ahk

; ==============================================================================
; MODULE: Journal Owner Tests
; DESCRIPTION:
; The owner of the journal in a process of its own: the rows it admits, the entry
; points that write them, and its opening, closing and change of day.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../../../../support/metrics/child_cases.ahk

Test("Journal owner: a row is admitted, refused or kept for later (journal-owner-rows)",
	ChildCases_Run.Bind("journal\keystats_rows_body.ahk", 13))
Test("Journal owner: each entry point writes its row and its files (journal-owner-entries)",
	ChildCases_Run.Bind("journal\keystats_entries_body.ahk", 12))
Test("Journal owner: it opens, stops and changes day without losing a row (journal-owner-life)",
	ChildCases_Run.Bind("journal\keystats_life_body.ahk", 12))
Test("Journal owner: an expansion is written after the text before it, once (journal-owner-expansion)",
	ChildCases_Run.Bind("journal\hotstring_row_body.ahk", 9))
Test("Journal owner: an accepted suggestion is written only where it was typed (journal-owner-suggestion)",
	ChildCases_Run.Bind("journal\accepted_text_body.ahk", 7))
