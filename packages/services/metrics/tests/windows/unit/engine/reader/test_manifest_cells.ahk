; tests/unit/metrics/engine/reader/test_manifest_cells.ahk

; ==============================================================================
; MODULE: Manifest Cell Tests
; DESCRIPTION:
; Every counter of the dashboard manifest under its own day and app: what two
; devices add, what they only keep the record of, and what a damaged histogram
; costs.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

; Stores one app-day row of a device.
_KMC_Put(Db, Table, Device, Fields*) {
	ReaderStore_Put(Db, Table, "device_id", Device, "date", "2026-03-04", "app", "a.exe", Fields*)
}

; The named fields of the one cell, "a b c".
_KMC_Fields(Db, Names*) {
	Cell := KLR_ReadManifest(Db)["2026-03-04"]["a.exe"]
	Text := ""
	for Name in Names
		Text .= (A_Index > 1 ? " " : "") . _WKB_Text(Cell[Name])
	return Text
}





; ============================
; ============================
; ======= 1/ The whole =======
; ============================
; ============================

_KMC_EmptyCell(Db, Lines) {
	AssertEqual("{}", _WKB_Text(KLR_ReadManifest(0)))
	AssertEqual("{}", _WKB_Text(KLR_ReadManifest(Db)))
	_KMC_Put(Db, "agg_app_day_titles", "pc", "title", "Doc", "c", 1, "ms", 2)
	Zeros := Map()
	for Name in ["app_time_ms", "auto_repeat_count", "bs_total", "burst_count_total", "burst_inter_delay_count", "burst_inter_delay_sum",
		"burst_inter_delay_sumsq", "burst_max_chars", "burst_max_cpm", "cascade_count_total", "cascade_max_len", "char_digit", "char_letter",
		"char_other", "char_punct", "char_space", "chars", "hs_chars", "hs_input_chars", "hs_suggested", "hs_triggers", "llm_chars",
		"llm_input_chars", "llm_suggested", "llm_triggers", "pauses", "recovery_time_count", "recovery_time_sum_ms", "same_finger_streak_max",
		"same_hand_streak_max", "session_count_total", "session_longest_chars", "session_longest_ms", "session_total_active_ms", "think_time", "time"]
		Zeros[Name] := 0
	for Name in ["category", "first_typed_min", "last_typed_min"]
		Zeros[Name] := ""
	for Name in ["burst_length_buckets", "credited_buckets", "hourly", "hourly_min5", "hs_input_credited_buckets", "hs_input_time_buckets", "kc_hold",
		"layouts_seen", "llm_input_credited_buckets", "llm_input_time_buckets", "media_hold", "media_keys", "time_buckets"]
		Zeros[Name] := Map()
	Zeros["session_durations"] := [], Zeros["win_titles"] := Map("Doc", Map("c", 1, "ms", 2))
	AssertEqual("{2026-03-04:{a.exe:" . _WKB_Text(Zeros) . "}}", _WKB_Text(KLR_ReadManifest(Db)), "an app known by one table has every other counter at zero")
	AssertEqual("{}", _WKB_Text(KLR_ReadManifestBase(Db, "", "", false)), "titles may be left to the encoded answer")
	AssertEqual(1, KLR_ReadManifestBase(Db).Count)
}
Test("Manifest: an app known by one table has every counter (manifest-empty-cell)", ReaderStore_Run.Bind(_KMC_EmptyCell))

_KMC_Range(Db, Lines) {
	for Day in ["2026-03-03", "2026-03-04", "2026-03-05"]
		for App in ["a.exe", "_system", "_sys", "~x"] {
			ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", Day, "app", App, "chars", 1)
			ReaderStore_Put(Db, "agg_app_day_hourly", "device_id", "pc", "date", Day, "app", App, "hour", "09", "c", 1)
			ReaderStore_Put(Db, "agg_app_day_hourly_min5", "device_id", "pc", "date", Day, "app", App, "slot", "09:35", "c", 1)
		}
	Days(Start, End) {
		Text := ""
		for Day, Apps in KLR_ReadManifest(Db, Start, End) {
			Text .= SubStr(Day, -1)
			AssertEqual("a.exe ~_sys ~_system ~~x ", _KMC_Names(Apps), "a real app never takes the machine's name")
			for , Cell in Apps
				AssertEqual("1 1 1", Cell["chars"] . " " . Cell["hourly"]["09"]["c"] . " " . Cell["hourly_min5"]["09:35"]["c"])
		}
		return Text
	}
	AssertEqual("345 45 34 4 ", Days("", "") . " " . Days("2026-03-04", "") . " " . Days("", "2026-03-04") . " " . Days("2026-03-04", "2026-03-04")
		. " " . Days("2026-04-01", ""))
	for App in ["a.exe", "_system", "_sys", "~x", "~", ""]
		AssertEqual(App, KLR_ManifestAppLabel(KLR_ManifestAppKey(App)))
	AssertEqual("_System", KLR_ManifestAppKey("_System"), "the reserved names are exact")
}
_KMC_Names(Apps) {
	Text := ""
	for App in Apps
		Text .= App . " "
	return Text
}
Test("Manifest: a range keeps its days and every app its name (manifest-range)", ReaderStore_Run.Bind(_KMC_Range))





; ===========================
; ===========================
; ======= 2/ Day rows =======
; ===========================
; ===========================

_KMC_AppDay(Db, Lines) {
	Columns := ["chars", "pauses", "time_ms", "think_time_ms", "hs_chars", "llm_chars", "hs_triggers", "llm_triggers", "hs_suggested", "llm_suggested",
		"hs_input_chars", "llm_input_chars", "app_time_ms"]
	for Device, Factor in Map("pc", 1, "mac", 100) {
		Fields := ["category", Device = "pc" ? "dev" : "web"]
		for Column in Columns
			Fields.Push(Column, A_Index * Factor)
		_KMC_Put(Db, "agg_app_day", Device, Fields*)
	}
	AssertEqual("101 202 303 404 505 606 707 808 909 1010 1111 1212 1313 web", _KMC_Fields(Db, "chars", "pauses", "time", "think_time", "hs_chars", "llm_chars",
		"hs_triggers", "llm_triggers", "hs_suggested", "llm_suggested", "hs_input_chars", "llm_input_chars", "app_time_ms", "category"))
	for Device, Factor in Map("pc", 1, "mac", 100) {
		_KMC_Put(Db, "agg_app_day_buckets", Device, "bucket_ms", 1000, "time_sum", Factor, "credited", 2 * Factor, "hs_input_time_sum", 3 * Factor,
			"hs_input_credited", 4 * Factor, "llm_input_time_sum", 5 * Factor, "llm_input_credited", 6 * Factor)
		_KMC_Put(Db, "agg_app_day_layouts", Device, "layout", "fr", "count", 7 * Factor)
		_KMC_Put(Db, "agg_app_day_kc_hold", Device, "keycode", 16, "sum_ms", Factor, "count", 2 * Factor, "max_ms", 3 * Factor, "tap_count", 4 * Factor, "hold_count", 5 * Factor)
		_KMC_Put(Db, "agg_app_day_titles", Device, "title", "Doc", "c", Factor, "ms", 2 * Factor)
		_KMC_Put(Db, "agg_app_day_chars_class", Device, "letter", Factor, "digit", 2 * Factor, "punct", 3 * Factor, "space", 4 * Factor, "other", 5 * Factor,
			"first_typed_min", Device = "pc" ? "09:35" : "08:00", "last_typed_min", Device = "pc" ? "18:00" : "12:00")
		_KMC_Put(Db, "agg_app_day_errors", Device, "bs_total", Factor, "cascade_count", 2 * Factor, "cascade_max_len", 3 * Factor, "recovery_sum_ms", 4 * Factor, "recovery_count", 5 * Factor)
		_KMC_Put(Db, "agg_app_day_ergo", Device, "same_finger_streak_max", Factor, "same_hand_streak_max", 2 * Factor, "auto_repeat_count", 3 * Factor)
	}
	_KMC_Put(Db, "agg_app_day_buckets", "pc", "bucket_ms", 2000, "time_sum", 9, "credited", 8)
	AssertEqual("{1000:101 2000:9} {1000:202 2000:8} {1000:303 2000:0} {1000:404 2000:0} {1000:505 2000:0} {1000:606 2000:0}", _KMC_Fields(Db, "time_buckets", "credited_buckets",
		"hs_input_time_buckets", "hs_input_credited_buckets", "llm_input_time_buckets", "llm_input_credited_buckets"))
	AssertEqual("{fr:707} {16:{hold:505 m:300 n:202 s:101 tap:404}} {Doc:{c:101 ms:202}}", _KMC_Fields(Db, "layouts_seen", "kc_hold", "win_titles"), "a hold's record is not a sum")
	AssertEqual("101 202 303 404 505 08:00 18:00", _KMC_Fields(Db, "char_letter", "char_digit", "char_punct", "char_space", "char_other", "first_typed_min", "last_typed_min"))
	AssertEqual("101 202 300 404 505", _KMC_Fields(Db, "bs_total", "cascade_count_total", "cascade_max_len", "recovery_time_sum_ms", "recovery_time_count"))
	AssertEqual("100 200 303", _KMC_Fields(Db, "same_finger_streak_max", "same_hand_streak_max", "auto_repeat_count"))
}
Test("Manifest: two devices are added, their records compared (manifest-day-rows)", ReaderStore_Run.Bind(_KMC_AppDay))

_KMC_Records(Db, Lines) {
	for Row in [["pc", 1, 10.5, 5, 1, 2, 3, '{"5":1}'], ["mac", 2, 20.5, 4, 10, 20, 30, '{"5":1}'], ["nas", 4, 5.5, 9, 100, 200, 300, '{"5":2,"10":1}'], ["old", 8, 1.5, 1, 0, 0, 0, "broken"]]
		_KMC_Put(Db, "agg_app_day_burst", Row[1], "count_total", Row[2], "max_cpm", Row[3], "max_chars", Row[4], "inter_delay_count", Row[5],
			"inter_delay_sum", Row[6], "inter_delay_sumsq", Row[7], "length_buckets_json", Row[8])
	AssertEqual("15 20.5 9 111 222 333 {10:1 5:4}", _KMC_Fields(Db, "burst_count_total", "burst_max_cpm", "burst_max_chars", "burst_inter_delay_count",
		"burst_inter_delay_sum", "burst_inter_delay_sumsq", "burst_length_buckets"), "two equal histograms count twice, a broken one not at all")
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "[ERROR] [KLReader] Invalid burst length buckets JSON ignored: ")
	for Row in [["pc", 1, 100, 7, 1000, "[5,6]"], ["mac", 2, 90, 9, 2000, "[7]"], ["nas", 4, 110, 8, 4000, "[]"]]
		_KMC_Put(Db, "agg_app_day_session", Row[1], "count_total", Row[2], "longest_ms", Row[3], "longest_chars", Row[4], "total_active_ms", Row[5], "durations_json", Row[6])
	Cell := KLR_ReadManifest(Db)["2026-03-04"]["a.exe"]
	Total := 0
	for Duration in Cell["session_durations"]
		Total += Duration
	AssertEqual("7 110 9 7000 3 18", Cell["session_count_total"] . " " . Cell["session_longest_ms"] . " " . Cell["session_longest_chars"] . " "
		. Cell["session_total_active_ms"] . " " . Cell["session_durations"].Length . " " . Total)
}
Test("Manifest: bursts and sessions keep their records and add the rest (manifest-records)", ReaderStore_Run.Bind(_KMC_Records))

_KMC_Hours(Db, Lines) {
	for Row in [["pc", "09", 1, 2, 3, 4, '{"1000":1}'], ["mac", "09", 10, 20, 30, 40, '{"1000":1}'], ["nas", "09", 100, 200, 300, 400, '{"1000":5,"2000":1}'], ["pc", "10", 5, 0, 0, 0, "{}"]] {
		_KMC_Put(Db, "agg_app_day_hourly", Row[1], "hour", Row[2], "c", Row[3], "e", Row[4], "em", Row[5], "es", Row[6], "e_buckets_json", Row[7])
		_KMC_Put(Db, "agg_app_day_hourly_min5", Row[1], "slot", Row[2] . ":00", "c", Row[3], "e", Row[4], "es", Row[6], "e_buckets_json", Row[7])
	}
	AssertEqual("{09:{c:111 e:222 e_buckets:{1000:7 2000:1} em:333 es:444} 10:{c:5 e:0 e_buckets:{} em:0 es:0}}"
		. " {09:00:{c:111 e:222 e_buckets:{1000:7 2000:1} es:444} 10:00:{c:5 e:0 e_buckets:{} es:0}}", _KMC_Fields(Db, "hourly", "hourly_min5"))
	SQLite_Exec(Db, "UPDATE agg_app_day_hourly SET e_buckets_json='[1]' WHERE hour='10';UPDATE agg_app_day_hourly_min5 SET e_buckets_json='[1]' WHERE slot='10:00';")
	KLR_ReadManifest(Db)
	AssertEqual(2, Lines.Length)
	AssertContains(Lines[1], "Invalid hourly error buckets JSON shape ignored; expected an object.")
	AssertContains(Lines[2], "Invalid five-minute error buckets JSON shape ignored; expected an object.")
}
Test("Manifest: the devices of an hour or a slot are added (manifest-hours)", ReaderStore_Run.Bind(_KMC_Hours))

_KMC_Machine(Db, Lines) {
	for Device, Next in Map("pc", Map("b.exe", 1, "c.exe", 2), "mac", Map("b.exe", 10))
		for App, Count in Next
			ReaderStore_Put(Db, "agg_app_day_switches_to", "device_id", Device, "date", "2026-03-04", "app_from", "a.exe", "app_to", App, "count", Count)
	AssertEqual("{b.exe:11 c.exe:2}", _KMC_Fields(Db, "switches_to"))
	AssertEqual(1, KLR_ReadManifest(Db)["2026-03-04"].Count, "an app only switched to has no cell")
	Columns := ["wifi_changes", "space_switches", "battery_sum", "battery_count", "audio_muted_ms", "locked_ms", "sleep_ms", "awake_ms", "passive_count", "night_wake_count"]
	for Device, Factor in Map("pc", 1, "mac", 100) {
		Fields := []
		for Column in Columns
			Fields.Push(Column, A_Index * Factor)
		ReaderStore_Put(Db, "agg_system_day", "device_id", Device, "date", "2026-03-05", "battery_min", 10 * Factor, "battery_max", 20 * Factor, Fields*)
	}
	ReaderStore_Put(Db, "agg_system_day", "device_id", "desk", "date", "2026-03-05", "battery_min", 1, "battery_max", 9999, "battery_count", 0)
	ReaderStore_Put(Db, "agg_system_day", "device_id", "desk", "date", "2026-03-06", "battery_min", 1, "battery_max", 9999, "battery_count", 0, "wifi_changes", 3)
	Manifest := KLR_ReadManifest(Db)
	AssertEqual("{_system:{audio_muted_ms:505 awake_ms:808 battery_count:404 battery_max:2000 battery_min:10 battery_sum:303 locked_ms:606 night_wake_count:1010"
		. " passive_count:909 sleep_ms:707 space_switches:202 wifi_changes:101}}", _WKB_Text(Manifest["2026-03-05"]))
	AssertEqual("3 0 0", Manifest["2026-03-06"]["_system"]["wifi_changes"] . " " . Manifest["2026-03-06"]["_system"].Has("battery_min") . " "
		. Manifest["2026-03-06"]["_system"].Has("battery_max"), "a machine without a battery invents none")
}
Test("Manifest: the machine has a day of its own (manifest-machine)", ReaderStore_Run.Bind(_KMC_Machine))





; =============================
; =============================
; ======= 3/ Histograms =======
; =============================
; =============================

_KMC_Numbers(Db, Lines) {
	Target := Map("a", 5)
	for Delta in [3, "4", "", "x"]
		KLR_BumpMap(Target, "a", Delta)
	KLR_BumpMap(Target, "b", 2), KLR_BumpMap(Target, "c", "x"), KLR_BumpMap(Target, "d", "")
	AssertEqual("{a:12 b:2 c:0 d:0}", _WKB_Text(Target))
	AssertEqual("5 5 1.5 0 0", KLR_NumberOrZero(5) . " " . KLR_NumberOrZero("0x5") . " " . KLR_NumberOrZero("1.5") . " " . KLR_NumberOrZero("x") . " " . KLR_NumberOrZero(""))
	Target := Map("5", 1)
	for Raw in ["", "{}"]
		AssertEqual(1, KLR_MergeJsonNumberMap(Target, Raw, "test"))
	AssertEqual(1, KLR_MergeJsonNumberMap(Target, '{"5":2,"7":"x"}', "test"))
	AssertEqual(1, KLR_MergeJsonNumberMap(Target, '{"5":2}', "test", 3))
	AssertEqual("{5:9 7:0} 0", _WKB_Text(Target) . " " . Lines.Length)
	List := [1]
	for Raw in ["", "[]", '[2,"3","x",null]']
		AssertEqual(1, KLR_AppendJsonNumberArray(List, Raw, "test"))
	AssertEqual("[1 2 3] 0", _WKB_Text(List) . " " . Lines.Length)
	AssertEqual("Integer", Type(List[3]), "a number written as text is a number again")
}
Test("Manifest: a histogram adds its numbers and nothing else (manifest-numbers)", ReaderStore_Run.Bind(_KMC_Numbers))

_KMC_BrokenHistograms(Db, Lines) {
	Refused(Merge, Raw, Expected) {
		ReaderStore_ForgetLines(Lines)
		Target := Merge == KLR_MergeJsonNumberMap ? Map("k", 1) : [1]
		Before := _WKB_Text(Target)
		AssertEqual("0 " . Before . " 1", Merge(Target, Raw, "the field") . " " . _WKB_Text(Target) . " " . Lines.Length)
		AssertContains(Lines[1], "[ERROR] [KLReader] " . Expected)
	}
	Refused(KLR_MergeJsonNumberMap, "{broken", "Invalid the field JSON ignored: ")
	Refused(KLR_MergeJsonNumberMap, "[1]", "Invalid the field JSON shape ignored; expected an object.")
	Refused(KLR_AppendJsonNumberArray, "[broken", "Invalid the field JSON ignored: ")
	Refused(KLR_AppendJsonNumberArray, '{"a":1}', "Invalid the field JSON shape ignored; expected an array.")
	for Merge, Expected in Map(KLR_MergeJsonNumberMap, "KLR JSON-map target must be a Map.", KLR_AppendJsonNumberArray, "KLR JSON-array target must be an Array.") {
		Message := ""
		try Merge(5, "", "the field")
		catch TypeError as Err
			Message := Err.Message
		AssertEqual(Expected, Message)
	}
}
Test("Manifest: a broken histogram is logged and changes nothing (manifest-broken-histograms)", ReaderStore_Run.Bind(_KMC_BrokenHistograms))
