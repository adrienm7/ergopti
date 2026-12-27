; tests/unit/shortcuts/ui/test_menu_shortcuts_rows.ahk

; ==============================================================================
; MODULE: Shortcuts Submenu Rows and Commands (Windows)
; DESCRIPTION:
; What the key-combination and script-management rows read and write, how an
; extension submenu is named and counted, and what the menu says to the log.
; ==============================================================================

#Requires AutoHotkey v2.0

; Every line logged while Body runs, INFO included, whatever the level in force.
_SMK_Logged(Body) {
	global _LOGGER_INFO_ENABLED
	Logged := []
	OldInfo := _LOGGER_INFO_ENABLED
	_LOGGER_INFO_ENABLED := true
	LoggerSetTestSink((Line) => Logged.Push(Line))
	try Body.Call()
	finally {
		LoggerClearTestSink()
		_LOGGER_INFO_ENABLED := OldInfo
	}
	return Logged
}

_SMK_LineWith(Lines, Text) {
	for Line in Lines
		if InStr(Line, Text)
			return Line
	return ""
}

_SMK_DeferredGroup() {
	global _MenuPopulationBuilding, _MenuDeferredChildren
	Old := _MenuPopulationBuilding
	Child := 0
	try {
		_MenuPopulationBuilding := { base: MenuPopulation.Prototype }
		Child := _SC_GroupBuilders()["key_combinations"].Call()
		AssertEqual("key_combinations_group", _MenuDeferredChildren[Child.Handle].ListId,
			"the deferred submenu is counted and logged under its own name")
	} finally {
		_MenuPopulationBuilding := Old
		if Child {
			_MenuDeferredChildren.Delete(Child.Handle)
			Child.Delete()
		}
	}
}
Test("shortcuts rows: the deferred key-combination submenu carries its name", _SMK_DeferredGroup)

_SMK_CombinationsOff() {
	Check(Fixture) {
		global CategoryEnabled
		CategoryEnabled["KeyCombinations"] := false
		Target := _SC_KeyCombinationsSubmenu()
		AssertEqual(t("menu.shortcuts.key_combinations_enable"), _CTC_LabelAt(Target, 0))
		AssertFalse(_SMG_Ticked(Target, 0), "the switch reads off while the combinations are off")
		Target.Delete()
	}
	_SMG_With(Check)
}
Test("shortcuts rows: the key-combination switch is unchecked while off", _SMK_CombinationsOff)

_SMK_ToggleWritesTheNamedFile() {
	Check(Fixture) {
		global ScriptShortcutChordsOn
		Other := Fixture.directory . "\other.toml"
		Assert(FSWriteDurable(Other, '[script]`nlog_level = "INFO"`n'))
		Before := FSReadStrict(Fixture.path)
		Rebuilds := []
		Commands := _SC_ScriptControlCommands(Map("path", Other, "rebuild", () => (Rebuilds.Push(1), 1)))
		AssertTrue(Commands[MenuCommand.SCRIPT_CONTROL_TOGGLE].Call(), "the switch is stored")
		AssertFalse(ScriptShortcutChordsOn)
		AssertContains(FSReadStrict(Other), "chords_enabled", "the named file holds the switch")
		AssertEqual(Before, FSReadStrict(Fixture.path), "the user's own file is left alone")
		AssertEqual(1, Rebuilds.Length, "the given rebuild runs")
	}
	_SMG_With(Check)
}
Test("shortcuts rows: the script switch is written to the named file", _SMK_ToggleWritesTheNamedFile)

_SMK_ToggleWritesTheConfiguration() {
	Check(Fixture) {
		global ScriptShortcutChordsOn
		Commands := _SC_ScriptControlCommands(Map("rebuild", () => 1))
		AssertTrue(Commands[MenuCommand.SCRIPT_CONTROL_TOGGLE].Call())
		AssertFalse(ScriptShortcutChordsOn)
		AssertContains(FSReadStrict(Fixture.path), "chords_enabled", "without a path, config.toml is written")
	}
	_SMG_With(Check)
}
Test("shortcuts rows: the script switch is written to config.toml by default", _SMK_ToggleWritesTheConfiguration)

; Runs Body(Root) with an extensions folder holding one extension.
_SMK_Extension(Manifest, Body) {
	global _ExtensionsDir
	Saved := _ExtensionsDir
	Root := A_Temp . "\ergopti-smk-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount . "-" . Random(1, 999999)
	try {
		DirCreate(Root . "\smk-ext\shortcuts")
		FileAppend("; test extension`n", Root . "\smk-ext\shortcuts\menu.ahk", "UTF-8-RAW")
		if Manifest != ""
			FileAppend(Manifest, Root . "\smk-ext\manifest.toml", "UTF-8-RAW")
		_ExtensionsDir := Root
		Body.Call()
	} finally {
		_ExtensionsDir := Saved
		DirDelete(Root, true)
	}
}

_SMK_Submenu(Rows) {
	for Row in Rows
		if Row is Map && Row.Has("submenu")
			return Row
	return 0
}

_SMK_Release(Sub) {
	Sub.Delete()
	MenuDispatcher_PruneMenu(Sub)
}

; The manifest is UTF-8 whatever the encoding the script reads files with.
_SMK_Utf8Name() {
	Check() {
		Saved := A_FileEncoding
		try {
			FileEncoding("CP1252")
			Row := _SMK_Submenu(_SC_ExtensionRows())
		} finally FileEncoding(Saved)
		AssertEqual(Chr(0x00C9) . "clairs", Row["label"])
		_SMK_Release(Row["submenu"])
	}
	_SMK_Extension('name = "' . Chr(0x00C9) . 'clairs"`n', Check)
}
Test("shortcuts rows: an accented extension name is read as UTF-8", _SMK_Utf8Name)

; Someone replacing the menu constructor's call gets no extension list at all:
; the replacement is never run.
_SMK_ReplacedConstructor() {
	Check() {
		Seen := { Calls: 0, Menus: [] }
		MenuRenderer_ConstructObservedMenu.DefineProp("Call", { Call: _SMK_FakeConstructor.Bind(Seen) })
		try Rows := _SC_ExtensionRows()
		finally MenuRenderer_ConstructObservedMenu.DeleteProp("Call")
		AssertEqual(0, Seen.Calls, "a replaced constructor is not run")
		AssertTrue(Rows is Array, "the list provider still answers a list")
		AssertEqual(0, Rows.Length, "no extension rows, not even their separator")
	}
	_SMK_Extension("", Check)
}
_SMK_FakeConstructor(Seen, *) {
	Seen.Calls += 1
	Fake := Menu()
	Fake.ObservedOutcome := "empty"
	Seen.Menus.Push(Fake)
	return Fake
}
Test("shortcuts rows: a replaced extension constructor is refused", _SMK_ReplacedConstructor)

; A row grayed without being disabled is not an entry the user can run.
_SMK_GrayedOnly() {
	Target := Menu()
	Target.Add("live", (*) => 1)
	Target.Add("gray", (*) => 1)
	DllCall("EnableMenuItem", "ptr", Target.Handle, "uint", 1, "uint", 0x401)
	AssertEqual(1, _SC_ExtensionEntryCount(Target))
	Target.Delete()
}
Test("shortcuts rows: a grayed extension row is not counted", _SMK_GrayedOnly)

; The wrap-symbol title answers that its count is known, so a frame that hides an
; unknown count still shows it.
_SMK_WrapCountIsPresent() {
	Visibility := 0
	for Item in _MR_GetManifestRoot()["shortcut_wrap_frame"]
		if Item.Get("id", "") == "shortcut_wrap_symbols_ahk"
			Visibility := Item["caption_count_policy"]["visibility"]
	Original := Visibility["ahk"]
	try {
		Visibility["ahk"] := "available"
		Rows := _SC_WrapSymbolRows()
		AssertContains(Rows[1]["label"], " (" . FmtCount(WrapSymbols_EnabledCount()) . ")")
	} finally Visibility["ahk"] := Original
}
Test("shortcuts rows: the wrap-symbol count is reported as known", _SMK_WrapCountIsPresent)

_SMK_RefusedRebuildLogged() {
	Logged := _SMK_Logged(() => _WS_MenuRebuildAfterCommit(1, () => 0))
	AssertContains(_SMK_LineWith(Logged, "refused the durable wrap-symbol projection"), "WrapSymbols")
}
Test("shortcuts rows: a refused rebuild after a wrap-symbol change is logged", _SMK_RefusedRebuildLogged)

_SMK_LiveScopeLogged() {
	Options := Map("path", "C:\smk\config.toml", "follow", (Changes) => true)
	Logged := _SMK_Logged(() => ShortcutsScopeRunLive("clear", Options, (Owned) => Map("status", "committed")))
	AssertContains(_SMK_LineWith(Logged, "Shortcuts scope 'clear' applied live, without a reload."), "Shortcuts")
}
Test("shortcuts rows: a scope applied live is logged with its mode", _SMK_LiveScopeLogged)

_SMK_FollowRefusedRebuild() {
	Check(Rebuilds) {
		Logged := _SMK_Logged(() => ShortcutsScopeFollow(Map(), () => 0))
		Line := _SMK_LineWith(Logged, "the tray rebuild was refused")
		AssertContains(Line, "Shortcuts", "the refusal is filed under the Shortcuts module")
	}
	_SMS_Followable('[script]`nlog_level = "INFO"`n', Check)
}
Test("shortcuts rows: a tray refused after a followed scope is filed under Shortcuts", _SMK_FollowRefusedRebuild)

; The written file sets a chord delay; the row turns the script chords on.
_SMK_Publication() {
	Check() {
		global ScriptShortcutChordsOn
		Path := "C:\smkfixture\config.toml"
		Content := '[mod_combos]`nsimultaneous_threshold_ms = 123`n'
		Rows := [{ Section: ConfigKey.SHORTCUTS_SCRIPT_CONTROL, Key: "chords_enabled", Value: true }]
		Publish := ShortcutsScopeLiveState(Path, Map(), Rows, [_SMS_Image(Path, Content)])
		AssertFalse(ScriptShortcutChordsOn)
		Logged := _SMK_Logged(Publish)
		AssertEqual(123, KeyCombinationChordCurrentSettings()[ConfigLeaf.SIMULTANEOUS_THRESHOLD_MS],
			"the combinations take their written delay")
		AssertTrue(ScriptShortcutChordsOn, "the script chord switch takes its written state")
		AssertContains(_SMK_LineWith(Logged, "Auto-off settings"), "Auto-off settings restored:")
	}
	_SMS_LiveState(Check)
}
Test("shortcuts rows: the published scope moves the combinations, the script chords and CapsWord", _SMK_Publication)

; A section spelled with an escape TOML does not have refuses the scope.
_SMK_BadKeyPath() {
	AssertThrows(() => _SC_ScopeRowNamesFeature(Map(), { Section: 'shortcuts."a\q"', Key: "x" }),
		"an invalid section path is refused, not read loosely")
}
Test("shortcuts rows: a scope row with an invalid section path is refused", _SMK_BadKeyPath)

_SMK_EmptyActionRefused() {
	Check() {
		global GESTURE_ACTIONS
		AssertFalse(GESTURE_ACTIONS.Has(""))
		Failure := 0
		try _SC_ScopeKeyboardCandidate([{ Section: ConfigKey.SHORTCUTS_KEYBOARD, Key: "meta_a", Value: "" }], Map())
		catch ValueError as Err
			Failure := Err
		AssertTrue(Failure != 0, "an empty action name is not an action")
		AssertEqual("_SC_ScopeKeyboardCandidate", Failure.What, "the error names the reader that refused")
	}
	_SMS_Keyboard(Check)
}
Test("shortcuts rows: an empty keyboard action refuses the scope", _SMK_EmptyActionRefused)
