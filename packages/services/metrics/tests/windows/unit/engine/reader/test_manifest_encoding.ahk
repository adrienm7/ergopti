; tests/unit/metrics/engine/reader/test_manifest_encoding.ahk

; ==============================================================================
; MODULE: Encoded Manifest Text Tests
; DESCRIPTION:
; The exact manifest text of a small store: hours, slots, titles and merged
; error histograms under their day and app, and the time of the app in front.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

; Runs a body over a real schema with no app in front.
_KME_Run(Body) {
	Saved := [KLHook.prev_app, KLHook.app_entered_at, KLHook.last_tick, KLRForegroundProjection.worker_snapshot]
	Db := ReaderStore_Open()
	try {
		KLHook.prev_app := "", KLRForegroundProjection.worker_snapshot := 0
		AssertTrue(KLR_LoadSchema(Db))
		Body.Call(Db)
	} finally {
		KLHook.prev_app := Saved[1], KLHook.app_entered_at := Saved[2], KLHook.last_tick := Saved[3]
		KLRForegroundProjection.worker_snapshot := Saved[4]
		SQLite_Close(Db)
	}
}

; One hourly or five-minute row: device, day, app, bin, c, e, es, em, histogram.
_KME_Hour(Db, Fields*) {
	Slot := InStr(Fields[4], ":")
	AssertTrue(SQLite_Exec(Db, "INSERT INTO agg_app_day_" . (Slot ? "hourly_min5" : "hourly") . " (device_id,date,app,"
		. (Slot ? "slot" : "hour") . ",c,e,es," . (Slot ? "" : "em,") . "e_buckets_json) VALUES ('" . Fields[1] . "','" . Fields[2] . "','"
		. Fields[3] . "','" . Fields[4] . "'," . Fields[5] . "," . Fields[6] . "," . Fields[7] . ","
		. (Slot ? "" : Fields[8] . ",") . "'" . Fields[9] . "');"))
}

_KME_Title(Db, Device, Day, App, Title, Count, Ms) {
	AssertTrue(SQLite_Exec(Db, "INSERT INTO agg_app_day_titles (device_id,date,app,title,c,ms) VALUES ('" . Device . "','" . Day
		. "','" . App . "'," . SQLite_Q(Title) . "," . Count . "," . Ms . ");"))
}

_KME_Series(Db) {
	for Row in [["pc", "2026-03-04", "a.exe", "09", 5, 2, 1, 1, '{"1000":2}'], ["mac", "2026-03-04", "a.exe", "09", 7, 3, 0, 3, '{"1000":2}'],
		["nas", "2026-03-04", "a.exe", "09", 1, 1, 0, 1, '{"2000":1,"1000":10}'], ["pc", "2026-03-04", "a.exe", "10", 4, 0, 0, 0, "{}"],
		["pc", "2026-03-04", "b.exe", "09", 9, 0, 0, 0, ""], ["pc", "2026-03-05", "a.exe", "09", 6, 1, 0, 1, '{"3000":1}'],
		["pc", "2026-03-06", "a.exe", "09", 8, 0, 0, 0, "{}"],
		["pc", "2026-03-04", "a.exe", "09:35", 5, 2, 1, 0, '{"1000":2}'], ["mac", "2026-03-04", "a.exe", "09:35", 7, 3, 0, 0, '{"1000":4}']]
		_KME_Hour(Db, Row*)
	AssertEqual('{2026-03-04:{a.exe:{"09":{"c":13,"e":6,"es":1,"em":5,"e_buckets":{"1000":14,"2000":1}},'
		. '"10":{"c":4,"e":0,"es":0,"em":0,"e_buckets":{}}} b.exe:{"09":{"c":9,"e":0,"es":0,"em":0,"e_buckets":{}}}}'
		. ' 2026-03-05:{a.exe:{"09":{"c":6,"e":1,"es":0,"em":1,"e_buckets":{"3000":1}}}}'
		. ' 2026-03-06:{a.exe:{"09":{"c":8,"e":0,"es":0,"em":0,"e_buckets":{}}}}}',
		_WKB_Text(KLR_EncodedTimeSeries(Db, false, "")), "the devices of one hour are one row")
	AssertEqual('{2026-03-04:{a.exe:{"09:35":{"c":12,"e":5,"es":1,"e_buckets":{"1000":6}}}}}',
		_WKB_Text(KLR_EncodedTimeSeries(Db, true, "")), "slots have rows of their own")
	AssertEqual('{2026-03-05:{a.exe:{"09":{"c":6,"e":1,"es":0,"em":1,"e_buckets":{"3000":1}}}}}',
		_WKB_Text(KLR_EncodedTimeSeries(Db, false, " WHERE date = '2026-03-05'")), "a range keeps its own days")
}
Test("Encoded manifest: the devices of one hour are added together (manifest-encoding-series)", _KME_Run.Bind(_KME_Series))

_KME_AppHours(Db) {
	_KME_Hour(Db, "pc", "2026-03-04", "a.exe", "09", 5, 0, 0, 0, "{}")
	for Row in [["09:20:00.000", "a.exe", 1800000], ["10:10:00.000", "b.exe", 600000], ["12:05:00.000", "a.exe", 600000]]
		AssertTrue(SQLite_Exec(Db, "INSERT INTO events_app_switch (device_id,id,ts,date,prev_app,next_app,duration_ms) VALUES ('pc'," . A_Index
			. ",'2026-03-04 " . Row[1] . "','2026-03-04','" . Row[2] . "','c.exe'," . Row[3] . ");"))
	Empty := '"c":0,"e":0,"es":0,"em":0,"e_buckets":{},"time_ms":'
	AssertEqual('{2026-03-04:{a.exe:{"09":{"c":5,"e":0,"es":0,"em":0,"e_buckets":{},"time_ms":1200000},"08":{' . Empty . '600000},"11":{'
		. Empty . '300000},"12":{' . Empty . '300000}} b.exe:{"10":{' . Empty . '600000}}}}',
		_WKB_Text(KLR_EncodedTimeSeries(Db, false, "")), "a stay is cut at the hours, typed in or not")
	Read := KLR_ReadManifest(Db)["2026-03-04"]
	for Expected in [["a.exe", "08", 600000, 0], ["a.exe", "09", 1200000, 5], ["a.exe", "12", 300000, 0], ["b.exe", "10", 600000, 0]] {
		Bin := Read[Expected[1]]["hourly"][Expected[2]]
		AssertEqual(Expected[3] . " " . Expected[4], Bin["time_ms"] . " " . Bin["c"], "the manifest in memory holds the same hours")
	}
}
Test("Encoded manifest: the time in front goes to the hours it was spent in (manifest-app-hours)", _KME_Run.Bind(_KME_AppHours))

_KME_RefusedHistogram(Db) {
	_KME_Hour(Db, "pc", "2026-03-04", "a.exe", "09", 5, 2, 0, 2, '{"1000":2}')
	_KME_Hour(Db, "mac", "2026-03-04", "a.exe", "09", 7, 3, 0, 3, "broken")
	_KME_Hour(Db, "mac", "2026-03-04", "a.exe", "10", 1, 1, 0, 1, "broken")
	Labels := []
	Refuse(Target, Raw, Label) {
		Labels.Push(Label)
		if Raw = "broken" {
			Target["9"] := 9
			return false
		}
		return KLR_MergeJsonNumberMap(Target, Raw, Label)
	}
	AssertEqual('{2026-03-04:{a.exe:{"09":{"c":12,"e":5,"es":0,"em":5,"e_buckets":{"1000":2}},'
		. '"10":{"c":1,"e":1,"es":0,"em":1,"e_buckets":{}}}}}', _WKB_Text(KLR_EncodedTimeSeries(Db, false, "", Refuse)),
		"an unreadable histogram adds no bucket and costs no key press")
	AssertEqual("[hourly error buckets hourly error buckets hourly error buckets]", _WKB_Text(Labels))
	_KME_Hour(Db, "pc", "2026-03-04", "a.exe", "09:35", 5, 2, 0, 0, '{"1000":2}')
	Labels := []
	KLR_EncodedTimeSeries(Db, true, "", Refuse)
	AssertEqual("[five-minute error buckets]", _WKB_Text(Labels), "a diagnostic names the table it is about")
}
Test("Encoded manifest: an unreadable histogram costs only itself (manifest-encoding-refused-histogram)",
	_KME_Run.Bind(_KME_RefusedHistogram))

_KME_Titles(Db) {
	_KME_Title(Db, "pc", "2026-03-04", "a.exe", "Doc", 2, 30)
	_KME_Title(Db, "mac", "2026-03-04", "a.exe", "Doc", 1, 12)
	_KME_Title(Db, "pc", "2026-03-04", "b.exe", 'x"' . Chr(0x2028) . "y" . Chr(0x2029), 0, 5)
	_KME_Title(Db, "pc", "2026-03-05", "a.exe", "Doc", 7, 0)
	AssertEqual('{2026-03-04:{a.exe:{"Doc":{"c":3,"ms":42}} b.exe:{"x\"\u2028y\u2029":{"c":0,"ms":5}}}'
		. ' 2026-03-05:{a.exe:{"Doc":{"c":7,"ms":0}}}}', _WKB_Text(KLR_EncodedTitles(Db, "")))
	AssertEqual('{2026-03-05:{a.exe:{"Doc":{"c":7,"ms":0}}}}', _WKB_Text(KLR_EncodedTitles(Db, " WHERE date >= '2026-03-05'")))
}
Test("Encoded manifest: a title's devices are added, its text escaped (manifest-encoding-titles)", _KME_Run.Bind(_KME_Titles))

_KME_Cells() {
	Cell := Map("chars", 3, "win_titles", Map("old", 1))
	AssertEqual('{"chars":3,"win_titles":{"Doc":1}}', KLR_EncodeManifestCell(Cell, '{"Doc":1}'))
	AssertFalse(Cell.Has("win_titles"), "the encoded titles replace the cell's own")
	AssertEqual('{"chars":3}', KLR_EncodeManifestCell(Cell, '{"Doc":1}'), "a system cell takes no title")
}
Test("Encoded manifest: a cell takes its titles only when it has some (manifest-encoding-cells)", _KME_Cells)

; The members of one app cell the encoded reader adds, as text.
_KME_Tail(Json, After) {
	return SubStr(Json, InStr(Json, After, true))
}

_KME_WholeManifest(Db) {
	Index := "none"
	AssertEqual("{}", KLR_BuildManifestJson(0, , , &Index))
	AssertEqual("{}", _WKB_Text(Index), "no store has no member")
	AssertEqual("{}", KLR_BuildManifestJson(Db, , , &Index), "nor has an empty one")
	_KME_Hour(Db, "pc", "2026-03-04", "a.exe", "09", 5, 0, 0, 0, "{}")
	_KME_Hour(Db, "pc", "2026-03-04", "b.exe", "09:35", 6, 0, 0, 0, "{}")
	_KME_Title(Db, "pc", "2026-03-04", "c.exe", "Doc", 1, 2)
	_KME_Title(Db, "pc", "2026-03-05", "~a.exe", "Mail", 3, 4)
	AssertTrue(SQLite_Exec(Db, "INSERT INTO agg_system_day (device_id,date,wifi_changes) VALUES ('pc','2026-03-05',2);"))
	Json := KLR_BuildManifestJson(Db, , , &Index)
	AssertEqual("{2026-03-04:{a.exe:1 b.exe:1 c.exe:1} 2026-03-05:{_system:1 ~~a.exe:1}}", _WKB_Text(Index))
	Decoded := JsonParse(Json)
	Hour := "{c:5 e:0 e_buckets:{} em:0 es:0}", Slot := "{c:6 e:0 e_buckets:{} es:0}"
	for Sample in [["2026-03-04", "a.exe", "{09:" . Hour . "}", "{}", "{}"], ["2026-03-04", "b.exe", "{}", "{09:35:" . Slot . "}", "{}"],
		["2026-03-04", "c.exe", "{}", "{}", "{Doc:{c:1 ms:2}}"], ["2026-03-05", "~~a.exe", "{}", "{}", "{Mail:{c:3 ms:4}}"]] {
		Cell := Decoded[Sample[1]][Sample[2]]
		AssertEqual(Sample[3] . Sample[4] . Sample[5], _WKB_Text(Cell["hourly"]) . _WKB_Text(Cell["hourly_min5"]) . _WKB_Text(Cell["win_titles"]),
			"the series of " . Sample[2])
		AssertEqual(0, Cell["chars"], "an app known by its series alone still has every counter")
	}
	for Member in ['"hourly":', '"hourly_min5":', '"win_titles":']
		AssertEqual(4, _KME_Times(Json, Member), "each app cell holds " . Member . " once")
	AssertEqual(2, Decoded["2026-03-05"]["_system"]["wifi_changes"])
	AssertFalse(Decoded["2026-03-05"]["_system"].Has("hourly"), "the machine has no typing hours")
	AssertEqual("{", SubStr(Json, 1, 1))
	AssertEqual(1, KLR_BuildManifestJson(Db, "2026-03-05", "2026-03-05", &Index) == "{" . _KME_Tail(Json, '"2026-03-05":'),
		"a chosen day reads the same text")
	AssertEqual("{2026-03-05:{_system:1 ~~a.exe:1}}", _WKB_Text(Index))
}
_KME_Times(Text, Needle) {
	StrReplace(Text, Needle, "", true, &Times)
	return Times
}
Test("Encoded manifest: each day and app has its counters, hours and titles once (manifest-encoding-whole)",
	_KME_Run.Bind(_KME_WholeManifest))

_KME_AppInFront(Db) {
	KLHook.prev_app := "front.exe", KLHook.app_entered_at := 1000, KLHook.last_tick := 4000
	; Read again when midnight passes between the clock and the manifest.
	loop {
		Today := FormatTime(A_Now, "yyyy-MM-dd")
		Json := KLR_BuildManifestJson(Db, , , &Index, 5000)
	} until Today == FormatTime(A_Now, "yyyy-MM-dd")
	Cell := JsonParse(Json)[Today]["front.exe"]
	AssertEqual("4000{}{}{}", Cell["app_time_ms"] . _WKB_Text(Cell["hourly"]) . _WKB_Text(Cell["hourly_min5"]) . _WKB_Text(Cell["win_titles"]),
		"the app in front is credited up to the given instant")
	AssertEqual("{" . Today . ":{front.exe:1}}", _WKB_Text(Index))
	AssertEqual("{}", KLR_BuildManifestJson(Db, , "2020-01-01", , 5000), "a past range has no app in front")
	AssertEqual("{}", KLR_BuildManifestJson(Db, "2999-01-01", , , 5000), "nor has a future one")
}
Test("Encoded manifest: today includes the app in front (manifest-encoding-foreground)", _KME_Run.Bind(_KME_AppInFront))
