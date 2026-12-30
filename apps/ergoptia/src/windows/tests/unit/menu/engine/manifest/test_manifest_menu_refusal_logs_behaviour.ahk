; tests/unit/menu/engine/manifest/test_manifest_menu_refusal_logs_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Refusal and Row Drawing Behavior Tests
; DESCRIPTION:
; What the renderer answers and logs when a state reader, a provider or a
; caller's rows are unusable, and the last details of a drawn provider row. The
; menu fixture is the row data file's, the logger capture the diagnostics file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Resolvers =======
; ============================
; ============================

_MMRL_Resolvers(Root) {
	Root["m"] := [Map("type", "check", "id", "c", "i18n", "k.a", "disabled_when", ["ready"], "checked_when", ["on"]),
		Map("type", "check", "id", "two", "i18n", "k.a", "checked_when", ["on"]),
		Map("type", "check", "id", "two", "i18n", "k.a", "checked_when", ["on"])]
	On := Map("on", () => 1, "ready", () => 1)
	Answer := ""
	Text := _MMDG_Lines(() => Answer := MenuRenderer_ResolveDisabledWhen("m", "z", On))
	AssertEqual(1, Answer, "an unknown row reads as disabled")
	AssertContains(Text, "No manifest item 'm.z' — treating as disabled.")
	Text := _MMDG_Lines(() => Answer := MenuRenderer_ResolveCheckedWhen("m", "two", On))
	AssertEqual(0, Answer, "an ambiguous row reads as unchecked")
	AssertContains(Text, "No manifest item 'm.two' — treating as unchecked.")
	Text := _MMDG_Lines(() => Answer := MenuRenderer_ResolveDisabledWhen("m", "c", Map()))
	AssertEqual(1, Answer)
	AssertContains(Text, "No getter for disabled_when key 'ready' on item 'm.c'")
	Text := _MMDG_Lines(() => Answer := MenuRenderer_ResolveCheckedWhen("m", "c", "getters"))
	AssertEqual(0, Answer)
	AssertContains(Text, "No getter for checked_when key 'on' on item 'm.c'")
}
Test("manifest refusals: an unreadable state is answered safely and logged",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_Resolvers))

_MMRL_Lists(Root) {
	Target := Menu(), Answer := ""
	Text := _MMDG_Lines(() => Answer := MenuRenderer_AppendRows(Target, "m", "x", "rows"))
	AssertEqual(0, Answer)
	AssertContains(Text, "List 'm.x' got no row array to append")
	Text := _MMDG_Lines(() => Answer := MenuRenderer_FillFromList(Target, "m", "x", _MMRD_Throw))
	AssertEqual(0, Answer)
	AssertContains(Text, "List 'm.x' provider threw (the reader failed)")
	Text := _MMDG_Lines(() => _MR_RenderRows(Target, ["text", Map("label", "")], "x", 1))
	AssertContains(Text, "List 'x' produced a non-row entry")
	AssertContains(Text, "List 'x' produced a row with no label")
	AssertEqual(0, TrayMenuItemCount(Target))
}
Test("manifest refusals: an unusable list adds nothing and says why",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_Lists))

_MMRL_Dialect(Root) {
	Text := _MMDG_Lines(() => _MR_RenderRows(Menu(), [Map("label", "Named", "menu", [], "items", []),
		Map("label", "Built", "menu", [], "submenu", Menu()), Map("label", "Acted", "fn", 1, "action", (*) => 0),
		Map("title", "Other", "label", "Kept")], "the_list", 1))
	AssertFalse(InStr(Text, "hangs its subtree on 'menu'"), "a row with its own subtree is not reported")
	AssertFalse(InStr(Text, "carries 'fn'"), "a row with its own action is not reported")
	AssertFalse(InStr(Text, "uses 'title'"), "a labeled row is not reported")
}
Test("manifest refusals: a foreign field beside the right one is not reported",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_Dialect))

_MMRL_Between() {
	Saved := MenuRenderer_BetweenRows()
	try {
		for Bad in ["serve", 1, Map()]
			AssertThrows(((V) => () => MenuRenderer_BetweenRows(V))(Bad), "neither callable nor 0")
		AssertEqual(0, MenuRenderer_BetweenRows(0))
		Serve := (*) => 0
		AssertTrue(MenuRenderer_BetweenRows(Serve) == Serve)
		AssertTrue(MenuRenderer_BetweenRows() == Serve, "reading leaves it installed")
	} finally MenuRenderer_BetweenRows(Saved)
}
Test("manifest refusals: only a callable or 0 is served between rows", _MMRL_Between)





; ================================
; ================================
; ======= 2/ Drawn Details =======
; ================================
; ================================

_MMRL_Details(Root) {
	Target := Menu(), Sub := Menu()
	Bad := "no-such-icon.ico"
	try {
		Text := _MMDG_Lines(() => _MR_RenderRows(Target, [Map("label", "bad icon", "action", (*) => 0, "icon", Bad),
			Map("label", "no icon", "action", (*) => 0, "icon", ""),
			Map("label", "tree", "items", [Map("separator", 1), Map("label", "a"), Map("separator", 1)],
				"replay_group", "route", "checked", 1, "disabled", 1),
			Map("label", "built", "submenu", Sub, "checked", 0)], "x", 1))
		AssertContains(Text, "The icon of menu row 'bad icon' could not be drawn")
		AssertFalse(InStr(Text, "row 'no icon'"), "an empty icon is no icon")
		AssertEqual("bad icon|no icon|tree/g/c/s|built/s|", _MMFX_Native(Target))
		Tree := MenuFromHandle(TrayMenuSubmenuHandle(Target.Handle, 2))
		AssertEqual(1, TrayMenuItemCount(Tree), "the lines around a nested list are dropped")
		AssertEqual("route", Tree.%MENU_RELOAD_REPLAY_MENU_PROPERTY%)
	} finally MenuDispatcher_PruneMenu(Target)
}
Test("manifest refusals: icons, ticks and nested routes of provider rows",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_Details))

_MMRL_LocaleTwins() {
	Target := Menu()
	Plain := "Ergopti", Plus := "Ergopti" . Chr(0x2795)
	try {
		AssertEqual(2, _MR_RenderRows(Target, [Map("label", Plain, "action", (*) => 0),
			Map("label", Plus, "action", (*) => 0)], "x", 1))
		AssertEqual(2, TrayMenuItemCount(Target), "two captions the locale merges stay two rows")
		AssertEqual(Plain, TrayMenuItemCaption(Target, 0))
	} finally MenuDispatcher_PruneMenu(Target)
}
Test("manifest refusals: two provider captions never share one native row", _MMRL_LocaleTwins)

_MMRL_TwinCommands(Root) {
	Root["m"] := [Map("type", "command", "id", "a", "i18n", "k.amp"),
		Map("type", "command", "id", "b", "i18n", "k.amp")]
	Ran := []
	Built := MenuRenderer_Build("m", "Cat", Map(), , , Map("a", (*) => Ran.Push("a"), "b", (*) => Ran.Push("b")))
	try {
		AssertEqual(2, TrayMenuItemCount(Built), "two declared rows with one caption are two native rows")
		AssertEqual("R&&D", TrayMenuItemCaption(Built, 0))
		AssertEqual("R&&D" . Chr(0x200B), TrayMenuItemCaption(Built, 1))
	} finally MenuDispatcher_PruneMenu(Built)
}
Test("manifest refusals: twin declared captions holding an ampersand stay two rows",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_TwinCommands))

_MMRL_Staged(Root) {
	global _TrayMenuStage
	Saved := IsSet(_TrayMenuStage) ? _TrayMenuStage : false
	Good := Map("disabled", true, "i18n", "k.title", "reason_key", "k.why")
	try {
		_TrayMenuStage := []
		MenuRenderer_StageDisabledTopLevel(Good)
		AssertEqual(2, _TrayMenuStage.Length)
		AssertEqual("Title — Paused", _TrayMenuStage[1]["label"])
		AssertEqual("disable", _TrayMenuStage[2]["kind"])
		AssertEqual("Title — Paused", _TrayMenuStage[2]["label"])
		AssertFalse(_TrayMenuStage[1]["target"].Call(), "the staged row does nothing")
		for Field in ["disabled", "i18n", "reason_key"] {
			Bad := Good.Clone(), Bad.Delete(Field)
			AssertThrows(((E) => () => MenuRenderer_StageDisabledTopLevel(E))(Bad), "refused without " . Field)
		}
		for Field in ["i18n", "reason_key"] {
			Bad := Good.Clone(), Bad[Field] := 5
			AssertThrows(((E) => () => MenuRenderer_StageDisabledTopLevel(E))(Bad), "a number is no " . Field)
		}
		AssertEqual(2, _TrayMenuStage.Length, "a refused entry stages nothing")
	} finally _TrayMenuStage := Saved
}
Test("manifest refusals: a permanently disabled root row is staged grayed with its reason",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_Staged))

_MMRL_UnsuppliedMaps(Root) {
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title"),
		Map("type", "group", "id", "unbuilt", "i18n", "k.amp"),
		Map("type", "list", "id", "slot"),
		Map("type", "command", "id", "d", "i18n", "k.a")]
	Built := MenuRenderer_Build("m", "Cat", Map(), , , Map("c", (*) => 0, "d", (*) => 0))
	try AssertEqual("Title|Aye|", _MMFX_Native(Built), "a group and a list without owners draw nothing")
	finally MenuDispatcher_PruneMenu(Built)
}
Test("manifest refusals: a build given no group builder and no provider keeps its other rows",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_UnsuppliedMaps))

_MMRL_GreyingShape(Root) {
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title")]
	Message := ""
	try MenuRenderer_Build("m", "Cat", Map(), , , Map("c", (*) => 0), , , "grey")
	catch Error as Failure
		Message := Failure.Message
	AssertTrue(InStr(Message, "Map") > 0, "a graying fact of another shape is refused by name: " . Message)
}
Test("manifest refusals: group graying that is no map is refused",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRL_GreyingShape))

_MMRL_CapabilityLogs(Root) {
	Root["capabilities"] := Map("bare", Map(), "text", "x", "eng", Map("reason_key", "k.missing"))
	Root["m"] := [Map("type", "toggle", "id", "sw", "i18n", "k.title", "checked_when", ["on"],
		"requires", ["undeclared", "bare", "text", "eng"])]
	MenuCapability_Register("eng", "t", _MMRD_Throw)
	Built := ""
	Text := _MMDG_Lines(() => Built := _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , ,
		Map("sw", (*) => 0), Map("on", () => 1))))
	AssertEqual("Title/c|", Built, "a probe without an answer leaves the rows live")
	for Name in ["undeclared", "bare", "text"]
		AssertContains(Text, "'m' requires the undeclared capability '" . Name . "'")
	AssertContains(Text, "The 'eng' capability probe gave no answer (the reader failed) — 'm' stays live.")
}
_MMRL_WithCapabilities() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	try _MMFX_With(Map(), _MMFX_Strings(), _MMRL_CapabilityLogs)
	finally Table["probes"] := Probes, Table["owners"] := Owners
}
Test("manifest refusals: an unanswerable capability is logged and gates nothing", _MMRL_WithCapabilities)
