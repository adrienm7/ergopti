; tests/fixtures/metrics/journal/capture_edges_body.ahk

; ==============================================================================
; MODULE: Capture Edge Cases
; DESCRIPTION:
; The exact limits of the capture hook: the receipt of one key and each thing that
; withdraws it, a queue that breaks, the first and last halves of a character, the
; timers it arms and stops.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include window_time.ahk
#Include ../recorded_rows.ahk

global HIGH := Chr(0xD83D), LOW := Chr(0xDE00)

; Stands in for the timers; the child's own time limit goes to the system's timer.
SetTimer(Callback := 0, Period := 250, Priority := 0) {
	if Period = -30000
		DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", 30000, "Ptr", CallbackCreate((*) => ExitApp(3), , 4))
	else
		Called("timer", Period)
}

Ready() {
	global Source := {}
	KLWatch.is_session_active := true, KLWatch.session_started_at := 900, KLWatch.last_authorized_tick := 1000
	KLHook.last_tick := 1000, KLHook.last_hint_lifecycle := Keystats.lifecycle_generation
	Keystats.scalar_history := false, Keystats.scalar_fragment := false
}
Char(Text, Tick) => KL_Hook_OnChar(Source, Text, , Tick)
Key(Vk, Tick, Sc := 1) => KL_Hook_OnKeyDown(Source, Vk, Sc, , Tick)

; The recorded tokens, in order.
Tokens() {
	Text := ""
	for Event in KeystatsRecordedRows().Events
		Text .= Event[1] . " "
	return Text
}

; One key taken off the queue, judged unless told otherwise.
Taken(Kind, Text, Vk, Judged := true, Tick := 1010) {
	Intent := _KL_Hook_CaptureInput(Kind, Text, Vk, 1, , Tick, , Source)
	KLHook.capture_queue.Pop()
	Intent.filtered := false, Intent.activity := true
	if Judged
		_KL_Hook_PrepareInput(Intent)
	return Intent
}





; ===============================
; ===============================
; ======= 1/ Module state =======
; ===============================
; ===============================

Case_Untouched() {
	Text := ""
	for Name in ["capture_generation", "capture_owner", "capture_stopping", "control_char_echo", "live_push_activity", "last_tick", "last_vk", "last_sc",
		"last_hint_lifecycle", "context_at", "context_transition", "context_observation_head", "context_stop", "prev_app", "prev_title",
		"app_entered_at", "title_entered_at", "suspend_tick", "passive"]
		Text .= "<" . KLHook.%Name% . ">"
	Same("<1><0><0><0><0><0><0><0><0><0><0><1><0><><><0><0><0><0>", Text)
	Same("0 0 0", KLHook.capture_queue.Length . " " . KLHook.context_observations.Length . " " . KL_Hook_HasPendingInput())
	KLHook.capture_owner := {}
	Same(true, KL_Hook_HasPendingInput())
	KLHook.capture_owner := false, KLHook.capture_queue := [1]
	Same(true, KL_Hook_HasPendingInput())
	KLHook.capture_queue := []
}

Case_Timers() {
	KL_Hook_Start()
	Same("timer 200, timer 250", Calls("timer"))
	KLHook.live_push_timer := () => 0
	Same("1 timer 0, timer 0, timer 0", KL_Hook_Stop() . " " . Calls("timer"))
	KLHook.live_push_timer := 0
	KL_Hook_Start(), Calls()
	Child.answers["timer"] := (*) => Broken_()
	Same("0 1", KL_Hook_Stop() . " " . KLHook.registered)
	Same("timer 0, timer 0", Calls("timer"), "a timer that does not stop is told, the other is still stopped")
	Child.answers["timer"] := 1
	Same("1 0", KL_Hook_Stop() . " " . KLHook.registered)
	KLHook.capture_stopping := false, Calls()
	Type_("a")
	KL_Hook_Tick()
	Same("timer -1500", Calls("timer"))
	Same(Keystats.row_activity_tick, KLHook.live_push_activity)
	Waiting := KLHook.live_push_timer
	KL_Hook_Tick()
	Same("", Calls("timer"), "without a new key the wait goes on")
	Keystats.row_activity_tick -= 1
	KL_Hook_Tick()
	Same("timer -1500", Calls("timer"), "a new key starts it again")
	Same(true, KLHook.live_push_timer == Waiting, "the same wait, not a second one beside it")
}

; A stop begun inside another one, at each step of the first.
Case_StopInside() {
	Inside(Name) {
		_Child_Open("inside")
		KL_Hook_Start()
		Calls()
		Inner := ""
		Again(*) {
			Child.answers[Name] := 1
			Inner := KL_Hook_Stop()
			return 1
		}
		Child.answers[Name] := Again
		Same("0 1 0 0", KL_Hook_Stop() . " " . Inner . " " . KLHook.registered . " " . IsObject(KLHook.context_stop), Name)
		return SortedDiscards(Calls())
	}
	Whole := "timer 0, timer 0, unregister char, unregister down, unregister up"
	Same("roi-discard, roi-discard, timer 0, " . Whole, Inside("timer"), "the first one goes no further")
	Same("roi-discard, roi-discard, timer 0, timer 0, unregister char, " . Whole, Inside("unregister"))
}
; The calls with every « roi-discard » first.
SortedDiscards(Text) {
	Rest := RegExReplace(Text, "roi-discard(, )?", , &Count)
	loop Count
		Rest := "roi-discard, " . Rest
	return Rest
}





; ==============================
; ==============================
; ======= 2/ One receipt =======
; ==============================
; ==============================

Case_Receipt() {
	Ready()
	Intent := _KL_Hook_CaptureInput("char", "a", 0, 0, , 0, , Source)
	Same("char a 0 0 0", Intent.kind . " " . Intent.character . " " . Intent.vk . " " . Intent.sc . " " . Intent.tick, "the first instant is one")
	Text := ""
	for Name in ["scalar_backspace", "privacy", "ready", "cancelled", "filtered", "shortcut", "activity", "echo_of", "recorded"]
		Text .= "<" . Intent.%Name% . ">"
	Same("<0><0><0><1><1><><1><0><0>", Text, "it is private and withdrawn until it is judged")
	Same(1, KLHook.capture_queue.Length)
	KLHook.capture_queue := []
	Same("0 0", Taken("key", "", 0x41).echo_of . " " . KLHook.control_char_echo)
	Source_ := Source
	global Source := 0
	Taken("key", "", 0x0D)
	Same(false, KLHook.control_char_echo, "a key of no hook has no echo")
	Source := Source_
	for Tick in [-1, "x"] {
		Failure := ""
		try _KL_Hook_CaptureInput("char", "a", 0, 0, , Tick)
		catch ValueError as Err
			Failure := Err.Message
		Same("1 0", (InStr(Failure, "Monotonic ticks") = 1) . " " . KLHook.capture_queue.Length)
	}
	KL_Hook_OnChar(Source, "a", , -1)
	Same(1, Logged("error keystats_hook KL_Hook_OnChar unhandled exception — hook kept alive: Monotonic ticks"))
	KL_Hook_OnKeyDown(Source, 0x0D, 1, , -1)
	Same(1, Logged("error keystats_hook KL_Hook_OnKeyDown unhandled exception — hook kept alive: Monotonic ticks"))
	Same("", Tokens())
	Char("a", 1010)
	Same("a  0", Tokens() . " " . Keystats._pending_entries.Length, "a character is no shortcut")
}

_Ends() => [() => 0, () => (Keystats.initialized := false), () => (Keystats._shutting_down := true), () => Suspend(true),
	() => (KLHook.capture_stopping := true), () => (Keystats.lifecycle_generation += 1), () => (KLHook.capture_generation += 1)]

; Each thing that ends a capture: no key is taken, and one taken before is withdrawn.
Case_Ends() {
	Answers := ""
	loop 7 {
		_Child_Open("ends"), Ready()
		Intent := Taken("char", "a", 0), Late := Taken("char", "b", 0, false)
		_Ends()[A_Index].Call()
		try {
			Answers .= _KL_Hook_InputLifecycleCurrent(Intent) . _KL_Hook_InputCurrent(Intent) . _KL_Hook_PrepareInput(Late) . Late.cancelled
				. _KL_Hook_CommitInput(Intent)
			New := _KL_Hook_CaptureInput("char", "c", 0, 0, , 1020, , Source)
			Answers .= IsObject(New) ? "+ " : New . KLHook.capture_queue.Length . " "
		} finally Suspend(false)
	}
	; A new journal or a new capture takes new keys, never the earlier one
	Same("11101+ 0001000 0001000 0001000 0001000 00010+ 00010+ ", Answers)
}

Case_Judged() {
	Ready()
	Intent := Taken("char", "a", 0)
	Same("1 0 0", _KL_Hook_InputCurrent(Intent) . " " . Intent.filtered . " " . Intent.cancelled)
	Intent.cancelled := true
	Same(false, _KL_Hook_InputCurrent(Intent))
	Intent.cancelled := false, MetricsFilters.system_auth := true
	Same(false, _KL_Hook_InputCurrent(Intent), "judged under other choices")
	Intent.filtered := true
	Same(true, _KL_Hook_InputCurrent(Intent), "a private key has no verdict to lose")
	; A Tab renews its own receipt only while it holds
	Intent := Taken("key", "", 0x09), Before := KLPasswordCache.generation
	_KL_Hook_InvalidateTabInput(Intent)
	Same(true, KLPasswordCache.generation > Before)
	Same(KLPasswordCache.generation, Intent.privacy["password_generation"])
	Held := KLPasswordCache.generation, Intent.cancelled := true
	_KL_Hook_InvalidateTabInput(Intent)
	Same(Held, Intent.privacy["password_generation"])
	Keystats.initialized := false
	Key(0x09, 1030)
	Same(0, Logged("error"), "a Tab nobody records is no failure")
}

; Every answer of the last step, as the queue gets it.
Case_Commit() {
	Ready()
	Same("0", _KL_Hook_CommitInput(Taken("char", "a", 0, false)))
	Quiet := Taken("key", "", 0x41), Quiet.activity := false
	Same("0 ", _KL_Hook_CommitInput(Quiet) . " " . Tokens())
	Private := Taken("char", "a", 0), Private.filtered := true
	Same("1 1 ", _KL_Hook_CommitInput(Private) . " " . Keystats.health_privacy_hits . " " . Tokens())
	Moved := Taken("char", "a", 0)
	MetricsFilters.system_auth := true
	Same("1 2 1 ", _KL_Hook_CommitInput(Moved) . " " . Keystats.health_privacy_hits . " " . Moved.filtered . " " . Tokens())
	MetricsFilters.system_auth := false
	Named := Taken("key", "", 0x43), Named.shortcut := "Ctrl+C"
	Same("1 shortcut ", _KL_Hook_CommitInput(Named) . " " . Keystats._pending_entries[-1]["type"] . " " . Tokens())
	Enter := Taken("key", "", 0x0D)
	Same("1 1", _KL_Hook_CommitInput(Enter) . " " . Enter.recorded)
	Echo := Taken("char", "`n", 0)
	Same(1, Echo.echo_of == Enter)
	Same("1 [ENTER] ", _KL_Hook_CommitInput(Echo) . " " . Tokens())
	Same("1 0", _KL_Hook_CommitInput(Taken("char", HIGH, 0)) . " " . (Keystats.buffer_events.Length))
	Whole := Taken("char", "a", 0)
	Same("1 1 [ENTER] a ", _KL_Hook_CommitInput(Whole) . " " . Whole.recorded . " " . Tokens())
}

; The line break after an Enter that was private is a key of its own.
Case_PrivateEnter() {
	Ready()
	KL_Hook_OnKeyDown(Source, 0x0D, 1, (*) => true, 1010)
	Char("`n", 1020)
	Same("`n ", Tokens())
}





; ===============================
; ===============================
; ======= 3/ Interruption =======
; ===============================
; ===============================

; Something changes right after a measured step.
At(Label, Change) => Child.step := (Name, *) => Name = Label ? Change.Call() : 0

Case_Steps() {
	Ready()
	Steps := ""
	Child.step := (Name, Detail) => Steps .= Name . "<" . Detail . "> "
	Char("a", 1010)
	Same("KL.PrivacyFilter<> KL.NoteActivity<> KL.Ergo<> KL.Roi<> KL.WpmPush<> KL.Ingest<> ", Steps)
	Same("speed 0 0", Calls("speed "))
	Steps := ""
	Key(0x25, 1020)
	Same("KL.Shortcut<> KL.WpmObserve<> KL.NoteActivity<> KL.Ergo<> KL.KeyIngest<> ", Steps)
	Steps := "", Keystats.initialized := false
	Char("a", 1030)
	Same("", Steps, "a closed journal measures nothing")
	Keystats.initialized := true
	Suspend(true)
	try Char("a", 1030), Key(0x25, 1030)
	finally Suspend(false)
	Same("", Steps, "nor does a pause")
	Asked := 0
	KL_Hook_OnKeyDown(Source, 0x41, 30, (*) => ++Asked, 1040)
	Same(0, Asked, "a key that says nothing is not judged")
}

Case_Interrupted() {
	Ready()
	At("KL.NoteActivity", () => (MetricsFilters.system_auth := true))
	Char("a", 1010)
	Same("1 1010 ", Keystats.health_privacy_hits . " " . KLHook.last_tick . " " . Tokens(), "it became private while it was timed")
	MetricsFilters.system_auth := false
	At("KL.NoteActivity", () => (KLHook.capture_generation += 1))
	Char("a", 1020)
	Same("1 ", Keystats.health_privacy_hits . " " . Tokens())
	Calls()
	At("none", () => 0)
	KL_Hook_OnChar(Source, "b", , 1030, (*) => (KLHook.capture_generation += 1))
	Same("b  roi-discard", Tokens() . " " . Calls(), "a capture that ends ends its word")
	Child.answers["roi-char"] := (*) => (KLHook.capture_generation += 1)
	Char("c", 1040)
	Same("ergo 10 0 0, roi-char c", Calls(), "and tells the speed nothing")
	Child.answers["roi-char"] := 1
	Seen := ""
	KL_Hook_OnKeyDown(Source, 0x08, 14, , 1050, , (Args*) => Seen := Args.Length . " " . Args[2] . " " . Args[4])
	Same("4 8 1 0", Seen . " " . InStr(Calls(), "ergo"), "the listener it was given, not its own")
}

Case_Silence() {
	Ready()
	Char("a", 1010), Char("b", 1010 + LEDGER_ROW_IDLE_CUT_MS)
	Same("1 b", Keystats._retry_snapshots.Length . " " . Keystats.buffer_text, "a long silence opens another row")
	Key(1, 9000, 1), Keystats.buffer_events := []
	Char("c", 9010)
	Same("1 1", Keystats.buffer_events[1][3]["kc"] . " " . Keystats.buffer_events[1][3]["sk"], "the first codes are codes")
	KLWatch.last_authorized_tick := 1000, KLHook.last_tick := 0
	Now := A_TickCount
	Same("0 1", KL_Hook_NoteActivity() . " " . (KLWatch.last_authorized_tick >= Now), "a key is the user's own unless told otherwise")
	Asked := 0, KLWatch.last_authorized_tick := 3
	Same("0 1 3", KL_Hook_NoteActivity(false, true, Now + 1, false, () => (++Asked, false)) . " " . Asked . " " . KLWatch.last_authorized_tick)
}





; ============================
; ============================
; ======= 4/ The queue =======
; ============================
; ============================

Case_LostOwner() {
	Ready()
	Other := {}
	Steal := (*) => KLHook.capture_owner := Other
	KL_Hook_OnChar(Source, "a", , 1010, Steal)
	Same(1, Logged("error keystats_hook Physical input completion failed: Physical input drain ownership changed.."))
	Same(true, KLHook.capture_owner == Other, "the new owner keeps the queue")
	Char("b", 1020), Char("c", 1030)
	Same("a  2", Tokens() . " " . KLHook.capture_queue.Length)
	KLHook.capture_owner := false
	Char("d", 1040)
	Same("a b c d  0 0", Tokens() . " " . KLHook.capture_queue.Length . " " . KL_Hook_HasPendingInput())
}

; A receipt that cannot be finished; Ready_ answers whether it says it is ready.
Broken(Ready_) {
	Intent := {}
	Intent.DefineProp("ready", {Get: Ready_, Set: (*) => Broken_()})
	return Intent
}

Case_BrokenReceipt() {
	Ready()
	First := _KL_Hook_CaptureInput("char", "a", 0, 0, , 1010, , Source)
	Bad := Broken((*) => false)
	KLHook.capture_queue.Push(Bad)
	Same(false, _KL_Hook_CompleteInput(Bad))
	Same("1 1", KLHook.capture_queue.Length . " " . (KLHook.capture_queue[1] == First), "only the broken one goes")
	Same("1 0", Logged("error keystats_hook Physical input completion failed: no answer.") . " " . Logged("error"))
	First.filtered := false, _KL_Hook_PrepareInput(First)
	Same("1 a ", _KL_Hook_CompleteInput(First) . " " . Tokens())
	KLHook.capture_queue := [Broken((*) => Broken_())]
	Same(false, _KL_Hook_CompleteInput(Broken((*) => false)))
	Same(1, Logged("error keystats_hook Physical input completion retirement failed: no answer."))
	KLHook.capture_queue := []
}





; =========================
; =========================
; ======= 5/ Halves =======
; =========================
; =========================

Case_HalfLimits() {
	for Row in [[0xD800, 0xDC00, "2 10"], [0xDBFF, 0xDFFF, "2 10"], [HIGH, 0xE000, "1 20"], [0xDC00, 0xDE00, ""], [HIGH, 0xDBFF, ""]] {
		_Child_Open("halves"), Ready()
		Char(Row[1] is Integer ? Chr(Row[1]) : Row[1], 1010)
		Same(A_Index != 4, IsObject(Keystats.scalar_fragment), "first half " . A_Index)
		Char(Chr(Row[2]), 1020)
		Written := ""
		for Event in Keystats.buffer_events
			Written .= StrLen(Event[1]) . " " . Event[2]
		Same(Row[3], Written, "a pair keeps its first delay, another character adds it: " . A_Index)
	}
	_Child_Open("halves"), Ready()
	Char(HIGH . "a", 1010)
	Same("a  0", Tokens() . " " . IsObject(Keystats.scalar_fragment), "a half in the middle waits for nothing")
	Char(HIGH, 1020)
	Pending := Keystats.scalar_fragment
	Same("0 0 1010", Pending.cancelled . " " . Pending.filtered . " " . KLHook.last_tick - 10)
	KL_Hook_OnChar(Source, HIGH, (*) => (KL_InvalidatePasswordFocus(), false), 1030)
	Same(false, IsObject(Keystats.scalar_fragment), "the field changed while it was judged")
	KL_Hook_OnChar(Source, HIGH, (*) => (Keystats.scalar_epoch += 1, false), 1040)
	Same(false, IsObject(Keystats.scalar_fragment))
}

; What must be the same for a second half to complete the first.
Case_HalfOwner() {
	Ready()
	Char(HIGH, 1010)
	Pending := Keystats.scalar_fragment, Low_ := Taken("char", LOW, 0)
	Ask() => _KL_Hook_ScalarOwnerCurrent(Pending, Low_)
	Same("1 0", Ask() . " " . _KL_Hook_ScalarOwnerCurrent(false, Low_))
	for Name, Value in Map("cancelled", true, "scalar_epoch", -1, "source_hook", {}, "entry_focus", -1, "synth_active", 1, "synth_private", 1,
		"synth_type", "None", "app", "Editor.exe", "title", "letter") {
		Before := Pending.%Name%, Pending.%Name% := Value
		Same(false, Ask(), Name)
		Pending.%Name% := Before
	}
	Pending.scalar_epoch := Low_.scalar_epoch := -1
	Same(false, Ask(), "both of an earlier stream")
	Pending.scalar_epoch := Low_.scalar_epoch := Keystats.scalar_epoch
	Same(true, Ask())
}

; A key taken before the present half does not end it.
Case_LateKey() {
	Moves := [() => (Keystats.scalar_epoch += 1), () => (KLPasswordCache.focus_generation += 1), () => (MetricsFocusCache.generation += 1)]
	for Kind in ["key", "withdrawn", "private"]
		for Move_ in Moves {
			_Child_Open("late"), Ready()
			Late := Taken(Kind = "key" ? "key" : "char", "x", 0x41, Kind != "withdrawn", 1030)
			Late.filtered := Kind = "private"
			Move_.Call()
			Char(HIGH, 1020)
			Same(true, IsObject(Keystats.scalar_fragment))
			_KL_Hook_CommitInput(Late)
			Same("1 1", IsObject(Keystats.scalar_fragment) . " " . IsObject(Keystats.scalar_history), Kind . " " . A_Index)
		}
	for Kind in ["key", "withdrawn", "private"] {
		_Child_Open("late"), Ready()
		Char(HIGH, 1020)
		Now_ := Taken(Kind = "key" ? "key" : "char", "x", Kind = "key" ? 0xE8 : 0, Kind != "withdrawn", 1030)
		Now_.filtered := Kind = "private"
		_KL_Hook_CommitInput(Now_)
		Same("0 " . (Kind != "private"), IsObject(Keystats.scalar_fragment) . " " . IsObject(Keystats.scalar_history), Kind . " of this moment")
	}
	; A private key of another moment still ends a half that no longer holds
	_Child_Open("late"), Ready()
	Char(HIGH, 1020)
	Late := Taken("char", "x", 0, true, 1030), Late.filtered := true
	MetricsFilters.system_auth := true
	_KL_Hook_CommitInput(Late)
	Same("0 1", IsObject(Keystats.scalar_fragment) . " " . IsObject(Keystats.scalar_history))
}





; =============================
; =============================
; ======= 6/ The window =======
; =============================
; =============================

Case_Refresh() {
	Front()
	Focus("mail.exe", "Bill")
	Keystats.initialized := false
	Same("  editor.exe", KL_Hook_RefreshContext(true) . " " . Calls() . " " . KLHook.prev_app, "a closed journal measures no window")
	Keystats.initialized := true
	Same("0  editor.exe", KL_Hook_RefreshContext(true, () => (KLHook.capture_generation += 1, MetricsFocusCache.state)) . " " . Calls() . " "
		. KLHook.prev_app, "a window read for an ended capture")
	One := {EndTick: 6000, Shift: 0}
	KLHook.context_observations := [One], KLHook.app_entered_at := 1000
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("10 1000", One.Shift . " " . KLHook.app_entered_at, "one window seen is the last one")
}

Case_MidnightHour() {
	Child.clock := "2026-01-03 01:00:00.000"
	Front(, , 9000, 7000)
	Before := Clocks()
	Same("1 " . Before . " 0", KL_Hook_SplitContextAtMidnight("2026-01-02") . " " . Clocks() . " " . Keystats._pending_entries.Length)
	Child.clock := "2026-01-03 00:01:59.000"
	if A_TickCount > 130000 {
		Front(, , 125000, 124000)
		Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
		Same(true, Keystats._pending_entries[1]["duration_ms"] >= 6000 && Keystats._pending_entries[2]["duration_ms"] >= 5000,
			Rows())
	}
	Child.clock := "2026-01-03 00:00:02.500", Keystats._pending_entries := [], Child.logs := []
	Front("bank.exe", "", 9000), MetricsFilters.disabled_apps := Map("bank.exe", true)
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Same("0 1", Keystats._pending_entries.Length . " " . Logged("warn Keystats Midnight context split share for 2026-01-02 was not recorded"))
}

Child_Main([Case_Untouched, Case_Timers, Case_StopInside, Case_Receipt, Case_Ends, Case_Judged, Case_Commit, Case_PrivateEnter, Case_Steps,
	Case_Interrupted, Case_Silence, Case_LostOwner, Case_BrokenReceipt, Case_HalfLimits, Case_HalfOwner, Case_LateKey, Case_Refresh,
	Case_MidnightHour])
ExitApp(0)
