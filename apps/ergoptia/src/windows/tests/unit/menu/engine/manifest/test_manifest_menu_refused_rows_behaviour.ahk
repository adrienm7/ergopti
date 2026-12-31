; tests/unit/menu/engine/manifest/test_manifest_menu_refused_rows_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Refused Rows Tests
; DESCRIPTION:
; What the renderer answers and logs about a command or a parent it refuses to
; draw: no row is counted, and the refusal is not blamed on another list.
; ==============================================================================

#Requires AutoHotkey v2.0

_MMRR_Command(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.title"), Root["m"] := [Item]
	Target := Menu()
	AssertEqual("0", String(_MR_RenderCommand(Target, Item, "m", Map(), Map())), "a command without its owner is no row")
	AssertEqual(0, TrayMenuItemCount(Target))
	AssertEqual("1", String(_MR_RenderCommand(Target, Item, "m", Map("c", (*) => 0), Map())), "control: it is one with it")
	Numbered := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Root["m"] := [Numbered]
	Draw(Getters) => String(_MR_RenderCommand(Target, Numbered, "m", Map("c", (*) => 0), Getters))
	AssertEqual("0", Draw(Map("n", () => "7", "other", "text")), "nor is a numbered one whose readers are not all functions")
	AssertEqual(1, TrayMenuItemCount(Target))
	AssertEqual("1", Draw(Map("n", () => "7")), "control: its readers are")
	MenuDispatcher_PruneMenu(Target)
}
Test("manifest refused rows: a refused command counts for no row",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRR_Command))

_MMRR_Parent(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.value", "caption_getters", ["n"], "disabled_reason_key", "k.why",
		"disabled_when", ["ready"])
	Root["m"] := [Item]
	Child := Menu(), Child.Add("inside", (*) => 0)
	Target := Menu(), Answer := ""
	Draw(Value) => _MR_RenderGroup(Target, Item, "Cat", Map("g", () => Child), "m", Map("n", () => Value, "ready", () => 1))
	Text := _MMDG_Lines(() => Answer := Draw(5))
	AssertEqual("0", String(Answer), "a parent whose caption is refused is not drawn")
	AssertEqual(0, TrayMenuItemCount(Target))
	AssertFalse(InStr(Text, "produced a non-row entry"), "and no list is blamed for it: " . Text)
	AssertEqual("1", String(Draw("7")), "control: a text caption draws it")
	AssertEqual(1, TrayMenuItemCount(Target))
}
Test("manifest refused rows: a refused parent is not reported as the bad row of a list",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRR_Parent))

_MMRR_CountedTitle(Root) {
	Title := Map("type", "section_header", "i18n", "k.a"), Calls := {N: 0}
	Action := Map("type", "action", "id", "act")
	Root["m"] := [Title, Action, Map("type", "command", "id", "c", "i18n", "k.title")]
	Draw() => _MMFX_Native(MenuRenderer_Build("m", "Cat", Map("act", (*) => Calls.N += 1), , , Map("c", (*) => 0)))
	AssertEqual("— Aye —/g|Title|", Draw(), "control: the title is drawn")
	AssertEqual(1, Calls.N, "control: the action is asked for its rows")
	Title["caption_count_policy"] := Map(), Action["caption_count_policy"] := Map()
	AssertEqual("Title|", Draw(), "a title that declares a count it cannot show is left out")
	AssertEqual(1, Calls.N, "and so is an action, before its owner runs")
}
Test("manifest refused rows: a count policy on a row that shows no count refuses the row",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRR_CountedTitle))
