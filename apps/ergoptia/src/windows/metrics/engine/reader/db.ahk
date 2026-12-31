; metrics/engine/reader/db.ahk

; ==============================================================================
; MODULE: Keystats Reader — Database layer
; DESCRIPTION:
; Constants, schema loading, in-memory SQLite database construction, incremental
; update pass, and aggregate rebuilding. Extracted from reader.ahk so
; the database-access layer can be read and maintained independently from the
; JSON projection layer (manifest.ahk + ngrams.ahk).
;
; FEATURES & RATIONALE:
; 1. KLRCache: persists the :memory: DB handle across ingest ticks to avoid
;    reloading the full data.sql on every 500 ms timer fire.
; 2. KLR_ExecLargeFile / SQLite_ExecReturnCarry: stream multi-GB files in 4 MB
;    chunks with a carry buffer so statement boundaries are never split.
; 3. KLR_ApplyIncremental: only exec()s the NEW bytes of each device's data.sql.
; 4. KLR_RebuildAggregates: GROUP BY projection from raw events_* rows, called
;    after every full load or incremental update.
; ==============================================================================

#Include ../journal/hotstring_units.ahk
#Include ../local_time.ahk
#Include %A_LineFile%\..\..\..\..\_generated\registry_limits.ahk





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

class KLReadConst {
		; Maximum number of n-gram rows projected per (date-range, table). We
		; ship the whole dataset to the page (filters apply client-side per
		; the « niveau 1 » contract) so this only kicks in to defuse a corner
		; case where the user has accumulated millions of rows after months
		; of capture. 50_000 keeps the JSON under ~5 MB which Edge handles
		; without breaking a sweat.
		static MAX_NGRAM_ROWS := 50000
		; Bound the transient walker batch during a cold reconstruction.  Raw
		; events remain the durable source of truth, while this cap keeps a large
		; multi-month history from creating one enormous AHK Map / SQL string.
		static REPLAY_FLUSH_ENTRIES := 500
		; Page cache bound, in KiB, of a projection worker's private database
		; (KLR_OpenCandidate). The candidate is the whole reader image, 650 MB on
		; an 815 MB store; held in ":memory:" it made the worker use about 1 GB.
		; On a bounded private disk database only this much of it is resident.
		static WORKER_PAGE_CACHE_KIB := 65536
		; Growth a refresh may write into the copy-on-write overlay of the shared
		; image (KLR_OpenOverlayCandidate): a floor for the replayed days, plus a
		; multiple of the tail's SQL for the rows it adds. Past it SQLite reports
		; SQLITE_FULL and the refresh fails without publishing. The floor is
		; [limits] metrics_overlay_slack_bytes: the detached worker runs before
		; any registry load, so it reads the generated table.
		static WORKER_OVERLAY_SLACK_BYTES := RegistryLimitsCount("limits", "metrics_overlay_slack_bytes")
		static WORKER_OVERLAY_SLACK_PER_TAIL_BYTE := 32
}





; ================================
; ================================
; ======= 2/ Schema loader =======
; ================================
; ================================

; Resolve the canonical schema.sql path. The shared schema lives at
; `apps/ergoptia/src/common/metrics/data/db/schema.sql`; _StaticDir already
; resolves to the right root in both dev and compiled modes.
KLR_ResolveSchemaPath() {
		global _SharedDir
		base := _SharedDir . "\metrics\data\db\schema.sql"
		loop files, base
				return A_LoopFileFullPath
		return base
}

KLR_LoadSchema(db) {
		KLRCache.schema_refusal := ""
		schema_path := KLR_ResolveSchemaPath()
		if !FileExist(schema_path)
				return _KLR_RefuseSchema("schema.sql is missing")
		try schema := FSReadStrict(schema_path)
		catch as err {
				try LoggerError("KLReader", "Schema read failed: {1}.", err.Message)
				return _KLR_RefuseSchema("schema.sql is unreadable")
		}
		if !SQLite_Exec(db, schema)
				return _KLR_RefuseSchema("schema.sql was refused by SQLite")
		return KLR_LoadMediaSchema(db)
}

; Records the closed reason a schema load refused with.
; @returns {Boolean} false, the load's result.
_KLR_RefuseSchema(Reason) {
		KLRCache.schema_refusal := Reason
		return false
}

; Apply only the additive schema to a private cold or upgrade candidate.
KLR_LoadMediaSchema(db) {
		global _SharedDir
		try media_schema := FSReadStrict(_SharedDir . "\metrics\data\db\media_schema.sql")
		catch as err {
				try LoggerError("KLReader", "Semantic media schema read failed: {1}.", err.Message)
				return _KLR_RefuseSchema("media_schema.sql is unreadable")
		}
		if !SQLite_Exec(db, media_schema)
				return _KLR_RefuseSchema("media_schema.sql was refused by SQLite")
		return KLR_LoadPurgeSchema(db)
}

; Install the purge tombstone triggers after the media tables exist, so every
; replayed ledger applies a tombstone and never re-imports a purged row. An
; image created before the utc_offset_min column first gains it, and loses the
; triggers written before it, which CREATE TRIGGER IF NOT EXISTS would keep.
KLR_LoadPurgeSchema(db) {
		global _SharedDir
		try purge_schema := FSReadStrict(_SharedDir . "\metrics\data\db\purge_schema.sql")
		catch as err {
				try LoggerError("KLReader", "Metrics purge schema read failed: {1}.", err.Message)
				return _KLR_RefuseSchema("purge_schema.sql is unreadable")
		}
		if !KLR_EnsureUtcOffsetColumn(db, purge_schema)
				return false
		; A saved image is a copy of its pages: a deleted row must leave no text in them.
		if !SQLite_Exec(db, purge_schema . "`nPRAGMA secure_delete=ON;")
				return _KLR_RefuseSchema("purge_schema.sql was refused by SQLite")
		return true
}

; The utc_offset_min migration's shape, read from the shared schema: every raw
; events_* table of schema.sql carries the column, last, with one definition
; (maintainer decision KMD-1; the same statements as
; common/metrics/engine/utc_offset_column.lua).
; @returns {Map} tables {Array} and definition {String}; throws on a schema
;   that does not spell them.
KLR_UtcOffsetShape() {
		static Shape := 0
		if IsObject(Shape)
				return Shape
		Schema := FSReadStrict(KLR_ResolveSchemaPath())
		Tables := []
		Position := 1
		while Position := RegExMatch(Schema, "CREATE TABLE IF NOT EXISTS (events_\w+) \(", &Found, Position) {
				Tables.Push(Found[1])
				Position += Found.Len[0]
		}
		if !Tables.Length || !RegExMatch(Schema, "m)^\s*utc_offset_min (INTEGER CHECK .+\)),\s*$", &Column)
				throw Error("schema.sql spells no raw table or no utc_offset_min definition")
		Shape := Map("tables", Tables, "definition", Column[1])
		return Shape
}

; The raw tables of an image still without utc_offset_min, by name.
; @param db {Integer} Open handle.
; @returns {Array} Table names.
KLR_UtcOffsetMissing(db) {
		Quoted := ""
		for Name in KLR_UtcOffsetShape()["tables"]
				Quoted .= (A_Index > 1 ? "," : "") . SQLite_Q(Name)
		Missing := []
		for Row in SQLite_Query(db, "SELECT m.name FROM sqlite_master m WHERE m.type = 'table' AND m.name IN ("
				. Quoted . ") AND NOT EXISTS (SELECT 1 FROM pragma_table_info(m.name) p WHERE p.name = 'utc_offset_min')"
				. " ORDER BY m.name;")
				Missing.Push(Row["name"])
		return Missing
}

; The statements that add utc_offset_min to the named tables, then retire the
; purge triggers written before it (every trigger purge_schema.sql creates);
; none when no table lacks it.
; @param Missing {Array} Table names from KLR_UtcOffsetMissing.
; @param PurgeSchema {String} The text of purge_schema.sql.
; @returns {Array} Statements, in order; run before purge_schema.sql.
KLR_UtcOffsetStatements(Missing, PurgeSchema) {
		Statements := []
		if !Missing.Length
				return Statements
		Definition := KLR_UtcOffsetShape()["definition"]
		for Name in Missing
				Statements.Push("ALTER TABLE " . Name . " ADD COLUMN utc_offset_min " . Definition . ";")
		Position := 1
		while Position := RegExMatch(PurgeSchema, "CREATE TRIGGER IF NOT EXISTS (\w+)", &Found, Position) {
				Statements.Push("DROP TRIGGER IF EXISTS " . Found[1] . ";")
				Position += Found.Len[0]
		}
		return Statements
}

; Adds utc_offset_min to an image created before it, in one savepoint, so a
; ledger row naming the column is accepted again.
; @param db {Integer} Open handle.
; @param PurgeSchema {String} The text of purge_schema.sql.
; @returns {Boolean} True once every raw table has the column.
KLR_EnsureUtcOffsetColumn(db, PurgeSchema) {
		try {
				Missing := KLR_UtcOffsetMissing(db)
				Statements := KLR_UtcOffsetStatements(Missing, PurgeSchema)
		} catch as err {
				try LoggerError("KLReader", "Metrics utc_offset_min migration could not be planned: {1}.", err.Message)
				return _KLR_RefuseSchema("the utc_offset_min migration could not be planned")
		}
		if !Statements.Length
				return true
		Sql := "SAVEPOINT klr_utc_offset;"
		for Statement in Statements
				Sql .= "`n" . Statement
		if !SQLite_Exec(db, Sql . "`nRELEASE klr_utc_offset;") {
				Reason := SQLite_LastError(db)
				SQLite_Exec(db, "ROLLBACK TO klr_utc_offset; RELEASE klr_utc_offset;")
				try LoggerError("KLReader", "Metrics utc_offset_min migration was refused by SQLite: {1}.", Reason)
				return _KLR_RefuseSchema("the utc_offset_min migration was refused by SQLite")
		}
		try LoggerInfo("KLReader", "Metrics image gained utc_offset_min on {1} raw table(s); purge triggers renewed.",
				Missing.Length)
		return true
}





; =======================================
; =======================================
; ======= 3/ Database materialise =======
; =======================================
; =======================================

; Module-level cache for the in-memory SQLite database. Rebuilding the
; entire schema + every device's data.sql on every ingest tick was
; turning each push into a multi-second freeze. We now keep the DB
; alive across calls and only exec the NEW bytes appended to each
; data.sql since the last call.
class KLRCache {
		static db := 0
		; Why the last schema load refused, "" after one that loaded: a detached
		; worker has no logger, and its failure line names this closed reason.
		static schema_refusal := ""
		; A validated worker image stays file-backed until new ledger bytes arrive.
		static readonly := false
		static last_sizes := Map()    ; absolute_path → byte_offset already loaded
		static ledger_snapshots := Map() ; identities captured on the handles consumed
		; Only bounded file metadata survives an incomplete writer boundary. SQL is
		; reread from last_sizes[path] after a snapshot changes, so a transaction
		; containing hundreds of MB cannot become session-lifetime AHK heap state.
		static pending_snapshots := Map() ; absolute_path → {snapshot, end_offset}
		; True only when this handle was restored from the durable cache inside a
		; disposable projection worker. That process publishes one JSON file and
		; exits, so nothing else can observe the handle and the refresh may write
		; through it instead of cloning a half-gigabyte image first.
		static disposable := false
		; Wall clock stamped into the image the last time it was published, so a
		; refresh can persist on a cadence instead of copying every page per tick.
		static saved_at := ""
		; The ledger offsets the saved image holds (absolute_path → byte offset):
		; what a later worker would re-apply is last_sizes minus these.
		static saved_sizes := Map()
		; A projection worker persists its image only once its dashboard read has
		; completed: an image that a read could not fully answer must not become
		; the next worker's starting point, which would only repeat that read.
		static defer_saves := false
		; The save requested while deferred: Map(md, log, checkpoint), or 0.
		static deferred_save := 0
		; Whether the image leaves out sealed rows no key opens here.
		static unread := false
}

KLR_ResetCache() {
		if KLRCache.db {
				try SQLite_Close(KLRCache.db)
				KLRCache.db := 0
		}
		KLRCache.last_sizes := Map()
		KLRCache.ledger_snapshots := Map()
		KLRCache.pending_snapshots := Map()
		; Ownership is re-declared by whoever builds next; a stale claim would let
		; a resident caller write through a handle it does not exclusively own.
		KLRCache.disposable := false
		KLRCache.readonly := false
		KLRCache.saved_at := ""
		KLRCache.saved_sizes := Map()
		KLRCache.defer_saves := false
		KLRCache.deferred_save := 0
		KLRCache.unread := false
}

; Opens the private database a projection builds or refreshes before it
; publishes it. A disposable worker writes a whole reader image into it (a cold
; build, a refresh of a file-backed image, an upgraded image), so it gets
; SQLite's private on-disk database with a bounded page cache: in ":memory:"
; the image was the worker's memory, 280 MB for a 234 MB image built from a
; 20 MB ledger (measured), about 1 GB on the store the cache was built against.
; The resident driver keeps its image in memory; its live walker drains into it
; every tick. TEMP tables, where clear typing payloads live, stay in memory
; either way (KLR_EnsureTypingProjectionTable sets temp_store=MEMORY).
; @returns {Integer} The open handle, or 0.
KLR_OpenCandidate() {
		if KLRCache.disposable
				return SQLite_OpenPrivateDisk(KLReadConst.WORKER_PAGE_CACHE_KIB)
		return SQLite_Open(":memory:")
}

; Clones Source into a private candidate opened by KLR_OpenCandidate.
; @param Source {Integer} Open handle of the published image.
; @returns {Integer} The candidate handle, or 0.
KLR_CloneCandidate(Source) {
		return SQLite_CloneInto(Source, KLR_OpenCandidate)
}

; Opens the writable candidate of a refresh on the read-only image a worker
; attached, without copying it: a copy-on-write overlay of the very file the
; image was validated from (SQLite_OpenCopyOnWrite). The shared file is never
; written, so every other worker keeps reading the image it attached, and a
; failure anywhere in the refresh is undone by closing the overlay. The whole
; image was copied here before, 6 to 20 s on a 1.1 GB image even for 47 KB of
; new ledger bytes.
; @param Source {Integer} The read-only image handle (KLRCache.readonly).
; @param Tails {Map} The prepared ledger tails the refresh will apply.
; @returns {Integer} The overlay handle; throws when it cannot be built.
KLR_OpenOverlayCandidate(Source, Tails) {
		TailBytes := 0
		for _, Tail in Tails
				TailBytes += StrLen(Tail["sql"])
		return SQLite_OpenCopyOnWrite(Source,
				KLReadConst.WORKER_OVERLAY_SLACK_BYTES
						+ TailBytes * KLReadConst.WORKER_OVERLAY_SLACK_PER_TAIL_BYTE,
				KLReadConst.WORKER_PAGE_CACHE_KIB)
}

; Append a single diagnostic line to prefetch.log, but only when the logger
; is at DEBUG level. KLR_BuildDatabase runs on every ingest tick (every ~5 s
; while a dashboard is open) — sometimes on the keystroke-servicing thread —
; so each FileAppend pays the open+write+close NTFS/AV tax that the rest of
; this module works hard to avoid. Routing every line through this gate makes
; the whole instrumentation path a single boolean test in normal operation
; (LOGGER_MIN_LEVEL=INFO) while keeping full tracing available on demand.
KLR_PrefetchDebug(logPath, line, MaxBytes := 0) {
		return LoggerAppendBoundedDebug(logPath, "[" . A_Now . "] " . line, MaxBytes)
}

; Build a fresh in-memory SQLite from the union of every device's
; data.sql under the metrics directory. Returns a handle the caller
; closes via SQLite_Close when done.
KLR_BuildDatabase(metrics_dir) {
		if KLRCache.readonly && !KLRCache.disposable
				throw Error("Read-only metrics image cannot change to resident ownership.")
		md := metrics_dir
		if !RegExMatch(md, "[\\/]$")
				md .= "\"
		; The logs folder resolver; a detached prefetch worker runs before boot
		; reads paths.toml, so it resolves the OS-default logs folder.
		logPath := LoggerLogsDir() . "prefetch.log"
		KLR_PrefetchDebug(logPath, "KLR PtrSize=" . A_PtrSize . " DLL=" . SQLiteConst.DLL)
		KLR_PrefetchDebug(logPath, "KLR DLL exists=" . (FileExist(SQLiteConst.DLL) ? "yes" : "NO!"))
		try {
				ver := SQLite_EnsureModule()
				KLR_PrefetchDebug(logPath, "pre-open libversion=" . ver)
		} catch as err {
				KLR_PrefetchDebug(logPath, "SQLite module initialization FAILED: " . err.Message)
				try LoggerError("KLReader", "Metrics DB build failed — SQLite module initialization failed ({1}). Dashboard shows no data.", err.Message)
				return 0
		}
		KLR_PrefetchDebug(logPath, "KLR opening its database (worker=" . KLRCache.disposable . ")")
		; Each projection runs in its own disposable worker, so without this the
		; cache is always empty and every dashboard open pays a full rebuild of
		; the entire history. Restoring the previous worker's image turns that
		; into one tail append (klr-reader-durable-cache).
		if !KLRCache.db
				KLR_CacheAttach(md, logPath)
		; Format 14 predates media tables. Upgrade only a private copy before
		; any unchanged-image fast path can return the published handle.
		BeforeMediaUpgrade := KLRCache.db
		if BeforeMediaUpgrade && !KLR_UpgradeMediaCache()
				return 0
		if BeforeMediaUpgrade && KLRCache.db != BeforeMediaUpgrade {
				; Hand the additive upgrade to the next worker without another
				; whole-image clone. Existing atomic save preserves a locked source.
				KLRCache.saved_at := ""
				KLR_CacheSaveIfOwned(md, logPath)
		}
		; A warm refresh never mutates the published handle. Collect all new bytes,
		; clone the last-good database, and apply/re-project on that private handle.
		; Publication swaps both DB and offsets only after every ledger reaches a
		; complete autocommit boundary.
		if KLRCache.db {
				KLR_PrefetchDebug(logPath, "KLR reusing cached db=" . KLRCache.db)
				update := KLR_PrepareIncremental(md, logPath)
				if !update.Get("ok", false) {
						if update.Get("rebuild", false) {
								cold := KLR_BuildColdCandidateAuto(md, logPath)
								if cold.Get("ok", false) {
										KLR_PublishCandidate(cold["db"], cold["sizes"], cold["snapshots"])
										; The previous disk image no longer describes the source. Its
										; save age cannot defer handing this recovery to the next worker.
										KLRCache.saved_at := ""
										KLR_CacheSaveIfOwned(md, logPath, cold.Has("checkpoint"))
										return KLRCache.db
								}
						}
						return KLRCache.db
				}
				if (KLRCache.pending_snapshots.Count > 0
								&& !update.Get("changed", false)) {
						; A crashed/interrupted writer can leave a tail incomplete for hours.
						; Retry only after a participating snapshot changes, instead of cloning
						; the whole database every five seconds while all files are stable.
						return KLRCache.db
				}
				if (update["tails"].Count = 0) {
						if update.Get("changed", false)
								KLRCache.pending_snapshots := Map()
						; A worker restored a finished image and found no new bytes: every
						; rollup in it was computed from exactly these ledgers. Recomputing
						; them would re-derive identical rows at O(whole history) — 71 s on
						; an 815 MB store — for a dashboard open that has nothing to add.
						if KLRCache.disposable
								return KLRCache.db
						; Preserve the existing zero-copy live-walker path. In production each
						; projection already runs in a disposable worker, and an unchanged
						; ledger must not pay an O(database-size) sqlite3_backup every tick.
						if !KLR_RefreshResidentAggregates(KLRCache.db) {
								try LoggerError("KLReader",
										"Resident aggregate refresh failed; no refreshed projection was published.")
								return KLRCache.db
						}
						KLR_InjectKlwBatch(KLRCache.db)
						return KLRCache.db
				}

				candidate := 0
				if KLRCache.readonly {
						; The image every worker shares: write through a private overlay.
						overlay_tick := HotPath_Now()
						try {
								candidate := KLR_OpenOverlayCandidate(KLRCache.db, update["tails"])
						} catch Error as Failure {
								try LoggerError("KLReader", "Metrics image overlay failed: {1} Refresh was not published.", Failure.Message)
								return KLR_ReleaseCandidate(0)
						} finally {
								HotPath_LogIfSlow("KLR.CandidateOverlay", overlay_tick,
										update["tails"].Count . " ledger tail(s)")
						}
				} else if KLRCache.disposable {
						; Nothing else can observe a worker's handle, and the image is
						; hundreds of megabytes: cloning it to protect a reader that does
						; not exist would cost more than the refresh. A failure below
						; simply never publishes and never saves, so the cache on disk
						; stays the last good one and the next worker retries this tail.
						candidate := KLRCache.db
				} else {
						clone_tick := HotPath_Now()
						try {
								candidate := KLR_CloneCandidate(KLRCache.db)
						} finally {
								HotPath_LogIfSlow("KLR.CandidateClone", clone_tick,
										update["tails"].Count . " ledger tail(s)")
						}
						if !candidate {
								try LoggerError("KLReader", "Metrics DB candidate clone failed; refresh was not published.")
								return KLR_ReleaseCandidate(0)
						}
				}
				; A worker replays only the app-days the tail changed; the triggers that
				; record them see exactly the rows SQLite inserted or deleted.
				scoped := KLRCache.disposable
				if scoped && !KLR_ReplayScopeBegin(candidate) {
						try LoggerError("KLReader", "Replay scope capture could not be installed; refresh was not published.")
						return KLR_ReleaseCandidate(candidate)
				}
				applied := KLR_ApplyIncrementalWithCountUnits(candidate, update["tails"], logPath)
				if scoped && !KLR_ReplayScopeEndCapture(candidate) {
						try LoggerError("KLReader", "Replay scope capture could not be removed; refresh was not published.")
						return KLR_ReleaseCandidate(candidate)
				}
				if !applied.Get("ok", false) {
						; Only source failures may suppress a retry; internal recount failures
						; can recover without a write. For incomplete/invalid tails, after
						; any append or in-place repair, all discarded sibling tails are read
						; again from their unchanged published offsets.
						KLRCache.pending_snapshots := applied.Get("retry", false)
								? Map() : KLR_TailSnapshots(update["tails"])
						return KLR_ReleaseCandidate(candidate)
				}

				; Re-project only the SQL-owned fields from append-only raw events, then
				; drain the live walker delta into the same unpublished candidate.
				refresh_dates := KLRCache.disposable
						? KLR_CacheAffectedDates(update["tails"]) : 0
				if scoped && !KLR_ReplayScopeBuild(candidate, refresh_dates) {
						try LoggerError("KLReader", "Replay scope could not be built; refresh was not published.")
						return KLR_ReleaseCandidate(candidate)
				}
				if !KLR_PrepareTypingProjection(candidate, refresh_dates, KLRCache.disposable, scoped) {
						try LoggerError("KLReader",
								"Typing projection preparation failed; retaining the last-good dashboard projection.")
						return KLR_ReleaseCandidate(candidate)
				}
				; A worker has no live walker: the batch KLR_InjectKlwBatch drains is
				; empty, so the days the tail touched must be recomputed here or their
				; walker-owned metrics — time, n-grams, bursts, sessions, errors —
				; would stay frozen at whatever the last cold rebuild produced. The
				; driver's own path keeps using the live walker delta below.
				refresh_tick := A_TickCount
				if (refresh_dates is Array) {
						KLR_PrefetchDebug(logPath, "KLR refresh scope: "
								. refresh_dates.Length . " day(s)")
						if !KLR_ClearAggregates(candidate, refresh_dates, scoped)
								return KLR_ReleaseCandidate(candidate)
				}
				if !KLR_RebuildAggregates(candidate, refresh_dates) {
						try LoggerError("KLReader",
								"Aggregate refresh failed; retaining the last-good dashboard projection.")
						return KLR_ReleaseCandidate(candidate)
				}
				if (refresh_dates is Array) {
						KLR_PrefetchDebug(logPath, "KLR scoped aggregates in "
								. (A_TickCount - refresh_tick) . "ms")
						refresh_tick := A_TickCount
						if (KLR_RebuildWalkerAggregates(candidate, true, refresh_dates, scoped) < 0) {
								try LoggerError("KLReader",
										"Walker refresh failed; retaining the last-good dashboard projection.")
								return KLR_ReleaseCandidate(candidate)
						}
						KLR_PrefetchDebug(logPath, "KLR scoped walker replay in "
								. (A_TickCount - refresh_tick) . "ms")
						if scoped && !KLR_ReplayScopeDrop(candidate)
								return KLR_ReleaseCandidate(candidate)
				} else {
						try KLR_InjectKlwBatch(candidate)
						catch Any as Failure {
								KLR_ReleaseCandidate(candidate)
								throw Failure
						}
				}
				next_sizes := KLR_CopyOffsets(KLRCache.last_sizes)
				next_snapshots := KLR_CopyLedgerSnapshots(KLRCache.ledger_snapshots)
				for sql_path, tail in update["tails"] {
						next_sizes[sql_path] := tail["end_offset"]
						next_snapshots[sql_path] := tail["snapshot"].Clone()
				}
				KLR_PublishCandidate(candidate, next_sizes, next_snapshots)
				KLR_CacheSaveIfOwned(md, logPath)
				return KLRCache.db
		}

		cold := KLR_BuildColdCandidateAuto(md, logPath)
		if !cold.Get("ok", false) {
				; A peer worker finished the same rebuild while this one waited.
				if cold.Get("peer_published", false) && KLR_CacheAttach(md, logPath)
						return KLR_BuildDatabase(metrics_dir)
				return 0
		}
		KLR_PublishCandidate(cold["db"], cold["sizes"], cold["snapshots"])
		; Hand the finished image to the next worker. Everything above cost
		; minutes and none of it has to be paid twice for the same bytes.
		KLR_CacheSaveIfOwned(md, logPath, cold.Has("checkpoint"))
		return KLRCache.db
}

; Preserve the already-validated offsets and numeric projection when an old
; cache predates the additive media schema or the utc_offset_min column (whose
; absence made every raw INSERT of a newer ledger fail). The read-only image
; stays unchanged until a complete private successor can be published.
KLR_UpgradeMediaCache(LoadMedia := unset) {
		static UnretiredCandidate := 0
		if UnretiredCandidate
				throw Error("Semantic media cache upgrade has an unretired candidate.")
		Rows := SQLite_Query(KLRCache.db,
				"SELECT COUNT(*) AS n FROM sqlite_master WHERE type='table' AND name IN ('ngram_media_keys','agg_app_day_media_hold')")
		if Rows[1]["n"] = 2 && !KLR_UtcOffsetMissing(KLRCache.db).Length
				return true
		Candidate := KLR_CloneCandidate(KLRCache.db)
		if !Candidate
				return false
		Failure := 0
		try {
				Loader := IsSet(LoadMedia) ? LoadMedia : KLR_LoadMediaSchema
				if !Loader.Call(Candidate)
						throw Error("Semantic media cache schema installation failed.")
				Rows := SQLite_Query(Candidate,
						"SELECT COUNT(*) AS n FROM sqlite_master WHERE type='table' AND name IN ('ngram_media_keys','agg_app_day_media_hold')")
				if Rows[1]["n"] != 2 || KLR_UtcOffsetMissing(Candidate).Length
						throw Error("Semantic media cache schema installation is incomplete.")
				KLR_PublishCandidate(Candidate, KLR_CopyOffsets(KLRCache.last_sizes),
						KLR_CopyLedgerSnapshots(KLRCache.ledger_snapshots))
				Candidate := 0
		} catch as Caught {
				Failure := Caught
		} finally {
				if Candidate {
						; SQLite_Close defers native retirement. This newly
						; acquired candidate requires the actual native retirement result.
						try {
								Status := SQLite_CloseChecked(Candidate)
								if Status != SQLiteConst.OK
										throw Error("Semantic media cache candidate close refused: " . Status)
						} catch as CleanupFailure {
								UnretiredCandidate := Candidate
								if IsObject(Failure)
										Failure.Message .= " | " . CleanupFailure.Message
								else
										Failure := CleanupFailure
						}
				}
		}
		if IsObject(Failure)
				throw Failure
		return true
}

; Retire a candidate that failed to publish, and answer what the build should
; return.
;
; A cloned candidate is simply closed and the published handle survives, so the
; dashboard degrades to its previous projection. A disposable worker has no
; second handle: it refreshed its restored image in place, so a failure part-way
; through leaves rows applied whose rollups were never recomputed. Returning
; that would publish a projection nobody computed, so the image is destroyed and
; the build fails. Nothing is lost — the cache on disk is still the last good
; one, and the next worker re-applies the same tail (klr-reader-durable-cache).
; @param candidate {Integer} Handle the failed refresh was writing through.
; @returns {Integer} The handle the caller must return, 0 when none survives.
KLR_ReleaseCandidate(candidate) {
		if candidate && (candidate != KLRCache.db) {
				try SQLite_Close(candidate)
				if !KLRCache.disposable
						return KLRCache.db
		}
		if !KLRCache.disposable
				return KLRCache.db
		KLR_ResetCache()
		return 0
}

; Persist the published projection, but only from the disposable worker that
; owns it. The driver's in-process handle carries live-walker deltas that are
; not reproducible from data.sql alone, so it must never become the image a
; later cold-start trusts.
; A rebuild checkpoint is discarded only once the image that supersedes it is
; saved; a deferred save keeps it until KLR_CacheCommitDeferredSave.
; @param DiscardCheckpoint {Boolean} True after a cold rebuild with a checkpoint.
; @returns {Boolean} True when the image was saved now.
KLR_CacheSaveIfOwned(md, logPath, DiscardCheckpoint := false) {
		if !KLRCache.disposable || !KLRCache.db || KLRCache.readonly
				return false
		if KLRCache.defer_saves {
				Pending := KLRCache.deferred_save
				KLRCache.deferred_save := Map("md", md, "log", logPath, "checkpoint",
						DiscardCheckpoint || ((Pending is Map) && Pending["checkpoint"]))
				return false
		}
		return _KLR_CacheSaveNow(md, logPath, DiscardCheckpoint)
}

; Persists the save a deferring worker requested, once its read completed.
; @returns {Boolean} True when an image was saved.
KLR_CacheCommitDeferredSave() {
		Pending := KLRCache.deferred_save
		KLRCache.deferred_save := 0
		if !(Pending is Map) || !KLRCache.disposable || !KLRCache.db || KLRCache.readonly
				return false
		return _KLR_CacheSaveNow(Pending["md"], Pending["log"], Pending["checkpoint"])
}

; Forgets the save a deferring worker requested after an incomplete read. The
; cache on disk stays the last image whose read completed.
; @returns {Boolean} True when a requested save was dropped.
KLR_CacheDropDeferredSave() {
		Dropped := KLRCache.deferred_save is Map
		KLRCache.deferred_save := 0
		return Dropped
}

_KLR_CacheSaveNow(md, logPath, DiscardCheckpoint) {
		global KLR_CACHE_MIN_SAVE_INTERVAL_S
		; Publishing copies every page of a multi-hundred-megabyte image, and an
		; open dashboard refreshes every few seconds. Persist on a cadence instead:
		; a skipped save only costs the next worker the tail it was going to read
		; anyway, while saving each tick would write the whole projection to disk
		; over and over to record a handful of keystrokes.
		; A purge does not wait: until the next save the file holds what it deleted.
		Purges := KLPF_PurgesOf(KLRCache.db)
		if !KLR_CacheSaveDue(KLRCache.saved_at, A_Now, KLR_CacheUnsavedBytes(KLRCache.last_sizes, KLRCache.saved_sizes))
						&& KLPF_ReadPurgeList(md, "read") == Purges
				return false
		if (KLR_CacheSave(KLRCache.db, KLRCache.last_sizes, md, logPath, KLRCache.ledger_snapshots) != 1)
				return false
		KLRCache.saved_at := A_Now
		KLRCache.saved_sizes := KLR_CopyOffsets(KLRCache.last_sizes)
		if !(KLPF_ReadPurgeList(md, "read") == Purges) && !KLPF_WriteAtomic(KLPF_PurgeListPath(md, "read"), Purges)
				KLR_PrefetchDebug(logPath, "KLR cache saved; its purges could not be written down")
		if DiscardCheckpoint
				KLR_RebuildDiscardCheckpoint(md)
		return true
}

/**
 * Whether the reader image is due for a save: never saved, saved under an
 * unreadable or future stamp, saved KLR_CACHE_MIN_SAVE_INTERVAL_S ago or more,
 * or carrying KLR_CACHE_MAX_UNSAVED_BYTES of ledger past the saved image.
 * @param {String} SavedAt The image's save stamp (YYYYMMDDHH24MISS), "" when none.
 * @param {String} Now The current stamp.
 * @param {Integer} UnsavedBytes Ledger bytes consumed past the saved image.
 * @returns {Boolean}
 */
KLR_CacheSaveDue(SavedAt, Now, UnsavedBytes) {
		global KLR_CACHE_MIN_SAVE_INTERVAL_S, KLR_CACHE_MAX_UNSAVED_BYTES
		if (SavedAt = "") || (UnsavedBytes >= KLR_CACHE_MAX_UNSAVED_BYTES)
				return true
		Age := -1
		try Age := DateDiff(Now, SavedAt, "Seconds")
		return !((Age >= 0) && (Age < KLR_CACHE_MIN_SAVE_INTERVAL_S))
}

/**
 * The ledger bytes consumed past the saved image, over every ledger.
 * @param {Map} Sizes absolute_path → consumed offset now.
 * @param {Map} SavedSizes absolute_path → offset the saved image holds.
 * @returns {Integer}
 */
KLR_CacheUnsavedBytes(Sizes, SavedSizes) {
		Total := 0
		for Path, Offset in Sizes
				Total += Max(0, Offset - SavedSizes.Get(Path, 0))
		return Total
}

KLR_CopyOffsets(offsets) {
		copy := Map()
		for path, offset in offsets
				copy[path] := offset
		return copy
}

KLR_TailSnapshots(tails) {
		snapshots := Map()
		for path, tail in tails {
				snapshots[path] := Map(
						"snapshot", tail["snapshot"],
						"end_offset", tail["end_offset"]
				)
		}
		return snapshots
}

KLR_CopyLedgerSnapshots(snapshots) {
		copy := Map()
		for path, snapshot in snapshots
				copy[path] := snapshot.Clone()
		return copy
}

KLR_PublishCandidate(candidate, sizes, snapshots) {
		old_db := 0
		previous_critical := A_IsCritical
		Critical("On")
		try {
				; Publish consumed identities with their offsets and handle. No timer
				; may associate new projection bytes with an old ledger identity.
				old_db := KLRCache.db
				KLRCache.db := candidate
				KLRCache.readonly := false
				KLRCache.last_sizes := sizes
				KLRCache.ledger_snapshots := snapshots
				KLRCache.pending_snapshots := Map()
		} finally {
				Critical(previous_critical ? previous_critical : "Off")
		}
		; sqlite3_close_v2 may enter the OS allocator. Keep it outside the critical
		; publication window. Immediate close relies on KLR_BuildDatabase running in
		; the disposable, single-flow /force worker guarded by
		; tests/meta/metrics/test_prefetch_worker.ahk. A future in-process caller
		; must add borrower ownership/deferred close before reusing this publication.
		if (old_db && old_db != candidate)
				try SQLite_Close(old_db)
}

; Materialise a cold database without touching KLRCache.  This also supplies
; the recovery path for a ledger that was compacted, removed, or replaced while
; a dashboard was open: the old projection remains live until this candidate is
; completely rebuilt and atomically published.
; A ledger that was replaced while it was read (a purge cleaned it, an encryption
; rewrote it) is read again from its start.
; @param Restarted {Boolean} Whether this is already the second read: a drive that
;   gives a file no lasting identity would start again without end.
KLR_BuildColdCandidate(md, logPath, Restarted := false) {
		global KLRLastReplayFailure, KLRReplayDiagnosticFn
		cold_tick := A_TickCount
		try LedgerPaths := KLR_ListLedgerPaths(md)
		catch Error as Failure {
				try LoggerError("KLReader", "Metrics ledger discovery failed: {1}", Failure.Message)
				return Map("ok", false, "db", 0, "sizes", Map())
		}
		db := KLR_OpenCandidate()
		KLR_PrefetchDebug(logPath, "KLR open returned db=" . db)
		if !db {
				try LoggerError("KLReader", "Metrics DB build failed — SQLite could not open the private candidate database. Dashboard shows no data.")
				return Map("ok", false, "db", 0, "sizes", Map())
		}
		KLR_PrefetchDebug(logPath, "KLR loading schema...")
		if !KLR_LoadSchema(db) {
				KLR_PrefetchDebug(logPath, "KLR schema load FAILED")
				try LoggerError("KLReader", "Metrics DB build failed — schema.sql missing or invalid. Dashboard shows no data.")
				try SQLite_Close(db)
				return Map("ok", false, "db", 0, "sizes", Map())
		}
		KLR_PrefetchDebug(logPath, "KLR schema OK")

		loaded_sizes := Map()
		loaded_snapshots := Map()
		; Offsets come from the FileObject position actually read, never a later
		; FileGetSize that could include a concurrent append not yet executed.
		for sql_path in LedgerPaths {
				loaded_offset := 0
				if !KLR_ExecLargeFile(db, sql_path, &loaded_offset, &loaded_snapshot) {
						if !Restarted && IsSet(loaded_snapshot) && loaded_snapshot.Get("replaced", false) {
								LoggerInfo("KLReader", "A device ledger was replaced while it was read; it is read again.")
								SQLite_Close(db)
								return KLR_BuildColdCandidate(md, logPath, true)
						}
						KLR_PrefetchDebug(logPath, "KLR ledger load FAILED: " . sql_path)
						try LoggerError("KLReader", "Metrics DB build failed while loading a device ledger. Dashboard retains its last-good data.")
						try SQLite_Close(db)
						return Map("ok", false, "db", 0, "sizes", Map())
				}
				loaded_sizes[sql_path] := loaded_offset
				loaded_snapshots[sql_path] := loaded_snapshot
		}
		; The cold build is the dashboard's entire latency budget and it grows with
		; the ledger, so every phase reports how long it took. Without these a build
		; that simply outgrew the window looks exactly like one that hung.
		phase_tick := A_TickCount
		KLR_PrefetchDebug(logPath, "KLR ledgers loaded=" . loaded_sizes.Count
				. " in " . (phase_tick - cold_tick) . "ms")

		; Durable raw rows are authoritative on a cold build. Reconstruct every
		; derived table on the candidate before it becomes observable.
		KLRLastReplayFailure := Map()
		if !KLR_PrepareTypingProjection(db) {
				KLR_PrefetchDebug(logPath, "KLR typing projection FAILED")
				try LoggerError("KLReader",
						"Metrics DB build failed while preparing typing projections. Dashboard retains its last-good data.")
				; The projection reads every typing row before the walker does, so a
				; malformed row is rejected here: its owned context must survive.
				Failure := KLRLastReplayFailure.Clone()
				if Failure.Count && HasMethod(KLRReplayDiagnosticFn, "Call")
						try KLRReplayDiagnosticFn.Call(Failure)
				try SQLite_Close(db)
				return Map("ok", false, "db", 0, "sizes", Map(),
						"failure", Failure)
		}
		KLR_PrefetchDebug(logPath, "KLR typing projection in "
				. (A_TickCount - phase_tick) . "ms")
		phase_tick := A_TickCount
		if !KLR_ClearAggregates(db) {
				try SQLite_Close(db)
				return Map("ok", false, "db", 0, "sizes", Map())
		}
		if !KLR_RebuildAggregates(db) {
				KLR_PrefetchDebug(logPath, "KLR aggregate rebuild FAILED")
				try LoggerError("KLReader",
						"Metrics DB aggregate rebuild failed. Dashboard retains its last-good data.")
				try SQLite_Close(db)
				return Map("ok", false, "db", 0, "sizes", Map())
		}
		KLR_PrefetchDebug(logPath, "KLR aggregates rebuilt in "
				. (A_TickCount - phase_tick) . "ms")
		phase_tick := A_TickCount
		replayed := KLR_RebuildWalkerAggregates(db, true)
		KLR_PrefetchDebug(logPath, "KLR walker replay=" . replayed . " in "
				. (A_TickCount - phase_tick) . "ms")
		if (replayed < 0) {
				Failure := KLRLastReplayFailure is Map
						? KLRLastReplayFailure.Clone() : Map()
				if Failure.Count && HasMethod(KLRReplayDiagnosticFn, "Call")
						try KLRReplayDiagnosticFn.Call(Failure)
				try SQLite_Close(db)
				return Map("ok", false, "db", 0, "sizes", Map(),
						"failure", Failure)
		}
		if (replayed > 0) {
				; The live batch contains the same flushed events that replay consumed.
				KLW_ResetBatch()
		} else {
				try KLR_InjectKlwBatch(db)
				catch Any as Failure {
						try SQLite_Close(db)
						throw Failure
				}
		}
		return Map("ok", true, "db", db, "sizes", loaded_sizes, "snapshots", loaded_snapshots)
}

; Stream a potentially multi-GB SQL file into `db` in 4 MB chunks.
; Reads raw UTF-8 bytes to avoid AHK string size limits and passes each
; chunk directly to SQLite_ExecBuf. A carry buffer (≤ one SQL line) holds
; any incomplete statement that was split across a chunk boundary —
; sqlite3_prepare_v2 consumes one statement per call via the tail pointer,
; so it is safe to split between complete statements at any semicolon.
KLR_ExecLargeFile(db, path, &loaded_offset, &loaded_snapshot := unset) {
		static CHUNK_BYTES := 4 * 1024 * 1024   ; 4 MB per read
		; Far above any single ledger statement, far below an allocation failure.
		static MAX_CARRY_CHARS := 32 * 1024 * 1024
		dbgPath := LoggerLogsDir() . "prefetch.log"
		loaded_offset := 0
		loaded_snapshot := Map("ok", false)
		; Open in binary mode (no encoding conversion). The raw bytes are UTF-8
		; exactly as SQLite expects — StrPut inside SQLite_ExecBuf handles the
		; AHK-side conversion only for the tiny carry string.
		try fh := FSOpenStrict(path, "r`n", "UTF-8")
		catch as err {
				try LoggerError("KLReader", "Metrics ledger open failed: {1}.", err.Message)
				return false
		}
		if !IsObject(fh)
				return false
		carry := ""
		nul_bytes := 0
		try {
				loop {
						read := KLR_ReadStableLedgerChunk(fh, path, CHUNK_BYTES)
						if !read["ok"] {
								loaded_snapshot := read
								return false
						}
						Snapshot := read["snapshot"]
						; Appends may join the next chunk, but a rewrite invalidates bytes
						; already executed while the writer was allowed between reads.
						if loaded_snapshot.Get("ok", false)
								&& (Snapshot["size"] < loaded_snapshot["size"]
										|| (Snapshot["size"] = loaded_snapshot["size"]
												? !KLR_LedgerWriteTimeIsSame(Snapshot, loaded_snapshot)
												: !KLR_LedgerContinues(path, loaded_snapshot))) {
								KLR_PrefetchDebug(dbgPath, "KLR ledger changed between streamed chunks")
								return false
						}
						chunk := read["text"]
						loaded_snapshot := Snapshot
						; A leading NUL compares equal to empty despite retained text.
						; Let the SQL parser count the hole and replay the following bytes.
						if (StrLen(chunk) = 0)
								break
						; Append the previous incomplete tail and execute every complete
						; statement. A complete invalid statement fails immediately.
						result := SQLite_ExecReturnCarry(db, carry . chunk)
						if !result.Get("ok", false) {
								KLR_PrefetchDebug(dbgPath, "KLR chunk exec FAILED at pos=" . fh.Pos
										. " carry_len=" . StrLen(carry) . " err=" . result.Get("error", ""))
								return false
						}
						nul_bytes += result.Get("nul_bytes", 0)
						carry := result.Get("carry", "")
						; The carry is one incomplete statement by construction. A carry that
						; outgrows a statement means the parser stopped consuming the ledger
						; and every later chunk is being appended to the same dead string;
						; fail here instead of growing it to gigabytes.
						if (StrLen(carry) > MAX_CARRY_CHARS) {
								KLR_PrefetchDebug(dbgPath, "KLR carry exceeded "
										. MAX_CARRY_CHARS . " chars at pos=" . fh.Pos)
								try LoggerError("KLReader", "Metrics ledger parsing stalled at byte {1} of '{2}'; retaining the last-good projection.", fh.Pos, path)
								return false
						}
				}
				loaded_offset := fh.Pos
				if !loaded_snapshot.Get("ok", false) || loaded_snapshot.Get("size", -1) < loaded_offset
						return false
		} catch as err {
				KLR_PrefetchDebug(dbgPath, "KLR ledger read threw: " . err.Message)
				try LoggerError("KLReader", "Metrics ledger read failed: {1}.", err.Message)
				return false
		} finally {
				try fh.Close()
		}
		if nul_bytes {
				KLR_PrefetchDebug(dbgPath, "KLR skipped " . nul_bytes . " NUL byte(s)")
				try LoggerWarn("KLReader", "Metrics ledger '{1}' contains {2} NUL byte(s) from an interrupted append; the hole was skipped.", path, nul_bytes)
		}
		; Flush any trailing SQL (open transaction being written by keystats,
		; or a compacted file whose last COMMIT has no trailing newline).
		if (carry != "" && !SQLite_Exec(db, carry)) {
				KLR_PrefetchDebug(dbgPath, "KLR trailing carry exec FAILED len=" . StrLen(carry))
				return false
		}
		; A writer can be pre-empted after a complete INSERT semicolon but before
		; COMMIT. sqlite3_prepare then reports no textual carry even though the
		; transaction is incomplete. Never publish or advance that boundary.
		if !SQLite_IsAutocommit(db) {
				KLR_PrefetchDebug(dbgPath, "KLR ledger ended mid-transaction")
				try LoggerError("KLReader", "Metrics ledger ended inside an open transaction; retaining the last-good projection.")
				return false
		}
		return true
}

; Execute as many complete SQL statements from `sql` as sqlite3_prepare_v2
; can parse. Returns {ok, carry, error, nul_bytes}: carry is populated only
; when the remaining bytes cannot be a complete statement, while complete
; invalid SQL and step failures return ok=false. This lets KLR_ExecLargeFile
; keep a carry of ≤ 1 statement rather than the entire pre-COMMIT block
; (which can be 170 MB for compacted files).
SQLite_ExecReturnCarry(db, sql) {
		if !db
				return Map("ok", false, "carry", "", "error", "missing database",
						"nul_bytes", 0)
		n := StrPut(sql, "UTF-8")
		if (n <= 1)
				return Map("ok", true, "carry", "", "error", "", "nul_bytes", 0)
		sql_buf := Buffer(n, 0)
		StrPut(sql, sql_buf, "UTF-8")

		cur  := sql_buf.Ptr
		end_ := cur + n - 1   ; exclude trailing NUL
		nul_bytes := 0
		pstmt_buf := Buffer(8, 0)
		ptail_buf := Buffer(8, 0)
		while (cur < end_) {
				; An interrupted append (the file length was committed before the data
				; reached the disk) leaves a NUL hole between two complete transactions.
				; sqlite3_prepare_v2 is called with nByte=-1 and therefore reads the hole
				; as end of input: without this skip the parser stops making progress and
				; every later chunk is carried forward instead of executed.
				if (NumGet(cur, 0, "UChar") = 0) {
						while (cur < end_ && NumGet(cur, 0, "UChar") = 0) {
								cur += 1
								nul_bytes += 1
						}
						continue
				}
				NumPut("Ptr", 0, pstmt_buf, 0)
				NumPut("Ptr", 0, ptail_buf, 0)
				rc := DllCall(SQLiteConst.DLL . "\sqlite3_prepare_v2",
						"Ptr",  db,
						"Ptr",  cur,
						"Int",  -1,
						"Ptr",  pstmt_buf.Ptr,
						"Ptr",  ptail_buf.Ptr,
						"Int")
				pstmt := NumGet(pstmt_buf, 0, "Ptr")
				ptail := NumGet(ptail_buf, 0, "Ptr")
				if (rc != SQLiteConst.OK) {
						remaining_bytes := end_ - cur
						remaining := remaining_bytes > 0
								? StrGet(cur, remaining_bytes, "UTF-8") : ""
						complete := DllCall(SQLiteConst.DLL . "\sqlite3_complete",
								"Ptr", cur, "Int")
						; Only a syntax failure can describe a split statement. Resource
						; and connection failures remain failures regardless of punctuation.
						if !complete && (rc & 0xFF) = SQLiteConst.ERROR
								return Map("ok", true, "carry", remaining, "error", "",
										"nul_bytes", nul_bytes)
						try LoggerError("KLReader", "Metrics SQL prepare failed (rc={1}): {2}", rc, SQLite_LastError(db))
						return Map("ok", false, "carry", "", "error", SQLite_LastError(db),
								"nul_bytes", nul_bytes, "retry", (rc & 0xFF) != SQLiteConst.ERROR)
				}
				if !pstmt {
						; prepare_v2 found no statement: what is left is whitespace, a
						; comment, or both, and it reports the end of its NUL-terminated
						; view as the tail. A tail short of the buffer means an embedded
						; NUL hole follows, so resume there and let the skip above consume
						; it. Otherwise these bytes are the buffer's trailing whitespace or
						; a « -- » comment whose closing newline is in the next chunk, and
						; an unfinished comment must be carried. Closed trivia is consumed:
						; retaining it would reject every otherwise complete refresh.
						if (ptail && ptail > cur && ptail < end_) {
								cur := ptail
								continue
						}
						remaining := StrGet(cur, end_ - cur, "UTF-8")
						return Map("ok", true,
								"carry", _SQLite_TriviaCarry(remaining),
								"error", "", "nul_bytes", nul_bytes)
				}
				Loop {
						step_rc := DllCall(SQLiteConst.DLL . "\sqlite3_step", "Ptr", pstmt, "Int")
						if (step_rc != SQLiteConst.ROW)
								break
				}
				if (step_rc != SQLiteConst.DONE) {
						; A prepared statement can fail because of mutable database state,
						; including constraints or triggers, without invalid source bytes.
						try LoggerError("KLReader", "Metrics SQL step failed (rc={1}): {2}", step_rc, SQLite_LastError(db))
						SQLite_FinalizeStatement(pstmt)
						return Map("ok", false, "carry", "", "error", SQLite_LastError(db),
								"nul_bytes", nul_bytes, "retry", true)
				}
				finalize_rc := SQLite_FinalizeStatement(pstmt)
				if (finalize_rc != SQLiteConst.OK) {
						try LoggerError("KLReader", "Metrics SQL finalize failed (rc={1}): {2}", finalize_rc, SQLite_LastError(db))
						return Map("ok", false, "carry", "", "error", SQLite_LastError(db),
								"nul_bytes", nul_bytes, "retry", true)
				}
				if (!ptail || ptail <= cur) {
						try LoggerError("KLReader", "Metrics SQL parser made no forward progress.")
						return Map("ok", false, "carry", "", "error", "no parser progress",
								"nul_bytes", nul_bytes)
				}
				cur  := ptail
		}
		return Map("ok", true, "carry", "", "error", "", "nul_bytes", nul_bytes)
}

; SQLite has already classified this remainder as containing no statement.
; Retain only potentially unfinished input: closed comments cannot prevent an
; incremental publication, but losing an open comment head corrupts the next chunk.
_SQLite_TriviaCarry(Text) {
	SearchFrom := 1
	while (CommentAt := RegExMatch(Text, "--|/\*", &CommentMatch, SearchFrom)) {
		LineComment := CommentMatch[0] == "--"
		; SQLite ends a line comment on LF, not on a standalone CR.
		CommentEnd := InStr(Text, LineComment ? "`n" : "*/", true, CommentAt + 2)
		if !CommentEnd
			return Text
		SearchFrom := CommentEnd + (LineComment ? 1 : 2)
	}
	return ""
}

; Read from a byte boundary that was observed on the FileObject itself.  The
; returned end_offset therefore names exactly the bytes present in `sql`, even
; when the writer appends between FileGetSize and Read.
KLR_LedgerSnapshotFromHandle(file_handle) {
		; The adapter owns the Win32 call. Volume/file index identifies replacement
		; files; the 100 ns FILETIME detects a same-length in-place repair.
		return FSHandleSnapshot(file_handle)
}

KLR_LedgerSnapshot(path) {
		try fh := FSOpenStrict(path, "r")
		catch as err {
				try LoggerError("KLReader", "Metrics ledger snapshot open failed: {1}.", err.Message)
				return Map("ok", false)
		}
		if !IsObject(fh)
				return Map("ok", false)
		try {
				Snapshot := KLR_LedgerSnapshotFromHandle(fh.Handle)
				if Snapshot["ok"]
						Snapshot["tail"] := _KLR_LedgerTail(fh, Snapshot["size"])
				return Snapshot
		} finally {
				try fh.Close()
		}
}

; The digest of the last bytes a ledger holds before End: what tells an append from
; another content written into the same file, which has other bytes there.
; @returns {String} "" when they could not be read: such a ledger continues nothing.
_KLR_LedgerTail(File, End) {
		Count := Min(End, RegistryLimitsCount("limits", "ledger_read_tail_bytes"))
		if !Count
				return "empty"
		Bytes := Buffer(Count)
		File.Pos := End - Count
		return File.RawRead(Bytes, Count) = Count ? CryptoSha256Bytes(Bytes) : ""
}

; Whether a ledger that grew still holds what was read of it, up to its former end.
; @param Consumed {Map} The snapshot of the bytes that were read.
; @throws {KLRLedgerSnapshotError} When the ledger cannot be read: that proves nothing.
KLR_LedgerContinues(path, Consumed) {
		try fh := FSOpenStrict(path, "r")
		catch as err
				throw KLRLedgerSnapshotError("Metrics ledger could not be compared with what was read: " . err.Message)
		try Tail := _KLR_LedgerTail(fh, Consumed["size"])
		finally fh.Close()
		return Tail != "" && Tail == Consumed["tail"]
}

KLR_LedgerFileIsSame(left, right) {
		if !(left is Map) || !(right is Map)
				return false
		return left.Get("ok", false) && right.Get("ok", false)
				&& left.Get("volume", -1) = right.Get("volume", -2)
				&& left.Get("index_high", -1) = right.Get("index_high", -2)
				&& left.Get("index_low", -1) = right.Get("index_low", -2)
}

KLR_LedgerSnapshotIsSame(left, right) {
		return KLR_LedgerFileIsSame(left, right)
				&& left.Get("size", -1) = right.Get("size", -2)
				&& KLR_LedgerWriteTimeIsSame(left, right)
}

KLR_LedgerWriteTimeIsSame(left, right) {
		return left.Get("write_high", -1) = right.Get("write_high", -2)
				&& left.Get("write_low", -1) = right.Get("write_low", -2)
}

; Copy bytes only while no writable handle can still compensate its append.
; Release the native sharing guard before SQL execution: a cold reconstruction
; must not exclude the writer while processing the previously copied chunk.
; @param Reader {File} Open ledger reader positioned at the next byte boundary.
; @param Path {String} Ledger path whose native identity must match Reader.
; @param Count {Integer} Maximum characters to read, or -1 for the whole tail.
; @returns {Map} ok, copied text, and the snapshot observed under the guard;
;   replaced when Path leads to another file than Reader.
KLR_ReadStableLedgerChunk(Reader, Path, Count := -1) {
	Guard := 0
	try {
		Guard := FSOpenStrict(Path, "r-w", "UTF-8")
		if !IsObject(Guard)
			return Map("ok", false)
		; FileOpen prefetches for BOM detection. Accessing Handle discards that
		; buffer, so bytes fetched before the guard cannot bypass this read.
		Snapshot := KLR_LedgerSnapshotFromHandle(Reader.Handle)
		if !KLR_LedgerFileIsSame(Snapshot, KLR_LedgerSnapshotFromHandle(Guard.Handle))
			return Map("ok", false, "replaced", true)
		Text := Count = -1 ? Reader.Read() : Reader.Read(Count)
		; File.Read may return empty/partial text on a native byte-lock refusal.
		; The sharing guard fixes the observed EOF for the duration of this read.
		EndOffset := Reader.Pos
		Snapshot["tail"] := _KLR_LedgerTail(Guard, Snapshot["size"])
		if (Count = -1 && EndOffset != Snapshot["size"])
				|| (StrLen(Text) = 0 && EndOffset < Snapshot["size"])
			throw Error("Metrics ledger read stopped before its observed end.")
		return Map("ok", true, "text", Text, "snapshot", Snapshot)
	} catch Error as Failure {
		try LoggerError("KLReader", "Stable ledger read failed; retaining the last-good projection: {1}.",
			Failure.Message)
		return Map("ok", false)
	} finally {
		if IsObject(Guard)
			Guard.Close()
	}
}

KLR_ReadLedgerTail(path, start_offset) {
		try fh := FSOpenStrict(path, "r", "UTF-8")
		catch as err {
				try LoggerError("KLReader", "Incremental ledger open failed: {1}.", err.Message)
				return Map("ok", false, "sql", "", "end_offset", start_offset)
		}
		if !IsObject(fh)
				return Map("ok", false, "sql", "", "end_offset", start_offset)
		try {
				fh.Seek(start_offset, 0)
				read := KLR_ReadStableLedgerChunk(fh, path)
				if !read["ok"]
						return Map("ok", false, "sql", "", "end_offset", start_offset)
				appended := read["text"]
				end_offset := fh.Pos
				snapshot := read["snapshot"]
				if !snapshot.Get("ok", false) {
						try LoggerError("KLReader", "Incremental ledger snapshot failed after reading '{1}'.", path)
						return Map("ok", false, "sql", "",
								"end_offset", start_offset)
				}
		} catch as err {
				try LoggerError("KLReader", "Incremental ledger read failed: {1}.", err.Message)
				return Map("ok", false, "sql", "", "end_offset", start_offset)
		} finally {
				try fh.Close()
		}
		return Map("ok", true, "sql", appended,
				"end_offset", end_offset, "snapshot", snapshot)
}

; Snapshot every ledger without mutating the published DB or offsets. A failed
; candidate retains only bounded snapshots. Once any participating file changes,
; every tail is reread from its unchanged published offset so multiple devices
; still participate in one all-or-nothing publication.
KLR_PrepareIncremental(md, logPath) {
		try LedgerPaths := KLR_ListLedgerPaths(md)
		catch Error as Failure {
				try LoggerError("KLReader", "Incremental ledger discovery failed: {1}", Failure.Message)
				return Map("ok", false, "rebuild", false, "changed", false, "tails", Map())
		}
		by_root := md . "by_device\"
		if !DirExist(by_root) {
				if KLRCache.last_sizes.Count {
						try LoggerError("KLReader", "The cached metrics ledger root disappeared; rebuilding from source.")
						return Map("ok", false, "rebuild", true, "changed", false,
								"tails", Map())
				}
				; A never-published ledger can disappear with its parent directory.
				; Retire that pending identity just as the per-file scan below does.
				return Map("ok", true, "rebuild", false, "changed", KLRCache.pending_snapshots.Count > 0,
						"tails", Map())
		}

		current_snapshots := Map()
		seen_paths := Map()
		changed := false
		for sql_path in LedgerPaths {
				seen_paths[sql_path] := true
				snapshot := KLR_LedgerSnapshot(sql_path)
				if !snapshot.Get("ok", false) {
						try LoggerError("KLReader", "Incremental ledger snapshot failed for '{1}'.", sql_path)
						return Map("ok", false, "rebuild", false, "changed", changed,
								"tails", Map())
				}
				current_snapshots[sql_path] := snapshot
				size := snapshot["size"]
				published := KLRCache.last_sizes.Has(sql_path)
						? KLRCache.last_sizes[sql_path] : 0
				if KLRCache.last_sizes.Has(sql_path)
						&& !KLR_LedgerFileIsSame(snapshot, KLRCache.ledger_snapshots.Get(sql_path, 0)) {
						try LoggerWarn("KLReader", "Metrics ledger identity changed after consumption for '{1}'; rebuilding from source.", sql_path)
						return Map("ok", false, "rebuild", true, "changed", true, "tails", Map())
				}
				if (size < published) {
						try LoggerError("KLReader", "Metrics ledger shrank after its cached offset; rebuilding from source.")
						return Map("ok", false, "rebuild", true, "changed", changed,
								"tails", Map())
				}
				if KLRCache.ledger_snapshots.Has(sql_path) {
						Consumed := KLRCache.ledger_snapshots[sql_path]
						if size = Consumed["size"] && !KLR_LedgerWriteTimeIsSame(snapshot, Consumed) {
								try LoggerWarn("KLReader", "Metrics ledger changed without growth; rebuilding from source.")
								return Map("ok", false, "rebuild", true, "changed", true, "tails", Map())
						}
				}

				if KLRCache.pending_snapshots.Has(sql_path) {
						pending := KLRCache.pending_snapshots[sql_path]
						pending_end := pending.Get("end_offset", published)
						pending_snapshot := pending.Get("snapshot", 0)
						if !KLR_LedgerFileIsSame(snapshot, pending_snapshot) {
								; A replacement file invalidates every old byte boundary. Rebuild
								; all ledgers cold rather than seeking an offset from another file.
								try LoggerWarn("KLReader", "Metrics ledger identity changed for '{1}' while a writer tail was pending; rebuilding from source.", sql_path)
								return Map("ok", false, "rebuild", true,
										"changed", true, "tails", Map())
						}
						if !KLR_LedgerSnapshotIsSame(snapshot, pending_snapshot)
								|| pending_end < published || size != pending_end {
								; Size alone cannot distinguish a stable partial write from an in-place
								; repair of exactly the same byte length. Identity + 100 ns FILETIME +
								; the exact FileObject end offset form the retry-change detector.
								changed := true
						}
				} else if (size > published) {
						changed := true
				}
		}

		for cached_path, _ in KLRCache.last_sizes {
				if !seen_paths.Has(cached_path) {
						try LoggerError("KLReader", "A cached metrics ledger disappeared; rebuilding from source.")
						return Map("ok", false, "rebuild", true, "changed", changed,
								"tails", Map())
				}
		}
		for pending_path, _ in KLRCache.pending_snapshots {
				if !seen_paths.Has(pending_path) {
						; A never-published new ledger can disappear without appearing in
						; last_sizes. Mark the pending snapshot consumed so the stable-tail
						; fast path cannot retain an orphan forever.
						changed := true
				}
		}

		; A stable failed boundary cannot become valid. Avoid both the O(database)
		; clone and rereading a potentially huge SQL transaction until its snapshot
		; changes. No SQL string survives the call that first observed the failure.
		if (KLRCache.pending_snapshots.Count > 0 && !changed)
				return Map("ok", true, "rebuild", false, "changed", false,
						"tails", Map())

		tails := Map()
		for sql_path, snapshot in current_snapshots {
				published := KLRCache.last_sizes.Has(sql_path)
						? KLRCache.last_sizes[sql_path] : 0
				if (snapshot["size"] = published)
						continue
				tail := KLR_ReadLedgerTail(sql_path, published)
				if !tail.Get("ok", false)
						return Map("ok", false, "rebuild", false,
								"changed", changed, "tails", tails)
				if !KLR_LedgerFileIsSame(snapshot, tail.Get("snapshot", 0))
						return Map("ok", false, "rebuild", true, "changed", true, "tails", Map())
				if (tail.Get("end_offset", published) <= published
								|| StrLen(tail.Get("sql", "")) = 0) {
						try LoggerError("KLReader", "Incremental ledger grew but produced no readable SQL bytes.")
						return Map("ok", false, "rebuild", false, "changed", changed,
								"tails", tails)
				}
				; Compared once the tail is read: a rewrite before the read is seen here
				try Continues := !published || KLR_LedgerContinues(sql_path, KLRCache.ledger_snapshots[sql_path])
				catch KLRLedgerSnapshotError as Failure {
						try LoggerError("KLReader", "Incremental ledger comparison failed: {1}.", RTrim(Failure.Message, "."))
						return Map("ok", false, "rebuild", false, "changed", changed, "tails", Map())
				}
				if !Continues {
						try LoggerWarn("KLReader", "Metrics ledger was rewritten in place and grew; rebuilding from source.")
						return Map("ok", false, "rebuild", true, "changed", true, "tails", Map())
				}
				tails[sql_path] := tail
		}
		return Map("ok", true, "rebuild", false, "changed", changed,
				"tails", tails)
}

; Execute prepared tails on an unpublished candidate. A textual carry OR an
; open SQLite transaction is an interrupted append, not a successful refresh.
; The caller discards the candidate and retains bounded path-specific metadata.
KLR_ApplyIncremental(db, tails, logPath) {
		; An image restored from an earlier worker may predate the purge triggers;
		; they must exist before a tail can carry a tombstone or a purged row.
		if !KLR_LoadPurgeSchema(db) {
				try LoggerError("KLReader", "Metrics purge triggers could not be installed; retaining the last-good dashboard projection.")
				return Map("ok", false, "incomplete", false, "retry", false)
		}
		total_new := 0
		for sql_path, tail in tails {
				result := SQLite_ExecReturnCarry(db, tail["sql"])
				if !result.Get("ok", false) {
						try LoggerError("KLReader", "Incremental metrics SQL execution failed; retaining the last-good dashboard projection.")
						return Map("ok", false, "incomplete", false, "retry", result.Get("retry", false))
				}
				if result.Get("nul_bytes", 0) {
						KLR_PrefetchDebug(logPath, "KLR incremental skipped "
								. result["nul_bytes"] . " NUL byte(s) for " . sql_path)
						try LoggerWarn("KLReader", "Metrics ledger '{1}' contains {2} NUL byte(s) from an interrupted append; the hole was skipped.", sql_path, result["nul_bytes"])
				}
				if (result.Get("carry", "") != "" || !SQLite_IsAutocommit(db)) {
						KLR_PrefetchDebug(logPath, "KLR incremental writer boundary incomplete for " . sql_path)
						return Map("ok", false, "incomplete", true)
				}
				published := KLRCache.last_sizes.Has(sql_path)
						? KLRCache.last_sizes[sql_path] : 0
				total_new += tail["end_offset"] - published
		}
		KLR_PrefetchDebug(logPath, "KLR incremental: " . total_new . " new byte(s) validated")
		return Map("ok", true, "incomplete", false)
}





; ================================================================
; ================================================================
; ======= 4/ Aggregate rebuild from raw events (in-memory) =======
; ================================================================
; ================================================================

; The durable events_typing row remains encrypted. Projection consumers use a
; MEMORY-only TEMP table excluded from main-database backup. Only numeric counts
; survive in the durable image; workers decrypt the dates they must replay.
KLR_EnsureTypingProjectionTable(db) {
		try {
				if SQLite_Query(db, "PRAGMA temp_store;")[1]["temp_store"] != 2 {
						; Changing this pragma deletes TEMP objects. Refuse foreign ownership.
						if SQLite_Query(db, "SELECT COUNT(*) AS n FROM sqlite_temp_master;")[1]["n"]
								throw Error("Typing projection requires ownership of temporary storage.")
						if !SQLite_Exec(db, "PRAGMA temp_store=MEMORY;")
								return false
				}
				if SQLite_Query(db, "SELECT sqlite_compileoption_used('TEMP_STORE=0') AS forced_file;")[1]["forced_file"]
						throw Error("SQLite forces temporary payload storage to disk.")
		} catch Error as Failure {
				try LoggerError("KLReader", "Typing projection storage initialization failed: {1}.", Failure.Message)
				return false
		}
		if !SQLite_Exec(db,
				"CREATE TEMP TABLE IF NOT EXISTS klr_reader_typing_payload ("
				. "device_id TEXT NOT NULL, event_id INTEGER NOT NULL, "
				. "events_json TEXT NOT NULL, "
				. "PRIMARY KEY (device_id, event_id)) WITHOUT ROWID;"
				. "CREATE TABLE IF NOT EXISTS klr_reader_typing_counts ("
				. "device_id TEXT NOT NULL, event_id INTEGER NOT NULL, chars INTEGER NOT NULL, "
				. "pauses INTEGER, think_time_ms INTEGER, think_pause_ms INTEGER, "
				. "PRIMARY KEY (device_id, event_id)) WITHOUT ROWID;")
				return false
		; Upgrade the same numeric owner in place. Nullable additions identify
		; old chars-only rows without treating their missing metrics as zero.
		; ALTER preserves existing refusal triggers and never persists payloads.
		try {
				Columns := Map()
				for Column in SQLite_Query(db, "PRAGMA table_info(klr_reader_typing_counts);")
						Columns[StrLower(Column["name"])] := true
				for Name in ["pauses", "think_time_ms", "think_pause_ms"]
						if !Columns.Has(Name)
								if !SQLite_Exec(db, "ALTER TABLE klr_reader_typing_counts ADD COLUMN " . Name . " INTEGER;")
										return false
		} catch Error as Failure {
				try LoggerError("KLReader", "Typing numeric projection migration failed.")
				return false
		}
		return true
}

; Whether an event the walker would count holds something else than a text for its
; character. No driver writes one, and its token cannot be stored: the replay of
; every row was refused for it.
_KLR_LacksCharacter(Events) {
		for Event in Events
				if (Event is Array) && Event.Length >= 2 && !(Event[1] is String)
						return true
		return false
}

KLR_NormalizeTypingEventsJson(RawValue, DeviceId, EventId, &ClearJson, &DecodedEvents := unset) {
		Encrypted := KL_Enc_IsEncrypted(RawValue)
		ClearJson := RawValue
		if Encrypted {
				try ClearJson := KL_Enc_Decrypt(RawValue, true)
				catch as err {
						try LoggerError("KLReader",
								"Encrypted typing projection decrypt failed for device={1} id={2}: {3}.",
								DeviceId, EventId, err.Message)
						return false
				}
				if (ClearJson = "") {
						; Another computer's vault, before its code is typed, or a lost key: the
						; row counts for nothing. Refusing it would hide every other row. The
						; image says so and is built again once a key was added (cache.ahk).
						if !KLRCache.unread
								try LoggerWarn("KLReader",
										"Sealed rows that no key opens on this computer are left out of the totals.")
						KLRCache.unread := true
						ClearJson := "[]"
						DecodedEvents := []
						return true
				}
		}

		Decoded := 0
		try Decoded := KL_JsonDecode(ClearJson)
		if (Decoded is Array) {
				DecodedEvents := Decoded
				if !_KLR_LacksCharacter(Decoded)
						return true
				; Damaged, it counts for nothing, as a sealed row does. Its place is told,
				; never its keys.
				try LoggerWarn("KLReader",
						"Typing row left out of the totals, it holds no character where one is due (device={1} id={2}).",
						DeviceId, EventId)
				ClearJson := "[]"
				DecodedEvents := []
				return true
		}
		if Encrypted {
				try LoggerError("KLReader",
						"Encrypted typing projection decoded to an invalid payload for device={1} id={2}.",
						DeviceId, EventId)
				return false
		}
		; Legacy plaintext rows could contain an empty/object payload. Preserve the
		; established safe-skip semantics without letting one malformed JSON value
		; abort every otherwise valid aggregate query.
		ClearJson := "[]"
		DecodedEvents := []
		return true
}

; Preserve native integer sums exactly and the existing IEEE Float domain.
; An unrepresentable result rejects the private candidate instead of wrapping
; a negative metric or serializing an infinity into generated SQL.
_KLR_AddThinkingTime(Total, Added) {
		static MaxInteger := 0x7FFFFFFFFFFFFFFF
		static MaxFinite := 1.7976931348623157e+308
		Added := Added + 0
		if !(Added >= 0 && Added <= MaxFinite && Total >= 0 && Total <= MaxFinite)
				throw ValueError("Thinking-time inputs must be finite and nonnegative.")
		if Total is Integer && Added is Integer && Total > MaxInteger - Added
				throw ValueError("Thinking-time integer sum exceeds its native domain.")
		Sum := Total + Added
		if !(Sum >= 0 && Sum <= MaxFinite)
				throw ValueError("Thinking-time sum must remain finite and nonnegative.")
		return Sum
}

; Seventeen significant digits preserve the already-computed IEEE Float when
; SQLite parses the literal. Integers keep their exact native decimal spelling.
_KLR_ThinkingTimeSql(Value) {
		return Value is Integer ? String(Value) : Format("{:.17g}", Value)
}

; Same event-level thinking-pause rules as the walker: manual backspaces
; count too, whereas synthetic events and shortcut-only entries do not.
_KLR_TypingPauseCounts(Events, ThinkPause) {
		Pauses := 0, ThinkTime := 0
		for Event in Events {
				if !(Event is Array) || Event.Length < 2
						continue
				Meta := Event.Length >= 3 && Event[3] is Map ? Event[3] : Map()
				if Meta.Get("s", false) || Meta.Get("sc", "") != ""
						continue
				if Event[2] > ThinkPause {
						Pauses += 1
						ThinkTime := _KLR_AddThinkingTime(ThinkTime, Event[2])
				}
		}
		return [Pauses, ThinkTime]
}

; A persisted row is reusable only when all numeric metrics belong to the
; current threshold. Resident refreshes need no clear historical TEMP payload.
_KLR_TypingCountsMissing(ThinkPause) {
		return "c.device_id IS NULL OR c.pauses IS NULL OR c.think_time_ms IS NULL"
				. " OR c.think_pause_ms IS NULL OR c.think_pause_ms!=" . ThinkPause
}

; Populate numeric counts and optional clear replay payloads in bounded pages.
; The authoritative events_typing ciphertext is never updated. Invalid envelopes
; reject the candidate rather than silently dropping metrics. Resident clones
; reuse persisted counts; workers decrypt only dates needing a walker replay.
; @param db {Integer} Reader-owned database handle.
; @param Dates {Integer|Array} 0 for all dates, otherwise affected replay dates.
; @param IncludePayload {Boolean} Whether to retain clear events for the walker.
; @returns {Boolean} Whether every requested projection row was prepared.
KLR_PrepareTypingProjection(db, Dates := 0, IncludePayload := true, Scoped := false) {
		ThinkPause := KLWConst.THINK_PAUSE_MS
		if !KLR_EnsureTypingProjectionTable(db)
				return false
		if !(Dates is Array)
				return _KLR_PrepareTypingPages(db, Dates, IncludePayload, false, ThinkPause)
		; Select missing scoped keys once: the date index otherwise sorts the
		; same source rows for every page. TEMP storage stays off the disk image.
		Created := false
		Success := false
		try {
				Created := SQLite_Exec(db, "CREATE TEMP TABLE klr_reader_typing_keys ("
						. "device_id TEXT NOT NULL,event_id INTEGER NOT NULL,"
						. "PRIMARY KEY(device_id,event_id)) WITHOUT ROWID;")
				if Created && SQLite_Exec(db,
						"INSERT INTO temp.klr_reader_typing_keys SELECT t.device_id,t.id "
						. "FROM events_typing AS t "
						. "LEFT JOIN temp.klr_reader_typing_payload AS p "
						. "ON p.device_id=t.device_id AND p.event_id=t.id "
						. "LEFT JOIN klr_reader_typing_counts AS c "
						. "ON c.device_id=t.device_id AND c.event_id=t.id "
						. "WHERE (" . _KLR_TypingCountsMissing(ThinkPause) . (IncludePayload
								? " OR (p.device_id IS NULL" . (Scoped ? KLR_ReplayScopeSql("t") : "") . ")" : "")
						. ")" . _KLR_DateScope(Dates, "t.date") . ";")
						Success := _KLR_PrepareTypingPages(db, Dates, IncludePayload, true, ThinkPause)
		} catch {
				Success := false
		} finally {
				; A preexisting table belongs to another operation; never remove it.
				if Created {
						try {
								if !SQLite_Exec(db, "DROP TABLE temp.klr_reader_typing_keys;")
										Success := false
						} catch {
								Success := false
						}
				}
		}
		if !Success
				try LoggerError("KLReader", "Scoped typing projection failed; discard the private candidate.")
		return Success
}

; Page an immutable private source, optionally through owned scoped keys.
_KLR_PrepareTypingPages(db, Dates, IncludePayload, Scoped := false, ThinkPause := unset) {
		if !IsSet(ThinkPause)
				ThinkPause := KLWConst.THINK_PAUSE_MS
		static PAGE_ROWS := 128
		HaveCursor := false
		LastDevice := ""
		LastId := 0
		RowIndex := 0
		loop {
				; A row-value bound exposes both columns to the planner, allowing a
				; primary-index seek past this device's already completed IDs.
				CursorWhere := Scoped
						? (HaveCursor ? " WHERE (k.device_id,k.event_id) > (" . SQLite_Q(LastDevice) . "," . LastId . ")" : "")
						: HaveCursor
						? " AND (t.device_id, t.id) > (" . SQLite_Q(LastDevice) . "," . LastId . ")"
						: ""
				try Rows := SQLite_Query(db, Scoped
						? "SELECT t.device_id, t.id, t.ts, t.events_json FROM temp.klr_reader_typing_keys AS k "
								. "JOIN events_typing AS t ON t.device_id=k.device_id AND t.id=k.event_id"
								. CursorWhere . " ORDER BY k.device_id,k.event_id LIMIT " . PAGE_ROWS . ";"
						:
						"SELECT t.device_id, t.id, t.ts, t.events_json "
						. "FROM events_typing AS t "
						. "LEFT JOIN temp.klr_reader_typing_payload AS p "
						. "ON p.device_id=t.device_id AND p.event_id=t.id "
						. "LEFT JOIN klr_reader_typing_counts AS c "
						. "ON c.device_id=t.device_id AND c.event_id=t.id "
						. "WHERE (" . _KLR_TypingCountsMissing(ThinkPause) . (IncludePayload ? " OR p.device_id IS NULL" : "")
						. ")" . _KLR_DateScope(Dates, "t.date") . CursorWhere
						. " ORDER BY t.device_id, t.id LIMIT " . PAGE_ROWS . ";")
				catch Error as Err {
						try LoggerError("KLReader", "Typing projection query failed: {1}", Err.Message)
						return false
				}
				if (Rows.Length = 0)
						break
				BatchSql := "BEGIN IMMEDIATE;"
				for Row in Rows {
						DeviceId := KLR_RowValue(Row, "device_id", "")
						EventId := KLR_RowValue(Row, "id", 0)
						RowIndex += 1
						ClearJson := ""
						if !KLR_NormalizeTypingEventsJson(
								KLR_RowValue(Row, "events_json", ""),
								DeviceId, EventId, &ClearJson, &DecodedEvents)
								return false
						try PauseCounts := _KLR_TypingPauseCounts(DecodedEvents, ThinkPause)
						catch Error as Failure {
								try LoggerError("KLReader", "Typing pause projection failed for device={1} id={2}.", DeviceId, EventId)
								KLR_CaptureReplayFailure("typing-projection", DeviceId, RowIndex, EventId,
										KLR_RowValue(Row, "ts", "unknown"), Failure.Message, Failure)
								return false
						}
						BatchSql .= "INSERT INTO klr_reader_typing_counts "
								. "(device_id,event_id,chars,pauses,think_time_ms,think_pause_ms) SELECT "
								. SQLite_Q(DeviceId) . "," . EventId . ",COUNT(*),"
								. PauseCounts[1] . "," . _KLR_ThinkingTimeSql(PauseCounts[2]) . "," . ThinkPause . " FROM json_each("
								. SQLite_Q(ClearJson) . ") AS ev WHERE COALESCE(json_extract(ev.value,'$[2].s'),0)<>1 "
								. "ON CONFLICT(device_id,event_id) DO UPDATE SET chars=excluded.chars,"
								. "pauses=excluded.pauses,think_time_ms=excluded.think_time_ms,think_pause_ms=excluded.think_pause_ms;"
						if IncludePayload
								BatchSql .= "INSERT INTO temp.klr_reader_typing_payload "
								. "(device_id,event_id,events_json) VALUES ("
								. SQLite_Q(DeviceId) . "," . EventId . ","
								. SQLite_Q(ClearJson) . ") ON CONFLICT(device_id,event_id) DO UPDATE SET events_json=excluded.events_json;"
						LastDevice := DeviceId
						LastId := EventId
				}
				BatchSql .= "COMMIT;"
				if !SQLite_Exec(db, BatchSql) {
						try LoggerError("KLReader",
								"Typing projection cache write failed; retaining the last-good dashboard projection.")
						return false
				}
				HaveCursor := true
		}
		return ThinkPause = KLWConst.THINK_PAUSE_MS
}

; Delete all agg_* rows from the in-memory DB so that KLR_RebuildAggregates
; can recalculate them cleanly from events_*.  Called once per refresh cycle
; before KLR_RebuildAggregates.
;
; Drop the derived rows a rebuild is about to recreate. Both the SQL rollups and
; the walker replay upsert additively (`c=c+excluded.c`, `MAX(...)`), so their
; inputs must start from nothing or a second pass would double every counter.
; Scoping to `Dates` keeps a refresh proportional to what actually changed while
; the cold path still clears everything (klr-reader-durable-cache).
; @param db {Integer} Open database handle.
; @param Dates {Integer|Array} 0 for every row, else the dates to clear.
; @returns {Boolean} Whether every deletion succeeded; discard the candidate on failure.
KLR_ClearAggregates(db, Dates := 0, Scoped := false) {
	Scope := _KLR_DateScope(Dates, "date")
	if Scoped
		return _KLR_ClearReplayScope(db, Scope)
	for tbl in ["agg_app_day", "agg_app_day_buckets", "agg_app_day_burst",
	            "agg_app_day_session", "agg_app_day_chars_class",
	            "agg_app_day_errors", "agg_app_day_ergo", "agg_app_day_layouts",
	            "agg_app_day_kc_hold", "agg_app_day_titles",
	            "agg_app_day_hourly", "agg_app_day_hourly_min5",
	            "agg_app_day_switches_to", "agg_system_day",
	            "ngram_chars", "ngram_bigrams", "ngram_trigrams",
	            "ngram_quadgrams", "ngram_pentagrams", "ngram_hexagrams",
	            "ngram_heptagrams", "ngram_words", "ngram_word_bigrams",
	            "ngram_shortcuts", "ngram_shortcut_bigrams", "ngram_keycodes",
	            "ngram_scancodes"]
		if !KLR_ExecAggregateStep(db, "clear " . tbl,
				"DELETE FROM " . tbl . " WHERE 1=1" . Scope . ";")
			return false
	return true
}

; Tables a scoped replay clears per app-day: what the logical and window
; sweeps write (walker-owned or shared with an SQL rollup, keyed by app). The
; system sweep's tables are cleared only for a whole replayed day; the SQL-only
; table is cleared for every affected day, as its rollup rebuilds it whole.
class KLRReplayTables {
	static PER_APP := ["agg_app_day", "agg_app_day_buckets", "agg_app_day_burst",
		"agg_app_day_session", "agg_app_day_chars_class", "agg_app_day_errors",
		"agg_app_day_ergo", "agg_app_day_layouts", "agg_app_day_titles",
		"agg_app_day_hourly", "agg_app_day_hourly_min5", "ngram_chars",
		"ngram_bigrams", "ngram_trigrams", "ngram_quadgrams", "ngram_pentagrams",
		"ngram_hexagrams", "ngram_heptagrams", "ngram_words", "ngram_word_bigrams",
		"ngram_shortcuts", "ngram_shortcut_bigrams", "ngram_keycodes", "ngram_scancodes"]
	static WHOLE_DAY := ["agg_app_day_kc_hold", "agg_system_day"]
	static SQL_ONLY := ["agg_app_day_switches_to"]
}

_KLR_ClearReplayScope(db, DateScope) {
	for tbl in KLRReplayTables.PER_APP
		if !KLR_ExecAggregateStep(db, "clear " . tbl,
				"DELETE FROM " . tbl . " WHERE 1=1" . DateScope . KLR_ReplayScopeSql(tbl) . ";")
			return false
	for tbl in KLRReplayTables.WHOLE_DAY
		if !KLR_ExecAggregateStep(db, "clear " . tbl,
				"DELETE FROM " . tbl . " WHERE 1=1" . DateScope . KLR_ReplayScopeSql(tbl, false) . ";")
			return false
	for tbl in KLRReplayTables.SQL_ONLY
		if !KLR_ExecAggregateStep(db, "clear " . tbl, "DELETE FROM " . tbl . " WHERE 1=1" . DateScope . ";")
			return false
	return true
}

; Reconstruct the primary agg_* tables from raw events_* rows using SQL
; GROUP BY. This is called after loading events_* from data.sql so the
; reader never depends on pre-computed aggregates being stored in the file.
; Tables that require character-level iteration or ring-buffer logic
; (chars_class, errors, ergo, burst, session, kc_hold, buckets, layouts,
; all ngrams) are rebuilt by KLR_RebuildWalkerAggregates on a cold cache, and
; by KLR_InjectKlwBatch for subsequent live deltas.
KLR_ExecAggregateStep(db, StepName, Sql) {
		try {
				if SQLite_Exec(db, Sql)
						return true
		} catch as err {
				try LoggerError("KLReader", "Aggregate rebuild step {1} threw: {2}.",
						StepName, err.Message)
				return false
		}
		try LoggerError("KLReader", "Aggregate rebuild step {1} failed: {2}.",
				StepName, SQLite_LastError(db))
		return false
}

; SQL fragment restricting a rollup to the dates a refresh actually touched.
;
; Every step below recomputes a whole (device, date, app) group and upserts it
; with `=excluded.x`, so recomputing a subset of dates is exact rather than
; approximate — and it is the difference between 71 s of json_each over the
; entire history and a few milliseconds on the one day the new ledger bytes
; carry (klr-reader-durable-cache).
; @param Dates {Integer|Array} 0 for all history, else "YYYY-MM-DD" values.
; @param Column {String} Qualified date column of the step's source table.
; @returns {String} "" for all history, else an " AND <col> IN (...)" clause.
_KLR_DateScope(Dates, Column) {
	if !(Dates is Array)
		return ""
	Literals := ""
	for ScopedDate in Dates
		Literals .= (Literals = "" ? "" : ",") . SQLite_Q(ScopedDate)
	; An empty scope selects nothing, never everything: a caller that computed
	; zero affected dates must not silently fall back to a full rebuild.
	return (Literals = "") ? " AND 0" : " AND " . Column . " IN (" . Literals . ")"
}

; ======================================================
; Replay scope: the app-days a ledger tail changed
; ======================================================
;
; A refresh used to clear and replay every app of every day the tail named:
; 4 to 33 s on a heavy day for a tail of a few keystrokes. The walker's state is
; keyed by app (the n-gram context) and by app and day (bursts, sessions,
; errors), and each row it writes carries the app of the event that produced it,
; so the logical and window sweeps of one app never read or write another app's
; state. A scoped refresh therefore clears and replays only the (device, day,
; app) the tail inserted into or deleted from. The system sweep writes per-day
; rows with no app (agg_system_day): a tail that touches events_system, or an
; event with no app, rebuilds that device's whole day as before. Days the tail
; named without changing a replayed row keep their walker rows; their SQL
; rollups still recompute, and those upsert to the same values.
;
; The capture uses TEMP triggers on the candidate, so it records the rows SQLite
; actually changed: a re-appended row that INSERT OR IGNORE skips, or one the
; purge guard refuses, adds nothing, and a purge's deletions add their days.

class KLRReplayScope {
	; Event tables whose rows a replay sweep reads, and whether they carry the app.
	static SOURCES := Map("events_typing", true, "events_llm", true, "events_shortcut", true,
		"events_window_switch", true, "events_system", false)
}

; Starts recording the app-days the next writes touch.
; @param db {Integer} The private candidate, before the tail is applied.
; @returns {Boolean} Whether the capture is installed.
KLR_ReplayScopeBegin(db) {
	if !KLR_EnsureTypingProjectionTable(db)
		return false
	Sql := "CREATE TEMP TABLE klr_replay_touched (device_id TEXT NOT NULL, date TEXT NOT NULL, "
		. "app TEXT NOT NULL, PRIMARY KEY (device_id, date, app)) WITHOUT ROWID;"
	for Table, HasApp in KLRReplayScope.SOURCES {
		for Op, Row in Map("INSERT", "NEW", "DELETE", "OLD", "UPDATE", "OLD") {
			Rows := (Op = "UPDATE") ? ["OLD", "NEW"] : [Row]
			Body := ""
			for Ref in Rows {
				; A day-wide sweep, or an event without an app, rebuilds the whole day.
				App := HasApp
					? "CASE WHEN COALESCE(" . Ref . ".app,'')='' THEN '*' ELSE " . Ref . ".app END"
					: "'*'"
				; A trigger body cannot qualify the table it writes: TEMP is searched first.
				Body .= "INSERT OR IGNORE INTO klr_replay_touched VALUES ("
					. Ref . ".device_id," . Ref . ".date," . App . ");"
			}
			Sql .= "CREATE TEMP TRIGGER klr_replay_touch_" . Table . "_" . StrLower(Op)
				. " AFTER " . Op . " ON " . Table . " BEGIN " . Body . " END;"
		}
	}
	return SQLite_Exec(db, Sql)
}

; Stops recording; the touched rows stay for KLR_ReplayScopeBuild.
; @param db {Integer} The private candidate.
; @returns {Boolean} Whether every capture trigger is gone.
KLR_ReplayScopeEndCapture(db) {
	Sql := ""
	for Table in KLRReplayScope.SOURCES
		for Op in ["insert", "delete", "update"]
			Sql .= "DROP TRIGGER temp.klr_replay_touch_" . Table . "_" . Op . ";"
	return SQLite_Exec(db, Sql)
}

; Builds temp.klr_replay_scope: the touched app-days of the affected days, with
; app '*' for a whole replayed day.
; @param db {Integer} The private candidate.
; @param Dates {Array} The days the tail named (KLR_CacheAffectedDates).
; @returns {Boolean} Whether the scope table is ready.
KLR_ReplayScopeBuild(db, Dates) {
	if !(Dates is Array)
		throw ValueError("A replay scope needs the affected days.")
	return SQLite_Exec(db, "CREATE TEMP TABLE klr_replay_scope (device_id TEXT NOT NULL, "
		. "date TEXT NOT NULL, app TEXT NOT NULL, PRIMARY KEY (device_id, date, app)) WITHOUT ROWID;"
		. "INSERT INTO temp.klr_replay_scope SELECT device_id, date, app FROM temp.klr_replay_touched "
		. "WHERE 1=1" . _KLR_DateScope(Dates, "date") . ";"
		. "DROP TABLE temp.klr_replay_touched;")
}

; @param db {Integer} The private candidate, once its replay is done.
; @returns {Boolean} Whether the scope table is gone.
KLR_ReplayScopeDrop(db) {
	return SQLite_Exec(db, "DROP TABLE temp.klr_replay_scope;")
}

; SQL fragment keeping a row of Alias inside the replay scope.
; @param Alias {String} Table name or alias with device_id, date (and app).
; @param PerApp {Boolean} False for a table without app: only whole days match.
; @returns {String} An " AND EXISTS (...)" clause.
KLR_ReplayScopeSql(Alias, PerApp := true) {
	return " AND EXISTS (SELECT 1 FROM temp.klr_replay_scope AS rs WHERE rs.device_id=" . Alias
		. ".device_id AND rs.date=" . Alias . ".date AND "
		. (PerApp ? "rs.app IN ('*'," . Alias . ".app)" : "rs.app='*'") . ")"
}

; The unchanged-ledger resident path updates a published handle rather than an
; isolated candidate. Own one transaction so a later rollup cannot expose the
; successful prefix of a failed refresh. Never adopt a caller's transaction.
; @param db {Integer} Published resident database handle.
; @returns {Boolean} Whether every SQL rollup committed successfully.
KLR_RefreshResidentAggregates(db) {
	OwnsTransaction := false
	try {
		if !db || !SQLite_IsAutocommit(db)
			throw Error("Resident aggregate refresh requires an idle SQLite transaction.")
		if !SQLite_Exec(db, "BEGIN TRANSACTION;")
			throw Error("Resident aggregate refresh begin failed: " . SQLite_LastError(db))
		OwnsTransaction := true
		if !KLR_RebuildAggregates(db)
			throw Error("Resident aggregate rollup failed.")
		if !SQLite_Exec(db, "COMMIT;")
			throw Error("Resident aggregate refresh commit failed: " . SQLite_LastError(db))
		OwnsTransaction := false
		return true
	} catch Error as Failure {
		if OwnsTransaction && !SQLite_IsAutocommit(db) {
			try {
				if !SQLite_Exec(db, "ROLLBACK;")
					throw Error(SQLite_LastError(db))
			} catch Error as RollbackFailure {
				Failure := Error(Failure.Message . " | Rollback failed: " . RollbackFailure.Message)
				; Uncommitted partial writes cannot remain a published cache.
				if (KLRCache.db = db)
					KLR_ResetCache()
			}
		}
		try LoggerError("KLReader", "Resident aggregate refresh failed: {1}.", Failure.Message)
		return false
	}
}

KLR_RebuildTitleCounts(db, Dates := 0) {
	; The shared page labels c as manual keystrokes, not focus visits. The
	; accepted typing projection already excludes synthetic input and retains
	; backspaces; group that exact count by the typing row's actual app/title.
	return KLR_ExecAggregateStep(db, "window-titles",
		"INSERT INTO agg_app_day_titles (device_id,date,app,title,c) "
		. "SELECT t.device_id,t.date,t.app,t.title,SUM(p.chars) "
		. "FROM events_typing AS t JOIN klr_reader_typing_counts AS p "
		. "ON p.device_id=t.device_id AND p.event_id=t.id "
		. "WHERE t.title IS NOT NULL AND t.title!=''" . _KLR_DateScope(Dates, "t.date")
		. " GROUP BY t.device_id,t.date,t.app,t.title ON CONFLICT(device_id,date,app,title) "
		. "DO UPDATE SET c=excluded.c;")
}

KLR_TrimTitles(db, Dates := 0) {
	return KLR_ExecAggregateStep(db, "window-title-cap", "DELETE FROM agg_app_day_titles WHERE title NOT IN (SELECT t.title FROM agg_app_day_titles AS t WHERE t.device_id = agg_app_day_titles.device_id AND t.date = agg_app_day_titles.date AND t.app = agg_app_day_titles.app ORDER BY (t.c + t.ms) DESC LIMIT " . KLWConst.TITLE_CAP_PER_APP_DAY . ")" . _KLR_DateScope(Dates, "agg_app_day_titles.date") . ";")
}

KLR_RebuildAggregates(db, Dates := 0) {
	try KLHotstringUnits.Read(db)
	catch Error as Failure {
		try LoggerError("KLReader", "Hotstring count unit validation failed: {1}", Failure.Message)
		return false
	}
	; agg_app_day — core typing metrics from events_typing. `chars` is the
	; manual KEYSTROKE count: one per non-synthetic events_json entry
	; (backspaces included) so it matches the macOS walk semantics the
	; dashboard JS is built against — NOT LENGTH(text), which counts the
	; shorter committed string (~2.9x smaller). events_json is an array of
	; [char, dur_ms, {kc,sk,s?,st?}] triples; synthetic keystrokes carry
	; s=1 in the meta dict (index $[2]) and are excluded. `time_ms` is NOT
	; written here: it stays walker-owned because the walker's capped
	; inter-key logic is far more accurate than a naive json_each delta sum.
	TypingDailySql := "INSERT INTO agg_app_day (device_id, date, app, chars, pauses, think_time_ms, category) "
		. "SELECT t.device_id, t.date, t.app, "
		. "SUM(p.chars), "
		. "SUM(p.pauses), SUM(p.think_time_ms), "
		. "COALESCE((SELECT latest.app_category FROM events_typing AS latest "
		. "WHERE latest.device_id=t.device_id AND latest.date=t.date AND latest.app=t.app "
		. "AND COALESCE(latest.app_category,'')!='' ORDER BY latest.id DESC LIMIT 1),'') "
		. "FROM events_typing AS t JOIN klr_reader_typing_counts AS p "
		. "ON p.device_id=t.device_id AND p.event_id=t.id "
		. "WHERE 1=1" . _KLR_DateScope(Dates, "t.date") . " "
		. "GROUP BY t.device_id, t.date, t.app "
		. "ON CONFLICT(device_id, date, app) DO UPDATE SET chars=excluded.chars, "
		. "pauses=excluded.pauses, think_time_ms=excluded.think_time_ms, "
		. "category=excluded.category;"
	if !KLR_ExecAggregateStep(db, "typing-daily", TypingDailySql)
		return false

	; agg_app_day — hotstring metrics from events_hotstring. `hs_chars` is the
	; GROSS expander output (= net_saved_chars + trigger length = the full
	; replacement length). The dashboard subtracts the trigger itself via
	; hs_chars - hs_input_chars, so feeding the already-net net_saved_chars
	; here would subtract the trigger twice and understate the savings.
	if !KLR_RebuildHotstringCounts(db, Dates)
		return false
	; agg_app_day — hotstring suggestion count (denominator for the acceptance rate KPI).
	; fired / suggested are separate rows; we join them here rather than duplicating the
	; fired INSERT above so each kind gets a clean COUNT(*).
	if !KLR_ExecAggregateStep(db, "hotstring-suggested", "INSERT INTO agg_app_day (device_id, date, app, hs_suggested) SELECT device_id, date, app, COUNT(*) FROM events_hotstring WHERE kind = 'suggested'" . _KLR_DateScope(Dates, "date") . " GROUP BY device_id, date, app ON CONFLICT(device_id, date, app) DO UPDATE SET hs_suggested=excluded.hs_suggested;")
		return false
	; agg_app_day — LLM suggestion count (denominator for the acceptance rate
	; KPI), mirroring the hs_suggested rollup immediately above. events_llm
	; was previously written to but never read anywhere (F19); this is the
	; SQL-side half of wiring it up end-to-end.
	if !KLR_ExecAggregateStep(db, "llm-suggested", "INSERT INTO agg_app_day (device_id, date, app, llm_suggested) SELECT device_id, date, app, COUNT(*) FROM events_llm WHERE kind = 'suggested'" . _KLR_DateScope(Dates, "date") . " GROUP BY device_id, date, app ON CONFLICT(device_id, date, app) DO UPDATE SET llm_suggested=excluded.llm_suggested;")
		return false
	; agg_app_day — app foreground time from events_app_switch.
	if !KLR_ExecAggregateStep(db, "app-time", "INSERT INTO agg_app_day (device_id, date, app, app_time_ms) SELECT device_id, date, prev_app, SUM(COALESCE(duration_ms,0)) FROM events_app_switch WHERE prev_app IS NOT NULL AND prev_app != ''" . _KLR_DateScope(Dates, "date") . " GROUP BY device_id, date, prev_app ON CONFLICT(device_id, date, app) DO UPDATE SET app_time_ms=excluded.app_time_ms;")
		return false

	; agg_app_day_hourly — keystrokes per hour from events_typing. Uses the
	; same non-synthetic json_each keystroke count as `chars` above so the
	; per-hour totals reconcile with the daily chars figure (LENGTH(text)
	; would under-count and break that invariant). Only `c` is written here;
	; the per-hour error columns (e/em/es/e_buckets) stay walker-owned.
	if !KLR_ExecAggregateStep(db, "typing-hourly", "INSERT INTO agg_app_day_hourly (device_id, date, app, hour, c) SELECT t.device_id, t.date, t.app, substr(" . KLR_LocalTsSql("t") . ",12,2) AS hour, SUM(p.chars) FROM events_typing AS t JOIN klr_reader_typing_counts AS p ON p.device_id=t.device_id AND p.event_id=t.id WHERE 1=1" . _KLR_DateScope(Dates, "t.date") . " GROUP BY t.device_id, t.date, t.app, hour ON CONFLICT(device_id, date, app, hour) DO UPDATE SET c=excluded.c;")
		return false

	; agg_app_day_hourly_min5 — keystrokes per 5-min slot from events_typing
	; (same non-synthetic json_each count as the hourly rollup).
	if !KLR_ExecAggregateStep(db, "typing-min5", "INSERT INTO agg_app_day_hourly_min5 (device_id, date, app, slot, c) SELECT device_id, date, app, substr(lts,12,2) || ':' || CASE WHEN (CAST(substr(lts,15,2) AS INTEGER)/5)*5 < 10 THEN '0' ELSE '' END || CAST((CAST(substr(lts,15,2) AS INTEGER)/5)*5 AS TEXT) AS slot, SUM(chars) FROM (SELECT t.device_id, t.date, t.app, " . KLR_LocalTsSql("t") . " AS lts, p.chars FROM events_typing AS t JOIN klr_reader_typing_counts AS p ON p.device_id=t.device_id AND p.event_id=t.id WHERE 1=1" . _KLR_DateScope(Dates, "t.date") . ") GROUP BY device_id, date, app, slot ON CONFLICT(device_id, date, app, slot) DO UPDATE SET c=excluded.c;")
		return false

	; Standalone SQL refreshes remain bounded; replay restores these counts
	; before accumulating focus durations and trims only after its final flush.
	if !KLR_RebuildTitleCounts(db, Dates) || !KLR_TrimTitles(db, Dates)
		return false

	; agg_app_day_switches_to — app switch destinations from events_app_switch.
	; The real schema columns are (app_from, app_to, count); the former
	; (app, switched_to, c) names did not exist, so this INSERT failed
	; silently and the table was left walker-only. Now SQL owns it all-time.
	if !KLR_ExecAggregateStep(db, "app-switches", "INSERT INTO agg_app_day_switches_to (device_id, date, app_from, app_to, count) SELECT device_id, date, prev_app, next_app, COUNT(*) FROM events_app_switch WHERE prev_app IS NOT NULL AND next_app IS NOT NULL" . _KLR_DateScope(Dates, "date") . " GROUP BY device_id, date, prev_app, next_app ON CONFLICT(device_id, date, app_from, app_to) DO UPDATE SET count=excluded.count;")
		return false

	; agg_system_day — system events (wifi, lock, sleep) from events_system.
	; Watcher transitions may have no measured duration; SUM(NULL) cannot enter
	; the required counters when a whole device-day contains only that action.
	; Measured passive intervals carry their category; legacy resume events
	; carry the interval that just ended. Start transitions and awake_focus
	; are not additional measured intervals.
	SystemDuration := "COALESCE(CAST(json_extract(metadata_json,'$.duration_ms') AS INTEGER),0)"
	PassiveKind := "action='passive_period' AND json_extract(metadata_json,'$.kind')="
	if !KLR_ExecAggregateStep(db, "system-day",
		"INSERT INTO agg_system_day(device_id,date,wifi_changes,locked_ms,sleep_ms,awake_ms) "
		. "SELECT device_id,date,SUM(CASE WHEN action='wifi_change' THEN 1 ELSE 0 END),"
		. "SUM(CASE WHEN action='unlock' OR (" . PassiveKind . "'lock') THEN " . SystemDuration . " ELSE 0 END),"
		. "SUM(CASE WHEN action='wake' OR (" . PassiveKind . "'sleep') THEN " . SystemDuration . " ELSE 0 END),"
		. "SUM(CASE WHEN " . PassiveKind . "'awake' THEN " . SystemDuration . " ELSE 0 END)"
		. " FROM events_system WHERE 1=1" . _KLR_DateScope(Dates, "date")
		. " GROUP BY device_id,date ON CONFLICT(device_id,date) DO UPDATE SET "
		. "wifi_changes=excluded.wifi_changes,locked_ms=excluded.locked_ms,"
		. "sleep_ms=excluded.sleep_ms,awake_ms=excluded.awake_ms;")
		return false
	; The actual Wi-Fi poll emits network_change, including a first baseline
	; and signal-only rows. Count only known connectivity or SSID identity changes;
	; prior connectivity is explicit so reconnects count without treating startup
	; baselines as transitions. Legacy rows retain only provable hash changes.
	; Retain historical wifi_change system rows from earlier/imported journals.
	NetworkHash := "json_extract(meta_json,'$.ssid_hash')"
	PreviousHash := "json_extract(meta_json,'$.prev_ssid_hash')"
	NetworkState := "json_extract(meta_json,'$.connection_state')"
	PreviousState := "json_extract(meta_json,'$.prev_connection_state')"
	if !KLR_ExecAggregateStep(db, "wifi-day",
		"INSERT INTO agg_system_day(device_id,date,wifi_changes) "
		. "SELECT device_id,date,COUNT(*) FROM ("
		. "SELECT device_id,date FROM events_system WHERE action='wifi_change'"
		. _KLR_DateScope(Dates, "date")
		. " UNION ALL SELECT device_id,date FROM events_network WHERE kind='network_change'"
		. " AND ((" . NetworkState . "='connected' AND " . PreviousState . "='disconnected')"
		. " OR (" . NetworkState . "='disconnected' AND " . PreviousState . "='connected')"
		. " OR (" . NetworkState . "='connected' AND (" . PreviousState . "='connected' OR " . PreviousState . " IS NULL)"
		. " AND typeof(" . NetworkHash . ")='text' AND " . NetworkHash . "!=''"
		. " AND typeof(" . PreviousHash . ")='text' AND " . PreviousHash . "!=''"
		. " AND " . NetworkHash . "!=" . PreviousHash . ")"
		. " OR (" . NetworkState . "='disconnected' AND " . PreviousState . " IS NULL"
		. " AND typeof(" . PreviousHash . ")='text' AND " . PreviousHash . "!=''))"
		. _KLR_DateScope(Dates, "date")
		. ") GROUP BY device_id,date ON CONFLICT(device_id,date) DO UPDATE SET wifi_changes=excluded.wifi_changes;")
		return false

	return true
}

; =================================================================
; ================================================================
; ======= 5/ Durable walker reconstruction (cold cache) ==========
; ================================================================
; =================================================================

; The Windows writer persists raw events only.  This keeps data.sql compact
; and sync-friendly, but it means that the stateful walker-owned metrics cannot
; be recovered by GROUP BY after a process restart.  Rebuild them here from the
; canonical events_* rows.  Each source device gets its own walker context and
; its own SQL device literal: n-gram continuity must not cross devices, and a
; remote device must never be credited to the host opening the dashboard.
;
; Return the number of replayed raw rows, or -1 on an SQL/flush failure.  The
; caller then retains the previous dashboard file rather than rendering a
; partially rebuilt (and therefore misleading) metric set.
global KLRReplay := Map()
global KLRLastReplayFailure := Map()
global KLRReplayDiagnosticFn := KLR_ReportWalkerReplayFailure

KLR_SanitizeReplayDiagnostic(Value) {
		Text := RegExReplace(String(Value), "[\x00-\x1F\x7F]+", " ")
		return SubStr(Text, 1, 240)
}

KLR_ReportWalkerReplayFailure(Failure) {
		if !(Failure is Map)
				return false
		try LoggerError("KLReader",
				"Walker replay rejected sweep={1} device={2} row={3} id={4} ts={5}: {6}.",
				KLR_SanitizeReplayDiagnostic(Failure.Get("sweep", "unknown")),
				KLR_SanitizeReplayDiagnostic(Failure.Get("device_id", "unknown")),
				Failure.Get("row_index", 0),
				KLR_SanitizeReplayDiagnostic(Failure.Get("row_id", "unknown")),
				KLR_SanitizeReplayDiagnostic(Failure.Get("timestamp", "unknown")),
				KLR_SanitizeReplayDiagnostic(Failure.Get("message", "unknown failure")))
		return true
}

KLR_CaptureReplayFailure(Sweep, DeviceId, RowIndex, RowId, Timestamp,
		Message, RootError := 0) {
		global KLRLastReplayFailure
		if KLRLastReplayFailure.Count
				return false
		KLRLastReplayFailure := Map(
				"sweep", Sweep,
				"device_id", DeviceId,
				"row_index", RowIndex,
				"row_id", RowId,
				"timestamp", Timestamp,
				"message", String(Message),
				"root_error", RootError)
		return true
}

KLR_ReplaySweep(db, sql, Consumer, Sweep, DeviceId) {
		Failure := Map()
		Delivered := SQLite_EachRow(db, sql, Consumer, 0, Failure)
		if Delivered >= 0
				return true
		if Failure.Has("error") {
				Err := Failure["error"]
				KLR_CaptureReplayFailure(Sweep, DeviceId,
						Failure.Get("row_index", 0),
						Failure.Get("row_id", "unknown"),
						Failure.Get("timestamp", "unknown"),
						Err.Message, Err)
		} else {
				KLR_CaptureReplayFailure(Sweep, DeviceId, 0,
						"unknown", "unknown",
						"SQLite row iteration failed")
		}
		return false
}

; @param Dates {Integer|Array} 0 replays the whole history (cold cache), else
;   only the given "YYYY-MM-DD" days. A scoped replay is what makes a warm
;   dashboard open cheap: the walker is stateful and per-day, so replaying the
;   affected days in full — after KLR_ClearAggregates dropped them — reproduces
;   exactly the same rows a cold rebuild would, including the JSON bucket blobs
;   that a tail-only replay would truncate (klr-reader-durable-cache).
; @param Scoped {Boolean} True to replay only temp.klr_replay_scope, the
;   app-days a tail changed (KLR_ReplayScopeBegin), each still in full.
KLR_RebuildWalkerAggregates(db, TypingProjectionReady := false, Dates := 0, Scoped := false) {
		global KLRReplay, KLRLastReplayFailure
		KLRLastReplayFailure := Map()
		if !db
				return -1
		if (Dates is Array) && !Dates.Length
				return 0
		if (!TypingProjectionReady && !KLR_PrepareTypingProjection(db, Dates, true, Scoped)) {
				KLR_CaptureReplayFailure("typing-projection", "unknown", 0,
						"unknown", "unknown",
						"typing projection preparation failed")
				return -1
		}
		; SQL-only refreshes may have trimmed a title before its focus time was
		; known. Restore authoritative counts before the first replay flush.
		if !KLR_RebuildTitleCounts(db, Dates) {
				KLR_CaptureReplayFailure("title-counts", "unknown", 0,
						"unknown", "unknown", "title count restoration failed")
				return -1
		}

		; Live capture keeps its current per-app context.  The replay uses the
		; same walker implementation, temporarily with a fresh context, then
		; restores the live state without leaking historic n-grams into new input.
		saved_ctx := KLW.ctx
		saved_batch := KLW.batch
		replayed := 0
		ok := true
		try {
				accepted_marker := SQLite_Q(KLWConst.LLM_ACCEPTED_METRICS_SOURCE)
				date_scope := _KLR_DateScope(Dates, "date")
				devices := Scoped
						? SQLite_Query(db, "SELECT DISTINCT device_id FROM temp.klr_replay_scope ORDER BY device_id;")
						: SQLite_Query(db,
						"SELECT DISTINCT device_id FROM ("
						. "SELECT device_id FROM events_typing WHERE 1=1" . date_scope . " "
						. "UNION SELECT device_id FROM events_shortcut WHERE 1=1" . date_scope . " "
						. "UNION SELECT device_id FROM events_llm WHERE kind='accepted' "
						. "AND context=" . accepted_marker . date_scope . " "
						. "UNION SELECT device_id FROM events_window_switch WHERE 1=1" . date_scope . " "
						. "UNION SELECT device_id FROM events_system WHERE 1=1" . date_scope
						. ") WHERE device_id IS NOT NULL AND device_id != '' ORDER BY device_id;")
				for _, device_row in devices {
						device_id := KLR_RowValue(device_row, "device_id", "")
						if (device_id = "")
								continue
						KLW.ctx := Map()
						KLW_ResetBatch()
						KLRReplay := Map(
								"db", db,
								"device_id", device_id,
								"entries_since_flush", 0,
								"activity", Map(),
								"replayed", 0,
								"ok", true,
								"legacy_offset", KLR_LegacyRowOffset(db, device_id),
								"legacy_rows", 0
						)

						device_where := " WHERE device_id=" . SQLite_Q(device_id) . date_scope
						logical_sql := "SELECT ts, id, 'typing' AS source_kind, app, app_category, title, layout, "
								. "p.events_json, '' AS context, '' AS prediction, 0 AS deletes, "
								. "'' AS shortcut_key, utc_offset_min "
								. "FROM events_typing AS t JOIN temp.klr_reader_typing_payload AS p "
								. "ON p.device_id=t.device_id AND p.event_id=t.id"
								. " WHERE t.device_id=" . SQLite_Q(device_id)
								. _KLR_DateScope(Dates, "t.date") . (Scoped ? KLR_ReplayScopeSql("t") : "")
								. " UNION ALL SELECT ts, id, 'llm_accepted' AS source_kind, app, "
								. "'' AS app_category, '' AS title, '' AS layout, '' AS events_json, context, prediction, "
								. "COALESCE(deletes,0) AS deletes, '' AS shortcut_key, utc_offset_min FROM events_llm"
								. device_where . " AND kind='accepted' AND context=" . accepted_marker
								. (Scoped ? KLR_ReplayScopeSql("events_llm") : "")
								. " UNION ALL SELECT ts, id, 'shortcut' AS source_kind, app, "
								. "'' AS app_category, '' AS title, '' AS layout, '' AS events_json, '' AS context, "
								. "'' AS prediction, 0 AS deletes, key AS shortcut_key, utc_offset_min "
								. "FROM events_shortcut" . device_where
								. (Scoped ? KLR_ReplayScopeSql("events_shortcut") : "")
								. " ORDER BY id;"
						window_sql := "SELECT ts, app, prev_title, next_title, duration_ms, utc_offset_min FROM events_window_switch"
								. device_where . (Scoped ? KLR_ReplayScopeSql("events_window_switch") : "") . " ORDER BY ts, id;"
						system_sql := "SELECT ts, action, metadata_json, utc_offset_min FROM events_system"
								. device_where . (Scoped ? KLR_ReplayScopeSql("events_system", false) : "") . " ORDER BY ts, id;"

						if !KLR_ReplaySweep(db, logical_sql,
								KLR_ReplayLogicalRow, "logical", device_id) {
								ok := false
								break
						}
						if !KLR_ReplaySweep(db, window_sql,
								KLR_ReplayWindowRow, "window", device_id) {
								ok := false
								break
						}
						if !KLR_ReplaySweep(db, system_sql,
								KLR_ReplaySystemRow, "system", device_id) {
								ok := false
								break
						}
						; Snapshot only the observed prefix, with no invented idle time.
						for App, Days in KLRReplay["activity"]
								for Day, Activity in Days {
										KLW_FinalizeCascade(Day, App, Activity["bs_run_len"])
										if Activity.Has("current_burst")
												KLW_FinalizeBurst(Day, App, Activity["current_burst"])
										if Activity.Has("current_session")
												KLW_FinalizeSession(Day, App, Activity["current_session"])
								}
						if !KLR_ReplayFlush() {
								KLR_CaptureReplayFailure("flush", device_id, 0,
										"unknown", "unknown",
										"walker aggregate flush failed")
								ok := false
								break
						}
						replayed += KLRReplay["replayed"]
						if KLRReplay["legacy_rows"]
								try LoggerInfo("KLReader", "Read {1} Linux row(s) of {2} recorded before utc_offset_min with this device's offset, {3} min.",
										KLRReplay["legacy_rows"], device_id, KLRReplay["legacy_offset"])
				}
		} catch Error as Err {
				KLR_CaptureReplayFailure("driver",
						IsSet(device_id) ? device_id : "unknown", 0,
						"unknown", "unknown",
						Err.Message, Err)
				ok := false
		} finally {
				KLW.ctx := saved_ctx
				KLW.batch := saved_batch
				KLRReplay := Map()
		}
		; This handle is still private. Intermediate flushes must not discard a
		; title whose later contributions can change its final rank.
		if ok && !KLR_TrimTitles(db, Dates) {
				KLR_CaptureReplayFailure("title-cap", "unknown", 0,
						"unknown", "unknown", "final title pruning failed")
				ok := false
		}
		return ok ? replayed : -1
}

; Pull a value from a SQLite row without allowing a missing nullable column to
; abort the whole recovery.  All supplied defaults are intentionally neutral
; values for the walker.
KLR_RowValue(row, key, default := "") {
		return (row is Map && row.Has(key)) ? row[key] : default
}

; The offset an offset-less row of a device is read with: a Linux row recorded
; before utc_offset_min held UTC and takes this device's current offset; any
; other held local time and takes none (maintainer decision KMD-1).
; @param db {Integer} Open handle.
; @param DeviceId {String} The replayed device.
; @returns {Integer|String} The offset, "" for a device whose rows held local time.
KLR_LegacyRowOffset(db, DeviceId) {
		Rows := SQLite_Query(db, "SELECT os FROM devices WHERE device_id=" . SQLite_Q(DeviceId) . ";")
		return (Rows.Length && Rows[1]["os"] = "linux") ? KL_CurrentUtcOffset() : ""
}

; The offset a replayed row is read with: its own, else its device's legacy
; reading (counted, so the replay names how many Linux rows took it).
; @param row {Map} A row selected with utc_offset_min.
; @returns {Integer|String} Minutes east of UTC, "" for a row in local time.
KLR_RowOffset(row) {
		global KLRReplay
		Offset := KLR_RowValue(row, "utc_offset_min", "")
		if (Offset != "")
				return Integer(Offset)
		Legacy := (KLRReplay is Map) ? KLRReplay.Get("legacy_offset", "") : ""
		if (Legacy != "")
				KLRReplay["legacy_rows"] += 1
		return Legacy
}

; The local time of a raw row, as SQL over the table alias A: ts plus its
; offset, an older Linux row's ts plus this device's current offset, any other
; older row's ts as it is. Its hour and minute are the ones the user lived.
; @param A {String} The events_* table alias.
; @returns {String} An SQL expression.
KLR_LocalTsSql(A) {
		return "CASE WHEN " . A . ".utc_offset_min IS NOT NULL THEN strftime('%Y-%m-%d %H:%M:%f', " . A . ".ts, printf('%+d minutes', "
				. A . ".utc_offset_min)) WHEN " . A . ".device_id IN (SELECT device_id FROM devices WHERE os = 'linux') THEN "
				. "strftime('%Y-%m-%d %H:%M:%f', " . A . ".ts, printf('%+d minutes', " . KL_CurrentUtcOffset() . ")) ELSE "
				. A . ".ts END"
}

; Convert a durable typing row back to the exact entry shape the live walker
; receives.  The hand-written JSON parser works on the shipped 64-bit AHK,
; unlike the old ScriptControl path, so historical physical key metadata (`kc`
; and `sk`) survives the round trip as well.
KLR_TypingRowToEntry(row) {
		events := KL_JsonDecode(KLR_RowValue(row, "events_json", ""))
		if !(events is Array)
				return 0
		return Map(
				"timestamp", KLR_RowValue(row, "ts", ""),
				"utc_offset_min", KLR_RowOffset(row),
				"app", KLR_RowValue(row, "app", "Unknown"),
				"app_category", KLR_RowValue(row, "app_category", ""),
				"title", KLR_RowValue(row, "title", ""),
				"layout", KLR_RowValue(row, "layout", ""),
				"events", events
		)
}

; Turn one accepted-only events_llm row into the synthetic typing burst the
; legacy walker already understands. Unmarked rows are ignored: their output
; came through the old hook path and is already canonical in events_typing.
KLR_LlmAcceptedRowToEntry(row) {
		if !(row is Map)
				return 0
		if (KLR_RowValue(row, "context", "") != KLWConst.LLM_ACCEPTED_METRICS_SOURCE)
				return 0

		Deletes := 0
		RawDeletes := KLR_RowValue(row, "deletes", 0)
		try {
				if IsNumber(RawDeletes)
						Deletes := Max(0, Round(Number(RawDeletes)))
		}
		Events := []
		Loop Deletes
				Events.Push(["[BS]", 0, Map("s", 1, "st", "llm")])
		for _, Character in KLW_StringToLogicalCharacters(
				KLR_RowValue(row, "prediction", ""))
				Events.Push([Character, 0, Map("s", 1, "st", "llm")])

		return Map(
				"timestamp", KLR_RowValue(row, "ts", ""),
				"utc_offset_min", KLR_RowOffset(row),
				"app", KLR_RowValue(row, "app", "Unknown"),
				"title", KLR_RowValue(row, "title", ""),
				"layout", KLR_RowValue(row, "layout", ""),
				"events", Events
		)
}

KLR_ShortcutRowToEntry(row) {
		return Map(
				"timestamp", KLR_RowValue(row, "ts", ""),
				"utc_offset_min", KLR_RowOffset(row),
				"app", KLR_RowValue(row, "app", "Unknown"),
				"key", KLR_RowValue(row, "shortcut_key", "")
		)
}

KLR_WindowRowToEntry(row) {
		return Map(
				"timestamp", KLR_RowValue(row, "ts", ""),
				"utc_offset_min", KLR_RowOffset(row),
				"app", KLR_RowValue(row, "app", "Unknown"),
				"prev_title", KLR_RowValue(row, "prev_title", ""),
				"next_title", KLR_RowValue(row, "next_title", ""),
				"duration_ms", KLR_RowValue(row, "duration_ms", 0)
		)
}

KLR_SystemRowToEntry(row) {
		global JSON_NULL
		try metadata := JsonParse(KLR_RowValue(row, "metadata_json", ""))
		catch
				metadata := Map()
		if !(metadata is Map)
				metadata := Map()
		; Preserve null's identity until the optional numeric field is removed;
		; the legacy codec otherwise turns it into a nonnumeric empty string.
		if metadata.Has("duration_ms") && IsObject(metadata["duration_ms"])
				&& ObjPtr(metadata["duration_ms"]) = ObjPtr(JSON_NULL)
				metadata.Delete("duration_ms")
		metadata := _KL_JsonNormalizeNull(metadata)
		metadata["timestamp"] := KLR_RowValue(row, "ts", "")
		metadata["utc_offset_min"] := KLR_RowOffset(row)
		metadata["action"] := KLR_RowValue(row, "action", "")
		return metadata
}

; Activity state is day-owned even when non-monotonic IDs interleave days.
; N-grams retain their existing per-device stream and documented scope behavior.
KLR_ReplayActivityEntry(Entry) {
		App := KLW_GetMap(Entry, "app", "Unknown")
		Day := _KLW_ResolveTypingTime(KLW_EntryLocalTimestamp(Entry))["date"]
		States := KLRReplay["activity"]
		if !States.Has(App)
				States[App] := Map()
		if !States[App].Has(Day)
				States[App][Day] := KLW_NewActivity()
		KLW_WalkTypingEntry(Entry, States[App][Day])
}

KLR_ReplayTypingRow(row) {
		global KLRReplay
		entry := KLR_TypingRowToEntry(row)
		if !entry
				return true                         ; malformed legacy payload: skip safely.
		KLR_ReplayActivityEntry(entry)
		return KLR_ReplayCountAndMaybeFlush()
}

KLR_ReplayLogicalRow(row) {
		source_kind := KLR_RowValue(row, "source_kind", "typing")
		if (source_kind = "shortcut") {
				if !KLW_WalkShortcut(KLR_ShortcutRowToEntry(row))
						return true
				return KLR_ReplayCountAndMaybeFlush()
		}
		if (source_kind = "llm_accepted") {
				entry := KLR_LlmAcceptedRowToEntry(row)
				if !entry
						return true
				KLR_ReplayActivityEntry(entry)
				return KLR_ReplayCountAndMaybeFlush()
		}
		return KLR_ReplayTypingRow(row)
}

KLR_ReplayWindowRow(row) {
		global KLRReplay
		KLW_WalkWindowSwitch(KLR_WindowRowToEntry(row))
		return KLR_ReplayCountAndMaybeFlush()
}

KLR_ReplaySystemRow(row) {
		global KLRReplay
		KLW_WalkSystemEvent(KLR_SystemRowToEntry(row))
		return KLR_ReplayCountAndMaybeFlush()
}

KLR_ReplayCountAndMaybeFlush() {
		global KLRReplay
		KLRReplay["replayed"] += 1
		KLRReplay["entries_since_flush"] += 1
		if (KLRReplay["entries_since_flush"] < KLReadConst.REPLAY_FLUSH_ENTRIES)
				return true
		return KLR_ReplayFlush()
}

KLR_ReplayFlush() {
		global KLRReplay
		if !KLRReplay.Count
				return false
		sql := KLW_BuildBatchSql(KLRReplay["device_id"], false)
		KLRReplay["entries_since_flush"] := 0
		if (sql = "")
				return true
		if !SQLite_Exec(KLRReplay["db"], "BEGIN TRANSACTION;`n" . sql . "`nCOMMIT;") {
				KLRReplay["ok"] := false
				return false
		}
		return true
}

; Drain KLW.batch (the in-RAM walker accumulator) into the in-memory DB.
; This populates the tables that cannot be reconstructed by SQL GROUP BY
; alone: agg_app_day_chars_class, agg_app_day_errors, agg_app_day_ergo,
; agg_app_day_burst, agg_app_day_session, agg_app_day_kc_hold,
; agg_app_day_layouts, agg_app_day_buckets, and all ngram_* tables.
; Keep the drained accumulator until the entire transaction commits. A rejected
; later statement must undo earlier additive writes before the batch is retried.
KLR_InjectKlwBatch(db) {
	PreviousCritical := Critical("On")
	SavedBatch := KLW.batch
	OwnsTransaction := false
	try {
		if !SQLite_IsAutocommit(db)
			throw Error("Live walker drain requires an idle SQLite transaction.")
		Sql := KLW_BuildBatchSql()
		if (Sql = "")
			return true
		if !SQLite_Exec(db, "BEGIN TRANSACTION;")
			throw Error("Live walker drain begin failed: " . SQLite_LastError(db))
		OwnsTransaction := true
		if !SQLite_Exec(db, Sql)
			throw Error("Live walker drain write failed: " . SQLite_LastError(db))
		if !SQLite_Exec(db, "COMMIT;")
			throw Error("Live walker drain commit failed: " . SQLite_LastError(db))
		OwnsTransaction := false
		return true
	} catch Any as Failure {
		KLW.batch := SavedBatch
		if OwnsTransaction && !SQLite_IsAutocommit(db) {
			try {
				if !SQLite_Exec(db, "ROLLBACK;")
					throw Error(SQLite_LastError(db))
			} catch Error as RollbackFailure {
				Message := Failure is Error ? Failure.Message : String(Failure)
				Failure := Error(Message . " | Rollback failed: " . RollbackFailure.Message)
				; A published handle with uncommitted writes is no longer a valid snapshot.
				if (KLRCache.db = db)
					KLR_ResetCache()
			}
		}
		try LoggerError("KLReader", "Live walker drain failed: {1}.",
			Failure is Error ? Failure.Message : String(Failure))
		throw Failure
	} finally {
		Critical(PreviousCritical)
	}
}
