; tests/unit/metrics/engine/journal_edges/test_day_change_edges.ahk

; ==============================================================================
; MODULE: Change of Day Edge Tests
; DESCRIPTION:
; Each answer of the change of day, the proof it saves before it deletes the
; consumed journal, and what it leaves when a step is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/refusal.ahk

_KDE_Receipt(Size := 7) {
	return Map("version", 1, "date", "2030-01-02", "snapshot", Map("present", 1, "volume", 1, "index_high", 2,
		"index_low", 3, "write_high", 4, "write_low", 5, "size", Size))
}

_KDE_ReceiptRules() {
	AssertTrue(_KL_RolloverReceiptValid(_KDE_Receipt(), 7))
	AssertFalse(_KL_RolloverReceiptValid(_KDE_Receipt(), 8), "it proves one length only")
	AssertFalse(_KL_RolloverReceiptValid(_KDE_Receipt("7"), 7))
	AssertFalse(_KL_RolloverReceiptValid(_KDE_Receipt("7"), "7"))
	AssertFalse(_KL_RolloverReceiptValid(_KDE_Receipt(-1), -1))
	AssertFalse(_KL_RolloverReceiptValid(0, 7))
	for Name, Wrong in Map("version", [0, 2, "1", ""], "date", ["", "2030-13-01", 20300102], "snapshot", [0, ""]) {
		Lacking := _KDE_Receipt(), Lacking.Delete(Name)
		AssertFalse(_KL_RolloverReceiptValid(Lacking, 7), Name . " missing")
		for Value in Wrong {
			Receipt := _KDE_Receipt(), Receipt[Name] := Value
			AssertFalse(_KL_RolloverReceiptValid(Receipt, 7), Name . " " . Value)
		}
	}
	for Name in ["volume", "index_high", "index_low", "write_high", "write_low", "size", "present"] {
		Lacking := _KDE_Receipt(), Lacking["snapshot"].Delete(Name)
		AssertFalse(_KL_RolloverReceiptValid(Lacking, 7), Name . " missing")
	}
	for Value in [-1, "1", 0x100000000] {
		Receipt := _KDE_Receipt(), Receipt["snapshot"]["write_low"] := Value
		AssertFalse(_KL_RolloverReceiptValid(Receipt, 7), "write_low " . Value)
	}
	for Value in [0, 0xFFFFFFFF] {
		Receipt := _KDE_Receipt(), Receipt["snapshot"]["write_low"] := Value
		AssertTrue(_KL_RolloverReceiptValid(Receipt, 7), "write_low " . Value)
	}
	for Value in [2, -1, "1", ""] {
		Receipt := _KDE_Receipt(), Receipt["snapshot"]["present"] := Value
		AssertFalse(_KL_RolloverReceiptValid(Receipt, 7), "present " . Value)
	}
	None := Map("version", 1, "date", "2030-01-02", "snapshot", Map("present", 0))
	AssertTrue(_KL_RolloverReceiptValid(None, 0))
	for Offset in [1, "0", -1]
		AssertFalse(_KL_RolloverReceiptValid(None, Offset), "no file, offset " . Offset)
	None["snapshot"]["present"] := "0"
	AssertFalse(_KL_RolloverReceiptValid(None, 0))
}
Test("Change of day: the proof of a consumed journal is whole or worthless (day-change-edges)", _KDE_ReceiptRules)

_KDE_Dates() {
	for Date in ["2030-01-02", "2028-02-29"]
		AssertTrue(_KL_JournalDateValid(Date), Date)
	for Date in ["2030-02-29", "2030-1-02", "2030-01-02 ", "x2030-01-02", "20300102", 20300102, 0, Map()]
		AssertFalse(_KL_JournalDateValid(Date, true), "refused " . Type(Date) . " " . A_Index)
	AssertFalse(_KL_JournalDateValid(""))
	AssertTrue(_KL_JournalDateValid("", true))
}
Test("Change of day: only a real calendar day names a journal (day-change-edges)", _KDE_Dates)

_KDE_Answers(Home) {
	Answer := (Result) => Result["ok"] . " " . Result["reason"]
	Keystats.initialized := false
	AssertEqual("0 not_initialized", Answer(KL_DayRollover()))
	Keystats.initialized := true, Keystats.rollover_in_progress := true
	AssertEqual("0 already_running", Answer(KL_DayRollover()))
	Keystats.rollover_in_progress := false
	Suspend(true)
	try {
		AssertEqual("0 suspended", Answer(KL_DayRollover()))
		Keystats._shutting_down := true
		AssertEqual("1 already_current", Answer(KL_DayRollover()), "a paused driver that quits still changes day")
	} finally {
		Suspend(false)
		Keystats._shutting_down := false
	}
	Token := _KL_JournalOwnerFor().Acquire()
	try {
		Result := KL_DayRollover()
		AssertEqual("0 journal_unavailable", Answer(Result))
		AssertEqual(0, Result["eof"])
	} finally _KL_JournalOwnerFor().Release(Token)
	Keystats.today_log_date := ""
	DirCreate(Keystats.state_json_path)
	AssertEqual("0 state_failed", Answer(KL_DayRollover()))
	DirDelete(Keystats.state_json_path)
	Keystats.today_log_date := ""
	AssertEqual("1 initialised", Answer(KL_DayRollover()))
	AssertEqual(KL_Today(), Keystats.today_log_date)
	AssertEqual(KL_Today(), KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))["today_log_date"])
	AssertFalse(Keystats.rollover_in_progress)
}
Test("Change of day: each refusal has its own reason (day-change-edges)", JournalHome_Run.Bind(_KDE_Answers))

; What can change while the journal is being admitted is asked again afterwards.
_KDE_ChangedMeanwhile(Home) {
	for Reason, Change in Map("not_initialized", (*) => Keystats.initialized := false,
		"already_running", (*) => Keystats.rollover_in_progress := true, "suspended", (*) => Suspend(true)) {
		for Ask in Reason = "already_running" ? [KL_DayRollover] : [KL_DayRollover, KL_IngestOnce] {
			Owner := _KL_JournalOwnerFor(), Token := Owner.Acquire(), Repairs := [0]
			AssertFalse(Owner.Rollback(Token, {}, 0, _KDE_RepairOnRetry.Bind(Repairs, Change)))
			Owner.Release(Token)
			try {
				Result := Ask.Call()
				AssertEqual("0 0 " . Reason, Result["ok"] . " " . Result.Get("eof", 0) . " " . Result["reason"], Ask.Name)
				AssertEqual(Ask == KL_IngestOnce, Result.Has("eof"))
			} finally {
				Suspend(false)
				Keystats.initialized := true, Keystats.rollover_in_progress := false
			}
			AssertEqual(2, Repairs[1])
			AssertFalse(IsObject(Owner._Token), "the journal is given back")
		}
	}
	AssertFalse(FileExist(Keystats.today_log_path) || FileExist(Keystats.data_sql_path))
}
_KDE_RepairOnRetry(Repairs, Change, *) {
	Repairs[1] += 1
	if Repairs[1] = 1
		return false
	Change.Call()
	return true
}
Test("Change of day: a pause during the admission stops the work (day-change-edges)",
	JournalHome_Run.Bind(_KDE_ChangedMeanwhile))

_KDE_FailingSteps(Home) {
	Answer := () => (Result := KL_DayRollover(), Result["ok"] . " " . Result["reason"])
	Keystats.today_log_date := "2030-01-01"
	Keystats._pending_entries := [JournalHome_Entry(10)]
	DirCreate(Keystats.data_sql_path)
	AssertEqual("0 sql_failed", Answer(), "the reason of the last drain")
	DirDelete(Keystats.data_sql_path)
	AssertTrue(KL_IngestOnce(true, true)["ok"])
	AssertEqual("2030-01-01", Keystats.today_log_date, "a drain asked by the change of day does not change it")
	Lock := FileOpen(Keystats.data_sql_path, "r-w")
	AssertEqual("0 marker_failed", Answer())
	Lock.Close()
	AssertEqual(1, JournalHome_Logged(Home, "Cannot write day rollover marker"))
	Lock := FileOpen(Keystats.today_log_path, "r-d")
	AssertEqual("0 rollover_pending", Answer())
	Lock.Close()
	AssertTrue(_KL_RolloverPending() is Map)
	AssertEqual("2030-01-01", Keystats.today_log_date, "the day is not changed before its journal is gone")
	AssertEqual(1, JournalHome_Logged(Home, "changed before deletion"))
	KL_CloseTodayFh()
	AssertEqual("1 already_current", Answer(), "asking for the journal finished the change of day")
	AssertFalse(FileExist(Keystats.today_log_path))
	Ledger := FileRead(Keystats.data_sql_path, "UTF-8")
	AssertContains(Ledger, "`n-- === day rollover 2030-01-01 -> " . KL_Today() . " ===`n")
	AssertEqual(FileGetSize(Keystats.data_sql_path), Keystats.data_sql_receipt["end"], "the receipt covers the marker")
	Keystats.today_log_date := "2030-01-01"
	AssertEqual("1 rotated", Answer())
	AssertFalse(Keystats.rollover_in_progress)
}
Test("Change of day: a refused step is named and finished later (day-change-edges)",
	JournalHome_Run.Bind(_KDE_FailingSteps))

_KDE_Prepare(Home) {
	Path := Keystats.today_log_path
	Owner := _KL_JournalOwnerFor()
	AssertRefused("Error", "current ownership token", () => _KL_RolloverPrepare({}, "2030-01-02"))
	AssertRefused("Error", "current ownership token", () => _KL_RolloverResume({}))
	Token := Owner.Acquire()
	try {
		AssertTrue(_KL_RolloverResume(Token), "nothing left half done")
		Keystats.today_log_offset := 3
		AssertFalse(_KL_RolloverPrepare(Token, "2030-01-02"), "a journal that is gone was not consumed to byte 3")
		FileAppend("{}`n{}`n", Path, "UTF-8-RAW")
		AssertFalse(_KL_RolloverPrepare(Token, "2030-01-02"), "half a journal is not a consumed one")
		AssertEqual(1, JournalHome_Logged(Home, "does not match rollover journal"))
		AssertEqual(0, Keystats.rollover_pending)
		Keystats.today_log_offset := 6
		DirCreate(Keystats.state_json_path)
		AssertFalse(_KL_RolloverPrepare(Token, "2030-01-02"))
		AssertEqual(0, Keystats.rollover_pending, "a proof that is not saved is none")
		DirDelete(Keystats.state_json_path)
		AssertTrue(_KL_RolloverPrepare(Token, "2030-01-02"))
		AssertFalse(_KL_RolloverPrepare(Token, "2030-01-03"), "one change of day at a time")
		AssertEqual("2030-01-02", Keystats.rollover_pending["date"])
		FileOpen(Path, "a-rwd").Close()
		AssertEqual(0, Keystats.today_log_offset - 6)
		Keystats.today_log_offset := 5
		AssertFalse(_KL_RolloverResume(Token))
		AssertEqual(1, JournalHome_Logged(Home, "Invalid pending rollover receipt"))
		Keystats.today_log_offset := 6
		FileAppend("{}`n", Path, "UTF-8-RAW")
		AssertFalse(_KL_RolloverResume(Token))
		AssertEqual(1, JournalHome_Logged(Home, "journal identity changed"))
		AssertEqual(9, FileGetSize(Path), "a journal that grew is not deleted")
		FileDelete(Path)
		Context := KLW.ctx := Map("word", 1), Batch := KLW.batch
		Day := Keystats.today_log_date
		DirMove(Home.Root, Home.Root . "-away", "R")
		try AssertFalse(_KL_RolloverResume(Token))
		finally DirMove(Home.Root . "-away", Home.Root, "R")
		AssertTrue(KLW.ctx == Context && KLW.batch == Batch, "a day that is not saved is not begun")
		AssertEqual(Day . " 6", Keystats.today_log_date . " " . Keystats.today_log_offset)
		AssertTrue(_KL_RolloverResume(Token))
		AssertEqual("2030-01-02 0", Keystats.today_log_date . " " . Keystats.today_log_offset)
	} finally Owner.Release(Token)
}
Test("Change of day: nothing is deleted without its saved proof (day-change-edges)",
	JournalHome_Run.Bind(_KDE_Prepare))

; No journal existed when the day ended: one that appeared since is somebody's rows.
_KDE_AppearedSince(Home) {
	Token := _KL_JournalOwnerFor().Acquire()
	try {
		AssertTrue(_KL_RolloverPrepare(Token, "2030-01-02"))
		FileAppend("", Keystats.today_log_path)
		AssertFalse(_KL_RolloverResume(Token))
		AssertTrue(FileExist(Keystats.today_log_path))
		AssertEqual(1, JournalHome_Logged(Home, "appeared after its day ended"))
		FileDelete(Keystats.today_log_path)
		AssertTrue(_KL_RolloverResume(Token))
	} finally _KL_JournalOwnerFor().Release(Token)
}
Test("Change of day: a journal that appeared since is kept (day-change-edges)",
	JournalHome_Run.Bind(_KDE_AppearedSince))
