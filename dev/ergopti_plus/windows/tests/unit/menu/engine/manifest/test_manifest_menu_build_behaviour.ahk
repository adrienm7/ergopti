; tests/unit/menu/engine/manifest/test_manifest_menu_build_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Build Behaviour Tests
; DESCRIPTION:
; What a menu build and the row drawing of the manifest renderer
; leave in a real native menu: the rows each entry type owns, the greying of a
; missing or switched-off category, declared parents, and provider rows.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Menu Build =======
; =============================
; =============================

_MMBD_Entries(Root) {
	Seen := []
	Group := Menu()
	Group.Add("inside", (*) => 0)
	Root["m"] := [Map("type", "---"), Map("type", "section_header", "i18n", "k.head"),
		Map("type", "action", "id", "act"), Map("type", "action", "id", "lost"), Map("type", "---"),
		Map("type", "command", "id", "c", "i18n", "k.title"), Map("type", "list", "id", "rows"),
		Map("type", "list", "id", "none"), Map("type", "mystery"), Map("type", "---"), Map("type", "---"),
		Map("type", "group", "id", "g", "i18n", "k.b"), Map("type", "group", "id", "absent", "i18n", "k.a"),
		Map("type", "command", "id", "c2", "i18n", "k.title"), Map("type", "---")]
	Act(Target, Category) {
		Seen.Push(Category)
		Target.Add("acted", (*) => 0)
	}
	Between := {N: 0}, SavedBetween := MenuRenderer_BetweenRows(() => Between.N += 1)
	try Built := MenuRenderer_Build("m", "Cat", Map("act", Act), Map("g", () => Group),
		Map("rows", () => [Map("label", "One")]), Map("c", (*) => 0, "c2", (*) => 0))
	finally MenuRenderer_BetweenRows(0)
	AssertEqual("— Section —/g|acted|-|Title|One/g|-|Bee/s|Title" . Chr(0x200B) . "|", _MMFX_Native(Built))
	AssertEqual("Cat", Seen[1])
	AssertEqual(1, Seen.Length)
	AssertEqual(Root["m"].Length + 3, Between.N, "the installed call runs before each entry and each drawn row")
	AssertEqual(0, TrayMenuItemCount(MenuRenderer_Build("absent", "Cat", Map())))
}
_MMBD_WithBetween() {
	Saved := MenuRenderer_BetweenRows()
	try _MMFX_With(Map(), _MMFX_Strings(), _MMBD_Entries)
	finally MenuRenderer_BetweenRows(Saved)
}
Test("manifest build: each entry type draws its own rows in order", _MMBD_WithBetween)

_MMBD_Target(Root) {
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title")]
	Target := Menu(), Commands := Map("c", (*) => 0)
	Built := MenuRenderer_Build("m", "Cat", Map(), , , Commands, , Target)
	AssertTrue(Built == Target, "a supplied target keeps its identity")
	AssertEqual("Title|", _MMFX_Native(Target))
	AssertThrows(() => MenuRenderer_Build("m", "Cat", Map(), , , Commands, , Target), "a filled target is refused")
	AssertThrows(() => MenuRenderer_Build("m", "Cat", Map(), , , Commands, , "menu"))
	AssertEqual("Title|", _MMFX_Native(Target))
	for Facts in ["text", Map("g", 2), Map("g", "1"), Map("", 1), Map(5, 1)]
		AssertThrows(((Commands, Target, Value) => MenuRenderer_Build("m", "Cat", Map(), , , Commands, , , Value)).Bind(Commands, Target, Facts), "greying is an explicit fact")
}
Test("manifest build: a supplied target must be empty and its greying explicit",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMBD_Target))

_MMBD_Platform(Root) {
	Hidden := Map("type", "command", "id", "h", "i18n", "k.a", "platforms", ["hs"])
	Grey := Map("type", "command", "id", "x", "i18n", "k.b", "platforms", ["hs"], "unavailable", "grey", "reason_key", "k.why")
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title"), Hidden, Map("type", "---"), Grey]
	Commands := Map("c", (*) => 0, "h", (*) => 0, "x", (*) => 0)
	AssertEqual("Title|-|Bee — Paused/g|", _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands)))
	Grey["label_prefix"] := "> "
	AssertEqual("Title|-|> Bee — Paused/g|", _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands)))
	Grey.Delete("label_prefix"), Grey.Delete("reason_key")
	AssertEqual("Title|", _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands)), "no reason, no stand-in")
}
Test("manifest build: a row of another platform is hidden or greyed with its reason",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMBD_Platform))

_MMBD_Off(Root) {
	Enable := Map("type", "toggle", "id", "sw", "i18n", "k.title", "checked_when", ["on"], "submenu_off_reason_key", "k.off")
	Root["m"] := [Enable, Map("type", "---"), Map("type", "command", "id", "a", "i18n", "k.a"),
		Map("type", "command", "id", "r", "i18n", "k.b", "readable_when_off", true),
		Map("type", "command", "id", "i", "i18n", "k.current", "independent_of_category", true),
		Map("type", "command", "id", "u", "i18n", "k.unit", "disabled_when", ["ready"]),
		Map("type", "command", "id", "w", "i18n", "k.free", "disabled_when", ["ready"], "disabled_reason_key", "k.why")]
	Commands := Map()
	for Id in ["sw", "a", "r", "i", "u", "w"]
		Commands[Id] := (*) => 0
	State := {On: true}
	Getters := Map("on", () => State.On, "ready", () => false)
	Built() => _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands, Getters))
	AssertEqual("Title/c|-|Aye|Bee|Now|ms/g|Other… — Paused/g|", Built())
	State.On := false
	AssertEqual("Title|-|Aye — Off/g|Bee|Now|ms — Off/g|Other… — Paused/g|", Built(),
		"a row greyed without a reason owes the category's, a reasoned one keeps its own")
	Getters.Delete("on")
	AssertEqual("Title|-|Aye|Bee|Now|ms/g|Other… — Paused/g|", Built(), "an unread switch is not off")
	Root["m"][1] := Map("type", "choice", "id", "sw", "i18n", "k.title", "path", "mode", "choices",
		[Map("value", "off", "i18n", "k.a")], "submenu_off_value", "off", "submenu_off_reason_key", "k.off")
	Mode := {Value: "off"}, Getters["mode"] := () => Mode.Value
	AssertContains(Built(), "Title/s|-|Aye — Off/g|")
	Mode.Value := "on"
	AssertContains(Built(), "Title/s|-|Aye|")
	Getters.Delete("mode")
	AssertContains(Built(), "Title/s|-|Aye|")
}
Test("manifest build: a switched-off category greys all but its live rows",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMBD_Off))

_MMBD_Capability(Root) {
	Root["capabilities"] := Map("eng", Map("reason_key", "k.missing"), "mac", Map("reason_key", "k.missing", "platforms", ["hs"]),
		"bare", Map())
	Enable := Map("type", "toggle", "id", "sw", "i18n", "k.title", "checked_when", ["on"], "requires", ["undeclared", "bare", "mac", "eng"])
	Root["m"] := [Enable, Map("type", "---"), Map("type", "command", "id", "f", "i18n", "k.a", "fixes", ["other", "eng"]),
		Map("type", "command", "id", "n", "i18n", "k.b", "fixes", ["other"]),
		Map("type", "command", "id", "u", "i18n", "k.unit", "disabled_when", ["ready"])]
	Commands := Map("sw", (*) => 0, "f", (*) => 0, "n", (*) => 0, "u", (*) => 0)
	Getters := Map("on", () => 1, "ready", () => 0)
	Built() => _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands, Getters))
	Live := "Title/c|-|Aye|Bee|ms/g|"
	MenuCapability_Register("mac", "t", () => 0)
	AssertEqual(Live, Built(), "an unprobed capability gates nothing")
	Answer := {Value: 0}
	MenuCapability_Register("eng", "t", () => Answer.Value)
	Gated := "Title — Missing/g|-|Aye|Bee — Missing/g|ms — Missing/g|"
	AssertEqual(Gated, Built(), "every row but the fix, the switch unticked")
	for Unanswered in [1, "", 2, "no"] {
		Answer.Value := Unanswered
		AssertEqual(Live, Built())
	}
	Answer.Value := 0, Enable["platforms"] := ["hs"]
	AssertEqual("Aye|Bee|ms/g|", Built(), "another platform's switch requires nothing here")
	Enable["platforms"] := ["ahk"], Enable["submenu_off_reason_key"] := "k.off", Getters["on"] := () => 0
	AssertEqual(Gated, Built(), "the missing capability replaces the category reason")
}
_MMBD_WithCapabilities() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	try _MMFX_With(Map(), _MMFX_Strings(), _MMBD_Capability)
	finally Table["probes"] := Probes, Table["owners"] := Owners
}
Test("manifest build: a missing capability greys all but the row that fixes it", _MMBD_WithCapabilities)

_MMBD_CapabilityRegistry() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	try {
		for Name in ["", "Abc", "1a", "a-b", 5]
			AssertThrows(((N) => () => MenuCapability_Register(N, "o", () => 1))(Name), "a snake_case name")
		AssertThrows(() => MenuCapability_Register("abc", "", () => 1))
		AssertThrows(() => MenuCapability_Register("abc", 5, () => 1))
		AssertThrows(() => MenuCapability_Register("abc", "o", "probe"))
		AssertEqual(0, Table["probes"].Count, "a refused registration records nothing")
		MenuCapability_Register("a_1", "o", () => 1)
		AssertEqual(1, MenuCapability_Read("a_1", &Err))
		AssertEqual("", Err)
		AssertEqual("", MenuCapability_Read("other", &Err))
		AssertEqual("", Err, "an unregistered capability is no failure")
		MenuCapability_Register("a_1", "o", _MMRD_Throw)
		AssertEqual("", MenuCapability_Read("a_1", &Err))
		AssertEqual("the reader failed", Err)
		MenuCapability_Register("a_1", "o", () => "")
		AssertEqual("", MenuCapability_Read("a_1", &Err))
		AssertEqual("", Err, "a probe may not know yet")
		MenuCapability_Register("a_1", "o", () => 2)
		AssertEqual("", MenuCapability_Read("a_1", &Err))
		AssertContains(Err, "Integer")
	} finally Table["probes"] := Probes, Table["owners"] := Owners
}
Test("manifest build: a capability probe answers yes, no or nothing", _MMBD_CapabilityRegistry)





; ===================================
; ===================================
; ======= 2/ Declared Parents =======
; ===================================
; ===================================

_MMBD_Groups(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.amp"), Root["m"] := [Item]
	Child := Menu(), Child.Add("inside", (*) => 0), Built := {N: 0}
	Builders := Map("g", () => (Built.N += 1, Child)), Getters := Map("on", () => 1)
	Draw(Disabled := unset) {
		Target := Menu()
		Drawn := _MR_RenderGroup(Target, Item, "Cat", Builders, "m", Getters, Disabled?)
		return (Drawn ? "drawn " : "refused ") . _MMFX_Native(Target)
	}
	AssertEqual("drawn R&D/s|", Draw())
	Item["checked_when"] := ["on"]
	AssertEqual("drawn R&D/c/s|", Draw())
	AssertEqual("drawn R&D/g/c/s|", Draw(1))
	AssertEqual("drawn R&D/c/s|", Draw(0))
	Getters["on"] := () => 0
	AssertEqual("drawn R&D/s|", Draw())
	Item.Delete("checked_when")
	Item["i18n"] := "k.pair", Item["caption_getters"] := ["n", "n"], Getters["n"] := () => "R&D"
	AssertEqual("drawn R&&D of R&&D/s|", Draw(), "a native value is literal text")
	Getters["n"] := () => 5
	Built.N := 0
	AssertEqual("refused ", Draw())
	AssertEqual(0, Built.N, "a refused caption never builds its child")
	Item.Delete("caption_getters"), Item["i18n"] := "k.b"
	Builders["g"] := () => false
	AssertEqual("refused ", Draw(), "a builder without a menu")
	Builders.Delete("g")
	AssertEqual("refused ", Draw(), "a group with no builder")
	Item["i18n"] := ""
	AssertEqual("refused ", Draw())
	Item["i18n"] := "k.b", Item["disabled_reason_key"] := "k.why", Item["disabled_when"] := ["ready"]
	Builders["g"] := () => Child, Getters["ready"] := () => 0
	AssertEqual("drawn Bee — Paused/g/s|", Draw())
	Getters["ready"] := () => 1
	AssertEqual("drawn Bee/s|", Draw())
	Builders["g"] := () => "menu"
	AssertEqual("refused ", Draw())
}
Test("manifest build: a declared parent draws its built child",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMBD_Groups))

_MMBD_AppendGroup(Root) {
	Good := Map("type", "group", "id", "g", "i18n", "k.b"), Root["m"] := [Good]
	Child := Menu(), Child.Add("inside", (*) => 0)
	Target := Menu(), Builders := Map("g", () => Child)
	AssertTrue(MenuRenderer_AppendGroup(Target, "m", "g", Builders))
	AssertEqual("Bee/s|", _MMFX_Native(Target))
	AssertTrue(MenuRenderer_AppendGroup(Target, "m", "g", Builders, 1))
	AssertEqual("Bee/g/s|", _MMFX_Native(Target), "the same parent is updated in place")
	Target := Menu()
	for Case_ in [["menu", "g", Builders, 0], [Target, "g", "b", 0], [Target, "g", Builders, 2], [Target, "g", Builders, "1"],
			[Target, "z", Builders, 0], [Target, "g", Map(), 0], [Target, "g", Map("g", Child), 0]]
		AssertFalse(MenuRenderer_AppendGroup(Case_[1], "m", Case_[2], Case_[3], Case_[4]))
	for Field, Value in Map("type", "list", "i18n", "", "platforms", ["hs"]) {
		Bad := Good.Clone(), Bad[Field] := Value, Root["m"] := [Bad]
		AssertFalse(MenuRenderer_AppendGroup(Target, "m", "g", Builders), "refused for its " . Field)
	}
	Root["m"] := [Good, Good.Clone()]
	AssertFalse(MenuRenderer_AppendGroup(Target, "m", "g", Builders))
	Hidden := Good.Clone(), Hidden["platforms"] := ["hs"], Root["m"] := [Hidden, Good]
	AssertTrue(MenuRenderer_AppendGroup(Target, "m", "g", Builders), "another platform's twin does not count")
}
Test("manifest build: one declared parent joins a caller's menu",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMBD_AppendGroup))





; ================================
; ================================
; ======= 3/ Provider Rows =======
; ================================
; ================================

_MMBD_Rows(Root) {
	global _MenuDispatchCallbacks
	Run := (*) => 0, Sub := Menu(), Sub.Add("inside", (*) => 0)
	Rows := [Map("separator", 1), "text", Map("label", ""), Map("title", "lost"),
		Map("label", "R&D", "action", Run), Map("separator", 0, "label", "ticked", "action", Run, "checked", 1),
		Map("label", "plain"), Map("label", "off", "action", Run, "disabled", 1),
		Map("label", "why", "action", Run, "disabled", 1, "disabled_reason_key", "k.why"),
		Map("label", "ready", "action", Run, "disabled", 0, "disabled_reason_key", "k.why"),
		Map("label", "blank", "action", Run, "disabled", 1, "disabled_reason_key", ""),
		Map("label", "tree", "items", [Map("separator", 1), Map("label", "leaf")]),
		Map("label", "built", "submenu", Sub, "replay_group", "route")]
	Target := Menu()
	try {
		AssertEqual(9, _MR_RenderRows(Target, Rows, "x", 1, 0), "a line is no row")
		AssertEqual("-|R&&D|ticked/c|plain/g|off/g|why — Paused/g|ready|blank/g|tree/s|built/s|", _MMFX_Native(Target))
		AssertTrue(_MenuDispatchCallbacks[TrayMenuHandleItemId(Target.Handle, 1)] == Run)
		AssertFalse(_MenuDispatchCallbacks[TrayMenuHandleItemId(Target.Handle, 5)] == Run,
			"a row greyed with a reason has nothing to run")
		Tree := TrayMenuSubmenuHandle(Target.Handle, 8)
		AssertEqual(1, TrayMenuHandleItemCount(Tree), "a nested leading line is dropped")
		AssertEqual("leaf", TrayMenuHandleItemText(Tree, 0))
		AssertEqual(Sub.Handle, TrayMenuSubmenuHandle(Target.Handle, 9), "a built child keeps its identity")
		AssertEqual("route", Sub.%MENU_RELOAD_REPLAY_MENU_PROPERTY%)
		AssertEqual(0, _MR_RenderRows(Target, "rows", "x", 1, 0))
		AssertEqual(0, MenuRenderer_AppendRows(Target, "m", "x", "rows"))
		AssertEqual(1, MenuRenderer_AppendRows(Target, "m", "x", [Map("label", "last")]))
		AssertEqual(11, TrayMenuItemCount(Target), "appending keeps the rows already there")
	} finally MenuDispatcher_PruneMenu(Target)
}
Test("manifest build: provider rows become native items, the unusable ones dropped",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMBD_Rows))

_MMBD_Fill() {
	Target := Menu(), Target.Add("old", (*) => 0)
	AssertEqual(2, MenuRenderer_FillFromList(Target, "m", "x", () => [Map("label", "a"), Map("label", "b")]))
	AssertEqual("a/g|b/g|", _MMFX_Native(Target), "the previous rows are gone")
	AssertEqual(0, MenuRenderer_FillFromList(Target, "m", "x", _MMRD_Throw))
	AssertEqual(0, TrayMenuItemCount(Target), "a failing provider leaves an empty menu")
	Made := MenuRenderer_NewFromList("m", "x", () => [Map("label", "c")])
	AssertEqual("c/g|", _MMFX_Native(Made))
}
Test("manifest build: a list fills a menu again from its provider", _MMBD_Fill)

_MMBD_Leaf() {
	global _MenuPopulationBuilding
	Saved := _MenuPopulationBuilding, Population := MenuPopulation(), Target := Menu()
	Leaf := [Map("label", "a", "action", (*) => 0), Map("label", "b", "action", (*) => 0), Map("label", "c", "action", (*) => 0)]
	try {
		_MenuPopulationBuilding := Population
		AssertEqual(1, MenuRenderer_FillFromList(Target, "m", "x", () => Leaf), "a leaf is seeded with its first row")
		AssertTrue(Population.Pending.Has(Target.Handle), "the rest waits for the submenu's opening")
		AssertEqual(1, _MR_RenderRows(Parent := Menu(), [Map("label", "p", "items", Leaf)], "x", 1))
		AssertEqual(2, Population.Pending.Count, "a nested leaf waits too")
		Population.Complete(Target.Handle)
		AssertEqual("a|b|c|", _MMFX_Native(Target))
	} finally {
		_MenuPopulationBuilding := Saved
		Population.Stop()
		MenuDispatcher_PruneMenu(Target)
	}
}
Test("manifest build: a leaf list built with the tray keeps its rows for its opening", _MMBD_Leaf)

_MMBD_Stage() {
	Good := Map("disabled", true, "i18n", "k", "reason_key", "r")
	for Field, Value in Map("disabled", false, "i18n", "", "reason_key", "") {
		Bad := Good.Clone(), Bad[Field] := Value
		AssertThrows(((Entry) => () => MenuRenderer_StageDisabledTopLevel(Entry))(Bad), "refused for its " . Field)
	}
	AssertThrows(() => MenuRenderer_StageDisabledTopLevel("entry"))
}
Test("manifest build: a permanently disabled root row declares its label and reason", _MMBD_Stage)
