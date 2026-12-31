; tests/unit/updater/versions/test_versions_bridge.ahk

; ==============================================================================
; MODULE: Versions Window Message Tests
; DESCRIPTION:
; Speaks as the page of the Versions window: which messages are obeyed, what
; each one does in the driver, and what the page is sent back.
;
; FEATURES & RATIONALE:
; 1. The page shows text written by others, so a message is obeyed only from the
;    window's own document and with the word its page was given at birth.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UVB_Test(Name, Body) {
	Test("Versions page: " . Name, (*) => _UVW_Scope(Body))
}

; Runs Fn(Calls) while what the page may ask of the driver is noted instead.
_UVB_WithDriver(Fn) {
	Calls := []
	Note(Name) => (Args*) => (Calls.Push([Name, Args*]), true)
	UpdaterDoubles_With([[_CLW_FetchAndInject, Note("fetch")], [Updater_SetChannel, Note("subscribe")],
		[_Updater_OpenManualUrl, Note("open")], [ReleaseInstall_Start, Note("install")],
		[ReleaseInstall_FailureAction, Note("failure")], [_CLW_RestoreBackup, Note("restore")]], () => Fn.Call(Calls))
}

global UVB_REJECTED := "[WARNING] [Changelog] Rejected a bridge message with invalid document/session provenance.`n"





; ============================
; ============================
; ======= 2/ Authority =======
; ============================
; ============================

_UVB_Refused(State, Browser) {
	Page := _UVW_Open(Browser)
	_UVB_WithDriver((Calls) => _UVB_RefusedCase(Page, Calls))
}
_UVB_RefusedCase(Page, Calls) {
	global _CLW_BridgeSessionToken, _CLW_BridgeRejectionReported, UVB_REJECTED
	Token := _CLW_BridgeSessionToken
	Good := _UVW_Message("fetch", '"channel":"dev"')
	Reports := Map(
		"another address", UpdaterBrowserMessage(Page.Address . "x", Good),
		"an address in other letters", UpdaterBrowserMessage(StrUpper(Page.Address), Good),
		"an address that cannot be read", UpdaterBrowserMessage(Page.Address, Good, _UVW_Refuse),
		"no session", UpdaterBrowserMessage(Page.Address, '{"action":"fetch","channel":"dev"}'),
		"a session that is no text", UpdaterBrowserMessage(Page.Address, '{"action":"fetch","session":1}'),
		"another session", UpdaterBrowserMessage(Page.Address, StrReplace(Good, Token, "0" . Token)),
		"a session in other letters", UpdaterBrowserMessage(Page.Address, StrReplace(Good, Token, StrUpper(Token) . "")))
	for Label, Message in Reports {
		_CLW_BridgeRejectionReported := false
		AssertEqual(UVB_REJECTED, _UVB_LogOfPost(Page, Message), Label)
		AssertEqual("", _UVB_LogOfPost(Page, Message), Label . ": it is said once, not at every message")
	}
	for Text in ["", "{", "5", "[]"]
		AssertEqual("", _UVB_LogOfPost(Page, Text), "« " . Text . " » is no message of the page")
	AssertContains(_UVB_LogOfPost(Page, UpdaterBrowserMessage(Page.Address, Good, 0, _UVW_Refuse)), "Could not read changelog bridge message")
	AssertEqual(0, Calls.Length, "none of them did anything")
	Page.Post(Good)
	AssertEqual(1, Calls.Length, "the page's own message is obeyed")
}
_UVB_LogOfPost(Page, Message) => UpdaterLog_Of(() => Page.Post(Message))
_UVB_Test("only its own document and session are obeyed", _UVB_Refused)

_UVB_FormerWindow(State, Browser) {
	Page := _UVW_Open(Browser)
	_UVB_WithDriver((Calls) => _UVB_FormerCase(Browser, Page, Calls))
}
_UVB_FormerCase(Browser, Page, Calls) {
	global _CLW_BridgeSessionToken, UVB_REJECTED, _CLW_Gui, _CLW_WindowEpoch, _CLW_Ready
	Good := _UVW_Message("fetch", '"channel":"dev"')
	; Reading a message runs the queue: the window can close there.
	Page.Post(UpdaterBrowserMessage(Page.Address, Good, 0, () => Changelog_Close()))
	AssertEqual(false, IsSet(_CLW_Gui))
	AssertEqual(UVB_REJECTED, _UVB_LogOfPost(Page, Good), "a closed window's page is not obeyed")
	Changelog_Open("main")
	Page.Post(StrReplace(Good, '"fetch"', '"ready"'))
	AssertEqual(false, _CLW_Ready, "nor can it speak for the new window")
	AssertEqual(0, Calls.Length)
	Token := _CLW_BridgeSessionToken
	AssertTrue(_CLW_BridgeSessionIsCurrent(_CLW_WindowEpoch, Token))
	AssertEqual(false, _CLW_BridgeSessionIsCurrent(_CLW_WindowEpoch - 1, Token))
	AssertEqual(false, _CLW_BridgeSessionIsCurrent(_CLW_WindowEpoch, "x"))
	Changelog_Close()
	AssertEqual(false, _CLW_BridgeSessionIsCurrent(_CLW_WindowEpoch, ""), "no window, no session")
}
_UVB_Test("a former window's page is not obeyed", _UVB_FormerWindow)

_UVB_SessionToken(State, Browser) {
	Seen := []
	Native := DllCall
	; Windows makes the number, then its text: told apart by what each one takes.
	Answer(Address, Args*) {
		Seen.Push(1)
		return Args.Length == 3 ? Made : Written
	}
	First := _CLW_NewBridgeSessionToken()
	AssertTrue(RegExMatch(First, "^[0-9a-f]{32}$") && First != _CLW_NewBridgeSessionToken())
	Made := 1, Written := 39
	AssertContains(UpdaterDoubles_With([[Native, Answer]], () => _UFS_Thrown(_CLW_NewBridgeSessionToken)), "Could not allocate")
	AssertEqual(1, Seen.Length)
	Made := 0, Written := 0
	AssertContains(UpdaterDoubles_With([[Native, Answer]], () => _UFS_Thrown(_CLW_NewBridgeSessionToken)), "Could not format")
}
_UVB_Test("a session cannot be guessed", _UVB_SessionToken)





; ==========================
; ==========================
; ======= 3/ Actions =======
; ==========================
; ==========================

_UVB_Actions(State, Browser) {
	Page := _UVW_Open(Browser)
	_UVB_WithDriver((Calls) => _UVB_ActionsCase(Page, Calls))
}
_UVB_ActionsCase(Page, Calls) {
	global _CLW_Channel, UPDATER_REQUEST_ORIGIN_MANUAL
	_UVW_Post(Page, "fetch", '"channel":"dev"')
	AssertEqual("dev", _CLW_Channel)
	_UVW_Post(Page, "fetch")
	Log := UpdaterLog_Of(() => _UVW_Post(Page, "fetch", '"channel":"beta"'))
	AssertEqual("[WARNING] [Changelog] Refused a fetch for a channel outside the registry.`n", Log)
	AssertEqual("dev", _CLW_Channel)
	_UVW_Post(Page, "open_url", '"url":"https://github.com/adrienm7/ergopti"')
	for Fields in ["", '"url":"file:///C:/x"', '"url":1'] {
		Log := _UVB_LogOfAction(Page, "open_url", Fields)
		AssertEqual("[WARNING] [ExternalUrl] Refusing external URL: only absolute HTTP and HTTPS URLs are allowed.`n", Log)
	}
	_UVW_Post(Page, "install_release", '"tag":"v2.0.0","channel":"dev"')
	_UVW_Post(Page, "install_release", '"tag":1,"channel":{}')
	_UVW_Post(Page, "install_release")
	_UVW_Post(Page, "install_failure_action", '"operation":3,"epoch":2,"id":"retry"')
	_UVW_Post(Page, "install_failure_action")
	_UVW_Post(Page, "restore_backup", '"id":"pre-install-1"')
	_UVW_Post(Page, "restore_backup", '"id":7')
	_UVW_Post(Page, "restore_backup")
	_UVW_Post(Page, "format")
	Page.Post(StrReplace(_UVW_Message("x"), '"action":"x",', ""))
	Expected := [["fetch", "dev"], ["fetch", "dev"], ["open"], ["install", "v2.0.0", "dev"], ["install", "", ""],
		["install", "", ""], ["failure", 3, 2, "retry"], ["failure", 0, 0, ""], ["restore", "pre-install-1"], ["restore", ""],
		["restore", ""]]
	AssertEqual(Expected.Length, Calls.Length)
	for Index, Wanted in Expected
		for Position, Value in Wanted
			AssertEqual(Value, Calls[Index][Position], "call " . Index . ", value " . Position)
	AssertEqual(UPDATER_REQUEST_ORIGIN_MANUAL, Calls[1][3].Origin, "each click is a request of its own")
	AssertTrue(Calls[1][3] != Calls[2][3])
	AssertEqual("https://github.com/adrienm7/ergopti", Calls[3][2].Call(), "the clicked link goes through the allowlist")
	AssertEqual(UPDATER_REQUEST_ORIGIN_MANUAL, Calls[3][3].Origin)
	AssertTrue(Calls[4][4] is Map && Calls[4][4].Has("install"))
}
_UVB_LogOfAction(Page, Action, Fields) => UpdaterLog_Of(() => _UVW_Post(Page, Action, Fields))
_UVB_Test("each message asks one thing of the driver", _UVB_Actions)

_UVB_ChannelChanged(State, Browser) {
	Page := _UVW_Open(Browser)
	_UVB_WithDriver((Calls) => _UVB_ChangedCase(Page, Calls))
}
_UVB_ChangedCase(Page, Calls) {
	global _UpdaterChannelEpoch
	Message := UpdaterBrowserMessage(Page.Address, _UVW_Message("fetch", '"channel":"dev"'), 0, () => _UpdaterChannelEpoch += 1)
	Page.Post(Message)
	AssertEqual(0, Calls.Length, "a click made on the former channel is dropped")
	Message.Text := _UVW_Message("ready")
	Page.Post(Message)
	AssertEqual(1, Calls.Length, "the page's own readiness is not a click")
	AssertEqual("fetch", Calls[1][1])
}
_UVB_Test("a click made before a channel change is dropped", _UVB_ChannelChanged)

_UVB_Subscription(State, Browser) {
	global UPDATER_CHANNEL
	Page := _UVW_Open(Browser)
	Asked := []
	Answers := [true]
	UpdaterDoubles_With([[Updater_SetChannel, (Channel, Request) => (Asked.Push(Channel, Request), Answers[1])]],
		() => _UVB_SubscriptionCase(Page, Asked, Answers))
}
_UVB_SubscriptionCase(Page, Asked, Answers) {
	global UPDATER_CHANNEL, UPDATER_REQUEST_ORIGIN_MANUAL
	Last() => Page.Scripts[Page.Scripts.Length]
	_UVW_Post(Page, "set_channel", '"channel":"dev"')
	AssertEqual("dev", Asked[1])
	AssertEqual(UPDATER_REQUEST_ORIGIN_MANUAL, Asked[2].Origin)
	AssertEqual('setSubscribedChannel("dev",true)', Last())
	Answers[1] := false
	_UVW_Post(Page, "set_channel", '"channel":"dev"')
	AssertEqual('setSubscribedChannel("' . UPDATER_CHANNEL . '",false)', Last(), "a refusal gives the page its channel back")
	Page.Scripts.Length := 0
	Asked.Length := 0
	for Fields in ["", '"channel":"beta"', '"channel":1'] {
		Log := _UVB_LogOfAction(Page, "set_channel", Fields)
		AssertContains(Log, "[WARNING] [Changelog] Refused a subscription to a channel outside the registry.")
		AssertEqual(A_Index, Page.Scripts.Length)
		AssertEqual('setSubscribedChannel("' . UPDATER_CHANNEL . '",false)', Last())
	}
	AssertEqual(0, Asked.Length)
}
_UVB_Test("a subscription is confirmed or given back", _UVB_Subscription)





; ==================================
; ==================================
; ======= 4/ Scripts Waiting =======
; ==================================
; ==================================

_UVB_Waiting(State, Browser) {
	global _CLW_Queue
	; The window serves a page that stays silent after a delay: the queue is filled before.
	TestTimersHeld(FillQueue)
	FillQueue() {
		Changelog_Open("main")
		loop 200
			AssertTrue(_CLW_Eval("script" . A_Index))
		AssertEqual(200, _CLW_Queue.Length, "a page that never comes keeps a bounded wait")
		AssertEqual("script1", _CLW_Queue[1].Js, "the oldest script goes first")
	}
	Page := Browser.Page
	_UVW_Post(Page, "ready")
	AssertEqual(200, _UVW_Received(Page, "script").Length)
	AssertEqual(0, _CLW_Queue.Length)
	Count := Page.Scripts.Length
	TestTimersHeld(() => (_CLW_Eval("now"),
		AssertEqual(Count, Page.Scripts.Length, "a script leaves the browser's own call first")))
	TestTimerTurn()
	AssertEqual("now", Page.Scripts[Count + 1])
	_CLW_Eval("late")
	Changelog_Close()
	Changelog_Open("main")
	_UVW_Post(Browser.Page, "ready")
	AssertEqual(Count + 1, Page.Scripts.Length)
	AssertEqual(0, _UVW_Received(Browser.Page, "late").Length, "a script of a closed window reaches no other")
}
_UVB_Test("scripts wait for the page", _UVB_Waiting)

_UVB_Ordered(State, Browser) {
	Changelog_Open("main")
	Page := Browser.Page
	loop 5
		_CLW_Eval("script" . A_Index)
	; Timers set in one instant fall due in no given order: here, the last one first.
	Timers := []
	UpdaterDoubles_With([[SetTimer, (Callback, Period) => Timers.InsertAt(1, Callback)]],
		() => Page.OnMessage.Call({Ptr: Page.Ptr}, UpdaterBrowserMessage(Page.Address, _UVW_Message("ready"))))
	for Timer in Timers
		Timer.Call()
	Scripts := _UVW_Received(Page, "script")
	AssertEqual(5, Scripts.Length)
	for Index, Script in Scripts
		AssertEqual("script" . Index, Script, "the page gets them in the order they were asked")
	TestTimerTurn()
	Count := Page.Scripts.Length
	; Running a script runs the queue of messages: more can be asked there.
	Browser.Hooks["script"] := () => (_CLW_Eval("third"), TestTimerTurn())
	_CLW_Eval("first"), _CLW_Eval("second")
	TestTimerTurn()
	AssertEqual("first second third", Page.Scripts[Count + 1] . " " . Page.Scripts[Count + 2] . " " . Page.Scripts[Count + 3])
}
_UVB_Test("scripts reach the page in the order they were asked", _UVB_Ordered)

_UVB_OwnedScripts(State, Browser) {
	global _CLW_Queue, _CLW_WindowEpoch, _CLW_RequestEpoch, _UpdaterChannelEpoch, UPDATER_REQUEST_ORIGIN_MANUAL
	Page := _UVW_Open(Browser)
	Page.Scripts.Length := 0
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	Context := {WindowEpoch: _CLW_WindowEpoch, RequestEpoch: _CLW_RequestEpoch, Request: Request}
	AssertTrue(_CLW_Eval("mine", Context))
	TestTimerTurn()
	AssertEqual("mine", Page.Scripts[1])
	for Field in ["WindowEpoch", "RequestEpoch"] {
		Other := Context.Clone()
		Other.%Field% -= 1
		AssertEqual(false, _CLW_Eval("other", Other), Field . ": a former fetch paints nothing")
		Work := {Js: "other", WindowEpoch: Other.WindowEpoch, RequestEpoch: Other.RequestEpoch, Request: Request}
		_CLW_RunScript(Work)
	}
	TestTimersHeld(() => (AssertTrue(_CLW_Eval("waiting", Context)), _CLW_BeginFetchRequest("dev", Request)))
	TestTimerTurn()
	AssertEqual(1, Page.Scripts.Length, "nor does its script that was waiting")
	Context.RequestEpoch := _CLW_RequestEpoch
	Log := UpdaterLog_Of(() => (AssertTrue(_CLW_Eval("waiting", Context)), _UpdaterChannelEpoch += 1, TestTimerTurn()))
	AssertContains(Log, "discarded", "a channel change drops the script and says so")
	Log := UpdaterLog_Of(() => AssertEqual(false, _CLW_Eval("waiting", Context)))
	AssertContains(Log, "discarded")
	AssertEqual(1, Page.Scripts.Length)
	AssertEqual(0, A_IsCritical)
}
_UVB_Test("a script answers its own fetch only", _UVB_OwnedScripts)
