; tests/fixtures/metrics/journal/context_steps_body.ahk

; ==============================================================================
; MODULE: Window Step Cases
; DESCRIPTION:
; What the owner of the window times does when something changes in the middle of
; one of its steps, and with a window it only knows in part.
;
; FEATURES & RATIONALE:
; 1. A change is put inside a step by a field that tells when it is read or
;    written, or by the writer of a row: no timer, so the same step is met each time.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include window_time.ahk

; A change of window waiting to be written, at the fifth second of the computer.
Leaving(App := "mail.exe", Title := "Bill") {
	Front()
	KLHook.app_entered_at := 1000, KLHook.title_entered_at := 2000
	return KLHook.context_transition := _KL_ContextNewFrame("transition", App, Title, 5000)
}

Generation() => KLHook.capture_generation

; Sees a window in front, as the capture does while an earlier change waits.
See(App, Title) {
	Focus(App, Title)
	return _KL_ContextStageObserved(0, MetricsFocusCache.state, 6000, Generation())
}

; A writer that keeps the row, then does something else before it returns.
Writes(After) => (Row, &Later, Guard := 0, Commit := 0, Args*) => (Commit.Call(), After(Row), true)

; Whether each read of a field of the capture is protected from other threads while Body runs.
Protected(Name, Body) {
	Value := KLHook.%Name%, Reads := 0, Open := 0
	Get_(This) => (Reads += 1, Open += A_IsCritical ? 0 : 1, Value)
	Set_(This, New) => Value := New
	KLHook.DefineProp(Name, {Get: Get_, Set: Set_})
	try Answer := Body.Call()
	finally KLHook.DefineProp(Name, {Value: Value})
	return Answer . " " . (Reads > 0) . " " . Open
}





; ==============================
; ==============================
; ======= 1/ Preparation =======
; ==============================
; ==============================

; Another title of the same application closes the row typed under the first one.
Case_TitleAlone() {
	Frame := Leaving("editor.exe"), Type_("a")
	Same(true, _KL_ContextPrepare(Frame, Generation(), false))
	Same("[a in editor.exe/Letter] 0", Rows() . " " . Keystats._retry_snapshots.Length)
	; Even while another write is under way: the next keys belong to the new title
	Frame := Leaving("editor.exe"), Type_("b"), Keystats._flush_in_progress := true
	Same(false, _KL_ContextPrepare(Frame, Generation(), false))
	Same("1 Bill", Keystats._retry_snapshots.Length . " " . Keystats.session_title)
}

; A window with no known application keeps the row open and still gives its title.
Case_TitleFollows() {
	Frame := Leaving("", "Letter"), Keystats.session_title := "Before"
	Same(true, _KL_ContextPrepare(Frame, Generation(), false))
	Same("Letter", Keystats.session_title)
}

; The capture starts again while the row is written: this change is not prepared any more.
Case_RestartedWhileWriting() {
	Frame := Leaving(), Type_("a")
	Busy := false
	Set_(This, Value) => (Busy := Value, Value || KLHook.capture_generation += 1)
	Now := Generation()
	Keystats.DefineProp("_flush_in_progress", {Get: (*) => Busy, Set: Set_})
	try Said := _KL_ContextPrepare(Frame, Now, false)
	finally Keystats.DefineProp("_flush_in_progress", {Value: false})
	Same("0 0", Said . " " . Frame.Prepared)
	Same("[a in editor.exe/Letter]", Rows())
}

Case_Protected() {
	Frame := Leaving()
	Same("1 1 0", Protected("context_transition", () => _KL_ContextPrepare(Frame, Generation(), false)), "prepared")
	for Name in ["context_transition", "context_stop"] {
		Leaving(), KLHook.context_stop := false, KLHook.capture_stopping := true
		Same("1 1 0", Protected(Name, () => _KL_ContextCloseTail()), "ended, " . Name)
	}
}





; ==============================
; ==============================
; ======= 2/ Next change =======
; ==============================
; ==============================

; Another change took the place of this one while its last row was written.
Case_Replaced() {
	Frame := Leaving(), Other := {}
	Drain := _KL_ContextDrain(Frame, Generation(), false,
		Writes((Row) => Row["type"] == "window_switch" ? KLHook.context_transition := Other : 0))
	Same("0 0 1", Drain . " " . Frame.Completed . " " . (KLHook.context_transition == Other))
}

; A window seen under other privacy choices is judged by those.
Case_SeenUnderOtherChoices() {
	Frame := Leaving()
	Same(true, See("web.exe", "News"))
	MetricsFilters.system_auth := true
	Same(true, _KL_ContextDrain(Frame, Generation()))
	Same(false, _KL_ContextConfigCurrent(KLHook.context_transition.Config))
}

; Three changes behind: the keys typed since stay with the window in front.
Case_ManyBehind() {
	Frame := Leaving()
	for App in ["web.exe", "chat.exe"]
		Same(true, See(App, App))
	Type_("c")
	Same(true, _KL_ContextDrain(Frame, Generation()))
	Same("web.exe chat.exe", KLHook.context_transition.NewApp . " " . Keystats.session_app)
	Same(1, InStr(Rows(), "[c in chat.exe/chat.exe]") > 0)
	Same(false, _KL_ContextDrain(KLHook.context_transition, Generation(), false, (*) => false))
	Same("chat.exe/chat.exe", Keystats.session_app . "/" . Keystats.session_title)
}

; A window of no known application and the same title: a pause since then is no time in it.
Case_PausedInUnknown() {
	Frame := Leaving()
	Same(true, See("", "Bill"))
	KLHook.context_observations[1].Shift := 30
	Same(true, _KL_ContextDrain(Frame, Generation()))
	Same("5030 5030", Clocks())
	Same("0 0", KLHook.context_transition.App.Shift . " " . KLHook.context_transition.Title.Shift)
}

; What is waiting is written first, and an ended capture leaves nothing to write.
Case_Project() {
	Leaving()
	Same(true, _KL_ContextProject({process_name: "web.exe", title: "News"}, 7000, Generation()))
	Same("mail.exe/Bill 5000", KLHook.prev_app . "/" . KLHook.prev_title . " " . KLHook.context_at)
	Front()
	Same(false, _KL_ContextProject({process_name: "web.exe", title: "News"}, 7000, Generation() + 1))
	Same(false, IsObject(KLHook.context_transition))
}

; A pause interrupts the end, and the filters are changed before it is tried again:
; the time in the last window is written then, under the new choices.
Case_EndTriedAgain() {
	Front(), KLHook.capture_stopping := true
	Interrupt(This) {
		KLHook.DefineProp("context_transition", {Value: false})
		KLHook.capture_generation += 1
		return false
	}
	KLHook.DefineProp("context_transition", {Get: Interrupt})
	try Same(false, _KL_ContextCloseTail())
	finally KLHook.DefineProp("context_transition", {Value: false})
	Same("", Rows())
	MetricsFilters.disabled_apps := Map("bank.exe", true)
	Same(true, _KL_ContextCloseTail())
	Same(2, Keystats._pending_entries.Length)
}

; The end stops both clocks, even the one of an application nobody named.
Case_EndUnnamed() {
	Front(""), KLHook.capture_stopping := true
	Same(true, _KL_ContextCloseTail())
	Same("0 0", Clocks())
}

Child_Main([Case_TitleAlone, Case_TitleFollows, Case_RestartedWhileWriting, Case_Protected, Case_Replaced, Case_SeenUnderOtherChoices,
	Case_ManyBehind, Case_PausedInUnknown, Case_Project, Case_EndTriedAgain, Case_EndUnnamed])
ExitApp(0)
