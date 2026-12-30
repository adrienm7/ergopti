; tests/unit/updater/windows/test_update_check_page.ahk

; ==============================================================================
; MODULE: Update Check Page Tests
; DESCRIPTION:
; Speaks as the page of the update-check window: what each button does in the
; driver, what the page is answered, and which messages do nothing.
;
; FEATURES & RATIONALE:
; 1. The driver's own functions are replaced where they would open, install or
;    reload something, so a case sees what the click asked of them.
; 2. A click answers to the state the user saw: a state that changes while the
;    message is read takes the click's authority away.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; What a page's click asked of the driver, each call as [name, arguments...].
; Answers[name] is what the driver answers, true unless told otherwise.
_UUP_WithDriver(Fn) {
	Calls := [], Answers := Map()
	Note(Name) => (Args*) => (Calls.Push([Name, Args*]), Answers.Get(Name, true))
	UpdaterDoubles_With([[_Updater_ActivateCachedRelease, Note("install")], [Changelog_Open, Note("changelog")],
		[_Updater_OpenManualUrl, Note("open_url")], [Updater_SetChannel, Note("set_channel")],
		[ErrorDialog_Report, Note("report")], [LogOpeners_OpenTodayLog, Note("open_log")],
		[_Updater_RefuseInstallWhileSuspended, Note("refuse")], [Updater_OneClickUpdate, Note("check")]],
		() => Fn.Call(Calls, Answers))
}

_UUP_Test(Name, Body) {
	Test("update-check page: " . Name, (*) => _UUC_Scope((State, Browser) =>
		_UUP_WithDriver((Calls, Answers) => Body.Call(State, Browser, Calls, Answers))))
}

; The page's answer to its last action, as "name ok missing".
_UUP_Answer(Page) {
	Message := _UUC_Received(Page)
	AssertEqual("action", Message["type"])
	return Message["action"] . " " . Message["ok"] . " " . Message["missing"]
}

_UUP_Error(Request, Report := 0) {
	return UpdateCheck_ShowResult(Request, Map("state", "error", "current", "1.0.0", "reason", "no_connection",
		"detail", "GitHub could not be reached", "network_report", Report))
}





; ==========================
; ==========================
; ======= 2/ Buttons =======
; ==========================
; ==========================

_UUP_Offered(State, Browser, Calls, Answers) {
	Request := _UUC_Open(Browser)
	Release := _UUC_Offer(Request)
	Page := Browser.Page
	for Answer in [true, false] {
		Page.Post('{"action":"whats_new"}')
		AssertEqual("changelog", Calls[1][1])
		AssertEqual("dev", Calls[1][2], "the Versions window opens on the channel checked")
		AssertEqual("whats_new 1 0", _UUP_Answer(Page))
		Answers["open_url"] := Answer
		Page.Post('{"action":"open_url","url":"https://github.com/owner/repo"}')
		AssertEqual("https://github.com/owner/repo", Calls[2][2].Call(), "the clicked link goes through the allowlist")
		AssertEqual("open_url " . Answer . " 0", _UUP_Answer(Page))
		Calls.Length := 0
	}
	Page.Post('{"action":"open_url"}')
	AssertEqual("", Calls[1][2].Call(), "a link without an address names none")
	Calls.Length := 0
	Answers["set_channel"] := false
	Page.Post('{"action":"switch_channel","channel":"main"}')
	AssertEqual("main", Calls[1][2])
	AssertEqual("switch_channel 0 0", _UUP_Answer(Page), "a refused switch leaves the window open")
	Answers["install"] := false
	Page.Post('{"action":"update"}')
	AssertTrue(Calls[2][2] == Release, "the release on screen is the one installed")
	AssertEqual(UPDATER_REQUEST_ORIGIN_MANUAL, Calls[2][3].Origin)
	AssertEqual("update 0 0", _UUP_Answer(Page), "a refused install leaves the window open")
	Answers["install"] := true
	Scripts := Page.Scripts.Length
	Page.Post('{"action":"update"}')
	AssertEqual(Scripts, Page.Scripts.Length, "a page that is gone is not answered")
	_UUC_AssertClosed(Browser, "installing")
}
_UUP_Test("an offered release is read, opened and installed", _UUP_Offered)

_UUP_Closures(State, Browser, Calls, Answers) {
	_UUC_Open(Browser)
	Browser.Page.Post('{"action":"close"}')
	_UUC_AssertClosed(Browser, "its close button")
	Request := _UUC_Open(Browser)
	_UUC_Offer(Request)
	Browser.Page.Post('{"action":"switch_channel","channel":"main"}')
	_UUC_AssertClosed(Browser, "a switch")
	AssertEqual(1, Calls.Length)
}
_UUP_Test("closing and switching close the window", _UUP_Closures)

_UUP_Failure(State, Browser, Calls, Answers) {
	Request := _UUC_Open(Browser)
	AssertTrue(_UUP_Error(Request))
	Page := Browser.Page
	for Answer in [true, false] {
		Answers["report"] := Answer, Answers["open_log"] := Answer
		Page.Post('{"action":"report"}')
		AssertEqual("report " . Answer . " 0", _UUP_Answer(Page))
		Page.Post('{"action":"open_log"}')
		AssertEqual("open_log " . Answer . " 0", _UUP_Answer(Page))
	}
	Record := Calls[1][2]
	AssertEqual("error", Record["kind"])
	AssertEqual("Updater", Record["module"])
	AssertEqual("Update check failed on channel dev: GitHub could not be reached", Record["message"])
	AssertTrue(RegExMatch(Record["time"], "^" . FormatTime(, "yyyy-MM-dd") . " \d\d:\d\d:\d\d$"), Record["time"])
	AssertEqual("open_log", Calls[2][1])
	AssertEqual(4, Calls.Length)
}
_UUP_Test("a failure is reported and its log opened", _UUP_Failure)

_UUP_Phases(State, Browser, Calls, Answers) {
	Request := _UUC_Open(Browser)
	Page := Browser.Page
	for Name in ["update", "whats_new", "open_url"] {
		Log := UpdaterLog_Of(() => Page.Post('{"action":"' . _UUP_Listed(A_Index) . '"}'))
		AssertContains(Log, "[WARNING] [UpdateCheck] Refused the update-check action '" . Name . "' outside the 'available' phase.")
		AssertEqual(Name . " 0 0", _UUP_Answer(Page))
	}
	for Name in ["report", "open_log"] {
		Page.Post('{"action":"' . Name . '"}')
		AssertEqual(Name . " 0 0", _UUP_Answer(Page))
	}
	_UUC_Offer(Request, [])
	Log := UpdaterLog_Of(() => Page.Post('{"action":"switch_channel","channel":"main"}'))
	AssertContains(Log, "[INFO] [UpdateCheck] Update-check window action: switch_channel.")
	AssertContains(Log, "[WARNING] [UpdateCheck] Refused a switch to 'main': the answer did not list it.")
	Log := UpdaterLog_Of(() => Page.Post('{"action":"switch_channel"}'))
	AssertContains(Log, "Refused a switch to '': the answer did not list it.")
	Release := _UUC_Release()
	AssertTrue(UpdateCheck_ShowResult(Request, Map("state", "available", "release", Release, "check_only", true)))
	Log := UpdaterLog_Of(() => Page.Post('{"action":"update"}'))
	AssertContains(Log, "[WARNING] [UpdateCheck] Refused an update of a release only the public feed announced.")
	AssertEqual(0, Calls.Length, "nothing was asked of the driver")
}
_UUP_Listed(Index) => ["update", "whats_new", "open_url"][Index]
_UUP_Test("a button of another phase does nothing", _UUP_Phases)

_UUP_Broken(State, Browser, Calls, Answers) {
	Request := _UUC_Open(Browser)
	_UUC_Offer(Request)
	Page := Browser.Page
	UpdaterDoubles_With([[Changelog_Open, _UUC_Refuse]], () => _UUP_BrokenCase(Page))
}
_UUP_BrokenCase(Page) {
	Log := UpdaterLog_Of(() => Page.Post('{"action":"whats_new"}'))
	AssertContains(Log, "[ERROR] [UpdateCheck] The update-check action 'whats_new' failed: The browser refused")
	AssertEqual("whats_new 0 0", _UUP_Answer(Page), "the button is given back to the user")
}
_UUP_Test("an action that breaks is answered as failed", _UUP_Broken)





; ===========================
; ===========================
; ======= 3/ Messages =======
; ===========================
; ===========================

_UUP_NotAnAction(State, Browser, Calls, Answers) {
	global _UC_State, _UC_WindowEpoch
	Request := _UUC_Open(Browser)
	_UUC_Offer(Request)
	Page := Browser.Page
	Scripts := Page.Scripts.Length
	for Text in ["", "{", "5", "[]", "{}", '{"action":1}', '{"action":{}}', '{"action":"Close"}', '{"action":"run"}',
		'{"action":"switch_channel","channel":1}', '{"action":"open_url","url":["x"]}', '{"action":"close","url":1}', "Ready"]
		_UUP_RefusedText(Page, Text)
	AssertEqual(Scripts, Page.Scripts.Length)
	AssertEqual(0, Calls.Length)
	_UpdateCheck_HandleMessage(_UC_WindowEpoch - 1, '{"action":"whats_new"}')
	_UpdateCheck_HandleMessage(_UC_WindowEpoch - 1, "ready")
	Held := {request: Request.RequestId, state: _UC_State.Clone(), release: 0}
	_UpdateCheck_HandleMessage(_UC_WindowEpoch, '{"action":"whats_new"}', false, 0, Held)
	Page.OnMessage.Call({}, UpdaterBrowserMessage(Page.Address, "ready", 0, _UUC_Refuse))
	TestTimerTurn()
	AssertEqual(Scripts, Page.Scripts.Length, "messages of another window or answer do nothing")
	AssertEqual(0, Calls.Length)
	Log := UpdaterLog_Of(() => Page.Post(UpdaterBrowserMessage(Page.Address, "ready", 0, _UUC_Refuse)))
	AssertEqual("[WARNING] [UpdateCheck] An update-check message could not be read: The browser refused.`n", Log)
}
_UUP_RefusedText(Page, Text) {
	Log := UpdaterLog_Of(() => Page.Post(Text))
	AssertEqual("[WARNING] [UpdateCheck] Refused an update-check message that is not one of its actions.`n", Log, Text)
}
_UUP_Test("a message that is not an action does nothing", _UUP_NotAnAction)

_UUP_StaleClicks(State, Browser, Calls, Answers) {
	Request := _UUC_Open(Browser)
	Page := Browser.Page
	_UUC_Offer(Request)
	; Reading the message runs the queue: the answer on screen changes first.
	Page.Post(UpdaterBrowserMessage(Page.Address, '{"action":"update"}', 0, () => _UUC_Offer(Request)))
	AssertEqual(0, Calls.Length, "a click on a former answer installs nothing")
	; The click waits its turn: the check it belonged to can be replaced meanwhile.
	TestTimersHeld(() => (Page.OnMessage.Call({}, UpdaterBrowserMessage(Page.Address, '{"action":"update"}')),
		AssertEqual(0, Calls.Length, "a click is handled out of the browser's own call"),
		AssertTrue(UpdateCheck_Begin(_UUC_Request(), "1.0.0"))))
	TestTimerTurn()
	AssertEqual(0, Calls.Length)
	Handler := Page.OnMessage
	_UpdateCheck_CloseWindow()
	_UUC_Open(Browser)
	Reads := []
	Handler.Call({}, UpdaterBrowserMessage(Page.Address, '{"action":"close"}', 0, () => Reads.Push(1)))
	TestTimerTurn()
	AssertEqual(0, Reads.Length, "a former window's page is not even read")
	AssertTrue(IsSet(_UC_Gui), "and cannot close the new window")
}
_UUP_Test("a click answers to what was on screen", _UUP_StaleClicks)

_UUP_ReplacedByItsAction(State, Browser, Calls, Answers) {
	global _UC_Gui, _UC_RequestId
	Next := []
	Replace(*) {
		Next.Push(_UUC_Request())
		return UpdateCheck_Begin(Next[Next.Length], "1.0.0")
	}
	Request := _UUC_Open(Browser)
	Page := Browser.Page
	UpdaterDoubles_With([[_Updater_ActivateCachedRelease, Replace], [Updater_SetChannel, Replace], [Changelog_Open, Replace]],
		() => _UUP_ReplacedCase(Request, Page, Next))
}
_UUP_ReplacedCase(Request, Page, Next) {
	global _UC_Gui, _UC_RequestId
	for Text in ['{"action":"update"}', '{"action":"switch_channel","channel":"main"}', '{"action":"whats_new"}'] {
		_UUC_Offer(Request)
		Page.Post(Text)
		Request := Next[A_Index]
		AssertTrue(IsSet(_UC_Gui) && _UC_RequestId == Request.RequestId, "the new check keeps the window: " . Text)
		AssertEqual("state", _UUC_Received(Page)["type"], "and gets no answer of the former one: " . Text)
	}
}
_UUP_Test("a check begun by an action keeps the window", _UUP_ReplacedByItsAction)

_UUP_Paused(State, Browser, Calls, Answers) {
	Request := _UUC_Open(Browser)
	_UUC_Offer(Request)
	Page := Browser.Page
	WasSuspended := A_IsSuspended
	try {
		; The pause counts from the click, not from the moment it is handled.
		Page.OnMessage.Call({}, UpdaterBrowserMessage(Page.Address, '{"action":"update"}', 0, () => Suspend(true)))
		Suspend(false)
		TestTimerTurn()
		AssertEqual("install", Calls[1][1])
		Request := _UUC_Open(Browser)
		_UUC_Offer(Request)
		Page := Browser.Page
		Suspend(true)
		Page.OnMessage.Call({}, UpdaterBrowserMessage(Page.Address, '{"action":"update"}', 0, () => Suspend(false)))
		TestTimerTurn()
		AssertEqual("refuse", Calls[2][1], "an install asked while paused is refused in words")
		AssertEqual("update 0 0", _UUP_Answer(Page))
		Suspend(true)
		Page.Post('{"action":"whats_new"}')
		AssertEqual("changelog", Calls[3][1], "every other button works while paused")
	} finally Suspend(WasSuspended)
}
_UUP_Test("only an install waits for the end of a pause", _UUP_Paused)
