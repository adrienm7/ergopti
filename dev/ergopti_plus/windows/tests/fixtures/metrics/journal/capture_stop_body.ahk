; tests/fixtures/metrics/journal/capture_stop_body.ahk

; ==============================================================================
; MODULE: Capture Life Cases
; DESCRIPTION:
; Starting the capture, closing the last window when it stops, and the periodic
; writing of the typed rows.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include window_time.ahk





; =================================
; =================================
; ======= 1/ Start and stop =======
; =================================
; =================================

Case_Start() {
	Generation := KLHook.capture_generation, Epoch := Keystats.scalar_epoch
	KLHook.last_vk := 5, KLHook.last_sc := 5, KLHook.capture_stopping := true, KLHook.control_char_echo := 5
	Keystats.scalar_fragment := 5, Keystats.scalar_history := 5, KLHook.context_at := A_TickCount
	KL_Hook_Start()
	try {
		Same("register char Keystats, register down Keystats, register up Keystats, span KL.Flush, roi-context editor.exe, "
			. "span KL.ContextRefresh", Calls())
		Same("1 1 1 0 0 0 0 0 0 5", KLHook.registered . " " . (KLHook.capture_generation - Generation) . " "
			. (Keystats.scalar_epoch - Epoch) . " " . KLHook.last_vk . " " . KLHook.last_sc . " " . KLHook.capture_stopping . " "
			. KLHook.control_char_echo . " " . Keystats.scalar_fragment . " " . Keystats.scalar_history . " " . KLHook.last_hint_lifecycle)
		Same(true, A_TickCount - KLHook.last_tick < 5000)
		Same("editor.exe", KLHook.prev_app, "the first key has its window")
		KL_Hook_Start()
		Same("", Calls(), "started once")
		; The handlers it gave are the hook's
		KLHook.cb_down.Call({}, 0x0D, 28), KLHook.cb_char.Call({}, "a"), KLHook.cb_up.Call({}, 0x41, 30)
		Same("[ENTER] a", Keystats._retry_snapshots[1].Text == "`n" ? "[ENTER] " . Keystats.buffer_text : "")
		Same(1, InStr(Calls("speed-up"), "speed-up 30"))
		KLHook.registered := false, KLHook.context_stop := {}
		Same(false, KL_Hook_Start())
		Same("", Calls(), "an unfinished stop comes first")
		KLHook.registered := true, KLHook.context_stop := false
	} finally KL_Hook_Stop()
}

Case_Stop() {
	KL_Hook_Start()
	Front(, , 5000, 3000), Type_("a"), Calls()
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Same(true, KL_Hook_Stop())
	Rows_ := Rows()
	Same(1, RegExMatch(Rows_, "^\[a in editor.exe/Letter\] editor.exe> (\d+) editor.exe:Letter> (\d+)$", &Spent), Rows_)
	Same(Title - App, Spent[1] - Spent[2], "both end at one instant")
	Same(true, Spent[1] >= 5000 && Spent[1] < 10000)
	Same("roi-discard, unregister char, unregister down, unregister up", Calls())
	Same("0 0 1 / 0 0 0", KLHook.registered . " " . IsObject(KLHook.context_stop) . " " . KLHook.capture_stopping . " " . KLHook.prev_app
		. "/" . KLHook.prev_title . " " . Clocks() . " " . KLHook.context_at)
	Same(false, KLPasswordCache.focus_tracking_active)
	Same(true, KL_Hook_Stop(), "a second stop has nothing left")
	Same(3, Keystats._pending_entries.Length)
}

Case_StopHeld() {
	KL_Hook_Start()
	Front(), Type_("a")
	Keystats._flush_in_progress := true
	Same(false, KL_Hook_Stop())
	End := KLHook.context_stop.EndTick
	Same("editor.exe 0 1", KLHook.prev_app . " " . KLHook.registered . " " . KLPasswordCache.focus_tracking_active)
	App := KLHook.app_entered_at
	Same(false, KL_Hook_RefreshContext(true), "nothing new is measured")
	Keystats._flush_in_progress := false
	Same(true, KL_Hook_Stop())
	Same(1, InStr(Rows(), "[a in editor.exe/Letter] editor.exe> " . (End - App) . " "), "the last window ended at the first try")
	; A change still waiting is written before the end
	KL_Hook_Start(), Front()
	Keystats._flush_in_progress := true, Type_("b")
	Focus("mail.exe", "Bill"), KL_Hook_RefreshContext(true)
	Keystats._flush_in_progress := false
	From := Keystats._pending_entries.Length + 1
	Same(true, KL_Hook_Stop())
	Same(1, RegExMatch(Rows(From), "^\[b in editor.exe/Letter\] editor.exe>mail.exe \d+ editor.exe:Letter>Bill \d+ mail.exe> \d+ mail.exe:Bill> \d+$"),
		Rows(From))
}

Case_StopPaused() {
	KL_Hook_Start()
	Front(, , 60000, 50000)
	Suspend(true)
	try {
		KLHook.suspend_tick := A_TickCount - 20000
		Keystats._shutting_down := true
		Same(true, KL_Hook_Stop())
	} finally Suspend(false)
	Spent := Keystats._pending_entries[1]["duration_ms"]
	Same(true, Spent >= 39000 && Spent < 41000, "the pause is no time in the window: " . Spent)
}

Case_StopRefused() {
	KL_Hook_Start(), Calls()
	Child.answers["unregister"] := (*) => Broken_()
	Same(false, KL_Hook_Stop())
	Same("1 1 1", KLHook.registered . " " . IsObject(KLHook.context_stop) . " " . KLPasswordCache.focus_tracking_active)
	Same("unregister char, unregister down, unregister up", Calls("unregister"), "each one is tried")
	; A stop inside the stop ends it; the outer one leaves it so
	Again := (*) => (Child.answers["unregister"] := 1, Inner := KL_Hook_Stop())
	Inner := 0
	Child.answers["unregister"] := Again
	Same(false, KL_Hook_Stop())
	Same("1 0 0", Inner . " " . KLHook.registered . " " . IsObject(KLHook.context_stop))
	Same(true, _KL_ContextCloseTail(), "closed again")
	KLHook.capture_stopping := false
	Same(false, _KL_ContextCloseTail(), "a running capture has no end")
	Keystats.initialized := false
	Same(true, _KL_ContextCloseTail())
}





; ===================================
; ===================================
; ======= 2/ Periodic writing =======
; ===================================
; ===================================

Armed() {
	On := KLHook.HasOwnProp("live_push_timer") && IsObject(KLHook.live_push_timer)
	if On
		SetTimer(KLHook.live_push_timer, 0)
	KLHook.live_push_timer := 0
	return On
}

Case_Tick() {
	KL_Hook_Tick()
	Same("0 0", Armed() . " " . Keystats._pending_entries.Length)
	for Name in ["session_clicks", "session_scrolls", "mouse_distance"] {
		Keystats.%Name% := 1, Child.clock := "2026-01-02 03:04:05.006"
		KL_Hook_Tick()
		Same("1 " . Child.clock . " " . (A_Index - 1), Armed() . " " . Keystats.row_opened_at . " " . Keystats._pending_entries.Length)
		Opened := Keystats.row_activity_tick
		Same(true, Opened > 0)
		Child.clock := "2026-01-02 03:04:06.006"
		KL_Hook_Tick()
		Same("0 " . Opened . " 2026-01-02 03:04:05.006", Armed() . " " . Keystats.row_activity_tick . " " . Keystats.row_opened_at)
		Keystats.row_activity_tick := A_TickCount - LEDGER_ROW_IDLE_CUT_MS
		KL_Hook_Tick()
		Same("1 " . A_Index, Armed() . " " . Keystats._pending_entries.Length, "written once idle")
	}
	; A closed row is written at once, the open one stays
	Type_("a"), Keystats._retry_snapshots.Push(_KL_DetachBufferSnapshot())
	KL_Hook_Tick()
	Same("1 4", Armed() . " " . Keystats._pending_entries.Length)
	Type_("b"), Keystats._retry_snapshots.Push(_KL_DetachBufferSnapshot()), Type_("c"), Keystats.row_activity_tick := A_TickCount
	KL_Hook_Tick()
	Same("1 5 c", Armed() . " " . Keystats._pending_entries.Length . " " . Keystats.buffer_text)
	Suspend(true)
	try {
		Keystats.row_activity_tick := A_TickCount - LEDGER_ROW_IDLE_CUT_MS
		KL_Hook_Tick(), KL_Hook_LivePush()
	} finally Suspend(false)
	Same("0 c ", Armed() . " " . Keystats.buffer_text . " " . Calls("notify"))
	KL_Hook_LivePush()
	Same("notify manifest", Calls("notify"))
}

Child_Main([Case_Start, Case_Stop, Case_StopHeld, Case_StopPaused, Case_StopRefused, Case_Tick])
ExitApp(0)
