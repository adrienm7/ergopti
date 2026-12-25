; tests/unit/ai/ui_mutation/test_editor_host.ahk

; ==============================================================================
; MODULE: Prompt Editor Custody Mutation Tests
; DESCRIPTION:
; Currency predicates, subscription custody, retirement, close and reset of the
; prompt editor host, called directly.
; ==============================================================================

#Requires AutoHotkey v2.0

_EdM_Host(Window, Controller := 0, View := 0) => {gui: Window, controller: Controller, view: View,
	message: 0, navigation: 0, in_flight: false, retired: false, closing: false, closed: false}

_EdM_Currency(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone
	Window := {Hwnd: 1}
	_PromptEdWeb_Gui := Window
	AssertEqual(1, _PromptEdWeb_StartupCurrent(Window))
	AssertEqual(0, _PromptEdWeb_StartupCurrent({Hwnd: 2}), "another window is not current")
	_PromptEdWeb_ResetDone := true
	AssertEqual(0, _PromptEdWeb_StartupCurrent(Window), "a reset host is not current")

	Context := _PromptEdWeb_BeginContext(0)
	_PromptEdWeb_Gui := 0, _PromptEdWeb_ResetDone := false
	AssertEqual(1, _PromptEdWeb_OpeningCurrent(Context))
	AssertEqual(0, _PromptEdWeb_OpeningCurrent({EditId: "x", Epoch: Context.Epoch}))
	AssertEqual(0, _PromptEdWeb_OpeningCurrent({EditId: "", Epoch: Context.Epoch + 1}))
	_PromptEdWeb_Gui := Window
	AssertEqual(0, _PromptEdWeb_OpeningCurrent(Context), "a published host ends the unpublished phase")
	_PromptEdWeb_Gui := 0, _PromptEdWeb_ResetDone := true
	AssertEqual(0, _PromptEdWeb_OpeningCurrent(Context))
}
Test("prompt editor mutation: startup currency needs the exact live window and context",
	_EdM_Case.Bind(_EdM_Currency))

_EdM_Refusal(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone, _PromptEdWeb_EpochSerial
	global _PromptEdWeb_ContextEpoch, _PromptEdWeb_OpeningSource
	Bound := true
	_EdM_Stub(_LLM_Menu_ProfileSourceBound, (Source) => Bound && Source == "mine")
	Context := {EditId: "", Epoch: 4}
	_Settle() {
		global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone, _PromptEdWeb_EpochSerial
		global _PromptEdWeb_ContextEpoch, _PromptEdWeb_OpeningSource
		_PromptEdWeb_EpochSerial := 4, _PromptEdWeb_ContextEpoch := 0
		_PromptEdWeb_OpeningSource := 0, _PromptEdWeb_ResetDone := true, _PromptEdWeb_Gui := 0
	}
	_Settle()
	AssertEqual(1, _PromptEdWeb_RefusalCurrent(Context, "mine"))
	_PromptEdWeb_EpochSerial := 5
	AssertEqual(0, _PromptEdWeb_RefusalCurrent(Context, "mine"), "a newer context owns the answer")
	_Settle(), _PromptEdWeb_ContextEpoch := 4
	AssertEqual(0, _PromptEdWeb_RefusalCurrent(Context, "mine"))
	_Settle(), _PromptEdWeb_OpeningSource := Map()
	AssertEqual(0, _PromptEdWeb_RefusalCurrent(Context, "mine"))
	_Settle(), _PromptEdWeb_ResetDone := false
	AssertEqual(0, _PromptEdWeb_RefusalCurrent(Context, "mine"))
	_Settle(), _PromptEdWeb_Gui := {Hwnd: 3}
	AssertEqual(0, _PromptEdWeb_RefusalCurrent(Context, "mine"))
	_Settle(), Bound := false
	AssertEqual(0, _PromptEdWeb_RefusalCurrent(Context, "mine"), "a changed configuration is not answered")
}
Test("prompt editor mutation: a refusal answers only the exact settled failed opening",
	_EdM_Case.Bind(_EdM_Refusal))

_EdM_BeginSubscriptionsCase(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_SubscriptionOwner
	Window := {Hwnd: 1}
	AssertEqual(0, _PromptEdWeb_BeginSubscriptions(Window, "c", "v"), "a foreign window gets no custody")
	AssertEqual(0, _PromptEdWeb_SubscriptionOwner)
	_PromptEdWeb_Gui := Window
	Host := _PromptEdWeb_BeginSubscriptions(Window, "c", "v")
	AssertTrue(Host == _PromptEdWeb_SubscriptionOwner)
	AssertTrue(Host.gui == Window)
	AssertEqual("c", Host.controller)
	AssertEqual("v", Host.view)
	for Name in ["message", "navigation", "in_flight", "retired", "closing", "closed"]
		AssertEqual(0, Host.%Name%, Name . " starts clear")
	AssertEqual(0, _PromptEdWeb_BeginSubscriptions(Window, "c2", "v2"), "one custody at a time")
	AssertTrue(Host == _PromptEdWeb_SubscriptionOwner)
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor mutation: subscription custody is taken once, by the current window",
	_EdM_Case.Bind(_EdM_BeginSubscriptionsCase))

_EdM_SubscribeFixture(State) {
	global _PromptEdWeb_Gui
	Window := _EdM_Window()
	_PromptEdWeb_Gui := Window
	Controller := _EdM_Controller()
	return _PromptEdWeb_BeginSubscriptions(Window, Controller, Controller.View)
}

_EdM_SubscribeKinds(State) {
	Host := _EdM_SubscribeFixture(State)
	Seen := []
	State.At["message"] := () => Seen.Push(Host.in_flight)
	AssertEqual(1, _PromptEdWeb_Subscribe(Host, "message", "handler-a"))
	AssertEqual("handler-a", Host.view.Handlers["message"])
	AssertEqual("message", Host.message.Name)
	AssertEqual(0, Host.navigation)
	AssertEqual(1, Seen[1], "the host is in flight during the SDK call")
	AssertEqual(0, Host.in_flight)
	AssertEqual(1, _PromptEdWeb_Subscribe(Host, "navigation", "handler-b"))
	AssertEqual("handler-b", Host.view.Handlers["navigation"])
	AssertEqual("navigation", Host.navigation.Name)
}
Test("prompt editor mutation: each subscription kind reaches its own event and slot",
	_EdM_Case.Bind(_EdM_SubscribeKinds))

_EdM_SubscribeRefused(Spoil, State) {
	Host := _EdM_SubscribeFixture(State)
	State.Steps := []
	Spoil.Call(Host)
	AssertEqual(0, _PromptEdWeb_Subscribe(Host, "message", "handler"))
	AssertEqual("", _EdM_Join(State.Steps), "the SDK is not called")
	AssertEqual(0, Host.in_flight)
}
_EdM_SpoilRetired(Host) {
	Host.retired := true
}
_EdM_SpoilOwner(Host) {
	global _PromptEdWeb_SubscriptionOwner
	_PromptEdWeb_SubscriptionOwner := 0
}
_EdM_SpoilWindow(Host) {
	global _PromptEdWeb_ResetDone
	_PromptEdWeb_ResetDone := true
}
for _EdM_Name, _EdM_Spoil in Map("a retired host", _EdM_SpoilRetired, "a foreign host", _EdM_SpoilOwner,
		"a reset window", _EdM_SpoilWindow)
	Test("prompt editor mutation: " . _EdM_Name . " cannot subscribe",
		_EdM_Case.Bind(_EdM_SubscribeRefused.Bind(_EdM_Spoil)))

_EdM_SubscribeLost(Spoil, State) {
	global _PromptEdWeb_RetiredHosts
	Host := _EdM_SubscribeFixture(State)
	State.At["message"] := () => Spoil.Call(Host)
	AssertEqual(0, _PromptEdWeb_Subscribe(Host, "message", "handler"), "currency lost during the call")
}
for _EdM_Name, _EdM_Spoil in Map("retirement", _EdM_SpoilRetired, "a custody change", _EdM_SpoilOwner,
		"a reset", _EdM_SpoilWindow)
	Test("prompt editor mutation: " . _EdM_Name . " during a subscription call refuses its result",
		_EdM_Case.Bind(_EdM_SubscribeLost.Bind(_EdM_Spoil)))

_EdM_SubscribeFailedStale(State) {
	Host := _EdM_SubscribeFixture(State)
	State.At["message"] := () => _EdM_SpoilWindow(Host)
	State.ThrowAt["message"] := true
	AssertEqual(0, _PromptEdWeb_Subscribe(Host, "message", "handler"), "a stale failure is consumed")
	Errors := _EdM_LogsOf("error")
	AssertEqual(1, Errors.Length)
	AssertEqual("Browser subscription failed (error_type={1}).", Errors[1].Text)
	AssertEqual("Error", Errors[1].Args[1])
	AssertEqual(0, Host.message)
}
Test("prompt editor mutation: a failure of a stale subscription is logged, not thrown",
	_EdM_Case.Bind(_EdM_SubscribeFailedStale))

_EdM_RetiredInFlight(State) {
	global _PromptEdWeb_RetiredHosts
	Host := _EdM_SubscribeFixture(State)
	Window := Host.gui, Controller := Host.controller
	Before := []
	_Retire() {
		_PromptEdWeb_Reset()
		Before.Push(Controller.Closes, _PromptEdWeb_RetiredHosts.Length)
	}
	State.At["message"] := _Retire
	State.ThrowAt["message"] := true
	AssertEqual(0, _PromptEdWeb_Subscribe(Host, "message", "handler"), "a retired failure is not thrown")
	AssertEqual(0, Before[1], "the browser stays open while its subscription call is pending")
	AssertEqual(1, Before[2])
	AssertEqual(1, Controller.Closes, "the returning call settles the retirement")
	AssertEqual(1, Window.Destroys)
	AssertEqual(0, _PromptEdWeb_RetiredHosts.Length)
}
Test("prompt editor mutation: a host retired mid-call is closed when the call returns",
	_EdM_Case.Bind(_EdM_RetiredInFlight))

_EdM_RetireHost(State) {
	global _PromptEdWeb_RetiredHosts
	_PromptEdWeb_RetireSubscriptionHost({gui: 0, retired: false})
	AssertEqual(0, _PromptEdWeb_RetiredHosts.Length, "a destroyed host is not queued again")
	Host := _EdM_Host(_EdM_Window(), _EdM_Controller())
	Host.in_flight := true
	_PromptEdWeb_RetireSubscriptionHost(Host)
	_PromptEdWeb_RetireSubscriptionHost(Host)
	AssertEqual(1, Host.retired)
	AssertEqual(1, _PromptEdWeb_RetiredHosts.Length, "queued once")
	AssertEqual(2, Host.gui.Hides)
	AssertEqual(0, Host.controller.Closes, "an in-flight host is left alone")
	Other := _EdM_Host(_EdM_Window(), _EdM_Controller())
	Other.in_flight := true
	_PromptEdWeb_RetireSubscriptionHost(Other)
	AssertEqual(2, _PromptEdWeb_RetiredHosts.Length)
}
Test("prompt editor mutation: retirement hides and queues a live host once",
	_EdM_Case.Bind(_EdM_RetireHost))

_EdM_RetrySettles(State) {
	global _PromptEdWeb_RetiredHosts
	Window := _EdM_Window(), Controller := _EdM_Controller()
	Host := _EdM_Host(Window, Controller, "view")
	Host.message := _EdM_Subscription("message"), Host.navigation := _EdM_Subscription("navigation")
	Waiting := _EdM_Host(_EdM_Window(), _EdM_Controller()), Waiting.in_flight := true
	Busy := _EdM_Host(_EdM_Window(), _EdM_Controller()), Busy.closing := true
	_PromptEdWeb_RetiredHosts := [Waiting, Host, Busy]
	State.Steps := []
	_PromptEdWeb_RetryRetiredHosts()
	AssertEqual("release-message release-navigation close destroy", _EdM_Join(State.Steps),
		"subscriptions are released before the browser closes")
	AssertEqual(1, Controller.Closes)
	AssertEqual(1, Window.Destroys)
	AssertEqual(0, Host.gui)
	AssertEqual(0, Host.controller)
	AssertEqual(0, Host.view)
	AssertEqual(1, Host.closed)
	AssertEqual(0, Host.closing)
	AssertEqual(2, _PromptEdWeb_RetiredHosts.Length, "only the settled host leaves the queue")
	AssertTrue(_PromptEdWeb_RetiredHosts[1] == Waiting)
	AssertTrue(_PromptEdWeb_RetiredHosts[2] == Busy)
	AssertEqual(0, Waiting.controller.Closes)
	AssertEqual(0, Busy.controller.Closes)
	AssertEqual(1, Busy.closing, "a skipped host keeps its owner's flag")
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor mutation: retry settles idle hosts and skips pending ones",
	_EdM_Case.Bind(_EdM_RetrySettles))

_EdM_RetryRefused(Step, State) {
	global _PromptEdWeb_RetiredHosts
	Window := _EdM_Window(), Controller := _EdM_Controller()
	Host := _EdM_Host(Window, Controller)
	_PromptEdWeb_RetiredHosts := [Host]
	State.ThrowAt[Step] := true
	_PromptEdWeb_RetryRetiredHosts()
	AssertEqual(1, _PromptEdWeb_RetiredHosts.Length, "a refused retirement stays queued")
	AssertEqual(0, Host.closing, "it can be retried")
	AssertTrue(Host.gui == Window)
	AssertEqual(Step == "destroy" ? 1 : 0, Host.closed)
	Warn := _EdM_LogsOf("warn")
	AssertEqual(1, Warn.Length)
	AssertEqual("Browser retirement remains pending (error_type={1}).", Warn[1].Text)
	AssertEqual("Error", Warn[1].Args[1])
	State.ThrowAt.Delete(Step)
	_PromptEdWeb_RetryRetiredHosts()
	AssertEqual(Step == "destroy" ? 1 : 2, Controller.Closes, "a closed browser is not closed twice")
	AssertEqual(0, _PromptEdWeb_RetiredHosts.Length)
}
for _EdM_Step_ in ["close", "destroy"]
	Test("prompt editor mutation: a refused " . _EdM_Step_ . " keeps the host for a retry",
		_EdM_Case.Bind(_EdM_RetryRefused.Bind(_EdM_Step_)))

; --- Reset and close ---

_EdM_Installed(State, WithHost) {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_SubscriptionOwner
	global _PromptEdWeb_EditId, _PromptEdWeb_ContextEpoch, _PromptEdWeb_OpeningSource
	Window := _EdM_Window(), Controller := _EdM_Controller()
	_PromptEdWeb_Gui := Window, _PromptEdWeb_Controller := Controller, _PromptEdWeb_WebView := "view"
	_PromptEdWeb_MsgSub := _EdM_Subscription("message"), _PromptEdWeb_NavSub := _EdM_Subscription("navigation")
	_PromptEdWeb_EditId := "p1", _PromptEdWeb_ContextEpoch := 3, _PromptEdWeb_OpeningSource := Map()
	Host := 0
	if WithHost {
		Host := _EdM_Host(Window, Controller, "view")
		_PromptEdWeb_SubscriptionOwner := Host
	}
	State.Steps := []
	return {Window: Window, Controller: Controller, Host: Host}
}

_EdM_AssertDetached() {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_SubscriptionOwner
	global _PromptEdWeb_EditId, _PromptEdWeb_ContextEpoch, _PromptEdWeb_OpeningSource, _PromptEdWeb_ResetDone
	AssertEqual(1, _PromptEdWeb_ResetDone)
	AssertEqual(0, _PromptEdWeb_Gui)
	AssertEqual("", _PromptEdWeb_EditId)
	AssertEqual(0, _PromptEdWeb_ContextEpoch)
	AssertEqual(0, _PromptEdWeb_OpeningSource)
	AssertEqual(0, _PromptEdWeb_SubscriptionOwner)
	AssertFalse(IsSet(_PromptEdWeb_Controller))
	AssertFalse(IsSet(_PromptEdWeb_WebView))
	AssertFalse(IsSet(_PromptEdWeb_MsgSub))
	AssertFalse(IsSet(_PromptEdWeb_NavSub))
}

_EdM_ResetWithoutHost(State) {
	Fixture := _EdM_Installed(State, false)
	AssertEqual(1, _PromptEdWeb_Reset())
	_EdM_AssertDetached()
	AssertEqual("release-message release-navigation close", _EdM_Join(State.Steps),
		"released before the close, and the window is the caller's to destroy")
	State.Steps := []
	AssertEqual(0, _PromptEdWeb_Reset(), "a second reset is a no-op")
	AssertEqual("", _EdM_Join(State.Steps))
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor mutation: reset detaches every global and closes once",
	_EdM_Case.Bind(_EdM_ResetWithoutHost))

_EdM_ResetWithHost(State) {
	global _PromptEdWeb_RetiredHosts
	Fixture := _EdM_Installed(State, true)
	AssertEqual(1, _PromptEdWeb_Reset(Fixture.Window))
	_EdM_AssertDetached()
	AssertEqual(1, Fixture.Host.retired)
	AssertEqual("release-message release-navigation hide close destroy", _EdM_Join(State.Steps),
		"a custody record retires the host exactly once")
	AssertEqual(0, _PromptEdWeb_RetiredHosts.Length)
}
Test("prompt editor mutation: reset hands a subscribed host to its retirement",
	_EdM_Case.Bind(_EdM_ResetWithHost))

_EdM_ResetForeign(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone
	Fixture := _EdM_Installed(State, true)
	AssertEqual(0, _PromptEdWeb_Reset({Hwnd: 99}), "another window's event resets nothing")
	AssertTrue(_PromptEdWeb_Gui == Fixture.Window)
	AssertEqual(0, _PromptEdWeb_ResetDone)
	AssertEqual(0, Fixture.Host.retired)
	AssertEqual("", _EdM_Join(State.Steps))
}
Test("prompt editor mutation: reset refuses a window that is not the current one",
	_EdM_Case.Bind(_EdM_ResetForeign))

_EdM_ResetCloseRefused(State) {
	Fixture := _EdM_Installed(State, false)
	State.ThrowAt["close"] := true
	AssertEqual(1, _PromptEdWeb_Reset(), "a refused close is absorbed")
	AssertEqual(1, Fixture.Controller.Closes)
}
Test("prompt editor mutation: reset survives a refused browser close",
	_EdM_Case.Bind(_EdM_ResetCloseRefused))

_EdM_CloseCurrent(UseEvent, State) {
	Fixture := _EdM_Installed(State, false)
	if UseEvent
		AssertEqual(1, _PromptEdWeb_OnClose(Fixture.Window, "extra"))
	else
		AssertEqual(1, _PromptEdWeb_Close())
	_EdM_AssertDetached()
	AssertEqual(1, Fixture.Controller.Closes)
	AssertEqual(1, Fixture.Window.Destroys, "without custody the close destroys the window")
}
for _EdM_Name, _EdM_Event in Map("close", false, "the native close event", true)
	Test("prompt editor mutation: " . _EdM_Name . " resets and destroys the window",
		_EdM_Case.Bind(_EdM_CloseCurrent.Bind(_EdM_Event)))

_EdM_CloseHosted(State) {
	Fixture := _EdM_Installed(State, true)
	AssertEqual(1, _PromptEdWeb_Close(Fixture.Window))
	AssertEqual(1, Fixture.Window.Destroys, "the retirement alone destroys a subscribed host")
}
Test("prompt editor mutation: closing a subscribed host destroys it once",
	_EdM_Case.Bind(_EdM_CloseHosted))

_EdM_CloseRefusals(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_ResetDone
	AssertEqual(0, _PromptEdWeb_Close(), "nothing open")
	Fixture := _EdM_Installed(State, false)
	Foreign := _EdM_Window()
	AssertEqual(0, _PromptEdWeb_Close(Foreign))
	AssertEqual(0, _PromptEdWeb_OnClose(Foreign))
	AssertTrue(_PromptEdWeb_Gui == Fixture.Window)
	AssertEqual(0, Foreign.Destroys)
	_PromptEdWeb_ResetDone := true
	AssertEqual(0, _PromptEdWeb_Close(), "an already reset window is not destroyed again")
	AssertEqual(0, Fixture.Window.Destroys)
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor mutation: close refuses a missing, foreign or already reset window",
	_EdM_Case.Bind(_EdM_CloseRefusals))

_EdM_Resize(State) {
	global _PromptEdWeb_Controller
	Fitted := []
	_EdM_Stub(WebView_FitToWindow, (Controller) => (Fitted.Push(Controller), _EdM_Step("fit")))
	_PromptEdWeb_OnResize(0, 0, 10, 10)
	AssertEqual(0, Fitted.Length, "no controller yet")
	_PromptEdWeb_Controller := "c"
	_PromptEdWeb_OnResize(0, -1, 10, 10)
	AssertEqual(0, Fitted.Length, "a minimised window is not fitted")
	_PromptEdWeb_OnResize(0, 0, 10, 10)
	_PromptEdWeb_OnResize(0, 1, 10, 10)
	AssertEqual(2, Fitted.Length)
	AssertEqual("c", Fitted[1])
	State.ThrowAt["fit"] := true
	_PromptEdWeb_OnResize(0, 0, 10, 10)
	AssertEqual(3, Fitted.Length, "a refused fit is absorbed")
}
Test("prompt editor mutation: resize fits the browser unless minimised",
	_EdM_Case.Bind(_EdM_Resize))
