; metrics/engine/journal/maintenance.ahk

; ==============================================================================
; MODULE: Dashboard Export and Purge (Windows)
; DESCRIPTION:
; The writer side of the typing dashboard's Export and Purge. The KL_* journal
; owner is the single metrics writer: a request first drains the typing buffer
; and reads today.log to its end, so its flush has settled, then acts.
;
; FEATURES & RATIONALE:
; 1. A Purge appends a dated tombstone (events_system, action 'metrics_purge')
;    through the journal like any other row, so it reaches data.sql, the
;    append-only ledger every device replays. _shared/metrics/data/db/purge_schema.sql
;    applies it in SQLite while any ledger replays, so a sibling device never
;    brings a purged row back (maintainer decision 2026-11-06). The receipt is
;    the tombstone read back from the replayed reader image.
; 2. Rows store their instant in UTC with the offset they were recorded at
;    (maintainer decision KMD-1): the tombstone row does too, through the
;    events_system builder, and carries the same UTC instant, milliseconds
;    included, under metadata utc, which purge_schema.sql compares rows with.
; 3. An Export is a VACUUM INTO copy of the reader image (query
;    export.vacuum_into) into the user's Downloads folder, taken after the
;    flush settles. Names and the tombstone match the macOS and Linux helper
;    (_shared/metrics/engine/maintenance.lua) and the shared vectors.
; 4. A Purge also removes every saved copy (KLPF_ForgetPurged) and bumps a generation
;    on both ends, so a read that overlapped it, Ergopti Studio's or a dashboard's, is
;    read again rather than saved (KL_MetricsPurgeGeneration).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../local_time.ahk





; =============================
; =============================
; ======= 1/ Constants ========
; =============================
; =============================

class KLMaintenance {
	static TOMBSTONE_ACTION := "metrics_purge"
	static EXPORT_PREFIX := "ergopti-metrics-"
	static EXPORT_EXTENSION := ".sqlite"
	; True while one Export or Purge owns the writer.
	static active := false
	; Bumped when a Purge starts and when it ends, so a read that overlapped one
	; is known to have read what the Purge deletes (KL_MetricsPurgeGeneration).
	static purge_generation := 0
	; Whether every saved copy could be looked for the last time: each goes once it is free.
	static copies_looked := false
}





; ===========================
; ===========================
; ======= 2/ Helpers ========
; ===========================
; ===========================

; Names the Export copy taken at one local instant.
; @param Stamp {String} A YYYYMMDDHH24MISS local time.
; @returns {String} The file name.
KL_MetricsExportName(Stamp) {
	return KLMaintenance.EXPORT_PREFIX . FormatTime(Stamp, "yyyy-MM-dd_HH-mm-ss") . KLMaintenance.EXPORT_EXTENSION
}

; Builds the tombstone journal entry of a purge taken now.
; @param LocalTs {String} The local "YYYY-MM-DD HH:MM:SS.mmm" journal timestamp.
; @returns {Map} A system_event entry for KL_AppendLog; its utc is the UTC
;   instant of LocalTs, milliseconds kept, the ts its events_system row stores.
KL_MetricsTombstone(LocalTs) {
	return Map("type", "system_event", "action", KLMaintenance.TOMBSTONE_ACTION, "timestamp", LocalTs,
		"utc", KL_TimestampFromLocal(LocalTs)["ts"])
}

; Drains the typing buffer and reads today.log to its end.
; @returns {Boolean} True once the writer has settled.
KL_SettleMetricsWriter() {
	KL_FlushBuffer()
	loop KeystatsConst.MAINTENANCE_INGEST_PASSES {
		Result := KL_IngestOnce(true)
		if !Result["ok"] {
			LoggerError("Keystats", "Metrics writer did not settle: {1}.", Result.Get("reason", "unknown"))
			return false
		}
		if Result["eof"]
			return true
	}
	LoggerError("Keystats", "Metrics writer still had journal rows after {1} ingest passes.",
		KeystatsConst.MAINTENANCE_INGEST_PASSES)
	return false
}





; ===================================
; ===================================
; ======= 3/ Writer Request =========
; ===================================
; ===================================

; The Purge generation: a reader that saves what it read (Ergopti Studio's
; « My typing ») compares it before and after its read.
; @returns {Integer} KLMaintenance.purge_generation.
KL_MetricsPurgeGeneration() {
	return KLMaintenance.purge_generation
}

; Removes the saved copies of what a purge deleted. The purge itself is done by then:
; whatever happens here, it did not fail.
; @param KeepImage {Boolean} True when the reader image has applied the purge.
; @returns {Boolean} False while a copy stays.
_KL_ForgetPurgedCopies(MetricsDir, KeepImage := false) {
	KLMaintenance.copies_looked := false
	try {
		Gone := KLPF_ForgetPurged(MetricsDir, KeepImage)
		KLMaintenance.copies_looked := true
		KL_LedgerPurge_CopiesLooked()
		if Gone
			return true
		LoggerWarn("Keystats", "Metrics purge applied; a saved copy is still in use and goes as soon as it is free.")
	} catch as err
		LoggerError("Keystats", "Metrics purge applied, but its saved copies could not all be looked for: {1}.", err.Message)
	return false
}

; Drops what this computer saved, shows or is reading of a history that was deleted by no
; page of its own: the open dashboards are told, since they keep what they showed.
KL_DropPurgedCopies(MetricsDir, KeepImage := false) {
	KLMaintenance.purge_generation += 1
	KL_Roi_Forget()
	_KL_ForgetPurgedCopies(MetricsDir, KeepImage)
	KLWV_HistoryDeleted(MetricsDir)
}

; Finishes a purge whose row was stored later than its request, by a later pass or by the
; next start: the copies saved in between hold what it deleted.
; @param Entries {Array} The journal entries that were just stored.
; @returns {Boolean} True when a purge was among them.
KL_FinishStoredPurge(Entries) {
	; The request that is running removes its own copies
	if KLMaintenance.active
		return false
	for Entry in Entries {
		if Entry.Get("type", "") != "system_event" || Entry.Get("action", "") != KLMaintenance.TOMBSTONE_ACTION
			continue
		KL_DropPurgedCopies(Keystats.metrics_dir)
		KL_LedgerPurge_Arm()
		LoggerInfo("Keystats", "A metrics purge that waited in the journal is applied.")
		return true
	}
	return false
}

; Runs one dashboard Export or Purge through the single owning writer.
; @param Kind {String} "export" or "purge".
; @param MetricsDir {String} The metrics folder the reader replays.
; @returns {Map} ok {Boolean}, path {String} (the Export copy, else "") and state {String}:
;   "held" for a purge that is done while a saved copy is still in use, "recorded" for one
;   whose row waits in the journal and applies when it is stored, else "".
KL_RunMetricsMaintenance(Kind, MetricsDir) {
	Refused := Map("ok", false, "path", "", "state", "")
	if (Kind != "export" && Kind != "purge") || KLMaintenance.active
		return Refused
	if !Keystats.initialized
		return KL_LedgerPurge_WithJournal(MetricsDir, KL_RunMetricsMaintenance.Bind(Kind, MetricsDir)) || Refused
	KLMaintenance.active := true
	LoggerStart("Keystats", "Metrics {1} requested; waiting for the writer to settle.", Kind)
	HadImage := KLRCache.db != 0
	db := 0
	Tombstone := 0, Tried := false
	try {
		if (Kind = "purge") {
			KLMaintenance.purge_generation += 1
			Row := KL_MetricsTombstone(KL_NowTimestamp())
			if !KL_AppendLog(Row)
				throw Error("the journal refused the tombstone")
			Tombstone := Row
			KL_Roi_Forget()
		}
		if !KL_SettleMetricsWriter()
			throw Error("the writer did not settle")
		db := KLR_BuildDatabase(MetricsDir)
		if !db
			throw Error("the reader image could not be built")
		Path := "", State := ""
		if (Kind = "purge") {
			Rows := SQLite_Query(db, "SELECT count(*) AS n FROM events_system WHERE action="
				. SQLite_Q(KLMaintenance.TOMBSTONE_ACTION) . " AND ts=" . SQLite_Q(Tombstone["utc"]) . ";")
			if (Rows.Length != 1 || Rows[1]["n"] < 1)
				throw Error("the tombstone is not in the replayed ledger")
			Tried := true
			Cleaned := KL_LedgerPurge_Run()
			State := _KL_ForgetPurgedCopies(MetricsDir) ? "" : "held"
			if !Cleaned
				throw Error("the history file still holds what it deletes")
			if State == "held"
				KL_LedgerPurge_KeepForCopies(Tombstone, KLMaintenance.copies_looked)
		} else {
			; The known folder follows a relocated Downloads (another drive, OneDrive).
			Folder := RTrim(GetKnownFolderDownloads(, true), "\/")
			if (Folder = "" || !DirExist(Folder))
				throw Error("the Downloads folder does not exist")
			Path := Folder . "\" . KL_MetricsExportName(A_Now)
			if !SQLite_Exec(db, KeystatsQuery("export.vacuum_into", Map("path", Path)))
				throw Error("VACUUM INTO refused the copy")
		}
		LoggerSuccess("Keystats", "Metrics {1} done.", Kind)
		return Map("ok", true, "path", Path, "state", State)
	} catch as err {
		if Tombstone {
			LoggerError("Keystats", "Metrics purge not finished: {1}. Its row is in the journal and applies once it is stored.", err.Message)
			; Stored already, it waits for no later pass; a cleaning that was refused waits for its turn
			if !Tried
				KL_LedgerPurge_Arm()
			return Map("ok", false, "path", "", "state", "recorded")
		}
		LoggerError("Keystats", "Metrics {1} refused; the store is unchanged: {2}.", Kind, err.Message)
		return Refused
	} finally {
		; The resident process keeps no image it did not already own.
		if db && !HadImage
			KLR_ResetCache()
		if (Kind = "purge")
			KLMaintenance.purge_generation += 1
		KLMaintenance.active := false
	}
}
