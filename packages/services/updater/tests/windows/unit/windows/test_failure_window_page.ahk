; tests/unit/updater/windows/test_failure_window_page.ahk

; ==============================================================================
; MODULE: Failure Window Page Tests
; DESCRIPTION:
; What the page of the failure window receives, what its messages do, and how
; long the window waits for it to show the failure.
;
; FEATURES & RATIONALE:
; 1. The page is spoken for by a browser double, through the handlers the window
;    gave to it: a message passes every check a real one passes.
; 2. A page that cannot show the failure must not hide it: whatever breaks, the
;    window goes and one notice names the cause.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UFP_Test(Name, Body) {
	Test("failure page: " . Name, (*) => _UFW_Scope(Body))
}

; Notes the timers a window sets instead of arming them.
_UFP_NoteTimers(Host) {
	Timers := []
	Host.TimerFn := (Callback, Period) => Timers.Push({Callback: Callback, Period: Period})
	return Timers
}

; The deadline runs on the case's own clock.
_UFP_Later(State, Milliseconds) => State["clock"] += Milliseconds

; The window went and one notice named the cause.
_UFP_AssertNotice(State, Host, Browser, Label, Key := "network.failure.proxy") {
	_UFW_AssertGone(Host, Browser, Label)
	AssertEqual(1, State["notices"].Length, Label . ": one notice")
	AssertEqual(Key, State["notices"][1], Label)
	State["notices"].Length := 0
}





; ===============================
; ===============================
; ======= 2/ The Document =======
; ===============================
; ===============================

_UFP_Script(State, Browser) {
	global _I18nLocale
	Host := _UFW_Open(State, Browser)
	Script := Browser.Page.Scripts[1]
	Start := "(function(){let ok=false;try{window._i18n_strings={"
	AssertEqual(Start, SubStr(Script, 1, StrLen(Start)), "the page gets its sentences first")
	Applied := ";window.i18n_apply(window._i18n_strings);"
	Title := JsonStringLiteral(t("download_window.window_title"))
	Expected := "window.clearNetworkFailure();setKind('app_update'," . Title . ",null,1);"
		. 'done(false,window._i18n_strings["network.failure.proxy"]);'
		. 'ok=window.showNetworkFailure({"cause":"proxy","message_key":"network.failure.proxy",'
		. '"evidence":"proxy_connect_authentication","actions":[{"id":"retry","label_key":"network.action.retry"},'
		. '{"id":"proxy_settings","label_key":"network.action.open_proxy_settings"},'
		. '{"id":"diagnostics","label_key":"error_dialog.open_log"}]},1,1)===true;}catch(error){ok=false;}'
		. "makeHostBridge('dl_bridge')({action:'failure_rendered',session:1,epoch:1,ok});})();"
	AssertEqual(Expected, SubStr(Script, InStr(Script, Applied) + StrLen(Applied)),
		"then the failure, and says whether it shows it")
	AssertTrue(Host.Ready)
}
_UFP_Test("it receives the sentences, the cause and the actions", _UFP_Script)

_UFP_ReadyMessage(State, Browser) {
	AssertTrue(_UFW_Show(State))
	AssertTrue(_UFW_Show(State, _MNW_UnknownReceipt()), "a second failure before the page is ready")
	Browser.Page.Post("ready")
	AssertEqual(1, Browser.Page.Scripts.Length, "only the last failure reaches the page")
	AssertContains(Browser.Page.Scripts[1], 'strings["network.failure.unknown"]')
	Browser.Page.Post("ready")
	Browser.Page.Loaded()
	AssertEqual(1, Browser.Page.Scripts.Length, "and only once")
}
_UFP_Test("the page says when it is ready", _UFP_ReadyMessage)

_UFP_WrongDocuments(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Page := Browser.Page
	Own := Page.Address
	Digits := RegExReplace(Own, "^.*=")
	for Address in ["", "https://example.invalid/?cb=1", Own . "x", Own . "/", "x" . Own,
		StrReplace(Own, "session1", "session2"), StrReplace(Own, "cb=" . Digits, "cb="), StrReplace(Own, "ui", "UI")] {
		Page.Post(UpdaterBrowserMessage(Address, "ready"))
		Page.Address := Address
		Page.Loaded()
		AssertEqual(false, Host.Ready, "a page at « " . Address . " » is not the window's")
	}
	AssertEqual("", Host.DocumentUrl)
	Page.Address := Own
	Page.Loaded()
	AssertTrue(Host.Ready)
	AssertEqual(Own, Host.DocumentUrl)
	; Once the page is known, the same page loaded again is another document.
	Arm := Host.TimerFn, Timers := _UFP_NoteTimers(Host)
	AssertTrue(_UFW_Show(State))
	Page.Address := StrReplace(Own, "cb=" . Digits, "cb=1" . Digits)
	AssertTrue(Timers.Length > 0)
	for Timer in Timers.Clone()
		Timer.Callback.Call()
	Host.TimerFn := Arm
	AssertEqual(1, Page.Scripts.Length, "a page the user cannot be shown gets no failure")
	Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	Page.Address := StrReplace(Own, "ui/", "UI/")
	Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	AssertEqual(0, State["retries"], "nor can it act")
}
_UFP_Test("only the window's own document is served", _UFP_WrongDocuments)

_UFP_UnreadableDocument(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Page := Browser.Page
	Page.Alive := false
	Page.Loaded()
	AssertEqual(false, Host.Ready, "a page whose address cannot be read is not served")
	Page.Alive := true
	Page.Loaded()
	AssertEqual(1, Page.Scripts.Length)
	Arm := Host.TimerFn, Timers := _UFP_NoteTimers(Host)
	AssertTrue(_UFW_Show(State))
	Page.Alive := false
	for Timer in Timers.Clone()
		Timer.Callback.Call()
	Host.TimerFn := Arm
	AssertEqual(1, Page.Scripts.Length)
	Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	AssertEqual(0, State["retries"])
	Broken := UpdaterBrowserMessage(Page.Address, _UFW_Message(Host, "failure_action", "retry"), _UFW_Refuse)
	Page.Alive := true
	Page.Post(Broken)
	Broken.OnSource := 0, Broken.OnRead := _UFW_Refuse
	Page.Post(Broken)
	AssertEqual(0, State["retries"], "a message that cannot be read does nothing")
	Broken.OnRead := 0
	Page.Post(Broken)
	AssertEqual(1, State["retries"])
}
_UFP_Test("a document that cannot be read is not served", _UFP_UnreadableDocument)

_UFP_NeverReady(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Host._SafetyFlush()
	TestTimerTurn()
	AssertTrue(Host.Ready, "a page that loaded without saying so still gets the failure")
	AssertEqual(1, Browser.Page.Scripts.Length)
	Host._SafetyFlush()
	TestTimerTurn()
	AssertEqual(1, Browser.Page.Scripts.Length)
	Browser.Page.Address := "https://example.invalid/"
	Host._SafetyFlush()
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "a page that was served is left alone")
	Host.Close()
	Host._SafetyFlush()
	AssertEqual(0, State["notices"].Length, "a closed window has nothing to say")
	for Spoil in [(Page) => Page.Address := "https://example.invalid/", (Page) => Page.Alive := false] {
		AssertTrue(_UFW_Show(State))
		Host := ManagedDownloadFailureWindow.Current
		Spoil.Call(Browser.Page)
		Host._SafetyFlush()
		_UFP_AssertNotice(State, Host, Browser, "a page that never came " . A_Index)
	}
}
_UFP_Test("a page that never comes leaves a notice", _UFP_NeverReady)





; ===========================
; ===========================
; ======= 3/ Messages =======
; ===========================
; ===========================

_UFP_Actions(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Browser.Page.Post(_UFW_Message(Host, "failure_action", "proxy_settings"))
	AssertEqual("proxy_settings", State["opens"][1]["id"])
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "opening the settings leaves the window open")
	Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	AssertEqual(1, State["retries"])
	_UFW_AssertGone(Host, Browser, "after the retry")
	AssertEqual(0, State["notices"].Length)
}
_UFP_Test("its buttons act, and a retry closes the window", _UFP_Actions)

_UFP_RetryOutcomes(State, Browser) {
	Owner := State["owner"]
	Next() {
		State["owner"] := Map("request", "second")
		return _UFW_Show(State, _MNW_UnknownReceipt())
	}
	AssertTrue(ManagedDownloadFailureWindow.Show(_MNW_ProxyReceipt(), Owner, _MNW_Current.Bind(State, Owner), Next))
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.Loaded()
	Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry"))
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "a retry that fails at once keeps the window")
	AssertEqual(2, Browser.Page.Scripts.Length)
	AssertContains(Browser.Page.Scripts[2], 'strings["network.failure.unknown"]', "which shows the new failure")
}
_UFP_Test("a retry that fails again shows the new failure", _UFP_RetryOutcomes)

_UFP_RetryBroken(State, Browser) {
	AssertTrue(ManagedDownloadFailureWindow.Show(_MNW_ProxyReceipt(), State["owner"], (*) => true, _UFW_Refuse))
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.Loaded()
	Log := UpdaterLog_Of(() => Browser.Page.Post(_UFW_Message(Host, "failure_action", "retry")))
	AssertContains(Log, "[WARNING] [ManagedDownload] The failure action was refused (error_type=ValueError).")
	_UFW_AssertGone(Host, Browser, "a retry that broke: its buttons would do nothing")
}
_UFP_Test("a retry that breaks closes the window", _UFP_RetryBroken)

_UFP_RetryBrokenAnswer(State, Browser) {
	ManagedDownloadFailureWindow.Show(_MNW_ProxyReceipt(), State["owner"], (*) => true, _UFW_Refuse)
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.Loaded()
	AssertEqual(false, Host.Deliver(Host.Epoch, JsonParse(_UFW_Message(Host, "failure_action", "retry"))), "a retry that broke was not done")
}
_UFP_Test("a retry that breaks is not counted as done", _UFP_RetryBrokenAnswer)

_UFP_MessageRefusals(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Page := Browser.Page
	Retry := _UFW_Message(Host, "failure_action", "retry")
	Timers := _UFP_NoteTimers(Host)
	Page.Post(Retry, UpdaterBrowserPage(Browser))
	AssertEqual(0, Timers.Length, "a message of another browser is ignored")
	for Text in ["", "{", "5", "[]", Retry . Chr(0) . "x", Retry . Format("{:" . (2049 - StrLen(Retry)) . "}", "")] {
		Page.Post(Text)
		AssertEqual(0, Timers.Length, "message " . A_Index . " is no message of the page")
	}
	Page.Post(Retry . Format("{:" . (2048 - StrLen(Retry)) . "}", ""))
	AssertEqual(1, Timers.Length, "a message of the greatest length is read")
	AssertEqual(-1, Timers[1].Period, "and handled once, out of the browser's callback")
	AssertEqual(0, State["retries"])
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		Page.Post(Retry)
		AssertEqual(1, Timers.Length, "nothing is heard while paused")
		AssertEqual(false, Host.Deliver(Host.Epoch, JsonParse(Retry)))
	} finally Suspend(WasSuspended)
	AssertEqual(false, Host.Deliver(Host.Epoch + 1, JsonParse(Retry)), "a message kept from another opening is refused")
	AssertEqual(false, Host.Deliver(Host.Epoch, JsonParse(Retry), UpdaterBrowserPage(Browser)))
	AssertEqual(0, State["retries"])
	Timers[1].Callback.Call()
	AssertEqual(1, State["retries"])
	Epoch := Host.Epoch
	Page.Post(Retry)
	AssertEqual(false, Host.Deliver(Epoch, JsonParse(Retry)), "a closed window hears nothing")
	AssertEqual(1, State["retries"])
}
_UFP_Test("a message that is not the page's does nothing", _UFP_MessageRefusals)

_UFP_ClosedDuringMessage(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Page := Browser.Page
	Retry := _UFW_Message(Host, "failure_action", "retry")
	for Hook in [[() => Host.Close(), 0], [0, () => Host.Close()]] {
		for Text in ["ready", Retry]
			Page.Post(UpdaterBrowserMessage(Page.Address, Text, Hook*))
		_UFW_AssertGone(Host, Browser, "closed while its message is read")
		AssertEqual(false, Host.Ready)
		Host := _UFW_Open(State, Browser)
		Page := Browser.Page
		Retry := _UFW_Message(Host, "failure_action", "retry")
	}
	AssertEqual(0, State["retries"])
	; Reading the page's address can retire the request: its settings stay shut.
	Browser.Hooks["source"] := () => State["owner"] := Map("request", "second")
	AssertEqual(false, Host.Deliver(Host.Epoch, JsonParse(_UFW_Message(Host, "failure_action", "proxy_settings")), Page))
	AssertEqual(0, State["opens"].Length)
}
_UFP_Test("closing the window during a message ends it", _UFP_ClosedDuringMessage)





; ========================================
; ========================================
; ======= 4/ The Failure On Screen =======
; ========================================
; ========================================

_UFP_Shown(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Work := Host.RenderWork
	Timers := _UFP_NoteTimers(Host)
	Deadline := Work.ack_timer
	Good := JsonParse(_UFW_Message(Host, "failure_rendered"))
	for Key, Value in Map("session", 2, "epoch", 2) {
		for Wrong in [Value, 0, "1", 1.0] {
			Message := Good.Clone()
			Message[Key] := Wrong
			AssertEqual(false, Host.Deliver(Host.Epoch, Message), Key . " " . A_Index)
		}
	}
	AssertTrue(Host.RenderWork == Work, "an answer about another failure is not this one's")
	Owner := State["owner"]
	State["owner"] := Map("request", "second")
	AssertEqual(false, Host.Deliver(Host.Epoch, Good), "nor one about a request that is over")
	State["owner"] := Owner
	AssertEqual(0, Host.RenderedEpoch)
	AssertTrue(Host.Deliver(Host.Epoch, Good))
	AssertEqual(1, Host.RenderedEpoch)
	AssertEqual(0, Host.RenderWork)
	AssertEqual(1, Timers.Length)
	AssertTrue(Timers[1].Callback == Deadline && Timers[1].Period == 0, "the deadline is canceled")
	AssertEqual(false, Host.Deliver(Host.Epoch, Good), "a second answer has nothing left to say")
	_UFP_Later(State, 6000)
	AssertEqual(false, Host._RenderAcknowledgementExpired(Work))
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "the failure on screen stays")
	; A failure that replaces it is not on screen before the page says so.
	AssertTrue(_UFW_Show(State))
	Good["epoch"] := 2
	AssertEqual(false, Host.Deliver(Host.Epoch, Good))
	AssertEqual(1, Host.RenderedEpoch)
}
_UFP_Test("the page says that the failure is on screen", _UFP_Shown)

_UFP_NotShown(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Browser.Page.Post(StrReplace(_UFW_Message(Host, "failure_rendered"), '"ok":true', '"ok":false'))
	_UFP_AssertNotice(State, Host, Browser, "the page could not show it")
	Host := _UFW_Open(State, Browser)
	AssertEqual(false, Host.Deliver(Host.Epoch, Map("action", "failure_rendered", "session", Host.Failure.Id, "epoch", 1)))
	_UFP_AssertNotice(State, Host, Browser, "the page does not say")
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Browser.Page.ScriptsRun := false
	Browser.Page.Loaded()
	_UFP_AssertNotice(State, Host, Browser, "the browser did not run the script")
	Host := _UFW_Open(State, Browser)
	Host._ScriptSettled(0, false)
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "the outcome of an earlier script closes nothing")
	Report := Host.Failure.Report
	Host.Failure.Report := 0
	Host._ScriptSettled(1, false)
	Host.Failure.Report := Report
	AssertTrue(ManagedDownloadFailureWindow.Current == Host, "nor while the next failure is examined")
	Host._ScriptSettled(1, true)
	AssertTrue(ManagedDownloadFailureWindow.Current == Host)
	State["owner"] := Map("request", "second")
	AssertEqual(false, Host._SurfaceNotice(1), "a request that is over has no notice")
	_UFW_AssertGone(Host, Browser)
	AssertEqual(false, Host._SurfaceNotice(Host.Failure.Epoch), "a closed window has none either")
	AssertEqual(0, State["notices"].Length)
}
_UFP_Test("a failure the page cannot show becomes a notice", _UFP_NotShown)

; Opens the window with noted timers and runs its first script.
_UFP_Timed(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Timers := _UFP_NoteTimers(Host)
	Browser.Page.Loaded()
	AssertEqual(1, Timers.Length)
	AssertEqual(-1, Timers[1].Period)
	AssertTrue(Timers[1].Callback.Call())
	AssertEqual(2, Timers.Length)
	AssertEqual(-5000, Timers[2].Period, "the page has the shared delay to answer")
	return {Host: Host, Timers: Timers}
}

_UFP_Deadline(State, Browser) {
	Case1 := _UFP_Timed(State, Browser)
	_UFP_Later(State, 4999)
	AssertEqual(false, Case1.Timers[2].Callback.Call(), "a timer that fires early waits for the rest")
	AssertEqual(-1, Case1.Timers[3].Period)
	AssertTrue(Case1.Timers[3].Callback == Case1.Timers[2].Callback)
	_UFP_Later(State, 1)
	AssertTrue(Case1.Timers[3].Callback.Call())
	_UFP_AssertNotice(State, Case1.Host, Browser, "a silent page")
	AssertEqual(0, Case1.Timers[4].Period, "its timer is canceled")
	AssertEqual(false, Case1.Timers[3].Callback.Call(), "a timer that fires again says nothing")
	AssertEqual(0, State["notices"].Length)
	Case1 := _UFP_Timed(State, Browser)
	Case1.Host.TimerFn := _UFW_Refuse
	AssertTrue(Case1.Timers[2].Callback.Call(), "a rest that cannot be waited for ends now")
	_UFP_AssertNotice(State, Case1.Host, Browser, "no timer")
	Case1 := _UFP_Timed(State, Browser)
	_UFP_Later(State, 5000)
	AssertEqual(false, Case1.Host.Deliver(Case1.Host.Epoch, JsonParse(_UFW_Message(Case1.Host, "failure_rendered"))),
		"an answer after the delay is too late")
	AssertEqual(0, Case1.Host.RenderedEpoch)
	_UFP_AssertNotice(State, Case1.Host, Browser, "a late answer")
	Case1 := _UFP_Timed(State, Browser)
	_UFP_Later(State, 5000)
	Case1.Host.Deliver(Case1.Host.Epoch, JsonParse(_UFW_Message(Case1.Host, "failure_action", "retry")))
	AssertEqual(0, State["retries"], "a button the user was never sure to see does nothing")
	_UFP_AssertNotice(State, Case1.Host, Browser, "a late button")
}
_UFP_Test("a page that stays silent leaves a notice", _UFP_Deadline)

_UFP_SharedDeadline(State, Browser) {
	Timed := _UFP_Timed(State, Browser)
	Host := Timed.Host, Timers := Timed.Timers
	_UFP_Later(State, 2000)
	AssertTrue(Host.Publish())
	AssertTrue(Timers[3].Callback.Call())
	AssertTrue(Timers[4].Period == 0 && Timers[4].Callback == Timers[2].Callback, "the first script's timer goes")
	AssertEqual(-3000, Timers[5].Period, "the same failure sent again keeps its deadline")
	_UFP_Later(State, 2000)
	AssertTrue(_UFW_Show(State, _MNW_UnknownReceipt()))
	_UFP_Later(State, 1500)
	Host.Deliver(Host.Epoch, JsonParse(_UFW_Message(Host, "failure_action", "diagnostics")))
	AssertEqual(1, State["opens"].Length, "the deadline of the replaced failure is not the new one's")
	AssertTrue(Timers[6].Callback.Call())
	AssertEqual(-5000, Timers[8].Period, "another failure has a delay of its own")
	_UFP_Later(State, 5000)
	AssertTrue(Host.Publish())
	AssertEqual(false, Timers[9].Callback.Call(), "sent again after its deadline it is not shown")
	_UFP_AssertNotice(State, Host, Browser, "sent again too late", "network.failure.unknown")
	AssertEqual(3, Browser.Page.Scripts.Length)
}
_UFP_Test("each failure has one deadline", _UFP_SharedDeadline)

_UFP_TimerRefusals(State, Browser) {
	AssertTrue(_UFW_Show(State))
	Host := ManagedDownloadFailureWindow.Current
	Timers := _UFP_NoteTimers(Host)
	Browser.Page.Loaded()
	Run := Timers[1].Callback
	Host.TimerFn := _UFW_Refuse
	Log := UpdaterLog_Of(() => AssertEqual(false, Run.Call()))
	AssertContains(Log, "[WARNING] [ManagedDownload] The rendering deadline could not be registered (error_type=ValueError).")
	AssertContains(Log, "[WARNING] [ManagedDownload] The rendering deadline could not be cancelled physically (error_type=ValueError).")
	_UFP_AssertNotice(State, Host, Browser, "no deadline")
	AssertEqual(0, Browser.Page.Scripts.Length, "a page nobody watches gets nothing")
	AssertEqual(false, Run.Call(), "a script kept from a closed window is dropped")
	Timed := _UFP_Timed(State, Browser)
	AssertTrue(Timed.Host._CancelRenderAcknowledgement())
	AssertTrue(Timed.Host._CancelRenderAcknowledgement(), "nothing to cancel is no refusal")
	AssertEqual(3, Timed.Timers.Length)
}
_UFP_Test("a deadline that cannot be set shows nothing blindly", _UFP_TimerRefusals)

_UFP_PublishRefusals(State, Browser) {
	Host := _UFW_Open(State, Browser)
	Timers := _UFP_NoteTimers(Host)
	AssertTrue(Host.Publish())
	Owner := State["owner"]
	State["owner"] := Map("request", "second")
	AssertEqual(false, Host.Publish(), "a request that is over is not shown")
	AssertEqual(false, Timers[1].Callback.Call(), "even when its script was ready")
	State["owner"] := Owner
	Browser.Hooks["source"] := () => State["owner"] := 0
	AssertEqual(false, Timers[1].Callback.Call(), "nor when it ends while the page is read")
	AssertEqual(1, Browser.Page.Scripts.Length)
	State["owner"] := Owner
	AssertTrue(Timers[1].Callback.Call())
	AssertEqual(2, Browser.Page.Scripts.Length)
}
_UFP_Test("only the current request reaches the page", _UFP_PublishRefusals)
