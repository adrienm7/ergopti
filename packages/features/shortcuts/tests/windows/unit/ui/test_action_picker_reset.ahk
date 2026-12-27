; tests/unit/shortcuts/ui/test_action_picker_reset.ahk

; ==============================================================================
; MODULE: Action Picker Reset And Discovery Tests
; DESCRIPTION:
; What a close and a reset leave behind, and the program discovery each picker
; session owns until it is retired.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPX_Publish(Browser) {
	global _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose
	_ActPickWeb_Controller := Browser, _ActPickWeb_WebView := Browser
	_ActPickWeb_MsgSub := TAPW_Sub(Browser, "message"), _ActPickWeb_NavSub := TAPW_Sub(Browser, "navigation")
	_ActPickWeb_OnConfirm := (Id) => 1, _ActPickWeb_AfterClose := (Id) => 1
}

_TAPX_Reset(F) {
	global _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose, _ActPickWeb_ResetDone, _ActPickWeb_SessionEpoch
	global _ActPickWeb_ProgramPacket
	Browser := TAPW_Browser()
	_TAPX_Publish(Browser)
	_ActPickWeb_ProgramPacket := Map("unavailable", false)
	Epoch := _ActPickWeb_SessionEpoch
	AssertFalse(_ActPickWeb_Reset(false, {}), "a reset naming another window does nothing")
	AssertFalse(_ActPickWeb_Reset(false, , , Epoch + 1), "nor one naming another session")
	AssertFalse(_ActPickWeb_ResetDone)
	AssertTrue(_ActPickWeb_Reset())
	AssertTrue(_ActPickWeb_ResetDone)
	AssertEqual(Epoch + 1, _ActPickWeb_SessionEpoch)
	AssertEqual("unsubscribe message,unsubscribe navigation,close controller",
		Browser.Log[1] . "," . Browser.Log[2] . "," . Browser.Log[3], "handlers go before their browser")
	AssertEqual(3, Browser.Log.Length)
	AssertFalse(IsSet(_ActPickWeb_Controller))
	AssertFalse(IsSet(_ActPickWeb_WebView))
	AssertFalse(IsSet(_ActPickWeb_MsgSub))
	AssertFalse(IsSet(_ActPickWeb_NavSub))
	AssertEqual(0, _ActPickWeb_OnConfirm)
	AssertEqual(0, _ActPickWeb_AfterClose)
	AssertTrue(_ActPickWeb_ProgramPacket["unavailable"], "the discovery is retired with it")

	_ActPickWeb_ProgramPacket := Map("unavailable", false)
	AssertTrue(_ActPickWeb_Reset(), "a second reset is accepted")
	AssertEqual(Epoch + 1, _ActPickWeb_SessionEpoch, "and does nothing")
	AssertFalse(_ActPickWeb_ProgramPacket["unavailable"])
	AssertEqual(3, Browser.Log.Length)
}
Test("action picker reset: handlers, browser and callers are released once (action-picker-ui-reset)",
	(*) => TAPW_With(TAPW_Scope(), _TAPX_Reset))

_TAPX_CloseForms(F) {
	global _ActPickWeb_Gui, _ActPickWeb_ResetDone, _ActPickWeb_SessionEpoch, _ActPickWeb_SubscriptionOwner
	Log := []
	Window := {}
	Window.DefineProp("Destroy", {Call: (Self) => Log.Push("destroy")})
	Window.DefineProp("Hide", {Call: (Self) => Log.Push("hide")})
	Epoch := _ActPickWeb_SessionEpoch
	AssertFalse(_ActPickWeb_Close(0), "a caller naming no window closes nothing")
	AssertFalse(_ActPickWeb_ResetDone)
	_ActPickWeb_Gui := Window
	AssertFalse(_ActPickWeb_Close({}), "nor one naming a stranger")
	AssertFalse(_ActPickWeb_Close(Window, Epoch + 1), "nor a stale session")
	AssertEqual(0, Log.Length)
	AssertTrue(_ActPickWeb_Close(Window, Epoch))
	AssertEqual("destroy", Log[1])
	AssertEqual(1, Log.Length)
	AssertEqual(0, _ActPickWeb_Gui)
	; A session that never got a window is still retired.
	_ActPickWeb_ResetDone := false
	Epoch := _ActPickWeb_SessionEpoch
	AssertTrue(_ActPickWeb_Close())
	AssertTrue(_ActPickWeb_ResetDone)
	AssertEqual(Epoch + 1, _ActPickWeb_SessionEpoch)
}
Test("action picker reset: a close names its own window and session (action-picker-ui-reset)",
	(*) => TAPW_With(TAPW_Scope(), _TAPX_CloseForms))

; A reset keeps the window of a picker whose browser is owned by a record; a
; later close destroys that same record's window.
_TAPX_Record(F) {
	global _ActPickWeb_Gui, _ActPickWeb_ResetDone, _ActPickWeb_SessionEpoch, _ActPickWeb_SubscriptionOwner
	global _ActPickWeb_RetiredHosts
	Log := [], Manage := 0
	Record := _TAPT_Host(Log, "record")
	Record.in_flight := true
	_ActPickWeb_Gui := Record.gui
	_ActPickWeb_SubscriptionOwner := Record
	Browser := TAPW_Browser()
	_TAPX_Publish(Browser)
	AssertTrue(_ActPickWeb_Reset(false, , &Manage))
	AssertEqual(Record, Manage, "the caller learns that a record owns the window")
	AssertTrue(Record.retired)
	AssertFalse(Record.destroy)
	AssertEqual(Record.gui, _ActPickWeb_Gui, "a reset keeps the window")
	AssertEqual(0, _ActPickWeb_SubscriptionOwner)
	AssertEqual(1, _ActPickWeb_RetiredHosts.Length)
	AssertEqual(0, Browser.Count("close controller"), "the record closes its browser itself")

	AssertTrue(_ActPickWeb_Close())
	AssertTrue(Record.destroy, "the close marks the waiting record")
	AssertEqual(0, _ActPickWeb_Gui)
	AssertEqual("hide record", _TAPT_Join(Log), "its window is destroyed only after its browser")
	AssertEqual(1, _ActPickWeb_RetiredHosts.Length)
	Record.in_flight := false
	_ActPickWeb_RetryRetiredHosts()
	AssertEqual("hide record,close record,destroy record", _TAPT_Join(Log))
}
Test("action picker reset: a waiting record keeps its window until closed (action-picker-ui-reset)",
	(*) => TAPW_With(TAPW_Scope(), _TAPX_Record))

_TAPX_Owner(Retired, Log, Name) {
	Raw := FSReadUtf8ExactBounded(_SharedDir . "\shortcuts\data\actions\program_providers.json", 65536)
	Owner := ProgramProviderSession(Raw, Map("route", (*) => false, "identity", (*) => 0,
		"interpreter", (*) => 0, "list", (*) => 0, "retire", (*) => true))
	Owner.DefineProp("Invalidate", {Call: (Self) => (Log.Push(Name), Retired.Call())})
	return Owner
}

_TAPX_ProgramRetire(F) {
	global _ActPickWeb_ProgramOwner, _ActPickWeb_ProgramDebt, _ActPickWeb_ProgramPacket
	global _ActPickWeb_ProgramRetiring
	Log := [], State := {A: false, B: false}
	A := _TAPX_Owner(() => State.A, Log, "a"), B := _TAPX_Owner(() => State.B, Log, "b")
	_ActPickWeb_ProgramOwner := A
	_ActPickWeb_ProgramPacket := Map("unavailable", false)
	AssertFalse(_ActPickWeb_ProgramRetire(), "a discovery that keeps a handle is owed")
	AssertEqual(0, _ActPickWeb_ProgramOwner)
	AssertTrue(_ActPickWeb_ProgramPacket["unavailable"])
	AssertEqual(1, _ActPickWeb_ProgramDebt.Length)
	_ActPickWeb_ProgramOwner := B
	AssertFalse(_ActPickWeb_ProgramRetire())
	AssertEqual(2, _ActPickWeb_ProgramDebt.Length)
	State.A := true
	AssertFalse(_ActPickWeb_ProgramRetire())
	AssertEqual(1, _ActPickWeb_ProgramDebt.Length)
	AssertEqual(B, _ActPickWeb_ProgramDebt[1], "only the closed one leaves the debt")
	State.B := true
	AssertTrue(_ActPickWeb_ProgramRetire())
	AssertEqual(0, _ActPickWeb_ProgramDebt.Length)
	AssertFalse(_ActPickWeb_ProgramRetiring)
	_ActPickWeb_ProgramRetiring := true
	_ActPickWeb_ProgramOwner := A
	AssertFalse(_ActPickWeb_ProgramRetire(), "a retirement in progress is not entered twice")
	AssertEqual(A, _ActPickWeb_ProgramOwner)
}
Test("action picker reset: a discovery is retired or kept as owed (action-picker-ui-reset)",
	(*) => TAPW_With(TAPW_Scope(), _TAPX_ProgramRetire))

; Runs the capture with a scripted discovery.
_TAPX_Capture(Discover) {
	Saved := ProgramProviderSession.Prototype.GetOwnPropDesc("Discover")
	ProgramProviderSession.Prototype.DefineProp("Discover", {Call: (Self) => Discover.Call(Self)})
	try return _ActPickWeb_ProgramCapture()
	finally ProgramProviderSession.Prototype.DefineProp("Discover", Saved)
}

_TAPX_ProgramCapture(F) {
	global _ActPickWeb_ProgramOwner, _ActPickWeb_ProgramPacket, _ActPickWeb_ProgramCapturing
	global _ActPickWeb_ProgramRetiring, _ActPickWeb_SessionEpoch, _ActPickWeb_ProgramDebt, _SharedDir
	Packet := Map("choices", [], "providers", [], "truncated", false)
	Seen := []
	Good(Self) {
		global _ActPickWeb_ProgramOwner
		Seen.Push(_ActPickWeb_ProgramOwner == Self)
		return Packet
	}
	AssertTrue(_TAPX_Capture(Good))
	AssertTrue(Seen[1], "the session is owned before it opens anything")
	AssertEqual(Packet, _ActPickWeb_ProgramPacket)
	AssertTrue(_ActPickWeb_ProgramOwner is ProgramProviderSession)
	AssertFalse(_ActPickWeb_ProgramCapturing)

	Throwing(Self) {
		throw Error("discovery")
	}
	Closing(Self) {
		global _ActPickWeb_SessionEpoch
		_ActPickWeb_SessionEpoch += 1
		return Packet
	}
	Retiring(Self) {
		_ActPickWeb_ProgramRetire()
		return Packet
	}
	for Discover in [(Self) => false, Throwing, Closing, Retiring] {
		AssertFalse(_TAPX_Capture(Discover), "case " . A_Index)
		AssertEqual(0, _ActPickWeb_ProgramOwner, "case " . A_Index)
		AssertTrue(_ActPickWeb_ProgramPacket["unavailable"], "case " . A_Index)
		AssertEqual(0, _ActPickWeb_ProgramDebt.Length)
		AssertFalse(_ActPickWeb_ProgramCapturing)
	}
	Calls := []
	Counted := (Self) => (Calls.Push(1), Packet)
	_ActPickWeb_ProgramCapturing := true
	AssertFalse(_TAPX_Capture(Counted), "one capture at a time")
	_ActPickWeb_ProgramCapturing := false
	_ActPickWeb_ProgramRetiring := true
	AssertFalse(_TAPX_Capture(Counted))
	_ActPickWeb_ProgramRetiring := false
	_ActPickWeb_ProgramDebt := [_TAPX_Owner(() => false, [], "owed")]
	AssertFalse(_TAPX_Capture(Counted), "an owed retirement fences the next discovery")
	_ActPickWeb_ProgramDebt := []
	_SharedDir := A_Temp . "\ergopti_picker_no_catalogue_" . A_TickCount
	AssertFalse(_TAPX_Capture(Counted), "no catalogue, no discovery")
	AssertEqual(0, Calls.Length)
	AssertTrue(_ActPickWeb_ProgramPacket["unavailable"])
}
Test("action picker reset: a session publishes only its own discovery (action-picker-ui-reset)",
	(*) => TAPW_With(TAPW_Scope(), _TAPX_ProgramCapture))
