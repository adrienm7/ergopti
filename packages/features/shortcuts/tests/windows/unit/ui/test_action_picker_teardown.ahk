; tests/unit/shortcuts/ui/test_action_picker_teardown.ahk

; ==============================================================================
; MODULE: Action Picker Teardown Tests
; DESCRIPTION:
; Subscriptions, the browsers still waiting to be closed, and the reset: each
; browser is closed once, after its subscriptions, and its window last.
; ==============================================================================

#Requires AutoHotkey v2.0

; A record as _ActPickWeb_BeginSubscriptions builds it, over passive objects.
_TAPT_Host(Log, Name, Destroy := false, Window := 0) {
	if !Window {
		Window := {}
		Window.DefineProp("Hide", {Call: (Self) => Log.Push("hide " . Name)})
		Window.DefineProp("Destroy", {Call: (Self) => Log.Push("destroy " . Name)})
	}
	Controller := {}
	Controller.DefineProp("Close", {Call: (Self) => Log.Push("close " . Name)})
	return {epoch: 0, gui: Window, controller: Controller, view: {}, message: 0, navigation: 0,
		in_flight: false, retired: false, closing: false, closed: false, destroy: Destroy}
}

_TAPT_Join(Log) {
	Text := ""
	for Entry in Log
		Text .= (Text = "" ? "" : ",") . Entry
	return Text
}

_TAPT_Current(F) {
	global _ActPickWeb_SessionEpoch, _ActPickWeb_Gui, _ActPickWeb_ResetDone
	Window := {}, Calls := []
	Epoch := _ActPickWeb_SessionEpoch
	AssertTrue(_ActPickWeb_SessionCurrent(Epoch))
	AssertFalse(_ActPickWeb_SessionCurrent(Epoch - 1))
	AssertTrue(_ActPickWeb_SessionCall(Epoch, (A, B) => Calls.Push(A . B), "x", "y"))
	AssertFalse(_ActPickWeb_SessionCall(Epoch + 1, (*) => Calls.Push("stale")))
	AssertEqual("xy", _TAPT_Join(Calls))
	_ActPickWeb_Gui := Window
	try {
		AssertTrue(_ActPickWeb_StartupCurrent(Epoch, Window))
		AssertFalse(_ActPickWeb_StartupCurrent(Epoch + 1, Window))
		AssertFalse(_ActPickWeb_StartupCurrent(Epoch, {}), "another window is not this constructor's")
		_ActPickWeb_ResetDone := true
		AssertFalse(_ActPickWeb_StartupCurrent(Epoch, Window), "a reset session admits nothing")
	} finally _ActPickWeb_Gui := 0
}
Test("action picker teardown: only the current session and window are served (action-picker-ui-teardown)",
	(*) => TAPW_With(TAPW_Scope(), _TAPT_Current))

_TAPT_Begin(F) {
	global _ActPickWeb_SessionEpoch, _ActPickWeb_Gui, _ActPickWeb_SubscriptionOwner
	Window := {}, Controller := {}, View := {}
	Epoch := _ActPickWeb_SessionEpoch
	_ActPickWeb_Gui := Window
	try {
		AssertEqual(0, _ActPickWeb_BeginSubscriptions(Epoch + 1, Window, Controller, View))
		AssertEqual(0, _ActPickWeb_SubscriptionOwner)
		Host := _ActPickWeb_BeginSubscriptions(Epoch, Window, Controller, View)
		AssertEqual(Host, _ActPickWeb_SubscriptionOwner)
		AssertEqual(Epoch, Host.epoch)
		AssertEqual(Window, Host.gui)
		AssertEqual(Controller, Host.controller)
		AssertEqual(View, Host.view)
		for Field in ["message", "navigation", "in_flight", "retired", "closing", "closed", "destroy"]
			AssertEqual(0, Host.%Field%, "a new record starts without " . Field)
		AssertEqual(0, _ActPickWeb_BeginSubscriptions(Epoch, Window, Controller, View),
			"one record owns the subscriptions")
	} finally _ActPickWeb_Gui := 0
}
Test("action picker teardown: one record owns a browser's subscriptions (action-picker-ui-teardown)",
	(*) => TAPW_With(TAPW_Scope(), _TAPT_Begin))

_TAPT_Subscribable() {
	global _ActPickWeb_SessionEpoch, _ActPickWeb_Gui, _ActPickWeb_SubscriptionOwner, _ActPickWeb_ResetDone
	_ActPickWeb_ResetDone := false
	_ActPickWeb_SubscriptionOwner := 0
	_ActPickWeb_Gui := {}
	Browser := TAPW_Browser()
	return {Browser: Browser,
		Host: _ActPickWeb_BeginSubscriptions(_ActPickWeb_SessionEpoch, _ActPickWeb_Gui, Browser, Browser)}
}

_TAPT_Supersede() {
	global _ActPickWeb_SessionEpoch
	_ActPickWeb_SessionEpoch += 1
}

_TAPT_Subscribe(F) {
	global _ActPickWeb_Gui, _ActPickWeb_SubscriptionOwner, _ActPickWeb_ResetDone, _ActPickWeb_RetiredHosts
	Handler := (*) => 0
	try {
		Made := _TAPT_Subscribable()
		AssertTrue(_ActPickWeb_Subscribe(Made.Host, "message", Handler))
		AssertEqual(Handler, Made.Browser.MessageHandler)
		AssertEqual("message", Made.Host.message.Name)
		AssertTrue(_ActPickWeb_Subscribe(Made.Host, "navigation", Handler))
		AssertEqual(Handler, Made.Browser.NavigationHandler)
		AssertEqual("navigation", Made.Host.navigation.Name)
		AssertFalse(Made.Host.in_flight)

		Made := _TAPT_Subscribable()
		Made.Host.retired := true
		AssertFalse(_ActPickWeb_Subscribe(Made.Host, "message", Handler))
		Made.Host.retired := false
		_ActPickWeb_SubscriptionOwner := {}
		AssertFalse(_ActPickWeb_Subscribe(Made.Host, "message", Handler))
		_ActPickWeb_SubscriptionOwner := Made.Host
		_ActPickWeb_ResetDone := true
		AssertFalse(_ActPickWeb_Subscribe(Made.Host, "message", Handler))
		AssertEqual(0, Made.Browser.Log.Length, "none of these reaches the browser")

		; Reset while the browser subscribes: the handle is released with it.
		Made := _TAPT_Subscribable()
		Record := Made.Host
		Revoke() {
			Record.retired := true
			_ActPickWeb_RetiredHosts.Push(Record)
			_ActPickWeb_RetryRetiredHosts()
			AssertEqual(0, Record.controller.Count("close controller"), "the browser outlives the call in flight")
		}
		Made.Browser.Hooks["subscribe message"] := Revoke
		AssertFalse(_ActPickWeb_Subscribe(Record, "message", Handler))
		AssertEqual(0, _ActPickWeb_RetiredHosts.Length, "the late handle's host is retired at once")
		AssertEqual("subscribe message,unsubscribe message,close controller", _TAPT_Join(Made.Browser.Log))

		; A failure of a browser already revoked is logged, not thrown.
		Made := _TAPT_Subscribable()
		Record := Made.Host
		Made.Browser.Hooks["subscribe navigation"] := () => (Record.retired := true)
		Made.Browser.Fail["subscribe navigation"] := TypeError("gone")
		AssertFalse(_ActPickWeb_Subscribe(Record, "navigation", Handler))
		AssertEqual(1, F.Logged("ERROR", "Browser subscription failed (error_type=TypeError)."))
		AssertEqual(0, Record.navigation)

		; A newer session consumes the older one's late failure.
		Made := _TAPT_Subscribable()
		Made.Browser.Hooks["subscribe message"] := _TAPT_Supersede
		Made.Browser.Fail["subscribe message"] := ValueError("late")
		AssertFalse(_ActPickWeb_Subscribe(Made.Host, "message", Handler))
		AssertEqual(1, F.Logged("ERROR", "Browser subscription failed (error_type=ValueError)."))
	} finally _ActPickWeb_Gui := 0
}
Test("action picker teardown: subscriptions are kept only for a live session (action-picker-ui-teardown)",
	(*) => TAPW_With(TAPW_Scope(), _TAPT_Subscribe))

_TAPT_Retire(F) {
	global _ActPickWeb_RetiredHosts
	Log := []
	Released := _TAPT_Host(Log, "released")
	Released.gui := 0
	_ActPickWeb_RetireSubscriptionHost(Released)
	AssertEqual(0, _ActPickWeb_RetiredHosts.Length)
	AssertFalse(Released.retired, "a record already released stays as it was")

	; While its subscription is in flight the record waits, listed once.
	Pending := _TAPT_Host(Log, "pending", true)
	Pending.in_flight := true
	_ActPickWeb_RetireSubscriptionHost(Pending)
	_ActPickWeb_RetireSubscriptionHost(Pending)
	AssertTrue(Pending.retired)
	AssertEqual(1, _ActPickWeb_RetiredHosts.Length)
	AssertEqual("hide pending,hide pending", _TAPT_Join(Log), "a closed window is hidden at once")
	Pending.in_flight := false

	Kept := _TAPT_Host(Log, "kept")
	_ActPickWeb_RetireSubscriptionHost(Kept)
	AssertEqual("hide pending,hide pending,close pending,destroy pending,close kept", _TAPT_Join(Log),
		"each browser closes, and only a destroyed picker loses its window")
	AssertEqual(0, _ActPickWeb_RetiredHosts.Length)
	AssertEqual(0, Kept.gui)
	AssertEqual(0, Kept.controller)
	AssertEqual(0, Kept.view)
	AssertTrue(Kept.closed)
	AssertFalse(Kept.closing)
}
Test("action picker teardown: a retired browser is closed once it can be (action-picker-ui-teardown)",
	(*) => TAPW_With(TAPW_Scope(), _TAPT_Retire))

_TAPT_Retry(F) {
	global _ActPickWeb_RetiredHosts
	Log := [], Refuse := {On: true}
	Failing := _TAPT_Host(Log, "failing", true)
	Close(Self) {
		if Refuse.On
			throw OSError(5)
		Log.Push("close failing")
	}
	Failing.controller.DefineProp("Close", {Call: Close})
	Busy := _TAPT_Host(Log, "busy")
	Busy.closing := true
	Closed := _TAPT_Host(Log, "closed", true)
	Closed.closed := true
	Closed.message := "handle"
	_ActPickWeb_RetiredHosts.Push(Failing, Busy, Closed)
	_ActPickWeb_RetryRetiredHosts()
	AssertEqual("destroy closed", _TAPT_Join(Log), "an already closed browser is not closed again")
	AssertEqual(0, Closed.message)
	AssertEqual(1, F.Logged("WARNING", "Browser retirement remains pending (error_type=OSError)."))
	AssertEqual(2, _ActPickWeb_RetiredHosts.Length)
	AssertEqual(Failing, _ActPickWeb_RetiredHosts[1])
	AssertEqual(Busy, _ActPickWeb_RetiredHosts[2])
	AssertFalse(Failing.closing, "it can be retried")
	AssertFalse(Failing.closed)
	AssertTrue(IsObject(Failing.gui), "its window waits for the close")

	Refuse.On := false
	_ActPickWeb_RetryRetiredHosts()
	AssertEqual("destroy closed,close failing,destroy failing", _TAPT_Join(Log))
	AssertEqual(1, _ActPickWeb_RetiredHosts.Length)
	AssertEqual(Busy, _ActPickWeb_RetiredHosts[1], "a browser being closed is left to that call")

	; A close of the window asked while the browser was closing is honored.
	Late := _TAPT_Host(Log, "late")
	Late.controller.DefineProp("Close", {Call: (Self) => (Late.destroy := true, Log.Push("close late"))})
	_ActPickWeb_RetiredHosts := [Late]
	_ActPickWeb_RetryRetiredHosts()
	AssertEqual("destroy closed,close failing,destroy failing,close late,destroy late", _TAPT_Join(Log))
	AssertEqual(0, _ActPickWeb_RetiredHosts.Length)
	AssertEqual(0, Late.gui)

	; A close that arrives after the record was read is served by a second pass.
	Between := _TAPT_Host(Log, "between")
	Reads := {Count: 0}
	Between.DefineProp("destroy", {Get: (Self) => ++Reads.Count > 1})
	_ActPickWeb_RetiredHosts := [Between]
	_ActPickWeb_RetryRetiredHosts()
	AssertContains(_TAPT_Join(Log), "close between,destroy between")
	AssertEqual(0, _ActPickWeb_RetiredHosts.Length)
	AssertEqual(0, Between.gui)
}
Test("action picker teardown: a refused close stays pending and is retried (action-picker-ui-teardown)",
	(*) => TAPW_With(TAPW_Scope(), _TAPT_Retry))
