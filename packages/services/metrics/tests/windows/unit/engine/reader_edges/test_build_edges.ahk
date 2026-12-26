; tests/unit/metrics/engine/reader_edges/test_build_edges.ahk

; ==============================================================================
; MODULE: Reader Build Edge Tests
; DESCRIPTION:
; A worker's refresh that stops half way, at each of its steps: it says which,
; shows nothing, and leaves the image the next worker starts from as it was.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

_RXW_Batch(Id, Day) => ReaderLedger_Batch(Day, ReaderLedger_Typing(Id, Day, "a.exe", "ab"))

; A worker's own store, refreshed once, and the ledger it reads.
_RXW_Worker(Home) {
	KLR_ResetCache()
	Path := Home.Root . "by_device\pc\data.sql"
	if FileExist(Path)
		FileDelete(Path)
	if FSExists(KLR_CachePath(Home.Root))
		FileDelete(KLR_CachePath(Home.Root))
	Home.Ledger := ReaderHome_Ledger(Home, "pc", _RXW_Batch(1, "2026-03-04"))
	KLRRebuild.min_ledger_bytes := 1000000, KLRCache.disposable := true
	AssertTrue(KLR_BuildDatabase(Home.Root))
	AssertFalse(KLRCache.readonly, "its own store, no shared image")
	Home.Image := _WKB_Text(KLR_LedgerSnapshot(KLR_CachePath(Home.Root)))
	ReaderStore_ForgetLines(Home.Lines)
}

; One refresh with Sql run on the store first and Tail after the new rows:
; its answer, the store left, whether the image is the same, and what was said.
_RXW_Refresh(Home, Sql := "", Tail := "") {
	if Sql != ""
		AssertTrue(SQLite_Exec(KLRCache.db, Sql))
	FileAppend(_RXW_Batch(2, "2026-03-05") . Tail, Home.Ledger, "UTF-8-RAW")
	Answer := KLR_BuildDatabase(Home.Root), Said := ReaderLedger_Said(Home.Lines)
	return Answer . " " . KLRCache.db . " " . (Home.Image == _WKB_Text(KLR_LedgerSnapshot(KLR_CachePath(Home.Root)))) . " " . (Said.Length ? RegExReplace(Said[Said.Length], "^.*\[KLReader\] ") : "")
}

_RXW_Steps(Home) {
	Stop(Name, Event) => "CREATE TRIGGER stop BEFORE " . Event . " ON " . Name . " BEGIN SELECT RAISE(ABORT,'no'); END;"
	Steps := [["CREATE TEMP TABLE klr_replay_touched(x);", "", "Replay scope capture could not be installed; refresh was not published."],
		["", "DROP TRIGGER temp.klr_replay_touch_events_llm_insert;", "Replay scope capture could not be removed; refresh was not published."],
		["CREATE TEMP TABLE klr_replay_scope(x);", "", "Replay scope could not be built; refresh was not published."],
		[Stop("klr_reader_typing_counts", "INSERT"), "", "Typing projection preparation failed; retaining the last-good dashboard projection."],
		[Stop("agg_app_day", "INSERT"), "", "Aggregate refresh failed; retaining the last-good dashboard projection."],
		[Stop("ngram_chars", "INSERT"), "", "Walker refresh failed; retaining the last-good dashboard projection."]]
	for Step in Steps {
		_RXW_Worker(Home)
		AssertEqual("0 0 1 " . Step[3], _RXW_Refresh(Home, Step[1], Step[2]), "step " . A_Index)
	}
	_RXW_Worker(Home)
	SQLite_Exec(KLRCache.db, "INSERT INTO agg_app_day_errors(device_id,date,app) VALUES('pc','2026-03-05','a.exe');")
	Said := _RXW_Refresh(Home, Stop("agg_app_day_errors", "DELETE"))
	AssertEqual("0 0 1", SubStr(Said, 1, 5), "a table that cannot be cleared: " . Said)
	_RXW_Worker(Home)
	AssertTrue(SubStr(_RXW_Refresh(Home), 1, 2) != "0 ", "and without any of them it goes through")
}
Test("Reader edges: a worker's refresh names the step that stopped it (reader-edge-steps)", ReaderLedger_Build.Bind(_RXW_Steps))

_RXW_Overlay(Home) {
	_RXW_Worker(Home)
	KLR_ResetCache(), KLRCache.disposable := true
	AssertTrue(KLR_BuildDatabase(Home.Root) && KLRCache.readonly, "the shared image is only read")
	ReaderStore_ForgetLines(Home.Lines)
	Saved := KLReadConst.WORKER_OVERLAY_SLACK_BYTES
	try {
		KLReadConst.WORKER_OVERLAY_SLACK_BYTES := "none"
		Said := _RXW_Refresh(Home)
	} finally KLReadConst.WORKER_OVERLAY_SLACK_BYTES := Saved
	AssertTrue(RegExMatch(Said, "^0 0 1 Metrics image overlay failed: .+ Refresh was not published\.$"), Said)
}
Test("Reader edges: a worker that cannot write beside the image shows nothing (reader-edge-overlay)", ReaderLedger_Build.Bind(_RXW_Overlay))

_RXW_Orphan(Home) {
	ReaderHome_Ledger(Home, "pc", _RXW_Batch(1, "2026-03-04"))
	Db := KLR_BuildDatabase(Home.Root)
	KLRCache.pending_snapshots := Map(Home.Root . "by_device\gone\data.sql", Map())
	AssertEqual("1 0", (KLR_BuildDatabase(Home.Root) = Db) . " " . KLRCache.pending_snapshots.Count, "a ledger that went away is waited for once")
}
Test("Reader edges: a ledger that went away is no longer waited for (reader-edge-orphan)", ReaderLedger_Build.Bind(_RXW_Orphan))

; Another worker holds the store until this one has said that it waits.
_RXW_Peer(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc", _RXW_Batch(1, "2026-03-04"))
	KLRCache.disposable := true
	DirCreate(Home.Root . "cache"), FileAppend("image", KLR_CachePath(Home.Root))
	Guard := FSOpenExclusiveGuard(KLR_RebuildLockPath(Home.Root)), Pace := KLRRebuildConst.PEER_POLL_MS
	Release() {
		if !InStr(FileExist(Home.Log) ? FileRead(Home.Log, "UTF-8") : "", "KLR rebuild waits for a peer worker")
			return
		SetTimer(Release, 0), FSCloseExclusiveGuard(Guard)
	}
	try {
		KLRRebuildConst.PEER_POLL_MS := 1
		SetTimer(Release, 1)
		Result := KLR_BuildColdSegmented(Home.Root, Home.Log, [Ledger])
	} finally SetTimer(Release, 0), KLRRebuildConst.PEER_POLL_MS := Pace
	AssertEqual("{db:0 ok:0 peer_published:1 sizes:{}}", _WKB_Text(Result), "what the other one finished is used")
	StrReplace(ReaderHome_Said(Home), "waits for a peer", "", , &Times)
	AssertEqual(1, Times, "waiting is told once")
}
Test("Reader edges: a worker waits for the one already rebuilding (reader-edge-peer)", ReaderLedger_Build.Bind(_RXW_Peer))

_RXW_Journal(Home) {
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db) && KLR_EnsureTypingProjectionTable(Db) && _KLR_RebuildInstallFirstWins(Db))
		_KLR_RebuildExecute(Db, ReaderLedger_Typing(1, "2026-03-04", "a.exe", "a"))
		_KLR_RebuildExecute(Db, ReaderLedger_Typing(1, "2026-03-02", "a.exe", "b"))
		_KLR_RebuildExecute(Db, "SELECT 1;")
		AssertEqual("2026-03-04", ReaderLedger_Read(Db, "SELECT date FROM temp.klr_rebuild_displaced;"), "a day to count again is kept until it is")
	} finally SQLite_Close(Db)
}
Test("Reader edges: an older read forgets no day to count again (reader-edge-journal)", ReaderLedger_Rebuild.Bind(_RXW_Journal))
