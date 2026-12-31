; tests/unit/menu/engine/test_menu_engine_failures_behaviour.ahk

; ==============================================================================
; MODULE: Menu Engine Failure Tests
; DESCRIPTION:
; What the menu engine keeps and says when Windows or AutoHotkey fails it: a
; timer that can be neither armed nor withdrawn, and an owner ledger that cannot
; be walked (menu/engine/population.ahk, dispatcher.ahk). It also reads the
; command that opens a file from its row (helpers.ahk), what the probe of a
; deferred build copies, and how often a deferred list compares its captions.
; ==============================================================================

#Requires AutoHotkey v2.0

; Read before any test can publish a tray.
global _MEF_BuildingAtStart := _MenuPopulationBuilding





; ==============================
; ==============================
; ======= 1/ Lost Timers =======
; ==============================
; ==============================

; Runs Body while every timer call fails, each with its own number.
_MEF_WithoutTimers(Body) {
	Calls := []
	Refuse(Self, Fn, Args*) {
		Calls.Push(Args[1])
		throw Error("timer refused " . Calls.Length)
	}
	Raised := _MWT_Override(SetTimer, Refuse, () => _MWT_Thrown(Body))
	return {Raised: Raised, Calls: Calls}
}

_MEF_AssertBothErrors(Result, What) {
	global MENU_POPULATION_TICK_MS
	AssertTrue(Result.Raised is Error, What)
	AssertEqual("timer refused 1", Result.Raised.Message, What . ": the first failure is the one raised")
	AssertEqual("timer refused 2", Result.Raised.MenuPopulationRetirementError.Message,
		What . ": it carries the failure of its own cleanup")
	AssertEqual(-MENU_POPULATION_TICK_MS . "|0", _TSCS_Join(Result.Calls), What . ": armed once, withdrawn once")
}

_MEF_Start(State) {
	Owner := MenuPopulation()
	Owner.Create(_PEB_Rows(), "mef", 1)
	_MEF_AssertBothErrors(_MEF_WithoutTimers(() => Owner.Start()), "start")
	Owner.Timer := 0
}
Test("menu failures: a prewarm that cannot start reports both failures (menu-engine-failures)",
	(*) => _PBB_Run(_MEF_Start))

_MEF_Pump(State) {
	Owner := MenuPopulation()
	Owner.Create(_PEB_Rows(), "mef", 1), Owner.Create(_PEB_Rows(), "mef", 1)
	Owner.Start()
	Armed := Owner.Timer
	try _MEF_AssertBothErrors(_MEF_WithoutTimers(() => Owner.Pump()), "pump")
	finally SetTimer(Armed, 0)
	Owner.Timer := 0
}
Test("menu failures: a prewarm that cannot go on reports both failures (menu-engine-failures)",
	(*) => _PBB_Run(_MEF_Pump))





; ===============================
; ===============================
; ======= 2/ Owner Ledger =======
; ===============================
; ===============================

_MEF_Ledger(Menus) {
	global _MenuDispatchCallbacks, _MenuDispatchOwnerHandles
	Living := _DRB_Menu(Menus)
	RegisterMenuItem(Living, "kept", (*) => 0)
	_MenuDispatchCallbacks[424242] := (*) => 0
	_MenuDispatchOwnerHandles["no handle"] := {}
	MenuDispatcher_PruneMenu(Living)
	AssertTrue(_MenuDispatchCallbacks.Has(424242), "an unread ledger proves no row dead")
	_MenuDispatchOwnerHandles.Delete("no handle")
	MenuDispatcher_PruneMenu(Living)
	AssertFalse(_MenuDispatchCallbacks.Has(424242), "the same row goes once the ledger is read")
	AssertEqual(1, _MenuDispatchCallbacks.Count, "and the living row stays")
}
Test("menu failures: a prune that cannot read the owner ledger drops nothing (menu-engine-failures)",
	(*) => _DRB_Isolated(_MEF_Ledger))





; ==============================
; ==============================
; ======= 3/ Opened File =======
; ==============================
; ==============================

_MEF_OpenFile() {
	Opened := []
	Command := _MakeOpenFileFn("C:\some folder\personal.toml")
	_MWT_Override(Run, (Self, Args*) => (Opened.Push(_TSCS_Join(Args)), 0), () => (
		AssertEqual(0, Opened.Length, "building the row opens nothing"),
		Command("Row", 1, 0)))
	AssertEqual("C:\some folder\personal.toml", _TSCS_Join(Opened), "the click opens its file, once")
}
Test("menu failures: a file row opens the file it was built for (menu-engine-failures)", _MEF_OpenFile)





; ================================
; ================================
; ======= 4/ Started State =======
; ================================
; ================================

_MEF_NoOwnerAtStart() {
	global _MEF_BuildingAtStart
	AssertEqual("Integer 0", Type(_MEF_BuildingAtStart) . " " . _MEF_BuildingAtStart, "no build owns the leaves yet")
}
Test("menu failures: a started instance has no build in progress (menu-engine-failures)", _MEF_NoOwnerAtStart)

_MEF_SegmentCopy() {
	Owner := _HotPathStatisticsOwner(), Saved := Owner.Stats
	try {
		Owner.Stats := HotPathLatencyStatistics(2)
		loop 3
			HotPath_RecordLatency("mef.segment", 0.1, 5)
		Before := _MenuDeferred_CounterSnapshot()
		HotPath_RecordLatency("mef.segment", 0.1, 5)
		AssertEqual(3, Before.Segments["mef.segment"], "a snapshot keeps the count it met")
		AssertContains(_MenuDeferred_CounterMoves(Before, _MenuDeferred_CounterSnapshot()),
			"hot-path segments run: mef.segment x1", "and the probe names the segment run since")
	} finally Owner.Stats := Saved
}
Test("menu failures: the probe copies the segments run before a build (menu-engine-failures)", _MEF_SegmentCopy)





; =====================================
; =====================================
; ======= 5/ Caption Comparison =======
; =====================================
; =====================================

; Comparing captions costs a call per pair of near twins, so a list drawn in
; slices while the user works is compared once, not again at every slice.
_MEF_ComparedOnce(State) {
	Compared := [], Owner := MenuPopulation(), Leaf := 0
	_MWT_Override(_MR_NativeDistinctRows, (Self, Rows) => (Compared.Push(Rows.Length), Rows), () => (
		Leaf := Owner.Create(_PEB_Rows(4), "mef", 1),
		Owner.Complete(Leaf.Handle, "background", 0, 1),
		Owner.Complete(Leaf.Handle)))
	AssertEqual("4", _TSCS_Join(Compared), "the whole list is compared once, before its first row")
	AssertEqual(4, _MenuItemCount(Leaf), "and every slice is drawn")
}
Test("menu failures: a list drawn in slices compares its captions once (menu-engine-failures)",
	(*) => _PBB_Run(_MEF_ComparedOnce))
