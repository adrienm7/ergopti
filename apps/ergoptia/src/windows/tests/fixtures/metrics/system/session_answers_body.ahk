; tests/fixtures/metrics/system/session_answers_body.ahk

; ==============================================================================
; MODULE: Session Answer Cases
; DESCRIPTION:
; What the session watcher answers to each key, click, look and lock, exactly: a
; caller that is told no keeps its key for later. The journal, the capture hook
; and the watcher are real; timers and window messages are recorded.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../journal/keystats_core.ahk

global LIMIT := 300000, MICRO := 30000

; The child's own time limit goes to the system's timer, every other is recorded.
SetTimer(Callback := 0, Period := 250, Priority := 0) {
	if Period = -30000 && Type(Callback) == "Func"
		DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", 30000, "Ptr", CallbackCreate((*) => ExitApp(3), , 4))
	else
		Called("timer", Period)
}
OnMessage(Message, Callback, Count := 1) => Called("message", Message, Callback.Name, Count)

; An open session since 1000 whose last key was at 5000.
Open() {
	KLWatch.is_session_active := true, KLWatch.session_started_at := 1000, KLWatch.last_authorized_tick := 5000
	KLHook.last_tick := 5000
}
Idle() {
	Open()
	KLWatch.is_idle := true, KLWatch.idle_started_at := 5000 + MICRO
}

; The rows written since the last look: "type duration".
Wrote() {
	Text := ""
	for Row in Keystats._pending_entries
		Text .= (A_Index > 1 ? ", " : "") . Row["type"] . (Row.Has("duration_ms") ? " " . Row["duration_ms"] : "")
	Keystats._pending_entries := []
	return Text
}

; What Callback is refused with: "Type: message".
Refusal(Callback) {
	try Callback()
	catch Error as Failure
		return Type(Failure) . ": " . Failure.Message
	return ""
}

; Asks once for each question of the guard, which says no to that one alone.
; @returns {String} The answers, how many questions a yes takes, then State's texts.
EachNo(Prepare, Ask, State) {
	Total := 0
	Prepare()
	Yes := Ask((*) => (Total += 1, true)), Text := Yes . " " . Total . " " . State() . ":"
	loop Total {
		_Child_Open("no")
		Prepare()
		Index := A_Index, Asked := 0
		Text .= " " . Ask((*) => ++Asked != Index) . State()
	}
	return Text
}
Seen() => "(" . KLWatch.last_authorized_tick . "/" . Wrote() . ")"





; ========================
; ========================
; ======= 1/ State =======
; ========================
; ========================

Case_Untouched() {
	Text := ""
	for Name in ["system_events", "system_failure_reported", "is_session_active", "session_started_at", "last_authorized_tick", "privacy_interrupted",
		"privacy_started_at", "session_close", "session_close_draining", "session_generation", "idle_generation", "is_idle", "idle_started_at",
		"idle_close", "wts_registered", "wts_retry_timer", "wts_retry_generation", "wts_failure_reported"]
		Text .= KLWatch.%Name%
	Same("000000000000000000", Text)
	Same("30000 300000 10000 30000", KLWatchConst.MICRO_IDLE_TIMEOUT_MS . " " . KLWatchConst.SESSION_TIMEOUT_MS . " "
		. KLWatchConst.IDLE_CHECK_INTERVAL_MS . " " . KLWatchConst.WTS_REGISTER_RETRY_MS)
}

Case_Commits() {
	State() => KLWatch.idle_generation . " " . KLWatch.is_idle . " " . KLWatch.idle_started_at . " " . IsObject(KLWatch.idle_close) . ", "
		. KLWatch.session_generation . " " . KLWatch.is_session_active . " " . KLWatch.session_started_at . " " . KLWatch.last_authorized_tick
	_KL_Watchers_CommitIdleStart(5)
	Same("1 1 5 0, 0 0 0 0", State())
	Owner := Map(), KLWatch.idle_close := Owner
	Same("Error: A superseded idle close cannot commit.", Refusal(() => _KL_Watchers_CommitIdleClose(Map())))
	Same("1 1 5 1, 0 0 0 0", State())
	_KL_Watchers_CommitIdleClose(Owner)
	Same("2 0 5 0, 0 0 0 0", State())
	_KL_Watchers_CommitSessionStart(7)
	Same("2 0 5 0, 1 1 7 7", State())
	Owner := Map("idle_end", 1, "session_end", 2), KLWatch.session_close := Owner, KLWatch.is_idle := true
	Same("Error: A superseded session close cannot commit.", Refusal(() => _KL_Watchers_CommitClose(Map("idle_end", 1), "idle_end")))
	_KL_Watchers_CommitClose(Owner, "idle_end")
	Same("3 0 5 0, 1 1 7 7 1", State() . " " . Owner.Count)
	_KL_Watchers_CommitClose(Owner, "session_end")
	Same("3 0 5 0, 2 0 7 7 0", State() . " " . Owner.Count)
}

Case_Log() {
	Told := ""
	Append(Kind, Duration := "none", Commit := "none") {
		Told .= Kind . " " . Duration . " " . Commit . ", "
		return "kept"
	}
	Same("kept kept", _KL_Watchers_Log(Append, "a", 5, 9) . " " . _KL_Watchers_Log(Append, "b"))
	Same("a 5 9, b none 0, ", Told)
	Same("0 a 5 9, b none 0, ", _KL_Watchers_Log(Append, "c", 5, , () => false) . " " . Told)
	Seen_() => (Kind, *) => KLWatch.session_close_draining
	Idle()
	Same("1 1 1", _KL_Watchers_EndIdle(45000, Seen_()) . " " . _KL_Watchers_CloseSession(5000, 45000, Seen_()) . " " . !KLWatch.session_close_draining, "nobody else closes meanwhile")
	KLWatch.session_close := false
	Same("1 1 a 5, b", _KL_Watchers_Log(0, "a", 5) . " " . _KL_Watchers_Log(0, "b", , , () => true) . " " . Wrote())
}





; ==========================
; ==========================
; ======= 2/ Closing =======
; ==========================
; ==========================

Case_EndIdle() {
	Idle(), KLWatch.session_close_draining := true
	Same(false, _KL_Watchers_EndIdle(90000))
	KLWatch.session_close_draining := false
	Same("0 0", _KL_Watchers_EndIdle(45000, (*) => false) . " " . KLWatch.session_close_draining)
	Same("1 idle_end 10000 0 0", _KL_Watchers_EndIdle(90000) . " " . Wrote() . " " . KLWatch.is_idle . " " . KLWatch.session_close_draining,
		"it ended when it was first told")
}

Case_Close() {
	KLWatch.session_close_draining := true
	Same(false, _KL_Watchers_CloseSession(5, 5))
	KLWatch.session_close_draining := false
	Same("1  0", _KL_Watchers_CloseSession(5, 5) . " " . Wrote() . " " . IsObject(KLWatch.session_close))
	Idle()
	Same(false, _KL_Watchers_CloseSession(9000, 60000, (*) => false))
	Same(1, Logged("warn Keystats Session close 'idle_end' retained after publication refusal (shutdown=0, privacy_interrupted=0)."))
	Same("1 0", IsObject(KLWatch.session_close) . " " . KLWatch.session_close_draining)
	KLWatch.privacy_interrupted := true
	Same(false, _KL_Watchers_CloseSession(1, 1, (*) => false))
	Same(1, Logged("(shutdown=0, privacy_interrupted=1)."))
	Same("1 idle_end 25000, session_end 8000", _KL_Watchers_CloseSession(1, 1) . " " . Wrote(), "both lengths are those of the first try")
	Same("0 0 0 0", IsObject(KLWatch.session_close) . " " . KLWatch.session_close_draining . " " . _KL_SessionCloseAuthorityReceipt() . " "
		. _KL_SessionClosePublicationReceipt())
	; Nothing keeps the right to write such a row once it is written
	Idle(), _KL_Watchers_CloseSession(5000, 45000, (*) => false)
	Kept := KLWatch.session_close, Authority := Kept.CloseAuthority
	Same("1 1 0 0", _KL_SessionCloseAuthorityReceipt() . " " . _KL_Watchers_CloseSession(1, 1) . " " . _KL_SessionCloseAuthorityReceipt() . " "
		. Kept.HasOwnProp("CloseAuthority"))
	Wrote()
	; A pause already told keeps its own length
	Idle(), KLWatch.idle_close := Map("duration", 77)
	Same("1 idle_end 77, session_end 4000", _KL_Watchers_CloseSession(5000, 90000) . " " . Wrote())
}

Case_CloseAtExit() {
	Idle(), Keystats._shutting_down := true
	KLWatch.session_generation := 1, KLWatch.idle_generation := 1
	Same("1 idle_end 25000, session_end 4000", _KL_Watchers_CloseSession(5000, 60000) . " " . Wrote())
	Open(), KLWatch.session_close := Map("session_end", 5)
	Same("0  0", _KL_Watchers_CloseSession(5000, 60000) . " " . Wrote() . " " . KLWatch.session_close_draining, "an end nobody vouches for")
	Same("1 kept", _KL_Watchers_CloseSession(5000, 60000, (*) => (Keystats.today_log_date := "kept", KLWatch.session_close.Delete("session_end"), 1)) . " "
		. Keystats.today_log_date)
	Open(), KLWatch.session_close := false
	Same("0 1", _KL_Watchers_CloseSession(5000, 60000, (*) => false) . " " . Logged("(shutdown=1, privacy_interrupted=0)."))
}

Case_CloseOnStop() {
	Idle()
	Same("1 idle_end 25000, session_end 4000", KL_Watchers_CloseOnStop(60000) . " " . Wrote())
	Idle(), KLWatch.privacy_interrupted := true, KLWatch.privacy_started_at := 40000
	Same("1 idle_end 5000, session_end 39000", KL_Watchers_CloseOnStop(60000) . " " . Wrote())
}





; =======================
; =======================
; ======= 3/ Keys =======
; =======================
; =======================

Case_Keys() {
	Ask(Guard) => KL_Watchers_OnKeystroke(0, 6000, Guard)
	Same("1 4 (6000/): 0(5000/) 0(5000/) 0(5000/) 0(5000/)", EachNo(Open, Ask, Seen))
	_Child_Open("keys")
	Same("1 6 (6000/session_start): 0(0/) 0(0/) 0(0/) 0(0/) 0(0/) 0(6000/session_start)", EachNo(() => 0, Ask, Seen))
	_Child_Open("keys")
	Late(Guard) => KL_Watchers_OnKeystroke(0, 40000, Guard)
	Same("1 7 (40000/idle_end 5000): 0(5000/) 0(5000/) 0(5000/) 0(40000/) 0(40000/) 0(40000/idle_end 5000) 0(40000/idle_end 5000)", EachNo(Idle, Late, Seen))
	_Child_Open("keys")
	Private() => (Open(), KLWatch.privacy_interrupted := true, KLWatch.privacy_started_at := 5500)
	Same("1 10 (6000/session_end 4500, session_start): 0(5000/) 0(5000/) 0(5000/) 0(5000/) 0(5000/session_end 4500) 0(5000/session_end 4500) "
		. "0(5000/session_end 4500) 0(5000/session_end 4500) 0(5000/session_end 4500) 0(6000/session_end 4500, session_start)", EachNo(Private, Ask, Seen))
}

Case_KeyRefused() {
	KLWatch.session_close_draining := true
	Same(false, KL_Watchers_OnKeystroke(0, 6000))
	KLWatch.session_close_draining := false, Keystats.initialized := false
	Same("0 1", KL_Watchers_OnKeystroke(0, 6000) . " " . KL_Watchers_OnKeystroke((*) => true, 6000), "a listener of its own needs no journal")
	Keystats.initialized := true
	Same(false, KL_Watchers_OnKeystroke((*) => false, 6000), "a start that is refused")
	Open(), KLWatch.session_close := Map("session_end", 5)
	Same(false, KL_Watchers_OnKeystroke((*) => false, 6000), "an end that waits comes first")
	KLWatch.session_close := false, KLWatch.privacy_interrupted := true, KLWatch.privacy_started_at := 5500
	Same("0 1", KL_Watchers_OnKeystroke((*) => false, 6000) . " " . KLWatch.privacy_interrupted)
	KLWatch.session_close := false, KLWatch.privacy_interrupted := false
	Same("0 5000", KL_Watchers_OnKeystroke((*) => false, 5001 + LIMIT) . " " . KLWatch.last_authorized_tick)
	KLWatch.session_close := false
	Idle()
	Same("0 40000", KL_Watchers_OnKeystroke((*) => false, 40000) . " " . KLWatch.last_authorized_tick, "the key counts even so")
}

; A silence the watcher sees moves the clocks of the window in front.
Case_Watermarks() {
	; The application was entered at Entered, at the latest when the last key came.
	Moved(Last, Now, Active, Entered := 0) {
		KLWatch.last_authorized_tick := Last, KLWatch.is_session_active := Active, KLWatch.session_started_at := 0
		KLHook.app_entered_at := Entered
		KL_Watchers_OnKeystroke((*) => true, Now)
		return KLHook.app_entered_at - Entered
	}
	Same("300001 300000 0 300000 0", Moved(5000, 305001, true) . " " . Moved(5000, 305000, true) . " " . Moved(5000, 304999, true) . " "
		. Moved(1, 300001, false) . " " . Moved(0, 300001, false))
	Same(300001, Moved(0, 300001, true), "a session may start at the first instant")
	; The machine's own clock once capped it: started for less than the gap, it gave less.
	Present := A_TickCount
	Same(300001, Moved(Present, Present + 300001, true, Present), "the clock is the key's")
	KLWatch.privacy_interrupted := true, KLWatch.privacy_started_at := 6000
	Same("0 0 0", Moved(5000, 400000, false) . " " . KLWatch.privacy_interrupted . " " . KLWatch.privacy_started_at, "a private time is no silence")
	Wrote(), Open()
	Same("1  1", KL_Watchers_OnKeystroke(0, 5000 + LIMIT) . " " . Wrote() . " " . KLWatch.is_session_active, "the last instant of a session")
}

Case_Private() {
	Now := A_TickCount
	Same("1 1 1", KL_Watchers_OnPrivateKeystroke() . " " . KLWatch.privacy_interrupted . " " . (KLWatch.privacy_started_at >= Now))
	Same("1 1", KL_Watchers_OnPrivateKeystroke(5) . " " . (KLWatch.privacy_started_at >= Now))
	KLWatch.privacy_interrupted := false
	Same("0 0", KL_Watchers_OnPrivateKeystroke(5, () => false) . " " . KLWatch.privacy_interrupted)
	Generation := KLHook.capture_generation
	Same("1 1 1", KL_Watchers_OnSuspend() . " " . (KLHook.capture_generation - Generation) . " " . KLWatch.privacy_interrupted)
}

Case_Pointer() {
	Point(Now, Guard := (*) => true) => KL_Watchers_OnPointer(0, Now, Guard)
	Same(false, Point(6000))
	Open()
	Same("1 6000", Point(6000) . " " . KLWatch.last_authorized_tick)
	Same("1 6000", Point(5500) . " " . KLWatch.last_authorized_tick)
	Same(false, Point(6100, () => false))
	for Name in ["privacy_interrupted", "session_close_draining"] {
		KLWatch.%Name% := true
		Same(false, Point(6100), Name)
		KLWatch.%Name% := false
	}
	KLWatch.session_close := Map()
	Same(false, Point(6100))
	KLWatch.session_close := false, KLHook.capture_owner := {}
	Same("0 6000", Point(6100) . " " . KLWatch.last_authorized_tick, "a key under way comes first")
	KLHook.capture_owner := false
	Same("1 ", Point(6000 + LIMIT) . " " . Wrote())
	Same("1 session_end 305000 0", Point(6001 + 2 * LIMIT) . " " . Wrote() . " " . KLWatch.is_session_active)
	Idle()
	Same("1 idle_end 5000", Point(40000) . " " . Wrote())
	Idle(), KLWatch.last_authorized_tick := 40000
	Same("1 idle_end 5000", Point(40000) . " " . Wrote(), "a click in the instant of a key whose row was refused")
	Idle()
	Same(false, KL_Watchers_OnPointer((*) => false, 41000))
}





; =============================
; =============================
; ======= 4/ Idle looks =======
; =============================
; =============================

Case_Observation() {
	Changes := [() => 0, () => (Keystats.initialized := false), () => (Keystats._shutting_down := true), () => Suspend(true),
		() => (Keystats.lifecycle_generation += 1), () => (KLHook.capture_generation += 1), () => (KLHook.last_tick += 1),
		() => (KLWatch.last_authorized_tick += 1), () => (KLWatch.session_generation += 1), () => (KLWatch.is_session_active := false),
		() => (KLWatch.privacy_interrupted := true), () => (KLWatch.is_idle := true), () => (KLWatch.idle_generation += 1),
		() => (KLWatch.session_close_draining := true), () => (KLWatch.session_close := Map()), () => (KLWatch.idle_close := Map()),
		() => (KLHook.capture_owner := {}), () => (KLWatch.is_idle := true, KLWatch.idle_generation += 1)]
	Text := ""
	for Change in Changes {
		_Child_Open("look")
		Open()
		Owner := {LastTick: KLHook.last_tick, AuthorizedTick: KLWatch.last_authorized_tick, LifecycleGeneration: Keystats.lifecycle_generation,
			CaptureGeneration: KLHook.capture_generation, SessionGeneration: KLWatch.session_generation, IdleGeneration: KLWatch.idle_generation}
		Change()
		try Text .= _KL_Watchers_IdleObservationCurrent(Owner) . _KL_Watchers_IdleObservationCurrent(Owner, true) . " "
		finally Suspend(false)
	}
	Same("10 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 01 ", Text)
}

Case_IdleTick() {
	Look(Now) => "<" . KL_Watchers_IdleTick(Now) . ">" . Wrote()
	Same("<>", Look(90000), "nobody typed yet")
	KLWatch.last_authorized_tick := 1
	Same("<>", Look(90000))
	Open(), Keystats.initialized := false
	Same("<>", Look(90000))
	Keystats.initialized := true, KLWatch.session_close_draining := true
	Same("<0>", Look(90000))
	KLWatch.session_close_draining := false, KLHook.capture_owner := {}
	Same("<0>", Look(90000))
	KLHook.capture_owner := false, KLWatch.privacy_interrupted := true
	Same("<>", Look(90000))
	KLWatch.privacy_interrupted := false
	Same("<>", Look(5000 + MICRO))
	Same("<>idle_start 1 35000", Look(5001 + MICRO) . " " . KLWatch.is_idle . " " . KLWatch.idle_started_at)
	Same("<>", Look(5000 + LIMIT))
	Same("<1>idle_end 270001, session_end 4000", Look(5001 + LIMIT))
	Open(), KLWatch.last_authorized_tick := 7000
	Same("<>", Look(7000 + MICRO), "a click is activity too")
	KLWatch.session_close := Map("session_end", 9)
	Same("<1>session_end 9 0", Look(8000) . " " . KLWatch.is_session_active)
	Idle(), KLWatch.idle_close := Map("duration", 12)
	Same("<1>idle_end 12 1", Look(8000) . " " . KLWatch.is_session_active)
	; An idle time that may not be written is none
	Open(), MetricsFilters.disabled_apps := Map("editor.exe", true)
	Same("<> 0 0", Look(5001 + MICRO) . " " . KLWatch.is_idle . " " . IsObject(KLWatch.session_close))
	Same("<0> 0 1", Look(5001 + LIMIT) . " " . KLWatch.is_idle . " " . IsObject(KLWatch.session_close))
	KLWatch.is_session_active := false, KLWatch.session_close := false
	Same("<> 0", Look(5001 + LIMIT) . " " . IsObject(KLWatch.session_close), "no session is open")
	MetricsFilters.disabled_apps := Map(), KLHook.last_tick := 0, KLWatch.last_authorized_tick := 0, KLWatch.is_session_active := true
	Same("<>idle_start", Look(1 + MICRO), "a session may start at the first instant")
	; A key that arrives while the row is prepared
	Open(), KLWatch.is_idle := false
	Child.DefineProp("clock", {Get: (*) => (KLHook.last_tick := 90000, "now")})
	try Same("<0> 0 0", Look(5001 + LIMIT) . " " . KLWatch.is_idle . " " . IsObject(KLWatch.session_close), "the look is out of date")
	finally Child.DefineProp("clock", {Value: ""})
	Open()
	Suspend(true)
	try Same("<> 1", Look(90000) . " " . KLWatch.privacy_interrupted)
	finally Suspend(false)
}





; ===========================
; ===========================
; ======= 5/ Messages =======
; ===========================
; ===========================

Case_Register() {
	Told := ""
	Try_(Answer) => _KL_Watchers_TryRegisterWts((Hwnd, Flags) => (Told .= (Hwnd == A_ScriptHwnd) . Flags . " ", Answer()), (*) => 1)
	State() => KLWatch.wts_registered . KLWatch.wts_failure_reported . IsObject(KLWatch.wts_retry_timer)
	Same("0 011", Try_(() => 0) . " " . State())
	Same(1, Logged("warn Keystats WTS session notification registration was refused; retrying."))
	KLWatch.wts_failure_reported := false
	Same("0 011", Try_(() => Broken_()) . " " . State())
	Same(1, Logged("warn Keystats WTS session notification registration failed: no answer; retrying."))
	Same("0 0", Try_(() => "1") . " " . Logged("warn"), "told once")
	Same("1 101", Try_(() => 2) . " " . State())
	Same("1 10 10 10 10 ", Try_(() => 0) . " " . Told, "registered once")
}
Broken_() {
	throw Error("no answer")
}

Case_Unregister() {
	Told := ""
	Try_(Answer) => _KL_Watchers_TryUnregisterWts((Hwnd) => (Told .= (Hwnd == A_ScriptHwnd), Answer()))
	Same("1 ", Try_(() => 0) . " " . Told)
	KLWatch.wts_registered := true
	Same("0 1", Try_(() => 0) . " " . KLWatch.wts_registered)
	Same(1, Logged("error Keystats WTS session notification unregistration was refused."))
	Same("0 1", Try_(() => Broken_()) . " " . KLWatch.wts_registered)
	Same(1, Logged("error Keystats WTS session notification unregistration failed: no answer."))
	Same("0 1 0 1111", Try_(() => "1") . " " . Try_(() => 3) . " " . KLWatch.wts_registered . " " . Told)
}

Case_Retry() {
	Asked := ""
	Same("1 1", _KL_Watchers_ScheduleWtsRetry(0, (Callback, Period) => (Asked .= Period . " ", 1)) . " " . KLWatch.wts_retry_generation)
	Same("1 1 -30000 ", _KL_Watchers_ScheduleWtsRetry(0, (*) => 0) . " " . KLWatch.wts_retry_generation . " " . Asked, "one wait at a time")
	Same("0 0", _KL_Watchers_RetryWtsRegistration(2) . " " . _KL_Watchers_RetryWtsRegistration(0))
	Same(true, IsObject(KLWatch.wts_retry_timer))
	Suspend(true)
	try Same("0 1 2", _KL_Watchers_RetryWtsRegistration(1, 0, (*) => 1) . " " . IsObject(KLWatch.wts_retry_timer) . " " . KLWatch.wts_retry_generation)
	finally Suspend(false)
	Same("1 0 1", _KL_Watchers_RetryWtsRegistration(2, (*) => 1) . " " . IsObject(KLWatch.wts_retry_timer) . " " . KLWatch.wts_registered)
	Same(false, _KL_Watchers_RetryWtsRegistration(2))
	for Refused in [(*) => 0, (*) => "1", (*) => Broken_()] {
		Same("0 0", _KL_Watchers_ScheduleWtsRetry(0, Refused) . " " . IsObject(KLWatch.wts_retry_timer))
		Same(1, Logged("error Keystats Could not schedule WTS registration recovery: " . (A_Index = 3 ? "no answer" : "the WTS retry scheduler refused the callback") . "."))
	}
	Other := {}
	Same("0 1", _KL_Watchers_ScheduleWtsRetry(0, (*) => (KLWatch.wts_retry_timer := Other, 0)) . " " . (KLWatch.wts_retry_timer == Other))
	KLWatch.wts_retry_timer := false, Calls()
	Same("1 timer -30000", _KL_Watchers_ScheduleWtsRetry() . " " . Calls("timer"))
}

Case_Lifecycle() {
	KLWatch.wts_registered := true
	KL_Watchers_Start()
	Same("timer 10000, message 689 KL_Watchers_OnSessionChange 1, message 536 KL_Watchers_OnPowerBroadcast 1", Calls())
	KL_Watchers_Start()
	Same("", Calls())
	Idle()
	KLWatch.wts_registered := false, KLWatch.wts_retry_timer := () => 0, KLWatch.wts_failure_reported := true
	KLWatch.privacy_started_at := 9
	Same(true, KL_Watchers_Stop())
	Same("timer 0, timer 0, message 689 KL_Watchers_OnSessionChange 0, message 536 KL_Watchers_OnPowerBroadcast 0", Calls())
	Same("00000", IsObject(KLWatch.wts_retry_timer) . KLWatch.wts_failure_reported . KLWatch.privacy_interrupted . KLWatch.privacy_started_at
		. KLWatch.last_authorized_tick)
	Same("1 ", KL_Watchers_Stop() . " " . Calls())
	Open(), KLWatch.system_events := {Stopped: false, Stopping: true, LastFailure: "x", Stop: (*) => false, Pause: (*) => 0}
	Same(false, KL_Watchers_Start(), "an exit under way starts nothing")
	Same("0 0", KL_Watchers_Stop() . " " . KLWatch.is_session_active, "what the system owes does not hold the session")
	KLWatch.system_events := false, Open(), MetricsFilters.disabled_apps := Map("editor.exe", true)
	Same("0 5000", KL_Watchers_Stop() . " " . KLWatch.last_authorized_tick, "a session that could not be closed")
}

Child_Main([Case_Untouched, Case_Commits, Case_Log, Case_EndIdle, Case_Close, Case_CloseAtExit, Case_CloseOnStop, Case_Keys, Case_KeyRefused,
	Case_Watermarks, Case_Private, Case_Pointer, Case_Observation, Case_IdleTick, Case_Register, Case_Unregister, Case_Retry, Case_Lifecycle])
ExitApp(0)
