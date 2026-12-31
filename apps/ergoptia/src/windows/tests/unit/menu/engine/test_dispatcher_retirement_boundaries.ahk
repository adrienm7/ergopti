; tests/unit/menu/engine/test_dispatcher_retirement_boundaries.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Retirement Boundary Tests
; DESCRIPTION:
; What a prune keeps when the tray cannot be read or a menu is empty, and what
; the terminal retirement of menu/engine/dispatcher.ahk reports when a menu
; changes owner, keeps its rows or the ledger is replaced under it.
; ==============================================================================

#Requires AutoHotkey v2.0

; Retires Root, then puts the click hook back. Returns the message of the failure, "" without one.
_DRT_Retire(Root) {
	try return _RRA_Message(() => MenuDispatcher_Shutdown(Root))
	finally OnMessage(0x0111, _OnMenuCommandWmCommand)
}

; Runs Body while a native menu's Delete runs Replacement instead.
_DRT_WithDelete(Replacement, Body) {
	Native := Menu.Prototype.GetOwnPropDesc("Delete")
	Menu.Prototype.DefineProp("Delete", {Call: Replacement})
	try return Body.Call()
	finally Menu.Prototype.DefineProp("Delete", Native)
}

_DRT_UnreadableTray(Menus) {
	global _MenuDispatchCallbacks
	Rebuilt := _DRB_Menu(Menus)
	_MenuDispatchCallbacks[424242] := 1
	for Descriptor in [{Get: (*) => _DRB_Throw("no tray")}, {Value: 0}] {
		A_TrayMenu.DefineProp("Handle", Descriptor)
		try MenuDispatcher_PruneMenu(Rebuilt)
		finally A_TrayMenu.DeleteProp("Handle")
		AssertTrue(_MenuDispatchCallbacks.Has(424242), "an unreadable tray says nothing about which rows are dead")
	}
	MenuDispatcher_PruneMenu(Rebuilt)
	AssertFalse(_MenuDispatchCallbacks.Has(424242), "a row without a registration is dropped once the tray is read")
}
Test("dispatcher retirement: a prune drops nothing while the tray cannot be read (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DRT_UnreadableTray))

_DRT_EmptyOwned(Menus) {
	global _MenuDispatchOwnerHandles
	Rebuilt := _DRB_Menu(Menus), Emptied := _DRB_Menu(Menus)
	RegisterMenuItem(Emptied, "row", (*) => 0)
	Emptied.Delete()
	MenuDispatcher_PruneMenu(Rebuilt)
	AssertTrue(_MenuDispatchOwnerHandles.Has(Emptied.Handle), "an emptied menu is still a living one")
}
Test("dispatcher retirement: a prune keeps an emptied menu in the ledger (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DRT_EmptyOwned))

_DRT_ReceiptReasons(Menus) {
	AssertEqual("A registered menu requires a native handle.", _RRA_Message(() => _MenuDispatchTrackOwner({Handle: 0})))
	Broken := _DRB_Menu(Menus)
	Broken.DefineProp(MENU_DISPATCH_OWNER_PROPERTY, {Value: "text"})
	AssertEqual("The registered menu lifetime receipt is invalid.", _RRA_Message(() => _MenuDispatchTrackOwner(Broken)))
	Foreign := _DRB_Menu(Menus)
	AssertEqual(false, _MenuDispatchResolveOwner(Foreign.Handle, 0), "a menu never registered has no owner to resolve")
	AssertEqual("Terminal menu retirement requires its owned root.", _DRT_Retire("tray"))
}
Test("dispatcher retirement: each refused receipt or root says why (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DRT_ReceiptReasons))

_DRT_ChangedOwner(Menus) {
	Root := _DRB_Menu(Menus), Detached := _DRB_Menu(Menus)
	RegisterMenuItem(Detached, "row", (*) => 0)
	Asked := {Count: 0}
	Real(Self, MenuObj) => Func.Prototype.Call.Call(Self, MenuObj)
	; The second reading of the detached menu's receipt finds another lifetime.
	Answer(Self, MenuObj) => MenuObj == Detached && ++Asked.Count > 1 ? {} : Real(Self, MenuObj)
	Message := _MWT_Override(_MenuDispatchOwnerReceipt, Answer, () => _DRT_Retire(Root))
	AssertEqual("A registered menu changed ownership during terminal retirement.", Message)
	AssertEqual(1, _MenuItemCount(Detached), "its rows are left to their new owner")
}
Test("dispatcher retirement: a menu that changed owner keeps its rows (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DRT_ChangedOwner))

_DRT_KeptRows(Menus) {
	Root := _DRB_Menu(Menus)
	RegisterMenuItem(Root, "row", (*) => 0)
	AssertEqual("A registered menu retained native rows during terminal retirement.",
		_DRT_WithDelete((*) => 0, () => _DRT_Retire(Root)))
	AssertTrue(_MenuDispatchOwnerHandles.Has(Root.Handle), "it stays in the ledger")
}
Test("dispatcher retirement: a menu that keeps its rows is reported (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DRT_KeptRows))

_DRT_FirstFailure(Menus) {
	global _MenuDispatchOwnerHandles
	Root := _DRB_Menu(Menus), Second := _DRB_Menu(Menus)
	RegisterMenuItem(Root, "row", (*) => 0)
	RegisterMenuItem(Second, "row", (*) => 0)
	Seen := []
	Refuse(*) {
		Seen.Push(1)
		throw Error("refusal " . Seen.Length)
	}
	AssertEqual("refusal 1", _DRT_WithDelete(Refuse, () => _DRT_Retire(Root)))
	AssertEqual(2, Seen.Length, "one refusal does not spare the other menus")
	Replace(*) {
		global _MenuDispatchOwnerHandles := Map()
		throw Error("refused with its ledger")
	}
	AssertEqual("refused with its ledger", _DRT_WithDelete(Replace, () => _DRT_Retire(Root)),
		"the first failure is the one reported")
}
Test("dispatcher retirement: every menu is tried and the first failure is reported (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DRT_FirstFailure))

_DRT_ReplacedLedger(Menus) {
	Root := _DRB_Menu(Menus)
	Replace(*) {
		global _MenuDispatchOwnerHandles := Map()
	}
	AssertEqual("The dispatch registry changed during terminal menu retirement.",
		_DRT_WithDelete(Replace, () => _DRT_Retire(Root)))
}
Test("dispatcher retirement: a ledger replaced under it is reported (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DRT_ReplacedLedger))
