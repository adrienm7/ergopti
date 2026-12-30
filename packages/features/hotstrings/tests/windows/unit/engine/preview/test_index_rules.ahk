; tests/unit/hotstrings/engine/preview/test_index_rules.ahk

; ==============================================================================
; MODULE: Rules of the Trigger Index
; DESCRIPTION:
; Which entries of a hotstring file the index of triggers holds, under which
; typed prefix, with which priority and text, and which files a personal folder
; gives.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Path) with a file holding Source, the hotstrings on, the magic key
; « * » and the sections s and off of rolls known, then puts all back.
_HIR_With(Source, Body) {
	global Features, CategoryEnabled, ScriptInformation, _HotstringBoundSources
	Saved := [Features, CategoryEnabled, ScriptInformation.Clone(), _HotstringBoundSources]
	static Files := 0
	Path := A_Temp . "\hotstring_index_rules_" . A_ScriptHwnd . "_" . (Files += 1) . ".toml"
	On := Map("enabled", true), Off := Map("enabled", false)
	Sections := Map("s", On, "off", Off, "broken", 1, "empty", Map())
	Features := Map("hotstrings", Map("rolls", Sections, ConfigLeaf.MAGIC_KEY, Sections, ConfigLeaf.DISTANCES_REDUCTION, Sections,
		ConfigLeaf.SFBS_REDUCTION, Sections, "personal", Sections, "autocorrection", Sections))
	CategoryEnabled := CategoryEnabled.Clone(), CategoryEnabled["Hotstrings"] := true
	ScriptInformation["MagicKey"] := "*", _HotstringBoundSources := Map()
	try {
		FileAppend(Source, Path, "UTF-8-RAW")
		return Body.Call(Path)
	} finally {
		Features := Saved[1], CategoryEnabled := Saved[2], _HotstringBoundSources := Saved[4]
		ScriptInformation.Clear()
		for Key, Value in Saved[3]
			ScriptInformation[Key] := Value
		HotstringsResolveBumpGen()
		try FileDelete(Path)
	}
}

; An index as text, « prefix:trigger>output@priority » in the order of the prefixes.
_HIR_Shown(Index) {
	Text := ""
	for Prefix, Entries in Index
		for Entry in Entries
			Text .= (Text == "" ? "" : " | ") . Prefix . ":" . Entry.Trigger . ">" . Entry.Output . "@" . Entry.Priority
	return Text
}

_HIR_Row(Trigger, Output, More := "") {
	return '"' . Trigger . '" = { output = "' . Output . '", is_word = false, auto_expand = true, is_case_sensitive = true, final_result = false'
		. More . " }`n"
}





; =================================
; =================================
; ======= 1/ The files read =======
; =================================
; =================================

_HIR_Sections() {
	Source := "# note`n" . _HIR_Row("no0", "before any section") . "[[S]] # note`n  " . _HIR_Row("ab1", "x", ", priority = 40")
		. _HIR_Row("cd★", "y★", ", priority = 41") . '"short" = "z"`n' . "not an entry`n" . "[plain]`n" . _HIR_Row("no1", "x") . "[[off]]`n" . _HIR_Row("no2", "x")
		. "[[broken]]`n" . _HIR_Row("no3", "x") . "[[empty]]`n" . _HIR_Row("no4", "x") . "[[unknown]]`n" . _HIR_Row("no5", "x")
	_HIR_With(Source, Body)
	Body(Path) {
		global CategoryEnabled, Features, _HotstringBoundSources, _PrefixIndex, _TriggerSet, _HotstringsCommonOverrideAdmitted
		Index := Map(), Set := Map()
		Index.CaseSense := "On"
		AssertEqual(3, _RegisterCategoryTriggers("rolls", Index, Set, Path), "only the sections that are on")
		Rank := HotstringsResolve("rolls", "s").Priority
		AssertExact("SHORT:SHORT>Z@" . Rank . " | Short:Short>Z@" . Rank . " | ab1:ab1>x@40 | cd:cd*>y*@41 | short:short>z@" . Rank, _HIR_Shown(Index), "an entry written short is a word in any case")
		AssertTrue(Set["cd*"].Section == "s" && Set["ab1"].Category == "rolls" && Set["ab1"].Length == 3)
		for Category in ["magickey", "distancesreduction", "sfbsreduction", "personal"]
			AssertEqual(3, _RegisterCategoryTriggers(Category, Map(), Map(), Path), Category . " is found under its settings name")
		AssertEqual(0, _RegisterCategoryTriggers("unknown", Map(), Map(), Path))
		AssertEqual(3, _RegisterCategoryTriggers("rolls", Map(), Map(), Path, "S"), "the one section asked for")
		AssertEqual(0, _RegisterCategoryTriggers("rolls", Map(), Map(), Path, "off"))
		AssertEqual(0, _RegisterCategoryTriggers("rolls", Map(), Map(), Path . ".gone"))
		AssertEqual(0, _RegisterCategoryTriggers("personal", Map(), Map(), Path . ".gone"))
		_HotstringBoundSources := Map("rolls", Map("sections", Map("s", true)))
		AssertEqual(0, _RegisterCategoryTriggers("rolls", Map(), Map(), Path), "a section an extension gives is read from there")
		AssertEqual(3, _RegisterCategoryTriggers("rolls", Map(), Map(), Path, "s"))
		_HotstringBoundSources := Map()
		Live := [_PrefixIndex, _TriggerSet], Admitted := HotstringsCommonOverrideAdmitted()
		try {
			_PrefixIndex := Map(), _TriggerSet := Map()
			AssertEqual(3, _RegisterCategoryTriggers("rolls", , , Path))
			AssertTrue(_PrefixIndex.Has("ab1") && _TriggerSet.Has("ab1"), "the live index unless another is given")
			_HotstringsCommonOverrideAdmitted := false
			for Name in ["AutoCorrection", "autocorrection"]
				AssertEqual(0, _RegisterCategoryTriggers(Name, Map(), Map(), Path), "autocorrection waits for its settings")
			AssertEqual(3, _RegisterCategoryTriggers("rolls", Map(), Map(), Path), "the others do not")
			_HotstringsCommonOverrideAdmitted := true
			AssertEqual(3, _RegisterCategoryTriggers("autocorrection", Map(), Map(), Path))
		} finally {
			_PrefixIndex := Live[1], _TriggerSet := Live[2], _HotstringsCommonOverrideAdmitted := Admitted
		}
		CategoryEnabled["Hotstrings"] := false
		AssertEqual(0, _RegisterCategoryTriggers("rolls", Map(), Map(), Path), "hotstrings off, nothing is indexed")
		CategoryEnabled["Hotstrings"] := true
		Features := Map()
		AssertEqual(0, _RegisterCategoryTriggers("rolls", Map(), Map(), Path))
	}
}
Test("trigger index: a category gives the entries of its sections that are on (index-rules)", _HIR_Sections)

_HIR_Paths() {
	_HIR_With("", Body)
	Body(Path) {
		global ScriptInformation
		ScriptInformation["PersonalTomlPath"] := "X:\mine.toml"
		AssertTrue(_PrefixWatcherTomlPath("Personal") == "X:\mine.toml", "the user's own file")
		AssertTrue(_PrefixWatcherTomlPath("Rolls") == HotstringsBundledTomlPath("rolls"), "the shipped one")
		AssertTrue(FileExist(_PrefixWatcherTomlPath(HotstringsBundledCategories()[1])) != "", "which is there")
	}
}
Test("trigger index: each category has its file (index-rules)", _HIR_Paths)

_HIR_Packs() {
	Source := _HIR_Row("no0", "before any section") . '[_meta]`ndescription = "d"`n[_meta.sections]`ns = "d"`n[ One ] # note`n' . _HIR_Row("ab1", "x")
		. _HIR_Row("no1", "x", ", template = true") . _HIR_Row("no2", "x", ", enabled = false") . _HIR_Row("", "x")
		. "[[two]]`n" . _HIR_Row("cd★", "y★", ", priority = 12") . 'ef2 = "Z★" # note' . "`n" . '"gh 3" = "w"' . "`n# note`n`nother = 5`n"
	_HIR_With(Source, Body)
	Body(Path) {
		global CategoryEnabled, HSE_PRIORITY_PACKAGE
		Index := Map(), Set := Map()
		Index.CaseSense := "On"
		AssertEqual(4, _RegisterExtPackTriggers(Path, "my / pack", Index, Set))
		At := "@" . HSE_PRIORITY_PACKAGE
		AssertTrue(_HIR_Shown(Index) == "EF2:EF2>Z*" . At . " | Ef2:Ef2>Z*" . At . " | GH 3:GH 3>W" . At . " | Gh 3:Gh 3>W" . At . " | ab1:ab1>x" . At
			. " | cd:cd*>y*@12 | ef2:ef2>Z*" . At . " | gh 3:gh 3>w" . At, _HIR_Shown(Index))
		AssertTrue(Set["ab1"].Section == "one" && Set["ab1"].Category == "my / pack")
		AssertFalse(Set["ab1"].HasOwnProp("PersonalSource"))
		AssertEqual(1, _RegisterExtPackTriggers(Path, "p", Map(), Map(), "one"), "the one section asked for")
		AssertEqual(0, _RegisterExtPackTriggers(Path, "p", Map(), Map(), "none"))
		Described := Map()
		_RegisterExtPackTriggers(Path, "p", Map(), Described, "one", PersonalFileDescribe(["work", "pack.toml"]))
		AssertTrue(Described["ab1"].HasOwnProp("PersonalSource"), "an entry says which file of the user it comes from")
		_HTRR_Refuses("TypeError", "source descriptor", () => _RegisterExtPackTriggers(Path, "p", Map(), Map(), , 5), "a broken source")
		_HTRR_Refuses("Error", "owner is unavailable", () => _RegisterExtPackTriggers(Path, "p", Map(), Map(), , , {}), "a broken owner")
		AssertEqual(0, _RegisterExtPackTriggers(Path . ".gone", "p", Map(), Map()))
		CategoryEnabled["Hotstrings"] := false
		AssertEqual(0, _RegisterExtPackTriggers(Path, "p", Map(), Map()))
	}
}
Test("trigger index: a pack gives every section and both kinds of entry (index-rules)", _HIR_Packs)

_HIR_Folder() {
	global ScriptInformation
	Saved := ScriptInformation.Clone()
	Root := A_Temp . "\hotstring_index_folder_" . A_ScriptHwnd
	try {
		DirCreate(Root . "\work\deep")
		for Name in ["personal_hotstrings.toml", "One.TOML", "notes.txt", "work\two.toml", "work\deep\three.toml", "work\personal_hotstrings.toml", "One.backup-20260101.toml"]
			FileAppend("", Root . "\" . Name)
		ScriptInformation["PersonalHotstringsDir"] := Root . "\/"
		Labels := Map()
		for Item in HS_EnumeratePersonalExtFiles()
			Labels[Item["Label"]] := Item["Path"], AssertTrue(PersonalFileDescriptorValid(Item["PersonalSource"]))
		AssertEqual(4, Labels.Count)
		AssertTrue(Labels["One"] == Root . "\One.TOML")
		AssertTrue(Labels["work / two"] == Root . "\work\two.toml" && Labels["work / deep / three"] == Root . "\work\deep\three.toml")
		AssertTrue(Labels.Has("work / personal_hotstrings"), "only the file at the root is the user's own list")
		AssertTrue(HS_PersonalDirectoryAdmitted(Root, PersonalFileScanMaxDepth()), "the last level read")
		AssertFalse(HS_PersonalDirectoryAdmitted(Root, PersonalFileScanMaxDepth() + 1), "one level too deep")
		AssertFalse(HS_PersonalDirectoryAdmitted(Root . "\One.TOML", 1), "a file is no folder")
		AssertFalse(HS_PersonalDirectoryAdmitted(Root . "\gone", 1))
		; Only the directory bit makes a folder: a read-only file is still no folder.
		FileSetAttrib("+R", Root . "\One.TOML")
		try {
			AssertTrue(DllCall("GetFileAttributesW", "wstr", Root . "\One.TOML", "uint") & 0x1, "the fixture is read-only")
			AssertFalse(HS_PersonalDirectoryAdmitted(Root . "\One.TOML", 1), "a read-only file is no folder")
		} finally FileSetAttrib("-R", Root . "\One.TOML")
		ScriptInformation["PersonalHotstringsDir"] := Root . "\gone"
		AssertEqual(0, HS_EnumeratePersonalExtFiles().Length)
		ScriptInformation.Delete("PersonalHotstringsDir")
		AssertEqual(0, HS_EnumeratePersonalExtFiles().Length)
	} finally {
		ScriptInformation.Clear()
		for Key, Value in Saved
			ScriptInformation[Key] := Value
		try DirDelete(Root, true)
	}
}
Test("trigger index: a personal folder gives the files of its folders (index-rules)", _HIR_Folder)





; ===================================
; ===================================
; ======= 2/ The entries held =======
; ===================================
; ===================================

_HIR_CachedRows() {
	global _HS_CACHE_ROWS, _HS_CACHE_LOADED, HS_CACHE_MARKER
	Saved := [_HS_CACHE_ROWS, _HS_CACHE_LOADED]
	Row(Trigger, Output, Sensitive, Flags := "*", Priority := "") => [Flags, Trigger, Output, false, false, Sensitive, Priority]
	_HS_CACHE_ROWS := Map("rolls.s", [Row("ab" . HS_CACHE_MARKER, "x" . HS_CACHE_MARKER, false), Row("cdE", "y", true, "*", 44), Row("fgH", "z", false, "*C"),
		["*", "ij", "w", false, false, true]], "rolls.off", [Row("no1", "x", true)], "rolls.gone", [Row("no2", "x", true)], "rolls.broken", [Row("no3", "x", true)],
		"rollsmore.s", [Row("no4", "x", true)], "other.s", [Row("no5", "x", true)])
	try _HIR_With("", Body)
	finally _HS_CACHE_ROWS := Saved[1], _HS_CACHE_LOADED := Saved[2]
	Body(Path) {
		global CategoryEnabled, _HotstringBoundSources, Features, _HotstringsCommonOverrideAdmitted
		Index := Map(), Set := Map()
		Index.CaseSense := "On"
		AssertEqual(4, _RegisterCategoryTriggersFromCache("rolls", Index, Set))
		Rolls := HotstringsResolve("rolls", "s").Priority
		AssertTrue(_HIR_Shown(Index) == "AB:AB*>X*@" . Rolls . " | Ab:Ab*>X*@" . Rolls . " | ab:ab*>x*@" . Rolls . " | cdE:cdE>y@44 | fgH:fgH>z@" . Rolls
			. " | ij:ij>w@" . Rolls, _HIR_Shown(Index))
		_HotstringBoundSources := Map("rolls", Map("sections", Map("s", true)))
		AssertEqual(0, _RegisterCategoryTriggersFromCache("rolls", Map(), Map()))
		_HotstringBoundSources := Map()
		for Category in ["magickey", "distancesreduction", "sfbsreduction"] {
			_HS_CACHE_ROWS[Category . ".s"] := [Row("ab", "x", true)]
			AssertEqual(1, _RegisterCategoryTriggersFromCache(Category, Map(), Map()), Category)
		}
		_HS_CACHE_ROWS["autocorrection.s"] := [Row("ab", "x", true)]
		Admitted := HotstringsCommonOverrideAdmitted()
		try {
			_HotstringsCommonOverrideAdmitted := false
			for Name in ["Autocorrection", "autocorrection"]
				AssertEqual(0, _RegisterCategoryTriggersFromCache(Name, Map(), Map()))
			_HotstringsCommonOverrideAdmitted := true
			AssertEqual(1, _RegisterCategoryTriggersFromCache("autocorrection", Map(), Map()))
		} finally _HotstringsCommonOverrideAdmitted := Admitted
		_HS_CACHE_LOADED := true
		AssertTrue(_PrefixWatcherCategoryIsCached(StrUpper(HotstringsBundledCategories()[1])) == true)
		AssertTrue(_PrefixWatcherCategoryIsCached("personal") == false)
		_HS_CACHE_LOADED := false
		AssertTrue(_PrefixWatcherCategoryIsCached(HotstringsBundledCategories()[1]) == false, "not before the cache is read")
		CategoryEnabled["Hotstrings"] := false
		AssertEqual(0, _RegisterCategoryTriggersFromCache("rolls", Map(), Map()))
		CategoryEnabled["Hotstrings"] := true
		Features := Map("hotstrings", Map())
		AssertEqual(0, _RegisterCategoryTriggersFromCache("rolls", Map(), Map()))
	}
}
Test("trigger index: the cached entries give the same index (index-rules)", _HIR_CachedRows)

_HIR_Prefixes() {
	global ScriptInformation, _PrefixIndex, _TriggerSet
	Saved := [ScriptInformation["MagicKey"], _PrefixIndex, _TriggerSet]
	ScriptInformation["MagicKey"] := "**"
	try {
		for Row in [["a**", "a"], ["ab", "ab"], ["a", ""], ["**", "**"], ["ab*", "ab*"], ["a**b", "a**b"]] {
			Index := Map(), Set := Map()
			_AddTriggerToIndex(Row[1], "x", "rolls", "s", "", Index, Set, 7)
			AssertTrue((Index.Count ? _HIR_Shown(Index) : "") == (Row[2] == "" ? "" : Row[2] . ":" . Row[1] . ">x@7"), Row[1])
			AssertEqual(Index.Count, Set.Count, "a trigger too short to be shown is not indexed")
		}
		Index := Map(), Set := Map()
		_AddTriggerToIndex("aB", "x", "rolls", "s", 3, Index, Set, 7)
		_AddTriggerToIndex("aB", "y", "rolls", "s", "", Index, Set)
		AssertTrue(_HIR_Shown(Index) == "aB:aB>x@3 | aB:aB>y@" . HotstringsResolve("rolls", "s").Priority, "its own priority first: " . _HIR_Shown(Index))
		AssertTrue(Set["ab"].Output == "y", "known in lower case")
		_PrefixIndex := Map(), _TriggerSet := Map()
		_AddTriggerToIndex("ab", "x", "rolls", "s")
		AssertTrue(_PrefixIndex.Has("ab") && _TriggerSet.Has("ab"))
		for Row in [["a**", "A**>Xy a**>xy"], ["ab", "AB>XY Ab>Xy ab>xy"], ["", ""]] {
			Index := Map()
			Index.CaseSense := "On"
			_AddTriggerVariants(Row[1], "xy", "rolls", "s", false, false, 1, Index, Map())
			Text := ""
			for Prefix, Entries in Index
				for Entry in Entries
					Text .= (Text == "" ? "" : " ") . Entry.Trigger . ">" . Entry.Output
			AssertTrue(Text == Row[2], Row[1] . " gives " . Text)
		}
	} finally ScriptInformation["MagicKey"] := Saved[1], _PrefixIndex := Saved[2], _TriggerSet := Saved[3]
}
Test("trigger index: an entry is found by what is typed before its last key (index-rules)", _HIR_Prefixes)
