; tests/fixtures/metrics/journal/purge_steps_body.ahk

; ==============================================================================
; MODULE: History File Purge Step Cases
; DESCRIPTION:
; What the cleaning of the history file does, in its order, and what it says when
; one of its steps fails: the disk, the journal and the timers are doubles here,
; so that each of them can refuse.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../core/text/engine/json.ahk
#Include ../../../../metrics/engine/json.ahk
#Include ../../../../metrics/engine/local_time.ahk
#Include ../../../../metrics/engine/privacy/text_migration_sql.ahk
#Include ../../../../metrics/engine/privacy/ledger_purge.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

global KL_MIG_INSERT_PREFIX := "INSERT OR IGNORE INTO ", KL_MIG_READ_CHUNK_CHARS := 65536, KL_MIG_BOOT_DELAY_MS := 3000
global KL_MIG_STAGING_SUFFIX := ".migrating", KL_MIG_CHECKPOINT_SUFFIX := ".migrating.state"
global HISTORY := "C:\store\data.sql", RETRY := 60000
global ASKED := "2026-01-02 10:00:00.000|2026-01-02 12:00:00.000", LATER := "2026-01-03 10:00:00.000|2026-01-03 12:00:00.000"

class Keystats {
	static metrics_dir := "C:\store\", data_sql_path := HISTORY, today_log_path := "C:\store\today.log"
	static today_log_date := "2026-01-02", device_id := "own"
}

class KLMaintenance {
	static TOMBSTONE_ACTION := "metrics_purge"
	static active := false
}

; The files, by path, each a text; a reader is given what "pieces" lists, one at a time.
class Disk {
	static files := Map()
}

class Reading {
	__New(Path) {
		this.pieces := Child.answers.Get("pieces", [Disk.files[Path]]).Clone(), this.Pos := 0
		this.path := Path, Whole := 0
		for Piece in this.pieces
			Whole += StrLen(Piece)
		this.Length := Child.answers.Get("length", Whole)
	}
	Read(Count) {
		Piece := this.pieces.Length ? this.pieces.RemoveAt(1) : ""
		this.Pos += StrLen(Piece)
		return Piece
	}
	Close() => Called("close", this.path)
}

class Writing {
	Handle := 5
	Length => StrLen(Disk.files[this.path])
	__New(Path) {
		this.path := Path, Disk.files[Path] := ""
	}
	Close() => Called("close", this.path)
}

FSExists(Path) => Disk.files.Has(Path)
FSOpenRead(Path) => Reading(Path)
FSOpenReadStrict(Path) => Reading(Path)
FSOpenWrite(Path) => Child.answers.Get("create", 1) ? Writing(Path) : ""
_FSWriteUtf8Bytes(Writer, Text) {
	Disk.files[Writer.path] .= Text
	return Child.answers.Get("write", 1)
}
FSFlushFileBuffers(Writer) => Child.answers.Get("flush", 1)
FSHandleSnapshot(Handle) => Map("volume", 1, "index_high", 2, "index_low", 3)
FSDelete(Path) {
	if !Called("delete", Path)
		return false
	if Disk.files.Has(Path)
		Disk.files.Delete(Path)
	return true
}
FSAtomicMoveReplace(From, To, &Code := 0) {
	if !Called("move", From, To) {
		Code := 5
		return false
	}
	Disk.files[To] := Disk.files.Delete(From)
	return true
}

SQLite_Q(Text) => "'" . Text . "'"
TimingsGet(Section, Name) => Section . "." . Name == "keystats.ledger_purge_retry_ms" ? RETRY : 0
TimerArmOneShotMs(Fn, Ms) => Called("arm", Fn, Ms)
KL_SaveState() => Called("save", Keystats.ledger_purge)
KL_Init(Folder, Journal) => (Called("init", Folder, Journal) ? (Keystats.initialized := true) : false)
KL_LiveStop() => (Called("stop") ? (Keystats.initialized := false, true) : false)
KL_DropPurgedCopies(Folder) => (Called("copies", Folder), KL_LedgerPurge_CopiesLooked())
KLPF_CopiesHeld() => Child.answers.Get("held", 0)
KL_Mig_Cancel() => Called("cancel")
KL_Mig_RequestPostureSync() => Called("encrypt-again")
_KL_JournalEnter() => Called("enter") ? {Token: 7} : 0
_KL_JournalLeave(Scope) => Called("leave", Scope)
KL_IngestOnce(Force, All, Token) => Called("ingest", Force, All, Token) || Map("ok", 0)
_KL_RolloverPrepare(Token, Day) => Called("empty", Token, Day)
_KL_RolloverResume(Token) => Called("emptied", Token)
KL_SetAside_Purge(Path, Instant) => Called("set-aside", Path, Instant)
KL_DataSqlShutdownReady() => Child.answers.Get("settled", 1)
KL_Backup_Purged(Id) => Called("backup", Id)
KL_Backup_Refresh(Folder) => Called("refresh", Folder)
KL_FinishForeignPurges(Folder) => Called("foreign", Folder)
KL_SettleMetricsWriter() => Called("writer")

Clean() {
	Keystats.initialized := true, Keystats._shutting_down := false, Keystats.ledger_purge := "", Keystats.today_log_offset := 0
	Keystats.data_sql_receipt := 0, KLMaintenance.active := false
	KLLedgerPurge.active := false, KLLedgerPurge.cleaned := "", KLLedgerPurge.copies_of := ""
	Disk.files := Map(HISTORY, "-- heading`n", "C:\store\today.log", "")
	Child.answers["ingest"] := Map("ok", true, "eof", true)
}

; A row of the history as the writer stores it.
Row(Table, Values*) {
	Columns := "", Fields := ""
	loop Values.Length // 2 {
		Columns .= (A_Index > 1 ? ", " : "") . Values[2 * A_Index - 1]
		Value := Values[2 * A_Index], Fields .= (A_Index > 1 ? ", " : "") . (Value is Integer ? Value : "'" . Value . "'")
	}
	return "INSERT OR IGNORE INTO " . Table . " (" . Columns . ") VALUES (" . Fields . ");"
}
PurgeRow(Utc := "2026-01-02 10:00:00.000", App := "x.exe") {
	return Row("events_system", "app", App, "ts", "2026-01-02 09:00:00.000", "action", "metrics_purge", "metadata_json", '{"utc":"' . Utc . '"}', "utc_offset_min", 120)
}





; ===================================
; ===================================
; ======= 2/ When it is asked =======
; ===================================
; ===================================

Case_Tick() {
	Keystats.ledger_purge := ASKED
	for State in [[false, false], [true, true]] {
		Keystats.initialized := State[1], Keystats._shutting_down := State[2]
		KL_LedgerPurge_Tick()
		Same("", Calls(), "a journal that is closed or closing")
	}
	Keystats.initialized := true, Keystats._shutting_down := false
	Suspended(KL_LedgerPurge_Tick)
	Same("arm KL_LedgerPurge_Tick 60000", Calls(), "suspended: later")
	KLMaintenance.active := true
	KL_LedgerPurge_Tick()
	Same("arm KL_LedgerPurge_Tick 60000", Calls(), "while a purge runs: later")
	KLMaintenance.active := false
	KL_LedgerPurge_Tick()
	Same("", Keystats.ledger_purge)
	Same(0, InStr(Calls(), "arm"), "once it is done, nothing is left to try")
	KL_LedgerPurge_Tick()
	Same("", Calls(), "nothing is asked for")
	KL_LedgerPurge_Arm()
	Same("arm KL_LedgerPurge_Tick 1", Calls(), "at the first moment")
}

; A copy in use keeps the purge on the list, and is tried again.
Case_KeptForCopies() {
	Stone := Map("type", "system_event", "action", "metrics_purge", "timestamp", "2026-01-02 12:00:00.000")
	KL_LedgerPurge_KeepForCopies(Stone, true)
	Same(true, Keystats.ledger_purge != "")
	Same("save " . Keystats.ledger_purge . ", arm KL_LedgerPurge_Tick 60000", Calls())
	Child.answers["held"] := 1
	Same(true, KL_LedgerPurge_Run(), "the files are clean")
	Same("", Calls(), "while the copy is in use, nothing is done again")
	Same(true, Keystats.ledger_purge != "", "and it stays asked for")
	Child.answers["held"] := 0
	Same(true, KL_LedgerPurge_Run())
	Same("save ", Calls(), "once it is free, the end is written down")
	; The cleaning itself ends while the copy is in use
	Keystats.ledger_purge := ASKED, Child.answers["held"] := 1
	Same(true, KL_LedgerPurge_Run())
	Same(ASKED, Keystats.ledger_purge, "it stays asked for")
	Calls()
	Same(true, KL_LedgerPurge_Run())
	Same("", Calls(), "and the clean files are not written again")
}

; The files are clean and the copy is free, and the state cannot be saved.
Case_EndNotSaved() {
	Keystats.ledger_purge := ASKED, KLLedgerPurge.cleaned := ASKED, KLLedgerPurge.copies_of := ASKED
	Child.answers["save"] := 0
	Same(false, KL_LedgerPurge_Run())
	Same("error Keystats The end of a metrics purge could not be recorded: the journal state could not be saved.", Logs())
	Same(ASKED, Keystats.ledger_purge, "it is asked for as before")
}

; With the metrics on, the journal is there; with them off, it is opened and closed.
Case_WithJournal() {
	Same("done", KL_LedgerPurge_WithJournal("C:\store", () => "done"))
	Same("", Calls(), "a journal that is open stays as it is")
	Keystats.initialized := false
	Same("done", KL_LedgerPurge_WithJournal("C:\store", () => "done"))
	Same("init C:\store 1, stop", Calls(), "opened for that alone, and nothing is left to try")
	Same("done", KL_LedgerPurge_WithJournal("C:\store", () => (Keystats.ledger_purge := ASKED, "done")))
	Same("init C:\store 1, stop, arm _KL_LedgerPurge_CleanWhileOff 60000", Calls(), "work is left")
	Keystats.ledger_purge := "", Child.answers["stop"] := 0
	Same("done", KL_LedgerPurge_WithJournal("C:\store", () => "done"))
	Same("init C:\store 1, stop, arm _KL_LedgerPurge_CleanWhileOff 60000", Calls(), "a stop that is refused")
	Keystats.initialized := false, Child.answers["init"] := 0
	Same(0, KL_LedgerPurge_WithJournal("C:\store", () => Called("body")), "it cannot be opened")
	Same("init C:\store 1", Calls())
}

Case_WhileOff() {
	Keystats.initialized := false
	KL_LedgerPurge_ArmWhileOff("C:\store")
	Same("arm _KL_LedgerPurge_CleanWhileOff 3000", Calls(), "not before the start is over")
	_KL_LedgerPurge_CleanWhileOff()
	Same("init C:\store 1, foreign C:\store\, writer, stop", Calls(), "cleaned, and nothing is left to try")
	Keystats.initialized := true
	_KL_LedgerPurge_CleanWhileOff()
	Same("", Calls(), "the metrics came back on")
	Keystats._shutting_down := true
	_KL_LedgerPurge_CleanWhileOff()
	Same("stop, init C:\store 1, foreign C:\store\, writer, stop", Calls(), "what could not be closed is closed first")
	Keystats.initialized := true, Child.answers["stop"] := 0
	_KL_LedgerPurge_CleanWhileOff()
	Same("stop, arm _KL_LedgerPurge_CleanWhileOff 60000", Calls(), "it still does not close")
	Keystats.initialized := false, Child.answers["stop"] := 1, Child.answers["writer"] := 0
	_KL_LedgerPurge_CleanWhileOff()
	Same("init C:\store 1, foreign C:\store\, writer, stop, arm _KL_LedgerPurge_CleanWhileOff 60000", Calls(), "a row that waits is tried again")
}





; ===============================
; ===============================
; ======= 3/ The cleaning =======
; ===============================
; ===============================

global BEFORE := "cancel, enter, ingest 1 1 7, "
global REMOVED := "empty 7 2026-01-02, emptied 7, set-aside C:\store\today.log " . ASKED
	. ", delete C:\store\data.sql.migrating, delete C:\store\data.sql.migrating.state, delete C:\store\data.sql.purging, "

Case_Order() {
	Keystats.ledger_purge := ASKED
	Same(true, KL_LedgerPurge_Run())
	Same("copies C:\store\, " . BEFORE . "close C:\store\data.sql, " . REMOVED
		. "close C:\store\data.sql.purging, close C:\store\data.sql, move C:\store\data.sql.purging C:\store\data.sql, "
		. "backup own, save , leave Object, encrypt-again, refresh C:\store", Calls())
	Same("start Keystats Removing from the history file what the purge deleted..., success Keystats The history file no longer holds what the purge deleted.", Logs())
	Same(true, KL_LedgerPurge_Run())
	Same("", Calls(), "nothing is asked for any more")
}

; A state that does not say: the history is looked at, and nobody purged it.
Case_Unknown() {
	Keystats.ledger_purge := KLLedgerPurge.UNKNOWN
	Same(true, KL_LedgerPurge_Run())
	Same(BEFORE . "close C:\store\data.sql, save , leave Object, encrypt-again", Calls(), "neither the copies nor the backup are touched")
	Same("", Logs())
}

; Asked for again from inside: one cleaning at a time.
Case_OneAtATime() {
	Keystats.ledger_purge := ASKED, Inner := ""
	Child.answers["cancel"] := (*) => (Inner := KL_LedgerPurge_Run(), 1)
	Same(true, KL_LedgerPurge_Run())
	Same(false, Inner)
	Same(1, StrSplit(Calls(), "cancel").Length - 1)
}

; A purge asked for while the files are written again is not forgotten with this one.
Case_AskedMeanwhile() {
	Keystats.ledger_purge := ASKED
	Child.answers["set-aside"] := (*) => (Keystats.ledger_purge := LATER, 1)
	Same(true, KL_LedgerPurge_Run())
	Same(LATER, Keystats.ledger_purge)
	Child.answers["set-aside"] := 1
	Same(true, KL_LedgerPurge_Run())
	Same("", Keystats.ledger_purge)
}

; Whichever step fails, the log says why, the journal is given back and it is tried again.
Case_Refusals() {
	for Step in [["enter", 0, "the journal is in use"],
		["ingest", Map("ok", false, "reason", "disk full"), "the journal could not be stored (disk full)"],
		["ingest", Map("ok", false), "the journal could not be stored (unknown)"],
		["ingest", Map("ok", true, "eof", false), "the journal ends on an unfinished row"],
		["empty", 0, "today.log could not be emptied"], ["emptied", 0, "today.log could not be emptied"],
		["delete", 0, "an unfinished copy of the history file could not be removed"],
		["settled", 0, "the last write to the history file is not settled"],
		["create", 0, "the new history file could not be created"], ["write", 0, "the new history file could not be written"],
		["flush", 0, "the new history file did not reach the disk"], ["move", 0, "the history file is held by another program (Win32 5)"],
		["backup", 0, "the refresh of the statistics copy could not be recorded"], ["save", 0, "the journal state could not be saved"]] {
		Clean()
		Keystats.ledger_purge := ASKED, Child.answers := Map("ingest", Map("ok", true, "eof", true)), Child.answers[Step[1]] := Step[2]
		Child.calls := [], Child.logs := []
		Same(false, KL_LedgerPurge_Run(), Step[3])
		Said := Child.logs[Child.logs.Length]
		Same("error Keystats The files of a metrics purge could not all be cleaned: " . Step[3] . ". They are tried again.", Said)
		Same(ASKED . " 0", Keystats.ledger_purge . " " . KLLedgerPurge.active, Step[3] . ": it stays to be done")
		Did := Calls()
		Same(true, RegExMatch(Did, "arm KL_LedgerPurge_Tick 60000, (leave Object, )?encrypt-again$", &Left) > 0, Did)
		Same(Step[1] == "enter" ? "" : "leave Object, ", Left[1], "only a journal that was taken is given back")
	}
}

; What was opened is closed before the unfinished copy is removed: Windows removes no open file.
Case_ClosedBeforeRemoved() {
	for Step, Closed in Map("write", "close C:\store\data.sql.purging, close C:\store\data.sql, ", "create", "close C:\store\data.sql, ",
		"move", "move C:\store\data.sql.purging C:\store\data.sql, close C:\store\data.sql, ") {
		Clean()
		Keystats.ledger_purge := ASKED, Child.answers := Map("ingest", Map("ok", true, "eof", true), Step, 0), Child.calls := []
		Same(false, KL_LedgerPurge_Run())
		Same(1, InStr(Calls(), Closed . "delete C:\store\data.sql.purging, arm") > 0, Step)
		Same("-- heading`n", Disk.files[HISTORY], "the history is as it was")
	}
}

; The journal is stored in several passes: only one that goes no further is unfinished.
Case_SeveralPasses() {
	Passes := 0
	Child.answers["ingest"] := (*) => (Passes += 1, Keystats.today_log_offset += 10, Map("ok", true, "eof", Passes = 3))
	_KL_LedgerPurge_Settle(7)
	Same(3, Passes)
}





; ============================================
; ============================================
; ======= 4/ The newest purge it holds =======
; ============================================
; ============================================

Looked() {
	Seen := _KL_LedgerPurge_Look(HISTORY)
	return Seen.Instant . " x" . Seen.Rows
}

Case_Look() {
	Same("|", StrReplace(Looked(), " x0", "|"), "none")
	One := "2026-01-02 10:00:00.000|2026-01-02 11:00:00.000"
	for Text in [PurgeRow(), PurgeRow() . "`n", "-- a`n" . PurgeRow() . "`n" . Row("events_typing", "text", "later") . "`n"] {
		Disk.files[HISTORY] := Text
		Same(One . " x1", Looked(), Text)
	}
	Disk.files[HISTORY] := PurgeRow("2026-01-01 10:00:00.000") . "`n" . PurgeRow() . "`n" . PurgeRow("2026-01-01 11:00:00.000") . "`n" . PurgeRow() . "`n"
	Same(One . " x2", Looked(), "the newest, and how many say it")
	for App in ["metrics_purge", "the metrics_purge", "metrics_purge.exe", "METRICS_PURGE", "INSERT OR IGNORE INTO x", "insert or ignore into events_system x"] {
		Disk.files[HISTORY] := PurgeRow(, App) . "`n"
		Same(One . " x1", Looked(), "counted once, whatever the window was: " . App)
	}
	Disk.files[HISTORY] := PurgeRow() . "'metrics_purge'"
	Same(One . " x1", Looked(), "a write that was cut right after it")
	Other := Row("events_system", "app", "metrics_purge", "ts", "2026-01-03 09:00:00.000", "action", "lock") . "`n"
	Disk.files[HISTORY] := Other
	Same(" x0", Looked(), "another event of a window of that name is no purge")
	Disk.files[HISTORY] := PurgeRow() . "`n" . Other
	Same(One . " x1", Looked(), "nor does it hide the one before it")
}

; A row that was cut must not take the purge behind it with it, whatever word it holds.
Case_LookPastACutRow() {
	One := "2026-01-02 10:00:00.000|2026-01-02 11:00:00.000"
	for Word in ["old_metrics_purge", "metrics_purge_old", "METRICS_PURGE"] {
		Disk.files[HISTORY] := "INSERT OR IGNORE INTO events_system (action) VALUES ('" . Word . "'`n" . PurgeRow() . "`n"
		Same(One . " x1", Looked(), Word)
	}
}

; It is read a piece at a time, cut anywhere.
Case_LookInPieces() {
	Whole := PurgeRow("2026-01-01 10:00:00.000") . "`n" . PurgeRow() . "`n", First := StrLen(PurgeRow("2026-01-01 10:00:00.000"))
	Cut := 20
	while Cut < StrLen(Whole) {
		Child.answers["pieces"] := [SubStr(Whole, 1, Cut), SubStr(Whole, Cut + 1)]
		Same("2026-01-02 10:00:00.000|2026-01-02 11:00:00.000 x1", Looked(), "cut at " . Cut)
		Cut += 20
	}
	Child.answers["pieces"] := [PurgeRow() . "`n"], Child.answers["length"] := 900
	Failure := ""
	try _KL_LedgerPurge_Look(HISTORY)
	catch Error as Err
		Failure := Err.Message
	Same("the history file could not be read to its end", Failure)
}

Child_RunCases(Clean, Case_Tick, Case_KeptForCopies, Case_EndNotSaved, Case_WithJournal, Case_WhileOff, Case_Order, Case_Unknown,
	Case_OneAtATime, Case_AskedMeanwhile, Case_Refusals, Case_ClosedBeforeRemoved, Case_SeveralPasses, Case_Look, Case_LookPastACutRow, Case_LookInPieces)
