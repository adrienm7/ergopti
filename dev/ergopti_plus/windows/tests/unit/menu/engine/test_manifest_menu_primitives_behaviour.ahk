; tests/unit/menu/engine/test_manifest_menu_primitives_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Primitive Behaviour Tests
; DESCRIPTION:
; The small decisions of menu/engine/manifest_menu.ahk: which platforms a row
; is for, the replay identity, captions, native-distinct names, separator
; normalisation and the greyed reason a row shows.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMMP_Platforms() {
	AssertTrue(_MR_IsForPlatform(Map(), "ahk"), "no restriction means everywhere")
	AssertTrue(_MR_IsForPlatform(Map("platforms", "ahk"), "linux"), "a non-list restriction is ignored")
	AssertTrue(_MR_IsForPlatform("text", "ahk"))
	Entry := Map("platforms", ["hs", "linux"])
	AssertTrue(_MR_IsForPlatform(Entry, "linux"))
	AssertFalse(_MR_IsForPlatform(Entry, "ahk"))
	AssertFalse(_MR_IsForAhk(Entry))
	AssertTrue(_MR_IsForAhk(Map("platforms", ["hs", "ahk"])))
	AssertEqual("v", _MR_Get(Map("k", "v"), "k", "d"))
	AssertEqual("d", _MR_Get(Map("k", "v"), "z", "d"))
	AssertEqual("d", _MR_Get([], "k", "d"))
}
Test("manifest menu: platform visibility and safe reads", _TMMP_Platforms)

_TMMP_Identity() {
	AssertEqual("4:menu3:row7:command", _MR_ReplayIdentity("menu", "row"), "length-prefixed parts")
	AssertEqual("4:menu3:row6:choice6:String2:de", _MR_ReplayIdentity("menu", "row", "choice", "de"))
	AssertTrue(_MR_ReplayIdentity("menu", "row", "choice", 1) != _MR_ReplayIdentity("menu", "row", "choice", "1"),
		"a number and its text are different choices")
	AssertEqual("4:menu3:row6:choice6:String0:", _MR_ReplayIdentity("menu", "row", "choice", ""),
		"an empty choice value is a value")
	AssertTrue(_MR_ReplayIdentity("ab", "c") != _MR_ReplayIdentity("a", "bc"), "parts cannot run into one another")
	AssertThrows(() => _MR_ReplayIdentity("", "row"))
	AssertThrows(() => _MR_ReplayIdentity("menu", ""))
	AssertThrows(() => _MR_ReplayIdentity("menu", "row", ""))
	AssertThrows(() => _MR_ReplayIdentity("menu", "row", "choice", Map()))
}
Test("manifest menu: a replay identity is unambiguous and typed", _TMMP_Identity)

_TMMP_FreeNumber() {
	AssertEqual("3", _MR_FormatFreeNumber(3))
	AssertEqual("3", _MR_FormatFreeNumber(3.0))
	AssertEqual("100", _MR_FormatFreeNumber(100.0), "an integral value keeps its zeros")
	AssertEqual("0.5", _MR_FormatFreeNumber(0.5))
	AssertEqual("10.25", _MR_FormatFreeNumber(10.25))
	AssertEqual("0.333333", _MR_FormatFreeNumber(1 / 3), "six decimals at most")
}
Test("manifest menu: free numbers are spelled with their shortest decimals", _TMMP_FreeNumber)

_TMMP_ReasonHead() {
	AssertEqual("Raison", _MR_ReasonHead("Raison : détail"))
	AssertEqual("理由", _MR_ReasonHead("理由：詳細"))
	AssertEqual("a", _MR_ReasonHead("a：b:c"), "the earliest colon of either kind wins")
	AssertEqual("a", _MR_ReasonHead("a:b：c"))
	AssertEqual("no colon", _MR_ReasonHead("  no colon "))
}
Test("manifest menu: a greyed reason keeps its text before the first colon", _TMMP_ReasonHead)

_TMMP_DisabledReason() {
	Plain := Map("disabled_reason_key", "base")
	AssertEqual(1, _MR_DisabledReason(Plain, "m", Map(), &Key))
	AssertEqual("base", Key)
	Cased := Map("id", "r", "disabled_reason_key", "base", "disabled_reasons",
		[Map("when", "first", "reason_key", "one"), Map("when", "second", "reason_key", "two")])
	Getters := Map("first", () => false, "second", () => true)
	AssertEqual(1, _MR_DisabledReason(Cased, "m", Getters, &Key))
	AssertEqual("two", Key, "the first true case names the reason")
	Getters["first"] := () => true
	_MR_DisabledReason(Cased, "m", Getters, &Key)
	AssertEqual("one", Key)
	Getters["first"] := () => "yes"
	Getters["second"] := () => 0
	_MR_DisabledReason(Cased, "m", Getters, &Key)
	AssertEqual("base", Key, "only a real true counts")
	AssertEqual(0, _MR_DisabledReason(Cased, "m", Map("first", () => false), &Key), "a missing getter refuses")
	AssertEqual(0, _MR_DisabledReason(Map("disabled_reason_key", "b", "disabled_reasons", []), "m", Map(), &Key),
		"an empty case list is malformed")
	AssertEqual(0, _MR_DisabledReason(Map("disabled_reasons", [Map("when", "a", "reason_key", "r")]), "m",
		Map("a", () => true), &Key), "cases need a default reason")
	AssertEqual(0, _MR_DisabledReason(Map("disabled_reason_key", "b", "disabled_reasons",
		[Map("when", "a")]), "m", Map("a", () => true), &Key), "a case needs its reason key")
}
Test("manifest menu: a greyed row names the first reason whose state holds", _TMMP_DisabledReason)

_TMMP_Unicode() {
	AssertTrue(_MR_PlainUnicodeCaption("abc é"))
	AssertTrue(_MR_PlainUnicodeCaption("x" . Chr(0x1F600)), "a surrogate pair")
	AssertFalse(_MR_PlainUnicodeCaption("a`tb"))
	AssertFalse(_MR_PlainUnicodeCaption("a" . Chr(0x1F)))
	AssertFalse(_MR_PlainUnicodeCaption("a" . Chr(0x7F)))
	AssertTrue(_MR_PlainUnicodeCaption(" "), "a space is printable")
	AssertFalse(_MR_PlainUnicodeCaption("a" . Chr(0xD800)), "a lone high surrogate")
	AssertFalse(_MR_PlainUnicodeCaption(Chr(0xD800) . "a"))
	AssertFalse(_MR_PlainUnicodeCaption(Chr(0xDC00)), "a lone low surrogate")
	AssertFalse(_MR_PlainUnicodeCaption(5))
}
Test("manifest menu: a literal caption refuses control and lone surrogate units", _TMMP_Unicode)

_TMMP_Prefix() {
	Base := Map("type", "command", "id", "c", "i18n", "k")
	AssertTrue(_MR_CommandLiteralPrefix(Base, &Prefix))
	AssertEqual("", Prefix, "no prefix is fine")
	Base["label_prefix"] := "> "
	AssertTrue(_MR_CommandLiteralPrefix(Base, &Prefix))
	AssertEqual("> ", Prefix)
	for Key, Value in Map("type", "toggle", "id", "", "i18n", "") {
		Bad := Base.Clone(), Bad[Key] := Value
		AssertFalse(_MR_CommandLiteralPrefix(Bad, &Prefix), "a prefix needs a named command: " . Key)
	}
	Base["label_prefix"] := "a`n"
	AssertFalse(_MR_CommandLiteralPrefix(Base, &Prefix))
	AssertFalse(_MR_CommandLiteralPrefix("x", &Prefix))
}
Test("manifest menu: a literal command prefix is accepted only on a declared command", _TMMP_Prefix)

_TMMP_Distinct() {
	ZeroWidth := Chr(0x200B)
	Rows := [Map("label", "Layout"), Map("separator", true), Map("label", "Layout" . Chr(0x2795)),
		Map("label", "Layout"), Map("label", ""), "text"]
	Result := _MR_NativeDistinctRows(Rows)
	AssertEqual(Rows.Length, Result.Length)
	AssertEqual("Layout", Result[1]["label"])
	AssertEqual("Layout" . Chr(0x2795) . ZeroWidth, Result[3]["label"], "a merging twin is made distinct")
	AssertEqual("Layout" . Chr(0x2795), Rows[3]["label"], "the provider's row is left untouched")
	AssertEqual("Layout", Result[4]["label"], "the same caption again updates in place")
	AssertEqual("", Result[5]["label"])
	AssertEqual("text", Result[6])
	Other := _MR_NativeDistinctRows([Map("label", "A"), Map("label", "B")])
	AssertEqual("B", Other[2]["label"], "different captions are left alone")
	AssertEqual("x", _MR_NativeDistinctRows("x"))
}
Test("manifest menu: rows the native comparison merges get their own item", _TMMP_Distinct)

_TMMP_Twins() {
	Target := Menu()
	First := _MR_DeclaredTwinLabel(Target, "m/a", "Colour")
	AssertEqual("Colour", First)
	Target.Add(First, (*) => 0)
	AssertEqual("Colour", _MR_DeclaredTwinLabel(Target, "m/a", "Colour"), "the same row updates in place")
	Second := _MR_DeclaredTwinLabel(Target, "m/b", "Colour")
	AssertEqual("Colour" . Chr(0x200B), Second, "another declared row reads the same but is its own item")
	Target.Add(Second, (*) => 0)
	AssertEqual("Colour" . Chr(0x200B) . Chr(0x200B), _MR_DeclaredTwinLabel(Target, "m/c", "Colour"))
	Target.Delete()
	AssertEqual("Colour", _MR_DeclaredTwinLabel(Target, "m/d", "Colour"), "an emptied menu earns no suffix")
}
Test("manifest menu: two declared rows with one caption stay two native items", _TMMP_Twins)

_TMMP_Holds() {
	Target := Menu()
	Target.Add("Hello", (*) => 0)
	AssertTrue(_MR_MenuHoldsCaption(Target, "hello"), "captions compare without case")
	AssertFalse(_MR_MenuHoldsCaption(Target, "hell"))
}
Test("manifest menu: a held caption is found without regard to case", _TMMP_Holds)

_TMMP_Separators() {
	Target := Menu()
	Target.Add()
	Target.Add("a", (*) => 0)
	Target.Add(), Target.Add(), Target.Add()
	Target.Add("b", (*) => 0)
	Target.Add()
	_MR_NormalizeSeparators(Target)
	AssertEqual(3, TrayMenuItemCount(Target))
	AssertEqual("a", TrayMenuItemCaption(Target, 0))
	AssertTrue(TrayMenuIsSeparatorAt(Target, 1))
	AssertEqual("b", TrayMenuItemCaption(Target, 2))
	Only := Menu()
	Only.Add(), Only.Add()
	_MR_NormalizeSeparators(Only)
	AssertEqual(0, TrayMenuItemCount(Only), "a menu of separators alone becomes empty")
}
Test("manifest menu: leading, doubled and trailing separators are removed", _TMMP_Separators)

_TMMP_Explicit() {
	Item := Map("id", "r", "type", "label", "i18n", "some.key", "caption_getter", "g",
		"caption_layout", "prefix", "caption_joiner", ": ")
	Getters := Map("g", () => "42")
	AssertTrue(_MR_ExplicitCaption(Item, Getters, &Caption, "Count"))
	AssertEqual("Count: 42", Caption)
	Item["caption_layout"] := "suffix"
	AssertTrue(_MR_ExplicitCaption(Item, Getters, &Caption, "Count"))
	AssertEqual("42: Count", Caption)
	AssertFalse(_MR_ExplicitCaption(Item, Map("g", () => 42), &Caption, "Count"), "a number is no caption")
	AssertFalse(_MR_ExplicitCaption(Item, Map(), &Caption, "Count"), "a missing getter refuses")
	AssertFalse(_MR_ExplicitCaption(Item, Getters, &Caption, "some.key"), "an untranslated title refuses")
	AssertFalse(_MR_ExplicitCaption(Item, Getters, &Caption, ""))
	Item["id"] := ""
	AssertFalse(_MR_ExplicitCaption(Item, Getters, &Caption, "Count"), "an unnamed row refuses")
}
Test("manifest menu: an explicit caption joins its value on the declared side", _TMMP_Explicit)

_TMMP_BetweenRows() {
	Saved := MenuRenderer_BetweenRows()
	try {
		Fn := (*) => 0
		AssertTrue(MenuRenderer_BetweenRows(Fn) == Fn)
		AssertTrue(MenuRenderer_BetweenRows() == Fn, "reading keeps the installed call")
		AssertEqual(0, MenuRenderer_BetweenRows(0))
		AssertThrows(() => MenuRenderer_BetweenRows(1))
		AssertThrows(() => MenuRenderer_BetweenRows("x"))
	} finally MenuRenderer_BetweenRows(Saved)
}
Test("manifest menu: the call between rows is installed, read and removed", _TMMP_BetweenRows)

_TMMP_Memo() {
	global _MR_BuildMemoActive
	Saved := _MR_BuildMemoActive
	try {
		_MR_BuildMemoActive := false
		Calls := {N: 0}
		Getter := () => (Calls.N += 1, true)
		_MR_EvaluateDisabledGetter("llm_toggle_ready", Getter)
		_MR_EvaluateDisabledGetter("llm_toggle_ready", Getter)
		AssertEqual(2, Calls.N, "outside a build every call is live")
		Outer := _MR_BuildMemoEnter()
		Inner := _MR_BuildMemoEnter()
		AssertTrue(Outer)
		AssertFalse(Inner, "a nested build shares the outer memo")
		AssertEqual(true, _MR_EvaluateDisabledGetter("llm_toggle_ready", Getter))
		AssertEqual(true, _MR_EvaluateDisabledGetter("llm_toggle_ready", Getter))
		AssertEqual(3, Calls.N, "the costly getter is read once per build")
		_MR_EvaluateDisabledGetter("other_key", Getter)
		_MR_EvaluateDisabledGetter("other_key", Getter)
		AssertEqual(5, Calls.N, "other getters stay live")
		_MR_BuildMemoLeave(Inner)
		AssertTrue(_MR_BuildMemoActive is Map, "leaving a nested build keeps the memo")
		_MR_BuildMemoLeave(Outer)
		AssertEqual(false, _MR_BuildMemoActive)
	} finally _MR_BuildMemoActive := Saved
}
Test("manifest menu: costly state getters are read once per build", _TMMP_Memo)

_TMMP_Families() {
	global _MM_MANIFEST_ROOT_CACHE
	Saved := _MM_MANIFEST_ROOT_CACHE
	Family := Map("id", "date_fr", "section", "s", "i18n", "k", "legacy_key", "DateFr")
	try {
		_MM_MANIFEST_ROOT_CACHE := Map("dynamic_hotstring_families",
			Map("rows", [Family, Map("separator", true)]))
		Rows := _MR_GetDynamicHotstringFamilies()
		Rows[1]["id"] := "changed"
		AssertEqual("date_fr", Family["id"], "callers get a detached copy")
		AssertEqual("date_fr", _MR_DynamicHotstringsKeyMap()["DateFr"])
		AssertEqual(1, _MR_DynamicHotstringsKeyMap().Count, "the separator has no key")
		Order := _MR_DynamicHotstringsOrder()
		AssertEqual(2, Order.Length)
		AssertEqual("DateFr", Order[1])
		AssertEqual("-", Order[2])
		for Bad in [[], [5], [Map("separator", true, "id", "x")], [Map("id", "a")], [Family, Family],
				[Map("id", "", "section", "s", "i18n", "k", "legacy_key", "l")]] {
			_MM_MANIFEST_ROOT_CACHE := Map("dynamic_hotstring_families", Map("rows", Bad))
			AssertThrows(() => _MR_GetDynamicHotstringFamilies(), "a malformed family list is refused")
		}
		_MM_MANIFEST_ROOT_CACHE := Map()
		AssertThrows(() => _MR_GetDynamicHotstringFamilies(), "no declaration, no invented order")
	} finally _MM_MANIFEST_ROOT_CACHE := Saved
}
Test("manifest menu: dynamic families come only from their shared declaration", _TMMP_Families)

_TMMP_MenuDef() {
	global _MM_MANIFEST_ROOT_CACHE
	Saved := _MM_MANIFEST_ROOT_CACHE
	try {
		Rows := [Map("id", "a", "platforms", ["ahk"]), Map("id", "b", "platforms", ["hs"]),
			Map("id", "d"), Map("id", "d")]
		_MM_MANIFEST_ROOT_CACHE := Map("menu", Rows, "bad", "text")
		AssertTrue(_MR_GetMenuDef("menu") == Rows)
		AssertEqual(0, _MR_GetMenuDef("bad").Length)
		AssertEqual(0, _MR_GetMenuDef("missing").Length)
		AssertTrue(_MR_FindItemById("menu", "a") == Rows[1])
		AssertEqual(false, _MR_FindItemById("menu", "b"), "another platform's row is not found")
		AssertEqual(false, _MR_FindItemById("menu", "d"), "a doubled id is ambiguous")
		AssertEqual(false, _MR_FindItemById("menu", ""))
		AssertEqual(false, _MR_FindItemById("", "a"))
		AssertEqual(false, _MR_FindItemById("menu", "zz"))
	} finally _MM_MANIFEST_ROOT_CACHE := Saved
}
Test("manifest menu: a row is found by id only when it is unique on Windows", _TMMP_MenuDef)

; Two rows whose captions differ by case alone were one native item: the first
; caption running the second row's command, the other row gone.
_MMPB_CaseTwins() {
	Ran := []
	Target := Menu()
	Rows := [Map("label", "alpha", "action", (*) => Ran.Push("first")),
		Map("label", "Alpha", "action", (*) => Ran.Push("second"))]
	AssertEqual(2, _MR_RenderRows(Target, Rows, "case_twins", 1))
	AssertEqual(2, TrayMenuItemCount(Target), "each row is its own item")
	AssertEqual("alpha", TrayMenuHandleItemText(Target.Handle, 0))
	_MenuDispatchCallbacks[TrayMenuHandleItemId(Target.Handle, 0)].Call()
	AssertEqual("first", Ran[1], "the first item runs the first row's command")
	Target.Delete()
}
Test("manifest rows: captions differing by case stay two rows (menu-case-twin-rows)", _MMPB_CaseTwins)
