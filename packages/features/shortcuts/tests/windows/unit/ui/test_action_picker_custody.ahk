; tests/unit/shortcuts/ui/test_action_picker_custody.ahk

; ==============================================================================
; MODULE: Action Picker Browser Custody Tests
; DESCRIPTION:
; Which browser a close retires, what it keeps when a step fails, that its
; bookkeeping cannot be interrupted and that COM releases run outside it.
; ==============================================================================

#Requires AutoHotkey v2.0

; An object that reports whether it was released inside a critical section.
class TAPMT_Drop {
	__New(Log, Name) {
		this.Log := Log, this.Name := Name
	}
	__Delete() {
		this.Log.Push(this.Name . (A_IsCritical ? " critical" : " free"))
	}
	Close() => 0
}

_TAPMT_Window(Log, Name) {
	Window := {}
	Window.DefineProp("Hide", {Call: (Self) => Log.Push("hide " . Name)})
	Window.DefineProp("Destroy", {Call: (Self) => Log.Push("destroy " . Name)})
	return Window
}

_TAPMT_Record(Log, Name) {
	Controller := {}
	Controller.DefineProp("Close", {Call: (Self) => Log.Push("close " . Name)})
	return {epoch: 0, gui: _TAPMT_Window(Log, Name), controller: Controller, view: {}, message: 0, navigation: 0,
		in_flight: false, retired: false, closing: false, closed: false, destroy: false}
}

_TAPMT_Join(Log) {
	Text := ""
	for Entry in Log
		Text .= (Text = "" ? "" : ",") . Entry
	return Text
}

; A reset that does nothing answers no record and leaves a waiting one alone.
_TAPMT_Idle(F) {
	global _ActPickWeb_Gui, _ActPickWeb_ResetDone, _ActPickWeb_RetiredHosts
	Log := [], Waiting := _TAPMT_Record(Log, "waiting")
	Waiting.in_flight := true, Waiting.retired := true
	_ActPickWeb_Gui := Waiting.gui, _ActPickWeb_ResetDone := true
	_ActPickWeb_RetiredHosts := [Waiting]
	try {
		AssertTrue(_ActPickWeb_Reset(false, , &Managed))
		AssertTrue(IsSet(Managed), "the caller always gets an answer")
		AssertEqual(0, Managed, "an earlier reset owns nothing more")
		AssertEqual("", _TAPMT_Join(Log))
		Managed := "stale"
		AssertFalse(_ActPickWeb_Reset(false, {}, &Managed))
		AssertEqual(0, Managed, "a refused reset owns nothing either")
	} finally _ActPickWeb_Gui := 0
}
Test("action picker custody: an idle reset claims nothing (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_Idle))

_TAPMT_Foreign(F) {
	global _ActPickWeb_Gui, _ActPickWeb_RetiredHosts
	Log := [], Older := _TAPMT_Record(Log, "older"), Current := _TAPMT_Window(Log, "current")
	Older.in_flight := true, Older.retired := true
	_ActPickWeb_RetiredHosts := [Older]
	_ActPickWeb_Gui := Current
	AssertTrue(_ActPickWeb_Close())
	AssertEqual("destroy current", _TAPMT_Join(Log), "the window on screen closes at once")
	AssertFalse(Older.destroy, "an older browser's record is not taken for it")
}
Test("action picker custody: a close never adopts another window's browser (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_Foreign))

_TAPMT_Owner(F) {
	global _ActPickWeb_Gui, _ActPickWeb_RetiredHosts, _ActPickWeb_SubscriptionOwner
	Log := [], Stale := _TAPMT_Record(Log, "stale"), Owner := _TAPMT_Record(Log, "owner")
	Stale.gui := Owner.gui, Stale.in_flight := true, Stale.retired := true
	_ActPickWeb_RetiredHosts := [Stale]
	_ActPickWeb_Gui := Owner.gui, _ActPickWeb_SubscriptionOwner := Owner
	AssertTrue(_ActPickWeb_Reset(false, , &Managed))
	AssertEqual(Owner, Managed, "the live record is the one retired")
	AssertTrue(Owner.retired)
	AssertTrue(Owner.closed, "its browser is closed")
}
Test("action picker custody: the live record wins over a waiting one (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_Owner))

_TAPMT_DiscoveryThrows(F) {
	global _ActPickWeb_Gui, _ActPickWeb_RetiredHosts, _ActPickWeb_SubscriptionOwner, _ActPickWeb_ProgramOwner
	global _ActPickWeb_ProgramDebt, _SharedDir
	Log := [], Other := _TAPMT_Record(Log, "other"), Record := _TAPMT_Record(Log, "record")
	Other.in_flight := true, Other.retired := true
	_ActPickWeb_RetiredHosts := [Other]
	_ActPickWeb_Gui := Record.gui, _ActPickWeb_SubscriptionOwner := Record
	Raw := FSReadUtf8ExactBounded(_SharedDir . "\shortcuts\data\actions\program_providers.json", 65536)
	Owner := ProgramProviderSession(Raw, Map("route", (*) => false, "identity", (*) => 0,
		"interpreter", (*) => 0, "list", (*) => 0, "retire", (*) => true))
	Broken(Self) {
		throw ValueError("retirement broke")
	}
	Owner.DefineProp("Invalidate", {Call: Broken})
	_ActPickWeb_ProgramOwner := Owner
	AssertThrows(() => _ActPickWeb_Reset())
	_ActPickWeb_ProgramDebt := []
	AssertEqual(2, _ActPickWeb_RetiredHosts.Length, "the browser is kept for a later close")
	AssertEqual(Record, _ActPickWeb_RetiredHosts[2])
	AssertTrue(Record.retired, "and its page is already refused")
}
Test("action picker custody: a failed discovery cleanup keeps the browser (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_DiscoveryThrows))

_TAPMT_Release(F) {
	global _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose
	Log := []
	_ActPickWeb_Controller := TAPMT_Drop(Log, "controller"), _ActPickWeb_WebView := TAPMT_Drop(Log, "view")
	_ActPickWeb_MsgSub := TAPMT_Drop(Log, "message"), _ActPickWeb_NavSub := TAPMT_Drop(Log, "navigation")
	_ActPickWeb_OnConfirm := TAPMT_Drop(Log, "confirm"), _ActPickWeb_AfterClose := TAPMT_Drop(Log, "after")
	AssertTrue(_ActPickWeb_Reset())
	Seen := _TAPMT_Join(Log)
	for Name in ["controller", "view", "message", "navigation", "confirm", "after"]
		AssertContains(Seen, Name . " free", "a release that can call out waits for the end of the bookkeeping")
}
Test("action picker custody: a reset releases outside its bookkeeping (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_Release))

_TAPMT_RetiredRelease(F) {
	global _ActPickWeb_RetiredHosts
	Log := [], Record := _TAPMT_Record(Log, "record")
	Record.controller := TAPMT_Drop(Log, "controller"), Record.view := TAPMT_Drop(Log, "view")
	Record.gui := TAPMT_Drop(Log, "window")
	_ActPickWeb_RetiredHosts := [Record]
	_ActPickWeb_RetryRetiredHosts()
	AssertEqual(0, _ActPickWeb_RetiredHosts.Length)
	for Name in ["controller", "view", "window"]
		AssertContains(_TAPMT_Join(Log), Name . " free")
}
Test("action picker custody: a retired browser is released outside its bookkeeping (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_RetiredRelease))

_TAPMT_Handle(F) {
	global _ActPickWeb_RetiredHosts
	Log := [], Record := _TAPMT_Record(Log, "record")
	Record.navigation := "handle", Record.message := "handle"
	Refused(Self) {
		throw OSError(5)
	}
	Record.controller.DefineProp("Close", {Call: Refused})
	_ActPickWeb_RetiredHosts := [Record]
	_ActPickWeb_RetryRetiredHosts()
	AssertEqual(0, Record.message)
	AssertEqual(0, Record.navigation, "both handles are dropped before the close that was refused")
}
Test("action picker custody: handles are dropped before the browser closes (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_Handle))

; Records whether each read or write of a record's field was uninterruptible.
_TAPMT_Watch(Record, Field, Seen) {
	Held := Map("value", Record.%Field%)
	Read(Self) {
		Seen.Push("read " . Field . " " . (A_IsCritical != 0))
		return Held["value"]
	}
	Write(Self, Value) {
		Seen.Push("write " . Field . " " . (A_IsCritical != 0))
		Held["value"] := Value
	}
	Record.DefineProp(Field, {Get: Read, Set: Write})
}

_TAPMT_Guarded(Seen, Entry) {
	AssertContains(_TAPMT_Join(Seen), Entry . " 1", Entry . " must not be interruptible")
}

_TAPMT_Atomic(F) {
	global _ActPickWeb_Gui, _ActPickWeb_RetiredHosts, _ActPickWeb_SubscriptionOwner, _ActPickWeb_ResetDone
	global _ActPickWeb_SessionEpoch
	Browser := TAPW_Browser(), Log := [], Seen := []
	Window := _TAPMT_Window(Log, "live")
	_ActPickWeb_Gui := Window
	try {
		Record := _ActPickWeb_BeginSubscriptions(_ActPickWeb_SessionEpoch, Window, Browser, Browser)
		_TAPMT_Watch(Record, "retired", Seen)
		_TAPMT_Watch(Record, "in_flight", Seen)
		_TAPMT_Watch(Record, "message", Seen)
		AssertTrue(_ActPickWeb_Subscribe(Record, "message", (*) => 0))
		_TAPMT_Guarded(Seen, "read retired")
		_TAPMT_Guarded(Seen, "write in_flight")
		_TAPMT_Guarded(Seen, "write message")

		Seen.Length := 0
		_TAPMT_Watch(Record, "destroy", Seen)
		AssertTrue(_ActPickWeb_Reset(true))
		_TAPMT_Guarded(Seen, "write destroy")
	} finally _ActPickWeb_Gui := 0

	Seen.Length := 0
	Retiring := _TAPMT_Record(Log, "retiring")
	_TAPMT_Watch(Retiring, "gui", Seen)
	_TAPMT_Watch(Retiring, "in_flight", Seen)
	_TAPMT_Watch(Retiring, "closing", Seen)
	Copies := []
	List := []
	List.DefineProp("Clone", {Call: (Self) => (Copies.Push(A_IsCritical != 0), Array(Self*))})
	_ActPickWeb_RetiredHosts := List
	_ActPickWeb_RetireSubscriptionHost(Retiring)
	AssertContains(Seen[1], "read gui 1", "a record is retired without interruption")
	AssertTrue(Copies[1], "the waiting list is copied without interruption")
	_TAPMT_Guarded(Seen, "read in_flight")
	_TAPMT_Guarded(Seen, "write closing")
	AssertFalse(InStr(_TAPMT_Join(Seen), "write closing 0"), "both writes of closing are guarded")
}
Test("action picker custody: browser bookkeeping cannot be interrupted (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_Atomic))

_TAPMT_LiveSubscribe(F) {
	global _ActPickWeb_Gui, _ActPickWeb_RetiredHosts, _ActPickWeb_SessionEpoch
	Browser := TAPW_Browser(), Log := [], Waiting := _TAPMT_Record(Log, "waiting")
	Waiting.retired := true
	Window := {}
	_ActPickWeb_Gui := Window
	try {
		Record := _ActPickWeb_BeginSubscriptions(_ActPickWeb_SessionEpoch, Window, Browser, Browser)
		_ActPickWeb_RetiredHosts := [Waiting]
		AssertTrue(_ActPickWeb_Subscribe(Record, "message", (*) => 0))
	} finally _ActPickWeb_Gui := 0
	AssertEqual(0, F.Logged("ERROR", "ERROR"), "a subscription that worked reports no failure")
	AssertEqual("", _TAPMT_Join(Log), "and leaves other waiting browsers to their own retry")
}
Test("action picker custody: a successful subscription is quiet (action-picker-ui-custody)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMT_LiveSubscribe))
