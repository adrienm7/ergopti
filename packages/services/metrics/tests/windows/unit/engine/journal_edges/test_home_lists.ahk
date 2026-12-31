; tests/unit/metrics/engine/journal_edges/test_home_lists.ahk

; ==============================================================================
; MODULE: Journal Home List Tests
; DESCRIPTION:
; A row queued during a test, by the test or by a timer of the driver, leaves with
; the journal home it was queued in: one that stayed kept a later test from exiting.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

_JHL_ListsAreGivenBack() {
	Names := ["_retry_snapshots", "_pending_entries", "buffer_events", "rich_chunks"]
	Before := Map()
	for Name in Names
		Before[Name] := Keystats.%Name%.Length
	JournalHome_Run((*) => _JHL_Queue(Names))
	Left := Map()
	for Name in Names {
		Left[Name] := Keystats.%Name%.Length
		Keystats.%Name%.Length := Before[Name]
	}
	for Name in Names
		AssertEqual(Before[Name], Left[Name], Name . " holds what it held")
}
_JHL_Queue(Names) {
	for Name in Names
		Keystats.%Name%.Push("queued")
}
Test("Journal home: what a test queues leaves with it (journal-home-lists)", _JHL_ListsAreGivenBack)
