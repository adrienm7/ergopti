; tests/unit/shortcuts/ui/test_action_picker_payload.ahk

; ==============================================================================
; MODULE: Action Picker Page Data Tests
; DESCRIPTION:
; The data init() hands the shared page: its texts, rows, parameter editors,
; choices and discovered programs, read back as the page parses them.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPD_Heading(Level, Text) => {Type: "heading", Level: Level, Text: Text}
_TAPD_Action(Id, Label) => {Type: "action", Id: Id, Label: Label}

_TAPD_Row(Data, Field, Value) {
	for Row in Data["items"]
		if Row.Get(Field, "") == Value
			return Row
	throw Error("No row has " . Field . " = " . Value)
}

_TAPD_Top(F) {
	global _ActPickWeb_ProgramPacket
	Js := _ActPickWeb_BuildInitJs('A "title"`n', "send_text", [], false)
	Data := TAPW_InitData(Js)
	AssertEqual('A "title"`n', Data["title"])
	AssertEqual("send_text", Data["current"])
	AssertContains(Js, '"allowNative":false,')
	AssertContains(TAPW_InitData(Js)["executableSyntax"], "windows")
	AssertContains(Js, '"commandIsPrimary":false,')
	AssertContains(_ActPickWeb_BuildInitJs("t", "", [], true), '"allowNative":true,')
	for Field, Key in Map("label", "dialog.action_picker.label", "nativeLabel", "tap_hold.tap.none",
			"noneLabel", "dialog.action_picker.disabled", "searchPlaceholder", "dialog.action_picker.search",
			"noResults", "dialog.action_picker.no_results", "cancelLabel", "button.cancel",
			"editCurrentLabel", "dialog.action_picker.edit_current") {
		AssertTrue(t(Key) != "" && t(Key) != Key, "the locale holds " . Key)
		AssertEqual(t(Key), Data[Field], Field)
	}
	for Field, Key in Map("label", "program_provider_label", "manual", "program_provider_manual",
			"hint", "program_provider_hint", "unavailable", "program_provider_unavailable",
			"changed", "program_provider_changed", "empty", "program_provider_empty",
			"truncated", "program_provider_truncated")
		AssertEqual(t("dialog.action_picker." . Key), Data["programProviderStrings"][Field], Field)
	AssertEqual(7, Data["programProviderStrings"].Count)
	Vocabulary := JsonParse(SendKeysVocabularyJson())
	AssertEqual(Vocabulary.Count, Data["sendVocabulary"].Count)
	AssertEqual(3, Data["defaultCount"])
	AssertEqual(0, Data["items"].Length)
	AssertTrue(Data["programProviders"]["unavailable"])
	AssertTrue(Data["parameterStrings"].Has("prompts"))
	AssertEqual(LLM_Menu_PromptChoices().Length, Data["promptChoices"].Length)
	AssertEqual(LLM_Vision_BackendChoices().Length, Data["visionChoices"].Length)
	AssertFalse(Data.Has("languageChoices"), "the InputBox asks for a language, the page lists none")
}
Test("action picker data: the title, texts and flags of the page (action-picker-ui-data)",
	(*) => TAPW_With(TAPW_Scope(), _TAPD_Top))

_TAPD_Rows(F) {
	global GestureActionParameters
	Saved := GestureActionParameters
	GestureActionParameters := GestureActionParameters.Clone()
	GestureActionParameters["gesture__tapd__send_text"] := 'kept "text"'
	Greyed := _TAPD_Action("send_key", "Key")
	Greyed.Hint := "not on a chord"
	Items := [_TAPD_Heading(2, "Head"), _TAPD_Action("none_such_action", "Plain"),
		_TAPD_Action("send_text", "Text"), Greyed, _TAPD_Action("run_program", "Program")]
	try {
		Data := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", Items, false, "gesture__tapd"))
		Bare := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", Items, false, ""))
		Foreign := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", Items, false, "tapd"))
	} finally GestureActionParameters := Saved
	Rows := Data["items"]
	AssertEqual(5, Rows.Length)
	AssertEqual("heading", Rows[1]["type"])
	AssertEqual(2, Rows[1]["level"])
	AssertEqual("Head", Rows[1]["text"])
	AssertEqual(3, Rows[1].Count)
	AssertEqual("action", Rows[2]["type"])
	AssertEqual("none_such_action", Rows[2]["id"])
	AssertEqual("Plain", Rows[2]["label"])
	AssertEqual(3, Rows[2].Count, "an action without a parameter has no editor and is enabled")
	AssertEqual("text", Rows[3]["parameter"])
	AssertEqual('kept "text"', Rows[3]["parameterValue"], "the binding's value prefills the editor")
	AssertEqual(5, Rows[3].Count)
	AssertEqual("key", Rows[4]["parameter"])
	AssertEqual("", Rows[4]["parameterValue"])
	AssertTrue(Rows[4]["disabled"])
	AssertEqual("not on a chord", Rows[4]["hint"])
	AssertEqual("program", Rows[5]["parameter"])
	AssertFalse(Rows[5].Has("disabled"), "a gesture binding can run a program")
	AssertFalse(Rows[5].Has("hint"))
	AssertEqual("", Bare["items"][3]["parameterValue"], "no binding, no stored value")
	Program := Foreign["items"][5]
	AssertTrue(Program["disabled"], "a binding that cannot run programs grays the row")
	AssertEqual(t("platform_reason.program_runner_unavailable"), Program["hint"])
	Own := _TAPD_Action("run_program", "Program")
	Own.Hint := "row reason"
	Ranked := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", [Own], false, "tapd"))
	AssertEqual("row reason", Ranked["items"][1]["hint"], "the row's own reason wins")
}
Test("action picker data: headings, actions and their parameter editors (action-picker-ui-data)",
	(*) => TAPW_With(TAPW_Scope(), _TAPD_Rows))

_TAPD_Workflows(F) {
	Owner := WorkflowsModule.Owner
	Choices := [Map("value", "wf1", "label", "First flow"), Map("value", "wf2", "label", "Second flow")]
	try {
		WorkflowsModule.Owner := {Choices: (Self) => Choices}
		Data := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", [_TAPD_Action("run_workflow", "Run")], false))
		Rows := Data["items"]
		AssertEqual(5, Rows.Length)
		AssertEqual(1, Rows[2]["level"])
		AssertEqual(t("dialog.action_picker.workflows_section"), Rows[2]["text"])
		for Index, Choice in Choices {
			Row := Rows[2 + Index]
			AssertEqual("preset", Row["type"])
			AssertEqual("run_workflow", Row["action"])
			AssertEqual(Choice["value"], Row["value"])
			AssertEqual(Choice["label"], Row["label"])
			AssertEqual(4, Row.Count, "an enabled preset without a reason")
		}
		AssertEqual("new_workflow", Rows[5]["type"])
		AssertEqual(t("dialog.action_picker.new_workflow"), Rows[5]["label"])

		WorkflowsModule.Owner := {Choices: (Self) => 0}
		Data := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", [_TAPD_Action("run_workflow", "Run")], false))
		AssertEqual(3, Data["items"].Length, "an unreadable list still offers a new workflow")

		Greyed := _TAPD_Action("run_workflow", "Run")
		Greyed.Hint := "no"
		Empty := _TAPD_Action("run_workflow", "Run")
		Empty.Hint := ""
		AssertEqual(1, _ActPickWeb_AppendSections([Greyed]).Length, "a grayed action lists no preset")
		AssertEqual(3, _ActPickWeb_AppendSections([Empty]).Length)
		Heading := _TAPD_Heading(1, "run_workflow")
		Heading.Id := "run_workflow"
		AssertEqual(1, _ActPickWeb_AppendSections([Heading]).Length, "only an action row offers it")
	} finally WorkflowsModule.Owner := Owner
}
Test("action picker data: the user's workflows follow the catalogue (action-picker-ui-data)",
	(*) => TAPW_With(TAPW_Scope(), _TAPD_Workflows))

_TAPD_Tray(Fixture) {
	global _MenuItemRefGreyedReasons, _MenuReloadReplayRoot, _TimingsCache
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Root := Menu()
		_MenuReloadReplayRoot := Root
		Fixture.Menus.Push(Root)
		Items := [_TAPD_Action("menu_command", "Menu")]
		AssertEqual(1, _ActPickWeb_AppendSections(Items).Length, "an empty tray adds no section")

		Debug := Menu(), Inner := Menu(), Other := Menu(), Second := Menu(), Again := Menu()
		RegisterMenuItem(Debug, "Window Spy", NoAction, _MR_ReplayIdentity("debug_menu", "window_spy"))
		RegisterMenuItem(Inner, "Open logs", NoAction, _MR_ReplayIdentity("debug_menu", "open_logs"))
		Debug.Add("Inner", Inner)
		Rows := [MenuRowEntry_Mark(Map("label", "Section", "action", NoAction, "checked", true), "one")]
		MenuRowEntry_NameList(Rows, "hotstring_category_menu/hotstring_category_sections")
		_MR_RenderRows(Other, Rows, "hotstring_category_sections", 1, 0)
		Debug.Add("Other", Other)
		RegisterMenuItem(Again, "Detailed log", NoAction, _MR_ReplayIdentity("debug_menu", "detailed_log"))
		Second.Add("Inner", Again)
		Root.Add("Debug", Debug)
		Root.Add("Second", Second)
		Fixture.Menus.Push(Inner, Other, Debug, Again, Second)
		Inner.Disable("Open logs")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("debug_menu", "open_logs"), "menu.category_off_reason")

		Choices := MenuItemRef_TrayChoices()
		Out := _ActPickWeb_AppendSections(Items)
		AssertEqual(t("dialog.action_picker.menu_section"), Out[2].Text)
		AssertEqual(1, Out[2].Level)
		Seen := "", Presets := Map()
		Loop Out.Length - 2 {
			Row := Out[A_Index + 2]
			if Row.Type == "heading" {
				Seen .= "H" . Row.Level . " " . Row.Text . "|"
				continue
			}
			AssertEqual("preset", Row.Type)
			AssertEqual("menu_command", Row.Action)
			Seen .= Row.Value . "|"
			Presets[Row.Value] := Row
		}
		Expected := ""
		Previous := ""
		for Choice in Choices {
			Path := Choice["path"]
			if Path[1] == "Debug" && Previous == ""
				Expected .= "H2 Debug|"
			if Path.Length == 2 && Path[2] != Previous
				Expected .= (Path[1] == "Second" ? "H2 Second|H3 " : "H3 ") . Path[2] . "|"
			Previous := Path.Length == 2 ? Path[2] : "-"
			if MENU_ITEM_REF_SWITCHES.Has(Choice["type"]) {
				for Mode in ["on", "off", "toggle"] {
					Expected .= Choice["value"] . ":" . Mode . "|"
					Preset := Presets[Choice["value"] . ":" . Mode]
					AssertEqual(LabelValue(Choice["leaf"], t("menu_command.mode." . Mode)), Preset.Label)
					AssertEqual(Choice["disabled"], Preset.Disabled)
					AssertEqual(Choice["hint"], Preset.Hint)
				}
			} else {
				Expected .= Choice["value"] . "|"
				AssertEqual(Choice["leaf"], Presets[Choice["value"]].Label)
				AssertEqual(Choice["disabled"], Presets[Choice["value"]].Disabled)
				AssertEqual(Choice["hint"], Presets[Choice["value"]].Hint)
			}
		}
		AssertEqual(4, Choices.Length, "the fixture tray holds four rows")
		AssertEqual(Expected, Seen, "each submenu opens one heading, at its depth, above its rows")
		AssertContains(Seen, ":toggle|", "a switch row offers its three modes")

		Data := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", Items, false))
		Row := _TAPD_Row(Data, "value", "debug_menu/open_logs")
		AssertTrue(Row["disabled"])
		AssertEqual(t("menu.category_off_reason"), Row["hint"])
		Plain := _TAPD_Row(Data, "value", "debug_menu/window_spy")
		AssertFalse(Plain.Has("disabled"))
		AssertFalse(Plain.Has("hint"))
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("action picker data: the tray rows under their submenus (action-picker-ui-data)",
	(*) => TAPW_With(TAPW_Scope(), (F) => _MRR_Run(_TAPD_Tray)))
