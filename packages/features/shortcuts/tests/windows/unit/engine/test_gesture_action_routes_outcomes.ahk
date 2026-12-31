; tests/unit/shortcuts/engine/test_gesture_action_routes_outcomes.ahk

; ==============================================================================
; MODULE: Gesture Action Routes (Windows)
; DESCRIPTION:
; Runs every registered action with its effect replaced by a recorder and reads
; back what it asked for: a slot bound to an action must do that action and no
; other. Nothing is sent, opened, locked, reloaded or quit.
; ==============================================================================

#Requires AutoHotkey v2.0

_A4Record(Calls, Name, Args*) {
	Text := Name
	for Index, Value in Args
		Text .= "|" . (IsSet(Value) ? (IsObject(Value) ? "object" : Value) : "unset")
	Calls.Push(Text)
	return true
}

_A4RecordAll(Targets) {
	Calls := []
	for Name, Target in Targets
		_A4Stub(Target, _A4Record.Bind(Calls, Name))
	return Calls
}

_A4Join(Calls) {
	Text := ""
	for Index, Call in Calls
		Text .= (Index > 1 ? ";" : "") . Call
	return Text
}

; Runs each action of Expected and compares the calls it made.
_A4Routes(Expected, Calls, Args*) {
	global GESTURE_ACTIONS
	for Id, Want in Expected {
		AssertTrue(GESTURE_ACTIONS.Has(Id), Id . " is registered")
		while Calls.Length
			Calls.Pop()
		GESTURE_ACTIONS[Id].Fn.Call(Args*)
		AssertEqual(Want, _A4Join(Calls), Id)
	}
}

_A4RouteBindings() {
	_A4With(() => _A4Routes(Map(
		"run_program", "program|b1",
		"run_command", "command|b1",
		"run_workflow", "workflow|b1",
		"menu_command", "menu|b1",
		"open_path", "path|b1",
		"left_click_toggle", "left|b1",
		"right_click_toggle", "right|b1",
		"open_url", "url|b1",
		"take_note", "note|b1",
		"search_web", "search|b1",
		"wrap_selection", "wrap|b1",
		"send_text", "keys|send_text|b1",
		"send_key", "keys|send_key|b1",
		"send_shortcut", "keys|send_shortcut|b1",
		"llm_prompt_prediction", "predict|b1",
		"llm_live_prompt_toggle", "live|b1",
		"llm_translate_selection", "translate|b1",
		"llm_screen_region", "vision|llm_screen_region|b1",
		"llm_screen_full", "vision|llm_screen_full|b1",
		"llm_screen_error", "vision|llm_screen_error|b1"),
		_A4RecordAll(Map("program", ProgramActions_Run, "command", UserActions_RunCommand,
			"workflow", WorkflowsRunBinding, "menu", GestureRunMenuCommand, "path", UserActions_OpenPath,
			"left", GestureToggleLeftClick, "right", GestureToggleRightClick, "url", GestureOpenConfiguredURL,
			"note", GestureTakeNote, "search", GestureSearchWeb, "wrap", GestureWrapSelection,
			"keys", GestureSendKeys, "predict", GesturePromptPrediction, "live", GestureLivePromptToggle,
			"translate", GestureTranslateSelection, "vision", GestureScreenVision)), "b1"))
}
Test("gesture routes: an action with a value receives its binding (gesture-routes)", _A4RouteBindings)

; The actions taking a binding also run without one.
_A4RouteNoBinding() {
	_A4With(() => _A4Routes(Map(
		"run_program", "program|",
		"run_command", "command|",
		"run_workflow", "workflow|",
		"menu_command", "menu|",
		"open_path", "path|",
		"left_click_toggle", "left|",
		"right_click_toggle", "right|",
		"open_url", "url|",
		"take_note", "note|",
		"search_web", "search|",
		"wrap_selection", "wrap|",
		"send_text", "keys|send_text|",
		"send_key", "keys|send_key|",
		"send_shortcut", "keys|send_shortcut|",
		"llm_prompt_prediction", "predict|",
		"llm_live_prompt_toggle", "live|",
		"llm_translate_selection", "translate|",
		"llm_screen_full", "vision|llm_screen_full|"),
		_A4RecordAll(Map("program", ProgramActions_Run, "command", UserActions_RunCommand,
			"workflow", WorkflowsRunBinding, "menu", GestureRunMenuCommand, "path", UserActions_OpenPath,
			"left", GestureToggleLeftClick, "right", GestureToggleRightClick, "url", GestureOpenConfiguredURL,
			"note", GestureTakeNote, "search", GestureSearchWeb, "wrap", GestureWrapSelection,
			"keys", GestureSendKeys, "predict", GesturePromptPrediction, "live", GestureLivePromptToggle,
			"translate", GestureTranslateSelection, "vision", GestureScreenVision))))
}
Test("gesture routes: an action run without a binding passes none (gesture-routes)", _A4RouteNoBinding)

_A4RouteWindows() {
	_A4With(() => _A4Routes(Map(
		"tab_prev", "shortcut|^+{Tab}",
		"tab_next", "shortcut|^{Tab}",
		"nav_back", "shortcut|!{Left}",
		"nav_forward", "shortcut|!{Right}",
		"win_prev", "cycle|0",
		"win_next", "cycle|1",
		"win_app_prev", "app|0",
		"win_app_next", "app|1",
		"desktop_prev_wrap", "desktop|prev",
		"desktop_next_wrap", "desktop|next",
		"screenshot_window_clipboard", "window|clipboard",
		"screenshot_window_save", "window|save",
		"screenshot_region_clipboard", "region|clipboard",
		"screenshot_region_save", "region|save",
		"screenshot_fullscreen_clipboard", "full|clipboard",
		"screenshot_fullscreen_save", "full|save"),
		_A4RecordAll(Map("shortcut", GestureSendShortcut, "cycle", GestureCycleWindows,
			"app", GestureCycleAppWindows, "desktop", GestureDesktopNavigateWrap,
			"window", GestureScreenshotWindow, "region", GestureScreenshotRegion,
			"full", GestureScreenshotFullscreen))))
}
Test("gesture routes: tabs, windows, desktops and captures (gesture-routes)", _A4RouteWindows)

_A4RouteKeys() {
	global GESTURE_ACTIONS
	for Id, Want in Map("tab", ["Tab", ""], "tab_prev", ["Tab", "Ctrl,Shift"], "tab_next", ["Tab", "Ctrl"],
		"nav_back", ["Left", "Alt"], "nav_forward", ["Right", "Alt"]) {
		Entry := GESTURE_ACTIONS[Id], Mods := ""
		for Mod in Entry.Mods
			Mods .= (Mods == "" ? "" : ",") . Mod
		AssertEqual(Want[1], Entry.Key, Id . " names its key for a tap-hold")
		AssertEqual(Want[2], Mods, Id . " names its modifiers")
	}
	AssertEqual(0, GESTURE_ACTIONS["none"].Fn.Call("any", 2), "nothing is bound to do nothing")
}
Test("gesture routes: a keystroke action names its keystroke (gesture-routes)", _A4RouteKeys)

_A4RouteWindowsUi() {
	Expected := Map()
	for Id, Page in Map("open_metrics_typing", "metrics_typing", "open_metrics_apps", "metrics_apps",
		"open_paths_editor", "paths_editor", "open_hotstrings_settings", "hotstrings_settings",
		"open_layout_manager", MenuCommand.LAYOUT_MANAGER, "open_typing_trainer", MenuCommand.TYPING_TRAINER,
		"open_layer_editor", "studio_nav", "open_keyboard_map", MenuCommand.KEYBOARD_MAP,
		"open_model_browser", "model_browser", "open_changelog", "changelog",
		"open_healthcheck", MenuCommand.HEALTHCHECK)
		Expected[Id] := "ui|" . Page
	Expected["open_hotstrings_editor"] := "editor;ui|hotstrings_editor"
	AssertEqual(12, Expected.Count, "one window per action")
	_A4With(_A4RouteUi.Bind(Expected))
}

_A4RouteUi(Expected) {
	Calls := _A4RecordAll(Map("ui", GestureToggleOrFocusUI))
	_A4Stub(HotstringEditorShortcut_Run, (Open) => (Calls.Push("editor"), Open.Call()))
	_A4Routes(Expected, Calls)
}
Test("gesture routes: each window action opens its own window (gesture-routes)", _A4RouteWindowsUi)

_A4RouteScripts() {
	global ScriptInformation
	Saved := ScriptInformation
	ScriptInformation := Saved.Clone()
	ScriptInformation["PersonalTomlPath"] := "C:\a4\personal.toml"
	ScriptInformation["PersonalInfoTomlPath"] := "C:\a4\info.toml"
	try _A4With(_A4RouteScript)
	finally ScriptInformation := Saved
	AssertFalse(A_IsSuspended, "nothing was really paused")
}

_A4RouteScript() {
	global ScriptInformation, ConfigurationFile
	Calls := _A4RecordAll(Map("logs", OpenLogsFolder, "today", OpenTodayLog, "errors", OpenErrorLog,
		"pause", ToggleSuspend, "reload", ReloadPreservingSuspend, "save_reload", GestureSaveAndReload,
		"quit", ActivateExitApp, "spy", WindowSpy, "console", ConsoleWindow_Open, "open", GestureOpenIfExists,
		"shortcuts", GestureEditPersonalShortcuts, "info", LoggerInfo, "instant", GestureScreenshotInstant,
		"chatgpt", GestureOpenChatGpt, "color", GesturePickColor, "palette", HotstringPalette_Open,
		"emoji", EmojiPicker_Open,
		"activity", ToggleActivitySimulation, "downloads", OpenDownloads, "search", Search,
		"teleport", GestureTeleportMouse, "caps", ToggleCapsLock, "ocr", OcrCaptureAction,
		"plain", GesturePastePlain, "shell", GestureRunShellTarget, "predict", LLM_Menu_TriggerPrediction,
		"agent_selection", LLM_Agent_TriggerSelection, "agent_command", LLM_Agent_TriggerCommand,
		"agent_auto", LLM_Agent_ToggleAuto, "oneshot", OneShotShift, "capsword", ToggleCapsWord,
		"monitor", AltTabMonitor, "windows", AltTabAll))
	_A4Stub(Run, _A4Record.Bind(Calls, "run"))
	_A4Routes(Map(
		"open_logs_folder", "logs",
		MenuCommand.OPEN_TODAY_LOG, "today",
		MenuCommand.OPEN_ERROR_LOG, "errors",
		"script_pause_toggle", "pause",
		"script_reload", "info|Gestures|Reload requested by the script_reload action.;reload",
		"script_save_reload", "save_reload",
		"script_quit", "quit",
		"open_window_spy", "spy",
		"open_list_vars", "console|" . MenuCommand.LIST_VARS,
		"open_key_history", "console|" . MenuCommand.KEY_HISTORY), Calls)
	_A4Routes(Map(
		"open_script_source", "run|" . ShellRunner_SystemProgramCommand("notepad.exe", '"' . A_ScriptFullPath . '"'),
		"open_personal_shortcuts", "shortcuts",
		"open_personal_hotstrings", "open|" . ScriptInformation["PersonalTomlPath"],
		"open_personal_info", "open|" . ScriptInformation["PersonalInfoTomlPath"],
		"open_config", "open|" . (IsSet(ConfigurationFile) ? ConfigurationFile : ""),
		"screen_capture_instant", "instant",
		"open_chatgpt", "chatgpt",
		"pick_color", "color",
		"hotstring_palette", "palette",
		"emoji_picker", "emoji",
		"activity_simulation", "activity"), Calls)
	_A4Routes(Map(
		"open_downloads", "downloads",
		"copy_selected_path", "search",
		"open_file_manager", "shell|" . ShellRunner_SystemProgramCommand("explorer.exe") . "|open_file_manager",
		"open_system_settings", "shell|ms-settings:|open_system_settings",
		"teleport_mouse", "teleport",
		"toggle_capslock", "caps",
		"caps_lock", "caps",
		"ocr_screenshot", "ocr",
		"paste_plain", "plain",
		"llm_generate_prediction", "predict"), Calls)
	_A4Routes(Map(
		"llm_agent_selection", "agent_selection",
		"llm_agent_command", "agent_command",
		"llm_agent_auto_toggle", "agent_auto",
		"one_shot_shift", "oneshot",
		"caps_word", "capsword",
		"alt_tab_monitor", "monitor",
		"alt_tab_windows", "windows"), Calls)
}
Test("gesture routes: script, file and system actions (gesture-routes)", _A4RouteScripts)

; A driver that has no configuration file yet opens nothing.
_A4RouteNoConfig() {
	global ConfigurationFile, GESTURE_ACTIONS
	Held := IsSet(ConfigurationFile), Saved := Held ? ConfigurationFile : ""
	Calls := []
	try {
		ConfigurationFile := unset
		_A4Stub(GestureOpenIfExists, _A4Record.Bind(Calls, "open"))
		GESTURE_ACTIONS["open_config"].Fn.Call()
		AssertEqual("open|", _A4Join(Calls))
	} finally {
		_A4Unstub()
		if Held
			ConfigurationFile := Saved
	}
}
Test("gesture routes: without a configuration file none is named (gesture-routes)", _A4RouteNoConfig)

_A4RouteSequenceDefault() {
	Calls := []
	_A4With(_A4RouteSequence.Bind(Calls))
	AssertEqual("seq|x", _A4Join(Calls), "a sequence moves no caret unless said to")
}

_A4RouteSequence(Calls) {
	_A4Stub(SendFinalResult, _A4Record.Bind(Calls, "seq"))
	_GestureMakeSeqEmitter("x").Call()
}
Test("gesture routes: a sequence is sent as it is by default (gesture-routes)", _A4RouteSequenceDefault)

_A4RouteSystemBody() {
	Calls := []
	User32 := DllCall("GetModuleHandle", "Str", "user32", "Ptr")
	Lock := DllCall("GetProcAddress", "Ptr", User32, "AStr", "LockWorkStation", "Ptr")
	_A4Stub(MCGetPosStrict, (*) => Map("x", 11, "y", 22))
	_A4Stub(SpotlightMouseAt, _A4Record.Bind(Calls, "spotlight"))
	_A4Stub(_GestureMakeSystemRunner, (Id, Effect) => (Calls.Push("runner|" . Id . "|"
		. (Effect == GestureDisplayMirrorToggle)), () => Calls.Push("ran")))
	_A4Routes(Map("spotlight_mouse", "spotlight|11|22|5000", "display_mirror_toggle",
		"runner|display_mirror_toggle|1;ran"), Calls)
	_A4Stub(LLM_Tooltip_FireTabOrAccept, (Args) => Calls.Push("tab|" . Args.Length))
	_A4Routes(Map("tab", "tab|0"), Calls)
	_A4Stub(DllCall, _A4Record.Bind(Calls, "dll"))
	while Calls.Length
		Calls.Pop()
	GESTURE_ACTIONS["lock_screen"].Fn.Call()
	_A4Unstub()
	AssertEqual("dll|" . Lock, _A4Join(Calls), "the workstation is locked")
}
Test("gesture routes: spotlight, mirror, tab and lock (gesture-routes)", () => _A4With(_A4RouteSystemBody))

_A4RouteGenerated() {
	global LLM_PROFILE_BUILTIN_ORDER
	Expected := Map()
	for ProfileId in LLM_PROFILE_BUILTIN_ORDER
		Expected["llm_predict_" . ProfileId] := "preset|" . ProfileId . "|0"
	Assert(Expected.Count > 0, "there are built-in profiles")
	for ActionId, Step in LLM_ToneActions()
		Expected[ActionId] := "tone|" . Step.Direction . "|" . Step.Cycle
	for Id in ["sticky_ctrl", "sticky_cmd", "sticky_option", "sticky_cmd_shift", "sticky_cmd_option",
		"sticky_cmd_ctrl", "sticky_option_shift", "sticky_option_ctrl", "sticky_ctrl_shift",
		"sticky_cmd_option_shift", "sticky_cmd_option_ctrl", "sticky_cmd_shift_ctrl", "sticky_option_shift_ctrl",
		"sticky_hyper", "sticky_altgr", "sticky_altgr_shift"]
		Expected[Id] := "sticky|" . Id
	_A4With(() => _A4Routes(Expected, _A4RecordAll(Map("preset", LLM_Menu_TriggerPredictionWith,
		"tone", LLM_Tone_Trigger, "sticky", StickyModifier))))
}
Test("gesture routes: presets, tones and sticky modifiers (gesture-routes)", _A4RouteGenerated)

_A4RouteCases() {
	Expected := Map()
	for ActionId, Transform in GestureCaseTransforms()
		Expected[ActionId] := "transform|" . Transform.Name
	_A4With(_A4RouteCase.Bind(Expected))
	for Id, Transform in Map("selection_uppercase", TextCaseUpper,
		MenuCommand.SELECTION_LOWERCASE, TextCaseLower, "selection_titlecase", TextCaseTitle,
		MenuCommand.UPPERCASE_SELECTION, TextCaseToggleUpper, MenuCommand.TITLECASE_SELECTION, TextCaseToggleTitle)
		AssertTrue(GestureCaseTransforms()[Id] == Transform, Id)
	AssertEqual(5, GestureCaseTransforms().Count)
}

_A4RouteCase(Expected) {
	Calls := []
	_A4Stub(GestureTransformSelection, (Transform) => Calls.Push("transform|" . Transform.Name))
	_A4Routes(Expected, Calls)
}
Test("gesture routes: each case action applies its own transform (gesture-routes)", _A4RouteCases)

_A4RouteEmittersBody() {
	Calls := []
	_A4Stub(TextPressKey, (Key, Mods) => (Calls.Push("press|" . Key . "|" . Mods.Length), "sent"))
	_A4Stub(TerminalChordPress, (Id, Key, Mods) => (Calls.Push("chord|" . Id . "|" . Key), "chorded"))
	_A4Stub(SendFinalResult, _A4Record.Bind(Calls, "seq"))
	_A4Stub(CB_TryBeginOwnedTransaction, (Owner) => (Calls.Push("own|" . Owner), 7))
	_A4Stub(CB_EndOwnedTransaction, (Token) => Calls.Push("end|" . Token))
	Moving := Map("select_line", 1, "surround_parens", 1, "left_click", 1, "right_click", 1,
		"middle_click", 1, "double_click", 1)
	Expected := Map()
	for Id, Emit in GestureEmitActionsData() {
		if Emit.HasOwnProp("Seq")
			Expected[Id] := "seq|" . Emit.Seq . (Moving.Has(Id) ? "|0|1" : "")
		else if Id == "paste"
			Expected[Id] := "own|gesture_paste;chord|paste|v;end|7"
		else if Id == "copy" || Id == "cut"
			Expected[Id] := "chord|" . Id . "|" . Emit.Key
		else
			Expected[Id] := "press|" . Emit.Key . "|" . Emit.Mods.Length
		if !Emit.HasOwnProp("Seq") {
			AssertEqual(Emit.Key, GESTURE_ACTIONS[Id].Key, Id)
			AssertTrue(GESTURE_ACTIONS[Id].Mods == Emit.Mods || GESTURE_ACTIONS[Id].Mods.Length == Emit.Mods.Length, Id)
		}
	}
	for Id in Moving
		AssertTrue(Expected.Has(Id), Id . " is a catalogue sequence")
	_A4Routes(Expected, Calls)
}
Test("gesture routes: every catalogue keystroke is typed as declared (gesture-routes)",
	() => _A4With(_A4RouteEmittersBody))
