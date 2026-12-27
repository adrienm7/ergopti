; tests/unit/metrics/engine/journal_edges/test_document_edges.ahk

; ==============================================================================
; MODULE: Dashboard Document Edge Tests
; DESCRIPTION:
; The edges of what a page is given: which days and applications a read covers,
; what a refused read leaves behind, the names on the keys, and the previews of a
; rebuild, which only their own writer removes.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

_PXD_Today() => FormatTime(, "yyyy-MM-dd")

; A ledger of an old day and of today, one application.
_PXD_Ledger(Home) {
	Day := "2026-03-04", Today := _PXD_Today()
	Home.Ledger := ReaderHome_Ledger(Home, "pc", ReaderLedger_Batch(Day, ReaderLedger_Typing(1, Day, "a.exe", "ab")) . ReaderLedger_Batch(Today, ReaderLedger_Typing(2, Today, "a.exe", "c")))
	Home.Stage := Home.Root . "stage.json"
}
_PXD_Build(Home, Which := "typing", Mode := "full") => KLPF_BuildAndWriteToPath(Which, Home.Root, Home.Stage, Home.Log, Mode)
_PXD_Read(Home) => JsonParse(FileRead(Home.Stage, "UTF-8"))





; ===============================
; ===============================
; ======= 1/ What it says =======
; ===============================
; ===============================

_PXD_Notes(Home) {
	global KLPF_LAST_JSON
	_PXD_Ledger(Home), KLPF_LAST_JSON := unset
	Start := A_TickCount
	AssertEqual(1, _PXD_Build(Home))
	Took := A_TickCount - Start, Notes := FileRead(Home.Log, "UTF-8"), Found := 0, From := 1
	while From := RegExMatch(Notes, "PERF .*?=(\d+)ms", &Match, From) {
		Found += 1, From += Match.Len
		AssertTrue(Match[1] <= Took, Match[0] . " of " . Took)
	}
	AssertEqual("4 0", Found . " " . InStr(Notes, "INCOMPLETE"))
	AssertTrue(RegExMatch(Notes, "total=(\d+)ms", &Total) && Total[1] <= Took, Notes)
	AssertEqual(1, KLPF_LAST_JSON.Count, "the first read begins the memory of them")
	KLPF_LAST_JSON["other"] := "kept"
	AssertEqual("1 3 kept", _PXD_Build(Home, "apps") . " " . KLPF_LAST_JSON.Count . " " . KLPF_LAST_JSON["other"])
	AssertFalse(IsSet(KLPF_MANIFEST_CACHE), "a written read keeps no table in memory")
	AssertEqual("1 {}", _PXD_Build(Home, "other") . " " . FileRead(Home.Stage, "UTF-8"), "a page nobody knows is empty")
	; Without a name the notes go to the log folder, which is made
	global _LogsDir := Home.Root . "fresh\"
	AssertEqual(1, KLPF_BuildAndWrite("apps", Home.Root))
	AssertTrue(FSExists(Home.Root . "fresh\prefetch_debug.log"))
}
Test("Document edges: the notes of a read hold its times (document-edge-notes)", PrefetchHome_Run.Bind(_PXD_Notes))

_PXD_Header(Home) {
	_PXD_Ledger(Home)
	AssertEqual(1, _PXD_Build(Home))
	Length := InStr(FileRead(Home.Stage, "UTF-8"), "`n") - 1
	KLPFWorker.DefineProp("MAX_SEED_HEADER_CHARS", {Value: Length})
	AssertEqual(1, _PXD_Build(Home), "a receipt just at the limit")
	FileDelete(Home.Stage)
	KLPFWorker.MAX_SEED_HEADER_CHARS := Length - 1
	AssertEqual("Error: Metrics history seed exceeds the header size limit.", ReaderLedger_Refusal(() => _PXD_Build(Home)))
	AssertFalse(FSExists(Home.Stage))
	KLPFWorker.MAX_SEED_HEADER_CHARS := Length
	FileAppend('{"_history_seed":{"store":"C:\\é"},`n"a":1}', Home.Stage, "UTF-8-RAW")
	AssertEqual("C:\é", KLPF_ReadHistorySeed(Home.Stage)["store"], "accents are kept")
}
Test("Document edges: the receipt of a read has a size (document-edge-header)", PrefetchHome_Run.Bind(_PXD_Header))

_PXD_Missing(Home) {
	_PXD_Ledger(Home)
	Db := KLR_BuildDatabase(Home.Root)
	AssertTrue(SQLite_Exec(Db, "DROP TABLE agg_app_day;"))
	AssertEqual("incomplete", KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Stage, Home.Log, , , &Refused))
	AssertContains(KLR_DescribePartialRead(Refused), "manifest/categories rc=1")
	; One question without an answer is enough
	KLR_ResetCache()
	AssertTrue(SQLite_Exec(KLR_BuildDatabase(Home.Root), "DROP TABLE agg_app_day_titles;"))
	AssertEqual("incomplete 1", KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Stage, Home.Log, , , &Refused) . " " . Refused.Length)
	KLR_ResetCache()
	KLRCache.disposable := true, KLRCache.defer_saves := true
	Db := KLR_BuildDatabase(Home.Root)
	AssertTrue(SQLite_Exec(Db, "DROP TABLE ngram_words;"))
	AssertEqual("0 0 0", KLPF_BuildAndWrite("typing", Home.Root, Home.Log) . " " . FSExists(KLR_CachePath(Home.Root)) . " " . IsObject(KLRCache.deferred_save), "a part keeps no store")
}
Test("Document edges: a read with a hole keeps nothing (document-edge-missing)", PrefetchHome_Run.Bind(_PXD_Missing))

_PXD_NoStore(Home) {
	global _SharedDir
	_PXD_Ledger(Home), Saved := _SharedDir, Privacy := _LoggerPrivacyState(), Admitted := Privacy["root"]
	try {
		_SharedDir := Home.Root . "nothing", Privacy["root"] := _SharedDir
		AssertEqual(0, KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Stage, Home.Log, , , &Refused))
		AssertEqual(0, Refused.Length, "nothing was asked of a store that is not there")
	} finally _SharedDir := Saved, Privacy["root"] := Admitted
}
Test("Document edges: a store that is not there refuses no question (document-edge-no-store)", PrefetchHome_Run.Bind(_PXD_NoStore))

_PXD_Days(Home) {
	Today := _PXD_Today(), Db := ReaderStore_Open()
	try {
		KLR_LoadSchema(Db)
		for Day, Token in Map("2026-01-01", "x", "2026-03-04", "o", Today, "t") {
			if Token != "x"
				ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", Day, "app", "a.exe", "chars", 3)
			ReaderStore_Put(Db, "ngram_chars", "device_id", "pc", "date", Day, "app", "a.exe", "token", Token, "c", 1, "td", 2, "cd", 1, "e", 0, "esrc_json", "{}")
		}
		Whole := JsonParse(KLPF_BuildTyping(Db, , true)["__klpf_prefetch_json"])
		Plain := KLPF_BuildTyping(Db)
		for Read in [Whole["historical"], Plain["_prefetch_data"]["historical"]]
			AssertEqual("1 1", Read["c"].Count . " " . Read["c"].Has("o"), "a read begins with the first counted day")
		SQLite_Exec(Db, "UPDATE agg_app_day SET chars=9;")
		Few := KLPF_BuildTyping(Db, "manifest")["metrics_manifest"]
		AssertEqual("3 9", Few["2026-03-04"]["a.exe"]["chars"] . " " . Few[Today]["a.exe"]["chars"], "the past is not read again")
		AssertFalse(KLPF_BuildTyping(Db, "manifest", , , true).Has("metrics_manifest"), "a table is given once")
		KLPF_MANIFEST_CACHE := 0
		KLPF_BuildPartialJson("typing", Db, Map())
		AssertEqual(0, KLPF_MANIFEST_CACHE, "a preview is not kept")
	} finally SQLite_Close(Db)
	global KLPF_MANIFEST_CACHE
}
Test("Document edges: a read covers the counted days (document-edge-days)", PrefetchHome_Run.Bind(_PXD_Days))

; Each label is what its key types: asked the other way round, Windows names the key.
; The number pad types what another key does, and is left out: its star has a code
; of its own, before the others. Two keys may type the same character, as the one
; beside the left Shift and the backslash of a US layout: Windows names one of them.
_PXD_Labels(Home) {
	static NUMPAD_STAR := 55
	Layout := KS_ResolveKeyboardLayout(), Told := 0
	for Code, Label in KLPF_SystemKeycodeLayout() {
		if Code = NUMPAD_STAR || (Code >= 71 && Code <= 83)
			continue
		Key := DllCall("VkKeyScanExW", "UShort", Ord(Label), "Ptr", Layout, "Short")
		if Key = -1
			continue
		Told += 1
		Own := DllCall("MapVirtualKeyExW", "UInt", Integer(Code), "UInt", 3, "Ptr", Layout, "UInt") & 0xFF
		if Own != (Key & 0xFF)
			AssertEqual(_PXD_Types(Own, Layout), _PXD_Types(Key & 0xFF, Layout), "key " . Code . " <" . Label . ">")
	}
	AssertTrue(Told > 30, "most keys have a label: " . Told)
}
; The character a virtual key types alone.
_PXD_Types(Vk, Layout) => DllCall("MapVirtualKeyExW", "UInt", Vk, "UInt", 2, "Ptr", Layout, "UInt")

Test("Document edges: a label is what its key types (document-edge-labels)", PrefetchHome_Run.Bind(_PXD_Labels))





; ========================================
; ========================================
; ======= 2/ Receipts and previews =======
; ========================================
; ========================================

_PXD_Receipts(Home) {
	Receipt(Store, Ledgers) => Map("version", 2, "store", Store, "day", "2026-03-04", "projection_format", KLR_CACHE_FORMAT_VERSION, "walker_timings", KL_JsonEncode(KLW_TimingValues()), "ledgers", Ledgers)
	for Store in ["C:\m", "c:/m/", "m\", ""]
		AssertEqual(0, _KLPF_HistorySeedValid(Receipt(Store, Map())), "the store <" . Store . "> is not spelled in full")
	AssertEqual(1, _KLPF_HistorySeedValid(Receipt("C:\m\", Map())))
	for Day in [[], "20260304", "2026-0304"]
		AssertEqual(0, _KLPF_HistorySeedDayValid(Day), "no day " . A_Index)
	Snapshot := Map("ok", true, "volume", 1, "index_high", 0, "index_low", 7, "size", 90, "write_high", 3, "write_low", 4)
	for Device in ["a", "a.."]
		AssertEqual(1, _KLPF_HistorySeedValid(Receipt("C:\m\", Map("C:\m\by_device\" . Device . "\data.sql", Map("offset", 1, "snapshot", Snapshot)))), Device)
	; Another file that begins the same way and only adds rows of today
	Today := "2026-03-04"
	Batch(Id, Day) => ReaderLedger_Batch(Day, ReaderLedger_Typing(Id, Day, "a.exe", "ab"))
	Old := Batch(1, "2026-03-03"), Ledger := ReaderHome_Ledger(Home, "pc", Old)
	Take() => (KLR_BuildDatabase(Home.Root), KLPF_CaptureHistorySeed(Home.Root, Today))
	Before := Take()
	FileAppend(Old . Batch(2, Today), Home.Root . "new.sql", "UTF-8-RAW")
	Size := FileGetSize(Ledger)
	FileMove(Home.Root . "new.sql", Ledger, true)
	After := Take()
	AssertTrue(After["ledgers"][Ledger]["offset"] > Size)
	AssertEqual(0, KLPF_HistorySeedAllowsDelta(Before, After), "another file proves nothing of the history")
}
Test("Document edges: a receipt names its store and its very file (document-edge-receipts)", PrefetchHome_Run.Bind(_PXD_Receipts))

_PXD_Previews(Home) {
	Info(Changes*) => Map("final", false, "total_bytes", 10000000, "done_bytes", 4000000, "run_bytes", 2000000, "elapsed_ms", 4000, "oldest_complete", "", Changes*)
	AssertEqual("0 12000", KLPF_RebuildProgress(Info("total_bytes", 1, "done_bytes", 0))["percent"] . " " . KLPF_RebuildProgress(Info("elapsed_ms", 4000000))["eta_s"])
	Db := ReaderStore_Open(), Now := 5000
	try {
		KLR_LoadSchema(Db)
		Report(Oldest) => Info("db", Db, "oldest_complete", Oldest, "newest_complete", "2026-03-04")
		Publisher := KLPFRebuildPublisher(Home.Root, () => Now)
		Publisher.Call(Report("2026-03-04"))
		Bar := KLPF_RebuildProgressPath(Home.Root), Preview := KLPF_PartialSnapshotPath("apps", Home.Root)
		Left() => FSExists(Bar) . " " . FSExists(Preview)
		AssertEqual("1 1 1", KLPFRebuildPublisher(Home.Root).Retire() . " " . Left(), "another worker's files are not its own")
		Now += 100000
		AssertEqual("0 2026-03-04", Publisher.PublishPartial(Report("")) . " " . Publisher.published_oldest, "no day, no preview")
		Now := Publisher.last_partial + KLPFRebuildPublisher.MIN_PARTIAL_INTERVAL_MS
		AssertEqual(1, Publisher.PublishPartial(Report("2026-03-03")))
		AssertEqual("1 0 0", Publisher.Retire() . " " . Left())
	} finally SQLite_Close(Db)
}
Test("Document edges: a preview is removed by who wrote it (document-edge-previews)", PrefetchHome_Run.Bind(_PXD_Previews))
