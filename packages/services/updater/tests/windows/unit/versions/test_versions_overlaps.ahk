; tests/unit/updater/versions/test_versions_overlaps.ahk

; ==============================================================================
; MODULE: Versions Window Overlap Tests
; DESCRIPTION:
; What happens when a second click, a channel change or a late message meets a
; Versions window that is still at work or already closed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_versions_bridge.ahk
#Include %A_LineFile%\..\test_versions_fetch.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UVX_Test(Name, Body) => Test("Versions overlap: " . Name, (*) => _UVW_Scope(Body))

; A running request that counts the times it is looked at and stopped.
_UVX_Running() {
	Request := _UVF_Answer(200, "[]", {Arrives: false})
	Request.Looks := 0, Request.Stops := 0
	Request.DefineProp("WaitForResponse", {Call: (This, *) => (This.Looks += 1, false)})
	Request.DefineProp("Abort", {Call: (This) => This.Stops += 1})
	return Request
}





; ================================
; ================================
; ======= 2/ Second Clicks =======
; ================================
; ================================

_UVX_ClickedAgain(State, Browser) {
	global _UpdaterChannelEpoch
	Changelog_Open("main")
	; The channel changes before the page is ready, then the user clicks again.
	_UpdaterChannelEpoch += 1
	Changelog_Open("dev")
	AssertEqual(1, State["presented"].Length, "the open window comes forward")
	TestTimerTurn()
	; What the click loaded came too early for the page: it loads its own list.
	State["http"].Sends := 0
	_UVW_Post(Browser.Page, "ready")
	AssertEqual(1, State["http"].Sends, "its page loads the list of the last click")
	AssertEqual(1, _UVW_Received(Browser.Page, "injectReleasesJson(").Length)
}
_UVX_Test("a page that comes after a second click shows its list", _UVX_ClickedAgain)

_UVX_StoppedOnce(State, Browser) {
	_UVW_Open(Browser)
	Request := _UVX_Running()
	_CLW_RegisterActiveRequest(_UVF_Begin(), Request)
	_UVF_Begin()
	AssertEqual(1, Request.Stops, "a new load stops the one before")
	_UVF_Begin()
	AssertEqual(1, Request.Stops, "and the next one has nothing left to stop")
}
_UVX_Test("a replaced load is stopped once", _UVX_StoppedOnce)

_UVX_FormerChannel(State, Browser) {
	global _UpdaterChannelEpoch, _CLW_ActiveRequest
	_UVW_Open(Browser)
	Request := _UVX_Running()
	Context := _UVF_Begin()
	_UpdaterChannelEpoch += 1
	_UVF_Poll(Request, Context)
	AssertEqual(0, Request.Looks, "nobody waits for a list of the former channel")
	AssertEqual(1, Request.Stops)
	AssertEqual(0, _CLW_ActiveRequest)
}
_UVX_Test("a load of a former channel stops unread", _UVX_FormerChannel)





; ================================
; ================================
; ======= 3/ Late Messages =======
; ================================
; ================================

_UVX_LateMessage(State, Browser) {
	global UVB_REJECTED
	Page := _UVW_Open(Browser)
	Wrong(Of) => UpdaterBrowserMessage(Of.Address . "x", "{}")
	AssertEqual(UVB_REJECTED, _UVB_LogOfPost(Page, Wrong(Page)))
	Changelog_Close()
	AssertEqual(UVB_REJECTED, _UVB_LogOfPost(Page, Wrong(Page)), "a closed window's page still speaks: the log says it")
	AssertEqual("", _UVB_LogOfPost(Page, Wrong(Page)), "once")
	Changelog_Open("main")
	AssertEqual(UVB_REJECTED, _UVB_LogOfPost(Browser.Page, Wrong(Browser.Page)), "it does not hide what the next window refuses")
}
_UVX_Test("a late refused message hides no other", _UVX_LateMessage)

; What the reader sees until the browser has drawn the page, or if it never does.
_UVX_NothingWritten(State, Browser) {
	global _CLW_Gui
	Changelog_Open("main")
	Controls := 0
	for , Control in _CLW_Gui {
		Controls += 1
		AssertEqual("", Control.Text)
	}
	AssertEqual(1, Controls, "the window holds only the place of its page")
}
_UVX_Test("nothing is written behind a page that is not drawn yet", _UVX_NothingWritten)
