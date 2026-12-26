; metrics/engine/journal/rollover.ahk

; ==============================================================================
; MODULE: Keystats Day Rollover
; DESCRIPTION: Owns journal drain, rotation and durable day checkpoint publication.
; ==============================================================================

; A malformed receipt must fence journal admission, never authorize deletion.
_KL_RolloverReceiptValid(Receipt, Offset) {
	if !(Receipt is Map) || !(Receipt.Get("version", 0) is Integer) || Receipt.Get("version", 0) != 1
		return false
	if !_KL_JournalDateValid(Receipt.Get("date", 0))
		return false
	Snapshot := Receipt.Get("snapshot", 0)
	if !(Snapshot is Map) || !(Offset is Integer) || Offset < 0
		return false
	Present := Snapshot.Get("present", -1)
	if !(Present is Integer) || (Present != 0 && Present != 1)
		return false
	if !Present
		return Offset = 0
	for Name in ["volume", "index_high", "index_low", "write_high", "write_low"] {
		Value := Snapshot.Get(Name, -1)
		if !(Value is Integer) || Value < 0 || Value > 0xFFFFFFFF
			return false
	}
	Size := Snapshot.Get("size", -1)
	return Size is Integer && Size = Offset
}

; Persisted day names become SQL marker text. Require a complete canonical date,
; not merely a string, while retaining the empty pre-initialization state.
_KL_JournalDateValid(Date, AllowEmpty := false) {
	if !(Date is String)
		return false
	; Both see past a NUL, where a comparison of texts ends.
	if StrLen(Date) = 0
		return AllowEmpty
	if !RegExMatch(Date, "\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z")
		return false
	; Written back from its digits, only a day of the calendar gives the same ones.
	; FormatTime would follow the user's own calendar, whose years may differ.
	Stamp := StrReplace(Date, "-")
	try return SubStr(DateAdd(Stamp, 0, "Days"), 1, 8) == Stamp
	catch
		return false
}

; Preparation publishes consumption evidence before the first destructive step.
_KL_RolloverPrepare(Token, Date) {
	_KL_JournalOwnerFor().Require(Token)
	if _KL_RolloverPending()
		return false
	try {
		KL_CloseTodayFh(Token)
		Snapshot := Map("present", 0)
		if FileExist(Keystats.today_log_path) {
			; Held until the receipt is saved: no writer may change what it names.
			Reader := FileOpen(Keystats.today_log_path, "r-w")
			; Unknown, it has none of the fields the receipt needs.
			Snapshot := FSHandleSnapshot(Reader.Handle)
			Snapshot["present"] := 1
		}
		Receipt := Map("version", 1, "date", Date, "snapshot", Snapshot)
		if !_KL_RolloverReceiptValid(Receipt, Keystats.today_log_offset)
			throw Error("Consumed checkpoint does not match rollover journal.")
		Keystats.rollover_pending := Receipt
		if !KL_SaveState() {
			Keystats.rollover_pending := 0
			return false
		}
		return true
	} catch as Err {
		try LoggerError("Keystats", "Rollover preparation refused ({1}).", Err.Message)
		return false
	} finally {
		if IsSet(Reader)
			Reader.Close()
	}
}

; FSDeleteVerified pins Candidate against replacement while this adapter read
; compares its complete identity with the original consumed receipt.
_KL_RolloverSnapshotMatches(Expected, Candidate) {
	Observed := FSReadRange(Candidate, 0, 0)
	Snapshot := Observed.Get("snapshot", Map("ok", false))
	if !Observed.Get("ok", false) || !Snapshot.Get("ok", false)
		return false
	for Name in ["volume", "index_high", "index_low", "write_high", "write_low", "size"]
		if Snapshot[Name] != Expected[Name]
			return false
	return true
}

; Called under journal ownership at startup and before a new writer is admitted.
; A missing file is recoverable only after a durable pending receipt exists.
_KL_RolloverResume(Token, BeforeDeleteFn := 0) {
	_KL_JournalOwnerFor().Require(Token)
	Receipt := _KL_RolloverPending()
	if !Receipt
		return true
	try {
		if !_KL_RolloverReceiptValid(Receipt, Keystats.today_log_offset)
			throw Error("Invalid pending rollover receipt.")
		KL_CloseTodayFh(Token)
		if FileExist(Keystats.today_log_path) {
			Reader := FileOpen(Keystats.today_log_path, "r-w")
			Expected := Receipt["snapshot"].Clone()
			if !Expected["present"]
				throw Error("Pending rollover journal appeared after its day ended.")
			; Unknown, the current file has none of these fields and is refused too.
			Current := FSHandleSnapshot(Reader.Handle)
			for Name in ["volume", "index_high", "index_low", "write_high", "write_low", "size"]
				if Current[Name] != Expected[Name]
					throw Error("Pending rollover journal identity changed.")
			; Optional native-I/O cutpoint; production performs no callback.
			if HasMethod(BeforeDeleteFn, "Call")
				BeforeDeleteFn.Call()
			Reader.Close()
			if !FSDeleteVerified(Keystats.today_log_path, _KL_RolloverSnapshotMatches.Bind(Expected))
				throw Error("Consumed rollover journal changed before deletion.")
		}
		OldDate := Keystats.today_log_date
		OldOffset := Keystats.today_log_offset
		OldContext := KLW.ctx
		OldBatch := KLW.batch
		Published := false
		try {
			Keystats.today_log_date := Receipt["date"]
			Keystats.today_log_offset := 0
			Keystats.rollover_pending := 0
			KLW_DayRolloverReset()
			Published := KL_SaveState()
			return Published
		} finally {
			if !Published {
				Keystats.today_log_date := OldDate
				Keystats.today_log_offset := OldOffset
				Keystats.rollover_pending := Receipt
				KLW.ctx := OldContext
				KLW.batch := OldBatch
			}
		}
	} catch as Err {
		try LoggerError("Keystats", "Pending rollover recovery refused ({1}).", Err.Message)
		return false
	} finally {
		if IsSet(Reader)
			Reader.Close()
	}
}

KL_DayRollover(Token := 0) {
	if !Keystats.initialized
		return Map("ok", false, "reason", "not_initialized")
	if Keystats.rollover_in_progress
		return Map("ok", false, "reason", "already_running")
	if A_IsSuspended && !Keystats._shutting_down
		return Map("ok", false, "reason", "suspended")
	Scope := _KL_JournalEnter(Token)
	if !IsObject(Scope)
		return Map("ok", false, "eof", false, "reason", "journal_unavailable")
	try {
	    if !Keystats.initialized
	        return Map("ok", false, "reason", "not_initialized")
	    if Keystats.rollover_in_progress
	        return Map("ok", false, "reason", "already_running")
	    if A_IsSuspended && !Keystats._shutting_down
	        return Map("ok", false, "reason", "suspended")

	    Keystats.rollover_in_progress := true
	    try {
	        old_date := Keystats.today_log_date
	        new_date := KL_Today()
	        if (old_date = "") {
	            Keystats.today_log_date := new_date
	            if !KL_SaveState()
	                return Map("ok", false, "reason", "state_failed")
	            return Map("ok", true, "reason", "initialised")
	        }
	        if (old_date = new_date)
	            return Map("ok", true, "reason", "already_current")

	        ; Force every bounded batch through the durable SQL + state commit.
	        ; The delete is unreachable until the reader reports EOF from a
	        ; successful ingest; a failed append/read/save leaves today.log intact.
	        loop {
	            BeforeOffset := Keystats.today_log_offset
	            ingest_result := KL_IngestOnce(true, true, Scope.Token)
	            if !ingest_result["ok"]
	                return Map("ok", false, "reason", ingest_result["reason"])
	            if ingest_result["eof"]
	                break
	            ; An unterminated final record is deliberately retained. It cannot
	            ; be completed by the resident writer before this owner yields.
	            if Keystats.today_log_offset <= BeforeOffset
	                return Map("ok", false, "reason", "journal_no_progress")
	        }

	        ; The marker joins the acknowledged ledger through the same receipt, so
	        ; the tail repair of the next boot cannot read it as an interrupted write.
	        try KL_AppendDataSqlDurable(Keystats.data_sql_path,
	            "`n-- === day rollover " . old_date . " -> " . new_date . " ===`n")
	        catch as err {
	            try LoggerError("Keystats", "Cannot write day rollover marker: {1}.",
					err.Message)
	            return Map("ok", false, "reason", "marker_failed")
	        }
	        Keystats.data_sql_receipt := KL_DataSqlAckReceipt(Keystats.data_sql_path)

	        if !_KL_RolloverPrepare(Scope.Token, new_date)
	            return Map("ok", false, "reason", "state_failed")
	        if !_KL_RolloverResume(Scope.Token)
	            return Map("ok", false, "reason", "rollover_pending")
	        return Map("ok", true, "reason", "rotated")
	    } finally {
	        Keystats.rollover_in_progress := false
	    }
	} finally {
		_KL_JournalLeave(Scope)
	}
}
