; tests/unit/menu/engine/manifest/test_manifest_menu_template_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Template Behaviour Tests
; DESCRIPTION:
; A child template becomes ordered provider rows only when every declaration
; and every supplied row is admitted: includes and their conditions, inert
; captions, statuses, supplied lists, and the whole-tree admission that stands
; between those rows and the native menu.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Template Rows =======
; ================================
; ================================

; The rows as text, so order and refusal are both one comparison.
_MMTP_Text(Rows) {
	if !(Rows is Array)
		return "refused"
	Text := ""
	for Row in Rows
		Text .= (Row.Has("separator") ? "-" : Row["label"]) . (Row.Get("disabled", 0) ? "/g" : "") . "|"
	return Text
}

_MMTP_Rows(Children := unset, Getters := unset) {
	return _MMTP_Text(MenuRenderer_TemplateRows("m", Map("c", (*) => 0), IsSet(Getters) ? Getters : Map(),
		IsSet(Children) ? Children : Map()))
}

_MMTP_Order(Root) {
	Root["m"] := [Map("type", "section_header", "i18n", "k.head"), Map("type", "label", "id", "l", "i18n", "k.a"),
		Map("type", "command", "id", "hidden", "i18n", "k.b", "platforms", ["hs"]), Map("type", "---"),
		Map("type", "command", "id", "c", "i18n", "k.title"), Map("type", "list", "id", "rows"),
		Map("type", "group", "id", "g", "i18n", "k.b")]
	Children := Map("rows", () => [Map("label", "One"), Map("separator", 1), Map("label", "Two")],
		"g", [Map("label", "Inside")])
	AssertEqual("— Section —/g|Aye/g|-|Title|One|-|Two|Bee|", _MMTP_Rows(Children))
	Rows := MenuRenderer_TemplateRows("m", Map("c", (*) => 0), Map(), Children)
	AssertTrue(Rows[8]["items"] == Children["g"], "a parent keeps the supplied children")
	Children["g"] := () => [Map("label", "Built")]
	AssertEqual("Built", MenuRenderer_TemplateRows("m", Map("c", (*) => 0), Map(), Children)[8]["items"][1]["label"])
	Children.Delete("g")
	AssertEqual("refused", _MMTP_Rows(Children), "a parent needs its children")
	Children["g"] := [], Children["rows"] := () => "rows"
	AssertEqual("refused", _MMTP_Rows(Children), "a list supplies an array")
	Children.Delete("rows")
	AssertEqual("refused", _MMTP_Rows(Children))
	Root["m"] := []
	AssertEqual("refused", _MMTP_Rows(), "an empty template is a missing one")
	Root["m"] := [Map("type", "command", "id", "x", "i18n", "k.a")]
	AssertEqual("refused", _MMTP_Rows(), "a command without its owner refuses the template")
	Root["m"] := [Map("type", "choice", "id", "x", "i18n", "k.a")]
	AssertEqual("refused", _MMTP_Rows(), "a type a template does not draw")
}
Test("manifest templates: rows follow the declaration, other platforms left out",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Order))

_MMTP_Inert(Root) {
	Good := Map("type", "label", "id", "l", "i18n", "k.a", "unavailable", "hide")
	Root["m"] := [Good]
	AssertEqual("Aye/g|", _MMTP_Rows())
	for Field, Value in Map("id", "", "i18n", "", "unavailable", "grey", "caption_getter", "", "extra", 1) {
		Bad := Good.Clone(), Bad[Field] := Value, Root["m"] := [Bad]
		AssertEqual("refused", _MMTP_Rows(), "an inert label refused for its " . Field)
	}
	Head := Map("type", "section_header", "i18n", "k.head", "unavailable", "grey", "reason_key", "k.why")
	Root["m"] := [Head]
	AssertEqual("— Section —/g|", _MMTP_Rows())
	Head["platforms"] := ["hs"]
	AssertEqual("Section — Paused/g|", _MMTP_Rows(), "a section missing here shows why")
	Head["unavailable"] := "hide", Head.Delete("reason_key")
	AssertEqual("", _MMTP_Rows())
	for Case_ in [["id", ""], ["id", 5], ["i18n", ""], ["unavailable", "maybe"], ["unavailable", "grey"],
			["reason_key", "k.why"], ["extra", 1]] {
		Bad := Map("type", "section_header", "i18n", "k.head", "unavailable", "hide")
		Bad[Case_[1]] := Case_[2], Root["m"] := [Bad]
		AssertEqual("refused", _MMTP_Rows(), "a header refused for its " . Case_[1])
	}
	Root["m"] := [Map("type", "section_header", "i18n", "k.head", "reason_key", "")]
	AssertEqual("refused", _MMTP_Rows())
}
Test("manifest templates: an inert caption is exact or refused",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Inert))

_MMTP_Captions(Root) {
	Value := {Text: "7%s"}, Getters := Map("cap", () => Value.Text)
	Root["m"] := [Map("type", "label", "id", "l", "i18n", "k.value", "caption_getter", "cap")]
	AssertEqual("Value 7%s/g|", _MMTP_Rows(, Getters))
	Value.Text := 7
	AssertEqual("refused", _MMTP_Rows(, Getters), "a number is no caption")
	AssertEqual("refused", _MMTP_Rows(, Map()), "a missing reader")
	AssertEqual("refused", _MMTP_Rows(, Map("cap", "text")))
	Value.Text := "7", Root["m"][1]["i18n"] := "k.a"
	AssertEqual("refused", _MMTP_Rows(, Getters), "an inert caption must show its value")
	Root["m"][1]["caption_layout"] := "suffix", Root["m"][1]["caption_joiner"] := " · "
	AssertEqual("7 · Aye/g|", _MMTP_Rows(, Getters))
	Root["m"][1]["i18n"] := "k.value"
	AssertEqual("refused", _MMTP_Rows(, Getters), "an affix takes a title without a slot")
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title", "caption_getter", "cap", "label_prefix", "> ")]
	AssertEqual("> Title|", _MMTP_Rows(, Getters), "a command may keep a fixed caption")
	Root["m"] := [Map("type", "label", "id", "l", "i18n", "k.pair", "caption_getters", ["cap", "cap"])]
	AssertEqual("7 of 7/g|", _MMTP_Rows(, Getters))
	Root["m"] := [Map("type", "section_header", "id", "h", "i18n", "k.value", "caption_getter", "cap")]
	AssertEqual("— Value 7 —/g|", _MMTP_Rows(, Getters))
	Root["m"] := [Map("type", "group", "id", "g", "i18n", "k.title", "caption_count_policy", _MMCP_Policy())]
	AssertEqual("Title (5)|", _MMTP_Rows(Map("g", []), Map("total", () => 5, "present", () => 1)))
	AssertEqual("refused", _MMTP_Rows(Map("g", []), Map()))
}
Test("manifest templates: a caption reads its native value once admitted",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Captions))

_MMTP_Icon(Root) {
	Root["m"] := [Map("type", "group", "id", "g", "i18n", "k.title", "icon_getter", "icon")]
	Read(Getter) => MenuRenderer_TemplateRows("m", Map(), Map("icon", Getter), Map("g", []))
	AssertEqual("flag.ico", _MMFX_Field(Read(() => "flag.ico")[1], "icon"))
	AssertFalse(Read(() => 5), "an icon is a path")
	AssertFalse(Read(_MMRD_Throw))
	AssertFalse(Read("text"))
	AssertFalse(MenuRenderer_TemplateRows("m", Map(), Map(), Map("g", [])))
	Root["m"][1]["icon_getter"] := ""
	AssertFalse(MenuRenderer_TemplateRows("m", Map(), Map("", () => "x"), Map("g", [])))
}
Test("manifest templates: a parent icon comes from its declared reader",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Icon))





; ===========================
; ===========================
; ======= 2/ Includes =======
; ===========================
; ===========================

_MMTP_Include(Root) {
	Include := Map("type", "include", "section", "part")
	Root["m"] := [Map("type", "label", "id", "l", "i18n", "k.title"), Include, Map("type", "include", "section", "part")]
	Root["part"] := [Map("type", "label", "id", "a", "i18n", "k.a"), Map("type", "label", "id", "b", "i18n", "k.b")]
	AssertEqual("Title/g|Aye/g|Bee/g|Aye/g|Bee/g|", _MMTP_Rows(), "one section may be included twice")
	Root["m"] := [Include]
	Include["row_id"] := "b"
	AssertEqual("Bee/g|", _MMTP_Rows(), "one named row of the section")
	Include["row_id"] := "z"
	AssertEqual("refused", _MMTP_Rows())
	Include["row_id"] := "b", Root["part"].Push(Map("type", "label", "id", "b", "i18n", "k.a"))
	AssertEqual("refused", _MMTP_Rows(), "a doubled row id is ambiguous")
	Root["part"].Pop(), Include.Delete("row_id")
	Include["present_when"] := "shown"
	AssertEqual("Aye/g|Bee/g|", _MMTP_Rows(, Map("shown", () => 1)))
	AssertEqual("", _MMTP_Rows(, Map("shown", () => 0)))
	for Answer in [2, "1", ""]
		AssertEqual("refused", _MMTP_Rows(, Map("shown", ((V) => () => V)(Answer))), "presence is a Boolean fact")
	AssertEqual("refused", _MMTP_Rows(, Map("shown", _MMRD_Throw)))
	AssertEqual("refused", _MMTP_Rows())
	Include.Delete("present_when"), Include["extra"] := 1
	AssertEqual("refused", _MMTP_Rows(), "an unknown include field")
	Include.Delete("extra"), Include["section"] := ""
	AssertEqual("refused", _MMTP_Rows())
	Include["section"] := "absent"
	AssertEqual("refused", _MMTP_Rows())
	Include["section"] := "m"
	AssertEqual("refused", _MMTP_Rows(), "a template cannot include itself")
	Root["m"] := [Map("type", "label", "id", "l", "i18n", "k.a", "on_refusal", "omit_presentation")]
	AssertEqual("refused", _MMTP_Rows(), "only an include may be omitted")
}
Test("manifest templates: an include adds its section or one row of it",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Include))

_MMTP_Omit(Root) {
	Include := Map("type", "include", "section", "part", "on_refusal", "omit_presentation")
	Root["m"] := [Include, Map("type", "label", "id", "l", "i18n", "k.title")]
	Root["part"] := [Map("type", "label", "id", "a", "i18n", "k.a")]
	AssertEqual("Aye/g|Title/g|", _MMTP_Rows())
	Root["part"][1]["extra"] := 1
	AssertEqual("Title/g|", _MMTP_Rows(), "a malformed decoration is left out, the menu stays")
	Root["part"] := []
	AssertEqual("Title/g|", _MMTP_Rows())
	Include["on_refusal"] := "ignore"
	AssertEqual("refused", _MMTP_Rows(), "an unknown refusal policy")
	Include["on_refusal"] := "omit_presentation"
	Root["part"] := [Map("type", "command", "id", "c", "i18n", "k.a")]
	AssertEqual("Title/g|", _MMTP_Rows(), "a command is no decoration")
}
Test("manifest templates: a refused decoration is omitted only by declaration",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Omit))

_MMTP_Presentation(Root) {
	Valid(Item) {
		Root["part"] := [Item]
		return _MR_TemplateInertPresentation("part", Map())
	}
	Label := Map("type", "label", "id", "l", "i18n", "k", "platforms", ["ahk", "hs", "linux"], "unavailable", "hide")
	AssertTrue(Valid(Label))
	for Case_ in [["id", ""], ["i18n", ""], ["i18n", 5], ["unavailable", "grey"], ["reason_key", "r"], ["type", "list"],
			["platforms", []], ["platforms", "ahk"], ["platforms", ["ahk", "ahk"]], ["platforms", ["bsd"]]] {
		Bad := Label.Clone(), Bad[Case_[1]] := Case_[2]
		AssertFalse(Valid(Bad), "a label refused for its " . Case_[1])
	}
	Bad := Label.Clone(), Bad.Delete("id")
	AssertFalse(Valid(Bad), "a label is named")
	Head := Map("type", "section_header", "i18n", "k")
	AssertTrue(Valid(Head), "a header may stay unnamed")
	Head["unavailable"] := "grey"
	AssertFalse(Valid(Head), "a greyed header says why")
	Head["reason_key"] := "r"
	AssertTrue(Valid(Head))
	Head["reason_key"] := ""
	AssertFalse(Valid(Head))
	Head["reason_key"] := "r", Head["unavailable"] := "hide"
	AssertFalse(Valid(Head), "a hidden header has no reason")
	Head["unavailable"] := "other"
	AssertFalse(Valid(Head))
	AssertTrue(Valid(Map("type", "---", "unavailable", "hide")))
	AssertFalse(Valid(Map("type", "---", "unavailable", "grey")))
	AssertFalse(Valid(Map("type", "---", "id", "x")))
	AssertFalse(Valid("text"))
	Root["inner"] := [Label], Include := Map("type", "include", "section", "inner", "row_id", "l")
	AssertTrue(Valid(Include))
	Include["row_id"] := "z"
	AssertFalse(Valid(Include))
	Include["row_id"] := ""
	AssertFalse(Valid(Include))
	AssertFalse(Valid(Map("type", "include", "section", "part")), "a section including itself")
	AssertFalse(Valid(Map("type", "include", "section", "")))
	Root[""] := [Label]
	AssertFalse(Valid(Map("type", "include", "section", "")), "an include naming no section reads none")
	Root["part"] := [Label, Label]
	AssertTrue(_MR_TemplateInertPresentation("part", Map()))
	AssertFalse(_MR_TemplateInertPresentation("part", Map(), "l"), "a named row is unique")
	Root["part"] := [Label, , Label]
	AssertFalse(_MR_TemplateInertPresentation("part", Map()), "a hole is no row")
}
Test("manifest templates: a decoration holds inert rows alone",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Presentation))

_MMTP_Status(Root) {
	Owner := Map("type", "list", "id", "o", "status_rows",
		Map("empty", [Map("type", "label", "i18n", "k.a"), Map("type", "---"), Map("type", "section_header", "i18n", "k.head")]))
	Root["m"] := [Owner]
	Read(Status) => _MMTP_Text(MenuRenderer_StatusRows("m", "o", Status))
	AssertEqual("Aye/g|-|— Section —/g|", Read("empty"))
	AssertEqual("refused", Read("other"))
	AssertFalse(MenuRenderer_StatusRows("m", "z", "empty"))
	for Row in [Map("type", "command", "i18n", "k.a"), Map("type", "label"), Map("type", "label", "i18n", ""),
			Map("type", "label", "i18n", "k.a", "id", "x"), Map("type", "---", "i18n", "k.a"), "text"] {
		Owner["status_rows"]["empty"] := [Row]
		AssertEqual("refused", Read("empty"), "a status holds captions and lines alone")
	}
	Owner["status_rows"]["empty"] := []
	AssertEqual("refused", Read("empty"))
}
Test("manifest templates: a provider status is a list of plain captions",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Status))





; ================================
; ================================
; ======= 3/ Supplied Rows =======
; ================================
; ================================

_MMTP_Supplied() {
	Rows := [Map("label", "a"), Map("separator", 1), Map("label", "b", "separator", 0)]
	Taken := _MR_TemplateNativeChildren("x", () => Rows)
	AssertEqual(3, Taken.Length)
	AssertTrue(Taken[3] == Rows[3], "the provider's own row data")
	AssertFalse(Taken == Rows, "the list itself is a copy")
	for Bad in [Map("title", "a", "label", "a"), Map("fn", 1, "label", "a"), Map("menu", 1, "label", "a"),
			Map("label", ""), Map("label", 5), Map("separator", 0), Map("separator", 2, "label", "a"),
			Map("separator", "1"), "text"]
		AssertFalse(_MR_TemplateNativeChildren("x", ((Row) => () => [Row])(Bad)), "a row in another shape")
	AssertFalse(_MR_TemplateNativeChildren("x", () => [Map("label", "a"), , Map("label", "b")]))
	AssertFalse(_MR_TemplateNativeChildren("", () => Rows))
	AssertFalse(_MR_TemplateNativeChildren(5, () => Rows))
	AssertFalse(_MR_TemplateNativeChildren("x", Rows))
	AssertFalse(_MR_TemplateNativeChildren("x", _MMRD_Throw))
	AssertEqual(0, _MR_TemplateNativeChildren("x", () => []).Length, "an empty list is a list")
}
Test("manifest templates: supplied rows speak the provider dialect", _MMTP_Supplied)

_MMTP_Admitted(Rows) {
	return _MR_AppendTemplateRowsAdmitted(Rows, 1, Map()) ? 1 : 0
}

_MMTP_Tree() {
	Run := (*) => 0, Child := Menu()
	for Row in [Map("label", "a"), Map("separator", 1), Map("label", "a", "separator", 0),
			Map("label", "a", "action", Run, "replay_id", "r", "checked", 1, "checked_fn", Run, "disabled", 0, "icon", ""),
			Map("label", "a", "items", [Map("label", "b")], "replay_group", "g"),
			Map("label", "a", "submenu", Child, "replay_group", "g"), Map("label", "a", "disabled_reason_key", "")]
		AssertEqual(1, _MMTP_Admitted([Row]), "admitted")
	for Case_ in [["no caption", Map("action", Run)], ["empty caption", Map("label", "")], ["numeric caption", Map("label", 5)],
			["unknown field", Map("label", "a", "title", "b")], ["numeric field", Map("label", "a", 1, "b")],
			["a line with a caption", Map("separator", 1, "label", "a")], ["text state", Map("label", "a", "checked", "1")],
			["third state", Map("label", "a", "disabled", 2)], ["third line state", Map("label", "a", "separator", -1)],
			["identity without command", Map("label", "a", "replay_id", "r")],
			["empty identity", Map("label", "a", "action", Run, "replay_id", "")],
			["route without child", Map("label", "a", "replay_group", "g")],
			["predicate without state", Map("label", "a", "action", Run, "checked_fn", Run)],
			["predicate without command", Map("label", "a", "checked", 1, "checked_fn", Run)],
			["predicate as text", Map("label", "a", "action", Run, "checked", 1, "checked_fn", "f")],
			["numeric icon", Map("label", "a", "icon", 5)], ["numeric reason", Map("label", "a", "disabled_reason_key", 5)],
			["command and child", Map("label", "a", "action", Run, "items", [])],
			["two children", Map("label", "a", "submenu", Child, "items", [])],
			["child as text", Map("label", "a", "submenu", "m")], ["command as text", Map("label", "a", "action", "f")],
			["bad nested row", Map("label", "a", "items", [Map("label", "")])], ["text", "a"]]
		AssertEqual(0, _MMTP_Admitted([Map("label", "ok"), Case_[2]]), "refused: " . Case_[1])
	AssertEqual(0, _MMTP_Admitted("rows"))
	AssertEqual(0, _MMTP_Admitted([Map("label", "a"), , Map("label", "b")]), "a hole")
	Owned := [Map("label", "a")], Owned.Extra := 1
	AssertEqual(0, _MMTP_Admitted(Owned), "a list with its own properties")
	Row := Map("label", "a"), Row.Extra := 1
	AssertEqual(0, _MMTP_Admitted([Row]))
	Shared := [Map("label", "b")]
	AssertEqual(1, _MMTP_Admitted([Map("label", "a", "items", Shared), Map("label", "c", "items", Shared)]),
		"one list under two parents is no cycle")
	Cycle := [Map("label", "a")], Cycle[1]["items"] := Cycle
	AssertEqual(0, _MMTP_Admitted(Cycle), "a tree cannot contain itself")
	Cycle[1].Delete("items")
}
Test("manifest templates: a whole row tree is admitted or refused", _MMTP_Tree)

_MMTP_Depth() {
	global MR_MAX_LIST_DEPTH
	Nest(Levels) {
		Rows := [Map("label", "leaf")]
		loop Levels - 1
			Rows := [Map("label", "parent", "items", Rows)]
		return Rows
	}
	AssertEqual(1, _MMTP_Admitted(Nest(MR_MAX_LIST_DEPTH)))
	AssertEqual(0, _MMTP_Admitted(Nest(MR_MAX_LIST_DEPTH + 1)))
	Drawn(Levels) {
		Target := Menu()
		_MR_RenderRows(Target, Nest(Levels), "x", 1, 0)
		Depth := 0, Handle := Target.Handle
		while Handle && TrayMenuHandleItemCount(Handle) > 0
			Depth += 1, Handle := TrayMenuSubmenuHandle(Handle, 0)
		return Depth
	}
	AssertEqual(MR_MAX_LIST_DEPTH, Drawn(MR_MAX_LIST_DEPTH))
	AssertEqual(MR_MAX_LIST_DEPTH, Drawn(MR_MAX_LIST_DEPTH + 1), "deeper rows are cut off, not the menu")
}
Test("manifest templates: rows nest up to the shared limit", _MMTP_Depth)

_MMTP_Append(Root) {
	Root["m"] := [Map("type", "---"), Map("type", "command", "id", "c", "i18n", "k.title"), Map("type", "list", "id", "rows")]
	Target := Menu(), Commands := Map("c", (*) => 0)
	try {
		AssertEqual(2, MenuRenderer_AppendTemplate(Target, "m", Commands, Map(), Map("rows", () => [Map("label", "R&D")]), &Admitted))
		AssertTrue(Admitted)
		AssertEqual("-|Title|R&&D/g|", _MMFX_Native(Target), "the leading line is kept for a filled target")
		Admitted := true
		AssertEqual(0, MenuRenderer_AppendTemplate(Target, "m", Commands, Map(),
			Map("rows", () => [Map("label", "a", "action", "f")]), &Admitted))
		AssertFalse(Admitted)
		AssertEqual(0, MenuRenderer_AppendTemplate(Target, "", Commands, Map(), Map(), &Admitted))
		AssertEqual(0, MenuRenderer_AppendTemplate("menu", "m", Commands, Map(), Map(), &Admitted))
		AssertEqual(3, TrayMenuItemCount(Target), "a refused template draws no row")
		Root["m"] := [Map("type", "list", "id", "rows")]
		AssertEqual(0, MenuRenderer_AppendTemplate(Target, "m", Commands, Map(), Map("rows", () => []), &Admitted))
		AssertTrue(Admitted, "an admitted empty template is not a refusal")
	} finally MenuDispatcher_PruneMenu(Target)
}
Test("manifest templates: a template joins a menu whole or not at all",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Append))

_MMTP_Child(Root) {
	Root["m"] := [Map("type", "check", "id", "c", "i18n", "k.title", "checked_when", ["on"]),
		Map("type", "check", "id", "d", "i18n", "k.a", "checked_when", ["off"]),
		Map("type", "check", "id", "e", "i18n", "k.a", "checked_when", ["off"], "platforms", ["hs"])]
	Commands := Map("c", (*) => 0, "d", (*) => 0), Getters := Map("on", () => 1, "off", () => 0)
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger), Parent := Menu(), Commits := {N: 0}
	Commit := () => Commits.N += 1
	try {
		AssertEqual(0, MenuRenderer_FillTemplateChild(Child, "", Commands, Getters, Map(), &Admitted))
		AssertEqual(0, MenuRenderer_FillTemplateChild(Child, "absent", Commands, Getters, Map(), &Admitted))
		AssertFalse(Admitted)
		AssertFalse(_MR_TemplateChildMenu(Child), "a reserved child is not handed out")
		AssertEqual(2, MenuRenderer_FillTemplateChild(Child, "m", Commands, Getters, Map(), &Admitted),
			"a refused fill leaves the reservation usable")
		AssertTrue(_MR_TemplateChildMenu(Child) == Ledger[1])
		Old := Map("label", "Parent", "submenu", Ledger[1]), New := Map("label", "R&D", "submenu", Ledger[1])
		AssertFalse(MenuRenderer_RepaintTemplateChild(Child, Parent, Old, New, "Aye", Commit), "not attached yet")
		Parent.Add("First", (*) => 0), Parent.Add("Parent", Ledger[1])
		for Bad in [Map("label", "", "submenu", Ledger[1]), Map("label", "x", "submenu", Menu()), "row"] {
			AssertFalse(MenuRenderer_RepaintTemplateChild(Child, Parent, Bad, New, "Aye", Commit))
			AssertFalse(MenuRenderer_RepaintTemplateChild(Child, Parent, Old, Bad, "Aye", Commit))
		}
		AssertFalse(MenuRenderer_RepaintTemplateChild(Child, Parent, Old, New, 5, Commit))
		AssertFalse(MenuRenderer_RepaintTemplateChild(Child, Parent, Old, New, "Aye", "commit"))
		AssertEqual(0, Commits.N)
		AssertTrue(MenuRenderer_RepaintTemplateChild(Child, Parent, Old, New, "Aye", Commit))
		AssertEqual("First|R&&D/s|", _MMFX_Native(Parent))
		AssertEqual("Title|Aye/c|", _MMFX_Native(Ledger[1]))
		Parent.Add("Twin", Ledger[1])
		AssertFalse(MenuRenderer_RepaintTemplateChild(Child, Parent, Old, New, "Title", Commit), "attached twice")
		AssertEqual(1, Commits.N)
		Ledger[1].Add("foreign", (*) => 0)
		AssertFalse(_MR_TemplateChildMenu(Child), "a child holding a row the renderer did not draw")
		AssertThrows(() => MenuRenderer_TemplateChild("ledger"))
	} finally {
		Parent.Delete()
		MenuDispatcher_PruneMenu(Ledger[1])
	}
}
Test("manifest templates: a template child is repainted only while it is the renderer's",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_Child))

_MMTP_TwinRows(Root) {
	Root["m"] := [Map("type", "list", "id", "rows")]
	Twin() => Map("label", "Aye", "checked", 0, "action", (*) => 0)
	Ledger := [], Child := MenuRenderer_TemplateChild(Ledger)
	try {
		AssertEqual(0, MenuRenderer_FillTemplateChild(Child, "m", Map(), Map(),
			Map("rows", () => [Twin(), Twin()]), &Admitted))
		AssertFalse(_MR_TemplateChildMenu(Child), "a child that lost a row is never handed out")
	} finally MenuDispatcher_PruneMenu(Ledger[1])
}
Test("manifest templates: a child is refused when two rows share one caption",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMTP_TwinRows))

; A value a hair off a whole number rounds to six decimals and keeps no bare dot.
_MMTP_FreeNumber() {
	for Case_ in [[5.0, "5"], [2.5, "2.5"], [3.0000001, "3"], [0.125, "0.125"]]
		AssertEqual(Case_[2], _MR_FormatFreeNumber(Case_[1]))
}
Test("manifest templates: a free number is captioned without trailing zeros or dot", _MMTP_FreeNumber)

class _MMTP_RowList extends Array {
}

class _MMTP_RowRecord extends Map {
}

; A container that can answer for itself could show one row and hand out another.
_MMTP_PlainContainersOnly() {
	Row := Map("label", "a")
	AssertTrue(_MR_AppendTemplateRowsAdmitted([Row], 1, Map()))
	AssertFalse(_MR_AppendTemplateRowsAdmitted(_MMTP_RowList(Row), 1, Map()), "rows in a derived array")
	AssertFalse(_MR_AppendTemplateRowsAdmitted([_MMTP_RowRecord("label", "a")], 1, Map()), "a derived row")
}
Test("manifest templates: only plain arrays and maps are admitted as rows", _MMTP_PlainContainersOnly)
