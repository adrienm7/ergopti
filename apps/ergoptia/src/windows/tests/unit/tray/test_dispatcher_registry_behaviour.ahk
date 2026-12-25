; tests/unit/tray/test_dispatcher_registry_behaviour.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Registry Behaviour
; DESCRIPTION:
; The dispatcher's tables, driven on private native menus: reset and staged
; replacement, the prune's notion of a live id, owner receipts, terminal
; retirement, registration and native id discovery. Every test runs on private
; tables and restores the real ones.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Isolation fixture =======
; ====================================
; ====================================

; Runs one scenario on private dispatcher tables, so no registration of another
; test is pruned, retired or deleted by it, then puts the real tables back.
_DPR_Isolated(Scenario) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns
	global _MenuDispatchClickSequences, _MenuDispatchBypassedClicks, _MenuDispatchOwnerHandles
	Saved := [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns,
		_MenuDispatchClickSequences, _MenuDispatchBypassedClicks, _MenuDispatchOwnerHandles]
	_MenuDispatchCallbacks := Map(), _MenuDispatchLastFire := Map(), _MenuDispatchTokens := Map()
	_MenuDispatchCheckedFns := Map(), _MenuDispatchClickSequences := Map()
	_MenuDispatchBypassedClicks := Map(), _MenuDispatchOwnerHandles := Map()
	try Scenario.Call()
	finally {
		_MenuDispatchCallbacks := Saved[1], _MenuDispatchLastFire := Saved[2]
		_MenuDispatchTokens := Saved[3], _MenuDispatchCheckedFns := Saved[4]
		_MenuDispatchClickSequences := Saved[5], _MenuDispatchBypassedClicks := Saved[6]
		_MenuDispatchOwnerHandles := Saved[7]
	}
}

; Puts one entry for ItemId in every per-item dispatcher table.
_DPR_Seed(ItemId) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns
	global _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	_MenuDispatchCallbacks[ItemId] := _DPR_Nothing
	_MenuDispatchLastFire[ItemId] := 1
	_MenuDispatchTokens[ItemId] := 1
	_MenuDispatchCheckedFns[ItemId] := {Token: 1, Fn: _DPR_Nothing}
	_MenuDispatchClickSequences[ItemId] := 1
	_MenuDispatchBypassedClicks[ItemId] := 1
}

_DPR_Tracked(ItemId) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns
	global _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	Count := 0
	for Table in [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens,
			_MenuDispatchCheckedFns, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks]
		Count += Table.Has(ItemId) ? 1 : 0
	return Count
}

_DPR_Nothing(*) {
}

_DPR_Other(*) {
}

; Appends a native row with a chosen command id, which Menu.Add cannot choose.
_DPR_Append(Owner, Id, Text, Flags := 0) {
	Assert(DllCall("AppendMenuW", "ptr", Owner.Handle, "uint", Flags, "uptr", Id, "str", Text), "native row appended")
}

_DPR_RowCount(Handle) {
	return DllCall("GetMenuItemCount", "ptr", Handle, "int")
}





; ========================================
; ========================================
; ======= 2/ Reset and replacement =======
; ========================================
; ========================================

_DPR_ResetScenario() {
	global _MenuDispatcherEpoch, _MenuDispatchOwnerHandles
	_DPR_Seed(4001)
	_MenuDispatchOwnerHandles[123] := {}
	Epoch := _MenuDispatcherEpoch
	MenuDispatcher_Reset()
	AssertEqual(Epoch + 1, _MenuDispatcherEpoch, "a reset retires the retry epoch")
	AssertEqual(0, _DPR_Tracked(4001), "no per-item table keeps a reset id")
	AssertEqual(0, _MenuDispatchOwnerHandles.Count, "the ownership set is dropped with the entries")
}
Test("menu_dispatcher behaviour: reset empties every table and advances the epoch",
	_DPR_Isolated.Bind(_DPR_ResetScenario))

_DPR_ReplacementScenario() {
	global _MenuDispatcherEpoch, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	global _MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchLastFire, _MenuDispatchCheckedFns
	_DPR_Seed(4002)
	Epoch := _MenuDispatcherEpoch
	MenuDispatcher_BeginReplacement()
	AssertEqual(Epoch + 1, _MenuDispatcherEpoch, "a staged replacement retires pending retries")
	AssertEqual(0, _MenuDispatchClickSequences.Count, "click sequences restart")
	AssertEqual(0, _MenuDispatchBypassedClicks.Count, "bypass receipts restart with them")
	for Table in [_MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchLastFire, _MenuDispatchCheckedFns]
		AssertTrue(Table.Has(4002), "detached registrations survive a staged replacement")
}
Test("menu_dispatcher behaviour: a staged replacement keeps registrations and drops click history",
	_DPR_Isolated.Bind(_DPR_ReplacementScenario))





; ==========================
; ==========================
; ======= 3/ Pruning =======
; ==========================
; ==========================

_DPR_PruneScenario() {
	global _MenuDispatchOwnerHandles
	Pruned := Menu(), Detached := Menu(), Child := Menu(), Grandchild := Menu()
	TrayRow := "_DPR tray row"
	A_TrayMenu.Add(TrayRow, _DPR_Nothing)
	try {
		TrayId := _MenuItemIdAtPosition(A_TrayMenu, _DPR_RowCount(A_TrayMenu.Handle) - 1)
		_DPR_Append(Pruned, 4101, "kept here")
		_DPR_Append(Grandchild, 4102, "two levels down")
		Child.Add("deeper", Grandchild)
		Detached.Add("nested", Child)
		_DPR_Append(Detached, 4103, "detached owner row")
		_MenuDispatchTrackOwner(Detached)
		_MenuDispatchOwnerHandles[0x7FFFFFF1] := {}
		for Id in [4101, 4102, 4103, TrayId, 4199]
			_DPR_Seed(Id)

		MenuDispatcher_PruneMenu(Pruned)

		AssertEqual(6, _DPR_Tracked(4101), "a row of the pruned menu stays in all tables")
		AssertEqual(6, _DPR_Tracked(TrayId), "a row on the tray stays")
		AssertEqual(6, _DPR_Tracked(4103), "a row of a detached registered menu stays")
		AssertEqual(6, _DPR_Tracked(4102), "a row two submenus below a detached owner stays")
		AssertEqual(0, _DPR_Tracked(4199), "an id no menu holds leaves every table")
		AssertFalse(_MenuDispatchOwnerHandles.Has(0x7FFFFFF1), "a released owner handle is forgotten")
		AssertTrue(_MenuDispatchOwnerHandles.Has(Detached.Handle), "a live owner handle is kept")
	} finally {
		A_TrayMenu.Delete(TrayRow)
	}
}
Test("menu_dispatcher behaviour: a prune drops only ids that no tray or owned menu holds",
	_DPR_Isolated.Bind(_DPR_PruneScenario))

_DPR_CollectScenario() {
	Root := Menu(), Sub := Menu()
	_DPR_Append(Root, 4201, "leaf")
	_DPR_Append(Root, 0, "", 0x800)
	Root.Add("branch", Sub)
	_DPR_Append(Sub, 4202, "nested leaf")
	Live := Map()
	_MenuDispatchCollectLiveIds(Root.Handle, Live, Map())
	AssertTrue(Live.Has(4201) && Live.Has(4202), "both depths are collected")
	AssertEqual(2, Live.Count, "a separator and a submenu row carry no command id")
	Skipped := Map()
	_MenuDispatchCollectLiveIds(Root.Handle, Skipped, Map(Root.Handle, true))
	AssertEqual(0, Skipped.Count, "an already visited handle is not walked again")
}
Test("menu_dispatcher behaviour: the live walk collects command ids once per menu", _DPR_CollectScenario)





; =====================================
; =====================================
; ======= 4/ Ownership receipts =======
; =====================================
; =====================================

_DPR_OwnerScenario() {
	global _MenuDispatchOwnerHandles, MENU_DISPATCH_OWNER_PROPERTY
	Owned := Menu()
	_DPR_Append(Owned, 4301, "row")
	AssertEqual(false, _MenuDispatchOwnerReceipt(Owned), "an unregistered menu has no receipt")
	_MenuDispatchTrackOwner(Owned)
	Receipt := _MenuDispatchOwnerHandles[Owned.Handle]
	Assert(Receipt is Object, "the registry holds an opaque receipt")
	_MenuDispatchTrackOwner(Owned)
	Assert(_MenuDispatchOwnerHandles[Owned.Handle] == Receipt, "a second registration keeps the same receipt")
	Assert(_MenuDispatchResolveOwner(Owned.Handle, Receipt) == Owned, "the live menu resolves by its receipt")
	AssertEqual(false, _MenuDispatchResolveOwner(Owned.Handle, {}), "another receipt does not resolve it")
	AssertEqual(false, _MenuDispatchResolveOwner(Owned.Handle, 0), "a non-object receipt resolves nothing")
	AssertEqual(false, _MenuDispatchResolveOwner(0x7FFFFFF3, Receipt), "a dead handle resolves nothing")
	Forged := Menu()
	Forged.DefineProp(MENU_DISPATCH_OWNER_PROPERTY, {Get: (*) => Receipt})
	AssertEqual(false, _MenuDispatchOwnerReceipt(Forged), "a getter is never invoked as a receipt")
	AssertThrows(() => _MenuDispatchTrackOwner(Forged), "a menu with an invalid receipt is refused")
	AssertFalse(_MenuDispatchOwnerHandles.Has(Forged.Handle), "the refused menu is not recorded")
	AssertThrows(() => _MenuDispatchTrackOwner({Handle: 0}), "a menu without a native handle is refused")
}
Test("menu_dispatcher behaviour: owner receipts authenticate the registered menu only",
	_DPR_Isolated.Bind(_DPR_OwnerScenario))





; ======================================
; ======================================
; ======= 5/ Terminal retirement =======
; ======================================
; ======================================

_DPR_ShutdownScenario() {
	global _MenuDispatchOwnerHandles, _MenuDispatchCallbacks, _MenuDispatchClickSequences, _MenuDispatchTokens
	Root := Menu(), Owned := Menu(), Foreign := Menu()
	RegisterMenuItem(Root, "root row", _DPR_Nothing)
	RegisterMenuItem(Owned, "owned row", _DPR_Nothing)
	_DPR_Append(Foreign, 4401, "not ours")
	_MenuDispatchOwnerHandles[Foreign.Handle] := {}
	Probe := 40123
	_MenuDispatchCallbacks[Probe] := _DPR_Nothing
	_MenuDispatchTokens[Probe] := 7
	PreviousCritical := A_IsCritical
	try {
		MenuDispatcher_Shutdown(Root)
		AssertEqual(0, _DPR_RowCount(Root.Handle), "the owned root loses its rows")
		AssertEqual(0, _DPR_RowCount(Owned.Handle), "a registered detached menu loses its rows")
		AssertEqual(1, _DPR_RowCount(Foreign.Handle), "an unauthenticated menu is never emptied")
		AssertEqual(0, _MenuDispatchOwnerHandles.Count, "the registry ends empty")
		AssertEqual(0, _MenuDispatchCallbacks.Count, "the rows' registrations are pruned")
		AssertEqual(PreviousCritical, A_IsCritical, "the caller's criticality is restored")

		_MenuDispatchTokens[Probe] := 7
		_MenuDispatchCallbacks[Probe] := _DPR_Nothing
		DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", 0x111, "ptr", Probe, "ptr", 0)
		AssertFalse(_MenuDispatchClickSequences.Has(Probe), "the WM_COMMAND hook is removed by shutdown")
		_MenuDispatcherInit()
		DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", 0x111, "ptr", Probe, "ptr", 0)
		AssertEqual(1, _MenuDispatchClickSequences.Get(Probe, 0), "initialisation installs the hook")
		; The retry armed by that click finds no registration once the tables are swapped back.
		_MenuDispatchTokens.Delete(Probe)
	} finally {
		_MenuDispatcherInit()
	}
}
Test("menu_dispatcher behaviour: shutdown empties owned menus, unhooks, and spares foreign ones",
	_DPR_Isolated.Bind(_DPR_ShutdownScenario))

_DPR_ShutdownRefusesNonMenu() {
	PreviousCritical := A_IsCritical
	try {
		AssertThrows(() => MenuDispatcher_Shutdown({Handle: 1}), "only a Menu root is retired")
		AssertEqual(PreviousCritical, A_IsCritical, "a refused shutdown restores criticality")
	} finally {
		_MenuDispatcherInit()
	}
}
Test("menu_dispatcher behaviour: shutdown refuses a root that is not a menu",
	_DPR_Isolated.Bind(_DPR_ShutdownRefusesNonMenu))





; ===============================
; ===============================
; ======= 6/ Registration =======
; ===============================
; ===============================

_DPR_RegisterScenario() {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns
	global _MenuDispatchTokenCounter, _MenuDispatchOwnerHandles
	Owner := Menu()
	Counter := _MenuDispatchTokenCounter
	AssertEqual(1, RegisterMenuItem(Owner, "first", _DPR_Nothing, "", _DPR_Other))
	Id := _MenuItemIdAtPosition(Owner, 0)
	AssertEqual(Counter + 1, _MenuDispatchTokens[Id], "each registration takes the next token")
	Assert(_MenuDispatchCallbacks[Id] == _DPR_Nothing, "the user callback is recorded, not the wrapper")
	AssertEqual(0, _MenuDispatchLastFire[Id], "a new row has never fired")
	Assert(_MenuDispatchCheckedFns[Id].Fn == _DPR_Other, "the checkmark predicate is recorded")
	AssertEqual(Counter + 1, _MenuDispatchCheckedFns[Id].Token, "the predicate is fenced by the token")
	Assert(_MenuDispatchOwnerHandles.Has(Owner.Handle), "the owning menu is recorded")

	Assert(_MenuDispatchCheckedFnOf(Id, Counter + 1) == _DPR_Other, "the live token reads the predicate")
	AssertEqual(0, _MenuDispatchCheckedFnOf(Id, Counter), "a stale token reads none")
	AssertEqual(0, _MenuDispatchCheckedFnOf(Id + 9999, Counter + 1), "an unknown id reads none")

	AssertEqual(1, RegisterMenuItem(Owner, "first", _DPR_Other), "re-registering updates the row")
	AssertEqual(Counter + 2, _MenuDispatchTokens[Id], "the update takes a new token")
	AssertFalse(_MenuDispatchCheckedFns.Has(Id), "a plain re-registration drops the old predicate")

	AssertThrows(() => RegisterMenuItem(Owner, "bad identity", _DPR_Nothing, 5), "a replay identity is a String")
	AssertThrows(() => RegisterMenuItem(Owner, "bad predicate", _DPR_Nothing, "", 1), "1 is no predicate")
	AssertThrows(() => RegisterMenuItem(Owner, "bad text", _DPR_Nothing, "", "x"), "text is no predicate")
	AssertEqual(1, _DPR_RowCount(Owner.Handle), "a refused registration adds no row")
}
Test("menu_dispatcher behaviour: registration records callback, token and predicate",
	_DPR_Isolated.Bind(_DPR_RegisterScenario))

_DPR_RefuseAdd(*) {
	throw Error("refused")
}

_DPR_AcceptAdd(*) {
}

_DPR_UnresolvableScenario() {
	global _MenuDispatchCallbacks, _MenuDispatchTokenCounter
	Counter := _MenuDispatchTokenCounter
	Refusing := {Handle: 0}
	Refusing.DefineProp("Add", {Call: _DPR_RefuseAdd})
	AssertEqual(0, RegisterMenuItem(Refusing, "row", _DPR_Nothing), "a failed Add is reported")
	Blind := {Handle: 0}
	Blind.DefineProp("Add", {Call: _DPR_AcceptAdd})
	AssertEqual(0, RegisterMenuItem(Blind, "row", _DPR_Nothing), "an unresolvable id degrades to native dispatch")
	AssertEqual(0, _MenuDispatchCallbacks.Count, "neither row is tracked")
	AssertEqual(Counter, _MenuDispatchTokenCounter, "no token is spent")
}
Test("menu_dispatcher behaviour: a row that cannot be added or identified is not tracked",
	_DPR_Isolated.Bind(_DPR_UnresolvableScenario))

_DPR_InsertScenario() {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchTokenCounter
	global _MenuDispatchOwnerHandles
	Owner := Menu()
	Owner.Add("alpha", _DPR_Nothing)
	Owner.Add("omega", _DPR_Nothing)
	Counter := _MenuDispatchTokenCounter
	AssertEqual(1, RegisterMenuItemInsert(Owner, "2&", "middle", _DPR_Other))
	Middle := _MenuItemIdAtPosition(Owner, 1)
	Assert(_MenuDispatchCallbacks[Middle] == _DPR_Other, "the positional insert binds the inserted row")
	AssertEqual(1, _MenuDispatchCallbacks.Count, "no neighbour is bound")
	AssertEqual(Counter + 1, _MenuDispatchTokens[Middle])
	AssertEqual(0, _MenuDispatchLastFire[Middle])
	Assert(_MenuDispatchOwnerHandles.Has(Owner.Handle), "an insert records the owning menu")

	AssertEqual(1, RegisterMenuItemInsert(Owner, "omega", "before omega", _DPR_Nothing))
	Named := _MenuItemIdAtPosition(Owner, 2)
	Assert(_MenuDispatchCallbacks[Named] == _DPR_Nothing, "a named insert binds by its unique label")
	Assert(_MenuDispatchCallbacks[Middle] == _DPR_Other, "the earlier insert keeps its callback")

	AssertEqual(0, RegisterMenuItemInsert(Owner, "no such row", "lost", _DPR_Nothing), "a failed insert is reported")
	AssertThrows(() => RegisterMenuItemInsert(Owner, "1&", "x", _DPR_Nothing, 5), "a replay identity is a String")
	AssertEqual(2, _MenuDispatchCallbacks.Count, "neither failure tracks a row")
	AssertEqual(4, _DPR_RowCount(Owner.Handle))
}
Test("menu_dispatcher behaviour: an inserted row is bound by position or unique label",
	_DPR_Isolated.Bind(_DPR_InsertScenario))





; ======================================
; ======================================
; ======= 7/ Native id discovery =======
; ======================================
; ======================================

_DPR_PositionParsing() {
	AssertEqual(1, _ParseInsertPosition("1&"))
	AssertEqual(12, _ParseInsertPosition("12&"))
	for Text in ["0&", "&1", "1", "1&x", "x1&", "omega", ""]
		AssertEqual(0, _ParseInsertPosition(Text), "'" . Text . "' names no position")
	AssertEqual(0, _ParseInsertPosition(3), "a number is not the N& notation")
}
Test("menu_dispatcher behaviour: only the N& notation yields an insert position", _DPR_PositionParsing)

_DPR_IdLookup() {
	Owner := Menu(), Sub := Menu()
	_DPR_Append(Owner, 4501, "one")
	_DPR_Append(Owner, 4502, "two")
	Owner.Add("branch", Sub)
	AssertEqual(4501, _MenuItemIdAtPosition(Owner, 0))
	AssertEqual(4502, _MenuItemIdAtPosition(Owner, 1))
	AssertEqual(0, _MenuItemIdAtPosition(Owner, 2), "a submenu row has no command id")
	AssertEqual(0, _MenuItemIdAtPosition(Owner, 3), "one past the end")
	AssertEqual(0, _MenuItemIdAtPosition(Owner, -1), "before the start")
	AssertEqual(0, _MenuItemIdAtPosition({Handle: 0}, 0), "no handle")
	AssertEqual(0, _MenuItemIdAtPosition({}, 0), "no Handle property")
	AssertEqual(3, _MenuItemCount(Owner))
	AssertEqual(-1, _MenuItemCount({Handle: 0}))
	AssertEqual(-1, _MenuItemCount({}))

	AssertEqual(4502, _FindUniqueMenuItemIdByName(Owner, "two"))
	AssertEqual(0, _FindUniqueMenuItemIdByName(Owner, "TWO"), "the label match is exact")
	AssertEqual(0, _FindUniqueMenuItemIdByName(Owner, "absent"))
	AssertEqual(0, _FindUniqueMenuItemIdByName(Owner, "branch"), "a submenu row has no command id")
	_DPR_Append(Owner, 4503, "one")
	AssertEqual(0, _FindUniqueMenuItemIdByName(Owner, "one"), "a label carried twice is ambiguous")
	AssertEqual(0, _FindUniqueMenuItemIdByName({Handle: 0}, "one"))
}
Test("menu_dispatcher behaviour: ids are found by position, or by a label carried once", _DPR_IdLookup)
