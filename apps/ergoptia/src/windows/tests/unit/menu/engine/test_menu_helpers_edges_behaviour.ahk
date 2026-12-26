; tests/unit/menu/engine/test_menu_helpers_edges_behaviour.ahk

; ==============================================================================
; MODULE: Menu Helper, Row Entry and Row Order Edge Tests
; DESCRIPTION:
; What a personal extension file counts, the stable key of a tray row and where
; it is left (menu/engine/helpers.ahk, row_entries.ahk, row_order.ahk,
; manifest_descriptions.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

_MHE_Toml() {
	global _ParseExtTomlSectionsCache
	Saved := IsSet(_ParseExtTomlSectionsCache) ? _ParseExtTomlSectionsCache : unset
	Path := A_Temp . "\menu_mhe_" . A_TickCount . ".toml"
	Content := '
(
top = "before any section"
[_meta]
version = "1"
[_META.sections]
[_meta.sections]
  One.Two = "not a section id"
  S_1 = "has \"quotes\""
[[first]]
hidden = "not a description"
[s_1]
k = "v"
k-2 = "v"
k.3 = "v"
"quoted key" = "v"
   indented = "v"
  # commented = "v"
bare line
= "no key"
[[first]]
x = "1"
)'
	FileAppend(Content, Path, "UTF-8-RAW")
	try {
		_ParseExtTomlSectionsCache := Map()
		Seen := ""
		for Row in _ParseExtTomlSections(Path)
			Seen .= Row["description"] . "=" . Row["count"] . ";"
		AssertEqual('has \"quotes\"=5;first=2;', Seen,
			"meta blocks and comments count nothing, every key form counts once")
	} finally {
		_ParseExtTomlSectionsCache := IsSet(Saved) ? Saved : unset
		FileDelete(Path)
	}
}
Test("menu helper edges: an extension file counts only real entries", _MHE_Toml)

_MHE_DynamicUser() {
	AssertEqual(UserHotstringsCount(), CountDynamicSection(ConfigLeaf.USER_CODE))
	NoAction("any", 1)
}
Test("menu helper edges: user hotstrings are counted live", _MHE_DynamicUser)

_MHE_Spell() {
	AssertEqual("Az09_.-", MenuRowEntry_Spell("Az09_.-"))
	AssertEqual("a%20b%2Fc%40d%3D", MenuRowEntry_Spell("a b/c@d="))
	AssertEqual("caf%C3%A9", MenuRowEntry_Spell("café"))
	AssertEqual("%0A", MenuRowEntry_Spell("`n"))
	AssertEqual("", MenuRowEntry_Spell(""))
}
Test("row entry edges: a key is spelled in the characters a reference may hold", _MHE_Spell)

_MHE_Entry() {
	Entry := MenuRowEntry("a b", true)
	AssertEqual("a%20b", Entry.Key)
	AssertTrue(Entry.Switches)
	AssertEqual("", Entry.List)
	AssertThrows(() => MenuRowEntry("", false), "an entry needs a key")
	AssertThrows(() => MenuRowEntry(5, false))
	Row := Map("label", "l")
	AssertTrue(MenuRowEntry_Mark(Row, "k") == Row)
	AssertFalse(Row["entry"].Switches)
	AssertTrue(MenuRowEntry_Switch(Row, "k") == Row)
	AssertTrue(Row["entry"].Switches)
}
Test("row entry edges: a marked row runs, a switch row toggles", _MHE_Entry)

_MHE_Name() {
	Nested := MenuRowEntry_Mark(Map("label", "deep"), "deep")
	Named := MenuRowEntry_Mark(Map("label", "named"), "named")
	Named["entry"].List := "other/list"
	Rows := ["text", Map("label", "plain"), MenuRowEntry_Mark(Map("label", "top", "items", [Nested]), "top"), Named]
	MenuRowEntry_NameList(Rows, "menu/list")
	AssertEqual("menu/list", Rows[3]["entry"].List)
	AssertEqual("menu/list", Nested["entry"].List, "nested rows are named too")
	AssertEqual("other/list", Named["entry"].List, "a row already named keeps its list")
	MenuRowEntry_NameList("not rows", "x")
}
Test("row entry edges: a declared list names every entry below it", _MHE_Name)

_MHE_Path() {
	Entry := MenuRowEntry("child", false)
	AssertEqual("child", MenuRowEntry_Path("", Entry))
	AssertEqual("parent/child", MenuRowEntry_Path("parent", Entry))
	AssertEqual("parent", MenuRowEntry_Path("parent", 0))
	AssertEqual("", MenuRowEntry_Path("", 0))
}
Test("row entry edges: a path joins the entries above a row", _MHE_Path)

_MHE_Notes(Menus) {
	global _MenuDispatchTokens, _MenuRowEntryLeaves
	Parent := _DRB_Menu(Menus), Child := _DRB_Menu(Menus)
	Row := MenuRowEntry_Mark(Map("label", "leaf"), "leaf")
	RegisterMenuItem(Parent, "leaf", (*) => 0)
	Id := _MenuItemIdAtPosition(Parent, 0)
	MenuRowEntry_NoteLeaf(Parent, Map("label", "unmarked"))
	AssertEqual(0, MenuRowEntry_OfLeaf(Id), "an unmarked row leaves nothing")
	MenuRowEntry_NoteLeaf(Parent, Row)
	AssertTrue(MenuRowEntry_OfLeaf(Id) == Row["entry"])
	AssertEqual(0, MenuRowEntry_OfLeaf(Id + 1000))
	_MenuDispatchTokens[Id] := _MenuDispatchTokens[Id] + 1
	AssertEqual(0, MenuRowEntry_OfLeaf(Id), "a re-registered row does not inherit the entry")
	_MenuDispatchTokens.Delete(Id)
	AssertEqual(0, MenuRowEntry_OfLeaf(Id))
	; The last row was not the one just registered: nothing is noted on it.
	RegisterMenuItem(Parent, "second", (*) => 0)
	RegisterMenuItem(Parent, "leaf", (*) => 0)
	_MenuRowEntryLeaves := Map()
	MenuRowEntry_NoteLeaf(Parent, Row)
	AssertEqual(0, _MenuRowEntryLeaves.Count)
	Parent.Add("sub", Child)
	AssertEqual(0, MenuRowEntry_OfSubmenu(Child.Handle))
	MenuRowEntry_NoteSubmenu(Child, Map("label", "unmarked"))
	AssertEqual(0, MenuRowEntry_OfSubmenu(Child.Handle))
	MenuRowEntry_NoteSubmenu(Child, Row)
	AssertTrue(MenuRowEntry_OfSubmenu(Child.Handle) == Row["entry"])
	AssertEqual(0, MenuRowEntry_OfSubmenu(0), "no menu, no entry")
	_MenuRowEntryLeaves[1] := 1
	MenuRowEntry_Clear()
	AssertEqual(0, _MenuRowEntryLeaves.Count)
}
Test("row entry edges: an entry stays on the registration or submenu it was left on",
	(*) => _DRB_Isolated(_MHE_Notes))

_MHE_Order() {
	Listed := MenuRowOrderList("menu_chord_modifiers")
	Items := ["zz", Listed[2], "Zz", "aa", Listed[1], "zz"]
	Sorted := MenuRowOrderSorted("menu_chord_modifiers", Items)
	Expected := [Listed[1], Listed[2], "Zz", "aa", "zz", "zz"]
	for Index, Name in Expected
		AssertEqual(Name, Sorted[Index], "position " . Index)
	AssertEqual("zz", Items[1], "the input is not reordered")
	AssertEqual(0, MenuRowOrderSorted("menu_chord_modifiers", []).Length)
	Rank := MenuRowOrderRank("menu_chord_modifiers")
	AssertEqual(2, Rank[Listed[2]])
	AssertFalse(Rank.Has(StrUpper(Listed[1])), "names compare with their case")
	AssertThrows(() => MenuRowOrderList(5))
}
Test("row order edges: unlisted names follow the listed ones, compared by their text", _MHE_Order)

_MHE_Descriptions() {
	_TMDB_Label(Map("dynamichotstrings.", "no"), "", "hotstrings.dynamic.", "", "an empty section bridges nothing")
	_TMDB_Label(Map("", "no"), "", "", "", "no candidate, no label")
	_TMDB_Label(Map("hotstrings.", "Kept"), "", "hotstrings.", "Kept", "a bare segment is not trimmed")
}
Test("description edges: empty sections and candidates resolve nothing", _MHE_Descriptions)

_MHE_RuleRefused() {
	for Name in ["no_such_rule", 5] {
		Refusal := 0
		try MenuRowOrderList(Name)
		catch as Err
			Refusal := Err
		AssertTrue(Refusal is ValueError, "an unknown rule is a named refusal, not a missing key: " . Name)
		AssertContains(Refusal.Message, "unknown menu row order rule: " . Name)
	}
}
Test("row order edges: an unknown rule is refused by name", _MHE_RuleRefused)

_MHE_Aliases() {
	for Section in ["DateFr", "DateLongFr", "Date", ConfigLeaf.DATE_FR, ConfigLeaf.DATE_LONG_FR, "date"]
		_TMFB_Count(Section, Map(), 1, Section)
	Real := Map("phone_number", "0712345678", "social_security_number", "18505", "iban", "FR7630")
	for Section, Expected in Map("PhonePrefixes", 5, ConfigLeaf.PHONE_PREFIXES, 5, "SsnPrefixes", 1,
			ConfigLeaf.SSN_PREFIXES, 1, "IbanPrefixes", 1, ConfigLeaf.IBAN_PREFIXES, 1,
			"TextExpansionPersonalInformation", 3, ConfigLeaf.TEXT_EXPANSION_PERSONAL_INFORMATION, 3)
		_TMFB_Count(Section, Real, Expected, Section)
}
Test("menu helper edges: each spelling of a dynamic section counts the same",
	(*) => _TMFB_WithPersonal(_MHE_Aliases))
