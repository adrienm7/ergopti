; tests/unit/settings/engine/io/test_io_slot_menu.ahk

; ==============================================================================
; MODULE: Keyboard slots in the menu, group by group
; DESCRIPTION:
; How a slot and its group are named, what each row of the four groups opens,
; and which stored rows the restore and clear of a group may touch.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Labels =======
; =========================
; =========================

_TISM_Case(Name, Assignments, Body) {
	Test("io slot menu: " . Name, _TISB_Within(Assignments, Body))
}

_TISM_Labels(Scope) {
	Ctrl := KeyNameLabel("ctrl") . " + "
	AssertEqual(StarSlotLabel(), _FormatSlotLabel(StarSlot()["id"]))
	Scope.Stub(StarSlotLabel, (*) => "the star")
	AssertEqual("the star", _FormatSlotLabel("meta_star"), "the ★ slot has a name of its own")
	AssertEqual("no_such_slot", _FormatSlotLabel("no_such_slot"), "a slot that names no key is shown as stored")
	AssertEqual(Ctrl . "'", _FormatSlotLabel("primary_quote"), "a sign prints the catalogue's legend")
	AssertEqual(Ctrl . "ZZ", _FormatSlotLabel("primary_zz"), "a key the catalogue lacks prints its id")
	AssertEqual(Ctrl . KeyNameLabel("shift") . " + B", _FormatSlotLabel("primary_shift_b"))
	_TIPC_Refused(_KeyboardSlotFamilyLabel.Bind("gone_"), ValueError, "The keyboard-slot group names no modifier.",
		"_KeyboardSlotFamilyLabel", "gone_")
}
_TISM_Case("a slot is named by its modifiers and its key", Map(), _TISM_Labels)

_TISM_Groups() {
	for Row in [["alt_a", "alt_"], ["primary_shift", "primary_"], ["primary_shift_v", "primary_shift_"],
		["meta_a", "meta_"], ["magic_a", ""], ["", ""]]
		AssertEqual(Row[2], KeyboardSlotGroupOf(Row[1]), "the group of « " . Row[1] . " »")
	Owns := (Prefix, Section, Key) => _KeyboardSlotGroupOwnsRow(Prefix, { Section: Section, Key: Key }) ? "yes" : "no"
	Parameters := "action_parameters"
	for Row in [
		["primary_", ConfigKey.SHORTCUTS_KEYBOARD, "primary_q", "yes"],
		["primary_", ConfigKey.SHORTCUTS_KEYBOARD, "meta_q", "no"],
		["primary_", Parameters, "keyboard__primary_q__open_url", "yes"],
		["primary_", Parameters, "keyboard__primary_shift_q__open_url", "no"],
		["primary_", "llm", "keyboard__primary_q__open_url", "no"],
		["primary_", Parameters, "gesture_primary_q__open_url", "no"],
		["primary_", Parameters, "keyboard__primary__open_url", "no"],
		["primary_", Parameters, "keyboard__primary_q", "no"],
		["", Parameters, "keyboard____open_url", "no"],
		["", Parameters, "keyboard__q__open_url", "yes"]
	]
		AssertEqual(Row[4], Owns(Row[1], Row[2], Row[3]), Row[2] . "." . Row[3] . " of « " . Row[1] . " »")
}
Test("io slot menu: a stored row belongs to one group at most", _TISM_Groups)





; =======================
; =======================
; ======= 2/ Rows =======
; =======================
; =======================

_TISM_Rows(Scope) {
	global GestureActionParameters
	Saved := GestureActionParameters, Opened := []
	Scope.Stub(KeyboardSlotGroupApplyScope, (Prefix, Mode, *) => Prefix . ":" . Mode)
	Scope.Stub(ShowKeyboardShortcutPicker, (Slot) => Opened.Push("slot:" . Slot))
	Scope.Stub(ShowKeyboardSlotPicker, (Prefix) => Opened.Push("group:" . Prefix))
	Scope.Stub(StarSlotRows, (*) => [Map("label", "the star's own row")])
	try {
		GestureActionParameters := Map("keyboard__primary_b__open_url", "https://slot.test")
		Rows := KeyboardSlotRows()
	} finally GestureActionParameters := Saved
	Modifiers := [["alt"], ["ctrl"], ["ctrl", "shift"], ["win"]]
	for Index, Name in ["alt", "ctrl", "ctrl_shift", "win"] {
		Items := Rows[Index]["items"], Prefix := ["alt_", "primary_", "primary_shift_", "meta_"][Index]
		Keys := ""
		for Modifier in Modifiers[Index]
			Keys .= (Keys == "" ? "" : " + ") . KeyNameLabel(Modifier)
		AssertEqual(StrReplace(t("menu.shortcuts." . Name . "_group"), "{1}", Keys) . " (" . (Items.Length - 4) . ")",
			Rows[Index]["label"], "the heading of " . Name)
		AssertEqual(StrReplace(t("menu.shortcuts." . Name . "_add"), "{1}", Keys), Items[Items.Length]["label"])
		AssertFalse(Items[1].Get("disabled", false) || Items[2].Get("disabled", false), "the two scope rows are live")
		AssertEqual(Prefix . ":recommended", Items[1]["action"].Call("label", 1, 0), "the restore is this group's")
		AssertEqual(Prefix . ":clear", Items[2]["action"].Call("label", 2, 0), "the clear is this group's")
		Items[Items.Length]["action"].Call("label", 9, 0)
		AssertEqual("group:" . Prefix, Opened[Opened.Length], "the last row adds a slot to the group")
	}
	AssertContains(Rows[2]["items"][4]["label"], "[https://slot.test]", "a row shows the slot's own parameter")
	Rows[2]["items"][4]["action"].Call("label", 4, 0)
	AssertEqual("slot:primary_b", Opened[Opened.Length], "and opens that slot")
	AssertEqual("the star's own row", Rows[4]["items"][4]["label"], "the ★ slot tells why its chord is idle")
}
_TISM_Case("each row of a group opens its own slot", Map("primary_b", "open_url", "primary_c", "none",
	"meta_star", "tab_next"), _TISM_Rows)

_TISM_UndeclaredRows(Scope) {
	for Declared in [0, [1, 2]] {
		Rows := [Declared]
		Scope.Stub(MenuRenderer_TemplateRows, (*) => Rows[1])
		_TIPC_Refused(KeyboardSlotRows, Error, "The keyboard group scope rows are not declared.", "KeyboardSlotRows")
	}
}
_TISM_Case("a menu file without the scope rows is refused by name", Map(), _TISM_UndeclaredRows)





; =========================================
; =========================================
; ======= 3/ Restoring and clearing =======
; =========================================
; =========================================

_TISM_ScopeRefusals(Scope) {
	global KeyboardShortcutAssignments
	_TIPC_Refused(KeyboardSlotGroupScopeRows.Bind("meta_", "reset"), ValueError, "Unknown keyboard group scope mode.",
		"KeyboardSlotGroupScopeRows", "reset")
	_TIPC_Refused(KeyboardSlotGroupScopeRows.Bind("magic_", "clear"), ValueError, "Unknown keyboard slot group.",
		"KeyboardSlotGroupScopeRows", "magic_")
	for Row in [["llm", "clear"], ["llm", "recommended"], ["shortcuts", "reset"]]
		_TIPC_Refused(ConfigIOShortcutScopeOperations.Bind(Row*), ValueError,
			"Shortcut persistence cannot reset another configuration scope.", "ConfigIOShortcutScopeOperations")
	for Broken in [true, false] {
		KeyboardShortcutAssignments := Broken ? 5 : unset
		_TIPC_Refused(ConfigIOShortcutScopeOperations.Bind("shortcuts", "clear"), Error,
			"Keyboard shortcut inventory is unavailable.", "ConfigIOShortcutScopeOperations")
	}
}
_TISM_Case("a scope that is not the shortcuts' is refused by name", Map(), _TISM_ScopeRefusals)

_TISM_ScopeRows(Scope) {
	Scope.Stub(KeyCombinationScopeRows, (*) => ["a combination"])
	for Mode in ["recommended", "clear"] {
		Rows := ConfigIOShortcutScopeOperations("shortcuts", Mode)
		AssertEqual(2, Rows.Length, "only the slot the user added goes, with the combinations")
		AssertEqual(ConfigKey.SHORTCUTS_KEYBOARD . ".meta_b", Rows[1].Section . "." . Rows[1].Key)
		AssertTrue(Rows[1].Delete)
		AssertEqual("a combination", Rows[2])
	}
}
_TISM_Case("the scope removes the added slots of this build only",
	Map("meta_a", "tab_next", "meta_b", "tab_next", "primary_f1", "tab_next"), _TISM_ScopeRows)

_TISM_ScopeCommand(Scope) {
	Asked := []
	Scope.Stub(ConfigScopeCommitOperations, (Id, Mode, *) => (Asked.Push(Id . ":" . Mode), Map("status", "refused")))
	AssertEqual("refused", _KeyboardSlotGroupScopeCommand("meta_", "clear", "label", 1, 0)["status"],
		"the row gets the scope's receipt")
	AssertEqual("shortcuts:clear", _TIOK_Joined(Asked))
}
_TISM_Case("a group's scope is committed as the shortcuts'", Map(), _TISM_ScopeCommand)
