; tests/fixtures/settings/feature_state_answers_smoke.ahk

; ==============================================================================
; MODULE: Feature-State Answer Harness
; DESCRIPTION:
; Runs the real boot tables and readers in their own process: what each table
; holds before anything is read, what a stored, an absent and an outdated
; setting become, and what is reported. Every failed expectation is written to
; the report file named by the first argument.
; ==============================================================================

#Requires AutoHotkey v2.0+
#SingleInstance Off
#NoTrayIcon
SetWorkingDir(A_ScriptDir)
#Warn All, StdOut
#Warn VarUnset, Off

; A table that cannot be built must fail the headless harness instead of opening
; a modal dialog: a hidden process has no standard output, so the report says it.
_FeatureStateSmokeFatal(Err, Mode) {
	try FileAppend("feature-state answers failed: " . Err.Message . "`n" . Err.Stack . "`n", A_Args[1], "UTF-8-RAW")
	ExitApp(1)
	return 1
}
OnError(_FeatureStateSmokeFatal)

; The feature-state module derives its paths from these at include time.
global _FSA_FOLDER := A_Temp . "\ergopti_feature_state_answers\", _FSA_DRIVER_FOLDER := "driver\"
global _ConfigDir := _FSA_FOLDER
global _AhkSubDir := _FSA_DRIVER_FOLDER
global _DriverDir := A_ScriptDir . "\..\..\.."
global _SharedDir := A_ScriptDir . "\..\..\..\..\_shared"
global HSE_RepeatEnabled := true

; This is the production boot dependency order: canonical config helpers,
; feature state, then the later-declared category-key normalizer.
#Include ..\..\..\_generated\app_dirs.ahk
#Include ..\..\..\core\fs\engine\app_folders.ahk
#Include ..\..\..\settings\engine\migration\legacy_folder_migration.ahk
#Include ..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\core\logger\engine\wall_clock.ahk
#Include ..\..\..\core\logger\engine\logger.ahk
#Include ..\..\..\metrics\engine\perf\hotpath_profiler.ahk
#Include ..\..\..\diagnostics\engine\reports\redact.ahk
#Include ..\..\..\core\crypto\crypto.ahk
#Include ..\..\..\core\fs\adapters\file_system.ahk
#Include ..\..\..\platform\input\key_state.ahk
#Include ..\..\..\core\text\engine\toml\helpers.ahk
#Include ..\..\..\menu\engine\manifest_reader.ahk
; The getter consumes the actual configuration-owner binding policy.
#Include ..\..\..\core\text\engine\toml\config_loader.ahk
; A second argument includes the tables as the syntax check does, before the boot
; owns a folder; the folder is there again for the owners that follow.
if A_Args.Length > 1
	_ConfigDir := unset, _AhkSubDir := unset
#Include ..\..\..\settings\engine\preferences\feature_state.ahk
_ConfigDir := _FSA_FOLDER, _AhkSubDir := _FSA_DRIVER_FOLDER
#Include ..\..\..\settings\engine\io.ahk
#Include ..\..\..\settings\engine\scope\scope.ahk
; Real journal dependencies; no test-only native issuer or READY metadata.
#Include ..\..\..\settings\engine\migration\transition.ahk
#Include ..\..\..\settings\engine\migration\transition_runtime.ahk
#Include ..\..\..\settings\engine\migration\migrate.ahk
#Include ..\..\..\onboarding\engine\first_boot.ahk
#Include ..\..\..\gestures\engine\config.ahk
#Include ..\..\..\shortcuts\engine\workflows\step_value.ahk
; LoggerInit admits the real shared privacy policy through this native codec.
#Include ..\..\..\core\text\engine\json.ahk
; Canonical classification also consults the real language/category ownership
; registry, even when the authored file contains only script preferences.
#Include ..\..\..\core\text\engine\toml\loader.ahk
#Include ..\..\..\core\lifecycle\engine\master_gates.ahk
#Include ..\..\..\hotstrings\engine\catalogue\cache.ahk

; What the reader tells the engine, recorded: its owner is not part of the
; boot's first stage.
global _FSA_Published := []
HSE_AdvanceRuntimeDecisionGeneration() {
	global _FSA_Published
	_FSA_Published.Push("generation")
}





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

global _FSA_Failures := ""

_FSA_Equal(Expected, Actual, Label) {
	global _FSA_Failures
	Same := !IsObject(Actual) && Type(Expected) == Type(Actual) && Expected == Actual
	if !Same
		_FSA_Failures .= Label . ": expected <" . Expected . ">, got <"
			. (IsObject(Actual) ? Type(Actual) : Actual) . ">`n"
}

_FSA_True(Condition, Label) => _FSA_Equal(1, Condition ? 1 : 0, Label)

_FSA_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

; Every warning of Body, as the log words it.
_FSA_Warnings(Body) {
	Lines := []
	LoggerWarn.DefineProp("Call",
		{ Call: (Self, Tag, Message, Args*) => Lines.Push(Tag . "|" . Format(Message, Args*)) })
	try Body.Call()
	finally LoggerWarn.DeleteProp("Call")
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}





; =========================
; =========================
; ======= 2/ Tables =======
; =========================
; =========================

_FSA_Paths() {
	Folder := A_Args.Length > 1 ? "" : _FSA_FOLDER
	Driver := A_Args.Length > 1 ? "" : _FSA_DRIVER_FOLDER
	for Name, Path in Map("PersonalAhkPath", Folder . Driver . "personal_shortcuts.ahk",
			"PersonalTomlPath", Folder . "hotstrings\personal_hotstrings.toml",
			"PersonalHotstringsDir", Folder . "hotstrings\",
			"PersonalInfoTomlPath", Folder . "personal_info.toml")
		_FSA_Equal(Path, ScriptInformation.Get(Name, "none"), Name)
	_FSA_Equal(7, ScriptInformation.Count, "script information")
	for Name, Default in Map("MagicKey", "hotstrings.trigger_char", "MagicKeyDefault", "hotstrings.trigger_char",
			"AltGrIsKanaRemap", "script.alt_gr_is_kana_remap")
		_FSA_Equal(ManifestDefaultFor(Default), ScriptInformation.Get(Name, "none"), Name)
}

_FSA_ScriptSlots() {
	Slots := ["script_altgr_enter", "script_altgr_backspace", "script_altgr_delete", "script_altgr_escape"]
	Keys := ["{Enter}", "{BackSpace}", "{Delete}", "{Escape}"]
	_FSA_Equal(4, SCRIPT_SHORTCUT_SLOTS.Length, "script slots")
	for Index, Slot in Slots {
		Default := ManifestDefaultFor("shortcuts.script_control." . Slot)
		_FSA_Equal(Slot, SCRIPT_SHORTCUT_SLOTS[Index], "slot " . Index)
		_FSA_Equal(Keys[Index], SCRIPT_SHORTCUT_FALLBACKS.Get(Slot, "none"), "the key " . Slot . " lets through")
		_FSA_Equal(Default, SCRIPT_SHORTCUT_DEFAULTS.Get(Slot, "missing"), "default of " . Slot)
		_FSA_Equal(Default, ScriptShortcutAssignments.Get(Slot, "missing"), "first action of " . Slot)
	}
	for Table in [SCRIPT_SHORTCUT_LABELS, SCRIPT_SHORTCUT_FALLBACKS, SCRIPT_SHORTCUT_SCAN_CODES,
			ScriptShortcutAssignments]
		_FSA_Equal(4, Table.Count, "slots of table " . A_Index)
	_FSA_Equal(ManifestDefaultFor("shortcuts.script_control.chords_enabled"), ScriptShortcutChordsOn, "chord switch")
	_FSA_True(_ScriptShortcutBindingPublication.Source == SCRIPT_SHORTCUT_SLOTS, "published slots")
	_FSA_True(_TapKeyBindingPublication.Source == TAP_KEY_ORDER, "published tap keys")
}

_FSA_KeyboardSlots() {
	Count := 0
	for Entry in ManifestFeaturesForSection("shortcuts.keyboard") {
		Count += 1
		_FSA_Equal(Entry["default"], KEYBOARD_SHORTCUT_DEFAULTS.Get(Entry["id"], "missing"), Entry["path"])
	}
	_FSA_True(Count > 0, "the manifest declares keyboard slots")
	_FSA_Equal(Count, KEYBOARD_SHORTCUT_DEFAULTS.Count, "keyboard slots")
	_FSA_Equal(0, KeyboardShortcutAssignments.Count, "no keyboard shortcut before the configuration is read")
	_FSA_Equal(0, _FeatureStateDefaultsForSection("nowhere").Count, "an unknown section has no default")
}

_FSA_Gates() {
	Keys := Map("Layout", "layout", "Shortcuts", "shortcuts", "Hotstrings", "hotstrings",
		"TapHolds", "tap_holds", "KeyCombinations", "key_combinations", "Autocorrection", "autocorrection",
		"DistancesReduction", "distances_reduction", "SFBsReduction", "sfbs_reduction", "Rolls", "rolls",
		"MagicKey", "magic_key")
	for Name, Key in Keys
		_FSA_Equal(ManifestDefaultFor("category_enabled." . Key), CategoryEnabled.Get(Name, "missing"), "gate " . Name)
	_FSA_Equal(Keys.Count, CategoryEnabled.Count, "gates")
	_FSA_Equal(2, CATEGORY_FOLLOWS_HOTSTRINGS_MASTER.Count, "gates without a switch of their own")
}





; ================================
; ================================
; ======= 3/ Script values =======
; ================================
; ================================

; The switches under [hotstrings], and the engine state each one sets.
_FSA_Switches() => Map("repeat_key_enabled", () => HSE_RepeatEnabled,
	"click_resets_word", () => HSE_ClickResetsWord, "arrow_resets_word", () => HSE_ArrowResetsWord,
	"shortcut_resets_word", () => HSE_ShortcutResetsWord, "tap_hold_resets_word", () => HSE_TapHoldResetsWord,
	"backspace_restore_enabled", () => HSE_BackspaceRestoreEnabled,
	"magic_key_space_enabled", () => HSE_MagicKeySpaceEnabled, "typed_sums_enabled", () => HSE_TypedSumsEnabled)

_FSA_Numbers() => Map("idle_reset_seconds", [() => HSE_IdleResetSeconds, 7],
	"cascade_max_arrows", [() => HSE_CascadeMaxArrows, 9], "reminder_mode", [() => HSE_ReminderMode, "strict"],
	"backspace_restore_window_ms", [() => HSE_BackspaceRestoreWindowMs, 750])

; Reads Cache and expects each setting of [hotstrings] to be Wanted(Key).
_FSA_Settings(Label, Cache, Wanted) {
	_FSA_Equal("", _FSA_Warnings(ReadScriptConfig.Bind(Cache)), Label . "settings warn of nothing")
	for Key, Read in _FSA_Switches()
		_FSA_Equal(Wanted(Key), Read(), Label . Key)
	for Key, Case_ in _FSA_Numbers()
		_FSA_Equal(Wanted(Key), Case_[1].Call(), Label . Key)
	_FSA_Equal(HSE_PreviewSwitchKeys().Length, HSE_PreviewSwitches.Count, Label . "preview switches")
	for Key in HSE_PreviewSwitchKeys()
		_FSA_Equal(Wanted(Key), HSE_PreviewSwitches.Get(Key, "missing"), Label . Key)
}

; A stored setting is the one that runs; one that is deleted runs its default.
_FSA_StoredThenAbsent() {
	global HSE_PreviewSwitches
	Stored := Map()
	for Key in _FSA_Switches()
		Stored[Key] := ManifestDefaultFor("hotstrings." . Key) ? 0 : 1
	for Key in HSE_PreviewSwitchKeys()
		Stored[Key] := ManifestDefaultFor("hotstrings." . Key) ? 0 : 1
	for Key, Case_ in _FSA_Numbers()
		Stored[Key] := Case_[2]
	_FSA_Settings("stored ", Map("hotstrings", Stored), (Key) => Stored[Key])
	; A switch of an earlier reading does not outlive the next one.
	HSE_PreviewSwitches["retired_switch"] := 1
	_FSA_Settings("absent ", Map(), (Key) => ManifestDefaultFor("hotstrings." . Key))
	for Key in _FSA_Switches()
		_FSA_Equal("ValueError: hotstrings." . Key . " must be a TOML boolean",
			_FSA_Message(ReadScriptConfig.Bind(Map("hotstrings", Map(Key, "yes")))), "text for " . Key)
}

_FSA_MagicKey() {
	global ScriptInformation
	MagicKeyLayoutDefaultFor.DefineProp("Call", { Call: (Self, Emulated, Layout) => Emulated . "/" . Layout })
	KS_ResolveKeyboardLayout.DefineProp("Call", { Call: (Self) => 77 })
	try {
		ReadScriptConfig(Map())
		_FSA_Equal("0/77", ScriptInformation["MagicKeyDefault"], "the default follows the layout that types")
		_FSA_Equal("0/77", ScriptInformation["MagicKey"], "an absent magic key is the default")
		ReadScriptConfig(Map("layout", Map("ergopti_base", 1), "hotstrings", Map("trigger_char", "@")))
		_FSA_Equal("1/77", ScriptInformation["MagicKeyDefault"], "the default under an emulated layout")
		_FSA_Equal("@", ScriptInformation["MagicKey"], "the stored magic key")
	} finally {
		MagicKeyLayoutDefaultFor.DeleteProp("Call")
		KS_ResolveKeyboardLayout.DeleteProp("Call")
	}
	_FSA_Equal("ValueError: hotstrings.trigger_char must contain exactly one Unicode code point",
		_FSA_Message(ReadScriptConfig.Bind(Map("hotstrings", Map("trigger_char", "ab")))), "two characters")
}

_FSA_Kana() {
	global ScriptInformation
	for Case_ in [[1, 1], [0, 0], ["AUTO", "auto"]] {
		ReadScriptConfig(Map("script", Map("alt_gr_is_kana_remap", Case_[1])))
		_FSA_Equal(Case_[2], ScriptInformation["AltGrIsKanaRemap"], "stored AltGr " . A_Index)
	}
	ScriptInformation["AltGrIsKanaRemap"] := "kept"
	ReadScriptConfig(Map())
	_FSA_Equal("kept", ScriptInformation["AltGrIsKanaRemap"], "an absent AltGr choice changes nothing")
	_FSA_Equal("ValueError: script.alt_gr_is_kana_remap must be 'auto' or a TOML boolean",
		_FSA_Message(_FeatureStateValidateKanaOverride.Bind("never")), "another word")
	_FSA_Equal("ValueError: script.alt_gr_is_kana_remap must be a TOML boolean",
		_FSA_Message(_FeatureStateValidateKanaOverride.Bind(3)), "another number")
}

_FSA_Publications() {
	global _FSA_Published
	_FSA_Published := []
	LanguageConflicts_SectionOfCache.DefineProp("Call",
		{ Call: (Self, Cache) => IniCacheGet(Cache, "hotstrings", "typed_languages") })
	LanguageConflicts_Publish.DefineProp("Call",
		{ Call: (Self, Section) => _FSA_Published.Push("languages " . Section) })
	try ReadScriptConfig(Map("hotstrings", Map("typed_languages", "fr")))
	finally {
		LanguageConflicts_SectionOfCache.DeleteProp("Call")
		LanguageConflicts_Publish.DeleteProp("Call")
	}
	_FSA_Equal(2, _FSA_Published.Length, "publications")
	_FSA_Equal("languages fr", _FSA_Published[1], "the languages come first")
	_FSA_Equal("generation", _FSA_Published[2], "then the engine reads its settings again")
}





; ====================================
; ====================================
; ======= 4/ Outdated settings =======
; ====================================
; ====================================

; A refused number or word is named once with what runs instead of it.
_FSA_RefusedValues() {
	for Case_ in [[_FeatureStateIdleResetSeconds, "hotstrings.idle_reset_seconds", " s"],
			[_FeatureStateBackspaceRestoreWindowMs, "hotstrings.backspace_restore_window_ms", " ms"]] {
		Entry := ValueCheckEntryFor(Case_[2]), Default := ManifestDefaultFor(Case_[2])
		for Raw in [-1, "soon", Map()] {
			Checked := ValueCheckValue(Entry, Raw)
			Expected := "Config|" . Case_[2] . " '" . (IsObject(Raw) ? "Map" : Raw) . "' is refused ("
				. Checked["reason"] . ", " . Entry["min"] . " to " . Entry["max"] . Case_[3] . ") — using "
				. Default . Case_[3] . ".`n"
			_FSA_Equal(Expected, _FSA_Warnings(Case_[1].Bind(Raw)), Case_[2])
			_FSA_Equal(Default, Case_[1].Call(Raw), Case_[2] . " refused")
		}
	}
	Default := ManifestDefaultFor("hotstrings.cascade_max_arrows")
	for Raw in [0, "4", []]
		_FSA_Equal("Config|hotstrings.cascade_max_arrows '" . (IsObject(Raw) ? "Array" : Raw)
			. "' is not a whole number from 1 to 10 — using " . Default . ".`n",
			_FSA_Warnings(_FeatureStateCascadeMaxArrows.Bind(Raw)), "cascade " . A_Index)
	Default := ManifestDefaultFor("hotstrings.reminder_mode")
	for Raw in ["loud", 1, Map()]
		_FSA_Equal("Config|hotstrings.reminder_mode '" . (IsObject(Raw) ? "Map" : Raw)
			. "' is not off, reminder or strict — using " . Default . ".`n",
			_FSA_Warnings(_FeatureStateReminderMode.Bind(Raw)), "reminder " . A_Index)
	_FSA_Equal("Error: Missing required feature manifest default: no.such.path",
		_FSA_Message(_FeatureStateRequireManifestDefault.Bind("no.such.path")), "a missing default")
}

; Reads a real configuration through the genuine boot, then calls Check(Cache).
_FSA_Booted(Source, Check) {
	global ConfigurationFile
	Folder := A_Temp . "\ergopti_feature_state_answers_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	Path := Folder . "\config.toml"
	DirCreate(Folder)
	try {
		Text := "_meta.schema_version = " . ConfigMigrateCurrentVersion() . "`n" . Source
		FSWriteCreateDurable(Path, Text)
		ConfigurationFile := Path
		_FSA_Equal("current", ConfigMigrateBoot(Path)["status"], "the boot admits the source")
		Check.Call(ParseConfigTomlFile(Path))
		_FSA_True(FSUtf8ExactMatches(Path, Text), "the file of the user is not rewritten")
	} finally {
		_TOML_InvalidateParseCache(Path)
		ConfigurationFile := ""
		DirDelete(Folder, true)
	}
}

_FSA_OutdatedSections(Cache) {
	Sections := Map("hotstrings", true, "script", true, "layout", true)
	Admitted := _FeatureStateAdmitBootCache(Cache, Sections)
	_FSA_True(Admitted != Cache, "outdated values are replaced in a copy")
	Hotstrings := Admitted["hotstrings"]
	for Key in ["idle_reset_seconds", "reminder_mode", "click_resets_word"]
		_FSA_Equal(ManifestDefaultFor("hotstrings." . Key), Hotstrings[Key], "outdated " . Key)
	_FSA_Equal(4, Hotstrings["cascade_max_arrows"], "a valid neighbor is kept")
	_FSA_Equal(5, Hotstrings["not_a_setting"], "an unknown setting is not judged")
	_FSA_Equal("loud", Cache["hotstrings"]["reminder_mode"], "the source image is not changed")
	_FSA_True(Admitted["layout"] == Cache["layout"], "a section without outdated value is shared")
	_FSA_True(Admitted["metrics"] == Cache["metrics"], "a section nobody asked for is left alone")
	_FSA_True(_FeatureStateAdmitBootCache(Cache, Map("layout", true)) == Cache, "nothing outdated, no copy")
	ReadScriptConfig(Cache)
	_FSA_Equal(ManifestDefaultFor("hotstrings.reminder_mode"), HSE_ReminderMode, "the reader takes the copy")
	_FSA_Equal(4, HSE_CascadeMaxArrows, "and its valid values")
	_FSA_Equal(ManifestDefaultFor("script.alt_gr_is_kana_remap"), ScriptInformation["AltGrIsKanaRemap"],
		"an outdated AltGr choice is the default")
}

_FSA_OutdatedGates(Cache) {
	global CategoryEnabled
	Default := ManifestDefaultFor("category_enabled.layout")
	CategoryEnabled["Layout"] := !Default
	CategoryEnabled["Rolls"] := "kept"
	ReadCategoryEnabled(Cache)
	_FSA_Equal(Default, CategoryEnabled["Layout"], "an outdated gate is its default")
	_FSA_Equal(1, CategoryEnabled["Hotstrings"], "a stored gate is the user's")
	_FSA_Equal("kept", CategoryEnabled["Rolls"], "an absent gate is not reset")
	_FSA_Equal("ValueError: category_enabled.layout must be a TOML boolean",
		_FSA_Message(ReadCategoryEnabled.Bind(Map("category_enabled", Map("layout", 2)))), "a wrong gate")
}

_FSA_BootSources() {
	_FSA_Booted('[hotstrings]`nidle_reset_seconds = false`nreminder_mode = "loud"`nclick_resets_word = "no"`n'
		. 'cascade_max_arrows = 4`nnot_a_setting = 5`n[script]`nalt_gr_is_kana_remap = "never"`n'
		. '[layout]`nergopti_base = true`n[metrics]`nenabled = "yes"`n', _FSA_OutdatedSections)
	_FSA_Booted("[category_enabled]`nlayout = +1`nhotstrings = true`n", _FSA_OutdatedGates)
}

try {
	for Check in [_FSA_Paths, _FSA_ScriptSlots, _FSA_KeyboardSlots, _FSA_Gates]
		Check.Call()
	if A_Args.Length == 1 {
		for Check in [_FSA_StoredThenAbsent, _FSA_MagicKey, _FSA_Kana, _FSA_Publications,
			_FSA_RefusedValues, _FSA_BootSources]
			Check.Call()
	}
	FileAppend(_FSA_Failures == "" ? "ok" : _FSA_Failures, A_Args[1], "UTF-8-RAW")
} catch as Err {
	FileAppend(_FSA_Failures . "threw: " . Err.Message . "`n" . Err.Stack, A_Args[1], "UTF-8-RAW")
	ExitApp(1)
}
ExitApp(0)
