; tests/unit/hotstrings/ui/test_config_window_lists.ahk

; ==============================================================================
; MODULE: Hotstring Settings Window Lists Tests
; DESCRIPTION:
; The categories, groups and sections the settings window offers: the common
; ones, each language's, the user's own files and the extensions', in order and
; under their names, without the copies and private files the folders also hold.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Categories =======
; =============================
; =============================

; Runs Body(Folder) over a folder holding Files (relative path to text), with
; the window's own globals put back afterwards.
_HWL_WithFolder(Files, Body) {
	global ScriptInformation, _ExtensionsDir, _HCW_CATEGORY_LIST, _HCW_GROUP_LIST, _HCW_CATEGORY_LABELS
	global _HCW_COLOR_PRESETS, _I18nLocale, HotstringGroupConfig, _HotstringsOverrides
	Saved := [ScriptInformation, _ExtensionsDir, _HCW_CATEGORY_LIST, _HCW_GROUP_LIST, _HCW_CATEGORY_LABELS, _HCW_COLOR_PRESETS,
		_I18nLocale, HotstringGroupConfig, _HotstringsOverrides]
	Folder := TestLongTemp() . "\hotstring_window_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	Folder := _SRAV_LongPath(Folder)  ; The scan of a folder gives the long name.
	try {
		for Name, Text in Files {
			SplitPath(Folder . "\" . Name, , &Parent)
			DirCreate(Parent)
			if Text != ""
				FileAppend(Text, Folder . "\" . Name, "UTF-8-RAW")
		}
		ScriptInformation := Map("PersonalHotstringsDir", Folder . "\personal\")
		_ExtensionsDir := Folder . "\extensions"
		HotstringGroupConfig := Map(), _HotstringsOverrides := Map()
		return Body.Call(Folder)
	} finally {
		ScriptInformation := Saved[1], _ExtensionsDir := Saved[2], _HCW_CATEGORY_LIST := Saved[3], _HCW_GROUP_LIST := Saved[4]
		_HCW_CATEGORY_LABELS := Saved[5], _HCW_COLOR_PRESETS := Saved[6], _I18nLocale := Saved[7]
		HotstringGroupConfig := Saved[8], _HotstringsOverrides := Saved[9]
		DirDelete(Folder, true)
	}
}

_HWL_Line(Entry, Folder) {
	Line := ""
	for Name in ["Key", "Label", "Path", "IsPersonal", "IsExtension", "IsVirtual", "ExtId", "ExtName", "Group"]
		Line .= (A_Index == 1 ? "" : "|") . (Entry.HasOwnProp(Name) ? StrReplace(Entry.%Name%, Folder . "\") : "-")
	return Line
}

; One language with a named and an unnamed category, and three common ones.
_HWL_Catalogue() {
	return [[HotstringsLanguagePacks, () => [Map("id", "xx", "locale", "zz", "categories", ["rolls", "odd"])]],
		[HotstringsLanguageName, (Locale) => "Name of " . Locale],
		[MenuRowOrderList, (Rule) => Rule == "hotstring_config_categories" ? ["rolls", "personal", "plain"] : []]]
}

_HWL_Categories() {
	global _HCW_CATEGORY_LIST, _HCW_CATEGORY_LABELS, ScriptInformation
	Files := Map("personal\a.toml", "x", "personal\a-b.toml", "x", "personal\c_d.toml", "x", "personal\_private.toml", "x",
		"personal\a.backup-20260101.toml", "x", "personal\notes.txt", "x",
		"extensions\aab\hotstrings\w.toml", "x", "extensions\aab\hotstrings\w-x.toml", "x", "extensions\aab\hotstrings\_y.toml", "x",
		"extensions\aab\hotstrings\y_z.toml", "x", "extensions\aab\manifest.toml", 'id = "aab"`nname = "Shown name"`nname = "Later"`n',
		"extensions\a_b\hotstrings\v.toml", "x", "extensions\empty\manifest.toml", 'name = "Empty"')
	Expected := ["rolls|Rolls here||0|0|0|||common", "plain|plain||0|0|0|||common",
		"xx_rolls|Rolls here — Name of zz||0|0|0|||common", "xx_odd|odd — Name of zz||0|0|0|||common",
		"llm_prediction|AI||0|0|1|||common",
		"personal:a|a|personal\a.toml|1|0|-|||personal", "personal:a-b|a-b|personal\a-b.toml|1|0|-|||personal",
		"personal:c_d|c_d|personal\c_d.toml|1|0|-|||personal",
		"ext:a_b:v|v|extensions\a_b\hotstrings\v.toml|0|1|-|a_b|a_b|ext:a_b",
		"ext:aab:w|w|extensions\aab\hotstrings\w.toml|0|1|-|aab|Shown name|ext:aab",
		"ext:aab:w-x|w-x|extensions\aab\hotstrings\w-x.toml|0|1|-|aab|Shown name|ext:aab",
		"ext:aab:y_z|y_z|extensions\aab\hotstrings\y_z.toml|0|1|-|aab|Shown name|ext:aab"]
	Body(Folder) {
		global _HCW_CATEGORY_LIST, _HCW_CATEGORY_LABELS, ScriptInformation
		_HCW_CATEGORY_LABELS := Map("rolls", "Rolls here", "llm_prediction", "AI")
		_HCW_CATEGORY_LIST := ["open window"]
		List := _HCW_BuildCategoryList(false)
		AssertEqual("open window", _HCW_CATEGORY_LIST[1], "a list asked for elsewhere leaves the open window alone")
		for Index, Line in Expected
			AssertEqual(Line, Index > List.Length ? "missing" : _HWL_Line(List[Index], Folder))
		AssertEqual(Expected.Length, List.Length)
		_HCW_CATEGORY_LABELS := Map()
		Fresh := _HCW_BuildCategoryList()
		AssertTrue(_HCW_CATEGORY_LIST == Fresh, "the window's own list is the one just read")
		AssertEqual("rolls", Fresh[1].Label, "a category without a name shows its key")
		AssertEqual("rolls — Name of zz", Fresh[3].Label)
		AssertEqual("llm_prediction", Fresh[5].Label)
		ScriptInformation := Map()
		AssertEqual(Expected.Length - 3, _HCW_BuildCategoryList(false).Length, "no personal folder known")
	}
	_HUI_With(_HWL_Catalogue(), () => _HWL_WithFolder(Files, Body))
}
Test("hotstring window lists: every category has its row, in order (hotstring-window-lists)", _HWL_Categories)

_HWL_Groups() {
	global _HCW_CATEGORY_LIST, _HCW_GROUP_LIST
	Body(Folder) {
		global _HCW_CATEGORY_LIST, _HCW_GROUP_LIST
		Row(Group, IsExtension, Name) => { Group: Group, IsExtension: IsExtension, ExtName: Name }
		_HCW_CATEGORY_LIST := [Row("common", false, ""), Row("ext:b", true, "B"), Row("ext:b", true, "B again"), Row("lost", false, "Lost"),
			Row("ext:a", true, "A")]
		_HCW_BuildGroupList()
		Text := ""
		for Group in _HCW_GROUP_LIST
			Text .= Group.Key . "=" . Group.Label . ";"
		AssertEqual("common=[hs_config.group_common];personal=[hs_config.group_personal];ext:b=B;ext:a=A;", Text)
	}
	_HUI_With([[t, (Key) => "[" . Key . "]"]], () => _HWL_WithFolder(Map(), Body))
}
Test("hotstring window lists: one group for each extension after the two of the driver (hotstring-window-lists)", _HWL_Groups)

; An empty folder name is no folder: the scan must not fall back on the working
; folder, whose own .toml files are not the user's hotstrings.
_HWL_UnnamedPersonalFolder() {
	Body(Folder) {
		global ScriptInformation
		Personal(Dir) {
			global ScriptInformation
			ScriptInformation := Map("PersonalHotstringsDir", Dir)
			Before := A_WorkingDir
			SetWorkingDir(Folder . "\personal")
			try List := _HCW_BuildCategoryList(false)
			finally SetWorkingDir(Before)
			Count := 0
			for Entry in List
				Count += Entry.IsPersonal
			return Count
		}
		AssertEqual(1, Personal(Folder . "\personal\"), "the named folder lists its file")
		AssertEqual(0, Personal(""), "an empty name lists no file of the working folder")
	}
	_HUI_With(_HWL_Catalogue(), () => _HWL_WithFolder(Map("personal\a.toml", "x"), Body))
}
Test("hotstring window lists: an empty personal folder name lists no file (hotstring-window-lists)", _HWL_UnnamedPersonalFolder)

_HWL_Labels() {
	global _HCW_CATEGORY_LABELS, _HCW_COLOR_PRESETS
	Body(Folder) {
		global _HCW_CATEGORY_LABELS, _HCW_COLOR_PRESETS
		_HCW_InitLocaleStrings()
		Text := ""
		for Name, Label in _HCW_CATEGORY_LABELS
			Text .= Name . Label
		AssertEqual("autocorrection[hs_config.cat_autocorrection]distancesreduction[hs_config.cat_distances]"
			. "llm_prediction[menu.hotstrings.tooltip_ai]magickey[hs_config.cat_magickey]rolls[hs_config.cat_rolls]"
			. "sfbsreduction[hs_config.cat_sfbs]", Text)
		AssertEqual(NativeThemeHotstringPalette().Length + 1, _HCW_COLOR_PRESETS.Length)
		AssertEqual("[hs_config.color_inherit]", _HCW_COLOR_PRESETS[1]["Label"])
		AssertEqual("", _HCW_COLOR_PRESETS[1]["Hex"])
		for Index, Row in NativeThemeHotstringPalette()
			AssertEqual("[" . Row["I18n"] . "]" . Row["Hex"], _HCW_COLOR_PRESETS[Index + 1]["Label"] . _HCW_COLOR_PRESETS[Index + 1]["Hex"])
	}
	_HUI_With([[t, (Key) => "[" . Key . "]"]], () => _HWL_WithFolder(Map(), Body))
	for Row in NativeThemeHotstringPalette()
		AssertEqual(Row["Hex"], _HCW_PaletteHex(Row["Name"]))
	try _HCW_PaletteHex("no color")
	catch ValueError as Err
		AssertEqual("The hotstring palette holds no color named no color.", Err.Message)
	AssertThrows(() => _HCW_PaletteHex("no color"), "a missing color is a broken install")
}
Test("hotstring window lists: categories and colors carry their translated names (hotstring-window-lists)", _HWL_Labels)

_HWL_Sort() {
	Sorted(Names*) {
		Rows := []
		for Name in Names
			Rows.Push({ Name: Name, At: A_Index })
		Text := ""
		for Row in _HCW_SortByKey(Rows, "Name")
			Text .= Row.Name . Row.At . " "
		return Text
	}
	AssertEqual("a4 b2 c3 d1 ", Sorted("d", "b", "c", "a"))
	AssertEqual("a2 a3 A4 b1 ", Sorted("b", "a", "a", "A"), "equal names keep their order")
	AssertEqual("b1 ", Sorted("b"))
	AssertEqual("a2 b1 ", Sorted("b", "a"))
	AssertEqual("", Sorted())
}
Test("hotstring window lists: names are sorted, equal ones kept in order (hotstring-window-lists)", _HWL_Sort)





; ===========================
; ===========================
; ======= 2/ Sections =======
; ===========================
; ===========================

_HWL_InlineText() {
	global _I18nLocale
	Read(Locale, Table) {
		global _I18nLocale
		_I18nLocale := Locale
		return _HCW_LocaleFromInlineTable(Table)
	}
	Body(Folder) {
		All := 'fr = "Un \"mot\"", de = "Ein", en = "One"'
		AssertEqual('Un "mot"', Read("FR", All))
		AssertEqual("Ein", Read("de", All))
		AssertEqual("One", Read("es", All), "English for a language it lacks")
		AssertEqual("One", Read("", All), "and when none is chosen")
		AssertEqual("Un", Read("es", 'de = "Ein", fr = "Un"'), "then French")
		AssertEqual('E"in', Read("es", 'de = "E\"in", it = "Uno"'), "then whichever comes first")
		AssertEqual("7", Read("es", " 7 "))
	}
	_HWL_WithFolder(Map(), Body)
}
Test("hotstring window lists: a section's name is read in the user's language (hotstring-window-lists)", _HWL_InlineText)

; « name=title » of each section read from Text, for a file of the user's.
_HWL_Sections(Text, Entry := 0) {
	Rows := ""
	Body(Folder) {
		global _I18nLocale
		_I18nLocale := "en"
		if !IsObject(Entry)
			Entry := { Path: Folder . "\f.toml", IsPersonal: true, IsExtension: false }
		for Section in _HCW_GetSections(Entry, (Path) => (AssertEqual(Entry.Path, Path), Text))
			Rows .= Section.Name . "=" . Section.Title . ";"
	}
	_HWL_WithFolder(Map("f.toml", "x"), Body)
	return Rows
}

_HWL_SectionTitles() {
	AssertEqual("", _HWL_Sections("# nothing`n"))
	AssertEqual("two=two;one=one;", _HWL_Sections('[[Two]]`r`n  "a" = "b"`r`n[[one]]`n[[two]]`n'), "in the order of the file, once each")
	AssertEqual("one=First;two=Second;", _HWL_Sections("  [[one]] `n`t[[two]]`t`n [_meta.sections]`n  one = " . '"First"  `n`t[_meta.sections.two]`n`tdescription = "Second"`t'),
		"however the lines are indented")
	Listed := '
	(
		sections_order = ["five"]
		five = "before any header"
		# [[commented]]
		[_meta.sections]
		One = { fr = "Un", en = "One" }
		two = "Second \"q\""
		description = "Named so"
		[_meta.sections.Three]
		description = "Third"
		four = "not a description"
		[other]
		five = "of another table"
		description = "of another table"
		sections_order = ["five"]
		[[one]]
		[[two]]
		[_meta.sections.three]
		[[three]]
		four = "a hotstring"
		description = "a hotstring"
		sections_order = ["five"]
		[[four]]
		[[five]]
		[[description]]
	)'
	AssertEqual('one=One;two=Second "q";three=Third;four=four;five=five;description=Named so;', _HWL_Sections(Listed))
}
Test("hotstring window lists: a section shows its description, never a hotstring's text (hotstring-window-lists)", _HWL_SectionTitles)

; The loader reads these lines: a section it expands has its row here too.
_HWL_CommentedLines() {
	AssertEqual("two=Second # 2;one=First;", _HWL_Sections('[_meta] # file`nsections_order = ["two"] # order`n[_meta.sections] # names`none = "First" # one`n'
		. '[_meta.sections.two] # table`ndescription = "Second # 2" # two`n[[one]] # words`n[[two]]#more'))
}
Test("hotstring window lists: a section keeps its row and its name beside a comment (commented-table-header)", _HWL_CommentedLines)

_HWL_SectionOrder() {
	Listed := '`n[[one]]`n[[two]]`n[[three]]`n'
	AssertEqual("three=three;one=one;two=two;", _HWL_Sections('[_meta]`nsections_order = ["THREE", "-", "one", "ghost", "two"]' . Listed))
	AssertEqual("two=The two;one=one;three=three;", _HWL_Sections(
		'[_meta.sections]`ntwo = "The two"`n[_meta]`ntwo = "not here"`nsections_order = ["two", "one", "three"]' . Listed))
	AssertEqual("two=Block;one=one;three=three;", _HWL_Sections(
		'[_meta.sections.two]`ndescription = "Block"`n[_meta]`ndescription = "The file"`nsections_order = ["two", "one", "three"]' . Listed))
	AssertEqual("one=one;two=two;three=three;", _HWL_Sections('[_meta]`nsections_order = ["ghost", "-"]' . Listed),
		"an order that names none of them is no order")
	AssertEqual("one=one;two=B;three=three;", _HWL_Sections(
		'[_meta]`nsections_order = ["one", "two", "three"]`n[_meta.sections]`ntwo = "A"`n[_meta.sections.two]`ndescription = "B"' . Listed))
	AssertEqual("three=T;one=one;two=two;", _HWL_Sections(
		'[_meta]`nsections_order = ["three", "one", "two"]`n[_meta.sections.two]`n[_meta.sections]`nthree = "T"' . Listed))
}
Test("hotstring window lists: sections follow the order the file gives (hotstring-window-lists)", _HWL_SectionOrder)

; A section added by hand, which the order of the file does not name, is shown
; too: its delay and color are set there, and « reset all » reaches it.
_HWL_UnlistedSections() {
	Listed := '[_meta]`nsections_order = ["two", "-", "one"]`n'
	AssertEqual("two=two;one=one;new=new;last=last;", _HWL_Sections(Listed . "[[one]]`n[[new]]`n[[two]]`n[[last]]"), "after the others, in the order of the file")
	AssertEqual("one=one;new=new;", _HWL_Sections('[_meta]`nsections_order = ["one", "one"]`n[[new]]`n[[one]]'), "each once")
}
Test("hotstring window lists: a section the order does not name is shown last (section-missing-from-order)", _HWL_UnlistedSections)

_HWL_SectionSource() {
	Body(Folder) {
		global ScriptInformation
		Read := (Path) => "[[" . StrReplace(Path, Folder . "\") . "]]"
		Name(Entry) {
			Rows := _HCW_GetSections(Entry, Read)
			return Rows.Length ? Rows[1].Name : "none"
		}
		Common(Key) => { Key: Key, Path: Folder . "\given", IsPersonal: false, IsExtension: false }
		ScriptInformation := Map("PersonalTomlPath", Folder . "\mine")
		AssertEqual("mine", Name(Common("Personal")), "the user's main file")
		AssertEqual("rolls", Name(Common("rolls")), "a shipped category")
		ScriptInformation := Map()
		AssertEqual("personal", Name(Common("personal")))
		AssertEqual("given", Name({ Key: "rolls", Path: Folder . "\given", IsPersonal: true, IsExtension: false }))
		AssertEqual("given", Name({ Key: "rolls", Path: Folder . "\given", IsPersonal: false, IsExtension: true }))
		AssertEqual("none", Name(Common("absent")), "a file that is gone has no section")
	}
	_HWL_WithFolder(Map("mine", "x", "rolls", "x", "personal", "x", "given", "x"), (Folder) => _HUI_With(
		[[HotstringsBundledTomlPath, (Key) => Folder . "\" . Key], [HotstringsBoundSections, (Key) => Map()]], () => Body(Folder)))
}
Test("hotstring window lists: each category reads its own file (hotstring-window-lists)", _HWL_SectionSource)

_HWL_BoundSections() {
	Texts := Map("own", "", "ext", '[_meta.sections]`nrepeat = "Repeats"`nother = "Other"`none = "Bound one"`n[[other]]`n[[repeat]]`n[[one]]')
	Body(Folder) {
		List(Own, Bound) {
			Texts["own"] := Own
			Paths := Map()
			for Name in Bound
				Paths[Name] := Folder . "\ext"
			Rows := ""
			Found := _HUI_With([[HotstringsBundledTomlPath, (Key) => Folder . "\own"], [HotstringsBoundSections, (Key) => Key == "magic" ? Paths : Map()]],
				() => _HCW_GetSections({ Key: "magic", IsPersonal: false, IsExtension: false }, (Path) => Texts[StrReplace(Path, Folder . "\")]))
			for Row in Found
				Rows .= Row.Name . "=" . Row.Title . ";"
			return Rows
		}
		AssertEqual("one=one;repeat=Repeats;", List("[[one]]", ["repeat"]), "its row, alone from that file")
		AssertEqual("two=two;one=one;repeat=Repeats;", List('[_meta]`nsections_order = ["two", "one"]`n[[one]]`n[[two]]', ["repeat"]),
			"after those the order names")
		AssertEqual("repeat=Repeats;one=one;", List('[_meta]`nsections_order = ["repeat", "one"]`n[[one]]', ["repeat"]), "or at the place it gives")
		AssertEqual("one=Bound one;two=two;", List("[[one]]`n[[two]]", ["one"]), "one row for a section both files hold")
		AssertEqual("one=one;", List("[[one]]", ["gone"]), "nothing for a section that file lost")
		AssertEqual("one=one;", List('[_meta]`nsections_order = ["one"]`n[[one]]', ["gone"]))
	}
	_HWL_WithFolder(Map("own", "x", "ext", "x"), Body)
}
Test("hotstring window lists: a section an extension adds to a category is listed there (hotstring-window-lists)", _HWL_BoundSections)
