; tests/unit/menu/test_deferred_children.ahk

; ==============================================================================
; MODULE: A submenu built at its first open
; DESCRIPTION:
; A tray rebuild publishes the root and leaves each heavy submenu as one
; placeholder row, built before Windows paints it. Rows are therefore read from
; the state of the moment the user looks, and a failed build must neither lose
; the row nor leave a placeholder nothing will ever fill.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with an empty registry, restoring the published owner and SubMenus.
_MDC_Run(Body) {
	global _MenuDeferredChildren, _MenuPopulationPublished, _MenuPopulationBuilding, SubMenus
	SavedPublished := _MenuPopulationPublished, SavedBuilding := _MenuPopulationBuilding
	SavedChildren := _MenuDeferredChildren
	SavedSubMenus := IsSet(SubMenus) ? SubMenus : unset
	_MenuDeferredChildren := Map(), _MenuPopulationPublished := false, _MenuPopulationBuilding := false
	SubMenus := Map()
	try Body.Call()
	finally {
		_MenuDeferredChildren := SavedChildren
		_MenuPopulationPublished := SavedPublished, _MenuPopulationBuilding := SavedBuilding
		SubMenus := IsSet(SavedSubMenus) ? SavedSubMenus : unset
	}
}

_MDC_FirstCaption(Child) {
	return TrayMenuItemCount(Child) ? TrayMenuHandleItemCaption(Child.Handle, 0) : ""
}

_MDC_BuildsOnceAtFirstOpen() {
	Builds := 0, Seen := "before"
	Fill(Target) {
		Builds += 1
		Target.Add(Seen, (*) => 0)
	}
	Child := MenuDeferred_Create(Fill, "test_list")
	AssertEqual(1, TrayMenuItemCount(Child), "a published child keeps one row, so its parent is drawn")
	AssertTrue(TrayMenuHandleItemState(Child.Handle, 0) & 0x3, "the placeholder cannot be clicked")
	AssertEqual(0, Builds, "nothing is built before the open")
	Seen := "after"
	AssertTrue(MenuDeferred_Build(Child.Handle))
	AssertEqual("after", _MDC_FirstCaption(Child), "rows come from the state at the open, and replace the placeholder")
	AssertEqual(1, TrayMenuItemCount(Child))
	AssertFalse(MenuDeferred_Build(Child.Handle), "a second open has nothing to build")
	AssertEqual(1, Builds)
}
Test("menu deferred: a child is built once, from the state at its first open", () => _MDC_Run(_MDC_BuildsOnceAtFirstOpen))

_MDC_FailureKeepsPlaceholderAndRetries() {
	Fails := true
	Fill(Target) {
		Target.Add("partial", (*) => 0)
		if Fails
			throw Error("refused")
		Target.Add("complete", (*) => 0)
	}
	Child := MenuDeferred_Create(Fill, "test_list")
	Caption := _MDC_FirstCaption(Child)
	AssertThrows(() => MenuDeferred_Build(Child.Handle), "a refused build reaches its caller")
	AssertEqual(Caption, _MDC_FirstCaption(Child), "no partial row stays: the placeholder is back")
	AssertEqual(1, TrayMenuItemCount(Child))
	Fails := false
	AssertTrue(MenuDeferred_Build(Child.Handle), "the next open tries again")
	AssertEqual(2, TrayMenuItemCount(Child))
}
Test("menu deferred: a failed build leaves no partial row and the next open retries", () => _MDC_Run(_MDC_FailureKeepsPlaceholderAndRetries))

; The build marked its entry busy and published its probe before the block that
; undoes both. A diagnostic sample that failed there left the submenu busy: every
; later open was refused as a reentry until the driver restarted.
_MDC_FailedProbeReleasesTheEntry() {
	global _MenuDeferredChildren, _MenuDeferredProbe
	Fill(Target) => Target.Add("row", (*) => 0)
	Child := MenuDeferred_Create(Fill, "test_list")
	Caption := _MDC_FirstCaption(Child)
	Refuse(*) {
		throw OSError(120, -1, "refused sample")
	}
	Original := MenuDeferredProbe.Prototype.GetOwnPropDesc("Begin")
	MenuDeferredProbe.Prototype.DefineProp("Begin", { Call: Refuse })
	try AssertThrows(() => MenuDeferred_Build(Child.Handle), "a refused sample reaches the caller")
	finally MenuDeferredProbe.Prototype.DefineProp("Begin", Original)
	AssertEqual(0, _MenuDeferredProbe, "no probe leaks into the next menu")
	AssertFalse(_MenuDeferredChildren[Child.Handle].Busy, "the next open may try again")
	AssertEqual(Caption, _MDC_FirstCaption(Child), "the placeholder stays")
}
Test("menu deferred: a failed diagnostic sample leaves the submenu openable (menu-deferred-probe-stuck)",
	() => _MDC_Run(_MDC_FailedProbeReleasesTheEntry))

_MDC_ReentryIsRefused() {
	Child := 0, Refused := false
	Fill(Target) {
		try MenuDeferred_Build(Child.Handle)
		catch MenuPopulationReentryError
			Refused := true
		Target.Add("row", (*) => 0)
	}
	Child := MenuDeferred_Create(Fill, "test_list")
	AssertTrue(MenuDeferred_Build(Child.Handle))
	AssertTrue(Refused, "an open during its own build is refused, never a second build")
}
Test("menu deferred: a build cannot reenter itself", () => _MDC_Run(_MDC_ReentryIsRefused))

_MDC_NestedPickersStayDeferred() {
	global _MenuPopulationPublished, _MenuPopulationBuilding
	Owner := MenuPopulation(), _MenuPopulationPublished := Owner
	During := 0
	Fill(Target) {
		During := _MenuPopulationBuilding
		Target.Add("row", (*) => 0)
	}
	Child := MenuDeferred_Create(Fill, "test_list")
	MenuDeferred_Build(Child.Handle)
	AssertEqual(Owner, During, "nested pickers belong to the published owner during the build")
	AssertEqual(false, _MenuPopulationBuilding, "the build restores what it interrupted")
}
Test("menu deferred: a build works under the published owner and restores the previous one", () => _MDC_Run(_MDC_NestedPickersStayDeferred))

_MDC_RetireKeepsWhatSubMenusHold() {
	global _MenuDeferredChildren, SubMenus
	Fill(Target) => Target.Add("row", (*) => 0)
	Live := MenuDeferred_Create(Fill, "test_list")
	Held := MenuDeferred_Create(Fill, "test_list")
	Gone := MenuDeferred_Create(Fill, "test_list")
	SubMenus["Held"] := Held
	MenuDeferred_Retire(Map(Live.Handle, true))
	AssertTrue(_MenuDeferredChildren.Has(Live.Handle), "a reachable child stays")
	AssertTrue(_MenuDeferredChildren.Has(Held.Handle),
		"SubMenus outlives a refused publication and reaches the tray through a bare initMenu")
	AssertFalse(_MenuDeferredChildren.Has(Gone.Handle), "an unreachable child is forgotten")
}
Test("menu deferred: retirement spares a child SubMenus can still publish", () => _MDC_Run(_MDC_RetireKeepsWhatSubMenusHold))

_MDC_ReplayBuildsTheWholeTree() {
	global _MenuDeferredChildren
	Fill(Target) => Target.Add("row", (*) => 0)
	First := MenuDeferred_Create(Fill, "test_list"), Second := MenuDeferred_Create(Fill, "test_list")
	Owner := MenuPopulation()
	Owner.CompleteReplayIdentity("@feature:none")
	AssertEqual(0, _MenuDeferredChildren.Count, "a replayed click may name a row of any unbuilt submenu")
	AssertEqual("row", _MDC_FirstCaption(First))
	AssertEqual("row", _MDC_FirstCaption(Second))
}
Test("menu deferred: a reload replay builds every child before it searches", () => _MDC_Run(_MDC_ReplayBuildsTheWholeTree))

_MDC_NoOwnerBuildsAtOnce() {
	global _MenuPopulationBuilding, _MenuDeferredChildren
	Fill(Target) => Target.Add("row", (*) => 0)
	AssertEqual("row", _MDC_FirstCaption(MenuDeferOrBuild(Fill, "test_list")), "with no build owner the rows exist at once")
	AssertEqual(0, _MenuDeferredChildren.Count)
	_MenuPopulationBuilding := MenuPopulation()
	Child := MenuDeferOrBuild(Fill, "test_list")
	AssertTrue(_MenuDeferredChildren.Has(Child.Handle), "inside a build the child waits for its open")
}
Test("menu deferred: only a population build defers", () => _MDC_Run(_MDC_NoOwnerBuildsAtOnce))

; A rebuild once replayed the boot snapshot only to discard it, and that read
; refuses as soon as a save has changed config.toml: the rebuild failed. Once the
; options are restored, no rebuild may read the snapshot at all.
_MDC_RebuildNeverReplaysTheBootSnapshot() {
	Body := _DriverFuncBody("_MI_StageLlm")
	Guard := InStr(Body, "if !_LLM_Menu_Loaded {")
	Read := InStr(Body, "LLM_Menu_BuildSavedOpts(_IniCache)")
	Close := InStr(Body, "}", , Read)
	Init := InStr(Body, "LLM_Menu_Init(_LlmSavedOpts")
	AssertTrue(Guard > 0 && Read > Guard && Close > Read && Init > Close,
		"only the build that restores the options reads the boot snapshot")
}
Test("menu rebuild: restored AI options never read the boot snapshot again (stale-boot-snapshot-replayed-by-rebuild)",
	_MDC_RebuildNeverReplaysTheBootSnapshot)

; The handler ran from a real WM_INITMENUPOPUP inside TrackPopupMenu, with the
; submenu already attached: deleting its placeholder there must not lose the
; handle or the rows. No timer runs in that loop, but WM_ENTERIDLE is sent from
; it: each idle posts the next key, and a bounded count ends the menu whatever
; happens, so this test cannot leave a modal loop open. The build runs in that
; message's own thread, outside this test's call: its failure is kept and thrown
; here, or the runner's handler of fatal errors would end the whole run.
_MDC_RealPopupOpenBuildsTheRows() {
	global _MenuPopulationPublished
	Owner := MenuPopulation(), _MenuPopulationPublished := Owner
	Built := 0, RowsAfterBuild := 0
	Fill(Target) {
		Built += 1
		Target.Add("real row one", (*) => 0)
		Target.Add("real row two", (*) => 0)
		RowsAfterBuild := TrayMenuItemCount(Target)
	}
	Root := Menu()
	Child := MenuDeferred_Create(Fill, "test_list")
	Root.Add("opens", Child)
	Handle := Child.Handle
	Keys := [0x28, 0x27], Idles := 0
	OnIdle(*) {
		Idles += 1
		if Idles > 200 || !Keys.Length {
			DllCall("EndMenu")
			return
		}
		PostMessage(0x100, Keys.RemoveAt(1), 0, , "ahk_class #32768")
	}
	Failure := 0
	KeepFailure(Err, *) {
		Failure := Err
		return 1
	}
	PreviousHidden := DetectHiddenWindows(true)
	OnMessage(0x121, OnIdle)
	OnError(KeepFailure, -1)
	try Root.Show(0, 0)
	finally {
		OnError(KeepFailure, 0)
		OnMessage(0x121, OnIdle, 0)
		DetectHiddenWindows(PreviousHidden)
	}
	if Failure
		throw Failure
	AssertEqual(1, Built, "the native open built the rows")
	AssertEqual(2, RowsAfterBuild, "the placeholder went and both rows arrived")
	AssertEqual(Handle, Child.Handle, "the attached child keeps its native identity")
	AssertEqual(Handle, TrayMenuSubmenuHandle(Root.Handle, 0), "the parent row still opens the same menu")
	AssertEqual("real row one", _MDC_FirstCaption(Child))
}
Test("menu deferred: a real native open swaps the placeholder inside WM_INITMENUPOPUP", () => _MDC_Run(_MDC_RealPopupOpenBuildsTheRows))

_MDC_ProbeNamesTheCostliestCall() {
	global _MenuDeferredProbe
	AssertEqual(0, MenuDeferred_ProbeBegin("outside"), "outside a deferred build a renderer step costs nothing")
	Seen := 0, Label := ""
	Fill(Target) {
		Seen := _MenuDeferredProbe
		Token := MenuDeferred_ProbeBegin("test_menu")
		MenuDeferred_ProbeStep(Token, "test_menu/cheap")
		MenuDeferred_ProbeStep(Token, "test_menu/busy")
		Started := A_TickCount
		while A_TickCount - Started < 20
			Label .= "x"
		MenuDeferred_ProbeStep(Token, "test_menu/cheap")
		MenuDeferred_ProbeEnd(Token)
		Target.Add("row", (*) => 0)
	}
	Child := MenuDeferred_Create(Fill, "test_list")
	AssertTrue(MenuDeferred_Build(Child.Handle))
	AssertTrue(Seen is MenuDeferredProbe, "the build publishes its probe to the renderer")
	AssertEqual(0, _MenuDeferredProbe, "the build restores the probe it found")
	AssertEqual(0, Seen.Stack.Length, "every segment closed with the build")
	AssertEqual(2, Seen.Segments["test_menu/cheap"].Calls, "a step met twice is one segment")
	Own := 0
	for , Segment in Seen.Segments
		Own += Segment.Own[1]
	AssertEqual(Seen.Totals[1], Own, "own costs partition the build: nested segments are not billed twice")
	Text := Seen.Describe()
	AssertContains(Text, "own costliest: | test_menu/busy x1: ", "the busy step is named first")
	AssertContains(Text, "modules loaded: ")
	AssertContains(Text, "counters moved: ")
}
Test("menu deferred: the build probe names the costliest call inside it", () => _MDC_Run(_MDC_ProbeNamesTheCostliestCall))

_MDC_ProbeReleasedByAFailedBuild() {
	global _MenuDeferredProbe
	Fill(Target) {
		MenuDeferred_ProbeStep(MenuDeferred_ProbeBegin("test_menu"), "test_menu/refused")
		throw Error("refused")
	}
	Child := MenuDeferred_Create(Fill, "test_list")
	AssertThrows(() => MenuDeferred_Build(Child.Handle))
	AssertEqual(0, _MenuDeferredProbe, "a refused build leaves no probe for the next renderer call")
}
Test("menu deferred: a refused build releases its probe", () => _MDC_Run(_MDC_ProbeReleasedByAFailedBuild))

; Two categories of one list built at the same cost wrote the same build line;
; the logger folded the second as a repeat and the startup smoke paired every
; build with the wrong probe (CI 2026-12-16). Each build line names its menu.
_MDC_EachBuildLineNamesItsMenu() {
	global _LOGGER_TEST_SINK
	Lines := []
	Snapshot := _TLOG_CaptureLoggerState()
	SavedSink := _LOGGER_TEST_SINK
	try {
		_ResetLogger()
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		Fill(Target) => Target.Add("row", (*) => 0)
		First := MenuDeferred_Create(Fill, "test_list")
		Second := MenuDeferred_Create(Fill, "test_list")
		AssertTrue(MenuDeferred_Build(First.Handle))
		AssertTrue(MenuDeferred_Build(Second.Handle))
	} finally {
		_LOGGER_TEST_SINK := SavedSink
		_TLOG_RestoreLoggerState(Snapshot)
	}
	Built := []
	for Line in Lines
		if InStr(Line, "Deferred submenu 'test_list' built in")
			Built.Push(Line)
	AssertEqual(2, Built.Length, "both builds are logged, none folded as a repeat")
	AssertContains(Built[1], "(menu " . First.Handle . ")")
	AssertContains(Built[2], "(menu " . Second.Handle . ")")
}
Test("menu deferred: each build line names its menu, so none folds as a repeat", () => _MDC_Run(_MDC_EachBuildLineNamesItsMenu))

; The probe's native reads live in core/events/boot_clock.ahk; each one answers
; for this very process, so a wrong handle or offset shows as a wrong value.
_MDC_ProbeProcessCountersAreThisProcess() {
	Before := ProcessProbeCounters()
	AssertEqual(7, Before.Length, "cycles, kernel, user, page faults, reads, read bytes, other I/O")
	for Value in Before
		AssertTrue(IsInteger(Value) && Value >= 0, "every counter is a non-negative integer")
	Started := A_TickCount
	while A_TickCount - Started < 20
		continue
	After := ProcessProbeCounters()
	AssertTrue(After[1] > Before[1], "the busy wait ran thread cycles")
	AssertTrue(ProcessThreadCycles() >= After[1], "the thread cycle reading only advances")
	Modules := ProcessLoadedModules()
	Kernel32 := DllCall("GetModuleHandle", "Str", "kernel32", "Ptr")
	AssertTrue(Modules.Has(Kernel32), "the census holds every loaded module")
	AssertEqual("kernel32.dll", StrLower(ProcessModuleBaseName(Kernel32)))
	Objects := ProcessGuiObjects()
	AssertTrue(Objects[1] > 0 && Objects[2] > 0, "a script with a hidden window owns GDI and USER objects")
	Age := ProcessAgeMs()
	AssertTrue(Age >= A_TickCount - Started && Age < 86400000, "the process started before this test")
}
Test("menu deferred: the probe's process counters read this process", _MDC_ProbeProcessCountersAreThisProcess)
