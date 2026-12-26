; tests/unit/metrics/engine/reader/test_event_replay.ahk

; ==============================================================================
; MODULE: Event Replay Tests
; DESCRIPTION:
; How stored events are walked again: what each row becomes, in whose time it is
; read, one device after another, and what a rejected row leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; Runs a body over a store ready for a replay, no replay under way.
_KRY_Run(Body) {
	ReaderStore_Run(_KRY_Ready.Bind(Body))
}
_KRY_Ready(Body, Db, Lines) {
	global KLRReplay, KLRLastReplayFailure
	Saved := [KLRReplay, KLRLastReplayFailure]
	try {
		KLRReplay := Map(), KLRLastReplayFailure := Map()
		_WKB_Run(Body.Bind(Db, Lines))
	} finally KLRReplay := Saved[1], KLRLastReplayFailure := Saved[2]
}

_KRY_Event(Db, Table, Device, Id, Day, Fields*) {
	ReaderStore_Put(Db, Table, "device_id", Device, "id", Id, "ts", Day . " 10:00:00.000", "date", Day, Fields*)
}





; ========================
; ========================
; ======= 1/ A row =======
; ========================
; ========================

_KRY_Rows(Db, Lines) {
	Row := Map("ts", "2026-03-04 10:00:00", "app", "a.exe", "utc_offset_min", "60", "title", "Doc", "layout", "fr", "app_category", "dev", "events_json", '[["a",5]]',
		"shortcut_key", "Ctrl+C", "prev_title", "One", "next_title", "Two", "duration_ms", 7, "context", "events_llm:v1", "prediction", "é😀", "deletes", 2)
	Common := " timestamp:2026-03-04 10:00:00"
	AssertEqual("{app:a.exe app_category:dev events:[[a 5]] layout:fr" . Common . " title:Doc utc_offset_min:60}", _WKB_Text(KLR_TypingRowToEntry(Row)))
	AssertEqual("Integer", Type(KLR_TypingRowToEntry(Row)["utc_offset_min"]))
	AssertEqual("{app:a.exe key:Ctrl+C" . Common . " utc_offset_min:60}", _WKB_Text(KLR_ShortcutRowToEntry(Row)))
	AssertEqual("{app:a.exe duration_ms:7 next_title:Two prev_title:One" . Common . " utc_offset_min:60}", _WKB_Text(KLR_WindowRowToEntry(Row)))
	Meta := "{s:1 st:llm}"
	AssertEqual("{app:a.exe events:[[[BS] 0 " . Meta . "] [[BS] 0 " . Meta . "] [é 0 " . Meta . "] [😀 0 " . Meta . "]] layout:fr" . Common . " title:Doc utc_offset_min:60}", _WKB_Text(KLR_LlmAcceptedRowToEntry(Row)))
	Empty := "utc_offset_min:}"
	AssertEqual("{app:Unknown key: timestamp: " . Empty, _WKB_Text(KLR_ShortcutRowToEntry(Map())))
	AssertEqual("{app:Unknown duration_ms:0 next_title: prev_title: timestamp: " . Empty, _WKB_Text(KLR_WindowRowToEntry(Map())))
	AssertEqual("{app:Unknown app_category: events:[] layout: timestamp: title: " . Empty, _WKB_Text(KLR_TypingRowToEntry(Map("events_json", "[]"))))
	AssertEqual("0 0", KLR_TypingRowToEntry(Map()) . " " . KLR_TypingRowToEntry(Map("events_json", "{}")), "an unreadable event is no event")
	Marked := Map("context", "events_llm:v1")
	AssertEqual("{app:Unknown events:[] layout: timestamp: title: " . Empty, _WKB_Text(KLR_LlmAcceptedRowToEntry(Marked)))
	AssertEqual("0 0 0", KLR_LlmAcceptedRowToEntry(0) . " " . KLR_LlmAcceptedRowToEntry(Map()) . " " . KLR_LlmAcceptedRowToEntry(Map("context", "other")), "an older acceptance is in the typing already")
	for Deletes, Count in Map("2", 2, 1.6, 2, -3, 0, "x", 0) {
		Marked["deletes"] := Deletes
		AssertEqual(Count, KLR_LlmAcceptedRowToEntry(Marked)["events"].Length)
	}
	AssertEqual("v|d||d", KLR_RowValue(Map("k", "v"), "k", "d") . "|" . KLR_RowValue(Map(), "k", "d") . "|" . KLR_RowValue(Map(), "k") . "|" . KLR_RowValue(5, "k", "d"))
}
Test("Event replay: each row becomes what the live capture sent (replay-rows)", _KRY_Run.Bind(_KRY_Rows))

_KRY_SystemRow(Db, Lines) {
	Read(Json) => _WKB_Text(KLR_SystemRowToEntry(Map("ts", "t", "action", "wake", "metadata_json", Json)))
	AssertEqual("{action:wake duration_ms:5 kind:x timestamp:t utc_offset_min:}", Read('{"duration_ms":5,"kind":"x","action":"other","timestamp":"no"}'), "a row's own columns win")
	for Json in ["", "broken", "[1]", "{}", '{"duration_ms":null}']
		AssertEqual("{action:wake timestamp:t utc_offset_min:}", Read(Json), "unusable details are none: " . Json)
	AssertEqual("{action:wake kind: timestamp:t utc_offset_min:}", Read('{"kind":null}'))
	AssertEqual("{action: timestamp: utc_offset_min:}", _WKB_Text(KLR_SystemRowToEntry(Map())))
}
Test("Event replay: a system row keeps its details when they are readable (replay-system-row)", _KRY_Run.Bind(_KRY_SystemRow))

_KRY_Offsets(Db, Lines) {
	global KLRReplay
	for Device, Os in Map("tux", "linux", "pc", "windows")
		ReaderLedger_Device(Db, Device, Os)
	AssertEqual(KL_CurrentUtcOffset() . "||", KLR_LegacyRowOffset(Db, "tux") . "|" . KLR_LegacyRowOffset(Db, "pc") . "|" . KLR_LegacyRowOffset(Db, "it's"))
	KLRReplay := Map("legacy_offset", 90, "legacy_rows", 0)
	AssertEqual("0 -30 90 90 2", KLR_RowOffset(Map("utc_offset_min", 0)) . " " . KLR_RowOffset(Map("utc_offset_min", "-30")) . " " . KLR_RowOffset(Map()) . " " . KLR_RowOffset(Map("utc_offset_min", ""))
		. " " . KLRReplay["legacy_rows"], "only an older row takes the device's offset")
	KLRReplay := Map("legacy_offset", "", "legacy_rows", 0)
	AssertEqual(" 0", KLR_RowOffset(Map()) . " " . KLRReplay["legacy_rows"])
	KLRReplay := 0
	AssertEqual("", KLR_RowOffset(Map()))
}
Test("Event replay: a row is read in the time of its device (replay-offsets)", _KRY_Run.Bind(_KRY_Offsets))





; =================================
; =================================
; ======= 2/ A whole replay =======
; =================================
; =================================

_KRY_Whole(Db, Lines) {
	global KLRReplay
	ReaderLedger_PutTyping(Db, "pc", 2, "2026-03-04", "a.exe", ReaderLedger_Keys("b"), "title", "Doc"), ReaderLedger_PutTyping(Db, "pc", 1, "2026-03-04", "a.exe", ReaderLedger_Keys("a"))
	ReaderLedger_PutTyping(Db, "mac", 3, "2026-03-04", "a.exe", ReaderLedger_Keys("c")), ReaderLedger_PutTyping(Db, "", 4, "2026-03-04", "a.exe", ReaderLedger_Keys("d"))
	_KRY_Event(Db, "events_shortcut", "pc", 5, "2026-03-04", "app", "a.exe", "key", "Ctrl+C"), _KRY_Event(Db, "events_shortcut", "pc", 6, "2026-03-04", "app", "a.exe", "key", "")
	_KRY_Event(Db, "events_llm", "pc", 7, "2026-03-04", "app", "a.exe", "kind", "accepted", "context", "events_llm:v1", "prediction", "xy"), _KRY_Event(Db, "events_llm", "pc", 8, "2026-03-04", "app", "a.exe", "kind", "accepted", "prediction", "zz")
	_KRY_Event(Db, "events_llm", "pc", 9, "2026-03-04", "app", "a.exe", "kind", "suggested", "context", "events_llm:v1", "prediction", "zz")
	_KRY_Event(Db, "events_window_switch", "nas", 1, "2026-03-04", "app", "a.exe", "prev_title", "Doc", "duration_ms", 40), _KRY_Event(Db, "events_system", "tux", 1, "2026-03-04", "action", "space_change")
	KLW.ctx := Context := Map("live", 1), KLW.batch := Batch := Map("live", 1)
	AssertEqual(7, KLR_RebuildWalkerAggregates(Db), "every usable row, once")
	AssertTrue(KLW.ctx == Context && KLW.batch == Batch && !KLRReplay.Count, "the live capture goes on as before")
	AssertEqual("mac c|pc ab|pc bx|pc xy", ReaderLedger_Read(Db, "SELECT device_id||' '||token FROM ngram_chars WHERE device_id='mac' UNION SELECT device_id||' '||token FROM ngram_bigrams ORDER BY 1;"),
		"events follow their numbers, devices never mix")
	AssertEqual("Ctrl+C 1", ReaderLedger_Read(Db, "SELECT token||' '||c FROM ngram_shortcuts;"))
	AssertEqual("nas Doc 0 40|pc Doc 1 0", ReaderLedger_Read(Db, "SELECT device_id||' '||title||' '||c||' '||ms FROM agg_app_day_titles ORDER BY 1;"))
	AssertEqual("1 0", ReaderLedger_Read(Db, "SELECT space_switches FROM agg_system_day;") . " " . Lines.Length)
	AssertEqual("2 1 100", ReaderLedger_Read(Db, "SELECT max_chars||' '||count_total||' '||inter_delay_sum FROM agg_app_day_burst WHERE device_id='pc';"), "the last burst is counted as far as it was seen")
	AssertEqual("1 2", ReaderLedger_Read(Db, "SELECT count_total||' '||longest_chars FROM agg_app_day_session WHERE device_id='pc';"))
}
Test("Event replay: every device's events are walked once, in their order (replay-whole)", _KRY_Run.Bind(_KRY_Whole))

_KRY_Days(Db, Lines) {
	Three := '[["a",10],["[BS]",10],["[BS]",10],["[BS]",10]]'
	ReaderLedger_PutTyping(Db, "pc", 1, "2026-03-04", "a.exe", Three), ReaderLedger_PutTyping(Db, "pc", 3, "2026-03-04", "a.exe", '[["b",20],["c",30]]'), ReaderLedger_PutTyping(Db, "pc", 2, "2026-03-05", "a.exe", Three)
	ReaderLedger_PutTyping(Db, "pc", 4, "2026-03-05", "b.exe", '[["z",10]]')
	AssertEqual("-1 0", KLR_RebuildWalkerAggregates(0) . " " . KLR_RebuildWalkerAggregates(Db, false, []))
	Cascades() => ReaderLedger_Read(Db, "SELECT substr(date,9)||app||' '||cascade_count||' '||bs_total||' '||recovery_count FROM agg_app_day_errors ORDER BY 1;")
	AssertEqual("1 05b.exe 0 0 0", KLR_RebuildWalkerAggregates(Db, false, ["2026-03-05"]) - 1 . " " . SubStr(Cascades(), InStr(Cascades(), "05b")))
	KLR_ClearAggregates(Db)
	AssertEqual("4 04a.exe 1 3 1|05a.exe 1 3 0|05b.exe 0 0 0", KLR_RebuildWalkerAggregates(Db) . " " . Cascades(), "each day keeps its own corrections, whatever comes between")
	KLR_ClearAggregates(Db)
	SQLite_Exec(Db, "CREATE TEMP TABLE klr_replay_scope(device_id,date,app);INSERT INTO temp.klr_replay_scope VALUES('pc','2026-03-05','b.exe');")
	AssertEqual("1 05b.exe 0 0 0", KLR_RebuildWalkerAggregates(Db, true, ["2026-03-05"], true) . " " . Cascades(), "a scoped replay walks its own apps")
}
Test("Event replay: a day is walked for itself (replay-days)", _KRY_Run.Bind(_KRY_Days))

_KRY_LinuxRows(Db, Lines) {
	ReaderLedger_Device(Db, "tux", "linux")
	ReaderLedger_PutTyping(Db, "tux", 1, "2026-03-04", "a.exe", ReaderLedger_Keys("a")), ReaderLedger_PutTyping(Db, "tux", 2, "2026-03-04", "a.exe", ReaderLedger_Keys("a"), "utc_offset_min", 0)
	AssertEqual("2 1", KLR_RebuildWalkerAggregates(Db) . " " . Lines.Length)
	AssertContains(Lines[1], "[INFO] [KLReader] Read 1 Linux row(s) of tux recorded before utc_offset_min with this device's offset, " . KL_CurrentUtcOffset() . " min.")
}
Test("Event replay: older Linux rows are told (replay-linux-rows)", _KRY_Run.Bind(_KRY_LinuxRows))

_KRY_Flushes(Db, Lines) {
	global KLRReplay
	Saved := KLReadConst.REPLAY_FLUSH_ENTRIES
	try {
		KLReadConst.REPLAY_FLUSH_ENTRIES := 2
		AssertEqual(0, KLR_ReplayFlush(), "without a replay nothing is written")
		KLRReplay := Map("db", Db, "device_id", "pc", "entries_since_flush", 0, "replayed", 0, "ok", true)
		KLW_BumpAppDay("2026-03-04", "a.exe", "time_ms", 5)
		Stored() => ReaderLedger_Read(Db, "SELECT time_ms FROM agg_app_day;")
		AssertEqual("1  1 1", KLR_ReplayCountAndMaybeFlush() . " " . Stored() . " " . KLRReplay["replayed"] . " " . KLRReplay["entries_since_flush"])
		AssertEqual("1 5 2 0", KLR_ReplayCountAndMaybeFlush() . " " . Stored() . " " . KLRReplay["replayed"] . " " . KLRReplay["entries_since_flush"], "a long replay is written in parts")
		AssertEqual("1 5", KLR_ReplayFlush() . " " . Stored(), "nothing is written twice")
		KLW_BumpAppDay("2026-03-04", "a.exe", "time_ms", 5)
		SQLite_Exec(Db, "CREATE TRIGGER stop BEFORE INSERT ON agg_app_day BEGIN SELECT RAISE(ABORT,'no'); END;")
		AssertEqual("0 0", KLR_ReplayFlush() . " " . KLRReplay["ok"])
	} finally KLReadConst.REPLAY_FLUSH_ENTRIES := Saved
}
Test("Event replay: it is written in parts (replay-flushes)", _KRY_Run.Bind(_KRY_Flushes))





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_KRY_Reports(Db, Lines) {
	global KLRLastReplayFailure
	AssertEqual("a b c " . 240, KLR_SanitizeReplayDiagnostic("a`r`nb" . Chr(127) . "c") . " " . StrLen(KLR_SanitizeReplayDiagnostic(Format("{:300}", "x"))))
	AssertEqual("0 0", KLR_ReportWalkerReplayFailure("text") . " " . Lines.Length)
	AssertEqual(1, KLR_ReportWalkerReplayFailure(Map()))
	AssertContains(Lines[1], "[ERROR] [KLReader] Walker replay rejected sweep=unknown device=unknown row=0 id=unknown ts=unknown: unknown failure.")
	Root := Error("why")
	AssertEqual("1 0", KLR_CaptureReplayFailure("logical", "pc", 3, 7, "t", "why", Root) . " " . KLR_CaptureReplayFailure("other", "x", 1, 1, "x", "x"), "the first failure is the cause")
	KLR_ReportWalkerReplayFailure(KLRLastReplayFailure)
	AssertContains(Lines[2], "Walker replay rejected sweep=logical device=pc row=3 id=7 ts=t: why.")
	AssertTrue(KLRLastReplayFailure["root_error"] == Root)
	KLRLastReplayFailure := Map()
	AssertEqual("1 0", KLR_ReplaySweep(Db, "SELECT 1 AS id;", (*) => true, "s", "pc") . " " . KLRLastReplayFailure.Count)
	Throwing(Row) {
		throw Error("no " . Row["id"])
	}
	AssertEqual("0 {device_id:pc message:no 5 root_error:Error row_id:5 row_index:1 sweep:s timestamp:t}", KLR_ReplaySweep(Db, "SELECT 5 AS id,'t' AS ts;", Throwing, "s", "pc") . " " . _WKB_Text(KLRLastReplayFailure))
	KLRLastReplayFailure := Map()
	AssertEqual("0 {device_id:pc message:SQLite row iteration failed root_error:0 row_id:unknown row_index:0 sweep:s timestamp:unknown}",
		KLR_ReplaySweep(Db, "SELECT x FROM none;", (*) => true, "s", "pc") . " " . _WKB_Text(KLRLastReplayFailure))
}
Test("Event replay: the first rejected row is reported, on one line (replay-reports)", _KRY_Run.Bind(_KRY_Reports))

_KRY_Refused(Db, Lines) {
	global KLRLastReplayFailure
	ReaderLedger_PutTyping(Db, "pc", 1, "2026-03-04", "a.exe", ReaderLedger_Keys("a"), "title", "Doc")
	_KRY_Event(Db, "events_window_switch", "pc", 1, "2026-03-04", "app", "a.exe", "prev_title", "Doc", "duration_ms", 1), _KRY_Event(Db, "events_system", "pc", 1, "2026-03-04", "action", "wake")
	KLW.ctx := Context := Map("live", 1), KLW.batch := Batch := Map("live", 1)
	Failing(Setup, Undo) {
		AssertTrue(SQLite_Exec(Db, Setup), Setup)
		Answer := KLR_RebuildWalkerAggregates(Db)
		if !SQLite_IsAutocommit(Db)
			SQLite_Exec(Db, "ROLLBACK;")
		SQLite_Exec(Db, Undo)
		AssertTrue(KLW.ctx == Context && KLW.batch == Batch, "the live capture goes on as before")
		return Answer . " " . KLRLastReplayFailure["sweep"] . " " . KLRLastReplayFailure["device_id"] . " " . KLRLastReplayFailure["message"]
	}
	Stop(Table, Event := "INSERT") => "CREATE TRIGGER stop BEFORE " . Event . " ON " . Table . " BEGIN SELECT RAISE(ABORT,'no'); END;"
	AssertEqual("-1 flush pc walker aggregate flush failed", Failing(Stop("ngram_chars"), "DROP TRIGGER stop;"))
	AssertEqual("-1 title-counts unknown title count restoration failed", Failing(Stop("agg_app_day_titles"), "DROP TRIGGER stop;"))
	AssertEqual("-1 typing-projection unknown typing projection preparation failed", Failing("DELETE FROM klr_reader_typing_counts;" . Stop("klr_reader_typing_counts"), "DROP TRIGGER stop;"))
	Saved := KLWConst.TITLE_CAP_PER_APP_DAY
	try {
		KLWConst.TITLE_CAP_PER_APP_DAY := 0
		AssertEqual("-1 title-cap unknown final title pruning failed", Failing(Stop("agg_app_day_titles", "DELETE"), "DROP TRIGGER stop;"))
	} finally KLWConst.TITLE_CAP_PER_APP_DAY := Saved
	for Sweep, Table in Map("window", "events_window_switch", "system", "events_system")
		AssertEqual("-1 " . Sweep . " pc SQLite row iteration failed", Failing("ALTER TABLE " . Table . " RENAME COLUMN ts TO away;", "ALTER TABLE " . Table . " RENAME COLUMN away TO ts;"))
	AssertEqual("-1 logical pc SQLite row iteration failed", Failing("ALTER TABLE events_shortcut RENAME COLUMN key TO away;", "ALTER TABLE events_shortcut RENAME COLUMN away TO key;"))
	Message := Failing("ALTER TABLE events_shortcut RENAME TO away;", "ALTER TABLE away RENAME TO events_shortcut;")
	AssertEqual("-1 driver unknown SQLite query prepare failed (rc=1).", Message)
	AssertEqual("3 0", KLR_RebuildWalkerAggregates(Db) . " " . KLRLastReplayFailure.Count, "a later replay forgets the failure")
}
Test("Event replay: a refused step is named and changes nothing live (replay-refused)", _KRY_Run.Bind(_KRY_Refused))

_KRY_LiveKeys(Db, Lines) {
	Previous := Critical("Off")
	try {
		KLW.batch := Map()
		AssertEqual("1 0", KLR_InjectKlwBatch(Db) . " " . A_IsCritical, "nothing typed, nothing written")
		KLW_ResetBatch(), KLW_BumpAppDay("2026-03-04", "a.exe", "time_ms", 5)
		Critical(50)
		AssertEqual("1 50 1", KLR_InjectKlwBatch(Db) . " " . A_IsCritical . " " . SQLite_IsAutocommit(Db), "the caller stays as interruptible as it was")
		Critical("Off")
		Stored() => ReaderLedger_Read(Db, "SELECT time_ms FROM agg_app_day;") . " " . KLW.batch["app_day"].Count
		AssertEqual("5 0", Stored())
		KLW_BumpAppDay("2026-03-04", "a.exe", "time_ms", 7)
		SQLite_Exec(Db, "BEGIN;")
		AssertEqual("Error: Live walker drain requires an idle SQLite transaction.", ReaderLedger_Refusal(() => KLR_InjectKlwBatch(Db)))
		AssertEqual("0 5 1", SQLite_IsAutocommit(Db) . " " . Stored(), "another owner's transaction is left alone")
		SQLite_Exec(Db, "ROLLBACK;CREATE TRIGGER stop BEFORE INSERT ON agg_app_day BEGIN SELECT RAISE(ABORT,'no'); END;")
		AssertContains(ReaderLedger_Refusal(() => KLR_InjectKlwBatch(Db)), "Error: Live walker drain write failed: ")
		AssertEqual("1 5 1 0", SQLite_IsAutocommit(Db) . " " . Stored() . " " . A_IsCritical, "the keys wait for the next try")
		AssertContains(Lines[Lines.Length], "[ERROR] [KLReader] Live walker drain failed: Live walker drain write failed: ")
		SQLite_Exec(Db, "DROP TRIGGER stop;")
		AssertEqual("1 12 0", KLR_InjectKlwBatch(Db) . " " . Stored())
	} finally Critical(Previous)
}
Test("Event replay: the keys being typed are written whole or kept (replay-live-keys)", _KRY_Run.Bind(_KRY_LiveKeys))
