; tests/unit/menu/engine/manifest/test_manifest_menu_group_edges_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Group And Child Edge Tests
; DESCRIPTION:
; What a declared group, a reserved child, a parent replacement and an
; extension menu do on the inputs only one of their checks can tell apart, and
; which category, path and depth they hand to the builders they call.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Groups And Rows =======
; ==================================
; ==================================

_MMGE_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}

_MMGE_Handed(Root) {
	Seen := ""
	Record(Self, Target, Subject, Category) {
		Seen .= (Subject is Map ? "feature" : Subject) . " in " . Category . "|"
	}
	Root["accented_letters_group"] := [Map("type", "letter_picker", "id", "e"), Map("type", "letter_picker", "id", "")]
	_MWT_Override(MenuAddLetterPicker, Record, () => (_MR_BuildBuiltinGroup("accented_letters", "Cat"),
		_MR_RenderLetterPicker(Menu(), Map("id", "a"), "Cat")))
	AssertEqual("shortcuts.e in Shortcuts|shortcuts.a in Shortcuts|", Seen)
	Seen := ""
	_MWT_Override(ManifestFeaturesForSection, (*) => [Map()], () => _MWT_Override(MenuAddItemFromManifest, Record,
		() => _MR_RenderFeature(Menu(), Map("path", "p", "group_label", "Family"), "Cat")))
	AssertEqual("feature in Cat.Family|", Seen)
}
Test("group edges: a picker belongs to the shortcuts, a grouped feature to its family",
	() => _MMGE_With(_MMGE_Handed))

_MMGE_Reasons(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.a", "disabled_reason_key", "k.why",
		"disabled_reasons", ["text"]), Key := "kept"
	Answer := ""
	Text := _MMDG_Lines(() => Answer := _MR_DisabledReason(Item, "m", Map(), &Key))
	AssertEqual("0", String(Answer))
	AssertContains(Text, "No getter or reason for disabled reason '' on 'm.c'")
	Item["disabled_reasons"] := [Map("when", "newer", "reason_key", "k.newer")]
	Read(Newer) => String(_MR_DisabledReason(Item, "m", Map("newer", () => Newer), &Key)) . " " . Key
	AssertEqual("1 k.newer", Read(1))
	AssertEqual("1 k.why", Read(0))
	Item.Delete("disabled_reasons")
	AssertEqual("1 k.why", Read(1))
	AssertEqual("0", _MR_FormatFreeNumber(-0.0), "a zero shows no sign")
	AssertEqual("0.5", _MR_FormatFreeNumber(0.5))
}
Test("group edges: a disabled reason is a whole record, a free number is plain",
	() => _MMGE_With(_MMGE_Reasons))

_MMGE_Choices(Root) {
	Item := _MMRD_ChoiceItem(), Item["i18n"] := "k.slot", Root["m"] := [Item]
	Read(Getters) => MenuRenderer_ChoiceRow("m", "c", Map("c", (*) => 0), Getters)["label"]
	AssertEqual("Size {1}!", Read(Map("p", () => "a")), "a title keeps its slot unless the row shows its value")
	Item["show_current_choice"] := true
	AssertEqual("Size Aye!", Read(Map("p", () => "a")))
	AssertEqual("Size !", Read(Map()), "an unread value is shown as nothing")
	Group := Map("type", "group", "id", "g", "i18n", "k.a")
	AssertEqual("A menu replay identity requires nonempty canonical parts.",
		_MMPC_Message(() => _MR_RenderGroup(Menu(), Group, "Cat", Map("g", () => Menu()))), "a group names its menu")
}
Test("group edges: a choice shows its value only when declared", () => _MMGE_With(_MMGE_Choices))

_MMGE_Titles(Root) {
	Counted := _MMPC_Counted(_MMPC_Policy()), Counted["i18n"] := "k.amp"
	Child := Menu(), Child.Add("inside", (*) => 0)
	Root["m"] := [Counted]
	Built := MenuRenderer_Build("m", "Cat", Map(), Map("g", () => Child), , , Map("total", () => 2, "present", () => 1))
	AssertEqual("R&&D (2)/s|", _MMFX_Native(Built), "a counted title is literal text")
	AssertEqual(_MR_ReplayIdentity("m", "g", "container"), Child.%MENU_RELOAD_REPLAY_MENU_PROPERTY%, "its route is known")
	Twin := Map("type", "group", "id", "g", "i18n", "k.b"), Root["m"] := [Twin, Twin.Clone()]
	Text := _MMDG_Lines(() => MenuRenderer_Build("m", "Cat", Map(), Map("g", () => Menu())))
	AssertFalse(InStr(Text, "treating as unchecked"), "a group that declares no tick asks for none")
	Refused := Map("type", "group", "id", "g", "i18n", "k.value", "caption_getters", ["n"], "disabled_reason_key", "k.why")
	Root["m"] := [Refused]
	AssertEqual("0", String(_MR_RenderGroup(Menu(), Refused, "Cat", Map("g", () => Child), "m",
		Map("n", () => 5), 1)), "a refused caption draws no grayed parent either")
}
Test("group edges: a counted title keeps its ampersand and its route", () => _MMGE_With(_MMGE_Titles))

; What a category switch registers: its own command, or the AI switch's startup owner.
_MMGE_SwitchCommand(Root, Key, Id, Command) {
	Item := Map("type", "toggle", "id", Id, "command", Command, "i18n", "k.a"), Root[Key] := [Item], Kinds := ""
	Note(Self, Target, Label, Callback, *) {
		Kinds .= Type(Callback)
		return 1
	}
	_MWT_Override(RegisterMenuItem, Note,
		() => _MR_RenderToggle(Menu(), Item, Key, Map(Id, (*) => 0, Command, (*) => 0), Map()))
	return Kinds
}
_MMGE_Switches(Root) {
	Ai := MenuCommand.LLM_TOGGLE
	AssertEqual("MenuStartupRepeatableToggleCommand", _MMGE_SwitchCommand(Root, "llm_menu", Ai, Ai))
	AssertEqual("Func", _MMGE_SwitchCommand(Root, "llm_menu", Ai, "other"))
	AssertEqual("Func", _MMGE_SwitchCommand(Root, "llm_menu", "other", Ai))
	AssertEqual("Func", _MMGE_SwitchCommand(Root, "llm_menu", "other", "other"))
	AssertEqual("Func", _MMGE_SwitchCommand(Root, "m", Ai, Ai))
}
Test("group edges: only the AI switch of its own menu waits for the startup owner",
	() => _MMGE_With(_MMGE_Switches))

_MMGE_Memo(Root) {
	Seen := [], Getters := Map("llm_toggle_ready", () => 1)
	Read() => _MR_EvaluateDisabledGetter("llm_toggle_ready", Getters["llm_toggle_ready"])
	Build() {
		Memo := _MR_BuildMemoEnter()
		try Read(), Read()
		finally _MR_BuildMemoLeave(Memo)
	}
	_MWT_Override(PerfCount, (Self, Name, *) => Seen.Push(Name), () => (Read(), Build(), Read()))
	AssertEqual("menu.disabled_getter_evaluated|menu.disabled_getter_reused", _TSCS_Join(Seen))
}
Test("group edges: one build asks a memoized getter once and counts both", () => _MMGE_With(_MMGE_Memo))





; ====================================
; ====================================
; ======= 2/ Reserved Children =======
; ====================================
; ====================================

_MMGE_Child(Root) {
	Label := Map("type", "label", "id", "a", "i18n", "k.a")
	for Key in ["one", 5, ""]
		Root[Key] := [Label]
	Root["none"] := [Map("type", "label", "id", "a", "i18n", "k.a", "platforms", ["hs"])]
	Ledger := []
	Fill(Child, Key) => String(MenuRenderer_FillTemplateChild(Child, Key, Map(), Map(), Map(), &Admitted)) . Admitted
	Child := MenuRenderer_TemplateChild(Ledger)
	AssertEqual("00", Fill(Child, 5), "a template key is text")
	AssertEqual("00", Fill(Child, ""))
	AssertEqual("0", String(_MR_TemplateChildMenu(Child)), "an unfilled child is not published")
	AssertEqual("0", String(_MWT_Override(TrayMenuHandleItemCount, (*) => -1, () => _MR_TemplateChildMenu(Child))),
		"nor when its menu is gone")
	AssertEqual("11", Fill(Child, "one"))
	AssertTrue(_MR_TemplateChildMenu(Child) == Ledger[1])
	Ledger[1].DefineProp("Handle", {Get: _MMRD_Throw})
	AssertEqual("0", String(_MR_TemplateChildMenu(Child)), "a menu that cannot be read is not handed out")
	Other := Menu()
	Ledger[1].DefineProp("Handle", {Get: (*) => Other.Handle})
	AssertEqual("0", String(_MR_TemplateChildMenu(Child)), "nor one that now stands for another native menu")
	Ledger[1].DeleteProp("Handle")
	Empty := MenuRenderer_TemplateChild(Ledger)
	AssertEqual("01", Fill(Empty, "none"), "a template with no row here is admitted and draws none")
	AssertTrue(_MR_TemplateChildMenu(Empty) == Ledger[2], "an empty child is still published")
	Forged := MenuRenderer_TemplateChild(Ledger), Forged._native := "menu"
	AssertEqual("00", Fill(Forged, "one"), "a child without its menu is refused")
}
Test("group edges: a reserved child is filled from a text key and handed out while readable",
	() => _MMGE_With(_MMGE_Child))





; ========================================
; ========================================
; ======= 3/ Replacement And Ports =======
; ========================================
; ========================================

_MMGE_Slot(Root, Target, Previous, Next) {
	Publish := MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	Target.Rename("2&", "Moved"), Target.Add("Title", (*) => 0)
	AssertEqual("0", String(Publish.Call(Next)), "the caption moved to a row that opens nothing")
	AssertEqual("first|Moved/s|Title|", _MMFX_Native(Target))
	Target.Delete("3&"), Target.Rename("2&", "Title")
	Rows := Root["m"], Answer := ""
	Root["m"] := []
	Text := _MMDG_Lines(() => Answer := Publish.Call(Next))
	AssertEqual("0", String(Answer))
	AssertEqual("", Text, "a withdrawn parent is not even looked up")
	Root["m"] := Rows
	AssertEqual("1", String(Publish.Call(Next)))
}
Test("group edges: a parent is replaced only under its own caption", () => _MMRP_With(_MMGE_Slot))

class MMGEMenu extends Menu {
}

_MMGE_Callables() {
	Current(Value) => String(_MR_FrameReceiptCallablesCurrent(_MR_ReasonedGroupSnapshot(Value)))
	Shared := Map("a", 1), Cyclic := []
	Cyclic.Push(Cyclic, (*) => 0)
	AssertEqual("1", Current([Shared, Shared]), "one record held twice")
	AssertEqual("1", Current(Cyclic), "a list inside itself is looked at once")
	Native := Menu()
	AssertEqual("1", Current([Native]))
	AssertEqual("0", Current([MMGEMenu()]), "a menu of another class")
	for Name in ["Handle", "Add", "Delete", "Check", "Disable", "Enable", "Uncheck", "SetIcon"] {
		Native.DefineProp(Name, {Value: 1})
		try AssertEqual("0", Current([Native]), "a menu hiding its own " . Name)
		finally Native.DeleteProp(Name)
	}
}
Test("group edges: a held menu is the native one, untouched", _MMGE_Callables)





; =====================================
; =====================================
; ======= 4/ Extension Outcomes =======
; =====================================
; =====================================

_MMGE_Missing(Root, Key, Make, Owned) {
	global _MMXC_Builder
	Build(Id) => MenuRenderer_ConstructObservedMenu(Key, Id, "Name", _SC_ObserveExtensionMenu, Owned)
	Built := Build("mmge-absent")
	AssertEqual(1, TrayMenuItemCount(Built), "an extension without a builder shows its marker")
	Empty := Root["shortcut_extension_empty_frame"], Shipped := Root[Key]
	Withdraw(Self, *) => Root["shortcut_extension_empty_frame"] := []
	try AssertEqual("Shortcut extension empty marker was withdrawn before publication", _MWT_Override(LoggerWarn, Withdraw,
		() => _MMXC_Thrown(() => Build("mmge-absent"))))
	finally Root["shortcut_extension_empty_frame"] := Empty
	Root[Key] := "text"
	AssertEqual("refused 0", Make(), "a recipe that is no record")
	Root[Key] := Shipped
	_MMXC_Builder := _MMRD_Throw
	AssertEqual("made", Make())
	AssertEqual(1, TrayMenuItemCount(Owned[Owned.Length]), "a failing builder shows its marker")
}
Test("group edges: an extension without a builder shows or names its missing marker",
	() => _MMXC_With(_MMGE_Missing))

_MMGE_Recipes(Root, Key, Make, Owned) {
	Shipped := Root[Key]
	Quiet(Recipe, Why) {
		Root[Key] := Recipe, Answer := ""
		Text := _MMDG_Lines(() => Answer := Make())
		AssertEqual("refused 0", Answer, Why)
		AssertEqual("", Text, "no template is read for " . Why)
	}
	for Field, Values in Map("kind", ["other", 5], "platform", ["hs", 5], "program", ["text", Map()],
		"result_frame", ["", 5], "append_outcomes", ["text", Map()]) {
		for Value in Values {
			Changed := Shipped.Clone(), Changed[Field] := Value
			Quiet(Changed, "a malformed " . Field)
		}
		Changed := Shipped.Clone(), Changed.Delete(Field), Changed["other"] := 1
		Quiet(Changed, "a recipe without " . Field)
	}
	Root[Key] := Shipped
	AssertEqual("made", Make())
	AssertEqual(1, Owned.Length)
}
Test("group edges: a malformed recipe is refused before anything is read or allocated",
	() => _MMXC_With(_MMGE_Recipes))
