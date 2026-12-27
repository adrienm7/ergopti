; tests/unit/metrics/engine/journal/test_prefetch_blob.ahk

; ==============================================================================
; MODULE: Dashboard Blob Tests
; DESCRIPTION:
; What a dashboard receives from a read of the store: whole, for today only or
; with a part missing, and which of these the next opening may start from.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk





; ===============================
; ===============================
; ======= 1/ One document =======
; ===============================
; ===============================

_PFB_Encoded() {
	Meta := (Extra*) => Map("a", 1, Extra*)
	AssertEqual('{"a":1}', KLPF_SerializeBlob(Meta()))
	AssertEqual('{"a":1,"metrics_manifest":{"d":2},"_prefetch_data":{"today":{}}}', KLPF_SerializeBlob(Meta("__klpf_manifest_json", '{"d":2}', "__klpf_prefetch_json", '{"today":{}}')))
	Today := Map("today_partial_types", ["pg"], "today_date", "2026-03-04")
	AssertEqual('{"a":1,"_prefetch_data":{"today":{"x":1},"today_partial_types":["pg"],"today_date":"2026-03-04"}}', KLPF_SerializeBlob(Meta("__klpf_today_json", '{"x":1}', "_prefetch_data", Today)))
	AssertEqual('{"a":1,"_prefetch_data":{"today":{"x":1}}}', KLPF_SerializeBlob(Meta("__klpf_today_json", '{"x":1}', "_prefetch_data", Map())))
	AssertEqual('{"a":1,"_prefetch_data":{"today":{"x":1},"incomplete":true}}', KLPF_SerializeBlob(Meta("__klpf_today_json", '{"x":1}', "_prefetch_data", "x", "__klpf_range_incomplete", true)))
	AssertEqual('{"a":1,"_prefetch_data":{"today":{},"incomplete":true}}', KLPF_SerializeBlob(Meta("__klpf_prefetch_json", '{"today":{}}', "__klpf_range_incomplete", true)))
	AssertEqual('{"_prefetch_data":{"b":2,"incomplete":1},"a":1}', KLPF_SerializeBlob(Meta("_prefetch_data", Map("b", 2), "__klpf_range_incomplete", true)))
	AssertEqual("Error: An incomplete n-gram read produced no range data to flag.", ReaderLedger_Refusal(() => KLPF_SerializeBlob(Meta("__klpf_range_incomplete", true))))
	AssertEqual("Error: An incomplete n-gram read produced no range data to flag.", ReaderLedger_Refusal(() => KLPF_SerializeBlob(Meta("_prefetch_data", "x", "__klpf_range_incomplete", true))))
}
Test("Dashboard blob: the parts join into one document (blob-encoded)", _PFB_Encoded)

_PFB_Marks() {
	AssertEqual('{"incomplete":true} {"a":1,"incomplete":true}', KLPF_MarkJsonIncomplete("{}") . " " . KLPF_MarkJsonIncomplete('{"a":1}'))
	for Json in ["", "[1]", '{"a":1} ']
		AssertEqual("ValueError: An incomplete read can only be flagged on a JSON object.", ReaderLedger_Refusal(KLPF_MarkJsonIncomplete.Bind(Json)))
	AssertEqual('{"a":1,"today_date":"2026-03-04"}', KLPF_RangeJsonWithDay('{"a":1}', "2026-03-04"))
	Sorted(Names*) {
		KLPF_SortInPlace(Names)
		return _WKB_Text(Names)
	}
	AssertEqual(_WKB_Text(["a", "B", "b", "c", "D"]), Sorted("D", "c", "B", "b", "a"), "case does not decide, and equal names keep their order")
	AssertEqual(_WKB_Text(["b", "B"]) . _WKB_Text(["one"]) . _WKB_Text([]), Sorted("b", "B") . Sorted("one") . Sorted())
	AssertEqual(_WKB_Text(["a.exe", "b.exe", "z.exe"]), _WKB_Text(KLPF_UniqueAppsFromManifest(Map("1", Map("z.exe", 1, "_sys", 1, "Unknown", 1, "a.exe", 1), "2", Map("~a.exe", 1, "_system", 1, "b.exe", 1)))))
	AssertEqual(_WKB_Text([]), _WKB_Text(KLPF_UniqueAppsFromManifest(Map("1", Map("~Unknown", 1)))))
}
Test("Dashboard blob: a missing part is marked, apps are listed once (blob-marks)", _PFB_Marks)

_PFB_Header() {
	Seed := '{"version":2}'
	AssertEqual(2, KLPF_ParseHistorySeedPrefix('{"_history_seed":' . Seed . ",`n" . '"a":1}')["version"])
	for Prefix in ["", "{}", '{"a":1,"_history_seed":' . Seed . ",`n"]
		AssertEqual(0, KLPF_ParseHistorySeedPrefix(Prefix))
	for Rest in [Seed . ",", Seed . "`n", ""]
		AssertEqual("Error: Metrics snapshot provenance header is truncated or oversized.", ReaderLedger_Refusal(KLPF_ParseHistorySeedPrefix.Bind('{"_history_seed":' . Rest)))
	for Rest in ['5,`n', Seed . ',"b":1,`n']
		AssertEqual("Error: Metrics snapshot provenance header is malformed.", ReaderLedger_Refusal(KLPF_ParseHistorySeedPrefix.Bind('{"_history_seed":' . Rest)))
	Fill := (Length) => '{"_history_seed":{"v":"' . StrReplace(Format("{:" . Length - 27 . "}", ""), " ", "x") . '"},`n'
	AssertEqual(65537, StrLen(Fill(65537)))
	AssertTrue(KLPF_ParseHistorySeedPrefix(Fill(65537)) is Map, "a header just at the limit")
	AssertEqual("Error: Metrics snapshot provenance header is truncated or oversized.", ReaderLedger_Refusal(() => KLPF_ParseHistorySeedPrefix(Fill(65538))))
}
Test("Dashboard blob: the receipt at its head is read alone (blob-header)", _PFB_Header)





; ===============================
; ===============================
; ======= 2/ From a store =======
; ===============================
; ===============================

; An old day and today in one app, one character and one long sequence each.
_PFB_Store(Db, Today) {
	for Day, Token in Map("2026-03-04", "o", Today, "t") {
		ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", Day, "app", "a.exe", "chars", 3)
		for Table in ["ngram_chars", "ngram_pentagrams"]
			ReaderStore_Put(Db, Table, "device_id", "pc", "date", Day, "app", "a.exe", "token", Token, "c", 1, "td", 2, "cd", 1, "e", 0, "esrc_json", "{}")
	}
}
_PFB_Names(Items) {
	Text := ""
	for Name in Items
		Text .= Name . " "
	return RTrim(Text)
}

_PFB_Typing(Home) {
	global KLPF_MANIFEST_CACHE
	Today := FormatTime(, "yyyy-MM-dd"), Db := ReaderStore_Open()
	try {
		KLR_LoadSchema(Db), _PFB_Store(Db, Today)
		Full := KLPF_BuildTyping(Db)
		AssertEqual("_prefetch_data app_icons driver_meta keycode_layout metrics_manifest", _PFB_Names(Full))
		AssertEqual("2026-03-04 " . Today . "|" . Today . "|" . _WKB_Text(Map("os", "win", "heatmap_id", "sc_kb")), _PFB_Names(Full["metrics_manifest"]) . "|" . Full["_prefetch_data"]["today_date"] . "|" . _WKB_Text(Full["driver_meta"]))
		AssertEqual("o|t", _PFB_Names(Full["_prefetch_data"]["historical"]["c"]) . "|" . _PFB_Names(Full["_prefetch_data"]["today"]["a.exe"]["c"]))
		SQLite_Exec(Db, "UPDATE agg_app_day SET chars=9;")
		Live := KLPF_BuildTyping(Db, "live")
		AssertEqual("3 9", Live["metrics_manifest"]["2026-03-04"]["a.exe"]["chars"] . " " . Live["metrics_manifest"][Today]["a.exe"]["chars"], "only today is read again")
		AssertEqual(_WKB_Text(["hp", "hx", "pg"]) . Today, _WKB_Text(Live["_prefetch_data"]["today_partial_types"]) . Live["_prefetch_data"]["today_date"])
		Said := JsonParse(KLPF_SerializeBlob(Live))["_prefetch_data"]
		AssertEqual("today today_date today_partial_types|t|0", _PFB_Names(Said) . "|" . _PFB_Names(Said["today"]["a.exe"]["c"]) . "|" . Said["today"]["a.exe"]["pg"].Count)
		SQLite_Exec(Db, "DELETE FROM agg_app_day WHERE date='" . Today . "';")
		Few := KLPF_BuildTyping(Db, "manifest")
		AssertEqual("app_icons driver_meta keycode_layout metrics_manifest|2026-03-04", _PFB_Names(Few) . "|" . _PFB_Names(Few["metrics_manifest"]), "today went")
		AssertEqual(9, KLPF_BuildTyping(Db)["metrics_manifest"]["2026-03-04"]["a.exe"]["chars"], "a full read reads all")
		SQLite_Exec(Db, "UPDATE agg_app_day SET chars=5;")
		AssertEqual(5, JsonParse(KLPF_BuildTyping(Db, "manifest", , , true)["__klpf_manifest_json"])["2026-03-04"]["a.exe"]["chars"], "an encoded one too")
		AssertEqual(9, KLPF_MANIFEST_CACHE["2026-03-04"]["a.exe"]["chars"])
		AssertEqual(5, KLPF_BuildTyping(Db, "manifest", true)["metrics_manifest"]["2026-03-04"]["a.exe"]["chars"])
		Past := JsonParse(KLPF_BuildTyping(Db, "full", true, "2026-03-04", true)["__klpf_prefetch_json"])
		AssertEqual("2026-03-04|o", Past["today_date"] . "|" . _PFB_Names(Past["today"]["a.exe"]["c"]), "the day it was asked for is its today")
		SQLite_Exec(Db, "DELETE FROM agg_app_day;")
		Empty := KLPF_BuildTyping(Db)["_prefetch_data"]
		AssertEqual("0 0 " . Today, Empty["historical"].Count . " " . Empty["today"].Count . " " . Empty["today_date"])
	} finally SQLite_Close(Db)
}
Test("Dashboard blob: the typing page's three reads (blob-typing)", PrefetchHome_Run.Bind(_PFB_Typing))

_PFB_Apps(Home) {
	Db := ReaderStore_Open()
	try {
		KLR_LoadSchema(Db), _PFB_Store(Db, FormatTime(, "yyyy-MM-dd"))
		Plain := KLPF_BuildApps(Db)
		AssertEqual("app_icons metrics_manifest user_categories|2|0", _PFB_Names(Plain) . "|" . Plain["metrics_manifest"].Count . "|" . Plain["user_categories"].Count)
		Encoded := KLPF_BuildApps(Db, true)
		AssertEqual("__klpf_manifest_json app_icons user_categories|2", _PFB_Names(Encoded) . "|" . JsonParse(Encoded["__klpf_manifest_json"]).Count)
		Partial := JsonParse(KLPF_BuildPartialJson("apps", Db, Map("oldest", "x")))
		AssertEqual("_partial app_icons metrics_manifest user_categories|x", _PFB_Names(Partial) . "|" . Partial["_partial"]["oldest"])
		AssertTrue(JsonParse(KLPF_BuildPartialJson("typing", Db, Map()))["_prefetch_data"]["historical"]["c"].Has("o"))
	} finally SQLite_Close(Db)
}
Test("Dashboard blob: the apps page and a rebuild's preview (blob-apps)", PrefetchHome_Run.Bind(_PFB_Apps))

_PFB_Keys(Home) {
	global Features
	System := _WKB_Text(KLPF_SystemKeycodeLayout())
	for Sc, Label in KLPF_SystemKeycodeLayout() {
		AssertTrue(Sc is String && StrLen(Label) = 1, Sc)
		AssertFalse(RegExMatch(Sc, "^(1|14|15|28|29|42|54|56|57|58|59|6[0-8]|87|88)$"), "the page draws this key itself: " . Sc)
	}
	AssertTrue(KLPF_SystemKeycodeLayout().Has("30") && KLPF_SystemKeycodeLayout().Has("2"), "letters and digits have their names")
	for Value in [Map(), Map("layout", Map()), Map("layout", Map("ergopti_base", false))] {
		Features := Value
		AssertEqual(System, _WKB_Text(KLPF_KeycodeLayout()))
	}
	Features := Map("layout", Map("ergopti_base", true))
	Own := KLPF_KeycodeLayout(), Labels := ErgoptiBaseLabels()
	AssertEqual(Labels.Count, Own.Count)
	for Sc, Label in Labels
		AssertEqual(Label, Own[String(Sc)])
}
Test("Dashboard blob: the names of the keys on the heatmap (blob-keys)", PrefetchHome_Run.Bind(_PFB_Keys))





; ===============================
; ===============================
; ======= 3/ Written down =======
; ===============================
; ===============================

_PFB_Ledger(Home) {
	Today := FormatTime(, "yyyy-MM-dd")
	Home.Ledger := ReaderHome_Ledger(Home, "pc", ReaderLedger_Batch("2026-03-04", ReaderLedger_Typing(1, "2026-03-04", "a.exe", "ab")) . ReaderLedger_Batch(Today, ReaderLedger_Typing(2, Today, "a.exe", "c")))
	Home.Stage := Home.Root . "stage.json"
	return Today
}

_PFB_Whole(Home) {
	Today := _PFB_Ledger(Home), Cached := KLPF_PrefetchPath("typing", Home.Root)
	AssertEqual("ValueError: Reusable typing snapshots require full mode", ReaderLedger_Refusal(() => KLPF_BuildAndWrite("typing", Home.Root, Home.Log, "live")))
	AssertEqual("1", KLPF_BuildAndWrite("typing", Home.Root, Home.Log))
	Text := FileRead(Cached, "UTF-8")
	AssertEqual(Text, KLPF_LAST_JSON[Cached], "the next opening starts from it")
	Lines := StrSplit(Text, "`n")
	AssertEqual("2 " . _WKB_Text(KLPF_CaptureHistorySeed(Home.Root, Today)), Lines.Length . " " . _WKB_Text(KLPF_ReadHistorySeed(Cached)))
	Page := JsonParse(Text)
	AssertEqual("2|0 0|" . Today, Page["metrics_manifest"].Count . "|" . Page.Has("metrics_manifest_incomplete") . " " . Page["_prefetch_data"].Has("incomplete") . "|" . Page["_prefetch_data"]["today_date"])
	Said := RegExReplace(ReaderHome_Said(Home), "=== \d+", "=== T"), Said := RegExReplace(Said, "len=\d+", "len=" . StrLen(Text))
	for Part in ["=== T — which=typing mode=full", "PERF db=Nms", "agg_app_day row count = 2", "PERF projection=Nms", "PERF json_encode=Nms len=" . StrLen(Text), "PERF write=Nms total=Nms"]
		AssertContains(Said, Part)
	KLPF_LAST_JSON.Clear()
	AssertEqual("1 0", KLPF_BuildAndWriteToPath("typing", Home.Root, Home.Stage, Home.Log, "live") . " " . KLPF_LAST_JSON.Count, "a read of today is no start")
	AssertFalse(JsonParse(FileRead(Home.Stage, "UTF-8"))["_prefetch_data"].Has("historical"))
	AssertEqual("1 0", KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Stage, Home.Log, "manifest", , &Refused) . " " . Refused.Length)
	AssertEqual(FileRead(Home.Stage, "UTF-8"), KLPF_LAST_JSON[KLPF_PrefetchPath("apps", Home.Root)])
	AssertEqual('{"app_icons":', SubStr(FileRead(Home.Stage, "UTF-8"), 1, 13), "the apps page has no receipt")
	AssertEqual("0 the snapshot could not be written atomically", KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Root . "none\x", Home.Log) . " " . KLPFWorker.last_projection_refusal)
	AssertEqual("1 ", KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Stage) . " " . KLPFWorker.last_projection_refusal)
	AssertContains(FileRead(Home.Root . "prefetch_debug.log", "UTF-8"), "which=apps", "without a name its notes go to the log folder")
}
Test("Dashboard blob: a whole read is written with its receipt (blob-whole)", PrefetchHome_Run.Bind(_PFB_Whole))

_PFB_Delta(Home) {
	Today := _PFB_Ledger(Home)
	Build(Mode, Seed) => KLPF_BuildAndWriteToPath("typing", Home.Root, Home.Stage, Home.Log, Mode, Seed)
	KLR_BuildDatabase(Home.Root)
	Seed := KLPF_CaptureHistorySeed(Home.Root, Today), Old := KLPF_CaptureHistorySeed(Home.Root, "2026-03-04")
	AssertEqual("full_required 0", Build("live", Old) . " " . FSExists(Home.Stage))
	AssertEqual("1 1 1", Build("live", Seed) . " " . Build("manifest", Seed) . " " . Build("full", Old), "a full read needs no receipt")
	Wire := Map("app", "z.exe", "origin", 1000, "activity", 1500, "day", Today, "now", 9000, "timeout", 300000)
	AssertEqual(1, KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Stage, Home.Log, , , , Wire))
	AssertTrue(JsonParse(FileRead(Home.Stage, "UTF-8"))["metrics_manifest"][Today].Has("z.exe"), "the window in front is counted")
	AssertEqual(0, KLRForegroundProjection.worker_snapshot)
}
Test("Dashboard blob: news alone need a receipt that still holds (blob-delta)", PrefetchHome_Run.Bind(_PFB_Delta))

_PFB_Incomplete(Home) {
	_PFB_Ledger(Home)
	Db := KLR_BuildDatabase(Home.Root)
	AssertTrue(SQLite_Exec(Db, "DROP TABLE ngram_words;"))
	AssertEqual("incomplete 1", KLPF_BuildAndWriteToPath("typing", Home.Root, Home.Stage, Home.Log, , , &Refused) . " " . (Refused.Length > 0))
	Page := JsonParse(FileRead(Home.Stage, "UTF-8"))
	AssertEqual("1 0 0", Page["_prefetch_data"]["incomplete"] . " " . Page.Has("metrics_manifest_incomplete") . " " . KLPF_LAST_JSON.Count)
	AssertContains(ReaderHome_Said(Home), "INCOMPLETE read: range/")
	AssertEqual("0 0 an incomplete read cannot replace the published snapshot", KLPF_BuildAndWrite("typing", Home.Root, Home.Log) . " " . FSExists(KLPF_PrefetchPath("typing", Home.Root)) . " " . KLPFWorker.last_projection_refusal)
	AssertContains(ReaderHome_Said(Home), "REFUSED: an incomplete read cannot replace the published snapshot")
	AssertTrue(SQLite_Exec(Db, "DROP TABLE agg_app_day;"))
	AssertEqual("incomplete", KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Stage, Home.Log, , , &Refused))
	Page := JsonParse(FileRead(Home.Stage, "UTF-8"))
	AssertEqual("1 0", Page["metrics_manifest_incomplete"] . " " . Page.Has("_prefetch_data"))
	AssertContains(ReaderHome_Said(Home), "agg_app_day row count = ?")
	AssertContains(KLR_DescribePartialRead(Refused), "manifest/probe rc=1")
	AssertFalse(KLRPartialRead.active)
}
Test("Dashboard blob: a read with a part missing is shown, never kept (blob-incomplete)", PrefetchHome_Run.Bind(_PFB_Incomplete))

_PFB_Refused(Home) {
	global _SharedDir
	; Without its rules the log withholds every note, and they are read from the shared
	; folder this test hides: read now, whatever ran before.
	AssertTrue(_LoggerPrivacyConfig() is Map, "the log's privacy rules are read")
	Saved := _SharedDir, Privacy := _LoggerPrivacyState(), Admitted := Privacy["root"]
	try {
		_SharedDir := Home.Root . "nothing", Privacy["root"] := _SharedDir
		AssertEqual(0, KLPF_BuildAndWriteToPath("apps", Home.Root, Home.Root . "stage.json", Home.Log))
		AssertEqual("the metrics database could not be built: " . KLRCache.schema_refusal, KLPFWorker.last_projection_refusal)
		AssertTrue(KLRCache.schema_refusal != "")
		AssertContains(PrefetchHome_Logged(Home), "ERROR Metrics DB build failed (winsqlite3.dll/schema.sql/data.sql) — dashboard 'apps' shows no data.")
		AssertContains(ReaderHome_Said(Home), "FAIL: KLR_BuildDatabase returned 0")
		AssertFalse(FSExists(Home.Root . "stage.json"))
	} finally _SharedDir := Saved, Privacy["root"] := Admitted
}
Test("Dashboard blob: a store that cannot be built says why (blob-refused)", PrefetchHome_Run.Bind(_PFB_Refused))

_PFB_Image(Home) {
	Today := _PFB_Ledger(Home)
	Build() => (KLR_ResetCache(), KLRCache.disposable := true, KLRCache.defer_saves := true, KLR_BuildDatabase(Home.Root))
	Build()
	AssertEqual("1 0 0 0", IsObject(KLRCache.deferred_save) . " " . KLPF_SettleReaderCache(false) . " " . FSExists(KLR_CachePath(Home.Root)) . " " . IsObject(KLRCache.deferred_save))
	Build()
	AssertEqual("full_required 1", KLPF_BuildAndWriteToPath("typing", Home.Root, Home.Stage, Home.Log, "live", Map()) . " " . FSExists(KLR_CachePath(Home.Root)), "the store itself was read whole")
	FileDelete(KLR_CachePath(Home.Root))
	Build()
	AssertEqual("1 1", KLPF_BuildAndWriteToPath("typing", Home.Root, Home.Stage, Home.Log) . " " . FSExists(KLR_CachePath(Home.Root)))
}
Test("Dashboard blob: only a whole read keeps the store for the next worker (blob-image)", PrefetchHome_Run.Bind(_PFB_Image))
