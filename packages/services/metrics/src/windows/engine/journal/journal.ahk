; metrics/engine/journal/journal.ahk

; ==============================================================================
; MODULE: Keystats Durable Journal Handoff
; DESCRIPTION:
; Moves accepted in-memory events to today.log without running SQL projection.
; This lightweight boundary remains available during continuous typing.
; ==============================================================================

#Include owner.ahk
#Include sql_append.ahk
#Include ../privacy/roi_privacy.ahk

_KL_RolloverPending() {
	return IsSet(Keystats) && Keystats.HasOwnProp("rollover_pending") ? Keystats.rollover_pending : 0
}

_KL_JournalOwnerFor(Port := 0) {
	static SharedOwner := KL_JournalOwner()
	if !(Port is Map) || !Port.Has("owner")
		return SharedOwner
	if !(Port["owner"] is KL_JournalOwner)
		throw TypeError("Journal owner must be a KL_JournalOwner instance.")
	return Port["owner"]
}

; Nested lifecycle operations borrow the same authority without releasing their
; caller's lease. Every admitted operation runs outside the caller's Critical.
_KL_JournalEnter(Token := 0, Port := 0) {
	if !IsObject(Token) && (Type(Token) != "Integer" || Token != 0)
		throw TypeError("Journal token must be an active owner token or integer zero.")
	Owner := _KL_JournalOwnerFor(Port)
	Acquired := !IsObject(Token)
	if Acquired {
		Token := Owner.Acquire()
		if !IsObject(Token)
			return 0
	} else {
		Owner.Require(Token)
		if Owner.HasDebt()
			return 0
	}
	Scope := {Owner: Owner, Token: Token, Acquired: Acquired,
		PreviousCritical: Critical("Off")}
	; Only the outer resident owner resumes rotation. Borrowed close operations
	; must not recursively start recovery, and injected fixture owners are separate.
	if Acquired && _KL_RolloverPending() && Owner = _KL_JournalOwnerFor() {
		try {
			if !_KL_RolloverResume(Token) {
				_KL_JournalLeave(Scope)
				return 0
			}
		} catch {
			_KL_JournalLeave(Scope)
			throw
		}
	}
	return Scope
}

_KL_JournalLeave(Scope) {
	try {
		if Scope.Acquired
			Scope.Owner.Release(Scope.Token)
	} finally {
		Critical(Scope.PreviousCritical)
	}
}

_KL_JournalPortFn(Port, Name, DefaultFn) {
	if !(Port is Map) or !Port.Has(Name)
		return DefaultFn
	Candidate := Port[Name]
	if !HasMethod(Candidate, "Call")
		throw TypeError("keystats journal port '" . Name . "' must be callable")
	return Candidate
}

_KL_JournalOpenDefault(Token, *) {
	return KL_OpenTodayFh(Token)
}

_KL_JournalEncodeDefault(Entry) {
	return KL_JsonEncode(KL_JournalSealEntry(Entry))
}

; The fields that hold a text, by event type, as _shared/metrics/engine/journal/
; seal.lua lists them. Under at-rest encryption today.log must not keep the
; readable copy that data.sql seals; the version 1 option seals the typing rows
; only, a vault all of them.
global KL_JOURNAL_SEALED_FIELDS := _KL_JournalSealedFields()

; The fields of that list that hold a JSON value rather than a text.
global KL_JOURNAL_JSON_FIELDS := Map("events", 1, "predictions", 1, "all_predictions", 1)

_KL_JournalSealedFields() {
	Rewrite := ["trigger", "replacement"]
	Prediction := ["context", "prediction", "predictions", "all_predictions", "deleted_text"]
	return Map("typing", ["text", "rich_text", "events"],
		"hotstring", Rewrite, "hotstring_suggested", Rewrite, "hotstring_dismissed", Rewrite,
		"hotstring_near_miss", Rewrite, "manual_typed_known_trigger", Rewrite,
		"new_trigger_candidate", ["word"], "trigger_halflife", ["trigger"],
		"llm_generation", Prediction, "llm_suggested", Prediction, "llm_dismissed", Prediction,
		"llm_accepted", Prediction)
}

; Returns the journal form of an accepted entry. With encryption on, a typing
; row's literal fields become envelopes keyed like their data.sql columns, and
; "_sealed" tells the reader to open them: a content prefix proves nothing,
; since typed text may copy an envelope. The RAM entry is never mutated.
; @param Entry {Map} Accepted event carrying its stable identity.
; @returns {Map} The entry itself, or a sealed clone.
; @throws {Error} When encryption is on but cannot seal a field; the caller
;   keeps the batch rather than writing the plaintext.
KL_JournalSealEntry(Entry) {
	if !KL_Enc_IsEnabled() || !(Entry is Map)
		return Entry
	Kind := Entry.Get("type", "")
	if !KL_JOURNAL_SEALED_FIELDS.Has(Kind) || (Kind != "typing" && !_KL_Enc_VaultPresent())
		return Entry
	Id := Entry["_event_id"]
	Sealed := Entry.Clone()
	for Name in KL_JOURNAL_SEALED_FIELDS[Kind] {
		if !Entry.Has(Name)
			continue
		Plain := KL_JOURNAL_JSON_FIELDS.Has(Name) ? KL_JsonEncode(Entry[Name]) : String(Entry[Name])
		Envelope := KL_Enc_Encrypt(Keystats.device_id, _KL_JournalSealIvId(Id, Name), Plain)
		if (Plain != "" && !KL_Enc_IsEncrypted(Envelope))
			throw Error("At-rest encryption could not seal journal field " . Name . ".")
		Sealed[Name] := Envelope
	}
	Sealed["_sealed"] := 1
	return Sealed
}

; Reopens a sealed journal row read back from today.log. A plaintext row from
; before encryption was enabled is returned unchanged.
; @param Entry {Any} Decoded JSONL record.
; @returns {Any} The record with its literal fields in clear.
; @throws {Error} When a sealed field cannot be opened on this machine.
KL_JournalUnsealEntry(Entry) {
	if !(Entry is Map) || !Entry.Has("_sealed")
		return Entry
	for Name in KL_JOURNAL_SEALED_FIELDS.Get(Entry.Get("type", ""), []) {
		if !Entry.Has(Name) || !KL_Enc_IsEncrypted(Entry[Name])
			continue
		Plain := KL_Enc_Decrypt(Entry[Name])
		if (Plain = "")
			throw Error("Sealed journal field " . Name . " cannot be opened on this machine.")
		Entry[Name] := KL_JOURNAL_JSON_FIELDS.Has(Name) ? KL_JsonDecode(Plain) : Plain
	}
	Entry.Delete("_sealed")
	return Entry
}

; The data.sql builder seals text under the event id and events_json under
; id . "j"; the journal reuses those IV inputs for the same plaintext.
_KL_JournalSealIvId(Id, Name) {
	return Name = "text" ? Id : Name = "events" ? Id . "j" : Name = "rich_text" ? Id . "r" : Id . "-" . Name
}

_KL_JournalRollbackAppend(Fh, Boundary, FlushFn := 0) {
	if !IsObject(Fh) || !IsInteger(Boundary) || Boundary < 0
		return false
	try {
		ResolvedFlush := HasMethod(FlushFn, "Call") ? FlushFn : KL_FlushTodayFh
		Handle := Fh.Handle
		NewPosition := 0
		if !DllCall("kernel32\SetFilePointerEx", "Ptr", Handle,
			"Int64", Boundary, "Int64*", &NewPosition, "UInt", 0, "Int")
			return false
		if (NewPosition != Boundary)
			return false
		if !DllCall("kernel32\SetEndOfFile", "Ptr", Handle, "Int")
			return false
		return ResolvedFlush.Call(Fh) == true
	} catch {
		return false
	}
}

_KL_JournalAppendDefault(Fh, Line, WriteFn := 0) {
	Boundary := Fh.Pos
	; The batch owner compensates any native prefix, including a new-file BOM.
	; AHK's text buffer cannot provide evidence that Windows accepted the bytes.
	Payload := (Boundary = 0 ? Chr(0xFEFF) : "") . Line . "`n"
	return _FSWriteUtf8Bytes(Fh, Payload, WriteFn)
}

_KL_JournalFlushDefault(Fh) {
	return KL_FlushTodayFh(Fh)
}

_KL_JournalRestoreSnapshot(Snapshot, StartIndex := 1) {
	PreviousCritical := Critical("On")
	try {
		InsertIndex := 1
		loop Snapshot.Length - StartIndex + 1 {
			SnapshotIndex := StartIndex + A_Index - 1
			if KL_Roi_KeepPendingEntry(Snapshot[SnapshotIndex]) {
				Keystats._pending_entries.InsertAt(InsertIndex, Snapshot[SnapshotIndex])
				InsertIndex += 1
			}
		}
	} finally {
		Critical(PreviousCritical)
	}
}

_KL_JournalEndsWithNewline(Path, Length) {
	Fh := false
	try {
		Fh := FileOpen(Path, "r")
		if !IsObject(Fh) or Length = 0
			return true
		Fh.Seek(Length - 1, 0)
		Byte := Buffer(1)
		return Fh.RawRead(Byte, 1) = 1 && NumGet(Byte, 0, "UChar") = 0x0A
	} finally {
		if IsObject(Fh)
			try Fh.Close()
	}
}

; Malformed JSON may be skipped by the generic line reader. A complete typed
; event with a nonnumeric reserved identity must instead retain its checkpoint
; The refusal stays outside that decoder's deliberately contained exceptions
_KL_JournalDecodeIdentity(Refusal, Line) {
	Entry := KL_JsonDecode(Line)
	if Entry is Map && Entry.Has("type") && Entry.Has("_event_id") {
		Numeric := false
		try Numeric := JsonObjectMemberSpans(Line)["_event_id"]["kind"] = "number"
		finally {
			if !Numeric
				Refusal["invalid"] := true
		}
	}
	; A sealed row that cannot be opened is complete but unreadable: skipping it
	; as malformed would acknowledge typed text that never reached data.sql.
	try return KL_JournalUnsealEntry(Entry)
	catch as Err {
		Refusal["sealed"] := Err.Message
		return Entry
	}
}

_KL_ReadJournalEvents(Path, Offset, MaxLines) {
	Refusal := Map("invalid", false, "sealed", "")
	Read := _KL_JournalReadLines(Path, Offset, MaxLines, _KL_JournalDecodeIdentity.Bind(Refusal))
	if Refusal["invalid"] {
		LoggerError("Keystats", "Journal reserved event identity is not a JSON number; checkpoint unchanged.")
		return Map("ok", false, "offset", Offset, "entries", [], "eof", false)
	}
	if (Refusal["sealed"] != "") {
		LoggerError("Keystats", "{1} Checkpoint unchanged.", Refusal["sealed"])
		return Map("ok", false, "offset", Offset, "entries", [], "eof", false)
	}
	return Read
}

; Reads only newline-owned JSONL records. A final unterminated record may still
; be in flight, so its starting offset remains the checkpoint until a later read
; observes the delimiter. Malformed interior records are already complete and
; may be skipped without pinning the journal forever.
_KL_JournalReadLines(Path, Offset, MaxLines, DecodeFn) {
	if !HasMethod(DecodeFn, "Call")
		throw TypeError("keystats journal decoder must be callable")
	Fh := false
	try {
		if Type(Offset) != "Integer" || Offset < 0
			throw ValueError("Journal checkpoint must be a nonnegative byte offset")
		if !FileExist(Path) {
			if Offset != 0
				throw ValueError("Journal checkpoint exceeds missing journal")
			return Map("ok", true, "offset", Offset, "entries", [], "eof", true)
		}
		Fh := FileOpen(Path, "r", "UTF-8")
		if !IsObject(Fh)
			return Map("ok", false, "offset", Offset, "entries", [], "eof", false)
		SnapshotLength := Fh.Length
		; EOF authorizes rollover cleanup. A stale checkpoint cannot prove that
		; the remaining journal was consumed, and resetting it would replay rows.
		if Offset > SnapshotLength
			throw ValueError("Journal checkpoint exceeds journal length")
		InitialPosition := Fh.Pos
		; A checkpoint is either the initial text position or follows a complete
		; JSONL delimiter. Starting inside a record makes its suffix undecodable
		; and would silently acknowledge the omitted event as malformed JSON.
		if Offset != 0 && Offset != InitialPosition {
			Fh.Seek(Offset - 1, 0)
			Byte := Buffer(1)
			if Fh.Pos != Offset - 1 || Fh.RawRead(Byte, 1) != 1 || NumGet(Byte, 0, "UChar") != 0x0A
				throw ValueError("Journal checkpoint is not at a record boundary")
		}
		; FileOpen already consumed an optional UTF-8 BOM. Seeking back to zero
		; exposes it to the JSON decoder and silently discards the first record.
		Position := Offset = 0 ? InitialPosition : Offset
		Fh.Seek(Position, 0)
		if Fh.Pos != Position
			throw Error("Cannot seek to journal checkpoint")
		Entries := []
		Lines := 0
		Checkpoint := Fh.Pos
		IncompleteTail := false
		; ReadLine splits long records at its character limit. Frame UTF-8 bytes
		; first so neither that limit nor a split code point acknowledges a fragment.
		Chunk := Buffer(65536)
		Available := 0
		Cursor := 0
		Record := Buffer(0)
		while (Lines < MaxLines && Checkpoint < SnapshotLength) {
			RecordLength := 0
			Complete := false
			loop {
				if Cursor = Available {
					if Fh.Pos >= SnapshotLength
						break
					Available := Fh.RawRead(Chunk, Min(Chunk.Size, SnapshotLength - Fh.Pos))
					Cursor := 0
					if Available = 0
						throw Error("Journal read made no forward progress")
				}
				Start := Chunk.Ptr + Cursor
				Delimiter := DllCall("msvcrt\memchr", "Ptr", Start, "Int", 10,
					"UPtr", Available - Cursor, "CDecl Ptr")
				Span := Delimiter ? Delimiter - Start : Available - Cursor
				if Record.Size < RecordLength + Span
					Record.Size := Max(RecordLength + Span, Record.Size * 2)
				if Span
					DllCall("ntdll\RtlMoveMemory", "Ptr", Record.Ptr + RecordLength,
						"Ptr", Start, "UPtr", Span)
				RecordLength += Span
				Cursor += Span
				if Delimiter {
					Cursor += 1
					Complete := true
					break
				}
			}
			if !Complete {
				IncompleteTail := true
				break
			}
			Checkpoint := Fh.Pos - Available + Cursor
			; Every complete record costs work, including blank and malformed lines.
			Lines += 1
			; StrGet truncates at NUL even with an explicit byte count. Such a
			; record is malformed JSON, not a valid prefix followed by hidden bytes.
			if RecordLength && DllCall("msvcrt\memchr", "Ptr", Record.Ptr, "Int", 0,
				"UPtr", RecordLength, "CDecl Ptr") {
				continue
			}
			if RecordLength && NumGet(Record, RecordLength - 1, "UChar") = 13
				RecordLength -= 1
			Line := RecordLength ? StrGet(Record, RecordLength, "UTF-8") : ""
			if (Line = "")
				continue
			try {
				Entry := DecodeFn.Call(Line)
				if (Entry is Map && Entry.Has("type"))
					Entries.Push(Entry)
			}
		}
		return Map("ok", true, "offset", Checkpoint, "entries", Entries,
			"eof", Checkpoint >= SnapshotLength && !IncompleteTail)
	} catch as Err {
		try LoggerError("Keystats", "Cannot read today.log for ingest: {1}.",
			Err.Message)
		return Map("ok", false, "offset", Offset, "entries", [], "eof", false)
	} finally {
		if IsObject(Fh)
			try Fh.Close()
	}
}

; Proves the current typing buffer and pending queue are durable while OnExit is
; still reversible. A detached flush keeps its only snapshot in the interrupted
; thread, so its latch must be checked before attempting this handoff. Any I/O
; failure restores the queue and refuses shutdown before producers are stopped.
; Reason names the refusal for the shutdown log; KL_FlushRefusalSettles tells the
; ones that settle on their own from persistence debt.
KL_FlushShutdownReady(Port := 0, FlushBufferFn := KL_FlushBuffer, &Reason := "") {
	Reason := ""
	PreviousCritical := Critical("On")
	try {
		if Keystats._flush_in_progress {
			Reason := "flush_in_progress"
			return false
		}
		if KL_DataSqlAppendActive() {
			Reason := "sql_append_in_progress"
			return false
		}
	} finally {
		Critical(PreviousCritical)
	}
	if !KL_DataSqlShutdownReady() {
		Reason := "sql_append_debt"
		return false
	}
	; No persistence owner exists before KL_Init. Only a genuinely empty owner
	; may exit here; failed initialization with accepted data still refuses.
	if !Keystats.initialized {
		Reason := "uninitialized_owner_debt"
		Empty := Keystats.buffer_events.Length = 0 && Keystats.buffer_text = ""
			&& Keystats.rich_chunks.Length = 0 && Keystats.session_clicks = 0
			&& Keystats.session_scrolls = 0 && Keystats.mouse_distance = 0
			&& Keystats._retry_snapshots.Length = 0 && Keystats._pending_entries.Length = 0
			&& !_KL_RolloverPending() && !IsObject(_KL_JournalOwnerFor(Port)._Token)
			&& !_KL_JournalOwnerFor(Port).HasDebt()
		if Empty
			Reason := ""
		return Empty
	}
	; Typing the privacy filter refuses is dropped for good, which leaves nothing to
	; save: each turn drops one snapshot at least, and what waited behind it is next.
	loop {
		FlushComplete := false, Dropped := false
		try FlushComplete := FlushBufferFn.Call(, , , &Dropped) = true
	} until FlushComplete || !Dropped
	if !FlushComplete {
		Reason := "buffer_flush_failed"
		return false
	}
	JournalResult := _KL_JournalPendingEntries(Port)
	if JournalResult["ok"] = true
		return true
	Reason := JournalResult.Get("reason", "journal_failed")
	return false
}

; Whether a refusal of KL_FlushShutdownReady ends by itself, once the thread that
; the exit interrupted resumes.
KL_FlushRefusalSettles(Reason) {
	return Reason == "flush_in_progress" || Reason == "sql_append_in_progress" || Reason == "journal_busy"
}

; True once no detached flush, SQL append or journal handoff holds persistence: what
; the refusals of KL_FlushRefusalSettles wait for.
KL_FlushHandoffSettled(Port := 0) {
	PreviousCritical := Critical("On")
	try return !Keystats._flush_in_progress && !KL_DataSqlAppendActive()
		&& !IsObject(_KL_JournalOwnerFor(Port)._Token)
	finally Critical(PreviousCritical)
}

; Calls OnSettled once the flush handoff settles, polling every PollMs, or
; OnExpired when A_TickCount reaches DeadlineTick first. Exactly one of them
; runs, once. ArmFn(Callback, DelayMs) schedules the next poll. SettledFn replaces
; the keystats question for the shutdown's other gates that settle by themselves.
KL_AwaitFlushHandoff(OnSettled, OnExpired, DeadlineTick, PollMs, ArmFn := TimerArmOneShotMs, Port := 0, SettledFn := 0) {
	if (HasMethod(SettledFn, "Call") ? SettledFn.Call() : KL_FlushHandoffSettled(Port))
		return OnSettled.Call()
	if (A_TickCount >= DeadlineTick)
		return OnExpired.Call()
	ArmFn.Call(KL_AwaitFlushHandoff.Bind(OnSettled, OnExpired, DeadlineTick, PollMs, ArmFn, Port, SettledFn), PollMs)
}

; Publishes the current RAM queue to the append-only JSONL journal. A true
; result proves every detached entry crossed the OS-visible flush boundary.
; Failed or unflushed entries are restored ahead of entries accepted while the
; handoff was running, preserving event order without holding Critical over I/O.
_KL_JournalPendingEntries(Port := 0, Token := 0) {
	Scope := _KL_JournalEnter(Token, Port)
	if !IsObject(Scope)
		return Map("ok", false, "journaled", 0,
			"reason", _KL_JournalOwnerFor(Port).HasDebt() ? "journal_repair_pending" : "journal_busy")
	try return _KL_JournalPendingEntriesOwned(Port, Scope.Owner, Scope.Token)
	finally _KL_JournalLeave(Scope)
}

_KL_JournalPendingEntriesOwned(Port, Owner, Token) {
	OpenFn := _KL_JournalPortFn(Port, "open", _KL_JournalOpenDefault.Bind(Token))
	EncodeFn := _KL_JournalPortFn(Port, "encode", _KL_JournalEncodeDefault)
	AppendFn := _KL_JournalPortFn(Port, "append", _KL_JournalAppendDefault)
	FlushFn := _KL_JournalPortFn(Port, "flush", _KL_JournalFlushDefault)
	PositionFn := _KL_JournalPortFn(Port, "position", (Fh) => Fh.Pos)
	RollbackFn := _KL_JournalPortFn(Port, "rollback",
		(Fh, Boundary) => _KL_JournalRollbackAppend(Fh, Boundary, FlushFn))
	PreviousCritical := Critical("On")
	try {
		Snapshot := KL_Roi_PreparePending(Keystats._pending_entries)
		Keystats._pending_entries := []
	} finally {
		Critical(PreviousCritical)
	}
	if (Snapshot.Length = 0)
		return Map("ok", true, "journaled", 0)

	try {
		Fh := OpenFn.Call()
		BatchStart := PositionFn.Call(Fh)
		if Type(BatchStart) != "Integer" || BatchStart < 0
			throw ValueError("Journal position must be a nonnegative byte boundary.")
	}
	catch as Err {
		_KL_JournalRestoreSnapshot(Snapshot)
		try LoggerError("Keystats", "Cannot open today.log for durable handoff: {1}.",
			Err.Message)
		return Map("ok", false, "journaled", 0, "reason", "open_failed")
	}

	Journaled := 0
	try {
		Index := 1
		while Index <= Snapshot.Length {
			Entry := Snapshot[Index]
			Line := StrReplace(EncodeFn.Call(Entry), "`n", "\n")
			Line := StrReplace(Line, "`r", "")
			if !KL_Roi_ClaimTextAppend(Entry) {
				Snapshot.RemoveAt(Index)
				continue
			}
			if !AppendFn.Call(Fh, Line)
				throw Error("journal append port rejected the line")
			Journaled += 1
			Index += 1
		}
	} catch as Err {
		Repaired := Owner.Rollback(Token, Fh, BatchStart,
			KL_Roi_RepairTextAppends.Bind(Snapshot, RollbackFn))
		_KL_JournalRestoreSnapshot(Snapshot)
		try LoggerError("Keystats",
			"Journal append failed; batch retained (rollback={1}, error_type={2}, accepted_lines={3}, queued_lines={4}, native_code={5}).",
			Repaired, Type(Err), Journaled, Snapshot.Length, Err is OSError ? Err.Number : 0)
		return Map("ok", false, "journaled", 0,
			"reason", Repaired ? "append_failed" : "journal_repair_pending")
	}

	Flushed := false
	try Flushed := FlushFn.Call(Fh) = true
	if !Flushed {
		Repaired := Owner.Rollback(Token, Fh, BatchStart,
			KL_Roi_RepairTextAppends.Bind(Snapshot, RollbackFn))
		_KL_JournalRestoreSnapshot(Snapshot)
		try LoggerError("Keystats",
			"Journal flush failed; batch retained (rollback={1}, queued_lines={2}).",
			Repaired, Snapshot.Length)
		return Map("ok", false, "journaled", 0,
			"reason", Repaired ? "flush_failed" : "journal_repair_pending")
	}
	KL_Roi_SettleTextAppends(Snapshot, true)
	return Map("ok", true, "journaled", Journaled)
}
