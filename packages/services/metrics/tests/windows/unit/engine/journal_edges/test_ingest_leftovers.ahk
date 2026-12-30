; tests/unit/metrics/engine/journal_edges/test_ingest_leftovers.ahk

; ==============================================================================
; MODULE: Ingestion Leftover Tests
; DESCRIPTION:
; What stays behind when nothing else is left to do: a copy of typed characters that
; another program holds is said to be there, and a journal line that gives no row is
; passed once, without a word in the history.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; A former version kept typed characters in the state and in an unfinished copy of it.
; Whatever becomes of the state, the caller must learn that the copy is still there.
_KIL_HeldCopy(Open, StateText, Home) {
	Keystats.initialized := Open
	Path := Keystats.state_json_path, Left := Path . ".4294967295-3.tmp"
	FileAppend(StateText, Path, "UTF-8-RAW"), FileAppend("secret", Left, "UTF-8-RAW")
	Held := FileOpen(Left, "r-d")
	try AssertFalse(KL_ForgetTypedState(Path), "the held copy still holds what was typed")
	finally Held.Close()
	AssertEqual(1, FSExists(Left))
	AssertFalse(FSExists(Path) && InStr(FileRead(Path, "UTF-8"), "secret"), "the state itself is clean")
	AssertTrue(KL_ForgetTypedState(Path), "once it is free, the copy leaves too")
	AssertEqual(0, FSExists(Left))
}
Test("Ingestion leftovers: a held copy is told while the journal is open (ingest-leftovers)",
	JournalHome_Run.Bind(_KIL_HeldCopy.Bind(true, '{"next_event_id":7,"ngram_ctx":{"contexts":{"editor.exe":{"prev_word":"secret"}}}}')))
Test("Ingestion leftovers: a held copy is told when a closed journal has no readable state (ingest-leftovers)",
	JournalHome_Run.Bind(_KIL_HeldCopy.Bind(false, '{"ngram_ctx":"secret')))

_KIL_NoRow(Home) {
	FileAppend('{"type":"unheard_of","_event_id":3,"timestamp":"' . KL_NowTimestamp() . '"}`n',
		Keystats.today_log_path, "UTF-8-RAW")
	AssertTrue(KL_IngestOnce(true)["ok"])
	AssertEqual(FileGetSize(Keystats.today_log_path), Keystats.today_log_offset)
	AssertFalse(FileExist(Keystats.data_sql_path), "no empty batch is added to the history")
	AssertEqual("already_current", KL_IngestOnce().Get("reason", "read again"), "the line is not read again")
}
Test("Ingestion leftovers: a line that gives no row is passed once (ingest-leftovers)",
	JournalHome_Run.Bind(_KIL_NoRow))
