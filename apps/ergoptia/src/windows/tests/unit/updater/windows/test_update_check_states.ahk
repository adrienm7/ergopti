; tests/unit/updater/windows/test_update_check_states.ahk

; ==============================================================================
; MODULE: Update-Check Window State Tests
; DESCRIPTION:
; The states the update-check window is seldom in: a check that names no version
; yet, a notice without a log, a repository name written by others, an action
; whose object is gone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_update_check_window.ahk
#Include %A_LineFile%\..\test_update_check_page.ahk

; Registered from here: a test belongs to the file that registers it.
_UUS_Test(Name, Body) => Test("update-check state: " . Name, (*) => _UUC_Scope(Body))
_UUS_PageTest(Name, Body) => Test("update-check state: " . Name, (*) => _UUC_Scope((State, Browser) =>
	_UUP_WithDriver((Calls, Answers) => Body.Call(State, Browser, Calls, Answers))))

_UUS_NoVersion(State, Browser) {
	Message := JsonParse(_UpdateCheck_StateJson(Map("state", "checking", "channel", "dev")))
	AssertEqual("", Message["current"], "a version nobody named is empty")
	AssertEqual("", Message["latest"])
}
_UUS_Test("a state without versions names none", _UUS_NoVersion)

; The message is written inside a script of the page: < would end it there.
_UUS_ForeignNames(State, Browser) {
	Notes := Map("body", "</script>", "owner", "<b>me</b>", "repo", "a<b>")
	Json := _UpdateCheck_StateJson(Map("state", "available", "channel", "dev", "notes", Notes))
	AssertEqual(0, InStr(Json, "<"), Json)
	for Name, Value in Notes
		AssertEqual(Value, JsonParse(Json)["notes"][Name])
}
_UUS_Test("a name written by others cannot end the page's script", _UUS_ForeignNames)

_UUS_NoticeWithoutLog(State, Browser) {
	global _UC_PresentFn
	Shown := []
	_UC_PresentFn := (Shown_State) => (Shown.Push(Shown_State), true)
	Request := _UUC_Request()
	UpdateCheck_Begin(Request, "1.0.0")
	UpdateCheck_ShowResult(Request, Map("state", "error", "reason", "no_connection", "detail", "x", "network_report", _UUA_Report("offline")))
	Notice := Shown[2]
	AssertEqual("offline", Notice["state"])
	AssertEqual(false, Notice.Has("log_path") || Notice.Has("detail"), "a missing network leaves no log to open")
}
_UUS_Test("a notice offers no log", _UUS_NoticeWithoutLog)

_UUS_SameWindow(State, Browser) {
	_UUC_Open(Browser)
	AssertTrue(_UpdateCheck_Present(Map("state", "up_to_date", "channel", "dev")))
	AssertEqual(0, State["presented"], "only a new click brings the window over the user's work")
	AssertEqual("up_to_date", _UUC_Received(Browser.Page)["state"])
}
_UUS_Test("a new state does not bring the window forward", _UUS_SameWindow)

_UUS_MissingObject(State, Browser, Calls, Answers) {
	_UUC_Open(Browser)
	UpdaterDoubles_With([[UpdateCheck_Perform, (*) => Map("ok", false, "missing", true, "closed", false)]],
		() => Browser.Page.Post('{"action":"open_log"}'))
	AssertEqual("open_log 0 1", _UUP_Answer(Browser.Page))
}
_UUS_PageTest("the page learns that what it asked for is missing", _UUS_MissingObject)
