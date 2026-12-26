; tests/unit/metrics/engine/walker/test_walker_sql.ahk

; ==============================================================================
; MODULE: Walker Flush and Context Tests
; DESCRIPTION:
; What a flushed batch leaves in the store, read back from a real database, and
; which saved walking context the next start accepts.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk





; ============================
; ============================
; ======= 1/ The flush =======
; ============================
; ============================

; Every row of a stored table, in primary-key order.
_WTQ_Stored(Db, Table) {
	Text := ""
	for Row in SQLite_Query(Db, "SELECT * FROM " . Table . " ORDER BY 1,2,3,4;")
		Text .= (A_Index > 1 ? "`n" : "") . _WKB_Text(Row)
	return Text
}

_WTQ_WithStore(Body) {
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		Body.Call(Db)
	} finally SQLite_Close(Db)
}
_WTQ_Case(Body) => _WKB_Run.Bind(_WTQ_WithStore.Bind(Body))

; A batch row of the fixture's app day; every counter has a value of its own.
_WTQ_Put(Table, Key, Fields*) {
	KLW.batch[Table][Key] := Map("date", "2026-03-04", "app", "it's.exe", Fields*)
}

_WTQ_Flush(Db, Trim := true) {
	Sql := KLW_BuildBatchSql("pc", Trim)
	AssertTrue(SQLite_Exec(Db, Sql), "the store takes the flushed text")
	return Sql
}

_WTQ_Day := "app:it's.exe "
_WTQ_Id := "date:2026-03-04 device_id:pc"

_WTQ_DayRows(Db) {
	_WTQ_Put("app_day", 1, "chars", 1, "pauses", 2, "time_ms", 3, "think_time_ms", 4, "hs_chars", 5, "hs_triggers", 6,
		"hs_input_chars", 7, "llm_chars", 8, "llm_triggers", 9, "llm_input_chars", 10, "category", "dev")
	KLW.batch["app_day"][2] := Map("date", "2026-03-04", "app", "z.exe", "category", "")
	KLW.batch["app_day"][3] := Map("date", "2026-03-05", "app", "z.exe")
	_WTQ_Put("app_buckets", 1, "bucket_ms", 1000, "time_sum", 1, "credited", 2, "hs_in_t", 3, "hs_in_c", 4, "llm_in_t", 5, "llm_in_c", 6)
	_WTQ_Flush(Db)
	AssertEqual("{app:it's.exe app_time_ms:0 category:dev chars:0 " . _WTQ_Id . " hs_chars:0 hs_input_chars:0 hs_suggested:0"
		. " hs_triggers:0 llm_chars:8 llm_input_chars:10 llm_suggested:0 llm_triggers:9 pauses:0 think_time_ms:0 time_ms:3}",
		StrSplit(_WTQ_Stored(Db, "agg_app_day"), "`n")[1], "what the reader counts from the events is not counted here")
	AssertEqual("0 0", SQLite_Query(Db, "SELECT COUNT(category)||' '||SUM(time_ms+llm_chars+llm_triggers+llm_input_chars) AS v"
		. " FROM agg_app_day WHERE app='z.exe';")[1]["v"], "an unknown category stays unknown")
	AssertEqual("{app:it's.exe bucket_ms:1000 credited:2 " . _WTQ_Id . " hs_input_credited:4 hs_input_time_sum:3 llm_input_credited:6"
		. " llm_input_time_sum:5 time_sum:1}", _WTQ_Stored(Db, "agg_app_day_buckets"))
	AssertEqual("0 0", KLW.batch["app_day"].Count . " " . KLW.batch["app_buckets"].Count, "a flushed batch is empty")
	AssertEqual("", KLW_BuildBatchSql("pc"), "and flushes nothing twice")
}
Test("Keystats walker: the flushed day keeps the walker's own counters (walker-flush-day)", _WTQ_Case(_WTQ_DayRows))

_WTQ_TokenRows(Db) {
	for Family, Table in KLW.batch["ngram"]
		Table[1] := Map("date", "2026-03-04", "app", "it's.exe", "token", Family . "'", "c", 1, "td", 2, "cd", 3, "e", 4,
			"esrc", Map("llm", 5))
	Shortcut(Token) => Map("date", "2026-03-04", "app", "it's.exe", "token", Token, "count", 7)
	KLW.batch["sc_ngram"]["ngram_shortcuts"][1] := Shortcut("Ctrl+C")
	KLW.batch["sc_ngram"]["ngram_shortcut_bigrams"][1] := Shortcut("Ctrl+C→Ctrl+V")
	_WTQ_Put("kc_ngram", 1, "keycode", 65, "count", 8)
	_WTQ_Put("sc_kb_ngram", 1, "scancode", 30, "count", 9)
	Names := []
	for Family in KLW.batch["ngram"]
		Names.Push(Family)
	_WTQ_Flush(Db)
	AssertEqual(9, Names.Length)
	for Family in Names
		AssertEqual("{app:it's.exe c:1 cd:3 " . _WTQ_Id . ' e:4 esrc_json:{"llm":5} td:2 token:' . Family . "'}", _WTQ_Stored(Db, Family))
	AssertEqual("{app:it's.exe c:7 " . _WTQ_Id . " token:Ctrl+C}", _WTQ_Stored(Db, "ngram_shortcuts"))
	AssertEqual("{app:it's.exe c:7 " . _WTQ_Id . " token:Ctrl+C→Ctrl+V}", _WTQ_Stored(Db, "ngram_shortcut_bigrams"))
	AssertEqual("{app:it's.exe c:8 " . _WTQ_Id . " keycode:65}", _WTQ_Stored(Db, "ngram_keycodes"))
	AssertEqual("{app:it's.exe c:9 " . _WTQ_Id . " scancode:30}", _WTQ_Stored(Db, "ngram_scancodes"))
}
Test("Keystats walker: every token table takes its own rows (walker-flush-tokens)", _WTQ_Case(_WTQ_TokenRows))

_WTQ_HabitRows(Db) {
	_WTQ_Put("kc_hold", 1, "keycode", 16, "sum_ms", 1, "count", 2, "max_ms", 3, "tap_count", 4, "hold_count", 5)
	_WTQ_Put("hourly", 1, "hour", "09", "c", 9, "e", 1, "em", 2, "es", 3, "e_buckets", Map("1000", 4))
	_WTQ_Put("hourly_min5", 1, "slot", "09:35", "c", 9, "e", 1, "es", 2, "e_buckets", Map("2000", 3))
	_WTQ_Put("layouts", 1, "layout", "fr", "count", 6)
	_WTQ_Put("chars_class", 1, "letter", 1, "digit", 2, "punct", 3, "space", 4, "other", 5, "first_typed_min", "09:35", "last_typed_min", "10:00")
	KLW.batch["chars_class"][2] := Map("date", "2026-03-04", "app", "z.exe", "letter", 0, "digit", 0, "punct", 0, "space", 0, "other", 0)
	_WTQ_Put("errors", 1, "bs_total", 1, "cascade_count", 2, "cascade_max_len", 3, "recovery_sum_ms", 4, "recovery_count", 5)
	_WTQ_Put("ergo", 1, "same_finger_streak_max", 1, "same_hand_streak_max", 2, "auto_repeat_count", 3)
	_WTQ_Put("bursts", 1, "count_total", 1, "max_cpm", 2.5, "max_chars", 3, "length_buckets", Map("5", 4), "inter_count", 5,
		"inter_sum", 6, "inter_sumsq", 7)
	_WTQ_Put("sessions", 1, "count_total", 1, "longest_ms", 2, "longest_chars", 3, "total_active_ms", 4, "durations", [5, 6])
	KLW.batch["system_day"][1] := Map("date", "2026-03-04", "wifi_changes", 9, "space_switches", 1, "audio_muted_ms", 2,
		"locked_ms", 9, "sleep_ms", 9, "awake_ms", 9, "passive_count", 3, "night_wake_count", 4)
	_WTQ_Flush(Db)
	Expected := Map(
		"agg_app_day_kc_hold", "{app:it's.exe count:2 " . _WTQ_Id . " hold_count:5 keycode:16 max_ms:3 sum_ms:1 tap_count:4}",
		"agg_app_day_hourly", "{app:it's.exe c:0 " . _WTQ_Id . ' e:1 e_buckets_json:{"1000":4} em:2 es:3 hour:09}',
		"agg_app_day_hourly_min5", "{app:it's.exe c:0 " . _WTQ_Id . ' e:1 e_buckets_json:{"2000":3} es:2 slot:09:35}',
		"agg_app_day_layouts", "{app:it's.exe count:6 " . _WTQ_Id . " layout:fr}",
		"agg_app_day_chars_class", "{app:it's.exe " . _WTQ_Id . " digit:2 first_typed_min:09:35 last_typed_min:10:00 letter:1 other:5"
			. " punct:3 space:4}`n{app:z.exe " . _WTQ_Id . " digit:0 first_typed_min: last_typed_min: letter:0 other:0 punct:0 space:0}",
		"agg_app_day_errors", "{app:it's.exe bs_total:1 cascade_count:2 cascade_max_len:3 " . _WTQ_Id . " recovery_count:5 recovery_sum_ms:4}",
		"agg_app_day_ergo", "{app:it's.exe auto_repeat_count:3 " . _WTQ_Id . " focus_to_first_key_count:0 focus_to_first_key_sum_ms:0"
			. " same_finger_streak_max:1 same_hand_streak_max:2}",
		"agg_app_day_burst", "{app:it's.exe count_total:1 " . _WTQ_Id . " inter_delay_count:5 inter_delay_sum:6 inter_delay_sumsq:7"
			. ' length_buckets_json:{"5":4} max_chars:3 max_cpm:2.5}',
		"agg_app_day_session", "{app:it's.exe count_total:1 " . _WTQ_Id . " durations_json:[5,6] longest_chars:3 longest_ms:2 total_active_ms:4}",
		"agg_app_day_switches_to", "")
	for Table, Rows in Expected
		AssertEqual(Rows, _WTQ_Stored(Db, Table), "the stored rows of " . Table)
	Day := SQLite_Query(Db, "SELECT * FROM agg_system_day;")
	AssertEqual(1, Day.Length)
	for Column, Value in Map("device_id", "pc", "date", "2026-03-04", "wifi_changes", 0, "space_switches", 1, "audio_muted_ms", 2,
		"locked_ms", 0, "sleep_ms", 0, "awake_ms", 0, "passive_count", 3, "night_wake_count", 4)
		AssertEqual(Value, Day[1][Column], "the machine's day: " . Column)
}
Test("Keystats walker: holds, hours, classes and records reach their columns (walker-flush-habits)", _WTQ_Case(_WTQ_HabitRows))

_WTQ_SessionCap(Db) {
	loop 2 {
		_WTQ_Put("sessions", 1, "count_total", 60, "longest_ms", 2, "longest_chars", 3, "total_active_ms", 4, "durations", [])
		loop 60
			KLW.batch["sessions"][1]["durations"].Push(A_Index)
		_WTQ_Flush(Db)
	}
	Row := SQLite_Query(Db, "SELECT count_total,json_array_length(durations_json) AS n FROM agg_app_day_session;")[1]
	AssertEqual("120 100", Row["count_total"] . " " . Row["n"], "a day keeps a hundred durations")
}
Test("Keystats walker: a day keeps a bounded list of session durations (walker-flush-session-cap)", _WTQ_Case(_WTQ_SessionCap))

_WTQ_Titles(Db) {
	Seed(App, Count) {
		loop Count
			KLW.batch["titles"][App . A_Index] := Map("date", "2026-03-04", "app", App, "title", "t" . A_Index, "c", 5, "ms", A_Index)
	}
	Counts() {
		Text := ""
		for Row in SQLite_Query(Db, "SELECT app,COUNT(*) AS n,MIN(ms) AS low,SUM(c) AS c FROM agg_app_day_titles GROUP BY app ORDER BY app;")
			Text .= _WKB_Text(Row)
		return Text
	}
	Seed("a.exe", 102), Seed("b.exe", 2)
	_WTQ_Flush(Db, false)
	AssertEqual("{app:a.exe c:0 low:1 n:102}{app:b.exe c:0 low:1 n:2}", Counts(), "a private replay keeps every title until its end")
	Seed("a.exe", 1)
	Sql := _WTQ_Flush(Db)
	AssertEqual("{app:a.exe c:0 low:3 n:100}{app:b.exe c:0 low:1 n:2}", Counts(), "a live flush keeps the hundred longest")
	StrReplace(Sql, "DELETE FROM", "", , &Trims)
	AssertEqual(1, Trims, "each app day is trimmed once")
}
Test("Keystats walker: a flush keeps the hundred main titles of an app day (walker-flush-titles)", _WTQ_Case(_WTQ_Titles))

_WTQ_Device() {
	AssertEqual("", KLW_BuildBatchSql(), "an empty batch writes nothing")
	KLW.batch := Map()
	AssertEqual("", KLW_BuildBatchSql(), "a batch never started writes nothing")
	Keystats.device_id := "this-pc"
	for Given, Expected in Map("", "this-pc", "other-pc", "other-pc") {
		KLW_ResetBatch()
		_WTQ_Put("layouts", 1, "layout", "fr", "count", 1)
		_WTQ_Put("layouts", 2, "layout", "us", "count", 1)
		Sql := KLW_BuildBatchSql(Given)
		AssertContains(Sql, "'" . Expected . "'", "the rows belong to the device that typed them")
		AssertEqual("`n", SubStr(Sql, -1), "each statement ends its line")
		StrReplace(Sql, ";`nINSERT INTO", "", , &Joined)
		AssertEqual(1, Joined)
	}
}
Test("Keystats walker: a flush names the device that typed (walker-flush-device)", _WKB_Run.Bind(_WTQ_Device))





; ==============================
; ==============================
; ======= 2/ The context =======
; ==============================
; ==============================

_WTQ_ContextRoundTrip() {
	_WKB_Type(_WKB_Keys("hel"))
	Saved := KL_JsonDecode(KL_JsonEncode(KLW_SerializeCtx()))
	KLW.ctx := Map(), KLW_ResetBatch()
	KLW_RestoreCtx(Saved)
	_WKB_Type(_WKB_Keys("lo "))
	AssertEqual("hello 1/0/0/0", _WKB_Grams("words"), "a word survives a restart")
	Good := Map("a.exe", KLW_GetAppCtx("a.exe"))
	for Refused in ["", Map(), Map("contexts", Good), Map("key_format", 2, "contexts", Good), Map("key_format", 0, "contexts", Good),
		Map("key_format", "1", "contexts", Good), Map("key_format", 1.0, "contexts", Good), Map("key_format", 1),
		Map("key_format", 1, "contexts", "a"), Good] {
		KLW.ctx := Map("old", 1)
		KLW_RestoreCtx(Refused)
		AssertEqual("{}", _WKB_Text(KLW.ctx), "an unknown context starts afresh: " . _WKB_Text(Refused))
	}
	KLW_RestoreCtx(Map("key_format", 1, "contexts", Good))
	AssertTrue(KLW.ctx == Good, "the current format is taken as it is")
}
Test("Keystats walker: a saved context continues the word, an unknown one is dropped (walker-context-restore)",
	_WKB_Run.Bind(_WTQ_ContextRoundTrip))

_WTQ_DayRollover() {
	_WKB_Type(_WKB_Keys("hel"))
	KLW_DayRolloverReset()
	AssertEqual("0 0 0", KLW.ctx.Count . " " . KLW.batch["app_day"].Count . " " . KLW.batch["ngram"]["ngram_chars"].Count,
		"a new day continues nothing of the last one")
}
Test("Keystats walker: a new day starts without context or batch (walker-day-rollover)", _WKB_Run.Bind(_WTQ_DayRollover))
