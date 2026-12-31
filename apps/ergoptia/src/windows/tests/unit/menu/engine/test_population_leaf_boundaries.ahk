; tests/unit/menu/engine/test_population_leaf_boundaries.ahk

; ==============================================================================
; MODULE: Menu Leaf Completion Boundary Tests
; DESCRIPTION:
; What completing a native leaf reports and refuses, when its background work
; stops, and what a published or closed tray leaves (menu/engine/population.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

_PLB_Refusals(State) {
	global MR_MAX_LIST_DEPTH
	Owner := MenuPopulation()
	Leaf := Owner.Create(_PEB_Rows(), "plb", 1)
	AssertEqual("Native population row limit must be a nonnegative integer",
		_RRA_Message(() => Owner.Complete(Leaf.Handle, "x", 0, -1)))
	Inner := []
	Reenter(*) => Inner.Push(_RRA_Message(() => Owner.Complete(Leaf.Handle)))
	Owner.Complete(Leaf.Handle, "x", Reenter, 1)
	AssertEqual("Native leaf population reentered", _TSCS_Join(Inner))
	Owner.Start()
	AssertTrue(Owner.Started)
	Refused(*) => _DRB_Throw("no paint")
	Lines := _DRB_Logged(() => AssertEqual("no paint", _RRA_Message(() => Owner.Complete(Leaf.Handle, "x", Refused))))
	AssertFalse(Owner.Started, "background work stops at the first failure")
	AssertEqual(1, _DRB_Count(Lines, "retired with 1 pending menu(s)"))
	AssertEqual("Native leaf population previously failed: no paint",
		_RRA_Message(() => Owner.Complete(Leaf.Handle)))
	Deep := Menu()
	Lines := _DRB_Logged(() => AssertTrue(Owner.Fill(Deep, _PEB_Rows(3), "plb_deep", MR_MAX_LIST_DEPTH + 1) == Deep))
	AssertEqual(0, _MenuItemCount(Deep))
	AssertEqual(1, _DRB_Count(Lines, "List 'plb_deep' nests deeper than"), "a list too deep is refused whole")
	Drawn := []
	_MWT_Override(_MR_RenderRows, (Self, Target, Rows, *) => (Drawn.Push(Rows.Length), 0),
		() => Owner.Fill(Deep, _PEB_Rows(3), "plb_deep", MR_MAX_LIST_DEPTH + 1))
	AssertEqual("3", _TSCS_Join(Drawn), "and not row by row")
}
Test("menu leaf: a refused completion says why and stops the background work (menu-leaf-boundaries)",
	(*) => _PBB_Run(_PLB_Refusals))

_PLB_Tracked(State) {
	Owner := MenuPopulation()
	Leaf := Owner.Create(_PEB_Rows(), "plb", 1)
	Untracked(Body) => _MWT_Override(RegisterMenuItem, (*) => 0, () => _RRA_Message(Body))
	Refusal := "Native leaf command registration was refused"
	AssertEqual(Refusal, Untracked(() => Owner.Create(_PEB_Rows(), "plb", 1)), "a first row that cannot be clicked is refused")
	AssertEqual(Refusal, Untracked(() => Owner.Complete(Leaf.Handle)), "so is a later one")
}
Test("menu leaf: every row of a leaf is one the dispatcher follows (menu-leaf-boundaries)",
	(*) => _PBB_Run(_PLB_Tracked))

_PLB_Reasons(State) {
	Owner := MenuPopulation()
	Rows := _PEB_Rows()
	MenuRowEntry_Mark(Rows[2], "wanted")
	Rows[3]["replay_id"] := "plb/identity"
	Finish(Body) {
		Leaf := Owner.Create(Rows, "plb", 1)
		return _DRB_Logged(() => Body.Call(Leaf))
	}
	AssertEqual(1, _DRB_Count(Finish((Leaf) => Owner.CompleteEntry("wanted")), "completed for menu row entry;"))
	AssertEqual(1, _DRB_Count(Finish((Leaf) => Owner.CompleteReplayIdentity("plb/identity")),
		"completed for reload replay identity;"))
	AssertEqual(1, _DRB_Count(Finish((Leaf) => Owner.Complete(Leaf.Handle)), "completed for navigation;"))
	Batch := Owner.Create(Rows, "plb", 1)
	AssertEqual(0, _DRB_Count(_DRB_Logged(() => Owner.Complete(Batch.Handle, "x", 0, 1)), "completed for"),
		"one batch of a leaf does not complete it")
	Child := MenuDeferred_Create((Target) => Target.Add("row", (*) => 0), "plb")
	Owner.CompleteEntry("wanted")
	AssertEqual("row", _MDC_FirstCaption(Child), "a search builds every submenu that waits")
	Other := MenuDeferred_Create((Target) => Target.Add("row", (*) => 0), "plb")
	AssertFalse(Owner.Complete(Other.Handle), "it is no leaf")
	AssertEqual("row", _MDC_FirstCaption(Other), "but it is built before it opens")
}
Test("menu leaf: a completion names what asked for it (menu-leaf-boundaries)", (*) => _PBB_Run(_PLB_Reasons))

_PLB_Counters(State) {
	Owner := MenuPopulation()
	Leaf := Owner.Create(_PEB_Rows(4), "plb", 1)
	Named(Body) {
		Names := "|"
		for Call in _PBB_Calls(PerfCount, Body)
			Names .= StrSplit(Call, "|")[1] . "|"
		return Names
	}
	Background := Named(() => Owner.Complete(Leaf.Handle, "background", 0, 1))
	AssertContains(Background, "|menu.leaf_background_us.plb|")
	Opened := Named(() => Owner.Complete(Leaf.Handle, "opened", 0, 1))
	AssertContains(Opened, "|menu.leaf_open_us.plb|")
	Slow := _PBB_Calls(HotPath_LogIfSlow, () => Owner.Complete(Leaf.Handle, "opened", 0, 1))
	AssertEqual(1, Slow.Length)
	AssertTrue(RegExMatch(Slow[1], "^Menu\.populate_leaf\|\d+\|opened; list=plb; rows=1; remaining=0$") > 0, Slow[1])
	Slow := _PBB_Calls(HotPath_LogIfSlow, () => AssertFalse(Owner.Complete(424242)))
	AssertTrue(RegExMatch(Slow[1], "\|navigation; list=unowned; rows=0; remaining=0$") > 0, Slow[1])
}
Test("menu leaf: a completion is timed for its list and its cause (menu-leaf-boundaries)",
	(*) => _PBB_Run(_PLB_Counters))

_PLB_Pump(State) {
	Owner := MenuPopulation()
	Leaf := Owner.Create(_PEB_Rows(), "plb", 1)
	Owner.Start()
	Timer := Owner.Timer, Set := []
	_MWT_Override(SetTimer, (Self, Fn, Period) => (Set.Push({Fn: Fn, Period: Period}), Self.DeleteProp("Call"),
		Self(Fn, Period)), () => Owner.Stop())
	AssertEqual(1, Set.Length)
	AssertTrue(Set[1].Fn == Timer && Set[1].Period == 0, "a stopped owner withdraws the timer it armed")
	Runs := "menu.leaf_background_runs.plb", Before := _PEB_Counted(Runs)
	Owner.Pump()
	AssertEqual(Before + 1, _PEB_Counted(Runs), "a pump is background work")
	Idle := MenuPopulation()
	Idle.Started := true
	Lines := _DRB_Logged(() => Idle.Pump())
	AssertEqual(1, _DRB_Count(Lines, "Native leaf prewarming completed: 0 menu(s)."), "nothing is left to draw")
	Paused := MenuPopulation()
	Paused.Create(_PEB_Rows(), "plb", 1)
	Paused.Start()
	Suspended := A_IsSuspended
	Suspend(true)
	try Paused.Pump()
	finally Suspend(Suspended)
	AssertFalse(Paused.Started, "a pause retires the background work")
}
Test("menu leaf: background work stops when asked, paused or done (menu-leaf-boundaries)",
	(*) => _PBB_Run(_PLB_Pump))

_PLB_Popup(State) {
	Child := MenuDeferred_Create((Target) => Target.Add("row", (*) => 0), "plb")
	MenuPopulation_OnInitPopup(Child.Handle)
	AssertEqual("row", _MDC_FirstCaption(Child), "a submenu is built before it opens, published tray or not")
	Failing := MenuDeferred_Create((*) => _DRB_Throw("no rows"), "plb")
	AssertEqual(1, _PBB_Calls(TrayMenuCancelNavigation,
		() => AssertEqual("no rows", _RRA_Message(() => MenuPopulation_OnInitPopup(Failing.Handle)))).Length,
		"a submenu that cannot be built closes the menu")
}
Test("menu leaf: a submenu that opens is built or closes the menu (menu-leaf-boundaries)",
	(*) => _PBB_Run(_PLB_Popup))

_PLB_Publish(State) {
	global _MenuPopulationPublished, SubMenus
	SubMenus := 0
	MenuDeferred_Create((*) => 0, "plb")
	Owner := MenuPopulation(), _MenuPopulationPublished := Owner
	Root := Menu(), Leaf := Owner.Create(_PEB_Rows(), "plb", 1)
	Root.Add("leaf", Leaf)
	Owner.Start()
	MenuPopulation_Publish(Root)
	AssertTrue(Owner.Started, "a leaf still to be drawn keeps the background work")
	AssertEqual(0, _MenuDeferredChildren.Count, "a driver without submenus retires those nothing reaches")
	Lines := _DRB_Logged(() => MenuPopulation_Publish(Menu()))
	AssertFalse(Owner.Started)
	AssertEqual(1, _DRB_Count(Lines, "Native leaf prewarming completed"), "a tray with nothing to draw is complete")
}
Test("menu leaf: publication keeps the background work only while a leaf waits (menu-leaf-boundaries)",
	(*) => _PBB_Run(_PLB_Publish))

_PLB_Shutdown(State) {
	global _MenuPopulationPublished
	MenuPopulation()
	Opened := "menu.initpopup"
	Send := () => DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", 0x117, "ptr", 0, "ptr", 0)
	Before := _PEB_Counted(Opened)
	Send.Call()
	AssertEqual(Before + 1, _PEB_Counted(Opened), "an opening submenu is heard")
	AssertEqual(false, _MenuPopulationPublished)
	AssertEqual(1, _PBB_Calls(TrayMenuCancelNavigation, MenuPopulation_Shutdown).Length, "the open menu is closed first")
	Send.Call()
	AssertEqual(Before + 1, _PEB_Counted(Opened), "after that no handler is reached")
	MenuPopulation()
}
Test("menu leaf: shutdown closes the open menu and hears no other (menu-leaf-boundaries)",
	(*) => _PBB_Run(_PLB_Shutdown))
