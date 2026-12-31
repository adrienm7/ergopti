; metrics/engine/journal/ingest.ahk

; ==============================================================================
; MODULE: Keystats Journal Ingestion
; DESCRIPTION:
; Converts durable journal batches into SQL and publishes the consumed offset.
; Definitions remain hook-free for native failure and retry integration tests.
; ==============================================================================

#Include ../constants.ahk
#Include maintenance.ahk
#Include ../privacy/ledger_purge.ahk

; Reject malformed allocation/checkpoint fields before publishing any of them.
; Startup then recovers historical identities without trusting a partial state.
KL_LoadState() {
	; Until the file says otherwise, a purge may be left to finish.
	Keystats.ledger_purge := KLLedgerPurge.UNKNOWN
	; A file that is absent, unreadable or no JSON object throws, a missing field too.
	try {
		Source := FileRead(Keystats.state_json_path, "UTF-8")
		State := KL_JsonDecode(Source)
		; Even an invalid surrounding state cannot erase a pending rotation: what is
		; no receipt fences admission until a valid one is loaded.
		if State.Has("rollover_pending")
			Keystats.rollover_pending := "unread"
		; AHK aliases JSON booleans to Integers. Only numeric source members
		; may authorize identity recovery or publish a journal byte checkpoint.
		Members := JsonObjectMemberSpans(Source)
		if Members["next_event_id"]["kind"] != "number"
			|| !(State["next_event_id"] is Integer) || State["next_event_id"] <= 0
			return false
		if State.Has("today_log_offset")
			&& (Members["today_log_offset"]["kind"] != "number"
				|| !(State["today_log_offset"] is Integer) || State["today_log_offset"] < 0)
			return false
		if State.Has("data_sql_receipt") && !_KL_DataSqlReceiptValid(State["data_sql_receipt"])
			return false
		if State.Has("today_log_date") && !_KL_JournalDateValid(State["today_log_date"], true)
			return false
		if State.Has("rollover_pending")
			&& (!State.Has("today_log_date") || !_KL_RolloverReceiptValid(
				State["rollover_pending"], State["today_log_offset"]))
			return false
		Keystats.next_event_id := State["next_event_id"]
		if State.Has("today_log_offset")
			Keystats.today_log_offset := State["today_log_offset"]
		Keystats.data_sql_receipt := State.Get("data_sql_receipt", 0)
		Keystats.ledger_purge := KL_LedgerPurge_Load(State)
		if State.Has("today_log_date")
			Keystats.today_log_date := State["today_log_date"]
		Keystats.rollover_pending := State.Get("rollover_pending", 0)
		return true
	}
	return false
}

; Removes from a state file the last characters typed in each application, which an older
; version kept there in clear, and what an unfinished write of it left.
; One that cannot be read may hold them as well. It is worth no more than a missing one,
; whose positions are found again in the history, so it is removed.
; @param Path {String} A state.json of this computer.
; @returns {Boolean} True when none is left.
; @throws {Error} When it cannot be written.
KL_ForgetTypedState(Path) {
	Gone := _KLPF_DropLeftWrites(Path)
	if !FSExists(Path)
		return Gone
	Text := FSRead(Path)
	if !(Text is String)
		return false
	State := KL_JsonDecode(Text)
	Readable := State is Map && State.Count > 0
	if Readable && !State.Has("ngram_ctx")
		return Gone
	; An open journal knows newer positions than its file.
	if Keystats.initialized && Path = Keystats.state_json_path
		return KL_SaveState() && Gone
	if !Readable {
		LoggerWarn("Keystats", "The journal state cannot be read and is removed: its positions are found again in the history.")
		return FSDelete(Path) && Gone
	}
	State.Delete("ngram_ctx")
	KL_WriteAtomic(Path, KL_JsonEncode(State))
	LoggerInfo("Keystats", "The characters an older version kept in the journal state are removed.")
	return Gone
}

; Holds nothing typed: the words are read again from the rows.
KL_SaveState() {
    s := Map(
        "next_event_id",    Keystats.next_event_id,
        "today_log_offset", Keystats.today_log_offset,
        "today_log_date",   Keystats.today_log_date
    )
    if Keystats.data_sql_receipt
        s["data_sql_receipt"] := Keystats.data_sql_receipt
    s["ledger_purge"] := Keystats.ledger_purge
    ; Best-effort: a transient antivirus / indexer lock on state.json must
    ; not propagate up the timer stack and kill the ingest tick. The next
    ; KL_SaveState a few seconds later will retry on a fresh write.
    try {
        Pending := _KL_RolloverPending()
        if Pending {
            if !_KL_RolloverReceiptValid(Pending, Keystats.today_log_offset)
                throw Error("Cannot persist an invalid pending rollover receipt.")
            s["rollover_pending"] := Pending
        }
        KL_WriteAtomic(Keystats.state_json_path, KL_JsonEncode(s))
        return true
    } catch as e {
        try LoggerWarn("Keystats",
            "KL_SaveState: KL_WriteAtomic failed ('{1}') — will retry next tick.",
            e.Message)
        return false
    }
}

; Restore only entries without a complete journal record. Logged entries are
; recovered from the unchanged offset, and requeuing them would duplicate them.
_KL_IngestRequeueUnwritten(Snapshot, LoggedCount) {
	if !(LoggedCount is Integer) || LoggedCount < 0 || LoggedCount > Snapshot.Length
		throw ValueError("Invalid journaled entry count during ingestion recovery.")
	PreviousCritical := Critical("On")
	try {
		Loop Snapshot.Length - LoggedCount
			Keystats._pending_entries.InsertAt(A_Index, Snapshot[LoggedCount + A_Index])
	} finally Critical(PreviousCritical)
	return Snapshot.Length - LoggedCount
}

KL_ReadNewTodayLog(Token := 0) {
	Scope := _KL_JournalEnter(Token)
	if !IsObject(Scope)
		return _KL_JournalUnread(Keystats.today_log_offset)
	try {
	    ; Flush the writer's pending buffer so the reader sees every line that
	    ; the hot path appended since the last tick — without this, in-flight
	    ; events stay invisible until OS buffer pressure forces a flush. The
	    ; reader below opens its own handle and can only ever see what the OS
	    ; actually holds, so this has to be a real flush (see KL_FlushTodayFh).
	    if _KL_TodayFhIsOpen() && !KL_FlushTodayFh(Keystats._today_fh)
	        return _KL_JournalUnread(Keystats.today_log_offset)
		return _KL_ReadJournalEvents(Keystats.today_log_path,
			Keystats.today_log_offset, KeystatsConst.INGEST_BATCH_LINES)
	} finally {
		_KL_JournalLeave(Scope)
	}
}

; Whether a typing burst's durable handoff to today.log is due. The first burst
; journals at once; later ones wait typing_journal_interval_ms after the last
; handoff or committed ingest, which bounds the RAM-only window of sustained
; typing without a flush round trip on every ingest tick.
; @param NowTick {Integer} A_TickCount of the tick asking.
; @returns {Boolean} True when the pending entries must be journaled now.
_KL_TypingJournalDue(NowTick) {
	Last := Keystats._journal_handoff_tick
	return Last = 0
		|| ((NowTick - Last) & 0xFFFFFFFF) >= TimingsGet("keystats", "typing_journal_interval_ms")
}

; Records whether the last committed pass read today.log to its end, keyed by
; the journal date so a rollover's fresh file is never taken as drained.
; @param SourceEof {Boolean} Whether the reader reached the end of today.log.
_KL_IngestNoteDrained(SourceEof) {
	Keystats._ingest_drained_mark := SourceEof
		? Keystats.today_log_date . "@" . Keystats.today_log_offset : ""
}

; Whether today.log holds nothing the last pass did not commit. This process is
; the file's only writer: with no pending entry, no line appended since (the
; append handle still sits at the committed offset) and the same journal date,
; reading it again can only find what was already ingested.
; @returns {Boolean} True when an idle tick has no file work to do.
_KL_IngestJournalDrained() {
	if Keystats._pending_entries.Length
		return false
	if Keystats._ingest_drained_mark != Keystats.today_log_date . "@" . Keystats.today_log_offset
		return false
	if _KL_TodayFhIsOpen()
		return Keystats._today_fh.Pos = Keystats.today_log_offset
	return true
}

KL_IngestOnce(force := false, rollover_owned := false, Token := 0) {
	; Admission can repair disk state, so paused or inactive timers refuse first.
	; Recheck inside the scope because repair itself is interruptible.
	if !Keystats.initialized
		return Map("ok", false, "eof", false, "reason", "not_initialized")
	if A_IsSuspended && !Keystats._shutting_down
		return Map("ok", false, "eof", false, "reason", "suspended")
	if (IsSet(KL_Mig_IsActive) && KL_Mig_IsActive() && !Keystats._shutting_down)
		return Map("ok", false, "eof", false, "reason", "migrating")
	Scope := _KL_JournalEnter(Token)
	if !IsObject(Scope)
		return Map("ok", false, "eof", false, "reason", "journal_unavailable")
	try {
	    if !Keystats.initialized
	        return Map("ok", false, "eof", false, "reason", "not_initialized")
	    ; Never run the ingest tick while the driver is paused. No new events
	    ; are written during suspension (KL_AppendLog is guarded), so the tick
	    ; would do redundant I/O; more importantly, running the heavy FileAppend
	    ; + live-push while suspended violates the pause invariant.
	    if A_IsSuspended && !Keystats._shutting_down
	        return Map("ok", false, "eof", false, "reason", "suspended")
	    ; Hold off while the at-rest migration is rewriting data.sql. It publishes the
	    ; converted ledger with a single move, and an append landing between its last
	    ; read and that move would be overwritten and lost for good. Deferring is
	    ; free: today.log is the durable buffer and keeps accepting events, exactly as
	    ; during the typing-burst deferral below.
	    if (IsSet(KL_Mig_IsActive) && KL_Mig_IsActive() && !Keystats._shutting_down)
	        return Map("ok", false, "eof", false, "reason", "migrating")
	    ; The ingest timer can beat the midnight timer. Only the rollover
	    ; transaction owns a date change: never publish a new-day journal row into
	    ; yesterday's file merely because SQL is deferred during active typing.
	    if (!rollover_owned && Keystats.today_log_date != "" && Keystats.today_log_date != KL_Today())
	        return KL_DayRollover(Scope.Token)
	    if (Keystats.today_log_date = "")
	        Keystats.today_log_date := KL_Today()

	    ; Guard against running the heavy SQL/I/O path during a typing burst.
	    ; Moved BEFORE the pending-entries drain so we never clear _pending_entries
	    ; from RAM and then defer — that would leave entries on disk only, where
	    ; KL_JsonDecode is a no-op on 64-bit and entries are silently lost.
	    ; Bypasses on _shutting_down for the same reason the suspend guard above
	    ; does: deferring only works while a next tick still exists. At shutdown
	    ; there is none, so "defer" means "discard" — and _pending_entries lives in
	    ; RAM only, so quitting or reloading within INGEST_IDLE_MS of a keystroke
	    ; used to throw away the whole closing batch (session_end, idle_end, the
	    ; final roi_snapshot), leaving events_session with an unpaired session_start.
	    if (!force and !Keystats._shutting_down and IsSet(KLHook) and KLHook.last_tick != 0 and (A_TickCount - KLHook.last_tick) & 0xFFFFFFFF < KeystatsConst.INGEST_IDLE_MS) {
			; The durable handoff ends in FlushFileBuffers, a round trip to the
			; server when the configuration folder is a network share, and it ran
			; on every tick of a typing burst. Debounced, sustained typing still
			; reaches today.log within typing_journal_interval_ms.
			if !_KL_TypingJournalDue(A_TickCount)
				return Map("ok", true, "eof", false, "reason", "typing_debounced",
					"journaled", 0)
			JournalResult := _KL_JournalPendingEntries(0, Scope.Token)
			if !JournalResult["ok"]
				return Map("ok", false, "eof", false,
					"reason", JournalResult["reason"])
			Keystats._journal_handoff_tick := A_TickCount
			return Map("ok", true, "eof", false, "reason", "typing",
				"journaled", JournalResult["journaled"])
		}
		KL_SetAside_TakeBack(Keystats.today_log_path, () => _KL_JournalPendingEntries(0, Scope.Token))
		; Nothing new since the last pass reached the end of today.log: no file is
		; flushed, opened or read. The idle tick used to do all three every five
		; seconds, each one a network round trip on a remote configuration folder.
		if (!force && !Keystats._shutting_down && _KL_IngestJournalDrained())
			return Map("ok", true, "eof", true, "reason", "already_current",
				"committed_offset", Keystats.today_log_offset)
	    ; Prefer the in-RAM queue when available — it sidesteps KL_JsonDecode
	    ; entirely (COM ScriptControl is x86-only and silently empties Maps
	    ; on 64-bit hosts). The JSONL pass is still used to drain anything
	    ; that landed on disk while this process was not running.
	    read_result := KL_ReadNewTodayLog(Scope.Token)
	    if !read_result["ok"]
	        return Map("ok", false, "eof", false, "reason", "read_failed")
	    new_offset := read_result["offset"]
	    entries    := read_result["entries"]
	    source_eof := read_result["eof"]
		; Only drain the RAM queue once the reader has caught up with today.log.
		; KL_ReadNewTodayLog caps every pass at INGEST_BATCH_LINES, so while a
		; backlog remains the append handle sits far past the reader's bookmark.
		; Draining anyway forced a choice between two silent corruptions: publish
		; the writer's position and every unread line is skipped for good (worse,
		; KL_DayRollover then deletes today.log), or publish the reader's bookmark
		; and the lines just appended are read back on a later tick and inserted a
		; second time under a freshly allocated event id. Holding the queue in RAM
		; for the few ticks the backlog needs avoids both; it is bounded because
		; each pass advances the bookmark by up to INGEST_BATCH_LINES.
		;
		; Atomically snapshot and clear _pending_entries under Critical so the
		; keystroke hook cannot Push a new entry between our Length check and
		; the := [] reset — without this, entries pushed after the Length check
		; but before the clear are silently dropped, never reaching data.sql.
		pending_snapshot := []
		if source_eof {
			previous_critical := Critical("On")
			try {
				pending_snapshot := Keystats._pending_entries
				Keystats._pending_entries := []
			} finally {
				Critical(previous_critical)
			}
		}

		; Write pending events to disk now, off the hot path. Track the completed
		; JSONL lines precisely: on a later data.sql failure, completed lines are
		; already recoverable from the old offset and must NOT also be re-queued.
		pending_logged_count := 0
		if (pending_snapshot.Length > 0) {
			; Opening today.log must honour the same failure transaction as the
			; data.sql append below. FileOpen THROWS OSError in v2 — it never returns
			; a falsy handle — so a bare call aborted the timer thread right here,
			; after _pending_entries had already been snapshot-and-cleared above.
			; pending_snapshot is a local, so those keystrokes were simply gone: no
			; requeue, no offset rollback, and the global error net only logs and
			; returns, it does not resume the aborted callback. Unlike the data.sql
			; path there is no disk copy to recover from — KL_AppendLog pushes to
			; _pending_entries only — so the snapshot is the sole copy.
			try {
				fh := KL_OpenTodayFh(Scope.Token)
				batch_start := fh.Pos
			} catch as err {
				; Nothing reached today.log, so the ENTIRE snapshot returns to RAM.
				_KL_JournalRestoreSnapshot(pending_snapshot)
				; Leave today_log_offset alone so the next tick retries the same chunk.
				try LoggerError("Keystats",
					"Cannot open today.log: {1}; {2} pending entry(ies) re-queued.",
					err.Message, pending_snapshot.Length)
				return Map("ok", false, "eof", false, "reason", "today_log_open_failed")
			}
			append_failed := false
			for e in pending_snapshot {
				try {
					; The same sealing encoder as the durable handoff: one journal form.
					line := _KL_JournalEncodeDefault(e)
					if !_KL_JournalAppendDefault(fh, line)
						throw Error("today.log append was incomplete")
					pending_logged_count += 1
				} catch as err {
					append_failed := true
					try LoggerError("Keystats",
						"Cannot append pending keystats event to today.log: {1}.",
						err.Message)
					break
				}
			}
			if append_failed {
				rollback_ok := Scope.Owner.Rollback(Scope.Token, fh, batch_start,
					_KL_JournalRollbackAppend)
				_KL_JournalRestoreSnapshot(pending_snapshot)
				try LoggerError("Keystats",
					"Journal append failed; batch retained (rollback={1}, queued_lines={2}).",
					rollback_ok, pending_snapshot.Length)
				return Map("ok", false, "eof", false,
					"reason", rollback_ok ? "today_log_append_failed" : "journal_repair_pending")
			}

			; Advance the success path past the JSONL lines just written. On an SQL
			; failure the old offset is deliberately retained, so those same lines
			; are read once from disk on the following tick. The flush is what makes
			; fh.Pos trustworthy here: without it the position counts bytes still
			; sitting in AHK's write buffer, so the committed offset named a byte
			; that did not exist in the file yet. Reaching this line at all implies
			; source_eof, so the writer's position and the reader's bookmark agree.
			if !KL_FlushTodayFh(fh) {
				rollback_ok := Scope.Owner.Rollback(Scope.Token, fh, batch_start,
					_KL_JournalRollbackAppend)
				_KL_JournalRestoreSnapshot(pending_snapshot)
				try LoggerError("Keystats",
					"Cannot durably flush today.log; batch retained in RAM (rollback={1}).",
					rollback_ok)
				return Map("ok", false, "eof", false,
					"reason", rollback_ok ? "today_log_flush_failed" : "journal_repair_pending")
			}
			new_offset := fh.Pos
		}

		for _, e in pending_snapshot
			entries.Push(e)

		if (entries.Length = 0) {
			; Still advance today_log_offset so the cold-replay window keeps
			; shrinking even when no entries were decodable on disk.
			if (new_offset != Keystats.today_log_offset) {
				old_offset := Keystats.today_log_offset
				Keystats.today_log_offset := new_offset
				if !KL_SaveState() {
					Keystats.today_log_offset := old_offset
					return Map("ok", false, "eof", false, "reason", "state_failed")
				}
			}
			_KL_IngestNoteDrained(source_eof)
			return Map("ok", true, "eof", source_eof,
				"committed_offset", Keystats.today_log_offset)
		}

	    ; Heavy part: SQL conversion and data.sql FileAppend.
	    ; The keyboard-idle guard that defers this work during typing bursts is now
	    ; at the very top of this function (before the pending-entries drain) so that
	    ; we never clear _pending_entries from RAM and then return without persisting
	    ; to SQL — which would silently lose events on 64-bit hosts where KL_JsonDecode
	    ; is a no-op.
	    statements := []
		try {
			for _, entry in entries {
				for _, sql in KL_BuildInserts(entry)
					statements.Push(sql)
			}
		} catch as Err {
			Requeued := _KL_IngestRequeueUnwritten(pending_snapshot, pending_logged_count)
			; Builder errors can contain external values. Report the failure class
			; and ownership counts without copying the event or exception text.
			try LoggerError("Keystats",
				"SQL conversion failed ({1}); journal offset unchanged, {2} unwritten pending entry(ies) re-queued.",
				Type(Err), Requeued)
			return Map("ok", false, "eof", false, "reason", "sql_conversion_failed")
		}
	    ; Only raw events reach data.sql — never the walker's aggregate UPSERTs,
	    ; which used to make the file grow ~140 MB/day. Every derived aggregate is
	    ; projected out-of-process instead (see the walk note further down), so
	    ; there is deliberately no KLW.batch flush on this path.
	    if (statements.Length = 0) {
	        old_offset := Keystats.today_log_offset
	        Keystats.today_log_offset := new_offset
	        if !KL_SaveState() {
	            Keystats.today_log_offset := old_offset
	            return Map("ok", false, "eof", false, "reason", "state_failed")
	        }
	        _KL_IngestNoteDrained(source_eof)
	        return Map("ok", true, "eof", source_eof,
	            "committed_offset", Keystats.today_log_offset)
	    }

	    body := KeystatsConst.BATCH_MARKER . KL_NowTimestamp()
	        .  " (offset " . Keystats.today_log_offset
	        .  " -> " . new_offset
	        .  ", " . entries.Length . " entry(ies)) ===`nBEGIN TRANSACTION;`n"
	    for _, sql in statements
	        body .= sql . "`n"
	    body .= "COMMIT;`n"

	    try KL_AppendDataSqlDurable(Keystats.data_sql_path, body)
	    catch as err {
	        ; Only the tail that did NOT reach today.log needs to return to RAM.
	        ; Completed JSONL lines will be re-read from the unchanged old offset;
	        ; re-queueing them too used to make the next retry insert them twice.
	        pending_requeue_count := _KL_IngestRequeueUnwritten(pending_snapshot, pending_logged_count)
	        ; Leave today_log_offset alone so the next tick retries the same chunk.
	        try LoggerError("Keystats",
				"Cannot append to data.sql: {1}; {2} unwritten pending entry(ies) re-queued.",
				err.Message, pending_requeue_count)
	        return Map("ok", false, "eof", false, "reason", "sql_failed")
	    }
	    old_offset := Keystats.today_log_offset
	    old_receipt := Keystats.data_sql_receipt
	    Keystats.today_log_offset := new_offset
	    Keystats.data_sql_receipt := KL_DataSqlAckReceipt(Keystats.data_sql_path)
	    ; In the same write as its row: a stop from here on leaves the cleaning to the next start.
	    KL_LedgerPurge_AskFor(entries)
	    if !KL_SaveState() {
	        Keystats.today_log_offset := old_offset
	        Keystats.data_sql_receipt := old_receipt
	        return Map("ok", false, "eof", false, "reason", "state_failed")
	    }

	    KL_FinishStoredPurge(entries)

	    ; This process deliberately does NOT walk the entries it just committed.
	    ; KLW.batch has exactly one consumer, KLW_BuildBatchSql, and it is reachable
	    ; only from KLR_ReplayFlush / KLR_InjectKlwBatch inside KLR_BuildDatabase —
	    ; which runs in the detached `--keystats-prefetch-worker` instance spawned
	    ; by KLPF_RequestBuild, never here. A foreground walk therefore had no
	    ; reader at all: it pushed seven n-gram maps per keystroke (quadgrams and
	    ; longer are near-unique, so ~4 new Map entries per keystroke) into an
	    ; accumulator that only KLW_ResetBatch at init and KLW_DayRolloverReset at
	    ; midnight ever touched again — tens of MB retained for a whole day and then
	    ; discarded unread, plus that work paid under Critical on the ingest tick.
	    ;
	    ; The worker rebuilds every walker-owned aggregate from the durable
	    ; events_* rows with a fresh context (KLR_RebuildWalkerAggregates), so the
	    ; dashboard is already correct without an in-process copy. The rule this
	    ; encodes: an accumulator must have a consumer in the same process.
	    ;
	    ; B niveau 2 hook: when the dashboard is hosted via WebView2, push
	    ; the freshly-projected prefetch blob to the page so the user sees
	    ; the new data without reloading. No-op when no WebView2 dashboards
	    ; are open (KLWV.windows is empty) or the module is not loaded.
	    ; Keep process launch out of typing bursts: worker setup still enters
	    ; filesystem and native process APIs. Busy commits retain their revision
	    ; and dirty mode in memory, so a later manifest/drain can recover without
	    ; requiring another SQL append.
	    if (KLHook.last_tick = 0 || (A_TickCount - KLHook.last_tick) & 0xFFFFFFFF >= KeystatsConst.INGEST_LIVE_PUSH_IDLE_MS) {
	        try KLWV_NotifyIngest()
	    } else {
	        try KLWV_RecordCommittedIngest()
	    }
	    ; Every committed batch pushes the background sidecar refresh back, so it
	    ; runs once ingest has gone idle and the next dashboard open paints current
	    ; data at once instead of waiting for a cold projection.
	    try KLWV_WarmOnIngestCommitted()
	    catch as err
	        try LoggerError("Keystats", "Metrics sidecar warm-up could not be re-armed: {1}.", err.Message)

	    Keystats._journal_handoff_tick := A_TickCount
	    _KL_IngestNoteDrained(source_eof)
	    return Map("ok", true, "eof", source_eof,
	        "committed_offset", Keystats.today_log_offset)
	} finally {
		_KL_JournalLeave(Scope)
	}
}
