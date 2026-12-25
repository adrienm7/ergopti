; tests/fixtures/metrics/journal/ingest_steps_body.ahk

; ==============================================================================
; MODULE: Ingestion Step Cases
; DESCRIPTION:
; The real ingestion pass over a journal of its own: what it tells the dashboards,
; the batch it writes, and what a journal file that fails between two steps leaves.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

Typed(Id) {
	return Map("type", "shortcut", "_event_id", Id, "timestamp", KL_NowTimestamp(), "app", "editor.exe", "key", "Ctrl+C")
}

Pass(Id := 10) {
	Keystats._pending_entries := [Typed(Id)]
	return KL_IngestOnce(true)
}

Answered(Result) => Result["ok"] . Result["eof"] . " " . Result.Get("reason", "none")





; ==========================
; ==========================
; ======= 1/ Notices =======
; ==========================
; ==========================

; Before anyone said that a driver follows, this one stores its own events.
Case_NobodyFollows() {
	KL_SaveState()
	Same(false, KL_NextDriverIngests())
	KL_LetNextDriverIngest(true)
	Same(true, KL_NextDriverIngests())
	KL_LetNextDriverIngest(false)
}

Case_TellsTheDashboards() {
	Before := A_TickCount
	Same("11 none", Answered(Pass()))
	Same("notify, warm", Calls(), "nothing typed since the start")
	Same(true, Keystats._journal_handoff_tick >= Before)
	KLHook.last_tick := A_TickCount - KeystatsConst.INGEST_LIVE_PUSH_IDLE_MS
	Pass(11)
	Same("notify, warm", Calls(), "a pause of the limit is enough")
	KLHook.last_tick := A_TickCount
	Pass(12)
	Same("committed, warm", Calls(), "a dashboard is not rebuilt while the user types")
	Keystats._pending_entries := []
	Same("11 none", Answered(KL_IngestOnce(true)))
	Same("", Calls(), "a pass that stored nothing tells nothing")
}

Case_WarmUpRefused() {
	Child.answers["warm"] := (*) => Called("no such timer").Fail()
	Same("11 none", Answered(Pass()), "what is stored stays stored")
	Same(1, Logged("error Keystats Metrics sidecar warm-up could not be re-armed"))
}

; A pass writes files: a keystroke is answered meanwhile.
Case_LeavesTheKeyboardFree() {
	Held := ""
	Critical("Off")
	Child.answers["warm"] := Child.answers["notify"] := (*) => (Held .= A_IsCritical . " ", 1)
	Child.step := (Label, *) => Held .= A_IsCritical . " "
	Same("11 none", Answered(Pass()))
	Child.step := (*) => 0
	Same(true, InStr(Held, "0 0") > 0, Held)
	Same("", Trim(StrReplace(Held, "0 ")), Held)
}

Case_WritesOneBatch() {
	Keystats._pending_entries := [Typed(10), Typed(11)]
	Same("11 none", Answered(KL_IngestOnce(true)))
	End := FileGetSize(Keystats.today_log_path)
	Lines := StrSplit(FileRead(Keystats.data_sql_path, "UTF-8"), "`n")
	Same("", Lines[1])
	Same(1, RegExMatch(Lines[2], "^-- === ingest batch [\d: .-]+ \(offset 0 -> " . End . ", 2 entry\(ies\)\) ===$"), Lines[2])
	Same("BEGIN TRANSACTION;", Lines[3])
	Same(2, InStr(Lines[4], "INSERT") = 1 ? InStr(Lines[5], "INSERT") + 1 : 0)
	Same("COMMIT;|", Lines[6] . "|" . Lines[7])
	Same(End, Keystats.today_log_offset)
	Same(Lines.Length, 7)
}





; =========================
; =========================
; ======= 2/ Fences =======
; =========================
; =========================

Case_WaitsForTheRewrite() {
	KLMigration.active := true
	Same("00 migrating", Answered(Pass()))
	Same("1 0", Keystats._pending_entries.Length . " " . (FileExist(Keystats.today_log_path) != ""))
	Keystats._shutting_down := true
	Same("11 none", Answered(KL_IngestOnce(true)), "there is no later pass once the driver quits")
	Keystats._shutting_down := false, KLMigration.active := false
	; The rewrite can start while the journal is being admitted.
	Owner := _KL_JournalOwnerFor(), Token := Owner.Acquire(), Repairs := 0
	Starts := (*) => (Repairs += 1) > 1 && (KLMigration.active := true)
	Same(false, Owner.Rollback(Token, {}, 0, Starts))
	Owner.Release(Token)
	Same("00 migrating", Answered(Pass()))
	KLMigration.active := false
	Same("11 none", Answered(KL_IngestOnce(true)))
}

; A timer that must not work leaves the disk alone, a file waiting for its repair too.
Case_RefusedBeforeAnyRepair() {
	Owner := _KL_JournalOwnerFor(), Token := Owner.Acquire(), Repairs := 0
	Same(false, Owner.Rollback(Token, {}, 0, (*) => (Repairs += 1) > 1))
	Owner.Release(Token)
	for Ask in [KL_IngestOnce, KL_DayRollover] {
		Keystats.initialized := false
		Same("not_initialized", Ask.Call()["reason"])
		Keystats.initialized := true
		Suspend(true)
		try Same("suspended", Ask.Call()["reason"])
		finally Suspend(false)
	}
	Keystats.rollover_in_progress := true
	Same("already_running", KL_DayRollover()["reason"])
	Keystats.rollover_in_progress := false
	KLMigration.active := true
	Same("migrating", KL_IngestOnce()["reason"])
	KLMigration.active := false
	Same(1, Repairs)
	Same("11 none", Answered(Pass()))
	Same(2, Repairs)
}

; What the typing pass wrote to today.log is stored by the next pass that has time.
Case_StoresWhatWaited() {
	Same("11 none", Answered(Pass()))
	Stored := FileGetSize(Keystats.data_sql_path)
	KLHook.last_tick := A_TickCount, Keystats._journal_handoff_tick := 0
	Keystats._pending_entries := [Typed(11)]
	Same("10 typing", Answered(KL_IngestOnce()))
	KLHook.last_tick := 0
	Same("11 none", Answered(KL_IngestOnce()))
	Same(true, FileGetSize(Keystats.data_sql_path) > Stored)
	Same("11 already_current", Answered(KL_IngestOnce()))
	; A pass that found nothing but blank lines reached the end as well
	KL_CloseTodayFh()
	FileAppend("`n", Keystats.today_log_path, "UTF-8-RAW")
	Keystats._ingest_drained_mark := ""
	Same("11 none", Answered(KL_IngestOnce()))
	Keystats._today_fh := KL_OpenTodayFh()
	Same("11 already_current", Answered(KL_IngestOnce()))
}

Case_OtherDay() {
	Pass()
	Keystats.today_log_date := ""
	Same("11 none", Answered(Pass(11)))
	Same(KL_Today(), Keystats.today_log_date, "a journal without a day takes today's")
	Keystats.today_log_date := "2030-01-01"
	Same("rotated", KL_IngestOnce(true)["reason"], "a pass that meets midnight changes the day first")
	Same(KL_Today() . " 0", Keystats.today_log_date . " " . Keystats.today_log_offset)
}





; ==============================
; ==============================
; ======= 3/ Failed file =======
; ==============================
; ==============================

; The day's writer, whose handle is lost on the uses a case names; Coding other than
; UTF-8 makes it refuse every line.
class FailingWriter {
	__New(LostOn, Coding := "UTF-8") {
		this.File := FileOpen(Keystats.today_log_path, "a", "UTF-8-RAW")
		this.LostOn := LostOn, this.Encoding := Coding, this.Uses := 0
	}
	Handle {
		get {
			this.Uses += 1
			return InStr("," . this.LostOn . ",", "," . this.Uses . ",") ? 0 : this.File.Handle
		}
	}
	Pos => this.File.Length
	Close() {
		this.File.Close()
	}
}

; One pass over a journal that already holds a stored row, its file being this writer.
WithWriter(LostOn, Coding?) {
	Pass()
	Before := FileGetSize(Keystats.today_log_path)
	Ledger := FileGetSize(Keystats.data_sql_path)
	KL_CloseTodayFh()
	Keystats._today_fh := FailingWriter(LostOn, Coding?), Keystats._today_fh_date := KL_Today()
	Waiting := Typed(20)
	Keystats._pending_entries := [Waiting]
	Child.logs := []
	Answer := Answered(KL_IngestOnce(true))
	Same(Ledger, FileGetSize(Keystats.data_sql_path), "nothing is stored")
	Same(Before, Keystats.today_log_offset)
	Same(1, Keystats._pending_entries.Length)
	Same(true, Keystats._pending_entries[1] == Waiting, "the event waits in memory")
	return Answer . " " . (FileGetSize(Keystats.today_log_path) - Before)
}

; Uses of the handle: the flush before reading (1), the row (2), its flush (3), then
; the cut (4) and its flush (5).
Case_UnreadableWriter() {
	Same("00 read_failed 0", WithWriter("1"))
}

Case_RefusedRow() {
	Same("00 today_log_append_failed 0", WithWriter("2"))
	Same(1, Logged("Cannot append pending keystats event to today.log: today.log append was incomplete."))
}

Case_RefusedRowLogged() {
	Same("00 today_log_append_failed 0", WithWriter("", "UTF-16"))
	Same(1, Logged("Journal append failed; batch retained (rollback=1, queued_lines=1)."))
}

Case_RefusedRowUncut() {
	Same("00 journal_repair_pending 0", WithWriter("2,3"))
	Same(1, Logged("Journal append failed; batch retained (rollback=0, queued_lines=1)."))
	Same(true, _KL_JournalOwnerFor().HasDebt())
	Same("11 none", Answered(KL_IngestOnce(true)), "the next pass repairs the file, then stores the event")
}

Case_RefusedFlush() {
	Same("00 today_log_flush_failed 0", WithWriter("3"))
	Same(1, Logged("Cannot durably flush today.log; batch retained in RAM (rollback=1)."))
	Same("11 none", Answered(KL_IngestOnce(true)))
	Text := FileRead(Keystats.today_log_path, "UTF-8")
	Same(2, StrSplit(RTrim(Text, "`n"), "`n").Length, "the event is written once")
}

Case_RefusedFlushUncut() {
	Same("00 journal_repair_pending", SubStr(WithWriter("3,4"), 1, 25))
	Same(1, Logged("batch retained in RAM (rollback=0)."))
	Same("11 none", Answered(KL_IngestOnce(true)))
}

Child_Main([Case_NobodyFollows, Case_TellsTheDashboards, Case_WarmUpRefused, Case_WritesOneBatch,
	Case_LeavesTheKeyboardFree, Case_WaitsForTheRewrite, Case_RefusedBeforeAnyRepair, Case_StoresWhatWaited, Case_OtherDay,
	Case_UnreadableWriter, Case_RefusedRow, Case_RefusedRowLogged, Case_RefusedRowUncut, Case_RefusedFlush,
	Case_RefusedFlushUncut])
ExitApp(0)
