; tests/unit/metrics/engine/walker/test_walker_events.ahk

; ==============================================================================
; MODULE: Walker Time and Event Tests
; DESCRIPTION:
; Which day, hour and slot an entry belongs to, then the app switches, window
; switches and system events that carry no typed text.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk





; ==================================
; ==================================
; ======= 1/ Day, hour, slot =======
; ==================================
; ==================================

_WTE_LocalTimestamps() {
	Stamp := "2026-03-04 23:30:00.250"
	for Sample in [[Map(), ""], [Map("timestamp", ""), ""], [Map("timestamp", 20260304), ""],
		[Map("timestamp", Stamp), Stamp], [Map("timestamp", Stamp, "utc_offset_min", 0), Stamp],
		[Map("timestamp", Stamp, "utc_offset_min", 60), "2026-03-05 00:30:00.250"],
		[Map("timestamp", Stamp, "utc_offset_min", -90), "2026-03-04 22:00:00.250"],
		[Map("timestamp", "", "utc_offset_min", 60), ""], [Map("timestamp", "soon"), "soon"],
		[Map("timestamp", "soon", "utc_offset_min", 60), ""]]
		AssertEqual(Sample[2], KLW_EntryLocalTimestamp(Sample[1]), "an entry is read in the time its user lived: " . _WKB_Text(Sample[1]))
}
Test("Keystats walker: a row is read in the local time it was typed in (walker-local-timestamp)", _WKB_Run.Bind(_WTE_LocalTimestamps))

_WTE_TimeSlots() {
	Now := "20260710174159"
	for Sample in [["2026-03-04 09:37:05", "2026-03-04 09 09:35"], ["2026-03-04 09:35:00", "2026-03-04 09 09:35"],
		["2026-03-04 09:34:59", "2026-03-04 09 09:30"], ["2026-03-04 00:04:59", "2026-03-04 00 00:00"],
		["2026-03-04 23:59:59", "2026-03-04 23 23:55"], ["", "2026-07-10 17 17:40"], [5, "2026-07-10 17 17:40"],
		["2026-03-04", "2026-03-04 17 17:40"], ["2026-03-04 09", "2026-03-04 09 09:40"], ["2026-03-04 09:xx", "2026-03-04 09 09:00"]] {
		Slot := _KLW_ResolveTypingTime(Sample[1], Now)
		AssertEqual(Sample[2], Slot["date"] . " " . Slot["hour"] . " " . Slot["min5"], "the slot of <" . Sample[1] . ">")
	}
	Before := FormatTime(A_Now, "yyyy-MM-dd HH"), Slot := _KLW_ResolveTypingTime("")
	Actual := Slot["date"] . " " . Slot["hour"]
	AssertTrue(Actual == Before || Actual == FormatTime(A_Now, "yyyy-MM-dd HH"), "without an instant it is now: " . Actual)
}
Test("Keystats walker: a keystroke belongs to its hour and five-minute slot (walker-time-slot)", _WKB_Run.Bind(_WTE_TimeSlots))

_WTE_OffsetMovesTheDay() {
	_WKB_Type(_WKB_Keys("a"), Map("timestamp", "2026-03-04 23:58:00", "utc_offset_min", 60))
	AssertEqual("2026-03-05 00 1", _WKB_Pick("hourly", "date", "hour", "c"))
	AssertEqual("2026-03-05 00:55 1", _WKB_Pick("hourly_min5", "date", "slot", "c"))
	AssertEqual("2026-03-05 1", _WKB_Pick("app_day", "date", "chars"))
}
Test("Keystats walker: the recorded offset decides the day (walker-offset-day)", _WKB_Run.Bind(_WTE_OffsetMovesTheDay))





; ===========================
; ===========================
; ======= 2/ Switches =======
; ===========================
; ===========================

_WTE_AppSwitches() {
	Before := _WKB_Text(KLW.batch)
	KLW_WalkAppSwitch(Map("next_app", "b.exe", "duration_ms", 500, "timestamp", "2026-03-04 10:00:00"))
	AssertEqual(Before, _WKB_Text(KLW.batch), "the first app of a session was left by nobody")
	Leave(From, Next, Duration, Stamp := "2026-03-04 10:00:00") {
		KLW_WalkAppSwitch(Map("prev_app", From, "next_app", Next, "duration_ms", Duration, "timestamp", Stamp))
	}
	Leave("a.exe", "b.exe", 500)
	Leave("a.exe", "b.exe", 30)
	Leave("a.exe", "c.exe", 7)
	Leave("a.exe", "", 1000)
	Leave("b.exe", "a.exe", 9)
	Leave("a.exe", "b.exe", 11, "2026-03-05 00:00:00")
	KLW_WalkAppSwitch(Map("prev_app", "c.exe", "timestamp", "2026-03-04 10:00:00"))
	AssertEqual("{app:a.exe date:2026-03-04 ms:1537}`n{app:b.exe date:2026-03-04 ms:9}`n{app:c.exe date:2026-03-04 ms:0}`n"
		. "{app:a.exe date:2026-03-05 ms:11}", _WKB_Rows(KLW.batch["app_time"]), "the time goes to the app that was left")
	AssertEqual("{app_from:a.exe app_to:b.exe count:2 date:2026-03-04}`n{app_from:a.exe app_to:c.exe count:1 date:2026-03-04}`n"
		. "{app_from:b.exe app_to:a.exe count:1 date:2026-03-04}`n{app_from:a.exe app_to:b.exe count:1 date:2026-03-05}",
		_WKB_Rows(KLW.batch["switches_to"]))
	KLW_ResetBatch()
	Today := KL_Today()
	KLW_WalkAppSwitch(Map("prev_app", "a.exe"))
	AssertTrue(_WKB_Pick("app_time", "date") == Today || _WKB_Pick("app_time", "date") == KL_Today(), "a switch without a time is today's")
}
Test("Keystats walker: an app switch credits the app that was left (walker-app-switches)", _WKB_Run.Bind(_WTE_AppSwitches))

_WTE_WindowSwitches() {
	Before := _WKB_Text(KLW.batch)
	KLW_WalkWindowSwitch(Map("app", _WKB_APP, "duration_ms", 500, "timestamp", "2026-03-04 10:00:00"))
	AssertEqual(Before, _WKB_Text(KLW.batch), "a window without a title has no row")
	for Sample in [["Doc", 500], ["Doc", 20], ["Mail", 3]]
		KLW_WalkWindowSwitch(Map("app", _WKB_APP, "prev_title", Sample[1], "duration_ms", Sample[2], "timestamp", "2026-03-04 10:00:00"))
	KLW_WalkWindowSwitch(Map("prev_title", "Doc", "timestamp", "2026-03-04 10:00:00"))
	AssertEqual("{app:Unknown c:0 date:2026-03-04 ms:0 title:Doc}`n{app:editor.exe c:0 date:2026-03-04 ms:520 title:Doc}`n"
		. "{app:editor.exe c:0 date:2026-03-04 ms:3 title:Mail}", _WKB_Rows(KLW.batch["titles"]))
	_WKB_Type(_WKB_Keys("a"), Map("title", "Doc"))
	AssertEqual("Unknown Doc 0 0|editor.exe Doc 1 520|editor.exe Mail 0 3", _WKB_Pick("titles", "app", "title", "c", "ms"),
		"typing and focus share the title's row")
	KLW_ResetBatch()
	Today := KL_Today()
	KLW_WalkWindowSwitch(Map("prev_title", "Doc"))
	AssertTrue(_WKB_Pick("titles", "date") == Today || _WKB_Pick("titles", "date") == KL_Today(), "a switch without a time is today's")
}
Test("Keystats walker: a window switch credits the title that was left (walker-window-switches)", _WKB_Run.Bind(_WTE_WindowSwitches))





; ================================
; ================================
; ======= 3/ System events =======
; ================================
; ================================

_WTE_System(Action, Extra := unset) {
	Entry := Map("action", Action, "timestamp", "2026-03-04 10:00:00")
	if IsSet(Extra)
		for Key, Value in Extra
			Entry[Key] := Value
	KLW_WalkSystemEvent(Entry)
}

_WTE_Holds() {
	Hold(Code, Duration, Action := "modifier_hold", App := "editor.exe") {
		_WTE_System(Action, Map("keycode", Code, "hold_ms", Duration, "app", App))
	}
	Hold(16, 250)
	Hold(16, 251)
	Hold("16", 40, "karabiner_release")
	Hold(17, 0)
	Hold(16, 900, , "z.exe")
	Hold("Shift", 10)
	Hold("", 10)
	Hold(16, 10, "space_change")
	_WTE_System("modifier_hold", Map("keycode", 18))
	_WTE_System("modifier_hold")
	AssertEqual("{app:Unknown count:1 date:2026-03-04 hold_count:0 keycode:18 max_ms:0 sum_ms:0 tap_count:1}`n"
		. "{app:editor.exe count:3 date:2026-03-04 hold_count:1 keycode:16 max_ms:251 sum_ms:541 tap_count:2}`n"
		. "{app:editor.exe count:1 date:2026-03-04 hold_count:0 keycode:17 max_ms:0 sum_ms:0 tap_count:1}`n"
		. "{app:z.exe count:1 date:2026-03-04 hold_count:1 keycode:16 max_ms:900 sum_ms:900 tap_count:0}",
		_WKB_Rows(KLW.batch["kc_hold"]), "a press is a tap up to the limit and a hold beyond")
	AssertEqual("0 1 0", _WKB_Pick("system_day", "wifi_changes", "space_switches", "passive_count"))
}
Test("Keystats walker: a held key is a tap or a hold, once (walker-holds)", _WKB_Run.Bind(_WTE_Holds))

_WTE_SystemDay() {
	_WTE_System("anything")
	AssertEqual("{audio_muted_ms:0 awake_ms:0 date:2026-03-04 locked_ms:0 night_wake_count:0 passive_count:0 sleep_ms:0"
		. " space_switches:0 wifi_changes:0}", _WKB_Rows(KLW.batch["system_day"]), "an event of no counter only names its day")
	for Action, Times in Map("wifi_change", 2, "space_change", 3, "passive_period", 4)
		loop Times
			_WTE_System(Action)
	_WTE_System("unlock", Map("duration_ms", 100))
	_WTE_System("unlock", Map("duration_ms", 11))
	_WTE_System("unlock")
	_WTE_System("wake", Map("duration_ms", 200))
	_WTE_System("wake", Map("duration_ms", 22))
	_WTE_System("wake")
	AssertEqual("{audio_muted_ms:0 awake_ms:0 date:2026-03-04 locked_ms:111 night_wake_count:0 passive_count:4 sleep_ms:222"
		. " space_switches:3 wifi_changes:2}", _WKB_Rows(KLW.batch["system_day"]))
	_WTE_System("wifi_change", Map("timestamp", "2026-03-05 10:00:00"))
	AssertEqual("2026-03-04 2|2026-03-05 1", _WKB_Pick("system_day", "date", "wifi_changes"))
	KLW_ResetBatch()
	Today := KL_Today()
	KLW_WalkSystemEvent(Map("action", "wake"))
	Row := _WKB_Pick("system_day", "date", "night_wake_count")
	AssertTrue(Row == Today . " 0" || Row == KL_Today() . " 0", "a wake without a time is today's and no night wake: " . Row)
	AssertEqual(0, KLW.batch["kc_hold"].Count)
}
Test("Keystats walker: each system event moves its own counter (walker-system-day)", _WKB_Run.Bind(_WTE_SystemDay))

_WTE_NightWakes() {
	for Stamp, Night in Map("2026-03-04 00:00:00", 1, "2026-03-04 05:59:59.999", 1, "2026-03-04T05:00:00", 1,
		"2026-03-04 06:00:00", 0, "2026-03-04 06:00:01", 0, "2026-03-04 23:59:59", 0, "2026-03-04", 0, "", 0)
		AssertEqual(Night, KLW_IsNightWake(Stamp), "a wake at <" . Stamp . ">")
	_WTE_System("wake", Map("timestamp", "2026-03-04 05:59:59", "duration_ms", 5))
	_WTE_System("unlock", Map("timestamp", "2026-03-04 05:59:59", "duration_ms", 5))
	_WTE_System("sleep", Map("timestamp", "2026-03-04 05:59:59", "duration_ms", 7))
	_WTE_System("wake", Map("timestamp", "2026-03-04 04:59:59", "utc_offset_min", 120, "duration_ms", 6))
	AssertEqual("1 11", _WKB_Pick("system_day", "night_wake_count", "sleep_ms"), "only a wake before six, local time, is a night wake")
}
Test("Keystats walker: a wake before six in the morning is a night wake (walker-night-wake)", _WKB_Run.Bind(_WTE_NightWakes))
