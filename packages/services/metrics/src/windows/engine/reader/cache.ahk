; metrics/engine/reader/cache.ahk

; ==============================================================================
; MODULE: Keystats Reader Durable Cache (AHK)
; DESCRIPTION:
; Persists the materialised reader database between projection workers, so a
; dashboard open costs one tail append instead of a full rebuild of every
; keystroke ever recorded.
;
; WHY IT EXISTS:
; Every projection runs in a disposable /force worker, so KLRCache always
; started empty and KLR_BuildDatabase took the cold path: replay the whole
; data.sql, project every typing payload, GROUP BY the entire history, then
; walk every raw event through the stateful walker. Measured on an 815 MB
; store: 128 s + 168 s + 82 s + 654 s = 16 min, every single open, growing with
; the ledger. The same store restores its image in 1.3 s.
;
; The store on disk is append-only, so everything the previous worker computed
; is still valid: only the bytes appended since then are new. This module writes
; that computed image to <metrics>/cache/reader.sqlite together with the byte
; offset and file identity it was built from, and hands it back to the next
; worker. KLR_BuildDatabase then takes its existing incremental branch, which
; reads only the tail.
;
; INVARIANTS:
; 1. The cache is a rebuilt projection, never an at-rest store. data.sql stays
;    authoritative (project-windows-at-rest-store-is-data-sql); anything
;    unreadable, stale, or shaped for another format is deleted and rebuilt.
; 2. A cache is only reused when every ledger it was built from is still the
;    same file (volume + file index) and has not shrunk below the recorded
;    offset. At unchanged size its modification receipt must also match; once it
;    grew, the last bytes that were read must still be there.
;    A replaced, compacted, or detectably rewritten ledger forces a cold rebuild.
; 3. Publication is atomic: the image is written to a private temp database and
;    renamed over the previous one, so an interrupted save can never leave a
;    half-written cache for the next worker to trust.
; 4. A refresh recomputes whole affected app-days, never just the appended
;    rows. The walker is stateful and its context is not persisted with the
;    cache, so folding in a tail alone cannot reproduce cross-event statistics;
;    its state is keyed by app, so an app the tail left alone keeps its rows
;    (KLR_ReplayScopeBegin), and a tail touching the system sweep rebuilds the
;    whole day.
; ==============================================================================

#Requires Autohotkey v2.0+

#Include ../../../core/text/engine/number.ahk

; Bump whenever the cache's tables or the provenance required for reuse change.
; An older image is discarded rather than migrated: it can always
; be rebuilt from data.sql, and a migration path would be one more thing that
; can be wrong about data the user cannot inspect.
; Version 6 retains modification receipts to reject same-size ledger rewrites.
; Reject older images through the close-before-discard path before reusing them.
; Version 9 preserves complete title counts and durations before replay pruning.
; Version 10 retains day-owned session and burst prefixes in private snapshots.
; Version 11 isolates daily ergonomic streak and auto-repeat state.
; Version 12 preserves daily correction runs and terminal cascade prefixes.
; Version 13 keeps trigger input credits within their source day.
; Version 14 preserves literal synthetic-source labels across walker flushes.
; Version 15 qualifies batch framing through the forward SQLite lexer index.
; Version 16 rebuilds every n-gram key from data.sql in token encoding 2.
; Version 17 preserves the first duplicate within a forward-executed rebuild span.
; Version 18 rebuilds tuples previously merged by literal NUL or separator keys.
; Version 19 rebuilds title keystrokes from their accepted typing owner.
; Version 20 rebuilds Wi-Fi mobility from canonical network_change rows.
; Version 21 rebuilds per-event manual thinking pauses into numeric projections.
; Version 22 recounts repeated and classed characters: a capital is no repeat of its
; small letter, and Greek, Cyrillic or Hebrew letters and "[" are not "other".
; Version 23 keeps a digest of the last bytes read, to refuse a ledger rewritten in place.
global KLR_CACHE_FORMAT_VERSION := "23"
; The last image in the old keys is kept once, renamed, not discarded: the
; ledgers stay the source, and this keeps what the dashboard showed until now.
global KLR_PRE_ENCODING_FORMAT_VERSION := "15"
global KLR_PRE_ENCODING_BACKUP_SUFFIX := ".pre-ngram-encoding-2.bak"

; Republishing the image copies every page of it — 650 MB on the store this was
; built against. An open dashboard refreshes every few seconds, so saving each
; time would write hundreds of megabytes a minute to the user's disk to persist
; a few kilobytes of new events. Skipping a save costs the next worker only the
; re-application of the tail it already had to read.
; The idle sidecar warm-up starts a worker after every minute of typing pause,
; so a 5 min cadence still rewrote the 1.1 GB image of the maintainer's store at
; nearly every warm-up (field log of 2026-12-17): 48 s of disk writes, and the
; page copy alone took the worker's working set from 0.4 to 1.0 GB. An hour of
; tail costs a few seconds to re-apply; KLR_CACHE_MAX_UNSAVED_BYTES saves sooner
; when it would not.
global KLR_CACHE_MIN_SAVE_INTERVAL_S := 3600
; Ledger bytes consumed past the saved image that force a save before the
; interval: beyond this, re-applying the tail in every worker costs more than
; one save.
global KLR_CACHE_MAX_UNSAVED_BYTES := 4 * 1024 * 1024






; ===========================================
; ===========================================
; ======= 1/ Location and state shape =======
; ===========================================
; ===========================================

KLR_CacheDir(md) {
	return md . "cache\"
}

KLR_CachePath(md) {
	return KLR_CacheDir(md) . "reader.sqlite"
}

; Creates the cache folder with its ignore rule: everything in it is derived
; from data.sql and never synced.
; @param md {String} Metrics directory, trailing separator included.
; @returns {Boolean} Whether the folder exists.
KLR_CacheEnsureDir(md) {
	Dir := KLR_CacheDir(md)
	try DirCreate(Dir)
	catch
		return false
	; Create-only: a rule already there is kept.
	try FSWriteCreateDurable(Dir . ".gitignore",
		"# Rebuilt reader projection. Derived from data.sql, never synced.`n*`n")
	return true
}

; The cache's own bookkeeping lives inside the cached database, so an image and
; the offsets it was built from can never be separated by a partial copy.
KLR_CacheEnsureTables(db) {
	return SQLite_Exec(db,
		"CREATE TABLE IF NOT EXISTS klr_cache_meta ("
		. "key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;"
		. "CREATE TABLE IF NOT EXISTS klr_cache_ledger ("
		. "path TEXT PRIMARY KEY, end_offset INTEGER NOT NULL, "
		. "volume INTEGER NOT NULL, index_high INTEGER NOT NULL, "
		. "index_low INTEGER NOT NULL, size INTEGER NOT NULL, "
		. "write_high INTEGER NOT NULL, write_low INTEGER NOT NULL, "
		. "tail TEXT NOT NULL) WITHOUT ROWID;")
}

; The folder keys a sealed row was tried with, as one comparable text.
_KLR_CacheKeysTried() {
	return "keys:" . KL_Vault_KnownIds()
}

_KLR_CacheMetaValue(db, Key, Default := "") {
	Rows := SQLite_Query(db,
		"SELECT value FROM klr_cache_meta WHERE key=" . SQLite_Q(Key) . ";")
	return (Rows.Length > 0 && Rows[1].Has("value")) ? Rows[1]["value"] : Default
}





; ==================================
; ==================================
; ======= 2/ Reading a cache =======
; ==================================
; ==================================

; Decide whether a stored ledger row still describes the file on disk.
; A different file (volume/index) or one that shrank below the recorded offset
; means the ledger was replaced or compacted: every offset in the cache is then
; meaningless and the only honest answer is a cold rebuild.
_KLR_CacheLedgerStillValid(Row, logPath) {
	EndOffset := Row.Get("end_offset", -1)
	SnapshotSize := Row.Get("size", -1)
	if !(EndOffset is Integer) || !(SnapshotSize is Integer)
			|| EndOffset < 0 || EndOffset > SnapshotSize {
		KLR_PrefetchDebug(logPath, "KLR cache rejected: invalid consumed offset")
		return false
	}
	Path := Row.Get("path", "")
	; A missing file, or no path at all, is -1: every bit, the folder one included.
	if _KLR_LedgerAttributes(Path) & 0x10
		return false
	Current := KLR_LedgerSnapshot(Path)
	if !Current.Get("ok", false)
		throw KLRLedgerSnapshotError("Metrics ledger identity could not be observed.")
	if (Current["volume"] != Row.Get("volume", ""))
			|| (Current["index_high"] != Row.Get("index_high", ""))
			|| (Current["index_low"] != Row.Get("index_low", "")) {
		KLR_PrefetchDebug(logPath, "KLR cache rejected: ledger replaced " . Path)
		return false
	}
	if Current["size"] < EndOffset {
		KLR_PrefetchDebug(logPath, "KLR cache rejected: ledger shrank " . Path)
		return false
	}
	if Current["size"] = Row["size"] && !KLR_LedgerWriteTimeIsSame(Current, Row) {
		KLR_PrefetchDebug(logPath, "KLR cache rejected: ledger changed without growth " . Path)
		return false
	}
	if Current["size"] >= SnapshotSize && !KLR_LedgerContinues(Path, Row) {
		KLR_PrefetchDebug(logPath, "KLR cache rejected: ledger rewritten " . Path)
		return false
	}
	return true
}

; Every ledger present on disk must be described by the cache. A device that
; appeared since the image was written has no offset and no replayed walker
; state, and there is no correct partial answer for it.
_KLR_CacheCoversEveryLedger(md, Offsets, logPath) {
	Paths := KLR_ListLedgerPaths(md)
	by_root := md . "by_device\"
	if !DirExist(by_root)
		return Offsets.Count = 0
	for sql_path in Paths {
		if !Offsets.Has(sql_path) {
			KLR_PrefetchDebug(logPath, "KLR cache rejected: new ledger " . sql_path)
			return false
		}
	}
	return true
}

; Retain a validated worker image read-only; resident callers receive a private
; memory copy for live writes. Returns false whenever anything about the image or the
; ledgers it was built from fails to line up, leaving the caller on its cold
; path.
; @param md {String} Metrics directory, trailing separator included.
; @param logPath {String} Diagnostic sink shared with the rest of the reader.
; @param BeforeDiscard {Integer|Object} Optional deterministic peer-publication seam.
; @returns {Integer} 1 when KLRCache now holds a usable image, 0 otherwise.
KLR_CacheAttach(md, logPath, BeforeDiscard := 0) {
	KLR_CacheReapStages(md, logPath)
	Path := KLR_CachePath(md)
	if !FSExists(Path)
		return 0
	AttachTick := A_TickCount
	; A peer may publish after this reader closes its rejected handle. Retain
	; the observed file identity before opening, never authorize deletion from
	; a fresh snapshot taken only after the rejection decision.
	Observed := KLR_LedgerSnapshot(Path)
	stored := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	if !stored {
		KLR_PrefetchDebug(logPath, "KLR cache rejected: unreadable image")
		if BeforeDiscard
			BeforeDiscard.Call()
		KLR_CacheDiscard(md, logPath, Observed)
		return 0
	}
	; Windows refuses to delete a file SQLite still holds open, so a rejection is
	; decided here and carried out after the handle is closed. Discarding inside
	; the try block silently failed and left every later worker re-reading and
	; re-rejecting the same dead image.
	rejected := false
	Version := ""
	; An image whose only defect is a leftover main-schema payload table is
	; upgraded rather than rebuilt: every rollup in it is still exact, while a
	; cold rebuild of a large store costs tens of minutes of blank dashboard.
	; The table is dropped in a private copy (KLR_OpenCandidate), never in the
	; shared file.
	Upgraded := false
	try {
		Version := _KLR_CacheMetaValue(stored, "format_version")
		SavedAt := _KLR_CacheMetaValue(stored, "saved_at")
		HasPayload := _KLR_CacheHasDurableTypingPayload(stored)
		if (Version != KLR_CACHE_FORMAT_VERSION) {
			KLR_PrefetchDebug(logPath,
				"KLR cache rejected: format '" . Version . "'")
			rejected := true
			return 0
		}
		; Worker thresholds are initialized once before any reader call. An old
		; image without this metadata cannot establish which settings it used.
		if _KLR_CacheMetaValue(stored, "walker_timings") != KL_JsonEncode(KLW_TimingValues()) {
			KLR_PrefetchDebug(logPath, "KLR cache rejected: walker timing configuration changed or missing")
			rejected := true
			return 0
		}

		; An image that leaves out sealed rows is good as long as no key was added.
		Unread := _KLR_CacheMetaValue(stored, "unread_with")
		if Unread != "" && Unread != _KLR_CacheKeysTried() {
			KLR_PrefetchDebug(logPath, "KLR cache rejected: a key was added since it left sealed rows out")
			rejected := true
			return 0
		}

		Offsets := Map()
		Snapshots := Map()
		Rows := SQLite_Query(stored,
			"SELECT path, end_offset, volume, index_high, index_low, size, write_high, write_low, tail "
			. "FROM klr_cache_ledger;")
		for Row in Rows {
			if !_KLR_CacheLedgerStillValid(Row, logPath) {
				rejected := true
				return 0
			}
			Offsets[Row["path"]] := Row["end_offset"]
			; These identities describe the bytes used to build the stored image.
			; Reopening the path here cannot establish what that image consumed.
			Snapshots[Row["path"]] := Map("ok", true, "volume", Row["volume"],
				"index_high", Row["index_high"], "index_low", Row["index_low"], "size", Row["size"],
				"write_high", Row["write_high"], "write_low", Row["write_low"], "tail", Row["tail"])
		}
		if !_KLR_CacheCoversEveryLedger(md, Offsets, logPath) {
			rejected := true
			return 0
		}

		if KLRCache.disposable && !HasPayload {
			; Transfer ownership before finally: unchanged projections only SELECT.
			restored := stored
			stored := 0
		} else {
			restored := KLR_OpenCandidate()
			if !restored {
				KLR_PrefetchDebug(logPath, "KLR cache rejected: no private candidate database")
				return 0
			}
			if !SQLite_BackupInto(restored, stored) {
				try LoggerError("KLReader", "Metrics cache page copy failed; retaining the validated image.")
				try SQLite_Close(restored)
				; Read/allocation failure in a private copy does not invalidate
				; the source metadata and identities already checked above.
				return 0
			}
			if HasPayload {
				if !SQLite_Exec(restored, "DROP TABLE main.klr_reader_typing_payload;")
						|| _KLR_CacheHasDurableTypingPayload(restored) {
					try LoggerError("KLReader", "Metrics cache upgrade could not drop the durable typing payload; rebuilding.")
					try SQLite_Close(restored)
					rejected := true
					return 0
				}
				Upgraded := true
			}
		}
	} catch KLRLedgerSnapshotError as Err {
		try LoggerError("KLReader", "Metrics cache source snapshot failed: {1} Retaining the image.", Err.Message)
		return 0
	} catch KLRLedgerListingError as Err {
		try LoggerError("KLReader", "Metrics cache source discovery failed: {1} Retaining the image.", Err.Message)
		return 0
	} catch Error as Err {
		; These fixed metadata queries can prove a missing/invalid schema or
		; corrupt format. Contention, I/O and allocation errors prove neither.
		Code := SQLite_LastErrorCode(stored) & 0xFF
		rejected := Code = SQLiteConst.ERROR || Code = SQLiteConst.CORRUPT || Code = SQLiteConst.NOTADB
		try LoggerError("KLReader", "Metrics cache read failed: {1} {2}", Err.Message,
			rejected ? "Rebuilding the rejected image." : "Retaining the unadmitted image.")
		return 0
	} finally {
		try SQLite_Close(stored)
		if rejected {
			if BeforeDiscard
				BeforeDiscard.Call()
			if Version != KLR_PRE_ENCODING_FORMAT_VERSION || !_KLR_CacheKeepPreEncodingImage(Path, logPath, Observed)
				KLR_CacheDiscard(md, logPath, Observed)
		}
	}

	KLRCache.db := restored
	KLRCache.unread := Unread != ""
	; Only a file-backed transfer is read-only; every copy is private: a bounded
	; private disk database in a worker, memory in the resident driver
	; (KLR_OpenCandidate).
	KLRCache.readonly := KLRCache.disposable && !Upgraded
	KLRCache.last_sizes := Offsets
	KLRCache.saved_sizes := KLR_CopyOffsets(Offsets)
	KLRCache.ledger_snapshots := Snapshots
	KLRCache.pending_snapshots := Map()
	KLRCache.saved_at := SavedAt
	if Upgraded
		_KLR_CacheRetireUpgradedImage(md, logPath, Observed, BeforeDiscard)
	KLR_PrefetchDebug(logPath, "KLR cache attached with " . Offsets.Count
		. " ledger(s), readonly=" . KLRCache.readonly . " in " . (A_TickCount - AttachTick) . "ms.")
	return 1
}

; Moves the last image of the old token encoding aside, create-only, so a second
; run keeps the first backup. A peer that published in between kept its image.
; @param Path {String} The cache path.
; @param logPath {String} Diagnostic sink shared with the rest of the reader.
; @param Observed {Map} Identity of the rejected file captured before opening it.
; @returns {Boolean} Whether the rejected image left the cache path.
_KLR_CacheKeepPreEncodingImage(Path, logPath, Observed) {
	if !KLR_LedgerSnapshotIsSame(Observed, KLR_LedgerSnapshot(Path))
		return false
	if !FSAtomicMoveCreate(Path, Path . KLR_PRE_ENCODING_BACKUP_SUFFIX)
		return false
	KLR_PrefetchDebug(logPath, "KLR cache kept as the pre-encoding backup")
	try LoggerInfo("KLReader", "Metrics image kept as {1} before the n-gram keys are rebuilt.",
		Path . KLR_PRE_ENCODING_BACKUP_SUFFIX)
	return true
}

; The file an upgrade read still holds the clear payload it was upgraded from.
; A worker owns publication, so it republishes the cleaned copy over it at once
; instead of waiting for the save cadence; the resident driver never writes the
; image and only retires it. Either way the unsafe bytes stop being the image
; any later worker could open.
; @param md {String} Metrics directory, trailing separator included.
; @param logPath {String} Diagnostic sink shared with the rest of the reader.
; @param Observed {Map} Identity of the upgraded file captured before opening it.
; @param BeforeDiscard {Integer|Object} Optional deterministic peer-publication seam.
; @returns {Boolean} Whether the unsafe image no longer exists at the cache path.
_KLR_CacheRetireUpgradedImage(md, logPath, Observed, BeforeDiscard := 0) {
	KLR_PrefetchDebug(logPath, "KLR cache upgraded: durable ordered typing payload dropped")
	try LoggerInfo("KLReader", "Metrics cache upgraded in place: a leftover typing payload table was dropped.")
	if KLRCache.disposable {
		if KLR_CacheSave(KLRCache.db, KLRCache.last_sizes, md, logPath, KLRCache.ledger_snapshots) = 1 {
			KLRCache.saved_at := A_Now
			return true
		}
		try LoggerWarn("KLReader", "Metrics cache upgrade could not republish the cleaned image; retiring the old one.")
	}
	if BeforeDiscard
		BeforeDiscard.Call()
	if KLR_CacheDiscard(md, logPath, Observed)
		return true
	; A peer that published in between already replaced the unsafe file.
	Path := KLR_CachePath(md)
	if !FSExists(Path) || !KLR_LedgerSnapshotIsSame(Observed, KLR_LedgerSnapshot(Path))
		return true
	try LoggerError("KLReader", "Metrics cache upgrade could not retire the image that still holds typing payloads.")
	return false
}

KLR_CacheDiscard(md, logPath, Observed) {
	Path := KLR_CachePath(md)
	if !FSExists(Path)
		return 1
	; Verification pins the candidate against writes and replacement; deletion
	; then checks that same object under an exclusive native handle.
	if FSDeleteVerified(Path, (Candidate) => KLR_LedgerSnapshotIsSame(
			Observed, KLR_LedgerSnapshot(Candidate))) {
		KLR_PrefetchDebug(logPath, "KLR cache discarded")
		return 1
	}
	KLR_PrefetchDebug(logPath, "KLR cache could not be discarded")
	return 0
}

; Retires the durable reader image for an explicit full reset. The publication
; guard excludes a peer save, and the verified delete accepts any complete image
; because the caller asked to forget it, not to preserve its history.
; @param md {String} Metrics directory.
; @returns {Boolean} True when no image remains; false when it is held elsewhere.
KLR_CacheRetire(md) {
	Path := KLR_CachePath(md)
	if !FSExists(Path)
		return true
	Guard := FSOpenExclusiveGuard(Path . ".publish.lock")
	if !Guard
		return false
	try Retired := FSDeleteVerified(Path, (*) => true)
	finally FSCloseExclusiveGuard(Guard)
	return Retired ? true : false
}

; A killed worker cannot execute CacheSave's finally block. Only recognize
; completed Ergopti images whose hidden producer window no longer exists.
; Unknown/truncated files and SQLite recovery companions need separate review.
KLR_CacheReapStages(md, logPath) {
	Loop Files KLR_CachePath(md) . ".stage.*" {
		if !RegExMatch(A_LoopFileName, "^reader\.sqlite\.stage\.([1-9]\d{0,9})\.(\d{1,19})$", &Owner)
			continue
		Hwnd := Integer(Owner[1])
		; The writer names stages with native 64-bit ticks; HWND remains a DWORD.
		if Hwnd > 0xFFFFFFFF || !NumberTryParseSignedInteger(Owner[2], &StageTick)
				|| DllCall("User32\IsWindow", "Ptr", Hwnd, "Int")
			continue
		try {
			Deleted := FSDeleteVerified(A_LoopFileFullPath, _KLR_CacheStageIsOwned)
			KLR_PrefetchDebug(logPath, "KLR orphan cache stage " . (Deleted ? "retired" : "retained"))
		} catch Error {
			KLR_PrefetchDebug(logPath, "KLR orphan cache stage retained: verification failed")
		}
	}
}

_KLR_CacheStageIsOwned(Path) {
	for Suffix in ["-journal", "-wal", "-shm"] {
		if FSStrictExists(Path . Suffix)
			return false
	}
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	if !Db
		return false
	try {
		Rows := SQLite_Query(Db, "SELECT name FROM sqlite_schema WHERE type='table' AND name IN "
			. "('klr_cache_meta','klr_cache_ledger','events_typing','agg_app_day');")
		if Rows.Length != 4
			return false
		Version := _KLR_CacheMetaValue(Db, "format_version")
		return Version = "3" || Version = "4" || Version = "5" || Version = "6" || Version = "7" || Version = "8" || Version = "9" || Version = "10" || Version = "11" || Version = "12" || Version = "13" || Version = "14" || Version = "16" || Version = "17" || Version = "18" || Version = "19" || Version = "20" || Version = "21" || Version = "22" || Version = KLR_PRE_ENCODING_FORMAT_VERSION || Version = KLR_CACHE_FORMAT_VERSION
	} finally SQLite_Close(Db)
}





; ==================================
; ==================================
; ======= 3/ Writing a cache =======
; ==================================
; ==================================

; Persist the published projection and the offsets it consumed.
;
; The image goes to a private temp database first and is renamed over the
; previous one, because the next worker has no way to tell a truncated copy from
; a complete one — it would simply trust it. A failed save is not fatal: the
; next open falls back to the cold path and tries again.
; @param db {Integer} Published database handle to copy.
; @param sizes {Map} Ledger path to the byte offset consumed from it.
; @param md {String} Metrics directory, trailing separator included.
; @param logPath {String} Diagnostic sink shared with the rest of the reader.
; @param snapshots {Map} Same-handle identities paired with the consumed offsets.
; @returns {Integer} 1 when a complete image is in place, 0 otherwise.
KLR_CacheSave(db, sizes, md, logPath, snapshots) {
	if !db || !(sizes is Map) || !(snapshots is Map) || snapshots.Count != sizes.Count
		return 0
	; The guard is derived state too; install the cache ignore rule before it.
	if !KLR_CacheEnsureDir(md) {
		KLR_PrefetchDebug(logPath, "KLR cache save failed: cache directory")
		return 0
	}
	Guard := FSOpenExclusiveGuard(KLR_CachePath(md) . ".publish.lock")
	if !Guard {
		KLR_PrefetchDebug(logPath, "KLR cache save skipped: publication guard unavailable")
		return 0
	}
	Result := 0
	try {
		if _KLR_CacheMustRetainPeer(sizes, snapshots, md, logPath)
			KLR_PrefetchDebug(logPath, "KLR cache save skipped: existing image retained")
		else
			Result := _KLR_CacheSaveGuarded(db, sizes, md, logPath, snapshots)
	} finally {
		if !FSCloseExclusiveGuard(Guard) {
			Result := 0
			try LoggerError("KLReader", "Metrics cache publication guard release failed.")
		}
	}
	return Result
}

; Only a currently admissible peer can establish newer consumed history.
; The caller holds the exclusive writer guard through the eventual replacement.
_KLR_CacheMustRetainPeer(sizes, snapshots, md, logPath) {
	Path := KLR_CachePath(md)
	if !FSExists(Path)
		return false
	Peer := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	if !Peer {
		KLR_PrefetchDebug(logPath, "KLR cache peer comparison failed: image open")
		return true
	}
	try {
		if _KLR_CacheMetaValue(Peer, "format_version") != KLR_CACHE_FORMAT_VERSION
				|| _KLR_CacheMetaValue(Peer, "walker_timings") != KL_JsonEncode(KLW_TimingValues())
			return false
		if _KLR_CacheHasDurableTypingPayload(Peer)
			return false
		Offsets := Map()
		Regresses := false
		Rows := SQLite_Query(Peer,
			"SELECT path,end_offset,volume,index_high,index_low,size,write_high,write_low,tail FROM klr_cache_ledger;")
		for Row in Rows {
			if !_KLR_CacheLedgerStillValid(Row, logPath)
				return false
			LedgerPath := Row["path"]
			Offsets[LedgerPath] := Row["end_offset"]
			Row["ok"] := true
			if !sizes.Has(LedgerPath)
				Regresses := true
			else if KLR_LedgerFileIsSame(Row, snapshots.Get(LedgerPath, 0))
					&& Row["end_offset"] > sizes[LedgerPath]
				Regresses := true
		}
		return _KLR_CacheCoversEveryLedger(md, Offsets, logPath) && Regresses
	} catch {
		; An uncertain read cannot authorize overwriting an unobserved peer.
		; Ordinary cache admission owns rejection and removal of corrupt images.
		KLR_PrefetchDebug(logPath, "KLR cache peer comparison failed: metadata read")
		return true
	} finally SQLite_Close(Peer)
}

; SQLite identifiers ignore ASCII case even though schema name values do not.
; Admission and publication must enforce the same temporary-only payload boundary.
_KLR_CacheHasDurableTypingPayload(db) {
	return SQLite_Query(db, "SELECT name FROM main.sqlite_schema WHERE name='klr_reader_typing_payload' COLLATE NOCASE;").Length > 0
}

; Stage and replace while the caller owns the cache directory's writer guard.
_KLR_CacheSaveGuarded(db, sizes, md, logPath, snapshots) {
	if !db || !(sizes is Map) || !(snapshots is Map) || snapshots.Count != sizes.Count
		return 0
	try {
		if _KLR_CacheHasDurableTypingPayload(db)
			throw Error("Ordered typing payloads must not belong to the durable main schema.")
	} catch Error as Failure {
		try LoggerError("KLReader", "Metrics cache publication refused: {1}.", Failure.Message)
		return 0
	}
	for LedgerPath, EndOffset in sizes {
		if !(EndOffset is Integer) || EndOffset < 0 {
			KLR_PrefetchDebug(logPath, "KLR cache save refused: invalid consumed offset")
			return 0
		}
		Consumed := snapshots.Get(LedgerPath, 0)
		Current := KLR_LedgerSnapshot(LedgerPath)
		try Continues := KLR_LedgerContinues(LedgerPath, Consumed)
		catch Error
			Continues := false
		if !Continues || !KLR_LedgerFileIsSame(Consumed, Current)
				|| Consumed["size"] < EndOffset || Current["size"] < EndOffset
				|| (Current["size"] = Consumed["size"] && !KLR_LedgerWriteTimeIsSame(Current, Consumed)) {
			KLR_PrefetchDebug(logPath, "KLR cache save refused: consumed ledger identity changed " . LedgerPath)
			return 0
		}
	}
	SaveTick := A_TickCount
	Dir := KLR_CacheDir(md)
	try DirCreate(Dir)
	catch as Err {
		KLR_PrefetchDebug(logPath, "KLR cache save failed: " . Err.Message)
		return 0
	}
	; A_ScriptHwnd is unique per process, so two workers staging at the same
	; millisecond cannot share a scratch name and splice each other's pages.
	Path := KLR_CachePath(md)
	Staged := Path . ".stage." . A_ScriptHwnd . "." . A_TickCount
	dest := SQLite_Open(Staged)
	if !dest {
		; Native opening can create the owned file before reporting an error.
		try FSDelete(Staged)
		KLR_PrefetchDebug(logPath, "KLR cache save failed: staging open")
		return 0
	}
	saved := false
	try {
		if !SQLite_BackupInto(dest, db) {
			KLR_PrefetchDebug(logPath, "KLR cache save failed: page copy")
			return 0
		}
		if !KLR_CacheEnsureTables(dest) {
			KLR_PrefetchDebug(logPath, "KLR cache save failed: state tables")
			return 0
		}
		Sql := "BEGIN IMMEDIATE;DELETE FROM klr_cache_meta;"
			. "DELETE FROM klr_cache_ledger;"
			. "INSERT INTO klr_cache_meta (key, value) VALUES ('format_version',"
			. SQLite_Q(KLR_CACHE_FORMAT_VERSION) . "),('saved_at',"
			. SQLite_Q(A_Now) . "),('walker_timings',"
			. SQLite_Q(KL_JsonEncode(KLW_TimingValues())) . "),('unread_with',"
			. SQLite_Q(KLRCache.unread ? _KLR_CacheKeysTried() : "") . ");"
		for LedgerPath, EndOffset in sizes {
			Snapshot := snapshots[LedgerPath]
			Sql .= "INSERT INTO klr_cache_ledger (path, end_offset, volume, "
				. "index_high, index_low, size, write_high, write_low, tail) VALUES ("
				. SQLite_Q(LedgerPath) . "," . EndOffset . ","
				. Snapshot["volume"] . "," . Snapshot["index_high"] . ","
				. Snapshot["index_low"] . "," . Snapshot["size"] . ","
				. Snapshot["write_high"] . "," . Snapshot["write_low"] . ","
				. SQLite_Q(Snapshot["tail"]) . ");"
		}
		Sql .= "COMMIT;"
		if !SQLite_Exec(dest, Sql) {
			KLR_PrefetchDebug(logPath, "KLR cache save failed: state write")
			return 0
		}
		saved := true
	} finally {
		try SQLite_Close(dest)
		if !saved
			try FSDelete(Staged)
	}

	if !FSAtomicMoveReplace(Staged, Path) {
		KLR_PrefetchDebug(logPath, "KLR cache save failed: atomic publish")
		try FSDelete(Staged)
		return 0
	}
	KLR_PrefetchDebug(logPath, "KLR cache saved in "
		. (A_TickCount - SaveTick) . "ms")
	return 1
}





; ===============================================
; ===============================================
; ======= 4/ What a tail actually changed =======
; ===============================================
; ===============================================


; Days touched by the bytes a tail appended.
;
; Read from the tail's own SQL text rather than from the database, because the
; obvious database answer is wrong on real data: the event id is NOT a monotonic
; sequence. The writer's counter restarts after an interrupted append, so the
; live store holds rows dated 2026-09-05 with id 672224 sitting behind rows
; dated 2026-09-04 with id 860941. Any rule of the form "ids above the previous
; maximum" therefore classifies a whole day as unchanged and the refresh
; recomputes nothing at all — measured, not imagined
; (klr-reader-durable-cache).
;
; Every event INSERT the writer emits carries its day as a 'YYYY-MM-DD' literal,
; so scanning the appended bytes names each affected day. A literal that appears
; inside typed text widens the scope by one day, which costs a little work and
; cannot cost correctness: recomputing a day is complete either way.
;
; Recomputing those days in full — rather than folding just the new events in —
; is what keeps a refresh identical to a cold rebuild: the walker replaces its
; JSON bucket columns wholesale on write, so a tail-only replay would truncate
; them to the tail.
; @param tails {Map} Ledger path to the tail record that was applied.
; @returns {Array} The affected days, possibly none.
KLR_CacheAffectedDates(tails) {
	Seen := Map()
	if !(tails is Map)
		return []
	for LedgerPath, Tail in tails {
		if !(Tail is Map) || !Tail.Has("sql")
			continue
		Position := 1
		while Position := RegExMatch(Tail["sql"], "'(\d{4}-\d{2}-\d{2})'", &Found,
				Position) {
			Seen[Found[1]] := true
			Position += Found.Len[0]
		}
	}
	Dates := []
	for Value in Seen
		Dates.Push(Value)
	return Dates
}
