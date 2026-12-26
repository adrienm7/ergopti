; tests/unit/metrics/engine/walker/test_walker_edges.ahk

; ==============================================================================
; MODULE: Walker Edge Tests
; DESCRIPTION:
; The limits themselves, and the few keystrokes and events where one step more or
; less would count something twice, elsewhere or not at all.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

_WTX_Key(Parts*) => KLW_Key(_WKB_DAY, _WKB_APP, Parts*)





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_WTX_Limits() {
	AssertEqual("events_llm:v1 100", KLWConst.LLM_ACCEPTED_METRICS_SOURCE . " " . KLWConst.TITLE_CAP_PER_APP_DAY, "the marker of an accepted text and the titles kept a day")
	AssertEqual(" 7 0 ", KLW_GetMap(Map("a", 1), "b") . " " . KLW_GetMap(0, "a", 7) . " " . KLW_GetMap(Map("a", 0), "a", 7) . " " . KLW_GetMap("a", "a"))
	for Sample in [[Chr(0x5FF), "letter"], [Chr(0x600), "other"]]
		AssertEqual(Sample[2], KLW_CharClass(Sample[1]))
	Lengths := ""
	for Text in [Chr(0xDC00) . Chr(0xDE00), Chr(0xFFFF) . "a", Chr(0x1F600) . Chr(0x1F600), Chr(0xDBFF) . Chr(0xDBFF)] {
		for Character in KLW_StringToLogicalCharacters(Text)
			Lengths .= StrLen(Character)
		Lengths .= " "
	}
	AssertEqual("11 11 22 11 ", Lengths, "only a whole pair is one character")
}
Test("Walker edges: the limits, the letters and the pairs (walker-edge-helpers)", _WKB_Run.Bind(_WTX_Limits))

Test("Walker edges: no threshold is guessed before the registry is read (walker-edge-unloaded)", ChildCases_Run.Bind("journal\walker_unloaded_body.ahk", 1))

_WTX_FreshRows() {
	KLW_GetErrorRow(_WKB_DAY, _WKB_APP)
	AssertEqual("{app:editor.exe bs_total:0 cascade_count:0 cascade_max_len:0 date:2026-03-04 recovery_count:0 recovery_sum_ms:0}", _WKB_Rows(KLW.batch["errors"]))
	KLW_FinalizeSession(_WKB_DAY, _WKB_APP, Map("char_count", 1, "total_ms", 0))
	AssertEqual("{app:editor.exe count_total:1 date:2026-03-04 durations:[0] longest_chars:1 longest_ms:0 total_active_ms:0}", _WKB_Rows(KLW.batch["sessions"]),
		"one lone key is a session without length")
}
Test("Walker edges: a new row starts from nothing (walker-edge-fresh-rows)", _WKB_Run.Bind(_WTX_FreshRows))





; =======================
; =======================
; ======= 2/ Rows =======
; =======================
; =======================

_WTX_Keys() {
	; Two paths that reach one table must meet on one row.
	_WKB_Type([["a", 10, Map("kc", 65, "sk", 30)], ["", 10, Map("sc", "Ctrl+C")], ["", 10, Map("sc", "Ctrl+V")]], Map("layout", "fr", "title", "Doc"))
	Event := (Key) => KLW_WalkShortcut(Map("app", _WKB_APP, "key", Key, "timestamp", _WKB_DAY . " 10:00:00"))
	Event("Ctrl+C"), Event("Ctrl+V")
	Shortcuts := KLW.batch["sc_ngram"]["ngram_shortcuts"], Pairs := KLW.batch["sc_ngram"]["ngram_shortcut_bigrams"]
	AssertEqual("2 2 2", Shortcuts.Count . " " . Shortcuts[_WTX_Key("Ctrl+C")]["count"] . " " . Shortcuts[_WTX_Key("Ctrl+V")]["count"], "typed or sent alone, one shortcut is one row")
	AssertEqual("2 2 1", Pairs.Count . " " . Pairs[_WTX_Key("Ctrl+C→Ctrl+V")]["count"] . " " . Pairs[_WTX_Key("Ctrl+V→Ctrl+C")]["count"])
	for Table, Part in Map("layouts", "fr", "titles", "Doc", "kc_ngram", 65, "sc_kb_ngram", 30, "app_buckets", 1000)
		AssertTrue(KLW.batch[Table].Has(_WTX_Key(Part)), "a row of " . Table . " is found by its day, app and name")
}
Test("Walker edges: two ways to one row meet on it (walker-edge-row-keys)", _WKB_Run.Bind(_WTX_Keys))

_WTX_Buckets() {
	_WKB_Type([["a", 1000], ["b", 1001]])
	Row := KLW.batch["app_buckets"][_WTX_Key(1000)]
	AssertEqual("1 1000", Row["credited"] . " " . Row["time_sum"], "a delay at a limit fits it")
	; The trigger was typed before the last flush, so its rows are new again.
	for Source, Fields in Map("hotstring", "hs_in_c:1 hs_in_t:1001 llm_in_c:0 llm_in_t:0", "llm", "hs_in_c:0 hs_in_t:0 llm_in_c:1 llm_in_t:1000") {
		KLW_ResetBatch()
		_WKB_Type([["[BS]", 20, Map("s", 1, "st", Source)]])
		AssertEqual("{app:editor.exe bucket_ms:2000 credited:0 date:2026-03-04 " . Fields . " time_sum:0}", _WKB_Text(KLW.batch["app_buckets"][_WTX_Key(2000)]))
		AssertEqual(A_Index = 1 ? 0 : 1, KLW.batch["app_buckets"].Has(_WTX_Key(1000)))
	}
	; Text of no known feature takes the delay back and credits nobody.
	_WKB_Type([["c", 30]]), KLW_ResetBatch()
	Recent := KLW_GetAppCtx(_WKB_APP)["recent_typing"]
	AssertEqual(1, Recent.Length)
	_WKB_Type([["[BS]", 20, Map("s", 1, "st", "macro")]])
	AssertEqual("0 0 0", Recent.Length . " " . KLW.batch["app_buckets"].Count . " " . KLW.batch["app_day"].Count)
	Recent.Push("damaged")
	_WKB_Type([["[BS]", 20, Map("s", 1, "st", "hotstring")]])
	AssertEqual("0 0 1", Recent.Length . " " . KLW.batch["app_buckets"].Count . " " . _WKB_Pick("app_day", "hs_input_chars"), "a delay that cannot be read is no reason to stop")
}
Test("Walker edges: a trigger's delay is credited to who erased it (walker-edge-buckets)", _WKB_Run.Bind(_WTX_Buckets))

_WTX_Backspaces() {
	_WKB_Type([["a", 100], ["[BS]", 2000]])
	AssertEqual("{app:editor.exe chars:2 date:2026-03-04 time_ms:2100}", _WKB_Rows(KLW.batch["app_day"]), "two seconds before a Backspace are still typing")
	AssertEqual("a[BS] 1/2000/1/0|", _WKB_Grams("bigrams") . "|" . _WKB_Grams("trigrams"), "two keys make no sequence of three")
	KLW_ResetBatch(), KLW.ctx := Map()
	_WKB_Type([["a", 10], ["b", 5000]])
	AssertEqual("a 1/0/0/0|", _WKB_Grams("words") . "|" . _WKB_Grams("word_bigrams"), "the first word follows none")
}
Test("Walker edges: a Backspace after one key, a wait after one word (walker-edge-backspaces)", _WKB_Run.Bind(_WTX_Backspaces))

_WTX_Clock() {
	for Stamp, Night in Map("2026-03-04 06:01:00", 0, "2026-03-04 05:59:59", 1, "2026-03-04 07:59:00", 0)
		AssertEqual(Night, KLW_IsNightWake(Stamp), Stamp)
	Keystats.device_id := "this-pc"
	KLW_WalkWindowSwitch(Map("app", _WKB_APP, "prev_title", "Doc", "duration_ms", 5, "timestamp", _WKB_DAY . " 10:00:00"))
	Sql := KLW_BuildBatchSql()
	AssertContains(Sql, "'this-pc'", "the driver writes for its own computer")
	AssertContains(Sql, "DELETE FROM", "and keeps its titles bounded")
}
Test("Walker edges: a wake after six, and the driver's own flush (walker-edge-clock)", _WKB_Run.Bind(_WTX_Clock))
