; tests/unit/core/ui/windows/editor_settings/test_setting_commits.ahk

; ==============================================================================
; MODULE: Editor Setting Commit Tests
; DESCRIPTION:
; What each small setting of the menu writes to config.toml, which engine value
; follows once it is written, and what a refusal or a failed follow-up leaves,
; before and after the boot has separated the wanted settings from the running
; ones.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\editor_settings_fixture.ahk





; =========================================
; =========================================
; ======= 1/ One setting, one value =======
; =========================================
; =========================================

; Every engine value starts "on" or at a value none of the commands sets.
_EDSC_Seed() {
	for Name in _EDSC_Globals()
		_EDSC_Global(Name, true)
	_EDSC_Global("HSE_IdleResetSeconds", 11), _EDSC_Global("HSE_CascadeMaxArrows", 9)
	_EDSC_Global("HSE_BackspaceRestoreWindowMs", 111), _EDSC_Global("HSE_ReminderMode", "strict"), _EDSC_Global("typed_sums", "off")
	_EDSC_Global("quick_units", "off")
	_EDSC_Global("quick_currencies", "off")
	_EDSC_Global("quick_times", "off")
	_EDSC_Global("quick_dates", "off")
	_EDSC_Global("quick_numbers", "off")
}

; Runs one command and checks what it wrote and that no other value moved.
_EDSC_OneSetting(Command, Key, Published, Value) {
	global _EDSC_Writes, Features
	_EDSC_Seed()
	_EDSC_Writes := []
	Before := Map()
	for Name in _EDSC_Globals()
		Before[Name] := _EDSC_Global(Name)
	Lines := _EDSC_Lines(() => AssertTrue(Command() == true, Key))
	AssertEqual("hotstrings." . Key . "=" . (Value == false ? "bool 0" : Value), ArrayJoin(_EDSC_Writes, ","),
		"one setting is written")
	AssertContains(Lines, "hotstrings." . Key . " set to " . Value . ".")
	for Name in _EDSC_Globals()
		AssertEqual(Name == Published ? Value : Before[Name], _EDSC_Global(Name), Key . " and " . Name)
	AssertEqual(Value, Features["hotstrings"][Key], "the running settings follow")
}

_EDSC_EachSetting() {
	global _EDSC_Writes
	Notify := (*) => 0, Rebuild := () => 1
	for Row in [
		[() => SetHotstringsIdleResetSeconds(7, _EDSC_Writer, Notify, Rebuild), "idle_reset_seconds", "HSE_IdleResetSeconds", 7],
		[() => SetHotstringsCascadeMaxArrows(4, _EDSC_Writer, Notify, Rebuild), "cascade_max_arrows", "HSE_CascadeMaxArrows", 4],
		[() => SetHotstringsReminderMode("reminder", _EDSC_Writer, Notify, Rebuild), "reminder_mode", "HSE_ReminderMode", "reminder"],
		[() => SetHotstringsAnswerMode("typed_sums", "write", _EDSC_Writer, Notify, Rebuild), "typed_sums", "typed_sums", "write"],
		[() => SetHotstringsAnswerMode("quick_units", "write", _EDSC_Writer, Notify, Rebuild), "quick_units", "quick_units", "write"],
		[() => SetHotstringsAnswerMode("quick_currencies", "write", _EDSC_Writer, Notify, Rebuild), "quick_currencies", "quick_currencies", "write"],
		[() => SetHotstringsAnswerMode("quick_times", "write", _EDSC_Writer, Notify, Rebuild), "quick_times", "quick_times", "write"],
		[() => SetHotstringsAnswerMode("quick_dates", "write", _EDSC_Writer, Notify, Rebuild), "quick_dates", "quick_dates", "write"],
		[() => SetHotstringsAnswerMode("quick_numbers", "write", _EDSC_Writer, Notify, Rebuild), "quick_numbers", "quick_numbers", "write"],
		[() => SetHotstringsBackspaceRestoreWindowMs(900, _EDSC_Writer, Notify, Rebuild), "backspace_restore_window_ms",
			"HSE_BackspaceRestoreWindowMs", 900],
		[() => ToggleHotstringsBackspaceRestore(_EDSC_Writer, Notify, Rebuild), "backspace_restore_enabled",
			"HSE_BackspaceRestoreEnabled", false],
		[() => ToggleHotstringsClickResetsWord(_EDSC_Writer, Notify, Rebuild), "click_resets_word", "HSE_ClickResetsWord", false],
		[() => ToggleHotstringsWordResetFlag("arrow_resets_word", _EDSC_Writer, Notify, Rebuild), "arrow_resets_word",
			"HSE_ArrowResetsWord", false],
		[() => ToggleHotstringsWordResetFlag("shortcut_resets_word", _EDSC_Writer, Notify, Rebuild), "shortcut_resets_word",
			"HSE_ShortcutResetsWord", false],
		[() => ToggleHotstringsWordResetFlag("tap_hold_resets_word", _EDSC_Writer, Notify, Rebuild), "tap_hold_resets_word",
			"HSE_TapHoldResetsWord", false]
	]
		_EDSC_OneSetting(Row[1], Row[2], Row[3], Row[4])
	for Name in ["HSE_BackspaceRestoreEnabled", "HSE_ClickResetsWord", "HSE_ArrowResetsWord", "HSE_MagicKeySpaceEnabled", "HSE_QuickRatesDaily"]
		_EDSC_Global(Name, false)
	; This one starts off: its first click is the one that turns it on.
	_EDSC_Writes := []
	_EDSC_Lines(() => AssertTrue(ToggleHotstringsMagicKeySpace(_EDSC_Writer, Notify, Rebuild) == true))
	AssertEqual("hotstrings.magic_key_space_enabled=bool 1", ArrayJoin(_EDSC_Writes, ","))
	AssertTrue(HSE_MagicKeySpaceEnabledCurrent() && Features["hotstrings"]["magic_key_space_enabled"] == true)
	_EDSC_Writes := []
	_EDSC_Lines(() => AssertTrue(ToggleHotstringsQuickRatesDaily(_EDSC_Writer, Notify, Rebuild) == true))
	AssertEqual("hotstrings.quick_rates_daily=bool 1", ArrayJoin(_EDSC_Writes, ","))
	AssertTrue(HSE_QuickRatesDailyCurrent() && Features["hotstrings"]["quick_rates_daily"] == true)
	ToggleHotstringsBackspaceRestore(_EDSC_Writer, Notify, Rebuild)
	ToggleHotstringsClickResetsWord(_EDSC_Writer, Notify, Rebuild)
	ToggleHotstringsWordResetFlag("arrow_resets_word", _EDSC_Writer, Notify, Rebuild)
	AssertTrue(HSE_BackspaceRestoreEnabledCurrent() && HSE_ClickResetsWordCurrent()
		&& HSE_WordResetFlagCurrent("arrow_resets_word"), "a second click turns it on again")
}
Test("editor settings: each command writes and publishes its own setting (editor-setting-commits)",
	(*) => _EDSC_With(false, _EDSC_EachSetting))
Test("editor settings: the same once the wanted settings are apart (editor-setting-commits)",
	(*) => _EDSC_With(true, _EDSC_EachSetting))

_EDSC_RefusedValues() {
	global _EDSC_Writes
	_EDSC_Seed()
	Set := (Fn, Value) => Fn(Value, _EDSC_Writer, (*) => 0, () => 1)
	for Value in [-1, "5", 3601]
		AssertTrue(Set(SetHotstringsIdleResetSeconds, Value) == false, "idle delay " . Value)
	for Value in [0, 11, 2.5, "3"]
		AssertTrue(Set(SetHotstringsCascadeMaxArrows, Value) == false, "arrows " . Value)
	for Value in ["", "Strict", "never", 1]
		AssertTrue(Set(SetHotstringsReminderMode, Value) == false, "reminder " . Value)
	for Value in ["", "Write", "on", true]
		AssertTrue(Set(SetHotstringsAnswerMode.Bind("quick_units"), Value) == false, "answers " . Value)
	for Value in [0, 49, 10001, 500.5]
		AssertTrue(Set(SetHotstringsBackspaceRestoreWindowMs, Value) == false, "window " . Value)
	AssertTrue(ToggleHotstringsPreviewSwitch("no_such_switch", _EDSC_Writer, (*) => 0, () => 1) == false)
	AssertEqual(0, _EDSC_Writes.Length, "a refused value is never written")
	for Value in [0, 3600]
		AssertTrue(Set(SetHotstringsIdleResetSeconds, Value) == true, "idle delay " . Value)
	for Value in [1, 10]
		AssertTrue(Set(SetHotstringsCascadeMaxArrows, Value) == true, "arrows " . Value)
	for Value in [50, 10000]
		AssertTrue(Set(SetHotstringsBackspaceRestoreWindowMs, Value) == true, "window " . Value)
	AssertEqual("3600,10,10000", _EDSC_Global("HSE_IdleResetSeconds") . "," . _EDSC_Global("HSE_CascadeMaxArrows") . ","
		. _EDSC_Global("HSE_BackspaceRestoreWindowMs"))
	AssertThrows(() => _EditorWordResetGlobal("no_such_setting", 1), "an unknown setting reaches no value")
}
Test("editor settings: a value outside its range is never written (editor-setting-commits)",
	(*) => _EDSC_With(false, _EDSC_RefusedValues))

_EDSC_RefusedCommit() {
	global _EDSC_Answer
	_EDSC_Seed()
	Rebuilds := 0, Shown := []
	Rebuild := () => (Rebuilds += 1, 1)
	_EDSC_Answer := false
	AssertTrue(SetHotstringsIdleResetSeconds(7, _EDSC_Writer, (Message, Options) => Shown.Push(Options), Rebuild) == false)
	AssertEqual(1, Shown.Length, "the refusal is told")
	TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text . "|" . Title . "|" . Options), ""))
	try AssertTrue(ToggleHotstringsClickResetsWord(_EDSC_Writer, 0, Rebuild) == false)
	finally TestMsgBoxResponder("")
	AssertEqual(t("onboarding.error.write_failed") . "|" . WindowTitle(t("editor.hotstrings.save_error")) . "|Icon!", Shown[2],
		"in the shared save-error message")
	AssertEqual(0, Rebuilds, "the menu keeps its ticks")
	AssertEqual(11, _EDSC_Global("HSE_IdleResetSeconds"))
	AssertTrue(_EDSC_Global("HSE_ClickResetsWord"))
	_EDSC_Answer := true
	AssertTrue(SetHotstringsIdleResetSeconds(7, _EDSC_Writer, (*) => 0, () => 0) == false, "a menu left stale is reported")
	AssertEqual(7, _EDSC_Global("HSE_IdleResetSeconds"), "though the setting is saved")
}
Test("editor settings: a refused write changes nothing (editor-setting-commits)",
	(*) => _EDSC_With(false, _EDSC_RefusedCommit))

; A menu callback may run uninterruptible: the write must not, and the caller
; gets its own state back.
_EDSC_InterruptibleWrites() {
	Seen := []
	Writer(Path, Updates) {
		Seen.Push(A_IsCritical)
		return true
	}
	Notify := (*) => 0, Done := () => 1
	Prompt := (Value) => (*) => (Seen.Push(A_IsCritical), { Result: "OK", Value: Value })
	Calls := [() => SetHotstringsIdleResetSeconds(7, Writer, Notify, Done), () => ToggleRepeatKeyEnabled(Writer, Notify, Done),
		() => ModifyMagicKey(0, "#", Writer, Notify, Done), () => ModifyLink(0, "https://a.example/", Writer, Notify, Done),
		() => PromptHotstringsIdleResetSeconds(Prompt("8"), Writer, Notify, Done),
		() => PromptHotstringsBackspaceRestoreWindowMs(Prompt("800"), Writer, Notify, Done)]
	for Index, Call in Calls {
		Seen.Length := 0
		Previous := Critical(37)
		try {
			AssertTrue(Call() == true, "command " . Index)
			AssertEqual(37, A_IsCritical, "command " . Index . " gives the caller's state back")
		} finally Critical(Previous)
		AssertEqual(Index > 4 ? "0,0" : "0", ArrayJoin(Seen, ","), "command " . Index . " stays interruptible")
	}
}
Test("editor settings: a write never blocks the keyboard (editor-setting-commits)",
	(*) => _EDSC_With(false, _EDSC_InterruptibleWrites))





; ====================================================
; ====================================================
; ======= 2/ Magic key, repeat key and address =======
; ====================================================
; ====================================================

_EDSC_MagicKeyAndLink() {
	global ScriptInformation, Features, _EDSC_Writes, _EDSC_Answer
	Steps := []
	Window := { Destroy: (*) => Steps.Push("window closed") }
	Reload := () => (Steps.Push("reload with " . ScriptInformation["MagicKey"] . " " . Features["shortcuts"]["chatgpt_url"]), 1)
	Features["shortcuts"]["chatgpt_url"] := "old", ScriptInformation["MagicKey"] := "old"
	AssertTrue(ModifyMagicKey(Window, "§", _EDSC_Writer, (*) => 0, Reload) == true)
	AssertEqual("§", Features["hotstrings"]["trigger_char"])
	AssertTrue(ModifyLink(Window, " https://new.example/q ", _EDSC_Writer, (*) => 0, Reload) == true)
	AssertEqual("hotstrings.trigger_char=§,shortcuts.chatgpt_url=https://new.example/q", ArrayJoin(_EDSC_Writes, ","))
	AssertEqual("reload with § old,window closed,reload with § https://new.example/q,window closed", ArrayJoin(Steps, ","),
		"saved and published, then reloaded, then closed")
	Steps.Length := 0
	Lines := _EDSC_Lines(() => (
		AssertTrue(ModifyMagicKey(Window, "#", _EDSC_Writer, (*) => 0, () => 0) == false),
		AssertTrue(ModifyLink(Window, "https://b.example/", _EDSC_Writer, (*) => 0, () => "1") == false)))
	AssertEqual(0, Steps.Length, "a refused reload leaves the dialog for another try")
	AssertContains(Lines, "Post-commit reload was refused")
	Broken := { Destroy: (*) => Map()["gone"] }
	Lines := _EDSC_Lines(() => (
		AssertTrue(ModifyMagicKey(Broken, "%", _EDSC_Writer, (*) => 0, () => 1) == false),
		AssertTrue(ModifyLink(Broken, "https://c.example/", _EDSC_Writer, (*) => 0, () => 1) == false)))
	AssertContains(Lines, "Could not destroy the magic-key editor")
	AssertContains(Lines, "Could not destroy the ChatGPT-link editor")
	_EDSC_Answer := false
	AssertTrue(ModifyMagicKey(Window, "x", _EDSC_Writer, (*) => 0, Reload) == false)
	AssertTrue(ModifyLink(Window, "https://d.example/", _EDSC_Writer, (*) => 0, Reload) == false)
	AssertEqual(0, Steps.Length, "a refused write reloads nothing")
	AssertEqual("%", ScriptInformation["MagicKey"])
	AssertEqual("https://c.example/", Features["shortcuts"]["chatgpt_url"])
}
Test("editor settings: the magic key and the address reload the driver (editor-setting-commits)",
	(*) => _EDSC_With(false, _EDSC_MagicKeyAndLink))
Test("editor settings: they do once the wanted settings are apart (editor-setting-commits)",
	(*) => _EDSC_With(true, _EDSC_MagicKeyAndLink))

_EDSC_RepeatKey() {
	global HSE_RepeatEnabled, HSE_RuntimeDecisionGeneration, Features, _EDSC_Writes, _EDSC_Answer
	Wanted := MasterGateState()["initialized"] ? MasterGateState()["features"]["hotstrings"] : Features["hotstrings"]
	Wanted["repeat_key_enabled"] := false, Features["hotstrings"]["repeat_key_enabled"] := false, HSE_RepeatEnabled := false
	Generation := HSE_RuntimeDecisionGeneration
	Rebuilds := 0
	Rebuild := () => (Rebuilds += 1, 1)
	AssertTrue(ToggleRepeatKeyEnabled(_EDSC_Writer, (*) => 0, Rebuild) == true)
	AssertEqual("hotstrings.repeat_key_enabled=bool 1", ArrayJoin(_EDSC_Writes, ","))
	AssertTrue(HSE_RepeatEnabled == true && Features["hotstrings"]["repeat_key_enabled"] == true)
	AssertEqual(Generation + 1, HSE_RuntimeDecisionGeneration, "a decision taken before is stale")
	AssertEqual(1, Rebuilds)
	AssertTrue(ToggleRepeatKeyEnabled(_EDSC_Writer, (*) => 0, () => 0) == false, "a menu left stale is reported")
	AssertTrue(HSE_RepeatEnabled == false, "though the key is off")
	_EDSC_Answer := false
	AssertTrue(ToggleRepeatKeyEnabled(_EDSC_Writer, (*) => 0, Rebuild) == false)
	AssertTrue(HSE_RepeatEnabled == false)
	AssertEqual(Generation + 2, HSE_RuntimeDecisionGeneration)
	AssertEqual(1, Rebuilds)
}
Test("editor settings: the repeat key turns on and off at once (editor-setting-commits)",
	(*) => _EDSC_With(false, _EDSC_RepeatKey))
Test("editor settings: the repeat key once the wanted settings are apart (editor-setting-commits)",
	(*) => _EDSC_With(true, _EDSC_RepeatKey))

_EDSC_RefusedRebuild(Answer) => AssertTrue(_EditorRebuildAfterCommit(() => Answer) == false)

_EDSC_FollowUps() {
	Fail(*) {
		throw Error("it broke")
	}
	AssertTrue(_EditorReloadAfterCommit(() => 1) == true)
	AssertTrue(_EditorRebuildAfterCommit(() => true) == true)
	Lines := _EDSC_Lines(_EDSC_RefusedRebuild.Bind(0))
	AssertContains(Lines, "Post-commit tray rebuild was refused or returned a malformed status")
	for Answer in [2, "1", 1.0, ""]
		_EDSC_RefusedRebuild(Answer)
	Lines := _EDSC_Lines(() => AssertTrue(_EditorReloadAfterCommit(Fail) == false))
	AssertContains(Lines, "Post-commit reload failed after config.toml was already persisted: it broke.")
	AssertTrue(_EditorDestroyAfterCommit(0, "editor") == true, "no window, nothing to close")
	Closed := 0
	AssertTrue(_EditorDestroyAfterCommit({ Destroy: (*) => Closed += 1 }, "editor") == true)
	AssertEqual(1, Closed)
	Lines := _EDSC_Lines(() => AssertTrue(_EditorDestroyAfterCommit({ Destroy: Fail }, "editor") == false))
	AssertContains(Lines, "Could not destroy the editor after config.toml was already persisted: it broke.")
}
Test("editor settings: a follow-up counts only when it says so (editor-setting-commits)", _EDSC_FollowUps)
