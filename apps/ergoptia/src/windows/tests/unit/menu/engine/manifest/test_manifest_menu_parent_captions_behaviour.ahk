; tests/unit/menu/engine/manifest/test_manifest_menu_parent_captions_behaviour.ahk

; ==============================================================================
; MODULE: Declared Parent And Caption Refusal Tests
; DESCRIPTION:
; A declared parent, a numbered or counted caption and a native record caption
; are refused on any incomplete declaration, and stop as soon as a reader
; withdraws the source or the owner they were admitted with.
; ==============================================================================

#Requires AutoHotkey v2.0





_MMPC_With(Body) {
	_MMFX_With(Map(), _MMFX_Strings(), Body)
}

_MMPC_Message(Body) {
	try Body()
	catch as Failure
		return Failure.Message
	return "no refusal"
}





; ===================================
; ===================================
; ======= 1/ Declared Parents =======
; ===================================
; ===================================

_MMPC_Identity(Root) {
	Child := Menu()
	Item := Map("type", "group", "id", "g", "i18n", "k.title")
	Root["m"] := [Item], Root[""] := [Item]
	Refused(Key, Id, Line) {
		Answer := ""
		Text := _MMDG_Lines(() => Answer := MenuRenderer_GroupRow(Key, Id, Child))
		AssertEqual(0, Answer)
		AssertContains(Text, Line)
	}
	Invalid := "Invalid declared parent identity"
	Refused("", "g", Invalid)
	Refused(5, "g", Invalid)
	Item["id"] := ""
	Refused("m", "", Invalid)
	Item["id"] := 5
	Refused("m", 5, Invalid)
	Item["id"] := "g"
	Refused("m", "other", "Missing or invalid declared parent 'm.other'")
	for Field in ["caption_layout", "caption_joiner"] {
		Item[Field] := Field == "caption_layout" ? "prefix" : ": "
		Refused("m", "g", "Invalid explicit caption source")
		Item.Delete(Field)
	}
	AssertEqual("Title", MenuRenderer_GroupRow("m", "g", Child)["label"])
}
Test("parent captions: a declared parent needs a text identity and a whole layout",
	() => _MMPC_With(_MMPC_Identity))

_MMPC_SlotCaption(Root) {
	Child := Menu()
	Item := Map("type", "group", "id", "g", "i18n", "k.value", "caption_getter", "n")
	Root["m"] := [Item]
	Read(Getters) {
		Answer := ""
		Text := _MMDG_Lines(() => Answer := MenuRenderer_GroupRow("m", "g", Child, Getters))
		return Answer is Map ? Answer["label"] : "refused " . Answer . ": " . Text
	}
	Good := Map("n", () => "7", "", () => "7", 5, () => "7")
	AssertEqual("Value 7", Read(Good))
	Missing := "Missing or invalid declared parent caption"
	for Getter in ["", 5, "absent"] {
		Item["caption_getter"] := Getter
		AssertContains(Read(Good), Missing)
	}
	Item["caption_getter"] := "n"
	AssertContains(Read(Map("n", "text")), Missing)
	Item["i18n"] := "k.title"
	AssertContains(Read(Good), Missing, "a title without a slot takes no value")
	Item["i18n"] := "k.untranslated %s"
	AssertContains(Read(Good), Missing, "a title that is no translation")
	Item["i18n"] := "k.value"
	AssertContains(Read(Map("n", () => 7)), "Invalid declared parent caption receipt")
}
Test("parent captions: a parent value slot needs its reader and translation",
	() => _MMPC_With(_MMPC_SlotCaption))

_MMPC_Receiver(Root) {
	Item := Map("type", "group", "id", "", "i18n", "k.title"), Root["m"] := [Item]
	AssertEqual(0, MenuRenderer_GroupReceiver("m", ""), "no receiver without an identity")
	Item["id"] := 5
	AssertEqual(0, MenuRenderer_GroupReceiver("m", 5), "an identity is text")
}
Test("parent captions: a receiver needs a text identity", () => _MMPC_With(_MMPC_Receiver))

_MMPC_State(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.title"), Root["m"] := [Item]
	Rows := Root["m"], Calls := {N: 0}
	Owner := () => (Calls.N += 1, 1)
	Getters := Map("on", Owner)
	Cohort := Map("owner", MenuRenderer_GroupRow, "root", Root, "key", "m", "rows", Rows,
		"source", _MR_ReasonedGroupSnapshot(Rows), "states", _MR_ReasonedGroupSnapshot(Getters),
		"getters", Getters, "callables", Map("on", Owner))
	Read(Reader := Owner) => _MMPC_Message(() => AssertEqual(1, _MR_ReadDeclaredParentState(Cohort, Reader)))
	AssertEqual("no refusal", Read())
	Withdrawn := "The admitted native feature-parent owner was withdrawn."
	Changes := [
		[() => _MM_Swap(Root.Clone()), () => _MM_Swap(Root)],
		[() => Root["m"] := Rows.Clone(), () => Root["m"] := Rows],
		[() => Item["i18n"] := "k.a", () => Item["i18n"] := "k.title"],
		[() => Getters["on"] := () => 1, () => Getters["on"] := Owner],
		[() => Getters.Delete("on"), () => Getters["on"] := Owner],
		[() => Owner.DefineProp("Call", {Call: (*) => 1}), () => Owner.DeleteProp("Call")]]
	for Change in Changes {
		Change[1].Call()
		Calls.N := 0
		AssertEqual(Withdrawn, Read(), "change " . A_Index)
		AssertEqual(0, Calls.N, "a withdrawn source reads nothing")
		Change[2].Call()
		AssertEqual("no refusal", Read())
	}
	Cohort["owner"] := (*) => 0
	AssertEqual(Withdrawn, Read(), "another parent owner")
	Cohort["owner"] := MenuRenderer_GroupRow
	Moving := () => (Root["m"] := Rows.Clone(), 1)
	AssertEqual("The native feature-parent owner changed during its state read.", Read(Moving))
}
Test("parent captions: a parent state is read only from its admitted source", () => _MMPC_With(_MMPC_State))

_MMPC_NumberedState(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered",
		"caption_getter", "n")
	Root["m"] := [Item]
	Getter := () => "4", Getters := Map("n", Getter)
	Cohort := _MR_NumberedCommandCohort(Item, "m", Map("c", (*) => 0), Getters)
	Read() => _MMPC_Message(() => AssertEqual("4", _MR_ReadNumberedCommandState(Cohort, Getter)))
	AssertEqual("no refusal", Read())
	_MMXC_Rewrapped(_MR_NumberedCommandCurrent, () => AssertEqual(
		"The numbered command owner was withdrawn before its state read.", Read()))
}
Test("parent captions: a rewrapped currentness check reads no number", () => _MMPC_With(_MMPC_NumberedState))

_MMPC_Status(Root) {
	Root["m"] := [Map("type", "list", "id", "p", "status_rows",
		Map("bad", [Map("type", "command", "i18n", "k.a")], "good", [Map("type", "label", "i18n", "k.a")]))]
	AssertEqual("Aye", MenuRenderer_StatusRows("m", "p", "good")[1]["label"])
	AssertEqual(0, MenuRenderer_StatusRows("m", "p", "bad"))
	Answer := ""
	Text := _MMDG_Lines(() => Answer := MenuRenderer_StatusRows("m", "p", "none"))
	AssertEqual(0, Answer)
	AssertContains(Text, "Missing provider status 'm.p.none'")
}
Test("parent captions: a provider status is declared and inert", () => _MMPC_With(_MMPC_Status))





; ====================================
; ====================================
; ======= 2/ Numbered Captions =======
; ====================================
; ====================================

_MMPC_Numbered(Root) {
	Plain := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered",
		"caption_getter", "n")
	Getters := Map("n", () => "3", "", () => "3", 5, () => "3")
	Read(Item) => _MR_ReadNumberedCaption(Item, Getters, &Caption) ? Caption : "refused"
	AssertEqual("No 3", Read(Plain))
	for Field in ["caption_getters", "caption_source", "caption_layout", "caption_joiner", "label_prefix",
		"reason_key", "disabled_reason_key"] {
		Item := Plain.Clone(), Item[Field] := "x"
		AssertEqual("refused", Read(Item), "a numbered caption excludes " . Field)
	}
	for Getter in ["", 5] {
		Item := Plain.Clone(), Item["caption_getter"] := Getter
		AssertEqual("refused", Read(Item), "a reader is a name")
	}
}
Test("parent captions: a numbered caption excludes every other caption source",
	() => _MMPC_With(_MMPC_Numbered))

_MMPC_Policy() {
	Platforms(Value) => Map("ahk", Value, "hs", Value, "linux", Value)
	return Map("value_getter", "total", "present_getter", "present", "visibility", Platforms("always"),
		"style", Platforms("decimal"), "format", "%s (%s)", "maximum", 100)
}

_MMPC_Counted(Policy) {
	return Map("type", "group", "id", "g", "i18n", "k.title", "caption_count_policy", Policy)
}

_MMPC_PolicyShape(Root) {
	AssertTrue(_MR_TranslatedCountPolicy(_MMPC_Counted(_MMPC_Policy())) is Map)
	for Field in ["id", "i18n"] {
		Item := _MMPC_Counted(_MMPC_Policy()), Item[Field] := 5
		AssertEqual(0, _MR_TranslatedCountPolicy(Item), Field . " is text")
	}
	AssertEqual(0, _MR_TranslatedCountPolicy(_MMPC_Counted(_MMXC_Derived(_MMPC_Policy()))), "a plain policy")
	for Field in ["visibility", "style"] {
		Policy := _MMPC_Policy(), Policy[Field] := _MMXC_Derived(Policy[Field])
		AssertEqual(0, _MR_TranslatedCountPolicy(_MMPC_Counted(Policy)), "a plain " . Field)
	}
}
Test("parent captions: a count policy is a plain declaration", () => _MMPC_With(_MMPC_PolicyShape))

_MMPC_CountTitle(Root) {
	global _I18nCache
	Getters := Map("total", () => 2, "present", () => 1)
	Item := _MMPC_Counted(_MMPC_Policy())
	Read() {
		Caption := "kept"
		Accepted := _MR_ReadTranslatedCountCaption(Item, Getters, &Caption)
		return Accepted ? Caption : "refused " . Accepted
	}
	AssertEqual("Title (2)", Read())
	for Title in ["", "a`tb", 5] {
		_I18nCache["k.title"] := Title
		AssertEqual("refused 0", Read())
	}
	_I18nCache.Delete("k.title")
	AssertEqual("refused 0", Read(), "an untranslated title")
}
Test("parent captions: a counted caption needs a translated title", () => _MMPC_With(_MMPC_CountTitle))

; Every way one reader can withdraw either admitted reader while it runs.
_MMPC_CountMoves(Root) {
	Item := _MMPC_Counted(_MMPC_Policy())
	for During in ["total", "present"] {
		for Target in ["total", "present"] {
			for Way in ["replaced", "rewrapped"] {
				Calls := {N: 0}, Getters := Map(), Owners := Map()
				Move := ((G, O, T, W) => () => W == "replaced" ? G[T] := () => 1
					: O[T].DefineProp("Call", {Call: (*) => 1}))(Getters, Owners, Target, Way)
				Owners["total"] := ((M, D) => () => (D == "total" ? M() : 0, 2))(Move, During)
				Owners["present"] := ((M, D, C) => () => (C.N += 1, D == "present" ? M() : 0, 1))(Move, During, Calls)
				Getters["total"] := Owners["total"], Getters["present"] := Owners["present"]
				Answer := _MR_ReadTranslatedCountCaption(Item, Getters, &Caption)
				Why := During . " leaves " . Target . " " . Way
				AssertEqual(0, Answer, Why)
				AssertEqual(During == "total" ? 0 : 1, Calls.N, Why)
			}
		}
	}
}
Test("parent captions: a reader that withdraws a reader publishes no count",
	() => _MMPC_With(_MMPC_CountMoves))

_MMPC_Native(Root) {
	Plain := Map("type", "group", "id", "g", "caption_source", "native", "caption_getter", "n", "unavailable", "hide",
		"caption_count_getter", "c", "caption_count_format", "%s [%s]")
	Getters := Map("n", () => "Name", "c", () => "2", "", () => "3", 5, () => "3")
	Read(Item) => _MR_ReadNativeCaption(Item, Getters, &Caption) ? Caption : "refused"
	AssertEqual("Name [2]", Read(Plain))
	for Pair in [["caption_getter", ""], ["caption_getter", 5], ["caption_count_getter", ""],
		["caption_count_getter", 5], ["caption_count_getter", "absent"], ["caption_count_format", 5],
		["caption_count_format", "%s`t%s"], ["type", "check"]] {
		Item := Plain.Clone(), Item[Pair[1]] := Pair[2]
		AssertEqual("refused", Read(Item), Pair[1] . " " . Pair[2])
	}
}
Test("parent captions: a native record caption needs both of its readers", () => _MMPC_With(_MMPC_Native))

_MMPC_Vectors(Root) {
	Plain := Map("type", "label", "id", "a", "i18n", "k.value", "caption_getters", ["n"])
	Getters := Map("n", () => "x", "", () => "x")
	AssertEqual(1, _MR_ReadCaptionValues(Plain, Getters, &Caption))
	for Field in ["i18n", "id"] {
		Item := Plain.Clone(), Item[Field] := 5
		AssertEqual(0, _MR_CaptionVectorMetadata(Item, Getters), Field . " is text")
	}
	Item := Plain.Clone(), Item["caption_getters"] := [""]
	AssertEqual(0, _MR_ReadCaptionValues(Item, Getters, &Caption), "a reader is a name")
}
Test("parent captions: a value vector needs named readers and text fields", () => _MMPC_With(_MMPC_Vectors))
