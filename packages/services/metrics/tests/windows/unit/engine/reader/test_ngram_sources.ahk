; tests/unit/metrics/engine/reader/test_ngram_sources.ahk

; ==============================================================================
; MODULE: Keystats Reader N-gram Source Projection Tests
; DESCRIPTION:
; Exercises every Windows n-gram dashboard projection against the real SQLite
; schema. Source attribution is additive across device rows and must retain the
; same hs/llm/o counts in the full, range, fast, and live-JSON paths.
; ==============================================================================

_KLRSource_OpenFixture(LoadSchema := unset) {
	static ModuleHandle := 0
	if !ModuleHandle
		ModuleHandle := DllCall("kernel32\LoadLibraryW", "WStr", SQLiteConst.DLL, "Ptr")
	AssertTrue(ModuleHandle != 0,
		"the real SQLite DLL must stay loaded for the fixture DB lifetime")

	db := SQLite_Open(":memory:")
	AssertTrue(db != 0, "the n-gram source fixture must open an in-memory DB")
	try {
		Loader := IsSet(LoadSchema) ? LoadSchema : KLR_LoadSchema
		AssertTrue(Loader.Call(db),
			"the n-gram source fixture must use the canonical production schema")

		today := FormatTime(A_Now, "yyyy-MM-dd")
		sql := "INSERT INTO ngram_chars "
			. "(device_id,date,app,token,c,td,cd,e,esrc_json) VALUES ("
			. SQLite_Q("device-a") . "," . SQLite_Q(today) . ","
			. SQLite_Q("editor.exe") . "," . SQLite_Q("shared-token")
			. ",2,20,1,0," . SQLite_Q('{"hotstring":2}') . ");"
			. "INSERT INTO ngram_chars "
			. "(device_id,date,app,token,c,td,cd,e,esrc_json) VALUES ("
			. SQLite_Q("device-b") . "," . SQLite_Q(today) . ","
			. SQLite_Q("editor.exe") . "," . SQLite_Q("shared-token")
			. ",4,40,1,1," . SQLite_Q('{"hotstring":3,"llm":1}') . ");"
			. "INSERT INTO ngram_chars "
			. "(device_id,date,app,token,c,td,cd,e,esrc_json) VALUES ("
			. SQLite_Q("device-a") . "," . SQLite_Q(today) . ","
			. SQLite_Q("editor.exe") . "," . SQLite_Q("other-token")
			. ",2,0,0,0," . SQLite_Q('{"case-transform":2,"none":99}') . ");"
		AssertTrue(SQLite_Exec(db, sql),
			"the fixture must contain two independently attributed shared-token rows")
		return db
	} catch as Failure {
		SQLite_Close(db)
		throw Failure
	}
}

_KLRSource_AssertShared(item, path_name) {
	AssertEqual(6, item["c"], path_name . " must retain the total token count")
	AssertEqual(60, item["t"], path_name . " must retain the total delay")
	AssertEqual(1, item["e"], path_name . " must retain the total error count")
	AssertEqual(5, item["hs"],
		path_name . " must sum hotstring attribution across both device rows")
	AssertEqual(1, item["llm"],
		path_name . " must sum LLM attribution across both device rows")
	AssertEqual(0, item["o"], path_name . " must not invent another source")
	AssertEqual(0, item["c"] - item["hs"] - item["llm"] - item["o"],
		path_name . " must expose the same manual-only filter count")
}

_KLRSource_AssertOther(item, path_name) {
	AssertEqual(0, item["hs"], path_name . " must not classify other as hotstring")
	AssertEqual(0, item["llm"], path_name . " must not classify other as LLM")
	AssertEqual(2, item["o"],
		path_name . " must sum every synthetic source outside hotstring/LLM")
	AssertEqual(0, item["c"] - item["hs"] - item["llm"] - item["o"],
		path_name . " must exclude the legacy none marker from other")
}

_KLRSource_AllDashboardPathsAgree() {
	db := _KLRSource_OpenFixture()
	try {
		today := FormatTime(A_Now, "yyyy-MM-dd")
		apps := ["editor.exe"]

		full := KLR_ReadNgrams(db, today, today, apps)
		_KLRSource_AssertShared(full["c"]["shared-token"], "full projection")
		_KLRSource_AssertOther(full["c"]["other-token"], "full projection")

		range := KLR_ReadRangeSplitToday(db, today, today, apps)
		range_chars := range["today"]["editor.exe"]["c"]
		_KLRSource_AssertShared(range_chars["shared-token"], "range projection")
		_KLRSource_AssertOther(range_chars["other-token"], "range projection")

		fast := KLR_ReadRangeSplitTodayFast(db, apps)
		fast_chars := fast["today"]["editor.exe"]["c"]
		_KLRSource_AssertShared(fast_chars["shared-token"], "fast projection")
		_KLRSource_AssertOther(fast_chars["other-token"], "fast projection")

		live := JsonParse(KLR_BuildTodayIdxJson(db, apps))
		live_chars := live["editor.exe"]["c"]
		_KLRSource_AssertShared(live_chars["shared-token"], "live JSON projection")
		_KLRSource_AssertOther(live_chars["other-token"], "live JSON projection")
	} finally {
		try SQLite_Close(db)
	}
}
Test("Keystats reader: every n-gram source projection sums device rows (ngram-source-projection)",
	_KLRSource_AllDashboardPathsAgree)

_KLRSource_FutureRangeAfterClockRollback() {
	db := _KLRSource_OpenFixture()
	try {
		for date, count in Map("2026-10-24", 2, "2026-10-25", 5, "2026-10-26", 3) {
			sql := "INSERT INTO ngram_chars (device_id,date,app,token,c,td,cd,e,esrc_json) VALUES ("
				. SQLite_Q("device-a") . "," . SQLite_Q(date) . "," . SQLite_Q("editor.exe") . ","
				. SQLite_Q("rollback-only") . "," . count . ",0,0,0," . SQLite_Q('{}') . ");"
			AssertTrue(SQLite_Exec(db, sql), "the fixture must persist all three day buckets")
		}
		apps := ["editor.exe"]
		split := KLR_ReadRangeSplitToday(db, "2026-10-24", "2026-10-26", apps, "2026-10-25")
		AssertEqual(5, split["historical"]["c"]["rollback-only"]["c"], "past and explicitly requested future days must be combined")
		AssertEqual(5, split["today"]["editor.exe"]["c"]["rollback-only"]["c"], "the snapshot day must appear only in today")
		encoded := JsonParse(KLR_BuildRangeSplitTodayJson(db, "2026-10-24", "2026-10-26", apps, "2026-10-25"))
		AssertEqual(5, encoded["historical"]["c"]["rollback-only"]["c"], "JSON range must preserve both non-today dates")
		AssertEqual(5, encoded["today"]["editor.exe"]["c"]["rollback-only"]["c"], "JSON range must not double-count the snapshot day")
		future := JsonParse(KLR_BuildRangeSplitTodayJson(db, "2026-10-26", "2026-10-26", apps, "2026-10-25"))
		AssertEqual(3, future["historical"]["c"]["rollback-only"]["c"], "a future-only selection must not include the past")
	} finally {
		try SQLite_Close(db)
	}
}
Test("Keystats reader: range preserves a future-dated bucket after clock rollback", _KLRSource_FutureRangeAfterClockRollback)

_KLRAppFilter_OpenFixture(LoadSchema := unset) {
	static ModuleHandle := 0
	if !ModuleHandle
		ModuleHandle := DllCall("kernel32\LoadLibraryW", "WStr", SQLiteConst.DLL, "Ptr")
	AssertTrue(ModuleHandle != 0,
		"the app-filter fixture must keep the real SQLite DLL loaded")

	db := SQLite_Open(":memory:")
	AssertTrue(db != 0, "the app-filter fixture must open an in-memory DB")
	try {
		Loader := IsSet(LoadSchema) ? LoadSchema : KLR_LoadSchema
		AssertTrue(Loader.Call(db),
			"the app-filter fixture must use the canonical production schema")

		today := FormatTime(A_Now, "yyyy-MM-dd")
		sql := ""
		for index, app_name in ["selected.exe", "other.exe", "Unknown"] {
			token := ["selected-token", "other-token", "unknown-token"][index]
			sql .= "INSERT INTO ngram_chars "
				. "(device_id,date,app,token,c,td,cd,e,esrc_json) VALUES ("
				. SQLite_Q("device-a") . "," . SQLite_Q(today) . ","
				. SQLite_Q(app_name) . "," . SQLite_Q(token)
				. ",1,10,1,0," . SQLite_Q('{}') . ");"
			sql .= "INSERT INTO ngram_shortcuts "
				. "(device_id,date,app,token,c) VALUES ("
				. SQLite_Q("device-a") . "," . SQLite_Q(today) . ","
				. SQLite_Q(app_name) . "," . SQLite_Q(token . "-shortcut") . ",1);"
		}
		AssertTrue(SQLite_Exec(db, sql),
			"the app-filter fixture must contain selected, unselected, and Unknown rows")
		return db
	} catch as Failure {
		SQLite_Close(db)
		throw Failure
	}
}

_KLRAppFilter_AssertTodayBuckets(today_idx, path_name) {
	AssertTrue(today_idx.Has("selected.exe"),
		path_name . " must retain the selected real application")
	AssertTrue(today_idx.Has("Unknown"),
		path_name . " must retain the non-selectable Unknown bucket")
	AssertFalse(today_idx.Has("other.exe"),
		path_name . " must exclude an unselected real application")
	AssertTrue(today_idx["selected.exe"]["c"].Has("selected-token"),
		path_name . " must retain selected-app character n-grams")
	AssertTrue(today_idx["Unknown"]["sc"].Has("unknown-token-shortcut"),
		path_name . " must apply the same Unknown policy to auxiliary n-grams")
}

_KLRAppFilter_UnknownSurvivesEveryProjection() {
	db := _KLRAppFilter_OpenFixture()
	try {
		today := FormatTime(A_Now, "yyyy-MM-dd")
		apps := ["selected.exe"]

		full := KLR_ReadNgrams(db, today, today, apps)
		AssertTrue(full["c"].Has("selected-token"),
			"full projection must retain the selected app")
		AssertTrue(full["c"].Has("unknown-token"),
			"full projection must retain Unknown beside a real-app selection")
		AssertFalse(full["c"].Has("other-token"),
			"full projection must exclude an unselected real app")
		AssertTrue(full["sc"].Has("unknown-token-shortcut"),
			"full projection must retain Unknown auxiliary n-grams")

		range := KLR_ReadRangeSplitToday(db, today, today, apps)
		_KLRAppFilter_AssertTodayBuckets(range["today"], "range projection")

		fast := KLR_ReadRangeSplitTodayFast(db, apps)
		_KLRAppFilter_AssertTodayBuckets(fast["today"], "fast projection")

		live := JsonParse(KLR_BuildTodayIdxJson(db, apps))
		_KLRAppFilter_AssertTodayBuckets(live, "live JSON projection")
	} finally {
		try SQLite_Close(db)
	}
}
Test("Keystats reader: app filters retain Unknown in every projection (AHK-26)",
	_KLRAppFilter_UnknownSurvivesEveryProjection)

_KLRAppSelection_AssertOnlyUnknown(today_idx, path_name) {
	AssertEqual(1, today_idx.Count,
		path_name . " must not decode an explicit empty selection as every app")
	AssertTrue(today_idx.Has("Unknown"),
		path_name . " must keep the separately governed Unknown bucket")
	AssertTrue(today_idx["Unknown"]["c"].Has("unknown-token"),
		path_name . " must retain Unknown character n-grams")
	AssertTrue(today_idx["Unknown"]["sc"].Has("unknown-token-shortcut"),
		path_name . " must retain Unknown auxiliary n-grams")
}

_KLRAppSelection_AllNoneSubsetStayDistinct() {
	db := _KLRAppFilter_OpenFixture()
	try {
		today := FormatTime(A_Now, "yyyy-MM-dd")

		all_apps := ["selected.exe", "other.exe"]
		all_rows := KLR_ReadNgrams(db, today, today, all_apps)
		for token in ["selected-token", "other-token", "unknown-token"]
			AssertTrue(all_rows["c"].Has(token),
				"all-app selection must retain " . token)

		none_rows := KLR_ReadNgrams(db, today, today, [])
		AssertEqual(1, none_rows["c"].Count,
			"explicit none must exclude every named-app character row")
		AssertTrue(none_rows["c"].Has("unknown-token"),
			"explicit none must keep Unknown as a separate policy")
		AssertEqual(1, none_rows["sc"].Count,
			"explicit none must exclude named-app auxiliary rows too")

		range_none := KLR_ReadRangeSplitToday(db, today, today, [])
		_KLRAppSelection_AssertOnlyUnknown(range_none["today"], "range projection")
		fast_none := KLR_ReadRangeSplitTodayFast(db, [])
		_KLRAppSelection_AssertOnlyUnknown(fast_none["today"], "fast projection")
		live_none := JsonParse(KLR_BuildTodayIdxJson(db, []))
		_KLRAppSelection_AssertOnlyUnknown(live_none, "live JSON projection")

		subset := KLR_ReadNgrams(db, today, today, ["selected.exe"])
		AssertTrue(subset["c"].Has("selected-token"))
		AssertTrue(subset["c"].Has("unknown-token"))
		AssertFalse(subset["c"].Has("other-token"),
			"subset must not collapse into all-app selection")
	} finally {
		try SQLite_Close(db)
	}
}
Test("Keystats reader: all, none, and subset app selections stay distinct (AHK-27)",
	_KLRAppSelection_AllNoneSubsetStayDistinct)

; The vendored SQLite cuts a json_group_object key at an embedded NUL, so the
; token "a\u0000b" came back as a second "a" key beside the real one and the
; page kept whichever arrived last. Every SQL-built reader object is checked:
; the historical index and the complete and live today indexes.
_KLRNul_Keys(Db, Json, Path) {
	Rows := SQLite_Query(Db, "SELECT json_valid(" . SQLite_Q(Json) . ") AS valid,"
		. " (SELECT group_concat(h, ',') FROM (SELECT hex(key) || '|' || json_extract(value, '$.c') AS h"
		. " FROM json_each(" . SQLite_Q(Json) . ", " . SQLite_Q(Path) . ") ORDER BY hex(key))) AS keys")
	AssertEqual(1, Rows[1]["valid"], "the reader must emit valid JSON")
	return Rows[1]["keys"]
}

_KLRNul_TokenKeysStayDistinct() {
	db := _KLRSource_OpenFixture()
	try {
		today := FormatTime(A_Now, "yyyy-MM-dd")
		yesterday := KLR_PrevDay(today)
		Sql := ""
		for Day in [today, yesterday]
			for Spec in [["ngram_chars", "a" . Chr(0) . "b", 1], ["ngram_chars", "a", 10],
					["ngram_shortcuts", "x" . Chr(0) . "y", 2], ["ngram_shortcuts", "x", 20]]
				Sql .= "INSERT INTO " . Spec[1] . " (device_id,date,app,token,c) VALUES ('nul',"
					. SQLite_Q(Day) . ",'nul.exe'," . SQLite_Q(Spec[2]) . "," . Spec[3] . ");"
		AssertTrue(SQLite_Exec(db, Sql), "the NUL-key fixture must load")
		Expected := Map("c", "61|10,610062|1", "sc", "78|20,780079|2")
		History := KLR_BuildNgramsJson(db, yesterday, yesterday, ["nul.exe"])
		for Code, Keys in Expected
			AssertEqual(Keys, _KLRNul_Keys(db, History, "$." . Code),
				"historical " . Code . ": a NUL token must stay beside its prefix")
		for Complete in [true, false] {
			TodayJson := KLR_BuildTodayIdxJson(db, ["nul.exe"], Complete, today)
			for Code, Keys in Expected
				AssertEqual(Keys, _KLRNul_Keys(db, TodayJson, '$."nul.exe".' . Code),
					"today " . Code . " (complete=" . Complete . "): a NUL token must stay beside its prefix")
		}
	} finally {
		try SQLite_Close(db)
	}
}
Test("Keystats reader: a NUL token stays a distinct JSON key (windows-reader-nul-json-keys)",
	_KLRNul_TokenKeysStayDistinct)

; Ergopti Studio's keys typed count only the keystrokes typed on the keyboard:
; the shared fixture's shared-token (6 typed, 5 hotstring, 1 AI) and
; other-token (2 typed, 2 synthetic) contribute nothing, a manual row counts in
; full, and a token of another family never leaks in. Its final text (schema 2)
; counts every source.
_KLRSource_StudioCountsPhysicalKeystrokes() {
	db := _KLRSource_OpenFixture()
	try {
		today := FormatTime(A_Now, "yyyy-MM-dd")
		AssertTrue(SQLite_Exec(db, "INSERT INTO ngram_chars (device_id,date,app,token,c,esrc_json) VALUES ("
			. SQLite_Q("device-a") . "," . SQLite_Q(today) . "," . SQLite_Q("other.exe") . ","
			. SQLite_Q("e") . ",7," . SQLite_Q("{}") . ");"
			. "INSERT INTO ngram_bigrams (device_id,date,app,token,c,esrc_json) VALUES ("
			. SQLite_Q("device-b") . "," . SQLite_Q(today) . "," . SQLite_Q("other.exe") . ","
			. SQLite_Q("es") . ",3," . SQLite_Q('{"llm":1}') . ");"
			. "INSERT INTO ngram_words (device_id,date,app,token,c,esrc_json) VALUES ("
			. SQLite_Q("device-a") . "," . SQLite_Q(today) . "," . SQLite_Q("other.exe") . ","
			. SQLite_Q("est") . ",4," . SQLite_Q("{}") . ");"))
		Contract := KLR_StudioContract()
		; (studio-read-one-pass) One grouping per family gives both texts: the
		; read grouped every table twice, 3.8 s against 1.7 s on a 1.1 GB image.
		Queries := []
		Counted(Handle, Sql) {
			Queries.Push(Sql)
			return SQLite_Query(Handle, Sql)
		}
		Json := KLR_BuildStudioNgramsJson(db, Contract, Counted)
		AssertEqual(Contract["families"].Length, Queries.Length, "one query per family")
		for Sql in Queries
			AssertEqual(1, StrLen(Sql) - StrLen(StrReplace(Sql, "GROUP BY", "GROUP B")), "one grouping per query: " . Sql)
		AssertEqual(Json, KLR_BuildStudioNgramsJson(db, Contract), "SQLite_Query is the default port")
		Payload := JsonParse(Json)
		AssertEqual(Contract["schema"], Payload["schema"])
		AssertEqual("keystats", Payload["source"])
		AssertEqual(1, Payload["chars"].Count, "synthetic-only tokens are not keystrokes: " . Json)
		AssertEqual(7, Payload["chars"]["e"])
		AssertEqual(2, Payload["bigrams"]["es"], "the AI share of a bigram is subtracted")
		AssertEqual(0, Payload["trigrams"].Count, "a word is not a trigram")
		AssertEqual(7, Payload["total"])
		; The final text (schema 2): every source counted, the same families.
		Final := Payload[Contract["final_field"]]
		AssertEqual(3, Final["chars"].Count, "the final text keeps the synthetic tokens: " . Json)
		AssertEqual(6, Final["chars"]["shared-token"], "a hotstring and AI token counts in full")
		AssertEqual(2, Final["chars"]["other-token"])
		AssertEqual(7, Final["chars"]["e"])
		AssertEqual(3, Final["bigrams"]["es"], "the AI share of a bigram is kept")
		AssertEqual(0, Final["trigrams"].Count, "a word is not a trigram in the final text either")
		AssertEqual(15, Final["total"])
	} finally {
		try SQLite_Close(db)
	}
}
Test("Keystats reader: Ergopti Studio reads the keys typed and the final text of three families (studio-keystats-bridge)",
	_KLRSource_StudioCountsPhysicalKeystrokes)

; The Ergopti Studio window answers keystats_ngrams: an absent keystats folder
; and a failed worker read are refusals, a finished read pushes the staged JSON
; as is, and the worker is the only reader of the store.
_KLRSource_StudioWindowAnswers() {
	global _LayEdWin_StudioCache
	_LayEdWin_StudioCache := 0
	Contract := KLR_StudioContract()
	Pushed := []
	Requests := []
	Dir := A_Temp . "\ergopti_studio_test_" . A_TickCount
	DirCreate(Dir)
	try {
		Outcome := Map("status", "ok", "stage", Dir . "\stage.json")
		FileAppend('{"schema":2,"source":"keystats","chars":{"e":7}}', Outcome["stage"], "UTF-8-RAW")
		Stamp := Map("value", "rev-1")
		Deps := Map(
			"metrics_dir", Dir . "\absent",
			"stamp", (MetricsDir) => Stamp["value"],
			"request_studio", (MetricsDir, OnTerminal) => (Requests.Push(MetricsDir),
				OnTerminal.Call(Outcome["status"], Outcome["stage"]), true),
			"push_raw", (Name, Json) => (Pushed.Push(Name . " " . Json), true),
			"read_stage", FSRead,
			"read_snapshot", KLR_StudioSnapshotRead,
			"write_snapshot", KLR_StudioSnapshotWrite,
			"purge_generation", () => 0)
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		AssertEqual('keystatsNgrams {"ok":false,"code":"' . Contract["codes"]["absent"] . '"}', Pushed[1])
		AssertEqual(0, Requests.Length, "an absent store starts no worker")
		Deps["metrics_dir"] := Dir
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		AssertEqual('keystatsNgrams {"ok":true,"ngrams":{"schema":2,"source":"keystats","chars":{"e":7}}}', Pushed[2])
		AssertEqual(Dir, Requests[1])
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		AssertEqual(Pushed[2], Pushed[3], "an unchanged store answers from the cached projection")
		AssertEqual(1, Requests.Length, "an unchanged store starts no second worker")
		Stamp["value"] := "rev-2"
		Outcome["status"] := "failed", Outcome["stage"] := ""
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		AssertEqual(Pushed[2], Pushed[4], "a changed store shows the saved read first")
		AssertEqual('keystatsNgrams {"ok":false,"code":"' . Contract["codes"]["unreadable"] . '"}', Pushed[5])
		AssertEqual(2, Requests.Length, "a changed store is read again")
		AssertTrue(LAYOUT_EDITOR_WINDOW_ACTIONS.Has("keystats_ngrams"), "the page's action is allowlisted")
	} finally {
		_LayEdWin_StudioCache := 0
		DirDelete(Dir, true)
	}
}
Test("Layout editor window: Ergopti Studio answers keystats_ngrams with the worker's read (studio-keystats-bridge)",
	_KLRSource_StudioWindowAnswers)

; A Studio window ports around a real keystats folder; the worker's terminal is
; held in Terminals until the test ends the read.
_KLRSource_StudioSnapshotDeps(Dir, Stamp, Pushed, Terminals, Generation) {
	return Map(
		"metrics_dir", Dir,
		"stamp", (MetricsDir) => Stamp["value"],
		"request_studio", (MetricsDir, OnTerminal) => (Terminals.Push(OnTerminal), true),
		"push_raw", (Name, Json) => (Pushed.Push(Name . " " . Json), true),
		"read_stage", FSRead,
		"read_snapshot", KLR_StudioSnapshotRead,
		"write_snapshot", KLR_StudioSnapshotWrite,
		"purge_generation", () => Generation["value"])
}

; (studio-saved-read-first) After a restart the resident has no projection in
; memory: the read saved by the last window is pushed at once, before the
; worker starts, then the worker's fresh read replaces it and is saved in turn.
_KLRSource_StudioSavedReadFirst() {
	global _LayEdWin_StudioCache
	_LayEdWin_StudioCache := 0
	Dir := A_Temp . "\ergopti_studio_saved_" . A_TickCount
	DirCreate(Dir . "\by_device\pc")
	try {
		FileAppend("-- ledger", Dir . "\by_device\pc\data.sql", "UTF-8-RAW")
		AssertTrue(KLR_StudioSnapshotWrite(Dir, "rev-old", '{"schema":2,"source":"keystats","chars":{"a":1}}'))
		Stamp := Map("value", "rev-new")
		Pushed := [], Terminals := []
		Deps := _KLRSource_StudioSnapshotDeps(Dir, Stamp, Pushed, Terminals, Map("value", 0))
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		AssertEqual(1, Pushed.Length, "the saved read is pushed before the worker ends")
		AssertEqual('keystatsNgrams {"ok":true,"ngrams":{"schema":2,"source":"keystats","chars":{"a":1}}}', Pushed[1])
		AssertEqual(1, Terminals.Length, "a changed store still starts the worker")
		FileAppend('{"schema":2,"source":"keystats","chars":{"a":2}}', Dir . "\stage.json", "UTF-8-RAW")
		Terminals[1].Call("ok", Dir . "\stage.json")
		AssertEqual('keystatsNgrams {"ok":true,"ngrams":{"schema":2,"source":"keystats","chars":{"a":2}}}', Pushed[2],
			"the fresh read follows")
		Saved := KLR_StudioSnapshotRead(Dir)
		AssertEqual("rev-new", Saved["stamp"], "the fresh read is saved with its stamp")
		AssertEqual('{"schema":2,"source":"keystats","chars":{"a":2}}', Saved["json"])
		; A restart on the unchanged store: the saved read is the answer, no worker.
		_LayEdWin_StudioCache := 0
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		AssertEqual(Pushed[2], Pushed[3])
		AssertEqual(3, Pushed.Length)
		AssertEqual(1, Terminals.Length, "a saved read of the unchanged store starts no worker")
	} finally {
		_LayEdWin_StudioCache := 0
		DirDelete(Dir, true)
	}
}
Test("Layout editor window: Ergopti Studio shows its saved read at once, then the fresh one (studio-saved-read-first)",
	_KLRSource_StudioSavedReadFirst)

; The saved read's file and header come from the shared contract (snapshot),
; not from a name this driver types.
_KLRSource_StudioSavedReadFollowsContract() {
	Snapshot := KLR_StudioContract()["snapshot"]
	Dir := A_Temp . "\ergopti_studio_contract_" . A_TickCount
	DirCreate(Dir . "\cache")
	try {
		Path := KLR_StudioSnapshotPath(Dir)
		AssertEqual(Snapshot["file"], SubStr(Path, StrLen(Path) - StrLen(Snapshot["file"]) + 1),
			"the saved read is the file the contract names")
		AssertTrue(KLR_StudioSnapshotWrite(Dir, "rev-9", '{"schema":2,"source":"keystats"}'))
		Text := FileRead(Path, "UTF-8")
		AssertEqual(Snapshot["format"] . " rev-9`n", SubStr(Text, 1, InStr(Text, "`n")),
			"its header line is the contract's format, then the store stamp")
	} finally {
		DirDelete(Dir, true)
	}
}
Test("keystats ngrams: the saved Studio read follows the shared contract", _KLRSource_StudioSavedReadFollowsContract)

; A saved read that is not in its format is logged and ignored: the worker reads
; the store, and its read replaces the file.
_KLRSource_StudioBrokenSavedRead() {
	global _LayEdWin_StudioCache
	_LayEdWin_StudioCache := 0
	Dir := A_Temp . "\ergopti_studio_broken_" . A_TickCount
	DirCreate(Dir . "\cache")
	try {
		FileAppend('{"schema":2,"source":"keystats"}', KLR_StudioSnapshotPath(Dir), "UTF-8-RAW")
		AssertThrows(() => KLR_StudioSnapshotRead(Dir), "a file without its header is refused")
		Pushed := [], Terminals := []
		Deps := _KLRSource_StudioSnapshotDeps(Dir, Map("value", "rev-1"), Pushed, Terminals, Map("value", 0))
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		AssertEqual(0, Pushed.Length, "a broken saved read is not shown")
		AssertEqual(1, Terminals.Length)
		FileAppend('{"schema":2,"source":"keystats","chars":{"b":3}}', Dir . "\stage.json", "UTF-8-RAW")
		Terminals[1].Call("ok", Dir . "\stage.json")
		AssertEqual('{"schema":2,"source":"keystats","chars":{"b":3}}', KLR_StudioSnapshotRead(Dir)["json"])
		AssertTrue(KLR_StudioSnapshotRetire(Dir), "the saved read can be retired")
		AssertEqual(0, KLR_StudioSnapshotRead(Dir), "no saved read is left")
		AssertTrue(KLR_StudioSnapshotRetire(Dir), "retiring an absent read succeeds")
	} finally {
		_LayEdWin_StudioCache := 0
		DirDelete(Dir, true)
	}
}
Test("Keystats reader: a saved Ergopti Studio read out of its format is ignored and replaced (studio-saved-read-first)",
	_KLRSource_StudioBrokenSavedRead)

; (studio-saved-read-vectors) The saved read is one format for the three
; drivers: macOS and Linux replay the same vectors
; (common/tests/lua/metrics/studio_ngrams_snapshot_contract.lua).
_KLRSource_StudioSnapshotVectors() {
	global _SharedDir
	Corpus := JsonParse(FSReadStrict(_SharedDir . "\tests\corpus\metrics\studio_ngrams_snapshot_vectors.json"))
	Contract := KLR_StudioContract()
	AssertEqual(Contract["snapshot"]["format"], Corpus["format"], "the vectors follow the contract's format")
	AssertEqual(Contract["schema"], Corpus["schema"], "and its schema")
	Assert(Corpus["reads"].Length >= 10, "the corpus lists its read vectors")
	for Vector in Corpus["reads"] {
		Text := Vector["text"]
		if Vector.Has("stamp") {
			Saved := KLR_StudioSnapshotDecode(Text)
			AssertEqual(Vector["stamp"], Saved["stamp"], Vector["id"])
			AssertEqual(SubStr(Text, InStr(Text, "`n") + 1), Saved["json"], Vector["id"] . " (payload)")
		} else
			AssertThrows(() => KLR_StudioSnapshotDecode(Text), Vector["id"])
	}
	for Vector in Corpus["writes"] {
		Stamp := Vector["stamp"], Json := Vector["json"]
		if Vector.Has("text")
			AssertEqual(Vector["text"], KLR_StudioSnapshotEncode(Stamp, Json), Vector["id"])
		else
			AssertThrows(() => KLR_StudioSnapshotEncode(Stamp, Json), Vector["id"])
	}
}
Test("Keystats reader: the saved Ergopti Studio read follows the shared vectors (studio-saved-read-vectors)",
	_KLRSource_StudioSnapshotVectors)

; (studio-saved-read-purge) A metrics purge that overlapped the worker's read:
; that read may hold what the purge deleted, so it is neither pushed nor saved,
; and the store is read again.
_KLRSource_StudioPurgeOverlap() {
	global _LayEdWin_StudioCache
	_LayEdWin_StudioCache := 0
	Dir := A_Temp . "\ergopti_studio_purge_" . A_TickCount
	DirCreate(Dir . "\by_device\pc")
	try {
		FileAppend("-- ledger", Dir . "\by_device\pc\data.sql", "UTF-8-RAW")
		Generation := Map("value", 4)
		Pushed := [], Terminals := []
		Deps := _KLRSource_StudioSnapshotDeps(Dir, Map("value", "rev-1"), Pushed, Terminals, Generation)
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "keystats_ngrams"), Deps))
		FileAppend('{"schema":2,"source":"keystats","chars":{"p":9}}', Dir . "\stage.json", "UTF-8-RAW")
		Generation["value"] := 6
		Terminals[1].Call("ok", Dir . "\stage.json")
		AssertEqual(0, Pushed.Length, "the overlapped read is not shown")
		AssertEqual(0, KLR_StudioSnapshotRead(Dir), "nor saved")
		AssertEqual(2, Terminals.Length, "the store is read again")
		Terminals[2].Call("ok", Dir . "\stage.json")
		AssertEqual(1, Pushed.Length, "a read after the purge is shown")
		AssertEqual("rev-1", KLR_StudioSnapshotRead(Dir)["stamp"], "and saved")
	} finally {
		_LayEdWin_StudioCache := 0
		DirDelete(Dir, true)
	}
}
Test("Layout editor window: a Studio read that overlapped a metrics purge is read again (studio-saved-read-purge)",
	_KLRSource_StudioPurgeOverlap)

; The purge and the dashboard's cache reset retire the saved Studio read, and
; the purge bumps its generation on both ends (KL_RunMetricsMaintenance needs
; the live writer, so its order is pinned on the source).
_KLRSource_StudioPurgeRetiresSavedRead() {
	Body := _DriverFuncBody("KL_RunMetricsMaintenance")
	Assert(Body != "", "KL_RunMetricsMaintenance must be found")
	Tombstone := InStr(Body, "the tombstone is not in the replayed ledger")
	Retire := InStr(Body, "_KL_ForgetPurgedCopies(MetricsDir)")
	Assert(Tombstone > 0 && Retire > Tombstone, "the purge retires the saved read once its tombstone is replayed")
	First := InStr(Body, "KLMaintenance.purge_generation += 1")
	Assert(First > 0 && First < Tombstone, "the purge bumps the generation before its tombstone")
	Assert(InStr(Body, "KLMaintenance.purge_generation += 1", , First + 1) > Retire,
		"and again when it ends")
	Reset := _DriverFuncBody("KLWV_OnWebMessage")
	Assert(Reset != "", "KLWV_OnWebMessage must be found")
	Assert(InStr(Reset, 'KLR_StudioSnapshotRetire(entry["metrics_dir"])') > InStr(Reset, 'KLR_CacheRetire(entry["metrics_dir"])'),
		"the dashboard's cache reset retires the saved read with the reader image")
}
Test("Keystats maintenance: a purge and a cache reset retire the saved Studio read (studio-saved-read-purge)",
	_KLRSource_StudioPurgeRetiresSavedRead)

; The Studio stamp changes when a keystats file grows and stays put otherwise.
_KLRSource_StudioStampFollowsTheStore() {
	Dir := A_Temp . "\ergopti_studio_stamp_" . A_TickCount
	DirCreate(Dir . "\device")
	try {
		AssertEqual("", KLR_StudioStoreStamp(Dir), "an empty folder has no stamp")
		FileAppend("a", Dir . "\device\data.sql", "UTF-8-RAW")
		First := KLR_StudioStoreStamp(Dir)
		Assert(First != "", "a folder with a journal has a stamp")
		AssertEqual(First, KLR_StudioStoreStamp(Dir), "an unchanged folder keeps its stamp")
		; The cache folder holds derived projections only: the worker's reader
		; image and the saved Studio read must not make the read look stale.
		DirCreate(Dir . "\cache")
		FileAppend("image", Dir . "\cache\reader.sqlite", "UTF-8-RAW")
		AssertTrue(KLR_StudioSnapshotWrite(Dir, First, '{"schema":2,"source":"keystats"}'))
		AssertEqual(First, KLR_StudioStoreStamp(Dir), "the cache folder is not part of the stamp")
		; Loop Files normalizes a full path (8.3 names such as a CI runner's
		; RUNNER~1, separators): the cache stays out however the folder is spelled.
		Spelled := StrReplace(Dir, "\", "/")
		AssertEqual(KLR_StudioStoreStamp(Spelled), KLR_StudioStoreStamp(Spelled . "/"),
			"the stamp does not depend on a trailing separator")
		Bare := KLR_StudioStoreStamp(Spelled)
		FileAppend("more", Dir . "\cache\reader.sqlite", "UTF-8-RAW")
		AssertEqual(Bare, KLR_StudioStoreStamp(Spelled),
			"the cache folder is not part of the stamp of a folder spelled otherwise")
		FileAppend("b", Dir . "\device\data.sql", "UTF-8-RAW")
		Assert(KLR_StudioStoreStamp(Dir) != First, "a grown journal changes the stamp")
	} finally {
		DirDelete(Dir, true)
	}
}
Test("Keystats reader: the Ergopti Studio stamp follows the keystats files (studio-keystats-bridge)",
	_KLRSource_StudioStampFollowsTheStore)

; The Studio window opens its analysis panels' « i » links in the system
; browser, and only an https URL.
_KLRSource_StudioOpensHttpsLinks() {
	Opened := []
	Deps := Map("open_url", (Url) => (Opened.Push(Url), true))
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "open_link", "url", "https://ergopti.fr/studio"), Deps))
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "open_link", "url", "http://example.org"), Deps))
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "open_link", "url", "https://a b"), Deps))
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "open_link"), Deps))
	AssertEqual(1, Opened.Length, "only the https link is opened")
	AssertEqual("https://ergopti.fr/studio", Opened[1])
}
Test("Layout editor window: Ergopti Studio opens only https links (studio-open-link)",
	_KLRSource_StudioOpensHttpsLinks)

; The Studio reads keys of every family it draws (the analysis panels'
; layout_analysis.*, the optimizer's layout_optimizer.*, the key names'
; layer_editor.key.*, the action labels) from the strings the Windows host
; sends with sourceData, so the host sends the whole catalogue, as macOS and
; Linux seed it: a prefix filter showed layer_editor.key.shift for Shift.
_KLRSource_StudioSendsAnalysisStrings() {
	global _I18nCache, _I18nCacheEn
	_I18nEnsureLoaded()
	AssertFalse(_I18nCache.Has("studio_probe.family"), "the probe key is the test's own")
	_I18nCache["studio_probe.family"] := "Probe"
	try {
		Strings := LayoutManager_EditorStrings()
		AssertEqual("Probe", Strings.Get("studio_probe.family", ""), "a key of any family reaches the Studio page")
		AssertEqual(t("layer_editor.key.shift"), Strings.Get("layer_editor.key.shift", ""),
			"the key names reach the Studio page, translated")
		Assert(Strings.Get("layer_editor.key.shift", "") != "", "the Shift key name is not empty")
		for Cache in [_I18nCache, _I18nCacheEn]
			for Key in Cache
				Assert(Strings.Has(Key), "every catalogue key is sent: " . Key)
	} finally {
		_I18nCache.Delete("studio_probe.family")
	}
}
Test("Layout editor window: the Studio page receives the whole catalogue (studio-analysis-strings)",
	_KLRSource_StudioSendsAnalysisStrings)

; The Studio window answers the Comparer's store with the page's request numbers.
_KLRSource_StudioLayoutMessages() {
	Files := Map()
	Pushed := []
	Deps := Map("config_dir", "C:\cfg\",
		"studio_ports", Map("exists", (Path) => Files.Has(Path),
			"read", (Path, MaxBytes) => Files.Has(Path) ? Files[Path] : false,
			"write", (Path, Text) => (Files[Path] := Text, true)),
		"push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_layout_save", "request", 3,
		"id", "user_a", "text", '{"id":"user_a"}'), Deps))
	AssertContains(Pushed[1], 'studioLayoutResult {')
	AssertContains(Pushed[1], '"request":3')
	AssertContains(Pushed[1], '"ok":true')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_layouts", "request", 4), Deps))
	AssertContains(Pushed[2], 'studioLayouts {')
	AssertContains(Pushed[2], '"layouts":["{\"id\":\"user_a\"}"]')
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "studio_layouts"), Deps), "a request number is required")
}
Test("Layout editor window: Ergopti Studio keeps the Comparer's personal layouts (studio-layout-store)",
	_KLRSource_StudioLayoutMessages)

; The Studio window runs the chosen corpus's generated tables, then answers.
_KLRSource_StudioCorpusMessages() {
	Script := 'var LAYOUT_ANALYSIS_CORPORA = {};'
	Files := Map("C:\shared\ui\layout_analysis\_generated\corpus_fr_swann.js", Script)
	Events := []
	Deps := Map("shared_dir", "C:\shared",
		"studio_ports", Map("exists", (Path) => Files.Has(Path),
			"read", (Path, MaxBytes) => Files.Has(Path) ? Files[Path] : false),
		"run_script", (Text, OnResult) => (Events.Push("run " . Text), OnResult.Call(true, "true")),
		"push", (Name, Payload) => (Events.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus", "request", 5, "id", "fr_swann"), Deps))
	AssertEqual(2, Events.Length)
	AssertEqual("run " . Script . "`n;true", Events[1], "the tables run as shipped, then their last value, before the answer")
	AssertContains(Events[2], 'studioCorpus {')
	AssertContains(Events[2], '"request":5')
	AssertContains(Events[2], '"ok":true')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus", "request", 6, "id", "../x"), Deps))
	AssertEqual(3, Events.Length, "a refused id runs nothing")
	AssertContains(Events[3], '"ok":false')
	AssertContains(Events[3], '"code":"studio_corpus_unavailable"')
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus", "id", "fr_swann"), Deps),
		"a request number is required")
}
Test("Layout editor window: Ergopti Studio runs a built-in corpus's tables on request (studio-corpus-tables)",
	_KLRSource_StudioCorpusMessages)

; Windows answered « corpus loaded » whatever the page did with the tables: the
; host queued them and returned nothing (STU-02). The answer now follows what
; WebView2 reports: the tables' last value, null when they threw, or a failure.
_KLRSource_StudioCorpusFailure(Outcome) {
	Script := 'throw new Error("tables")'
	Files := Map("C:\shared\ui\layout_analysis\_generated\corpus_fr_swann.js", Script)
	Pushed := []
	Deps := Map("shared_dir", "C:\shared",
		"studio_ports", Map("exists", (Path) => Files.Has(Path),
			"read", (Path, MaxBytes) => Files.Has(Path) ? Files[Path] : false),
		"run_script", (Text, OnResult) => OnResult.Call(Outcome[1], Outcome[2]),
		"push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus", "request", 7, "id", "fr_swann"), Deps))
	AssertEqual(1, Pushed.Length, "one answer")
	AssertContains(Pushed[1], 'studioCorpus {')
	AssertContains(Pushed[1], '"request":7')
	AssertContains(Pushed[1], '"ok":false')
	AssertContains(Pushed[1], '"code":"studio_corpus_unavailable"')
}
Test("Layout editor window: a corpus script that threw is answered as a failure (stu-02)",
	_KLRSource_StudioCorpusFailure.Bind([true, "null"]))
Test("Layout editor window: a corpus script the WebView refused is answered as a failure (stu-02)",
	_KLRSource_StudioCorpusFailure.Bind([false, ""]))

; The Studio window keeps the Comparer's fingering profile with the page's request numbers.
_KLRSource_StudioProfileMessages() {
	Files := Map()
	Pushed := []
	Deps := Map("config_dir", "C:\cfg\",
		"studio_ports", Map("exists", (Path) => Files.Has(Path),
			"read", (Path, MaxBytes) => Files.Has(Path) ? Files[Path] : false,
			"write", (Path, Text) => (Files[Path] := Text, true)),
		"push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_profile_save", "request", 2,
		"text", '{"id":"mine"}'), Deps))
	AssertContains(Pushed[1], 'studioProfileResult {')
	AssertContains(Pushed[1], '"ok":true')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_profile_load", "request", 3), Deps))
	AssertContains(Pushed[2], 'studioProfile {')
	AssertContains(Pushed[2], '"profile":"{\"id\":\"mine\"}"')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_profile_save", "request", 4, "reset", true), Deps))
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_profile_load", "request", 5), Deps))
	AssertFalse(InStr(Pushed[4], '"profile"'), "reset restores the defaults")
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "studio_profile_load"), Deps), "a request number is required")
}
Test("Layout editor window: Ergopti Studio keeps the Comparer's fingering profile (studio-fingering-profile)",
	_KLRSource_StudioProfileMessages)

; The Studio window answers « Typed with the Ergopti+ shortcuts » with the
; user's hotstrings, from the reader, for checked catalogue ids only.
_KLRSource_StudioHotstringsMessages() {
	Pushed := []
	Asked := []
	Reader(Sections) {
		Asked.Push(Sections)
		if Sections.Length && Sections[1] == "broken.file"
			throw Error("no file")
		Entry := _LayEdWin_StudioEntry("gm★", "gmail", true, false, false, false, false, 50)
		return Map("sections", ["magic_key.base"], "personal", [Entry], "terminators", [],
			"cascade_max_arrows", 3)
	}
	Deps := Map("read_hotstrings", Reader,
		"push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	AssertTrue(LAYOUT_EDITOR_WINDOW_ACTIONS.Has("studio_hotstrings"), "the page's action is allowlisted")
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_hotstrings", "request", 2,
		"sections", ["magic_key.base", "rolls.hashtag_quote"]), Deps))
	AssertEqual(1, Asked.Length)
	AssertContains(Pushed[1], 'studioHotstrings {')
	AssertContains(Pushed[1], '"ok":true')
	AssertContains(Pushed[1], '"sections":["magic_key.base"]')
	AssertContains(Pushed[1], '"is_word":true')
	AssertContains(Pushed[1], '"priority":50')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_hotstrings", "request", 3,
		"sections", ["broken.file"]), Deps))
	AssertContains(Pushed[2], '"code":"hotstrings_unreadable"')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_hotstrings", "request", 4,
		"sections", ["Magic Key"]), Deps))
	AssertContains(Pushed[3], '"code":"hotstrings_request_invalid"')
	AssertEqual(2, Asked.Length, "a malformed id never reaches the reader")
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "studio_hotstrings", "sections", []), Deps),
		"a request number is required")
}
Test("Layout editor window: Ergopti Studio reads the user's hotstrings (studio-host-hotstrings)",
	_KLRSource_StudioHotstringsMessages)

; A section counts only when Features enables it, gates applied.
_KLRSource_StudioHotstringsGate() {
	global Features
	Saved := IsSet(Features) ? Features : 0
	try {
		Features := Map("hotstrings", Map("magic_key", Map("base", Map("enabled", true),
			"other", Map("enabled", false))))
		AssertTrue(_LayEdWin_FeatureEnabled("magic_key", "base"))
		AssertFalse(_LayEdWin_FeatureEnabled("magic_key", "other"))
		AssertFalse(_LayEdWin_FeatureEnabled("magic_key", "absent"))
		AssertFalse(_LayEdWin_FeatureEnabled("rolls", "base"))
	} finally {
		Features := Saved
	}
}
Test("Layout editor window: a Studio section counts only when Features enables it (studio-host-hotstrings)",
	_KLRSource_StudioHotstringsGate)

; A main personal-file entry written with `template = false` types fixed text,
; as on macOS and Linux; the flag's value decides, not its presence (stu-01).
_KLRSource_StudioHotstringsLiteralEntry() {
	Base := () => Map("trigger", "adr", "output", "1 rue", "is_word", true)
	AssertTrue(_LayEdWin_StudioLiteralEntry(Base()), "an ordinary entry is typed")
	Plain := Base()
	Plain["template"] := false
	AssertTrue(_LayEdWin_StudioLiteralEntry(Plain), "a template = false entry is typed")
	Template := Base()
	Template["template"] := true
	AssertFalse(_LayEdWin_StudioLiteralEntry(Template), "a template entry types no fixed text")
	Action := Base()
	Action["action"] := "open_url"
	AssertFalse(_LayEdWin_StudioLiteralEntry(Action), "an action entry types no fixed text")
	Private := Base()
	Private["is_private"] := true
	AssertFalse(_LayEdWin_StudioLiteralEntry(Private), "a private entry is left out")
	Empty := Base()
	Empty["trigger"] := ""
	AssertFalse(_LayEdWin_StudioLiteralEntry(Empty), "an empty trigger is left out")
}
Test("Layout editor window: a template = false personal entry reaches the Studio (stu-01)",
	_KLRSource_StudioHotstringsLiteralEntry)

; An adopted personal file's short « trigger = "output" » entries reach the
; Studio as the loader registers them, in file order with the inline ones.
_KLRSource_StudioHotstringsShortEntries() {
	Owner := { parsedContent: '[_meta]`npriority = 60`n`n[[Mail]]`n"gm" = "gmail"  # short`n'
		. '"adr" = { output = "1 rue", is_word = true, auto_expand = true, is_case_sensitive = false, '
		. 'final_result = false }`nsig = "Signature"`n`n[[other]]`n"zz" = "never"`n' }
	Rows := _LayEdWin_PersonalFileRows(Owner, "mail")
	AssertEqual(3, Rows.Length, "the short entries are read with the inline one")
	AssertTrue(Rows[1].Short)
	AssertEqual("gm", Rows[1].Match[1])
	AssertEqual("gmail", Rows[1].Match[3])
	AssertFalse(Rows[2].Short)
	AssertEqual("adr", Rows[2].Match[1])
	AssertTrue(Rows[3].Short)
	AssertEqual("sig", Rows[3].Match[2], "a bare key is a trigger too")
	AssertEqual(1, _LayEdWin_PersonalFileRows(Owner, "other").Length)
	Body := _DriverFuncBody("LayoutEditorWindow_ReadHotstrings")
	AssertTrue(Body != "", "LayoutEditorWindow_ReadHotstrings is found")
	AssertContains(Body, "_LayEdWin_PersonalFileRows(Owner, Section)", "the Studio reads the adopted files' rows")
}
Test("Layout editor window: the Studio reads an adopted file's short hotstrings (studio-host-hotstrings)",
	_KLRSource_StudioHotstringsShortEntries)

; The Studio window answers a built-in corpus text with its bytes as base64,
; and refuses a malformed request before any read.
_KLRSource_StudioCorpusTextMessages() {
	Pushed := []
	Asked := []
	Reader(Settings, Text, OnDone) {
		Asked.Push(Text)
		if Text["refresh"]
			return OnDone.Call(false, Settings["failure"], "HTTP 404")
		OnDone.Call(true, "TG9uZ3RlbXBz")
	}
	Deps := Map("read_corpus_text", Reader,
		"push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	Sha := Format("{:064}", 0)
	AssertTrue(LAYOUT_EDITOR_WINDOW_ACTIONS.Has("studio_corpus_text"), "the page's action is allowlisted")
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus_text", "request", 2,
		"path", "corpus/original/fr/swann.txt", "sha256", Sha, "bytes", 9, "refresh", false), Deps))
	AssertEqual(1, Asked.Length)
	AssertEqual("txt", Asked[1]["ext"])
	AssertEqual('studioCorpusText {"data":"TG9uZ3RlbXBz","ok":true,"request":2}', Pushed[1])
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus_text", "request", 3,
		"path", "corpus/original/fr/swann.txt", "sha256", Sha, "bytes", 9, "refresh", true), Deps))
	AssertContains(Pushed[2], '"code":"corpus_text_unavailable"')
	AssertContains(Pushed[2], '"detail":"HTTP 404"')
	for Bad in [Map("path", "corpus/../config.toml"), Map("path", "corpus/original/fr/swann.exe"),
			Map("path", "corpus//swann.txt"), Map("sha256", "AB" . SubStr(Sha, 3)), Map("sha256", "abc"),
			Map("bytes", 0), Map("bytes", 16777217), Map("refresh", "yes")] {
		Payload := Map("action", "studio_corpus_text", "request", 4, "path", "corpus/original/fr/swann.txt",
			"sha256", Sha, "bytes", 9, "refresh", false)
		for Key, Value in Bad
			Payload[Key] := Value
		AssertTrue(LayoutEditorWindow_HandleMessage(Payload, Deps))
		AssertContains(Pushed[Pushed.Length], '"code":"corpus_text_unavailable"')
	}
	AssertEqual(2, Asked.Length, "a malformed request never reaches the reader")
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "studio_corpus_text", "path", "corpus/a.txt"), Deps),
		"a request number is required")
}
Test("Layout editor window: Ergopti Studio reads a built-in corpus text (studio-corpus-text)",
	_KLRSource_StudioCorpusTextMessages)

; The download goes to a temporary file, is checked for its size and renamed
; into the cache folder under its SHA-256; a cached text is read without one.
_KLRSource_StudioCorpusTextCache() {
	Dir := A_Temp . "\ergopti_studio_corpus_" . A_TickCount
	DirCreate(Dir)
	Served := Map("body", "Longtemps", "status", 200)
	Requests := []
	Request(Url, Partial, Headers, TimeoutMs, MaxBytes, Transport, OnSettled) {
		Requests.Push(Map("url", Url, "partial", Partial, "max_bytes", MaxBytes))
		if Served["status"] != 200
			return OnSettled.Call(Served["status"], "", "", 0)
		FileAppend(Served["body"], Partial, "UTF-8-RAW")
		Owner := { Path: Partial }
		Owner.DefineProp("Publish", { Call: (This, Destination) => (FileMove(This.Path, Destination, 1), true) })
		OnSettled.Call(200, "", "", Owner)
	}
	Ports := Map("cache_dir", () => Dir . "\", "url", (Folder, Path) => "https://site.test/" . Folder . "/" . Path,
		"request", Request)
	Settings := LayoutEditorWindow_CorpusTextSettings()
	Sha := Format("{:064}", 0)
	Text := Map("path", "corpus/original/fr/swann.txt", "sha256", Sha, "bytes", 9, "ext", "txt", "refresh", false)
	Answers := []
	OnDone(Args*) => Answers.Push(Args)
	File := Dir . "\" . Settings["cache_folder"] . "\" . Sha . ".txt"
	try {
		LayoutEditorWindow_ReadCorpusText(Settings, Text, OnDone, Ports)
		AssertEqual(1, Requests.Length)
		AssertEqual("https://site.test/" . RepoPaths.Ids["corpus"] . "/original/fr/swann.txt", Requests[1]["url"])
		AssertEqual(File . ".download", Requests[1]["partial"])
		AssertEqual(9, Requests[1]["max_bytes"], "the download stops past the size the page asked for")
		AssertTrue(Answers[1][1], "the downloaded text is answered")
		AssertEqual("TG9uZ3RlbXBz", Answers[1][2])
		AssertEqual(9, FileGetSize(File), "the text is kept under its SHA-256")
		AssertFalse(FileExist(File . ".download"), "the temporary file is renamed")
		LayoutEditorWindow_ReadCorpusText(Settings, Text, OnDone, Ports)
		AssertEqual(1, Requests.Length, "a cached text of the right size is read without a download")
		AssertEqual("TG9uZ3RlbXBz", Answers[2][2])
		Text["refresh"] := true
		LayoutEditorWindow_ReadCorpusText(Settings, Text, OnDone, Ports)
		AssertEqual(2, Requests.Length, "refresh downloads again")
		Text["refresh"] := false
		Served["body"] := "Longtemps, je me suis couché"
		FileDelete(File)
		LayoutEditorWindow_ReadCorpusText(Settings, Text, OnDone, Ports)
		AssertFalse(Answers[4][1], "a text of the wrong size is refused")
		AssertEqual("corpus_text_unavailable", Answers[4][2])
		AssertContains(Answers[4][3], "bytes instead of 9")
		Served["status"] := 404
		LayoutEditorWindow_ReadCorpusText(Settings, Text, OnDone, Ports)
		AssertFalse(Answers[5][1])
		AssertContains(Answers[5][3], "HTTP 404")
		AssertFalse(FileExist(File), "a refused download keeps no text")
	} finally {
		DirDelete(Dir, true)
	}
}
Test("Layout editor window: a built-in corpus text is downloaded once into the cache folder (studio-corpus-text)",
	_KLRSource_StudioCorpusTextCache)

; One unanswered corpus text download: told to the page once, logged at Level.
_KLRSource_CorpusTextOfflineCase(Dir, Name, Level, Owner) {
	Answers := [], Captured := []
	Ports := Map("cache_dir", () => Dir . "\", "url", (Folder, Path) => "https://site.test/" . Path,
		"request", (Url, Partial, Headers, TimeoutMs, MaxBytes, Transport, OnSettled) =>
			OnSettled.Call(0, "", Name, Owner))
	LoggerSetTestSink((Line) => Captured.Push(Line))
	try LayoutEditorWindow_ReadCorpusText(LayoutEditorWindow_CorpusTextSettings(), Map("path",
		"corpus/original/fr/swann.txt", "sha256", Format("{:064}", 0), "bytes", 9, "ext", "txt", "refresh", false),
		(Args*) => Answers.Push(Args), Ports)
	finally LoggerClearTestSink()
	AssertEqual(1, Answers.Length, Name)
	AssertEqual("corpus_text_unavailable", Answers[1][2], Name . ": the page still explains the missing text")
	Found := false
	for Line in Captured
		if InStr(Line, "was not downloaded", true) {
			Found := true
			AssertTrue(InStr(Line, Level, true) > 0, Name . " is logged at " . Level . ": " . Line)
		}
	AssertTrue(Found, Name . ": the outcome is logged")
}

; Maintainer report 2026-12-18: an offline PC wrote an ERROR for a corpus text.
_KLRSource_StudioCorpusTextOffline(*) {
	global _LOGGER_REPEAT_ENABLED
	Dir := A_Temp . "\ergopti_studio_corpus_offline_" . A_TickCount
	PreviousRepeat := _LOGGER_REPEAT_ENABLED
	_LOGGER_REPEAT_ENABLED := false
	try {
		for Row in [Map("name", "offline", "level", "[INFO]", "fields", Map("backend", "curl", "stage", "connect",
					"failure_provenance", "verified", "curl_exit", 6)),
				Map("name", "certificate", "level", "[ERROR]", "fields", Map("backend", "winhttp", "stage", "tls",
					"failure_provenance", "verified", "tls_verification", "enforced", "tls_status", "hostname_mismatch")),
				Map("name", "no_receipt", "level", "[ERROR]", "fields", 0)] {
			Owner := 0
			if Row["fields"] is Map {
				Req := CurlAsyncRequest()
				Req.ManagedTransport := true
				Req.NativeReceipt := Row["fields"]
				Owner := {UnansweredRequest: Req}
			}
			_KLRSource_CorpusTextOfflineCase(Dir, Row["name"], Row["level"], Owner)
		}
	} finally {
		_LOGGER_REPEAT_ENABLED := PreviousRepeat
		if DirExist(Dir)
			DirDelete(Dir, true)
	}
}
Test("Layout editor window: a corpus text proven offline is logged at INFO, any other failure is an error (offline-corpus-text)",
	(*) => _MNW_Scope(_KLRSource_StudioCorpusTextOffline))

; The Studio window keeps the editor's workspace (its tabs) with the page's request numbers.
_KLRSource_StudioWorkspaceMessages() {
	Files := Map()
	Pushed := []
	Deps := Map("config_dir", "C:\cfg\",
		"studio_ports", Map("exists", (Path) => Files.Has(Path),
			"read", (Path, MaxBytes) => Files.Has(Path) ? Files[Path] : false,
			"write", (Path, Text) => (Files[Path] := Text, true)),
		"push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_workspace_load", "request", 2), Deps))
	AssertContains(Pushed[1], 'studioWorkspace {')
	AssertFalse(InStr(Pushed[1], '"workspace"'), "nothing saved yet is an empty workspace")
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_workspace_save", "request", 3,
		"text", '{"tabs":[]}'), Deps))
	AssertContains(Pushed[2], 'studioWorkspaceResult {')
	AssertContains(Pushed[2], '"ok":true')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_workspace_load", "request", 4), Deps))
	AssertContains(Pushed[3], '"workspace":"{\"tabs\":[]}"')
	AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "studio_workspace_save", "request", 5,
		"reset", true), Deps))
	AssertContains(Pushed[4], '"code":"studio_invalid_layout"', "the page never clears the workspace")
	AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "studio_workspace_load"), Deps), "a request number is required")
}
Test("Layout editor window: Ergopti Studio keeps the editor's tabs (studio-editor-workspace)",
	_KLRSource_StudioWorkspaceMessages)

; The export step host's ports, with every effect recorded: the staged input,
; the spawned command, the timer and the pushed answers.
_KLRSource_LuaExportDeps(VendorDir, Log) {
	Log["pushed"] := [], Log["inputs"] := Map(), Log["removed"] := [], Log["spawned"] := 0, Log["timer"] := 0
	Log["terminated"] := false, Log["start_ok"] := true
	WriteInput(Text) {
		Path := VendorDir . "\input_" . (Log["inputs"].Count + 1) . ".json"
		Log["inputs"][Path] := Text
		return Path
	}
	Spawn(Exe, Args, OnDone) {
		Log["spawned"] := Map("exe", Exe, "args", Args, "done", OnDone)
		Handle := {}
		Handle.start := (*) => Log["start_ok"]
		Handle.terminate := (*) => (Log["terminated"] := true)
		return Handle
	}
	return Map(
		"push", (Name, Payload) => (Log["pushed"].Push(Name . " " . _LayMgrWeb_Json(Payload)), true),
		"vendor_dir", VendorDir,
		"shared_dir", "C:\shared",
		"export_settings", () => Map("timeout_ms", 30000, "failure", "target_export_refused"),
		"write_input", WriteInput,
		"remove_input", (Path) => Log["removed"].Push(Path),
		"spawn", Spawn,
		"after", (Ms, Fn) => (Log["timer"] := Map("ms", Ms, "fn", Fn)))
}

; Writes a stand-in host executable and the identity naming its digest.
_KLRSource_LuaExportVendor(Dir, Digest := "") {
	FileAppend("MZ stand-in host", Dir . "\lua_host.exe", "UTF-8-RAW")
	if (Digest == "")
		Digest := CryptoSha256Bytes(FSReadBytesStrict(Dir . "\lua_host.exe"))
	FileAppend('{"schema_version":1,"exe_sha256":"' . Digest . '"}', Dir . "\lua_host.json", "UTF-8-RAW")
}

; Without its identity, or with an executable that does not match it, the
; host is not offered and refuses lua_export without running anything.
_KLRSource_LuaExportRefused() {
	Dir := A_Temp . "\ergopti_lua_export_test_" . A_TickCount
	DirCreate(Dir)
	try {
		Log := Map()
		Deps := _KLRSource_LuaExportDeps(Dir, Log)
		Message := Map("action", "lua_export", "request", 1, "step", "xkb", "input", "{}")
		AssertFalse(LayoutEditorWindow_LuaExportHost(Dir) is Map, "no identity: no host")
		AssertFalse(LayoutEditorWindow_HandleMessage(Message, Deps), "no identity: lua_export is refused")
		_KLRSource_LuaExportVendor(Dir, Format("{:064}", 0))
		AssertContains(LayoutEditorWindow_LuaExportHost(Dir), "does not match its identity")
		AssertFalse(LayoutEditorWindow_HandleMessage(Message, Deps), "a mismatched executable is refused")
		AssertEqual(0, Log["pushed"].Length, "nothing is pushed for a refused export step")
		AssertEqual(0, Log["spawned"], "nothing is run for a refused export step")
		AssertFalse(LayoutEditorWindow_HandleMessage(Map("action", "lua_export", "step", "xkb", "input", "{}"), Deps),
			"a request number is required")
	} finally {
		DirDelete(Dir, true)
	}
}
Test("Layout editor window: without a matching export step host, lua_export is refused (lua-export-host)",
	_KLRSource_LuaExportRefused)

; A matching host runs the step on a staged input and answers luaExportResult:
; its output, its refusal line, a timeout, or a host that does not start.
_KLRSource_LuaExportRuns() {
	Dir := A_Temp . "\ergopti_lua_export_run_" . A_TickCount
	DirCreate(Dir)
	try {
		_KLRSource_LuaExportVendor(Dir)
		AssertTrue(LayoutEditorWindow_LuaExportHost(Dir) is Map, "a matching executable is offered")
		Log := Map()
		Deps := _KLRSource_LuaExportDeps(Dir, Log)
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "lua_export", "request", 7, "step", "xkb",
			"input", '{"a":1}'), Deps))
		Spawned := Log["spawned"]
		AssertEqual(Dir . "\lua_host.exe", Spawned["exe"])
		AssertEqual("export", Spawned["args"][1], "the host is told its use")
		AssertEqual("C:\shared", Spawned["args"][2])
		AssertEqual("xkb", Spawned["args"][3])
		AssertEqual('{"a":1}', Log["inputs"][Spawned["args"][4]], "the input is staged as given")
		AssertEqual(30000, Log["timer"]["ms"], "the step is bounded by the defaults' timeout")
		Spawned["done"].Call(0, '{"symbols":"x"}', "")
		AssertEqual(1, Log["pushed"].Length)
		AssertContains(Log["pushed"][1], 'luaExportResult {')
		AssertContains(Log["pushed"][1], '"ok":true')
		AssertContains(Log["pushed"][1], '"request":7')
		AssertContains(Log["pushed"][1], '"output":"{\"symbols\":\"x\"}"')
		AssertEqual(Spawned["args"][4], Log["removed"][1], "the staged input is removed")
		Log["timer"]["fn"].Call()
		AssertEqual(1, Log["pushed"].Length, "a step that ended answers once")

		; The host's refusal line names its code and detail.
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "lua_export", "request", 8, "step", "read",
			"input", "[1]"), Deps))
		Log["spawned"]["done"].Call(1, "target_export_refused`tthe export step's input is not a JSON object`n", "")
		AssertContains(Log["pushed"][2], '"ok":false')
		AssertContains(Log["pushed"][2], '"code":"target_export_refused"')
		AssertContains(Log["pushed"][2], "is not a JSON object")

		; A step past its timeout is stopped and refused once.
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "lua_export", "request", 9, "step", "xkb",
			"input", "{}"), Deps))
		Log["timer"]["fn"].Call()
		AssertTrue(Log["terminated"], "the late host is stopped")
		AssertContains(Log["pushed"][3], '"code":"target_export_refused"')
		AssertContains(Log["pushed"][3], "did not end in time")
		Log["spawned"]["done"].Call(0, "{}", "")
		AssertEqual(3, Log["pushed"].Length, "a stopped step answers once")

		; SNU-07: the host's own failure reaches the page as the export code the
		; macOS and Linux hosts answer (layout_editor.error.target_export_refused),
		; never as lua_export_host, which no locale names.
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "lua_export", "request", 11, "step", "xkb",
			"input", "{}"), Deps))
		Log["spawned"]["done"].Call(3, "lua_export_host`tmodule layouts.engine.composer.export_step cannot be opened`n", "")
		AssertContains(Log["pushed"][4], '"code":"target_export_refused"', "the page receives the shared export code")
		AssertFalse(InStr(Log["pushed"][4], "lua_export_host"), "the host's own code stays out of the page")
		AssertContains(Log["pushed"][4], "cannot be opened", "the detail keeps the host's cause")

		; A host that does not start is refused at once, its input removed.
		Log["start_ok"] := false
		Removed := Log["removed"].Length
		AssertTrue(LayoutEditorWindow_HandleMessage(Map("action", "lua_export", "request", 10, "step", "xkb",
			"input", "{}"), Deps))
		AssertContains(Log["pushed"][5], "could not be started")
		AssertEqual(Removed + 1, Log["removed"].Length)
	} finally {
		DirDelete(Dir, true)
	}
}
Test("Layout editor window: a matching export step host runs lua_export, bounded (lua-export-run)",
	_KLRSource_LuaExportRuns)
