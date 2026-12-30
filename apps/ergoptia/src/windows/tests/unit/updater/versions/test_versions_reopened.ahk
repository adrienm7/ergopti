; tests/unit/updater/versions/test_versions_reopened.ahk

; ==============================================================================
; MODULE: Versions Window Reopening Tests
; DESCRIPTION:
; What one opening of the Versions window leaves to the next one: a list, a load,
; a script or a refused message of a former window never counts for the new one.
;
; FEATURES & RATIONALE:
; 1. The user closes and opens this window at will, sometimes while its page or
;    its list is still on the way, so each case crosses two openings.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Openings =======
; ===========================
; ===========================

_UVO_Test(Name, Body) {
	Test("Versions reopened: " . Name, (*) => _UVW_Scope(Body))
}

; A click made before the last channel change.
_UVO_FormerClick() {
	global _UpdaterChannelEpoch, UPDATER_REQUEST_ORIGIN_MANUAL
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	_UpdaterChannelEpoch += 1
	return Request
}

_UVO_FormerClicks(State, Browser) {
	global _CLW_Gui
	Built := []
	UpdaterDoubles_With([[Gui_Create, (*) => Built.Push(1)]], () => _CLW_OpenCapturedRequest("main", _UVO_FormerClick()))
	AssertEqual(0, Built.Length, "no window flashes for a click of a former channel")
	_UVW_Open(Browser)
	_CLW_OpenCapturedRequest("dev", _UVO_FormerClick())
	AssertEqual(0, State["presented"].Length, "nor does the open window come over the user's work")
}
_UVO_Test("a click of a former channel shows nothing", _UVO_FormerClicks)

_UVO_NamedRefusal(State, Browser) {
	global WebView2
	WebView2 := unset
	Log := UpdaterLog_Of(() => Changelog_Open("main"))
	AssertContains(Log, "[ERROR] [WebView] The Versions window cannot open: ", "the log names the window that is missing")
}
_UVO_Test("a refusal names its window", _UVO_NamedRefusal)

_UVO_Starts(State, Browser) {
	Loaders := []
	Start(Loader) => (Loaders.Push(Loader), Browser)
	UpdaterDoubles_With([[WebView_SharedEnvironment, Start]], () => Changelog_Open("main"))
	AssertEqual(1, Loaders.Length)
	AssertTrue(FileExist(Loaders[1]) && !DirExist(Loaders[1]), "the shipped loader starts the browser: " . Loaders[1])
	Changelog_Close()
	Show := Gui.Prototype.GetOwnPropDesc("Show")
	try {
		Gui.Prototype.DefineProp("Show", {Call: (Window, Options*) => (Show.Call.Call(Window, Options*), _UVW_PressCross())})
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[WebView_SharedEnvironment, Start]], () => Changelog_Open("main")))
	} finally Gui.Prototype.DefineProp("Show", Show)
	AssertEqual(1, Loaders.Length, "a window closed as it appears starts no browser process")
	AssertEqual(0, InStr(Log, "[ERROR]"), "and nothing failed: " . Log)
}
_UVO_Test("only a window that stays starts the browser", _UVO_Starts)

_UVO_NeverAppeared(State, Browser) {
	global _CLW_ActiveRequest
	_CLW_ActiveRequest := {Abort: (This) => Changelog_Open("dev")}
	Changelog_Open("main")
	Hidden := DetectHiddenWindows(true)
	try Windows := WinGetList(WindowTitle(t("changelog_window.window_title")) . " ahk_class AutoHotkeyGUI ahk_pid " . ProcessExist())
	finally DetectHiddenWindows(Hidden)
	AssertEqual(1, Windows.Length, "an opening that was replaced leaves no hidden window")
}
_UVO_Test("a replaced opening leaves nothing hidden", _UVO_NeverAppeared)

_UVO_RefusedTwice(State, Browser) {
	; The disposal of a refused window runs the queue: a second closure can come there.
	CloseAgain(Window) {
		Window.DeleteProp("Destroy")
		Window.Destroy()
		Changelog_Close()
	}
	Browser.Hooks["create"] := () => (_CLW_Gui.DefineProp("Destroy", {Call: CloseAgain}), _UVW_Refuse())
	Changelog_Open("main")
	AssertEqual(1, State["boxes"].Length, "the user still learns why no window opened")
	Browser.Controller.Close()
}
_UVO_Test("a closure during a refusal does not hide its reason", _UVO_RefusedTwice)

_UVO_NothingOpen(State, Browser) {
	global _CLW_ResetDone
	AssertEqual(0, _CLW_Reset(), "nothing open, nothing to destroy")
	Changelog_Open("main")
	Changelog_Close()
	AssertEqual(0, _CLW_Reset())
	; An opening whose window is not made yet has none to destroy either.
	_CLW_ResetDone := false
	Former := Gui()
	AssertEqual(0, _CLW_Reset(Former), "nor does a former window's closure give one")
	Former.Destroy()
	AssertEqual(0, _CLW_Reset())
}
_UVO_Test("a closure without a window gives none", _UVO_NothingOpen)





; ======================================
; ======================================
; ======= 2/ Between Two Windows =======
; ======================================
; ======================================

_UVO_ClosedAtWork(State, Browser) {
	global _CLW_ActiveRequest, _CLW_Queue
	Changelog_Open("main")
	AssertTrue(_CLW_Queue.Length > 0, "the page's words wait for it")
	Changelog_Close()
	_UVW_AssertClosed(Browser, "before its page came")
	State["http"].Arrives := false
	_UVW_Open(Browser)
	AssertTrue(_CLW_ActiveRequest == State["http"])
	Changelog_Close()
	AssertTrue(State["http"].Aborted, "its load stops with it")
	_UVW_AssertClosed(Browser, "while its list loads")
}
_UVO_Test("a window closed at work leaves no work", _UVO_ClosedAtWork)

_UVO_OwnList(State, Browser) {
	Found() => _UVI_Reason(_CLW_FindRelease("v2.0.0", "main"))
	_UVW_Open(Browser)
	AssertEqual("release v2.0.0", Found())
	Changelog_Close()
	State["http"].Arrives := false
	Changelog_Open("main")
	AssertEqual("unknown_release", Found(), "the list of a closed window installs nothing in the next one")
	_UVW_Post(Browser.Page, "ready")
	AssertEqual("unknown_release", Found())
	loop 3 {
		_UVW_Post(Browser.Page, "fetch", '"channel":"main"')
		AssertEqual("unknown_release", Found(), "nor while its own list loads, at click " . A_Index)
	}
}
_UVO_Test("only its own list installs", _UVO_OwnList)

_UVO_Rejections(State, Browser) {
	global UVB_REJECTED
	loop 2 {
		_UVW_Open(Browser)
		Page := Browser.Page
		Wrong := UpdaterBrowserMessage(Page.Address . "x", _UVW_Message("fetch"))
		AssertEqual(UVB_REJECTED, _UVB_LogOfPost(Page, Wrong), "window " . A_Index . " logs its first refused message")
		AssertEqual("", _UVB_LogOfPost(Page, Wrong))
		Changelog_Close()
	}
}
_UVO_Test("each window logs its own refused message", _UVO_Rejections)

_UVO_FormerWindow(State, Browser) {
	global _CLW_WindowEpoch, UPDATER_REQUEST_ORIGIN_MANUAL, UPDATER_ASYNC_POLL_MS
	State["http"].Arrives := false
	; Two openings: the first window of a process has no former one, and the number
	; before its own means « whatever window is open ».
	_UVW_Open(Browser)
	Changelog_Close()
	; The closed window's last look at its load stops it again: it comes before the next one.
	TestTimersDue(UPDATER_ASYNC_POLL_MS + 1)
	State["http"].Aborted := false
	_UVW_Open(Browser)
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	AssertEqual(0, _CLW_BeginFetchRequest("dev", Request, _CLW_WindowEpoch - 1), "a former window loads nothing")
	AssertEqual(false, State["http"].Aborted, "and leaves the load of the open one alone")
	AssertEqual("dev", _CLW_BeginFetchRequest("dev", Request, _CLW_WindowEpoch).Channel)
}
_UVO_Test("a former window starts no load", _UVO_FormerWindow)

_UVO_ClosedAsReady(State, Browser) {
	Changelog_Open("main")
	Page := Browser.Page
	Closed := []
	; The first timer of a ready page is armed in an interruptible thread.
	Interrupt(*) {
		if Closed.Length == 0
			Closed.Push(1), Changelog_Close()
	}
	UpdaterDoubles_With([[SetTimer, Interrupt]],
		() => Page.OnMessage.Call({Ptr: Page.Ptr}, UpdaterBrowserMessage(Page.Address, _UVW_Message("ready"))))
	AssertEqual(1, Closed.Length)
	TestTimerTurn()
	AssertEqual(0, State["http"].Sends, "a window closed as its page is ready loads nothing")
	_UVW_AssertClosed(Browser)
}
_UVO_Test("closing it as its page is ready ends it silently", _UVO_ClosedAsReady)
