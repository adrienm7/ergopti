; tests/unit/layouts/test_layout_manager_closing_behaviour.ahk

; ==============================================================================
; MODULE: Layout Manager Closing and Bridge Tests (Windows)
; DESCRIPTION:
; The release order of a closed layout manager window, the retry of a refused
; close, and what passes between the window and its page. The windows and
; browsers here are recorders (test_layout_manager_opening_behaviour.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Closing a window =======
; ===================================
; ===================================

_LMI_StartupOwner() {
	_LMI_WithHost(_LMI_StartupOwnerCase)
}
_LMI_StartupOwnerCase() {
	global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_ResetDone, _LayMgrWeb_SubscriptionOwner
	Window := {}, Controller := {}, View := {}
	_LayMgrWeb_Gui := Window
	Current := _LayMgrWeb_StartupCurrent
	AssertTrue(Current(40, Window))
	AssertFalse(Current(40, Window, Controller), "no controller is published yet")
	AssertFalse(Current(40, Window, 0, View), "no view is published yet")
	_LayMgrWeb_Controller := Controller, _LayMgrWeb_WebView := View
	AssertTrue(Current(40, Window, Controller, View))
	AssertFalse(Current(39, Window, Controller, View))
	AssertFalse(Current(40, {}, Controller, View))
	AssertFalse(Current(40, Window, {}, View))
	AssertFalse(Current(40, Window, Controller, {}))
	AssertEqual(0, _LayMgrWeb_BeginSubscriptions(39, Window, Controller, View), "a stale opening subscribes nothing")
	AssertEqual(0, _LayMgrWeb_SubscriptionOwner)
	Host := _LayMgrWeb_BeginSubscriptions(40, Window, Controller, View)
	AssertTrue(_LayMgrWeb_SubscriptionOwner == Host)
	AssertTrue(Host.epoch == 40 && Host.gui == Window && Host.controller == Controller && Host.view == View)
	AssertFalse(Host.in_flight || Host.retired || Host.closing || Host.closed)
	AssertEqual(0, _LayMgrWeb_BeginSubscriptions(40, Window, Controller, View), "one owner at a time")
	AssertTrue(_LayMgrWeb_SubscriptionOwner == Host)
	_LayMgrWeb_ResetDone := true
	AssertFalse(Current(40, Window, Controller, View), "a closed window is no longer opening")
}
Test("layout manager window: an opening step belongs to its exact session, window, controller and view", _LMI_StartupOwner)

_LMI_Subscribing() {
	_LMI_WithHost(_LMI_SubscribingCase)
}
_LMI_SubscribingCase() {
	global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_SubscriptionOwner
	global _LayMgrWeb_MsgSub, _LayMgrWeb_NavSub, _LayMgrWeb_SessionEpoch, _LayMgrWeb_ResetDone, _LayMgrWeb_RetiredHosts
	Log := [], Calls := [], During := 0, Host := 0
	View := {}
	Subscribe(Kind, Self, Handler) {
		Calls.Push(Kind . " " . Handler . " " . Host.in_flight)
		if HasMethod(During, "Call")
			During.Call()
		return _LMI_Subscription(Log, Kind)
	}
	View.DefineProp("WebMessageReceived", {Call: Subscribe.Bind("message")})
	View.DefineProp("NavigationCompleted", {Call: Subscribe.Bind("navigation")})
	Begin() {
		_LayMgrWeb_ResetDone := false, _LayMgrWeb_SubscriptionOwner := 0
		_LayMgrWeb_Gui := _LMI_Part(Log, "window", ["Hide", "Destroy"])
		_LayMgrWeb_Controller := _LMI_Part(Log, "controller", ["Close"]), _LayMgrWeb_WebView := View
		Host := _LayMgrWeb_BeginSubscriptions(_LayMgrWeb_SessionEpoch, _LayMgrWeb_Gui, _LayMgrWeb_Controller, View)
		Log.Length := 0, Calls.Length := 0
	}
	Begin()
	AssertTrue(_LayMgrWeb_Subscribe(Host, "message", "m"))
	AssertFalse(Host.in_flight)
	AssertTrue(_LayMgrWeb_MsgSub == Host.message && Host.message.Kind == "message")
	AssertFalse(IsSet(_LayMgrWeb_NavSub))
	AssertTrue(_LayMgrWeb_Subscribe(Host, "navigation", "n"))
	AssertTrue(_LayMgrWeb_NavSub == Host.navigation && Host.navigation.Kind == "navigation")
	AssertEqual("message m 1|navigation n 1", _LCC_Join(Calls), "the host is held while the browser subscribes")
	AssertEqual(0, Log.Length)
	; A host that is no longer the opening one subscribes nothing.
	Host.retired := true
	AssertFalse(_LayMgrWeb_Subscribe(Host, "message", "m"))
	Host.retired := false, _LayMgrWeb_SubscriptionOwner := {}
	AssertFalse(_LayMgrWeb_Subscribe(Host, "message", "m"))
	_LayMgrWeb_SubscriptionOwner := Host, _LayMgrWeb_SessionEpoch += 1
	AssertFalse(_LayMgrWeb_Subscribe(Host, "message", "m"))
	AssertEqual(2, Calls.Length)
	; Closed while the browser subscribes: the controller waits for the handle to return.
	_LayMgrWeb_MsgSub := unset, _LayMgrWeb_NavSub := unset
	Begin()
	During := () => (_LayMgrWeb_Close(), Log.Push("subscribed"))
	AssertFalse(_LayMgrWeb_Subscribe(Host, "message", "m"))
	AssertEqual("window Hide|subscribed|release message|controller Close|window Destroy", _LCC_Join(Log))
	AssertFalse(IsSet(_LayMgrWeb_MsgSub))
	AssertEqual(0, _LayMgrWeb_RetiredHosts.Length)
	; A failure after a successor opened retires the old host alone.
	Begin()
	Successor := {}, Old := Host
	Replace() {
		_LayMgrWeb_Close()
		_LayMgrWeb_ResetDone := false, _LayMgrWeb_Gui := Successor
		throw Error("late")
	}
	During := Replace
	Epoch := _LayMgrWeb_SessionEpoch
	AssertFalse(_LayMgrWeb_Subscribe(Old, "message", "m"))
	AssertTrue(_LayMgrWeb_Gui == Successor, "the successor keeps its window")
	AssertEqual(Epoch + 1, _LayMgrWeb_SessionEpoch, "one close, the user's")
	AssertEqual("window Hide|controller Close|window Destroy", _LCC_Join(Log))
}
Test("layout manager window: a subscription returning after the close is dropped before its controller", _LMI_Subscribing)

_LMI_Closing() {
	_LMI_WithHost(_LMI_ClosingCase)
}
_LMI_ClosingCase() {
	global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_MsgSub, _LayMgrWeb_NavSub
	global _LayMgrWeb_SessionEpoch, _LayMgrWeb_ResetDone, _LayMgrWeb_PresentationDeps, _LayMgrWeb_SubscriptionOwner
	Log := []
	Window := _LMI_Part(Log, "window", ["Hide", "Destroy"])
	_LayMgrWeb_Gui := Window, _LayMgrWeb_Controller := _LMI_Part(Log, "controller", ["Close"]), _LayMgrWeb_WebView := {}
	_LayMgrWeb_MsgSub := _LMI_Subscription(Log, "message"), _LayMgrWeb_NavSub := _LMI_Subscription(Log, "navigation")
	_LayMgrWeb_PresentationDeps := Map()
	; The close of another window, or of a host that is not the opening one, is not this one's.
	Other := Gui()
	try _LayMgrWeb_Close(Other)
	finally Other.Destroy()
	_LayMgrWeb_Reset({epoch: 40, gui: Window, controller: _LayMgrWeb_Controller, view: _LayMgrWeb_WebView})
	Stale := {epoch: 39, gui: Window, controller: _LayMgrWeb_Controller, view: _LayMgrWeb_WebView}
	_LayMgrWeb_SubscriptionOwner := Stale
	_LayMgrWeb_Reset(Stale)
	_LayMgrWeb_SubscriptionOwner := 0, Stale := 0
	AssertEqual(0, Log.Length)
	AssertEqual(40, _LayMgrWeb_SessionEpoch)
	AssertTrue(_LayMgrWeb_Gui == Window)
	_LayMgrWeb_Close()
	AssertEqual("window Hide|release message|release navigation|controller Close|window Destroy", _LCC_Join(Log),
		"the browser's handles go before the browser, and the browser before its window")
	AssertEqual(41, _LayMgrWeb_SessionEpoch, "what the closed page still sends is of another session")
	AssertTrue(_LayMgrWeb_ResetDone)
	AssertTrue(_LayMgrWeb_Gui == 0 && _LayMgrWeb_PresentationDeps == 0)
	AssertFalse(IsSet(_LayMgrWeb_Controller) || IsSet(_LayMgrWeb_WebView) || IsSet(_LayMgrWeb_MsgSub) || IsSet(_LayMgrWeb_NavSub))
	_LayMgrWeb_Close()
	AssertEqual(5, Log.Length, "a second close finds nothing")
	AssertEqual(41, _LayMgrWeb_SessionEpoch)
}
Test("layout manager window: a close releases its own browser once, handles first", _LMI_Closing)

_LMI_Retirement() {
	_LMI_WithHost(_LMI_RetirementCase)
}
_LMI_RetirementCase() {
	global _LayMgrWeb_RetiredHosts
	Log := [], Refused := "a Close"
	Refuse := (Call) => Call == Refused
	A := _LMI_Host(Log, "a", Refuse), B := _LMI_Host(Log, "b")
	_LayMgrWeb_QueueRetiredHost(A), _LayMgrWeb_QueueRetiredHost(B), _LayMgrWeb_QueueRetiredHost(A)
	AssertEqual(2, _LayMgrWeb_RetiredHosts.Length, "a host waits once")
	A.in_flight := true, B.closing := true
	_LayMgrWeb_RetryRetiredHosts()
	AssertEqual(0, Log.Length, "neither a subscribing host nor one being closed is touched")
	A.in_flight := false, B.closing := false
	Text := _LMI_Logged(_LayMgrWeb_RetryRetiredHosts)
	AssertEqual("release a message|release a navigation|a Close|release b message|release b navigation|b Close|b window Destroy",
		_LCC_Join(Log), "one refused close keeps its window and holds up no other host")
	AssertContains(Text, "retirement remains pending (error_type=Error)")
	AssertEqual(1, _LayMgrWeb_RetiredHosts.Length)
	AssertTrue(_LayMgrWeb_RetiredHosts[1] == A)
	AssertFalse(A.closing || A.closed)
	; Closed at the second try, but its window refuses: the third does not close it again.
	Log.Length := 0, Refused := "a window Destroy"
	_LayMgrWeb_RetryRetiredHosts()
	AssertTrue(A.closed && _LayMgrWeb_RetiredHosts.Length == 1)
	Refused := ""
	_LayMgrWeb_RetryRetiredHosts()
	AssertEqual("a Close|a window Destroy|a window Destroy", _LCC_Join(Log))
	AssertEqual(0, _LayMgrWeb_RetiredHosts.Length)
	AssertTrue(A.gui == 0 && A.controller == 0 && A.view == 0, "nothing keeps the closed browser alive")
	; Closing pumps messages: a retry arriving meanwhile leaves the host to the first one.
	Log.Length := 0
	Reentrant := _LMI_Host(Log, "c", (Call) => (Call == "c Close" ? _LayMgrWeb_RetryRetiredHosts() : 0, false))
	_LayMgrWeb_QueueRetiredHost(Reentrant)
	_LayMgrWeb_RetryRetiredHosts()
	AssertEqual("release c message|release c navigation|c Close|c window Destroy", _LCC_Join(Log))
}
Test("layout manager window: a refused close is retried on its own host until it settles", _LMI_Retirement)





; =================================
; =================================
; ======= 2/ To and from it =======
; =================================
; =================================

; A payload whose reading closes or replaces the page, as a slow state can.
class _LMI_ClosingPayload extends Map {
	__Enum(Count) {
		this.During.Call()
		return super.__Enum(Count)
	}
}

_LMI_Pushes() {
	_LMI_WithHost(_LMI_PushesCase)
}
_LMI_PushesCase() {
	global _LayMgrWeb_WebView, _LayMgrWeb_SessionEpoch
	AssertFalse(_LayMgrWeb_Push("updateState", Map()), "no page is open")
	View := _LMI_View(), Next := _LMI_View()
	_LayMgrWeb_WebView := View
	AssertTrue(_LayMgrWeb_Push("updateState", Map("a", "b")))
	AssertEqual('if(window.updateState)window.updateState({"a":"b"})', View.Scripts[1])
	AssertFalse(_LayMgrWeb_Push("updateState", Map(), 39))
	Deps := Map("push", _LayMgrWeb_Push, "session_epoch", 40)
	AssertTrue(_LayMgrWeb_PushPayload(Deps, "initData", 1))
	AssertEqual("if(window.initData)window.initData(1)", View.Scripts[2])
	SwapView() {
		_LayMgrWeb_WebView := Next
	}
	CloseView() {
		_LayMgrWeb_WebView := unset
	}
	for During in [_LMI_NextSession, SwapView, CloseView] {
		_LayMgrWeb_WebView := View
		Payload := _LMI_ClosingPayload("a", 1)
		Payload.During := During
		AssertFalse(_LayMgrWeb_Push("updateState", Payload), "the page changed while its state was written")
	}
	AssertEqual(2, View.Scripts.Length)
	AssertEqual(0, Next.Scripts.Length)
}
Test("layout manager window: a page receives its own script, and nothing once it was replaced", _LMI_Pushes)

_LMI_Messages() {
	_LMI_WithHost(_LMI_MessagesCase)
}
_LMI_MessagesCase() {
	global _LayMgrWeb_Gui
	Log := [], Reads := 0
	Window := _LMI_Part(Log, "window", ["Hide", "Destroy"])
	_LayMgrWeb_Gui := Window
	Args(Text) {
		Message := {}
		Message.DefineProp("TryGetWebMessageAsString", {Call: (Self) => (Reads += 1, Text is Error ? _LWB_Raise(Text.Message) : Text)})
		return Message
	}
	Critical("On")
	try {
		_LayMgrWeb_OnWebMessage(39, 0, Args('{"action":"close"}'))
		AssertEqual(0, Reads, "a closed page's message is not even read")
		AssertContains(_LMI_Logged(() => _LayMgrWeb_OnWebMessage(40, 0, Args(Error("not a string")))),
			"Unreadable layout manager message: not a string")
		AssertContains(_LMI_Logged(() => _LayMgrWeb_OnWebMessage(40, 0, Args("{close"))), "that is not JSON")
		TestTimerTurn()
		AssertTrue(_LayMgrWeb_Gui == Window, "none of them reached the host")
		_LayMgrWeb_OnWebMessage(40, 0, Args('{"action":"close"}'))
		AssertEqual(0, Log.Length, "the browser's callback returns before the action runs")
		TestTimerTurn()
		AssertEqual("window Hide|window Destroy", _LCC_Join(Log))
	} finally Critical("Off")
}
Test("layout manager window: a page message is read once, then handled out of the browser's callback", _LMI_Messages)

; The production collaborators over a scratch configuration folder; the catalogue
; refresh stops at its first step, before any request.
_LMI_LoadedPage() {
	_LMI_WithPage(_LMI_LoadedPageCase)
}
_LMI_LoadedPageCase(Dir, Log, Deps) {
	global _LayMgrWeb_WebView, _LayMgrWeb_ReadyEpoch, _LayoutCatalogueRegistryChangesFn, _ConfigDir
	AssertTrue(Updater_IsLocalSource(), "the suite runs from its sources, so no refresh reaches the network here")
	SavedChanges := _LayoutCatalogueRegistryChangesFn, SavedDir := _ConfigDir
	Refreshes := 0
	View := _LMI_View()
	try {
		_LayoutCatalogueRegistryChangesFn := (*) => Refreshes += 1
		_ConfigDir := Dir
		LocalDir := LayoutRegistry_LocalDir(Dir)
		DirCreate(LocalDir)
		LayoutCatalogue_WriteInstalled(LocalDir, Map("mine", Map("id", "mine", "name", "Mine", "version", "1.0.0",
			"sha256", _LSB_Repeat("a", 64))))
		_LayMgrWeb_WebView := View
		_LayMgrWeb_OnNavigationCompleted(39, 0, 0)
		TestTimerTurn()
		AssertEqual(0, View.Scripts.Length)
		_LayMgrWeb_OnNavigationCompleted(40, 0, 0)
		TestTimerTurn()
		AssertEqual(1, View.Scripts.Length)
		Prefix := "if(window.initData)window.initData("
		AssertEqual(Prefix, SubStr(View.Scripts[1], 1, StrLen(Prefix)))
		Init := JsonParse(SubStr(View.Scripts[1], StrLen(Prefix) + 1, -1))
		AssertTrue(Init["state"]["installed"].Has("mine"), "the installed layouts are the configuration folder's")
		AssertEqual(1, Refreshes, "a loaded page refreshes its catalogue")
		AssertEqual(40, _LayMgrWeb_ReadyEpoch)
	} finally _LayoutCatalogueRegistryChangesFn := SavedChanges, _ConfigDir := SavedDir
}
Test("layout manager window: a loaded page receives the configuration folder's layouts, then the catalogue", _LMI_LoadedPage)

_LMI_ReadyClaim() {
	_LMI_WithPage(_LMI_ReadyClaimCase)
}
_LMI_ReadyClaimCase(Dir, Log, Deps) {
	global _LayMgrWeb_ReadyEpoch, _LayMgrWeb_SessionEpoch
	Deps["push"] := (*) => (_LMI_ClaimReady(777), _LWB_Raise("gone"))
	AssertEqual("gone", _LWB_Raised(() => _LayMgrWeb_SessionCall(40, LayoutManager_HandleMessage,
		Map("action", "ready"), Deps)).Message)
	AssertEqual(777, _LayMgrWeb_ReadyEpoch, "a late failure frees its own claim only")
	_LMI_ClaimReady(40)
	Deps["refresh"] := (*) => _LWB_Raise("offline")
	AssertEqual("offline", _LWB_Raised(() => _LayMgrWeb_SessionCall(40, LayoutManager_HandleMessage,
		Map("action", "refresh"), Deps)).Message)
	AssertEqual(40, _LayMgrWeb_ReadyEpoch, "another action's failure does not initialise the page again")
}
_LMI_ClaimReady(Epoch) {
	global _LayMgrWeb_ReadyEpoch
	_LayMgrWeb_ReadyEpoch := Epoch
}
Test("layout manager window: only a page's own failed ready lets it be initialised again", _LMI_ReadyClaim)

_LMI_Resize() {
	_LMI_WithHost(_LMI_ResizeCase)
}
_LMI_ResizeCase() {
	global _LayMgrWeb_Controller
	Log := []
	_LayMgrWeb_Controller := _LMI_Part(Log, "page", ["Fill"])
	_LayMgrWeb_Controller.ParentWindow := 0
	_LayMgrWeb_OnResize(0, -1, 0, 0)
	AssertEqual(0, Log.Length, "a minimized window has no size to follow")
	for State in [0, 1]
		_LayMgrWeb_OnResize(0, State, 800, 600)
	AssertEqual("page Fill|page Fill", _LCC_Join(Log), "restored and maximized ones do")
}
Test("layout manager window: the page follows every size but the minimized one", _LMI_Resize)

_LMI_Question() {
	_LMI_WithHost(_LMI_QuestionCase)
}
_LMI_QuestionCase() {
	global _LayMgrWeb_Gui
	Asked := [], Answer := "Yes"
	TestMsgBoxResponder((Text, Title, Options) => (Asked.Push(Text, Title, Options), Answer))
	try {
		AssertTrue(_LayMgrWeb_Confirm("Remove?"))
		AssertEqual("Remove?|" . WindowTitle(t("layout_manager.window_title")) . "|YesNo Icon! Default2", _LCC_Join(Asked),
			"« No » is the default answer")
		_LayMgrWeb_Gui := {Hwnd: 1234}
		for Other in ["No", ""] {
			Answer := Other
			AssertFalse(_LayMgrWeb_Confirm("Remove?"))
		}
		AssertEqual("YesNo Icon! Default2 Owner1234", Asked[6], "the question stays over the window that asked")
	} finally TestMsgBoxResponder("")
}
Test("layout manager window: the removal question defaults to No and belongs to the window", _LMI_Question)
