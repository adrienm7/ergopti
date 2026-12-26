; tests/unit/updater/versions/test_versions_poll.ahk

; ==============================================================================
; MODULE: Versions Window Waiting Tests
; DESCRIPTION:
; How the Versions window waits for its list: one look at a time, no network
; report for a list that came, and scripts that name their window in the log.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_versions_fetch.ahk

; Registered from here: a test belongs to the file that registers it.
_UVP_Test(Name, Body) => Test("Versions poll: " . Name, (*) => _UVW_Scope(Body))

_UVP_OneLook(State, Browser) {
	global UPDATER_ASYNC_POLL_MS
	_UVW_Open(Browser)
	Timers := []
	Request := _UVF_Answer(200, "[]", {Arrives: false})
	UpdaterDoubles_With([[SetTimer, (Callback, Period) => Timers.Push(Period)]], () => _UVF_Poll(Request, _UVF_Begin()))
	AssertEqual(1, Timers.Length)
	AssertEqual(-UPDATER_ASYNC_POLL_MS, Timers[1], "a look arms the next one, never two")
}
_UVP_Test("a late answer is looked at once at a time", _UVP_OneLook)

_UVP_NoReport(State, Browser) {
	_UVW_Open(Browser)
	Reports := 0
	Report(*) => (Reports += 1, Map())
	Asked(Status) {
		Context := _UVF_Begin()
		UpdaterDoubles_With([[ManagedNetworkFailureWindows_FromTransport, Report]], () => _UVF_Poll(_UVF_Answer(Status, "[]"), Context))
	}
	Asked(200)
	AssertEqual(0, Reports, "a list that came is no network failure")
	Asked(500)
	AssertEqual(1, Reports)
}
_UVP_Test("only a missing answer is examined as a failure", _UVP_NoReport)

_UVP_NamedScripts(State, Browser) {
	_UVW_Open(Browser)
	Names := []
	UpdaterDoubles_With([[WebView_RunScriptAsync, (View, Js, Name, *) => Names.Push(Name)]], () => (_CLW_Eval("now"), TestTimerTurn()))
	AssertEqual("Changelog", Names[1], "a script that fails is logged under its window")
}
_UVP_Test("a script names its window", _UVP_NamedScripts)
