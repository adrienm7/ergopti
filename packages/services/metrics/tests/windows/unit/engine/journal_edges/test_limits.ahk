; tests/unit/metrics/engine/journal_edges/test_limits.ahk

; ==============================================================================
; MODULE: Journal Limit Tests
; DESCRIPTION:
; What the limits of the journal mean to the user, and what a purge leaves of the
; rows set aside when it has nothing to remove or may not remove them.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/refusal.ahk

Test("Journal limits: how often, how much and how far back it reads (journal-limits)",
	ChildCases_Run.Bind("journal\limits_body.ahk", 7))

_KLIM_Row(Day) => '{"type":"typing","timestamp":"2026-01-' . Day . ' 11:00:00.000"}'

_KLIM_SetAside(Home) {
	Path := Keystats.today_log_path, File := Path . ".sealed"
	Asked := KL_LedgerPurge_Instant("2026-01-02 10:00:00.000", "2026-01-02 11:00:00.000")
	KL_SetAside_Purge(Path, "an instant nobody can read")
	AssertEqual("", FileExist(File), "without a row set aside, a purge asks nothing more")
	FileAppend(_KLIM_Row("03"), File, "UTF-8-RAW")
	KL_SetAside_Purge(Path, Asked)
	AssertEqual(_KLIM_Row("03"), FileRead(File, "UTF-8"), "a file with nothing to remove is not written again")
	FileDelete(File), FileAppend(_KLIM_Row("01"), File, "UTF-8-RAW")
	Held := FileOpen(File, "r-d")
	try AssertRefused("Error", "The sealed rows set aside cannot be removed.", KL_SetAside_Purge.Bind(Path, Asked))
	finally Held.Close()
	KL_SetAside_Purge(Path, Asked)
	AssertEqual("", FileExist(File), "they go once the file is free")
}
Test("Rows set aside: a purge says when it cannot remove them (journal-limits)", JournalHome_Run.Bind(_KLIM_SetAside))
