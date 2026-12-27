; tests/unit/menu/engine/manifest/test_manifest_menu_row_identity_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Row Identity Behavior Tests
; DESCRIPTION:
; Every drawn row stays its own native item with its own literal caption: twin
; declarations, captions Windows merges, surrogate pairs, replay identities, and
; the grayed or refused commands a declaration asks for.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Native Item Names =======
; ====================================
; ====================================

; The case variants of one four-letter caption: Windows names them all one item.
_MMRI_Variants(Count) {
	Rows := []
	loop Count {
		Bits := A_Index - 1, Label := ""
		for Position, Letter in ["a", "b", "c", "d"]
			Label .= (Bits >> (Position - 1)) & 1 ? StrUpper(Letter) : Letter
		Rows.Push(Map("label", Label))
	}
	return Rows
}

_MMRI_Distinct() {
	Rows := _MR_NativeDistinctRows(_MMRI_Variants(9))
	Target := Menu()
	for Row in Rows
		Target.Add(Row["label"], (*) => 0)
	AssertEqual(9, TrayMenuItemCount(Target), "nine merged captions stay nine items")
	AssertEqual("abcd", Rows[1]["label"])
	AssertEqual("Abcd" . Chr(0x200B), Rows[2]["label"])
	Thrown := ""
	try _MR_NativeDistinctRows(_MMRI_Variants(10))
	catch as Failure
		Thrown := Failure.Message
	AssertEqual("Menu caption 'AbcD' cannot be made a distinct native item", Thrown)
}
Test("row identity: eight merged captions are told apart, a ninth is refused", _MMRI_Distinct)

_MMRI_Untouched() {
	Rows := [Map("separator", 1), "text", Map("label", ""), Map("label", 5), Map("action", 1), Map("label", "Same"),
		Map("label", "Same")]
	Result := _MR_NativeDistinctRows(Rows)
	AssertEqual(Rows.Length, Result.Length)
	for Position, Row in Rows
		AssertTrue(Result[Position] == Row, "row " . Position . " is passed through as it is")
}
Test("row identity: rows without a caption of their own pass through", _MMRI_Untouched)

_MMRI_CaseTwins(Root) {
	Target := Menu(), Commands := Map("c", (*) => 0)
	Root["first"] := [Map("type", "command", "id", "c", "i18n", "k.upper")]
	Root["second"] := [Map("type", "command", "id", "c", "i18n", "k.lower")]
	MenuRenderer_Build("first", "Cat", Map(), , , Commands, , Target)
	_MR_RenderCommand(Target, Root["second"][1], "second", Commands, Map())
	AssertEqual("Alpha|alpha" . Chr(0x200B) . "|", _MMFX_Native(Target), "a later declaration keeps its own row")
}
_MMRI_Twins(Root) {
	Target := Menu(), Commands := Map("c", (*) => 0, "bc", (*) => 0)
	Root["ab"] := [Map("type", "command", "id", "c", "i18n", "k.title")]
	Root["a"] := [Map("type", "command", "id", "bc", "i18n", "k.title")]
	_MR_RenderCommand(Target, Root["ab"][1], "ab", Commands, Map())
	_MR_RenderCommand(Target, Root["a"][1], "a", Commands, Map())
	AssertEqual("Title|Title" . Chr(0x200B) . "|", _MMFX_Native(Target), "menu and id are told apart")
	; Enough other menus to make the owner forget the destroyed ones.
	Root["ab"][1]["i18n"] := "k.a"
	loop MR_NATIVE_NAME_PRUNE_AT + 1
		_MR_RenderCommand(Menu(), Root["ab"][1], "ab", Commands, Map())
	Root["a"].Push(Map("type", "command", "id", "d", "i18n", "k.title"))
	_MR_RenderCommand(Target, Root["a"][2], "a", Map("d", (*) => 0), Map())
	Wide := Chr(0x200B)
	AssertEqual("Title|Title" . Wide . "|Title" . Wide . Wide . "|", _MMFX_Native(Target),
		"a live menu keeps its twins after the destroyed ones are forgotten")
}
_MMRI_WithStrings(Body) {
	Strings := _MMFX_Strings()
	Strings["k.upper"] := "Alpha", Strings["k.lower"] := "alpha"
	_MMFX_With(Map(), Strings, Body)
}
Test("row identity: captions differing by case are two rows", () => _MMRI_WithStrings(_MMRI_CaseTwins))
Test("row identity: two declarations sharing a caption are two rows", () => _MMRI_WithStrings(_MMRI_Twins))

_MMRI_Unicode() {
	Pair := Chr(0x10000)
	for Caption in [Pair, Chr(0x10FC00), Chr(0x10FFFF), "a" . Pair . "b", Pair . Pair]
		AssertEqual(1, _MR_PlainUnicodeCaption(Caption), "a whole surrogate pair is one character")
	for Caption in [Chr(0xD800), Chr(0xDBFF), "a" . Chr(0xDBFF), Chr(0xD800) . "a", Chr(0xD800) . Chr(0xE000),
		Chr(0xDBFF) . Chr(0xDBFF), Chr(0xDC00), Chr(0xDFFF), Pair . "`n", "a`t", Chr(0x7F), 5]
		AssertEqual(0, _MR_PlainUnicodeCaption(Caption), "a lone surrogate or a control character")
}
Test("row identity: a caption is well-formed Unicode without control characters", _MMRI_Unicode)

_MMRI_Replay() {
	AssertEqual("1:m1:r7:command6:String0:", _MR_ReplayIdentity("m", "r", "command", ""))
	AssertEqual("1:m1:r7:command7:Integer1:5", _MR_ReplayIdentity("m", "r", , 5))
	Thrown := ""
	try _MR_ReplayIdentity("m", "r", "choice", Map())
	catch TypeError as Failure
		Thrown := Failure.Message
	AssertEqual("A menu replay choice requires a scalar value.", Thrown)
	for Parts in [["", "r", "k"], ["m", "", "k"], ["m", "r", ""], [5, "r", "k"]] {
		Thrown := ""
		try _MR_ReplayIdentity(Parts*)
		catch ValueError as Failure
			Thrown := Failure.Message
		AssertEqual("A menu replay identity requires nonempty canonical parts.", Thrown)
	}
}
Test("row identity: a replay identity keeps canonical parts", _MMRI_Replay)





; =======================================
; =======================================
; ======= 2/ Commands And Graying =======
; =======================================
; =======================================

_MMRI_Answers(Root) {
	global _MenuItemRefGreyedReasons
	Commands := Map("c", (*) => 0)
	Row(Item, Getters) {
		Root["m"] := [Item]
		return MenuRenderer_CommandRow("m", "c", Commands, Getters)
	}
	Plain(Extra*) => Map("type", "command", "id", "c", "i18n", "k.title", Extra*)
	AssertEqual(0, Row(Map("type", "command", "id", "c"), Map()), "no caption at all")
	AssertEqual(0, Row(Plain("caption_format", "numbered", "caption_getter", "n"), Map()), "an unread number")
	AssertEqual(0, Row(Map("type", "command", "id", "c", "caption_source", "native", "caption_getter", "n",
		"unavailable", "hide"), Map()), "an unread native caption")
	AssertEqual(0, Row(Plain("caption_layout", "prefix", "caption_joiner", ": ", "caption_getter", "n"), Map()),
		"an unread explicit caption")
	Reasoned := Plain("disabled_reason_key", "k.why", "disabled_when", ["ready"])
	Row(Reasoned, Map("ready", () => 1))
	AssertEqual(0, _MenuItemRefGreyedReasons.Count, "an enabled row records no reason")
	Greyed := Row(Plain("disabled_when", ["ready"], "label_prefix", "> "), Map("ready", () => 0))
	AssertEqual("> Title", Greyed["label"])
	AssertTrue(Greyed.Has("action"), "a row grayed without a reason keeps its command")
	AssertEqual(1, Greyed["disabled"])
	AssertEqual(0, _MenuItemRefGreyedReasons.Count)
}
Test("row identity: a command answers its row or zero", () => _MMFX_With(Map(), _MMFX_Strings(), _MMRI_Answers))

_MMRI_Render(Root) {
	Commands := Map("c", (*) => 0), Target := Menu()
	Item := Map("type", "command", "id", "c", "i18n", "k.title")
	AssertEqual(1, _MR_RenderCommand(Target, Item, "undeclared", Commands, Map()), "a plain command needs no cohort")
	Derived := MMXCMap()
	for Key, Value in Item
		Derived[Key] := Value
	Tagged := Item.Clone(), Tagged.Extra := 1
	for Bad in [Derived, Tagged, "item"]
		AssertEqual("0", String(_MR_RenderCommand(Target, Bad, "m", Commands, Map())), "not a plain record")
	Numbered := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered",
		"caption_getter", "n")
	Root["m"] := [Numbered]
	Getters := Map("n", () => "4")
	AssertEqual(1, _MR_RenderCommand(Target, Numbered, "m", Commands, Getters))
	for Owner in [_MR_NumberedCommandCohort, _MR_NumberedCommandCurrent]
		_MMXC_Rewrapped(Owner, () => AssertEqual("0", String(_MR_RenderCommand(Target, Numbered, "m", Commands, Getters))))
	Taken := () => "4"
	_MMXC_Rewrapped(Taken, () => AssertEqual("0",
		String(_MR_RenderCommand(Target, Numbered, "m", Commands, Map("n", Taken)))))
	AssertEqual("Title/g|No 4|", _MMFX_Native(Target), "an undeclared row reads as disabled")
}
Test("row identity: a command draws one row or counts zero",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRI_Render))

_MMRI_GreyedCaptions(Root) {
	Commands := Map("c", (*) => 0)
	Getters := Map("ready", () => 0, "n", () => "7")
	Drawn(Extra*) {
		Target := Menu()
		Item := Map("type", "command", "id", "c", "disabled_when", ["ready"], "disabled_reason_key", "k.why", Extra*)
		Root["m"] := [Item]
		AssertEqual(1, _MR_RenderCommand(Target, Item, "m", Commands, Getters))
		return _MMFX_Native(Target)
	}
	AssertEqual("> Title — Paused/g|", Drawn("i18n", "k.title", "label_prefix", "> "))
	AssertEqual("Value 7 — Paused/g|", Drawn("i18n", "k.value", "caption_getters", ["n"]))
	AssertEqual("7: Title — Paused/g|", Drawn("i18n", "k.title", "caption_getter", "n", "caption_layout", "suffix",
		"caption_joiner", ": "))
}
Test("row identity: a grayed command keeps its composed caption",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMRI_GreyedCaptions))
