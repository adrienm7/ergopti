; tests/unit/gestures/engine/test_parameter_prompt_loop.ahk

; ==============================================================================
; MODULE: Parameter Prompt Loop
; DESCRIPTION:
; The typed parameters (link, text, key, shortcut...) asked until accepted or
; canceled, and the value the action picker page collected, used without asking.
; ==============================================================================

#Requires AutoHotkey v2.0

global _GPL_BINDING := "gesture__tap_4"





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; Runs the real prompt entry over scripted input boxes and a given stored value.
_GPL_Prompt(Action, Answers, Stored := "", Offer := 0) {
	global GestureActionParameters, _GPL_BINDING
	Run := { Inputs: [], Boxes: [], Log: "", Result: "unset" }
	Input(Prompt, Title, Options, Default) {
		Run.Inputs.Push({ Prompt: Prompt, Title: Title, Options: Options, Default: Default })
		return Answers.RemoveAt(1)
	}
	Box(Text, Title, Options) {
		Run.Boxes.Push({ Text: Text, Title: Title, Options: Options })
		return "OK"
	}
	Saved := GestureActionParameters
	GestureActionParameters := Map()
	GestureActionParameters.CaseSense := "On"
	if Stored != ""
		GestureActionParameters[GestureActionParameterKey(_GPL_BINDING, Action)] := Stored
	Ask() {
		Run.Result := GesturePromptActionParameter(_GPL_BINDING, Action)
	}
	try {
		GestureClearPickedParameter()
		if Offer
			GestureOfferPickedParameter(Offer[1], Offer[2])
		Run.Log := UpdaterLog_Of(() => UpdaterDoubles_With([[Ui_InputBox, Input], [Ui_MsgBox, Box]], Ask))
	} finally {
		GestureClearPickedParameter()
		GestureActionParameters := Saved
	}
	return Run
}

_GPL_Ok(Value) => { Result: "OK", Value: Value }
_GPL_Cancel() => { Result: "Cancel", Value: "https://typed-then-canceled.example" }

_GPL_AssertStored(Run, Action, Value) {
	global _GPL_BINDING
	AssertTrue(Run.Result is Map, "an accepted value is returned for storing")
	AssertEqual(true, Run.Result["has_value"])
	AssertEqual(GestureActionParameterKey(_GPL_BINDING, Action), Run.Result["key"])
	AssertEqual(Value, Run.Result["value"])
}





; ================================
; ================================
; ======= 2/ Typed values ========
; ================================
; ================================

_GPL_NoParameter() {
	Run := _GPL_Prompt("copy", [])
	AssertTrue(Run.Result is Map)
	AssertEqual(false, Run.Result["has_value"], "an action without a parameter asks nothing")
	AssertFalse(Run.Result.Has("value"))
	AssertEqual(0, Run.Inputs.Length)
}
Test("parameters: an action without a parameter is assigned without a question (gesture-parameter-loop)",
	_GPL_NoParameter)

_GPL_AsksWithStoredValue() {
	Run := _GPL_Prompt("open_url", [_GPL_Ok("  https://new.example  ")], "https://old.example")
	_GPL_AssertStored(Run, "open_url", "https://new.example")
	AssertEqual(1, Run.Inputs.Length)
	AssertEqual("https://old.example", Run.Inputs[1].Default, "the stored link is edited")
	AssertEqual(GestureActionParameterPrompt("open_url"), Run.Inputs[1].Prompt)
	AssertEqual(StrReplace(t("dialog.gestures.param_title"), "{1}", _GestureActionLabel("open_url")),
		Run.Inputs[1].Title)
	AssertContains(Run.Inputs[1].Title, _GestureActionLabel("open_url"))
	AssertEqual(0, Run.Boxes.Length)
	Run := _GPL_Prompt("open_url", [_GPL_Cancel()])
	AssertTrue(Run.Result == false, "canceling stores nothing")
	AssertEqual(0, Run.Boxes.Length)
}
Test("parameters: a link is asked with the stored one, trimmed, or not stored (gesture-parameter-loop)",
	_GPL_AsksWithStoredValue)

_GPL_RefusedAskedAgain() {
	Run := _GPL_Prompt("open_url", [_GPL_Ok("nope"), _GPL_Ok("https://ok.example")])
	_GPL_AssertStored(Run, "open_url", "https://ok.example")
	AssertEqual(1, Run.Boxes.Length)
	AssertEqual(t("dialog.gestures.param_err_url"), Run.Boxes[1].Text)
	AssertEqual(t("dialog.gestures.param_error_title"), Run.Boxes[1].Title)
	AssertEqual("Icon!", Run.Boxes[1].Options)
	AssertEqual(2, Run.Inputs.Length)
	AssertEqual("nope", Run.Inputs[2].Default, "the refused value comes back to be corrected")
}
Test("parameters: a refused value says why and comes back to be corrected (gesture-parameter-loop)",
	_GPL_RefusedAskedAgain)

_GPL_SpacesKeptForText() {
	Run := _GPL_Prompt("send_text", [_GPL_Ok("  two spaces  ")])
	_GPL_AssertStored(Run, "send_text", "  two spaces  ")
	Run := _GPL_Prompt("send_key", [_GPL_Ok("  enter  ")])
	_GPL_AssertStored(Run, "send_key", "enter")
}
Test("parameters: a text to type keeps its spaces, a key does not (gesture-parameter-loop)",
	_GPL_SpacesKeptForText)

_GPL_LanguageEmptyCancels() {
	Run := _GPL_Prompt("llm_translate_selection", [_GPL_Ok("   ")])
	AssertTrue(Run.Result == false, "an empty language cancels")
	AssertEqual(0, Run.Boxes.Length, "without a refusal")
	Run := _GPL_Prompt("open_url", [_GPL_Ok(""), _GPL_Cancel()])
	AssertEqual(1, Run.Boxes.Length, "an empty link is refused like any other")
}
Test("parameters: an empty translation language cancels without a refusal (gesture-parameter-loop)",
	_GPL_LanguageEmptyCancels)

; The prompts that list a catalogue under their text need a taller box.
_GPL_BoxSizes() {
	Sizes := Map("wrap_selection", "w680 h300", "send_shortcut", "w680 h300", "llm_prompt_prediction", "w680 h300",
		"send_key", "w680 h220", "send_text", "w680 h160", "open_url", "w680 h160", "search_web", "w680 h160")
	for Action, Size in Sizes {
		if Action == "llm_prompt_prediction"
			Run := UpdaterDoubles_With([[LLM_Menu_PromptChoicesText, (*) => "choices"]],
				_GPL_Prompt.Bind(Action, [_GPL_Cancel()]))
		else
			Run := _GPL_Prompt(Action, [_GPL_Cancel()])
		AssertEqual(Size, Run.Inputs[1].Options, Action)
	}
}
Test("parameters: a prompt listing choices is taller than a plain one (gesture-parameter-loop)",
	_GPL_BoxSizes)





; =====================================
; =====================================
; ======= 3/ The picker's value =======
; =====================================
; =====================================

_GPL_PickedAccepted() {
	Run := _GPL_Prompt("send_text", [], "", ["send_text", "from the page"])
	_GPL_AssertStored(Run, "send_text", "from the page")
	AssertEqual(0, Run.Inputs.Length, "the page already asked: no second prompt")
}
Test("parameters: the value the picker page collected is stored without a prompt (gesture-parameter-picked)",
	_GPL_PickedAccepted)

_GPL_PickedForAnother() {
	Run := _GPL_Prompt("send_text", [_GPL_Cancel()], "", ["send_key", "enter"])
	AssertEqual(1, Run.Inputs.Length, "a value offered for another action is not taken")
	AssertEqual("", Run.Inputs[1].Default)
}
Test("parameters: a value offered for another action is not taken (gesture-parameter-picked)",
	_GPL_PickedForAnother)

_GPL_PickedRefused() {
	Run := _GPL_Prompt("send_key", [_GPL_Ok("enter")], "tab", ["send_key", "not a key"])
	_GPL_AssertStored(Run, "send_key", "enter")
	AssertEqual("not a key", Run.Inputs[1].Default, "the refused value prefills the prompt, not the stored one")
	AssertContains(Run.Log, "[WARNING]")
	AssertContains(Run.Log, "send_key")
}
Test("parameters: a refused picker value is asked again, prefilled (gesture-parameter-picked)",
	_GPL_PickedRefused)

; The offer is used once: the next assignment asks normally.
_GPL_PickedUsedOnce() {
	global _GesturePickedParameter, GestureActionParameters, _GPL_BINDING
	GestureOfferPickedParameter("send_text", "once")
	try {
		First := GesturePromptActionParameter(_GPL_BINDING, "send_text")
		AssertEqual("once", First["value"])
		AssertEqual("", _GesturePickedParameter, "consumed")
		GestureOfferPickedParameter("send_text", "dropped")
		GestureClearPickedParameter()
		AssertEqual("", _GesturePickedParameter)
	} finally GestureClearPickedParameter()
}
Test("parameters: a picker value serves one assignment only (gesture-parameter-picked)", _GPL_PickedUsedOnce)

_GPL_ProgramNeedsThePage() {
	Run := _GPL_Prompt("run_program", [])
	AssertTrue(Run.Result == false, "no program without the picker page")
	AssertEqual(0, Run.Inputs.Length)
	AssertContains(Run.Log, "[ERROR]")
	AssertContains(Run.Log, "run_program")
}
Test("parameters: a program can only come from the picker page (gesture-parameter-picked)",
	_GPL_ProgramNeedsThePage)





; ==========================================
; ==========================================
; ======= 4/ Which dialog is opened ========
; ==========================================
; ==========================================

_GPL_Routing() {
	Seen := []
	Note(Name, *) {
		Seen.Push(Name)
		return false
	}
	Doubles := [
		[_GesturePickApplication, Note.Bind("app")], [_GesturePickVision, Note.Bind("vision")],
		[_GesturePickCommand, Note.Bind("command")], [_GesturePickPath, Note.Bind("path")],
		[_GesturePickWorkflow, Note.Bind("workflow")], [_GesturePickMenuItem, Note.Bind("menu")],
		[Ui_InputBox, (*) => (Seen.Push("input"), _GPL_Cancel())]]
	for Action, Dialog in Map("open_app", "app", "llm_screen_full", "vision", "run_command", "command",
			"open_path", "path", "run_workflow", "workflow", "menu_command", "menu", "open_url", "input") {
		Seen.Length := 0
		Result := UpdaterDoubles_With(Doubles, GesturePromptActionParameter.Bind("gesture__tap_4", Action))
		AssertTrue(Result == false, Action . " returns what its dialog answered")
		AssertEqual(1, Seen.Length, Action)
		AssertEqual(Dialog, Seen[1], Action)
	}
}
Test("parameters: each kind of parameter opens its own dialog (gesture-parameter-loop)", _GPL_Routing)
