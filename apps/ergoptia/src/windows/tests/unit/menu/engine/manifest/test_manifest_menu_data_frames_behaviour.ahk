; tests/unit/menu/engine/manifest/test_manifest_menu_data_frames_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Data Frame Behaviour Tests
; DESCRIPTION:
; A provider's leaf published under its declared parent: what is drawn, what a
; refused declaration or a meddling provider leaves untouched, and how a menu
; build and a tray build take the frame. The menu fixture is the row data file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Data Frame =======
; =============================
; =============================

_MMFR_Root() {
	return Map("m", [Map("type", "command", "id", "c", "i18n", "k.title"), Map("type", "list", "id", "slot")],
		"frame", [Map("type", "---"), Map("type", "group", "id", "kids", "i18n", "k.amp")])
}

_MMFR_Binding(Provider) {
	return Map("manifest_key", "frame", "children_id", "kids", "provider", Provider)
}

_MMFR_LeafRows() {
	return [Map("label", "one", "action", (*) => 1), Map("label", "two", "action", (*) => 2, "checked", 1)]
}

_MMFR_Append(Root) {
	global _MenuDispatchCallbacks, _MenuPopulationBuilding
	AssertEqual(0, _MenuPopulationBuilding, "no tray build is under way")
	Target := Menu(), Target.Add("first", (*) => 0), Rows := _MMFR_LeafRows(), Was := A_IsCritical
	try {
		AssertEqual(1, MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(() => Rows), , , &Admitted))
		AssertTrue(Admitted)
		AssertEqual("first|-|R&&D/s|", _MMFX_Native(Target))
		Child := TrayMenuSubmenuHandle(Target.Handle, 2)
		AssertEqual(2, TrayMenuHandleItemCount(Child))
		AssertEqual("two", TrayMenuHandleItemText(Child, 1))
		AssertEqual(8, TrayMenuHandleItemState(Child, 1) & 8)
		AssertTrue(_MenuDispatchCallbacks[TrayMenuHandleItemId(Child, 0)] == Rows[1]["action"])
		Admitted := false
		AssertEqual(0, MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(() => 0), , , &Admitted))
		AssertTrue(Admitted, "a provider may skip its frame")
		AssertEqual(3, TrayMenuItemCount(Target))
		AssertEqual(Was, A_IsCritical, "the caller's critical state is given back")
	} finally {
		MenuDispatcher_PruneMenu(Target)
	}
}
Test("manifest frames: a provider's leaf is published under its declared parent",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFR_Append))

_MMFR_Refused(Root) {
	global _MenuDispatchCallbacks
	Target := Menu(), Target.Add("first", (*) => 0), Calls := {N: 0}
	Provider() {
		Calls.N += 1
		return _MMFR_LeafRows()
	}
	Before := _MenuDispatchCallbacks.Count
	Refuses(Key, Entry, Binding, Reason) {
		Admitted := true
		AssertEqual(0, MenuRenderer_AppendFrameData(Target, Key, Entry, Binding, , , &Admitted), Reason)
		AssertFalse(Admitted, Reason)
		AssertEqual("first|", _MMFX_Native(Target), Reason)
		AssertEqual(Before, _MenuDispatchCallbacks.Count, Reason)
	}
	Refuses("", "slot", _MMFR_Binding(Provider), "no menu key")
	Refuses("m", "", _MMFR_Binding(Provider), "no entry")
	Refuses("m", "c", _MMFR_Binding(Provider), "an entry that is no list")
	Refuses("m", "z", _MMFR_Binding(Provider), "an unknown entry")
	Refuses("absent", "slot", _MMFR_Binding(Provider), "an unknown menu")
	for Case_ in [["manifest_key", ""], ["manifest_key", "absent"], ["children_id", ""], ["children_id", "other"],
			["provider", "f"], ["extra", 1]] {
		Bad := _MMFR_Binding(Provider), Bad[Case_[1]] := Case_[2]
		Refuses("m", "slot", Bad, "a binding refused for its " . Case_[1])
	}
	Refuses("m", "slot", "binding", "a binding that is no record")
	Root["m"][2]["platforms"] := ["hs"]
	Refuses("m", "slot", _MMFR_Binding(Provider), "another platform's entry")
	Root["m"][2].Delete("platforms"), Root["m"].Push(Map("type", "list", "id", "slot"))
	Refuses("m", "slot", _MMFR_Binding(Provider), "an ambiguous entry")
	Root["m"].Pop()
	AssertEqual(0, Calls.N, "a refused declaration never asks its provider")
	for Data in ["rows", 1, [Map("label", "a")], [Map("label", "")]]
		Refuses("m", "slot", _MMFR_Binding(((D) => () => D)(Data)), "data in another shape")
	Withdraw() {
		Root["frame"] := Root["frame"].Clone()
		return _MMFR_LeafRows()
	}
	Refuses("m", "slot", _MMFR_Binding(Withdraw), "a provider that replaces its frame")
	Meddle() {
		Root["m"][2]["id"] := "moved"
		return _MMFR_LeafRows()
	}
	Refuses("m", "slot", _MMFR_Binding(Meddle), "a provider that changes the menu")
	Root["m"][2]["id"] := "slot"
	AssertEqual(1, MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(Provider), , , &Admitted), "repaired")
	MenuDispatcher_PruneMenu(Target)
}
Test("manifest frames: a refused frame leaves its menu and commands untouched",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFR_Refused))

_MMFR_Throwing(Root) {
	Target := Menu(), Target.Add("first", (*) => 0), Was := A_IsCritical, Message := ""
	try MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(_MMRD_Throw), , , &Admitted)
	catch as Failure
		Message := Failure.Message
	AssertEqual("the reader failed", Message, "the provider's own failure reaches the caller")
	AssertFalse(Admitted)
	AssertEqual("first|", _MMFX_Native(Target))
	AssertEqual(Was, A_IsCritical)
	Draws() {
		Target.Add("drawn by the provider", (*) => 0)
		return _MMFR_LeafRows()
	}
	AssertEqual(0, MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(Draws), , , &Admitted))
	AssertFalse(Admitted, "a provider cannot draw into its destination")
	AssertEqual("first|drawn by the provider|", _MMFX_Native(Target))
}
Test("manifest frames: a provider that fails or draws publishes nothing",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFR_Throwing))

_MMFR_Expected(Root) {
	Definition := Root["m"], Item := Definition[2], Binding := _MMFR_Binding(_MMFR_LeafRows)
	Bindings := Map("slot", Binding), Handlers := Map(), Providers := Map()
	Registered() => [_MR_ReasonedGroupSnapshot(Bindings), _MR_ReasonedGroupSnapshot(Handlers), _MR_ReasonedGroupSnapshot(Providers)]
	Append(Args*) {
		Target := Menu()
		Added := MenuRenderer_AppendFrameData(Target, "m", "slot", Binding, Args[1], Args[2], &Admitted, Args[3])
		MenuDispatcher_PruneMenu(Target)
		return Added
	}
	AssertEqual(1, Append(Definition, Item, Registered()))
	AssertEqual(0, Append(Definition.Clone(), Item, Registered()), "another definition than the build's")
	AssertEqual(0, Append(Definition, Definition[1], Registered()), "another row than the build's")
	AssertEqual(0, Append(Definition, Item, [1, 2, 3]))
	Short := Registered(), Short.Pop()
	AssertEqual(0, Append(Definition, Item, Short))
	Handlers["slot"] := (*) => 0
	AssertEqual(0, Append(Definition, Item, Registered()), "a handler competes for the entry")
	Handlers.Delete("slot"), Providers["slot"] := (*) => 0
	AssertEqual(0, Append(Definition, Item, Registered()), "a provider competes for the entry")
	Providers.Delete("slot"), Stale := Registered(), Providers["new"] := (*) => 0
	AssertEqual(0, Append(Definition, Item, Stale), "registrations changed since their capture")
	Bindings["slot"] := Binding.Clone()
	AssertEqual(0, Append(Definition, Item, Registered()), "another binding is registered")
}
Test("manifest frames: a build's frame holds to its captured registrations",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFR_Expected))

_MMFR_BuildFrames(Root) {
	Root["m"].InsertAt(2, Map("type", "---")), Root["m"].Push(Map("type", "---"), Map("type", "command", "id", "d", "i18n", "k.a"))
	Commands := Map("c", (*) => 0, "d", (*) => 0)
	Supplied := {Rows: _MMFR_LeafRows()}, Binding := _MMFR_Binding(() => Supplied.Rows)
	Built(Frames, Handlers := unset, Providers := unset) => _MMFX_Native(
		MenuRenderer_Build("m", "Cat", Handlers ?? Map(), , Providers ?? Map(), Commands, , , , Frames))
	AssertEqual("Title|-|R&&D/s|-|Aye|", Built(Map("slot", Binding)))
	Supplied.Rows := 0
	AssertEqual("Title|-|Aye|", Built(Map("slot", Binding)), "a skipped frame leaves one line between its neighbours")
	Supplied.Rows := "rows"
	AssertThrows(() => Built(Map("slot", Binding)), "a refused frame fails the build")
	Supplied.Rows := 0
	AssertThrows(() => Built(Map("slot", Binding), Map("slot", (*) => 0)))
	AssertThrows(() => Built(Map("slot", Binding), , Map("slot", (*) => 0)))
	AssertThrows(() => Built(Map("", Binding)))
	AssertThrows(() => Built(Map("slot", "binding")))
	AssertThrows(() => Built([Binding]))
	AssertThrows(() => Built(Map("c", Binding)), "a frame belongs to a list entry")
}
Test("manifest frames: a build publishes a registered frame in its entry's place",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFR_BuildFrames))

_MMFR_Replace(Root) {
	Target := Menu()
	Append(Rows) => MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(() => Rows), , , &Admitted)
	Root["frame"].RemoveAt(1)
	try {
		AssertEqual(1, Append(_MMFR_LeafRows()))
		First := TrayMenuSubmenuHandle(Target.Handle, 0)
		AssertEqual(1, Append([Map("label", "three", "action", (*) => 3)]))
		AssertEqual("R&&D/s|", _MMFX_Native(Target), "the same parent is replaced in place")
		AssertFalse(TrayMenuSubmenuHandle(Target.Handle, 0) == First)
		AssertEqual("three", TrayMenuHandleItemText(TrayMenuSubmenuHandle(Target.Handle, 0), 0))
	} finally MenuDispatcher_PruneMenu(Target)
	Plain := Menu(), Plain.Add("R&&D", (*) => 0)
	AssertEqual(0, MenuRenderer_AppendFrameData(Plain, "m", "slot", _MMFR_Binding(_MMFR_LeafRows), , , &Admitted))
	AssertFalse(Admitted, "a command of that name is not a parent to replace")
	AssertEqual("R&&D|", _MMFX_Native(Plain))
}
Test("manifest frames: a frame replaces its own previous parent only",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFR_Replace))

_MMFR_Deferred(Root) {
	global _MenuPopulationBuilding
	Saved := _MenuPopulationBuilding, Population := MenuPopulation(), Target := Menu()
	try {
		_MenuPopulationBuilding := Population
		Earlier := Menu(), Population.Fill(Earlier, _MMFR_LeafRows(), "x", 1)
		AssertEqual(1, MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(_MMFR_LeafRows), , , &Admitted))
		Child := TrayMenuSubmenuHandle(Target.Handle, 1)
		AssertEqual(1, TrayMenuHandleItemCount(Child), "the tray build draws the first row")
		AssertTrue(Population.Pending.Has(Child))
		AssertEqual(2, Population.Pending.Count)
		Tamper() {
			Population.Pending[Earlier.Handle].Depth := 5
			return _MMFR_LeafRows()
		}
		AssertEqual(0, MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(Tamper), , , &Admitted))
		AssertFalse(Admitted, "a provider cannot change another waiting leaf")
		AssertEqual(2, Population.Pending.Count)
		AssertEqual("-|R&&D/s|", _MMFX_Native(Target))
		_MenuPopulationBuilding := 1
		AssertEqual(0, MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(_MMFR_LeafRows), , , &Admitted))
	} finally {
		_MenuPopulationBuilding := Saved
		Population.Stop()
		MenuDispatcher_PruneMenu(Target)
	}
}
Test("manifest frames: a frame of a tray build waits with its other leaves",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFR_Deferred))
