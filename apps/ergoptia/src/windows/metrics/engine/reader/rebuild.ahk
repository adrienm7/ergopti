; metrics/engine/reader/rebuild.ahk

; ==============================================================================
; MODULE: Keystats Reader — Newest-first cold rebuild
; DESCRIPTION:
; Rebuilds a large reader image from its ledgers newest day first, so the
; dashboard can show exact statistics for recent days after a forward framing
; index, and refine them while older history is still being replayed.
;
; WHY IT EXISTS:
; The one-pass cold build loads the whole data.sql, then projects, aggregates
; and replays everything before anything can be shown. On a 1 GB store that is
; more than 40 minutes of blank dashboard, and a worker killed on the way (a
; driver reload) restarts from zero.
;
; HOW IT STAYS EXACT:
; 1. Ledgers are append-only batches, each one an « ingest batch » header, a
;    transaction and its COMMIT. Reading them backward from a batch boundary
;    executes whole transactions only.
; 2. Every row is keyed by (device_id, id) and inserted with OR IGNORE, so the
;    FIRST copy in file order wins. A temporary trigger keeps that rule while
;    executing backward: an earlier copy replaces the later one and records the
;    displaced row's day, whose rollups are then recomputed.
; 3. An event cannot be ingested before it happened, so once every batch
;    ingested on day D or later has been executed, every day after D is
;    complete. Completed days are rolled up with the same date-scoped rollups
;    and walker replay a warm refresh uses; a day seen again later (clock skew,
;    late import) is simply recomputed.
; 4. The rebuilt image carries warm-refresh semantics: walker n-gram chains do
;    not cross the boundary between two rollup rounds, exactly as they do not
;    cross a refreshed day (klr-reader-durable-cache).
; ==============================================================================

#Requires Autohotkey v2.0+
#Include ../../../core/logger/engine/tick_count.ahk
#Include frames.ahk





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

class KLRRebuildConst {
	; One indexing read; inverse replay uses the same LF-aligned frames.
	; A final partial physical line is carried until the following read.
	static CHUNK_BYTES := 4 * 1024 * 1024
	; A carry is the unexecuted prefix before the first batch header of a read.
	; A header-less compacted transaction can make it large; beyond this the
	; ledger is not in batch form and the one-pass build owns it.
	static MAX_CARRY_CHARS := 64 * 1024 * 1024
	; A UTF-8 physical line can use four bytes per UTF-16 character.
	static MAX_FRAME_BYTES := KLRRebuildConst.MAX_CARRY_CHARS * 4
	; Below this the one-pass build finishes in seconds and stays the reference.
	static MIN_LEDGER_BYTES := 32 * 1024 * 1024
	; Rollup rounds after the first one are batched: each round rescans the
	; date-scoped sources, so rolling up after every read would dominate.
	static ROUND_INTERVAL_MS := 15000
	; A checkpoint copies the whole partial image to disk; once a minute bounds
	; both that write volume and the work a killed worker can lose.
	static CHECKPOINT_INTERVAL_MS := 60000
	; Bump when the checkpoint tables or the meaning of their columns change.
	static CHECKPOINT_FORMAT := "8"
	; A peer rebuilding the same store is polled at this cadence.
	static PEER_POLL_MS := 1000
	static BATCH_MARKER := "`n-- === ingest batch "
	; Days sort as text; this sentinel sorts after every real day.
	static NO_DAY_COMPLETE := "9999-99-99"
	; Sources whose rows feed a date-scoped rollup or the walker replay.
	static DATED_SOURCES := ["events_typing", "events_app_switch", "events_window_switch",
		"events_shortcut", "events_system", "events_hotstring", "events_llm"]
}

; Deterministic seams. Production keeps the constants above and no observer.
class KLRRebuild {
	static min_ledger_bytes := KLRRebuildConst.MIN_LEDGER_BYTES
	static chunk_bytes := KLRRebuildConst.CHUNK_BYTES
	static round_interval_ms := KLRRebuildConst.ROUND_INTERVAL_MS
	static checkpoint_interval_ms := KLRRebuildConst.CHECKPOINT_INTERVAL_MS
	; Test seam: stop after this many rounds, as a killed worker would.
	static stop_after_rounds := 0
	; Called after each rollup round with a progress Map; see _KLR_RebuildNotify.
	static observer := 0
	; Forward indexing progress has no rolled-up image or replay clock sample.
	static index_observer := 0
	; Optional owner-local monotonic clock for real disk rebuild regressions.
	static now_fn := 0
}

; Production samples the native clock; tests retain the complete rebuild owner.
_KLR_RebuildNow() {
	Clock := KLRRebuild.now_fn
	if Clock is Integer && Clock == 0
		return A_TickCount
	if !HasMethod(Clock, "Call")
		throw TypeError("The rebuild clock must be callable or the native default.")
	return Clock.Call()
}

class KLRRebuildRefusal extends Error {
}

KLR_RebuildCheckpointPath(md) {
	return KLR_CacheDir(md) . "rebuild.sqlite"
}

KLR_RebuildLockPath(md) {
	return KLR_CacheDir(md) . "rebuild.lock"
}





; ==============================
; ==============================
; ======= 2/ Eligibility =======
; ==============================
; ==============================

; Only a disposable worker rebuilds newest-first: it alone publishes the image,
; and its partial rounds are observable only through the explicit observer.
; @param LedgerPaths {Array} Ledgers the rebuild would consume.
; @returns {Boolean} Whether the newest-first rebuild owns this cold build.
KLR_RebuildIsSegmented(LedgerPaths) {
	if !KLRCache.disposable || !LedgerPaths.Length
		return false
	Total := 0
	; A size that cannot be read leaves the decision to the one-pass build,
	; which owns and reports every ledger access failure.
	try {
		for Path in LedgerPaths
			Total += FileGetSize(Path)
	} catch
		return false
	return Total >= KLRRebuild.min_ledger_bytes
}

; Cold build entry for KLR_BuildDatabase: newest-first for a large store in a
; worker, the one-pass reference build otherwise.
; @param md {String} Metrics directory, trailing separator included.
; @param logPath {String} Diagnostic sink shared with the rest of the reader.
; @returns {Map} ok, db, sizes, snapshots.
KLR_BuildColdCandidateAuto(md, logPath) {
	try LedgerPaths := KLR_ListLedgerPaths(md)
	catch Error
		return KLR_BuildColdCandidate(md, logPath)
	if KLR_RebuildIsSegmented(LedgerPaths)
		return KLR_BuildColdSegmented(md, logPath, LedgerPaths)
	return KLR_BuildColdCandidate(md, logPath)
}





; ==========================================
; ==========================================
; ======= 3/ Newest-first cold build =======
; ==========================================
; ==========================================

; Materialise a cold candidate newest day first. Same contract as
; KLR_BuildColdCandidate: nothing touches KLRCache until the caller publishes.
; @param md {String} Metrics directory, trailing separator included.
; @param logPath {String} Diagnostic sink shared with the rest of the reader.
; @param LedgerPaths {Array} Every ledger of the store.
; @returns {Map} ok, db, sizes, snapshots.
KLR_BuildColdSegmented(md, logPath, LedgerPaths) {
	Failed := Map("ok", false, "db", 0, "sizes", Map())
	StartTick := _KLR_RebuildNow()
	; One rebuild per store: two dashboards opening together would otherwise
	; each spend the whole rebuild and overwrite each other's checkpoint.
	Guard := _KLR_RebuildAcquire(md, logPath, &Waited)
	if !Guard
		return Failed
	if Waited && FSExists(KLR_CachePath(md)) {
		; The peer that held the lock published a finished image meanwhile.
		FSCloseExclusiveGuard(Guard)
		return Map("ok", false, "db", 0, "sizes", Map(), "peer_published", true)
	}
	db := KLR_OpenCandidate()
	if !db {
		FSCloseExclusiveGuard(Guard)
		try LoggerError("KLReader", "Newest-first metrics rebuild could not open its private database.")
		return Failed
	}
	Owned := true
	try {
		State := _KLR_RebuildNewState(db, LedgerPaths)
		State["md"] := md
		State["log"] := logPath
		Resumed := _KLR_RebuildResume(State)
		if !Resumed && !KLR_LoadSchema(db)
			throw KLRRebuildRefusal("schema.sql missing or invalid")
		; A checkpoint written before the utc_offset_min column gains it here, or
		; every newer ledger row it resumes with would be refused.
		if Resumed && !KLR_LoadPurgeSchema(db)
			throw KLRRebuildRefusal("the resumed checkpoint could not take the current purge schema")
		if !KLR_EnsureTypingProjectionTable(db) || !_KLR_RebuildInstallFirstWins(db)
			throw KLRRebuildRefusal("temporary rebuild storage could not be prepared")
		try LoggerStart("KLReader", "Newest-first metrics rebuild of {1} byte(s) in {2} ledger(s), {3} byte(s) resumed.",
			State["total_bytes"], LedgerPaths.Length, State["resumed_bytes"])
		LastRound := 0
		LastCheckpoint := _KLR_RebuildNow()
		loop {
			Ledger := _KLR_RebuildNextLedger(State)
			if !IsObject(Ledger)
				break
			; A carry-only read has not changed the private image. Only an
			; executed transaction can authorize a round or its checkpoint.
			if !_KLR_RebuildStep(State, Ledger)
				continue
			if !LastRound || TickElapsed64(LastRound, _KLR_RebuildNow()) >= KLRRebuild.round_interval_ms {
				_KLR_RebuildRound(State, false)
				LastRound := _KLR_RebuildNow()
				; Checkpoint only right after a round: every completed day is then
				; rolled up, so the stored boundary is exact.
				if TickElapsed64(LastCheckpoint, _KLR_RebuildNow()) >= KLRRebuild.checkpoint_interval_ms {
					_KLR_RebuildCheckpoint(State)
					LastCheckpoint := _KLR_RebuildNow()
				}
				if KLRRebuild.stop_after_rounds && State["rounds"] >= KLRRebuild.stop_after_rounds
					throw KLRRebuildRefusal("stopped by the test seam")
			} else {
				; Progress between rounds keeps the bar moving without a rollup.
				_KLR_RebuildNotify(State, false, false)
			}
		}
		_KLR_RebuildRound(State, true)
		if State["nul_bytes"]
			try LoggerWarn("KLReader", "Metrics ledgers contain {1} NUL byte(s) from interrupted appends; the holes were skipped.",
				State["nul_bytes"])
		if !SQLite_Exec(db, _KLR_RebuildDropFirstWinsSql(db))
			throw KLRRebuildRefusal("temporary first-wins triggers could not be removed")
		Sizes := Map()
		Snapshots := Map()
		for Ledger in State["ledgers"] {
			Sizes[Ledger["path"]] := Ledger["end"]
			Snapshots[Ledger["path"]] := Ledger["snapshot"]
		}
		KLW_ResetBatch()
		KLR_PrefetchDebug(logPath, "KLR newest-first rebuild in " . TickElapsed64(StartTick, _KLR_RebuildNow()) . "ms")
		try LoggerSuccess("KLReader", "Newest-first metrics rebuild finished in {1} ms.", TickElapsed64(StartTick, _KLR_RebuildNow()))
		Owned := false
		return Map("ok", true, "db", db, "sizes", Sizes, "snapshots", Snapshots,
			"checkpoint", KLR_RebuildCheckpointPath(md))
	} catch Error as Failure {
		; SQLite and file errors carry no typed text; refusals name their step.
		try LoggerError("KLReader", "Newest-first metrics rebuild failed: {1}. Dashboard retains its last-good data.",
			Failure is KLRRebuildRefusal ? Failure.Message : Type(Failure))
		return Failed
	} finally {
		if Owned
			try SQLite_Close(db)
		FSCloseExclusiveGuard(Guard)
	}
}

; Wait while a peer worker rebuilds the same store: its lock is a live handle,
; released by the OS even when that worker is killed.
_KLR_RebuildAcquire(md, logPath, &Waited) {
	try DirCreate(KLR_CacheDir(md))
	catch as Err {
		try LoggerError("KLReader", "Metrics cache directory could not be created: {1}", Err.Message)
		return 0
	}
	Waited := false
	loop {
		Guard := FSOpenExclusiveGuard(KLR_RebuildLockPath(md), &Contended)
		if Guard
			break
		if !Contended {
			try LoggerError("KLReader", "Metrics rebuild ownership was refused without a competing peer.")
			return 0
		}
		if !Waited
			KLR_PrefetchDebug(logPath, "KLR rebuild waits for a peer worker")
		; The peer publishes the store's progress; this worker adds nothing to it.
		Waited := true
		Sleep(KLRRebuildConst.PEER_POLL_MS)
	}
	; Under the lock no other producer can own a checkpoint stage.
	Loop Files KLR_RebuildCheckpointPath(md) . ".stage.*", "F"
		FSDelete(A_LoopFileFullPath)
	return Guard
}

_KLR_RebuildNewState(db, LedgerPaths) {
	Ledgers := []
	Total := 0
	for Path in LedgerPaths {
		Snapshot := KLR_LedgerSnapshot(Path)
		if !Snapshot.Get("ok", false)
			throw KLRRebuildRefusal("a ledger identity could not be observed")
		Ledgers.Push(Map("path", Path, "snapshot", Snapshot, "end", Snapshot["size"],
			"cursor", Snapshot["size"], "carry", "", "trimmed", false,
			"frontier", KLRRebuildConst.NO_DAY_COMPLETE, "finished", Snapshot["size"] = 0))
		Total += Snapshot["size"]
	}
	return Map("db", db, "ledgers", Ledgers, "total_bytes", Total, "run_start", _KLR_RebuildNow(),
		"resumed_bytes", 0, "done_boundary", KLRRebuildConst.NO_DAY_COMPLETE,
		"oldest_complete", "", "newest_complete", "", "dirty", Map(), "nul_bytes", 0, "rounds", 0)
}

; The unfinished ledger whose frontier is newest decides which days complete,
; so it is always the one advanced next. Several devices then complete together.
_KLR_RebuildNextLedger(State) {
	Best := 0
	for Ledger in State["ledgers"] {
		if Ledger["finished"]
			continue
		if !IsObject(Best) || StrCompare(Ledger["frontier"], Best["frontier"]) > 0
			Best := Ledger
	}
	return Best
}

; Days strictly after this boundary are complete in every ledger.
_KLR_RebuildBoundary(State) {
	Boundary := ""
	for Ledger in State["ledgers"] {
		if !Ledger["finished"] && StrCompare(Ledger["frontier"], Boundary) > 0
			Boundary := Ledger["frontier"]
	}
	return Boundary
}

_KLR_RebuildTotalBytes(State) {
	Total := 0
	for Ledger in State["ledgers"]
		Total += Ledger["end"]
	return Total
}

_KLR_RebuildDoneBytes(State) {
	Done := 0
	for Ledger in State["ledgers"]
		Done += Ledger["end"] - Ledger["cursor"]
	return Done
}





; ====================================
; ====================================
; ======= 4/ One backward read =======
; ====================================
; ====================================

; Read the bytes just before the ledger cursor and execute every complete batch
; they contain. The prefix before the first batch header is carried to the next
; (older) read, so only whole transactions ever reach SQLite.
; @returns {Boolean} Whether this step executed a complete SQL span.
_KLR_RebuildStep(State, Ledger) {
	if !Ledger.Has("frames")
		_KLR_RebuildIndex(State, Ledger)
	if Ledger["finished"]
		return false
	Cursor := Ledger["cursor"]
	Frames := Ledger["frames"]
	while Ledger["frame_cursor"] > 0 && Frames[Ledger["frame_cursor"]][1] >= Cursor
		Ledger["frame_cursor"] -= 1
	if !Ledger["frame_cursor"]
		throw KLRRebuildRefusal("the replay cursor has no indexed source frame")
	Frame := Frames[Ledger["frame_cursor"]]
	Ledger["frame_cursor"] -= 1
	NewCursor := Frame[1]
	Count := Cursor - NewCursor
	Read := _KLR_RebuildReadBytes(Ledger, NewCursor, Count)
	Buf := Read["buffer"]
	State["nul_bytes"] += Read["nul_bytes"]
	Text := Count ? StrGet(Buf, -Count, "UTF-8") : ""
	if NewCursor = 0 {
		Executable := Text . Ledger["carry"]
		Carry := ""
	} else if Frame[3] >= NewCursor && Frame[3] < Cursor {
		PrefixBytes := Frame[3] - NewCursor
		Executable := StrGet(Buf.Ptr + PrefixBytes, -(Count - PrefixBytes), "UTF-8") . Ledger["carry"]
		Carry := PrefixBytes ? StrGet(Buf, -PrefixBytes, "UTF-8") : ""
	} else {
		Combined := Text . Ledger["carry"]
		if StrLen(Combined) > KLRRebuildConst.MAX_CARRY_CHARS
			throw KLRRebuildRefusal("a ledger holds no batch boundary within "
				. KLRRebuildConst.MAX_CARRY_CHARS . " characters")
		Ledger["carry"] := Combined
		Ledger["cursor"] := NewCursor
		return false
	}
	_KLR_RebuildExecute(State["db"], Executable)
	Ledger["cursor"] := NewCursor
	Ledger["carry"] := Carry
	if RegExMatch(Executable, "^\n?-- === ingest batch (\d{4}-\d{2}-\d{2}) ", &Header)
			&& StrCompare(Header[1], Ledger["frontier"]) < 0
		Ledger["frontier"] := Header[1]
	if NewCursor = 0
		Ledger["finished"] := true
	; A day already rolled up that reappears in older bytes must be recomputed.
	for Day in KLR_CacheAffectedDates(Map(Ledger["path"], Map("sql", Executable)))
		if StrCompare(Day, State["done_boundary"]) > 0
			State["dirty"][Day] := true
	return true
}

_KLR_RebuildReadBytes(Ledger, Start, Count) {
	; An interrupted append leaves NUL bytes between two complete transactions.
	; The one-pass build skips them; blanking keeps them as whitespace.
	Read := FSReadRange(Ledger["path"], Start, Count, true)
	if !Read["ok"]
		throw KLRRebuildRefusal("a ledger range could not be read")
	; Every read must observe the file the rebuild started from, still holding
	; at least the bytes it planned to consume.
	Current := Read["snapshot"]
	Consumed := Ledger["snapshot"]
	if !KLR_LedgerFileIsSame(Current, Consumed) || Current["size"] < Ledger["end"]
			|| (Current["size"] = Consumed["size"] ? !KLR_LedgerWriteTimeIsSame(Current, Consumed)
				: !KLR_LedgerContinues(Ledger["path"], Consumed))
		throw KLRRebuildRefusal("a ledger was replaced or rewritten during the rebuild")
	return Read
}

_KLR_RebuildExecute(db, Sql) {
	ResetSql := ""
	for Name in _KLR_RebuildSeenTables(db)
		ResetSql .= "DELETE FROM temp." . Name . ";"
	if ResetSql == "" || !SQLite_Exec(db, ResetSql)
		throw KLRRebuildRefusal("per-span first-copy ownership could not be reset")
	Result := SQLite_ExecReturnCarry(db, Sql)
	if !Result.Get("ok", false)
		throw KLRRebuildRefusal("a ledger batch was rejected by SQLite")
	; A trailing comment-only remainder (a day-rollover marker) is complete.
	Rest := Result.Get("carry", "")
	if (Rest != "") && !SQLite_Exec(db, Rest)
		throw KLRRebuildRefusal("a ledger segment ended inside a statement")
	if !SQLite_IsAutocommit(db) {
		try SQLite_Exec(db, "ROLLBACK;")
		throw KLRRebuildRefusal("a ledger segment ended inside a transaction")
	}
}





; ============================================
; ============================================
; ======= 5/ First copy wins, backward =======
; ============================================
; ============================================

_KLR_RebuildFirstWinsTables(db) {
	Tables := []
	for Row in SQLite_Query(db, "SELECT name FROM main.sqlite_schema WHERE type='table' "
			. "AND (name LIKE 'events\_%' ESCAPE '\' OR name='meta') ORDER BY name;") {
		Keys := []
		HasDate := false
		for Column in SQLite_Query(db, "PRAGMA main.table_info(" . SQLite_Q(Row["name"]) . ");") {
			if Column["pk"] > 0
				Keys.Push(Column["name"])
			if Column["name"] = "date"
				HasDate := true
		}
		if Keys.Length
			Tables.Push(Map("name", Row["name"], "keys", Keys, "dated", HasDate))
	}
	return Tables
}

; Executing an older batch after a newer one would let OR IGNORE keep the newer
; copy of a reused key. Deleting the newer copy first restores file order, and
; the displaced day (or '*' when the table has no day) is marked for recompute.
_KLR_RebuildInstallFirstWins(db) {
	Sql := "CREATE TEMP TABLE IF NOT EXISTS klr_rebuild_displaced (date TEXT PRIMARY KEY) WITHOUT ROWID;"
	for Table in _KLR_RebuildFirstWinsTables(db) {
		Match := "", Keys := "", Values := ""
		for Key in Table["keys"] {
			Match .= (Match = "" ? "" : " AND ") . Key . "=NEW." . Key
			Keys .= (Keys = "" ? "" : ",") . Key
			Values .= (Values = "" ? "" : ",") . "NEW." . Key
		}
		Name := Table["name"]
		Seen := "klr_rebuild_seen_" . Name
		; Direct source columns retain their SQLite affinities; the unique index
		; preserves ordinary nullable-key semantics, unlike WITHOUT ROWID.
		Sql .= "CREATE TEMP TABLE " . Seen . " AS SELECT " . Keys . " FROM main." . Name . " WHERE 0;"
			. "CREATE UNIQUE INDEX temp." . Seen . "_keys ON " . Seen . "(" . Keys . ");"
		Sql .= "CREATE TEMP TRIGGER klr_rebuild_first_wins_" . Name
			. " BEFORE INSERT ON main." . Name
			. " WHEN EXISTS (SELECT 1 FROM " . Name . " WHERE " . Match . ")"
			. " AND NOT EXISTS (SELECT 1 FROM " . Seen . " WHERE " . Match . ") BEGIN "
			. "INSERT OR IGNORE INTO klr_rebuild_displaced(date) SELECT "
			. (Table["dated"] ? "date" : "'*'") . " FROM " . Name . " WHERE " . Match . ";"
			. (Name = "events_typing"
				? "DELETE FROM klr_reader_typing_counts WHERE device_id=NEW.device_id AND event_id=NEW.id;" : "")
			. "DELETE FROM " . Name . " WHERE " . Match . "; END;"
		; Mark every successful first insert, including keys absent before this
		; span. Later OR IGNORE copies in the same forward span must not replace it.
		Sql .= "CREATE TEMP TRIGGER klr_rebuild_first_wins_seen_" . Name
			. " AFTER INSERT ON main." . Name . " BEGIN INSERT OR IGNORE INTO " . Seen
			. "(" . Keys . ") VALUES(" . Values . "); END;"
	}
	return SQLite_Exec(db, Sql)
}

_KLR_RebuildSeenTables(db) {
	Names := []
	for Row in SQLite_Query(db, "SELECT name FROM temp.sqlite_schema WHERE type='table' "
			. "AND name LIKE 'klr\_rebuild\_seen\_%' ESCAPE '\';")
		Names.Push(Row["name"])
	return Names
}

_KLR_RebuildDropFirstWinsSql(db) {
	Sql := ""
	for Row in SQLite_Query(db, "SELECT name FROM temp.sqlite_schema WHERE type='trigger' "
			. "AND name LIKE 'klr\_rebuild\_first\_wins\_%' ESCAPE '\';")
		Sql .= "DROP TRIGGER temp." . Row["name"] . ";"
	for Name in _KLR_RebuildSeenTables(db)
		Sql .= "DROP TABLE temp." . Name . ";"
	return Sql . "DROP TABLE IF EXISTS temp.klr_rebuild_displaced;"
}





; ================================
; ================================
; ======= 6/ Rollup rounds =======
; ================================
; ================================

; Roll up every day that became complete since the last round, plus every
; already rolled-up day that older bytes touched again.
_KLR_RebuildRound(State, Final) {
	db := State["db"]
	Previous := State["done_boundary"]
	Boundary := Final ? "" : _KLR_RebuildBoundary(State)
	Days := State["dirty"]
	State["dirty"] := Map()
	for Row in SQLite_Query(db, "SELECT date FROM temp.klr_rebuild_displaced;")
		Days[Row["date"]] := true
	if !SQLite_Exec(db, "DELETE FROM temp.klr_rebuild_displaced;")
		throw KLRRebuildRefusal("the displaced-day journal could not be cleared")
	if Days.Has("*") {
		Days.Delete("*")
		for Day in _KLR_RebuildDaysBetween(db, Previous, KLRRebuildConst.NO_DAY_COMPLETE)
			Days[Day] := true
	}
	if StrCompare(Boundary, Previous) < 0
		for Day in _KLR_RebuildDaysBetween(db, Boundary, Previous)
			Days[Day] := true
	Scope := []
	for Day in Days
		if StrCompare(Day, Boundary) > 0
			Scope.Push(Day)
		else
			State["dirty"][Day] := true
	State["done_boundary"] := Boundary
	if Scope.Length {
		_KLR_RebuildRollUp(db, Scope)
		for Day in Scope {
			if State["oldest_complete"] = "" || StrCompare(Day, State["oldest_complete"]) < 0
				State["oldest_complete"] := Day
			if StrCompare(Day, State["newest_complete"]) > 0
				State["newest_complete"] := Day
		}
	}
	State["rounds"] += 1
	_KLR_RebuildNotify(State, Final)
}

; Days with rolled-up sources in (Low, High].
_KLR_RebuildDaysBetween(db, Low, High) {
	Union := ""
	for Source in KLRRebuildConst.DATED_SOURCES
		Union .= (Union = "" ? "" : " UNION ") . "SELECT date FROM main." . Source
			. " WHERE date>" . SQLite_Q(Low) . " AND date<=" . SQLite_Q(High)
	Days := []
	for Row in SQLite_Query(db, "SELECT DISTINCT date FROM (" . Union . ") ORDER BY date;")
		Days.Push(Row["date"])
	return Days
}

; The same date-scoped steps a warm refresh runs, followed by releasing the
; decrypted payloads those days no longer need.
_KLR_RebuildRollUp(db, Days) {
	if !KLR_PrepareTypingProjection(db, Days, true)
		throw KLRRebuildRefusal("typing projection failed")
	if !KLR_ClearAggregates(db, Days) || !KLR_RebuildAggregates(db, Days)
		throw KLRRebuildRefusal("aggregate rollup failed")
	if KLR_RebuildWalkerAggregates(db, true, Days) < 0 {
		global KLRLastReplayFailure, KLRReplayDiagnosticFn
		if KLRLastReplayFailure.Count && HasMethod(KLRReplayDiagnosticFn, "Call")
			try KLRReplayDiagnosticFn.Call(KLRLastReplayFailure.Clone())
		throw KLRRebuildRefusal("walker replay failed")
	}
	if !SQLite_Exec(db, "DELETE FROM temp.klr_reader_typing_payload WHERE (device_id,event_id) IN "
			. "(SELECT device_id,id FROM main.events_typing WHERE 1=1" . _KLR_DateScope(Days, "date") . ");")
		throw KLRRebuildRefusal("replayed typing payloads could not be released")
}

; Report progress, and after a rollup round the private candidate handle. The
; observer may read that handle during the call only, never keep or publish it.
_KLR_RebuildNotify(State, Final, AfterRound := true) {
	if !HasMethod(KLRRebuild.observer, "Call")
		return
	Done := _KLR_RebuildDoneBytes(State)
	Info := Map(
		"final", Final,
		"round", State["rounds"],
		"total_bytes", _KLR_RebuildTotalBytes(State),
		"done_bytes", Done,
		"run_bytes", Done - State["resumed_bytes"],
		"elapsed_ms", TickElapsed64(State["run_start"], _KLR_RebuildNow()),
		"oldest_complete", State["oldest_complete"],
		"newest_complete", State["newest_complete"])
	if AfterRound
		Info["db"] := State["db"]
	KLRRebuild.observer.Call(Info)
}





; ======================================================
; ======================================================
; ======= 7/ Checkpoints survive a killed worker =======
; ======================================================
; ======================================================

; Persist the partial image and where each ledger stopped. A worker killed by a
; driver reload loses at most one checkpoint interval instead of the rebuild.
; A failed checkpoint only costs resumability, never the rebuild itself.
_KLR_RebuildCheckpoint(State) {
	md := State["md"]
	Path := KLR_RebuildCheckpointPath(md)
	Stage := Path . ".stage." . A_ScriptHwnd . "." . A_TickCount
	Tick := _KLR_RebuildNow()
	Dest := SQLite_Open(Stage)
	if !Dest {
		try FSDelete(Stage)
		try LoggerWarn("KLReader", "Metrics rebuild checkpoint could not open its stage.")
		return false
	}
	Written := false
	try {
		Sql := "BEGIN;CREATE TABLE klr_rebuild_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;"
			. "CREATE TABLE klr_rebuild_ledger (path TEXT PRIMARY KEY, end_offset INTEGER NOT NULL, "
			. "resume_offset INTEGER NOT NULL, frontier TEXT NOT NULL, trimmed INTEGER NOT NULL, "
			. "volume INTEGER NOT NULL, index_high INTEGER NOT NULL, index_low INTEGER NOT NULL, "
			. "size INTEGER NOT NULL, write_high INTEGER NOT NULL, write_low INTEGER NOT NULL, "
			. "tail TEXT NOT NULL) WITHOUT ROWID;"
		for Key, Value in _KLR_RebuildIdentity(State)
			Sql .= "INSERT INTO klr_rebuild_meta VALUES (" . SQLite_Q(Key) . "," . SQLite_Q(Value) . ");"
		for Ledger in State["ledgers"] {
			; The carry was read but never executed; resume before it.
			Resume := Ledger["cursor"] + (Ledger["carry"] = "" ? 0 : StrPut(Ledger["carry"], "UTF-8") - 1)
			Snapshot := Ledger["snapshot"]
			Sql .= "INSERT INTO klr_rebuild_ledger VALUES (" . SQLite_Q(Ledger["path"]) . ","
				. Ledger["end"] . "," . Resume . "," . SQLite_Q(Ledger["frontier"]) . ","
				. (Ledger["trimmed"] ? 1 : 0) . "," . Snapshot["volume"] . "," . Snapshot["index_high"] . ","
				. Snapshot["index_low"] . "," . Snapshot["size"] . "," . Snapshot["write_high"] . ","
				. Snapshot["write_low"] . "," . SQLite_Q(Snapshot["tail"]) . ");"
		}
		Written := SQLite_BackupInto(Dest, State["db"]) && SQLite_Exec(Dest, Sql . "COMMIT;")
	} finally {
		SQLite_Close(Dest)
	}
	if !Written || !FSAtomicMoveReplace(Stage, Path) {
		try FSDelete(Stage)
		try LoggerWarn("KLReader", "Metrics rebuild checkpoint could not be written; the rebuild continues.")
		return false
	}
	KLR_PrefetchDebug(State["log"], "KLR rebuild checkpoint in " . TickElapsed64(Tick, _KLR_RebuildNow()) . "ms at "
		. _KLR_RebuildDoneBytes(State) . " byte(s)")
	return true
}

; Everything a checkpoint depends on besides the ledgers themselves.
_KLR_RebuildIdentity(State) {
	return Map("checkpoint_format", KLRRebuildConst.CHECKPOINT_FORMAT,
		"cache_format", KLR_CACHE_FORMAT_VERSION,
		"walker_timings", KL_JsonEncode(KLW_TimingValues()),
		"done_boundary", State["done_boundary"],
		"oldest_complete", State["oldest_complete"],
		"newest_complete", State["newest_complete"])
}

; Restore a checkpoint into the fresh candidate when it still describes these
; exact ledgers. Anything else is deleted: the rebuild then starts over, which
; is always correct.
; @returns {Boolean} Whether State now continues the checkpointed rebuild.
_KLR_RebuildResume(State) {
	Path := KLR_RebuildCheckpointPath(State["md"])
	if !FSExists(Path)
		return false
	Stored := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	Reason := ""
	try {
		if !Stored
			Reason := "unreadable"
		else
			Reason := _KLR_RebuildAdoptCheckpoint(State, Stored)
	} catch Error as Failure {
		Reason := "unreadable (" . Type(Failure) . ")"
	} finally {
		SQLite_Close(Stored)
	}
	if Reason = "" {
		try LoggerInfo("KLReader", "Metrics rebuild resumed from its checkpoint at {1} of {2} byte(s).",
			State["resumed_bytes"], _KLR_RebuildTotalBytes(State))
		return true
	}
	KLR_PrefetchDebug(State["log"], "KLR rebuild checkpoint discarded: " . Reason)
	if !FSDelete(Path)
		try LoggerWarn("KLReader", "Metrics rebuild checkpoint could not be deleted.")
	return false
}

; @returns {String} Empty when adopted, otherwise why the checkpoint is stale.
_KLR_RebuildAdoptCheckpoint(State, Stored) {
	Meta := Map()
	for Row in SQLite_Query(Stored, "SELECT key, value FROM klr_rebuild_meta;")
		Meta[Row["key"]] := Row["value"]
	for Key, Value in _KLR_RebuildIdentity(State) {
		if (Key = "done_boundary" || Key = "oldest_complete" || Key = "newest_complete")
			continue
		if !Meta.Has(Key) || !(Meta[Key] == Value)
			return "different " . Key
	}
	Rows := SQLite_Query(Stored, "SELECT * FROM klr_rebuild_ledger;")
	if Rows.Length != State["ledgers"].Length
		return "different ledger set"
	ByPath := Map()
	for Ledger in State["ledgers"]
		ByPath[Ledger["path"]] := Ledger
	for Row in Rows {
		if !ByPath.Has(Row["path"])
			return "different ledger set"
		Current := ByPath[Row["path"]]["snapshot"]
		Row["ok"] := true
		if !KLR_LedgerFileIsSame(Row, Current) || Current["size"] < Row["end_offset"]
				|| (Current["size"] = Row["size"] ? !KLR_LedgerWriteTimeIsSame(Current, Row)
					: !KLR_LedgerContinues(Row["path"], Row))
				|| Row["resume_offset"] < 0 || Row["resume_offset"] > Row["end_offset"]
			return "ledger replaced or rewritten"
	}
	if !SQLite_BackupInto(State["db"], Stored)
		return "page copy failed"
	Resumed := 0
	for Row in Rows {
		Ledger := ByPath[Row["path"]]
		Ledger["end"] := Row["end_offset"]
		Ledger["cursor"] := Row["resume_offset"]
		Ledger["carry"] := ""
		Ledger["frontier"] := Row["frontier"]
		Ledger["trimmed"] := Row["trimmed"] = 1
		Ledger["finished"] := Row["resume_offset"] = 0
		Resumed += Row["end_offset"] - Row["resume_offset"]
	}
	State["resumed_bytes"] := Resumed
	State["done_boundary"] := Meta.Get("done_boundary", KLRRebuildConst.NO_DAY_COMPLETE)
	State["oldest_complete"] := Meta.Get("oldest_complete", "")
	State["newest_complete"] := Meta.Get("newest_complete", "")
	return ""
}

; A published image supersedes the checkpoint it was finished from.
; @param md {String} Metrics directory, trailing separator included.
KLR_RebuildDiscardCheckpoint(md) {
	Path := KLR_RebuildCheckpointPath(md)
	if FSExists(Path) && !FSDelete(Path)
		try LoggerWarn("KLReader", "Finished metrics rebuild checkpoint could not be deleted.")
}