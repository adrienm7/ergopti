; tests/unit/metrics/engine/journal/test_prefetch_foreground.ahk

; ==============================================================================
; MODULE: Foreground Time Tests
; DESCRIPTION:
; When the time still running in the window in front may be added to a read, and
; what makes that promise worthless before the read is shown.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk

; The fields that decide, by the object that holds them.
_PFF_Fields() => [[Keystats, "initialized metrics_dir data_sql_path today_log_offset"], [KLHook, "capture_stopping context_transition context_stop context_observation_head context_observations prev_app prev_title app_entered_at last_tick capture_generation"],
	[KLWatch, "is_session_active last_authorized_tick"], [MetricsFocusCache, "state generation"], [MetricsFilters, "disabled_apps private_browsing secure_field system_auth"]]

; Runs a body with an editor in front since 1000 ms, over the store's own ledger.
_PFF_Run(Body) {
	PrefetchHome_Run(_PFF_Body.Bind(Body))
}
_PFF_Body(Body, Home) {
	Saved := []
	for Entry in _PFF_Fields()
		for Name in StrSplit(Entry[2], " ")
			Saved.Push([Entry[1], Name, Entry[1].%Name%])
	try {
		Home.Ledger := ReaderHome_Ledger(Home, "pc")
		_PFF_Settle(Home)
		Body.Call(Home)
	} finally {
		for Entry in Saved
			Entry[1].%Entry[2]% := Entry[3]
	}
}
; Everything in order: a capture answers.
_PFF_Settle(Home) {
	Keystats.initialized := true, Keystats.metrics_dir := Home.Root, Keystats.data_sql_path := Home.Ledger, Keystats.today_log_offset := 5
	KLHook.capture_stopping := false, KLHook.context_transition := false, KLHook.context_stop := false, KLHook.context_observations := [], KLHook.context_observation_head := 1
	KLHook.prev_app := "a.exe", KLHook.prev_title := "Letter", KLHook.app_entered_at := A_TickCount - 1000, KLHook.last_tick := A_TickCount - 500, KLHook.capture_generation := 7
	KLWatch.is_session_active := false, KLWatch.last_authorized_tick := A_TickCount - 300
	MetricsFocusCache.state := {valid: true, last_at: A_TickCount, hwnd: 1, process_name: "a.exe", title: "Letter", class: "Edit", failure_reason: "", timed_out: false}
	MetricsFilters.disabled_apps := Map(), MetricsFilters.private_browsing := false, MetricsFilters.secure_field := false, MetricsFilters.system_auth := false
}
_PFF_Taken(Home) => IsObject(KLPF_CaptureForegroundProjection(Home.Root)) ? 1 : 0





; =============================
; =============================
; ======= 1/ Taking one =======
; =============================
; =============================

_PFF_Capture(Home) {
	Before := A_TickCount
	Receipt := KLPF_CaptureForegroundProjection(RTrim(Home.Root, "\"))
	AssertTrue(IsObject(Receipt), "an open interval is captured")
	Now := Receipt.Wire.Delete("now")
	AssertTrue(Now >= Before && Now <= A_TickCount)
	AssertEqual(_WKB_Text(Map("app", "a.exe", "origin", KLHook.app_entered_at, "activity", KLHook.last_tick, "day", FormatTime(, "yyyy-MM-dd"), "timeout", 300000)), _WKB_Text(Receipt.Wire))
	AssertEqual(Home.Root . " " . Home.Root . " " . Home.Ledger . " 7 Letter 5", Receipt.Store . " " . Receipt.ResidentRoute . " " . Receipt.Path . " " . Receipt.Generation . " " . Receipt.Title . " " . Receipt.Offset)
	AssertEqual(_WKB_Text(KLR_LedgerSnapshot(Home.Ledger)), _WKB_Text(Receipt.Source))
	KLHook.last_tick := 0
	AssertEqual(0, KLPF_CaptureForegroundProjection(Home.Root).Wire["activity"], "nothing done yet")
	KLWatch.is_session_active := true
	AssertEqual(KLWatch.last_authorized_tick, KLPF_CaptureForegroundProjection(Home.Root).Wire["activity"], "the session's own activity stands in")
	Previous := Critical("Off")
	try {
		KLPF_CaptureForegroundProjection(Home.Root)
		AssertEqual(0, A_IsCritical)
	} finally Critical(Previous)
}
Test("Foreground time: the open interval as the driver knows it (foreground-capture)", _PFF_Run.Bind(_PFF_Capture))

_PFF_Withheld(Home) {
	AssertEqual("0 0", KLPF_CaptureForegroundProjection("relative") . " " . KLPF_CaptureForegroundProjection(Home.Root . "other"))
	Refusing := [[Keystats, "initialized", false], [Keystats, "metrics_dir", Home.Root . "other"], [Keystats, "metrics_dir", ""], [Keystats, "data_sql_path", Home.Root . "none.sql"], [KLHook, "capture_stopping", true],
		[KLHook, "context_transition", {}], [KLHook, "context_stop", {}], [KLHook, "context_observation_head", 0], [KLHook, "prev_app", ""], [KLHook, "app_entered_at", 0], [KLHook, "app_entered_at", A_TickCount + 100000],
		[KLHook, "last_tick", A_TickCount + 100000], [MetricsFilters, "disabled_apps", Map("a.exe", true)], [MetricsFocusCache, "state", {valid: false}]]
	for Entry in Refusing {
		_PFF_Settle(Home)
		AssertEqual(1, _PFF_Taken(Home))
		Entry[1].%Entry[2]% := Entry[3]
		AssertEqual(0, _PFF_Taken(Home), Entry[2] . " " . A_Index)
	}
	_PFF_Settle(Home)
	KLHook.context_observations := [1]
	AssertEqual(0, _PFF_Taken(Home), "a change of window is still being noted")
	KLHook.context_observation_head := 2
	AssertEqual(1, _PFF_Taken(Home))
	Suspend(true)
	try AssertEqual(0, _PFF_Taken(Home))
	finally Suspend(false)
}
Test("Foreground time: any doubt and nothing is added (foreground-withheld)", _PFF_Run.Bind(_PFF_Withheld))

_PFF_Journal(Home) {
	Owner := _KL_JournalOwnerFor(), Token := Owner.Acquire()
	AssertTrue(IsObject(Token), "the journal is free")
	try AssertEqual(0, _PFF_Taken(Home), "a row is being written")
	finally Owner.Release(Token)
	AssertEqual(1, _PFF_Taken(Home))
	Debt := Owner._Debt
	try {
		Owner._Debt := {}
		AssertEqual(0, _PFF_Taken(Home), "a cut row waits for its repair")
	} finally Owner._Debt := Debt
}
Test("Foreground time: a journal at work is waited for (foreground-journal)", _PFF_Run.Bind(_PFF_Journal))





; =============================
; =============================
; ======= 2/ Still true =======
; =============================
; =============================

_PFF_Current(Home) {
	AssertEqual("0 0", KLPF_ForegroundProjectionCurrent(0) . " " . KLPF_ForegroundProjectionSourceCurrent(0))
	State(Name, Value) {
		Copy := MetricsFocusCache.state.Clone()
		Copy.%Name% := Value
		return Copy
	}
	Changes := [[Keystats, "initialized", false], [Keystats, "metrics_dir", RTrim(Home.Root, "\")], [Keystats, "data_sql_path", Home.Root . "x"], [Keystats, "today_log_offset", 4], [KLHook, "capture_stopping", true],
		[KLHook, "capture_generation", 8], [KLHook, "context_transition", {}], [KLHook, "context_stop", {}], [KLHook, "context_observation_head", 0], [KLHook, "prev_app", "A.exe"], [KLHook, "app_entered_at", 1],
		[KLHook, "prev_title", "letter"], [MetricsFocusCache, "generation", MetricsFocusCache.generation + 1], [MetricsFilters, "secure_field", true], [MetricsFocusCache, "state", State("valid", false)],
		[MetricsFocusCache, "state", State("process_name", "b.exe")], [MetricsFocusCache, "state", State("title", "Other")]]
	for Entry in Changes {
		_PFF_Settle(Home)
		Receipt := KLPF_CaptureForegroundProjection(Home.Root)
		AssertEqual("1 1", KLPF_ForegroundProjectionCurrent(Receipt) . " " . KLPF_ForegroundProjectionSourceCurrent(Receipt))
		Kept := Entry[1].%Entry[2]%, Entry[1].%Entry[2]% := Entry[3]
		AssertEqual("0 0", KLPF_ForegroundProjectionCurrent(Receipt) . " " . KLPF_ForegroundProjectionSourceCurrent(Receipt), Entry[2] . " " . A_Index)
		Entry[1].%Entry[2]% := Kept
	}
	_PFF_Settle(Home)
	Receipt := KLPF_CaptureForegroundProjection(Home.Root)
	Keystats.today_log_offset := 6, KLHook.last_tick += 1
	AssertEqual(1, KLPF_ForegroundProjectionCurrent(Receipt), "more typing in the same window changes nothing")
	Suspend(true)
	try AssertEqual(0, KLPF_ForegroundProjectionCurrent(Receipt))
	finally Suspend(false)
	Receipt.Wire["day"] := "2020-01-01"
	AssertEqual(0, KLPF_ForegroundProjectionCurrent(Receipt), "midnight ends it")
	Previous := Critical("Off")
	try {
		KLPF_ForegroundProjectionCurrent(Receipt)
		AssertEqual(0, A_IsCritical)
	} finally Critical(Previous)
}
Test("Foreground time: any change of window or store ends the promise (foreground-current)", _PFF_Run.Bind(_PFF_Current))

_PFF_Source(Home) {
	Receipt := KLPF_CaptureForegroundProjection(Home.Root)
	FileAppend("-- more`n", Home.Ledger, "UTF-8-RAW")
	AssertEqual(1, KLPF_ForegroundProjectionSourceCurrent(Receipt), "a ledger may grow")
	Tail := Receipt.Source.Delete("tail")
	AssertEqual(0, KLPF_ForegroundProjectionSourceCurrent(Receipt), "what cannot be compared proves nothing")
	Receipt.Source["tail"] := Tail
	Receipt := KLPF_CaptureForegroundProjection(Home.Root)
	FileSetTime("20200101000000", Home.Ledger, "M")
	AssertEqual(0, KLPF_ForegroundProjectionSourceCurrent(Receipt), "but not be written over")
	Receipt := KLPF_CaptureForegroundProjection(Home.Root)
	File := FileOpen(Home.Ledger, "rw"), File.Length := 3, File.Close()
	AssertEqual(0, KLPF_ForegroundProjectionSourceCurrent(Receipt), "nor cut")
	Receipt := KLPF_CaptureForegroundProjection(Home.Root)
	FileAppend("-- a longer ledger", Home.Root . "new.sql", "UTF-8-RAW")
	FileMove(Home.Root . "new.sql", Home.Ledger, true)
	AssertEqual(0, KLPF_ForegroundProjectionSourceCurrent(Receipt), "nor replaced")
	Receipt := KLPF_CaptureForegroundProjection(Home.Root)
	FileMove(Home.Ledger, Home.Root . "away.sql")
	AssertEqual(0, KLPF_ForegroundProjectionSourceCurrent(Receipt), "nor taken away")
}
Test("Foreground time: the ledger may only grow meanwhile (foreground-source)", _PFF_Run.Bind(_PFF_Source))

; The ledger is held by another program just as the interval is looked at.
_PFF_UnreadLedger(Home) {
	Receipt := KLPF_CaptureForegroundProjection(Home.Root)
	Look := () => _PFF_Taken(Home) . " " . KLPF_ForegroundProjectionSourceCurrent(Receipt)
	Held(*) {
		throw OSError(32)
	}
	AssertEqual("1 1", Look(), "control: a ledger that is read")
	AssertEqual("0 0", StandIns_Run([KLR_LedgerSnapshot, Held], Look), "neither taken, nor still true")
}
Test("Foreground time: a ledger that cannot be read adds nothing (foreground-unread)", _PFF_Run.Bind(_PFF_UnreadLedger))
