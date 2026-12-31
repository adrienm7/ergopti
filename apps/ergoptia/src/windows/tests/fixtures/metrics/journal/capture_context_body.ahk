; tests/fixtures/metrics/journal/capture_context_body.ahk

; ==============================================================================
; MODULE: Window Time Cases
; DESCRIPTION:
; The time each application and each title was in front: measured once, written with
; the row typed there, held through a pause, a lock or a refused write, and cut at
; midnight.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include window_time.ahk





; ===============================
; ===============================
; ======= 1/ A new window =======
; ===============================
; ===============================

Case_First() {
	Same(true, KL_Hook_RefreshContext(true))
	Same("editor.exe/Letter editor.exe/Letter 11", Now_())
	Same("", Rows(), "nothing was in front before")
	Same("roi-context editor.exe", Calls())
	Same(true, KLHook.context_at > 0)
	Same(false, IsObject(KLHook.context_transition))
}

Case_Changes() {
	Front(), Type_("a")
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Focus("mail.exe", "Bill")
	Same(true, KL_Hook_RefreshContext(true))
	End := KLHook.context_at
	Same("[a in editor.exe/Letter] editor.exe>mail.exe " . (End - App) . " editor.exe:Letter>Bill " . (End - Title), Rows())
	Same("mail.exe/Bill mail.exe/Bill 11", Now_())
	; The title alone, its letters' case included
	Front("mail.exe", "Bill")
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Focus("MAIL.exe", "bill")
	Same(true, KL_Hook_RefreshContext(true))
	Same("mail.exe:Bill>bill " . (KLHook.context_at - Title), Rows(4))
	Same(App, KLHook.app_entered_at, "the application did not change")
	Same("mail.exe bill", KLHook.prev_app . " " . KLHook.prev_title)
	; Nothing
	Front("mail.exe", "Bill")
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Focus("mail.exe", "Bill"), Type_("b")
	Same(true, KL_Hook_RefreshContext(true))
	Same(4, Keystats._pending_entries.Length)
	Same("b " . App . " " . Title, Keystats.buffer_text . " " . KLHook.app_entered_at . " " . KLHook.title_entered_at)
	; From a window with no title, another application with the same absence of one
	Front("mail.exe", "")
	App := KLHook.app_entered_at
	Focus("editor.exe", "")
	Same(true, KL_Hook_RefreshContext(true))
	Same("[b in mail.exe/] mail.exe>editor.exe " . (KLHook.context_at - App), Rows(5))
	Same("editor.exe/ editor.exe/ 11", Now_())
	; A window whose owner is unknown keeps the application
	Focus("", "Dialog")
	Same(true, KL_Hook_RefreshContext(true))
	Same("editor.exe Dialog", KLHook.prev_app . " " . KLHook.prev_title)
}

Case_Period() {
	Asked := []
	Snapshot := () => (Asked.Push(1), MetricsFocusCache.state)
	Front()
	KLHook.context_at := A_TickCount
	Same(false, KL_Hook_RefreshContext(, Snapshot))
	Same(0, Asked.Length, "read a moment ago")
	KLHook.context_at := A_TickCount - KLHookConst.CONTEXT_TTL_MS
	Same(true, KL_Hook_RefreshContext(false, Snapshot))
	Same(1, Asked.Length)
	Same(false, KL_Hook_RefreshContext(false, Snapshot), "the period starts again")
	Same(1000, KLHookConst.CONTEXT_TTL_MS)
}

Case_Unreadable() {
	Front()
	Good := MetricsFocusCache.state
	Same(false, KL_Hook_RefreshContext(true, () => Broken_()))
	Same(1, Logged("error keystats_hook Canonical focus snapshot read failed: no answer."))
	MetricsFocusCache.state := {valid: false, process_name: "", title: ""}
	Same(false, KL_Hook_RefreshContext(true))
	Same("roi-discard", Calls())
	for Bad in [0, {process_name: "x", title: ""}, {valid: false, process_name: "x", title: ""}]
		Same(false, KL_Hook_RefreshContext(true, Answer.Bind(Bad)))
	Same("", Calls(), "an older answer does not end the word of the present window")
	Same("editor.exe/Letter editor.exe/Letter 00", Now_())
	Same(true, KL_Hook_RefreshContext(true, Answer.Bind({valid: true, process_name: "mail.exe", title: "Bill"})))
	Same("", Calls("roi-context"), "nor begins one")
	Same("mail.exe/Bill mail.exe/Bill 11", Now_())
}
Answer(Value, *) => Value

Case_Private() {
	MetricsFilters.disabled_apps := Map("bank.exe", true)
	Front()
	Focus("bank.exe", "Account")
	Same(true, KL_Hook_RefreshContext(true))
	Same("", Rows(), "neither its name nor its title is written")
	Same("bank.exe/Account bank.exe/Account 11", Now_())
	Focus("editor.exe", "Letter")
	Same(true, KL_Hook_RefreshContext(true))
	Same("", Rows(), "nor the time spent there")
	Same("editor.exe/Letter editor.exe/Letter 11", Now_())
	Same(1, Keystats.health_privacy_hits > 0)
	; A choice made while the row waits
	Front()
	Focus("mail.exe", "Bill")
	Keystats._flush_in_progress := true, Type_("a")
	Same(false, KL_Hook_RefreshContext(true))
	MetricsFilters.system_auth := true
	Keystats._flush_in_progress := false
	Same(true, KL_Hook_RefreshContext(true))
	Same("[a in editor.exe/Letter]", Rows(), "the filters changed since: the time is not written")
	Same("mail.exe/Bill", KLHook.prev_app . "/" . KLHook.prev_title)
}





; ===============================
; ===============================
; ======= 2/ A held write =======
; ===============================
; ===============================

; While a write is under way, the windows seen meanwhile wait in their order.
Case_Waiting() {
	Front(), Type_("a")
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Keystats._flush_in_progress := true
	Focus("mail.exe", "Bill")
	Same(false, KL_Hook_RefreshContext(true))
	First := KLHook.context_transition.EndTick
	Same("mail.exe/Bill editor.exe/Letter 00", Now_(), "a new key belongs to the new window at once")
	Type_("b")
	Focus("web.exe", "News"), Same(false, KL_Hook_RefreshContext(true)), Type_("c")
	Same(false, KL_Hook_RefreshContext(true), "the same window again")
	Focus("web.exe", "Sport"), Same(false, KL_Hook_RefreshContext(true)), Type_("d")
	Same(2, KLHook.context_observations.Length)
	Second := KLHook.context_observations[1].EndTick, Third := KLHook.context_observations[2].EndTick
	MetricsFocusCache.state := {valid: false}
	Calls(), Same(false, KL_Hook_RefreshContext(true)), Same("roi-discard", Calls())
	Same(false, KL_Hook_RefreshContext(true, () => Broken_()))
	Same(false, KL_Hook_RefreshContext(true, Answer.Bind({valid: true, process_name: "x", title: "x"})))
	Same("2 web.exe/Sport d", KLHook.context_observations.Length . " " . Keystats.session_app . "/" . Keystats.session_title . " "
		. Keystats.buffer_text)
	Focus("web.exe", "Sport")
	Keystats._flush_in_progress := false
	Same(true, KL_Hook_RefreshContext(true))
	Same("[a in editor.exe/Letter] [b in mail.exe/Bill] [c in web.exe/News] [d in web.exe/Sport] editor.exe>mail.exe " . (First - App)
		. " editor.exe:Letter>Bill " . (First - Title) . " mail.exe>web.exe " . (Second - First) . " mail.exe:Bill>News "
		. (Second - First) . " web.exe:News>Sport " . (Third - Second), Rows())
	Same(Second . " " . Third, KLHook.app_entered_at . " " . KLHook.title_entered_at)
	Same("0 1 0", KLHook.context_observations.Length . " " . KLHook.context_observation_head . " " . IsObject(KLHook.context_transition))
}

; A refused writer is asked again with the time measured the first time.
Case_Refused() {
	Front()
	App := KLHook.app_entered_at
	Focus("mail.exe", "Letter")
	Suspend(true)
	Frame := _KL_ContextNewFrame("transition", "mail.exe", "Letter", A_TickCount)
	KLHook.context_transition := Frame
	try Same(false, _KL_ContextDrain(Frame, KLHook.capture_generation), "paused")
	finally Suspend(false)
	Same("", Rows())
	Same(true, KL_Hook_RefreshContext(true))
	Same("editor.exe>mail.exe " . (Frame.EndTick - App) . " editor.exe:Letter>Letter " . (Frame.EndTick - Frame.Title.Origin), Rows())
}

Case_WriterAnswers() {
	Accepts := (Row, &Later, Guard := 0, Commit := 0, Frozen := 0, Refuse := 0) => (Commit.Call(), true)
	Lies := (*) => true
	Throws := (*) => Broken_()
	ThrowsLate := (Row, &Later, Guard := 0, Commit := 0, Frozen := 0, Refuse := 0) => (Commit.Call(), Broken_())
	Silent := (*) => false
	Again := (Row, &Later, Guard := 0, Commit := 0, Frozen := 0, Refuse := 0) => (Asked.Push(Guard.Call()), Later := true, false)
	Declines := (Row, &Later, Guard := 0, Commit := 0, Frozen := 0, Refuse := 0) => (Refuse.Call(), false)
	Asked := []
	for Expected in [[Accepts, 1, ""], [Lies, 0, "error Keystats Context App writer returned success without its exact clock acknowledgment."],
		[Throws, 0, "error Keystats Context App publication remains pending: no answer."], [ThrowsLate, 1, ""], [Silent, 0, ""],
		[Again, 0, ""], [Declines, 1, ""]] {
		Front()
		Frame := _KL_ContextNewFrame("transition", "mail.exe", "Bill", A_TickCount)
		KLHook.context_transition := Frame, Child.logs := []
		Same(Expected[2], _KL_ContextDrain(Frame, KLHook.capture_generation, , Expected[1]), "writer " . A_Index)
		Same(Expected[3] == "" ? 0 : 1, Logged(Expected[3] == "" ? "error" : Expected[3]), "writer " . A_Index)
		Same(Expected[2] ? "mail.exe" : "editor.exe", KLHook.prev_app)
		Same(!Expected[2], IsObject(KLHook.context_transition), "an unwritten time stays owned")
	}
	Same("2 1 1", Asked.Length . " " . Asked[1] . " " . Asked[2], "a write refused for now is tried twice")
	Same(0, A_IsCritical)
}

Case_NoIdentity() {
	Front(), Type_("a")
	Keystats.next_event_id := 0
	Focus("mail.exe", "Bill")
	Failure := 0
	try KL_Hook_RefreshContext(true)
	catch Any as Err
		Failure := Err
	Same("ValueError The next event identity must be a positive signed integer.", Type(Failure) . " " . Failure.Message)
	Same("a editor.exe 0", Keystats.buffer_text . " " . KLHook.prev_app . " " . A_IsCritical, "the row typed there is still open")
	Keystats.next_event_id := 100
	Same(true, KL_Hook_RefreshContext(true))
	Same(1, InStr(Rows(), "[a in editor.exe/Letter] editor.exe>mail.exe "))
}





; =================================
; =================================
; ======= 3/ Time held back =======
; =================================
; =================================

Case_Shift() {
	Set(App, Title) => (KLHook.app_entered_at := App, KLHook.title_entered_at := Title)
	Set(1000, 2000), Critical(29)
	KL_Hook_AdvanceContextWatermarks(500, 10000)
	Same("1500 2500 29", Clocks() . " " . A_IsCritical)
	Critical("Off")
	KL_Hook_AdvanceContextWatermarks(8000, 10000)
	Same("9500 10000", Clocks(), "never later than now")
	KL_Hook_AdvanceContextWatermarks(8000, 10000)
	Same("10000 10000", Clocks())
	KL_Hook_AdvanceContextWatermarks(5)
	Same("10005 10005", Clocks())
	KLHook.context_stop := {}
	KL_Hook_AdvanceContextWatermarks(5, 20000)
	Same("10005 10005", Clocks(), "the capture ended already")
	KLHook.context_stop := false
	; An interval already measured keeps its length: the pause is taken from the next one
	KLHook.prev_app := "a", KLHook.prev_title := "t", Set(1000, 2000)
	Frame := _KL_ContextNewFrame("transition", "b", "u", 5000)
	KLHook.context_transition := Frame
	KL_Hook_AdvanceContextWatermarks(300, 10000)
	Same("1000 2000 300 300", Clocks() . " " . Frame.App.Shift . " " . Frame.Title.Shift)
	KL_Hook_AdvanceContextWatermarks(9000, 10000)
	Same("1000 2000 5000 5000", Clocks() . " " . Frame.App.Shift . " " . Frame.Title.Shift)
	Frame.App.Done := true
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("1010 2000", Clocks())
	Frame.Title.Done := true
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("1020 2010", Clocks())
	Frame.App.Done := Frame.Title.Done := false
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("1030 2020", Clocks(), "it began elsewhere since")
	Frame := _KL_ContextNewFrame("transition", "a", "u", 5000), KLHook.context_transition := Frame
	Frame.App.Done := false
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("1040 2020 0 10", Clocks() . " " . Frame.App.Shift . " " . Frame.Title.Shift, "the application did not change")
	Frame := _KL_ContextNewFrame("transition", "a", "t", 5000), KLHook.context_transition := Frame
	Frame.Title.Done := false
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("1050 2030 0", Clocks() . " " . Frame.Title.Shift, "nor the title")
	Last := {EndTick: 6000, Shift: 0}
	KLHook.context_observations := [{EndTick: 5500, Shift: 0}, Last]
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("1050 2030 10 0", Clocks() . " " . Last.Shift . " " . KLHook.context_observations[1].Shift)
	KL_Hook_AdvanceContextWatermarks(9000, 10000)
	Same(4000, Last.Shift)
	KLHook.context_observation_head := 3
	KL_Hook_AdvanceContextWatermarks(10, 10000)
	Same("1060 2040", Clocks(), "all of them were written")
}

; Each clock of the next window starts at its first sight plus the pause since.
Case_ShiftedStart() {
	Front()
	Now := A_TickCount
	Frame := _KL_ContextNewFrame("transition", "b", "u", Now - 1000), KLHook.context_transition := Frame
	Frame.App.Shift := 40, Frame.Title.Shift := 60
	KLHook.context_observations := [{App: "b", Title: "v", EndTick: Now - 500, Config: _KL_ContextConfigStamp(), Shift: 7},
		{App: "c", Title: "v", EndTick: Now - 300, Config: _KL_ContextConfigStamp(), Shift: 9}]
	Same(true, _KL_ContextDrain(Frame, KLHook.capture_generation))
	Next := KLHook.context_transition
	Same("-953 -940 0 7", (KLHook.app_entered_at - Now) . " " . (KLHook.title_entered_at - Now) . " " . Next.App.Shift . " "
		. Next.Title.Shift, "the application goes on, held back; the new title waits")
	Same(Now - 1000, KLHook.context_at)
	Same(true, _KL_ContextDrain(Next, KLHook.capture_generation))
	Next := KLHook.context_transition
	Same("-953 -493 9 9", (KLHook.app_entered_at - Now) . " " . (KLHook.title_entered_at - Now) . " " . Next.App.Shift . " "
		. Next.Title.Shift)
	Same(true, _KL_ContextDrain(Next, KLHook.capture_generation))
	Same("-291 -291", (KLHook.app_entered_at - Now) . " " . (KLHook.title_entered_at - Now))
	Same(true, _KL_ContextDrain(Next, KLHook.capture_generation) == false, "a finished one is no longer the present one")
}

; Whether a held span moved a clock by about this much, and never by less.
Moved(By, Before, After) {
	Same(true, After - Before >= By && After - Before < By + 5000, "moved by " . (After - Before) . " for " . By)
}

Case_Pause() {
	Front(, , 60000, 50000)
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Suspend(true)
	try {
		KL_Hook_RefreshContext(true)
		First := KLHook.suspend_tick
		Same(true, First > 0 && Clocks() == App . " " . Title)
		KLHook.suspend_tick -= 20000
		KL_Hook_RefreshContext(true)
		Moved(20000, App, KLHook.app_entered_at), Moved(20000, Title, KLHook.title_entered_at)
		Same(true, KLHook.suspend_tick >= First)
	} finally Suspend(false)
	Same("", Calls())
	Same(true, KL_Hook_RefreshContext(true))
	Same(0, KLHook.suspend_tick)
}

Case_Locked() {
	Held := () => KLHook.passive.Count . " " . KLHook.suspend_tick
	Front(, , 60000, 50000)
	KL_Hook_SetPassive("system", false)
	Same("0 0", Held())
	Critical(27)
	KL_Hook_SetPassive("system", true)
	Same(27, A_IsCritical), Critical("Off")
	First := KLHook.suspend_tick
	Same(true, KLHook.passive.Has("system") && First > 0)
	; What was lived before the lock is written there, so that its hours stay its own.
	Same(2, Keystats._pending_entries.Length)
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Same(true, Abs(App - First) < 1000 && Abs(Title - First) < 1000, "the stay starts again at the lock")
	KLHook.suspend_tick := First - 20000, KLHook.app_entered_at -= 20000, KLHook.title_entered_at -= 20000
	KL_Hook_SetPassive("system", true)
	Same(First - 20000, KLHook.suspend_tick, "a second lock is the same one")
	; A computer nobody uses is also locked: the absence ends with the last of the two
	KL_Hook_SetPassive("pause", true)
	KL_Hook_SetPassive("system", false)
	Same("1 " . (First - 20000), Held(), "unlocked by nobody")
	Same(2, Keystats._pending_entries.Length, "one absence is closed once")
	KL_Hook_SetPassive("pause", false)
	Same("0 0", Held())
	Moved(0, App, KLHook.app_entered_at), Moved(0, Title, KLHook.title_entered_at)
	; While locked, the screen of the lock is no application
	KL_Hook_SetPassive("system", true), Focus("lock.exe", "Lock")
	Rows := Keystats._pending_entries.Length
	KL_Hook_RefreshContext(true)
	Same("editor.exe " . Rows, KLHook.prev_app . " " . Keystats._pending_entries.Length)
	; Paused and locked: the pause goes on after the lock
	KLHook.suspend_tick := 5, KLHook.app_entered_at := KLHook.title_entered_at := 1
	Suspend(true)
	try KL_Hook_SetPassive("system", false)
	finally Suspend(false)
	Same(true, KLHook.suspend_tick > 5)
	KLHook.passive["system"] := true, KLHook.suspend_tick := 0
	Before := Clocks()
	KL_Hook_SetPassive("system", false)
	Same(Before, Clocks())
	KLHook.suspend_tick := 9
	KL_Hook_SetPassive("system", true)
	Same(9, KLHook.suspend_tick, "the pause before it counts as well")
}

Case_Midnight() {
	Child.clock := "2026-01-03 01:02:03.500"
	Front()
	KLHook.app_entered_at := KLHook.title_entered_at := A_TickCount - 1000
	Before := Clocks()
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Same(Before . " 0", Clocks() . " " . Keystats._pending_entries.Length, "opened after midnight")
	Child.clock := "2026-01-03 00:00:02.500"
	Front(, , 9000, 7000)
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Start := KLHook.app_entered_at
	Same(Start, KLHook.title_entered_at)
	Same("editor.exe> " . (Start - App) . " editor.exe:Letter> " . (Start - Title), Rows())
	Same("2026-01-02 23:59:59.999 2026-01-02 23:59:59.999", Keystats._pending_entries[1]["timestamp"] . " "
		. Keystats._pending_entries[2]["timestamp"])
	Same(true, A_TickCount - Start >= 2500 && A_TickCount - Start < 2500 + 5000)
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Same(2, Keystats._pending_entries.Length, "asked twice, written once")
	; No title, or one whose clock never started
	Front(, "", 9000, 7000)
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Front(, , 9000), KLHook.title_entered_at := 0
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Same("4 app_switch 0", Keystats._pending_entries.Length . " " . Keystats._pending_entries[4]["type"] . " " . KLHook.title_entered_at)
	Child.clock := "2026-01-03 00:01:00.000"
	if A_TickCount > 70000 {
		Front(, , 65000, 1000)
		Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
		Same("5 app_switch", Keystats._pending_entries.Length . " " . Keystats._pending_entries[5]["type"])
		Same(true, A_TickCount - KLHook.app_entered_at >= 60000)
	}
}

Case_MidnightRefused() {
	Front(, , 9000, 7000)
	Before := Clocks()
	Refused := (Label, Answer) => Same(Answer . " " . Before . " 0", KL_Hook_SplitContextAtMidnight("2026-01-02") . " " . Clocks() . " "
		. Keystats._pending_entries.Length, Label)
	for Clock in ["2026-01-02 00:00:02.500", "2026-01-03 00:00:02", " 2026-01-03 00:00:02.500"] {
		Child.clock := Clock
		Refused("clock " . A_Index, 0)
		Same(1, Logged("error Keystats Midnight context split refused: the wall clock " . Clock . " is not past 2026-01-02."))
	}
	Child.clock := "2026-01-03 00:00:02.500"
	Keystats.initialized := false, Refused("closed", 0), Keystats.initialized := true
	KLHook.capture_stopping := true, Refused("stopping", 0), KLHook.capture_stopping := false
	Suspend(true)
	try Refused("paused", 0)
	finally Suspend(false)
	for Name in ["context_transition", "context_stop"] {
		KLHook.%Name% := {}, Refused(Name, 0), KLHook.%Name% := false
		Same(1, Logged("warn Keystats Context split deferred to the pending context transition."))
	}
	KLHook.prev_app := "", Refused("no window", 1), KLHook.prev_app := "editor.exe"
	App := KLHook.app_entered_at
	KLHook.app_entered_at := 0
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Same("0 0", KLHook.app_entered_at . " " . Keystats._pending_entries.Length)
	KLHook.app_entered_at := App
	MetricsFilters.disabled_apps := Map("editor.exe", true)
	Same(true, KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Same(0, Keystats._pending_entries.Length)
	Same(1, Logged("warn Keystats A closed context share was not recorded (privacy or pause refusal)."))
}

Child_Main([Case_First, Case_Changes, Case_Period, Case_Unreadable, Case_Private, Case_Waiting, Case_Refused, Case_WriterAnswers,
	Case_NoIdentity, Case_Shift, Case_ShiftedStart, Case_Pause, Case_Locked, Case_Midnight, Case_MidnightRefused])
ExitApp(0)
