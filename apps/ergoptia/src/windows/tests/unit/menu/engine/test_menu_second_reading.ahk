; tests/unit/menu/engine/test_menu_second_reading.ahk

; ==============================================================================
; MODULE: Menu Engine Second Reading Tests
; DESCRIPTION:
; Differences a second reader found in the menu engine: rows bound by their
; place in an empty menu, calls that ask nothing useless, and what the sealed
; rows, the prewarm and the manifest paths answer at their edges.
; ==============================================================================

#Requires AutoHotkey v2.0

_MSR_Places(Menus) {
	Empty := _DRB_Menu(Menus)
	; The native row gets another caption than the one asked, as a menu that rewrites it would give.
	Host := {Handle: Empty.Handle}
	Host.DefineProp("Add", {Call: (Self, Name, Fn) => Empty.Add("rewritten", Fn)})
	AssertEqual(1, RegisterMenuItem(Host, "asked", (*) => 0), "the first row of an empty menu is bound by its place")
	AssertEqual(0, _MenuItemIdAtPosition(Empty, 4294967296), "an index past every menu is not cut to its low half")
	AssertEqual(0, _MenuItemIdAtPosition(Empty, -4294967296))
	Seen := Map()
	_MenuDispatchCollectLiveIds(Empty.Handle, Map(), Seen)
	AssertEqual(1, Seen.Count, "a menu without a submenu names itself alone")
	Named := _DRB_Menu(Menus)
	RegisterMenuItem(Named, "Last", (*) => 0)
	AssertEqual(0, _PBB_Calls(_MenuItemIdAtPosition, () => RegisterMenuItemInsert(Named, "Last", "New", (*) => 0)).Length,
		"a row placed before a caption asks for no position")
}
Test("menu second reading: a row is bound where it really is (menu-second-reading)",
	(*) => _DRB_Isolated(_MSR_Places))

_MSR_Handles(Menus) {
	global _MenuDispatchCallbacks, _MenuDispatchOwnerHandles
	_MenuDispatchCallbacks[424242] := 1
	MenuDispatcher_PruneMenu({Handle: ""})
	AssertFalse(_MenuDispatchCallbacks.Has(424242), "a menu without a handle still lets the others be read")
	Row := _DCB_Row(Menus, (*) => 0, () => false)
	AssertEqual(1, _MWT_Override(TrayMenuHandleItemState, (*) => 0x8,
		() => _MenuDispatchClickRegistration(Row.ItemId, Row.Token, ["row", 0, Row.Menu]).Desired),
		"position 0 names no row to read")
	Root := _DRB_Menu(Menus)
	_MenuDispatchOwnerHandles[777] := {}
	Resolve(Self, Handle, Receipt) => (_MenuDispatchOwnerHandles.Has(Handle) && _MenuDispatchOwnerHandles.Delete(Handle), false)
	AssertEqual("", _MWT_Override(_MenuDispatchResolveOwner, Resolve, () => _DRT_Retire(Root)),
		"an entry that left the ledger meanwhile is not removed twice")
}
Test("menu second reading: a missing handle, row or entry is passed over (menu-second-reading)",
	(*) => _DRB_Isolated(_MSR_Handles))

_MSR_Sealed() {
	Ticket := MenuSealedRows([Map("label", "a")])
	AssertEqual(0, _MenuSealedRows_Store("slice", Ticket, 1).Length, "a slice without an end is empty")
	AssertThrows(() => _MenuSealedRows_Store("slice", Ticket), "one without a start has no first row")
	AssertEqual(true, _MenuSealedRows_Store("drop", Ticket))
	AssertEqual(true, _MenuSealedRows_Store("put", Ticket, [Map("label", "b")]), "a dropped store can be written again")
	AssertEqual("b", MenuSealedRows_Slice(Ticket, 1, 1)[1]["label"])
}
Test("menu second reading: a sealed store answers each operation (menu-second-reading)", _MSR_Sealed)

_MSR_Prewarm(State) {
	global _MenuDeferredChildren
	Owner := MenuPopulation()
	Leaf := Owner.Create(_PEB_Rows(), "msr", 1)
	Owner.Start()
	_MenuDeferredChildren[Leaf.Handle] := {MenuObj: Leaf, BuildFn: (*) => Owner.Pending.Clear(), ListId: "msr", Busy: false}
	Armed := _PBB_Calls(SetTimer, () => Owner.Pump())
	AssertEqual(0, Armed.Length, "a pump that left nothing pending arms no other")
	Owner.Stop()
	Rows := _PEB_Rows()
	Unnamed := Owner.Create(Rows, "msr", 1)
	for Identity in ["msr/other", "mutated"] {
		Owner.CompleteReplayIdentity(Identity)
		AssertEqual(1, _MenuItemCount(Unnamed), "a row without an identity is never the one asked")
	}
}
Test("menu second reading: the prewarm draws only what is asked and left (menu-second-reading)",
	(*) => _PBB_Run(_MSR_Prewarm))

_MSR_Paths() {
	global FEATURES_MANIFEST
	FEATURES_MANIFEST["features"][2]["default"][""] := 7
	AssertEqual(7, ManifestValueFor("s.b.", "default"), "a trailing dot names the empty key of its table")
	AssertEqual(false, ManifestDynamicEntry("s.a.", ["s", "dyn", "x"]), "a path below a declared setting is not dynamic")
}
Test("menu second reading: a trailing dot stays in its path (menu-second-reading)", (*) => _TMRA_With(_MSR_Paths))
