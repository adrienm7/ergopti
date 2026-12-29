; tests/unit/menu/engine/test_population_boundaries_behaviour.ahk

; ==============================================================================
; MODULE: Menu Population Boundary Tests
; DESCRIPTION:
; What a deferred build shows and reports when it succeeds, fails or is asked
; twice, the limits of a leaf completion, and what publication and shutdown
; leave running (menu/engine/population.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; What a freshly started instance holds, read before any test can change it.
global _PBB_AtStart := {Published: _MenuPopulationPublished, TickMs: MENU_POPULATION_TICK_MS,
	Priority: MENU_POPULATION_THREAD_PRIORITY, ProbeTop: MENU_DEFERRED_PROBE_TOP}

_PBB_Start() {
	global _PBB_AtStart
	AssertEqual(false, _PBB_AtStart.Published, "no tray is published yet")
	AssertEqual(10, _PBB_AtStart.TickMs, "the prewarm yields ten milliseconds between two batches")
	AssertEqual(-1, _PBB_AtStart.Priority, "just below the threads the user waits for")
	AssertEqual(6, _PBB_AtStart.ProbeTop, "a probe line names six segments")
	AssertTrue(MenuPopulation_IsLeaf([]))
}
Test("menu population: a started instance has published no tray (menu-population-boundaries)", _PBB_Start)

; Runs Body with an empty registry and fixed probe samples.
_PBB_Run(Body) => _PPB_Fixed((State) => _MDC_Run(() => Body.Call(State)))

; Records the calls of a function of the driver while Body runs.
_PBB_Calls(Fn, Body) {
	Calls := []
	Record(Self, Args*) {
		Calls.Push(_TSCS_Join(Args))
		return 0
	}
	_MWT_Override(Fn, Record, Body)
	return Calls
}

_PBB_Refusals(State) {
	global _MenuDispatchCallbacks
	Build := (Target) => Target.Add("row", (*) => 0)
	AssertEqual("A deferred submenu requires a builder", _RRA_Message(() => MenuDeferred_Create("x", "l")))
	AssertEqual("A deferred re-arm requires its native menu and builder",
		_RRA_Message(() => MenuDeferred_Rearm({}, Build, "l")))
	Child := MenuDeferred_Create(Build, "pbb")
	AssertTrue(TrayMenuHandleItemState(Child.Handle, 0) & 0x3, "the waiting row cannot be clicked")
	Live := Menu()
	AssertEqual(1, RegisterMenuItem(Live, "old", (*) => 0))
	Id := _MenuItemIdAtPosition(Live, 0)
	AssertTrue(MenuDeferred_Rearm(Live, Build, "pbb"))
	AssertFalse(_MenuDispatchCallbacks.Has(Id), "the rows dropped by a re-arm leave the dispatcher")
	Refusals := []
	Reenter(Target) => Refusals.Push(_RRA_Message(() => MenuDeferred_Build(Target.Handle)))
	Twice := MenuDeferred_Create(Reenter, "pbb")
	AssertTrue(MenuDeferred_Build(Twice.Handle))
	AssertEqual("Deferred submenu build reentered", _TSCS_Join(Refusals), "a build does not start inside itself")
}
Test("menu population: a refused deferral says why and leaves nothing behind (menu-population-boundaries)",
	(*) => _PBB_Run(_PBB_Refusals))

_PBB_BuildOwner(State) {
	global _MenuPopulationPublished, _MenuPopulationBuilding, _MenuDeferredProbe
	Seen := []
	Note(Target) {
		global _MenuPopulationBuilding, _MenuDeferredProbe
		Seen.Push({Owner: _MenuPopulationBuilding, Probe: _MenuDeferredProbe})
		Target.Add("row", (*) => 0)
	}
	Outer := MenuPopulation(), Published := MenuPopulation()
	_MenuPopulationBuilding := Outer
	Child := MenuDeferred_Create(Note, "pbb")
	AssertTrue(MenuDeferred_Build(Child.Handle))
	AssertTrue(Seen[1].Owner == Outer, "without a published tray the build keeps its owner")
	AssertTrue(Seen[1].Probe is MenuDeferredProbe, "the rows bill the probe of their build")
	AssertFalse(MenuDeferred_Build(Child.Handle), "a built submenu waits for nothing")
	AssertEqual(1, Seen.Length)
	_MenuPopulationPublished := Published
	MenuDeferred_Build(MenuDeferred_Create(Note, "pbb").Handle)
	AssertTrue(Seen[2].Owner == Published, "nested pickers are filled by the published tray")
	AssertTrue(_MenuPopulationBuilding == Outer, "the build in progress gets its owner back")
}
Test("menu population: a deferred build works for the published tray (menu-population-boundaries)",
	(*) => _PBB_Run(_PBB_BuildOwner))

_PBB_BuildReport(State) {
	Child := MenuDeferred_Create((Target) => Target.Add("row", (*) => 0), "pbb_report")
	Lines := _MWT_Override(PerfElapsedUs, (*) => 5000000, () => _DRB_Logged(() => MenuDeferred_Build(Child.Handle)))
	AssertEqual(1, _DRB_Count(Lines, "'pbb_report' build started for navigation."), "the user opened it")
	AssertEqual(1, _DRB_Count(Lines, "'pbb_report' built in 5000 ms, 1000 thread cycle(s) for 1 row(s)"))
	AssertEqual(1, _DRB_Count(Lines, "own costliest: | build x1: "))
	Us := "menu.deferred_open_us.pbb_report", Before := _PEB_Counted(Us)
	MenuDeferred_Build(MenuDeferred_Create((*) => Sleep(40), "pbb_report").Handle)
	AssertTrue(_PEB_Counted(Us) - Before >= 20000, "the whole build is timed")
	Open := () => MenuDeferred_Build(MenuDeferred_Create((*) => 0, "pbb_report").Handle, "test")
	AssertEqual("tray.fill", _TSCS_Join(_PBB_Calls(HotPath_SpanTrace, Open)))
	Done := _PBB_Calls(HotPath_SpanDone, Open)
	AssertEqual(1, Done.Length)
	AssertTrue(RegExMatch(Done[1], "^tray\.fill\|\d+\|list=pbb_report$") > 0, Done[1])
	Slow := _PBB_Calls(HotPath_LogIfSlow, Open)
	AssertEqual(1, Slow.Length)
	AssertTrue(RegExMatch(Slow[1], "^Menu\.deferred_build\|\d+\|test; list=pbb_report$") > 0, Slow[1])
}
Test("menu population: a deferred build reports its cost once (menu-population-boundaries)",
	(*) => _PBB_Run(_PBB_BuildReport))

_PBB_BuildFailures(State) {
	Partial(Target) {
		Target.Add("half", (*) => 0)
		Target.Add("drawn", (*) => 0)
		throw Error("no more rows")
	}
	Child := MenuDeferred_Create(Partial, "pbb_failed")
	AssertEqual("no more rows", _RRA_Message(() => MenuDeferred_Build(Child.Handle)))
	AssertEqual(1, _MenuItemCount(Child), "a half-drawn list is dropped")
	AssertEqual(t("common.loading"), _MDC_FirstCaption(Child))
	Us := "menu.deferred_open_us.pbb_refused"
	Refused := MenuDeferred_Create((*) => 0, "pbb_refused")
	AssertEqual("no sample", _MWT_Override(_MenuDeferred_CounterSnapshot, (*) => _DRB_Throw("no sample"),
		() => _RRA_Message(() => MenuDeferred_Build(Refused.Handle))), "the first failure is the one reported")
	AssertTrue(_PEB_Counted(Us) < 1000000, "a build that never started has no duration")
	AssertTrue(MenuDeferred_Build(Refused.Handle), "and can start at the next open")
}
Test("menu population: a failed build keeps its waiting row and can be tried again (menu-population-boundaries)",
	(*) => _PBB_Run(_PBB_BuildFailures))

_PBB_Sealed() {
	Ticket := MenuSealedRows([Map("label", "a")])
	AssertEqual("Sealed menu rows need their ticket", _RRA_Message(() => MenuSealedRows_Count(5)))
	AssertEqual("Sealed menu rows are written once", _RRA_Message(() => _MenuSealedRows_Store("put", Ticket, [])))
	AssertEqual("Sealed menu rows must be an Array", _RRA_Message(() => MenuSealedRows("rows")))
	AssertEqual("Unknown sealed menu rows operation: peek", _RRA_Message(() => _MenuSealedRows_Store("peek", Ticket)))
	_MenuSealedRows_Store("drop", Ticket)
	AssertEqual("Sealed menu rows were dropped", _RRA_Message(() => MenuSealedRows_Count(Ticket)))
	; A released ticket's address is soon another ticket's: its rows left with it.
	loop 50
		AssertEqual(1, MenuSealedRows_Count(MenuSealedRows([Map("label", A_Index)])))
}
Test("menu population: sealed rows leave with their ticket and refuse any other use (menu-population-boundaries)",
	_PBB_Sealed)
