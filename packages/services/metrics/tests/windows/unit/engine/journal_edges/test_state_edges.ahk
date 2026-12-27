; tests/unit/metrics/engine/journal_edges/test_state_edges.ahk

; ==============================================================================
; MODULE: Journal State Edge Tests
; DESCRIPTION:
; What state.json saves and gives back, what an unusable one leaves in place, and
; the ingestion pass whose steps a script of its own runs.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/refusal.ahk

Test("Journal ingestion: each step of a pass, and a file that fails between two (journal-state-edges)",
	ChildCases_Run.Bind("journal\ingest_steps_body.ahk", 15))

_KSE_Write(Text) {
	FileOpen(Keystats.state_json_path, "w", "UTF-8-RAW").Write(Text)
}

_KSE_RoundTrip(Home) {
	AssertFalse(KL_LoadState(), "no state yet")
	; A reader at work in this process walks the whole history here
	KLW.ctx := Map("editor.exe", Map("word", "secret"))
	Keystats.next_event_id := 42, Keystats.today_log_offset := 9, Keystats.today_log_date := "2030-01-02"
	AssertTrue(KL_SaveState())
	AssertFalse(InStr(FileRead(Keystats.state_json_path, "UTF-8"), "secret"), "nothing typed is written")
	Saved := KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))
	AssertFalse(Saved.Has("data_sql_receipt"), "an unknown receipt is not written")
	AssertFalse(Saved.Has("rollover_pending"))
	Keystats.next_event_id := 1, Keystats.today_log_offset := 0, Keystats.today_log_date := ""
	Keystats.data_sql_receipt := Map("volume", 1), Keystats.rollover_pending := "stale"
	AssertTrue(KL_LoadState())
	AssertEqual("42 9 2030-01-02", Keystats.next_event_id . " " . Keystats.today_log_offset . " " . Keystats.today_log_date)
	AssertEqual(0, Keystats.data_sql_receipt)
	AssertEqual(0, Keystats.rollover_pending)
	Receipt := Map("volume", 1, "index_high", 2, "index_low", 3, "end", 4)
	Keystats.data_sql_receipt := Receipt
	AssertTrue(KL_SaveState())
	Keystats.data_sql_receipt := 0
	AssertTrue(KL_LoadState())
	AssertEqual(KL_JsonEncode(Receipt), KL_JsonEncode(Keystats.data_sql_receipt))
	_KSE_Write('{"next_event_id":7}')
	AssertTrue(KL_LoadState(), "a state of a former version holds less")
	AssertEqual("7 9", Keystats.next_event_id . " " . Keystats.today_log_offset)
	; A former version kept the last characters typed in each application, in clear
	KLW.ctx := Map()
	_KSE_Write('{"next_event_id":7,"ngram_ctx":{"key_format":1,"contexts":{"editor.exe":{"prev_word":"secret"}}}}')
	AssertTrue(KL_LoadState())
	AssertTrue(KL_SaveState())
	AssertFalse(InStr(FileRead(Keystats.state_json_path, "UTF-8"), "secret"), "they leave with the first save")
}
Test("Journal state: what is saved comes back whole (journal-state-edges)", JournalHome_Run.Bind(_KSE_RoundTrip))

; A former version kept typed characters there; nothing may leave them on the disk.
global _KSE_OLD := '{"next_event_id":7,"today_log_offset":5,"later_field":[1,"x"],"ngram_ctx":{"contexts":{"editor.exe":{"prev_word":"secret"}}}}'
_KSE_Forgets(Home) {
	Path := Keystats.state_json_path, Left := Path . ".4294967295-3.tmp"
	AssertTrue(KL_ForgetTypedState(Path), "no file holds nothing")
	; The journal is closed: every other field stays as it is
	Keystats.initialized := false, _KSE_Write(_KSE_OLD), FileAppend(_KSE_OLD, Left)
	AssertTrue(KL_ForgetTypedState(Path))
	AssertEqual('{"later_field":[1,"x"],"next_event_id":7,"today_log_offset":5}', FileRead(Path, "UTF-8"))
	AssertEqual(0, FSExists(Left), "nor in an unfinished copy of it")
	AssertEqual(1, JournalHome_Logged(Home, "The characters an older version kept in the journal state are removed."))
	Before := FileGetTime(Path), FileSetTime("20250101", Path)
	AssertTrue(KL_ForgetTypedState(Path))
	AssertEqual("20250101000000", FileGetTime(Path), "a clean file is not written again")
	; What a power cut left is worth no more than no file, and may hold them too
	for Text in [SubStr(_KSE_OLD, 1, -3), "[1]", ""] {
		_KSE_Write(Text), JournalHome_ForgetLines(Home)
		AssertTrue(KL_ForgetTypedState(Path))
		AssertEqual(0, FSExists(Path), "a state that cannot be read is removed " . A_Index)
		AssertEqual(1, JournalHome_Logged(Home, "The journal state cannot be read and is removed: its positions are found again in the history."))
	}
	_KSE_Write(_KSE_OLD), Held := FileOpen(Path, "r-r")
	try AssertFalse(KL_ForgetTypedState(Path), "one that another program holds stays, and is said to")
	finally Held.Close()
	AssertEqual(1, FSExists(Path))
	; It is open: the positions reached since are kept
	Keystats.initialized := true, _KSE_Write(_KSE_OLD), Keystats.today_log_offset := 90
	AssertTrue(KL_ForgetTypedState(Path))
	State := KL_JsonDecode(FileRead(Path, "UTF-8"))
	AssertEqual("0 90", State.Has("ngram_ctx") . " " . State["today_log_offset"])
	; The deletion of the history
	_KSE_Write(_KSE_OLD)
	KLPF_ForgetPurged(Home.Root)
	AssertFalse(InStr(FileRead(Path, "UTF-8"), "secret"), "the deletion of the history removes them")
}
Test("Journal state: the characters an older version kept there are removed (journal-state-typed)", JournalHome_Run.Bind(_KSE_Forgets))

_KSE_Unusable(Home) {
	for Text in ["", "[1]", "3", "not json", "{}", '{"next_event_id":0}', '{"next_event_id":-1}', '{"next_event_id":"7"}',
		'{"next_event_id":1.5}', '{"next_event_id":7,"data_sql_receipt":0}', '{"next_event_id":7,"data_sql_receipt":{"volume":1}}',
		'{"next_event_id":7,"today_log_date":"2030-02-30"}'] {
		_KSE_Write(Text)
		AssertFalse(KL_LoadState(), Text)
		AssertEqual("100 0", Keystats.next_event_id . " " . Keystats.rollover_pending, Text)
	}
	; A change of day that cannot be read keeps the journal closed.
	for Text in ['{"next_event_id":7,"rollover_pending":0}',
		'{"next_event_id":7,"today_log_offset":0,"today_log_date":"2030-01-02","rollover_pending":{"version":1}}',
		'{"next_event_id":7,"today_log_date":"2030-01-02","rollover_pending":{"version":1,"date":"2030-01-03","snapshot":{"present":0}}}',
		'{"next_event_id":7,"today_log_offset":0,"rollover_pending":{"version":1,"date":"2030-01-03","snapshot":{"present":0}}}'] {
		Keystats.rollover_pending := 0
		_KSE_Write(Text)
		AssertFalse(KL_LoadState(), Text)
		AssertEqual(100, Keystats.next_event_id)
		AssertEqual(0, _KL_JournalEnter(), Text)
	}
	Keystats.rollover_pending := 0
	_KSE_Write('{"next_event_id":7,"today_log_offset":0,"today_log_date":"2030-01-02","rollover_pending":'
		. '{"version":1,"date":"2030-01-03","snapshot":{"present":0}}}')
	AssertTrue(KL_LoadState())
	AssertEqual("2030-01-03", Keystats.rollover_pending["date"])
}
Test("Journal state: an unusable state changes nothing (journal-state-edges)", JournalHome_Run.Bind(_KSE_Unusable))

_KSE_RefusedSave(Home) {
	AssertTrue(KL_SaveState())
	Before := FileRead(Keystats.state_json_path, "UTF-8")
	Keystats.rollover_pending := Map("version", 1), Keystats.next_event_id := 900
	AssertFalse(KL_SaveState())
	AssertEqual(Before, FileRead(Keystats.state_json_path, "UTF-8"))
	AssertEqual(1, JournalHome_Logged(Home, "invalid pending rollover receipt"))
}
Test("Journal state: an unusable proof is not saved (journal-state-edges)", JournalHome_Run.Bind(_KSE_RefusedSave))

_KSE_Reading(Home) {
	FileAppend('{"type":"a"}`n', Keystats.today_log_path, "UTF-8-RAW")
	Read := KL_ReadNewTodayLog()
	AssertEqual(1, Read["entries"].Length)
	Writer := KL_OpenTodayFh()
	Token := _KL_JournalOwnerFor().Acquire()
	try Busy := KL_ReadNewTodayLog()
	finally _KL_JournalOwnerFor().Release(Token)
	Writer.Close()
	Keystats.today_log_offset := 5
	for Refused in [Busy, KL_ReadNewTodayLog()] {
		AssertEqual("0 0 0", Refused["ok"] . " " . Refused["eof"] . " " . Refused["entries"].Length)
		AssertEqual(A_Index = 1 ? 0 : 5, Refused["offset"])
	}
	AssertFalse(IsObject(_KL_JournalOwnerFor()._Token), "the journal is given back")
	Keystats.next_event_id := 0x7FFFFFFFFFFFFFFE
	AssertEqual(0x7FFFFFFFFFFFFFFE, KL_AllocEventId())
	AssertRefused("ValueError", "capacity is exhausted", KL_AllocEventId)
	AssertEqual(0x7FFFFFFFFFFFFFFF, Keystats.next_event_id, "the last number is not given")
	for Count in [-1, 2, "1"]
		AssertRefused("ValueError", "entry count", _KL_IngestRequeueUnwritten.Bind([1], Count))
}
Test("Journal state: a journal that cannot be read consumes nothing (journal-state-edges)",
	JournalHome_Run.Bind(_KSE_Reading))
