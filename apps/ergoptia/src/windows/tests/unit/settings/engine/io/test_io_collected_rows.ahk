; tests/unit/settings/engine/io/test_io_collected_rows.ahk

; ==============================================================================
; MODULE: Every setting a full save carries
; DESCRIPTION:
; One changed value per owner reaches the rows a full save writes: shortcuts,
; gestures, metrics, the AI menu, the category gates and the update channel.
; Then which rows stay on disk, and why a driver may write nothing at all.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; The collected rows by « section|key ». Without Tree no feature is walked, and
; without Menu the AI menu counts as not loaded.
_TICR_Rows(Tree := false, Menu := unset) {
	global _LLM_Menu_Loaded
	Loaded := _LLM_Menu_Loaded, Rows := Map()
	_LLM_Menu_Loaded := false
	try Updates := IsSet(Menu) ? _ConfigCollectFullSaveUpdates(Tree, Menu) : _ConfigCollectFullSaveUpdates(Tree)
	finally _LLM_Menu_Loaded := Loaded
	for Row in Updates
		Rows[Row.Section . "|" . Row.Key] := Row
	return Rows
}

_TICR_AssertValue(Rows, Name, Expected) {
	AssertTrue(Rows.Has(Name), Name . " is collected")
	AssertTrue(Rows[Name].HasOwnProp("Value"), Name . " differs from its default")
	AssertEqual(Expected, Rows[Name].Value, Name)
}





; =============================
; =============================
; ======= 2/ Owned rows =======
; =============================
; =============================

; Every metrics switch, turned away from its default one after the other.
_TICR_MetricsSwitches() {
	Owners := [[MetricsShortcuts, "enabled", "enabled"],
		[MetricsFilters, "private_browsing", ConfigLeaf.PRIVATE_FILTER_ENABLED],
		[MetricsFilters, "secure_field", ConfigLeaf.SECURE_FILTER_ENABLED],
		[MetricsFilters, "system_auth", ConfigLeaf.SYSTEM_AUTH_FILTER_ENABLED],
		[WPMWidget, "visible", WPMWidgetConst.CFG_VISIBLE], [WPMWidget, "use_colors", WPMWidgetConst.CFG_COLORS],
		[WPMWidget, "show_graph", WPMWidgetConst.CFG_GRAPH],
		[WPMTrayReadout, "use_colors", ConfigLeaf.WPM_MENUBAR_COLORS]]
	for Row in Owners {
		Saved := Row[1].%Row[2]%, Wanted := !ManifestDefaultFor("metrics." . Row[3])
		Row[1].%Row[2]% := Wanted
		try _TICR_AssertValue(_TICR_Rows(), "metrics|" . Row[3], Wanted)
		finally Row[1].%Row[2]% := Saved
	}
	Apps := MetricsFilters.disabled_apps
	MetricsFilters.disabled_apps := Map("notes.exe", true)
	try {
		Row := _TICR_Rows()["metrics|" . ConfigLeaf.DISABLED_APPS]
		AssertEqual(1, Row.Value.Length)
		AssertEqual("notes.exe", Row.Value[1])
	} finally MetricsFilters.disabled_apps := Apps
}
Test("io collected rows: every metrics choice is saved", _TICR_MetricsSwitches)

_TICR_Slots() {
	global ScriptShortcutAssignments, KeyboardShortcutAssignments, GestureAssignments
	global _IniCache, KEYBOARD_SHORTCUT_DEFAULTS
	Cache := IsSet(_IniCache) ? _IniCache : unset
	Defaults := IsSet(KEYBOARD_SHORTCUT_DEFAULTS) ? KEYBOARD_SHORTCUT_DEFAULTS : unset
	Script := IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset
	Keyboard := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	Gestures := IsSet(GestureAssignments) ? GestureAssignments : unset
	try {
		ScriptShortcutAssignments := Map("script_altgr_escape", "tab_next")
		KeyboardShortcutAssignments := Map("primary_shift_v", "tab_next")
		GestureAssignments := Map("swipe_3_up", "tab_next")
		_IniCache := Map(), KEYBOARD_SHORTCUT_DEFAULTS := Map()
		Rows := _TICR_Rows()
		_TICR_AssertValue(Rows, ConfigKey.SHORTCUTS_SCRIPT_CONTROL . "|script_altgr_escape", "tab_next")
		_TICR_AssertValue(Rows, ConfigKey.SHORTCUTS_KEYBOARD . "|primary_shift_v", "tab_next")
		_TICR_AssertValue(Rows, "gestures|swipe_3_up", "tab_next")
		GestureAssignments := unset
		AssertFalse(_TICR_Rows().Has("gestures|swipe_3_up"), "gestures that never loaded are not written")
	} finally {
		ScriptShortcutAssignments := IsSet(Script) ? Script : unset
		KeyboardShortcutAssignments := IsSet(Keyboard) ? Keyboard : unset
		GestureAssignments := IsSet(Gestures) ? Gestures : unset
		_IniCache := IsSet(Cache) ? Cache : unset
		KEYBOARD_SHORTCUT_DEFAULTS := IsSet(Defaults) ? Defaults : unset
	}
}
Test("io collected rows: every assigned slot is saved", _TICR_Slots)

_TICR_DriverRows() {
	global LOGGER_MIN_LEVEL, UPDATER_CHANNEL, CategoryEnabled, _IniCache, ScriptInformation
	Level := LOGGER_MIN_LEVEL, Channel := UPDATER_CHANNEL, Gates := CategoryEnabled
	Cache := IsSet(_IniCache) ? _IniCache : unset, Information := ScriptInformation
	LayoutGate := !ManifestDefaultFor("category_enabled.layout")
	try {
		LOGGER_MIN_LEVEL := ManifestDefaultFor("script.log_level") == "ERROR" ? "DEBUG" : "ERROR"
		UPDATER_CHANNEL := "io-channel"
		CategoryEnabled := Map("Layout", LayoutGate)
		_IniCache := Map("hotstrings", Map(ConfigLeaf.TRIGGER_CHAR, "ù"))
		ScriptInformation := Information.Clone()
		ScriptInformation["MagicKey"] := ScriptInformation["MagicKeyDefault"] := "ù"
		Rows := _TICR_Rows()
		_TICR_AssertValue(Rows, "script|" . ConfigLeaf.LOG_LEVEL, LOGGER_MIN_LEVEL)
		_TICR_AssertValue(Rows, UPDATER_INI_SECTION . "|" . UPDATER_INI_KEY, "io-channel")
		_TICR_AssertValue(Rows, "category_enabled|layout", LayoutGate)
		_TICR_AssertValue(Rows, "hotstrings|" . ConfigLeaf.TRIGGER_CHAR, "ù")
		CategoryEnabled := unset
		AssertFalse(_TICR_Rows().Has("category_enabled|layout"), "gates that never loaded are not written")
	} finally {
		LOGGER_MIN_LEVEL := Level, UPDATER_CHANNEL := Channel, CategoryEnabled := Gates
		_IniCache := IsSet(Cache) ? Cache : unset, ScriptInformation := Information
	}
}
Test("io collected rows: a chosen level, channel, gate and magic key are saved", _TICR_DriverRows)





; ================================
; ================================
; ======= 3/ Features tree =======
; ================================
; ================================

; The category gates have one owner: a copy inside the features is not saved.
_TICR_GateOwner() {
	global CategoryEnabled
	Gates := CategoryEnabled, State := MasterGateState(), Started := State["initialized"]
	State["initialized"] := false, CategoryEnabled := Map()
	Tree := ManifestBuildFeaturesMap()
	Tree[ConfigLeaf.CATEGORY_ENABLED] := Map("layout", !ManifestDefaultFor("category_enabled.layout"))
	try Rows := _TICR_Rows(Tree)
	finally CategoryEnabled := Gates, State["initialized"] := Started
	AssertFalse(Rows.Has("category_enabled|layout"))
	AssertEqual(ConfigMigrateCurrentVersion(), Rows["_meta|schema_version"].Value)
}
Test("io collected rows: a gate copied among the features is not saved", _TICR_GateOwner)

_TICR_MenuTree() {
	global _LLM_Menu
	Menu := _HSDeepCloneMap(_LLM_Menu), Wanted := !ManifestDefaultFor("llm.enabled")
	Menu["enabled"] := Wanted, Menu["onboarding_seen"] := false
	Menu["app_profile_overrides"] := Map(), Menu["user_profiles"] := []
	Tree := ManifestBuildFeaturesMap()
	_TICR_AssertValue(_TICR_Rows(Tree, Menu), "llm|enabled", Wanted)
	AssertEqual(!Wanted, Tree["llm"]["enabled"], "the caller's features are not touched")
	_TICA_Watch(_LLM_Menu_SyncToFeatures, (*) => { answer: 0 }, () => _RCA_Refuses(() => _TICR_Rows(Tree, Menu),
		"LLM menu state could not be reconciled into the full-save candidate"))
}
Test("io collected rows: the AI menu decides over the features it opened with", _TICR_MenuTree)





; =================================
; =================================
; ======= 4/ Rows that stay =======
; =================================
; =================================

_TICR_Sparse() {
	Default := ManifestDefaultFor("category_enabled.rolls")
	Row := _ConfigSparseUpdates([{ Section: "category_enabled", Key: "rolls", Value: Default }])[1]
	AssertEqual(1, Row.HasOwnProp("Delete") && Row.Delete, "a declared setting with another owner is still sparse")
	_RCA_Refuses(() => _ConfigSparseUpdates([{ Section: "no_such_section", Key: "no_such_key", Value: 1 }]),
		"Unknown configuration path")
}
Test("io collected rows: a setting nobody declared is refused, a declared one is sparse", _TICR_Sparse)

_TICR_NothingOutdated() {
	global _ConfigBootOutdatedEntries
	Saved := _ConfigBootOutdatedEntries, Rows := []
	try {
		_ConfigBootOutdatedEntries := Map()
		AssertTrue(_ConfigKeepOutdatedEntries(Rows) == Rows, "without an outdated entry the batch is left alone")
		_ConfigBootOutdatedEntries := unset
		AssertTrue(_ConfigKeepOutdatedEntries(Rows) == Rows)
	} finally _ConfigBootOutdatedEntries := Saved
}
Test("io collected rows: a boot without outdated entries filters nothing", _TICR_NothingOutdated)

_TICR_ExplicitChoiceIsTold() {
	global _LOGGER_DEBUG_ENABLED
	Saved := _LOGGER_DEBUG_ENABLED
	_LOGGER_DEBUG_ENABLED := true
	try Log := _TIFW_Logged(() => AssertEqual(0, _ConfigUpdateIsNeutral(
		{ Section: "no_such_section", Key: "no_such_key", Value: 1 })))
	finally _LOGGER_DEBUG_ENABLED := Saved
	AssertContains(Log, "[no_such_section].no_such_key has no manifest default (")
	AssertContains(Log, "); its update is kept.")
}
Test("io collected rows: a value without a default is kept, and the log says why", _TICR_ExplicitChoiceIsTold)





; ======================================
; ======================================
; ======= 5/ A driver that waits =======
; ======================================
; ======================================

_TICR_AssertUnsaved(Words) {
	Log := _TIFW_Logged(() => AssertEqual(0, ConfigFullStateCanPersist(), Words))
	AssertContains(Log, "Refusing full-state persistence" . Words)
}

_TICR_FullStateReasons(World) {
	global ConfigurationFile, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
	AssertEqual(1, ConfigFullStateCanPersist())
	_ConfigBootReadFailed := true
	_TICR_AssertUnsaved(": config.toml could not be read at boot. Restart the driver once the file is readable.")
	_ConfigBootReadFailed := false, _ConfigBootRejectedOverrides := 3
	_TICR_AssertUnsaved(": boot rejected 3 override(s). Correct the configuration and restart "
		. "before saving the loaded tree.")
	_ConfigBootRejectedOverrides := 0
	ConfigurationFile := World.path . ".unknown"
	_TICR_AssertUnsaved(" before a genuine current source/schema handoff.")
	; The refusal may arrive just after the schema owner answered.
	_TICA_Watch(ConfigSchemaCanPrepareWrite, (*) => (TOML_RefuseWrites(ConfigurationFile, "the test"), { answer: 1 }),
		() => _TICR_AssertUnsaved(": config.toml is read-only for this session (the test)."))
	ConfigurationFile := unset
	AssertEqual(1, ConfigFullStateCanPersist(), "without a file there is nothing to protect yet")
}
Test("io collected rows: each reason to write nothing is told", _TISD_With.Bind(_TICR_FullStateReasons))
