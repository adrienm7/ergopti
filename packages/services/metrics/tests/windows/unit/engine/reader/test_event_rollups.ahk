; tests/unit/metrics/engine/reader/test_event_rollups.ahk

; ==============================================================================
; MODULE: Event Rollup Tests
; DESCRIPTION:
; The day, hour, title, switch and machine rows counted straight from the raw
; events, for every day or for some, and what a refused count says.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; Runs a body over a store ready to count typing.
_KER_Run(Body) {
	ReaderStore_Run(_KER_Ready.Bind(Body))
}
_KER_Ready(Body, Db, Lines) {
	AssertTrue(KLR_EnsureTypingProjectionTable(Db))
	Body.Call(Db, Lines)
}

; One raw event of the device "pc" on a day; its number is given.
_KER_Event(Db, Table, Id, Day, Fields*) {
	ReaderStore_Put(Db, Table, "device_id", "pc", "id", Id, "ts", Day . " 10:00:00.000", "date", Day, Fields*)
}

; A typing event and its count.
_KER_Typed(Db, Id, Day, App, Chars, Extra*) {
	ReaderLedger_PutTyping(Db, "pc", Id, Day, App, "[]", Extra*)
	SQLite_Exec(Db, "INSERT INTO klr_reader_typing_counts VALUES('pc'," . Id . "," . Chars . "," . Chars * 10 . "," . Chars * 100 . ",2000);")
}





; ===========================
; ===========================
; ======= 1/ App days =======
; ===========================
; ===========================

_KER_AppDays(Db, Lines) {
	_KER_Typed(Db, 1, "2026-03-04", "a.exe", 1, "app_category", "dev"), _KER_Typed(Db, 2, "2026-03-04", "a.exe", 2, "app_category", "web"), _KER_Typed(Db, 3, "2026-03-04", "a.exe", 4, "app_category", "")
	_KER_Typed(Db, 4, "2026-03-05", "a.exe", 8), _KER_Typed(Db, 5, "2026-03-04", "b.exe", 16)
	for Id, Kind in Map(1, "suggested", 2, "suggested", 3, "fired", 4, "dismissed")
		_KER_Event(Db, "events_hotstring", Id, "2026-03-04", "app", "a.exe", "kind", Kind, "trigger", "btw", "replacement", "by the way", "net_saved_chars", 7)
	for Id, Kind in Map(1, "suggested", 2, "accepted", 3, "suggested", 4, "suggested")
		_KER_Event(Db, "events_llm", Id, "2026-03-04", "app", "a.exe", "kind", Kind)
	_KER_Event(Db, "events_app_switch", 1, "2026-03-04", "prev_app", "a.exe", "next_app", "b.exe", "duration_ms", 100)
	_KER_Event(Db, "events_app_switch", 2, "2026-03-04", "prev_app", "a.exe", "next_app", "b.exe", "duration_ms", 11)
	_KER_Event(Db, "events_app_switch", 3, "2026-03-04", "prev_app", "", "next_app", "a.exe", "duration_ms", 5000)
	_KER_Event(Db, "events_app_switch", 4, "2026-03-04", "next_app", "a.exe", "duration_ms", 5000)
	_KER_Event(Db, "events_app_switch", 5, "2026-03-04", "prev_app", "b.exe", "duration_ms", 9)
	Days() => ReaderLedger_Read(Db, "SELECT substr(date,9)||app||' '||chars||' '||pauses||' '||think_time_ms||' '||COALESCE(category,'-')||' '||hs_chars||' '||hs_triggers||' '||hs_input_chars"
		. "||' '||hs_suggested||' '||llm_suggested||' '||app_time_ms FROM agg_app_day ORDER BY date,app;")
	Expected := "04a.exe 7 70 700 web 10 1 3 2 3 111|04b.exe 16 160 1600  0 0 0 0 0 9|05a.exe 8 80 800  0 0 0 0 0 0"
	loop 2
		AssertEqual("1 " . Expected, KLR_RebuildAggregates(Db) . " " . Days(), "counting twice counts the same")
	AssertEqual(" a.exe 1|a.exe b.exe 2", ReaderLedger_Read(Db, "SELECT app_from||' '||app_to||' '||count FROM agg_app_day_switches_to ORDER BY 1;"), "a switch needs both its apps")
	SQLite_Exec(Db, "DELETE FROM agg_app_day;DELETE FROM agg_app_day_switches_to;")
	AssertEqual("1 05a.exe 8 80 800  0 0 0 0 0 0", KLR_RebuildAggregates(Db, ["2026-03-05"]) . " " . Days(), "only the days asked for")
	AssertEqual("1 1", KLR_RebuildAggregates(Db, []) . " " . ReaderLedger_Read(Db, "SELECT COUNT(*) FROM agg_app_day;"), "no day asked for, none counted")
	AssertEqual(0, Lines.Length)
}
Test("Event rollups: an app day adds its events (rollup-app-days)", _KER_Run.Bind(_KER_AppDays))

_KER_Hours(Db, Lines) {
	_KER_Typed(Db, 1, "2026-03-04", "a.exe", 1), _KER_Typed(Db, 2, "2026-03-04", "a.exe", 2)
	_KER_Typed(Db, 3, "2026-03-05", "a.exe", 4, "utc_offset_min", 90), _KER_Typed(Db, 4, "2026-03-04", "a.exe", 8, "utc_offset_min", -30)
	ReaderLedger_Device(Db, "tux", "linux")
	ReaderLedger_PutTyping(Db, "tux", 5, "2026-03-06", "a.exe", "[]")
	SQLite_Exec(Db, "INSERT INTO klr_reader_typing_counts VALUES('tux',5,16,0,0,2000);")
	Linux := KL_RowLocalTimestamp("2026-03-06 09:37:00.000", KL_CurrentUtcOffset())
	AssertEqual(1, KLR_RebuildAggregates(Db))
	AssertEqual("04 09 11|05 11 4|06 " . SubStr(Linux, 12, 2) . " 16", ReaderLedger_Read(Db, "SELECT substr(date,9)||' '||hour||' '||c FROM agg_app_day_hourly ORDER BY 1;"))
	AssertEqual("04 09:05 8|04 09:35 3|05 11:05 4", ReaderLedger_Read(Db, "SELECT substr(date,9)||' '||slot||' '||c FROM agg_app_day_hourly_min5 WHERE device_id='pc' ORDER BY 1;"),
		"an hour is the one the user lived")
	SQLite_Exec(Db, "DELETE FROM agg_app_day_hourly;DELETE FROM agg_app_day_hourly_min5;")
	KLR_RebuildAggregates(Db, ["2026-03-05"])
	AssertEqual("1 1", ReaderLedger_Read(Db, "SELECT COUNT(*) FROM agg_app_day_hourly;") . " " . ReaderLedger_Read(Db, "SELECT COUNT(*) FROM agg_app_day_hourly_min5;"))
}
Test("Event rollups: typing is filed under its local hour (rollup-hours)", _KER_Run.Bind(_KER_Hours))

_KER_Titles(Db, Lines) {
	Saved := KLWConst.TITLE_CAP_PER_APP_DAY
	try {
		KLWConst.TITLE_CAP_PER_APP_DAY := 2
		_KER_Typed(Db, 1, "2026-03-04", "a.exe", 1, "title", "One"), _KER_Typed(Db, 2, "2026-03-04", "a.exe", 2, "title", "Two"), _KER_Typed(Db, 3, "2026-03-04", "a.exe", 4, "title", "Two")
		_KER_Typed(Db, 4, "2026-03-04", "a.exe", 3, "title", "Three"), _KER_Typed(Db, 5, "2026-03-04", "a.exe", 9, "title", ""), _KER_Typed(Db, 6, "2026-03-04", "a.exe", 9)
		_KER_Typed(Db, 7, "2026-03-05", "a.exe", 1, "title", "One")
		Titles() => ReaderLedger_Read(Db, "SELECT substr(date,9)||title||c||'/'||ms FROM agg_app_day_titles ORDER BY 1;")
		AssertEqual("1 04Three3/0|04Two6/0|05One1/0", KLR_RebuildAggregates(Db) . " " . Titles(), "each app day keeps its main titles")
		SQLite_Exec(Db, "UPDATE agg_app_day_titles SET ms=50,c=0;")
		AssertEqual("1 04One1/0|04Three3/50|04Two6/50|05One0/50", KLR_RebuildTitleCounts(Db, ["2026-03-04"]) . " " . Titles(), "the time in front stays")
		AssertEqual("1 04One1/0|04Three3/50|04Two6/50|05One0/50", KLR_TrimTitles(Db, ["2026-03-05"]) . " " . Titles())
		AssertEqual("1 04Three3/50|04Two6/50|05One0/50", KLR_TrimTitles(Db) . " " . Titles())
	} finally KLWConst.TITLE_CAP_PER_APP_DAY := Saved
}
Test("Event rollups: a title counts its keystrokes, the main ones stay (rollup-titles)", _KER_Run.Bind(_KER_Titles))





; ==============================
; ==============================
; ======= 2/ The machine =======
; ==============================
; ==============================

_KER_Machine(Db, Lines) {
	Id := 0
	Add(Action, Json := "", Day := "2026-03-04") => _KER_Event(Db, "events_system", Id += 1, Day, "action", Action, "metadata_json", Json = "" ? "{}" : Json)
	Add("unlock", '{"duration_ms":1}'), Add("passive_period", '{"kind":"lock","duration_ms":2}'), Add("wake", '{"duration_ms":4}'), Add("passive_period", '{"kind":"sleep","duration_ms":8}')
	Add("passive_period", '{"kind":"awake","duration_ms":16}'), Add("lock", '{"duration_ms":99}'), Add("sleep", '{"duration_ms":99}'), Add("wake"), Add("passive_period", '{"kind":"idle","duration_ms":99}')
	Add("wifi_change"), Add("wifi_change"), Add("lock", , "2026-03-05")
	Read() => ReaderLedger_Read(Db, "SELECT substr(date,9)||' '||wifi_changes||' '||locked_ms||' '||sleep_ms||' '||awake_ms FROM agg_system_day ORDER BY 1;")
	loop 2
		AssertEqual("1 04 2 3 12 16|05 0 0 0 0", KLR_RebuildAggregates(Db) . " " . Read(), "a time that was not measured is none")
	SQLite_Exec(Db, "DELETE FROM agg_system_day;")
	KLR_RebuildAggregates(Db, ["2026-03-05"])
	AssertEqual("05 0 0 0 0", Read())
}
Test("Event rollups: the machine's day adds its measured times (rollup-machine)", _KER_Run.Bind(_KER_Machine))

_KER_Networks(Db, Lines) {
	Changes(State, Before, Hash, HashBefore, Kind := "network_change") {
		SQLite_Exec(Db, "DELETE FROM events_network;DELETE FROM agg_system_day;")
		Json := ""
		for Name, Value in Map("connection_state", State, "prev_connection_state", Before, "ssid_hash", Hash, "prev_ssid_hash", HashBefore)
			if Value != "-"
				Json .= (Json = "" ? "" : ",") . '"' . Name . '":' . (Value is Number ? Value : '"' . Value . '"')
		_KER_Event(Db, "events_network", 1, "2026-03-04", "kind", Kind, "app", "a", "meta_json", "{" . Json . "}")
		AssertTrue(KLR_RebuildAggregates(Db))
		return ReaderLedger_Read(Db, "SELECT wifi_changes FROM agg_system_day;")
	}
	On := "connected", Off := "disconnected"
	for Sample in [[On, Off, "-", "-"], [Off, On, "-", "-"], [On, On, "x", "y"], [On, "-", "x", "y"], [Off, "-", "-", "y"]]
		AssertEqual("1", Changes(Sample*), "a change: " . _WKB_Text(Sample))
	for Sample in [[On, On, "x", "x"], [On, On, "", "y"], [On, On, "x", ""], [On, On, 5, "y"], [On, On, "x", 5], [On, "-", "x", "-"], [On, "-", "-", "-"], [Off, Off, "x", "y"],
		[Off, "-", "-", "-"], [Off, "-", "-", ""], [Off, "-", "-", 5], ["-", "-", "x", "y"], [On, Off, "-", "-", "vpn_change"], ["other", On, "x", "y"], [On, "other", "x", "y"]]
		AssertEqual("", Changes(Sample*), "no change: " . _WKB_Text(Sample))
	Changes(On, Off, "-", "-")
	_KER_Event(Db, "events_system", 1, "2026-03-04", "action", "wifi_change"), _KER_Event(Db, "events_system", 2, "2026-03-05", "action", "wifi_change")
	KLR_RebuildAggregates(Db)
	AssertEqual("2|1", ReaderLedger_Read(Db, "SELECT wifi_changes FROM agg_system_day ORDER BY date;"), "older and newer records add up")
	SQLite_Exec(Db, "DELETE FROM agg_system_day;")
	KLR_RebuildAggregates(Db, ["2026-03-04"])
	AssertEqual("2", ReaderLedger_Read(Db, "SELECT wifi_changes FROM agg_system_day ORDER BY date;"))
}
Test("Event rollups: only a real change of network counts (rollup-networks)", _KER_Run.Bind(_KER_Networks))





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_KER_Refusals(Db, Lines) {
	Saved := KLWConst.TITLE_CAP_PER_APP_DAY
	_KER_Typed(Db, 1, "2026-03-04", "a.exe", 1, "title", "One")
	_KER_Event(Db, "events_hotstring", 1, "2026-03-04", "app", "h", "kind", "fired", "trigger", "btw", "replacement", "r"), _KER_Event(Db, "events_hotstring", 2, "2026-03-04", "app", "h", "kind", "suggested", "trigger", "t", "replacement", "r")
	_KER_Event(Db, "events_llm", 1, "2026-03-04", "app", "l", "kind", "suggested"), _KER_Event(Db, "events_app_switch", 1, "2026-03-04", "prev_app", "p", "next_app", "q", "duration_ms", 5)
	_KER_Event(Db, "events_system", 1, "2026-03-04", "action", "lock")
	_KER_Event(Db, "events_network", 1, "2026-03-04", "kind", "network_change", "app", "a", "meta_json", '{"connection_state":"connected","prev_connection_state":"disconnected"}')
	Failing(Step, Table, When := "1", Event := "INSERT") {
		SQLite_Exec(Db, "CREATE TRIGGER stop BEFORE " . Event . " ON " . Table . " WHEN " . When . " BEGIN SELECT RAISE(ABORT,'no'); END;")
		ReaderStore_ForgetLines(Lines)
		Answer := KLR_RebuildAggregates(Db)
		SQLite_Exec(Db, "DROP TRIGGER stop;")
		Said := ReaderLedger_Said(Lines)
		AssertEqual("0 1", Answer . " " . Said.Length, "the step " . Step)
		AssertContains(Said[1], "[ERROR] [KLReader] Aggregate rebuild step " . Step . " failed: ")
	}
	try {
		for Step, When in Map("typing-daily", "NEW.chars>0", "hotstring-fired", "NEW.hs_triggers>0", "hotstring-suggested", "NEW.hs_suggested>0", "llm-suggested", "NEW.llm_suggested>0", "app-time", "NEW.app_time_ms>0")
			Failing(Step, "agg_app_day", When)
		Failing("typing-hourly", "agg_app_day_hourly"), Failing("typing-min5", "agg_app_day_hourly_min5"), Failing("window-titles", "agg_app_day_titles")
		Failing("app-switches", "agg_app_day_switches_to"), Failing("system-day", "agg_system_day", "NEW.wifi_changes=0"), Failing("wifi-day", "agg_system_day", "NEW.wifi_changes>0")
		KLWConst.TITLE_CAP_PER_APP_DAY := 0
		Failing("window-title-cap", "agg_app_day_titles", , "DELETE")
	} finally KLWConst.TITLE_CAP_PER_APP_DAY := Saved
	AssertEqual(1, KLR_RebuildAggregates(Db))
	ReaderStore_Put(Db, "meta", "key", "hotstring_count_unit:pc", "value", "other")
	ReaderStore_ForgetLines(Lines)
	AssertEqual("0 1", KLR_RebuildAggregates(Db) . " " . Lines.Length)
	AssertContains(Lines[1], "[ERROR] [KLReader] Hotstring count unit validation failed: ")
	ReaderStore_ForgetLines(Lines)
	AssertEqual("0 1", KLR_ExecAggregateStep(Db, "odd", {}) . " " . Lines.Length)
	AssertContains(Lines[1], "[ERROR] [KLReader] Aggregate rebuild step odd threw: ")
	AssertEqual("1 1", KLR_ExecAggregateStep(Db, "even", "SELECT 1;") . " " . Lines.Length)
}
Test("Event rollups: a refused step is named and ends the count (rollup-refusals)", _KER_Run.Bind(_KER_Refusals))

_KER_Resident(Db, Lines) {
	_KER_Typed(Db, 1, "2026-03-04", "a.exe", 3)
	Chars() => ReaderLedger_Read(Db, "SELECT chars FROM agg_app_day;")
	AssertEqual("1 3 1", KLR_RefreshResidentAggregates(Db) . " " . Chars() . " " . SQLite_IsAutocommit(Db))
	SQLite_Exec(Db, "UPDATE klr_reader_typing_counts SET chars=5;CREATE TRIGGER stop BEFORE INSERT ON agg_app_day_hourly BEGIN SELECT RAISE(ABORT,'no'); END;")
	AssertEqual("0 3 1", KLR_RefreshResidentAggregates(Db) . " " . Chars() . " " . SQLite_IsAutocommit(Db), "a refused refresh is undone whole")
	AssertContains(Lines[Lines.Length], "[ERROR] [KLReader] Resident aggregate refresh failed: Resident aggregate rollup failed.")
	SQLite_Exec(Db, "DROP TRIGGER stop;BEGIN;")
	AssertEqual("0 0", KLR_RefreshResidentAggregates(Db) . " " . SQLite_IsAutocommit(Db), "another owner's transaction is left alone")
	AssertContains(Lines[Lines.Length], "Resident aggregate refresh requires an idle SQLite transaction.")
	SQLite_Exec(Db, "ROLLBACK;")
	ReaderStore_ForgetLines(Lines)
	AssertEqual("0 1", KLR_RefreshResidentAggregates(0) . " " . Lines.Length)
}
Test("Event rollups: the driver's store is refreshed whole or not at all (rollup-resident)", _KER_Run.Bind(_KER_Resident))
