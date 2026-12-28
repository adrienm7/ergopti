; tests/unit/metrics/engine/journal/test_event_rows.ahk

; ==============================================================================
; MODULE: Journal Event Row Tests
; DESCRIPTION:
; Builds the row of each journal event, replays it in a database holding the real
; schema, and reads every column back: what an event says is what is stored, and
; what it does not say is stored as absent, never as an empty or made-up value.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

_KER_At() => "2026-08-27 21:30:15.123"

; Replays the statements of one entry and answers its columns, each as an SQL literal.
_KER_Stored(Table, Fields, Id := 7) {
	Entry := Map("timestamp", _KER_At(), "_event_id", Id)
	for Name, Value in Fields
		Entry[Name] := Value
	Db := _WJFM_OpenMemory()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		for Sql in KL_BuildInserts(Entry)
			AssertTrue(SQLite_Exec(Db, Sql), Sql)
		Columns := ""
		for Column in SQLite_Query(Db, "SELECT name FROM pragma_table_info('" . Table . "');")
			Columns .= (Columns = "" ? "" : ",") . "quote(" . Column["name"] . ") AS " . Column["name"]
		Rows := SQLite_Query(Db, "SELECT " . Columns . " FROM " . Table . ";")
		AssertEqual(1, Rows.Length, Table . " holds the event once")
		return Rows[1]
	} finally SQLite_Close(Db)
}

; Every column but the shared ones is stated, so one that is added or lost shows.
_KER_Holds(Row, Expected) {
	Time := KL_TimestampFromLocal(_KER_At())
	Shared := Map("device_id", "'test-device'", "id", "7", "ts", "'" . Time["ts"] . "'",
		"date", "'2026-08-27'", "utc_offset_min", String(Time["utc_offset_min"]))
	for Name, Value in Row {
		Wanted := Shared.Has(Name) ? Shared[Name] : Expected.Get(Name, "NULL")
		AssertEqual(Wanted, Value, Name)
	}
	for Name in Expected
		AssertTrue(Row.Has(Name), Name . " is a column")
}

_KER_Typing(Home) {
	Full := Map("type", "typing", "app", "editor.exe", "app_category", "work", "title", "Letter", "url", "u",
		"field_role", "edit", "layout", "bepo", "document_path", "d", "rich_text", "r", "is_fullscreen", 1,
		"in_meeting", 1, "mouse_clicks", 2, "mouse_scrolls", 3, "mouse_distance_px", 4, "pause_before_ms", 5,
		"battery_level", 60, "audio_volume", 70, "wpm", 80, "text", "it's", "events", [["i", 5, Map("k", "é")]])
	_KER_Holds(_KER_Stored("events_typing", Full), Map("app", "'editor.exe'", "app_category", "'work'",
		"title", "'Letter'", "url", "'u'", "field_role", "'edit'", "layout", "'bepo'", "document_path", "'d'",
		"rich_text", "'r'", "is_fullscreen", "1", "in_meeting", "1", "mouse_clicks", "2", "mouse_scrolls", "3",
		"mouse_distance_px", "4", "pause_before_ms", "5", "battery_level", "60", "audio_volume", "70.0",
		"wpm", "80.0", "text", "'it''s'", "events_json", "'" . '[["i",5,{"k":"é"}]]' . "'"))
	_KER_Holds(_KER_Stored("events_typing", Map("type", "typing")), Map("app", "'Unknown'", "is_fullscreen", "0",
		"in_meeting", "0", "mouse_clicks", "0", "mouse_scrolls", "0", "mouse_distance_px", "0",
		"pause_before_ms", "0", "wpm", "0.0", "text", "''", "events_json", "'" . '""' . "'"))
	Damaged := Map("type", "typing", "mouse_clicks", "", "mouse_scrolls", "many", "battery_level", "low", "wpm", "")
	Row := _KER_Stored("events_typing", Damaged)
	AssertEqual("0", Row["mouse_clicks"], "a count the journal lost is zero")
	AssertEqual("0", Row["mouse_scrolls"], "a count that is no number is zero")
	AssertEqual("NULL", Row["battery_level"], "a level that is no number is unknown")
	AssertEqual("NULL", Row["wpm"])
}
Test("Event rows: a typing row stores each field, and what is missing as missing (event-rows)",
	JournalHome_Run.Bind(_KER_Typing))

_KER_Switches(Home) {
	_KER_Holds(_KER_Stored("events_app_switch", Map("type", "app_switch", "prev_app", "a", "next_app", "b",
		"duration_ms", 9)), Map("prev_app", "'a'", "next_app", "'b'", "duration_ms", "9"))
	_KER_Holds(_KER_Stored("events_app_switch", Map("type", "app_switch")), Map("duration_ms", "0"))
	_KER_Holds(_KER_Stored("events_window_switch", Map("type", "window_switch", "app", "a", "prev_title", "p",
		"next_title", "n", "duration_ms", 9)), Map("app", "'a'", "prev_title", "'p'", "next_title", "'n'",
		"duration_ms", "9"))
	_KER_Holds(_KER_Stored("events_window_switch", Map("type", "window_switch")),
		Map("app", "'Unknown'", "duration_ms", "0"))
	_KER_Holds(_KER_Stored("events_shortcut", Map("type", "shortcut", "app", "a", "key", "Ctrl+C")),
		Map("app", "'a'", "key", "'Ctrl+C'"))
	_KER_Holds(_KER_Stored("events_shortcut", Map("type", "shortcut")), Map("app", "'Unknown'", "key", "''"))
}
Test("Event rows: a switch and a shortcut store what they say (event-rows)",
	JournalHome_Run.Bind(_KER_Switches))

_KER_System(Home) {
	_KER_Holds(_KER_Stored("events_system", Map("type", "system_event", "action", "lock", "level", 3)),
		Map("action", "'lock'", "metadata_json", "'" . '{"_event_id":7,"level":3}' . "'"))
	_KER_Holds(_KER_Stored("events_system", Map("type", "llm_generation_failed", "reason", "timeout")),
		Map("action", "''", "metadata_json", "'" . '{"_event_id":7,"reason":"timeout"}' . "'"))
}
Test("Event rows: a system event keeps its details apart from its action (event-rows)",
	JournalHome_Run.Bind(_KER_System))

_KER_Sessions(Home) {
	for Kind in ["session_start", "session_end", "idle_start", "idle_end"] {
		_KER_Holds(_KER_Stored("events_session", Map("type", Kind)), Map("kind", "'" . Kind . "'"))
		_KER_Holds(_KER_Stored("events_session", Map("type", Kind, "duration_ms", 0)),
			Map("kind", "'" . Kind . "'", "duration_ms", "0"))
	}
}
Test("Event rows: a session edge has a duration only when one was measured (event-rows)",
	JournalHome_Run.Bind(_KER_Sessions))

_KER_Hotstrings(Home) {
	Kinds := Map("hotstring", "fired", "hotstring_suggested", "suggested", "hotstring_dismissed", "dismissed",
		"hotstring_near_miss", "hotstring_near_miss", "manual_typed_known_trigger", "manual_typed_known_trigger")
	for Type, Kind in Kinds {
		_KER_Holds(_KER_Stored("events_hotstring", Map("type", Type, "app", "a", "trigger", "btw",
			"replacement", "by the way", "h_type", "star", "net_saved_chars", 7)), Map("app", "'a'",
			"kind", "'" . Kind . "'", "trigger", "'btw'", "replacement", "'by the way'", "h_type", "'star'",
			"net_saved_chars", "7"))
		_KER_Holds(_KER_Stored("events_hotstring", Map("type", Type)), Map("app", "'Unknown'",
			"kind", "'" . Kind . "'", "trigger", "''", "replacement", "''"))
		Declared := InStr(KL_BuildInserts(Map("type", Type, "timestamp", _KER_At(), "_event_id", 7))[1],
			KLHotstringUnits.Prefix)
		AssertEqual(Kind = "fired", Declared > 0, "only a fired expansion says how its length is counted")
	}
}
Test("Event rows: an expansion stores its kind, its texts and its saving (event-rows)",
	JournalHome_Run.Bind(_KER_Hotstrings))

_KER_Predictions(Home) {
	Kinds := Map("llm_generation", "generation", "llm_suggested", "suggested", "llm_dismissed", "dismissed",
		"llm_accepted", "accepted")
	for Type, Kind in Kinds {
		_KER_Holds(_KER_Stored("events_llm", Map("type", Type, "app", "a", "context", "c", "prediction", "p",
			"deleted_text", "d", "predictions", ["x"], "all_predictions", ["x", "y"], "chosen_index", 1,
			"deletes", 2, "net_saved_chars", 3, "count", 4, "prompt_tokens", 5, "completion_tokens", 6,
			"total_tokens", 11, "est_cost_usd", 0.5)), Map("app", "'a'", "kind", "'" . Kind . "'",
			"context", "'c'", "prediction", "'p'", "deleted_text", "'d'", "predictions_json", "'" . '["x"]' . "'",
			"all_predictions_json", "'" . '["x","y"]' . "'", "chosen_index", "1", "deletes", "2",
			"net_saved_chars", "3", "count", "4", "prompt_tokens", "5", "completion_tokens", "6",
			"total_tokens", "11", "est_cost_usd", "0.5"))
		_KER_Holds(_KER_Stored("events_llm", Map("type", Type)), Map("app", "'Unknown'", "kind", "'" . Kind . "'"))
		Row := _KER_Stored("events_llm", Map("type", Type, "predictions", []))
		AssertEqual("'[]'", Row["predictions_json"], "an empty list is not a missing one")
	}
}
Test("Event rows: a prediction stores its texts, counts and cost (event-rows)",
	JournalHome_Run.Bind(_KER_Predictions))

_KER_KindTables(Home) {
	Tables := Map(
		"events_window_topo", ["window_resize", "window_move", "window_state_change", "monitor_focus_change",
			"virtual_desktop_switch"],
		"events_mouse", ["mouse_click", "mouse_drag", "mouse_scroll", "mouse_idle_park"],
		"events_av", ["volume_change", "screen_recording_start", "screen_recording_end"],
		"events_network", ["network_change", "internet_up", "internet_down", "vpn_connected", "vpn_disconnected"],
		"events_clipboard", ["clipboard_copy", "clipboard_paste", "paste_burst"],
		"events_roi", ["roi_snapshot", "new_trigger_candidate", "trigger_halflife"])
	Meta := "'" . '{"_event_id":7,"size":3}' . "'"
	for Table, Types in Tables {
		for Type in Types {
			_KER_Holds(_KER_Stored(Table, Map("type", Type, "app", "a", "size", 3)),
				Map("kind", "'" . Type . "'", "app", "'a'", "meta_json", Meta))
			AssertEqual("'Unknown'", _KER_Stored(Table, Map("type", Type))["app"])
		}
	}
	_KER_Holds(_KER_Stored("events_ergo", Map("type", "ergo_event", "kind", "break", "app", "a", "size", 3)),
		Map("kind", "'break'", "app", "'a'", "meta_json", Meta))
	_KER_Holds(_KER_Stored("events_ergo", Map("type", "ergo_event", "app", "a", "size", 3)),
		Map("kind", "''", "app", "'a'", "meta_json", Meta))
}
Test("Event rows: the other events store their kind, app and details (event-rows)",
	JournalHome_Run.Bind(_KER_KindTables))

_KER_Identities(Home) {
	First := Map("type", "shortcut", "timestamp", _KER_At())
	AssertEqual(100, KL_AssignStableEventId(First))
	AssertEqual(100, First["_event_id"])
	AssertEqual(100, KL_AssignStableEventId(First), "an identity is given once")
	AssertEqual(101, Keystats.next_event_id)
	for Bad in [0, -1, "5", 1.0]
		_KER_Refuses(ValueError, KL_AssignStableEventId.Bind(Map("_event_id", Bad)), "must be a positive integer")
	_KER_Refuses(TypeError, () => KL_AssignStableEventId([]), "must be a Map")
	for Bad in [0, -1, "x"] {
		Keystats.next_event_id := Bad
		_KER_Refuses(ValueError, () => KL_AllocEventId(), "positive signed integer")
		AssertEqual(Bad, Keystats.next_event_id)
	}
	AssertEqual(1, KL_AssignStableEventId(Map("_event_id", 1)), "the first identity is one")
	Keystats.next_event_id := 1
	AssertEqual(1, KL_AllocEventId())
	AssertEqual(0, KL_BuildInserts(Map("type", "unheard_of", "timestamp", _KER_At())).Length)
}
Test("Event rows: an identity is positive, given once and never invented (event-rows)",
	JournalHome_Run.Bind(_KER_Identities))

_KER_Refuses(Kind, Callback, Reason) {
	Failure := 0
	try Callback.Call()
	catch Any as Err
		Failure := Err
	AssertTrue(Failure is Kind, Reason . ": expected a " . Kind.Prototype.__Class . ", got " . (Failure is Error ? Type(Failure) . " " . Failure.Message : "none"))
	AssertContains(Failure.Message, Reason)
}

_KER_Json(Home) {
	AssertEqual("'{}'", KL_SqlJson(""), "no detail is an empty object")
	AssertEqual("'" . '{"a":"it' . "''" . 's"}' . "'", KL_SqlJson(Map("a", "it's")))
	AssertEqual("d", KL_GetMap(Map("a", 1), "b", "d"))
	AssertEqual("d", KL_GetMap("text", "b", "d"), "what is no record holds nothing")
	AssertEqual("", KL_GetMap(Map(), "b"))
}
Test("Event rows: missing details are said, not guessed (event-rows)", JournalHome_Run.Bind(_KER_Json))
