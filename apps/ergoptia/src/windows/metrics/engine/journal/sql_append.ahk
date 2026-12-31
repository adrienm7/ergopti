; metrics/engine/journal/sql_append.ahk

; ==============================================================================
; MODULE: Keystats Durable SQL Append
; DESCRIPTION:
; Owns SQL file append and compensation without installing runtime hooks, so the
; same production boundary can be exercised by headless native filesystem tests.
; ==============================================================================

global _KL_SQL_APPEND_DEBTS := Map()
global _KL_SQL_APPEND_OWNERS := Map()
global _KL_SQL_ACTIVE_APPENDS := 0
global _KL_SQL_APPEND_RECEIPTS := Map()

; The durable boundary of the last acknowledged append to Path: the file's
; identity and its length. state.json stores it beside the journal offset, so
; the two describe one instant, and an empty answer means none is known.
KL_DataSqlAckReceipt(Path) {
	global _KL_SQL_APPEND_RECEIPTS
	return _KL_SQL_APPEND_RECEIPTS.Get(StrLower(Path), 0)
}

_KL_DataSqlReceiptValid(Receipt) {
	if !(Receipt is Map)
		return false
	for Name in ["volume", "index_high", "index_low", "end"]
		if !(Receipt.Get(Name, -1) is Integer) || Receipt.Get(Name, -1) < 0
			return false
	return true
}

; A process that dies inside an append leaves bytes past the last boundary
; state.json acknowledged. They can stop inside a literal, and everything
; appended behind them would then read as that literal's text while its journal
; offset is acknowledged. Those bytes are unacknowledged by construction: the
; journal offset beside the receipt still covers them, so ingest writes them
; again. Reading only the receipt keeps this O(1) on any ledger size; the
; lexical frontier would need the whole history. A file with another identity
; is a ledger the receipt never described (a migration published it, a backup
; restored it) and its bytes are not ours to cut.
; @returns {Integer} The discarded byte count.
KL_DataSqlRepairTail(Path, Receipt, FlushFn := 0) {
	Fh := FileOpen(Path, "a-w", "UTF-8-RAW")
	try {
		if !(Receipt is Map)
			return 0
		; Unknown, it has no such field: the ledger is then not admitted.
		Snapshot := FSHandleSnapshot(Fh.Handle)
		for Name in ["volume", "index_high", "index_low"]
			if Snapshot[Name] != Receipt[Name]
				return 0
		Excess := Fh.Length - Receipt["end"]
		if Excess <= 0 {
			if Excess
				try LoggerWarn("Keystats",
					"data.sql is {1} byte(s) shorter than its last acknowledged append.", -Excess)
			return 0
		}
		if !KL_RollbackDataSqlAppend(Fh, Receipt["end"], FlushFn)
			throw Error("data.sql tail repair could not cut the unacknowledged bytes")
		return Excess
	} finally {
		Fh.Close()
	}
}

; What a crash leaves when it cuts an append and state.json is lost with it: no boundary is
; known, and the end of the file can be half a batch. Written after it, the next batch
; would be a part of its open text, or a transaction inside another: no reader takes the
; history then. The journal is read again from its start in that case and holds each of its
; rows, so the half batch goes.
; The quotes are counted over the whole file, one piece in memory at a time: a text doubles
; those it holds, so an odd count says that a place is inside one. Only the last batch is
; judged. An open quote before it is older: its rows cannot be told from its text any more,
; and nothing is cut.
; @param PieceBytes {Integer} How much is read at a time.
; @returns {Integer} The discarded byte count.
KL_DataSqlCutHalfBatch(Path, PieceBytes := KeystatsConst.DATA_SQL_SCAN_TAIL_BYTES, FlushFn := 0) {
	static BATCH := KeystatsConst.BATCH_MARKER
	; One character a byte: each mark looked for is one byte that no other letter holds
	Fh := FileOpen(Path, "rw-w", "CP28591")
	try {
		Quotes := 0, Start := 0, Seen := ""
		while Fh.Pos < Fh.Length {
			At := Fh.Pos, Piece := _KL_ReadLedgerBytes(Fh, PieceBytes)
			Quotes += _KL_CountQuotes(Piece)
			; The mark of a batch can stand across two pieces
			Seen := SubStr(Seen, 1 - StrLen(BATCH)) . Piece
			if Mark := InStr(Seen, BATCH, true, -1)
				Start := At + StrLen(Piece) - StrLen(Seen) + Mark - 1
		}
		Fh.Pos := Start
		Last := _KL_ReadLedgerBytes(Fh, Fh.Length - Start), Within := _KL_CountQuotes(Last)
		if Mod(Quotes - Within, 2) {
			LoggerWarn("Keystats", "data.sql holds an open quote older than its last batch; it is left as it is.")
			return 0
		}
		End := StrLen(Last) + 1
		loop
			End := InStr(SubStr(Last, 1, End - 1), ";", true, -1)
		until !End || !Mod(_KL_CountQuotes(SubStr(Last, 1, End)), 2)
		; Only its end makes a batch whole; before the first one, each statement is
		if Start && !(SubStr(Last, 1, End) ~= "COMMIT;$")
			End := 0
		else if SubStr(Last, End + 1, 1) == "`n"
			End += 1
		; A file without one whole statement was not written here: it is not emptied
		if !(Start + End) || _KL_Mig_TailIsTrivia(SubStr(Last, End + 1))
			return 0
		if !KL_RollbackDataSqlAppend(Fh, Start + End, FlushFn)
			throw Error("data.sql tail repair could not cut half a batch")
		return StrLen(Last) - End
	} finally Fh.Close()
}

; A piece of the ledger, one character a byte. A hole of zeros reads as blanks: a text
; function of AutoHotkey would stop at the first.
; @throws {Error} When less than was asked is given before the end of the file.
_KL_ReadLedgerBytes(Fh, Count) {
	Wanted := Min(Count, Fh.Length - Fh.Pos), Bytes := Buffer(Wanted)
	if Fh.RawRead(Bytes) != Wanted
		throw Error("data.sql could not be read to its end")
	return Wanted ? RegExReplace(StrGet(Bytes, Wanted, "CP28591"), "\x00", " ") : ""
}

_KL_CountQuotes(Text) {
	StrReplace(Text, "'", , true, &Count)
	return Count
}

; Boot admission of a ledger that already exists: it must be writable, and it
; must end at the boundary the loaded state acknowledged. A ledger a newer app
; wrote is not extended with rows of an older version.
KL_AdmitExistingDataSql() {
	if KL_LedgerIsNewer(Keystats.data_sql_path)
		return false
	try {
		Discarded := Keystats.data_sql_receipt is Map
			? KL_DataSqlRepairTail(Keystats.data_sql_path, Keystats.data_sql_receipt)
			: KL_DataSqlCutHalfBatch(Keystats.data_sql_path)
		if Discarded
			try LoggerWarn("Keystats",
				"Discarded {1} byte(s) of an interrupted data.sql append; the journal replays them.",
				Discarded)
		return true
	} catch as Err {
		try LoggerError("Keystats", "data.sql is not writable: {1}.", Err.Message)
		return false
	}
}

; A failed compensation retains the native writer, not just its pathname. A
; replacement file must never inherit a truncate boundary from the old owner.
_KL_RepairDataSqlAppend(Path, FlushFn := 0) {
	global _KL_SQL_APPEND_DEBTS
	Key := StrLower(Path)
	PreviousCritical := Critical("On")
	try {
		if !_KL_SQL_APPEND_DEBTS.Has(Key)
			return true
		Debt := _KL_SQL_APPEND_DEBTS[Key]
		if Debt.Repairing
			return false
		Debt.Repairing := true
	} finally {
		Critical(PreviousCritical)
	}
	RepairCritical := Critical("Off")
	try {
		if !KL_RollbackDataSqlAppend(Debt.File, Debt.Boundary, FlushFn)
			return false
		Debt.File.Close()
		PreviousCritical := Critical("On")
		try _KL_SQL_APPEND_DEBTS.Delete(Key)
		finally Critical(PreviousCritical)
		return true
	} finally {
		Debt.Repairing := false
		Critical(RepairCritical)
	}
}

; Whether an append or a repair is under way. An exit that interrupted it lets it
; end first: it resumes only once OnExit has returned.
KL_DataSqlAppendActive() {
	global _KL_SQL_ACTIVE_APPENDS
	return _KL_SQL_ACTIVE_APPENDS > 0
}

; Shutdown must repair even when no new SQL batch is waiting. Claim the entire
; finite pass so reentrant shutdown cannot acknowledge a half-repaired file.
KL_DataSqlShutdownReady() {
	global _KL_SQL_APPEND_DEBTS, _KL_SQL_ACTIVE_APPENDS
	PreviousCritical := Critical("On")
	try {
		if _KL_SQL_ACTIVE_APPENDS
			return false
		Paths := []
		for Path in _KL_SQL_APPEND_DEBTS
			Paths.Push(Path)
		_KL_SQL_ACTIVE_APPENDS += 1
	} finally {
		Critical(PreviousCritical)
	}
	try {
		for Path in Paths {
			if !_KL_RepairDataSqlAppend(Path)
				return false
		}
		return _KL_SQL_APPEND_DEBTS.Count = 0
	} finally {
		PreviousCritical := Critical("On")
		try _KL_SQL_ACTIVE_APPENDS -= 1
		finally Critical(PreviousCritical)
	}
}

; Cuts a file back to the length it had before an append, through its own writer.
; @returns {Boolean} False unless the cut reached the disk.
KL_RollbackDataSqlAppend(Fh, OriginalLength, FlushFn := 0) {
	ResolvedFlush := HasMethod(FlushFn, "Call") ? FlushFn : FSFlushFileBuffers
	try {
		; Rewind the same native owner and retract its unacknowledged prefix.
		Handle := Fh.Handle
		if !DllCall("kernel32\SetFilePointerEx", "Ptr", Handle,
			"Int64", OriginalLength, "Ptr", 0, "UInt", 0, "Int")
			return false
		if !DllCall("kernel32\SetEndOfFile", "Ptr", Handle, "Int")
			return false
		return ResolvedFlush.Call(Fh) == true
	} catch {
		return false
	}
}

; Appends one complete SQL batch and does not acknowledge it until both the
; native write and the Windows cache have crossed the stable-storage boundary.
; The offset checkpoint is published only after this receipt, so a hard power
; fault can leave either a replayable old offset or a durable transaction, but
; never a durable checkpoint that skips missing SQL bytes.
KL_AppendDataSqlDurable(Path, Body, OpenFn := 0, FlushFn := 0, WriteFn := 0) {
	global _KL_SQL_APPEND_DEBTS, _KL_SQL_APPEND_OWNERS, _KL_SQL_ACTIVE_APPENDS, _KL_SQL_APPEND_RECEIPTS
	ResolvedOpen := HasMethod(OpenFn, "Call") ? OpenFn : FileOpen
	ResolvedFlush := HasMethod(FlushFn, "Call") ? FlushFn : FSFlushFileBuffers
	Key := StrLower(Path)
	PreviousCritical := Critical("On")
	try {
		; Native sharing protects file identity; this lease also protects a path
		; replaced while its original writer still owns unpublished compensation.
		if _KL_SQL_APPEND_OWNERS.Has(Key)
			throw Error("data.sql append already has an active owner")
		_KL_SQL_APPEND_OWNERS[Key] := true
		_KL_SQL_ACTIVE_APPENDS += 1
	} finally {
		Critical(PreviousCritical)
	}
	try {
		if !_KL_RepairDataSqlAppend(Path, ResolvedFlush)
			throw Error("data.sql append repair is still pending")
		; Compensation must never retract a competing writer's acknowledged bytes
		Fh := ResolvedOpen.Call(Path, "a-w", "UTF-8-RAW")
		OriginalLength := Fh.Length
		try {
			; A new-file BOM belongs to this same checked write and rollback, not
			; an implicit FileOpen buffer whose failed flush could be ignored.
			Payload := (OriginalLength = 0 ? Chr(0xFEFF) : "") . Body
			if !_FSWriteUtf8Bytes(Fh, Payload, WriteFn)
				throw Error("data.sql append was incomplete")
			if (ResolvedFlush.Call(Fh) != true)
				throw Error("data.sql stable-storage flush failed")
		} catch as Err {
			if !KL_RollbackDataSqlAppend(Fh, OriginalLength, ResolvedFlush) {
				PreviousCritical := Critical("On")
				try {
					_KL_SQL_APPEND_DEBTS[Key] := {
						File: Fh, Boundary: OriginalLength, Repairing: false}
					Fh := unset
				} finally {
					Critical(PreviousCritical)
				}
				throw Error("data.sql append rollback failed after: " . Err.Message)
			}
			throw
		}
		Snapshot := FSHandleSnapshot(Fh.Handle)
		_KL_SQL_APPEND_RECEIPTS[Key] := !Snapshot.Get("ok", false) ? 0 : Map(
			"volume", Snapshot["volume"], "index_high", Snapshot["index_high"],
			"index_low", Snapshot["index_low"], "end", Fh.Length)
		return true
	} finally {
		if IsSet(Fh)
			Fh.Close()
		PreviousCritical := Critical("On")
		try {
			_KL_SQL_APPEND_OWNERS.Delete(Key)
			_KL_SQL_ACTIVE_APPENDS -= 1
		} finally {
			Critical(PreviousCritical)
		}
	}
}
