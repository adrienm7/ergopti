; tests/unit/menu/engine/manifest/test_manifest_menu_groups_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Group And Template Attachment Tests
; DESCRIPTION:
; Which declared row an identity selects, when a group or a template is attached
; to a native menu or refused whole, and how deep each entry point draws.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Declared Selection =======
; =====================================
; =====================================

_MMGR_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}

_MMGR_Find(Root) {
	Row := Map("type", "command", "id", "c")
	Root["m"] := [Row], Root[""] := [Row], Root[5] := [Row]
	AssertTrue(_MR_FindItemById("m", "c") == Row)
	for Pair in [["", "c"], [5, "c"]]
		AssertEqual(0, _MR_FindItemById(Pair*), "a menu is named by text")
	for Id in ["", 5] {
		Root["m"] := [Map("type", "command", "id", Id)]
		AssertEqual(0, _MR_FindItemById("m", Id), "a row is named by text")
	}
	AssertEqual(0, _MR_BuildBuiltinGroup("nope", "Cat"))
	AssertEqual(0, _MR_DeclaredReplayGroupIdentity(Map("type", "group", "id", "g", "i18n", 5), "m") != "")
}
Test("manifest groups: a row is selected by text names only", () => _MMGR_With(_MMGR_Find))

_MMGR_Snapshot(Root) {
	AssertEqual(0, _MR_ReasonedGroupSnapshot(_MMXC_Derived(Map())), "another class has no receipt")
	Held := [1]
	Receipt := _MR_ReasonedGroupSnapshot(Held)
	AssertEqual(1, _MR_ReasonedGroupCurrent(Receipt))
	Held.Base := MMXCList.Prototype
	AssertEqual(0, _MR_ReasonedGroupCurrent(Receipt), "a value that changed its class")
}
Test("manifest groups: a receipt is taken of plain containers only", () => _MMGR_With(_MMGR_Snapshot))

_MMGR_ReasonCases(Root) {
	Item := Map("id", "c", "disabled_reason_key", "k.why", "disabled_reasons", [Map()])
	Getters := Map("", () => 1, "on", () => 1)
	Read() {
		Answer := ""
		Text := _MMDG_Lines(() => Answer := _MR_DisabledReason(Item, "m", Getters, &Reason))
		return Answer . " " . (InStr(Text, "No getter or reason for disabled reason") ? "logged" : "silent")
	}
	for Bad in [Map("when", "", "reason_key", "k.newer"), Map("when", "on", "reason_key", ""),
		Map("when", "absent", "reason_key", "k.newer")] {
		Item["disabled_reasons"] := [Bad]
		AssertEqual("0 logged", Read())
	}
	Item["disabled_reasons"] := "on"
	Text := _MMDG_Lines(() => _MR_DisabledReason(Item, "m", Getters, &Reason))
	AssertContains(Text, "Invalid disabled reasons on 'm.c'")
}
Test("manifest groups: a malformed disabled reason refuses the row", () => _MMGR_With(_MMGR_ReasonCases))

_MMGR_Switches(Root) {
	Root["m"] := [Map("type", "choice", "id", "h", "i18n", "k.title", "path", "p", "platforms", ["ahk"],
		"choices", [Map("value", "a", "i18n", "k.a")])]
	AssertTrue(MenuRenderer_ChoiceRow("m", "h", Map("h", (*) => 0), Map()) is Map, "a choice declared for Windows")
	Text := _MMDG_Lines(() => MenuRenderer_ChoiceRow("m", "absent", Map(), Map()))
	AssertContains(Text, "Missing declared choice 'm.absent'")
	Text := _MMDG_Lines(() => MenuRenderer_ChoiceRow("m", "h", Map(), Map()))
	AssertContains(Text, "No command 'h' for the 'm.h' choice")
	Root["m"] := [Map("type", "toggle", "id", "t", "i18n", "k.title", "checked_when", ["on"])]
	Drawn := ""
	Text := _MMDG_Lines(() => Drawn := _MR_RenderToggle(Menu(), Root["m"][1], "m", Map(), Map()))
	AssertEqual(0, Drawn)
	AssertContains(Text, "No command 't' for the 'm' category switch")
	Text := _MMDG_Lines(() => _MR_RenderToggle(Menu(), Map("type", "toggle", "id", "t"), "m", Map(), Map()))
	AssertContains(Text, "toggle item in 'm' missing id or i18n")
}
Test("manifest groups: a switch or choice without its owner says why", () => _MMGR_With(_MMGR_Switches))

_MMGR_StandIn(Root) {
	Target := Menu()
	for Item in [Map("id", "x", "i18n", "", "reason_key", "k.why"), Map("id", "x", "i18n", "k.a", "reason_key", "")] {
		Answer := ""
		Row := Item
		Text := _MMDG_Lines(() => Answer := _MR_RenderGreyedStandIn(Target, Row, "m"))
		AssertEqual(0, Answer)
		AssertContains(Text, "lacks its label or reason")
	}
	AssertEqual(0, TrayMenuItemCount(Target))
	for Entry in [Map("disabled", true, "reason_key", "k.why"), Map("disabled", true, "i18n", "k.a"),
		Map("disabled", true, "i18n", "", "reason_key", "k.why"),
		Map("disabled", true, "i18n", "k.a", "reason_key", "")] {
		Thrown := ""
		try MenuRenderer_StageDisabledTopLevel(Entry)
		catch ValueError as Failure
			Thrown := Failure.Message
		AssertEqual("Disabled root presentation requires its declared label and reason", Thrown)
	}
}
Test("manifest groups: a grayed stand-in needs its label and reason", () => _MMGR_With(_MMGR_StandIn))





; =================================
; =================================
; ======= 2/ Native Parents =======
; =================================
; =================================

_MMGR_Groups(Root) {
	Child := Menu(), Child.Add("inside", (*) => 0)
	Item := Map("type", "group", "id", "g", "i18n", "k.title")
	Root["m"] := [Item], Root["accented_letters_group"] := [Map("type", "letter_picker")]
	Append() => MenuRenderer_AppendGroup(Menu(), "m", "g", Map("g", () => Child))
	AssertEqual(1, Append())
	for Key in ["", 5] {
		Item["i18n"] := Key
		AssertEqual(0, Append(), "a parent needs its caption key")
	}
	Item["i18n"] := ""
	Target := Menu()
	_MR_RenderGroup(Target, Item, "Cat", Map("g", () => Child), "m")
	AssertEqual(0, TrayMenuItemCount(Target), "no caption, no parent")
	Item["i18n"] := "k.title"
	for Field in ["caption_layout", "caption_joiner"] {
		Item[Field] := Field == "caption_layout" ? "prefix" : ": "
		AssertEqual(0, _MR_RenderGroup(Target, Item, "Cat", Map("g", () => Child), "m", Map()), "half a layout")
		Item.Delete(Field)
	}
	Item["id"] := "accented_letters"
	Sub := _MR_BuildBuiltinGroup("accented_letters", "Cat")
	AssertEqual(0, TrayMenuItemCount(Sub), "an entry without a letter adds no picker")
}
Test("manifest groups: a parent is attached only when completely declared", () => _MMGR_With(_MMGR_Groups))

_MMGR_Reasoned(Root) {
	Child := Menu(), Child.Add("inside", (*) => 0)
	Item := Map("type", "group", "id", "g", "i18n", "k.title", "disabled_reason_key", "k.why")
	Root["m"] := [Item]
	Target := Menu()
	Draw(Builders, States) => String(_MR_RenderGroup(Target, Item, "Cat", Builders, "m", States))
	Builders := Map("g", () => Child)
	Calls := {N: 0}, Counting := Map("g", () => (Calls.N += 1, Child))
	Extra := Counting.Clone(), Extra.Extra := 1
	AssertEqual("0", Draw(Extra, Map()))
	Plain := Map(), Plain.Extra := 1
	AssertEqual("0", Draw(Counting, Plain))
	Item.Extra := 1
	AssertEqual("0", Draw(Counting, Map()))
	Item.DeleteProp("Extra")
	AssertEqual(0, Calls.N, "nothing is built over a source that is not plain")
	Tagged := Builders.Clone(), Tagged.Extra := 1
	AssertEqual("0", Draw(Tagged, Map()), "builders that are not plain")
	States := Map(), States.Extra := 1
	AssertEqual("0", Draw(Builders, States), "states that are not plain")
	Item.Extra := 1
	AssertEqual("0", Draw(Builders, Map()), "a row that is not plain")
	Item.DeleteProp("Extra")
	Text := _MMDG_Lines(() => AssertEqual("0", Draw(Map("g", () => "menu"), Map())))
	AssertFalse(InStr(Text, "declared parent"), "a builder without a menu stops before the parent")
	AssertEqual("0", Draw(Map(), Map()), "no builder for this group")
	Item["label_prefix"] := "> "
	AssertEqual("0", Draw(Builders, Map()), "a parent the declaration refuses")
	Item.Delete("label_prefix")
	AssertEqual(0, TrayMenuItemCount(Target))
	AssertEqual("1", Draw(Builders, Map()))
	AssertEqual("Title/s|", _MMFX_Native(Target))
}
Test("manifest groups: a reasoned parent is attached whole or not at all", () => _MMGR_With(_MMGR_Reasoned))





; ====================================
; ====================================
; ======= 3/ Template Adoption =======
; ====================================
; ====================================

; A row tree whose deepest row sits at the shared depth limit.
_MMGR_Deep() {
	Rows := [Map("label", "leaf")]
	loop MR_MAX_LIST_DEPTH - 1
		Rows := [Map("label", "level", "items", Rows)]
	return Rows
}

; The number of rows in the deepest menu under Built.
_MMGR_Leaves(Built) {
	Handle := Built.Handle
	while Child := TrayMenuSubmenuHandle(Handle, 0)
		Handle := Child
	return TrayMenuHandleItemCount(Handle)
}

_MMGR_EntryPoints(Root) {
	Root["m"] := [Map("type", "list", "id", "rows")]
	Children := Map("rows", _MMGR_Deep)
	Deep := MR_MAX_LIST_DEPTH - 1
	Target := Menu()
	AssertEqual(1, MenuRenderer_AppendTemplate(Target, "m", Map(), Map(), Children))
	AssertEqual(Deep, _MMBE_Depth(Target), "a template draws down to the limit")
	AssertEqual(1, _MMGR_Leaves(Target))
	Target := Menu()
	AssertEqual(1, MenuRenderer_AppendRows(Target, "m", "rows", _MMGR_Deep()))
	AssertEqual(Deep, _MMBE_Depth(Target), "appended rows too")
	AssertEqual(1, _MMGR_Leaves(Target))
	Target := Menu()
	MenuRenderer_FillFromList(Target, "m", "rows", _MMGR_Deep)
	AssertEqual(Deep, _MMBE_Depth(Target), "a filled list too")
	AssertEqual(1, _MMGR_Leaves(Target))
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger)
	AssertEqual(1, MenuRenderer_FillTemplateChild(Child, "m", Map(), Map(), Children))
	AssertEqual(Deep, _MMBE_Depth(Ledger[1]), "a template child too")
	AssertEqual(1, _MMGR_Leaves(Ledger[1]))
}
Test("manifest groups: every entry point draws down to the shared depth", () => _MMGR_With(_MMGR_EntryPoints))

_MMGR_Refusals(Root) {
	Root["m"] := [Map("type", "label", "id", "a", "i18n", "k.a")], Root[""] := Root["m"]
	for Pair in [["menu", "m"], [Menu(), ""]]
		AssertEqual("0", String(MenuRenderer_AppendTemplate(Pair[1], Pair[2], Map(), Map(), Map())))
	AssertEqual("0", String(MenuRenderer_AppendTemplate(Menu(), "absent", Map(), Map(), Map())))
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger)
	for Pair in [["child", "m"], [Child, ""], [Child, 5]]
		AssertEqual("0", String(MenuRenderer_FillTemplateChild(Pair[1], Pair[2], Map(), Map(), Map())))
	Root["raw"] := [Map("type", "list", "id", "rows")]
	Answer := ""
	Text := _MMDG_Lines(() => Answer := MenuRenderer_FillTemplateChild(Child, "raw", Map(), Map(),
		Map("rows", () => [Map("label", "x", "items", [{}])])))
	AssertEqual("0", String(Answer))
	AssertEqual(0, _MR_TemplateChildMenu(Child), "an unfilled child is not published")
	Root["throws"] := [Map("type", "label", "id", "a", "i18n", "k.value", "caption_getter", "n")]
	Getters := Map("n", _MMRD_Throw)
	AssertEqual("0", String(MenuRenderer_AppendTemplate(Menu(), "throws", Map(), Getters, Map())), "a reader that throws")
	Other := MenuRenderer_TemplateChild(Ledger)
	Text := _MMDG_Lines(() => Answer := MenuRenderer_FillTemplateChild(Other, "throws", Map(), Getters, Map()))
	AssertEqual("0", String(Answer))
	AssertContains(Text, "Template child 'throws' refused during admission: the reader failed")
	Filled := MenuRenderer_TemplateChild(Ledger)
	MenuRenderer_FillTemplateChild(Filled, "m", Map(), Map(), Map())
	Ledger[Ledger.Length].Add("foreign", (*) => 0)
	AssertEqual(0, _MR_TemplateChildMenu(Filled), "a filled child that gained a row")
	Thrown := ""
	try MenuRenderer_TemplateChild("ledger")
	catch TypeError as Failure
		Thrown := Failure.Message
	AssertEqual("A template child joins its caller's release ledger.", Thrown)
}
Test("manifest groups: a refused template publishes nothing", () => _MMGR_With(_MMGR_Refusals))

_MMGR_Admission(Root) {
	Admit(Row) => String(_MR_AppendTemplateRowsAdmitted([Row], 1, Map()))
	Sub := Menu()
	AssertEqual("1", Admit(Map("label", "a", "submenu", Sub, "replay_group", "g")))
	for Bad in [Map("label", "a", "submenu", Sub, "replay_group", ""),
		Map("label", "a", "submenu", Sub, "replay_group", 5), Map("label", "a", "entry", "key")]
		AssertEqual("0", Admit(Bad))
}
Test("manifest groups: adopted rows carry whole identities", () => _MMGR_With(_MMGR_Admission))

_MMGR_Repaint(Root) {
	Root["m"] := [Map("type", "check", "id", "c", "i18n", "k.title", "checked_when", ["on"])]
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger), Parent := Menu()
	try {
		MenuRenderer_FillTemplateChild(Child, "m", Map("c", (*) => 0), Map("on", () => 0), Map())
		Parent.Add("Parent", Ledger[1])
		Row := Map("label", "Parent", "submenu", Ledger[1])
		Done := () => 0
		Repaint(Target, Checked, Commit) => String(MenuRenderer_RepaintTemplateChild(Child, Target, Row, Row, Checked, Commit))
		AssertEqual("0", Repaint("menu", "Title", Done), "no parent menu")
		AssertEqual("0", Repaint(Parent, 5, Done), "a checked label is text")
		AssertEqual("0", Repaint(Parent, "Title", "commit"), "a commit is callable")
		AssertEqual("Title|", _MMFX_Native(Ledger[1]))
		AssertEqual("1", Repaint(Parent, "Title", Done))
	} finally {
		Parent.Delete()
		MenuDispatcher_PruneMenu(Ledger[1])
	}
}
Test("manifest groups: a repaint needs its parent, label and commit", () => _MMGR_With(_MMGR_Repaint))
