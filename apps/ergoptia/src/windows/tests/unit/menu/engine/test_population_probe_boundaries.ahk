; tests/unit/menu/engine/test_population_probe_boundaries.ahk

; ==============================================================================
; MODULE: Deferred Menu Build Probe Tests
; DESCRIPTION:
; What the build probe of menu/engine/population.ahk adds up and prints, from
; fixed samples: a host without one of the process counters judges it too.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the probe's native sources fixed. Sample N reads field F as N * F.
_PPB_Fixed(Body) {
	State := {Sample: 0, Modules: 0, Objects: 0, Cycles: 0}
	Sample(*) {
		State.Sample += 1
		Fields := []
		loop MenuDeferredProbe.Fields
			Fields.Push(State.Sample * A_Index)
		return Fields
	}
	Kernel := DllCall("GetModuleHandle", "Str", "kernel32", "Ptr")
	Modules(*) => ++State.Modules > 1 && State.HasOwnProp("Loads") ? Map(Kernel, true) : Map()
	Objects(*) => ++State.Objects > 1 ? [13, 27] : [10, 20]
	Cycles(*) => 1000 * ++State.Cycles
	return _MWT_Override(_MenuDeferred_ProbeSample, Sample,
		() => _MWT_Override(ProcessLoadedModules, Modules,
			() => _MWT_Override(ProcessGuiObjects, Objects,
				() => _MWT_Override(ProcessThreadCycles, Cycles, () => Body.Call(State)))))
}

_PPB_AssertFields(Unit, Fields, What) {
	AssertEqual(MenuDeferredProbe.Fields, Fields.Length)
	for Index, Value in Fields
		AssertEqual(Unit * Index, Value, What . ", field " . Index)
}

_PPB_AddsUp(State) {
	Probe := MenuDeferredProbe()
	AssertEqual("A deferred build probe is described only once its build closed",
		_RRA_Message(() => Probe.Describe()))
	Probe.Begin("build")
	loop 2 {
		Probe.Begin("row")
		Probe.Unwind(1)
	}
	Probe.Unwind(0)
	_PPB_AssertFields(5, Probe.Totals, "the build runs from the first sample to the sixth")
	_PPB_AssertFields(2, Probe.Segments["row"].Own, "two rows of one sample each")
	_PPB_AssertFields(3, Probe.Segments["build"].Own, "the build's own cost leaves its rows out")
	AssertEqual(2, Probe.Segments["row"].Calls)
	AssertEqual(1, Probe.Segments["build"].Calls)
	Line := Probe.Describe()
	AssertContains(Line, "modules loaded: none; GDI +3, USER +7; ")
	AssertContains(Line, "; own costliest: | build x1: ")
	AssertFalse(InStr(Line, "other segment(s)"), "nothing is left to sum")
}
Test("menu probe: a segment's own cost leaves out those nested in it (menu-probe-boundaries)",
	(*) => _PPB_Fixed(_PPB_AddsUp))

_PPB_Describes(State) {
	global MENU_DEFERRED_PROBE_TOP
	State.Loads := true
	Saved := MENU_DEFERRED_PROBE_TOP, Costs := []
	Probe := MenuDeferredProbe()
	Probe.Totals := [0, 0, 0, 0, 0, 0, 0, 0]
	for Name in ["a", "b", "c", "d"]
		Probe.Segments[Name] := {Calls: 1, Own: [7, 1, 2, 3, 4, 5, 6, 8]}
	try {
		MENU_DEFERRED_PROBE_TOP := 2
		Line := _MWT_Override(_MenuDeferred_ProbeCost, (Self, Cost) => (Costs.Push(Cost.Clone()), "cost"),
			() => Probe.Describe())
	} finally MENU_DEFERRED_PROBE_TOP := Saved
	AssertContains(StrLower(Line), "modules loaded: kernel32.dll;")
	AssertContains(Line, " | a x1: cost | b x1: cost | 2 other segment(s): cost", "equal costs keep their order")
	AssertEqual("14|2|4|6|8|10|12|16", _TSCS_Join(Costs[Costs.Length]), "the rest is summed field by field")
}
Test("menu probe: the line names new modules and sums the segments it leaves out (menu-probe-boundaries)",
	(*) => _PPB_Fixed(_PPB_Describes))

_PPB_Tokens(State) {
	global _MenuDeferredProbe
	Saved := _MenuDeferredProbe
	try {
		_MenuDeferredProbe := 0
		AssertEqual("Integer", Type(MenuDeferred_ProbeBegin("x")), "outside a build there is no token")
		MenuDeferred_ProbeStep(0, "y")
		Probe := MenuDeferredProbe(), _MenuDeferredProbe := Probe
		Probe.Begin("build")
		Token := MenuDeferred_ProbeBegin("list")
		for Step in ["one", "two"] {
			MenuDeferred_ProbeStep(Token, Step)
			AssertEqual(3, Probe.Stack.Length, "a step is nested in its list, in its build")
			AssertEqual("list", Probe.Stack[2].Label)
			AssertEqual(Step, Probe.Stack[3].Label)
		}
		MenuDeferred_ProbeEnd(Token)
		AssertEqual(1, Probe.Stack.Length)
	} finally _MenuDeferredProbe := Saved
}
Test("menu probe: a step replaces the one before it inside its list (menu-probe-boundaries)",
	(*) => _PPB_Fixed(_PPB_Tokens))

_PPB_Texts() {
	Text := _MenuDeferred_ProbeCost([5000000000000, 1000000000, 2000000000, 0, 0, 0, 0, 0])
	AssertContains(Text, "5000000.0M cycles, ")
	AssertContains(Text, "kernel 100000.0 ms, user 200000.0 ms")
	Counters := Map(), Stats := {}
	Before := {Counters: Counters, Counts: Map(), Stats: Stats, Segments: Map("x", 3)}
	After := {Counters: Counters, Counts: Map("one", 1), Stats: Stats, Segments: Map("x", 5, "y", 1)}
	AssertEqual("counters moved: one+1; hot-path segments run: x x2, y x1",
		_MenuDeferred_CounterMoves(Before, After), "a name met for the first time moved from nothing")
	Kernel := DllCall("GetModuleHandle", "Str", "kernel32", "Ptr")
	User := DllCall("GetModuleHandle", "Str", "user32", "Ptr")
	Both := Map(Kernel, 1, User, 1), Expected := []
	for Module in Both
		Expected.Push(ProcessModuleBaseName(Module))
	AssertEqual(Expected[1] . ", " . Expected[2], _MenuDeferred_ModuleNames(Map(), Both))
}
Test("menu probe: costs, moved counters and modules are written exactly (menu-probe-boundaries)", _PPB_Texts)

_PPB_RowCount() {
	Empty := Menu()
	AssertEqual(0, _MenuDeferred_RowCount(Empty.Handle, Map()), "an empty menu has no row")
	Refusal := 0
	try _MenuDeferred_RowCount(0, Map())
	catch OSError as Err
		Refusal := Err
	AssertTrue(Refusal is OSError, "a menu that is gone cannot be counted")
	AssertEqual("GetMenuItemCount", Refusal.Extra)
	AssertEqual("_MenuDeferred_RowCount", Refusal.What)
	Looped := Menu(), Asked := {Count: 0}
	Looped.Add("row", (*) => 0)
	Back(*) => ++Asked.Count > 20 ? 0 : Looped.Handle
	AssertEqual(1, _MWT_Override(TrayMenuSubmenuHandle, Back, () => _MenuDeferred_RowCount(Looped.Handle, Map())),
		"a menu is counted once")
}
Test("menu probe: the rows of a build are counted once each (menu-probe-boundaries)", _PPB_RowCount)
