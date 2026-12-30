; tests/unit/menu/builder/test_item_ref_grammar_behaviour.ahk

; ==============================================================================
; MODULE: Menu Item Reference Grammar Tests (Windows)
; DESCRIPTION:
; Syntax limits, value spelling, platform filtering and resolution of
; menu/engine/item_ref.ahk against a small synthetic manifest.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMIG_Load() {
	global _TimingsCache
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
}

_TMIG_Refused(Text) {
	Code := ""
	AssertEqual(false, MenuItemRef_Parse(Text, &Code), "refused: " . String(Text))
	AssertEqual("syntax", Code)
}

_TMIG_Parse() {
	_TMIG_Load()
	Ref := MenuItemRef_Parse("debug_menu/open.logs_2", &Code)
	AssertEqual("", Code)
	AssertEqual("debug_menu", Ref["menu_key"])
	AssertEqual("open.logs_2", Ref["row"])
	AssertFalse(Ref.Has("mode") || Ref.Has("value"))
	for Mode in ["on", "off", "toggle"]
		AssertEqual(Mode, MenuItemRef_Parse("m/Row:" . Mode)["mode"])
	Choice := MenuItemRef_Parse("m/row=a:b=c")
	AssertEqual("row", Choice["row"])
	AssertEqual("a:b=c", Choice["value"], "everything after the first = is the value")
	for Text in ["", "m", "m/", "/row", "M/row", "1m/row", "m/row:maybe", "m/row=", "m/bad row",
			"m/row:ON", "m/.row", "m/ro`tw", "m/row" . Chr(0x7F)]
		_TMIG_Refused(Text)
	_TMIG_Refused(5)
}
Test("menu item reference: the grammar accepts rows, modes and values only", _TMIG_Parse)

_TMIG_Bound() {
	_TMIG_Load()
	Limit := TimingsGet("limits", "menu_item_ref_bytes")
	Row := "m/r="
	while StrLen(Row) < Limit
		Row .= "a"
	AssertTrue(MenuItemRef_Parse(Row) is Map, "a reference of exactly the limit is accepted")
	_TMIG_Refused(Row . "a")
	Accented := "m/r="
	while StrPut(Accented . "é", "UTF-8") - 1 <= Limit
		Accented .= "é"
	AssertTrue(MenuItemRef_Parse(Accented) is Map)
	_TMIG_Refused(Accented . "é")
}
Test("menu item reference: the length bound counts UTF-8 bytes", _TMIG_Bound)

_TMIG_Values() {
	AssertEqual("7", MenuItemRef_ValueText(7))
	AssertEqual("0.5", MenuItemRef_ValueText(0.5))
	AssertEqual("0", MenuItemRef_ValueText(0.0))
	AssertEqual("1.25", MenuItemRef_ValueText(1.25))
	AssertEqual("wide", MenuItemRef_ValueText("wide"))
}
Test("menu item reference: a manifest scalar is spelled as the reference writes it", _TMIG_Values)

_TMIG_WholeFloats() {
	for Row in [[100.0, "100"], [10.0, "10"], [-20.0, "-20"], [1.0, "1"], [102.5, "102.5"]]
		AssertEqual(Row[2], MenuItemRef_ValueText(Row[1]), "the zeros of a whole number are digits, not decimals")
	Root := Map("m", [Map("type", "choice", "id", "size", "choices", [Map("value", 1.0), Map("value", 100.0)])])
	Resolved := MenuItemRef_Resolve(Root, "ahk", "m/size=100", &Code)
	AssertEqual(100.0, Resolved is Map ? Resolved["choice_value"] : Code, "the reference names its own choice")
	AssertEqual(1.0, MenuItemRef_Resolve(Root, "ahk", "m/size=1")["choice_value"], "and not its hundredfold")
}
Test("menu item reference: a whole float keeps its zeros (whole-float-2026-12-24)", _TMIG_WholeFloats)

_TMIG_Rows() {
	AssertEqual("a", MenuItemRef_RowName(Map("type", "command", "id", "a", "path", "p")))
	AssertEqual("p", MenuItemRef_RowName(Map("type", "feature", "id", "a", "path", "p")))
	AssertEqual("", MenuItemRef_RowName(Map("type", "feature", "id", "a")), "a feature needs its path")
	AssertEqual("", MenuItemRef_RowName(Map("id", 5)))
	AssertEqual("", MenuItemRef_RowName("text"))
	AssertTrue(MenuItemRef_ForPlatform(Map(), "ahk"))
	AssertTrue(MenuItemRef_ForPlatform(Map("platforms", "hs"), "ahk"))
	AssertTrue(MenuItemRef_ForPlatform(Map("platforms", ["ahk"]), "ahk"))
	AssertFalse(MenuItemRef_ForPlatform(Map("platforms", ["hs"]), "ahk"))
	AssertFalse(MenuItemRef_ForPlatform(Map("platforms", []), "ahk"))
}
Test("menu item reference: row names and platform lists", _TMIG_Rows)

_TMIG_Manifest() {
	return Map("m", [
		Map("type", "command", "id", "cmd"),
		Map("type", "check", "id", "chk"),
		Map("type", "choice", "id", "pick", "choices", [Map("value", 2), Map("value", "wide"), "bad"]),
		Map("type", "feature", "path", "a.b"),
		Map("type", "label", "id", "title"),
		Map("type", "command", "id", "mac", "platforms", ["hs"]),
		Map("type", "command", "id", "grey", "platforms", ["hs"], "unavailable", "grey", "reason_key", "why.key"),
		Map("type", "command", "id", "twin", "platforms", ["hs"]),
		Map("type", "command", "id", "twin", "platforms", ["linux"], "unavailable", "grey", "reason_key", "twin.key")],
		"wrapped", Map("rows", [Map("type", "command", "id", "inner")]))
}

_TMIG_Refuses(Text, Expected) {
	Code := ""
	AssertEqual(false, MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", Text, &Code), Text)
	AssertEqual(Expected, Code, Text)
}

_TMIG_Resolve() {
	_TMIG_Load()
	_TMIG_Refuses("zz/cmd", "unknown_item")
	_TMIG_Refuses("m/zz", "unknown_item")
	_TMIG_Refuses("m/title", "not_bindable")
	_TMIG_Refuses("m/cmd:on", "mode_forbidden")
	_TMIG_Refuses("m/cmd=1", "value_forbidden")
	_TMIG_Refuses("m/chk", "mode_required")
	_TMIG_Refuses("m/chk=1", "value_forbidden")
	_TMIG_Refuses("m/a.b", "mode_required")
	_TMIG_Refuses("m/pick:on", "mode_forbidden")
	_TMIG_Refuses("m/pick", "value_required")
	_TMIG_Refuses("m/pick=3", "unknown_value")
	_TMIG_Refuses("m/pick=Wide", "unknown_value")
	_TMIG_Refuses("bad", "syntax")

	Command := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/cmd", &Code)
	AssertEqual("m/cmd", Command["key"])
	AssertEqual("", Command["mode"])
	AssertTrue(Command["available"])
	AssertEqual("", Command["reason_key"])
	Switch_ := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/chk:off")
	AssertEqual("off", Switch_["mode"])
	AssertEqual("m/chk", Switch_["key"], "the key leaves the mode out")
	Choice := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/pick=2")
	AssertEqual("m/pick=2", Choice["key"])
	AssertEqual(2, Choice["choice_value"])
	AssertEqual("Integer", Type(Choice["choice_value"]), "the choice keeps the manifest's type")
	AssertEqual("wide", MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/pick=wide")["choice_value"])
	AssertEqual("inner", MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "wrapped/inner")["row"],
		"a menu declared as an object holds its rows under rows")
}
Test("menu item reference: each row kind admits exactly its modes and values", _TMIG_Resolve)

_TMIG_Hidden() {
	_TMIG_Load()
	Mac := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/mac")
	AssertFalse(Mac["available"])
	AssertEqual("menu_command.refused.hidden", Mac["reason_key"])
	Grey := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/grey")
	AssertEqual("why.key", Grey["reason_key"], "a greyed row names its own reason")
	Twin := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/twin")
	AssertEqual("twin.key", Twin["reason_key"], "a hidden row reads with its greyed twin")
	AssertEqual("", MenuItemRef_Resolve(_TMIG_Manifest(), "hs", "m/twin")["reason_key"],
		"the visible row wins on its platform")
}
Test("menu item reference: a row this platform hides is unavailable with a reason", _TMIG_Hidden)

_TMIG_Identity() {
	_TMIG_Load()
	Feature := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/a.b:on")
	AssertEqual(_MR_ReplayIdentity("@feature", "a.b"), MenuItemRef_Identity(Feature))
	Choice := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/pick=2")
	AssertEqual(_MR_ReplayIdentity("m", "pick", "choice", 2), MenuItemRef_Identity(Choice))
	AssertEqual(_MR_ReplayIdentity("m", "cmd"),
		MenuItemRef_Identity(MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/cmd")))
}
Test("menu item reference: its identity is the one the tray registers", _TMIG_Identity)

_TMIG_Greyed() {
	global _MenuItemRefGreyedReasons
	Saved := _MenuItemRefGreyedReasons
	try {
		_MenuItemRefGreyedReasons := Map()
		MenuItemRef_NoteGreyed("id1", "reason")
		MenuItemRef_NoteGreyed("", "reason")
		MenuItemRef_NoteGreyed("id2", "")
		MenuItemRef_NoteGreyed(5, "reason")
		MenuItemRef_NoteGreyed("id3", 7)
		AssertEqual(1, _MenuItemRefGreyedReasons.Count, "only a named row with a reason is kept")
		AssertEqual("reason", _MenuItemRefGreyedReasons["id1"])
		MenuItemRef_ClearGreyed()
		AssertEqual(0, _MenuItemRefGreyedReasons.Count)
		_MenuItemRefGreyedReasons := []
		AssertThrows(() => MenuItemRef_NoteGreyed("a", "b"), "a corrupted store is refused")
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: greyed reasons are recorded and cleared", _TMIG_Greyed)

_TMIG_Unavailable() {
	global _MenuItemRefGreyedReasons
	_TMIG_Load()
	Resolved := MenuItemRef_Resolve(_TMIG_Manifest(), "ahk", "m/grey")
	Plan := MenuItemRef_Plan(Resolved)
	AssertEqual("refused", Plan.Status)
	AssertEqual("why.key", Plan.ReasonKey, "an unavailable row is refused without reading the tray")
}
Test("menu item reference: an unavailable row is refused with its reason", _TMIG_Unavailable)

_TMIG_Notify() {
	Seen := []
	_MenuItemRefNotify("hello", (Message, Options) => Seen.Push([Message, Options["level"]]))
	AssertEqual("hello", Seen[1][1])
	AssertEqual("warning", Seen[1][2])
}
Test("menu item reference: a refusal is notified as a warning", _TMIG_Notify)

_TMIG_Valid() {
	_TMIG_Load()
	AssertTrue(MenuItemRef_IsValid("debug_menu/open_logs"))
	AssertFalse(MenuItemRef_IsValid("debug_menu/no_such_row"))
	AssertFalse(MenuItemRef_IsValid("not a reference"))
}
Test("menu item reference: validity is judged against the shipped manifest", _TMIG_Valid)
