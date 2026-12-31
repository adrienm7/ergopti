; gestures/engine/actions.ahk

; ==============================================================================
; MODULE: Gesture Action Catalogue & Implementations
; DESCRIPTION:
; Mirrors macos/gestures/engine/actions.lua. Contains the complete gesture
; action registry (GESTURE_ACTIONS Map), all action implementation functions
; (GestureScreenshotInstant, GestureOpenConfiguredURL, etc.), the picker walk
; over the generated catalogue (GestureActionPickerItems, from
; _generated/action_catalogue.ahk), and the shared state used by the
; dispatcher (GestureAssignments, window-cycle tracker).
;
; Included by gestures/engine/init.ahk after the constants block.
; ==============================================================================

#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\core\lifecycle\engine\value_check.ahk

; Action registry — each action has a label and an execution function
global GESTURE_ACTIONS := Map(
		"run_program", { Fn: (BindingId := "") => ProgramActions_Run(BindingId) },
		"run_command", { Fn: (BindingId := "") => UserActions_RunCommand(BindingId) },
		"run_workflow", { Fn: (BindingId := "") => WorkflowsRunBinding(BindingId) },
		"menu_command", { Fn: (BindingId := "") => GestureRunMenuCommand(BindingId) },
		"open_path", { Fn: (BindingId := "") => UserActions_OpenPath(BindingId) },
		"none", {
				Fn: (*) => 0,
		},
		; --- Mouse ---
		"left_click_toggle", {
				Fn: (BindingId := "") => GestureToggleLeftClick(BindingId),
		},
		"right_click_toggle", {
				Fn: (BindingId := "") => GestureToggleRightClick(BindingId),
		},
		; --- Editing ---
		; --- Keys ---
		; Key and Mods name the keystroke an action types, so a tap-hold sends it
		; under the held modifiers (TapHoldEmitKeyTap, which still routes a Tab
		; through the LLM wrapper).
		"tab", {
				Fn: (*) => LLM_Tooltip_FireTabOrAccept([]),
				Key: "Tab",
				Mods: [],
		},
		; --- Tabs ---
		"tab_prev", {
				Fn: (*) => GestureSendShortcut("^+{Tab}"),
				Key: "Tab",
				Mods: ["Ctrl", "Shift"],
		},
		"tab_next", {
				Fn: (*) => GestureSendShortcut("^{Tab}"),
				Key: "Tab",
				Mods: ["Ctrl"],
		},
		; --- Browser navigation ---
		"nav_back", {
				Fn: (*) => GestureSendShortcut("!{Left}"),
				Key: "Left",
				Mods: ["Alt"],
		},
		"nav_forward", {
				Fn: (*) => GestureSendShortcut("!{Right}"),
				Key: "Right",
				Mods: ["Alt"],
		},
		; --- Windows & Desktops ---
		"win_prev", {
				Fn: (*) => GestureCycleWindows(False),
		},
		"win_next", {
				Fn: (*) => GestureCycleWindows(True),
		},
		"win_app_prev", {
				Fn: (*) => GestureCycleAppWindows(False),
		},
		"win_app_next", {
				Fn: (*) => GestureCycleAppWindows(True),
		},
		; desktop_prev / desktop_next are the catalogue's Ctrl+Win+Arrow rows,
		; which stop at the first and last desktop as Windows does; these two
		; wrap to the other end (gestures/adapters/virtual_desktops.ahk).
		"desktop_prev_wrap", {
				Fn: (*) => GestureDesktopNavigateWrap("prev"),
		},
		"desktop_next_wrap", {
				Fn: (*) => GestureDesktopNavigateWrap("next"),
		},
		; --- Cursor movement ---
		; --- Arrows ---
		; --- Selection ---
		; --- Media ---
		; --- System ---
		; Each capture target ships in two flavours: the *_clipboard variant
		; copies the image to the Windows clipboard for immediate paste into
		; the focused app, and the *_save variant writes a timestamped PNG
		; to %USERPROFILE%\Pictures\screenshots\. Defaults across the project
		; favour the clipboard variants because they keep the user inside
		; their current workflow without producing files they then have to
		; clean up.
		"screenshot_window_clipboard", {
				Fn: (*) => GestureScreenshotWindow("clipboard"),
		},
		"screenshot_window_save", {
				Fn: (*) => GestureScreenshotWindow("save"),
		},
		"screenshot_region_clipboard", {
				Fn: (*) => GestureScreenshotRegion("clipboard"),
		},
		"screenshot_region_save", {
				Fn: (*) => GestureScreenshotRegion("save"),
		},
		"screenshot_fullscreen_clipboard", {
				Fn: (*) => GestureScreenshotFullscreen("clipboard"),
		},
		"screenshot_fullscreen_save", {
				Fn: (*) => GestureScreenshotFullscreen("save"),
		},
		"lock_screen", {
				Fn: (*) => DllCall("LockWorkStation"),
		},
		; Deferred: Windows blanks the screens for a moment while it applies this.
		"display_mirror_toggle", {
				Fn: (*) => _GestureMakeSystemRunner("display_mirror_toggle", GestureDisplayMirrorToggle).Call(),
		},
		; --- UI windows ---
		; Each UI action toggles its window (actions.toml, group "UI"): closed or
		; hidden opens it, open but in the background raises it, open and focused
		; closes it.
		"open_metrics_typing", {
				Fn: (*) => GestureToggleOrFocusUI("metrics_typing"),
		},
		"open_metrics_apps", {
				Fn: (*) => GestureToggleOrFocusUI("metrics_apps"),
		},
		"open_hotstrings_editor", {
				; The text selected at the press starts a new hotstring.
				Fn: (*) => HotstringEditorShortcut_Run(() => GestureToggleOrFocusUI("hotstrings_editor")),
		},
		"open_paths_editor", {
				Fn: (*) => GestureToggleOrFocusUI("paths_editor"),
		},
		"open_hotstrings_settings", {
				Fn: (*) => GestureToggleOrFocusUI("hotstrings_settings"),
		},
		"open_layout_manager", {
				Fn: (*) => GestureToggleOrFocusUI(MenuCommand.LAYOUT_MANAGER),
		},
		"open_typing_trainer", {
				Fn: (*) => GestureToggleOrFocusUI(MenuCommand.TYPING_TRAINER),
		},
		"open_layer_editor", {
				Fn: (*) => GestureToggleOrFocusUI("studio_nav"),
		},
		"open_keyboard_map", {
				Fn: (*) => GestureToggleOrFocusUI(MenuCommand.KEYBOARD_MAP),
		},
		"open_model_browser", {
				Fn: (*) => GestureToggleOrFocusUI("model_browser"),
		},
		"open_changelog", {
				Fn: (*) => GestureToggleOrFocusUI("changelog"),
		},
		"open_healthcheck", {
				Fn: (*) => GestureToggleOrFocusUI(MenuCommand.HEALTHCHECK),
		},
		; --- User files ---
		"open_script_source", {
				Fn: (*) => Run(ShellRunner_SystemProgramCommand("notepad.exe", '"' . A_ScriptFullPath . '"')),
		},
		"open_personal_shortcuts", {
				Fn: (*) => GestureEditPersonalShortcuts(),
		},
		"open_personal_hotstrings", {
				Fn: (*) => GestureOpenIfExists(ScriptInformation["PersonalTomlPath"]),
		},
		"open_personal_info", {
				Fn: (*) => GestureOpenIfExists(ScriptInformation["PersonalInfoTomlPath"]),
		},
		"open_config", {
				Fn: (*) => GestureOpenIfExists(IsSet(ConfigurationFile) ? ConfigurationFile : ""),
		},
		"open_logs_folder", {
				Fn: (*) => OpenLogsFolder(),
		},
		MenuCommand.OPEN_TODAY_LOG, {
				Fn: (*) => OpenTodayLog(),
		},
		MenuCommand.OPEN_ERROR_LOG, {
				Fn: (*) => OpenErrorLog(),
		},
		; --- Script management ---
		"script_pause_toggle", {
				Fn: (*) => ToggleSuspend(),
		},
		"script_reload", {
				Fn: (*) => (LoggerInfo("Gestures", "Reload requested by the script_reload action."), ReloadPreservingSuspend()),
		},
		"script_save_reload", {
				Fn: (*) => GestureSaveAndReload(),
		},
		"script_quit", {
				Fn: (*) => ActivateExitApp(),
		},
		; --- Debug (AHK only — Hammerspoon Console covers the three) ---
		"open_window_spy", {
				Fn: (*) => WindowSpy(),
		},
		"open_list_vars", {
				Fn: (*) => ConsoleWindow_Open(MenuCommand.LIST_VARS),
		},
		"open_key_history", {
				Fn: (*) => ConsoleWindow_Open(MenuCommand.KEY_HISTORY),
		},
		; --- Advanced system actions ---
		"screen_capture_instant", {
				Fn: (*) => GestureScreenshotInstant(),
		},
		"open_url", {
				Fn: (BindingId := "") => GestureOpenConfiguredURL(BindingId),
		},
		"open_chatgpt", {
				Fn: (*) => GestureOpenChatGpt(),
		},
		"pick_color", {
				Fn: (*) => GesturePickColor(),
		},
		"take_note", {
				Fn: (BindingId := "") => GestureTakeNote(BindingId),
		},
		"hotstring_palette", {
				Fn: (*) => HotstringPalette_Open(),
		},
		"emoji_picker", {
				Fn: (*) => EmojiPicker_Open(),
		},
		"learned_words", {
				Fn: (*) => LearnedWords_OpenWindow(),
		},
		"widgets", {
				Fn: (*) => WidgetWindow_Open(),
		},
		"widgets_toggle", {
				Fn: (*) => WidgetDesk_Toggle(),
		},
		"gif_search", {
				Fn: (*) => GifSearch_OpenWindow(),
		},
		"leave_text_alone", {
				Fn: (*) => QuietTyping_Toggle(),
		},
		"emulated_layout_next", { Fn: (*) => EmulationSwitch_Run("next") },
		"emulated_layout_previous", { Fn: (*) => EmulationSwitch_Run("previous") },
		"emulated_layout_last", { Fn: (*) => EmulationSwitch_Run("last") },
		"emulated_layout_choose", { Fn: (BindingId := "") => EmulationSwitch_RunBinding(BindingId) },
		"clipboard_history", {
				Fn: (*) => ClipboardHistory_Open(),
		},
		"activity_simulation", {
				Fn: (*) => (
						IsSet(ToggleActivitySimulation) ? ToggleActivitySimulation() : LoggerWarn("gestures", "Activity Simulation is disabled in shortcuts config.")
				),
		},
		"search_web", {
				Fn: (BindingId := "") => GestureSearchWeb(BindingId),
		},
		"wrap_selection", {
				Fn: (BindingId := "") => GestureWrapSelection(BindingId),
		},
		"send_text", {
				Fn: (BindingId := "") => GestureSendKeys("send_text", BindingId),
		},
		"send_key", {
				Fn: (BindingId := "") => GestureSendKeys("send_key", BindingId),
		},
		"send_shortcut", {
				Fn: (BindingId := "") => GestureSendKeys("send_shortcut", BindingId),
		},
		; The Win+D and Win+S shortcuts' own functions (shortcuts/engine/win.ahk),
		; so a gesture and the fixed shortcut cannot drift apart.
		"open_downloads", {
				Fn: (*) => OpenDownloads(),
		},
		"copy_selected_path", {
				Fn: (*) => Search(),
		},
		"open_file_manager", {
				Fn: (*) => GestureRunShellTarget(ShellRunner_SystemProgramCommand("explorer.exe"), "open_file_manager"),
		},
		"open_system_settings", {
				Fn: (*) => GestureRunShellTarget("ms-settings:", "open_system_settings"),
		},
		"teleport_mouse", {
				Fn: (*) => GestureTeleportMouse(),
		},
		"spotlight_mouse", {
				Fn: (*) => (SpotlightPoint := MCGetPosStrict(), SpotlightMouseAt(SpotlightPoint["x"], SpotlightPoint["y"], 5000)),
		},
		"toggle_capslock", {
				Fn: (*) => ToggleCapsLock(),
		},
		; « Capture → texte » (Ctrl+O): a drawn region read by Windows.Media.Ocr.
		"ocr_screenshot", {
				Fn: (*) => OcrCaptureAction(),
		},
		"paste_plain", {
				Fn: (*) => GesturePastePlain(),
		},
		; --- AI ---
		; The manual prediction trigger; it logs and shows every refusal itself.
		; The binding id is not forwarded: its only parameter is a test seam.
		"llm_generate_prediction", {
				Fn: (*) => LLM_Menu_TriggerPrediction(),
		},
		; The same request with the prompt (and count) the binding names; the
		; llm_predict_<profile> presets are registered below the Map.
		"llm_prompt_prediction", {
				Fn: (BindingId := "") => GesturePromptPrediction(BindingId),
		},
		; Live mode on with the prompt (and count) the binding names, or off.
		"llm_live_prompt_toggle", {
				Fn: (BindingId := "") => GestureLivePromptToggle(BindingId),
		},
		; The selection translated into the language the binding names.
		"llm_translate_context", { Fn: GestureTranslateContext },
		"llm_translate_selection", {
				Fn: (BindingId := "") => GestureTranslateSelection(BindingId),
		},
		; The AI agent: actions proposed for the selection or for a typed
		; command, and its automatic mode switched on or back to "on action".
		; Each shows its own refusals.
		"llm_agent_selection", {
				Fn: (*) => LLM_Agent_TriggerSelection(),
		},
		"llm_agent_command", {
				Fn: (*) => LLM_Agent_TriggerCommand(),
		},
		"llm_agent_auto_toggle", {
				Fn: (*) => LLM_Agent_ToggleAuto(),
		},
		; --- Tap-hold tap actions (exposed here so the tap picker can list them) ---
		; These are dispatched by the tap-hold runtime directly; the Fn below fires
		; when the action is triggered via a gesture slot instead.
		"one_shot_shift", {
				Fn: (*) => OneShotShift(),
		},
		"caps_word", {
				Fn: (*) => ToggleCapsWord(),
		},
		"alt_tab_monitor", {
				Fn: (*) => AltTabMonitor(),
		},
		"alt_tab_windows", {
				Fn: (*) => AltTabAll(),
		},
		"caps_lock", {
				Fn: (*) => ToggleCapsLock(),
		},
)

; ── Actions the shared catalogue fully describes ────────────────────────────
;
; 62 entries used to be written out above, each one spelling a key and its
; modifiers into a lambda — `copy` as TextPressKey("c", ["Ctrl"]), and the same
; fact spelled again in the macOS and Linux registries. Three copies of one
; thing, where a wrong copy is invisible: a `copy` action that sends Ctrl+X is
; not a crash and not a failing test.
;
; They now come from common/shortcuts/data/actions/actions.toml through
; _generated/gesture_emit_actions.ahk. Registered HERE, at static-init: a
; handler built by anything deferred off the boot path would open a window in
; which a gesture fires and finds nothing registered.
; A synthetic Home or End is invisible to the prefix watcher's InputHook, so the
; hotstring buffers must be told the caret moved: otherwise the next expansion
; backspaces over the selected line instead of its own trigger. So is a synthetic
; click, which the mouse hook skips as the driver's own.
global GESTURE_CARET_MOVING_EMITS := Map("select_line", true, "surround_parens", true,
		"left_click", true, "right_click", true, "middle_click", true, "double_click", true)
for _EmitId, _Emit in GestureEmitActionsData() {
		if _Emit.HasOwnProp("Seq") {
				; Raw send sequence — no portable key/modifier form exists for it.
				GESTURE_ACTIONS[_EmitId] := { Fn: _GestureMakeSeqEmitter(_Emit.Seq, GESTURE_CARET_MOVING_EMITS.Has(_EmitId)) }
		} else {
				GESTURE_ACTIONS[_EmitId] := { Fn: _GestureMakeKeyEmitter(_Emit.Key, _Emit.Mods, _EmitId),
						Key: _Emit.Key, Mods: _Emit.Mods }
		}
}

; ── One ready-made prompt action per built-in profile ──────────────────────
;
; llm_predict_<id> is llm_prompt_prediction with that built-in profile and the
; AI menu's count. Registered from LLM_PROFILE_BUILTIN_ORDER, the driver's list
; of the built-ins in common/ai/data/profiles.json, so a new built-in gets
; its action with no second list to update; the catalogue parity test fails if
; the generated catalogue and this registry ever disagree.
for _PresetProfileId in LLM_PROFILE_BUILTIN_ORDER {
		GESTURE_ACTIONS["llm_predict_" . _PresetProfileId] := { Fn: _GestureMakePromptPresetRunner(_PresetProfileId) }
}

; ── The tone ladder on the selection ────────────────────────────────────────
;
; llm_tone_more_formal / _familiar and their _cycle variants, one per
; direction x cycle entry of LLM_ToneActions (ai/engine/prediction/tone_action.ahk).
for _ToneActionId, _ToneStep in LLM_ToneActions() {
		GESTURE_ACTIONS[_ToneActionId] := { Fn: _GestureMakeToneRunner(_ToneStep.Direction, _ToneStep.Cycle) }
}

; ── Answering what is on the screen ────────────────────────────────────────
;
; llm_screen_region, llm_screen_full and llm_screen_error, one per entry of
; LLM_VisionActions (ai/engine/prediction/vision_action.ahk); the binding's llm_vision
; parameter names the vision backend.
for _VisionActionId, _VisionKind in LLM_VisionActions() {
		GESTURE_ACTIONS[_VisionActionId] := { Fn: _GestureMakeVisionRunner(_VisionActionId) }
}

; Every persisted gesture action must name the live catalogue.  The empty
; sentinel is exclusive to tap-hold, where it means native key passthrough.
GestureActionIsAssignable(ActionName, AllowNative := false) {
		global GESTURE_ACTIONS
		if !(ActionName is String)
				return false
		if (AllowNative && ActionName == "")
				return true
		return GESTURE_ACTIONS.Has(ActionName)
}

; Built in helper functions rather than inline: a closure created inside a loop
; captures the LOOP VARIABLE, so every handler would end up emitting whatever
; the last iteration happened to leave there. Passing the values as parameters
; gives each closure its own copy.
_GestureMakeKeyEmitter(Key, Mods, ActionId) {
		; A terminal takes Copy, Cut and Paste by other keys (terminal_chords.ahk).
		if ActionId == "paste"
				return (*) => _GestureWithPasteAdmission(TerminalChordPress.Bind(ActionId, Key, Mods))
		if ActionId == "copy" || ActionId == "cut"
				return (*) => TerminalChordPress(ActionId, Key, Mods)
		return (*) => TextPressKey(Key, Mods)
}

; A catalogue paste must not consume a selection capture's clear or another
; producer's temporary text. Keep the lease only through the actual emission;
; there is no snapshot or mutation, and user-paste observation stays enabled.
_GestureWithPasteAdmission(EmitFn) {
		OwnerToken := CB_TryBeginOwnedTransaction("gesture_paste")
		if !OwnerToken {
				try LoggerWarn("gestures", "Paste refused while another clipboard transaction is active.")
				return false
		}
		try return EmitFn.Call()
		finally CB_EndOwnedTransaction(OwnerToken)
}

_GestureMakeSeqEmitter(Seq, MovesCaret := false) {
		return MovesCaret ? (*) => SendFinalResult(Seq, false, true) : (*) => SendFinalResult(Seq)
}

; Same reason: the profile id arrives as a parameter, so each preset keeps its own.
_GestureMakePromptPresetRunner(ProfileId) {
		return (*) => LLM_Menu_TriggerPredictionWith(ProfileId, 0)
}

; Same reason: the direction and the cycle flag arrive as parameters.
_GestureMakeToneRunner(Direction, Cycle) {
		return (*) => LLM_Tone_Trigger(Direction, Cycle)
}

; Same reason: the action id arrives as a parameter.
_GestureMakeVisionRunner(ActionId) {
		return (BindingId := "") => GestureScreenVision(ActionId, BindingId)
}


; Returns the translated label for a gesture action, through the label key the
; generated catalogue declares for it. Returns the raw action name when the key
; is absent — labels are not hardcoded in GESTURE_ACTIONS, so the locale is the
; single source of truth, and test-action-catalogue-codegen.cjs fails on a
; catalogue label key missing from any locale.
_GestureActionLabel(Name) {
	global GESTURE_MODIFIER_ACTION_PARTS, GESTURE_ACTION_CATALOGUE
	if GESTURE_MODIFIER_ACTION_PARTS.Has(Name) {
		Parts := GESTURE_MODIFIER_ACTION_PARTS[Name]
		return KeyNameChordLabel(Parts.Modifiers, Parts.KeyDef)
	}
	Key := (IsSet(GESTURE_ACTION_CATALOGUE) && GESTURE_ACTION_CATALOGUE.Actions.Has(Name))
		? GESTURE_ACTION_CATALOGUE.Actions[Name].LabelKey
		: "sg_actions." . Name
	Translated := t(Key)
	; t() returns the raw key when no translation is found — treat that as a miss
	if (Translated == Key)
		return Name
	; A sticky label is a template its modifiers fill from the key name table
	; (« 📌 {1} rémanents »), Cmd being Win and Option Alt. It used to spell
	; macOS's English names and swap two of them. sticky_hyper is named by its
	; own word. Port of common/shortcuts/engine/actions/sticky_label.lua.
	if (InStr(Name, "sticky_") == 1) && (Name != "sticky_hyper")
		return KeyNameFill(Key, KeyNameModifiersLabel(StickyModifierNames(Name)))
	return Translated
}


for _StickyId in ["sticky_ctrl", "sticky_cmd", "sticky_option", "sticky_cmd_shift", "sticky_cmd_option",
		"sticky_cmd_ctrl", "sticky_option_shift", "sticky_option_ctrl", "sticky_ctrl_shift", "sticky_cmd_option_shift",
		"sticky_cmd_option_ctrl", "sticky_cmd_shift_ctrl", "sticky_option_shift_ctrl", "sticky_hyper", "sticky_altgr",
		"sticky_altgr_shift"]
	GESTURE_ACTIONS[_StickyId] := { Fn: _GestureMakeStickyRunner(_StickyId) }

; The remap layer that owns the capture loads after this module.
_GestureMakeStickyRunner(ActionId) {
	return (*) => StickyModifier(ActionId)
}

; --- Advanced system action implementations ---

GestureScreenshotInstant() {
		; Gesture callbacks use the driver's message thread too.  Contain window,
		; filesystem, and shell errors and never present a modal dialog from here.
		try {
				WinGetPos(&WX, &WY, &WW, &WH, "A")
				if (WW = 0 or WH = 0) {
						try NotifierSend(t("shortcuts.no_active_window"), Map("title", t("shortcuts.screenshot_title"), "level", "error"))
						return
				}
				FilePath := GestureScreenshotPath()
				; Route through the hardened shared capture path instead of an inline
				; fire-and-forget PowerShell block. GestureCaptureRegion escapes the path for
				; PowerShell (a USERPROFILE containing an apostrophe used to break the inline
				; single-quoted save call and kill the worker silently), polls the postcondition
				; with a deadline, fails closed while suspended, and reports success ONLY once
				; the file actually exists — the old code announced "saved" before the worker
				; had even run, so a failed capture still claimed success.
				LoggerStart("gestures", "Capturing screen to '{1}'…", FilePath)
				GestureCaptureRegion(WX, WY, WW, WH, "save", FilePath, GestureScreenshotComplete.Bind("Instant", "save", FilePath))
		} catch as Err {
				LoggerError("gestures", "GestureScreenshotInstant launch failed: {1}", Err.Message)
				try NotifierSend(t("notify.screenshot_start_failed"), Map("level", "error"))
		}
}

; Runs the llm_prompt_prediction action of one binding: its stored value names
; the prompt and, optionally, the count. The value is re-validated here, since
; the configuration file can be edited by hand; the prompt's existence is the
; trigger's check, which shows the unknown-prompt notice.
; @param {String} BindingId The binding whose parameter to read.
; @param {Func} FireFn Test seam forwarded to LLM_Menu_TriggerPredictionWith.
; @returns {Boolean} True when a prediction was requested.
GesturePromptPrediction(BindingId := "", FireFn := 0) {
		Value := GestureGetActionParameter(BindingId, "llm_prompt_prediction")
		Parsed := LLM_PromptAction_Parse(Value, &Reason)
		if !(Parsed is Map) {
				LoggerWarn("gestures", "llm_prompt_prediction ignored for binding '{1}': {2}.", BindingId, Reason)
				return false
		}
		return LLM_Menu_TriggerPredictionWith(Parsed["profile_id"],
				Parsed.Get(ConfigLeaf.NUM_PREDICTIONS, 0), FireFn, Parsed.Get("translation_target", ""))
}

; Runs the llm_live_prompt_toggle action of one binding. While live mode is on,
; any toggle binding turns it off, whatever it names, even a value no longer
; valid: the user must always be able to leave. Otherwise the stored value is
; re-validated like llm_prompt_prediction's and names the prompt and count.
; @param {String} BindingId The binding whose parameter to read.
; @returns {Boolean} True when live mode changed state.
GestureLivePromptToggle(BindingId := "") {
		if LLM_Engine_LiveIsActive()
				return LLM_Menu_StopLiveMode()
		Value := GestureGetActionParameter(BindingId, "llm_live_prompt_toggle")
		Parsed := LLM_PromptAction_Parse(Value, &Reason)
		if !(Parsed is Map) {
				LoggerWarn("gestures", "llm_live_prompt_toggle ignored for binding '{1}': {2}.", BindingId, Reason)
				return false
		}
		return LLM_Menu_ToggleLiveMode(Parsed["profile_id"], Parsed.Get(ConfigLeaf.NUM_PREDICTIONS, 0),
				Parsed.Get("translation_target", ""))
}

; Runs a screen action of one binding: its stored value names the vision
; backend, validated and resolved by the trigger, which shows every refusal.
; @param {String} ActionId llm_screen_region, llm_screen_full or llm_screen_error.
; @param {String} BindingId The binding whose parameter to read.
; @returns {Boolean} True when the capture started.
GestureScreenVision(ActionId, BindingId := "") {
		return LLM_Vision_Trigger(LLM_VisionActions()[ActionId],
				GestureGetActionParameter(BindingId, ActionId), LLM_Vision_AnswersKey(ActionId))
}

; Runs the llm_translate_selection action of one binding: its stored value
; names the target language, validated by the trigger after the refusals it
; shares with llm_generate_prediction.
; @param {String} BindingId The binding whose parameter to read.
; @returns {Boolean} True when the selection capture started.
GestureTranslateContext(BindingId := "", FireFn := 0) {
	Value := GestureGetActionParameter(BindingId, "llm_translate_context")
	if !LLM_Translate_IsValid(Value)
		return false
	return LLM_Menu_TriggerPredictionWith("translate", 1, FireFn, Value)
}

GestureTranslateSelection(BindingId := "") {
		return LLM_Translate_Trigger(GestureGetActionParameter(BindingId, "llm_translate_selection"))
}

; Runs the tray row a binding names (menu/engine/item_ref.ahk): exactly
; what a click on it does, through the same dispatch.
GestureRunMenuCommand(BindingId := "") {
		Reference := GestureGetActionParameter(BindingId, "menu_command")
		ErrorText := ""
		if !GestureValidateActionParameter("menu_command", Reference, &ErrorText) {
				LoggerWarn("gestures", "menu_command ignored for binding '{1}': {2}", BindingId, ErrorText)
				return false
		}
		return MenuItemRef_Run(Reference)
}

GestureOpenConfiguredURL(BindingId := "") {
		URL := GestureGetActionParameter(BindingId, "open_url")
		ErrorText := ""
		if !GestureValidateActionParameter("open_url", URL, &ErrorText) {
				LoggerWarn("gestures", "open_url ignored for binding '{1}': {2}", BindingId, ErrorText)
				return
		}
		; URL validation proves shape, not launchability: shell associations and
		; policy may still reject it.  Keep that OS failure inside the gesture
		; callback so it cannot reach the keyboard driver's global error handler.
		try Run(URL)
		catch as Err {
				LoggerError("gestures", "open_url launch failed for binding '{1}': {2}", BindingId, Err.Message)
				try NotifierSend(t("notify.open_url_failed"), Map("level", "error"))
		}
}

; Opens the configured ChatGPT link (shortcuts.chatgpt_url), which the manifest
; declares for every driver. A configured URL is external input and Run() can
; throw: this is a hook callback, so the failure stays here with visible,
; nonblocking feedback.
GestureOpenChatGpt() {
		global Features
		try {
				; A link its shared value schema declaration refuses never reaches Run.
				Link := ValueCheckRequire(ConfigKey.SHORTCUTS_CHATGPT_URL,
						Features["shortcuts"][ConfigLeaf.CHATGPT_URL])
				Run(Link)
		} catch as Err {
				LoggerError("gestures", "open_chatgpt failed: {1}", Err.Message)
				try NotifierSend(t("notify.open_gpt_failed"), Map("level", "error"))
		}
}

; Opens a shell target (an executable or a URI such as ms-settings:). A refusal
; stays inside the gesture callback and is logged, never escalated to the
; driver's global error handler.
; @param {String} Target
; @param {String} ActionName For the log line.
GestureRunShellTarget(Target, ActionName) {
		try Run(Target)
		catch as Err
				LoggerError("gestures", "{1} could not open '{2}': {3}", ActionName, Target, Err.Message)
}

GesturePickColor() {
		; Gesture callbacks share the driver's single message thread.  Do not let
		; a PixelGetColor/clipboard failure escape or a blocking dialog stall input.
		try {
				MouseGetPos(&MouseX, &MouseY)
				HexColor := "#" . StrLower(SubStr(PixelGetColor(MouseX, MouseY, "RGB"), 3))
				if !CB_Write(HexColor)
						throw Error("clipboard write failed")
				NotifierSend(HexColor, 0)
		} catch as Err {
				LoggerError("gestures", "GesturePickColor failed: {1}", Err.Message)
				NotifierSend(t("notify.color_copy_failed"), Map("level", "error"))
		}
}

; A keyboard binding starts the note on a fresh line, as the Win+N shortcut always
; did; a gesture keeps its historical no-newline behaviour. Every blocking or OS
; step belongs to the same job.
; @param {String} BindingId The binding that fired.
GestureTakeNote(BindingId := "") {
		return _TakeNoteQueueFromFeatures(SubStr(BindingId, 1, 10) == "keyboard__")
}



GestureSearchWeb(BindingId := "") {
		EngineQuery := GestureGetActionParameter(BindingId, "search_web")
		ErrorText := ""
		if !GestureValidateActionParameter("search_web", EngineQuery, &ErrorText) {
				LoggerWarn("gestures", "search_web ignored for binding '{1}': {2}", BindingId, ErrorText)
				return
		}
		GetSelectionAsync((Text) => _GestureSearchWebSelectionReady(Text, EngineQuery))
}

_GestureSearchWebSelectionReady(Text, EngineQuery) {
		SelectedText := Trim(Text)
		if (SelectedText = "")
				return
		SelectedText := StrReplace(SelectedText, "`r`n", " ")
		try Run(StrReplace(EngineQuery, "%s", UriEncode(SelectedText)))
		catch as Err {
				try LoggerError("gestures", "search_web launch failed: {1}", Err.Message)
		}
}

GestureTeleportMouse() {
		Monitors := []
		Count := MonitorGetCount()
		loop Count {
				MonitorGet(A_Index, &Left, &Top, &Right, &Bottom)
				Monitors.Push({Left: Left, Top: Top, Right: Right, Bottom: Bottom})
		}
		if (Count < 2) {
				Ui_MsgBox(t("shortcuts.no_other_monitor"))
				return
		}
		Point := MCGetPosStrict()
		CurX := Point["x"], CurY := Point["y"]
		CurrentIndex := 1
		for I, Mon in Monitors {
				if (CurX >= Mon.Left and CurX < Mon.Right and CurY >= Mon.Top and CurY < Mon.Bottom) {
						CurrentIndex := I
						break
				}
		}
		NextIndex := (Mod(CurrentIndex, Count) + 1)
		Target := Monitors[NextIndex]
		TargetX := Target.Left + (Target.Right - Target.Left) // 2
		TargetY := Target.Top + (Target.Bottom - Target.Top) // 2
		MCSetPos(TargetX, TargetY)
		SpotlightMouseAt(TargetX, TargetY, 3000)
}

; DISPLAYCONFIG_TOPOLOGY_ID (wingdi.h), the same bits as the SDC_TOPOLOGY_* flags.
global GESTURE_DISPLAY_TOPOLOGY_INTERNAL := 0x1
global GESTURE_DISPLAY_TOPOLOGY_CLONE := 0x2
global GESTURE_DISPLAY_TOPOLOGY_EXTEND := 0x4
global GESTURE_DISPLAY_TOPOLOGY_EXTERNAL := 0x8
; What the toggle left, restored on the way back; 0 when it mirrored nothing.
global _GestureMirrorPriorTopology := 0

; Mirrors the displays, or goes back to what they did before. A mirror this run
; did not start (Win+P, or a driver restarted since) has no remembered topology
; and leaves for Extend, the arrangement mirroring is normally left for.
; @param {Object} Sys The SystemControl it acts through (a double in tests).
; @returns {Boolean} Whether a topology was applied.
; @throws {OSError} When Windows refuses to read or apply a topology.
GestureDisplayMirrorToggle(Sys := 0) {
		global _GestureMirrorPriorTopology, GESTURE_DISPLAY_TOPOLOGY_INTERNAL, GESTURE_DISPLAY_TOPOLOGY_CLONE
		global GESTURE_DISPLAY_TOPOLOGY_EXTEND, GESTURE_DISPLAY_TOPOLOGY_EXTERNAL
		global _LifecycleLatestTransition
		Transition := _LifecycleLatestTransition
		if A_IsSuspended
				return false
		Sys := _GestureSys(Sys)
		Count := Sys.ConnectedDisplayCount()
		if A_IsSuspended || Transition != _LifecycleLatestTransition
				return false
		if (Count < 2) {
				LoggerInfo("gestures", "display_mirror_toggle: one display is connected, nothing to mirror.")
				Sys.Notify(t("shortcuts.no_other_monitor"))
				return false
		}
		Current := Sys.DisplayTopology()
		; Both native reads can yield to a complete suspend/resume transition.
		if A_IsSuspended || Transition != _LifecycleLatestTransition
				return false
		if (Current = GESTURE_DISPLAY_TOPOLOGY_CLONE)
				Target := _GestureMirrorPriorTopology ? _GestureMirrorPriorTopology : GESTURE_DISPLAY_TOPOLOGY_EXTEND
		else if (Current = GESTURE_DISPLAY_TOPOLOGY_INTERNAL || Current = GESTURE_DISPLAY_TOPOLOGY_EXTEND
				|| Current = GESTURE_DISPLAY_TOPOLOGY_EXTERNAL)
				Target := GESTURE_DISPLAY_TOPOLOGY_CLONE
		else
				throw ValueError("Windows reports an unknown display topology.", -1, Current)
		Status := Sys.ApplyDisplayTopology(Target)
		if (Status != 0)
				throw OSError(Status, "SetDisplayConfig")
		_GestureMirrorPriorTopology := (Target = GESTURE_DISPLAY_TOPOLOGY_CLONE) ? Current : 0
		LoggerInfo("gestures", "display_mirror_toggle: topology {1} replaced {2}.", Target, Current)
		return true
}

; Case action id -> the pure transform it applies to the selection
; (hotstrings/engine/text_case.ahk). The registry below and the shared-corpus replay
; (tests/unit/shortcuts/engine/test_text_case_vectors.ahk) both read this map, so an id cannot be
; tested against one transform and run another.
; @returns {Map}
GestureCaseTransforms() {
		static Transforms := Map(
				"selection_uppercase", TextCaseUpper,
				MenuCommand.SELECTION_LOWERCASE, TextCaseLower,
				"selection_titlecase", TextCaseTitle,
				MenuCommand.UPPERCASE_SELECTION, TextCaseToggleUpper,
				MenuCommand.TITLECASE_SELECTION, TextCaseToggleTitle,
		)
		return Transforms
}

; Captures the selection, applies Transform and pastes the result over it. The
; Win+U / Win+W shortcuts go through here too.
; @param {Func} Transform String -> String.
GestureTransformSelection(Transform) {
		EntryCritical := Critical("On")
		try {
				Owner := TapHoldNewOwner()
				InputGeneration := KS_GetPhysicalInputGeneration()
				ExpectedTarget := _SendInstantCaptureTarget()
		} finally Critical(EntryCritical)
		if !(ExpectedTarget is Map)
				return false
		ExpectedTarget["admission"] := () => !A_IsSuspended && TapHoldOwnerCurrent(Owner)
				&& KS_GetPhysicalInputGeneration() == InputGeneration
		if !_SendInstantTargetCurrent(ExpectedTarget)
				return false
		return GetSelectionAsync((Text) => _GestureSendTransformedSelection(Text, Transform, ExpectedTarget))
}

_GestureSendTransformedSelection(Text, Transform, ExpectedTarget := unset) {
		; No-op on an empty/failed capture: async cancellation must never turn into
		; a stale SendInstant paste.
		if (Text = "")
				return
		if !IsSet(ExpectedTarget)
				ExpectedTarget := _SendInstantCaptureTarget()
		if !_SendInstantTargetCurrent(ExpectedTarget)
				return
		SyntheticOwner := 0
		try SyntheticOwner := KL_MarkSynthetic("case-transform")
		try {
				SendInstant(Transform.Call(Text), "", ExpectedTarget)
				SetTimer((*) => KL_ClearSynthetic(SyntheticOwner), -TimingsGet("gestures", "synthetic_clear_ms"))
		} catch {
				KL_ClearSynthetic(SyntheticOwner)
				throw
		}
}

; Built in a helper rather than inline, so each registered closure captures its
; own transform instead of the loop variable.
_GestureMakeCaseAction(Transform) {
		return (*) => GestureTransformSelection(Transform)
}

for _CaseActionId, _CaseTransform in GestureCaseTransforms()
		GESTURE_ACTIONS[_CaseActionId] := { Fn: _GestureMakeCaseAction(_CaseTransform) }

; The pair a wrap_selection parameter names, resolved against the built-in
; catalogue (_WS_BUILTIN_PAIRS, loaded from common/keyboard/data/wrap_symbols/wrap_symbols.json).
; @param {String} Value The stored parameter.
; @returns {Map|String} Map("left", ..., "right", ...), or "" when it names none.
GestureWrapPairFor(Value) {
		global _WS_BUILTIN_PAIRS
		return WrapPairParse(Value, _WS_BUILTIN_PAIRS)
}

; The transform wrap_selection applies for one binding: its own stored pair
; around the selection. "" when the binding stores no valid pair.
; @param {String} BindingId
; @returns {Func|String}
GestureWrapSelectionTransform(BindingId) {
		Pair := GestureWrapPairFor(GestureGetActionParameter(BindingId, "wrap_selection"))
		if !(Pair is Map)
				return ""
		return _GestureMakeWrapTransform(Pair["left"], Pair["right"])
}

_GestureMakeWrapTransform(Left, Right) {
		return (Text) => Left . Text . Right
}

; Wraps the selection with the binding's pair. Nothing selected: nothing is
; typed (the capture returns "" and the paste is skipped).
GestureWrapSelection(BindingId := "") {
		Transform := GestureWrapSelectionTransform(BindingId)
		if !(Transform is Func) {
				LoggerWarn("gestures", "wrap_selection ignored for binding '{1}': no valid pair is stored.", BindingId)
				return
		}
		GestureTransformSelection(Transform)
}

; Types the binding's text, or presses its key or shortcut (send_text, send_key,
; send_shortcut). The gesture's own Ctrl+Win+Shift carrier is released first, as
; for every shortcut a gesture sends, so it cannot join the chord.
; @param {String} ActionName send_text, send_key or send_shortcut.
; @param {String} BindingId The binding whose parameter holds the value.
; @returns {Boolean} True when the input was sent.
GestureSendKeys(ActionName, BindingId := "") {
		Kind := GestureActionParameterSpec(ActionName)
		Parsed := SendKeysParse(Kind, GestureGetActionParameter(BindingId, ActionName))
		if !(Parsed is Map) {
				LoggerWarn("gestures", "{1} ignored for binding '{2}': no valid value is stored.", ActionName, BindingId)
				return false
		}
		if !GestureReleaseOwnedCarrierModifiers()
				return false
		if !SendKeysEmit(Kind, Parsed) {
				LoggerError("gestures", "{1} for binding '{2}' was not sent.", ActionName, BindingId)
				return false
		}
		; The length of a text, never the text: it is the user's own and may be private.
		LoggerDebug("gestures", "{1} for binding '{2}' sent {3}.", ActionName, BindingId,
				(Kind == "text") ? StrLen(Parsed["text"]) . " character(s)" : Parsed["canonical"])
		return true
}

; The paste chord of GesturePastePlain, sent only while its target is current.
; Critical keeps the check and the injection one step.
_GesturePastePlainSend(Target, Keys) {
		PreviousCritical := Critical("On")
		try {
				; The target pastes with its own single open, which a reader still
				; holding the lock would make fail. The wait yields: the target
				; check follows it.
				if !CB_AwaitPasteReaders() {
						try LoggerWarn("gestures", "Plain paste refused: a clipboard reader kept the lock ({1}).",
								CB_DescribeClipboardHolder()["summary"])
						return false
				}
				if !_SendInstantTargetCurrent(Target) {
						try LoggerInfo("gestures", "Plain paste refused: the target or the input changed before the paste.")
						return false
				}
				return SendFinalResult(Keys)
		} finally Critical(PreviousCritical)
}

; Deferred clipboard restore for GesturePastePlain. Runs on a negative-delay
; SetTimer so the synthetic ^v has already consumed the coerced text before the
; user's original (possibly non-text) clipboard is put back.
_GesturePastePlainRestore(OldClip, OwnedSequence, OwnerToken) {
		return CB_RestorePlainSnapshotEventually(OldClip, OwnedSequence, OwnerToken,
				"gesture_paste_plain")
}

GesturePastePlain() {
		; Every read, snapshot and write below can yield. The paste belongs only to
		; the window, control and physical action that asked for it (WCP-002).
		Target := _SendInstantCaptureAdmittedTarget()
		if !(Target is Map) {
				try LoggerInfo("gestures", "Plain paste refused: no input target or the driver is paused.")
				return
		}
		OwnerToken := CB_TryBeginPasteTransaction("gesture_paste_plain")
		if !OwnerToken {
				try LoggerWarn("gestures", "Plain paste refused while another clipboard transaction is active.")
				return
		}
		RestoreTimerArmed := false
		try {
				if WinActive("ahk_exe EXCEL.EXE") {
						_GesturePastePlainSend(Target, "^+v")
						return
				}
				; Keep non-text formats intact and use the application's native paste.
				if CB_Read() == "" {
						_GesturePastePlainSend(Target, "^v")
						return
				}
				; Admission precedes every read, including an empty temporary clear owned
				; by another selection or paste. Only this owner may snapshot and coerce.
				Captured := 0
				if !CB_SavePlainSnapshot(OwnerToken, &Captured) {
						try LoggerWarn("gestures", "GesturePastePlain: clipboard snapshot is unavailable or changed; using native paste.")
						_GesturePastePlainSend(Target, "^v")
						return
				}
				OldClip := Captured["saved"]
				PlainText := CB_Read()
				; Saving all formats can yield to a new non-text copy. Paste it intact.
				if PlainText == "" {
						_GesturePastePlainSend(Target, "^v")
						return
				}
				; Never replace the clipboard for a paste that can no longer happen.
				if !_SendInstantTargetCurrent(Target) {
						try LoggerInfo("gestures", "Plain paste refused: the target or the input changed during clipboard preparation.")
						return
				}
				OwnedSequence := 0
				try {
						if !CB_WritePlainSnapshot(Captured, PlainText, &OwnedSequence)
								throw Error("clipboard write failed")
						if !OwnedSequence
								throw Error("clipboard sequence unavailable")
						; A refused or failed paste puts the user's clipboard back at once.
						if !_GesturePastePlainSend(Target, "^v") {
								CB_RestorePlainSnapshotEventually(OldClip, OwnedSequence, OwnerToken,
										"gesture_paste_plain_refused")
								return
						}
						SetTimer(_GesturePastePlainRestore.Bind(OldClip, OwnedSequence, OwnerToken), -SEND_INSTANT_PASTE_DELAY_MS)
						RestoreTimerArmed := true
				} catch as Err {
						if OwnedSequence
							try CB_RestorePlainSnapshotEventually(OldClip, OwnedSequence,
								OwnerToken, "gesture_paste_plain_rollback")
						try LoggerError("gestures", "GesturePastePlain clipboard rollback retained: {1}.", Err.Message)
				}
		} finally {
				; A deferred restore or retry debt retains the exact owner until settled.
				if !RestoreTimerArmed and !CB_HasRestoreDebtForOwner(OwnerToken)
						CB_EndOwnedTransaction(OwnerToken)
		}
}

; Modifier + key actions are generated from the cross-driver catalogue. This
; replaces the former partial, AHK-only Ctrl/Alt/Win tables with every non-empty
; combination of Ctrl, Shift, Alt and Win for every catalogue key. Each action
; keeps the modifier ids and the catalogue key its label is named from at each
; read, in the active language (« Ctrl + Maj + Entrée »): the labels used to
; keep the catalogue's English names in every locale.
global GESTURE_MODIFIER_ACTION_PARTS := Map()
global GESTURE_MODIFIER_ACTION_GROUPS := []

_GestureJoin(Values, Separator) {
		Result := ""
		for Index, Value in Values
				Result .= (Index = 1 ? "" : Separator) . Value
		return Result
}

_GestureRegisterModifierChords() {
		global GESTURE_ACTIONS, GESTURE_MODIFIER_ACTION_PARTS, GESTURE_MODIFIER_ACTION_GROUPS, _SharedDir

		Path := _SharedDir . "\shortcuts\data\actions\modifier_chords.json"
		Raw := FSRead(Path)
		if (Raw = false) {
				try LoggerWarn("gestures", "Cannot load shared modifier chords from '{1}'.", Path)
				return
		}
		try Root := JsonParse(Raw)
		catch as Err {
				try LoggerWarn("gestures", "Cannot load shared modifier chords: {1}", Err.Message)
				return
		}
		if !(Root is Map) || !Root.Has("keys") || !Root.Has("platforms") || !Root["platforms"].Has("windows")
				return
		Platform := Root["platforms"]["windows"]
		if !Platform.Has("modifiers") || !(Platform["modifiers"] is Array)
				return

		Modifiers := Platform["modifiers"]
		Keys      := Root["keys"]
		MaxMask   := (1 << Modifiers.Length) - 1
		loop MaxMask {
				Mask      := A_Index
				IdParts   := []
				Prefixes  := []
				loop Modifiers.Length {
						Bit := A_Index - 1
						if !(Mask & (1 << Bit))
								continue
						Modifier := Modifiers[A_Index]
						IdParts.Push(Modifier["id"])
						Prefixes.Push(Modifier["ahk_prefix"])
				}
				IdPrefix := _GestureJoin(IdParts, "_")
				SendPrefix := _GestureJoin(Prefixes, "")
				Group := { Modifiers: IdParts, Actions: [] }
				for _, KeyDef in Keys {
						KeyId   := KeyDef["id"]
						KeyCode := KeyDef.Has("windows_key") ? KeyDef["windows_key"] : KeyId
						; The Send form may be braced ("{Space}"); the key a tap-hold
						; types is the bare name, which the hotkey form always is.
						BareKey := KeyDef.Has("windows_hotkey_key") ? KeyDef["windows_hotkey_key"] : KeyCode
						ActionId := IdPrefix . "_" . KeyId
						GESTURE_MODIFIER_ACTION_PARTS[ActionId] := { Modifiers: IdParts, KeyDef: KeyDef }
						Group.Actions.Push(ActionId)
						GESTURE_ACTIONS[ActionId] := {
								Fn: ((_keys) => (*) => GestureSendShortcut(_keys))(SendPrefix . KeyCode),
								Key: BareKey,
								Mods: IdParts.Clone(),
						}
				}
				GESTURE_MODIFIER_ACTION_GROUPS.Push(Group)
		}
}

_GestureRegisterModifierChords()

; Opens an arbitrary path in Notepad if it exists. Used by every "open user
; file" gesture so a fresh install with no personal_info.toml yet quietly
; falls through instead of spawning Notepad on a blank path.
GestureOpenIfExists(Path) {
		if (Path = "" or !FileExist(Path)) {
				return
		}
		Run(ShellRunner_SystemProgramCommand("notepad.exe", '"' . Path . '"'))
}

; Toggle / focus / open helper shared by every UI window action above.
; Each page names its current HWND (0 when closed), its own opener and its
; closer; GestureGenericToggleUI owns the three-state rule. A page without a
; dedicated closer is closed through WM_CLOSE, which runs the same Gui Close
; handler as its title-bar button, so no page state is duplicated here.
GestureToggleOrFocusUI(which) {
		Page := _GestureToggleUIPage(which)
		if !IsObject(Page) {
				LoggerError("gestures", "GestureToggleOrFocusUI: unknown window '{1}'.", which)
				return false
		}
		Close := Page.HasOwnProp("Close") ? Page.Close
				: ((GetHwnd) => (*) => WMRequestClose(GetHwnd.Call()))(Page.Hwnd)
		return GestureGenericToggleUI(Page.Hwnd, Page.Open, Close)
}

; The window table behind GestureToggleOrFocusUI: Hwnd, Open and optional Close
; callbacks per page id, or "" for an unknown id.
_GestureToggleUIPage(which) {
		switch which {
				case "metrics_typing":
						return {
								Hwnd: () => KLWV.windows.Has("typing") ? KLWV.windows["typing"]["gui"].Hwnd : 0,
								Open: () => KLUI_ToggleTyping(),
								Close: () => KLWV.windows.Has("typing") ? KLWV_Close("typing") : 0,
						}
				case "metrics_apps":
						return {
								Hwnd: () => KLWV.windows.Has("apps") ? KLWV.windows["apps"]["gui"].Hwnd : 0,
								Open: () => KLUI_ToggleApps(),
								Close: () => KLWV.windows.Has("apps") ? KLWV_Close("apps") : 0,
						}
				case "hotstrings_editor":
						return {
								Hwnd: () => _GestureGuiHwnd(_HsEdWeb_Gui),
								Open: () => OpenPersonalEditor(),
						}
				case "paths_editor":
						return { Hwnd: () => _GestureGuiHwnd(_PathsEdWeb_Gui), Open: () => FilePathsEditor() }
				case "hotstrings_settings":
						return {
								Hwnd: () => _GestureGuiHwnd(_HCWWeb_Gui),
								Open: () => OpenHotstringsConfigWindow(),
						}
				case MenuCommand.LAYOUT_MANAGER:
						return { Hwnd: () => _GestureGuiHwnd(_LayMgrWeb_Gui), Open: () => LayoutManager_Open() }
				case "studio_nav":
						; Ergopti Studio, opened on the source's navigation layer.
						return {
								Hwnd: () => WebViewHost._Instances.Has("layout_editor_window")
										? _GestureGuiHwnd(WebViewHost._Instances["layout_editor_window"].Gui) : 0,
								Open: () => LayoutEditorWindow_OpenOnNav(),
						}
				case MenuCommand.TYPING_TRAINER:
						return {
								Hwnd: () => WebViewHost._Instances.Has(TYPING_TRAINER_APP_ID)
										? _GestureGuiHwnd(WebViewHost._Instances[TYPING_TRAINER_APP_ID].Gui) : 0,
								Open: () => TypingTrainer_Open(),
						}
				case MenuCommand.KEYBOARD_MAP:
						return {
								Hwnd: () => WebViewHost._Instances.Has(KEYBOARD_MAP_APP_ID)
										? _GestureGuiHwnd(WebViewHost._Instances[KEYBOARD_MAP_APP_ID].Gui) : 0,
								Open: () => KeyboardMap_Open(),
						}
				case "model_browser":
						return {
								Hwnd: () => IsSet(_LLM_MBW_Gui) ? _GestureGuiHwnd(_LLM_MBW_Gui) : 0,
								Open: () => LLM_ModelBrowser_Show(),
						}
				case "changelog":
						return {
								Hwnd: () => IsSet(_CLW_Gui) ? _GestureGuiHwnd(_CLW_Gui) : 0,
								Open: () => Updater_ShowChangelog(),
						}
				case MenuCommand.HEALTHCHECK:
						return {
								Hwnd: () => IsSet(_HC_Gui) ? _GestureGuiHwnd(_HC_Gui) : 0,
								Open: () => ShowHealthCheck(),
						}
		}
		return ""
}

; The HWND of a page's Gui global, or 0 for the module's closed sentinel (0,
; "" or a destroyed Gui, whose Hwnd read throws).
_GestureGuiHwnd(GuiValue) {
		if !IsObject(GuiValue)
				return 0
		try return GuiValue.Hwnd
		catch
				return 0
}

; Close-if-focused, foreground-if-background, open-if-closed for any UI
; whose host exposes an HWND. The three callbacks let each UI plug its
; own handle / open / close functions without duplicating the dispatch
; logic.
GestureGenericToggleUI(get_hwnd_fn, open_fn, close_fn) {
		try {
				return _GestureGenericToggleUIWith(
						get_hwnd_fn,
						open_fn,
						close_fn,
						(Hwnd) => WMExists("ahk_id " . Hwnd),
						(*) => WinGetID("A"),
						(Hwnd) => WMActivate("ahk_id " . Hwnd)
				)
		} catch as Err {
				LoggerError("gestures", "GestureGenericToggleUI dispatch failed: {1}.", Err.Message)
				return false
		}
}

_GestureGenericToggleUIWith(get_hwnd_fn, open_fn, close_fn, exists_fn, focused_fn, activate_fn) {
		hwnd := get_hwnd_fn.Call()
		if !(hwnd && exists_fn.Call(hwnd)) {
				open_fn.Call()
				return true
		}

		if (focused_fn.Call() = hwnd) {
				close_fn.Call()
				return true
		}
		if activate_fn.Call(hwnd)
				return true

		; Activation can lose a close race after the first existence probe. Reopen
		; only when absence is now proven; a live HWND must never be duplicated.
		if !exists_fn.Call(hwnd) {
				open_fn.Call()
				return true
		}
		throw Error("Existing UI window refused activation.")
}

; True when the foreground window is a shell / terminal. Ctrl+S there is not a
; document save (consoles use XOFF pause or other bindings) — skip it so
; Kana+Backspace reload does not disturb PowerShell when AHK is active.
_GestureIsTerminalForeground() {
		try {
				cls := WinGetClass("A")
				exe := WinGetProcessName("A")
		} catch {
				return false
		}
		if (cls = "ConsoleWindowClass" || cls = "CASCADIA_HOSTING_WINDOW_CLASS"
				|| cls = "PseudoConsoleWindow") {
				return true
		}
		static TerminalExes := Map(
				"WindowsTerminal.exe", true, "wt.exe", true,
				"pwsh.exe", true, "powershell.exe", true, "cmd.exe", true)
		return TerminalExes.Has(exe)
}

; Save the active document with Ctrl+S then reload — mirrors the legacy
; AltGr+BackSpace shortcut that pre-dated the action registry.
GestureSaveAndReload() {
		if !_GestureIsTerminalForeground() {
				TextPressKey("s", ["Ctrl"])
				Sleep(TimingsGet("gestures", "action_settle_ms"))
		}
		ReloadPreservingSuspend()
}

; Ensure personal_shortcuts.ahk exists (creating it from the template on
; first use) before opening it in Notepad.
GestureEditPersonalShortcuts() {
		Path := ScriptInformation["PersonalAhkPath"]
		; AllowReload=false: opening the file for editing must never restart the driver
		; (the unconditional Reload/ExitApp in EnsurePersonalShortcutsFile would kill this
		; process before the Run below, so the editor never opened when the file/stub was
		; freshly (re)created).
		if !EnsurePersonalShortcutsFile(Path, false) {
				ConfigReportPersistenceFailure("the personal shortcuts bootstrap")
				return false
		}
		try {
				Run(ShellRunner_SystemProgramCommand("notepad.exe", '"' . Path . '"'))
				return true
		} catch as Err {
				try LoggerError("Gestures", "Could not open personal shortcuts at '{1}': {2}.", Path, Err.Message)
				return false
		}
}

; The Windows action catalogue, generated from common/shortcuts/data/actions/actions.toml
; by tools/codegen/actions/codegen-action-catalogue.cjs and already filtered to this
; platform. It used to be built by parsing the TOML with ParseTomlFile inside a
; loader deferred off the boot path (a SetTimer worth ~100 ms); the generated
; file is plain data, so there is nothing left to defer and no window in which
; the picker is empty.
global GESTURE_ACTION_CATALOGUE := GestureActionCatalogueData()
global GestureActionParameters := Map()

; Ordered action ids the picker lists, modifier-chord block expanded, "none"
; included. The single list every picker and the parity test walk.
; @returns {Array}
GestureActionPickerIds() {
		global GESTURE_ACTION_CATALOGUE, GESTURE_MODIFIER_ACTION_GROUPS
		Ids := []
		for _, Item in GESTURE_ACTION_CATALOGUE.SgItems {
				switch Item.Kind {
						case "action":
								Ids.Push(Item.Id)
						case "modifier_chords":
								for _, Group in GESTURE_MODIFIER_ACTION_GROUPS
										for _, ActionId in Group.Actions
												Ids.Push(ActionId)
						case "heading":
								continue
						default:
								throw ValueError("Unknown action catalogue item kind '" . Item.Kind . "'.")
				}
		}
		return Ids
}

; Ordered picker items for the active language: headings carry their level and
; translated text, actions their id and label. "none" is left out because both
; pickers add their own translated "nothing" row.
; @returns {Array} of { Type: "heading", Level, Text } / { Type: "action", Id, Label }
GestureActionPickerItems() {
		global GESTURE_ACTION_CATALOGUE, GESTURE_MODIFIER_ACTION_GROUPS
		Items := []
		for _, Item in GESTURE_ACTION_CATALOGUE.SgItems {
				switch Item.Kind {
						case "heading":
								Items.Push({ Type: "heading", Level: Item.Level, Text: _GestureHeadingText(Item.Key) })
						case "action":
								if (Item.Id != "none")
										Items.Push(_GesturePickerActionItem(Item.Id))
						case "modifier_chords":
								; One sub-heading per modifier combination, its names from the key
								; name table (« Raccourcis Ctrl + Maj »). The template used to be
								; French in every locale, then the names English.
								Template := t(Item.GroupKey)
								for _, Group in GESTURE_MODIFIER_ACTION_GROUPS {
										Items.Push({ Type: "heading", Level: Item.Level,
												Text: StrReplace(Template, "{1}", KeyNameModifiersLabel(Group.Modifiers)) })
										for _, ActionId in Group.Actions
												Items.Push(_GesturePickerActionItem(ActionId))
								}
						default:
								throw ValueError("Unknown action catalogue item kind '" . Item.Kind . "'.")
				}
		}
		return Items
}

; The actions a hotstring entry may run, for the personal editor: every enabled
; picker action that takes no value, as Linux get_hotstring_action_choices.
; @returns {Array} of Map("value", id, "label", label)
GestureHotstringActionChoices() {
		Choices := []
		for _, Item in GestureActionPickerItems() {
				if (Item.Type == "action" and !(Item.HasOwnProp("Disabled") and Item.Disabled)
						and GestureActionParameterSpec(Item.Id) == "")
						Choices.Push(Map("value", Item.Id, "label", Item.Label))
		}
		return Choices
}

; One picker row: an action whose catalogue requirement is proven absent stays
; visible and greyed, with the reason. Read at each open, so switching the AI on
; offers it again without a reload.
; @param {String} ActionId A catalogue action id.
; @returns {Object} { Type: "action", Id, Label[, Disabled, Hint] }
_GesturePickerActionItem(ActionId) {
		Item := { Type: "action", Id: ActionId, Label: _GestureActionLabel(ActionId) }
		Hint := _GestureActionRequirementHint(ActionId)
		if (Hint != "") {
				Item.Disabled := true
				Item.Hint := Hint
		}
		return Item
}

; Why a catalogue requirement of this action does not hold right now.
; @param {String} ActionId A catalogue action id.
; @returns {String} The translated reason, "" when every requirement holds.
_GestureActionRequirementHint(ActionId) {
		global GESTURE_ACTION_CATALOGUE
		Actions := GESTURE_ACTION_CATALOGUE.Actions
		if !Actions.Has(ActionId) || !Actions[ActionId].HasOwnProp("Requires")
				return ""
		for _, Token in Actions[ActionId].Requires {
				if (Token != "ai:on")
						throw ValueError("Unknown action requirement token '" . Token . "'.")
				if !LLM_Menu_AiEnabled()
						return t("dialog.action_picker.requires_ai")
		}
		return ""
}

; The translated text of one picker heading. Older header values carry a
; leading "#" from when the level was spelled inside the text; the level now
; comes only from the catalogue, so the marker is stripped.
_GestureHeadingText(Key) {
		Text := t(Key)
		while (SubStr(Text, 1, 1) = "#")
				Text := SubStr(Text, 2)
		return Text
}

; Explicit restore actions from the manifest recommendation (constants.ahk).
global GESTURE_FACTORY_DEFAULTS := GestureRecommendedActions()

; Current assignments start neutral; explicit config overrides them later.
global GestureAssignments := Map()
for _GestureAssignmentSlot in GestureSlotIds()
		GestureAssignments[_GestureAssignmentSlot] := ManifestDefaultFor("gestures." . _GestureAssignmentSlot)

; Window cycle tracker — ordered by manual user activation (most-recent first).
; _GestureCycling is set True while our own WinActivate runs so the WinEvent
; hook ignores the synthetic focus change and keeps the list stable.
global _GestureWinOrder   := []   ; Array of HWNDs, index 1 = most recently manually focused
global _GestureCycling    := False
global _GestureWinHook    := 0    ; DllCall hook handle
; HWNDs we just activated programmatically (cycle gestures), mapped to the tick at
; activation time. The EVENT_SYSTEM_FOREGROUND for our own WinActivate is delivered
; ASYNCHRONOUSLY (OUTOFCONTEXT hook), so the synchronous _GestureCycling boolean is
; already cleared by the time it fires and the recency tracker would otherwise record
; our own activation as a manual one. _GestureOnForeground consumes a matching HWND
; within the TTL below to fence the async event (gesture-cycle-winevent-async-fence).
global _GestureSelfActivated := Map()
global GESTURE_SELF_ACTIVATE_TTL_MS := 500  ; ms a self-activation's WinEvent is expected within

; Upper bound on the recency tracker. WinEvent fires on every foreground change,
; so on a machine left running for days opening/closing thousands of transient
; windows the list would otherwise grow without limit — costing an O(n) prune on
; every win_next/win_prev gesture and slowly climbing memory. Stale HWNDs are
; filtered out at read time (_GestureOrderedWindows), so dropping the oldest
; tracked entries past this cap only loses deep history no cycle would reach.
global GESTURE_WIN_ORDER_MAX := 64
