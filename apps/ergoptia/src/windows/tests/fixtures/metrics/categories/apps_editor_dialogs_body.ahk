; tests/fixtures/metrics/categories/apps_editor_dialogs_body.ahk

; ==============================================================================
; MODULE: Application Editor Dialogs Child
; DESCRIPTION:
; The windows the application editor opens belong to one request: they answer it,
; and they go with it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include apps_editor_doubles.ahk

Case_Track() {
	Window := Dialog(), Receipt := Map("name", "list", "state", "open")
	Track(W := Window, R := Receipt) => _KLWAE_TrackPicker(Entry, 3, Request, W, R)
	Same("1 1 1", Track() . " " . (Request["native_gui"] == Window) . " " . (Request["receipt"] == Receipt))
	for Args in [[0, Receipt], [Window, 0]] {
		Message := ""
		try Track(Args*)
		catch TypeError as Failure
			Message := Failure.Message
		Same("Apps editor requires the actual picker GUI and receipt.", Message)
	}
	KeepsCritical(Track)
	Reset(), CloseAt(1)
	Same("0 0", Track() . " " . Request.Has("native_gui"))
	Reset(), CloseAt(2)
	Same("0 1", Track() . " " . Request.Has("native_gui"), "a window that opened on a closed page is known, to be closed")
	Window.Destroy()
}

; What the person does while the dialog is open.
Doing(Body) {
	Child.answers["show"] := (*) => Child.answers["hwnd"] := Child.answers["dialog"].Hwnd
	Child.answers["wait"] := (*) => Body.Call()
}

; Leaves the dialog without a button.
Leave(Event) {
	Child.answers["on " . Event].Call()
}

; Presses one of the dialog's buttons: 1 to accept, 2 to cancel.
Press(N) {
	Child.answers["click " . N].Call()
}

Case_Dialog() {
	Child.answers["[button.ok].OnEvent"] := (Event, Callback) => Child.answers["click 1"] := Callback
	Child.answers["[common.cancel].OnEvent"] := (Event, Callback) => Child.answers["click 2"] := Callback
	Opened := "window +OwnerN Title, font s10, text w420 Prompt, edit w420 old, button w90 Default [button.ok], button x+8 w90 [common.cancel], "
		. "[common.cancel].OnEvent Click , widths 2, [button.ok].OnEvent Click , on Close, on Escape, show AutoSize Center, wait 1 open"
	Child.answers["field.Value"] := "typed"
	Ask() => _KLWAE_NativeInput(Entry, 3, Request, "Prompt", "Title", "", "old")
	Doing(() => Press(1))
	Answer := Ask()
	Same("OK typed 1 " . Opened . ", destroy, destroy 0", Answer.Result . " " . Answer.Value . " " . Answer.Done . " " . Calls() . " "
		. Request.Has("native_gui"))
	Same(false, WinExist("ahk_id " . Child.answers["hwnd"]) != 0)
	Doing(() => (Child.answers["owned"] := Request["native_gui"] == Child.answers["dialog"], Press(2)))
	Answer := Ask()
	Same("Cancel typed 1", Answer.Result . " " . Answer.Value . " " . Answer.Done)
	Same(true, Child.answers["owned"], "the request can close its window")
	for Event in ["Close", "Escape"] {
		Doing(Leave.Bind(Event))
		Same("Cancel", Ask().Result, Event)
	}
	Doing(() => (KLWV.windows["apps"] := 0, Press(1)))
	Answer := Ask()
	Same("Cancel  1", Answer.Result . " " . Answer.Value . " " . Answer.Done, "the page closed before the answer")
	Reset(), Calls()
	Doing(() => 0)
	KeepsCritical(Ask)
	Calls()
	Child.answers["show"] := (*) => Press(1)
	Same("OK", Ask().Result)
	Same("show AutoSize Center, destroy, destroy", SubStr(Calls(), -38), "an answer already given is not waited for")
}

Case_DialogRefused() {
	Child.answers["[button.ok].OnEvent"] := 1, Child.answers["[common.cancel].OnEvent"] := 1
	Doing(() => 0)
	Ask() => _KLWAE_NativeInput(Entry, 3, Request, "Prompt", "Title", "", "old")
	Same("window +OwnerN Title, font s10", SubStr(StrSplit(ClosedAnywhere(() => Ask().Result), "`n")[2], 8, 30))
	Reset(), CloseAt(1), Calls()
	Same("Cancel   ", Ask().Result . " " . Ask().Value . " " . Calls() . " ")
	Reset(), CloseAt(2), Calls()
	Same("Cancel", Ask().Result)
	Same("on Escape, destroy", SubStr(Calls(), -18), "it is not shown on a closed page")
	for Name in ["font", "wait"] {
		Reset()
		Child.answers[Name] := Refuse
		Message := ""
		try Ask()
		catch Error as Failure
			Message := Failure.Message
		Same("it broke 0", Message . " " . Request.Has("native_gui"))
		Same("destroy", SubStr(Calls(), -7))
		Child.answers[Name] := (*) => (KLWV.windows["apps"] := 0, Refuse())
		Same("Cancel", Ask().Result, "a page that closed says nothing of it")
		Child.answers[Name] := 1
	}
	Reset()
	Child.answers["window"] := (*) => KLWV.windows["apps"] := 0
	Calls()
	Same("Cancel window +OwnerN Title, destroy", Ask().Result . " " . Calls())
	for Row in [[_KLWAE_NativeInput, ["x", "old"], "The apps editor input has no native option overrides."],
		[_KLWAE_NativeMessage, ["x"], "The apps editor warning has no native option overrides."]] {
		Message := ""
		try Row[1].Call(Entry, 3, Request, "Prompt", "Title", Row[2]*)
		catch ValueError as Failure
			Message := Failure.Message
		Same(Row[3], Message)
	}
}

Case_Message() {
	Child.answers["[button.ok].OnEvent"] := (Event, Callback) => Child.answers["click 1"] := Callback
	Doing(() => Press(1))
	Same("OK", _KLWAE_NativeMessage(Entry, 3, Request, "Text", "Title", "Icon!"))
	Same("window +OwnerN Title, font s10, text w420 Text, button w90 Default [button.ok], widths 1, [button.ok].OnEvent Click , on Close, on Escape, "
		. "show AutoSize Center, wait 1 open, destroy, destroy", Calls())
}

Case_Choose() {
	Choose(Edit, Accept) {
		Window := Dialog(), Result := {Result: "", Value: "?", Done: false}
		Calls()
		Answer := _KLWAE_Choose(Entry, 3, Request, Window, Edit, Result, Accept, "any")
		return Answer . " " . Result.Result . " " . Result.Value . " " . Result.Done . " " . Calls()
	}
	Same("1 OK typed 1 destroy", Choose({Value: "typed"}, true))
	Same("1 Cancel typed 1 destroy", Choose({Value: "typed"}, false))
	Same("1 OK  1 destroy", Choose(0, true))
	Lost := {}
	Lost.DefineProp("Value", {Get: Refuse})
	Message := ""
	try Choose(Lost, true)
	catch Error as Failure
		Message := Failure.Message
	Same("it broke", Message)
	Lost.DefineProp("Value", {Get: (*) => (KLWV.windows["apps"] := 0, Refuse())})
	Same("1 Cancel  1 destroy", Choose(Lost, true))
	Same("1 Cancel  1 destroy", Choose({Value: "typed"}, true), "a page that is gone reads nothing")
}

Child_RunCases(Reset, Case_Track, Case_Dialog, Case_DialogRefused, Case_Message, Case_Choose)
