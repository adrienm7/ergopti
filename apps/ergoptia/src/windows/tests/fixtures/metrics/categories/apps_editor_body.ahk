; tests/fixtures/metrics/categories/apps_editor_body.ahk

; ==============================================================================
; MODULE: Application Editor Child
; DESCRIPTION:
; The dashboard's request to change an application's category: who may ask, what is
; asked, and what a page that closed in between leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include apps_editor_doubles.ahk





; ============================
; ============================
; ======= 1/ Ownership =======
; ============================
; ============================

Case_Owns() {
	Owns() => _KLWAE_Owns(Entry, 3, Request)
	Same(true, Owns())
	Same(false, _KLWAE_Owns(Entry, 4, Request))
	Same(false, Suspended(Owns))
	for Change in [() => KLWV.windows["apps"] := Map(), () => Entry["apps_editor_request"] := Map(), () => Entry.Delete("apps_editor_request"),
		() => Request["active"] := false, () => Request.Delete("active"), () => Entry["webview"] := Page(), () => Entry.Delete("webview"),
		() => Entry["navigation_url"] := "file://other", () => Entry["metrics_dir"] := "other", () => Request["receipt"] := Map("state", "retired")] {
		Reset()
		Change()
		Same(false, Owns(), "change " . A_Index)
	}
	Reset()
	Request["receipt"] := Map("state", "open")
	Same(true, Owns())
	Request["receipt"] := Map()
	Same(true, Owns())
}

Case_Current() {
	Current() => _KLWAE_Current(Entry, 3, Request)
	Same("1 1", Current() . " " . View.reads)
	View.url := "file://other"
	Same(false, Current(), "the page went elsewhere")
	Reset()
	CloseAt(1)
	Same(false, Current(), "the page closed while it was read")
	Reads := View.reads
	Same("0 " . Reads, Current() . " " . View.reads, "a page that is gone is not read")
	Reset()
	View.at := 1, View.then := Refuse
	Same("0 warn Keystats Apps editor could not verify its document: it broke.", Current() . " " . Logs())
}

Case_Port() {
	Same(true, _KLWAE_Port(Request, "input", Refuse) == Refuse)
	Request["ports"]["input"] := Case_Port
	Same(true, _KLWAE_Port(Request, "input", Refuse) == Case_Port)
	Request["ports"]["input"] := 5
	Message := ""
	try _KLWAE_Port(Request, "input", Refuse)
	catch TypeError as Failure
		Message := Failure.Message
	Same("Apps editor UI ports must be callable.", Message)
}

Case_Retire() {
	Full() => (Reset(), Request["timer"] := Refuse, Request["native_gui"] := Dialog(), Request["receipt"] := Map("name", "list"))
	Full()
	KLWV_RetireAppsEditor(Entry)
	Same("timer 0, retire list, destroy 1", Calls() . " " . Gone())
	Same("0 0 0", Request.Has("timer") . " " . Request.Has("native_gui") . " " . Request.Has("receipt"))
	KLWV_RetireAppsEditor(Entry)
	Same("", Calls())
	Full()
	Newer := Map()
	Entry["apps_editor_request"] := Newer
	_KLWAE_Retire(Entry, Request)
	Same(true, Entry["apps_editor_request"] == Newer, "a newer request stays")
	Calls()
	for Name in ["timer", "retire"] {
		Full()
		Child.answers[Name] := Refuse
		try _KLWAE_Retire(Entry, Request)
		Same("timer 0, retire list, destroy", Calls(), Name . " refused leaves no window")
		Child.answers.Delete(Name)
	}
	Reset()
	Request["ports"]["defer"] := (Callback, Period) => Called("own", Period)
	Request["timer"] := Refuse
	KeepsCritical(() => _KLWAE_Retire(Entry, Request))
	Same("own 0", Calls())
}





; ==========================
; ==========================
; ======= 2/ Request =======
; ==========================
; ==========================

Case_Queue() {
	Entry.Delete("apps_editor_request")
	Same(true, KLWV_QueueAppsEditor(Entry, 3, '{"action":"edit","app":"a.exe"}'))
	Asked := Entry["apps_editor_request"]
	Same("timer -1 1 edit a.exe root file://apps 1 1", Calls() . " " . Asked["active"] . " " . Asked["action"] . " " . Asked["app"] . " " . Asked["root"]
		. " " . Asked["url"] . " " . (Asked["webview"] == View) . " " . HasMethod(Asked["timer"], "Call"))
	Same(true, KLWV_QueueAppsEditor(Entry, 3, '{"action":"pick"}'))
	Same("timer 0, timer -1", Calls(), "the request before it ends")
	Same("0 pick  ", Asked["active"] . " " . Entry["apps_editor_request"]["action"] . " " . Entry["apps_editor_request"]["app"] . " ")
	KeepsCritical(() => KLWV_QueueAppsEditor(Entry, 3, '{"action":"pick"}'))
	Own := (Callback, Period) => Called("own", Period)
	Entry["apps_editor_ports"] := Map("defer", Own), Calls()
	KLWV_QueueAppsEditor(Entry, 3, '{"action":"pick"}')
	Same("timer 0, own -1", Calls())
	Entry["apps_editor_ports"].Clear()
	Same(true, Entry["apps_editor_request"]["ports"].Has("defer"), "a request keeps the ports it was made with")
}

Case_QueueRefused() {
	Before := Entry["apps_editor_request"]
	Same(false, KLWV_QueueAppsEditor(Entry, 3, "{"))
	Same("warn Keystats Apps editor rejected malformed JSON: ", SubStr(Logs(), 1, 51))
	for Message in ["[]", "{}", '{"action":5}', '{"action":"Edit","app":"a.exe"}', '{"action":"edit"}', '{"action":"edit","app":" "}', '{"action":"edit","app":5}']
		Same(false, KLWV_QueueAppsEditor(Entry, 3, Message), Message)
	Ask() => KLWV_QueueAppsEditor(Entry, 3, '{"action":"pick"}')
	for Name in ["metrics_dir", "navigation_url"] {
		for Bad in ["", 5] {
			Reset()
			Entry[Name] := Bad
			Same("0 1", Ask() . " " . (Entry.Get("apps_editor_request", 0) == Request), Name . " " . A_Index)
		}
		Reset()
		Entry.Delete(Name)
		Same("0 1", Ask() . " " . (Entry.Get("apps_editor_request", 0) == Request), "no " . Name)
	}
	Reset()
	Same(false, Suspended(Ask))
	Same(false, KLWV_QueueAppsEditor(Entry, 4, '{"action":"pick"}'))
	KLWV.windows["apps"] := Map()
	Same(false, Ask())
	Same("1 ", (Entry["apps_editor_request"] == Request) . " " . Calls() . Logs(), "a refused request ends nothing")
	Reset()
	Entry.Delete("webview")
	Same("0 warn Keystats Apps editor could not verify its document: ", SubStr(Ask() . " " . Logs(), 1, 59), "a page that is not there yet")
	Reset()
	Entry["apps_editor_ports"] := 5
	Message := ""
	try Ask()
	catch TypeError as Failure
		Message := Failure.Message
	Same("Apps editor UI ports must be a Map.", Message)
	Reset()
	CloseAt(1)
	Same("0 0 ", Ask() . " " . Entry.Has("apps_editor_request") . " " . Calls(), "a page that closed asks nothing")
	Reset()
	Child.answers["timer"] := (Period) => Period ? Refuse() : 1
	Same("0 0 timer -1, timer 0 error Keystats Apps editor could not defer its command: it broke.",
		Ask() . " " . Entry.Has("apps_editor_request") . " " . Calls() . " " . Logs())
}

Case_Edit() {
	Ports()
	Request["timer"] := Refuse
	Same(true, _KLWAE_Run(Entry, 3, Request) == 1)
	Same(QUESTIONS . ", commit new 2 1 1, claim, build apps root full 3", Calls())
	Same("0 1", Entry["full_build_done"] . " " . Gone())
	Child.answers["terminal"].Call("done")
	Same("built apps 3 0 done", Calls())
	for Answer in [0, 2] {
		Reset(), Ports()
		Child.answers["commit"] := Answer
		Same("0 " . QUESTIONS . ", commit new 2 1 1 1", _KLWAE_Run(Entry, 3, Request) . " " . Calls() . " " . Gone())
	}
	Child.answers.Delete("commit")
	Reset()
	Request["ports"]["input"] := Refuse
	Same("0 error Keystats Apps editor failed: it broke. 1", _KLWAE_Run(Entry, 3, Request) . " " . Logs() . " " . Gone())
	Reset()
	CloseAt(1)
	Same("0 1", _KLWAE_Run(Entry, 3, Request) . " " . Gone())
}

Case_Answers() {
	Confirm(Args*) {
		Reset(), Ports(Args*), Calls()
		return _KLWAE_Confirm(Entry, 3, Request, "a.exe") . " " . StrReplace(StrReplace(Calls(), QUESTIONS, "both"), StrSplit(QUESTIONS, ", ask")[1], "first")
	}
	Same("1 both, commit new -1.5 1 1", Confirm("new", "-1.5"))
	Same("1 both, commit new 0 1 1", Confirm("new", ""), "a blank score is that of an application never edited")
	Same("1 both, commit new 2 1 1", Confirm("new", 2))
	for Args in [["new", "2", "Cancel"], [" ", "2"], [5, "2"]]
		Same("0 first, ask", SubStr(Confirm(Args*), 1, 12), "answer " . A_Index)
	Reset(), Ports(" ", "2"), Calls()
	_KLWAE_Confirm(Entry, 3, Request, "a.exe")
	Same(1, StrSplit(Calls(), ", ask").Length - 1, "no score is asked without a category")
	Same("0 both", Confirm("new", "2", "OK", "Cancel"))
	Same("", Logs())
	for Row in [["3", "above_maximum"], [-3, "below_minimum"], ["high", "wrong_type"]] {
		Same("0 both, tell [dialog.value_check.title] Icon!", Confirm("new", Row[1]))
		Same("warn KeystatsApps Typed score for 'a.exe' refused (", SubStr(Logs(), 1, 51))
	}
}

Case_NoSnapshot() {
	Ports()
	Child.answers["snapshot"] := 0
	Same("0 snapshot a.exe root", _KLWAE_Confirm(Entry, 3, Request, "a.exe") . " " . Calls())
}

; Wherever the page closes, nothing more is asked and nothing is written.
Case_EditClosed() {
	Steps := ClosedAnywhere(() => (Ports(), _KLWAE_Confirm(Entry, 3, Request, "a.exe")))
	Parts := StrSplit(QUESTIONS, ", ask")
	Same("0 `n0 " . Parts[1] . "`n0 " . Parts[1] . ", ask" . Parts[2] . "`n0 " . QUESTIONS . "`n0 " . QUESTIONS . "`n", SubStr(Steps, 1,
		StrLen("0 `n0 " . Parts[1] . "`n0 " . Parts[1] . ", ask" . Parts[2] . "`n0 " . QUESTIONS . "`n0 " . QUESTIONS . "`n")))
	Same("0 `n0 claim", ClosedAnywhere(() => _KLWAE_Refresh(Entry, 3, Request)))
}





; =========================
; =========================
; ======= 3/ Picker =======
; =========================
; =========================

Case_Pick() {
	Request["action"] := "pick"
	Options := 0
	Receipt := Map("name", "list", "state", "open")
	Request["ports"]["picker"] := (Asked) => (Options := Asked, Called("show"), Receipt)
	Same(true, _KLWAE_Run(Entry, 3, Request))
	Same("store root, show 0 1", Calls() . " " . Gone() . " " . (Request["receipt"] == Receipt))
	Same("metrics:app-categories [metrics_apps.window_title] [metrics_apps.pick_app_placeholder] 0 6", Options["owner"] . " " . Options["title"] . " "
		. Options["prompt"] . " " . Options["initial"].Length . " " . Options.Count)
	Window := Dialog()
	Same(true, Options["on_open"].Call(Window, Receipt))
	Same(true, Request.Delete("native_gui") == Window)
	Window.Destroy(), Calls()
	Request["ports"] := Map("input", Answering("new", "2"))
	Same(true, Options["on_save"].Call(["a.exe"], Receipt))
	Same("pick list 0, " . QUESTIONS . ", commit new 2 1 1, claim, build apps root full 3, retire list 1", Calls() . " " . Gone())
	for Row in [[Map("name", "list", "state", "saved"), "0 store root, picker, retire list 1"], [Map("name", "list"), "0 store root, picker, retire list 1"],
		[0, "0 store root, picker 1"]] {
		Reset()
		Request["action"] := "pick"
		Child.answers["picker"] := Row[1]
		Same(Row[2], _KLWAE_Run(Entry, 3, Request) . " " . Calls() . " " . Gone(), "a list that is not open is not waited for " . A_Index)
		Same("", Logs(), "nor is it an error " . A_Index)
	}
	Child.answers["stored"] := 0
	Reset()
	Request["action"] := "pick"
	Same("0 store root 1", _KLWAE_Run(Entry, 3, Request) . " " . Calls() . " " . Gone())
	Child.answers["stored"] := Map(), Child.answers["picker"] := Receipt
	Same("0 `n0 store root`n0 store root`n0 store root, picker, retire list", ClosedAnywhere(() => (Request["action"] := "pick", _KLWAE_Run(Entry, 3, Request))))
	Child.answers["picker"] := 0
	Same("0 store root, picker", StrSplit(ClosedAnywhere(() => (Request["action"] := "pick", _KLWAE_Run(Entry, 3, Request))), "`n")[4])
	Same("", Logs())
}

Case_Picked() {
	Receipt := Map("name", "list")
	Pick(Apps, Answers*) {
		Reset()
		Ports(Answers*), Calls()
		Request["receipt"] := Receipt
		Answer := _KLWAE_Picked(Entry, 3, Request, Apps, Receipt)
		Text := RegExReplace(Calls(), "ask \[[^\]]*\] \[[^\]]*\]  \w+", "ask")
		return Answer . " " . Text . " " . Gone()
	}
	One := "snapshot a.exe root, ask, ask, commit new 2 1 1, ", Last := "claim, build apps root full 3, retire list 1"
	Same("1 pick list 0, " . One . Last, Pick(["a.exe"]))
	Both() => (Category, Title, *) => {Result: "OK", Value: InStr(Title, "score") ? "2" : "new"}
	Reset()
	Request["receipt"] := Receipt, Request["ports"] := Map("input", Both())
	Same(true, _KLWAE_Picked(Entry, 3, Request, ["a.exe", "b.exe"], Receipt))
	Same("pick list 0, snapshot a.exe root, commit new 2 1 1, snapshot b.exe root, commit new 2 1 1, " . Last, Calls() . " " . Gone())
	Same("0 pick list 0, snapshot a.exe root, ask, retire list 1", Pick(["a.exe", "b.exe"], "new", "2", "Cancel"), "a cancel ends the list")
	Same("0 pick list 0, " . One . Last, Pick(["a.exe", ""]), "what was changed before a wrong name is shown")
	for Bad in ["", " ", 5]
		Same("0 pick list 0, retire list 1", Pick([Bad]), "name " . A_Index)
	Same("0 retire list 1", Pick("a.exe"))
	Child.answers["pick"] := 0
	Same("0 pick list 0, retire list 1", Pick(["a.exe"]))
	Child.answers["pick"] := Refuse
	Same("0 pick list 0, retire list 1 error Keystats Apps editor selection failed: it broke.", Pick(["a.exe"]) . " " . Logs())
	Child.answers.Delete("pick")
	Reset(), Ports(), Calls()
	Request["receipt"] := Map("name", "newer")
	Same("0 retire newer 1", _KLWAE_Picked(Entry, 3, Request, ["a.exe"], Receipt) . " " . Calls() . " " . Gone(), "the answer of an earlier list")
	Reset(), Ports(), Calls()
	Same(true, _KLWAE_Picked(Entry, 3, Request, ["a.exe"], Receipt))
	Reset(), Ports(), CloseAt(1), Calls()
	Same("0  1", _KLWAE_Picked(Entry, 3, Request, ["a.exe"], Receipt) . " " . Calls() . " " . Gone())
}

Child_RunCases(Reset, Case_Owns, Case_Current, Case_Port, Case_Retire, Case_Queue, Case_QueueRefused, Case_Edit, Case_Answers, Case_NoSnapshot,
	Case_EditClosed, Case_Pick, Case_Picked)
