; tests/unit/menu/builder/test_menu_tray_globals.ahk

; ==============================================================================
; MODULE: Tray Category Tables, Actions and Application Lists
; DESCRIPTION:
; The category tables menu/ui/tray_menu.ahk declares, its touchpad action, the
; standalone tray actions of menu/ui/builder/actions.ahk and the application
; list rows of menu/ui/builder/hotstring_app_rows.ahk: the picker they open and
; the default writer they save through.
;
; FEATURES & RATIONALE:
; 1. EnsurePersonalShortcutsFile belongs to the entry script, which the suite
;    does not load: the double here refuses and records its arguments.
; ==============================================================================

#Requires AutoHotkey v2.0

global _TMTG_EnsureCalls := []

EnsurePersonalShortcutsFile(Path, AllowReload := true, *) {
	global _TMTG_EnsureCalls
	_TMTG_EnsureCalls.Push([Path, AllowReload])
	return false
}





; =====================================
; =====================================
; ======= 1/ Category tables ==========
; =====================================
; =====================================

_TMTG_CategoryTables() {
	global _LegacyTopCategoryMap, _V1CatToV2CatMap, _FLAT_HOTSTRING_V1_CATS
	for Category in ["Autocorrection", "DistancesReduction", "SFBsReduction", "Rolls", "MagicKey"] {
		Flat := false
		for Name in _FLAT_HOTSTRING_V1_CATS
			Flat := Flat || Name == Category
		AssertTrue(Flat, Category . " is drawn as a flat list of switches")
		AssertEqual("hotstrings." . _V1CatToV2CatMap[Category], _LegacyTopCategoryMap[Category],
			Category . ": both tables name the same section")
		Assert(ManifestFeaturesForSection(_LegacyTopCategoryMap[Category]).Length > 0,
			Category . " maps to a section that declares switches")
	}
	for Category in ["Layout", "Shortcuts"]
		Assert(ManifestFeaturesForSection(_LegacyTopCategoryMap[Category]).Length > 0, Category)
	for Category, Section in Map("Gestures", "gestures", "DynamicHotstrings", ConfigKey.HOTSTRINGS_DYNAMIC,
			"Personal", ConfigKey.HOTSTRINGS_PERSONAL)
		AssertEqual(Section, _LegacyTopCategoryMap[Category], Category)
}
Test("tray tables: each category names the section its switches live in", _TMTG_CategoryTables)





; =====================================
; =====================================
; ======= 2/ Tray actions =============
; =====================================
; =====================================

_TMTG_Touchpad() {
	Said := []
	TestMsgBoxResponder((Text, *) => Said.Push(Text))
	try {
		_GestureAutoConfigureActionDone(true)
		AssertEqual(0, Said.Length, "a configured touchpad raises no dialog")
		_GestureAutoConfigureActionDone(false)
		AssertEqual(1, Said.Length, "a failure is told")
		AssertEqual(t("dialog.gestures.auto_configure_error"), Said[1])
		Suspend(true)
		try Seen := _TMCR_Observe(() => GestureAutoConfigureAction())
		finally Suspend(false)
		AssertContains(Seen.log, "The touchpad auto-configure was refused while paused.")
		AssertEqual(1, Said.Length, "a paused refusal opens no dialog")
	} finally TestMsgBoxResponder("")
}
Test("tray actions: the touchpad setup tells a failure and waits while paused", _TMTG_Touchpad)

_TMTG_PersonalRefused() {
	global ScriptInformation, _TMTG_EnsureCalls
	Saved := IsSet(ScriptInformation) ? ScriptInformation : unset
	try {
		ScriptInformation := Map("PersonalAhkPath", "Z:\nowhere\personal_shortcuts.ahk")
		_TMTG_EnsureCalls := []
		Answer := ""
		Seen := _TMCR_Observe(() => Answer := OpenPersonalShortcuts())
		AssertEqual(false, Answer, "nothing is opened")
		AssertEqual(1, _TMTG_EnsureCalls.Length)
		AssertEqual("Z:\nowhere\personal_shortcuts.ahk", _TMTG_EnsureCalls[1][1], "the configured file")
		AssertEqual(false, _TMTG_EnsureCalls[1][2], "opening the file never reloads the driver")
		AssertContains(Seen.log, "the personal shortcuts bootstrap")
	} finally ScriptInformation := IsSet(Saved) ? Saved : unset
}
Test("tray actions: a personal file that cannot be created is reported, not opened", _TMTG_PersonalRefused)

_TMTG_Openers() {
	global _LogsDir, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _NotifierDisplaySink
	Saved := IsSet(_LogsDir) ? _LogsDir : ""
	SavedSink := _NotifierDisplaySink
	SavedPending := _LOGGER_PENDING, SavedErrors := _LOGGER_PENDING_ERRORS
	Fixture := _ScopeOwnerFixture()
	Root := Fixture.directory
	Notices := []
	Show(Message, *) {
		Notices.Push(Message)
		return 1
	}
	try {
		FileAppend("x", Root . "\file")
		; The suite starts no log file: nothing queued means the files are current.
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := []
		_LogsDir := Root
		NotifierSetDisplaySink(Show)
		AssertEqual(true, OpenErrorLog())
		AssertEqual(1, Notices.Length, "with no errors file the user is told")
		AssertEqual(t("menu.debug.no_errors_today"), Notices[1])
		_LogsDir := Root . "\file\sub"
		AssertEqual(false, OpenLogsFolder(), "a folder that cannot be created opens nothing")
	} finally {
		_LogsDir := Saved
		NotifierSetDisplaySink(SavedSink)
		_LOGGER_PENDING := SavedPending, _LOGGER_PENDING_ERRORS := SavedErrors
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("tray actions: the log openers answer for what they did", _TMTG_Openers)

; The starter file follows the banner convention its owner is told to keep: each
; ruler is as long as the title it frames.
_TMTG_TemplateBanners() {
	Lines := StrSplit(PersonalShortcutsTemplate(), "`n")
	Framed := 0, Rulers := []
	for Index, Line in Lines {
		if RegExMatch(Line, "^; =+$")
			Rulers.Push(StrLen(Line))
		if !RegExMatch(Line, "^; =+ \d/ .+ =+$")
			continue
		Framed += 1
		for Offset in [-2, -1, 1, 2]
			AssertEqual(StrLen(Line), StrLen(Lines[Index + Offset]), "ruler around " . Line)
		for Offset in [-2, -1, 1, 2]
			Assert(RegExMatch(Lines[Index + Offset], "^; =+$"), "a ruler frames " . Line)
	}
	AssertEqual(2, Framed, "the two sections are framed")
	AssertEqual(10, Rulers.Length, "the module header and both sections are ruled")
	AssertEqual(Rulers[1], Rulers[2], "the module header rulers match")
}
Test("tray actions: the starter file keeps the banner convention", _TMTG_TemplateBanners)





; =========================================
; =========================================
; ======= 3/ Application lists ============
; =========================================
; =========================================

_TMTG_LiveList() {
	global Features
	Saved := Features
	try {
		Features := Map("hotstrings", Map(ConfigLeaf.DISABLED_APPS, ["x.exe", "y.exe"]))
		AssertEqual(2, HotstringListedApps(ConfigLeaf.DISABLED_APPS).Length, "the live list when none is given")
		AssertContains(_HS_DisabledAppRows(unset, (*) => 0)[1]["label"], "2")
		Features := 0
		AssertEqual(0, HotstringListedApps(ConfigLeaf.DISABLED_APPS).Length, "no live settings, no application")
	} finally Features := Saved
}
Test("tray app lists: the rows count the live list", _TMTG_LiveList)

_TMTG_DefaultWrite(Fixture, *) {
	global _TrayRootRequestedGeneration, _TrayRootActive
	SavedActive := _TrayRootActive, SavedGeneration := _TrayRootRequestedGeneration
	try {
		_TrayRootActive := true
		Before := _TrayRootRequestedGeneration
		AssertThrows(() => _HS_AppListWrite(ConfigLeaf.DISABLED_APPS, "a.exe"))
		Seen := _TMCR_Observe(() => AssertTrue(_HS_AppListWrite(ConfigLeaf.DISABLED_APPS, [" A.exe "])))
		AssertContains(Seen.log, "updated (1 applications).")
		Stored := TOML_ParseFreshFile(Fixture.path)["hotstrings"][ConfigLeaf.DISABLED_APPS]
		AssertEqual("a.exe", Stored[1], "without a port the list is stored in the configuration")
		AssertEqual("a.exe", HotstringListedApps(ConfigLeaf.DISABLED_APPS)[1], "and is live at once")
		AssertEqual(Before + 1, _TrayRootRequestedGeneration, "the tray is rebuilt so the count follows")
		AssertTrue(_HS_AppListWrite(ConfigLeaf.DISABLED_APPS, [], (*) => true))
		AssertEqual(Before + 1, _TrayRootRequestedGeneration, "an injected writer owns the redraw")
	} finally {
		_TrayRootActive := SavedActive
		_TrayRootRequestedGeneration := SavedGeneration
	}
}
Test("tray app lists: a picker save stores the list and redraws the tray",
	(*) => _HSCS_WithLiveConfig("", Map("Hotstrings", true), _TMTG_DefaultWrite))

; The default action of a row opens the shared picker for its own list.
_TMTG_Picker() {
	global _AppPickerActiveReceipts, Features
	Saved := Features
	try {
		Features := Map("hotstrings", Map())
		for Spec in [[_HS_DisabledAppRows, ConfigLeaf.DISABLED_APPS, "menu.hotstrings.disabled_apps"],
				[_HS_PersonalOnlyAppRows, ConfigLeaf.PERSONAL_ONLY_APPS, "menu.hotstrings.personal_only_apps"]] {
			Owner := "hotstrings:" . Spec[2]
			Spec[1].Call([])[1]["action"].Call()
			Assert(_AppPickerActiveReceipts.Has(Owner), Owner . " owns an open picker")
			Window := WinExist(WindowTitle(t(Spec[3])) . " ahk_pid " . DllCall("GetCurrentProcessId", "UInt"))
			Assert(Window, "the picker is titled after its row")
			AppPicker_RetireReceipt(_AppPickerActiveReceipts[Owner])
			GuiFromHwnd(Window).Destroy()
		}
	} finally Features := Saved
}
Test("tray app lists: each row opens the picker of its own list", _TMTG_Picker)
