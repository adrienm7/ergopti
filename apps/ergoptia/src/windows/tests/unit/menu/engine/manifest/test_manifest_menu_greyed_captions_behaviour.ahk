; tests/unit/menu/engine/manifest/test_manifest_menu_greyed_captions_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Greyed and Native Caption Behaviour Tests
; DESCRIPTION:
; The caption a drawn command or parent carries when it is greyed with a reason
; or takes a native value, and the refusals that leave the row out when a value,
; a declaration or an owner no longer holds. The menu fixture is the row data
; file's, the count policy the caption rules file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Commands =======
; ===========================
; ===========================

; Draws the single command row of menu m and returns the native menu as text.
_MMGC_Drawn(Getters, Commands := unset) {
	Target := Menu()
	Count := MenuRenderer_AppendCommand(Target, "m", "c", IsSet(Commands) ? Commands : Map("c", (*) => 0), Getters)
	Text := Count . ":" . _MMFX_Native(Target)
	MenuDispatcher_PruneMenu(Target)
	return Text
}

_MMGC_Greyed(Root) {
	Base := Map("type", "command", "id", "c", "i18n", "k.title", "disabled_when", ["ready"],
		"disabled_reason_key", "k.why")
	Getters := Map("ready", () => 0, "v", () => "7")
	Root["m"] := [Base]
	AssertEqual("1:Title — Paused/g|", _MMGC_Drawn(Getters))
	for Case_ in [["> Title — Paused", Map("label_prefix", "> ")],
			["Title: 7 — Paused", Map("caption_getter", "v", "caption_layout", "prefix", "caption_joiner", ": ")],
			["7: Title — Paused", Map("caption_getter", "v", "caption_layout", "suffix", "caption_joiner", ": ")],
			["Value 7 — Paused", Map("i18n", "k.value", "caption_getters", ["v"])]] {
		Item := Base.Clone()
		for Key, Value in Case_[2]
			Item[Key] := Value
		Root["m"] := [Item]
		AssertEqual("1:" . Case_[1] . "/g|", _MMGC_Drawn(Getters), "the greyed row keeps its resolved caption")
	}
	Half := Base.Clone(), Half["caption_layout"] := "prefix", Half["caption_getter"] := "v", Root["m"] := [Half]
	AssertEqual("0:", _MMGC_Drawn(Getters), "half an affix declaration draws nothing")
	Half.Delete("caption_layout"), Half["caption_joiner"] := ": "
	AssertEqual("0:", _MMGC_Drawn(Getters))
}
Test("manifest captions: a greyed command keeps its resolved caption before the reason",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_Greyed))

_MMGC_Numbered(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Root["m"] := [Item]
	AssertEqual("1:No 7|", _MMGC_Drawn(Map("n", () => "7")))
	AssertEqual("0:", _MMGC_Drawn(Map("n", () => 7)), "a number is no caption text")
	AssertEqual("0:", _MMGC_Drawn(Map("n", "7")), "a reader must be callable")
	AssertEqual("0:", _MMGC_Drawn(Map("n", () => "7", "other", "text")), "every state port must be a function")
	Taken := () => "7", Taken.DefineProp("Call", {Call: (*) => "7"})
	AssertEqual("0:", _MMGC_Drawn(Map("n", Taken)), "a reader whose call was replaced")
	AssertEqual("0:", _MMGC_Drawn(Map("n", () => "7"), Map()), "no command")
	Root["m"] := [Item, Item.Clone()]
	AssertEqual("0:", _MMGC_Drawn(Map("n", () => "7")), "an ambiguous declaration")
	Root["m"] := [Item]
	for Owner in [_MR_ReadNumberedCaption, _MR_RenderCommand, _MR_NumberedCommandCurrent] {
		Owner.DefineProp("Call", {Call: (*) => false})
		try AssertEqual("0:", _MMGC_Drawn(Map("n", () => "7")), "a renderer owner whose call was replaced")
		finally Owner.DeleteProp("Call")
	}
	AssertEqual("1:No 7|", _MMGC_Drawn(Map("n", () => "7")), "restored owners draw again")
}
Test("manifest captions: a numbered command draws its value or nothing",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_Numbered))

_MMGC_NumberedWithdrawn(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n",
		"disabled_when", ["ready"])
	Root["m"] := [Item]
	Changes() {
		Item["extra"] := 1
		return 1
	}
	Message := ""
	try _MMGC_Drawn(Map("n", () => "7", "ready", Changes))
	catch as Failure
		Message := Failure.Message
	AssertEqual("The numbered command owner changed during its state read.", Message)
	Item.Delete("extra")
	Withdraws() {
		_MR_NumberedCommandCohort.DefineProp("Call", {Call: (*) => false})
		return "7"
	}
	try AssertEqual("0:", _MMGC_Drawn(Map("n", Withdraws, "ready", () => 1)),
		"an owner replaced while the value was read")
	finally _MR_NumberedCommandCohort.DeleteProp("Call")
}
Test("manifest captions: a numbered command refuses a source that moved under it",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_NumberedWithdrawn))





; ==========================
; ==========================
; ======= 2/ Parents =======
; ==========================
; ==========================

; Every native caption a declared parent can take, with a getter that breaks it.
_MMGC_ParentCases() {
	return [
		[Map("i18n", "k.title", "caption_count_policy", _MMCP_Policy()), "total", () => 5, "Title (5)"],
		[Map("i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "v"), "v", () => "R&D", "No R&D"],
		[Map("caption_source", "native", "unavailable", "hide", "caption_getter", "v"), "v", () => "R&D", "R&D"],
		[Map("i18n", "k.pair", "caption_getters", ["v", "v"]), "v", () => "R&D", "R&D of R&D"],
		[Map("i18n", "k.title", "caption_getter", "v", "caption_layout", "prefix", "caption_joiner", ": "), "v",
			() => "7", "Title: 7"]]
}

_MMGC_Parents(Root) {
	Child := Menu(), Child.Add("inside", (*) => 0)
	Builders := Map("g", () => Child)
	for Case_ in _MMGC_ParentCases() {
		Item := Map("type", "group", "id", "g")
		for Key, Value in Case_[1]
			Item[Key] := Value
		Root["m"] := [Item]
		Getters := Map("present", () => 1)
		Getters[Case_[2]] := Case_[3]
		Row := MenuRenderer_GroupRow("m", "g", Child, Getters)
		AssertEqual(Case_[4], _MMFX_Field(Row, "label"), "the provider row's caption")
		Target := Menu()
		AssertTrue(_MR_RenderGroup(Target, Item, "Cat", Builders, "m", Getters))
		; The affix path keeps its caption's bytes; typed native captions escape the mnemonic.
		AssertEqual(StrReplace(Case_[4], "&", "&&") . "/s|", _MMFX_Native(Target), "the native parent")
		Getters.Delete(Case_[2])
		AssertFalse(MenuRenderer_GroupRow("m", "g", Child, Getters), "no provider row without " . Case_[4])
		Target := Menu()
		AssertEqual(0, _MR_RenderGroup(Target, Item, "Cat", Builders, "m", Getters), "refused " . Case_[4])
		AssertEqual(0, TrayMenuItemCount(Target))
	}
}
Test("manifest captions: a parent takes each kind of native caption or is left out",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_Parents))

_MMGC_ReasonedParent(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title", "disabled_when", ["ready"], "disabled_reason_key", "k.why")
	Root["m"] := [Item]
	Child := Menu(), Child.Add("inside", (*) => 0)
	Builders := Map("g", () => Child)
	Draw(Getters, Disabled := unset) {
		Target := Menu()
		Drawn := _MR_RenderGroup(Target, Item, "Cat", Builders, "m", Getters, Disabled?)
		return (Drawn ? "drawn " : "refused ") . _MMFX_Native(Target)
	}
	AssertEqual("drawn Title/s|", Draw(Map("ready", () => 1)))
	AssertEqual("drawn Title/g/s|", Draw(Map("ready", () => 1), 1), "a greying fact disables the ready parent")
	Changes() {
		Item["extra"] := 1
		return 1
	}
	AssertEqual("refused ", Draw(Map("ready", Changes)), "a reader that changes its declaration")
	Item.Delete("extra")
	Getters := Map()
	Grows() {
		Getters["late"] := () => 1
		return 1
	}
	Getters["ready"] := Grows
	AssertEqual("refused ", Draw(Getters), "a reader that changes the state ports")
	Holed := Map("ready", () => 1), Holed.Extra := 1
	AssertEqual("refused ", Draw(Holed), "state ports that are not plain")
}
Test("manifest captions: a reasoned parent is drawn only from an unchanged source",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_ReasonedParent))

_MMGC_AllowedTypes(Root) {
	Numbered := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "v")
	Vector := Map("type", "label", "id", "c", "i18n", "k.value", "caption_getters", ["v"])
	Native := Map("type", "check", "id", "c", "caption_source", "native", "unavailable", "hide", "caption_getter", "v")
	Getters := Map("v", () => "7")
	for Fragment in ["", "mand", "comm", "gro", "oup", "che", "eck", "lab", "abel"] {
		Numbered["type"] := Fragment, Vector["type"] := Fragment, Native["type"] := Fragment
		AssertFalse(_MR_ReadNumberedCaption(Numbered, Getters, &Caption), "numbered type " . Fragment)
		AssertFalse(_MR_CaptionVectorMetadata(Vector, Getters), "vector type " . Fragment)
		AssertFalse(_MR_ReadNativeCaption(Native, Getters, &Caption), "native type " . Fragment)
	}
	for Field in ["caption_source", "caption_format", "caption_getter", "caption_getters", "caption_layout",
			"caption_joiner", "caption_count_getter", "caption_count_format", "label_prefix"] {
		Item := _MMCP_CountItem(), Item[Field] := "x"
		AssertFalse(_MR_TranslatedCountPolicy(Item), "a counted caption competes with " . Field)
	}
}
Test("manifest captions: a caption rule admits its whole row types alone",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_AllowedTypes))

_MMGC_Templates(Root) {
	Value := {Reads: 0}
	Once() {
		Value.Reads += 1
		return Value.Reads == 1 ? "7" : 7
	}
	Rows(Item, Getters) {
		Root["m"] := [Item]
		return MenuRenderer_TemplateRows("m", Map("c", (*) => 0), Getters, Map("g", []))
	}
	Numbered := Map("type", "group", "id", "g", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "v")
	AssertEqual("No 7", Rows(Numbered, Map("v", () => "7"))[1]["label"])
	AssertEqual(0, Rows(Numbered, Map("v", Once)), "a value that changes between admission and drawing")
	Value.Reads := 0
	Affixed := Map("type", "group", "id", "g", "i18n", "k.title", "caption_getter", "v", "caption_layout", "prefix",
		"caption_joiner", ": ")
	AssertEqual("Title: 7", Rows(Affixed, Map("v", () => "7"))[1]["label"])
	AssertEqual(0, Rows(Affixed, Map("v", () => 7)))
	Label := Map("type", "label", "id", "l", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "v")
	AssertEqual(0, Rows(Label, Map("v", () => "7")), "a label takes no numbered caption")
	Plain := Map("type", "label", "id", "l", "i18n", "k.a", "caption_getter", "v")
	AssertEqual(0, Rows(Plain, Map("v", () => "7")), "an inert caption without a slot")
	Root["m"] := [Map("type", "list", "id", "o", "status_rows", Map("bad", ["text"]))]
	AssertEqual(0, MenuRenderer_StatusRows("m", "o", "bad"), "a refused status is false, not a list")
}
Test("manifest captions: a template row takes its caption from one admitted value",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_Templates))

_MMGC_TemplateRowId(Root) {
	Root["m"] := [Map("type", "label", "id", "a", "i18n", "k.a"), Map("type", "label", "id", "b", "i18n", "k.b"),
		Map("type", "label", "id", "b", "i18n", "k.b")]
	One(RowId) => _MR_TemplateRows("m", Map(), Map(), Map(), Map(), , RowId)
	AssertEqual("Aye", One("a")[1]["label"])
	for RowId in ["b", "z", "", 5] {
		Result := []
		Text := _MMDG_Lines(((Id) => () => Result.Push(One(Id)))(RowId))
		AssertEqual(0, Result[1], "a missing or doubled row id")
		AssertContains(Text, "Missing or ambiguous child-template row 'm." . RowId . "'")
	}
}
Test("manifest captions: one named template row is taken only when it is unique",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMGC_TemplateRowId))
