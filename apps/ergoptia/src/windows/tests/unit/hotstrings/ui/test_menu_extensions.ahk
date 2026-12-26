; tests/unit/hotstrings/ui/test_menu_extensions.ahk

; ==============================================================================
; MODULE: Extension Hotstring Menu Tests
; DESCRIPTION:
; What the extensions add to the Hotstrings menu, file by file, the order of the
; user's folders and files, and the end of the menus a list no longer needs.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Extensions =======
; =============================
; =============================

; Three extensions: one with a full file and an empty one, one that only feeds
; the driver's own families, one with nothing.
_HMX_Packs() {
	Section := (Name, Text, Count) => Map("name", Name, "description", Text, "count", Count)
	File := (Stem, Sections) => { category: "ext:one:" . Stem, path: "C:\none\" . Stem . ".toml", stem: Stem, sections: Sections }
	return [{ id: "one", name: "One", toml_files: [File("a", [Section("on1", "First", 3), Section("x", "Second", 4)]), File("b", [])] },
		{ id: "two", name: "Two", toml_files: [], bound_files: [1] }, { id: "three", name: "Three", toml_files: [], bound_files: [] }, { id: "four", name: "Four", toml_files: [] }]
}

_HMX_With(Body) {
	Calls := [], Shared := { Open: true }
	Fakes := [[t, (Key, *) => Key == "menu.extensions.hotstrings_of" ? "<%s>" : _HMP_Say(Key)], [IsCategoryGated, (Name) => Name == "Hotstrings" && Shared.Open], [FmtCount, (Count) => "n" . Count],
		[_HS_BoundCategoryRows, (Id) => Id == "two" ? { rows: [Map("label", "Bound", "action", (*) => 0)], total: 5 } : { rows: [], total: 0 }],
		[HotstringExtensions_Count, (Given, Packs, Open) => Open ? Packs[1].toml_files.Length * 10 : 0], [ReadFeatureStateV2, (Path) => (Calls.Push(Path), Map("enabled", InStr(Path, "on1") || InStr(Path, "groups.ext:one:a")))],
		[HotstringExtensions_SetCategoryEnabled, _HUI_Note(Calls, "category")], [HotstringExtensions_SetEnabled, _HUI_Note(Calls, "section")], [HotstringsExtensionScopeApply, _HUI_Note(Calls, "scope")],
		[LoggerError, (Module, Text, Reason := "") => Calls.Push("error " . Module . ": " . Format(Text, Reason))]]
	Run() {
		global _HotstringExtensionPacks, _HS_ExtensionsCacheLoaded
		_HotstringExtensionPacks := _HMX_Packs(), _HS_ExtensionsCacheLoaded := false
		Body(Calls, Shared)
	}
	_HMF_WithMenu(() => _HUI_With(Fakes, Run))
}

; The menus below an extension are inside its rows.
_HMX_Release(Rows) {
	for Row in Rows
		_HMP_Release(Row.Get("items", []))
}

_HMX_Rows() {
	Body(Calls, Shared) {
		global _HotstringExtensionPacks, _HS_ExtensionsCacheLoaded
		Rows := _HS_ExtensionRows("options")
		try {
			AssertExact("`n<One> (n20)`n"
				. "  [x] a (n10)`n"
				. "  > @menu.hotstrings.scope_enable_all`n"
				. "  > @menu.hotstrings.scope_disable_all`n"
				. "  > --`n"
				. "  > [x] First (n3)`n"
				. "  > Second (n4)`n"
				. "  [ ] b (n10)`n"
				. "  > @menu.hotstrings.scope_enable_all`n"
				. "  > @menu.hotstrings.scope_disable_all`n"
				. "  > --`n"
				. "  > @menu.extensions.empty (grey)`n"
				. "  @menu.hotstrings.scope_enable_all`n"
				. "  @menu.hotstrings.scope_disable_all`n"
				. "<Two> (n5)`n"
				. "  Bound`n"
				. "  @menu.hotstrings.scope_enable_all`n"
				. "  @menu.hotstrings.scope_disable_all`n"
				. "<Three> (n0)`n"
				. "  @menu.extensions.empty (grey)`n"
				. "<Four> (n0)`n"
				. "  @menu.extensions.empty (grey)", _HMR_Text(Rows))
			AssertExact("ext%3Aone%3Aa", Rows[1]["items"][1]["entry"].Key, "each file is found by its own name")
			Calls.Length := 0
			Built := Rows[1]["items"][1]["submenu"]
			for Label in ["@menu.hotstrings.scope_enable_all", "@menu.hotstrings.scope_disable_all", "First (n3)", "Second (n4)"]
				_HMR_Click(Built, Label)
			_HMR_Click(Rows, "<Two> (n5)", "@menu.hotstrings.scope_enable_all"), _HMR_Click(Rows, "<One> (n20)", "@menu.hotstrings.scope_disable_all")
			AssertExact("category:ext:one:a|1|options;category:ext:one:a|0|options;hotstrings.modules.ext:one:a.on1;section:hotstrings.modules.ext:one:a.on1|0|options;"
				. "hotstrings.modules.ext:one:a.x;section:hotstrings.modules.ext:one:a.x|1|options;scope:two|1|options;scope:one|0|options", _HUI_Join(Calls, ";"))
		} finally _HMX_Release(Rows)
		Shared.Open := false
		Rows := _HS_ExtensionRows()
		try AssertExact("<One> (n0)|a (n0) 0", Rows[1]["label"] . "|" . Rows[1]["items"][1]["label"] . " " . Rows[1]["items"][1]["checked"], "nothing works while hotstrings are off")
		finally _HMX_Release(Rows)
		_HotstringExtensionPacks := [], _HS_ExtensionsCacheLoaded := false
		AssertExact("`n@menu.extensions.empty (grey)", _HMR_Text(_HS_ExtensionRows()))
		AssertEqual(0, _HUI_With([[MenuRenderer_TemplateRows, (*) => false]], _HS_ExtensionRows).Length)
	}
	_HMX_With(Body)
}
Test("extension hotstring menu: each extension shows its files, their sections and what works (extension-hotstring-menu)", _HMX_Rows)

_HMX_Refused() {
	Body(Calls, Shared) {
		Before := _HMP_Live()
		Totals := 0, At := 0, Count := 0
		Refuse := (Args*) => (++Count == At ? false : _HMR_Real(MenuRenderer_TemplateRows, Args*))
		_HMX_Release(_HUI_With([[MenuRenderer_TemplateRows, Refuse]], _HS_ExtensionRows))
		Totals := Count
		AssertTrue(Totals > 4)
		loop Totals {
			At := A_Index, Count := 0
			AssertEqual(0, _HUI_With([[MenuRenderer_TemplateRows, Refuse]], _HS_ExtensionRows).Length, "refusal " . At)
			AssertEqual(Before, _HMP_Live(), "no menu is left behind, refusal " . At)
		}
		Fails(*) {
			throw Error("no family")
		}
		Cleanup(Menus) {
			_HMR_Real(_HS_PersonalReleaseMenus, Menus)
			throw Error("still open")
		}
		Calls.Length := 0
		Thrown := [_HS_ExtensionScopeCommandRows, Fails]
		AssertExact("Error: no family", _HUI_With([Thrown], () => _EXP_Answer(_HS_ExtensionRows)))
		AssertEqual(Before, _HMP_Live())
		Calls.Length := 0
		AssertExact("Error: no family", _HUI_With([Thrown, [_HS_PersonalReleaseMenus, Cleanup]], () => _EXP_Answer(_HS_ExtensionRows)))
		AssertExact("error Hotstrings: Extension menu cleanup failed after construction refusal: still open", Calls[Calls.Length])
		Calls.Length := 0, At := 1, Count := 0
		AssertExact("Error: still open", _HUI_With([[MenuRenderer_TemplateRows, Refuse], [_HS_PersonalReleaseMenus, Cleanup]], () => _EXP_Answer(_HS_ExtensionRows)))
		AssertFalse(InStr(_HUI_Join(Calls, ";"), "error"))
		_HUI_With([[MenuRenderer_CommandRow, (*) => 0]], () => AssertEqual(0, _HS_ExtensionScopeCommandRows("one", Map()).Length))
	}
	_HMX_With(Body)
}
Test("extension hotstring menu: a list that cannot be whole leaves nothing open (extension-hotstring-menu)", _HMX_Refused)





; ========================
; ========================
; ======= 2/ Order =======
; ========================
; ========================

_HMX_Order() {
	File := (Stem) => { path: Stem, stem: Stem }
	Files := [File("d"), File("B"), File("same"), File("a"), File("C"), File("SAME"), File("e")]
	Folder := (Inside := 0) => Map("tomls", IsObject(Inside) ? Inside : [], "subfolders", Map())
	Drawn := []
	Row(Given) {
		Drawn.Push(Given.stem)
		return Map("label", "file " . Given.stem . Drawn.Length, "submenu", Menu())
	}
	Body() {
		Owned := [], Rows := []
		try {
			AssertTrue(_HS_RenderTree(Map("B", Folder(), "d", Folder(), "a", Folder(Files.Clone()), "C", Folder(), "E", Folder(), "A", Folder()), Rows, Owned) == true)
			AssertExact("A a B C d E", _HMX_Labels(Rows), "folders by name, whatever their case")
			AssertExact("a B C d e same SAME", _HUI_Join(Drawn, " "), "files too, two of one name as they were found")
		} finally _HS_PersonalReleaseMenus(Owned)
	}
	Fakes := [[_HS_TomlFileRow, Row], [_HS_NodeTotal, (Node) => 0]]
	_HUI_With(Fakes, Body)
	; At the top of the user's folder.
	Top(Calls, Shared) {
		global _PersonalExtTree, ScriptInformation := Map()
		_PersonalExtTree := Map("", Folder(Files.Clone()), "z", Folder()), Drawn.Length := 0
		Rows := _HUI_With(Fakes, _HS_PersonalRows)
		try {
			AssertExact("a B C d e same SAME", _HUI_Join(Drawn, " "))
			AssertExact("z file a1 file B2 file C3 file d4 file e5 file same6 file SAME7", _HMX_Labels(Rows), "after the folders")
		} finally _HMP_Release(Rows)
		Before := _HMP_Live()
		_HMP_Refusal(Before)(_HUI_With([[_HS_TomlFileRow, (Given) => Given.stem == "e" ? 0 : Row(Given)], [_HS_NodeTotal, (Node) => 0]], _HS_PersonalRows), "file")
		AssertTrue(_PersonalExtTree.Has(""), "the folder itself stays as it was read")
	}
	_HMP_With(Top)
}
Test("personal hotstring menu: folders and files are in alphabetical order (extension-hotstring-menu)", _HMX_Order)

_HMX_Labels(Rows) {
	Labels := []
	for Row in Rows
		Labels.Push(Row["label"])
	return _HUI_Join(Labels, " ")
}

; A folder that cannot be drawn whole refuses the list above it.
_HMX_FolderRefusals() {
	Folder := (Files, Folders) => Map("tomls", Files, "subfolders", Folders)
	File := { path: "x", stem: "x" }
	Tree := Map("out", Folder([File], Map("in", Folder([], Map()), "lost", Map("unavailable", true))))
	Body() {
		Before := _HMP_Live()
		Build() {
			Rows := []
			Answer := _HS_RenderTree(Tree, Rows)
			if Answer
				_HMP_Release(Rows)
			else
				AssertEqual(0, Rows.Length)
			return Answer
		}
		Refused := (Answer, Index) => (AssertExact(0, Answer, "refusal " . Index), AssertEqual(Before, _HMP_Live()))
		Whole := []
		_HS_RenderTree(Tree, Whole)
		try AssertExact("`nout (1)`n"
				. "> in (1)`n"
				. "> lost — @healthcheck.state.unavailable — @menu.hotstrings.personal_directory_unavailable (grey)`n"
				. "> --`n"
				. "> file", _HMR_Text(Whole))
		finally _HMP_Release(Whole)
		AssertTrue(Build() == true)
		At := 0, Count := 0
		Refuse(Fn) => (Args*) => (++Count == At ? false : _HMR_Real(Fn, Args*))
		Fakes := [[MenuRenderer_TemplateRows, Refuse(MenuRenderer_TemplateRows)], [MenuRenderer_PersonalFolderCaptionPolicy, Refuse(MenuRenderer_PersonalFolderCaptionPolicy)]]
		AssertTrue(_HUI_With(Fakes, Build) == true)
		loop Count {
			At := A_Index, Total := Count, Count := 0
			Refused(_HUI_With(Fakes, Build), At)
			Count := Total
		}
		for Change in ["tree", "count"]
			Refused(_EXP_WithPorts(Map(MenuRenderer_FillTemplateChild, _HMP_Fill(Change)), Build), Change)
		Refused(_HUI_With([[MenuRenderer_PersonalFolderParentRow, (*) => Map("label", "x")]], Build), "caption")
		AssertTrue(_HUI_With([[_HS_PersonalUnavailableRow, (*) => 0]], Build) == true, "a folder that cannot be read may stay unnamed")
	}
	_HUI_With([[t, _HMP_Say], [_HS_TomlFileRow, (*) => Map("label", "file", "submenu", Menu())], [_HS_NodeTotal, (Node) => 1]], Body)
}
Test("personal hotstring menu: a folder is drawn whole or not at all (extension-hotstring-menu)", _HMX_FolderRefusals)





; ===============================
; ===============================
; ======= 3/ End of menus =======
; ===============================
; ===============================

_HMX_Ends() {
	Parent() {
		Built := Menu(), Child := Menu()
		Child.Add("in", (*) => 0), Built.Add("child", Child), Built.Add("row", (*) => 0)
		return Built
	}
	One := Parent(), Two := Parent()
	Counts := Map(One.Handle, -1)
	Count := (Handle) => Counts.Has(Handle) ? Counts[Handle] : _HMR_Real(TrayMenuHandleItemCount, Handle)
	AssertExact("Error: The owned personal menu handle is unavailable during release.", _HUI_With([[TrayMenuHandleItemCount, Count]], () => _EXP_Answer(() => _HS_PersonalReleaseMenus([One, Two]))))
	AssertEqual("0 0", _HMR_Real(TrayMenuHandleItemCount, One.Handle) . " " . _HMR_Real(TrayMenuHandleItemCount, Two.Handle), "the others are emptied all the same")
	Two := Parent()
	AssertExact("Error: The owned personal child menu is unavailable during release.", _HUI_With([[MenuFromHandle, (Handle) => 0]], () => _EXP_Answer(() => _HS_PersonalReleaseMenus([Two]))))
	; Two failures: the first one is told, whichever step fails next.
	Three := Parent(), Four := Parent(), Order := []
	Fails(Text) {
		throw Error(Text)
	}
	AssertExact("Error: first", _HUI_With([[TrayMenuSubmenuHandle, (Handle, Index) => Handle == Three.Handle ? Fails("first") : Fails("second")]], () => _EXP_Answer(() => _HS_PersonalReleaseMenus([Three, Four]))))
	Three := Parent(), Four := Parent()
	AssertExact("Error: first", _HUI_With([[MenuDispatcher_PruneMenu, (Given) => (Order.Push(1), Fails(Order.Length == 1 ? "first" : "later"))]], () => _EXP_Answer(() => _HS_PersonalReleaseMenus([Three, Four]))))
	AssertEqual(4, Order.Length, "each menu is given its end once")
	Three := Parent(), Order.Length := 0
	_HUI_With([[MenuDispatcher_PruneMenu, (Given) => Order.Push(1)]], () => _HS_PersonalReleaseMenus([Three, Three]))
	AssertEqual(2, Order.Length, "a menu listed twice ends once, with its child")
}
Test("personal hotstring menu: every menu ends, and the first failure is told (extension-hotstring-menu)", _HMX_Ends)





; ===========================
; ===========================
; ======= 4/ Switches =======
; ===========================
; ===========================

_HMX_Language() {
	Calls := [], Closed := ""
	Fakes := [[t, _HMP_Say], [ManifestFeaturesForSection, (Section) => [Map("path", Section . ".a")]], [IsCategoryGated, (Name) => Name != Closed], [HotstringsLanguageName, (Locale) => "<" . Locale . ">"],
		[ReadFeatureStateV2, (Path) => (Calls.Push(Path), Map("enabled", InStr(Path, "hotstrings.") == 1))], [NotifyFeature, _HUI_Note(Calls, "notice")], [ToggleLanguageAllSections, (Pack, On) => (Calls.Push("toggle " . Pack["id"] . " " . On), 1)]]
	Pack := Map("id", "french", "locale", "fr", "categories", [Map("v1", "FrenchWords", "v2", "words"), Map("v1", "FrenchMagic", "v2", "magic")])
	Body() {
		Row := _HS_LanguageSwitchRow(Pack)
		AssertExact("`n[x] @menu.hotstrings.enable_all_sections", _HMR_Text([Row]))
		AssertExact("hotstrings.words.a hotstrings.magic.a", _HUI_Join(Calls, " "), "every section of the language is asked")
		Calls.Length := 0, Row["action"].Call()
		AssertExact("toggle french 0;notice:<fr>|0", _HUI_Join(Calls, ";"), "a click turns the language to its other state and says it")
		for Name in ["FrenchWords", "FrenchMagic"] {
			Closed := Name
			AssertExact("`n[ ] @menu.hotstrings.enable_all_sections", _HMR_Text([_HS_LanguageSwitchRow(Pack)]), "one closed category is enough")
		}
	}
	_HUI_With(Fakes, Body)
}
Test("hotstring menu switches: a language is ticked when all of it is on (extension-hotstring-menu)", _HMX_Language)

_HMX_FileCommand() {
	Calls := []
	Body() {
		AssertExact("`n@menu.hotstrings.open_file", _HMR_Text([_HS_CategoryFileRow(A_ScriptFullPath)]))
		Row := _HS_CategoryFileRow(A_ScriptFullPath . ".none")
		AssertTrue(Row["disabled"] == true, "a file that is gone cannot be opened")
		_HS_CategoryFileRow(A_ScriptFullPath)["action"].Call(), _HS_CategoryFileRow(A_ScriptFullPath, _HUI_Note(Calls, "own"))["action"].Call()
		AssertExact("open " . A_ScriptFullPath . ":;own:", _HUI_Join(Calls, ";"))
		AssertExact(0, _HS_CategoryFileRow(A_ScriptFullPath, Map()))
		AssertExact(0, _HS_CategoryFileRow(A_ScriptFullPath, 1))
	}
	_HUI_With([[t, _HMP_Say], [_MakeOpenFileFn, (Path) => _HUI_Note(Calls, "open " . Path)]], Body)
}
Test("hotstring menu switches: a category opens its file while it is there (extension-hotstring-menu)", _HMX_FileCommand)
