; tests/unit/hotstrings/engine/catalogue/scope/test_scope_choices.ahk

; ==============================================================================
; MODULE: Hotstring Category and Extension Choices
; DESCRIPTION:
; What « check all » and « uncheck all » write for categories and for one
; extension: the exact batch of choices, the configuration rows they become,
; and each refusal, which leaves nothing half selected.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/extension_packs.ahk
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/scope.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with some functions answered by ports, then gives them back.
_SCC_WithPorts(Ports, Body) {
	try {
		for Owner, Port in Ports
			Owner.DefineProp("Call", { Call: Port })
		return Body.Call()
	} finally {
		for Owner in Ports
			if Owner.HasOwnProp("Call")
				Owner.DeleteProp("Call")
	}
}

; The message an action refuses with, "" when it goes through.
_SCC_Refusal(Action) {
	try Action.Call()
	catch as Err
		return Err.Message
	return ""
}

; A batch as « group=1 | group/section=1 ».
_SCC_ChoiceText(Choices) {
	Text := ""
	for Choice in Choices
		Text .= (A_Index > 1 ? " | " : "") . Choice["group"]
			. (Choice.Has("section") ? "/" . Choice["section"] : "") . "=" . Choice["enabled"]
	return Text
}

; Configuration rows as « section|key=value », « - » for a deleted one.
_SCC_RowText(Rows) {
	Text := ""
	for Row in Rows
		Text .= (A_Index > 1 ? "`n" : "") . Row.Section . "|" . Row.Key . "="
			. (Row.HasOwnProp("Delete") ? "-" : Row.Value)
	return Text
}

; The refusal one selection meets, after checking no partial batch comes with it.
_SCC_PlanRefusal(Inventory, Targets, Enabled, Bound := []) {
	Reason := "left over"
	Result := HotstringsCategoryScopePlan(Inventory, Targets, Enabled, &Reason, Bound)
	AssertTrue(Result is Integer && Result == 0, "a refused selection returns no batch")
	return Reason
}





; ====================================
; ====================================
; ======= 2/ Selection batches =======
; ====================================
; ====================================

_SCC_Batches() {
	Inventory := Map("rolls", ["hc", "sx"], "magickey", ["repeat", "symbols"], "empty", [])
	Bound := [Map("group", "magickey", "section", "repeat"), Map("group", "rolls", "section", "sx")]
	Rows := [
		[["rolls"], 1, [], "rolls=1 | rolls/hc=1 | rolls/sx=1"],
		[["rolls", "empty"], 0, [], "rolls=0 | rolls/hc=0 | rolls/sx=0 | empty=0"],
		; A bound section opens its category once; closing it leaves the category open.
		[[], 1, Bound, "magickey=1 | magickey/repeat=1 | rolls=1 | rolls/sx=1"],
		[[], 0, Bound, "magickey/repeat=0 | rolls/sx=0"],
		[[], 1, [Bound[1], Map("group", "magickey", "section", "symbols")],
			"magickey=1 | magickey/repeat=1 | magickey/symbols=1"],
		; A section already covered by its whole category is not written twice.
		[["rolls"], 1, Bound, "rolls=1 | rolls/hc=1 | rolls/sx=1 | magickey=1 | magickey/repeat=1"],
		[["rolls"], 0, Bound, "rolls=0 | rolls/hc=0 | rolls/sx=0 | magickey/repeat=0"]]
	for Row in Rows {
		Reason := "left over"
		Choices := HotstringsCategoryScopePlan(Inventory, Row[1], Row[2], &Reason, Row[3])
		AssertTrue(Choices is Array, "selection " . A_Index . " is accepted")
		AssertEqual(Row[4], _SCC_ChoiceText(Choices), "selection " . A_Index)
		AssertEqual("", Reason, "an accepted selection gives no reason")
	}
	Reason := "left over"
	AssertEqual("rolls=1 | rolls/hc=1 | rolls/sx=1",
		_SCC_ChoiceText(HotstringsCategoryScopePlan(Inventory, ["rolls"], 1, &Reason)),
		"the bound sections are optional")
	AssertEqual("", Reason)
}
Test("scope choices: each selection gives its exact batch (scope-choices)", _SCC_Batches)

_SCC_Refusals() {
	Inventory := Map("rolls", ["hc"], "flat", "hc", "dashed", ["hc", "-"], "twice", ["hc", "hc"],
		"dotted", ["a.b"], "unnamed", [""], "typed", [1])
	Bind(Group, Section) => [Map("group", Group, "section", Section)]
	Hole := ["rolls", , "rolls"]
	Rows := [
		["invalid-request", [], ["rolls"], 1, []], ["invalid-request", Inventory, "rolls", 1, []],
		["invalid-request", Inventory, Hole, 1, []], ["invalid-request", Inventory, ["rolls"], 1, "rolls"],
		["invalid-request", Inventory, ["rolls"], 1, Hole], ["invalid-request", Inventory, ["rolls"], "1", []],
		["invalid-request", Inventory, ["rolls"], 2, []], ["invalid-request", Inventory, ["rolls"], -1, []],
		["empty-scope", Inventory, [], 1, []], ["empty-scope", Inventory, [], 0, []],
		["invalid-category", Inventory, [""], 1, []], ["invalid-category", Inventory, ["rolls.hc"], 1, []],
		["invalid-category", Inventory, [1], 1, []], ["invalid-category", Inventory, ["rolls", "rolls"], 1, []],
		["unknown-category", Inventory, ["other"], 1, []], ["unknown-category", Inventory, ["flat"], 1, []],
		["invalid-section", Inventory, ["dashed"], 1, []], ["invalid-section", Inventory, ["twice"], 1, []],
		["invalid-section", Inventory, ["dotted"], 1, []], ["invalid-section", Inventory, ["unnamed"], 1, []],
		["invalid-section", Inventory, ["typed"], 1, []],
		["invalid-section", Inventory, [], 1, ["rolls"]], ["invalid-section", Inventory, [], 1, [Map("section", "hc")]],
		["invalid-section", Inventory, [], 1, [Map("group", "rolls")]],
		["invalid-section", Inventory, [], 1, Bind("", "hc")], ["invalid-section", Inventory, [], 1, Bind("a.b", "hc")],
		["invalid-section", Inventory, [], 1, Bind("rolls", "")], ["invalid-section", Inventory, [], 1, Bind("rolls", "a.b")],
		["invalid-section", Inventory, [], 1, Bind("dashed", "-")], ["invalid-section", Inventory, [], 1, Bind("rolls", "sx")],
		["unknown-category", Inventory, [], 1, Bind("other", "hc")], ["unknown-category", Inventory, [], 1, Bind("flat", "hc")],
		["invalid-section", Inventory, [], 1, Bind("dashed", "hc")], ["invalid-section", Inventory, [], 1, Bind("twice", "hc")],
		["invalid-section", Inventory, [], 1, Bind("dotted", "a")], ["invalid-section", Inventory, [], 0,
			[Map("group", "rolls", "section", "hc"), Map("group", "rolls", "section", "hc")]],
		["invalid-section", Map("rolls", ["hc", "sx"]), [], 0, [Bind("rolls", "hc")[1], Bind("rolls", "sx")[1], Bind("rolls", "hc")[1]]]]
	for Row in Rows
		AssertEqual(Row[1], _SCC_PlanRefusal(Row[2], Row[3], Row[4], Row[5]), "refused selection " . A_Index)
}
Test("scope choices: a malformed or unknown selection is refused with its reason (scope-choices)", _SCC_Refusals)

; Only the hotstring categories of the tray are listed, each with the last part
; of its features' paths.
_SCC_CategoryInventory() {
	Asked := []
	Read(Prefix) {
		Asked.Push(Prefix)
		return Prefix == "hotstrings.rolls"
			? [Map("path", "hotstrings.rolls.hc"), Map("path", "hotstrings.rolls.sx")] : []
	}
	Inventory := _HotstringsCategoryScopeInventory(
		Map("Rolls", "hotstrings.rolls", "MagicKey", "hotstrings.magic_key", "Layout", "layout",
			"Gestures", "gestures.hotstrings.taps"), Read)
	AssertEqual(2, Inventory.Count, "the layout and the gestures are no hotstring categories")
	AssertEqual("hc sx", _JoinParts(Inventory["Rolls"]))
	AssertEqual(0, Inventory["MagicKey"].Length)
	AssertEqual("hotstrings.magic_key hotstrings.rolls", _JoinParts(Asked), "each is read under its own prefix")
}
Test("scope choices: only hotstring categories are listed, by section (scope-choices)", _SCC_CategoryInventory)





; =====================================
; =====================================
; ======= 3/ Configuration rows =======
; =====================================
; =====================================

; Runs Body with the shipped switches and the native categories of this file.
_SCC_WithCategories(Body) {
	global Features, _LegacyTopCategoryMap
	SavedFeatures := Features
	HadMap := IsSet(_LegacyTopCategoryMap), SavedMap := HadMap ? _LegacyTopCategoryMap : 0
	try {
		Features := ManifestBuildFeaturesMap()
		_LegacyTopCategoryMap := Map("Rolls", "hotstrings.rolls", "MagicKey", "hotstrings.magic_key",
			"DistancesReduction", "hotstrings.distances_reduction", "Layout", "layout")
		return Body.Call()
	} finally {
		Features := SavedFeatures
		_LegacyTopCategoryMap := HadMap ? SavedMap : unset
	}
}

_SCC_ChoiceRows() {
	_SCC_WithCategories(Body)
	Body() {
		global Features
		Shipped := Features["hotstrings"]["rolls"]["hc"]["enabled"]
		Groups := Map("ext:sample:words", true)
		Choices := [Map("group", "MagicKey", "enabled", !ManifestDefaultFor("category_enabled.magic_key")),
			Map("group", "ext:sample:words", "enabled", 1),
			Map("group", "ext:sample:words", "section", "wanted", "enabled", 1),
			Map("group", "ext:sample:words", "section", "hidden", "enabled", 0),
			Map("group", "Rolls", "section", "hc", "enabled", !Shipped)]
		AssertEqual("category_enabled|magic_key=" . !ManifestDefaultFor("category_enabled.magic_key")
			. '`nhotstrings.groups|ext:sample:words=1'
			. '`nhotstrings.modules."ext:sample:words"|wanted=1'
			. '`nhotstrings.modules."ext:sample:words"|hidden=-'
			. "`nhotstrings.rolls.hc|enabled=" . !Shipped,
			_SCC_RowText(_HotstringsScopeChoiceOperations(Choices, Groups)), "each choice is written where it is read")
		AssertEqual(Shipped, Features["hotstrings"]["rolls"]["hc"]["enabled"],
			"planning the rows does not switch the running section")
		AssertEqual("hotstrings.rolls.hc|enabled=" . !Shipped,
			_SCC_RowText(_HotstringsScopeChoiceOperations([Choices[5]])), "the extension groups are optional")
		AssertEqual("A category scope feature could not be resolved.",
			_SCC_Refusal(() => _HotstringsScopeChoiceOperations(
				[Choices[5], Map("group", "Rolls", "section", "no_such_section", "enabled", 1)])),
			"one unknown section refuses the whole selection")
	}
}
Test("scope choices: every choice becomes the row the next start reads (scope-choices)", _SCC_ChoiceRows)





; ===================================
; ===================================
; ======= 4/ Extension choice =======
; ===================================
; ===================================

; One discovered pack: its own files as [stem, sections], its bound ones as
; [category, sections], the sections left out for a whole category.
_SCC_Pack(Id, Files, Bound := unset) {
	Pack := { id: Id, toml_files: [] }
	for File in Files {
		Sections := []
		for Name in File[2]
			Sections.Push(Map("name", Name))
		Pack.toml_files.Push({ category: File[1], sections: Sections })
	}
	if IsSet(Bound) {
		Pack.bound_files := []
		for File in Bound {
			Binding := Map("category", File[1])
			if File.Length > 1
				Binding["sections"] := File[2]
			Pack.bound_files.Push({ binding: Binding })
		}
	}
	return Pack
}

; Applies the extension's choice over discovered packs. The journal is a port:
; the answer holds what it receives and the rows, or the refusal, it gets.
_SCC_ApplyExtension(ExtensionId, Enabled, Packs, Options := unset) {
	Seen := { roots: "", commits: 0 }
	Scan(_This, Roots, *) {
		Seen.roots := Roots
		return Packs
	}
	Commit(_This, Area, Mode, Operations, Given, *) {
		Seen.commits += 1, Seen.area := Area, Seen.mode := Mode, Seen.options := Given
		try Seen.rows := _SCC_RowText(Operations.Call())
		catch as Err
			Seen.rows := "refused: " . Err.Message
		return "the receipt"
	}
	Ports := Map(HotstringExtensions_Scan, Scan, ConfigScopeCommitOperations, Commit,
		_HotstringExtensions_CurrentRoots, (*) => "the current roots")
	Seen.receipt := _SCC_WithPorts(Ports, () => _SCC_WithCategories(
		() => IsSet(Options) ? HotstringsExtensionScopeApply(ExtensionId, Enabled, Options)
			: HotstringsExtensionScopeApply(ExtensionId, Enabled)))
	return Seen
}

_SCC_ExtensionRows() {
	Packs := [_SCC_Pack("other", [["ext:other:words", ["far"]]], [["rolls"]]),
		_SCC_Pack("sample", [["ext:sample:words", ["wanted", "hidden"]]],
			[["distances_reduction", ["qu"]], ["magic_key", ["repeat_corrections"]]])]
	Off := _SCC_ApplyExtension("sample", 0, Packs)
	AssertEqual("the receipt", Off.receipt, "the journal's receipt goes back to the menu")
	AssertEqual(1, Off.commits)
	AssertEqual("hotstrings", Off.area)
	AssertEqual("disable_all", Off.mode)
	AssertTrue(Off.options is Map && Off.options.Count == 0, "no port is given by the menu")
	AssertEqual("the current roots", Off.roots, "the packs are read again where they live")
	Quoted := '"ext:sample:words"'
	Expected := "hotstrings.groups|ext:sample:words=-`nhotstrings.modules." . Quoted . "|wanted=-`n"
		. "hotstrings.modules." . Quoted . "|hidden=-"
	for Path in ["hotstrings.distances_reduction.qu", "hotstrings.magic_key.repeat_corrections"]
		Expected .= "`n" . Path . "|enabled=" . (ManifestDefaultFor(Path . ".enabled") ? 0 : "-")
	AssertEqual(Expected, Off.rows, "closing keeps the native categories open and spares the other extension")
	Options := Map("roots", (*) => "given roots")
	On := _SCC_ApplyExtension("sample", 1, Packs, Options)
	AssertEqual("enable_all", On.mode)
	AssertEqual("given roots", On.roots)
	AssertTrue(On.options == Options, "the ports reach the journal")
	for Row in ["hotstrings.groups|ext:sample:words=1", "hotstrings.modules." . Quoted . "|wanted=1",
		"hotstrings.modules." . Quoted . "|hidden=1"]
		AssertContains(On.rows . "`n", Row . "`n")
	AssertContains(On.rows, "category_enabled|distances_reduction=", "opening a bound section opens its category")
	AssertContains(On.rows, "category_enabled|magic_key=")
	AssertFalse(InStr(On.rows, "ext:other"), "another extension keeps its choices")
	AssertFalse(InStr(On.rows, "rolls"), "and its bound category")
}
Test("scope choices: an extension's switch writes its groups and bound sections (scope-choices)", _SCC_ExtensionRows)

; A binding without sections takes the whole native category.
_SCC_ExtensionWholeCategory() {
	Whole := _SCC_ApplyExtension("sample", 0, [_SCC_Pack("sample", [], [["rolls"]])])
	Expected := "category_enabled|rolls=" . (ManifestDefaultFor("category_enabled.rolls") ? 0 : "-")
	AssertEqual(1, InStr(Whole.rows, Expected), "the category's own switch comes first")
	Sections := 0
	for Entry in ManifestFeaturesForSection("hotstrings.rolls") {
		Sections += 1
		AssertContains(Whole.rows . "`n", "`n" . Entry["path"] . "|enabled=")
	}
	Assert(Sections > 5, "the shipped category holds its sections")
	StrReplace(Whole.rows, "`n", "`n", , &Breaks)
	AssertEqual(Sections, Breaks, "nothing else is written")
}
Test("scope choices: an extension bound to a whole category switches it whole (scope-choices)",
	_SCC_ExtensionWholeCategory)

_SCC_ExtensionRefusals() {
	Words := ["ext:sample:words", ["wanted"]]
	Rows := [
		["The extension no longer owns this selection.", [_SCC_Pack("other", [Words])]],
		["The extension no longer owns this selection.", []],
		["Extension ownership is ambiguous.", [_SCC_Pack("sample", [Words]), _SCC_Pack("sample", [])]],
		["Extension category ownership is ambiguous.", [_SCC_Pack("sample", [Words, Words])]],
		["Extension category ownership is ambiguous.", [_SCC_Pack("sample", [["Rolls", ["hc"]]])]],
		["An extension binding has no native category owner.", [_SCC_Pack("sample", [Words], [["unknown"]])]],
		["Extension selection refused: invalid-section", [_SCC_Pack("sample", [["ext:sample:words", ["-"]]])]],
		["Extension selection refused: empty-scope", [_SCC_Pack("sample", [])]]]
	for Row in Rows
		AssertEqual("refused: " . Row[1], _SCC_ApplyExtension("sample", 1, Row[2]).rows, "refused extension " . A_Index)
}
Test("scope choices: a pack removed, doubled or misbound refuses its switch (scope-choices)", _SCC_ExtensionRefusals)
