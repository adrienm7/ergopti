; tests/unit/core/ui/windows/editor_settings/editor_settings_fixture.ahk

; ==============================================================================
; MODULE: Editor Settings Fixture
; DESCRIPTION:
; A configuration file and settings of the test's own for the editor commands,
; with a writer that records each setting instead of saving it.
; ==============================================================================

#Requires AutoHotkey v2.0

global _EDSC_Writes := []
global _EDSC_Answer := true

; Records one written setting as "section.key=value" and answers _EDSC_Answer.
_EDSC_Writer(Path, Updates) {
	global _EDSC_Writes, _EDSC_Answer
	for Update in Updates {
		Value := Update.HasOwnProp("Value") ? Update.Value : "(default)"
		_EDSC_Writes.Push(Update.Section . "." . Update.Key . "=" . (Value is TOML_Bool ? "bool " . Value.Value : Value))
	}
	return _EDSC_Answer
}

_EDSC_Globals() => ["HSE_IdleResetSeconds", "HSE_ClickResetsWord", "HSE_CascadeMaxArrows", "HSE_ArrowResetsWord",
	"HSE_ShortcutResetsWord", "HSE_TapHoldResetsWord", "HSE_BackspaceRestoreEnabled", "HSE_BackspaceRestoreWindowMs",
	"HSE_ReminderMode", "HSE_RepeatEnabled", "HSE_MagicKeySpaceEnabled", "HSE_QuickRatesDaily",
	"typed_sums", "quick_units", "quick_currencies", "quick_times", "quick_dates", "quick_numbers"]

; Reads (or writes) an engine global by name, or the choice of an answer by its key.
_EDSC_Global(Name, Value := unset) {
	global
	if HSE_AnswerModeIsKnown(Name) {
		if IsSet(Value)
			HSE_AnswerModePublish(Name, Value)
		return HSE_AnswerModes.Get(Name, "")
	}
	if IsSet(Value)
		%Name% := Value
	return %Name%
}

; Runs Body on a configuration file and settings of its own; Desired separates
; the wanted settings from the running ones, as the boot does.
_EDSC_With(Desired, Body) {
	global ConfigurationFile, Features, ScriptInformation, HSE_PreviewSwitches, _EDSC_Writes, _EDSC_Answer
	State := MasterGateState()
	Saved := { Path: ConfigurationFile, Hotstrings: Features["hotstrings"], Shortcuts: Features["shortcuts"],
		Magic: ScriptInformation["MagicKey"], Switches: HSE_PreviewSwitches, State: State.Clone(), Engine: Map() }
	for Name in _EDSC_Globals()
		Saved.Engine[Name] := _EDSC_Global(Name)
	Fixture := _ScopeOwnerFixture()
	try {
		ConfigurationFile := Fixture.path
		Features["hotstrings"] := _HSDeepCloneMap(Saved.Hotstrings)
		Features["shortcuts"] := _HSDeepCloneMap(Saved.Shortcuts)
		HSE_PreviewSwitches := Map()
		; A wanted setting must exist before it can be changed.
		for Key in ["trigger_char", "repeat_key_enabled", "idle_reset_seconds", "cascade_max_arrows", "reminder_mode",
				"backspace_restore_window_ms", "backspace_restore_enabled", "click_resets_word", "arrow_resets_word",
				"shortcut_resets_word", "tap_hold_resets_word", "magic_key_space_enabled",
				"typed_sums", "quick_units", "quick_currencies", "quick_times", "quick_dates", "quick_numbers", "quick_rates_daily"]
			Features["hotstrings"][Key] := "seed"
		State["initialized"] := Desired
		State["features"] := Map("hotstrings", _HSDeepCloneMap(Features["hotstrings"]), "shortcuts", _HSDeepCloneMap(Saved.Shortcuts))
		_EDSC_Writes := [], _EDSC_Answer := true
		Body()
	} finally {
		ConfigurationFile := Saved.Path
		Features["hotstrings"] := Saved.Hotstrings, Features["shortcuts"] := Saved.Shortcuts
		ScriptInformation["MagicKey"] := Saved.Magic
		HSE_PreviewSwitches := Saved.Switches
		for Name, Value in Saved.State
			State[Name] := Value
		for Name, Value in Saved.Engine
			_EDSC_Global(Name, Value)
		PreviousCritical := Critical("Off")
		try _ScopeOwnerCleanup(Fixture)
		finally Critical(PreviousCritical)
	}
}

_EDSC_Lines(Body) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body()
	finally LoggerClearTestSink()
	return ArrayJoin(Lines, "`n")
}
