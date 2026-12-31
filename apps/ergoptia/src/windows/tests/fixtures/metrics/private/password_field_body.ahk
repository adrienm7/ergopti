; tests/fixtures/metrics/private/password_field_body.ahk

; ==============================================================================
; MODULE: Password Field Child
; DESCRIPTION:
; What decides that the focused field is a password: the published verdict, the
; window's class and style, and the worker's answer. What is not known is one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include password_doubles.ahk

SetTimer(Callback, Period) => Called("later", Callback, Period)





; ===============================
; ===============================
; ======= 1/ Publications =======
; ===============================
; ===============================

Case_Untouched() {
	; Before any focus is seen nothing is known, so every field is a password
	Same("0 0 0 , , 0 0 0 0, focus 1 hook 0 0 0", Untouched)
}

Case_Publish() {
	KL_CommitPwCache(81, 500, 2)
	Same("81 1 7 hwnd:81, hwnd:81, 11 500", Verdict() . " " . KLPasswordCache.last_at)
	KL_CommitPwCache(81, 600, true)
	Same("81 1 7 hwnd:81, hwnd:81, 11 600", Verdict() . " " . KLPasswordCache.last_at, "the same verdict again is no news")
	KL_CommitPwCache(81, 600, false)
	Same("81 0 7 hwnd:81, hwnd:81, 12", Verdict())
	KL_CommitPwCache(82, 600, false, 7, "hwnd:81")
	Same("82 0 7 hwnd:81, hwnd:81, 13", Verdict())
	KL_CommitPwCache(82, 600, false, 7, "Name")
	Same("82 0 7 Name, Name, 14", Verdict())
	KL_CommitPwCache(82, 600, false, 7, "name")
	Same("82 0 7 name, name, 15", Verdict())
	KL_CommitPwCache(82, 600, false, 6, "name")
	Same("82 0 6 name, name, 16", Verdict())
	KL_CommitPwCache(82, 600, false, 6, "earlier")
	Same("82 0 6 earlier, name, 17", Verdict(), "an earlier focus does not name the current element")
	KeepsCritical(() => KL_CommitPwCache(81, 1, true))
	Same(true, InOneStep(KLPasswordCache, "last_val", () => KL_CommitPwCache(83, 1, true)))
}

; A key read between two steps of a publication must not find the new window with
; the old verdict.
Case_WindowComesLast() {
	KLPasswordCache.last_hwnd := 81, KLPasswordCache.last_val := false
	Seen := ""
	Window := 81
	KLPasswordCache.DefineProp("last_hwnd", {Get: (*) => Window, Set: Note})
	Note(This, New) {
		Window := New
		Seen := Verdict() . " " . KLPasswordCache.last_at
	}
	try KL_CommitPwCache(82, 900, true, 7, "secret")
	finally KLPasswordCache.DefineProp("last_hwnd", {Value: Window})
	Same("82 1 7 secret, secret, 11 900", Seen)
}

Case_Read() {
	KLPasswordCache.focus_tracking_active := true
	KL_CommitPwCache(81, 1000, false, 7, "name")
	Ask(Hwnd, Focus, Element, Now) {
		Secure := "?"
		Known := KL_TryGetPwCachedVerdict(Hwnd, Focus, Element, &Secure, Now)
		return Known . " " . Secure
	}
	Same("1 0", Ask(81, 7, "name", 2999))
	for Args in [[82, 7, "name", 2999], [81, 8, "name", 2999], [81, 7, "Name", 2999], [81, 7, "name", 3000]]
		Same("0 1", Ask(Args*), "question " . A_Index)
	KLPasswordCache.focus_tracking_active := false
	Same("0 1", Ask(81, 7, "name", 1000), "an ordinary field is only known while its focus is watched")
	KLPasswordCache.focus_tracking_active := true
	KL_CommitPwCache(81, 1000, false, 7, "")
	Same("0 1", Ask(81, 7, "", 1000), "an element without a name is not known")
	KL_CommitPwCache(81, 1000, true, 7, "name")
	Same("1 1", Ask(81, 7, "name", 1000))
	KLPasswordCache.focus_tracking_active := false
	Same("1 1", Ask(81, 7, "name", 1000))
	Same("0 1", KL_PwCachedVerdict(82, 7, "name", 1000)["known"] . " " . KL_PwCachedVerdict(82, 7, "name", 1000)["secure"])
	KeepsCritical(() => Ask(81, 7, "name", 1000))
	Same(true, InOneStep(KLPasswordCache, "last_val", () => Ask(81, 7, "name", 1000)))
}

Case_Focus() {
	KLPasswordCache.current_element_id := "name"
	Focus := KL_PasswordFocusSnapshot()
	Same("7 name", Focus.Generation . " " . Focus.ElementId)
	Same(8, KL_InvalidatePasswordFocus("any", "arguments"))
	Same("0 0 0 , , 11", Verdict())
	Same("0 6 8", Keystats.scalar_fragment . " " . Keystats.scalar_epoch . " " . KLPasswordCache.focus_generation)
	KeepsCritical(KL_PasswordFocusSnapshot)
	KeepsCritical(KL_InvalidatePasswordFocus)
	Same(true, InOneStep(KLPasswordCache, "current_element_id", KL_PasswordFocusSnapshot))
	Same(true, InOneStep(KLPasswordCache, "current_element_id", KL_InvalidatePasswordFocus))
}

Case_FocusMoves() {
	KL_PasswordFocusEventCallback(1, 2, 3)
	Same("event 8", Calls() . " " . KLPasswordCache.focus_generation)
	Keystats.scalar_epoch := Map()
	try KL_PasswordFocusEventCallback()
	finally Keystats.scalar_epoch := 5
	Same("error Keystats Password focus invalidation callback failed: Expected a Number but got a Map..", Logs())
}





; ==================================
; ==================================
; ======= 2/ Class and style =======
; ==================================
; ==================================

Case_Classes() {
	Ask(Cls, Style := 0) {
		Conclusive := "?"
		Secure := KL_PwClassStyleVerdict(Cls, Style, &Conclusive)
		return Secure . " " . Conclusive
	}
	Same("0 1", Ask("Edit"))
	Same("1 1", Ask("Edit", 0x50010020))
	Same("0 1", Ask("Edit", 0x500100DF))
	for Cls in ["PasswordBox", "Edit;PASSWORD", "TPasswordEdit", "MaskedEdit", "TFormPassword"]
		Same("1 1", Ask(Cls), Cls)
	for Cls in ["", "Chrome_RenderWidgetHostHWND", "RichEdit50W"]
		Same("0 0", Ask(Cls, 0x20), "only the worker can tell")
}

Case_Window() {
	Ask() {
		Conclusive := "?"
		Secure := KL_DetectPasswordCheap(81, &Conclusive)
		return Secure . " " . Conclusive . " " . Calls()
	}
	Child.answers["class"] := "Edit", Child.answers["style"] := 0x20
	Same("1 1 class ahk_id 81, style ahk_id 81", Ask())
	Child.answers["style"] := 0
	Same("0 1 class ahk_id 81, style ahk_id 81", Ask())
	Child.answers["style"] := Refuse
	Same("0 0 class ahk_id 81, style ahk_id 81", Ask(), "a window that closed is not decided")
	Child.answers["class"] := "PasswordBox"
	Same("1 1 class ahk_id 81", Ask())
}

Case_Field() {
	Child.answers["control"] := 0
	Same(true, KL_IsFocusedFieldPassword())
	Same("0 0 0 , , 10", Verdict() . Calls(), "without a field nothing is published")
	Child.answers["control"] := 81, Child.answers["class"] := "Edit", Child.answers["style"] := 0
	Same(false, KL_IsFocusedFieldPassword())
	Same("81 0 7 hwnd:81, hwnd:81, 11 class ahk_id 81, style ahk_id 81", Verdict() . " " . Calls())
	Same(true, A_TickCount - KLPasswordCache.last_at < 2000)
	KLPasswordCache.focus_tracking_active := true
	Same(false, KL_IsFocusedFieldPassword())
	Same("", Calls(), "the verdict is known")
	Child.answers["style"] := 0x20, KLPasswordCache.focus_generation := 8
	Same(true, KL_IsFocusedFieldPassword())
	Same("81 1 8 hwnd:81, hwnd:81, 12", Verdict())
	Same(true, KL_IsFocusedFieldPassword())
	Same("class ahk_id 81, style ahk_id 81", Calls())
}

; A field the window cannot describe is a password until the worker says otherwise.
Case_UnknownField() {
	Child.answers["class"] := "Chrome_RenderWidgetHostHWND", KLPasswordCache.focus_tracking_active := true
	Same(true, KL_IsFocusedFieldPassword())
	Same("81 1 7 , , 11 81 7 class ahk_id 81, later  -1", Verdict() . " " . Awaited() . " " . Calls())
	Same(true, KL_IsFocusedFieldPassword())
	Same("class ahk_id 81", Calls(), "one confirmation is enough")
}





; ===============================
; ===============================
; ======= 3/ Confirmation =======
; ===============================
; ===============================

Case_Schedule() {
	KL_SchedulePasswordDetect(81)
	KL_SchedulePasswordDetect(81, 7)
	Same("later  -1 81 7", Calls() . " " . Awaited())
	KL_SchedulePasswordDetect(81, 8)
	KL_SchedulePasswordDetect(82, 8)
	Same("later  -1, later  -1 82 8", Calls() . " " . Awaited())
	Child.answers["later"] := (Callback, Period) => Callback.Call()
	Child.answers["request"] := false
	KL_SchedulePasswordDetect(81, 7)
	Same("later  -1, process ahk_id 80, request 81, warm", Calls(), "what is run later asks the worker")
	Child.answers["later"] := Refuse
	KL_SchedulePasswordDetect(81, 9)
	Same("0 0 error Keystats Password detector scheduling failed: it broke.", Awaited() . " " . Logs())
	Newer(Window, Focus, *) {
		KLPasswordCache.pending_hwnd := Window, KLPasswordCache.pending_focus_generation := Focus
		throw Error("it broke")
	}
	for Row in [[90, 9], [81, 10]] {
		Child.answers["later"] := Newer.Bind(Row*)
		KL_SchedulePasswordDetect(81, 9)
		Same(Row[1] . " " . Row[2], Awaited(), "a newer confirmation is not forgotten")
	}
	KL_ClearPendingPasswordDetect(82, 10)
	KL_ClearPendingPasswordDetect(81, 11)
	Same("81 10", Awaited())
	KL_ClearPendingPasswordDetect(81, 10)
	Same("0 0", Awaited())
}

Case_Context() {
	Child.answers["process"] := "app.exe"
	Context := KL_CurrentPasswordContext()
	Same("80 81 33 app.exe 4", Context["Hwnd"] . " " . Context["Control"] . " " . Context["InputEpoch"] . " " . Context["ProcName"] . " " . Context.Count)
	Same("process ahk_id 80", Calls())
	Child.answers["process"] := Refuse
	Same("", KL_CurrentPasswordContext()["ProcName"])
	Child.answers["front"] := 0
	Same(0, KL_CurrentPasswordContext())
	Child.answers["front"] := 80, Child.answers["control"] := 0
	Same(0, KL_CurrentPasswordContext())
}

Case_WorkerWords() {
	Ask(Status, Result) {
		Answer := KL_ParsePasswordWorkerVerdict(Status, Result)
		return Answer["known"] . " " . Answer["secure"] . " " . Answer["element_id"]
	}
	Same("1 1 name", Ask("ok", Map("Text", "1`nname")))
	Same("1 0 name", Ask("ok", Map("Text", "0`nname")))
	Same("0 1 ", Ask("failed", Map("Text", "0`nname")))
	Same("0 1 ", Ask("ok", "0`nname"))
	Same("0 1 ", Ask("ok", Map()))
	for Text in ["0", "0x", "0name", "`nname", "2`nname", "00`nname", "0`n", "0`n`nb", "0`na`nb`nc", "0`na`rb"]
		Same("0 1 ", Ask("ok", Map("Text", Text)), "answer " . A_Index)
	Named := KL_ParsePasswordWorkerVerdict("ok", Map("Text", "0`nname`nPage (Incognito)"))
	Same("1 0 name, Page (Incognito)", Named["known"] . " " . Named["secure"] . " " . Named["element_id"] . ", " . Named["window_name"])
	Same("1 1 ", KL_PwVerdict(5)["known"] . " " . KL_PwVerdict(5)["secure"] . " " . KL_PwVerdict(5)["element_id"])
	Same("0 0 e", KL_PwVerdict(0, "", "e")["known"] . " " . KL_PwVerdict(0, "", "e")["secure"] . " " . KL_PwVerdict(0, "", "e")["element_id"])
}

; The end of a confirmation: "answer verdict awaited".
Finish(Changes := Map()) {
	Get(Name, Usual) => Changes.Has(Name) ? Changes[Name] : Usual
	Reset()
	KLPasswordCache.pending_hwnd := 81, KLPasswordCache.pending_focus_generation := 7
	Answer := KL_OnPasswordWorkerTerminal(81, Get("focus", 7), (*) => Get("window", 81), (*) => Get("live", Map("Name", "live")),
		Get("status", "ok"), Get("context", Map("Name", "asked")), Get("result", Map("Name", "seen", "Text", Get("text", "0`nname"))))
	return Answer . " " . Verdict() . " " . Awaited()
}

Case_Terminal() {
	Nothing := "0 0 0 0 , , 10 0 0"
	Same("1 81 0 7 name, name, 11 0 0", Finish())
	Same("match asked seen live", Calls())
	Same(true, A_TickCount - KLPasswordCache.last_at < 2000)
	Same("1 81 1 7 name, name, 11 0 0", Finish(Map("text", "1`nname")))
	Calls()
	for Change in [Map("window", 82), Map("live", 0), Map("context", 0), Map("text", "")]
		Same(Nothing, Finish(Change), "change " . A_Index)
	Same("", Calls() . Logs())
	Same("0 0 0 0 , , 10 81 7", Finish(Map("focus", 6)), "another focus's confirmation is still awaited")
	Child.answers["match"] := false
	Same(Nothing, Finish())
	for Status in ["timeout", "failed", "cancelled"]
		Same(Nothing, Finish(Map("status", Status)))
	Same("debug Keystats Password UIA worker returned timeout; the verdict remains fail-closed., "
		. "debug Keystats Password UIA worker returned failed; the verdict remains fail-closed.", Logs())
	Child.answers["match"] := true
	Same(Nothing, Suspended(Finish), "a paused driver publishes nothing")
}

Case_Dispatch() {
	Run(Changes := Map()) {
		Get(Name, Usual) => Changes.Has(Name) ? Changes[Name] : Usual
		KLPasswordCache.pending_hwnd := 81, KLPasswordCache.pending_focus_generation := 7
		Answer := KL_AsyncPasswordDetect(81, Get("focus", 7), (*) => Get("window", 81), (*) => Get("context", Map("Control", 81)),
			(Context, Terminal) => Called("ask", Context["Control"], Terminal), (*) => Called("start"))
		return Answer . " " . Awaited() . " " . Calls()
	}
	Same("1 81 7 ask 81 ", Run())
	for Change in [Map("window", 82), Map("context", 0), Map("context", Map()), Map("context", Map("Control", 82))]
		Same("0 0 0 ", Run(Change), "change " . A_Index)
	Same("0 81 7 ", Run(Map("focus", 6)))
	Child.answers["ask"] := 0
	Same("0 0 0 ask 81 , start", Run())
	Child.answers["start"] := Refuse
	Same("0 0 0 ask 81 , start", Run())
	Same("", Logs())
	Child.answers["ask"] := Refuse
	Same("0 0 0 ask 81  error Keystats Password worker dispatch failed: it broke.", Run() . " " . Logs())
	Same("0 0 0 ", Suspended(Run))
	KLPasswordCache.pending_hwnd := 81, KLPasswordCache.pending_focus_generation := 7
	Same("1 81 7", KL_AsyncPasswordDetect(81) . " " . Awaited())
	Same("process ahk_id 80, request 81", Calls(), "the driver's own focus and worker")
}

; The worker's own answer, brought by the function it was given.
Case_WholeConfirmation() {
	Child.answers["control"] := 81
	End := 0
	Asked := Map("Name", "asked", "Control", 81)
	KL_AsyncPasswordDetect(81, 7, KL_FocusedHostHwnd, (*) => Asked, (Context, Terminal) => (End := Terminal, true))
	Same(true, End.Call("ok", Asked, Map("Name", "seen", "Text", "0`nname")))
	Same("81 0 7 name, name, 11", Verdict())
	Same("match asked seen asked", Calls())
}

global Untouched := Verdict() . " " . KLPasswordCache.last_at . " " . Awaited() . ", focus " . KLPasswordCache.focus_generation . " hook "
	. KLPasswordCache.focus_hook . " " . KLPasswordCache.focus_callback . " " . KLPasswordCache.focus_tracking_active

Child_RunCases(Reset, Case_Untouched, Case_Publish, Case_WindowComesLast, Case_Read, Case_Focus, Case_FocusMoves, Case_Classes, Case_Window, Case_Field,
	Case_UnknownField, Case_Schedule, Case_Context, Case_WorkerWords, Case_Terminal, Case_Dispatch, Case_WholeConfirmation)
