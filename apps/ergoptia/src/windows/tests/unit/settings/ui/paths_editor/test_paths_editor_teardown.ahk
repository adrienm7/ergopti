; tests/unit/settings/ui/paths_editor/test_paths_editor_teardown.ahk

; ==============================================================================
; MODULE: Paths Editor Teardown Tests
; DESCRIPTION:
; What closing the folders editor releases, in which order it admits a late
; subscription, and what stays queued when the browser or the window refuses to
; retire.
;
; FEATURES & RATIONALE:
; 1. Passive window, controller and view objects record every call.
; 2. A bare window is a real, never shown native window.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Harness and world =======
; ====================================
; ====================================

class _PET_Controller {
	__New(Failures := 0) {
		this.Closed := 0, this.Fills := 0, this.Failures := Failures
	}
	Close() {
		this.Closed += 1
		if this.Failures > 0 {
			this.Failures -= 1
			throw Error("refused")
		}
	}
	Fill() {
		this.Fills += 1
	}
}

class _PET_View {
	__New(Fails := false) {
		this.Kinds := [], this.Fails := Fails
	}
	WebMessageReceived(Handler) => this._Add("message")
	NavigationCompleted(Handler) => this._Add("navigation")
	_Add(Kind) {
		this.Kinds.Push(Kind)
		if this.Fails
			throw Error("no subscription")
		return "token-" . Kind
	}
}

_PET_World(Callback) {
	global _PathsEdWeb_Gui, _PathsEdWeb_Controller, _PathsEdWeb_WebView, _PathsEdWeb_MsgSub
	global _PathsEdWeb_NavSub, _PathsEdWeb_ResetDone, _PathsEdWeb_SessionEpoch
	global _PathsEdWeb_SubscriptionOwner, _PathsEdWeb_RetiredHosts
	Saved := [_PathsEdWeb_Gui, _PathsEdWeb_Controller ?? unset, _PathsEdWeb_WebView ?? unset,
		_PathsEdWeb_MsgSub ?? unset, _PathsEdWeb_NavSub ?? unset, _PathsEdWeb_ResetDone,
		_PathsEdWeb_SessionEpoch, _PathsEdWeb_SubscriptionOwner, _PathsEdWeb_RetiredHosts]
	try {
		_PathsEdWeb_Gui := 0
		_PathsEdWeb_Controller := unset, _PathsEdWeb_WebView := unset
		_PathsEdWeb_MsgSub := unset, _PathsEdWeb_NavSub := unset
		_PathsEdWeb_ResetDone := false
		_PathsEdWeb_SessionEpoch := 70
		_PathsEdWeb_SubscriptionOwner := 0
		_PathsEdWeb_RetiredHosts := []
		Callback.Call()
	} finally {
		_PathsEdWeb_Gui := Saved[1]
		_PathsEdWeb_Controller := Saved.Has(2) ? Saved[2] : unset
		_PathsEdWeb_WebView := Saved.Has(3) ? Saved[3] : unset
		_PathsEdWeb_MsgSub := Saved.Has(4) ? Saved[4] : unset
		_PathsEdWeb_NavSub := Saved.Has(5) ? Saved[5] : unset
		_PathsEdWeb_ResetDone := Saved[6]
		_PathsEdWeb_SessionEpoch := Saved[7]
		_PathsEdWeb_SubscriptionOwner := Saved[8]
		_PathsEdWeb_RetiredHosts := Saved[9]
	}
}

; Publishes an open editor, with or without a subscription host.
_PET_Open(WithHost) {
	global _PathsEdWeb_Gui, _PathsEdWeb_Controller, _PathsEdWeb_WebView
	global _PathsEdWeb_MsgSub, _PathsEdWeb_NavSub
	Window := _PEB_Window(), Controller := _PET_Controller(), View := _PET_View()
	_PathsEdWeb_Gui := Window
	Host := WithHost ? _PathsEdWeb_BeginSubscriptions(Window, Controller, View, 70) : 0
	_PathsEdWeb_Controller := Controller, _PathsEdWeb_WebView := View
	_PathsEdWeb_MsgSub := "m", _PathsEdWeb_NavSub := "n"
	return { Window: Window, Controller: Controller, View: View, Host: Host }
}

_PET_AssertReleased() {
	global _PathsEdWeb_Controller, _PathsEdWeb_WebView, _PathsEdWeb_MsgSub, _PathsEdWeb_NavSub
	global _PathsEdWeb_ResetDone, _PathsEdWeb_SessionEpoch, _PathsEdWeb_SubscriptionOwner
	AssertFalse(IsSet(_PathsEdWeb_Controller))
	AssertFalse(IsSet(_PathsEdWeb_WebView))
	AssertFalse(IsSet(_PathsEdWeb_MsgSub))
	AssertFalse(IsSet(_PathsEdWeb_NavSub))
	AssertTrue(_PathsEdWeb_ResetDone)
	AssertEqual(71, _PathsEdWeb_SessionEpoch)
	AssertEqual(0, _PathsEdWeb_SubscriptionOwner)
}





; ============================
; ============================
; ======= 2/ Closing =========
; ============================
; ============================

_PET_CloseWithoutHost() {
	global _PathsEdWeb_Gui
	Open := _PET_Open(false)
	_PathsEdWeb_Close()
	_PET_AssertReleased()
	AssertEqual(1, Open.Controller.Closed)
	AssertEqual(1, Open.Window.Destroyed)
	_PathsEdWeb_Close()
	AssertEqual(1, Open.Controller.Closed, "a second close touches no browser")
	AssertEqual(1, Open.Window.Destroyed, "a second close touches no window")
}
Test("paths teardown: closing releases the browser and destroys the window once",
	_PET_World.Bind(_PET_CloseWithoutHost))

_PET_CloseWithHost(UseWindowEvent) {
	global _PathsEdWeb_Gui, _PathsEdWeb_RetiredHosts
	Open := _PET_Open(true)
	if UseWindowEvent
		_PathsEdWeb_OnClose(Open.Window)
	else
		_PathsEdWeb_Close()
	_PET_AssertReleased()
	AssertEqual(1, Open.Controller.Closed)
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length, "a settled host leaves the queue")
	AssertEqual(0, Open.Host.gui)
	AssertEqual(0, Open.Host.controller)
	AssertEqual(0, Open.Host.view)
	AssertEqual(1, Open.Window.Destroyed)
	AssertEqual(UseWindowEvent ? 1 : 0, Open.Window.Hidden)
}
Test("paths teardown: the window's close event hides then destroys the exact window",
	_PET_World.Bind(_PET_CloseWithHost.Bind(true)))

_PET_OtherWindowClose() {
	global _PathsEdWeb_Gui, _PathsEdWeb_SessionEpoch
	Open := _PET_Open(false)
	_PathsEdWeb_Close(_PEB_Window())
	AssertEqual(70, _PathsEdWeb_SessionEpoch)
	AssertEqual(0, Open.Controller.Closed, "a stale window's close releases nothing")
	AssertEqual(0, Open.Window.Destroyed)
	Receipt := true
	AssertEqual(0, _PathsEdWeb_Reset(Open.Window, 69, &Receipt))
	AssertFalse(Receipt, "a stale session resets nothing")
	AssertEqual(0, Open.Controller.Closed)
	AssertEqual(Open.Window, _PathsEdWeb_Reset(Open.Window, 70, &Receipt))
	AssertTrue(Receipt)
	AssertEqual(0, _PathsEdWeb_Gui, "an exact window is released")
}
Test("paths teardown: only the current window and session can reset the editor",
	_PET_World.Bind(_PET_OtherWindowClose))

_PET_PlumbingResetKeepsWindow() {
	global _PathsEdWeb_Gui, _PathsEdWeb_RetiredHosts
	Open := _PET_Open(true)
	AssertEqual(0, _PathsEdWeb_Reset())
	AssertEqual(Open.Window, _PathsEdWeb_Gui, "the window stays for a later close")
	AssertEqual(0, Open.Window.Destroyed)
	AssertEqual(1, Open.Controller.Closed)
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
	_PathsEdWeb_Close()
	AssertEqual(1, Open.Window.Destroyed, "the later close destroys the retained window")
	AssertEqual(0, _PathsEdWeb_Gui)
	AssertEqual(1, Open.Controller.Closed)
}
Test("paths teardown: a reset without a window keeps the native window",
	_PET_World.Bind(_PET_PlumbingResetKeepsWindow))

_PET_RefusedClose() {
	global _PathsEdWeb_RetiredHosts
	Open := _PET_Open(true)
	Open.Controller.Failures := 1
	_PathsEdWeb_Close(Open.Window)
	AssertEqual(1, _PathsEdWeb_RetiredHosts.Length, "a refused browser stays owed")
	AssertEqual(0, Open.Window.Destroyed)
	AssertFalse(Open.Host.closing)
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(2, Open.Controller.Closed)
	AssertEqual(1, Open.Window.Destroyed)
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(2, Open.Controller.Closed)
}
Test("paths teardown: a browser that refuses to close is retried until it does",
	_PET_World.Bind(_PET_RefusedClose))





; ===================================
; ===================================
; ======= 3/ Subscriptions ==========
; ===================================
; ===================================

_PET_Subscribe() {
	global _PathsEdWeb_SubscriptionOwner
	Open := _PET_Open(true)
	Host := Open.Host
	AssertEqual(Host, _PathsEdWeb_SubscriptionOwner)
	AssertEqual(0, _PathsEdWeb_BeginSubscriptions(Open.Window, Open.Controller, Open.View, 70),
		"one host at a time")
	AssertTrue(_PathsEdWeb_Subscribe(Host, "message", (*) => 0))
	AssertEqual("token-message", Host.message)
	AssertEqual(0, Host.navigation)
	AssertTrue(_PathsEdWeb_Subscribe(Host, "navigation", (*) => 0))
	AssertEqual("token-navigation", Host.navigation)
	AssertFalse(Host.in_flight)
}
Test("paths teardown: each subscription is kept on its own host slot", _PET_World.Bind(_PET_Subscribe))

_PET_SubscribeRefused() {
	global _PathsEdWeb_Gui, _PathsEdWeb_SubscriptionOwner
	Open := _PET_Open(true)
	Host := Open.Host
	_PathsEdWeb_Gui := _PEB_Window()
	AssertFalse(_PathsEdWeb_Subscribe(Host, "message", (*) => 0), "another window is current")
	_PathsEdWeb_Gui := Open.Window
	_PathsEdWeb_SubscriptionOwner := 0
	AssertFalse(_PathsEdWeb_Subscribe(Host, "message", (*) => 0), "the host no longer owns")
	_PathsEdWeb_SubscriptionOwner := Host
	Host.retired := true
	AssertFalse(_PathsEdWeb_Subscribe(Host, "message", (*) => 0), "a retired host")
	AssertEqual(0, Open.View.Kinds.Length, "the browser is never asked")
	AssertEqual(0, _PathsEdWeb_BeginSubscriptions(Open.Window, Open.Controller, Open.View, 69),
		"a stale session takes no host")
}
Test("paths teardown: a stale host or session subscribes nothing", _PET_World.Bind(_PET_SubscribeRefused))

_PET_SubscribeThrows() {
	Open := _PET_Open(true)
	Open.View.Fails := true
	AssertThrows(() => _PathsEdWeb_Subscribe(Open.Host, "message", (*) => 0))
	AssertFalse(Open.Host.in_flight, "a failed call leaves the host retirable")
	AssertEqual(0, Open.Host.message)
}
Test("paths teardown: a refused browser subscription is reported to the opener",
	_PET_World.Bind(_PET_SubscribeThrows))

_PET_RetireInFlight() {
	global _PathsEdWeb_RetiredHosts, _PathsEdWeb_SubscriptionOwner
	Open := _PET_Open(true)
	Host := Open.Host
	Host.in_flight := true
	_PathsEdWeb_RetireHost(Host, true)
	_PathsEdWeb_RetireHost(Host, false)
	AssertTrue(Host.retired)
	AssertTrue(Host.destroy, "a later call never withdraws the destruction")
	AssertEqual(0, _PathsEdWeb_SubscriptionOwner)
	AssertEqual(1, _PathsEdWeb_RetiredHosts.Length, "one debt per host")
	AssertEqual(0, Open.Controller.Closed, "nothing closes while a call is in flight")
	AssertEqual(2, Open.Window.Hidden, "the doomed window is hidden at once")
	Host.in_flight := false
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(1, Open.Controller.Closed)
	AssertEqual(1, Open.Window.Destroyed)
	_PathsEdWeb_RetireHost(Host, true)
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length, "a settled host is not queued again")
}
Test("paths teardown: a host retired mid-subscription waits for the call to return",
	_PET_World.Bind(_PET_RetireInFlight))

_PET_RetireRespectsEarlierClose() {
	Open := _PET_Open(true)
	Host := Open.Host
	Host.in_flight := true, Host.retired := true
	_PathsEdWeb_RetireHost(Host, true, true)
	AssertFalse(Host.destroy, "a host retired by a plumbing reset keeps its window")
	AssertEqual(0, Open.Window.Hidden)
}
Test("paths teardown: a late retirement respects a host already retired",
	_PET_World.Bind(_PET_RetireRespectsEarlierClose))





; ==============================
; ==============================
; ======= 4/ Bare window =======
; ==============================
; ==============================

_PET_BareHost() {
	global _PathsEdWeb_Gui, _PathsEdWeb_RetiredHosts, _PathsEdWeb_SubscriptionOwner
	Window := Gui()
	Handle := Window.Hwnd
	_PathsEdWeb_Gui := Window
	AssertEqual(0, _PathsEdWeb_BeginBareHost(Window, 69), "a stale session takes no host")
	Host := _PathsEdWeb_BeginBareHost(Window, 70)
	AssertEqual(Host, _PathsEdWeb_SubscriptionOwner)
	AssertEqual(Handle, Host.hwnd)
	AssertTrue(Host.closed, "there is no browser to close")
	AssertFalse(_PathsEdWeb_BareWindowRetired(Host), "a live owned window is not retired")
	AssertEqual(0, _PathsEdWeb_BeginBareHost(Window, 70), "one host at a time")
	_PathsEdWeb_Close(Window)
	AssertTrue(_PathsEdWeb_BareWindowRetired({ hwnd: Handle, gui: Window }))
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
}
Test("paths teardown: a window without a browser is destroyed and leaves no debt",
	_PET_World.Bind(_PET_BareHost))





; ===========================
; ===========================
; ======= 5/ Resize =========
; ===========================
; ===========================

_PET_Resize() {
	global _PathsEdWeb_Controller
	Window := Gui()
	Controller := _PET_Controller()
	Controller.ParentWindow := Window.Hwnd
	_PathsEdWeb_OnResize(Window, 0, 10, 10)
	_PathsEdWeb_Controller := Controller
	_PathsEdWeb_OnResize(Window, -1, 10, 10)
	AssertEqual(0, Controller.Fills, "a minimised window is not refitted")
	_PathsEdWeb_OnResize(Window, 0, 10, 10)
	AssertEqual(1, Controller.Fills)
	_PathsEdWeb_OnResize(Window, 1, 10, 10)
	AssertEqual(2, Controller.Fills, "a maximised window is refitted")
	Window.Destroy()
}
Test("paths teardown: the page follows the window except when minimised", _PET_World.Bind(_PET_Resize))
