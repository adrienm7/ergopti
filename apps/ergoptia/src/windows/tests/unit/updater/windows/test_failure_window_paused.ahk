; tests/unit/updater/windows/test_failure_window_paused.ahk

; ==============================================================================
; MODULE: Failure Window During A Pause Tests
; DESCRIPTION:
; A pause stops the typing, not an update the user asked for: what the user sees,
; and can still do, when that update fails while the driver is paused.
;
; FEATURES & RATIONALE:
; 1. The driver is really suspended: only the browser is a double.
; 2. The window serves several requests. The ones that do wait for the end of a
;    pause say so themselves, so a case checks that they still do.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\test_terminal_failure.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Fn while the driver is paused, and resumes it whatever happens.
_UPZ_Paused(Fn) {
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		Fn.Call()
	} finally Suspend(WasSuspended)
}





; ==============================
; ==============================
; ======= 2/ The updates =======
; ==============================
; ==============================

_UPZ_FailedUpdate(State, Browser) {
	_UFW_WithFailedUpdate((Owner, Installs) => _UPZ_Paused(() => _UPZ_FailedUpdateCase(State, Browser, Owner, Installs)))
}
_UPZ_FailedUpdateCase(State, Browser, Owner, Installs) {
	AssertTrue(_Updater_ShowManagedDownloadFailure(_UFW_Failure("download"), Owner), "the window opens")
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.Loaded()
	AssertEqual(1, Browser.Page.Scripts.Length, "its page receives the failure")
	AssertContains(Browser.Page.Scripts[1], '{"id":"retry","label_key":"network.action.retry"}', "with Retry")
	AssertEqual(1, Browser.Controller.Fills)
	Host.Gui.Move(, , 700, 600)
	TestTimerTurn()
	AssertEqual(2, Browser.Controller.Fills, "a window the user resizes keeps its page whole")
	Browser.Page.Post(_UFW_Message(Host, "failure_action", "proxy_settings"))
	AssertEqual("proxy_settings", State["opens"][1]["id"], "the settings open")
	Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	AssertEqual(1, Installs.Length, "the retry installs the release again")
	AssertTrue(Installs[1][4] == Owner)
	_UFW_AssertGone(Host, Browser)
	AssertEqual(0, State["notices"].Length + State["boxes"].Length, "nothing is told in a message box")
}
Test("failure during a pause: an update that fails offers its retry", (*) => _UFW_Scope(_UPZ_FailedUpdate))

_UPZ_BlindPage(State, Browser) {
	_UPZ_Paused(() => _UPZ_BlindPageCase(State, Browser))
}
_UPZ_BlindPageCase(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.Address := "https://example.invalid/"
	Host._SafetyFlush()
	_UFP_AssertNotice(State, Host, Browser, "a page that never came")
}
Test("failure during a pause: a page that cannot show it leaves a notice", (*) => _UFW_Scope(_UPZ_BlindPage))

_UPZ_FailedCheck(State, Browser) {
	global _UC_State, UPDATER_REQUEST_ORIGIN_MANUAL
	Saved := _UC_State
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	try {
		_UC_State := Map("state", "error")
		_UPZ_Paused(() => _UPZ_FailedCheckCase(State, Browser, Request))
	} finally _UC_State := Saved
}
_UPZ_FailedCheckCase(State, Browser, Request) {
	global _UC_State
	AssertTrue(_UpdateCheck_ShowManagedFailure(Request, _UC_State, _MTF_Report()), "the window opens")
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.Loaded()
	AssertContains(Browser.Page.Scripts[1], '{"id":"retry","label_key":"network.action.retry"}')
	Retried := []
	UpdaterDoubles_With([[Updater_OneClickUpdate, (*) => Retried.Push(A_IsSuspended)]],
		() => Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry")))
	AssertEqual(1, Retried.Length, "the retry checks again")
	AssertTrue(Retried[1])
	_UFW_AssertGone(Host, Browser)
}
Test("failure during a pause: a check that fails offers its retry", (*) => _UTF_Scope(_UPZ_FailedCheck))





; =====================================
; =====================================
; ======= 3/ Requests that wait =======
; =====================================
; =====================================

; A request that stops at a pause, as the test of an API key does, waits for its end.
_UPZ_Waiting(State, Browser) {
	Retries := []
	Publish() => _UTF_Publish("test", (*) => !A_IsSuspended, () => (Retries.Push(1), true))
	_UPZ_Paused(() => AssertEqual(false, Publish(), "it shows nothing while paused"))
	AssertEqual(0, Browser.Asked.Length)
	AssertTrue(Publish())
	Host := ManagedDownloadFailureWindow.Current
	Page := Browser.Page
	Clicked() => Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	Hidden() {
		Page.Loaded()
		Page.Post("ready")
		Clicked()
	}
	_UPZ_Paused(Hidden)
	AssertEqual(0, Page.Scripts.Length + Retries.Length, "a page that loads during the pause waits")
	Page.Post("ready")
	AssertEqual(1, Page.Scripts.Length, "and receives its failure after it")
	_UPZ_Paused(Clicked)
	AssertEqual(0, Retries.Length, "a click made while paused does nothing")
	Clicked()
	AssertEqual(1, Retries.Length)
	_UFW_AssertGone(Host, Browser)
	AssertEqual(0, State["notices"].Length)
}
Test("failure during a pause: a request that waits for its end still does", (*) => _UTF_Scope(_UPZ_Waiting))
