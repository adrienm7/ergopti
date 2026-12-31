; tests/unit/gestures/engine/test_parameter_pickers.ahk

; ==============================================================================
; MODULE: Parameter Pickers
; DESCRIPTION:
; What the user is asked, step by step, when a gesture gets a command, a
; workflow, a menu item or an application: the stored choice preselected, the
; value kept on confirmation and nothing kept when any step is canceled.
; ==============================================================================

#Requires AutoHotkey v2.0

global _GPP_BINDING := "gesture__tap_3"





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; Runs the real prompt entry over scripted dialogs and a given stored value.
; Script holds the answers of each dialog, consumed in order.
_GPP_Prompt(Action, Script, Stored := "") {
	global GestureActionParameters, _GPP_BINDING
	Run := { Picks: [], Inputs: [], Boxes: [], Files: [], Result: "unset" }
	Pick(Title, Label, Choices, Selected) {
		Run.Picks.Push({ Title: Title, Label: Label, Choices: Choices, Selected: Selected })
		return Script.picks.RemoveAt(1)
	}
	Input(Prompt, Title, Options, Default) {
		Run.Inputs.Push({ Prompt: Prompt, Title: Title, Options: Options, Default: Default })
		return Script.inputs.RemoveAt(1)
	}
	Box(Text, Title, Options) {
		Run.Boxes.Push({ Text: Text, Title: Title, Options: Options })
		return "OK"
	}
	File(Options, RootDir, Title, Filter) {
		Run.Files.Push({ Options: Options, RootDir: RootDir, Title: Title, Filter: Filter })
		return Script.files.RemoveAt(1)
	}
	Doubles := [[_GestureVisionPickBackend, Pick], [Ui_InputBox, Input], [Ui_MsgBox, Box], [Ui_FileSelect, File]]
	if Script.HasOwnProp("workflows")
		Doubles.Push([WorkflowsChoices, (*) => Script.workflows])
	if Script.HasOwnProp("rows") {
		Doubles.Push([MenuItemRef_TrayChoices, (*) => Script.rows])
		Doubles.Push([MenuItemRef_IsValid, (Value) => !Script.HasOwnProp("refuses")])
	}
	Saved := GestureActionParameters
	GestureActionParameters := Map()
	GestureActionParameters.CaseSense := "On"
	if Stored != ""
		GestureActionParameters[GestureActionParameterKey(_GPP_BINDING, Action)] := Stored
	try Run.Result := UpdaterDoubles_With(Doubles, GesturePromptActionParameter.Bind(_GPP_BINDING, Action))
	finally GestureActionParameters := Saved
	return Run
}

_GPP_Ok(Value) => { Result: "OK", Value: Value }
_GPP_Cancel() => { Result: "Cancel", Value: "typed then canceled" }

_GPP_AssertStored(Run, Action, Value) {
	global _GPP_BINDING
	AssertTrue(Run.Result is Map, "a confirmed pick yields a value to store")
	AssertEqual(true, Run.Result["has_value"])
	AssertEqual(GestureActionParameterKey(_GPP_BINDING, Action), Run.Result["key"])
	AssertEqual(Value, Run.Result["value"])
}

_GPP_AssertCanceled(Run, Message) {
	AssertTrue(Run.Result == false, Message . " stores nothing")
}

_GPP_AssertChoices(Pick, Pairs) {
	AssertEqual(Pairs.Length, Pick.Choices.Length)
	for Index, Pair in Pairs {
		AssertEqual(Pair[1], Pick.Choices[Index]["value"])
		AssertEqual(t(Pair[2]), Pick.Choices[Index]["label"])
		AssertTrue(t(Pair[2]) != Pair[2], "translated: " . Pair[2])
	}
}

_GPP_Title(Action) => StrReplace(t("dialog.gestures.param_title"), "{1}", _GestureActionLabel(Action))





; ==========================
; ==========================
; ======= 2/ Command =======
; ==========================
; ==========================

_GPP_Command() {
	Stored := UserActionSpellCommand("echo a", "hidden", "copy")
	Run := _GPP_Prompt("run_command", { inputs: [_GPP_Ok("echo b")], picks: ["hidden", "type"] }, Stored)
	_GPP_AssertStored(Run, "run_command", UserActionSpellCommand("echo b", "hidden", "type"))
	AssertEqual(1, Run.Inputs.Length)
	AssertEqual("echo a", Run.Inputs[1].Default, "the stored command is edited, not retyped")
	AssertEqual(GestureActionParameterPrompt("run_command"), Run.Inputs[1].Prompt)
	AssertEqual(_GPP_Title("run_command"), Run.Inputs[1].Title)
	AssertContains(Run.Inputs[1].Options, "w680")
	AssertEqual(2, Run.Picks.Length)
	AssertEqual(t("dialog.gestures.param_command_mode"), Run.Picks[1].Label)
	AssertEqual(_GPP_Title("run_command"), Run.Picks[1].Title)
	AssertEqual("hidden", Run.Picks[1].Selected, "the stored mode is preselected")
	_GPP_AssertChoices(Run.Picks[1], [["hidden", "dialog.gestures.param_command_mode_hidden"],
		["terminal", "dialog.gestures.param_command_mode_terminal"]])
	AssertEqual(t("dialog.gestures.param_output"), Run.Picks[2].Label)
	AssertEqual("copy", Run.Picks[2].Selected, "the stored output is preselected")
	_GPP_AssertChoices(Run.Picks[2], [["none", "dialog.gestures.param_output_none"],
		["type", "dialog.gestures.param_output_type"], ["copy", "dialog.gestures.param_output_copy"]])
	AssertEqual(0, Run.Boxes.Length)
}
Test("parameters: a command asks its text, how it runs and where its output goes (gesture-parameter-command)",
	_GPP_Command)

_GPP_CommandTerminal() {
	Run := _GPP_Prompt("run_command", { inputs: [_GPP_Ok("dir")], picks: ["terminal"] })
	_GPP_AssertStored(Run, "run_command", UserActionSpellCommand("dir", "terminal", "none"))
	AssertEqual(1, Run.Picks.Length, "a terminal shows its own output: none is asked")
	AssertEqual("", Run.Inputs[1].Default)
	AssertEqual("", Run.Picks[1].Selected, "nothing stored preselects nothing")
}
Test("parameters: a terminal command is not asked for an output (gesture-parameter-command)",
	_GPP_CommandTerminal)

_GPP_CommandCancels() {
	Run := _GPP_Prompt("run_command", { inputs: [_GPP_Cancel()], picks: [] })
	_GPP_AssertCanceled(Run, "canceling the command text")
	AssertEqual(0, Run.Picks.Length)
	Run := _GPP_Prompt("run_command", { inputs: [_GPP_Ok("dir")], picks: [""] })
	_GPP_AssertCanceled(Run, "canceling the run mode")
	AssertEqual(1, Run.Picks.Length)
	Run := _GPP_Prompt("run_command", { inputs: [_GPP_Ok("dir")], picks: ["hidden", ""] })
	_GPP_AssertCanceled(Run, "canceling the output")
	AssertEqual("", Run.Picks[2].Selected)
}
Test("parameters: canceling any step of a command stores nothing (gesture-parameter-command)",
	_GPP_CommandCancels)

_GPP_CommandRefused() {
	Run := _GPP_Prompt("run_command", { inputs: [_GPP_Ok(""), _GPP_Ok("dir")], picks: ["terminal", "terminal"] })
	_GPP_AssertStored(Run, "run_command", UserActionSpellCommand("dir", "terminal", "none"))
	AssertEqual(1, Run.Boxes.Length, "an empty command is refused once")
	AssertEqual(StrReplace(t("dialog.gestures.param_err_command"), "{1}", USER_ACTION_MAX_COMMAND_BYTES),
		Run.Boxes[1].Text)
	AssertEqual(t("dialog.gestures.param_error_title"), Run.Boxes[1].Title)
	AssertEqual("Icon!", Run.Boxes[1].Options)
	AssertEqual(2, Run.Inputs.Length, "then asked again")
}
Test("parameters: a refused command says why and is asked again (gesture-parameter-command)",
	_GPP_CommandRefused)





; ===========================
; ===========================
; ======= 3/ Workflow =======
; ===========================
; ===========================

_GPP_Workflow() {
	Choices := [Map("value", "first", "label", "First"), Map("value", "second", "label", "Second")]
	Run := _GPP_Prompt("run_workflow", { workflows: Choices, picks: ["second"] }, "first")
	_GPP_AssertStored(Run, "run_workflow", "second")
	AssertEqual(1, Run.Picks.Length)
	AssertEqual("first", Run.Picks[1].Selected, "the stored workflow is preselected")
	AssertEqual(GestureActionParameterPrompt("run_workflow"), Run.Picks[1].Label)
	AssertEqual(_GPP_Title("run_workflow"), Run.Picks[1].Title)
	AssertEqual(2, Run.Picks[1].Choices.Length)
	AssertEqual(0, Run.Boxes.Length)
	Run := _GPP_Prompt("run_workflow", { workflows: Choices, picks: [""] })
	_GPP_AssertCanceled(Run, "canceling the workflow list")
}
Test("parameters: a workflow is picked by name, or nothing is stored (gesture-parameter-workflow)",
	_GPP_Workflow)

_GPP_EmulatedLayout() {
	Run := _GPP_Prompt("emulated_layout_choose", { picks: ["ergopti"] }, "none")
	_GPP_AssertStored(Run, "emulated_layout_choose", "ergopti")
	AssertEqual("none", Run.Picks[1].Selected, "the stored layout is preselected")
	AssertEqual("none", Run.Picks[1].Choices[1]["value"], "None comes first")
	AssertEqual("ergopti", Run.Picks[1].Choices[2]["value"])
	AssertEqual(t("onboarding.layout.emulated_ergopti"), Run.Picks[1].Choices[2]["label"])
	Run := _GPP_Prompt("emulated_layout_choose", { picks: [""] })
	_GPP_AssertCanceled(Run, "canceling the list of layouts")
}
Test("parameters: an emulated layout is picked by name, or nothing is stored (emulated-layout-switch)",
	_GPP_EmulatedLayout)

_GPP_NoWorkflow() {
	Run := _GPP_Prompt("run_workflow", { workflows: [], picks: [] })
	_GPP_AssertCanceled(Run, "having no workflow")
	AssertEqual(0, Run.Picks.Length, "never an empty list")
	AssertEqual(1, Run.Boxes.Length)
	AssertEqual(t("workflows.none_defined"), Run.Boxes[1].Text)
	AssertTrue(Run.Boxes[1].Text != "workflows.none_defined")
	AssertEqual(t("dialog.gestures.param_error_title"), Run.Boxes[1].Title)
	AssertEqual("Iconi", Run.Boxes[1].Options)
	Run := _GPP_Prompt("run_workflow", { workflows: false, picks: [] })
	_GPP_AssertCanceled(Run, "an unreadable workflow file")
	AssertEqual(0, Run.Picks.Length + Run.Boxes.Length, "its owner already told the user")
}
Test("parameters: no workflow yet is told instead of an empty list (gesture-parameter-workflow)",
	_GPP_NoWorkflow)





; ============================
; ============================
; ======= 4/ Menu item =======
; ============================
; ============================

_GPP_Rows() => [
	Map("value", "root/plain", "label", "Plain row", "type", "command"),
	Map("value", "root/switch", "label", "Switch row", "type", "toggle")]

_GPP_MenuPlain() {
	Run := _GPP_Prompt("menu_command", { rows: _GPP_Rows(), picks: ["root/plain"] }, "root/plain:on")
	_GPP_AssertStored(Run, "menu_command", "root/plain")
	AssertEqual(1, Run.Picks.Length, "a plain row has no on or off to choose")
	AssertEqual("root/plain", Run.Picks[1].Selected, "the stored row is preselected without its mode")
	AssertEqual(GestureActionParameterPrompt("menu_command"), Run.Picks[1].Label)
	Run := _GPP_Prompt("menu_command", { rows: _GPP_Rows(), picks: [""] })
	_GPP_AssertCanceled(Run, "canceling the row list")
	AssertEqual("", Run.Picks[1].Selected)
}
Test("parameters: a plain menu row is stored as picked (gesture-parameter-menu)", _GPP_MenuPlain)

_GPP_MenuSwitch() {
	for Stored, Preselected in Map("root/switch:off", "off", "root/switch", "toggle", "", "toggle") {
		Run := _GPP_Prompt("menu_command", { rows: _GPP_Rows(), picks: ["root/switch", "on"] }, Stored)
		_GPP_AssertStored(Run, "menu_command", "root/switch:on")
		AssertEqual(2, Run.Picks.Length)
		AssertEqual(Preselected, Run.Picks[2].Selected, "stored: " . Stored)
		AssertEqual(StrReplace(t("dialog.gestures.param_menu_mode"), "{1}", "Switch row"), Run.Picks[2].Label)
		_GPP_AssertChoices(Run.Picks[2], [["on", "menu_command.mode.on"], ["off", "menu_command.mode.off"],
			["toggle", "menu_command.mode.toggle"]])
	}
	Run := _GPP_Prompt("menu_command", { rows: _GPP_Rows(), picks: ["root/switch", ""] })
	_GPP_AssertCanceled(Run, "canceling on or off")
}
Test("parameters: a switch row asks on, off or toggle, keeping the stored one (gesture-parameter-menu)",
	_GPP_MenuSwitch)

_GPP_MenuRefused() {
	Run := _GPP_Prompt("menu_command", { rows: _GPP_Rows(), refuses: true, picks: ["root/plain"] })
	_GPP_AssertCanceled(Run, "a row the shipped menu does not hold")
	AssertEqual(1, Run.Boxes.Length)
	AssertEqual(t("dialog.gestures.param_err_menu_item"), Run.Boxes[1].Text)
	AssertEqual(t("dialog.gestures.param_error_title"), Run.Boxes[1].Title)
	AssertEqual("Icon!", Run.Boxes[1].Options)
}
Test("parameters: a stale menu row is refused and said (gesture-parameter-menu)", _GPP_MenuRefused)





; ==============================
; ==============================
; ======= 5/ Application =======
; ==============================
; ==============================

_GPP_Application() {
	Path := A_WinDir . "\System32\notepad.exe"
	Run := _GPP_Prompt("open_app", { files: [Path] })
	_GPP_AssertStored(Run, "open_app", Path)
	AssertEqual(1, Run.Files.Length)
	AssertEqual(1 + 2 + 32, Run.Files[1].Options, "the file must exist and a shortcut stays a shortcut")
	AssertEqual(A_ProgramsCommon, Run.Files[1].RootDir, "the picker starts in the Start menu")
	AssertEqual(GestureActionParameterPrompt("open_app"), Run.Files[1].Title)
	AssertEqual(t("dialog.gestures.param_app_filter") . " (*.exe; *.lnk)", Run.Files[1].Filter)
	Run := _GPP_Prompt("open_app", { files: [""] })
	_GPP_AssertCanceled(Run, "canceling the application picker")
	AssertEqual(0, Run.Boxes.Length)
}
Test("parameters: an application is picked from the Start menu (gesture-parameter-app)", _GPP_Application)

_GPP_ApplicationRefused() {
	Run := _GPP_Prompt("open_app", { files: [" padded.exe"] })
	_GPP_AssertCanceled(Run, "a refused application")
	AssertEqual(1, Run.Boxes.Length)
	AssertEqual(t("dialog.gestures.param_err_app"), Run.Boxes[1].Text)
	AssertEqual(t("dialog.gestures.param_error_title"), Run.Boxes[1].Title)
	AssertEqual("Icon!", Run.Boxes[1].Options)
}
Test("parameters: a refused application is said, not stored (gesture-parameter-app)", _GPP_ApplicationRefused)
