; tests/unit/menu/engine/test_population_pure_behaviour.ahk

; ==============================================================================
; MODULE: Menu Population Sealed Rows and Probe Line Tests
; DESCRIPTION:
; The sealed copy a pending leaf keeps, the deferred submenu row count and the
; pieces of the deferred-build probe line.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMPP_Leaf() {
	AssertTrue(MenuPopulation_IsLeaf([]))
	AssertTrue(MenuPopulation_IsLeaf([Map("label", "a"), Map("separator", true), "text"]))
	AssertFalse(MenuPopulation_IsLeaf([Map("label", "a"), Map("label", "b", "items", [])]))
	AssertFalse(MenuPopulation_IsLeaf([Map("label", "b", "submenu", 0)]))
}
Test("population: only rows without items or a submenu form a leaf", _TMPP_Leaf)

_TMPP_SealedSafe() {
	Callback := (*) => 0
	Rows := [Map("label", "a", "items", ["x"]), Map("label", "b", "action", Callback), Map("label", "c")]
	Ticket := MenuSealedRows(Rows)
	Rows[1]["label"] := "changed"
	Rows[1]["items"].Push("y")
	AssertEqual(3, MenuSealedRows_Count(Ticket))
	First := MenuSealedRows_Slice(Ticket, 1, 2)
	AssertEqual(2, First.Length)
	AssertEqual("a", First[1]["label"], "the caller cannot change the sealed rows")
	AssertEqual(1, First[1]["items"].Length, "nested arrays are copied")
	AssertTrue(First[2]["action"] == Callback, "callables are kept by identity")
	First[1]["label"] := "reader"
	AssertEqual("a", MenuSealedRows_Slice(Ticket, 1, 1)[1]["label"], "a reader cannot change them either")
	AssertEqual("c", MenuSealedRows_Slice(Ticket, 3, 3)[1]["label"], "both ends are inclusive")
	AssertEqual(0, MenuSealedRows_Slice(Ticket, 3, 2).Length, "To below From gives no row")
	AssertThrows(() => _MenuSealedRows_Store("put", Ticket, []), "rows are written once")
	AssertThrows(() => _MenuSealedRows_Store("bogus", Ticket), "an unknown operation is refused")
	AssertThrows(() => MenuSealedRows_Count(Map()), "only a ticket names a store")
	AssertThrows(() => MenuSealedRows("not rows"), "rows must be an Array")
}
Test("population: sealed rows are a private copy, sliced inclusively and written once", _TMPP_SealedSafe)

_TMPP_Stamp() {
	Callback := (*) => 0
	Child := Menu()
	Ticket := MenuSealedRows([Map("action", Callback, "submenu", Child)])
	Stamp := MenuSealedRows_Stamp(Ticket)
	AssertTrue(Stamp > 0, "intact rows have a stamp")
	AssertEqual(Stamp, MenuSealedRows_Stamp(Ticket), "the stamp does not move by itself")
	Other := MenuSealedRows([])
	AssertTrue(MenuSealedRows_Stamp(Other) > Stamp, "each store takes a new serial")
	Child.DefineProp("Add", {Call: (*) => 0})
	AssertEqual(0, MenuSealedRows_Stamp(Ticket), "a menu with a replaced native method is not intact")
	Child.DeleteProp("Add")
	AssertEqual(Stamp, MenuSealedRows_Stamp(Ticket))
	Callback.DefineProp("Call", {Call: (*) => 0})
	AssertEqual(0, MenuSealedRows_Stamp(Ticket), "a callable with a replaced Call is not intact")
	Callback.DeleteProp("Call")
	AssertEqual(Stamp, MenuSealedRows_Stamp(Ticket))
	_MenuSealedRows_Store("drop", Ticket)
	AssertEqual(0, MenuSealedRows_Stamp(Ticket), "a dropped store has no stamp")
	AssertThrows(() => MenuSealedRows_Count(Ticket), "and cannot be read")
}
Test("population: the stamp is lost when a named callable or menu is altered", _TMPP_Stamp)

class _TMPP_DerivedMenu extends Menu {
}

_TMPP_Intact() {
	AssertTrue(_MenuSealedRows_ObjectIntact({}))
	AssertTrue(_MenuSealedRows_ObjectIntact(Menu()))
	Derived := _TMPP_DerivedMenu()
	AssertFalse(_MenuSealedRows_ObjectIntact(Derived), "a swapped prototype is not a native menu")
}
Test("population: only native objects count as intact", _TMPP_Intact)

_TMPP_RowCount() {
	global _MenuDeferredChildren
	Saved := _MenuDeferredChildren
	try {
		_MenuDeferredChildren := Map()
		Root := Menu(), Built := Menu(), Waiting := Menu()
		Built.Add("b1", (*) => 0), Built.Add("b2", (*) => 0)
		Waiting.Add("w1", (*) => 0), Waiting.Add("w2", (*) => 0), Waiting.Add("w3", (*) => 0)
		Root.Add("r1", (*) => 0)
		Root.Add("built", Built)
		Root.Add("waiting", Waiting)
		AssertEqual(8, _MenuDeferred_RowCount(Root.Handle, Map()), "every built submenu counts")
		_MenuDeferredChildren[Waiting.Handle] := true
		AssertEqual(5, _MenuDeferred_RowCount(Root.Handle, Map()), "a still deferred child counts at its own build")
		Seen := Map(Root.Handle, true)
		AssertEqual(0, _MenuDeferred_RowCount(Root.Handle, Seen), "a menu already counted adds nothing")
	} finally _MenuDeferredChildren := Saved
}
Test("population: a deferred build counts the rows it drew", _TMPP_RowCount)

_TMPP_CounterMoves() {
	Counters := Map(), Stats := {}
	Before := {Counters: Counters, Counts: Map("a", 1, "b", 2), Stats: Stats, Segments: Map("x", 3)}
	After := {Counters: Counters, Counts: Map("a", 1, "b", 5, "c", 4), Stats: Stats,
		Segments: Map("x", 3, "y", 2)}
	AssertEqual("counters moved: b+3, c+4; hot-path segments run: y x2",
		_MenuDeferred_CounterMoves(Before, After))
	Same := {Counters: Counters, Counts: Before.Counts, Stats: Stats, Segments: Before.Segments}
	AssertEqual("counters moved: none; hot-path segments run: none", _MenuDeferred_CounterMoves(Before, Same))
	Flushed := {Counters: Map(), Counts: Map(), Stats: {}, Segments: Map()}
	AssertEqual("counters moved: flushed during the build; hot-path segments run: summarised during the build",
		_MenuDeferred_CounterMoves(Before, Flushed))
}
Test("population: the probe names what moved during a build", _TMPP_CounterMoves)

_TMPP_Cost() {
	Frequency := PerfClockFrequency()
	Text := _MenuDeferred_ProbeCost([2500000, 30000, 15000, 7, 8, 900, 10, Frequency * 2])
	AssertEqual("2.5M cycles, 2000.0 ms wall, kernel 3.0 ms, user 1.5 ms, 7 page fault(s), 8 read op(s) of 900 byte(s), 10 other I/O op(s)",
		Text, "cycles in millions, 100 ns units and ticks in milliseconds")
}
Test("population: a probe cost converts its units", _TMPP_Cost)

; Wine has no implementation of one counter the probe samples.
_TMPP_CanSample() {
	try {
		ProcessProbeCounters()
		return true
	} catch OSError {
		TestNotExecuted("This host cannot sample the process counters the build probe reads.")
		return false
	}
}

_TMPP_DescribeOpen() {
	if !_TMPP_CanSample()
		return
	Probe := MenuDeferredProbe()
	Probe.Begin("build")
	AssertThrows(() => Probe.Describe(), "an open build has no description")
	Probe.Begin("row")
	Probe.Unwind(1)
	AssertEqual(1, Probe.Stack.Length, "unwinding keeps the outer segments")
	AssertEqual(1, Probe.Segments["row"].Calls)
	Probe.Begin("row")
	Probe.Unwind(0)
	AssertEqual(2, Probe.Segments["row"].Calls)
	AssertEqual(1, Probe.Segments["build"].Calls)
	Line := Probe.Describe()
	AssertContains(Line, "started ")
	AssertContains(Line, "row x2")
	AssertContains(Line, "build x1")
	AssertFalse(InStr(Line, "other segment(s)"), "two segments fit")
}
Test("population: the probe accumulates one segment per label", _TMPP_DescribeOpen)

_TMPP_DescribeRest() {
	global MENU_DEFERRED_PROBE_TOP
	Saved := MENU_DEFERRED_PROBE_TOP
	try {
		MENU_DEFERRED_PROBE_TOP := 2
		Probe := MenuDeferredProbe()
		Probe.Totals := [1, 0, 0, 0, 0, 0, 0, 0]
		for Index, Cycles in [1000000, 5000000, 3000000, 4000000]
			Probe.Segments["s" . Index] := {Calls: 1, Own: [Cycles, 0, 0, 0, 0, 0, 0, 0]}
		Line := Probe.Describe()
		AssertTrue(InStr(Line, "| s2 x1: 5.0M") > 0 && InStr(Line, "| s4 x1: 4.0M") > InStr(Line, "| s2 x1"),
			"the costliest segments come first: " . Line)
		AssertFalse(InStr(Line, "| s1 x1"), "the others are not named")
		AssertContains(Line, "| 2 other segment(s): 4.0M cycles")
	} finally MENU_DEFERRED_PROBE_TOP := Saved
}
Test("population: the probe names only the costliest segments and sums the rest", _TMPP_DescribeRest)

_TMPP_ProbeTokens() {
	global _MenuDeferredProbe
	if !_TMPP_CanSample()
		return
	Saved := _MenuDeferredProbe
	try {
		_MenuDeferredProbe := 0
		AssertEqual(0, MenuDeferred_ProbeBegin("x"), "outside a deferred build there is no token")
		MenuDeferred_ProbeStep(0, "y")
		MenuDeferred_ProbeEnd(0)
		Probe := MenuDeferredProbe()
		_MenuDeferredProbe := Probe
		Probe.Begin("build")
		Token := MenuDeferred_ProbeBegin("list")
		AssertEqual(1, Token.Depth)
		MenuDeferred_ProbeStep(Token, "step_a")
		MenuDeferred_ProbeStep(Token, "step_b")
		AssertEqual(3, Probe.Stack.Length, "a step replaces the previous step inside its list")
		AssertEqual("step_b", Probe.Stack[3].Label)
		MenuDeferred_ProbeEnd(Token)
		AssertEqual(1, Probe.Stack.Length)
		AssertTrue(Probe.Segments.Has("step_a") && Probe.Segments.Has("list"))
	} finally _MenuDeferredProbe := Saved
}
Test("population: a renderer segment nests steps and closes them all", _TMPP_ProbeTokens)
