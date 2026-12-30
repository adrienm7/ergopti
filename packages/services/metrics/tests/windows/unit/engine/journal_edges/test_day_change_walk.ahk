; tests/unit/metrics/engine/journal_edges/test_day_change_walk.ahk

; ==============================================================================
; MODULE: Change of Day Walking Context Tests
; DESCRIPTION:
; A finished change of day starts the new day without the words and the counts the
; walker held of the last one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

_KDW_StartsAfresh(Home) {
	Keystats.today_log_date := "2030-01-01"
	Keystats._pending_entries := [JournalHome_Entry(10)]
	KLW_ResetBatch()
	KLW.ctx := Map("fixture.exe", Map("word", "yesterd"))
	KLW.batch["app_day"]["fixture.exe"] := Map("chars", 7)
	Result := KL_DayRollover()
	AssertEqual("1 rotated", Result["ok"] . " " . Result["reason"])
	AssertEqual("0 0", KLW.ctx.Count . " " . KLW.batch["app_day"].Count, "no word and no count goes on into the new day")
}
Test("Change of day: the new day continues no word of the last one (day-change-walk)",
	JournalHome_Run.Bind(_KDW_StartsAfresh))
