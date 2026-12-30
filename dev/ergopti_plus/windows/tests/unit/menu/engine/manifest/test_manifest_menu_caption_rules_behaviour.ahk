; tests/unit/menu/engine/manifest/test_manifest_menu_caption_rules_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Caption Rule Behaviour Tests
; DESCRIPTION:
; How the manifest renderer builds a caption from native values:
; counts and their platform policy, native names, value vectors, affixes and
; the literal formatters, with the declarations and values each one refuses.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Formatters =======
; =============================
; =============================

_MMCP_Values() {
	AssertTrue(_MR_CaptionValues("%s of %s, 100%%", ["%s", "b"], &Caption))
	AssertEqual("%s of b, 100%", Caption, "values are literal and taken in order")
	AssertFalse(_MR_CaptionValues("%s", ["a", "b"], &Caption), "a value left over")
	AssertFalse(_MR_CaptionValues("%s %s", ["a"], &Caption), "a slot left empty")
	AssertFalse(_MR_CaptionValues("%d", ["a"], &Caption), "an unknown slot")
	AssertFalse(_MR_CaptionValues("%s%", ["a"], &Caption), "a lone percent sign")
	AssertFalse(_MR_CaptionValues("text", [], &Caption), "no value at all")
	AssertFalse(_MR_CaptionValues("%s", [5], &Caption), "a number is no caption text")
	AssertFalse(_MR_CaptionValues(5, ["a"], &Caption))
	AssertFalse(_MR_CaptionValues("%s", "a", &Caption))
}
Test("manifest captions: a value vector fills exactly its slots", _MMCP_Values)

_MMCP_Format() {
	AssertEqual("a 5%s% %d %", _MR_CaptionFormat("a %s%% %d %", "5%s", &HasSlot))
	AssertEqual(true, HasSlot)
	AssertEqual("100%s", _MR_CaptionFormat("100%%s", "x", &HasSlot), "an escaped percent opens no slot")
	AssertEqual(false, HasSlot)
	AssertEqual("", _MR_CaptionFormat("", "x", &HasSlot))
	AssertEqual("xx", _MR_CaptionFormat("%s%s", "x", &HasSlot), "one value fills every slot")
}
Test("manifest captions: a single value fills its slots literally", _MMCP_Format)

_MMCP_Layout() {
	Good := Map("type", "label", "caption_layout", "prefix", "caption_joiner", ": ", "caption_getter", "g")
	AssertTrue(_MR_CaptionLayoutMetadata(Good))
	AssertTrue(_MR_CaptionLayoutMetadata(Map("type", "check")), "a row without an affix has nothing to check")
	for Kind in ["command", "group"] {
		Other := Good.Clone(), Other["type"] := Kind
		AssertTrue(_MR_CaptionLayoutMetadata(Other))
	}
	Suffix := Good.Clone(), Suffix["caption_layout"] := "suffix", Suffix["caption_joiner"] := ""
	AssertTrue(_MR_CaptionLayoutMetadata(Suffix), "an empty joiner is a joiner")
	for Field, Value in Map("type", "check", "caption_layout", "middle", "caption_joiner", "a`tb",
			"caption_getter", "") {
		Bad := Good.Clone(), Bad[Field] := Value
		AssertFalse(_MR_CaptionLayoutMetadata(Bad), "refused for its " . Field)
	}
	for Field in ["caption_layout", "caption_joiner", "caption_getter"] {
		Bad := Good.Clone(), Bad.Delete(Field)
		AssertFalse(_MR_CaptionLayoutMetadata(Bad), "refused without its " . Field)
	}
	Bad := Good.Clone(), Bad["caption_joiner"] := 1
	AssertFalse(_MR_CaptionLayoutMetadata(Bad))
	Bad := Good.Clone(), Bad["caption_joiner"] := "a" . Chr(0x7F)
	AssertFalse(_MR_CaptionLayoutMetadata(Bad))
}
Test("manifest captions: an affix declaration is complete or refused", _MMCP_Layout)





; ================================
; ================================
; ======= 2/ Native Values =======
; ================================
; ================================

_MMCP_Vector(Root) {
	Item := Map("type", "label", "id", "l", "i18n", "k.pair", "caption_getters", ["n", "total"])
	Getters := Map("n", () => "3", "total", () => "10")
	AssertTrue(_MR_ReadCaptionValues(Item, Getters, &Caption))
	AssertEqual("3 of 10", Caption)
	AssertFalse(_MR_ReadCaptionValues(Item, Map("n", () => "3", "total", () => 10), &Caption))
	AssertFalse(_MR_ReadCaptionValues(Item, Map("n", () => "3", "total", _MMRD_Throw), &Caption))
	AssertFalse(_MR_ReadCaptionValues(Item, Map("n", () => "3"), &Caption))
	AssertFalse(_MR_ReadCaptionValues(Item, Map("n", () => "3", "total", "10"), &Caption))
	AssertFalse(_MR_CaptionVectorMetadata(Item, "getters"))
	AssertTrue(_MR_CaptionVectorMetadata(Item, "getters", false), "another platform's readers are not looked up")
	AssertTrue(_MR_CaptionVectorMetadata(Map("type", "x"), ""), "no vector, nothing to check")
	for Kind in ["command", "check", "group"] {
		Other := Item.Clone(), Other["type"] := Kind
		AssertTrue(_MR_CaptionVectorMetadata(Other, Getters))
	}
	for Field, Value in Map("caption_getter", "n", "caption_source", "native", "caption_layout", "prefix",
			"caption_joiner", " ", "type", "toggle", "id", "", "i18n", "", "caption_getters", []) {
		Bad := Item.Clone(), Bad[Field] := Value
		AssertFalse(_MR_CaptionVectorMetadata(Bad, Getters), "refused for its " . Field)
	}
	for Names in ["n", ["n", ""], ["n", 1], ["n", , "total"]] {
		Bad := Item.Clone(), Bad["caption_getters"] := Names
		AssertFalse(_MR_CaptionVectorMetadata(Bad, Getters), "a malformed reader list")
		AssertFalse(_MR_CaptionVectorMetadata(Bad, Getters, false))
	}
}
Test("manifest captions: several native values fill one translated caption",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMCP_Vector))

_MMCP_Native(Root) {
	Item := Map("type", "group", "id", "g", "caption_source", "native", "unavailable", "hide", "caption_getter", "name")
	Getters := Map("name", () => "R&D %s", "count", () => "12")
	AssertTrue(_MR_ReadNativeCaption(Item, Getters, &Caption))
	AssertEqual("R&D %s", Caption)
	for Value in ["", 5, "a`nb"]
		AssertFalse(_MR_ReadNativeCaption(Item, Map("name", ((V) => () => V)(Value)), &Caption), "an unusable name")
	AssertFalse(_MR_ReadNativeCaption(Item, Map("name", _MMRD_Throw), &Caption))
	AssertFalse(_MR_ReadNativeCaption(Item, Map(), &Caption))
	AssertFalse(_MR_ReadNativeCaption(Item, "getters", &Caption))
	for Field, Value in Map("caption_source", "other", "type", "label", "i18n", "k", "caption_getters", [],
			"caption_layout", "prefix", "caption_joiner", " ", "label_prefix", "", "reason_key", "r",
			"disabled_reason_key", "r", "unavailable", "grey", "caption_getter", "") {
		Bad := Item.Clone(), Bad[Field] := Value
		AssertFalse(_MR_ReadNativeCaption(Bad, Getters, &Caption), "refused for its " . Field)
	}
	Check := Item.Clone(), Check["type"] := "check"
	AssertTrue(_MR_ReadNativeCaption(Check, Getters, &Caption), "a check row may carry a native name")
	Item["caption_count_getter"] := "count", Item["caption_count_format"] := "%s (%s)"
	AssertTrue(_MR_ReadNativeCaption(Item, Getters, &Caption))
	AssertEqual("R&D %s (12)", Caption)
	Check["caption_count_getter"] := "count", Check["caption_count_format"] := "%s (%s)"
	AssertFalse(_MR_ReadNativeCaption(Check, Getters, &Caption), "only a parent counts its rows")
	for Field in ["caption_count_getter", "caption_count_format"] {
		Bad := Item.Clone(), Bad.Delete(Field)
		AssertFalse(_MR_ReadNativeCaption(Bad, Getters, &Caption), "a count needs its " . Field)
	}
	for Value in ["", 12, "1`n"] {
		Getters["count"] := ((V) => () => V)(Value)
		AssertFalse(_MR_ReadNativeCaption(Item, Getters, &Caption), "an unusable count")
	}
	Getters["count"] := _MMRD_Throw
	AssertFalse(_MR_ReadNativeCaption(Item, Getters, &Caption))
}
Test("manifest captions: a native name is literal text with an optional count",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMCP_Native))

_MMCP_Numbered(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Getters := Map("n", () => "{1}")
	AssertTrue(_MR_ReadNumberedCaption(Item, Getters, &Caption))
	AssertEqual("No {1}", Caption, "the value is not interpreted again")
	for Field, Value in Map("type", "check", "id", "", "i18n", "", "reason_key", "r", "disabled_reason_key", "r",
			"caption_joiner", "", "caption_getter", "") {
		Bad := Item.Clone(), Bad[Field] := Value
		AssertFalse(_MR_ReadNumberedCaption(Bad, Getters, &Caption), "refused for its " . Field)
	}
	Bad := Item.Clone(), Bad["i18n"] := "k.absent.{1}"
	AssertFalse(_MR_ReadNumberedCaption(Bad, Getters, &Caption), "a raw key is no translation")
	AssertFalse(_MR_ReadNumberedCaption(Item, "getters", &Caption))
}
Test("manifest captions: a numbered caption belongs to a plain command or parent",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMCP_Numbered))





; =========================
; =========================
; ======= 3/ Counts =======
; =========================
; =========================

_MMCP_Policy() {
	return Map("value_getter", "total", "present_getter", "present", "format", "%s (%s)", "maximum", 1234567,
		"visibility", Map("ahk", "available", "hs", "always", "linux", "positive"),
		"style", Map("ahk", "space", "hs", "decimal", "linux", "decimal"))
}

_MMCP_CountItem() {
	return Map("type", "group", "id", "g", "i18n", "k.title", "caption_count_policy", _MMCP_Policy())
}

_MMCP_PolicyRefusals() {
	Item := _MMCP_CountItem()
	AssertTrue(_MR_TranslatedCountPolicy(Item) == Item["caption_count_policy"], "the admitted policy is handed back")
	for Field, Value in Map("type", "command", "id", "", "i18n", "", "caption_getter", "x", "label_prefix", "",
			"caption_format", "numbered", "caption_count_policy", 1) {
		Bad := _MMCP_CountItem(), Bad[Field] := Value
		AssertFalse(_MR_TranslatedCountPolicy(Bad), "refused for the row's " . Field)
	}
	for Case_ in [["value_getter", ""], ["present_getter", 5], ["maximum", -1], ["maximum", 2 ** 53], ["maximum", 1.5],
			["maximum", "10"], ["format", "%s"], ["format", "%s`n%s"], ["format", 5], ["visibility", 1], ["style", Map()]] {
		Bad := _MMCP_CountItem(), Bad["caption_count_policy"][Case_[1]] := Case_[2]
		AssertFalse(_MR_TranslatedCountPolicy(Bad), "refused for the policy's " . Case_[1])
	}
	for Limit in [0, 2 ** 53 - 1, 12.0] {
		Edge := _MMCP_CountItem(), Edge["caption_count_policy"]["maximum"] := Limit
		AssertTrue(_MR_TranslatedCountPolicy(Edge) is Map, "a whole maximum in range is admitted")
	}
	for Case_ in [["visibility", "sometimes"], ["style", "comma"]] {
		for Platform in ["ahk", "hs", "linux"] {
			Bad := _MMCP_CountItem(), Bad["caption_count_policy"][Case_[1]][Platform] := Case_[2]
			AssertFalse(_MR_TranslatedCountPolicy(Bad), "every platform names a known " . Case_[1])
		}
	}
	Bad := _MMCP_CountItem(), Styles := Bad["caption_count_policy"]["style"]
	Styles.Delete("linux"), Styles["bsd"] := "space"
	AssertFalse(_MR_TranslatedCountPolicy(Bad), "the three platforms, no other")
	Bad := _MMCP_CountItem(), Bad["caption_count_policy"].Delete("format"), Bad["caption_count_policy"]["extra"] := 1
	AssertFalse(_MR_TranslatedCountPolicy(Bad), "an unknown field cannot stand for a missing one")
	Bad := _MMCP_CountItem(), Bad["caption_count_policy"]["extra"] := 1
	AssertFalse(_MR_TranslatedCountPolicy(Bad))
	Bad := _MMCP_CountItem(), Bad["caption_count_policy"].Owner := 1
	AssertFalse(_MR_TranslatedCountPolicy(Bad), "a policy is plain data")
	Bad := _MMCP_CountItem(), Bad["caption_count_policy"]["style"].Owner := 1
	AssertFalse(_MR_TranslatedCountPolicy(Bad))
}
Test("manifest captions: a count policy is complete, bounded and plain", _MMCP_PolicyRefusals)

_MMCP_Counts(Root) {
	Item := _MMCP_CountItem(), Policy := Item["caption_count_policy"], State := {Total: 0, Present: 1}
	Getters := Map("total", () => State.Total, "present", () => State.Present)
	Read(Total, Present) {
		State.Total := Total, State.Present := Present, Caption := "unset"
		return _MR_ReadTranslatedCountCaption(Item, Getters, &Caption) ? Caption : "refused"
	}
	AssertEqual("Title (0)", Read(0, 1))
	AssertEqual("Title (999)", Read(999, 1), "three digits need no space")
	AssertEqual("Title (1 000)", Read(1000, 1))
	AssertEqual("Title (12 345)", Read(12345.0, 1))
	AssertEqual("Title (1 234 567)", Read(1234567, 1), "the maximum itself is shown")
	AssertEqual("refused", Read(1234568, 1))
	AssertEqual("refused", Read(-1, 1))
	AssertEqual("refused", Read(1.5, 1))
	AssertEqual("refused", Read("5", 1), "digits as text are no count")
	AssertEqual("refused", Read(5, 2))
	AssertEqual("refused", Read(5, "1"))
	AssertEqual("Title", Read(5, 0), "an unavailable count is left out")
	Policy["visibility"]["ahk"] := "positive"
	AssertEqual("Title", Read(0, 1))
	AssertEqual("Title", Read(5, 0))
	AssertEqual("Title (1)", Read(1, 1))
	Policy["visibility"]["ahk"] := "always"
	AssertEqual("Title (5)", Read(5, 0))
	Policy["style"]["ahk"] := "decimal"
	AssertEqual("Title (1234567)", Read(1234567, 0))
	Item["i18n"] := "k.absent"
	AssertEqual("refused", Read(5, 1), "a raw key is no title")
	Item["i18n"] := "k.title"
	Getters["present"] := _MMRD_Throw
	AssertEqual("refused", Read(5, 1))
	Getters["present"] := "text"
	AssertEqual("refused", Read(5, 1))
	Getters["present"] := () => 1
	ReplaceSibling() {
		Getters["present"] := () => 1
		return 5
	}
	Getters["total"] := ReplaceSibling
	AssertEqual("refused", Read(5, 1), "a reader replacing its sibling is refused")
	Getters.Delete("total")
	AssertEqual("refused", Read(5, 1))
	AssertFalse(_MR_ReadTranslatedCountCaption(Item, "getters", &Caption))
}
Test("manifest captions: a count is shown, grouped and bounded by its policy",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMCP_Counts))


; A surrogate pair is one character; a half of one, or a control, is none.
_MMCR_Unicode() {
	Pair := Chr(0x1F600)
	AssertTrue(_MR_PlainUnicodeCaption(""))
	AssertTrue(_MR_PlainUnicodeCaption("a" . Pair), "a pair ending the caption")
	AssertTrue(_MR_PlainUnicodeCaption(Pair . "a"), "a pair before a letter")
	AssertTrue(_MR_PlainUnicodeCaption(Chr(0x20) . Chr(0x7E) . Chr(0x80) . Chr(0xD7FF) . Chr(0xE000)))
	High := Chr(0xD83D), Low := Chr(0xDE00)
	for Bad in [High, "a" . High, High . "a", High . High, Low, "a" . Low, Low . High, "a`n", Chr(0x1F), Chr(0x7F), 5]
		AssertFalse(_MR_PlainUnicodeCaption(Bad), "refused unit " . A_Index)
}
Test("manifest captions: a caption holds whole characters and no control", _MMCR_Unicode)

_MMCR_Prefix() {
	Item := Map("type", "command", "id", "c", "i18n", "k.a", "label_prefix", "> ")
	AssertTrue(_MR_CommandLiteralPrefix(Item, &Prefix))
	AssertEqual("> ", Prefix)
	AssertTrue(_MR_CommandLiteralPrefix(Map("type", "label"), &Prefix))
	AssertEqual("", Prefix, "a row without a prefix")
	AssertFalse(_MR_CommandLiteralPrefix("row", &Prefix))
	for Field, Value in Map("type", "check", "id", "", "i18n", "", "label_prefix", "a`tb") {
		Bad := Item.Clone(), Bad[Field] := Value
		AssertFalse(_MR_CommandLiteralPrefix(Bad, &Prefix), Field)
	}
	for Field in ["id", "i18n", "label_prefix"] {
		Bad := Item.Clone(), Bad[Field] := 5
		AssertFalse(_MR_CommandLiteralPrefix(Bad, &Prefix), Field . " is not text")
	}
}
Test("manifest captions: only a complete command row takes a literal prefix", _MMCR_Prefix)
