; tests/unit/hotstrings/ui/test_personal_info_openings.ahk

; ==============================================================================
; MODULE: Personal Information Editor Openings
; DESCRIPTION:
; The personal information editor when its opening is cut short: Windows refuses
; the window or the browser, the user closes it, opens another one or the file
; moves in the middle of a step. An opening that failed is told, one the user
; ended is not, and in every case no half-open window stays. The window and the
; browser are the doubles of test_editor_openings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Its first values are noted below, so it is loaded before them whatever the order of the files.
#Include %A_ScriptDir%/../hotstrings/ui/personal_info_editor/init.ahk

global _PIO_AtStart := [_PiEdWeb_Gui, _PiEdWeb_ResetDone, _PiEdWeb_SessionEpoch, _PiEdWeb_EditorSource, _PiEdWeb_RetiredHosts.Length]





; ==========================
; ==========================
; ======= 1/ Moments =======
; ==========================
; ==========================

; Runs Body on closed editors, with the information editor's doubles; Refusing is
; what the browser throws.
_PIO_With(Desk, Body, Refusing := "", Extra*) {
	_EDO_Closed(Run)
	Run() {
		Editor := _EDO_Information(Desk, Refusing)
		Editor.Fakes.Push(Extra*)
		_HUI_With(Editor.Fakes, () => Body.Call(Desk, Editor))
	}
}

; Another thread runs Then just before the driver holds the others for the Nth
; time after the step named After.
_PIO_BeforeHold(Desk, After, Nth, Then) {
	Count := 0
	Held(Value) {
		if (Value == "On" && InStr(Desk.Text(), After)) {
			Count += 1
			if (Count == Nth)
				Then.Call()
		}
		return _EDI_Real(Critical, Value)
	}
	return [Critical, Held]
}

; The browser created next refuses its last event, and its first closing.
_PIO_Refuse(Desk) {
	Fails(*) {
		throw Error("no event")
	}
	Controller := Desk.Controllers[1], Works := Controller.GetOwnPropDesc("Close")
	Busy(*) {
		Controller.DefineProp("Close", Works)
		Desk.Step("busy")
		throw Error("busy")
	}
	Controller.View.DefineProp("NavigationCompleted", { Call: Fails })
	Controller.DefineProp("Close", { Call: Busy })
}

_PIO_Start() {
	global _PIO_AtStart
	AssertExact("0|0|0|0|0", _HUI_Join(_PIO_AtStart), "no window, no session, nothing closed and nothing to let go")
}
Test("personal information openings: the driver starts without an editor (personal-info-openings)", _PIO_Start)





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

; Windows refuses before the window is the editor's own: it is told all the same.
_PIO_WindowRefused() {
	Desk := _EDO_Desk()
	Fails(*) {
		throw Error("no frame")
	}
	_PIO_With(Desk, Body, "", [WebView_DressWindow, Fails])
	Body(Desk, Editor) {
		global _PiEdWeb_EditorSource, _PiEdWeb_ResetDone
		Reason := ""
		AssertTrue(_PiEdWeb_TryOpen(&Reason) == false, "the user is told")
		AssertExact("WebView2 create failed: no frame", Reason)
		AssertTrue(InStr(Desk.Text(), "destroyed") > 0, "no empty window stays")
		AssertEqual("00000", Editor.Held.Call())
		AssertTrue(_PiEdWeb_ResetDone == true && _PiEdWeb_EditorSource == 0, "its copy of the file can no longer be saved")
	}
}
Test("personal information openings: a window Windows refuses is told (personal-info-openings)", _PIO_WindowRefused)

; The user closes the window as the refusal is being cleaned up, or opens
; another one and closes it: the refusal is no longer theirs.
_PIO_RefusalOvertaken() {
	Desk := _EDO_Desk()
	_PIO_With(Desk, Overtaken, "no browser", _PIO_BeforeHold(Desk, "error", 1, _PiEdWeb_Close))
	Overtaken(Desk, Editor) {
		AssertTrue(Editor.Open.Call() == true, "nothing to tell about a window the user closed")
		AssertTrue(InStr(Desk.Text(), "destroyed") > 0)
		AssertEqual("00000", Editor.Held.Call())
	}
	Another := _EDO_Desk("destroyed"), Next := _EDO_Desk()
	Another.Then := () => _HUI_With(_EDO_Information(Next).Fakes, () => (AssertTrue(_PiEdWeb_TryOpen() == true), _PiEdWeb_Close()))
	_PIO_With(Another, Replaced, "no browser")
	Replaced(Desk, Editor) {
		AssertTrue(Editor.Open.Call() == true, "nothing to tell once a later window came and went")
		AssertEqual("1 00000", Next.Windows.Length . " " . Editor.Held.Call())
	}
}
Test("personal information openings: a refusal the user went past is not told (personal-info-openings)", _PIO_RefusalOvertaken)

; The browser refuses an event and is too busy to close: it is asked again.
_PIO_BusyBrowser() {
	Desk := _EDO_Desk("core", () => _PIO_Refuse(Desk))
	_PIO_With(Desk, Body)
	Body(Desk, Editor) {
		global _PiEdWeb_RetiredHosts
		Reason := ""
		AssertTrue(_PiEdWeb_TryOpen(&Reason) == false)
		AssertExact("WebView2 create failed: no event", Reason)
		AssertTrue(RegExMatch(Desk.Text(), "busy\n(.*\n)*closed\ndestroyed") > 0, "the window goes with its browser: " . Desk.Text())
		AssertEqual("0 00000", _PiEdWeb_RetiredHosts.Length . " " . Editor.Held.Call(), "nothing is left for later")
	}
}
Test("personal information openings: a busy browser that refused is closed at once (personal-info-openings)", _PIO_BusyBrowser)

; Only the page was ended as the refusal was being cleaned up: its window stays.
_PIO_PageEndedFirst() {
	Desk := _EDO_Desk("core", () => _PIO_Refuse(Desk))
	_PIO_With(Desk, Body, "", _PIO_BeforeHold(Desk, "error", 1, () => _PiEdWeb_Reset()))
	Body(Desk, Editor) {
		global _PiEdWeb_Gui
		AssertTrue(Editor.Open.Call() == true)
		AssertTrue(InStr(Desk.Text(), "closed") > 0, "the browser is let go")
		AssertFalse(InStr(Desk.Text(), "destroyed"), "the window is kept: " . Desk.Text())
		AssertTrue(_PiEdWeb_Gui == Desk.Windows[1])
	}
}
Test("personal information openings: ending the page alone keeps its window (personal-info-openings)", _PIO_PageEndedFirst)





; ================================
; ================================
; ======= 3/ Interruptions =======
; ================================
; ================================

; The window is closed, or the user's file moves, at any of the holds between the
; browser's settings and the page: the six of its two events and of the page.
_PIO_BeforeThePage() {
	for Kind in ["closed", "moved"] {
		loop 6 {
			Desk := _EDO_Desk(), Moved := false, Reached := false, Told := Kind . " " . A_Index
			Then := Kind == "closed" ? () => (Reached := true, _PiEdWeb_Close()) : () => (Reached := true, Moved := true)
			_PIO_With(Desk, Body, "", _PIO_BeforeHold(Desk, "IsSwipeNavigationEnabled", A_Index, Then),
				[_PersonalInfoEditorPathCurrent, (Source) => !Moved])
			Body(Desk, Editor) {
				Reason := ""
				AssertTrue(_PiEdWeb_TryOpen(&Reason) == true, Told . ": no failure to tell")
				AssertTrue(Reached, Told . ": the hold was reached")
				AssertExact("", Reason, Told)
				AssertFalse(InStr(Desk.Text(), "mapping"), Told . ": the page is not set up")
				AssertTrue(RegExMatch(Desk.Text(), "\nclosed\ndestroyed$") > 0, Told . ": the browser goes, then the window, last of all")
				AssertEqual("00000", Editor.Held.Call(), Told)
			}
		}
	}
}
Test("personal information openings: nothing is taken once the window or its file is gone (personal-info-openings)", _PIO_BeforeThePage)

; Closed between two steps, the opening ends without an error.
_PIO_ClosedQuietly() {
	Desk := _EDO_Desk(), Done := false
	Check(Args*) {
		Passed := _EDI_Real(_PiEdWeb_EditorSourceCurrent, Args*)
		if (Passed && !Done && InStr(Desk.Text(), "IsSwipeNavigationEnabled")) {
			Done := true
			_PiEdWeb_Close()
		}
		return Passed
	}
	_PIO_With(Desk, Body, "", [_PiEdWeb_EditorSourceCurrent, Check])
	Body(Desk, Editor) {
		AssertTrue(Editor.Open.Call() == true)
		AssertTrue(Done, "the window was closed")
		AssertFalse(InStr(Desk.Text(), "error"), "the user's own closing is no error: " . Desk.Text())
		AssertEqual("00000", Editor.Held.Call())
	}
}
Test("personal information openings: closing the window during a step is no error (personal-info-openings)", _PIO_ClosedQuietly)

; A window without its page yet can be resized.
_PIO_NoPageYet() {
	Desk := _EDO_Desk("environment")
	Desk.Then := () => Desk.Windows[1].Events["Size"].Call(Desk.Windows[1], 0, 900, 700)
	_PIO_With(Desk, Body, "", [WebView_FitToWindow, (Args*) => Desk.Step("fitted")])
	Body(Desk, Editor) {
		AssertTrue(Editor.Open.Call() == true)
		AssertFalse(InStr(Desk.Text(), "fitted"), "there is no page to fit")
		AssertEqual("11111", Editor.Held.Call(), "the opening goes on")
	}
}
Test("personal information openings: resized before its page exists, it still opens (personal-info-openings)", _PIO_NoPageYet)

; The browser of a closed window is not asked what its page said.
_PIO_ClosedPage() {
	Told := 0
	_PIO_With(_EDO_Desk(), Body, "", [SetTimer, (Fn, Ms) => Fn.Call()], [_PiEdWeb_PushInitData, (*) => Told += 1])
	Body(Desk, Editor) {
		Asked := 0, Said := {}
		Said.DefineProp("TryGetWebMessageAsString", { Call: (This) => (Asked += 1, '{"action":"ready"}') })
		Editor.Open.Call(), Editor.Close.Call(), Editor.Open.Call()
		Desk.Controllers[1].View.Handlers["message"].Call(0, Said)
		AssertEqual("0 0", Asked . " " . Told)
		Desk.Controllers[2].View.Handlers["message"].Call(0, Said)
		AssertEqual("1 1", Asked . " " . Told)
	}
}
Test("personal information openings: a closed page is not read any more (personal-info-openings)", _PIO_ClosedPage)
