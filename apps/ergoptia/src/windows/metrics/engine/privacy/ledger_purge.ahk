; metrics/engine/privacy/ledger_purge.ahk

; ==============================================================================
; MODULE: Purge of the History File
; DESCRIPTION:
; A purge is first a dated row in data.sql, which every reader applies. This module
; then removes the typed text from this computer's files: today.log and its sealed
; rows, an unfinished encryption rewrite, then data.sql itself, which is written again
; with its heading, the newest purge and the rows later than it.
;
; FEATURES & RATIONALE:
; 1. The purge row is stored first, and state.json says in the same write that the
;    files are still to be cleaned: a stop at any point is finished by the next start.
; 2. Sources before data.sql: a line left in today.log would bring its text back.
; 3. One move replaces data.sql, while the journal is owned: a row typed meanwhile waits
;    for its turn in memory, as it does for any other writer.
; 4. Only this device's own files: each computer cleans its own when it reads the purge.
; 5. With the metrics off, the journal is opened for the cleaning alone and closed again:
;    someone who turned them off may never turn them on again.
; 6. The copy in the folder the user chose follows (transfer/backup.ahk): that it must is
;    recorded before the purge is called done.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include text_migration_check.ahk





; ==============================================
; ==============================================
; ======= 1/ What is still to be cleaned =======
; ==============================================
; ==============================================

class KLLedgerPurge {
	; Before what is asked for, in a state.json that did not say: the history itself is then
	; looked at once, for a purge of an older version.
	static UNKNOWN := "?"
	; Beside data.sql while the new one is written. It never holds a row that goes.
	static STAGE_SUFFIX := ".purging"
	; Letters read at once while a former purge is looked for.
	static SCAN_CHARS := 1048576
	; What the comment lines say of today.log: the place a transaction read it to, and a
	; change of day, after which the places start from zero again.
	static PLACE := "-- === ingest batch [^\n]*\(offset \d+ -> \d+,"
	static NEW_DAY := "m)^-- === day rollover .*$"
	static active := false
	; The request whose files are clean while a saved copy is still in use, and the one whose
	; saved copies were looked for: neither is done again for it. A start knows of none.
	static cleaned := ""
	static copies_of := ""
	; The folder to clean with the metrics off, when Keystats names none.
	static metrics_dir := ""
}

; An instant as state.json and the lists of purges hold it: the same moment in UTC, then
; in the local time of the computer that asked, for the rows an older version stamped so.
KL_LedgerPurge_Instant(Utc, LocalTs) => Utc . "|" . LocalTs

; The UTC time of an instant, or "" for none.
KL_LedgerPurge_Utc(Instant) => StrSplit(Instant . "|", "|")[1]

; The later of two instants. Each time is kept apart: the clock may have changed between.
KL_LedgerPurge_Later(One, Other) {
	if One == "" || Other == ""
		return One . Other
	A := StrSplit(One, "|"), B := StrSplit(Other, "|")
	Pick(Index) => StrCompare(A[Index], B[Index], true) > 0 ? A[Index] : B[Index]
	return KL_LedgerPurge_Instant(Pick(1), Pick(2))
}

; The instant of a purge from what its row says, or "" when it tells no time. A letter
; sorts after every date: a damaged time would remove everything there is.
; @param Offset {Integer|String} Minutes from UTC to local time, "" for a Ts already local.
KL_LedgerPurge_OfTimes(Ts, Offset, MetadataJson) {
	Metadata := KL_JsonDecode(MetadataJson)
	Utc := Metadata is Map ? Metadata.Get("utc", Ts) : Ts
	if !KL_TimestampFields(Utc)
		Utc := Ts
	return _KL_LedgerPurge_Checked(KL_LedgerPurge_Instant(Utc, IsInteger(Offset) ? KL_TimestampShift(Ts, Integer(Offset)) : Ts))
}

; An instant without the times that do not exist, or "" without a UTC one.
_KL_LedgerPurge_Checked(Instant) {
	Times := StrSplit(Instant . "|", "|")
	return !KL_TimestampFields(Times[1]) ? "" : KL_LedgerPurge_Instant(Times[1], KL_TimestampFields(Times[2]) ? Times[2] : "")
}

; Asks for the files to be cleaned of what is not later than this instant. A list an
; earlier version wrote can name a damaged one, which asks for nothing.
KL_LedgerPurge_Ask(Instant) {
	Instant := _KL_LedgerPurge_Checked(Instant)
	if Instant == ""
		return
	Said := Keystats.ledger_purge, Asked := LTrim(Said, KLLedgerPurge.UNKNOWN)
	Keystats.ledger_purge := (Asked == Said ? "" : KLLedgerPurge.UNKNOWN) . KL_LedgerPurge_Later(Asked, Instant)
}

; The same for the purges among the entries that were just stored.
; @returns {Boolean} True when there was one.
KL_LedgerPurge_AskFor(Entries) {
	Found := false
	for Entry in Entries {
		if Entry.Get("type", "") != "system_event" || Entry.Get("action", "") != KLMaintenance.TOMBSTONE_ACTION
			continue
		Found := true
		KL_LedgerPurge_Ask(KL_LedgerPurge_Instant(KL_TimestampFromLocal(Entry["timestamp"])["ts"], Entry["timestamp"]))
	}
	return Found
}

; What state.json says is left to clean.
KL_LedgerPurge_Load(State) {
	Asked := State.Get("ledger_purge", KLLedgerPurge.UNKNOWN)
	if !(Asked is String) || !RegExMatch(Asked, "\A\??(?:[^|?]+\|[^|]+)?\z")
		return KLLedgerPurge.UNKNOWN
	Instant := LTrim(Asked, KLLedgerPurge.UNKNOWN)
	return Instant == _KL_LedgerPurge_Checked(Instant) ? Asked : KLLedgerPurge.UNKNOWN
}

; Cleans the files soon, on a thread of its own.
KL_LedgerPurge_Arm(DelayMs := 1) {
	TimerArmOneShotMs(KL_LedgerPurge_Tick, DelayMs)
}

; The saved copies of the request that waits were all looked for: gone, or going once free.
KL_LedgerPurge_CopiesLooked() {
	KLLedgerPurge.copies_of := Keystats.ledger_purge
}

; Keeps a purge that is done on the list while a saved copy is in use: a stop would
; otherwise forget that copy.
; @param Tombstone {Map} The row of that purge.
; @param Looked {Boolean} Whether every copy could be looked for.
KL_LedgerPurge_KeepForCopies(Tombstone, Looked) {
	KL_LedgerPurge_AskFor([Tombstone])
	KLLedgerPurge.cleaned := Keystats.ledger_purge
	KLLedgerPurge.copies_of := Looked ? Keystats.ledger_purge : ""
	KL_SaveState()
	KL_LedgerPurge_Arm(TimingsGet("keystats", "ledger_purge_retry_ms"))
}

KL_LedgerPurge_Tick() {
	if !Keystats.initialized || Keystats._shutting_down || Keystats.ledger_purge == ""
		return
	if !A_IsSuspended && !KLMaintenance.active
		KL_LedgerPurge_Run()
	if Keystats.ledger_purge != ""
		KL_LedgerPurge_Arm(TimingsGet("keystats", "ledger_purge_retry_ms"))
}





; ===========================
; ===========================
; ======= 2/ Cleaning =======
; ===========================
; ===========================

; Does what needs the journal open, with the metrics on or off: off, nothing is captured
; meanwhile, and the journal is closed again.
; @param MetricsDir {String} The metrics folder.
; @param Body {Func} What is to be done.
; @returns {Any} What Body answered, or 0 when the journal could not be opened.
KL_LedgerPurge_WithJournal(MetricsDir, Body) {
	if Keystats.initialized
		return Body.Call()
	if !KL_Init(MetricsDir, true)
		return 0
	try return Body.Call()
	finally {
		; A stop that is refused, or work that is left: no timer of the open journal goes on
		if !KL_LiveStop() || Keystats.ledger_purge != ""
			KL_LedgerPurge_ArmWhileOff(MetricsDir, TimingsGet("keystats", "ledger_purge_retry_ms"))
	}
}

; With the metrics off: whether this device's files wait for a purge.
; @param DeviceDir {String} Its folder.
; @param MetricsDir {String} The metrics folder.
KL_LedgerPurge_WaitsWhileOff(DeviceDir, MetricsDir) {
	if !FSExists(DeviceDir . "\data.sql")
		return false
	try return _KL_LedgerPurge_IsLeft(DeviceDir, MetricsDir)
	catch OSError as Err {
		; A file held now may hold one, and the start goes on: opening the journal tells
		LoggerWarn("Keystats", "Whether a metrics purge is left to finish could not be read: {1}. The history file is looked at soon.", RTrim(Err.Message, "."))
		return true
	}
}

_KL_LedgerPurge_IsLeft(DeviceDir, MetricsDir) {
	State := FSExists(DeviceDir . "\state.json") ? KL_JsonDecode(FSRead(DeviceDir . "\state.json")) : Map()
	if !(State is Map)
		State := Map()
	if KL_LedgerPurge_Load(State) != "" || _KL_LedgerPurge_IsUnread(DeviceDir . "\today.log", State.Get("today_log_offset", 0))
		return true
	SplitPath(DeviceDir, &DeviceId)
	for Line in KLPF_NewPurges(MetricsDir)
		if KLPF_IsForeignPurge(Line, DeviceId)
			return true
	return false
}

; Whether today.log holds a purge that was not stored yet.
; @param Offset {Integer} The place state.json says it was read to.
_KL_LedgerPurge_IsUnread(Path, Offset) {
	if !(Offset is Integer) || !FSExists(Path)
		return false
	Count := FileGetSize(Path) - Offset
	if Offset < 0 || Count <= 0
		return false
	Unread := FSReadRange(Path, Offset, Count, true)
	; What cannot be read now may hold one: opening the journal tells
	return !Unread["ok"] || InStr(StrGet(Unread["buffer"], Count, "UTF-8"), '"' . KLMaintenance.TOMBSTONE_ACTION . '"', true) > 0
}

; Cleans later, with the metrics off: a purge of another device was read, or one is waiting.
KL_LedgerPurge_ArmWhileOff(MetricsDir, DelayMs := KL_MIG_BOOT_DELAY_MS) {
	KLLedgerPurge.metrics_dir := MetricsDir
	TimerArmOneShotMs(_KL_LedgerPurge_CleanWhileOff, DelayMs)
}
_KL_LedgerPurge_CleanWhileOff() {
	Folder := KLLedgerPurge.metrics_dir
	; Open: the metrics came back on, or the last cleaning could not close the journal
	if Keystats.initialized && !Keystats._shutting_down
		return
	Done := false
	try Done := !(Keystats.initialized && !KL_LiveStop()) && KL_LedgerPurge_WithJournal(Folder, _KL_LedgerPurge_CleanAll)
	catch OSError as Err
		LoggerError("Keystats", "A metrics purge could not be finished with the metrics off: {1}. It is tried again.", RTrim(Err.Message, "."))
	if !Done
		KL_LedgerPurge_ArmWhileOff(Folder, TimingsGet("keystats", "ledger_purge_retry_ms"))
}
_KL_LedgerPurge_CleanAll() {
	KL_FinishForeignPurges(Keystats.metrics_dir)
	; A purge the journal still holds is asked for once its row is stored
	return KL_SettleMetricsWriter() && KL_LedgerPurge_Run()
}

; Removes what the newest purge deletes from every file of this device, and before them
; this computer's saved copies, when nobody did: a purge that waited left them.
; @returns {Boolean} False when a file could not be cleaned: it stays to be done.
KL_LedgerPurge_Run() {
	if Keystats.ledger_purge == ""
		return true
	if KLLedgerPurge.active
		return false
	; The request that is running removes its own copies
	if !KLMaintenance.active && LTrim(Keystats.ledger_purge, KLLedgerPurge.UNKNOWN) != "" && KLLedgerPurge.copies_of !== Keystats.ledger_purge
		KL_DropPurgedCopies(Keystats.metrics_dir)
	if KLLedgerPurge.cleaned == Keystats.ledger_purge
		return _KL_LedgerPurge_EndWithCopies()
	KLLedgerPurge.active := true
	Scope := 0, Asked := "", Cleaned := false
	try {
		; An unfinished encryption rewrite is a copy of the old text, and would replace the new file.
		KL_Mig_Cancel()
		Scope := _KL_JournalEnter()
		if !IsObject(Scope)
			throw Error("the journal is in use")
		_KL_LedgerPurge_Settle(Scope.Token)
		Said := Keystats.ledger_purge, Own := _KL_LedgerPurge_Look(Keystats.data_sql_path)
		Asked := KL_LedgerPurge_Later(LTrim(Said, KLLedgerPurge.UNKNOWN), Own.Instant)
		if Asked != "" {
			_KL_LedgerPurge_Clean(Scope.Token, Asked, Own)
			if !KL_Backup_Purged(Keystats.device_id)
				throw Error("the refresh of the statistics copy could not be recorded")
		}
		_KL_LedgerPurge_Done(Said)
		if Asked != ""
			LoggerSuccess("Keystats", "The history file no longer holds what the purge deleted.")
		Cleaned := true
	} catch as Err {
		LoggerError("Keystats", "The files of a metrics purge could not all be cleaned: {1}. They are tried again.", RTrim(Err.Message, "."))
		KL_LedgerPurge_Arm(TimingsGet("keystats", "ledger_purge_retry_ms"))
	} finally {
		if IsObject(Scope)
			_KL_JournalLeave(Scope)
		KLLedgerPurge.active := false
		; What was canceled starts again, over the new file
		KL_Mig_RequestPostureSync()
	}
	; Whatever happens to the copy, this computer's files are clean
	if Cleaned && Asked != ""
		KL_Backup_Refresh(RTrim(Keystats.metrics_dir, "\"))
	return Cleaned
}

; Stores every row of today.log first: nothing newer than the purge may be lost with it.
_KL_LedgerPurge_Settle(Token) {
	loop {
		Before := Keystats.today_log_offset
		Result := KL_IngestOnce(true, true, Token)
		if !Result["ok"]
			throw Error("the journal could not be stored (" . Result.Get("reason", "unknown") . ")")
		if Result["eof"]
			return
		if Keystats.today_log_offset <= Before
			throw Error("the journal ends on an unfinished row")
	}
}

_KL_LedgerPurge_Clean(Token, Asked, Own) {
	LoggerStart("Keystats", "Removing from the history file what the purge deleted...")
	; The day goes on: only what was read is removed, against its receipt.
	if FSExists(Keystats.today_log_path) && !(_KL_RolloverPrepare(Token, Keystats.today_log_date) && _KL_RolloverResume(Token))
		throw Error("today.log could not be emptied")
	KL_SetAside_Purge(Keystats.today_log_path, Asked)
	for Suffix in [KL_MIG_STAGING_SUFFIX, KL_MIG_CHECKPOINT_SUFFIX, KLLedgerPurge.STAGE_SUFFIX]
		if !FSDelete(Keystats.data_sql_path . Suffix)
			throw Error("an unfinished copy of the history file could not be removed")
	if !KL_DataSqlShutdownReady()
		throw Error("the last write to the history file is not settled")
	_KL_LedgerPurge_Rewrite(Keystats.data_sql_path, Asked, Own)
}

; The files are clean: whether the saved copies are gone too.
; @returns {Boolean} False when that could not be written down.
_KL_LedgerPurge_EndWithCopies() {
	Said := Keystats.ledger_purge
	if _KL_LedgerPurge_CopiesStay(Said)
		return true
	try _KL_LedgerPurge_Done(Said)
	catch as Err {
		LoggerError("Keystats", "The end of a metrics purge could not be recorded: {1}.", Err.Message)
		return false
	}
	return true
}
_KL_LedgerPurge_CopiesStay(Said) {
	return !KLMaintenance.active && LTrim(Said, KLLedgerPurge.UNKNOWN) != ""
		&& (KLLedgerPurge.copies_of !== Said || KLPF_CopiesHeld())
}

; Saved with the receipt of the new file: a stop before this does the work again. A saved
; copy in use keeps the request, for the next start to look for it.
; @param Said {String} What was asked for when the cleaning began: a later request stays.
_KL_LedgerPurge_Done(Said) {
	Kept := _KL_LedgerPurge_CopiesStay(Said)
	if Keystats.ledger_purge == Said && !Kept
		Keystats.ledger_purge := ""
	KLLedgerPurge.cleaned := Kept ? Said : ""
	if KL_SaveState()
		return
	Keystats.ledger_purge := Said, KLLedgerPurge.cleaned := ""
	throw Error("the journal state could not be saved")
}





; ===================================
; ===================================
; ======= 3/ The history file =======
; ===================================
; ===================================

; What the rule needs to know of a history before its first statement is judged: its own
; newest purge, of which one row stays (the last of Rows equal ones).
; @returns {Object} Instant and Rows, "" and 0 when there is none.
_KL_LedgerPurge_Look(Path) {
	static ACTION := "'" . KLMaintenance.TOMBSTONE_ACTION . "'", INSERT := KL_MIG_INSERT_PREFIX . "events_system "
	Seen := {Instant: "", Rows: 0}
	Reader := FSOpenReadStrict(Path), Text := ""
	try {
		loop {
			Chunk := Reader.Read(KLLedgerPurge.SCAN_CHARS)
			if Chunk == "" && Reader.Pos < Reader.Length
				throw Error("the history file could not be read to its end")
			Text .= Chunk
			; Cut after a statement: what the end of the chunk splits is read with the next one
			Cut := Chunk == "" ? StrLen(Text) : InStr(Text, ";`n", true, -1)
			Part := SubStr(Text, 1, Cut), Text := SubStr(Text, Cut + 1)
			At := 1
			while At := InStr(Part, ACTION, true, At) {
				Next := At + StrLen(ACTION), Start := InStr(Part, INSERT, true, At, -1)
				Row := Start ? SubStr(Part, Start) : "", End := Start + _KL_Mig_StatementEnd(Row)
				; The same words typed in a later row are not of this one, and a row counts once
				if End > At {
					Next := End
					Instant := _KL_LedgerPurge_OfRow(_KL_Mig_ParseRow(Row, false))
					Order := Instant == "" ? -1 : StrCompare(KL_LedgerPurge_Utc(Instant), KL_LedgerPurge_Utc(Seen.Instant), true)
					if Order >= 0
						Seen.Rows := Order ? 1 : Seen.Rows + 1, Seen.Instant := Instant
				}
				At := Next
			}
			if Chunk == ""
				return Seen
		}
	} finally Reader.Close()
}

; The instant of a purge row, or "" for any other, and for one so damaged that it tells no
; time: it then goes or stays with its neighbors.
; @param Row {Object|Integer} What _KL_Mig_ParseRow answered.
_KL_LedgerPurge_OfRow(Row) {
	if !IsObject(Row) || Row.table != "events_system" || !(_KL_LedgerPurge_Text(Row, "action") == KLMaintenance.TOMBSTONE_ACTION)
		return ""
	return KL_LedgerPurge_OfTimes(_KL_LedgerPurge_Text(Row, "ts"), _KL_LedgerPurge_Field(Row, "utc_offset_min"),
		_KL_LedgerPurge_Text(Row, "metadata_json"))
}

; One value of a row as the statement spells it, or "" for a column it does not name.
_KL_LedgerPurge_Field(Row, Name) {
	Index := _KL_Mig_IndexOf(Row.columns, Name)
	return Index ? Trim(Row.fields[Index], " `t`r`n") : ""
}

; One text of a row, or "" when it holds none.
_KL_LedgerPurge_Text(Row, Name) {
	try return _KL_Mig_Unquote(_KL_LedgerPurge_Field(Row, Name))
	catch ValueError
		return ""
}

; Writes the history again without the rows that go, and puts it in place with one move.
; @throws {Error} When it could not: data.sql is then as it was.
_KL_LedgerPurge_Rewrite(Path, Asked, Own) {
	Stage := Path . KLLedgerPurge.STAGE_SUFFIX
	Reader := KLMigrationReader(Path), Writer := ""
	try {
		Writer := FSOpenWrite(Stage)
		if !IsObject(Writer)
			throw Error("the new history file could not be created")
		Put(Text) {
			if Text != "" && !_FSWriteUtf8Bytes(Writer, Text)
				throw Error("the new history file could not be written")
		}
		; Opening moved past the byte-order mark, when there is one
		Put(Reader.handle.Pos ? Chr(0xFEFF) : "")
		Kept := KLLedgerPurgeRows(Asked, Own)
		while (Statement := Reader.Next()) != ""
			Put(Kept.Take(Statement))
		Put(Kept.End(Reader.buffer))
		if !FSFlushFileBuffers(Writer)
			throw Error("the new history file did not reach the disk")
		Snapshot := FSHandleSnapshot(Writer.Handle)
		Receipt := Map("volume", Snapshot["volume"], "index_high", Snapshot["index_high"], "index_low", Snapshot["index_low"],
			"end", Writer.Length)
		Writer.Close(), Writer := "", Reader.Close()
		if !FSAtomicMoveReplace(Stage, Path, &Code)
			throw Error("the history file is held by another program (Win32 " . Code . ")")
		Keystats.data_sql_receipt := Receipt
	} catch as Err {
		if IsObject(Writer)
			Writer.Close()
		Reader.Close()
		; The next try writes it again; without the history it would be all that is left
		if FSExists(Path)
			FSDelete(Stage)
		throw Err
	}
}

; Which statements of a history stay after a purge: the shared rule (ledger_survivors of
; common/metrics/engine/maintenance.lua). Fed in the order of the file, it answers the
; text to write: whole transactions, each with the comment lines before it. The last one
; written tells the newest place of today.log, and stays even empty: an emptied one waits
; here, with what stays after it, until another follows or the file ends.
class KLLedgerPurgeRows {
	; @param Asked {String} The latest purge known, of this device or another.
	; @param Own {Object} What _KL_LedgerPurge_Look answered for this history.
	__New(Asked, Own) {
		this.Purge := StrSplit(Asked, "|"), this.Own := Own, this.Rows := Own.Rows
		; The BEGIN whose rows are being read, and those that stay so far.
		this.Opening := "", this.Batch := ""
		; The last transaction when nothing of it stayed, and what stays after it.
		this.Emptied := "", this.After := ""
		; The changes of day no transaction followed yet.
		this.Days := ""
		; Whether the last row that could be read is later than every purge: one that cannot
		; be read stays or goes with it.
		this.Later := false, this.Started := false
	}

	; @returns {String} What is to be written now, or "".
	Take(Statement) {
		Start := _KL_Mig_StatementStart(Statement), Word := SubStr(Statement, Start)
		; A crash can leave a transaction without its end: the next one, or a change of day, closes it
		if this.Opening != "" && (RegExMatch(Word, "i)^BEGIN\b") || RegExMatch(SubStr(Statement, 1, Start - 1), KLLedgerPurge.NEW_DAY)) {
			Closed := this.Close("`nCOMMIT;")
			return Closed . this.Take(Statement)
		}
		if RegExMatch(Word, "i)^BEGIN\b") {
			this.Started := true, this.Opening := this.Days . Statement, this.Batch := "", this.Days := ""
			return ""
		}
		if this.Opening != "" && RegExMatch(Word, "i)^(?:COMMIT|END)\b")
			return this.Close(Statement)
		if this.Opening == "" && (Days := this.DaysOf(SubStr(Statement, 1, Start - 1))) != ""
			; A change of day belongs to the transaction after it, not to a row between them
			this.Days .= Days, Statement := RegExReplace(SubStr(Statement, 1, Start - 1), KLLedgerPurge.NEW_DAY) . Word
		if !this.Stays(Statement, Word)
			return ""
		if this.Opening == ""
			return this.Put(Statement)
		this.Batch .= Statement
		return ""
	}

	; What follows the last statement: a write that was cut, or comment lines. A change of day
	; no transaction follows says that today.log starts from zero, and stays.
	End(Rest) {
		Torn := this.Opening != "" && this.Batch != "" && (!this.Later || RegExMatch(Rest, KLLedgerPurge.NEW_DAY))
			? this.Close("`nCOMMIT;") : ""
		Last := Torn . this.Emptied . this.After . this.Days
		if !this.Started || this.Later
			return Last . this.Opening . this.Batch . Rest
		return Last . this.DaysOf(this.Opening . Rest) . "`n"
	}

	; Ends the transaction being read.
	; @param Ending {String} Its COMMIT.
	Close(Ending) {
		Whole := this.Opening . this.Batch . Ending, Stays := this.Batch != ""
		IsPlace := RegExMatch(this.Opening, KLLedgerPurge.PLACE)
		this.Opening := "", this.Batch := ""
		return IsPlace ? this.Follow(Whole, Stays) : Stays ? this.Put(Whole) : ""
	}

	; One more transaction that tells a place: the emptied one before it is no longer the last.
	Follow(Whole, Stays) {
		Text := this.After . (Stays ? Whole : "")
		this.Emptied := Stays ? "" : Whole, this.After := ""
		return Text
	}

	; What stays is written at once, or behind the emptied transaction that waits.
	Put(Text) {
		if this.Emptied == ""
			return Text
		this.After .= Text
		return ""
	}

	; The changes of day among comment lines, one line each.
	DaysOf(Text) {
		Days := "", At := 1
		while At := RegExMatch(Text, KLLedgerPurge.NEW_DAY, &Day, At)
			Days .= "`n" . Day[0], At += Day.Len[0]
		return Days
	}

	Stays(Statement, Word) {
		if !RegExMatch(Word, "i)^(?:INSERT|REPLACE|UPDATE|DELETE)\b")
			return !this.Started || this.Later
		this.Started := true
		Row := _KL_Mig_ParseRow(Statement, false), Instant := _KL_LedgerPurge_OfRow(Row)
		if Instant != "" {
			this.Later := StrCompare(KL_LedgerPurge_Utc(Instant), this.Purge[1], true) >= 0
			return KL_LedgerPurge_Utc(Instant) == KL_LedgerPurge_Utc(this.Own.Instant) && !(this.Rows -= 1)
		}
		Ts := IsObject(Row) ? _KL_LedgerPurge_Text(Row, "ts") : ""
		if KL_TimestampFields(Ts)
			this.Later := StrCompare(Ts, this.Purge[IsInteger(_KL_LedgerPurge_Field(Row, "utc_offset_min")) ? 1 : 2], true) > 0
		return this.Later
	}
}
