; tests/fixtures/metrics/journal/capture_barriers_body.ahk

; ==============================================================================
; MODULE: Capture Barrier Cases
; DESCRIPTION:
; What the capture does when something changes in the middle of one step: a filter
; switched back, a capture that ends between two questions, a stop begun and
; followed by a new start inside another stop. Each answer is asked at the exact
; step where the change falls.
;
; FEATURES & RATIONALE:
; 1. A change is put inside a step by a field that tells when it is read or
;    written: no timer, so the same step is met each time.
; 2. What only holds because no other thread can come between is told by
;    A_IsCritical at that step.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include window_time.ahk
#Include ../recorded_rows.ahk

global HIGH := Chr(0xD83D), LOW := Chr(0xDE00)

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
	return RTrim(Text)
}

; One key taken off the queue and judged, unless told otherwise.
Taken(Kind, Text, Vk, Judged := true, Tick := 1010) {
	Intent := _KL_Hook_CaptureInput(Kind, Text, Vk, 1, , Tick, , Source)
	KLHook.capture_queue.Pop()
	Intent.filtered := false, Intent.activity := true
	if Judged
		_KL_Hook_PrepareInput(Intent)
	return Intent
}

; Something changes right after a measured step.
At(Label, Change) => Child.step := (Name, *) => Name = Label ? Change.Call() : 0

End_(*) => KLHook.capture_generation += 1

; Runs Body while Read is told each look at a field, just before it, and Written each
; new value, just after it.
Watched(Owner, Name, Read, Written, Body) {
	Held := Owner.HasOwnProp(Name) ? Owner.%Name% : 0
	Get_(This) {
		Read.Call(Held)
		return Held
	}
	Set_(This, Value) {
		Held := Value
		Written.Call(Value)
	}
	Owner.DefineProp(Name, {Get: Get_, Set: Set_})
	try return Body.Call()
	finally Owner.DefineProp(Name, {Value: Held})
}
Nothing(*) => 0

; A change made once, however often it is asked for.
Once(Change) {
	Done := false
	Ask(*) {
		if Done
			return
		Done := true
		Change.Call()
	}
	return Ask
}





; =============================
; =============================
; ======= 1/ The window =======
; =============================
; =============================

Case_MidnightShares() {
	Child.clock := "2026-01-03 00:00:02.500"
	Front(, , 9000, 7000)
	Same("1 2 0", KL_Hook_SplitContextAtMidnight("2026-01-02") . " " . Keystats._pending_entries.Length . " " . Logged("warn"),
		"what was written is not told as lost")
	; The application was excluded, then no longer, between its row and its title's
	Front(, , 9000, 7000)
	MetricsFilters.disabled_apps := Map("editor.exe", true)
	Watched(Keystats, "health_privacy_hits", Nothing, (*) => MetricsFilters.disabled_apps := Map(),
		() => KL_Hook_SplitContextAtMidnight("2026-01-02"))
	Same("3 window_switch 1", Keystats._pending_entries.Length . " " . Keystats._pending_entries[3]["type"] . " "
		. Logged("warn Keystats Midnight context split share for 2026-01-02 was not recorded"), "one share of two is told as lost")
}

; The shortest time there is, one millisecond, belongs to the closed day too.
Case_MidnightOneTick() {
	Child.clock := "2026-01-03 00:00:00.000"
	loop 5000 {
		Front(, , 1, 1)
		KLHook.app_entered_at := KLHook.title_entered_at := (Now := A_TickCount) - 1
		KL_Hook_SplitContextAtMidnight("2026-01-02")
		if KLHook.app_entered_at = Now {
			Same("editor.exe> 1 editor.exe:Letter> 1", Rows())
			return
		}
		Keystats._pending_entries := []
	}
	throw Error("the clock moved at each of the tries")
}

; An hour is sixty minutes: told only where the computer is up for longer than that.
Case_MidnightHours() {
	Child.clock := "2026-01-03 01:00:00.000"
	if A_TickCount > 3610000 {
		Front(, , 3605000, 3605000)
		KL_Hook_SplitContextAtMidnight("2026-01-02")
		Same(2, Keystats._pending_entries.Length)
	}
}

Case_WindowWhileStopping() {
	Front()
	KLHook.capture_stopping := true, KLHook.suspend_tick := 5
	Before := Clocks()
	Same("0 5 " . Before, KL_Hook_RefreshContext(true) . " " . KLHook.suspend_tick . " " . Clocks(), "the stop owns the pause it measures")
}

Case_WindowAsked() {
	Asked := 0
	Ask() => (Asked += 1, MetricsFocusCache.state)
	Front(), Type_("a")
	Keystats._flush_in_progress := true, Focus("mail.exe", "Bill")
	Same(false, KL_Hook_RefreshContext(true))
	Same("0 1", KL_Hook_RefreshContext(true, Ask) . " " . Asked, "the reader it was given, while a row waits")
	Keystats._flush_in_progress := false
	Same(true, KL_Hook_RefreshContext(true))
	; The capture ends while the waiting row is looked for
	Asked := 0
	Answer := Watched(KLHook, "context_transition", Once(End_), Nothing, () => KL_Hook_RefreshContext(true, Ask))
	Same("0 0", Answer . " " . Asked, "an ended capture looks at no window")
}





; ============================
; ============================
; ======= 2/ Activity ========
; ============================
; ============================

Case_ActivityGuard() {
	Ready()
	Asked := 0
	Same(0, KL_Hook_NoteActivity(false, true, 1010, false, () => ++Asked = 1))
	Same("1000 1000", KLWatch.last_authorized_tick . " " . KLHook.last_tick, "withdrawn before the session hears of it")
	Held := ""
	Note() {
		Held .= A_IsCritical ? "held " : "open "
		return true
	}
	Same(10, KL_Hook_NoteActivity(true, true, 1010, false, Note))
	Same("held held ", Held, "the answer and the clock it allows are one step")
	Same(0, A_IsCritical)
}





; ===========================
; ===========================
; ======= 3/ One key ========
; ===========================
; ===========================

Case_ReceiptFields() {
	Ready()
	Bare := _KL_Hook_CaptureInput("char", "a", 0, 0)
	Same("0 0 0", Bare.source_hook . " " . Bare.filter_fn . " " . Bare.ergo_fn, "what was not given is absent")
	KLHook.capture_queue := []
	Seen := ""
	Look(*) {
		Head := KLHook.capture_queue[1]
		Seen .= Head.kind . "<" . Head.character . "><" . Head.vk . "><" . Head.sc . "> "
		return false
	}
	KL_Hook_OnChar(Source, "a", Look, 1010)
	KL_Hook_OnKeyDown(Source, 0x0D, 28, Look, 1020)
	Same("char<a><0><0> key<><13><28> ", Seen, "a character names no key, a key no character")
	KLHook.capture_stopping := true
	Char("b", 1030)
	Same(0, Child.logs.Length, "a character that comes too late is no failure")
}

; A field that holds nothing says so, whoever emptied it.
Case_Emptied() {
	Ready()
	Char("a", 1010)
	Same("0 0", KLHook.capture_owner . " " . Keystats.scalar_fragment)
	Char(HIGH, 1020), Key(0x41, 1030)
	Same("0", Keystats.scalar_fragment, "a key ends the half before it")
	Char(HIGH, 1040)
	_KL_Hook_CommitInput(Taken("char", "x", 0, false, 1050))
	Same("0", Keystats.scalar_fragment, "so does a character withdrawn")
	Char(HIGH, 1060)
	Late := Taken("char", "x", 0, true, 1070), Late.filtered := true
	MetricsFilters.system_auth := true
	_KL_Hook_CommitInput(Late)
	Same("0", Keystats.scalar_fragment, "and a private one, when the half no longer holds")
	MetricsFilters.system_auth := false
	Key(0x0D, 1080)
	Same(true, IsObject(KLHook.control_char_echo))
	KL_Hook_OnKeyUp(Source, 0x0D, 1)
	Same("0", KLHook.control_char_echo, "a released key has no echo")
	Key(0x0D, 1090)
	KL_Hook_InvalidateCapture()
	Same("0", KLHook.control_char_echo, "nor has one of an ended capture")
}

Case_EndedEcho() {
	Ready()
	Enter := Taken("key", "", 0x0D)
	Same(true, _KL_Hook_CommitInput(Enter))
	Echo := Taken("char", "`n", 0)
	End_()
	Same(false, _KL_Hook_CommitInput(Echo), "an ended capture takes no echo either")
}

; A key found private stays so, were the filter switched back an instant later.
Case_StaysPrivate() {
	Ready()
	Intent := Taken("char", "a", 0)
	MetricsFilters.system_auth := true
	At("KL.NoteActivity", () => MetricsFilters.system_auth := false)
	Same("1 1 <>", _KL_Hook_CommitInput(Intent) . " " . Keystats.health_privacy_hits . " <" . Tokens() . ">")
}

; It becomes private, or its capture ends, between two questions of the last step.
Case_BetweenQuestions() {
	Ready()
	At("KL.NoteActivity", () => MetricsFilters.system_auth := true)
	Same(true, _KL_Hook_CommitInput(Taken("char", "a", 0)))
	Same("1 1010 1 1010", Keystats.health_privacy_hits . " " . KLHook.last_tick . " " . KLWatch.privacy_interrupted . " "
		. KLWatch.privacy_started_at, "its time is private from that key on")
	MetricsFilters.system_auth := false, KLWatch.privacy_interrupted := false
	Intent := Taken("char", "a", 0)
	At("KL.NoteActivity", End_)
	Same("0 0 1", _KL_Hook_CommitInput(Intent) . " " . Intent.filtered . " " . Keystats.health_privacy_hits, "an ended capture judges nothing more")
	Intent := Taken("char", "a", 0)
	Private := false
	At("KL.NoteActivity", () => Private := MetricsFilters.system_auth := true)
	Answer := Watched(KLWatch, "privacy_interrupted", (*) => Private ? End_() : 0, Nothing, () => _KL_Hook_CommitInput(Intent))
	Same("0 1", Answer . " " . Keystats.health_privacy_hits, "nor counts a private key")
	MetricsFilters.system_auth := false, Child.step := Nothing
	; While its text is read, once it is recorded, while the hands and the words hear of it
	Ends := [(Intent) => Intent.DefineProp("character", {Get: (*) => (End_(), "a")}),
		(Intent) => Intent.DefineProp("recorded", {Set: End_}),
		(*) => Child.answers["ergo"] := End_,
		(*) => Child.answers["roi-char"] := End_]
	Text := ""
	for Prepare in Ends {
		_Child_Open("ends"), Ready()
		Intent := Taken("char", "a", 0), Prepare.Call(Intent)
		Text .= _KL_Hook_CommitInput(Intent) . "<" . Tokens() . "><" . Calls("ergo") . "> "
	}
	Same("0<><> 0<a><> 0<a><ergo 10 0 0> 0<a><ergo 10 0 0> ", Text)
}

; The place of what was recorded after a lost half, told by each key alone.
Case_Places() {
	for Row in [[0x0D, 1], [0x09, 1], [0x25, 0]] {
		_Child_Open("places"), Ready()
		Char(HIGH, 1010), Key(Row[1], 1020)
		Same(Row[2], Keystats.scalar_history.position, "key " . Row[1])
	}
	_Child_Open("places"), Ready()
	Char(LOW, 1010)
	History := Keystats.scalar_history
	History.gaps := [{position: 0, units: 1}, {position: 5, units: 1}], History.position := 2
	Key(0x08, 1020)
	Same(1, Logged("omitted-unit position moved before its newest gap."), "the newest lost half is the one that counts")
}





; ============================
; ============================
; ======= 4/ The queue =======
; ============================
; ============================

; The owner of the queue lets it go in the same step that finds it empty: a key that
; came between would wait for the next one.
Case_QueueOwner() {
	Ready()
	Seen := ""
	Watched(KLHook, "capture_owner", (Owner) => Seen .= (A_IsCritical ? "held" : "open") . IsObject(Owner) . " ", Nothing,
		() => Char("a", 1010))
	Same("held0 held1 held1 held0 ", Seen)
	Intent := _KL_Hook_CaptureInput("char", "b", 0, 0, , 1020, , Source)
	Held := ""
	Intent.DefineProp("ready", {Get: (*) => (Held .= A_IsCritical ? "held " : "open ", true), Set: Nothing})
	Same(true, _KL_Hook_CompleteInput(Intent))
	Same("held held ", Held)
}

Case_QueueFailure() {
	Ready()
	Bad := {}
	Bad.DefineProp("ready", {Get: (*) => false, Set: (*) => Broken_()})
	KLHook.capture_queue := [Bad]
	Same("0 0", _KL_Hook_CompleteInput(Bad) . " " . KLHook.capture_queue.Length)
	Same(1, Child.logs.Length, "the last one goes without a second failure: " . Child.logs[-1])
	; One that breaks once the queue is owned
	Asked := 0, Late := {}
	Late.DefineProp("ready", {Get: (*) => ++Asked = 1 ? true : Broken_(), Set: Nothing})
	KLHook.capture_queue := [Late]
	Same("0 0", _KL_Hook_CompleteInput(Late) . " " . KLHook.capture_owner, "the queue is free again")
	Char("a", 1010)
	Same("a", Tokens())
}





; ============================
; ============================
; ======= 5/ Stopping ========
; ============================
; ============================

; No window was ever in front: only the typed text is left to write.
Started() {
	KL_Hook_Start()
	KLHook.prev_app := KLHook.prev_title := "", KLHook.app_entered_at := KLHook.title_entered_at := 0
	KLHook.context_transition := false, Calls()
}
Again() => (KL_Hook_Stop(), KL_Hook_Start())
Left(Answer) => Answer . " " . KLHook.registered . " " . KLPasswordCache.focus_tracking_active

Case_StopAlone() {
	KLHook.prev_app := KLHook.prev_title := ""
	Same("1 0", KL_Hook_Stop() . " " . KLHook.context_stop)
	Same("", Calls("unregister"), "what was never subscribed is not released")
	KLHook.capture_stopping := false
	Started(), Type_("a")
	Held := ""
	Note(*) => Held .= A_IsCritical ? "held " : "open "
	Same(true, Watched(KLHook, "registered", Nothing, Note, () => Watched(KLHook, "context_stop", Nothing,
		(Value) => IsObject(Value) ? 0 : Note(), KL_Hook_Stop)))
	Same("held held ", Held)
	Same("[a in editor.exe/Letter]", Rows(), "the last text is written")
}

; What cannot be closed or written keeps the stop open, for the next try.
Case_StopFailures() {
	Started()
	Frame := _KL_ContextNewFrame("transition", "mail.exe", "Bill", A_TickCount)
	Frame.DefineProp("Completed", {Get: (*) => Broken_()})
	KLHook.context_transition := Frame
	Same("0 1", KL_Hook_Stop() . " " . IsObject(KLHook.context_stop))
	Same(1, Logged("error Keystats Context tail close remains pending: no answer."))
	KLHook.context_transition := false
	Same(true, KL_Hook_Stop())
	KLHook.capture_stopping := false
	Started(), Type_("a"), Keystats.next_event_id := 0
	Same("0 1", KL_Hook_Stop() . " " . IsObject(KLHook.context_stop), "a text that cannot be written")
	Keystats.next_event_id := 100, Keystats._flush_in_progress := false
	Same(true, KL_Hook_Stop())
	KLHook.capture_stopping := false
	Started()
	Same("0 1", Watched(KLPasswordCache, "focus_callback", Once(Broken_), Nothing, KL_Hook_Stop) . " " . IsObject(KLHook.context_stop),
		"a follower of the field that does not stop")
	Same(true, KL_Hook_Stop())
}

; A stop and a new start inside a stop: the first one touches nothing of the new.
Case_StopThenStart() {
	Started(), Front()
	Inner := ""
	Same("0 1", KL_Hook_Stop((*) => (Inner := KL_Hook_Stop(), false)) . " " . Inner, "ended while its last window is written")
	KLHook.capture_stopping := false
	Started()
	Child.answers["unregister"] := (Event, *) => Event = "up" ? (Child.answers["unregister"] := 1, Again()) : 1
	Same("0 1 1", Left(KL_Hook_Stop()), "while the keyboard is released")
	Started(), Type_("a")
	Same("0 1 1", Left(Watched(Keystats, "_flush_in_progress", Nothing, Released(Again), KL_Hook_Stop)), "while the last text is written")
	Started()
	Same("0 1 1", Left(Watched(KLPasswordCache, "focus_callback", Nothing, Released(Again), KL_Hook_Stop)), "while the field is left")
	Same(true, KL_Hook_Stop())
}
; Makes a change once, when the field it watches is given back.
Released(Change) {
	Ask := Once(Change)
	return (Value) => Value ? 0 : Ask.Call()
}

Child_Main([Case_MidnightShares, Case_MidnightOneTick, Case_MidnightHours, Case_WindowWhileStopping, Case_WindowAsked, Case_ActivityGuard,
	Case_ReceiptFields, Case_Emptied, Case_EndedEcho, Case_StaysPrivate, Case_BetweenQuestions, Case_Places, Case_QueueOwner,
	Case_QueueFailure, Case_StopAlone, Case_StopFailures, Case_StopThenStart])
ExitApp(0)
