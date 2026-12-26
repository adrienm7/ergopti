; tests/unit/hotstrings/ui/test_editor_interruptions.ahk

; ==============================================================================
; MODULE: Hotstring Editor Interruptions Tests
; DESCRIPTION:
; The three hotstring editors when something happens between two of their steps:
; the window's own events, a message of a window already closed, a second
; opening at the same moment, and a closing between any two lines where Windows
; may hand the thread over. The window and the browser are the doubles of
; test_editor_openings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The windows =======
; ==============================
; ==============================

; The window's own events reach the editor, and only while it is open.
_EDI_NativeEvents(Make) {
	_EDO_Closed(Body)
	Body() {
		Desk := _EDO_Desk(), Editor := Make.Call(Desk)
		Editor.Fakes.Push([WebView_FitToWindow, (Controller) => Desk.Step("fitted", Controller == Desk.Controllers[1] ? "its page" : "other")])
		_HUI_With(Editor.Fakes, Events)
		Events() {
			Editor.Open.Call()
			Window := Desk.Windows[1], Desk.Steps := []
			Window.Events["Size"].Call(Window, 0, 900, 700)
			AssertEqual("fitted:its page", Desk.Text(), "the page follows its window")
			Window.Events["Close"].Call(Window)
			AssertEqual("00000", Editor.Held.Call(), "the window's own button closes the editor")
			Desk.Steps := []
			Window.Events["Size"].Call(Window, 0, 900, 700)
			AssertEqual("", Desk.Text())
		}
	}
}
Test("editor interruptions: the settings window follows its own events (editor-interruptions)", _EDI_NativeEvents.Bind(_EDO_Settings))
Test("editor interruptions: the personal hotstrings editor follows its own events (editor-interruptions)", _EDI_NativeEvents.Bind(_EDO_Personal))
Test("editor interruptions: the personal information editor follows its own events (editor-interruptions)",
	_EDI_NativeEvents.Bind(_EDO_Information))

; A message the page of a closed window still sends does not reach the next one.
_EDI_LateMessage(Make) {
	_EDO_Closed(Body)
	Body() {
		Desk := _EDO_Desk(), Editor := Make.Call(Desk)
		Editor.Fakes.Push([SetTimer, (Fn, Ms) => Fn.Call()])
		Action := Editor.Page == "personal_info_editor" ? "cancel" : "close"
		Close := {}
		Close.DefineProp("TryGetWebMessageAsString", { Call: (This) => '{"action":"' . Action . '"}' })
		_HUI_With(Editor.Fakes, Messages)
		Messages() {
			Editor.Open.Call(), Editor.Close.Call(), Editor.Open.Call()
			Desk.Controllers[1].View.Handlers["message"].Call(0, Close)
			AssertEqual("11111", Editor.Held.Call(), "the first window's message closes nothing")
			Desk.Controllers[2].View.Handlers["message"].Call(0, Close)
			AssertEqual("00000", Editor.Held.Call(), "the second one's does")
		}
	}
}
Test("editor interruptions: the settings window ignores the one before it (editor-interruptions)", _EDI_LateMessage.Bind(_EDO_Settings))
Test("editor interruptions: the personal hotstrings editor ignores the one before it (editor-interruptions)", _EDI_LateMessage.Bind(_EDO_Personal))
Test("editor interruptions: the personal information editor ignores the one before it (editor-interruptions)",
	_EDI_LateMessage.Bind(_EDO_Information))





; ==============================
; ==============================
; ======= 2/ Same moment =======
; ==============================
; ==============================

; Calls the driver's own function while a double stands for it.
_EDI_Real(Fn, Args*) => (Func.Prototype.Call).Call(Fn, Args*)

; Another thread closes the editor right after its Nth check passed, wherever
; Windows may switch threads then. Returns whether there was an Nth check.
_EDI_ClosedAfterCheck(Make, Checks, Nth) {
	Desk := _EDO_Desk(), Editor := Make.Call(Desk), Count := 0
	Watched(Check) => (Args*) => (Passed := _EDI_Real(Check, Args*), Passed && !A_IsCritical ? Interrupt() : 0, Passed)
	Interrupt() {
		Count += 1
		if (Count == Nth)
			Editor.Close.Call()
	}
	for Check in Checks
		Editor.Fakes.Push([Check, Watched(Check)])
	_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true, "check " . Nth))
	if (Count < Nth) {
		Editor.Close.Call()
		return false
	}
	AssertEqual("00000", Editor.Held.Call(), "closed after check " . Nth . ": " . Desk.Text())
	Closed := 0, Destroyed := 0
	for Step in Desk.Steps
		Closed += Step == "closed", Destroyed += Step == "destroyed"
	AssertEqual(Desk.Controllers.Length, Closed, "a browser created is closed once, after check " . Nth)
	AssertTrue(Destroyed >= Desk.Windows.Length, "a window created is destroyed, after check " . Nth)
	return true
}

_EDI_AnyMoment(Make, Checks) {
	_EDO_Closed(Body)
	Body() {
		Nth := 1
		while _EDI_ClosedAfterCheck(Make, Checks, Nth)
			Nth += 1
		AssertTrue(Nth > 10, "the opening checks its window all along: " . Nth)
	}
}
Test("editor interruptions: the settings window can be closed between any two steps (editor-interruptions)",
	_EDI_AnyMoment.Bind(_EDO_Settings, [_HCWWeb_OpeningCurrent, _HCWWeb_StartupCurrent]))
Test("editor interruptions: the personal hotstrings editor can be closed between any two steps (editor-interruptions)",
	_EDI_AnyMoment.Bind(_EDO_Personal, [_HsEdWeb_OpeningCurrent, _HsEdWeb_StartupCurrent]))
Test("editor interruptions: the personal information editor can be closed between any two steps (editor-interruptions)",
	_EDI_AnyMoment.Bind(_EDO_Information, [_PiEdWeb_EditorSourceCurrent]))

; Two requests at the same moment open one window.
_EDI_TwoRequests() {
	_EDO_Closed(Body)
	Body() {
		for Make in [_EDO_Settings, _EDO_Personal] {
			Desk := _EDO_Desk(), Editor := Make.Call(Desk), Asked := false
			Held(Value) {
				if !Asked {
					Asked := true
					AssertTrue(Editor.Open.Call() == true)
				}
				return _EDI_Real(Critical, Value)
			}
			Editor.Fakes.Push([Critical, Held])
			_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true))
			AssertEqual("1 11111", Desk.Windows.Length . " " . Editor.Held.Call())
			Editor.Close.Call()
		}
		; The information editor reads its file first: the second request comes then.
		Desk := _EDO_Desk("read"), Editor := _EDO_Information(Desk)
		Desk.Then := () => AssertTrue(Editor.Open.Call() == true)
		_HUI_With(Editor.Fakes, () => (AssertTrue(Editor.Open.Call() == true),
			AssertTrue(_PiEdWeb_EditorSourceCurrent(_PiEdWeb_SessionEpoch, _PiEdWeb_EditorSource), "the window shown may still save")))
		AssertEqual("1 11111", Desk.Windows.Length . " " . Editor.Held.Call())
	}
}
Test("editor interruptions: two requests at the same moment open one window (editor-interruptions)", _EDI_TwoRequests)

; The user's file moved while the information editor was opening on it.
_EDI_FileMoved() {
	_EDO_Closed(Body)
	Body() {
		for StopAt in ["source", "browser"] {
			Desk := _EDO_Desk(StopAt), Moved := false
			Desk.Then := () => Moved := true
			Editor := _EDO_Information(Desk, "no browser")
			Editor.Fakes.Push([_PersonalInfoEditorPathCurrent, (Source) => !Moved])
			_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true, "no failure to tell about a file no longer in use"))
			AssertEqual(StopAt == "source" ? 0 : 1, Desk.Windows.Length)
			AssertEqual("00000", Editor.Held.Call())
		}
	}
}
Test("editor interruptions: the information editor does not open on a file that moved (editor-interruptions)", _EDI_FileMoved)

; A browser that would not close is tried again by the next opening.
_EDI_WaitingBrowser() {
	_EDO_Closed(Body)
	Body() {
		global _PiEdWeb_RetiredHosts
		for Reopens in [false, true] {
			Old := _EDO_Desk("closed"), Desk := _EDO_Desk(), Editor := _EDO_Information(Desk), Again := Reopens
			Old.Then := () => Again ? AssertTrue(Editor.Open.Call() == true) : 0
			_PiEdWeb_RetiredHosts := [{ gui: _EDO_Window(Old), controller: _EDO_Controller(Old), view: 0, message: 0, navigation: 0, in_flight: false,
				retired: true, closing: false, closed: false, destroy: true }]
			_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true))
			AssertEqual("closed`ndestroyed", Old.Text())
			AssertEqual(0, _PiEdWeb_RetiredHosts.Length)
			AssertEqual("1 11111", Desk.Windows.Length . " " . Editor.Held.Call(), "one window, whichever request built it")
			AssertFalse(InStr(Desk.Text(), "presented"), "a request overtaken is settled")
			Editor.Close.Call()
		}
	}
}
Test("editor interruptions: a browser still waiting is let go before the next one (editor-interruptions)", _EDI_WaitingBrowser)

; A page the editor alone holds: letting it go is a call to the browser.
class _EDI_Page {
	__New(Released) {
		this.Released := Released
	}
	__Delete() {
		this.Released.Call(A_IsCritical ? "held" : "free")
	}
}

; The browser is never called while the driver holds every other thread.
_EDI_PageReleased() {
	Run() {
		global _HCWWeb_Gui, _HCWWeb_ResetDone, _HCWWeb_WebView, _HsEdWeb_Gui, _HsEdWeb_ResetDone, _HsEdWeb_WebView
		Released := []
		_HCWWeb_Gui := _EDO_Window(_EDO_Desk()), _HsEdWeb_Gui := _HCWWeb_Gui, _HCWWeb_ResetDone := false, _HsEdWeb_ResetDone := false
		_HCWWeb_WebView := _EDI_Page((State) => Released.Push(State)), _HsEdWeb_WebView := _EDI_Page((State) => Released.Push(State))
		AssertTrue(_HCWWeb_Close() == true && _HsEdWeb_Close() == true)
		AssertEqual("free|free", _HUI_Join(Released))
	}
	_HEM_WithState(Run)
	_PIP_WithBrowser(Information)
	Information(Desk, Window, Controller, Begin) {
		global _PiEdWeb_EditorSource
		Released := []
		_PiEdWeb_BeginSubscriptions(Window, Controller, _EDI_Page((State) => Released.Push(State)), 7, _PiEdWeb_EditorSource)
		_PiEdWeb_Close()
		AssertEqual("free", _HUI_Join(Released))
	}
}
Test("editor interruptions: a page is let go once other threads may run (editor-interruptions)", _EDI_PageReleased)
