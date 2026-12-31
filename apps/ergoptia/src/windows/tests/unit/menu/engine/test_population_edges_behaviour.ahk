; tests/unit/menu/engine/test_population_edges_behaviour.ahk

; ==============================================================================
; MODULE: Menu Population Edge Tests
; DESCRIPTION:
; Re-arming a submenu, the lines and counters of a deferred build and of a leaf
; completion, row limits, entry-driven completion and what publication, resume
; and shutdown keep (menu/engine/population.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

_PEB_Counted(Name) {
	return _PerfCountersOwner().Counts.Get(Name, 0)
}

_PEB_Rows(Count := 3) {
	Rows := []
	loop Count
		Rows.Push(Map("label", "Row " . A_Index, "action", (*) => 0))
	return Rows
}

; Runs Body where a deferred build can sample its probe: a host without one of
; the process counters answers zeros, so the build itself is still exercised.
_PEB_Sampling(Body) {
	try {
		ProcessThreadCycles()
		ProcessProbeCounters()
		Body.Call()
		return
	} catch OSError {
	}
	AssertFalse(ProcessProbeCounters.HasOwnProp("Call") || ProcessThreadCycles.HasOwnProp("Call"),
		"no foreign observer is replaced")
	ProcessProbeCounters.DefineProp("Call", {Call: (*) => [0, 0, 0, 0, 0, 0, 0]})
	ProcessThreadCycles.DefineProp("Call", {Call: (*) => 0})
	try Body.Call()
	finally {
		ProcessProbeCounters.DeleteProp("Call")
		ProcessThreadCycles.DeleteProp("Call")
	}
}

_PEB_Create() {
	global _MenuDeferredChildren
	AssertThrows(() => MenuDeferred_Create("x", "list"), "a builder is callable")
	Build := (Target) => Target.Add("row", (*) => 0)
	Child := MenuDeferred_Create(Build, "peb_list")
	Entry := _MenuDeferredChildren[Child.Handle]
	AssertTrue(Entry.MenuObj == Child && Entry.BuildFn == Build)
	AssertEqual("peb_list", Entry.ListId)
	AssertFalse(Entry.Busy)
	AssertEqual(t("common.loading"), _MDC_FirstCaption(Child))
	Kept := Menu()
	Kept.Add("old", (*) => 0)
	AssertThrows(() => MenuDeferred_Rearm({}, Build, "x"), "only a native menu is re-armed")
	AssertThrows(() => MenuDeferred_Rearm(Kept, "x", "x"))
	AssertFalse(MenuDeferred_Rearm(Child, (*) => 0, "other"), "a waiting submenu keeps its builder")
	AssertTrue(_MenuDeferredChildren[Child.Handle].BuildFn == Build)
	AssertTrue(MenuDeferred_Rearm(Kept, Build, "again"))
	AssertEqual(1, TrayMenuItemCount(Kept))
	AssertEqual(t("common.loading"), _MDC_FirstCaption(Kept))
	AssertEqual("again", _MenuDeferredChildren[Kept.Handle].ListId)
	AssertTrue(MenuDeferred_Build(Kept.Handle))
	AssertEqual("row", _MDC_FirstCaption(Kept))
	AssertFalse(MenuDeferred_Build(999999), "an unknown handle builds nothing")
}
Test("menu population edges: a submenu is deferred and re-armed with its own builder",
	(*) => _PEB_Sampling(() => _MDC_Run(_PEB_Create)))

; The dictionary says at every start which languages wait for their words: only
; the submenu that shows them is built again, never the tray.
_PEB_Stale() {
	global _TrayRootRequestedGeneration, _MenuDeferredLatest
	State := {Open: false, Later: [], Row: "one"}
	Say(List) => MenuDeferred_Stale(List, () => State.Open, (Fn, DelayMs) => State.Later.Push([Fn, DelayMs]))
	AssertFalse(Say("peb_never"), "a list that was never published has nothing to build again")
	Retired := MenuDeferred_Create((Target) => Target.Add("retired", (*) => 0), "peb_stale")
	Child := MenuDeferred_Create((Target) => Target.Add(State.Row, (*) => 0), "peb_stale")
	try {
		AssertFalse(Say("peb_stale"), "a submenu that waits for its first open is left to it")
		AssertTrue(MenuDeferred_Build(Child.Handle))
		Before := _TrayRootRequestedGeneration
		State.Row := "two", State.Open := true
		AssertFalse(Say("peb_stale"))
		AssertEqual("one", _MDC_FirstCaption(Child), "an open menu keeps its rows")
		AssertEqual(1, State.Later.Length)
		AssertEqual(TimingsGet("ui", "menu_badge_close_poll_ms"), State.Later[1][2])
		State.Open := false
		AssertTrue(State.Later[1][1].Call(), "it is armed once the menu has closed")
		AssertEqual(t("common.loading"), _MDC_FirstCaption(Child))
		AssertTrue(MenuDeferred_Build(Child.Handle))
		AssertEqual("two", _MDC_FirstCaption(Child), "its next open draws what is true then")
		AssertEqual(t("common.loading"), _MDC_FirstCaption(Retired), "the submenu it replaced is left alone")
		AssertEqual(Before, _TrayRootRequestedGeneration, "the tray is not built again")
	} finally _MenuDeferredLatest.Delete("peb_stale")
}
Test("menu population edges: a stale submenu is built again at its next open, alone (computers-joined)",
	(*) => _PEB_Sampling(() => _MDC_Run(_PEB_Stale)))

_PEB_BuildAccounting() {
	Build := (Target) => Target.Add("row", (*) => 0)
	Child := MenuDeferred_Create(Build, "peb_counted")
	Runs := _PEB_Counted("menu.deferred_open_runs.peb_counted")
	Us := _PEB_Counted("menu.deferred_open_us.peb_counted")
	Lines := _DRB_Logged(() => MenuDeferred_Build(Child.Handle, "peb reason"))
	AssertEqual(1, _DRB_Count(Lines, "Deferred submenu 'peb_counted' build started for peb reason."))
	AssertEqual(1, _DRB_Count(Lines, "row(s), for peb reason (menu " . Child.Handle . ")."))
	AssertEqual(1, _DRB_Count(Lines, "thread cycle(s) for 1 row(s)"))
	AssertEqual(1, _DRB_Count(Lines, "Deferred submenu 'peb_counted' probe: started "))
	AssertEqual(Runs + 1, _PEB_Counted("menu.deferred_open_runs.peb_counted"))
	AssertTrue(_PEB_Counted("menu.deferred_open_us.peb_counted") > Us, "the open's duration is added")
	Failing := MenuDeferred_Create((*) => _DRB_Throw("no rows"), "peb_failing")
	Lines := _DRB_Logged(() => AssertThrows(() => MenuDeferred_Build(Failing.Handle, "why")))
	AssertEqual(1, _DRB_Count(Lines, "Deferred submenu 'peb_failing' could not be built for why: no rows."))
	AssertEqual(1, _PEB_Counted("menu.deferred_open_runs.peb_failing"), "a failed open is still counted")
}
Test("menu population edges: a deferred build logs its reason, menu and counters",
	(*) => _PEB_Sampling(() => _MDC_Run(_PEB_BuildAccounting)))

_PEB_CompleteAccounting() {
	Owner := MenuPopulation()
	Leaf := Owner.Create(_PEB_Rows(4), "peb_leaf", 1)
	try {
		AssertThrows(() => Owner.Complete(Leaf.Handle, "x", 0, -1), "a row limit is not negative")
		AssertThrows(() => Owner.Complete(Leaf.Handle, "x", 0, "2"))
		AssertFalse(Owner.Complete(999999))
		Fore := _PEB_Counted("menu.leaf_foreground"), Back := _PEB_Counted("menu.leaf_background")
		Total := _PEB_Counted("menu.leaf_rows")
		BackRuns := _PEB_Counted("menu.leaf_background_runs.peb_leaf")
		OpenRuns := _PEB_Counted("menu.leaf_open_runs.peb_leaf")
		AssertTrue(Owner.Complete(Leaf.Handle, "background", 0, 2))
		AssertEqual(3, _MenuItemCount(Leaf), "one seeded row and a batch of two")
		AssertEqual(Back + 1, _PEB_Counted("menu.leaf_background"))
		AssertEqual(Fore, _PEB_Counted("menu.leaf_foreground"))
		AssertEqual(Total + 2, _PEB_Counted("menu.leaf_rows"))
		AssertEqual(BackRuns + 1, _PEB_Counted("menu.leaf_background_runs.peb_leaf"))
		AssertEqual(OpenRuns, _PEB_Counted("menu.leaf_open_runs.peb_leaf"))
		AssertFalse(Owner.Pending[Leaf.Handle].Busy)
		Lines := _DRB_Logged(() => Owner.Complete(Leaf.Handle, "peb open"))
		AssertEqual(1, _DRB_Count(Lines, "Leaf 'peb_leaf' completed for peb open; 0 pending."))
		AssertEqual(Fore + 1, _PEB_Counted("menu.leaf_foreground"))
		AssertEqual(OpenRuns + 1, _PEB_Counted("menu.leaf_open_runs.peb_leaf"))
		AssertEqual(Total + 3, _PEB_Counted("menu.leaf_rows"))
		AssertEqual(4, _MenuItemCount(Leaf))
		Broken := Owner.Create(_PEB_Rows(), "peb_broken", 1)
		Lines := _DRB_Logged(() => AssertThrows(() => Owner.Complete(Broken.Handle, "peb",
			(*) => _DRB_Throw("render refused"))))
		AssertEqual(1, _DRB_Count(Lines, "Native leaf could not be completed for peb: render refused."))
		AssertEqual("render refused", Owner.Pending[Broken.Handle].Failure)
		AssertFalse(Owner.Pending[Broken.Handle].Busy)
	} finally Owner.Stop()
}
Test("menu population edges: a completion counts its batch and names a refusal",
	(*) => _MDC_Run(_PEB_CompleteAccounting))

_PEB_Fill() {
	global MR_MAX_LIST_DEPTH
	Owner := MenuPopulation()
	Single := Owner.Create(_PEB_Rows(1), "single", 1)
	AssertEqual(1, _MenuItemCount(Single))
	AssertEqual(0, Owner.Pending.Count, "a single row leaves no remainder")
	Led := Owner.Create([Map("separator", true), Map("label", "first", "action", (*) => 0),
		Map("label", "second", "action", (*) => 0)], "led", 1)
	AssertEqual("first", _MDC_FirstCaption(Led), "rows drawing nothing do not count as the seed")
	AssertEqual(1, _MenuItemCount(Led))
	Entry := Owner.Pending[Led.Handle]
	AssertEqual(1, MenuSealedRows_Count(Entry.Rows))
	AssertEqual("led", Entry.ListId)
	AssertEqual(1, Entry.Depth)
	AssertEqual(1, Entry.NextRow)
	AssertEqual("", Entry.Failure)
	AssertFalse(Entry.Busy)
	Deepest := Owner.Create(_PEB_Rows(), "deepest", MR_MAX_LIST_DEPTH)
	AssertEqual(1, _MenuItemCount(Deepest), "the maximum depth is still deferred")
	Target := Menu()
	AssertTrue(Owner.Fill(Target, _PEB_Rows(2), "kept", 1) == Target)
}
Test("menu population edges: a leaf is seeded with its first drawn row", (*) => _MDC_Run(_PEB_Fill))

_PEB_ByEntry() {
	Owner := MenuPopulation()
	Marked := _PEB_Rows()
	MenuRowEntry_Mark(Marked[2], "wanted")
	Other := _PEB_Rows()
	MenuRowEntry_Mark(Other[2], "other")
	First := Owner.Create(Marked, "marked", 1), Second := Owner.Create(Other, "unmarked", 1)
	try {
		Owner.CompleteEntry("wanted")
		AssertEqual(3, _MenuItemCount(First))
		AssertEqual(1, _MenuItemCount(Second), "only the leaf holding the entry is completed")
		Replayed := _PEB_Rows()
		Replayed[3]["replay_id"] := "peb/identity"
		Third := Owner.Create(Replayed, "replayed", 1)
		Owner.CompleteReplayIdentity("peb/identity")
		AssertEqual(3, _MenuItemCount(Third))
		AssertEqual(1, _MenuItemCount(Second))
	} finally Owner.Stop()
}
Test("menu population edges: a reference completes only the leaf holding its row", (*) => _MDC_Run(_PEB_ByEntry))

_PEB_Lifecycle() {
	global _MenuPopulationPublished
	Owner := MenuPopulation()
	AssertEqual(0, Owner.Pending.Count)
	AssertEqual(0, Owner.Completed)
	AssertFalse(Owner.Started || Owner.Eligible || Owner.Failed)
	AssertFalse(Owner.Start(), "nothing pending, nothing started")
	AssertTrue(Owner.Eligible)
	Leaf := Owner.Create(_PEB_Rows(), "life", 1)
	Result := Map()
	Lines := _DRB_Logged(() => (Result["first"] := Owner.Start(), Result["second"] := Owner.Start()))
	AssertTrue(Result["first"])
	AssertFalse(Result["second"], "one timer")
	AssertEqual(1, _DRB_Count(Lines, "Prewarming 1 native leaf menu(s)"))
	Lines := _DRB_Logged(() => Owner.Stop())
	AssertEqual(1, _DRB_Count(Lines, "retired with 1 pending menu(s)."))
	AssertFalse(Owner.Started)
	AssertEqual(0, Owner.Timer)
	Lines := _DRB_Logged(() => Owner.Stop())
	AssertEqual(0, _DRB_Count(Lines, "retired"), "stopping twice says nothing")
	Owner.Start()
	Lines := _DRB_Logged(() => Owner.Complete(Leaf.Handle))
	AssertEqual(1, _DRB_Count(Lines, "Native leaf prewarming completed: 1 menu(s)."))
	Fresh := MenuPopulation()
	Fresh.Create(_PEB_Rows(), "life", 1)
	Fresh.Failed := true
	AssertFalse(Fresh.Start())
	_MenuPopulationPublished := Fresh
	Fresh.Failed := false
	Fresh.Eligible := false
	MenuPopulation_Resume()
	AssertFalse(Fresh.Started, "an owner never published as started stays idle")
	Fresh.Eligible := true
	MenuPopulation_Resume()
	AssertTrue(Fresh.Started)
	Fresh.Stop()
	_MenuPopulationPublished := 0
	MenuPopulation_Resume()
	AssertFalse(Fresh.Started)
}
Test("menu population edges: background preparation starts once and reports how it ended",
	(*) => _MDC_Run(_PEB_Lifecycle))

_PEB_Popup() {
	global _MenuPopulationPublished
	Owner := MenuPopulation(), _MenuPopulationPublished := Owner
	Leaf := Owner.Create(_PEB_Rows(), "popup", 1)
	Child := MenuDeferred_Create((Target) => Target.Add("row", (*) => 0), "popup_child")
	Before := _PEB_Counted("menu.initpopup")
	MenuPopulation_OnInitPopup(Child.Handle)
	AssertEqual("row", _MDC_FirstCaption(Child))
	MenuPopulation_OnInitPopup(Leaf.Handle)
	AssertEqual(3, _MenuItemCount(Leaf))
	AssertEqual(Before + 2, _PEB_Counted("menu.initpopup"))
	Failing := MenuDeferred_Create((*) => _DRB_Throw("popup failed"), "popup_failing")
	AssertThrows(() => MenuPopulation_OnInitPopup(Failing.Handle), "the failure reaches its caller")
}
Test("menu population edges: a popup about to open is completed", (*) => _PEB_Sampling(() => _MDC_Run(_PEB_Popup)))

_PEB_Publish() {
	global _MenuPopulationPublished, _MenuPopulationBuilding, _MenuDeferredChildren
	Root := Menu()
	_MenuPopulationPublished := 0, _MenuPopulationBuilding := false
	MenuPopulation_Publish(Root)
	AssertEqual(0, _MenuPopulationPublished, "without an owner nothing is published")
	Owner := MenuPopulation(), _MenuPopulationPublished := Owner
	Kept := Owner.Create(_PEB_Rows(), "kept", 1), Lost := Owner.Create(_PEB_Rows(), "lost", 1)
	Child := MenuDeferred_Create((*) => 0, "unreachable")
	Root.Add("kept", Kept)
	MenuPopulation_Publish(Root)
	AssertTrue(_MenuPopulationPublished == Owner)
	AssertTrue(Owner.Pending.Has(Kept.Handle))
	AssertFalse(Owner.Pending.Has(Lost.Handle), "an unreachable leaf is retired")
	AssertEqual(0, _MenuDeferredChildren.Count, "an unreachable deferred child is retired")
	Owner.Start()
	Next := MenuPopulation(), _MenuPopulationBuilding := Next
	MenuPopulation_Publish(Menu())
	AssertTrue(_MenuPopulationPublished == Next)
	AssertFalse(Owner.Started, "the replaced owner's timer stops")
	AssertEqual(0, Owner.Pending.Count)
	Waiting := MenuDeferred_Create((*) => 0, "shutdown")
	Next.Create(_PEB_Rows(), "shutdown", 1)
	MenuPopulation_Shutdown()
	AssertEqual(0, _MenuDeferredChildren.Count)
	AssertEqual(0, Next.Pending.Count)
	AssertEqual(false, _MenuPopulationPublished)
}
Test("menu population edges: publication keeps only reachable work and shutdown drops all",
	(*) => _MDC_Run(_PEB_Publish))

_PEB_Copies() {
	Insensitive := Map()
	Insensitive.CaseSense := false
	Insensitive["Key"] := 1
	Sparse := ["a", , "c"]
	Copy := MenuSealedRows_Slice(MenuSealedRows([Insensitive, Sparse]), 1, 2)
	AssertTrue(Copy[1].Has("key"), "a copy keeps the Map's case rule")
	AssertEqual(3, Copy[2].Length)
	AssertFalse(Copy[2].Has(2), "a hole stays a hole")
	AssertEqual("c", Copy[2][3])
	for Name in ["Handle", "Add", "Delete", "Check", "Disable", "Enable", "Uncheck", "SetIcon"] {
		Altered := Menu()
		Altered.DefineProp(Name, {Value: 0})
		AssertFalse(_MenuSealedRows_ObjectIntact(Altered), "an altered " . Name)
	}
}
Test("menu population edges: a sealed copy keeps case rules and holes, and any altered method is seen", _PEB_Copies)

_PEB_Names() {
	Kernel := DllCall("GetModuleHandle", "Str", "kernel32", "Ptr")
	User := DllCall("GetModuleHandle", "Str", "user32", "Ptr")
	AssertEqual("", _MenuDeferred_ModuleNames(Map(Kernel, 1), Map(Kernel, 1)))
	Names := _MenuDeferred_ModuleNames(Map(), Map(Kernel, 1, User, 1))
	AssertContains(StrLower(Names), "kernel32.dll")
	AssertContains(StrLower(Names), "user32.dll")
	AssertContains(Names, ", ")
	Counted := "peb.snapshot"
	PerfCount(Counted)
	Snapshot := _MenuDeferred_CounterSnapshot()
	Before := Snapshot.Counts[Counted]
	PerfCount(Counted)
	AssertEqual(Before, Snapshot.Counts[Counted], "a snapshot does not follow the live counters")
	AssertEqual(Before + 1, _MenuDeferred_CounterSnapshot().Counts[Counted])
}
Test("menu population edges: the probe names new modules and freezes counters", _PEB_Names)
