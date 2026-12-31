; tests/support/feature_state_values_smoke.ahk

; ==============================================================================
; MODULE: Feature-State Value Harness
; DESCRIPTION:
; Runs the real configuration readers in their own process, because the test
; runner stubs the category gate and never loads them. Every failed expectation
; is written to the report file named by the first argument.
; ==============================================================================

#Requires AutoHotkey v2.0+
#SingleInstance Off
#NoTrayIcon
SetWorkingDir(A_ScriptDir)
#Warn All, StdOut
#Warn VarUnset, Off

; Initialization failures must fail the headless harness instead of opening a
; modal dialog before the fixture's own exception boundary is reached.
_FeatureStateSmokeFatal(Err, Mode) {
	FileAppend("feature-state values failed: " . Err.Message . "`n" . Err.Stack . "`n", "*")
	ExitApp(1)
	return 1
}
OnError(_FeatureStateSmokeFatal)

; The feature-state module derives these paths at include time in production.
global _ConfigDir := A_Temp . "\ergopti_feature_state_values\"
global _AhkSubDir := ""
global _DriverDir := A_ScriptDir . "\..\.."
global _SharedDir := A_ScriptDir . "\..\..\..\common"
global HSE_RepeatEnabled := true

; This is the production boot dependency order: canonical config helpers,
; feature state, then the later-declared category-key normalizer.
#Include ..\..\_generated\app_dirs.ahk
#Include ..\..\core\fs\engine\app_folders.ahk
#Include ..\..\settings\engine\migration\legacy_folder_migration.ahk
#Include ..\..\core\logger\engine\tick_count.ahk
#Include ..\..\core\logger\engine\wall_clock.ahk
#Include ..\..\core\logger\engine\logger.ahk
#Include ..\..\metrics\engine\perf\hotpath_profiler.ahk
#Include ..\..\diagnostics\engine\reports\redact.ahk
#Include ..\..\core\crypto\crypto.ahk
#Include ..\..\core\fs\adapters\file_system.ahk
#Include ..\..\platform\input\key_state.ahk
#Include ..\..\core\text\engine\toml\helpers.ahk
#Include ..\..\menu\engine\manifest_reader.ahk
#Include ..\..\menu\engine\manifest.ahk
; The getter consumes the actual configuration-owner binding policy.
#Include ..\..\core\text\engine\toml\config_loader.ahk
#Include ..\..\settings\engine\preferences\feature_state.ahk
#Include ..\..\settings\engine\io.ahk
#Include ..\..\settings\engine\scope\scope.ahk
; Real journal dependencies; no test-only native issuer or READY metadata.
#Include ..\..\settings\engine\migration\transition.ahk
#Include ..\..\settings\engine\migration\transition_runtime.ahk
#Include ..\..\settings\engine\migration\migrate.ahk
#Include ..\..\onboarding\engine\first_boot.ahk
#Include ..\..\gestures\engine\config.ahk
#Include ..\..\shortcuts\engine\workflows\step_value.ahk
; LoggerInit admits the real shared privacy policy through this native codec.
#Include ..\..\core\text\engine\json.ahk
; Canonical classification also consults the real language/category ownership
; registry, even when the authored file contains only script preferences.
#Include ..\..\core\text\engine\toml\loader.ahk
#Include ..\..\core\lifecycle\engine\master_gates.ahk
#Include ..\..\hotstrings\engine\catalogue\cache.ahk





; =========================
; =========================
; ======= 1/ Checks =======
; =========================
; =========================

global _FSV_Failures := ""

_FSV_Equal(Expected, Actual, Label) {
	global _FSV_Failures
	Same := !IsObject(Actual) && Type(Expected) == Type(Actual) && Expected == Actual
	if !Same
		_FSV_Failures .= Label . ": expected <" . Expected . ">, got <"
			. (IsObject(Actual) ? Type(Actual) : Actual) . ">`n"
}

_FSV_Refused(Fn, Label) {
	global _FSV_Failures
	try Fn.Call()
	catch ValueError
		return
	_FSV_Failures .= Label . ": accepted`n"
}

_FSV_Booleans() {
	_FSV_Equal(1, _FeatureStateValidateBoolean(1, "p"), "true")
	_FSV_Equal(0, _FeatureStateValidateBoolean(0, "p"), "false")
	for Index, Bad in [2, -1, "1", "true", 1.0]
		_FSV_Refused(_FeatureStateValidateBoolean.Bind(Bad, "p"), "boolean " . Index)
	_FSV_Equal("auto", _FeatureStateValidateKanaOverride("AUTO"), "kana auto")
	_FSV_Equal(1, _FeatureStateValidateKanaOverride(1), "kana on")
	_FSV_Equal(0, _FeatureStateValidateKanaOverride(0), "kana off")
	for Index, Bad in ["true", "", 2]
		_FSV_Refused(_FeatureStateValidateKanaOverride.Bind(Bad), "kana " . Index)
}

_FSV_TriggerChar() {
	for Good in ["a", Chr(233), Chr(0x1F600), "`n"]
		_FSV_Equal(Good, _FeatureStateValidateTriggerChar(Good), "trigger " . Good)
	for Index, Bad in ["", "ab", 5]
		_FSV_Refused(_FeatureStateValidateTriggerChar.Bind(Bad), "trigger refusal " . Index)
}

_FSV_ReminderAndCascade() {
	Reminder := ManifestDefaultFor(ConfigKey.HOTSTRINGS_REMINDER_MODE)
	for Mode in ["off", "reminder", "strict"]
		_FSV_Equal(Mode, _FeatureStateReminderMode(Mode), "reminder " . Mode)
	for Index, Bad in ["_", "OFF", "loud", 1]
		_FSV_Equal(Reminder, _FeatureStateReminderMode(Bad), "reminder outdated " . Index)
	Sums := ManifestDefaultFor(ConfigKey.HOTSTRINGS_TYPED_SUMS)
	for Mode in ["offer", "write", "off"]
		_FSV_Equal(Mode, _FeatureStateAnswer(Mode, ConfigKey.HOTSTRINGS_TYPED_SUMS, ["offer", "write", "off"]), "sums " . Mode)
	for Index, Bad in ["_", "Offer", "on", 1, Map()]
		_FSV_Equal(Sums, _FeatureStateAnswer(Bad, ConfigKey.HOTSTRINGS_TYPED_SUMS, ["offer", "write", "off"]), "sums outdated " . Index)
	Cascade := ManifestDefaultFor(ConfigKey.HOTSTRINGS_CASCADE_MAX_ARROWS)
	for Count in [1, 2, 10]
		_FSV_Equal(Count, _FeatureStateCascadeMaxArrows(Count), "cascade " . Count)
	for Index, Bad in ["_", 0, 11, -3, "4", 2.0]
		_FSV_Equal(Cascade, _FeatureStateCascadeMaxArrows(Bad), "cascade outdated " . Index)
}

_FSV_Emulation() {
	_FSV_Equal(0, _FeatureStateEmulates(Map()), "no layout section")
	for Index, Layout in [Map("ergopti_base", false), Map("emulated_layout", ""),
		Map("emulated_layout", 1), Map("emulated_layout", "_")]
		_FSV_Equal(0, _FeatureStateEmulates(Map("layout", Layout)), "not emulating " . Index)
	_FSV_Equal(1, _FeatureStateEmulates(Map("layout", Map("ergopti_base", 1))), "base")
	_FSV_Equal(1, _FeatureStateEmulates(Map("layout",
		Map("emulated_layout", "bepo"))), "registry layout")
}

_FSV_IniAndDefaults() {
	global _FSV_Failures
	Cache := Map("s", Map("k", "v"))
	_FSV_Equal("v", _FeatureStateIniGet(Cache, "s", "k"), "stored")
	_FSV_Equal("_", _FeatureStateIniGet(Cache, "s", "other"), "absent key")
	_FSV_Equal("_", _FeatureStateIniGet(Cache, "other", "k"), "absent section")
	if _FeatureStateAdmitBootCache(Cache, Map("s", true)) != Cache
		_FSV_Failures .= "an unpublished cache must be used as it is`n"
	try {
		_FeatureStateRequireManifestDefault("no.such.path")
		_FSV_Failures .= "a missing default was accepted`n"
	} catch Error as Err {
		if !InStr(Err.Message, "no.such.path")
			_FSV_Failures .= "the refusal must name the path: " . Err.Message . "`n"
	}
}

_FSV_GateAnswers() {
	global CategoryEnabled
	CategoryEnabled["Hotstrings"] := false
	CategoryEnabled["Layout"] := true
	_FSV_Equal(0, IsCategoryGated("Personal"), "personal follows the master off")
	_FSV_Equal(0, IsCategoryGated("DynamicHotstrings"), "dynamic follows the master off")
	_FSV_Equal(1, IsCategoryGated("Layout"), "own switch")
	CategoryEnabled["Hotstrings"] := true
	_FSV_Equal(1, IsCategoryGated("Personal"), "personal follows the master on")
	CategoryEnabled.Delete("Rolls")
	_FSV_Equal(ManifestDefaultFor("category_enabled.rolls"), IsCategoryGated("Rolls"),
		"a missing switch reads its default")
}

_FSV_ReadGates() {
	global CategoryEnabled
	CategoryEnabled["Layout"] := false
	CategoryEnabled["Shortcuts"] := false
	CategoryEnabled["TapHolds"] := true
	ReadCategoryEnabled(Map("category_enabled", Map("layout", 1, "tap_holds", 0)))
	_FSV_Equal(1, CategoryEnabled["Layout"], "stored on")
	_FSV_Equal(0, CategoryEnabled["TapHolds"], "stored off")
	_FSV_Equal(0, CategoryEnabled["Shortcuts"], "an absent switch is not reset")
	_FSV_Refused(ReadCategoryEnabled.Bind(Map("category_enabled",
		Map("layout", "yes"))), "a text switch")
}

; Stored engine settings are the ones the boot publishes, and an absent one is
; the manifest default.
_FSV_ScriptConfig() {
	global HSE_CascadeMaxArrows, HSE_ArrowResetsWord, HSE_BackspaceRestoreWindowMs
	ArrowDefault := ManifestDefaultFor("hotstrings.arrow_resets_word")
	WindowDefault := ManifestDefaultFor(ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS)
	Window := WindowDefault + 100
	ReadScriptConfig(Map("hotstrings", Map("cascade_max_arrows", 4,
		"arrow_resets_word", ArrowDefault ? 0 : 1, "backspace_restore_window_ms", Window)))
	_FSV_Equal(4, HSE_CascadeMaxArrows, "stored cascade")
	_FSV_Equal(ArrowDefault ? 0 : 1, HSE_ArrowResetsWord, "stored arrow reset")
	_FSV_Equal(Window, HSE_BackspaceRestoreWindowMs, "stored undo window")
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try ReadScriptConfig(Map())
	finally LoggerClearTestSink()
	for Line in Lines
		if InStr(Line, "is refused")
			_FSV_Equal("", Line, "an absent setting is no refused value")
	_FSV_Equal(ArrowDefault, HSE_ArrowResetsWord, "absent arrow reset")
	_FSV_Equal(WindowDefault, HSE_BackspaceRestoreWindowMs, "absent undo window")
}

; A delay typed by hand that means nothing: the default, and one line that names it.
_FSV_Delays() {
	for Row in [[_FeatureStateIdleResetSeconds, ConfigKey.HOTSTRINGS_IDLE_RESET_SECONDS],
			[_FeatureStateBackspaceRestoreWindowMs, ConfigKey.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS]]
		for Case_ in [["_", 0], [ManifestDefaultFor(Row[2]), 0], [-1, "-1"], ["soon", "soon"], [Map(), "Map"]]
			_FSV_Delay(Row[1], Row[2], Case_[1], Case_[2])
}

_FSV_Delay(Reader, Key, Raw, Told) {
	Lines := []
	LoggerSetTestSink((Line) => InStr(Line, "is refused") ? Lines.Push(Line) : 0)
	try _FSV_Equal(ManifestDefaultFor(Key), Reader.Call(Raw), Key . " default")
	finally LoggerClearTestSink()
	Refused := Told is String
	_FSV_Equal(Refused ? 1 : 0, Lines.Length, Key . " lines for " . Told)
	if Refused && Lines.Length
		_FSV_Equal(1, InStr(Lines[1], Key . " '" . Told . "'") > 0 ? 1 : 0, Key . " names " . Told)
}

; Every script management chord has its caption and its physical key.
_FSV_ScriptChords() {
	ScanCodes := Map("script_altgr_enter", "SC01C", "script_altgr_backspace", "SC00E",
		"script_altgr_delete", "SC153", "script_altgr_escape", "SC001")
	for Slot, ScanCode in ScanCodes {
		_FSV_Equal("sg_labels." . Slot, SCRIPT_SHORTCUT_LABELS.Get(Slot, "none"), "caption of " . Slot)
		_FSV_Equal(ScanCode, SCRIPT_SHORTCUT_SCAN_CODES.Get(Slot, "none"), "key of " . Slot)
	}
}

try {
	for Check in [_FSV_Booleans, _FSV_TriggerChar, _FSV_ReminderAndCascade,
		_FSV_Emulation, _FSV_IniAndDefaults, _FSV_GateAnswers, _FSV_ReadGates,
		_FSV_ScriptConfig, _FSV_Delays, _FSV_ScriptChords]
		Check.Call()
	FileAppend(_FSV_Failures == "" ? "ok" : _FSV_Failures, A_Args[1], "UTF-8-RAW")
} catch as Err {
	FileAppend("threw: " . Err.Message . "`n" . Err.Stack, A_Args[1], "UTF-8-RAW")
	ExitApp(1)
}
ExitApp(0)
