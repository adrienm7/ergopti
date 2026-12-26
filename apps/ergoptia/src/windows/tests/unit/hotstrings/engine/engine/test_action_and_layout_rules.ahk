; tests/unit/hotstrings/engine/engine/test_action_and_layout_rules.ahk

; ==============================================================================
; MODULE: Rules of Action Entries, Sent Keys and the AltGr Family
; DESCRIPTION:
; What an action entry erases, types and runs, what a key the driver sends does
; to the word being typed, and which layout decides how AltGr is pressed.
; ==============================================================================

#Requires AutoHotkey v2.0

_HAL_ActionPlans() {
	Kept := HSE_ActionEntryPlan(Map("erase_trigger", false, "output", "out", "event_on_screen", false, "event_text", "k"))
	AssertTrue(Kept["erase"] == 0 && Kept["text"] == "kout" && Kept["tail"] == "" && Kept["replay"] == 0)
	AssertTrue(Kept["buffer_suffix"] == "kout" && Kept["final_result"] == true, "a key held back is typed again, then the text")
	Shown := HSE_ActionEntryPlan(Map("erase_trigger", false, "output", "out", "event_text", "k"))
	AssertTrue(Shown["text"] == "out", "a key already on the screen is not")
	AssertTrue(HSE_ActionEntryPlan(Map("erase_trigger", false, "output", "", "event_on_screen", false))["text"] == "")
	Asked := Map("output", "out", "path", "terminator", "trigger_len", 3, "event_len", 1, "event_on_screen", false, "terminator", " ",
		"consume_terminator", false, "nbsp_stripped", false)
	Same := Asked.Clone()
	Same.Delete("output"), Same["replacement"] := "out", Same["final_result"] := true
	AssertTrue(TOML_SameValue(HSE_ActionEntryPlan(Asked), HSE_PlanBuild(Same)), "an erased trigger is erased as for a text entry")
	for Wrong in [0, "text", Map(), Map("output", 5)]
		_HTRR_Refuses("TypeError", "spec with an output", HSE_ActionEntryPlan.Bind(Wrong), "nothing to type")
}
Test("action entries: the trigger is erased or kept as written (action-and-layout-rules)", _HAL_ActionPlans)

_HAL_ActionRuns() {
	Calls := []
	Ports(Answer) => Map("run_workflow", (Given) => (Calls.Push("workflow " . Given["id"]), Answer), "execute", (Name) => (Calls.Push(Name), Answer),
		"parameter_spec", (Name) => Name == "needs_value" ? "text" : "")
	Refusal := "old"
	AssertTrue(HSE_ActionEntryDispatch(Map("action", "copy"), Ports(true), &Refusal) == true)
	AssertTrue(Refusal == "", "an earlier refusal is forgotten")
	AssertTrue(HSE_ActionEntryDispatch(Map("action", "copy"), Ports(""), &Refusal) == true, "an action that says nothing ran")
	AssertTrue(HSE_ActionEntryDispatch(Map("action", "copy"), Ports(false), &Refusal) == false)
	AssertTrue(HSE_ActionEntryDispatch(Map("action", "run_workflow", "workflow", "w1"), Ports(true)) == true)
	AssertTrue(Calls[Calls.Length] == "workflow w1")
	AssertTrue(HSE_ActionEntryDispatch(Map("action", "run_workflow", "workflow", "w1"), Ports(false)) == false)
	Known := Calls.Length
	AssertTrue(HSE_ActionEntryDispatch(Map("action", "needs_value"), Ports(true), &Refusal) == false)
	AssertTrue(Refusal == "parameterised_action" && Calls.Length == Known, "an action that needs a value does not run")
	for Wrong in [0, "copy", Map(), Map("action", 5)]
		_HTRR_Refuses("TypeError", "needs an action", HSE_ActionEntryDispatch.Bind(Wrong, Ports(true)), "nothing to run")
	_HTRR_Refuses("TypeError", "needs an entry Map", HSE_ActionEntryFields.Bind("copy"), "nothing to read")
}
Test("action entries: an entry runs its action once (action-and-layout-rules)", _HAL_ActionRuns)

_HAL_ActionFields() {
	global JSON_TRUE, JSON_FALSE
	Long := "a" . _HAL_Repeat("b", 63)
	for Row in [[Map(), "", "-"], [Map("workflow", "w"), "workflow_without_action", "-"], [Map("erase_trigger", JSON_FALSE), "", "-"],
			[Map("erase_trigger", 0), "bad_erase_trigger", "-"], [Map("action", 5), "bad_action", "-"], [Map("action", "Copy"), "bad_action", "-"],
			[Map("action", "copy`n"), "bad_action", "-"], [Map("action", Long . "c"), "bad_action", "-"], [Map("action", Long), "", Long . "||1"],
			[Map("action", "copy", "workflow", "w"), "workflow_without_action", "-"], [Map("action", "copy", "erase_trigger", 1), "bad_erase_trigger", "-"],
			[Map("action", "copy", "erase_trigger", {}), "bad_erase_trigger", "-"], [Map("action", "copy", "erase_trigger", JSON_TRUE), "", "copy||1"],
			[Map("action", "copy", "erase_trigger", JSON_FALSE), "", "copy||0"], [Map("action", "run_workflow"), "bad_workflow", "-"],
			[Map("action", "run_workflow", "workflow", "a b"), "bad_workflow", "-"], [Map("action", "run_workflow", "workflow", "W-1_x"), "", "run_workflow|W-1_x|1"]] {
		Refusal := "old"
		Fields := HSE_ActionEntryFields(Row[1], &Refusal)
		AssertTrue(Refusal == Row[2], "row " . A_Index . " is refused as « " . Refusal . " »")
		AssertTrue((IsObject(Fields) ? Fields["action"] . "|" . Fields.Get("workflow", "") . "|" . Fields["erase_trigger"] : "-") == Row[3], "row " . A_Index)
	}
}
Test("action entries: a wrong field says which one (action-and-layout-rules)", _HAL_ActionFields)

_HAL_Repeat(Text, Times) {
	Whole := ""
	loop Times
		Whole .= Text
	return Whole
}

_HAL_SentKeys() {
	global HSE_ArrowResetsWord, HSE_ShortcutResetsWord
	Saved := [HSE_ArrowResetsWord, HSE_ShortcutResetsWord]
	_HTRR_Refuses("Error", "requires a Critical", HS_CommitSyntheticEffect.Bind("{Left}"), "outside the send")
	Shown(Payload, Failed := false) {
		_PrefixSetBuffer("abc")
		PreviousCritical := Critical("On")
		try Token := HS_CommitSyntheticEffect(Payload, Failed)
		finally Critical(PreviousCritical)
		HS_FinishSyntheticEffect(Token)
		_PrefixInvalidateDeferredEffects()
		Text := Token.Kind
		for Field in ["Repetitions", "Setting", "ClearsAiContext"]
			Text .= Token.HasOwnProp(Field) ? " " . Token.%Field% : ""
		AssertTrue(Token.Payload == Payload)
		return Text
	}
	try {
		HSE_ArrowResetsWord := true, HSE_ShortcutResetsWord := true
		for Row in [["{Volume_Up 3}", "neutral"], ["{BackSpace}", "backspace 1"], ["{BackSpace 4}", "backspace 4"], ["{Left}", "reset 0"], ["^v", "reset 1"],
				["^{v}", "reset 1"], ["{End}{Volume_Up}", "reset 1"], ["{Delete}", "reset 1"]]
			AssertTrue(Shown(Row[1]) == Row[2], Row[1] . " is " . Shown(Row[1]))
		AssertTrue(Shown("{BackSpace}", true) == "reset 1", "a Backspace that failed leaves the text unknown")
		HSE_ArrowResetsWord := false, HSE_ShortcutResetsWord := false
		AssertTrue(Shown("{Left}") == "kept " . ConfigLeaf.ARROW_RESETS_WORD, Shown("{Left}"))
		AssertTrue(Shown("^{v}") == "kept " . ConfigLeaf.SHORTCUT_RESETS_WORD, Shown("^{v}"))
		AssertTrue(Shown("{Left}", true) == "reset 1", "an arrow that failed resets all the same")
	} finally HSE_ArrowResetsWord := Saved[1], HSE_ShortcutResetsWord := Saved[2]
}
Test("sent keys: each one keeps, shortens or ends the word (action-and-layout-rules)", _HAL_SentKeys)

_HAL_SentBackspaces() {
	for Row in [["!{BackSpace}", 1], ["#{BS}", 1], ["<^>!{BackSpace}", 1], ["^{BackSpace}", 0], ["+{BackSpace}", 0], ["!{Delete}", 0], ["{BackSpace 2}", 0], ["!x", 0]]
		AssertTrue(HS_SyntheticBackspaceLeavesBoundaryUnknown(Row[1]) == Row[2], Row[1])
	for Row in [["{volume_mute}", "neutral"], ["{Left 2}", "arrow"], ["^+{Down}", "arrow"], ["{Blind}{Up}", "arrow"], ["{Blind^}#{x}", "shortcut"],
			["<^>!{x}", "edit"], ["^{Ins}", "edit"], ["!{Del}", "edit"], ["+{x}", "edit"], ["x", "edit"], ["{x}{Left}", "edit"]]
		AssertTrue(HS_SyntheticPayloadKind(Row[1]) == Row[2], Row[1] . " is " . HS_SyntheticPayloadKind(Row[1]))
}
Test("sent keys: a Backspace under Alt or Win deletes an unknown amount (action-and-layout-rules)", _HAL_SentBackspaces)

_HAL_KeyboardLayout() {
	Port(Window, Threads, Focus) => Map("foreground", () => Window, "thread_of", (Hwnd) => Threads.Get(Hwnd, 0), "focus_of", (Tid) => Focus,
		"layout_of", (Tid) => 1000 + Tid)
	for Row in [[Port(0, Map(), 0), 0], [Port(1, Map(), 0), 0], [Port(1, Map(1, 7), 0), 1007], [Port(1, Map(1, 7, 2, 8), 2), 1008],
			[Port(1, Map(1, 7), 2), 1007]]
		AssertEqual(Row[2], GetForegroundKeyboardLayout(Row[1]), "case " . A_Index)
	Window := Gui(, "Focused field"), Field := Window.AddEdit("w200")
	Window.Show("w220 h60 NA")
	try {
		DllCall("SetFocus", "Ptr", Field.Hwnd, "Ptr")
		Focused := DllCall("GetFocus", "Ptr")
		AssertTrue(Focused != 0, "a field of this thread has the focus")
		AssertEqual(Focused, _ForegroundLayoutPort()["focus_of"].Call(DllCall("GetCurrentThreadId", "UInt")), "the field that has the focus")
		AssertEqual(0, _ForegroundLayoutPort()["focus_of"].Call(0xFFFFFFF0), "a thread that does not exist has none")
	} finally Window.Destroy()
}
Test("keyboard layout: the one of the field that has the focus (action-and-layout-rules)", _HAL_KeyboardLayout)

_HAL_KanaChoice() {
	global ScriptInformation
	Had := ScriptInformation.Has("AltGrIsKanaRemap"), Saved := ScriptInformation.Get("AltGrIsKanaRemap", "")
	try {
		for Row in [[true, "true"], ["1", "true"], ["true", "true"], ["True", "true"], [false, "false"], ["0", "false"], ["false", "false"], ["False", "false"],
				["auto", ""], ["", ""], [2, ""]] {
			ScriptInformation["AltGrIsKanaRemap"] := Row[1]
			AssertTrue(_ReadKanaTomlOverride() == Row[2], "« " . Row[1] . " » reads « " . _ReadKanaTomlOverride() . " »")
		}
		ScriptInformation.Delete("AltGrIsKanaRemap")
		AssertTrue(_ReadKanaTomlOverride() == "", "no choice")
	} finally {
		if Had
			ScriptInformation["AltGrIsKanaRemap"] := Saved
	}
}
Test("keyboard layout: the user's choice for AltGr is read in each spelling (action-and-layout-rules)", _HAL_KanaChoice)
