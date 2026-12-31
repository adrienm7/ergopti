; tests/fixtures/metrics/journal/context_receipts_body.ahk

; ==============================================================================
; MODULE: Window Receipt Cases
; DESCRIPTION:
; Each question the owner of the window times asks before it writes, moves or ends
; a time: answered exactly, for every single thing that can have changed since.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include window_time.ahk


; A change to letter, held or running, waiting to be written: its two clocks are owned.
Owned(App := "mail.exe", Title := "Bill") {
	Front()
	Frame := _KL_ContextNewFrame("transition", App, Title, A_TickCount)
	KLHook.context_transition := Frame
	Frame.App.Writer := Frame.Title.Writer := {}
	return Frame
}

Fields(Clock) => Clock.Required . Clock.Done . Clock.Filtered . Clock.Writer . " " . Clock.Shift





; ============================
; ============================
; ======= 1/ Questions =======
; ============================
; ============================

Case_Config() {
	MetricsFilters.private_browsing := MetricsFilters.system_auth := true
	Stamp := _KL_ContextConfigStamp()
	Same("4 1 0 1", Stamp.Length . " " . Stamp[2] . " " . Stamp[3] . " " . Stamp[4])
	Same(true, _KL_ContextConfigCurrent(Stamp))
	for Name, Value in Map("disabled_apps", Map(), "private_browsing", false, "secure_field", true, "system_auth", false) {
		Before := MetricsFilters.%Name%
		MetricsFilters.%Name% := Value
		Same(false, _KL_ContextConfigCurrent(Stamp), Name)
		MetricsFilters.%Name% := Before
	}
	Same(true, _KL_ContextConfigCurrent(Stamp))
}

; A list changed twice may stand where the first one was: it is another list.
Case_ConfigAddress() {
	MetricsFilters.disabled_apps := Map()
	Stamp := _KL_ContextConfigStamp(), Privacy := _KL_CaptureLlmJournalPrivacy()
	First := ObjPtr(MetricsFilters.disabled_apps), Others := []
	MetricsFilters.disabled_apps := Map()
	loop 2000 {
		List := Map("bank.exe", true)
		if ObjPtr(List) == First
			break
		Others.Push(List)
	}
	MetricsFilters.disabled_apps := List
	Same(false, _KL_ContextConfigCurrent(Stamp))
	Same(false, _KL_LlmJournalPrivacyStillCurrent(Privacy))
	MetricsFilters.disabled_apps := Map()
}

Case_Privacy() {
	KLPasswordCache.generation := 9
	Open := _KL_ContextPrivacyStamp()
	Same("0 " . MetricsFocusCache.generation, Open.Password . " " . Open.Focus)
	KLPasswordCache.generation := 10
	Same(true, _KL_ContextPrivacyCurrent(Open), "without the password filter its answers do not count")
	MetricsFocusCache.generation += 1
	Same(false, _KL_ContextPrivacyCurrent(Open))
	MetricsFilters.secure_field := true
	Guarded := _KL_ContextPrivacyStamp()
	Same("10 1 0", Guarded.Password . " " . _KL_ContextPrivacyCurrent(Guarded) . " " . _KL_ContextPrivacyCurrent(Open))
	KLPasswordCache.generation := 11
	Same(false, _KL_ContextPrivacyCurrent(Guarded))
	KLPasswordCache.generation := 10, MetricsFilters.system_auth := true
	Same(false, _KL_ContextPrivacyCurrent(Guarded))
}

Case_Epoch() {
	Now := KLHook.capture_generation
	Ask(Paused := false) {
		if Paused
			Suspend(true)
		try return _KL_ContextEpochCurrent(Now) . _KL_ContextEpochCurrent(Now, true) . _KL_ContextEpochCurrent(Now + 1)
			. _KL_ContextEpochCurrent(Now + 1, true)
		finally Suspend(false)
	}
	Same("1000 0000", Ask() . " " . Ask(true))
	KLHook.capture_stopping := true
	Same("0100 0100", Ask() . " " . Ask(true), "an end is written even while paused")
	Keystats.initialized := false
	Same("0000", Ask())
	KLHook.capture_stopping := false
	Same("0000", Ask())
}

Case_FrameOwner() {
	Frame := {Mode: "transition"}, Tail := {Mode: "tail"}
	Ask() => _KL_ContextFrameCurrent(Frame) . " " . _KL_ContextFrameCurrent(Tail)
	Same("0 0", Ask())
	KLHook.context_transition := Frame, KLHook.context_stop := {Tail: Frame}
	Same("1 0", Ask())
	KLHook.context_transition := Tail, KLHook.context_stop := {Tail: Tail}
	Same("0 1", Ask())
}

Case_NewFrame() {
	Front()
	App := KLHook.app_entered_at, Title := KLHook.title_entered_at
	Ask(Args*) {
		Frame := _KL_ContextNewFrame(Args*)
		Same(App . " " . Title . " 77", Frame.App.Origin . " " . Frame.Title.Origin . " " . Frame.EndTick)
		Same("0 0 0 0 1", Frame.Prepared . " " . Frame.BufferStaged . " " . Frame.PrepareToken . " " . Frame.Completed . " "
			. _KL_ContextConfigCurrent(Frame.Config))
		return Frame.Mode . " " . Frame.OldApp . ">" . Frame.NewApp . " " . Fields(Frame.App) . ", " . Frame.OldTitle . ">" . Frame.NewTitle
			. " " . Fields(Frame.Title)
	}
	Same("transition editor.exe>mail.exe 1000 0, Letter>Bill 1000 0", Ask("transition", "mail.exe", "Bill", 77))
	Same("transition editor.exe>mail.exe 1000 0, Letter>Letter 1000 0", Ask("transition", "mail.exe", "Letter", 77), "another window of that name")
	Same("transition editor.exe>editor.exe 0100 0, Letter>letter 1000 0", Ask("transition", "editor.exe", "letter", 77))
	Same("transition editor.exe> 0100 0, Letter>Letter 0100 0", Ask("transition", "", "Letter", 77), "an unknown owner is no other application")
	Same("tail editor.exe> 1000 0, Letter> 1000 0", Ask("tail", "", "", 77))
	KLHook.prev_title := ""
	Same("tail editor.exe> 1000 0, > 0100 0", Ask("tail", "", "", 77))
	KLHook.prev_app := "", KLHook.prev_title := "Letter"
	Same("tail > 0100 0, Letter> 1000 0", Ask("tail", "", "", 77))
}

; What takes a clock away from its writer.
_Losses(Frame, Name) => [() => 0, () => (KLHook.context_transition := {}), () => (KLHook.capture_generation += 1),
	() => (KLHook.capture_stopping := true), () => (Frame.%Name%.Done := true), () => (Frame.%Name%.Writer := {}),
	() => (KLHook.%Name = "App" ? "prev_app" : "prev_title"% := "Other"),
	() => (KLHook.%Name = "App" ? "app_entered_at" : "title_entered_at"% += 1),
	() => (KLHook.%Name = "App" ? "prev_title" : "prev_app"% := "Other")]

Case_ClockOwner() {
	for Name in ["App", "Title"] {
		Text := ""
		loop 9 {
			_Child_Open("receipt")
			Frame := Owned(), Token := Frame.%Name%.Writer, Generation := KLHook.capture_generation, Privacy := _KL_ContextPrivacyStamp()
			_Losses(Frame, Name)[A_Index].Call()
			Text .= _KL_ContextClockCurrent(Frame, Name, Token, Generation, false)
				. _KL_ContextAppendCurrent(Frame, Name, Token, Generation, false, Privacy) . " "
		}
		Same("11 00 00 00 00 00 00 00 11 ", Text, Name . ": each clock has its own owner")
	}
	Frame := Owned(), Token := Frame.App.Writer, Generation := KLHook.capture_generation, Privacy := _KL_ContextPrivacyStamp()
	Ask() => _KL_ContextAppendCurrent(Frame, "App", Token, Generation, false, Privacy)
	Same(true, Ask())
	MetricsFocusCache.generation += 1
	Same(false, Ask(), "judged for another window")
	Privacy := _KL_ContextPrivacyStamp()
	Same(true, Ask())
	MetricsFilters.system_auth := true, Privacy := _KL_ContextPrivacyStamp()
	Same(false, Ask(), "seen under other choices")
}

Case_Advance() {
	for Name in ["App", "Title"] {
		Text := ""
		loop 9 {
			_Child_Open("receipt")
			Frame := Owned(), Token := Frame.%Name%.Writer, Generation := KLHook.capture_generation
			_Losses(Frame, Name)[A_Index].Call()
			Text .= _KL_ContextAdvanceClock(Frame, Name, Token, Generation, false, true) . Frame.%Name%.Filtered . " "
		}
		Same("11 00 01 01 00 00 01 01 11 ", Text, Name . ": a refusal is kept even when the clock may not move")
	}
	Front()
	Frame := _KL_ContextNewFrame("transition", "mail.exe", "Bill", 5000), KLHook.context_transition := Frame
	Frame.App.Writer := Token := {}, Frame.App.Shift := 30
	Critical(23)
	Same(true, _KL_ContextAdvanceClock(Frame, "App", Token, KLHook.capture_generation, false))
	Same("23 mail.exe 5030 Letter", A_IsCritical . " " . KLHook.prev_app . " " . KLHook.app_entered_at . " " . KLHook.prev_title)
	Same("1100 30", Fields(Frame.App))
	Critical("Off")
	Frame.Title.Writer := Token, Frame.Title.Shift := 40
	Same(true, _KL_ContextAdvanceClock(Frame, "Title", Token, KLHook.capture_generation, false))
	Same("Bill 5040 5030", KLHook.prev_title . " " . KLHook.title_entered_at . " " . KLHook.app_entered_at)
	Same("1100 40", Fields(Frame.Title))
	; The last window ends with no other
	Frame := _KL_ContextNewFrame("tail", "", "", 9000), KLHook.context_stop := {Tail: Frame}, KLHook.capture_stopping := true
	Frame.App.Writer := Token, Frame.App.Shift := 30
	Same(true, _KL_ContextAdvanceClock(Frame, "App", Token, KLHook.capture_generation, true))
	Same(" 0", KLHook.prev_app . " " . KLHook.app_entered_at)
}

Case_Origin() {
	Same("15 0", _KL_ContextClockOrigin(10, 5) . " " . _KL_ContextClockOrigin(0, 0))
	for Args in [[-1, 5], [5, -1], ["5", 5], [5, "5"]] {
		Failure := ""
		try _KL_ContextClockOrigin(Args*)
		catch ValueError as Err
			Failure := Err.Message
		Same(1, InStr(Failure, "Monotonic ticks must be nonnegative"), "origin " . A_Index)
	}
}

Case_StopOwner() {
	Stop := {}, Now := KLHook.capture_generation
	Ask() => _KL_ContextStopCurrent(Stop, Now) . _KL_ContextStopCurrent(false, Now) . _KL_ContextStopCurrent(false, Now + 1)
	Same("000", Ask())
	KLHook.capture_stopping := true
	Same("010", Ask())
	KLHook.context_stop := Stop
	Same("100", Ask())
	KLHook.context_stop := {}
	Same("000", Ask())
	KLHook.context_stop := Stop, KLHook.capture_stopping := false
	Same("000", Ask())
}





; ==============================
; ==============================
; ======= 2/ Preparation =======
; ==============================
; ==============================

Case_Prepare() {
	Ask(Frame, Stopped := false) => _KL_ContextPrepare(Frame, KLHook.capture_generation, Stopped)
	Frame := Owned()
	Type_("a")
	KLHook.context_transition := {}
	Same("0 0 editor.exe", Ask(Frame) . " " . Frame.Prepared . " " . Keystats.session_app)
	KLHook.context_transition := Frame
	Same(false, _KL_ContextPrepare(Frame, KLHook.capture_generation + 1, false))
	Same("1 1 1 mail.exe/Bill", Ask(Frame) . " " . Frame.Prepared . " " . Frame.BufferStaged . " " . Keystats.session_app . "/" . Keystats.session_title)
	Same("[a in editor.exe/Letter]", Rows())
	Token := Frame.PrepareToken
	Same("1 1", Ask(Frame) . " " . (Frame.PrepareToken == Token), "prepared once")
	Same("1 0 0", _KL_ContextPrepareCurrent(Frame, Token, KLHook.capture_generation, false) . " "
		. _KL_ContextPrepareCurrent(Frame, {}, KLHook.capture_generation, false) . " "
		. _KL_ContextPrepareCurrent(Frame, Token, KLHook.capture_generation + 1, false))
	KLHook.context_transition := {}
	Same(false, _KL_ContextPrepareCurrent(Frame, Token, KLHook.capture_generation, false))
	; Nothing to write: the names follow, the row typed there stays open
	Frame := Owned("", "Letter")
	Type_("b")
	Same("1 0 /Letter b", Ask(Frame) . " " . Frame.BufferStaged . " " . Keystats.session_app . "/" . Keystats.session_title . " " . Keystats.buffer_text)
	; Already named while an earlier change was written
	Frame := Owned("", "Letter"), Frame.BufferStaged := true
	Same("1 editor.exe", Ask(Frame) . " " . Keystats.session_app)
	Frame := Owned(), Frame.BufferStaged := true
	Same("1 editor.exe/Letter", Ask(Frame) . " " . Keystats.session_app . "/" . Keystats.session_title)
}

Case_PrepareRefused() {
	Ask(Frame, Stopped := false) => _KL_ContextPrepare(Frame, KLHook.capture_generation, Stopped)
	Frame := Owned(), Keystats._flush_in_progress := true
	Same("0 0", Ask(Frame) . " " . Frame.Prepared, "a write under way comes first, even with no key waiting")
	Keystats._flush_in_progress := false
	; A private row is dropped: nothing is left to wait for
	Front("bank.exe"), Type_("s"), MetricsFilters.disabled_apps := Map("bank.exe", true)
	Frame := _KL_ContextNewFrame("transition", "mail.exe", "Bill", A_TickCount), KLHook.context_transition := Frame
	Same("1 0 0", Ask(Frame) . " " . Keystats._pending_entries.Length . " " . Keystats._retry_snapshots.Length)
	; The end of a paused capture keeps the row it may not write yet
	MetricsFilters.disabled_apps := Map(), Front(), Type_("c")
	KLHook.capture_stopping := true
	Frame := _KL_ContextNewFrame("tail", "", "", A_TickCount), KLHook.context_stop := {Tail: Frame}
	Suspend(true)
	try Same("0 1 0", Ask(Frame, true) . " " . Keystats._retry_snapshots.Length . " " . Frame.Prepared)
	finally Suspend(false)
	Same("1 editor.exe [c in editor.exe/Letter]", Ask(Frame, true) . " " . Keystats.session_app . " " . Rows(), "an end names no other window")
}





; ==========================
; ==========================
; ======= 3/ Writing =======
; ==========================
; ==========================

; Publishes one clock and answers "answer done filtered asked": how often the
; writer was called.
Publish(Frame, Name, Writer := 0, Stopped := false) {
	Asked := 0
	Counted(Row, &Later, Args*) {
		Asked += 1
		return Writer ? Writer(Row, &Later, Args*) : KL_AppendLog(Row, &Later, Args*)
	}
	Answer := _KL_ContextPublishClock(Frame, Name, KLHook.capture_generation, Stopped, Counted)
	return Answer . " " . Frame.%Name%.Done . " " . Frame.%Name%.Filtered . " " . Asked
}

Case_PublishClock() {
	Frame := Owned()
	KLHook.context_transition := {}
	Same("0 0 0 0", Publish(Frame, "App"))
	KLHook.context_transition := Frame
	Same("1 1 0 1", Publish(Frame, "App"))
	Same("1 1 0 0", Publish(Frame, "App"), "written once")
	Same("1 1 0 1", Publish(Frame, "Title"))
	; What has no row only moves
	Front(, "")
	Frame := _KL_ContextNewFrame("transition", "mail.exe", "Bill", A_TickCount), KLHook.context_transition := Frame
	Same("1 1 0 1", Publish(Frame, "App"))
	Same("1 1 0 0 Bill", Publish(Frame, "Title") . " " . KLHook.prev_title)
	Front("")
	Frame := _KL_ContextNewFrame("transition", "mail.exe", "Bill", A_TickCount), KLHook.context_transition := Frame
	Same("1 1 0 0", Publish(Frame, "App"))
	Same("1 1 0 0", Publish(Frame, "Title"))
	; What is private is refused without asking the writer
	Frame := Owned(), Frame.App.Filtered := true
	Same("1 1 1 0 mail.exe", Publish(Frame, "App") . " " . KLHook.prev_app)
	Frame := Owned(), MetricsFilters.system_auth := true
	Same("1 1 1 0", Publish(Frame, "App"))
	MetricsFilters.system_auth := false
	Frame := Owned("bank.exe"), MetricsFilters.disabled_apps := Map("bank.exe", true), Frame.Config := _KL_ContextConfigStamp()
	Same("1 1 1 0", Publish(Frame, "App"), "the application it goes to is private")
	KLHook.capture_stopping := true
	Front("", ""), KLHook.prev_title := "Letter", KLHook.prev_app := "editor.exe"
	Frame := _KL_ContextNewFrame("tail", "bank.exe", "", A_TickCount), KLHook.context_stop := {Tail: Frame}
	Same("1 1 0 1", Publish(Frame, "App", , true), "an end goes nowhere")
}

Case_PublishRefused() {
	Ends := () => (KLHook.capture_generation += 1)
	Takes := (Name) => (Args*) => (KLHook.context_transition.%Name%.Writer := {}, false)
	Accepts := (Row, &Later, Guard := 0, Commit := 0, Frozen := 0, Refuse := 0) => (Commit.Call(), Ends(), true)
	Breaks := (Row, &Later, Guard := 0, Commit := 0, Frozen := 0, Refuse := 0) => (Commit.Call(), Ends(), Broken_())
	Refuses := (Row, &Later, Args*) => (Later := true, false)
	; A call that takes the capture away answers no, whatever was written
	Same("0 1 0 1", Publish(Owned(), "App", Accepts))
	Same("0 1 0 1", Publish(Owned(), "App", Breaks))
	Same(1, Logged("error Keystats Context App publication remains pending: no answer."))
	Same("0 0 0 1", Publish(Owned(), "App", Takes("App")), "another writer has it")
	Same("0 0 0 1", Publish(Owned(), "Title", (*) => false))
	Same("0 0 0 1", Publish(Owned(), "Title", (*) => true))
	Same(1, Logged("error Keystats Context Title writer returned success without its exact clock acknowledgment."))
	Same("0 0 0 2", Publish(Owned(), "Title", Refuses))
	Same("0 0 0 1", Publish(Owned(), "Title", (Row, &Later, Args*) => (Later := true, KLHook.context_transition.Title.Writer := {}, false)),
		"a write to try again is not taken from its new writer")
	Frame := Owned(), Frame.NewApp := {}
	Same("1 1 1 0", Publish(Frame, "App"), "a window nobody can judge is private")
	Same(1, Logged("warn Keystats Captured context destination could not be classified: "))
	Frame := Owned(), Type_("a")
	Keystats._pending_entries := 0
	Same("0 0", _KL_ContextPrepare(Frame, KLHook.capture_generation, false) . " " . Frame.Prepared)
	Same(1, Logged("error Keystats Context buffer preparation remains pending: "))
}

Case_DrainAnswers() {
	Frame := Owned()
	Generation := KLHook.capture_generation
	Same("1 1", _KL_ContextDrain(Frame, Generation) . " " . Frame.Completed)
	Same("0 0", IsObject(KLHook.context_transition) . " " . _KL_ContextDrain(Frame, Generation), "a finished one is asked no more")
	KLHook.context_transition := Frame
	Same("1 0", _KL_ContextDrain(Frame, Generation) . " " . _KL_ContextDrain(Frame, Generation + 1))
	Frame := Owned()
	KLHook.context_transition := {}
	Same("0 0", _KL_ContextDrain(Frame, Generation) . " " . Frame.Completed)
	Frame := Owned()
	Same("0 0 0", _KL_ContextDrain(Frame, Generation, false, (*) => false) . " " . Frame.Completed . " " . Frame.App.Done)
	Same(false, _KL_ContextProject(MetricsFocusCache.state, A_TickCount, Generation + 1))
}





; =================================
; =================================
; ======= 4/ Seen meanwhile =======
; =================================
; =================================

Case_Stage() {
	Now := KLHook.capture_generation
	Ask(Snapshot, Generation := Now) => _KL_ContextStageObserved(0, Snapshot, 5000, Generation)
	Front(), Focus("mail.exe", "Bill")
	State := MetricsFocusCache.state
	Same("0 0 0", Ask(State, Now + 1) . " " . Ask(0) . " " . Ask({valid: true, process_name: "mail.exe", title: "Bill"}))
	Same("editor.exe ", Keystats.session_app . " " . Calls())
	for Bad in [{}, {valid: false}] {
		MetricsFocusCache.state := Bad
		Same("0 roi-discard", Ask(Bad) . " " . Calls())
	}
	MetricsFocusCache.state := State
	; Nothing waits: it becomes the change to write
	Type_("a")
	Same("1 roi-context mail.exe", Ask(State) . " " . Calls())
	Frame := KLHook.context_transition
	Same("mail.exe/Bill 5000 1 0 1 mail.exe/Bill", Frame.NewApp . "/" . Frame.NewTitle . " " . Frame.EndTick . " " . Frame.BufferStaged . " "
		. KLHook.context_observations.Length . " " . Keystats._retry_snapshots.Length . " " . Keystats.session_app . "/" . Keystats.session_title)
	Same("1 0", Ask(State) . " " . KLHook.context_observations.Length, "the same window is seen once")
	; A window that differs by its name only, or by its application only
	for Row in [["mail.exe", "bill"], ["web.exe", "bill"]] {
		Focus(Row*), Type_("b")
		Same("1 " . A_Index, Ask(MetricsFocusCache.state) . " " . KLHook.context_observations.Length)
		Seen := KLHook.context_observations[-1]
		Same(Row[1] . "/" . Row[2] . " 5000 0 1", Seen.App . "/" . Seen.Title . " " . Seen.EndTick . " " . Seen.Shift . " "
			. _KL_ContextConfigCurrent(Seen.Config))
	}
	Same(3, Keystats._retry_snapshots.Length)
}

; The change being prepared takes its own keys first.
Case_StageUnnamed() {
	Front(), Type_("a")
	Frame := _KL_ContextNewFrame("transition", "mail.exe", "Bill", 4000), KLHook.context_transition := Frame
	Focus("web.exe", "News")
	Same(true, _KL_ContextStageObserved(Frame, MetricsFocusCache.state, 5000, KLHook.capture_generation))
	Same("1 1 1 web.exe/News", Frame.BufferStaged . " " . Keystats._retry_snapshots.Length . " " . KLHook.context_observations.Length . " "
		. Keystats.session_app . "/" . Keystats.session_title)
	Same("editor.exe/Letter", Keystats._retry_snapshots[1].App . "/" . Keystats._retry_snapshots[1].Title)
	Front(), KLHook.context_observations := [], Keystats._retry_snapshots := []
	Frame := _KL_ContextNewFrame("transition", "web.exe", "News", 4000), KLHook.context_transition := Frame
	Same("1 0 web.exe", _KL_ContextStageObserved(Frame, MetricsFocusCache.state, 5000, KLHook.capture_generation) . " "
		. KLHook.context_observations.Length . " " . Keystats.session_app, "it is the window it was going to")
	Same(0, Keystats._retry_snapshots.Length, "nothing was typed in the window it left")
}





; ======================
; ======================
; ======= 5/ End =======
; ======================
; ======================

; The time of the application in the row the end wrote.
Spent() => Keystats._pending_entries[1]["duration_ms"]

Case_CloseHeld() {
	Close() => _KL_ContextCloseTail()
	Front(, , 60000, 50000)
	Same("0 0", Close() . " " . IsObject(KLHook.context_stop))
	KLHook.capture_stopping := true, KLHook.passive := Map("system", true), KLHook.suspend_tick := Held := A_TickCount - 20000
	Same(true, Close())
	Same(true, Spent() >= 40000 && Spent() < 60000, "a locked screen is no time in the window: " . Spent())
	Same(true, KLHook.suspend_tick > Held, "the lock counts from here")
	Same("0 1", KLHook.context_at . " " . KLHook.context_stop.Tail.Completed)
	Same(true, Close(), "asked again, it is done")
	Same(2, Keystats._pending_entries.Length)
	; Neither locked nor paused, or not known since when: the whole time counts
	for Row in [[Map(), A_TickCount - 20000], [Map("system", true), 0]] {
		Keystats._pending_entries := [], KLHook.context_stop := false
		Front(, , 60000, 50000)
		KLHook.passive := Row[1], KLHook.suspend_tick := Row[2]
		Same(true, Close())
		Same(true, Spent() >= 60000, "row " . A_Index . ": " . Spent())
		Same(Row[2], KLHook.suspend_tick)
	}
	Keystats._pending_entries := [], KLHook.context_stop := false
	Front(, , 60000, 50000)
	KLHook.passive := Map("system", true), KLHook.suspend_tick := 1
	Same(true, Close())
	Same(true, Spent() < 50000, "held since the computer started: " . Spent())
}

Case_CloseOvertaken() {
	Close(Writer) {
		_Child_Open("receipt")
		Owned()
		KLHook.capture_stopping := true
		return _KL_ContextCloseTail(Writer)
	}
	Writes(Then_) => (Row, &Later, Guard := 0, Commit := 0, Args*) => (Commit.Call(), Then_(), true)
	Same(true, Close(Writes(() => 0)))
	Same(false, Close((*) => false))
	Same(false, Close(Writes(() => (KLHook.context_stop := {EndTick: A_TickCount, Tail: false}))), "another end began")
	Same(false, Close(Writes(() => (KLHook.capture_stopping := false))), "the capture runs again")
}

Child_Main([Case_Config, Case_ConfigAddress, Case_Privacy, Case_Epoch, Case_FrameOwner, Case_NewFrame, Case_ClockOwner, Case_Advance, Case_Origin, Case_StopOwner,
	Case_Prepare, Case_PrepareRefused, Case_PublishClock, Case_PublishRefused, Case_DrainAnswers, Case_Stage, Case_StageUnnamed,
	Case_CloseHeld, Case_CloseOvertaken])
ExitApp(0)
