; tests/unit/hotstrings/ui/test_menu_families.ahk

; ==============================================================================
; MODULE: Hotstring Menu Families Tests
; DESCRIPTION:
; The families the Hotstrings menu lists and the counts beside them: each bundled
; category, the dynamic one, what an extension supplies, and the user's own
; folders of files. A count holds the hotstrings that work now, a family is
; ticked only while one does, and the total is the sum of them all.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Families =======
; ===========================
; ===========================

; Runs Body with the menu's own globals put back afterwards.
_HMF_WithMenu(Body) {
	global Features, SubMenus, HotstringCategoriesStd, HotstringCategoriesErgopti, _HotstringBoundSources, _HS_GrandTotalCache
	global _HS_GrandTotalReadOwner, _TomlCountCache, ScriptInformation, _LegacyTopCategoryMap, _PersonalExtTree, _HS_PreScanPersonalCacheLoaded
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns, _MenuDispatchClickSequences, _MenuDispatchOwnerHandles
	global _ExtTotalPersonalCounterGlobal, _ParseExtTomlSectionsCache, _HS_ExtensionsCacheLoaded, _HS_ExtensionsCache, _HotstringExtensionPacks, _V1CatToV2CatMap
	Names := ["Features", "SubMenus", "HotstringCategoriesStd", "HotstringCategoriesErgopti", "_HotstringBoundSources", "_HS_GrandTotalCache",
		"_HS_GrandTotalReadOwner", "_TomlCountCache", "ScriptInformation", "_LegacyTopCategoryMap", "_PersonalExtTree", "_HS_PreScanPersonalCacheLoaded",
		"_ParseExtTomlSectionsCache", "_HS_ExtensionsCacheLoaded", "_HS_ExtensionsCache", "_HotstringExtensionPacks", "_V1CatToV2CatMap"]
	Saved := Map()
	; The runner leaves some of them without a value.
	for Name in Names
		try Saved[Name] := %Name%
	Counter := _ExtTotalPersonalCounterGlobal.value
	; The rows other tests left are dead: the first menu given back would sweep them too.
	Rows := ["_MenuDispatchCallbacks", "_MenuDispatchLastFire", "_MenuDispatchTokens", "_MenuDispatchCheckedFns",
		"_MenuDispatchClickSequences", "_MenuDispatchOwnerHandles"]
	for Name in Rows
		Saved[Name] := %Name%, %Name% := Map()
	try return Body.Call()
	finally {
		for Name, Value in Saved
			%Name% := Value
		for Name in Names
			if !Saved.Has(Name)
				_HMF_Forget(Name)
		_ExtTotalPersonalCounterGlobal.value := Counter
	}
}

; Leaves one of the menu's globals without a value again.
_HMF_Forget(Name) {
	global SubMenus, HotstringCategoriesStd, HotstringCategoriesErgopti, _LegacyTopCategoryMap, _HotstringBoundSources, _ParseExtTomlSectionsCache, _V1CatToV2CatMap
	switch Name {
		case "SubMenus": SubMenus := unset
		case "HotstringCategoriesStd": HotstringCategoriesStd := unset
		case "HotstringCategoriesErgopti": HotstringCategoriesErgopti := unset
		case "_LegacyTopCategoryMap": _LegacyTopCategoryMap := unset
		case "_HotstringBoundSources": _HotstringBoundSources := unset
		case "_ParseExtTomlSectionsCache": _ParseExtTomlSectionsCache := unset
		case "_V1CatToV2CatMap": _V1CatToV2CatMap := unset
		default: throw Error("The menu global " . Name . " has no value in this runner.")
	}
}

; Rolls has 3 working hotstrings, Odd none and a closed gate; Closed names shut gates.
_HMF_Fakes(Closed) {
	Counts := Map("Rolls", 3, "Odd_One", 5, "Empty", 0, "French", 7)
	return [[IsCategoryGated, (Name) => !Closed.Has(Name)], [_CountEnabledForCategory, (Name) => Counts[Name]], [GetCategoryTitle, (Name) => "<" . Name . ">"],
		[FmtCount, (Count) => "n" . Count], [CountDynamicSection, (Name) => Name == "date" ? 2 : 4], [t, (Key) => Key],
		[ReadFeatureStateV2, (Path) => Map("enabled", InStr(Path, "on") > 0)], [CountTomlSection, (Category, Section) => Section == "On2" ? 20 : 10],
		[ManifestFeaturesForSection, (Section) => [Map("path", section . ".On1"), Map("path", section . ".off"), Map("path", section . ".On2"),
			Map("path", section . ".gone"), Map("path", section . ".foreign")]],
		[MenuRowFromManifest, (Entry, Category) => InStr(Entry["path"], "gone") ? "" : Map("label", Category . "/" . Entry["path"])],
		[MenuRenderer_TemplateRows, (Name, Args*) => [Map("label", "--" . Name)]]]
}

; « label=ticked@key » of each row.
_HMF_Lines(Rows) {
	Text := ""
	for Row in Rows
		Text .= (A_Index == 1 ? "" : ";") . Row["label"] . (Row.Has("checked") ? "=" . Row["checked"] : "")
			. (Row.Has("entry") ? "@" . Row["entry"].Key . (Row["entry"].Switches ? "!" : "") : "")
	return Text
}

_HMF_Standard() {
	Body() {
		global SubMenus, HotstringCategoriesStd, _V1CatToV2CatMap
		_V1CatToV2CatMap := Map("Rolls", "rolls_v2")
		HotstringCategoriesStd := ["Rolls", "NoMenu", "Odd_One", "Empty"]
		SubMenus := Map("Rolls", "rolls menu", "Odd_One", "odd menu", "Empty", "empty menu")
		Rows := _HUI_With(_HMF_Fakes(Map("Odd_One", true)), _HS_CategoryRowsStandard)
		AssertEqual("<Rolls> (n3)=1@rolls_v2;<Odd_One> (n0)=0@Odd_One;<Empty> (n0)=0@Empty", _HMF_Lines(Rows),
			"a closed family works on nothing and is not ticked")
		AssertEqual("rolls menu|odd menu|empty menu", Rows[1]["submenu"] . "|" . Rows[2]["submenu"] . "|" . Rows[3]["submenu"])
		AssertEqual("<Rolls> (n0)=0@rolls_v2", StrSplit(_HMF_Lines(_HUI_With(_HMF_Fakes(Map("Hotstrings", true)),
			_HS_CategoryRowsStandard)), ";")[1], "none does while hotstrings are off")
	}
	_HMF_WithMenu(Body)
}
Test("hotstring menu families: each category shows how many of its hotstrings work (hotstring-menu-families)", _HMF_Standard)

_HMF_Dynamic() {
	Body() {
		global SubMenus, Features
		Dynamic := Map("enabled", true, "date", Map("enabled", true), "time", Map("enabled", true), "phone", Map("enabled", false), "bare", Map())
		SubMenus := Map("DynamicHotstrings", "dynamic menu")
		Read(Closed := "") => _HUI_With(_HMF_Fakes(Map(Closed, true)), _HS_CategoryRowsDynamic)
		Features := Map("hotstrings", Map("dynamic", Dynamic))
		Rows := Read()
		AssertEqual("<DynamicHotstrings> (n6)=1@dynamic", _HMF_Lines(Rows))
		AssertEqual("dynamic menu", Rows[1]["submenu"])
		AssertEqual("<DynamicHotstrings> (n0)=0@dynamic", _HMF_Lines(Read("Hotstrings")))
		Dynamic["date"]["enabled"] := false, Dynamic["time"]["enabled"] := false
		AssertEqual("<DynamicHotstrings> (n0)=0@dynamic", _HMF_Lines(Read()))
		SubMenus := Map()
		AssertEqual(0, Read().Length, "no submenu, no row")
		SubMenus := Map("DynamicHotstrings", "dynamic menu")
		for Absent in [Map(), Map("hotstrings", Map())] {
			Features := Absent
			AssertEqual(0, Read().Length)
		}
	}
	_HMF_WithMenu(Body)
}
Test("hotstring menu families: the dynamic family counts the kinds that are on (hotstring-menu-families)", _HMF_Dynamic)

_HMF_Bound() {
	Body() {
		global SubMenus, HotstringCategoriesStd, HotstringCategoriesErgopti, _HotstringBoundSources, _LegacyTopCategoryMap
		HotstringCategoriesStd := ["Rolls", "Empty"], HotstringCategoriesErgopti := ["Odd_One", "French"]
		SubMenus := Map("Rolls", "rolls menu", "Odd_One", "odd menu", "Empty", "empty menu")
		_LegacyTopCategoryMap := Map("Rolls", "rolls", "Odd_One", "odd")
		Read(Closed := "") => _HUI_With(_HMF_Fakes(Map(Closed, true)), () => _HS_BoundCategoryRows("mine"))
		_HotstringBoundSources := Map()
		Nothing := Read()
		AssertEqual("0 0", Nothing.rows.Length . " " . Nothing.total)
		Source(Extension, Sections := 0) => Map("extension", Extension, "section_extensions", IsObject(Sections) ? Sections : Map())
		_HotstringBoundSources := Map("rolls", Source("mine"), "empty", Source("other"), "oddone", Source("mine"), "french", Source("mine"))
		Bound := Read()
		AssertEqual("<Rolls> (n3)=1@rolls;<Odd_One> (n5)=1@oddone", _HMF_Lines(Bound.rows), "the families this extension supplies, with a menu of their own")
		AssertEqual(8, Bound.total)
		AssertEqual("rolls menu", Bound.rows[1]["submenu"])
		Bound := Read("Rolls")
		AssertEqual("<Rolls> (n0)=0@rolls;<Odd_One> (n5)=1@oddone", _HMF_Lines(Bound.rows))
		AssertEqual(5, Bound.total)
		AssertEqual(0, Read("Hotstrings").total)
		; Sections it adds inside a family of the driver.
		Sections := Map("on1", "mine", "on2", "mine", "off", "mine", "gone", "mine", "foreign", "other")
		_HotstringBoundSources := Map("rolls", Source("other", Sections), "french", Source("other", Sections))
		Bound := Read()
		AssertEqual("Rolls/rolls.On1@on1!;Rolls/rolls.off@off!;Rolls/rolls.On2@on2!", _HMF_Lines(Bound.rows))
		AssertEqual(30, Bound.total, "the sections that are on")
		AssertEqual(0, Read("Rolls").total, "none works behind a closed gate")
		AssertEqual(0, Read("Hotstrings").total)
		_HotstringBoundSources := Map("rolls", Source("mine", Map("on1", "mine", "off", "mine")))
		Bound := Read()
		AssertEqual("<Rolls> (n3)=1@rolls;--hotstrings_parameter_boundary;Rolls/rolls.On1@on1!;Rolls/rolls.off@off!", _HMF_Lines(Bound.rows), "one line between the families and the sections")
		Fakes := _HMF_Fakes(Map())
		Fakes[Fakes.Length] := [MenuRenderer_TemplateRows, (*) => false]
		AssertExact("Error: The hotstring extension boundary declaration refused.", _EXP_Answer(() => _HUI_With(Fakes, () => _HS_BoundCategoryRows("mine"))), "a declaration that is gone is an error")
		_HotstringBoundSources := Map("oddone", Source("other", Map("on1", "mine")))
		AssertEqual("Odd_One/odd.On1@on1!", _HMF_Lines(Read().rows), "a family whose name has two words")
	}
	_HMF_WithMenu(Body)
}
Test("hotstring menu families: an extension's families and sections are listed under it (hotstring-menu-families)", _HMF_Bound)

_HMF_Total() {
	Body() {
		global Features, HotstringCategoriesStd, HotstringCategoriesErgopti, _HS_GrandTotalCache, _HS_GrandTotalReadOwner, _TomlCountCache, ScriptInformation
		HotstringCategoriesStd := ["Rolls"], HotstringCategoriesErgopti := ["Odd_One"]
		Personal := Map("one", Map("enabled", true), "two", Map("enabled", false), "three", "text", "four", Map(), "gone", Map("enabled", true))
		Features := Map("hotstrings", Map("dynamic", Map("enabled", true, "date", Map("enabled", true), "phone", Map("enabled", false)), "personal", Personal))
		Entries := (Count) => Map("entries", StrSplit(Format("{:0" . Count . "}", 0)))
		Document := Map("sections_order", ["One", "-", "two", "three", "four", "gone", "unknown"],
			"sections", Map("One", Entries(6), "two", Entries(1), "three", Entries(1), "four", Entries(1), "unknown", Entries(1)))
		ScriptInformation := Map("PersonalTomlPath", A_ScriptFullPath)
		Reads := 0, During := 0
		Read(Closed := "") {
			Fakes := _HMF_Fakes(Map(Closed, true))
			Fakes.Push([HotstringsLanguageCategories, () => [Map("categories", [Map("v1", "French")])]],
				[ReadPersonalToml, () => (Reads += 1, IsObject(During) ? During.Call() : 0, Document)],
				[PersonalFileControls, "ActiveCount", () => 100], [HotstringExtensions_Count, (Given, Packs, Gate) => Gate ? 1000 : 5000])
			return _HUI_With(Fakes, _HS_ComputeGrandTotal)
		}
		_HS_InvalidateCaches()
		AssertEqual(3 + 5 + 7 + 2 + 6 + 100 + 1000, Read(), "every family, the user's files and the extensions")
		AssertEqual(1123, _HS_GrandTotalCache)
		AssertTrue(_HS_GrandTotalReadOwner == 0)
		AssertEqual(1123, Read())
		AssertEqual(1, Reads, "it is computed once")
		_TomlCountCache := "old"
		_HS_InvalidateCaches()
		AssertTrue(_TomlCountCache is Map && _TomlCountCache.Count == 0 && _HS_GrandTotalCache == -1)
		AssertEqual(0, Read("Hotstrings"), "zero while hotstrings are off")
		_HS_InvalidateCaches()
		During := () => _HS_InvalidateCaches()
		AssertEqual(1123, Read())
		AssertEqual(-1, _HS_GrandTotalCache, "a total whose hotstrings changed meanwhile is not kept")
		During := 0, ScriptInformation := Map(), Features := Map("hotstrings", Map())
		AssertEqual(3 + 5 + 7 + 100 + 1000, Read(), "no file of the user's, no dynamic family")
	}
	_HMF_WithMenu(Body)
}
Test("hotstring menu families: the total is the sum of what works now (hotstring-menu-families)", _HMF_Total)

_HMF_MagicKey() {
	Row := Map("id", "a", "list", ["x", "y"])
	Frame := [Row, Map("id", "b"), Map("id", "c")]
	Root := Map("hotstrings_magic_trigger_frame", Frame)
	Seen := [], During := 0
	Render(Name, Commands, Getters, Providers) {
		Seen := [Name, Commands["magic_key_change"], Getters["magic_key_value"].Call(), Getters["magic_key_ready"].Call(), Providers.Count]
		if IsObject(During)
			During.Call()
		return ["row"]
	}
	Read() => _HUI_With([[_MR_GetManifestRoot, () => Root], [MenuRenderer_TemplateRows, Render], [MagicKeyShown, (Key) => "<" . Key . ">"]], _HS_MagicKeyRows)
	Body() {
		global ScriptInformation := Map("MagicKey", "x")
		AssertEqual("row", Read()[1])
		AssertEqual("hotstrings_magic_trigger_frame|<x>|1|0", _HUI_Join([Seen[1], Seen[3], Seen[4], Seen[5]]))
		AssertTrue(Seen[2] == MagicKeyEditor)
		; The declaration changes while the row is built: nothing half-built is shown.
		Changed(Change, Repair) {
			During := Change
			Count := Read().Length
			During := 0
			Repair.Call()
			AssertEqual(0, Count)
			AssertEqual(1, Read().Length, "and the row is back once it is whole")
		}
		Own := Root, List := Row["list"]
		Changed(() => Root := Map("hotstrings_magic_trigger_frame", Frame), () => Root := Own)
		Changed(() => Root["hotstrings_magic_trigger_frame"] := Frame.Clone(), () => Root["hotstrings_magic_trigger_frame"] := Frame)
		Changed(() => Frame.Push(Map()), () => Frame.Pop())
		Changed(() => Frame[1] := Row.Clone(), () => Frame[1] := Row)
		Changed(() => Row["more"] := 1, () => Row.Delete("more"))
		Changed(() => (Row.Delete("id"), Row["other"] := 1), () => (Row.Delete("other"), Row["id"] := "a"))
		Changed(() => Row["id"] := "A", () => Row["id"] := "a")
		Changed(() => Row["id"] := 1, () => Row["id"] := "a")
		Changed(() => Row["list"] := List.Clone(), () => Row["list"] := List)
		Changed(() => List.Push("z"), () => List.Pop())
		Changed(() => List[2] := "Y", () => List[2] := "y")
		for Broken in [Map(), Map("hotstrings_magic_trigger_frame", "text"), Map("hotstrings_magic_trigger_frame", [Row, Row]),
				Map("hotstrings_magic_trigger_frame", [Row, "text", Row]), Map("hotstrings_magic_trigger_frame", [Row, Map("id", Map()), Row]), 0] {
			Root := Broken
			AssertEqual(0, Read().Length, "declaration " . A_Index)
		}
	}
	_HMF_WithMenu(Body)
}
Test("hotstring menu families: the magic key's row needs its whole declaration (hotstring-menu-families)", _HMF_MagicKey)





; =====================================
; =====================================
; ======= 2/ The user's folders =======
; =====================================
; =====================================

_HMF_File(Path, Stem) => { path: Path, stem: Stem, sections: [], count: 0 }

; Working files count their stem's length; one named « refused » was not adopted.
_HMF_Owner(Path) {
	if InStr(Path, "refused")
		return 0
	Owner := { Base: PersonalFileAdoptedOwner.Prototype }
	Owner.DefineProp("ActiveCount", { Call: (This) => StrLen(Path) })
	return Owner
}

_HMF_Tree() {
	Node(Files, Folders := 0) => Map("tomls", Files, "subfolders", IsObject(Folders) ? Folders : Map())
	Tree := Map("b", Node([_HMF_File("22", "z"), _HMF_File("333", "a"), _HMF_File("refused", "m")], Map("in", Node([_HMF_File("1", "q")]))),
		"A", Node([_HMF_File("refused", "r")]), "gone", Map("unavailable", true), "c", Node([]))
	Drawn := []
	FileRow(File) {
		Drawn.Push(File.stem)
		return Map("label", "file " . File.stem, "submenu", Menu())
	}
	Owned := [], Rows := []
	Body() {
		AssertEqual(6, _HS_NodeTotal(Tree["b"]), "a folder counts its files and those of its folders, not a refused one")
		AssertEqual(0, _HS_NodeTotal(Tree["A"]))
		AssertThrows(() => _HS_RenderTree(Tree, "no list"), "a level gives its rows to the one above")
		AssertTrue(_HS_RenderTree(Tree, Rows, Owned) == true)
		Labels := ""
		for Row in Rows
			Labels .= (A_Index == 1 ? "" : ";") . Row["label"]
		AssertEqual("A;b (n6);c;gone — unavailable", Labels, "folders by name, each with what works in it")
		AssertEqual("r|q|a|m|z", _HUI_Join(Drawn), "files by name")
		AssertEqual("1 5 0", TrayMenuItemCount(Rows[1]["submenu"]) . " " . TrayMenuItemCount(Rows[2]["submenu"]) . " " . TrayMenuItemCount(Rows[3]["submenu"]),
			"a line between the folders and the files of one that has both")
		Rows.Length := 0
		AssertTrue(_HS_RenderTree(Map(), Rows, Owned) == true && Rows.Length == 0)
	}
	Fakes := [[PersonalFileControls, "ForPath", _HMF_Owner], [_HS_TomlFileRow, FileRow], [FmtCount, (Count) => "n" . Count],
		[_HS_PersonalUnavailableRow, (Kind, Prefix) => Map("label", Prefix . " — unavailable", "disabled", true)]]
	try _HUI_With(Fakes, Body)
	finally _HS_PersonalReleaseMenus(Owned)
	Refused := []
	Fakes[2] := [_HS_TomlFileRow, (File) => false]
	_HUI_With(Fakes, () => AssertTrue(_HS_RenderTree(Tree, Refused) == false))
	AssertEqual(0, Refused.Length, "a file that cannot be drawn leaves no half-drawn folder")
}
Test("hotstring menu families: the user's folders are drawn in order with their counts (hotstring-menu-families)", _HMF_Tree)

_HMF_Scan() {
	Files := Map("mine\top.toml", "x", "mine\other.toml", "x", "mine\personal_hotstrings.toml", "x", "mine\notes.txt", "x", "mine\a.backup-20260101.toml", "x",
		"mine\Sub\UP.TOML", "x", "mine\Sub\personal_hotstrings.toml", "x", "mine\Sub\deep\d.toml", "x", "mine\closed\never.toml", "x")
	Body(Folder) {
		global ScriptInformation, _PersonalExtTree, _HS_PreScanPersonalCacheLoaded, _ExtTotalPersonalCounterGlobal, _HS_ExtensionsCacheLoaded, _HS_SCAN_MAX_DEPTH
		Asked := []
		Admit(Path, Depth) {
			SplitPath(Path, &Name)
			Asked.Push(Name . Depth)
			return Name != "closed"
		}
		Fakes := [[_ParseExtTomlSections, (Path) => (SplitPath(Path, &Name), [Map("count", StrLen(Name)), Map("count", 1)])], [HS_PersonalDirectoryAdmitted, Admit],
			[LoggerError, (*) => Asked.Push("error")], [LoggerWarn, (Module, Text, Depth, Path) => Asked.Push("deep " . Depth . " " . Path)]]
		Scan() {
			_HS_PreScanPersonalCacheLoaded := false
			_PersonalExtTree := "old", _ExtTotalPersonalCounterGlobal.value := 7
			_HUI_With(Fakes, _HS_PreScanPersonal)
		}
		ScriptInformation := Map("PersonalHotstringsDir", Folder . "\mine\")
		Scan()
		Tree := _PersonalExtTree
		AssertEqual("3", Tree.Count, "the folder itself, « Sub » and the closed one")
		Top := Map()
		for File in Tree[""]["tomls"]
			Top[File.stem] := File.path . " " . File.count
		AssertEqual("2 " . Folder . "\mine\top.toml 9", Top.Count . " " . Top["top"], "the main file is not listed twice, nor a copy")
		AssertEqual(0, Tree[""]["subfolders"].Count)
		Stems := Map()
		for File in Tree["Sub"]["tomls"]
			Stems[File.stem] := File.path
		AssertEqual("2 " . Folder . "\mine\Sub\UP.TOML", Stems.Count . " " . Stems["UP"], "that name is only special at the top")
		AssertEqual("d", Tree["Sub"]["subfolders"]["deep"]["tomls"][1].stem)
		AssertTrue(Tree["closed"]["unavailable"] == true && Tree["closed"]["tomls"].Length == 0)
		AssertEqual(9 + 11 + 8 + 25 + 7, _ExtTotalPersonalCounterGlobal.value)
		AssertTrue(_HS_PreScanPersonalCacheLoaded == true)
		Joined := " " . _HUI_Join(Asked, " ") . " "
		AssertTrue(InStr(Joined, " Sub2 ") && InStr(Joined, " deep3 ") && InStr(Joined, " closed2 "), "each folder is asked for at its depth")
		_PersonalExtTree := "kept"
		_HUI_With(Fakes, _HS_PreScanPersonal)
		AssertEqual("kept", _PersonalExtTree, "the folders are read once")
		_HS_ExtensionsCacheLoaded := true
		_HS_InvalidatePersonalCache()
		AssertTrue(_HS_PreScanPersonalCacheLoaded == false && _HS_ExtensionsCacheLoaded == false && _ParseExtTomlSectionsCache is Map)
		for Missing in [Map(), Map("PersonalHotstringsDir", Folder . "\none")] {
			ScriptInformation := Missing
			Scan()
			AssertEqual("0 0 0", _PersonalExtTree.Count . " " . _ExtTotalPersonalCounterGlobal.value . " " . _HS_PreScanPersonalCacheLoaded, "a folder that comes later is found")
		}
		; A chain of folders without end is left at the deepest one read.
		ScriptInformation := Map("PersonalHotstringsDir", Folder . "\mine\"), Limit := _HS_SCAN_MAX_DEPTH, _HS_SCAN_MAX_DEPTH := 2
		try Scan()
		finally _HS_SCAN_MAX_DEPTH := Limit
		AssertEqual("2 0", _PersonalExtTree["Sub"]["tomls"].Length . " " . _PersonalExtTree["Sub"]["subfolders"].Count)
		AssertEqual("deep 2 " . Folder . "\mine\Sub\deep", Asked.Pop(), "and the log names it")
		Fakes[1] := [_ParseExtTomlSections, (Path) => InStr(Path, "other") ? [Map("count", 5)] : _HMF_Fails()]
		ScriptInformation := Map("PersonalHotstringsDir", Folder . "\mine\")
		Scan()
		AssertEqual("0 0 error", _PersonalExtTree.Count . " " . _ExtTotalPersonalCounterGlobal.value . " " . Asked.Pop(), "a folder that cannot be read leaves the menu whole")
	}
	_HMF_WithMenu(() => _HWL_WithFolder(Files, Body))
}
Test("hotstring menu families: the user's folders are read once, copies aside (hotstring-menu-families)", _HMF_Scan)

_HMF_Fails(*) {
	throw Error("unreadable")
}

_HMF_Extensions() {
	Body() {
		global _HS_ExtensionsCacheLoaded, _HS_ExtensionsCache, _HotstringExtensionPacks
		_HotstringExtensionPacks := ["pack"], _HS_ExtensionsCache := [], _HS_ExtensionsCacheLoaded := false
		_HS_PreScanExtensions()
		AssertTrue(_HS_ExtensionsCache == _HotstringExtensionPacks && _HS_ExtensionsCacheLoaded == true)
		_HotstringExtensionPacks := ["later"]
		_HS_PreScanExtensions()
		AssertEqual("pack", _HS_ExtensionsCache[1], "the list the menu was built from")
	}
	_HMF_WithMenu(Body)
	Calls := []
	_HUI_With([[ReadFeatureStateV2, (Path) => Map("enabled", Path == "on")], [HotstringExtensions_SetEnabled, _HUI_Note(Calls, "set", "done")]], () => (
		AssertEqual("done", _HS_ExtensionToggle("on", "options", "item", 3)), _HS_ExtensionToggle("off", "options")))
	AssertEqual("set:on|0|options;set:off|1|options", _HUI_Join(Calls, ";"))
}
Test("hotstring menu families: an extension's section turns to its other state (hotstring-menu-families)", _HMF_Extensions)

_HMF_Selection() {
	Calls := [], Applied := 1
	Fakes := [[ToggleCategoryAllSections, (Name, Enabled) => (Calls.Push("toggle " . Name . Enabled), Applied)], [GetCategoryTitle, (Name) => "<" . Name . ">"],
		[NotifyFeature, _HUI_Note(Calls, "notice")]]
	Body() {
		AssertEqual(1, _HS_CategorySelectionApply(["Rolls"], true))
		AssertEqual("toggle Rolls1;notice:<Rolls>|1", _HUI_Join(Calls, ";"))
		AssertEqual(1, _HS_SelectionNotice("French", false, 1))
		AssertEqual("notice:French|0", Calls[3])
		Applied := 0
		AssertEqual(0, _HS_CategorySelectionApply(["Rolls"], false))
		AssertEqual(0, _HS_SelectionNotice("French", true, 0))
		AssertEqual("toggle Rolls0", Calls[4])
		AssertEqual(4, Calls.Length, "a refused switch announces nothing")
		for Targets in [[], ["a", "b"]] {
			Refusal := ""
			try _HS_CategorySelectionApply(Targets, true)
			catch ValueError as Err
				Refusal := Err.Message
			AssertEqual("A category submenu selects exactly its own category.", Refusal)
		}
		AssertEqual(4, Calls.Length)
	}
	_HUI_With(Fakes, Body)
}
Test("hotstring menu families: « check all » says what it switched (hotstring-menu-families)", _HMF_Selection)
