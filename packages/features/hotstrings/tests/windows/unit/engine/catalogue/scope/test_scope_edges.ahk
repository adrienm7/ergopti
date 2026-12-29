; tests/unit/hotstrings/engine/catalogue/scope/test_scope_edges.ahk

; ==============================================================================
; MODULE: Edges of a Hotstring Reset and of an Extension Choice
; DESCRIPTION:
; Names and files at the limits of what a reset or an extension's switch works
; on: separators, underscores, capitals, names that run into each other, and an
; override file that is also one of the user's files.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/extension_packs.ahk
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/scope.ahk





; ====================================
; ====================================
; ======= 1/ Extension choices =======
; ====================================
; ====================================

; A separator is no section, even of a category nobody knows.
_XSR_SeparatorSection() {
	Inventory := Map("rolls", ["hc"])
	Refuse(Group, Section) => _SCC_PlanRefusal(Inventory, [], 1, [Map("group", Group, "section", Section)])
	AssertExact("invalid-section", Refuse("other", "-"))
	AssertExact("invalid-section", Refuse("other", ""))
	AssertExact("unknown-category", Refuse("other", "hc"), "a real name is told apart from its category")
}
Test("scope edges: a menu separator is refused as a section (scope-edges)", _XSR_SeparatorSection)

; A section given twice is refused, even when its whole category is chosen too.
_XSR_SectionTwice() {
	Pair := Map("group", "rolls", "section", "hc")
	for Targets in [[], ["rolls"]]
		for Enabled in [0, 1]
			AssertExact("invalid-section", _SCC_PlanRefusal(Map("rolls", ["hc"]), Targets, Enabled, [Pair, Pair]), Targets.Length . " " . Enabled)
}
Test("scope edges: a section given twice refuses the whole choice (scope-edges)", _XSR_SectionTwice)

; The menu may spell a category with underscores; a binding finds it all the same.
_XSR_UnderscoredCategory() {
	Rows := ""
	Commit(_This, Area, Mode, Operations, *) {
		Rows := _SCC_RowText(Operations.Call())
		return "the receipt"
	}
	Packs := [_SCC_Pack("sample", [], [["magic_key", ["repeat_corrections"]]])]
	_SCC_WithCategories(Body)
	Body() {
		global _LegacyTopCategoryMap
		_LegacyTopCategoryMap := Map("Magic_Key", "hotstrings.magic_key")
		AssertExact("the receipt", _SCC_WithPorts(Map(HotstringExtensions_Scan, (*) => Packs, ConfigScopeCommitOperations, Commit,
			_HotstringExtensions_CurrentRoots, (*) => []), () => HotstringsExtensionScopeApply("sample", 0)))
	}
	Path := "hotstrings.magic_key.repeat_corrections"
	AssertExact(Path . "|enabled=" . (ManifestDefaultFor(Path . ".enabled") ? 0 : "-"), Rows)
}
Test("scope edges: a bound section finds its category under any underscores (scope-edges)", _XSR_UnderscoredCategory)





; =====================================
; =====================================
; ======= 2/ What a reset lists =======
; =====================================
; =====================================

; A virtual entry has no file, so it has no switch to reset, whoever supplies it.
_XSR_VirtualEntry() {
	_SFI_InFolder(Body)
	Body(Folder) {
		Shown := _SFI_Entry("ext:sample:words", "", false, "sample"), Virtual := _SFI_Entry("ext:sample:ghost", "", false, "sample")
		Shown.IsVirtual := false, Virtual.IsVirtual := true
		AssertExact("category_enabled.gate hotstrings.groups.ext:sample:words hotstrings.modules.ext:sample:words.words",
			_JoinParts(HotstringsScopeFiles(_SFI_Options(Folder, [Virtual, Shown])).Inventory()))
	}
}
Test("scope edges: a virtual category has no switch to reset (scope-edges)", _XSR_VirtualEntry)

; Rows come in the order a reader expects, capitals or not.
_XSR_DelimiterOrder() {
	global HSE_Terminators
	Saved := HSE_Terminators
	HSE_Terminators := { all: (*) => [Map("key", "Zed"), Map("key", "comma"), Map("key", "apple")] }
	try _SFI_InFolder(Body)
	finally HSE_Terminators := Saved
	Body(Folder) {
		FileAppend("[hotstrings.terminator_states]`nZed = true`ncomma = true`napple = true`n", Folder . "config.toml", "UTF-8-RAW")
		AssertExact("hotstrings.terminator_states|apple=-`nhotstrings.terminator_states|comma=-`nhotstrings.terminator_states|Zed=-",
			_SFI_RowText(_HotstringsScopeDelimiterRows(Folder . "config.toml")))
	}
}
Test("scope edges: the delimiters go back in alphabetical order (scope-edges)", _XSR_DelimiterOrder)





; ========================================
; ========================================
; ======= 3/ What a reset rewrites =======
; ========================================
; ========================================

; Two settings whose names run into each other stay two: « words » + « textcolor »
; and « wordstext » + « color » are the same letters.
_XSR_JoinedNames() {
	_SFI_InFolder(Body)
	Body(Folder) {
		Rows := [], Options := _SFI_Options(Folder, [_SFI_Entry("words"), _SFI_Entry("wordstext")], [])
		_SFI_WithPorts(Map(_PersonalTomlOverrideFields, (*) => ["color", "textcolor"]), () => _SFI_Build(Options, "clear", &Rows))
		Expected := ""
		for Section in ["words", "wordstext", "_global", "dynamichotstrings"]
			Expected .= Section . "|color=-`n" . Section . "|textcolor=-`n"
		AssertExact(RTrim(Expected, "`n"), _SFI_RowText(Rows))
	}
}
Test("scope edges: every setting is reset, whatever its section is called (scope-edges)", _XSR_JoinedNames)

; The user may name the override file as one of their own files: its tuning goes
; with the overrides, its texts stay.
_XSR_OverrideFileOfTheUser() {
	Tuned := '[_meta]`ndelay = 2.5`ndescription = "Mine"`n[_meta.sections.words]`npriority = 3`nunknown = 1`n[rolls]`ncolor = "#112233"`nkept = 1`n'
	_SFI_InFolder(Body)
	Body(Folder) {
		Path := Folder . "overrides.toml"
		FileAppend(Tuned, Path, "UTF-8-RAW")
		Options := _SFI_Options(Folder, [_SFI_Entry("personal:over", Path, true), _SFI_Entry("rolls")])
		_SFI_Build(Options, "clear", &Rows)
		Expected := ""
		for Section in ["_meta", "_meta.sections.words"]
			for Field in ["delay", "color", "priority", "show_tooltip"]
				Expected .= Section . "|" . Field . "=-`n"
		AssertExact(1, InStr(_SFI_RowText(Rows), Expected . _SFI_Cleared("rolls"), true), "the file's own rows, then the overrides: " . _SFI_RowText(Rows))
		Owner := HotstringsScopeFiles(Options, "clear")
		Owner.Inventory()
		Candidates := _SFI_WithBaseDelay(0.2, () => Owner.Build())
		AssertExact(1, Candidates.Length, "one file, written once")
		AssertExact("ok", Candidates[1].image["status"])
		Left := TOML_ParseDocument(Candidates[1].image["content"])
		AssertExact("description", _JoinParts([_XSR_Plain(Left["_meta"])*]))
		AssertExact("unknown", _JoinParts([Left["_meta"]["sections"]["words"]*]))
		AssertExact("kept", _JoinParts([Left["rolls"]*]))
	}
}
; The names of a table that hold no table.
_XSR_Plain(Table) {
	Names := []
	for Name, Value in Table
		if !(Value is Map)
			Names.Push(Name)
	return Names
}
Test("scope edges: an override file that is also the user's loses its tuning only (scope-edges)", _XSR_OverrideFileOfTheUser)
