; tests/unit/hotstrings/ui/test_config_window_moments.ahk

; ==============================================================================
; MODULE: Hotstring Settings Window Moments
; DESCRIPTION:
; The settings window when something else happens in the middle of a step: it is
; closed the moment another thread may run, closed and opened again while its
; lists are read, or asked for twice at once. What the older request still does
; must reach neither the page nor the window that replaced it. The window and the
; browser are the doubles of test_editor_openings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Its first values are noted below, so it is loaded before them whatever the order of the files.
#Include %A_ScriptDir%/../hotstrings/ui/hotstrings_config_window/webview.ahk

global _CWM_AtStart := [_HCWWeb_Gui, _HCWWeb_ResetDone, _HCWWeb_SessionEpoch, IsSet(_HCWWeb_Controller), IsSet(_HCWWeb_WebView)]





; ===========================
; ===========================
; ======= 1/ Openings =======
; ===========================
; ===========================

_CWM_Start() {
	global _CWM_AtStart
	AssertExact("0|0|0|0|0", _HUI_Join(_CWM_AtStart), "no window, no session and nothing already closed")
}
Test("settings window: the driver starts without one (settings-window-moments)", _CWM_Start)

; Runs Body on a closed editor, with its doubles: Body(Desk, Editor).
_CWM_With(Desk, Body, Extra*) {
	_EDO_Closed(Run)
	Run() {
		Editor := _EDO_Settings(Desk)
		Editor.Fakes.Push(Extra*)
		_HUI_With(Editor.Fakes, () => Body.Call(Desk, Editor))
	}
}

; Another thread runs Then once, the first time Due answers true as the driver
; lets the other threads go again.
_CWM_WhenReleased(Due, Then) {
	Done := false
	Held(Value) {
		Previous := _EDI_Real(Critical, Value)
		if (!Done && Value != "On" && Due.Call()) {
			Done := true
			Then.Call()
		}
		return Previous
	}
	return [Critical, Held]
}

; The window is closed right after the driver took it, then right after it took
; the page: neither is used any more.
_CWM_ClosedOnceTaken() {
	Published() {
		global _HCWWeb_Gui
		return IsObject(_HCWWeb_Gui)
	}
	Installed() {
		global _HCWWeb_Controller
		return IsSet(_HCWWeb_Controller)
	}
	for Row in [[Published, "show:"], [Installed, "navigate:"]] {
		Next := Row[2]
		_CWM_With(_EDO_Desk(), Body, _CWM_WhenReleased(Row[1], _HCWWeb_Close))
		Body(Desk, Editor) {
			AssertTrue(Editor.Open.Call() == true)
			AssertTrue(InStr(Desk.Text(), "destroyed") > 0, "the window was closed")
			AssertFalse(InStr(Desk.Text(), Next), "a closed window goes no further: " . Desk.Text())
			AssertEqual("00000", Editor.Held.Call())
		}
	}
}
Test("settings window: closed the moment it is taken, it goes no further (settings-window-moments)", _CWM_ClosedOnceTaken)

; The words of the page are read from files: the user may close the window then.
_CWM_ClosedOnWords() {
	Desk := _EDO_Desk("words", () => _HCWWeb_Close())
	_CWM_With(Desk, Body, [ReadingPrefs_SeedScript, () => (Desk.Step("words"), "reading;")])
	Body(Desk, Editor) {
		AssertTrue(Editor.Open.Call() == true, "the user's own closing is no failure")
		AssertTrue(InStr(Desk.Text(), "words") > 0)
		for Step in ["tracked", "script", "navigate"]
			AssertFalse(InStr(Desk.Text(), Step), "the page of a closed window is left alone: " . Desk.Text())
		AssertEqual("00000", Editor.Held.Call())
	}
}
Test("settings window: closed while its words are read, its page is left alone (settings-window-moments)", _CWM_ClosedOnWords)

; Two requests at once: the window they open still hears its own button.
_CWM_TwoRequests() {
	Desk := _EDO_Desk(), Asked := false
	Held(Value) {
		if !Asked {
			Asked := true
			AssertTrue(_HCWWeb_TryOpen() == true)
		}
		return _EDI_Real(Critical, Value)
	}
	_CWM_With(Desk, Body, [Critical, Held])
	Body(Desk, Editor) {
		AssertTrue(Editor.Open.Call() == true)
		AssertEqual("1 11111", Desk.Windows.Length . " " . Editor.Held.Call())
		Desk.Windows[1].Events["Close"].Call(Desk.Windows[1])
		AssertEqual("00000", Editor.Held.Call(), "the window's own button closes it")
	}
}
Test("settings window: asked for twice at once, it still closes by its button (settings-window-moments)", _CWM_TwoRequests)

; A second request reads the lists again; the user closes the window meanwhile
; and opens another one, which the older request leaves alone.
_CWM_ReplacedWhileRead() {
	for StopAt in ["texts", "categories", "groups"] {
		Moment := StopAt
		_CWM_With(_EDO_Desk(), Body)
		Body(Desk, Editor) {
			Editor.Open.Call()
			Desk.Steps := [], Desk.StopAt := Moment
			Desk.Then := () => (Editor.Close.Call(), Editor.Open.Call(), Desk.Steps := [])
			AssertTrue(Editor.Open.Call() == true)
			AssertEqual("", Desk.Text(), "replaced at the " . Moment . ", the older request does nothing more")
			AssertEqual("2 11111", Desk.Windows.Length . " " . Editor.Held.Call(), "the newer window stays")
		}
	}
}
Test("settings window: an older request leaves the newer window alone (settings-window-moments)", _CWM_ReplacedWhileRead)

; Without a language read yet, the page asks for the English texts.
_CWM_Language() {
	_CWM_With(_EDO_Desk(), Body)
	Body(Desk, Editor) {
		global _I18nLocale
		AssertContains(_HCWWeb_I18nSeed(), "window._i18n_locale='xx';")
		_I18nLocale := unset
		AssertContains(_HCWWeb_I18nSeed(), "window._i18n_locale='en';")
	}
}
Test("settings window: a page opened before the language is known is in English (settings-window-moments)", _CWM_Language)





; ===========================
; ===========================
; ======= 2/ Closings =======
; ===========================
; ===========================

; While one closing hands the thread over, the window is replaced.
_CWM_ReplacedWhileClosing() {
	Desk := _EDO_Desk(), Closing := false
	Replace() {
		Closing := false
		AssertTrue(_HCWWeb_Close() == true && _HCWWeb_TryOpen() == true)
	}
	_CWM_With(Desk, Body, _CWM_WhenReleased(() => Closing, Replace))
	Body(Desk, Editor) {
		Editor.Open.Call()
		Closing := true
		AssertTrue(Editor.Close.Call() == false, "its window is already gone")
		AssertEqual("2 11111", Desk.Windows.Length . " " . Editor.Held.Call(), "the newer window stays")
	}
}
Test("settings window: a closing never reaches the window that came after (settings-window-moments)", _CWM_ReplacedWhileClosing)

; Letting the window go is a call to Windows: never while every other thread waits.
_CWM_WindowReleased() {
	_HEM_WithState(Body)
	Body() {
		global _HCWWeb_Gui, _HCWWeb_ResetDone
		Released := []
		_HCWWeb_ResetDone := false
		_HCWWeb_Gui := _EDI_Page((State) => Released.Push(State))
		AssertTrue(_HCWWeb_Reset() == true)
		AssertEqual("free", _HUI_Join(Released))
	}
}
Test("settings window: a window is let go once other threads may run (settings-window-moments)", _CWM_WindowReleased)

; A window without its page yet can be resized, and closed.
_CWM_NoPageYet() {
	Desk := _EDO_Desk("environment")
	Desk.Then := () => Desk.Windows[1].Events["Size"].Call(Desk.Windows[1], 0, 900, 700)
	_CWM_With(Desk, Body, [WebView_FitToWindow, (Args*) => Desk.Step("fitted")])
	Body(Desk, Editor) {
		AssertTrue(Editor.Open.Call() == true)
		AssertFalse(InStr(Desk.Text(), "fitted"), "there is no page to fit")
		AssertEqual("11111", Editor.Held.Call(), "the opening goes on")
	}
}
Test("settings window: resized before its page exists, it still opens (settings-window-moments)", _CWM_NoPageYet)





; ===========================
; ===========================
; ======= 3/ Messages =======
; ===========================
; ===========================

; The browser of a closed window is not asked what its page said.
_CWM_ClosedPage() {
	_CWM_With(_EDO_Desk(), Body, [SetTimer, (Fn, Ms) => Fn.Call()])
	Body(Desk, Editor) {
		Asked := 0, Said := {}
		Said.DefineProp("TryGetWebMessageAsString", { Call: (This) => (Asked += 1, '{"action":"ready"}') })
		Editor.Open.Call(), Editor.Close.Call(), Editor.Open.Call()
		Desk.Steps := []
		Desk.Controllers[1].View.Handlers["message"].Call(0, Said)
		AssertEqual("0 ", Asked . " " . Desk.Text())
		Desk.Controllers[2].View.Handlers["message"].Call(0, Said)
		AssertEqual("1 told page:if(window.setData)window.setData({})|HotstringsConfig", Asked . " " . Desk.Text())
	}
}
Test("settings window: a closed page is not read any more (settings-window-moments)", _CWM_ClosedPage)

; A change made to one section stays in that section, whatever its name.
_CWM_SectionNames() {
	for Name in ["s", "color", "mutated", "0"]
		AssertEqual("clear:Rolls|" . Name . "|color;state: = 1",
			_HWP_Run(Map("action", "clear_color", "category", "Rolls", "section", Name)), "section « " . Name . " »")
}
Test("settings window: a change stays in its section, whatever the name (settings-window-moments)", _CWM_SectionNames)
