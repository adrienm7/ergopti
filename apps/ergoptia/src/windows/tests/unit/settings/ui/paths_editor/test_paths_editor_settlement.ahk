; tests/unit/settings/ui/paths_editor/test_paths_editor_settlement.ahk

; ==============================================================================
; MODULE: Folders Editor Settlement Tests
; DESCRIPTION:
; In which order a retired editor lets go of its handles, its browser and its
; window, what a late or repeated close finds, and what stays owed when one of
; several editors is settled.
;
; FEATURES & RATIONALE:
; 1. A handle that records its own release shows the order of the teardown.
; 2. The harness is that of test_paths_editor_teardown.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; A browser handle that tells when its last reference goes.
class _PEZ_Handle {
	__New(Released) {
		this.Released := Released
	}
	__Delete() {
		this.Released.Call()
	}
}

; An open editor whose browser refuses its first Refusals closings.
_PEZ_Refusing(Refusals := 1) {
	Open := _PET_Open(true)
	Open.Controller.Failures := Refusals
	return Open
}

; A window whose first Refusals destructions fail.
_PEZ_StubbornWindow(Refusals) {
	Window := _PEB_Window()
	Destroy(Self) {
		Self.Destroyed += 1
		if Self.Destroyed <= Refusals
			throw Error("refused")
	}
	Window.DefineProp("Destroy", { Call: Destroy })
	return Window
}





; =====================================
; =====================================
; ======= 2/ What a reset holds =======
; =====================================
; =====================================

; The browser must still answer when its subscriptions go, and its view must not
; go before the browser is closed.
_PEZ_ReleaseOrder(WithHost) {
	global _PathsEdWeb_Controller, _PathsEdWeb_WebView, _PathsEdWeb_MsgSub, _PathsEdWeb_NavSub
	Order := []
	Open := _PET_Open(WithHost)
	Told(Name) => () => Order.Push(Name . (IsSet(_PathsEdWeb_Controller) ? " while published" : "")
		. (Open.Controller.Closed ? " after closing" : " before closing"))
	_PathsEdWeb_MsgSub := _PEZ_Handle(Told("message"))
	_PathsEdWeb_NavSub := _PEZ_Handle(Told("navigation"))
	_PathsEdWeb_WebView := _PEZ_Handle(Told("view"))
	if WithHost
		Open.Host.message := _PathsEdWeb_MsgSub, Open.Host.navigation := _PathsEdWeb_NavSub
	_PathsEdWeb_Close()
	AssertEqual("message before closing`nnavigation before closing`nview after closing`n", _PEO_Join(Order))
	AssertEqual(1, Open.Controller.Closed)
	if WithHost
		AssertTrue(Open.Host.message == 0 && Open.Host.navigation == 0)
}
for _PEZ_WithHost in [false, true]
	Test("paths settlement: subscriptions go before the browser closes, " . (_PEZ_WithHost ? "with" : "without") . " a host",
		_PET_World.Bind(_PEZ_ReleaseOrder.Bind(_PEZ_WithHost)))

_PEZ_ResetAnswers() {
	global _PathsEdWeb_Gui, _PathsEdWeb_SessionEpoch
	Open := _PET_Open(true)
	Open.Host.in_flight := true
	AssertEqual(0, _PathsEdWeb_Reset(_PEB_Window()), "another window's reset does nothing")
	AssertEqual(0, _PathsEdWeb_Reset())
	AssertTrue(Open.Host.retired, "the browser call still running finds its host retired")
	AssertEqual(0, Open.Window.Hidden, "a reset without a window leaves it on the screen")
	Receipt := true
	AssertEqual(0, _PathsEdWeb_Reset(, , &Receipt), "a second reset has nothing left to do")
	AssertFalse(Receipt)
	AssertTrue(_PathsEdWeb_Gui == Open.Window, "and still leaves the window to its close")
	AssertEqual(71, _PathsEdWeb_SessionEpoch, "one session ends once")
	Open.Host.in_flight := false
	_PathsEdWeb_Close()
	AssertEqual(1, Open.Window.Destroyed)
	AssertEqual(71, _PathsEdWeb_SessionEpoch)
}
Test("paths settlement: a repeated reset changes nothing", _PET_World.Bind(_PEZ_ResetAnswers))

; The window is closed while its browser, retired by a reload, still refuses.
_PEZ_CloseFindsItsDebt() {
	global _PathsEdWeb_RetiredHosts
	Other := _PEI_Debt(_PET_Controller())
	Other.destroy := false, Other.in_flight := true
	_PathsEdWeb_RetiredHosts.Push(Other)
	Open := _PEZ_Refusing()
	_PathsEdWeb_Reset()
	AssertEqual(2, _PathsEdWeb_RetiredHosts.Length)
	_PathsEdWeb_Close()
	AssertEqual(2, Open.Controller.Closed, "the close settles the browser too")
	AssertEqual(1, Open.Window.Hidden)
	AssertEqual(1, Open.Window.Destroyed)
	AssertFalse(Other.destroy, "another editor's window is not concerned")
	AssertTrue(_PathsEdWeb_RetiredHosts.Length == 1 && _PathsEdWeb_RetiredHosts[1] == Other)
}
Test("paths settlement: closing a window settles the browser owed with it",
	_PET_World.Bind(_PEZ_CloseFindsItsDebt))





; ========================================
; ========================================
; ======= 3/ During a browser call =======
; ========================================
; ========================================

_PEZ_NewHosts() {
	global _PathsEdWeb_Gui, _PathsEdWeb_SubscriptionOwner
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	Host := _PathsEdWeb_BeginSubscriptions(Window, "controller", "view", 70)
	AssertTrue(Host.message == 0 && Host.navigation == 0, "nothing is subscribed yet")
	_PathsEdWeb_SubscriptionOwner := 0
	Window := Gui()
	_PathsEdWeb_Gui := Window
	Host := _PathsEdWeb_BeginBareHost(Window, 70)
	AssertTrue(Host.controller == 0 && Host.view == 0 && Host.message == 0 && Host.navigation == 0,
		"a window without a browser has none of its parts")
	_PathsEdWeb_Close(Window)
}
Test("paths settlement: a new host holds only what exists", _PET_World.Bind(_PEZ_NewHosts))

; Giving a window up without asking for its end leaves it to its owner.
_PEZ_ReleasedBareWindow() {
	global _PathsEdWeb_Gui, _PathsEdWeb_RetiredHosts
	Window := Gui()
	_PathsEdWeb_Gui := Window
	Host := _PathsEdWeb_BeginBareHost(Window, 70)
	Handle := Host.hwnd
	try {
		_PathsEdWeb_RetireHost(Host, false)
		AssertTrue(WMHandleExists(Handle), "the window is still there")
		AssertEqual(0, _PathsEdWeb_RetiredHosts.Length, "and nothing waits for it")
	} finally {
		_PathsEdWeb_Gui := 0
		if WMHandleExists(Handle)
			Window.Destroy()
	}
}
Test("paths settlement: a bare window given up is not destroyed", _PET_World.Bind(_PEZ_ReleasedBareWindow))

; Closing the window inside the browser's own call waits for the call to return.
_PEZ_ClosedDuringCall() {
	global _PathsEdWeb_RetiredHosts
	Open := _PET_Open(true)
	Seen := []
	Subscribe(*) {
		_PathsEdWeb_Close()
		Seen.Push("closed " . Open.Controller.Closed . " in the call")
		return _PEZ_Handle(() => Seen.Push("released, closed " . Open.Controller.Closed))
	}
	Open.View.DefineProp("WebMessageReceived", { Call: Subscribe })
	AssertFalse(_PathsEdWeb_Subscribe(Open.Host, "message", (*) => 0))
	AssertEqual("closed 0 in the call`nreleased, closed 0`n", _PEO_Join(Seen))
	AssertEqual(1, Open.Controller.Closed, "the browser is closed as soon as its call returns")
	AssertEqual(1, Open.Window.Destroyed)
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
}
Test("paths settlement: a close inside a browser call waits for its return",
	_PET_World.Bind(_PEZ_ClosedDuringCall))

_PEZ_SubscribeAlone() {
	global _PathsEdWeb_RetiredHosts, _PathsEdWeb_SessionEpoch
	Owed := _PET_Controller(5)
	_PathsEdWeb_RetiredHosts.Push(_PEI_Debt(Owed))
	Open := _PET_Open(true)
	Levels := [], Seams := _TXM_Seams(), Native := Func.Prototype.GetMethod("Call")
	try {
		Seams.Stub(_PathsEdWeb_StartupCurrent,
			(Args*) => (Levels.Push(A_IsCritical > 0), Native(_PathsEdWeb_StartupCurrent, Args*)))
		AssertTrue(_PathsEdWeb_Subscribe(Open.Host, "message", (*) => 0))
	} finally Seams.Restore()
	AssertTrue(Levels.Length == 2 && Levels[1] && Levels[2], "ownership is never read half changed")
	AssertEqual(0, Owed.Closed, "a subscription that succeeds settles nobody's debt")
	_PathsEdWeb_SessionEpoch += 1
	AssertFalse(_PathsEdWeb_Subscribe(Open.Host, "navigation", (*) => 0), "a session that ended")
	AssertEqual(1, Open.View.Kinds.Length, "the browser is not asked again")
	_PathsEdWeb_RetiredHosts := []
}
Test("paths settlement: a subscription minds only its own session", _PET_World.Bind(_PEZ_SubscribeAlone))





; =============================
; =============================
; ======= 4/ Retirement =======
; =============================
; =============================

_PEZ_RetireRules() {
	global _PathsEdWeb_RetiredHosts, _PathsEdWeb_SubscriptionOwner
	Retired := _PEI_Debt(_PET_Controller())
	Retired.destroy := false, Retired.in_flight := true
	_PathsEdWeb_RetireHost(Retired, true)
	AssertTrue(Retired.destroy, "a caller that does not say otherwise destroys the window")
	Open := _PET_Open(true)
	Other := _PEI_Debt(_PET_Controller())
	Other.retired := false, Other.destroy := false
	_PathsEdWeb_RetireHost(Other, true, true)
	AssertTrue(_PathsEdWeb_SubscriptionOwner == Open.Host, "the open editor keeps its place")
	AssertEqual(1, Other.controller = 0 ? 1 : 0, "a host that can settle does so at once")
	AssertTrue(_PathsEdWeb_RetiredHosts.Length == 1 && _PathsEdWeb_RetiredHosts[1] == Retired)
	Waiting := _PEI_Debt(_PET_Controller())
	Waiting.in_flight := true
	_PathsEdWeb_RetireHost(Waiting, false)
	AssertEqual(2, _PathsEdWeb_RetiredHosts.Length, "each host is owed for itself")
}
Test("paths settlement: retiring one host leaves the others as they are", _PET_World.Bind(_PEZ_RetireRules))

_PEZ_RespectfulRetirement() {
	Window := _PEB_Window(), Host := _PEI_Debt(_PET_Controller(), Window)
	Host.retired := false, Host.destroy := false
	_PathsEdWeb_RetireHost(Host, true, true)
	AssertEqual(1, Window.Destroyed, "respecting an earlier retirement changes nothing when there was none")
}
Test("paths settlement: a first retirement destroys the window", _PET_World.Bind(_PEZ_RespectfulRetirement))

; Every other debt survives the settlement of one, wherever it stands.
_PEZ_OneOfThree() {
	global _PathsEdWeb_RetiredHosts
	Hosts := []
	loop 3 {
		Host := _PEI_Debt(_PET_Controller())
		Host.in_flight := A_Index != 2
		Hosts.Push(Host), _PathsEdWeb_RetiredHosts.Push(Host)
	}
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(2, _PathsEdWeb_RetiredHosts.Length)
	AssertTrue(_PathsEdWeb_RetiredHosts[1] == Hosts[1] && _PathsEdWeb_RetiredHosts[2] == Hosts[3])
	Hosts[1].in_flight := false
	_PathsEdWeb_RetryRetiredHosts()
	AssertTrue(_PathsEdWeb_RetiredHosts.Length == 1 && _PathsEdWeb_RetiredHosts[1] == Hosts[3])
}
Test("paths settlement: settling one host leaves the others owed", _PET_World.Bind(_PEZ_OneOfThree))

; Closing a browser pumps messages: a request that arrives there finds the
; closing under way.
_PEZ_NestedRequest() {
	global _PathsEdWeb_RetiredHosts
	Window := _PEB_Window(), Controller := _PET_Controller()
	Close(Self) {
		Self.Closed += 1
		if Self.Closed == 1
			_PathsEdWeb_RetryRetiredHosts()
	}
	Controller.DefineProp("Close", { Call: Close })
	_PathsEdWeb_RetiredHosts.Push(_PEI_Debt(Controller, Window))
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(1, Controller.Closed)
	AssertEqual(1, Window.Destroyed)
}
Test("paths settlement: a browser being closed is not closed again from inside",
	_PET_World.Bind(_PEZ_NestedRequest))

_PEZ_WindowRefuses() {
	global _PathsEdWeb_RetiredHosts
	Window := _PEZ_StubbornWindow(1), Controller := _PET_Controller()
	_PathsEdWeb_RetiredHosts.Push(_PEI_Debt(Controller, Window))
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(1, _PathsEdWeb_RetiredHosts.Length)
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(1, Controller.Closed, "a browser already closed is not closed twice")
	AssertEqual(2, Window.Destroyed)
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
}
Test("paths settlement: a window that refuses is retried without its browser",
	_PET_World.Bind(_PEZ_WindowRefuses))

; The user closes the retained window just as its browser finishes settling.
_PEZ_CloseAtTheEnd() {
	global _PathsEdWeb_RetiredHosts
	Window := _PEB_Window(), Held := Window
	Host := _PEI_Debt(_PET_Controller(), Window)
	Host.destroy := false
	Read(Self) {
		if !Window.Destroyed
			Self.destroy := true
		return Held
	}
	Host.DefineProp("gui", { Get: Read, Set: (Self, Value) => Held := Value })
	_PathsEdWeb_RetiredHosts.Push(Host)
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(1, Window.Destroyed, "the window asked for at the last moment is destroyed")
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length)
}
Test("paths settlement: a close that arrives at the end is not lost", _PET_World.Bind(_PEZ_CloseAtTheEnd))

; What the retirement changes, no message may see half done; what it releases,
; it releases with messages allowed again.
_PEZ_Protection() {
	global _PathsEdWeb_RetiredHosts
	Writes := [], Freed := [], Closing := false
	Controller := _PEZ_Handle(() => Freed.Push(A_IsCritical))
	Controller.DefineProp("Close", { Call: (*) => 0 })
	Host := _PEI_Debt(Controller)
	Controller := 0
	Write(Self, Value) {
		Closing := Value
		Writes.Push(Value . (A_IsCritical ? " protected" : " exposed"))
	}
	Host.DefineProp("closing", { Get: (Self) => Closing, Set: Write })
	_PathsEdWeb_RetiredHosts.Push(Host)
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual("1 protected`n0 protected`n", _PEO_Join(Writes))
	AssertEqual(1, Freed.Length)
	AssertEqual(0, Freed[1])
}
Test("paths settlement: ownership changes under protection, releases outside it",
	_PET_World.Bind(_PEZ_Protection))





; ==============================
; ==============================
; ======= 5/ Bare window =======
; ==============================
; ==============================

_PEZ_Bare(Hwnd, Window) {
	Host := _PEI_Debt(0, Window)
	Host.hwnd := Hwnd, Host.bare := true, Host.closed := true
	return Host
}

_PEZ_BareIdentity() {
	global _PathsEdWeb_RetiredHosts
	Successor := Gui(), Gone := Gui(), GoneHwnd := Gone.Hwnd
	Gone.Destroy()
	Window := _PEB_Window()
	AssertEqual(true, _PathsEdWeb_BareWindowRetired(_PEZ_Bare(Successor.Hwnd, Window)), "its handle now names another window")
	AssertEqual(false, _PathsEdWeb_BareWindowRetired(_PEZ_Bare(Successor.Hwnd, Successor)))
	Desktop := DllCall("GetDesktopWindow", "Ptr")
	AssertEqual(false, _PathsEdWeb_BareWindowRetired(_PEZ_Bare(Desktop, Window)), "a foreign window proves nothing")
	_PathsEdWeb_RetiredHosts.Push(_PEZ_Bare(GoneHwnd, Window), _PEZ_Bare(Successor.Hwnd, Window))
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(0, _PathsEdWeb_RetiredHosts.Length, "a window already gone is settled")
	AssertEqual(0, Window.Destroyed)
	_PathsEdWeb_RetiredHosts.Push(_PEZ_Bare(Desktop, Window))
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(1, _PathsEdWeb_RetiredHosts.Length)
	AssertEqual(0, Window.Destroyed, "a handle that is no longer ours is not destroyed")
	Successor.Destroy()
}
Test("paths settlement: a failed window is recognized by its handle", _PET_World.Bind(_PEZ_BareIdentity))

; The outcome counts, not the call: a destruction may report an error once done.
_PEZ_BareDestruction(Works) {
	global _PathsEdWeb_RetiredHosts
	Window := Gui()
	Destroy(Self) {
		if Works
			Gui.Prototype.Destroy.Call(Self)
		throw Error("reported late")
	}
	Window.DefineProp("Destroy", { Call: Destroy })
	_PathsEdWeb_RetiredHosts.Push(_PEZ_Bare(Window.Hwnd, Window))
	_PathsEdWeb_RetryRetiredHosts()
	AssertEqual(Works ? 0 : 1, _PathsEdWeb_RetiredHosts.Length)
	if !Works
		Window.DeleteProp("Destroy"), Window.Destroy()
}
for _PEZ_Works in [true, false]
	Test("paths settlement: a failed window's destruction that reports an error, " . (_PEZ_Works ? "done" : "refused"),
		_PET_World.Bind(_PEZ_BareDestruction.Bind(_PEZ_Works)))
