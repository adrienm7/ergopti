; tests/unit/metrics/engine/reader/test_replay_scope.ahk

; ==============================================================================
; MODULE: Replay Scope Tests
; DESCRIPTION:
; Which app days new events touch, and which counted rows are removed before the
; days they belong to are counted again.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk





; ========================================
; ========================================
; ======= 1/ What new events touch =======
; ========================================
; ========================================

_KSC_Event(Db, Table, Id, Day, Fields*) {
	ReaderStore_Put(Db, Table, "device_id", "pc", "id", Id, "ts", Day . " 10:00:00.000", "date", Day, Fields*)
}

_KSC_Touched(Db, Lines) {
	Touched() => ReaderLedger_Read(Db, "SELECT substr(date,9)||app FROM temp.klr_replay_touched ORDER BY 1;")
	ReaderLedger_PutTyping(Db, "pc", 1, "2026-03-01", "old.exe", "[]")
	ReaderLedger_PutTyping(Db, "pc", 2, "2026-03-02", "moved.exe", "[]")
	AssertEqual("1 ", KLR_ReplayScopeBegin(Db) . " " . Touched(), "what was there before is not new")
	ReaderLedger_PutTyping(Db, "pc", 3, "2026-03-04", "a.exe", "[]"), ReaderLedger_PutTyping(Db, "pc", 4, "2026-03-04", "a.exe", "[]"), ReaderLedger_PutTyping(Db, "pc", 5, "2026-03-04", "", "[]")
	_KSC_Event(Db, "events_llm", 1, "2026-03-05", "app", "l.exe", "kind", "accepted"), _KSC_Event(Db, "events_shortcut", 1, "2026-03-05", "app", "s.exe", "key", "k")
	_KSC_Event(Db, "events_window_switch", 1, "2026-03-05", "app", "w.exe", "duration_ms", 1), _KSC_Event(Db, "events_system", 1, "2026-03-06", "action", "wake")
	_KSC_Event(Db, "events_app_switch", 1, "2026-03-07", "duration_ms", 1), _KSC_Event(Db, "events_hotstring", 1, "2026-03-07", "app", "h", "kind", "fired", "trigger", "t", "replacement", "r")
	SQLite_Exec(Db, "DELETE FROM events_typing WHERE id=1;UPDATE events_typing SET app='new.exe',date='2026-03-03' WHERE id=2;")
	SQLite_Exec(Db, ReaderLedger_Typing(3, "2026-03-09", "again.exe", "a"))
	AssertEqual("01old.exe|02moved.exe|03new.exe|04*|04a.exe|05l.exe|05s.exe|05w.exe|06*", Touched(), "an event without an app touches its whole day")
	AssertEqual(1, KLR_ReplayScopeEndCapture(Db))
	ReaderLedger_PutTyping(Db, "pc", 9, "2026-03-08", "late.exe", "[]")
	AssertFalse(InStr(Touched(), "late.exe"))
	AssertEqual("ValueError: A replay scope needs the affected days.", ReaderLedger_Refusal(() => KLR_ReplayScopeBuild(Db, 0)))
	AssertEqual(1, KLR_ReplayScopeBuild(Db, ["2026-03-04", "2026-03-05", "2026-03-09"]))
	AssertEqual("pc 04*|pc 04a.exe|pc 05l.exe|pc 05s.exe|pc 05w.exe 1", ReaderLedger_Read(Db, "SELECT device_id||' '||substr(date,9)||app FROM temp.klr_replay_scope ORDER BY 1;") . " "
		. ReaderLedger_Read(Db, "SELECT COUNT(*) FROM sqlite_temp_master WHERE name LIKE 'klr_replay%' AND type='table';"))
	AssertEqual("1 0", KLR_ReplayScopeDrop(Db) . " " . KLR_ReplayScopeDrop(Db), "it is dropped once")
	AssertEqual(0, KLR_ReplayScopeEndCapture(Db))
}
Test("Replay scope: it holds the app days the new events touch (scope-touched)", ReaderStore_Run.Bind(_KSC_Touched))





; ===========================
; ===========================
; ======= 2/ Clearing =======
; ===========================
; ===========================

global _KSC_TABLES := ["agg_app_day", "agg_app_day_buckets", "agg_app_day_burst", "agg_app_day_session", "agg_app_day_chars_class", "agg_app_day_errors", "agg_app_day_ergo", "agg_app_day_layouts",
	"agg_app_day_titles", "agg_app_day_hourly", "agg_app_day_hourly_min5", "ngram_chars", "ngram_bigrams", "ngram_trigrams", "ngram_quadgrams", "ngram_pentagrams", "ngram_hexagrams", "ngram_heptagrams",
	"ngram_words", "ngram_word_bigrams", "ngram_shortcuts", "ngram_shortcut_bigrams", "ngram_keycodes", "ngram_scancodes", "agg_app_day_kc_hold", "agg_system_day", "agg_app_day_switches_to"]

; A row of two apps on two days in every counted table.
_KSC_Fill(Db) {
	for Table in _KSC_TABLES {
		SQLite_Exec(Db, "DELETE FROM " . Table . ";")
		for Day in ["2026-03-04", "2026-03-05"]
			for App in (Table = "agg_system_day") ? ["-"] : ["a", "b"] {
				Fields := []
				for Column in SQLite_Query(Db, "PRAGMA table_info(" . Table . ");")
					if Column["pk"]
						switch Column["name"] {
							case "device_id": Fields.Push("device_id", "pc")
							case "date": Fields.Push("date", Day)
							case "app", "app_from": Fields.Push(Column["name"], App)
							default: Fields.Push(Column["name"], 1)
						}
				ReaderStore_Put(Db, Table, Fields*)
			}
	}
}

; What each table still holds, "days+apps", grouped by equal answers.
_KSC_Left(Db) {
	Groups := Map()
	for Table in _KSC_TABLES {
		App := Table = "agg_system_day" ? "'-'" : Table = "agg_app_day_switches_to" ? "app_from" : "app"
		Left := StrReplace(ReaderLedger_Read(Db, "SELECT substr(date,10)||" . App . " FROM " . Table . " ORDER BY 1;"), "|", " ")
		Groups[Left] := Groups.Get(Left, "") . (Groups.Has(Left) ? "," : "") . A_Index
	}
	return _WKB_Text(Groups)
}

_KSC_Clearing(Db, Lines) {
	All := "1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25"
	_KSC_Fill(Db)
	AssertEqual("{4- 5-:26 4a 4b 5a 5b:" . All . ",27}", _KSC_Left(Db))
	AssertEqual("1 {5-:26 5a 5b:" . All . ",27}", KLR_ClearAggregates(Db, ["2026-03-04"]) . " " . _KSC_Left(Db), "the days asked for")
	AssertEqual("1 {5-:26 5a 5b:" . All . ",27}", KLR_ClearAggregates(Db, []) . " " . _KSC_Left(Db), "no day asked for, none cleared")
	AssertEqual("1 {:" . All . ",26,27}", KLR_ClearAggregates(Db) . " " . _KSC_Left(Db))
	SQLite_Exec(Db, "CREATE TEMP TABLE klr_replay_scope(device_id,date,app);INSERT INTO temp.klr_replay_scope VALUES('pc','2026-03-04','a'),('pc','2026-03-05','a'),('mac','2026-03-04','b');")
	_KSC_Fill(Db)
	PerApp := SubStr(All, 1, -3)
	AssertEqual("1 {4- 5-:26 4a 4b 5a 5b:25 4b 5a 5b:" . PerApp . " 5a 5b:27}", KLR_ClearAggregates(Db, ["2026-03-04"], true) . " " . _KSC_Left(Db),
		"an app the news left alone keeps its rows")
	SQLite_Exec(Db, "INSERT INTO temp.klr_replay_scope VALUES('pc','2026-03-04','*');")
	_KSC_Fill(Db)
	AssertEqual("1 {5-:26 5a 5b:" . All . ",27}", KLR_ClearAggregates(Db, ["2026-03-04"], true) . " " . _KSC_Left(Db), "a day touched as a whole is cleared whole")
}
Test("Replay scope: only the rows about to be counted again are cleared (scope-clearing)", ReaderStore_Run.Bind(_KSC_Clearing))

_KSC_ClearingRefused(Db, Lines) {
	_KSC_Fill(Db)
	SQLite_Exec(Db, "CREATE TEMP TABLE klr_replay_scope(device_id,date,app);INSERT INTO temp.klr_replay_scope VALUES('pc','2026-03-04','*');")
	for Table in ["agg_app_day", "ngram_scancodes", "agg_app_day_kc_hold", "agg_system_day", "agg_app_day_switches_to"] {
		_KSC_Fill(Db)
		SQLite_Exec(Db, "CREATE TRIGGER stop BEFORE DELETE ON " . Table . " BEGIN SELECT RAISE(ABORT,'no'); END;")
		for Scoped in [false, true] {
			ReaderStore_ForgetLines(Lines)
			Answer := KLR_ClearAggregates(Db, ["2026-03-04"], Scoped), Said := ReaderLedger_Said(Lines)
			AssertEqual("0 1", Answer . " " . Said.Length)
			AssertContains(Said[1], "[ERROR] [KLReader] Aggregate rebuild step clear " . Table . " failed: ")
		}
		SQLite_Exec(Db, "DROP TRIGGER stop;")
	}
}
Test("Replay scope: a table that cannot be cleared stops the refresh (scope-clearing-refused)", ReaderStore_Run.Bind(_KSC_ClearingRefused))
