; tests/unit/menu/engine/manifest/test_manifest_menu_exact_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Exact Refusal Tests
; DESCRIPTION:
; A refused declaration answers a plain 0 and is named in the log, a foreign
; port is never asked anything, and a malformed row stops before its owners
; run. Each case is the one a neighboring check would otherwise hide.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Build Entry =======
; ==============================
; ==============================

_MMER_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}

_MMER_NoManifest(Root) {
	_MWT_Override(_MM_GetManifestRoot, (*) => false, () => AssertTrue(_MR_GetMenuDef("m") is Array, "still a list"))
	AssertEqual("Dynamic hotstring families require their shared menu declaration.",
		_MMPC_Message(_MR_GetDynamicHotstringFamilies))
	Filled := Menu(), Filled.Add("old", (*) => 0)
	AssertEqual("A manifest menu target must be an empty native menu.",
		_MMPC_Message(() => MenuRenderer_Build("m", "Cat", Map(), , , , , Filled)))
}
Test("exact refusals: a missing manifest and a filled target are named", () => _MMER_With(_MMER_NoManifest))

; Every entry that captures the root answers a plain 0 while no manifest loads.
_MMER_Unloaded(Root) {
	global _MM_MANIFEST_ROOT_CACHE, _SharedDir
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Target := Menu(), Child := Menu(), Shared := _SharedDir, Target.Add("Title", Child)
	Answers := ""
	try {
		_MM_MANIFEST_ROOT_CACHE := false, _SharedDir := "Z:\no\such\folder"
		for Read in [() => _MR_NumberedCommandCohort(Item, "m", Map("c", (*) => 0), Map("n", () => "4")),
			() => MenuRenderer_GroupReceiver("m", "g"), () => MenuRenderer_GroupReplacement(Target, "m", "g", Child),
			MenuRenderer_PersonalFileCaptionPolicy, MenuRenderer_PersonalFolderCaptionPolicy,
			() => MenuRenderer_ConstructObservedMenu("shortcut_extension_construction_ahk", "x", "X",
				_SC_ObserveExtensionMenu, [])]
			Answers .= _MMPP_Answer(Read.Call()) . "|"
	} finally _MM_MANIFEST_ROOT_CACHE := Root, _SharedDir := Shared
	AssertEqual("refused 0|refused 0|refused 0|refused 0|refused 0|refused 0|", Answers)
}
Test("exact refusals: nothing is admitted while no manifest loads", () => _MMER_With(_MMER_Unloaded))

_MMER_EntryOwners(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.a", "caption_count_policy", Map())
	Root["m"] := [Item]
	Asked := {N: 0}, Builders := Map("g", () => (Asked.N += 1, Menu()))
	AssertEqual("no refusal", _MMPC_Message(() => MenuRenderer_Build("m", "Cat", Map(), Builders, , , , , Map("g", 1))),
		"a malformed count drops the row before its graying is applied")
	AssertEqual(0, Asked.N)
	Root["m"] := [Map("type", "command", "id", "c", "i18n", "k.title")]
	Commands := Map("c", (*) => 0)
	Draw() => _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands))
	AssertEqual("Title|", Draw())
	_MMXC_Rewrapped(_MR_RenderCommand, () => AssertEqual("", Draw(), "a rewrapped command owner draws nothing"))
	_MMXC_Rewrapped(_MR_RenderCommand, () => AssertEqual("0",
		String(MenuRenderer_AppendCommand(Menu(), "m", "c", Commands))))
	Numbered := Map("type", "command", "id", "n", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Root["m"] := [Numbered]
	AssertEqual("", _MMFX_Native(MenuRenderer_Build("m", "Cat", Map())), "a number without any port is not drawn")
}
Test("exact refusals: an entry stops before its owners run", () => _MMER_With(_MMER_EntryOwners))

_MMER_Commands(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.title", "label_prefix", "a`tb"), Root["m"] := [Item]
	Commands := Map("c", (*) => 0), Answer := ""
	Text := _MMDG_Lines(() => Answer := MenuRenderer_CommandRow("m", "c", Commands))
	AssertEqual("0", String(Answer))
	AssertContains(Text, "Invalid literal command prefix — row refused.")
	Item.Delete("label_prefix")
	Text := _MMDG_Lines(() => Answer := MenuRenderer_CommandRow("m", "c", Map()))
	AssertContains(Text, "Missing declaration or command for 'm.c'.")
	Text := _MMDG_Lines(() => Answer := MenuRenderer_AppendToggle(Menu(), "m", "c", Commands, Map()))
	AssertEqual("0", String(Answer))
	AssertContains(Text, "No toggle 'c' in 'm'")
	Text := _MMDG_Lines(() => _MR_RenderRows(Menu(), [Map("menu", [])], "x", 1))
	AssertContains(Text, "List 'x' row '?' hangs its subtree on 'menu'")
	Choice := _MMRD_ChoiceItem(), Choice["custom_command"] := "free", Root["m"] := [Choice]
	Text := _MMDG_Lines(() => Answer := MenuRenderer_ChoiceRow("m", "c", Commands, Map("p", () => "a")))
	AssertEqual("0", String(Answer))
	AssertContains(Text, "No command 'free' for the 'm.c' free entry")
	AssertEqual("0", String(_MR_RenderChoice(Menu(), Choice, "m", Commands, Map("p", () => "a"))), "no row was drawn")
}
; A switch grayed for a declared case, but naming no reason of its own.
_MMER_Toggle(Root) {
	Item := Map("type", "toggle", "id", "t", "i18n", "k.title", "disabled_when", ["ready"],
		"disabled_reasons", [Map("when", "newer", "reason_key", "k.newer")]), Root["m"] := [Item]
	Answer := ""
	Text := _MMDG_Lines(() => Answer := _MR_ToggleRowData(Item, "m", Map("t", (*) => 0),
		Map("ready", () => 0, "newer", () => 0)))
	AssertEqual("", Text, "no reason is looked for")
	AssertEqual(1, _MMFX_Field(Answer, "disabled"))
	AssertTrue(Answer.Has("action"))
}
Test("exact refusals: a switch without a reason key is grayed without one", () => _MMER_With(_MMER_Toggle))

Test("exact refusals: a row without its command says which one", () => _MMER_With(_MMER_Commands))





; ===============================
; ===============================
; ======= 2/ Caption Text =======
; ===============================
; ===============================

_MMER_Explicit(Root) {
	global _I18nCache
	Good := Map("id", "a", "type", "label", "i18n", "k.title", "caption_getter", "n", "caption_layout", "prefix",
		"caption_joiner", ": ")
	Getters := Map("n", () => "7")
	Read(Item, Title := unset) {
		Caption := "kept"
		Accepted := ""
		Text := _MMDG_Lines(() => Accepted := _MR_ExplicitCaption(Item, Getters, &Caption, Title?))
		if Accepted == 0
			AssertContains(Text, "Invalid explicit caption source")
		return Accepted == 1 ? Caption : "refused " . String(Accepted)
	}
	With(Field, Value) {
		Item := Good.Clone(), Item[Field] := Value
		return Item
	}
	AssertEqual("Title: 7", Read(Good))
	AssertEqual("Own: 7", Read(Good, "Own"))
	for Bad in [With("id", 5), With("id", ""), With("i18n", 5), With("i18n", "")]
		AssertEqual("refused 0", Read(Bad, "Own"), "an identity and a key are text")
	for Title in [5, "", "k.title", "Own %s"]
		AssertEqual("refused 0", Read(Good, Title), "a title is a translated text without a slot")
	Getters.Delete("n")
	AssertEqual("refused 0", Read(Good))
}
Test("exact refusals: an explicit caption needs its identity, key and title", () => _MMER_With(_MMER_Explicit))

_MMER_Unicode() {
	High := Chr(0xD83D), Low := Chr(0xDC00)
	AssertEqual("1", String(_MR_PlainUnicodeCaption(High . Low)))
	for Bad in [Low . Low, Low . High, High . High . Low, High, Low, "a" . High]
		AssertEqual("0", String(_MR_PlainUnicodeCaption(Bad)), "half a character is no text")
}
Test("exact refusals: a caption holds whole characters", _MMER_Unicode)

_MMER_Numbered(Root) {
	global _I18nCache
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Getters := Map("n", () => "4")
	Read(Key) {
		Copy := Item.Clone(), Copy["i18n"] := Key
		Accepted := _MR_ReadNumberedCaption(Copy, Getters, &Caption)
		return Accepted == 1 ? Caption : "refused " . String(Accepted)
	}
	AssertEqual("No 4", Read("k.numbered"))
	_I18nCache[5] := "No {1}", _I18nCache["5"] := "No {1}", _I18nCache[""] := "No {1}"
	AssertEqual("refused 0", Read(5), "a key is text")
	AssertEqual("refused 0", Read(""), "an empty key names nothing")
}
Test("exact refusals: a numbered caption needs a text key", () => _MMER_With(_MMER_Numbered))

_MMER_Parent(Root) {
	Item := Map("type", "group", "id", "g", "i18n", 5), Root["m"] := [Item]
	Child := Menu()
	Read() => _MMPP_Answer(MenuRenderer_GroupRow("m", "g", Child))
	AssertEqual("refused 0", Read(), "a key is text")
	Item["i18n"] := ""
	AssertEqual("refused 0", Read())
	Item["i18n"] := "k.title"
	AssertEqual("admitted", Read())
	Root["m"] := [Item, Item.Clone()]
	AssertEqual("refused 0", Read(), "two parents of one identity")
}
Test("exact refusals: a declared parent is one row with a text key", () => _MMER_With(_MMER_Parent))





; ============================
; ============================
; ======= 3/ Templates =======
; ============================
; ============================

_MMER_Templates(Root) {
	Label := Map("type", "label", "id", "a", "i18n", "k.a")
	Rows(Items, Getters := Map(), Line := "") {
		Root["m"] := Items, Answer := ""
		Text := _MMDG_Lines(() => Answer := MenuRenderer_TemplateRows("m", Map(), Getters, Map("g", [])))
		if Line != ""
			AssertContains(Text, Line)
		return Answer is Array ? Answer.Length . " row " . Answer[1]["label"] : "refused " . String(Answer)
	}
	AssertEqual("1 row Aye", Rows([Label]))
	Root["bad"] := [Map("type", "mystery")], Root["ok"] := [Label]
	AssertEqual("refused 0", Rows([Map("type", "include", "section", "bad")]), "a section that refuses")
	AssertEqual("refused 0", Rows([Map("type", "include", "section", "ok", "row_id", "z")]))
	AssertEqual("1 row — Section —", Rows([Map("type", "section_header", "i18n", "k.head", "unavailable", "hide")]))
	Group := Map("type", "group", "id", "g", "i18n", "k.a", "caption_getter", "n", "caption_layout", "prefix",
		"caption_joiner", ": ")
	AssertEqual("1 row Aye: 7", Rows([Group], Map("n", () => "7")))
	AssertEqual("refused 0", Rows([Group], Map("n", () => 7)), "an explicit receipt that is no text")
	Valued := Map("type", "label", "id", "a", "i18n", "k.value", "caption_getter", "n")
	AssertEqual("1 row Value 7", Rows([Valued], Map("n", () => "7")))
	AssertEqual("refused 0", Rows([Valued], Map("n", () => 7), "Invalid caption getter in template 'm'"))
	Titled := Valued.Clone(), Titled["caption_layout"] := "prefix", Titled["caption_joiner"] := ": "
	AssertEqual("refused 0", Rows([Titled], Map("n", () => "7"), "Invalid inert caption format in template 'm'"),
		"a title with a slot takes no affix")
	Root["loop"] := [Map("type", "include", "section", "loop")], Root["m"] := [Label]
	for Key in ["absent", "loop"]
		AssertEqual("0", String(MenuRenderer_TemplateRows(Key, Map(), Map(), Map())), "an empty or cyclic template")
	AssertEqual("0", String(_MR_TemplateRows("m", Map(), Map(), Map(), Map(), , "z")), "an unknown row of a template")
	Root["m"] := [Map("type", "list", "id", "p", "status_rows",
		Map("extra", [Map("type", "label", "i18n", "k.a", "id", "a")], "text", ["row"]))]
	for Status in ["extra", "text"]
		AssertEqual("0", String(MenuRenderer_StatusRows("m", "p", Status)), "a status row is a line or a text alone")
	for Provider in ["text", () => 5, () => _MMRD_Throw(), () => ["row"]]
		AssertEqual("0", String(_MR_TemplateNativeChildren("a", Provider)))
}
Test("exact refusals: a refused template answers 0 and names what is wrong", () => _MMER_With(_MMER_Templates))

; A row list that contains itself ends as a refusal, never as a menu.
_MMER_Cycle(Root) {
	Rows := [Map("label", "a")]
	Rows[1]["items"] := Rows
	AssertEqual("0", String(_MR_AppendTemplateRowsAdmitted(Rows, 1, Map())))
	Asked := {N: 0}
	Active := Map(), Active.DefineProp("Has", {Call: (Self, Key) => (Asked.N += 1, Map.Prototype.Has.Call(Self, Key))})
	AssertEqual("0", String(_MR_AppendTemplateRowsAdmitted(Rows, 1, Active)))
	AssertEqual(2, Asked.N, "the loop is recognized at once, not at the depth limit")
}
Test("exact refusals: a list inside itself is refused at its first return", () => _MMER_With(_MMER_Cycle))





; ================================
; ================================
; ======= 4/ Foreign Ports =======
; ================================
; ================================

_MMER_Ports(Root, Child) {
	File := MenuRenderer_PersonalFileCaptionPolicy(), Folder := MenuRenderer_PersonalFolderCaptionPolicy()
	Asked := {N: 0}
	AssertEqual("refused 0", _MMPP_Answer(MenuRenderer_PersonalFolderParentRow(Folder, 0, "d", 5, Child)),
		"a count is text even where it is not shown")
	Draw() => _MMPP_Answer(MenuRenderer_PersonalFileParentRow(File, "a", "2", Child))
		. " " . _MMPP_Answer(MenuRenderer_PersonalFolderParentRow(Folder, 1, "d", "3", Child))
	AssertEqual("admitted admitted", Draw())
	for Port in ["guard", "root_reader", "current", "formatter"] {
		Kept := [File[Port], Folder[Port]]
		File[Port] := (*) => (Asked.N += 1, 1), Folder[Port] := File[Port]
		AssertEqual("refused 0 refused 0", Draw())
		AssertEqual(0, Asked.N, "a foreign " . Port . " is never asked")
		File[Port] := Kept[1], Folder[Port] := Kept[2]
	}
	Invoke := Func.Prototype.Call, Guard := _MR_DeclaredParentCallable
	Count(Self, Params*) {
		Asked.N += 1
		return Invoke.Call(Self, Params*)
	}
	Policies() => _MMPP_Answer(MenuRenderer_PersonalFileCaptionPolicy()) . " "
		. _MMPP_Answer(MenuRenderer_PersonalFolderCaptionPolicy())
	_MWT_Override(Guard, Count, () => AssertEqual("refused 0 refused 0", Policies()))
	_MWT_Override(Guard, Count, () => AssertEqual("refused 0 refused 0", Draw()))
	AssertEqual(0, Asked.N, "a rewrapped guard is never asked")
}
Test("exact refusals: a personal caption never asks a foreign port", () => _MMPP_With(_MMER_Ports))

_MMER_Cohort(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Commands := Map("c", (*) => 0), Getters := Map("n", () => "4"), Root["m"] := [Item]
	Admit(Values*) => _MMPP_Answer(_MR_NumberedCommandCohort(Values*))
	AssertEqual("admitted", Admit(Item, "m", Commands, Getters))
	for Bad in [["row", "m", Commands, Getters], [Item, "m", "", Getters], [Item, "m", Commands, ""],
		[Item, "m", _MMXC_Derived(Commands), Getters]]
		AssertEqual("refused 0", Admit(Bad*), "a row and its ports are records")
	AssertEqual("0", String(_MR_RenderCommand(Menu(), Item, "m", Commands, "")), "a number without readers")
	Cohort := _MR_NumberedCommandCohort(Item, "m", Commands, Getters)
	Cohort["owners"][1] := (*) => Root
	AssertEqual("0", String(_MR_NumberedCommandCurrent(Cohort)), "another owner of the root")
}
Test("exact refusals: a numbered command is admitted from records and its own owners",
	() => _MMER_With(_MMER_Cohort))
