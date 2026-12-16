; tests/unit/menu/test_script_control_submenu.ahk

; ==============================================================================
; MODULE: Script-Control Submenu
; DESCRIPTION:
; « Raccourcis de gestion du script » showed a title check mark nobody could
; change: the submenu held only its four slots. It follows the maintainer's
; first-group rule now (2026-09-30): the switch of the chords, the restore of
; their preset, the clear to the system's behaviour, a separator, then the four
; slots, and its title in the Shortcuts submenu is ticked while the switch is
; on. These tests draw the real submenu and click its rows
; (script-chords-switch-2026-09-30).
; ==============================================================================

global _SCSM_SLOTS := ["script_altgr_enter", "script_altgr_backspace", "script_altgr_delete",
	"script_altgr_escape"]

; The text of the row at a zero-based position of a native menu.
_SCSM_LabelAt(TargetMenu, Position) {
	static MF_BYPOSITION := 0x400
	Length := DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", 0, "int", 0, "uint", MF_BYPOSITION, "int")
	Assert(Length >= 0, "GetMenuStringW must read row " . Position)
	Text := Buffer((Length + 1) * 2, 0)
	DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", Text, "int", Length + 1, "uint", MF_BYPOSITION, "int")
	return StrGet(Text, "UTF-16")
}

; The MF_* state bits of the row at a zero-based position.
_SCSM_StateAt(TargetMenu, Position) {
	return DllCall("GetMenuState", "ptr", TargetMenu.Handle, "uint", Position, "uint", 0x400, "uint")
}

; Runs Body with the script shortcut state a boot builds: the slots, their
; labels, every slot on its preset, and the switch at ChordsOn.
_SCSM_WithState(ChordsOn, Body) {
	global SCRIPT_SHORTCUT_SLOTS, SCRIPT_SHORTCUT_LABELS, ScriptShortcutAssignments, ScriptShortcutChordsOn
	global _SCSM_SLOTS
	SavedSlots := IsSet(SCRIPT_SHORTCUT_SLOTS) ? SCRIPT_SHORTCUT_SLOTS : unset
	SavedLabels := IsSet(SCRIPT_SHORTCUT_LABELS) ? SCRIPT_SHORTCUT_LABELS : unset
	SavedAssignments := IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset
	SavedOn := IsSet(ScriptShortcutChordsOn) ? ScriptShortcutChordsOn : unset
	SCRIPT_SHORTCUT_SLOTS := _SCSM_SLOTS
	SCRIPT_SHORTCUT_LABELS := Map()
	ScriptShortcutAssignments := Map()
	for Slot in _SCSM_SLOTS {
		SCRIPT_SHORTCUT_LABELS[Slot] := "sg_labels." . Slot
		ScriptShortcutAssignments[Slot] := ManifestRecommendedFor("shortcuts.script_control." . Slot)
	}
	ScriptShortcutChordsOn := ChordsOn
	try Body.Call()
	finally {
		SCRIPT_SHORTCUT_SLOTS := IsSet(SavedSlots) ? SavedSlots : unset
		SCRIPT_SHORTCUT_LABELS := IsSet(SavedLabels) ? SavedLabels : unset
		ScriptShortcutAssignments := IsSet(SavedAssignments) ? SavedAssignments : unset
		ScriptShortcutChordsOn := IsSet(SavedOn) ? SavedOn : unset
	}
}

; The drawn submenu: switch, restore, clear, separator, then the four slots, and
; the switch's tick and the title's tick follow the switch.
_SCSM_FirstGroupOrder() {
	_SCSM_WithState(true, _SCSM_AssertOrder.Bind(true))
	_SCSM_WithState(false, _SCSM_AssertOrder.Bind(false))
}
_SCSM_AssertOrder(ChordsOn) {
	global _SCSM_SLOTS
	static MF_CHECKED := 0x8, MF_SEPARATOR := 0x800
	Rendered := _SC_ScriptControlSubmenu(Map())
	try {
		AssertEqual(8, DllCall("GetMenuItemCount", "ptr", Rendered.Handle, "int"),
			"switch, restore, clear, separator and four slots")
		AssertEqual(t("menu.shortcuts.script_shortcuts_enable"), _SCSM_LabelAt(Rendered, 0), "the switch comes first")
		AssertEqual(ChordsOn, (_SCSM_StateAt(Rendered, 0) & MF_CHECKED) != 0, "the switch is ticked while it is on")
		AssertEqual(t("common.restore_recommended"), _SCSM_LabelAt(Rendered, 1), "the restore comes second")
		AssertEqual(t("common.clear_to_system"), _SCSM_LabelAt(Rendered, 2), "the clear comes third")
		Assert((_SCSM_StateAt(Rendered, 3) & MF_SEPARATOR) != 0, "a separator closes the first group")
		for Index, Slot in _SCSM_SLOTS {
			AssertEqual(1, InStr(_SCSM_LabelAt(Rendered, 3 + Index), LabelValue(t("sg_labels." . Slot), "")),
				Slot . " keeps its row, in order")
		}
	} finally Rendered.Delete()
	AssertEqual(ChordsOn, MenuRenderer_ResolveCheckedWhen("shortcuts_menu", "script_control", _SC_Getters()),
		"the Shortcuts submenu ticks the group's title while the switch is on")
}
Test("script-control submenu: switch, restore, clear, then the slots, and the title follows the switch (script-chords-switch-2026-09-30)",
	_SCSM_FirstGroupOrder)

; How many reloads the stub recorded: a live command must add none.
_SCSM_ReloadCount() {
	global _Stub_SentText
	Count := 0
	for Entry in _Stub_SentText {
		if IsObject(Entry) && Entry.HasOwnProp("kind") && Entry.kind == "reload_preserving_suspend"
			Count += 1
	}
	return Count
}

; Clicking the switch writes its new state and applies it live: no reload, the
; switch is published at once, so every chord's criterion reads it on the very
; next press, and the tray is rebuilt once. Off is written, on is the default
; and leaves no key (menu-live-apply-2026-12-03).
_SCSM_SwitchCase(StartOn) {
	global ConfigurationFile, _SCSM_SLOTS
	Fixture := _ScopeOwnerFixture(StartOn ? "" : '[shortcuts.script_control]`nchords_enabled = false`n')
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	Fixture.options["rebuild"] := CountRebuild
	ClickSwitch() {
		global _MenuDispatchCallbacks
		AssertEqual(StartOn, ScriptShortcutSlotRunsAction(_SCSM_SLOTS[1], false), "the chord starts as the switch says")
		ReloadsBefore := _SCSM_ReloadCount()
		Rendered := _SC_ScriptControlSubmenu(Fixture.options)
		Logged := []
		LoggerSetTestSink((Line) => Logged.Push(Line))
		try {
			ItemId := DllCall("GetMenuItemID", "ptr", Rendered.Handle, "int", 0, "uint")
			AssertTrue((_MenuDispatchCallbacks[ItemId])(), "the switch row must write and apply")
		} finally {
			LoggerClearTestSink()
			Rendered.Delete()
		}
		Joined := ""
		for Line in Logged
			Joined .= Line . "`n"
		AssertContains(Joined, "Feature toggled from the menu: '" . t("notify.script_control") . "' " . Chr(0x2192)
			. (StartOn ? " disabled." : " enabled."), "the switch is announced")
		AssertEqual(ReloadsBefore, _SCSM_ReloadCount(), "the switch applies live, without a reload")
		AssertEqual(!StartOn, ScriptShortcutChordsAreOn(), "the switch is live right after the click")
		AssertEqual(!StartOn, ScriptShortcutSlotRunsAction(_SCSM_SLOTS[1], false),
			"the chord's criterion follows the switch on the next press")
	}
	try {
		ConfigurationFile := Fixture.path
		Assert(FSWriteDurable(Fixture.path, Fixture.source))
		_SCSM_WithState(StartOn, ClickSwitch)
		AssertEqual(1, Rebuilds, "the tray is rebuilt once so its rows and hints follow")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		Section := Parsed.Has("shortcuts.script_control") ? Parsed["shortcuts.script_control"] : Map()
		if StartOn
			AssertEqual(0, Section.Get("chords_enabled", ""), "switching off is written")
		else
			AssertFalse(Section.Has("chords_enabled"), "switching on returns to the default")
	} finally {
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("script-control submenu: the switch row turns the chords off live (script-chords-switch-2026-09-30)",
	_SCSM_SwitchCase.Bind(true))
Test("script-control submenu: the switch row turns the chords back on live (script-chords-switch-2026-09-30)",
	_SCSM_SwitchCase.Bind(false))

; A directory cannot accept config.toml bytes. The real persistence refusal
; must stop before anything is published, keeping the current configuration
; and the live switch intact.
_SCSM_RefusedSwitchDoesNotApply() {
	Fixture := _ScopeOwnerFixture()
	Rebuilds := []
	Refuse() {
		AssertFalse(SetScriptShortcutChordsOn(false, Fixture.directory,
			() => Rebuilds.Push("rebuild")), "the actual writer refuses a directory target")
		AssertTrue(ScriptShortcutChordsAreOn(), "a refused write leaves the live switch as it was")
	}
	try {
		_SCSM_WithState(true, Refuse)
		AssertEqual(0, Rebuilds.Length, "a failed commit publishes nothing")
		AssertEqual(Fixture.source, FSReadStrict(Fixture.path), "the existing configuration stays byte-exact")
		Assert(DirExist(Fixture.directory), "the refusal cannot replace the directory")
	} finally _ScopeOwnerCleanup(Fixture)
}
Test("script-control submenu: refused persistence publishes nothing",
	_SCSM_RefusedSwitchDoesNotApply)

; The restore and the clear rows publish through the scope owner at once, with
; its backup, in one targeted commit, and apply it live instead of reloading: the restore returns every slot and the switch to their preset
; (absent keys), the clear writes "none" in every slot and keeps the switch;
; both drop the parameters of script bindings only. Before, each click reloaded
; the driver for about ten seconds (menu-live-apply-2026-12-03).
_SCSM_ScopeCase(Mode) {
	global GestureActionParameters, ConfigurationFile, _SCSM_SLOTS
	Source := '[shortcuts.script_control]`nchords_enabled = false`nscript_altgr_enter = "none"`nscript_altgr_delete = "open_url"`n'
		. '[action_parameters]`nscript__script_altgr_delete__open_url = "https://script.test"`n'
		. 'keyboard__meta_b__open_url = "https://keyboard.test"`n'
	Fixture := _ScopeOwnerFixture(Source)
	Source := Fixture.source
	Assert(FSWriteDurable(Fixture.path, Source))
	Receipt := 0, Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	Fixture.options["rebuild"] := CountRebuild
	Clicks := 0
	Click(Row) {
		global _MenuDispatchCallbacks
		; Each scope backup is created exclusively under its stamp: a second
		; click needs its own, as the real stamp's tick count gives it.
		Clicks += 1
		Fixture.options["stamp"] := "scope-test-" . Clicks
		Rendered := _SC_ScriptControlSubmenu(Fixture.options)
		try {
			ItemId := DllCall("GetMenuItemID", "ptr", Rendered.Handle, "int", Row, "uint")
			return (_MenuDispatchCallbacks[ItemId])()
		} finally Rendered.Delete()
	}
	ClickScopeRow() {
		ReloadsBefore := _SCSM_ReloadCount()
		Receipt := Click(Mode == "clear" ? 2 : 1)
		AssertEqual(ReloadsBefore, _SCSM_ReloadCount(), "the scope row applies live, without a reload")
		AssertTrue(Receipt, "the row commits at once, without a question")
		for Slot in _SCSM_SLOTS {
			Expected := Mode == "clear" ? "none" : ManifestRecommendedFor("shortcuts.script_control." . Slot)
			AssertEqual(Expected, ScriptShortcutAssignments[Slot], Slot . " is live right after the click")
			AssertEqual(Mode != "clear", ScriptShortcutSlotRunsAction(Slot, false),
				Slot . ": the chord's criterion follows on the next press")
		}
		AssertEqual(Mode != "clear", ScriptShortcutChordsAreOn(),
			Mode == "clear" ? "the clear leaves the switch as it is" : "the restore switches the chords back on")
		AssertFalse(GestureActionParameters.Has("script__script_altgr_delete__open_url"),
			"the live parameters drop the script binding's")
		AssertTrue(GestureActionParameters.Has("keyboard__meta_b__open_url"), "other bindings keep theirs")
		; The transition settled and gave admission back: the same row commits again.
		AssertTrue(Click(Mode == "clear" ? 2 : 1), "the commit releases its lease for the next click")
	}
	OldParameters := IsSet(GestureActionParameters) ? GestureActionParameters : unset
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	try {
		ConfigurationFile := Fixture.path
		GestureActionParameters := TOML_ParseFreshFile(Fixture.path)["action_parameters"].Clone()
		_SCSM_WithState(false, ClickScopeRow)
		AssertEqual(2, Rebuilds, "each click rebuilds the tray once")
		AssertFalse(FSStrictExists(ConfigTransitionWalPath(Fixture.options["locator"])) == 1,
			"no journal is left behind")
		AssertTrue(FSUtf8ExactMatches(ConfigUnusedKeysBackupPath(Fixture.path, "scope-test-1"), Source),
			"the first click backed up the file it changed")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		Section := Parsed.Has("shortcuts.script_control") ? Parsed["shortcuts.script_control"] : Map()
		for Slot in _SCSM_SLOTS {
			if (Mode == "clear")
				AssertEqual("none", Section.Get(Slot, ""), Slot . " is cleared to the system explicitly")
			else
				AssertFalse(Section.Has(Slot), Slot . " returns to its preset, the default")
		}
		if (Mode == "clear")
			AssertEqual(0, Section.Get("chords_enabled", ""), "the clear leaves the switch as it is")
		else
			AssertFalse(Section.Has("chords_enabled"), "the restore switches the chords back on")
		AssertFalse(Parsed["action_parameters"].Has("script__script_altgr_delete__open_url"),
			"a script binding's parameter goes with its slot")
		AssertEqual("https://keyboard.test", Parsed["action_parameters"]["keyboard__meta_b__open_url"],
			"other bindings keep their parameters")
	} finally {
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		GestureActionParameters := IsSet(OldParameters) ? OldParameters : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("script-control submenu: the restore row returns every chord to its preset live (script-chords-switch-2026-09-30)",
	_SCSM_ScopeCase.Bind("recommended"))
Test("script-control submenu: the clear row leaves every chord to the system live (script-chords-switch-2026-09-30)",
	_SCSM_ScopeCase.Bind("clear"))

; A slot picked in the action picker is live at once: the chord's criterion
; answers with the new action on the next press, and no reload runs.
_SCSM_SlotAssignmentIsLive() {
	global ConfigurationFile, _SCSM_SLOTS
	Fixture := _ScopeOwnerFixture()
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Rebuilds := 0
	CountRebuild() {
		Rebuilds += 1
		return 1
	}
	Assign() {
		Slot := _SCSM_SLOTS[1]
		Preset := ManifestRecommendedFor("shortcuts.script_control." . Slot)
		ReloadsBefore := _SCSM_ReloadCount()
		AssertTrue(SetScriptShortcutAction(Slot, "none", CountRebuild), "the slot is cleared")
		AssertEqual("none", ScriptShortcutLiveChords(false)["assignments"][Slot], "the chord reads the new action")
		AssertFalse(ScriptShortcutSlotRunsAction(Slot, false), "the cleared chord goes back to the system at once")
		AssertTrue(SetScriptShortcutAction(Slot, Preset, CountRebuild), "the slot takes its action back")
		AssertTrue(ScriptShortcutSlotRunsAction(Slot, false), "the chord runs its action again at once")
		AssertEqual(ReloadsBefore, _SCSM_ReloadCount(), "a slot change never reloads")
	}
	try {
		ConfigurationFile := Fixture.path
		_SCSM_WithState(true, Assign)
		AssertEqual(2, Rebuilds, "each assignment rebuilds the tray once")
	} finally {
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("script-control submenu: a slot's new action is live without a reload (menu-live-apply-2026-12-03)",
	_SCSM_SlotAssignmentIsLive)

; Click-to-live time of the clear row on the real filesystem and journal, the
; maintainer's case: it took ten seconds through a reload. Median and maximum
; go to stdout for the perf report; the budget is a loose ceiling for slow CI.
_SCSM_ScopeLiveTiming() {
	global GestureActionParameters, ConfigurationFile
	Fixture := _ScopeOwnerFixture()
	Fixture.options["rebuild"] := () => 1
	Samples := []
	Measure() {
		loop 15 {
			Mode := Mod(A_Index, 2) ? "clear" : "recommended"
			Fixture.options["stamp"] := "scope-timing-" . A_Index
			DllCall("QueryPerformanceFrequency", "int64*", &Freq := 0)
			DllCall("QueryPerformanceCounter", "int64*", &T0 := 0)
			Receipt := ScriptShortcutsApplyScope(Mode, Fixture.options)
			DllCall("QueryPerformanceCounter", "int64*", &T1 := 0)
			AssertTrue(Receipt, "each timed click commits live")
			Samples.Push((T1 - T0) * 1000.0 / Freq)
		}
	}
	OldParameters := IsSet(GestureActionParameters) ? GestureActionParameters : unset
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	try {
		ConfigurationFile := Fixture.path
		GestureActionParameters := Map()
		_SCSM_WithState(true, Measure)
	} finally {
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		GestureActionParameters := IsSet(OldParameters) ? OldParameters : unset
		_ScopeOwnerCleanup(Fixture)
	}
	Sorted := []
	for Value in Samples
		Sorted.Push(Value)
	loop Sorted.Length - 1 {
		loop Sorted.Length - A_Index {
			if Sorted[A_Index] > Sorted[A_Index + 1] {
				Swap := Sorted[A_Index], Sorted[A_Index] := Sorted[A_Index + 1], Sorted[A_Index + 1] := Swap
			}
		}
	}
	Median := Sorted[Sorted.Length // 2 + 1], Max := Sorted[Sorted.Length]
	FileAppend(Format("[perf] script chords scope click-to-live: n={1} median={2:.1f} ms max={3:.1f} ms`n",
		Sorted.Length, Median, Max), "*")
	Assert(Median < 1000, "the live scope stays far below the reload it replaced")
}
Test("script-control submenu: the clear row is live in well under a second (menu-live-apply-2026-12-03)",
	_SCSM_ScopeLiveTiming)
