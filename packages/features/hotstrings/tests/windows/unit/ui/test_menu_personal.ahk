; tests/unit/hotstrings/ui/test_menu_personal.ahk

; ==============================================================================
; MODULE: Personal Hotstring Menu Tests
; DESCRIPTION:
; The user's own hotstrings in the menu: the main file with its sections and its
; default one, the other files in their folders with the settings of each, and
; what the extensions add. A list that cannot be built whole is not shown, and
; every menu opened for it is given back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Main file =======
; ============================
; ============================

; The text of a key; a label with its value keeps the form the driver gives it.
_HMP_Say(Key, *) => Key == "common.label_value" ? Key : "@" . Key

; Builds and answers the text; the menus opened for the rows are given back.
_HMP_Drawn(Build) {
	Rows := Build()
	try return _HMR_Text(Rows)
	finally _HMP_Release(Rows)
}

_HMP_Release(Rows) {
	Menus := []
	for Row in Rows
		if Row.Has("submenu") && Row["submenu"] is Menu
			Menus.Push(Row["submenu"])
	_HS_PersonalReleaseMenus(Menus)
}

; The user's main file: two working sections of the same name, a line, one off.
_HMP_Document() {
	Section := (Name, Count) => Map("description", Name, "entries", StrSplit(Format("{:0" . Count . "}", 0)))
	return Map("sections_order", ["one", "-", "Two", "gone", "three", "four", "five"],
		"sections", Map("one", Section("Words", 3), "Two", Section("Words", 4), "three", Section("Names", 5), "four", Section("Odd", 1), "five", Section("Text", 1)))
}

_HMP_Fakes(Calls, Shared) {
	Row := (Path, Label, Gate) => InStr(Path, "four") ? "" : Map("label", Label, "checked", InStr(Path, "one") > 0, "action", _HUI_Note(Calls, "section " . Path . " " . Gate))
	return [[t, _HMP_Say], [IsCategoryGated, (Name) => !Shared.Closed.Has(Name)], [ReadPersonalToml, () => Shared.Document], [FmtCount, (Count) => "n" . Count], [GetCategoryTitle, (Name) => "<" . Name . ">"],
		[MenuRowWithLabel, Row], [_EditorPrefGet, (Name, Default) => Name == "default_section" && Shared.Chosen !== 0 ? Shared.Chosen : Default], [_EditorCloseOnAddEnabled, () => 1],
		[_SetPersonalDefaultSection, (Name, *) => Calls.Push("default " . Name)], [_MakeOpenFileFn, (Path) => _HUI_Note(Calls, "open " . Path)],
		[OpenPersonalEditor, _HUI_Note(Calls, "editor")], [OpenPersonalEditorImport, _HUI_Note(Calls, "import")], [_TogglePersonalCloseOnAdd, (*) => Calls.Push("close")],
		[HS_TogglePersonalAllSections, (Enabled, Options) => (Calls.Push("all " . Enabled . " " . Options.Count), 1)], [_HS_SelectionNotice, _HUI_Note(Calls, "notice")],
		[PersonalFileControls, "ForPath", (Path) => 0], [LoggerError, (Module, Text, Reason := "") => Calls.Push("error " . Module . ": " . Format(Text, Reason))]]
}

; Runs Body with the user's main file in the menu's globals.
_HMP_With(Body, Chosen := "Two") {
	Calls := [], Shared := { Closed: Map(), Document: _HMP_Document(), Chosen: Chosen }
	Run() {
		global Features, ScriptInformation, _PersonalExtTree, _PrevDefaultLabel
		Saved := IsSet(_PrevDefaultLabel) ? _PrevDefaultLabel : unset
		Features := Map("hotstrings", Map("personal", Map("one", Map("enabled", true), "two", Map("enabled", true), "three", Map("enabled", false), "gone", Map("enabled", true), "four", Map(), "five", "text")))
		ScriptInformation := Map("PersonalTomlPath", A_ScriptFullPath), _PersonalExtTree := Map(), _PrevDefaultLabel := "old"
		try Body(Calls, Shared)
		finally _PrevDefaultLabel := IsSet(Saved) ? Saved : unset
	}
	_HMF_WithMenu(() => _HUI_With(_HMP_Fakes(Calls, Shared), Run))
}

_HMP_Main() {
	Body(Calls, Shared) {
		global _PrevDefaultLabel, ScriptInformation, Features
		Rows := _HS_PersonalRows()
		try {
			AssertExact("`n[x] <Personal> (n7)`n"
				. "> @menu.hotstrings.scope_enable_all`n"
				. "> @menu.hotstrings.scope_disable_all`n"
				. "> --`n"
				. "> @menu.hotstrings.open_editor`n"
				. "> @menu.hotstrings.import`n"
				. "> @menu.hotstrings.open_file`n"
				. "> --`n"
				. "> @menu.hotstrings.default_category_prefixWords #2`n"
				. ">   @menu.hotstrings.default_none`n"
				. ">   --`n"
				. ">   Words`n"
				. ">   [x] Words #2`n"
				. ">   Names`n"
				. ">   Odd`n"
				. ">   Text`n"
				. "> [x] @menu.hotstrings.close_on_add`n"
				. "> --`n"
				. "> [x] Words (n3)`n"
				. "> --`n"
				. "> Words #2 (n4)`n"
				. "> Names (n5)`n"
				. "> Text (n1)", _HMR_Text(Rows))
			AssertEqual("personal", Rows[1]["entry"].Key)
			AssertExact("Words #2", _PrevDefaultLabel, "the row to rename when the user picks another one")
			Built := Rows[1]["submenu"]
			Prefix := "@menu.hotstrings.", Parent := Prefix . "default_category_prefixWords #2"
			for Path in [[Prefix . "scope_enable_all"], [Prefix . "scope_disable_all"], [Prefix . "open_editor"], [Prefix . "import"], [Prefix . "open_file"],
					[Parent, Prefix . "default_none"], [Parent, "Words"], [Parent, "Words #2"], [Prefix . "close_on_add"], ["Words (n3)"], ["Words #2 (n4)"]]
				_HMR_Click(Built, Path*)
			AssertExact("all 1 0;notice:@menu.hotstrings.personal_header|1|1;all 0 0;notice:@menu.hotstrings.personal_header|0|1;editor:;import:;open " . A_ScriptFullPath . ":;"
				. "default `;default one;default Two;close;section hotstrings.personal.one Hotstrings:;section hotstrings.personal.two Hotstrings:", _HUI_Join(Calls, ";"))
		} finally _HMP_Release(Rows)
		First := () => StrSplit(_HMP_Drawn(_HS_PersonalRows), "`n")[2]
		for Name in ["Hotstrings", "Personal"] {
			Shared.Closed := Map(Name, true)
			AssertExact("[ ] <Personal> (n0)", First(), "nothing works behind the gate of " . Name)
		}
		Shared.Closed := Map(), Features["hotstrings"].Delete("personal")
		AssertExact("[ ] <Personal> (n0)", First(), "no choice made yet")
		Shared.Document["sections_order"] := ["one"]
		AssertExact("`n[ ] <Personal> (n0)`n"
			. "> @menu.hotstrings.scope_enable_all`n"
			. "> @menu.hotstrings.scope_disable_all`n"
			. "> --`n"
			. "> @menu.hotstrings.open_editor`n"
			. "> @menu.hotstrings.import`n"
			. "> @menu.hotstrings.open_file`n"
			. "> --`n"
			. "> @menu.hotstrings.default_category_prefixTwo`n"
			. ">   @menu.hotstrings.default_none`n"
			. ">   --`n"
			. ">   Words`n"
			. "> [x] @menu.hotstrings.close_on_add`n"
			. "> --`n"
			. "> [x] Words (n3)", _HMP_Drawn(_HS_PersonalRows), "a line before the only section")
		AssertExact("`n[ ] <Personal> (n0)`n"
			. "> @menu.hotstrings.scope_enable_all`n"
			. "> @menu.hotstrings.scope_disable_all`n"
			. "> --`n"
			. "> @menu.hotstrings.open_editor`n"
			. "> @menu.hotstrings.open_file`n"
			. "> --`n"
			. "> @menu.hotstrings.default_category_prefixTwo`n"
			. ">   @menu.hotstrings.default_none`n"
			. ">   --`n"
			. ">   Words`n"
			. "> [x] @menu.hotstrings.close_on_add`n"
			. "> --`n"
			. "> [x] Words (n3)", _HMP_Drawn(() => _HUI_With([[_HS_PersonalImportRow, (*) => 0]], _HS_PersonalRows)), "a row that is refused leaves the other")
		Shared.Document["sections_order"] := []
		AssertExact("`n[ ] <Personal> (n0)`n"
			. "> @menu.hotstrings.scope_enable_all`n"
			. "> @menu.hotstrings.scope_disable_all`n"
			. "> --`n"
			. "> @menu.hotstrings.open_editor`n"
			. "> @menu.hotstrings.import`n"
			. "> @menu.hotstrings.open_file`n"
			. "> --`n"
			. "> @menu.hotstrings.default_category_prefixTwo`n"
			. ">   @menu.hotstrings.default_none`n"
			. ">   --`n"
			. "> [x] @menu.hotstrings.close_on_add", _HMP_Drawn(_HS_PersonalRows))
		_PrevDefaultLabel := "kept"
		for Missing in [Map(), Map("PersonalTomlPath", A_ScriptFullPath . ".none")] {
			ScriptInformation := Missing
			AssertEqual(0, _HS_PersonalRows().Length, "no file, no row")
		}
		AssertExact("kept", _PrevDefaultLabel)
	}
	_HMP_With(Body)
}
Test("personal hotstring menu: the main file shows its sections, its default one and its commands (personal-hotstring-menu)", _HMP_Main)

_HMP_Default() {
	Label(Chosen) {
		Text := ""
		_HMP_With((*) => Text := _HMP_Drawn(_HS_PersonalRows), Chosen)
		Found := ""
		for Line in StrSplit(Text, "`n")
			if InStr(Line, "default_category_prefix") || InStr(Line, "[x]") && InStr(Line, ">   ")
				Found .= Trim(Line, "> ") . ";"
		return Found
	}
	AssertExact("@menu.hotstrings.default_category_prefix@menu.hotstrings.default_none;[x] @menu.hotstrings.default_none;", Label(0))
	AssertExact("@menu.hotstrings.default_category_prefixlost;", Label("lost"), "a section that is gone is still named")
}
Test("personal hotstring menu: the section new words go to is named (personal-hotstring-menu)", _HMP_Default)

; How many rows the menus of the driver answer for.
_HMP_Live() {
	global _MenuDispatchCallbacks
	return _MenuDispatchCallbacks.Count
}

_HMP_OtherRowsDoNotCount() {
	global _MenuDispatchCallbacks
	static DEAD_ROW := 0xFFFFFF
	_MenuDispatchCallbacks[DEAD_ROW] := (*) => 0
	try {
		_HMP_With((*) => AssertEqual(0, _HMP_Live(), "a menu starts without the rows of another test"))
		AssertTrue(_MenuDispatchCallbacks.Has(DEAD_ROW), "which are put back")
	} finally _MenuDispatchCallbacks.Delete(DEAD_ROW)
}
Test("personal hotstring menu: the rows another test left do not count (personal-hotstring-menu)", _HMP_OtherRowsDoNotCount)

; A builder that answered no rows gave back every menu it had opened.
_HMP_Refusal(Before) => (Answer, Index) => (_HMR_Empty(Answer, Index), AssertEqual(Before, _HMP_Live(), "no menu is left behind, refusal " . Index))

; The rest of the renderer answers as usual, but the tree of a child is Changed.
_HMP_Fill(Change) {
	return (_This, Child, Key, Commands, Getters, Providers, &Whole) => (Added := (Func.Prototype.Call)(MenuRenderer_FillTemplateChild, Child, Key, Commands, Getters, Providers, &Real),
		Whole := Change == "tree" ? false : Real, Change == "count" ? Added + 1 : Added)
}

; The options given by the caller reach the switch of the whole file.
_HMP_Options() {
	Body(Calls, Shared) {
		Rows := _HS_PersonalRows(Map("x", 1))
		try _HMR_Click(Rows[1]["submenu"], "@menu.hotstrings.scope_enable_all")
		finally _HMP_Release(Rows)
		AssertExact("all 1 1;notice:@menu.hotstrings.personal_header|1|1", _HUI_Join(Calls, ";"))
	}
	_HMP_With(Body)
}
Test("personal hotstring menu: the caller's options are kept (personal-hotstring-menu)", _HMP_Options)

_HMP_Refused() {
	Body(Calls, Shared) {
		global _PersonalExtTree
		File := (Stem) => { path: Stem, stem: Stem, sections: [], count: 0 }
		_PersonalExtTree := Map("", Map("subfolders", Map(), "tomls", [File("top"), File("zz")]))
		Before := _HMP_Live()
		_HMR_EachRefused([MenuRenderer_TemplateRows, MenuRenderer_CheckRow, MenuRenderer_GroupRow, _HS_TomlFileRow, _HS_RenderTree], _HS_PersonalRows, _HMP_Refusal(Before))
		_PersonalExtTree := Map()
		for Change in ["tree", "count"]
			_HMP_Refusal(Before)(_EXP_WithPorts(Map(MenuRenderer_FillTemplateChild, _HMP_Fill(Change)), _HS_PersonalRows), Change)
		; The section to click has to be declared as a choice.
		Kind(Definition) => _HUI_With([[_MR_FindItemById, (Args*) => Args[1] == "hotstring_personal_default_choice" ? Definition : _HMR_Real(_MR_FindItemById, Args*)]], _HS_PersonalRows)
		for Definition in [Map("type", "command"), 0]
			_HMP_Refusal(Before)(Kind(Definition), "kind " . A_Index)
		Calls.Length := 0
		Fails(*) {
			throw Error("no label")
		}
		AssertExact("Error: no label", _HUI_With([[MenuRowWithLabel, Fails]], () => _EXP_Answer(_HS_PersonalRows)))
		AssertEqual(Before, _HMP_Live(), "an error leaves no menu behind either")
		AssertEqual(0, Calls.Length)
		Cleanup(Menus) {
			_HMR_Real(_HS_PersonalReleaseMenus, Menus)
			throw Error("still open")
		}
		AssertExact("Error: no label", _HUI_With([[MenuRowWithLabel, Fails], [_HS_PersonalReleaseMenus, Cleanup]], () => _EXP_Answer(_HS_PersonalRows)), "the first failure is the one told")
		AssertExact("error Hotstrings: Personal menu cleanup failed after construction refusal: still open", _HUI_Join(Calls, ";"))
		Calls.Length := 0
		AssertExact("Error: still open", _HUI_With([[MenuRenderer_GroupRow, (*) => 0], [_HS_PersonalReleaseMenus, Cleanup]], () => _EXP_Answer(_HS_PersonalRows)))
		AssertEqual(0, Calls.Length)
	}
	_HMP_With(Body)
}
Test("personal hotstring menu: a list that cannot be whole is not shown and leaves nothing open (personal-hotstring-menu)", _HMP_Refused)





; ==============================
; ==============================
; ======= 2/ Other files =======
; ==============================
; ==============================

; A file the driver adopted: sections « a » on and « b » off; Shared.Lacks names
; the settings its text cannot hold.
_HMP_Owner(Calls, Shared) {
	Owner := { Base: PersonalFileAdoptedOwner.Prototype, sectionNames: ["a", "b"], counts: Map("a", 3, "b", 4), source: Map("label", "My file") }
	Owner.DefineProp("Selected", { Call: (This, Section) => Section != "b" })
	Owner.DefineProp("Resolve", { Call: (This, Section) => { Delay: Section == "a" ? 0.75 : Section == "" ? 0.6 : 0.25, Priority: 7, Color: "#123456", ShowTooltip: Section == "a" } })
	Owner.DefineProp("MetadataAvailable", { Call: (This, Section, Field) => InStr("delay priority color show_tooltip", Field) && Field != "" && !Shared.Lacks.Has(Section . "." . Field) })
	Owner.DefineProp("ActiveCount", { Call: (This, *) => 3 })
	Owner.DefineProp("Commit", { Call: (This, Section, Field, Value, Options := 0) => (Calls.Push(Section . "." . Field . "=" . Value . (Options is Map ? " options" : "")), "done") })
	return Owner
}

_HMP_WithOwner(Body) {
	Calls := [], Shared := { Lacks: Map() }, Owner := _HMP_Owner(Calls, Shared)
	Fakes := [[t, _HMP_Say], [FmtCount, (Count) => "n" . Count], [PersonalFileControls, "ForPath", (Path) => InStr(Path, "refused") ? 0 : Owner], [PersonalFileControls, "IsCurrent", (Given) => Given == Owner],
		[_MakeOpenFileFn, (Path) => _HUI_Note(Calls, "open " . Path)], [LoggerError, (Module, Text, Reason := "") => Calls.Push("error " . Module . ": " . Format(Text, Reason))]]
	_HUI_With(Fakes, () => Body(Calls, Shared, Owner))
}

_HMP_FileRow() {
	Body(Calls, Shared, Owner) {
		Draw(File) => _HMP_Drawn(() => [_HS_TomlFileRow(File)])
		File := { path: "C:\f.toml", stem: "f", sections: [Map("description", "Own", "count", 9)], count: 9 }
		AssertExact("`nf (n3)`n"
			. "> @menu.hotstrings.open_file`n"
			. "> --`n"
			. "> [x] @menu.common.enabled`n"
			. "> @hs_config.label_delay: 600`n"
			. "> @hs_config.label_priority: 7`n"
			. "> @hs_config.label_color: #123456`n"
			. "> @hs_config.label_tooltip`n"
			. "> [x] a (n3)`n"
			. ">   [x] @menu.common.enabled`n"
			. ">   @hs_config.label_delay: 750`n"
			. ">   @hs_config.label_priority: 7`n"
			. ">   @hs_config.label_color: #123456`n"
			. ">   [x] @hs_config.label_tooltip`n"
			. "> b (n4)`n"
			. ">   @menu.common.enabled`n"
			. ">   @hs_config.label_delay: 250`n"
			. ">   @hs_config.label_priority: 7`n"
			. ">   @hs_config.label_color: #123456`n"
			. ">   @hs_config.label_tooltip", Draw(File))
		File.path := "C:\refused.toml"
		AssertExact("`nf (n0)`n"
			. "> @menu.hotstrings.open_file`n"
			. "> @healthcheck.state.unavailable — @menu.hotstrings.personal_file_unavailable (grey)`n"
			. "> Own (n9) (grey)", Draw(File), "a file that is not used says so and works on nothing")
		File.path := "C:\f.toml"
		Row := _HS_TomlFileRow(File)
		try {
			_HMR_Click(Row["submenu"], "@menu.hotstrings.open_file")
			AssertExact("open C:\f.toml:", Calls.Pop())
		} finally _HMP_Release([Row])
		Before := _HMP_Live()
		Refused := (Answer, Index) => (AssertExact(0, Answer, "refusal " . Index), AssertEqual(Before, _HMP_Live()))
		File.path := "C:\refused.toml"
		_HMR_EachRefused([MenuRenderer_PersonalFileCaptionPolicy, MenuRenderer_TemplateRows], () => _HS_TomlFileRow(File), Refused)
		for Change in ["tree", "count"]
			Refused(_EXP_WithPorts(Map(MenuRenderer_FillTemplateChild, _HMP_Fill(Change)), () => _HS_TomlFileRow(File)), Change)
		Refused(_HUI_With([[MenuRenderer_PersonalFileParentRow, (*) => Map("label", "x")]], () => _HS_TomlFileRow(File)), "caption")
		Bare := _HUI_With([[_HS_PersonalUnavailableRow, (*) => 0]], () => Draw(File))
		AssertFalse(InStr(Bare, "personal_file_unavailable"), "without its text the file is still listed")
		AssertTrue(InStr(Bare, "Own (n9)") > 0)
	}
	_HMP_WithOwner(Body)
}
Test("personal hotstring menu: a file shows its settings and those of its sections (personal-hotstring-menu)", _HMP_FileRow)

_HMP_FileCleanup() {
	Body(Calls, Shared, Owner) {
		File := { path: "C:\refused.toml", stem: "f", sections: [], count: 0 }
		Tree := Map("folder", Map("subfolders", Map(), "tomls", [File]))
		Fails(*) {
			throw Error("no caption")
		}
		Cleanup(Menus) {
			_HMR_Real(_HS_PersonalReleaseMenus, Menus)
			throw Error("still open")
		}
		for Builder in [() => _HS_TomlFileRow(File), () => _HS_RenderTree(Tree, [])] {
			Build := Builder
			Before := _HMP_Live(), Calls.Length := 0
			Thrown := A_Index == 1 ? [MenuRenderer_TemplateRows, Fails] : [_HS_TomlFileRow, Fails], Refusal := [Thrown[1], (*) => false]
			AssertExact("Error: no caption", _HUI_With([Thrown], () => _EXP_Answer(Build)))
			AssertEqual("0 " . Before, Calls.Length . " " . _HMP_Live())
			AssertExact("Error: no caption", _HUI_With([Thrown, [_HS_PersonalReleaseMenus, Cleanup]], () => _EXP_Answer(Build)))
			AssertExact("error Hotstrings: Personal menu cleanup failed after construction refusal: still open", _HUI_Join(Calls, ";"))
			AssertExact("Error: still open", _HUI_With([Refusal, [_HS_PersonalReleaseMenus, Cleanup]], () => _EXP_Answer(Build)))
			AssertEqual("1 " . Before, Calls.Length . " " . _HMP_Live())
		}
		AssertExact("TypeError: A personal folder level returns its rows to the level above it.", _EXP_Answer(() => _HS_RenderTree(Tree, "text")))
	}
	_HMP_WithOwner(Body)
}
Test("personal hotstring menu: a file or folder that fails gives its menus back (personal-hotstring-menu)", _HMP_FileCleanup)

_HMP_FileSettings() {
	Body(Calls, Shared, Owner) {
		Rows := _HS_PersonalFileControlRows(Owner, "a", Map("x", 1))
		AssertExact("`n[x] @menu.common.enabled`n"
			. "@hs_config.label_delay: 750`n"
			. "@hs_config.label_priority: 7`n"
			. "@hs_config.label_color: #123456`n"
			. "[x] @hs_config.label_tooltip", _HMR_Text(Rows))
		_HUI_With([[_HS_PromptPersonalFileField, (Given, Args*) => Calls.Push("ask " . _HUI_Join(Args))]], () => _HMP_ClickAll(Rows))
		AssertExact("a.enabled=0 options;ask a|delay;ask a|priority;ask a|color;a.show_tooltip=0 options", _HUI_Join(Calls, ";"))
		Calls.Length := 0
		_HUI_With([[_HS_PromptPersonalFileField, (*) => 0]], () => _HMP_ClickAll(_HS_PersonalFileControlRows(Owner, "b")))
		AssertExact("b.enabled=1 options;b.show_tooltip=1 options", _HUI_Join(Calls, ";"))
		for Field in ["delay", "priority", "color", "show_tooltip"]
			Shared.Lacks["a." . Field] := true
		AssertExact("`n[x] @menu.common.enabled`n"
			. "@hs_config.label_delay: 750 — @menu.hotstrings.personal_metadata_unavailable (grey)`n"
			. "@hs_config.label_priority: 7 — @menu.hotstrings.personal_metadata_unavailable (grey)`n"
			. "@hs_config.label_color: #123456 — @menu.hotstrings.personal_metadata_unavailable (grey)`n"
			. "[x] @hs_config.label_tooltip — @menu.hotstrings.personal_metadata_unavailable (grey)", _HMR_Text(_HS_PersonalFileControlRows(Owner, "a")), "a setting the file cannot hold is grayed and says why")
		AssertEqual(0, _HUI_With([[_MR_GetMenuDef, (*) => false]], () => _HS_PersonalFileControlRows(Owner, "a")).Length)
		_HUI_With([[MenuRenderer_CheckRow, (*) => 0]], () => AssertEqual(3, _HS_PersonalFileControlRows(Owner, "a").Length, "a row that is refused leaves the others"))
	}
	_HMP_WithOwner(Body)
}
Test("personal hotstring menu: each setting of a file shows its value and changes alone (personal-hotstring-menu)", _HMP_FileSettings)

_HMP_ClickAll(Rows) {
	for Row in Rows
		Row["action"].Call()
}

_HMP_Unavailable() {
	Read(Args*) => _HUI_With([[t, _HMP_Say]], () => _HS_PersonalUnavailableRow(Args*))
	AssertExact("`n@healthcheck.state.unavailable (grey: menu.hotstrings.personal_file_unavailable)`n"
			. "@healthcheck.state.unavailable (grey: menu.hotstrings.personal_directory_unavailable)`n"
			. "My folder — @healthcheck.state.unavailable (grey: menu.hotstrings.personal_directory_unavailable)", _HMR_Text([Read("file"), Read("directory"), Read("directory", "My folder")]))
	AssertExact(0, _HUI_With([[MenuRenderer_CommandRow, (*) => 0]], () => _HS_PersonalUnavailableRow("directory", "x")))
	Seen := []
	_HUI_With([[MenuRenderer_CommandRow, (Menu, Id, Commands, Getters) => (Seen.Push(Commands[Id].Call()), 0)]], () => _HS_PersonalUnavailableRow("file"))
	AssertExact(0, Seen[1], "nothing is behind it")
}
Test("personal hotstring menu: what could not be read says so (personal-hotstring-menu)", _HMP_Unavailable)

_HMP_Prompt() {
	Body(Calls, Shared, Owner) {
		Answer := { Result: "OK", Value: "typed" }
		Ask(Field) {
			Calls.Length := 0
			Fakes := [[Ui_InputBox, (Args*) => (Calls.Push("ask " . _HUI_Join(Args)), Answer)], [_HS_PersonalFileFieldAnswer, (Given, Args*) => (Calls.Push("answer " . _HUI_Join(Args)), "kept")]]
			Result := _HUI_With(Fakes, () => _HS_PromptPersonalFileField(Owner, "a", Field))
			return _HUI_Join(Calls, ";") . " = " . Result
		}
		AssertExact("ask @hs_config.label_delay|My file|w340 h140|750;answer a|delay|typed = kept", Ask("delay"))
		AssertExact("ask @hs_config.label_priority|My file|w340 h140|7;answer a|priority|typed = kept", Ask("priority"))
		AssertExact("ask @hs_config.label_color|My file|w340 h140|#123456;answer a|color|typed = kept", Ask("color"))
		Answer.Result := "Cancel"
		AssertExact("ask @hs_config.label_color|My file|w340 h140|#123456 = ", Ask("color"))
	}
	_HMP_WithOwner(Body)
}
Test("personal hotstring menu: a prompt proposes the value in use (personal-hotstring-menu)", _HMP_Prompt)
