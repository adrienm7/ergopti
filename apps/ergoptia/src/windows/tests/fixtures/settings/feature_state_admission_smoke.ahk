; tests/fixtures/settings/feature_state_admission_smoke.ahk

; ==============================================================================
; MODULE: Feature-State Admission Harness
; DESCRIPTION:
; Runs the real boot readers in their own process, without the hotstring engine
; and its catalogue, on configurations the genuine boot has admitted: whose
; value wins when the file holds one the driver no longer reads, and which
; choices are followed without a word. Every failed
; expectation is written to the report file named by the first argument.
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
	try FileAppend("feature-state admission failed: " . Err.Message . "`n" . Err.Stack . "`n", A_Args[1], "UTF-8-RAW")
	ExitApp(1)
	return 1
}
OnError(_FeatureStateSmokeFatal)

; The feature-state module derives its paths from these at include time.
global _ConfigDir := A_Temp . "\ergopti_feature_state_admission\"
global _AhkSubDir := ""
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
#Include ..\..\..\settings\engine\preferences\feature_state.ahk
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
#Include ..\..\..\core\lifecycle\engine\master_gates.ahk
; Neither the hotstring catalogue nor its engine: this reader boots without them.





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

global _FSD_Failures := ""

_FSD_Equal(Expected, Actual, Label) {
	global _FSD_Failures
	Same := !IsObject(Actual) && Type(Expected) == Type(Actual) && Expected == Actual
	if !Same
		_FSD_Failures .= Label . ": expected <" . Expected . ">, got <"
			. (IsObject(Actual) ? Type(Actual) : Actual) . ">`n"
}

_FSD_True(Condition, Label) => _FSD_Equal(1, Condition ? 1 : 0, Label)

_FSD_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

; Reads a real configuration through the genuine boot, then calls Check(Cache).
_FSD_Booted(Source, Check) {
	global ConfigurationFile
	Folder := A_Temp . "\ergopti_feature_state_admission_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	Path := Folder . "\config.toml"
	DirCreate(Folder)
	try {
		Text := "_meta.schema_version = " . ConfigMigrateCurrentVersion() . "`n" . Source
		FSWriteCreateDurable(Path, Text)
		ConfigurationFile := Path
		_FSD_Equal("current", ConfigMigrateBoot(Path)["status"], "the boot admits the source")
		Check.Call(ParseConfigTomlFile(Path))
		_FSD_True(FSUtf8ExactMatches(Path, Text), "the file of the user is not rewritten")
	} finally {
		_TOML_InvalidateParseCache(Path)
		ConfigurationFile := ""
		DirDelete(Folder, true)
	}
}






; ============================
; ============================
; ======= 2/ Admission =======
; ============================
; ============================

; An emulated layout is on by default: a value the driver no longer reads must
; not silently turn it off, nor change the magic key that depends on it.
_FSD_OutdatedLayout(Cache) {
	global ScriptInformation
	MagicKeyLayoutDefaultFor.DefineProp("Call", { Call: (Self, Emulated, Layout) => Emulated ? "emulated" : "native" })
	try {
		ReadScriptConfig(Cache)
		_FSD_Equal("emulated", ScriptInformation["MagicKeyDefault"], "an outdated base layer is its default")
		ReadScriptConfig(Map("layout", Map("ergopti_base", 0)))
		_FSD_Equal("native", ScriptInformation["MagicKeyDefault"], "a base layer the user turned off stays off")
	} finally MagicKeyLayoutDefaultFor.DeleteProp("Call")
	_FSD_True(!IsSet(LanguageConflicts_Publish), "the language rules are not loaded yet")
	_FSD_True(!IsSet(HSE_AdvanceRuntimeDecisionGeneration), "nor is the engine")
}

; The names under [shortcuts.personal] are the user's: no manifest default can
; replace one, and the section keeps its own reader.
_FSD_PersonalSection(Cache) {
	Admitted := ""
	Message := _FSD_Message(() => Admitted := _FeatureStateAdmitBootCache(Cache, Map("shortcuts.personal", true)))
	_FSD_Equal("", Message, "a personal switch is no manifest setting")
	_FSD_True(IsObject(Admitted) && Admitted == Cache, "the section is handed on as it is")
	_FSD_Equal("yes", Cache["shortcuts.personal"]["mine"], "with the value of the user")
}

; The admitted file answers for the AltGr choice, whatever was read before it.
_FSD_KanaSource(Cache) {
	_FSD_Equal(0, _FeatureStateReadKanaOverride(Cache, 1), "the file wins over an earlier reading")
	_FSD_Equal(1, _FeatureStateReadKanaOverride(Map(), 1), "another image has no such authority")
}

; The menu draws a group of its own for these two, whose switch is the master.
_FSD_FollowedMaster() {
	global CategoryEnabled
	for Master in [1, 0] {
		CategoryEnabled["Hotstrings"] := Master
		for Group in ["DynamicHotstrings", "Personal"]
			_FSD_Equal(Master, IsCategoryGated(Group), Group . " under the master " . Master)
	}
}

; Turning the reminders off is a choice, never an outdated value to report.
_FSD_QuietModes() {
	Lines := []
	LoggerWarn.DefineProp("Call", { Call: (Self, Args*) => Lines.Push(Args[2]) })
	try {
		for Mode in ["off", "reminder", "strict"]
			_FSD_Equal(Mode, _FeatureStateReminderMode(Mode), "mode " . Mode)
	} finally LoggerWarn.DeleteProp("Call")
	_FSD_Equal(0, Lines.Length, "warnings for the three modes")
}

try {
	_FSD_FollowedMaster()
	_FSD_QuietModes()
	_FSD_Booted('[layout]`nergopti_base = "yes"`n', _FSD_OutdatedLayout)
	_FSD_Booted('[shortcuts.personal]`nmine = "yes"`n', _FSD_PersonalSection)
	_FSD_Booted("[script]`nalt_gr_is_kana_remap = false`n", _FSD_KanaSource)
	FileAppend(_FSD_Failures == "" ? "ok" : _FSD_Failures, A_Args[1], "UTF-8-RAW")
} catch as Err {
	FileAppend(_FSD_Failures . "threw: " . Err.Message . "`n" . Err.Stack, A_Args[1], "UTF-8-RAW")
	ExitApp(1)
}
ExitApp(0)
