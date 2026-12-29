; tests/unit/hotstrings/ui/test_editor_last_moments.ahk

; ==============================================================================
; MODULE: Personal Hotstrings Editor Last Moments Tests
; DESCRIPTION:
; The personal hotstrings editor before its first opening, and when the user
; closes it at the moments no step of the browser marks: as soon as another
; thread may run again, while the driver prepares what the page needs, and while
; a refusal is logged. The window and the browser are the doubles of
; test_editor_openings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ At the start =======
; ===============================
; ===============================

; Noted as this file loads, before any test opens an editor.
global _ELM_Start := [_HsEdWeb_ResetDone, _HsEdWeb_SavePending, _HsEdWeb_OpenMode, _HsEdWeb_PendingIntentJs, _HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch]

_ELM_AtRest() {
	global _ELM_Start
	AssertExact("0|0|menu||0|0", _HUI_Join(_ELM_Start),
		"no editor was closed, no save waits, and the first opening shows the hotstrings, for no request")
}
Test("editor last moments: nothing was opened, closed or asked before the first opening (editor-last-moments)", _ELM_AtRest)

_ELM_NoLanguage() {
	_EDO_Closed(Body)
	Body() {
		global _I18nLocale
		Desk := _EDO_Desk(), Editor := _EDO_Personal(Desk)
		_I18nLocale := unset
		_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true))
		AssertContains(Desk.Text(), "window._i18n_locale='en';", "the page is in English until a language is known")
	}
}
Test("editor last moments: a page opened before the language is known is in English (editor-last-moments)", _ELM_NoLanguage)





; ================================
; ================================
; ======= 2/ While opening =======
; ================================
; ================================

; The names of the steps from the one numbered From.
_ELM_Names(Desk, From) {
	Names := ""
	for Step in Desk.Steps
		if (A_Index >= From)
			Names .= (Names == "" ? "" : " ") . StrSplit(Step, ":")[1]
	return Names
}

; Opens the editor and closes it at Moment: the name of a step, or a number N for
; the Nth time the driver lets the other threads run again. Answers what the
; opening said, the step reached, then the steps that followed.
_ELM_ClosedAt(Moment, Refusing := "") {
	Desk := _EDO_Desk(Moment is String ? Moment : "", CloseNow), Editor := _EDO_Personal(Desk, Refusing)
	Released := 0, Mark := 0, Answer := ""
	CloseNow() {
		Mark := Desk.Steps.Length
		AssertTrue(Editor.Close.Call() == true, "the editor is there to be closed at " . Moment)
	}
	Hold(Value) {
		Previous := _EDI_Real(Critical, Value)
		if (Value != "On") {
			Released += 1
			if (Moment is Integer && Released == Moment)
				CloseNow()
		}
		return Previous
	}
	Editor.Fakes.Push([ReadingPrefs_SeedScript, () => (Desk.Step("seed"), "reading;")],
		[_HsEdWeb_HtmlUrl, () => (Desk.Step("address"), "page")], [Critical, Hold])
	_HUI_With(Editor.Fakes, () => Answer := Editor.Open.Call())
	AssertEqual("00000", Editor.Held.Call(), "closed at " . Moment)
	Reached := Mark ? StrSplit(Desk.Steps[Mark], ":")[1] : ""
	return (Answer == true ? "settled" : "refused") . "|" . Reached . "|" . _ELM_Names(Desk, Mark + 1)
}

_ELM_WhileOpening() {
	_EDO_Closed(Body)
	Body() {
		Private := "keys destroyed unsubscribed unsubscribed closed destroyed", Shown := "keys unsubscribed unsubscribed closed destroyed"
		AssertEqual("settled||keys", _ELM_ClosedAt(1), "no window is built for an opening already over")
		AssertEqual("settled|placeholder|keys destroyed destroyed", _ELM_ClosedAt(2), "a window closed before it was shown is not shown")
		AssertEqual("settled|script|" . Shown, _ELM_ClosedAt(3), "no page is looked for once its browser is closed")
		AssertEqual("settled|mapping|" . Private, _ELM_ClosedAt("mapping"), "nothing is prepared for a page that will not load")
		AssertEqual("settled|seed|" . Private, _ELM_ClosedAt("seed"), "a browser let go is not followed")
		AssertEqual("settled|address|" . Shown, _ELM_ClosedAt("address"), "a closed browser loads no page")
	}
}
Test("editor last moments: closed at any moment, the opening does nothing more (editor-last-moments)", _ELM_WhileOpening)

_ELM_WhileRefused() {
	_EDO_Closed(Body)
	Body() {
		AssertEqual("settled|error|keys destroyed destroyed", _ELM_ClosedAt("error", "no browser"),
			"the user who has closed the window is told of no failure")
	}
}
Test("editor last moments: a refusal whose window the user has closed is not told (editor-last-moments)", _ELM_WhileRefused)





; ===============================
; ===============================
; ======= 3/ Already open =======
; ===============================
; ===============================

; The window closes as the second request finds it: nothing is brought forward.
_ELM_ClosedAsAsked() {
	_EDO_Closed(Body)
	Body() {
		Desk := _EDO_Desk(), Editor := _EDO_Personal(Desk), Answer := ""
		_HUI_With(Editor.Fakes, () => Editor.Open.Call())
		Desk.Steps := []
		Closing(Epoch, Window) {
			Editor.Close.Call()
			return _EDI_Real(_HsEdWeb_StartupCurrent, Epoch, Window)
		}
		Editor.Fakes.Push([_HsEdWeb_StartupCurrent, Closing])
		_HUI_With(Editor.Fakes, () => Answer := Editor.Open.Call())
		AssertTrue(Answer == true)
		AssertEqual("keys unsubscribed unsubscribed closed destroyed", _ELM_Names(Desk, 1), "a window that is gone is not presented")
	}
}
Test("editor last moments: a window closed as it is asked for is not presented (editor-last-moments)", _ELM_ClosedAsAsked)

; A second request comes between the first one's look at the window and its opening.
_ELM_OvertakenRequest() {
	_EDO_Closed(Body)
	Body() {
		Desk := _EDO_Desk(), Editor := _EDO_Personal(Desk), Asked := false
		Hold(Value) {
			if !Asked {
				Asked := true
				Editor.Open.Call()
			}
			return _EDI_Real(Critical, Value)
		}
		Editor.Fakes.Push([Critical, Hold])
		_HUI_With(Editor.Fakes, Run)
		Run() {
			AssertTrue(Editor.Open.Call() == true)
			AssertEqual("1 11111", Desk.Windows.Length . " " . Editor.Held.Call())
			Desk.Windows[1].Events["Close"].Call(Desk.Windows[1])
			AssertEqual("00000", Editor.Held.Call(), "the window the other request opened still answers its own button")
		}
	}
}
Test("editor last moments: a request overtaken by another leaves its window alive (editor-last-moments)", _ELM_OvertakenRequest)





; =========================
; =========================
; ======= 4/ Let go =======
; =========================
; =========================

; Letting a window or a document go may run other code: no thread is held then.
_ELM_LetGo() {
	Body() {
		global _HsEdWeb_Gui, _HsEdWeb_ResetDone, _HsEdWeb_OpeningSource
		Released := []
		_HsEdWeb_ResetDone := false
		_HsEdWeb_Gui := _EDI_Page((State) => Released.Push("window " . State))
		_HsEdWeb_OpeningSource := Map("window", _EDI_Page((State) => Released.Push("document " . State)))
		_HUI_With([[RecordingFieldSet, (*) => Released.Push("keys")]], () => AssertTrue(_HsEdWeb_Reset() == true))
		Seen := " " . _HUI_Join(Released, ", ") . ","
		AssertEqual(3, Released.Length)
		AssertContains(Seen, " window free,")
		AssertContains(Seen, " document free,")
	}
	_HEM_WithState(Body)
}
Test("editor last moments: a closed window and its document are let go once other threads may run (editor-last-moments)", _ELM_LetGo)
