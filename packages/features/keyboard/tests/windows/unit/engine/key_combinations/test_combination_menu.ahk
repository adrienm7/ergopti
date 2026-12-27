; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_menu.ahk

; ==============================================================================
; MODULE: Key Combination Menu
; DESCRIPTION:
; What the tray shows of a pair and where its rows lead: the summary of the
; three slots, the tick and the count, the pair's own menu, and the picker each
; slot opens. A label that names the wrong slot, or a row that opens the wrong
; picker, makes the user change what they did not mean to.
; ==============================================================================

#Requires AutoHotkey v2.0

_KCMN_Summary() {
	None := t("dialog.action_picker.disabled")
	for Row in [["", "", "", None], ["a", "", "", "a"], ["", "b", "", "b"], ["", "", "c", "c"], ["a", "", "c", "a / c"], ["a", "b", "c", "a / b / c"]]
		AssertEqual(Row[4], KeyCombinationPairSummary(Row[1], Row[2], Row[3]), KCX_Told(Row))
}
Test("combination menu: a pair's row sums up its filled slots", _KCMN_Summary)

_KCMN_Labels() {
	KCX_World(_KCMN_LabelsBody)
}
_KCMN_LabelsBody() {
	global KeyCombinationChords
	None := t("dialog.action_picker.disabled")
	KCX_Assign(Map("caps_lock_then_tab", "copy", "tab_then_space", "retired_action"),
		Map("caps_lock_then_tab", "ctrl+shift", "tab_then_space", "nav"))
	KeyCombinationChords := Map("caps_lock_then_tab", "copy", "tab_then_space", "retired_action")
	Named := Map("GestureActionDisplayLabel", "Copy")
	Asked := "'Copy' | GestureActionDisplayLabel('copy', 'combination__caps_lock_then_tab')"
	for Label in [_KeyCombinationTapLabel, _KeyCombinationChordLabel] {
		AssertEqual(Asked, KCX_Play(Named, Label.Bind("caps_lock_then_tab")), "an action has the name it has under this pair")
		for PairId in ["win_then_tab", "tab_then_space"]
			AssertEqual("'" . None . "' |", KCX_Play(Named, Label.Bind(PairId)), "an empty slot, or an action the catalogue lost")
	}
	AssertEqual(t("tap_hold.hold.none"), _KeyCombinationHoldLabel("win_then_tab"), "no hold")
	AssertEqual(t("tap_hold.hold.nav_layer"), _KeyCombinationHoldLabel("tab_then_space"), "a layer has its own name")
	AssertEqual(KeyNameComboLabel("ctrl+shift"), _KeyCombinationHoldLabel("caps_lock_then_tab"), "modifiers are named as keys")
}
Test("combination menu: each slot is named as the picker names it", _KCMN_Labels)

_KCMN_Rows() {
	KCX_World(_KCMN_RowsBody)
}
_KCMN_RowsBody() {
	global KeyCombinationChords := Map("enter_then_delete", "copy")
	KCX_Assign(Map("caps_lock_then_tab", "copy"), Map("tab_then_space", "ctrl", "enter_then_space", "nav"))
	Ticked := ""
	for Hand, Keys in Map("left", 8, "right", 6) {
		Rows := KeyCombinationRows(Hand)
		AssertEqual(Keys, Rows.Length, "one group per " . Hand . "-hand key")
		for Row in Rows {
			AssertEqual(13, Row["items"].Length, "one row per other key, and none with itself")
			Ticked .= Row["checked"] ? " " . Row["label"] . ":" : ""
			for Item in Row["items"]
				Ticked .= Item["checked"] ? " " . Item["label"] : ""
		}
	}
	Name := (Id) => t("key_name." . Id)
	AssertEqual(" " . Name("tab") . ": " . LabelValue(Name("tab") . " + " . Name("space"), _KeyCombinationHoldLabel("tab_then_space"))
		. " " . Name("caps_lock") . ": " . LabelValue(Name("caps_lock") . " + " . Name("tab"), _KeyCombinationTapLabel("caps_lock_then_tab"))
		. " " . Name("enter") . ": " . LabelValue(Name("enter") . " + " . Name("space"), _KeyCombinationHoldLabel("enter_then_space"))
		. " " . LabelValue(Name("enter") . " + " . Name("delete"), _KeyCombinationChordLabel("enter_then_delete")), Ticked,
		"the pairs with a slot are ticked and named by it, and so is their group")
	AssertEqual(4, KeyCombinationAssignedCount(), "the title counts them")
	AssertEqual("1 1 1 0", KeyCombinationPairAssigned("caps_lock_then_tab") . " " . KeyCombinationPairAssigned("tab_then_space")
		. " " . KeyCombinationPairAssigned("enter_then_delete") . " " . KeyCombinationPairAssigned("tab_then_caps_lock"))
	Empty := KeyCombinationRows("left")[1]["items"][1]
	AssertEqual(LabelValue(Name("escape") . " + " . Name("tab"), t("dialog.action_picker.disabled")), Empty["label"], "an empty pair says it is off")
	AssertEqual("'' | KeyCombinationShowPairMenu('escape_then_tab', '" . Name("escape") . " + " . Name("tab") . "')",
		KCX_Play(Map("KeyCombinationShowPairMenu", ""), () => Empty["action"].Call("item", 1)), "a click opens the menu of its pair")
	KeyCombinationChords := Map(), KCX_Assign(Map(), Map())
	AssertEqual(0, KeyCombinationAssignedCount(), "with nothing set the count is zero")
}
Test("combination menu: every ordered pair has its row, ticked when a slot is filled", _KCMN_Rows)

_KCMN_PairMenu() {
	KCX_World(_KCMN_PairMenuBody)
}
_KCMN_PairMenuBody() {
	global _KeyCombinationPairMenu, KeyCombinationChords
	Built := 0, Shown := []
	Build(Key, Category, Handlers, Groups, Providers, Commands, Getters) {
		Built := { Providers: Providers, Commands: Commands, Getters: Getters }
		return { Show: (Self) => Shown.Push("shown") }
	}
	Doors := Map("MenuRenderer_Build", Build, "ClearKeyCombination", "cleared", "KeyCombinationSlotRows", "rows")
	Asked := "MenuRenderer_Build('key_combination_pair_menu', 'Shortcuts', '', '', {key_combination_slots: <function>}, {key_combination_clear: <function>}, {key_combination_pair_assigned: <function>})"
	AssertEqual("'' | " . Asked, KCX_Play(Doors, KeyCombinationShowPairMenu.Bind("caps_lock_then_tab", "Caps + Tab")), "the menu the manifest declares")
	AssertEqual(1, Shown.Length, "is shown at once")
	AssertTrue(IsObject(_KeyCombinationPairMenu), "and kept, or its click would find no item")
	AssertEqual("'mine' | " . Asked, KCX_Play(Doors, KeyCombinationShowPairMenu.Bind("caps_lock_then_tab", "Caps + Tab",
		(PairMenu) => PairMenu == _KeyCombinationPairMenu ? "mine" : "another")), "a given door shows it instead")
	AssertEqual(1, Shown.Length)
	AssertEqual("'cleared' | ClearKeyCombination('caps_lock_then_tab')",
		KCX_Play(Doors, () => Built.Commands["key_combination_clear"].Call("item", 1)), "its first row clears the pair")
	AssertEqual("'rows' | KeyCombinationSlotRows('caps_lock_then_tab', 'Caps + Tab')",
		KCX_Play(Doors, Built.Providers["key_combination_slots"]), "the others are its slots")
	Assigned := Built.Getters["key_combination_pair_assigned"]
	AssertEqual(0, Assigned.Call(), "with nothing set there is nothing to clear")
	KCX_Assign(Map("caps_lock_then_tab", "copy"), Map())
	AssertEqual(1, Assigned.Call(), "a tap can be cleared")
	KCX_Assign(Map(), Map("caps_lock_then_tab", "ctrl"))
	AssertEqual(1, Assigned.Call(), "so can a hold")
	KCX_Assign(Map(), Map()), KeyCombinationChords := Map("caps_lock_then_tab", "copy")
	AssertEqual(1, Assigned.Call(), "and a chord")
}
Test("combination menu: a pair's menu clears it or opens one of its slots", _KCMN_PairMenu)

_KCMN_Slots() {
	KCX_World(_KCMN_SlotsBody)
}
_KCMN_SlotsBody() {
	KCX_Assign(Map("caps_lock_then_tab", "copy"), Map("caps_lock_then_tab", "nav"))
	None := t("dialog.action_picker.disabled")
	Rows := KeyCombinationSlotRows("caps_lock_then_tab", "Caps + Tab")
	for Index, Row in [["tap", "menu.shortcuts.key_combinations_hold_tap", _KeyCombinationTapLabel("caps_lock_then_tab")],
			["hold", "menu.shortcuts.key_combinations_hold_hold", t("tap_hold.hold.nav_layer")], ["chord", "menu.shortcuts.key_combinations_chord", None]] {
		AssertEqual(StrReplace(t(Row[2]), "%s", Row[3]), Rows[Index]["label"], "the " . Row[1] . " row shows what it holds")
		AssertEqual("'opened' | KeyCombinationOpenPicker('caps_lock_then_tab', 'Caps + Tab', '" . Row[1] . "')",
			KCX_Play(Map("KeyCombinationOpenPicker", "opened"), _KCMN_Click.Bind(Rows[Index])), "and opens its own picker")
	}
	AltGr := KeyCombinationSlotRows("caps_lock_then_alt_gr", "Caps + AltGr")
	AssertEqual("3 " . KCX_Told(Map("disabled", 1, "disabled_reason_key", "menu.shortcuts.key_combinations_chord_no_altgr",
		"label", StrReplace(t("menu.shortcuts.key_combinations_chord"), "%s", None))), AltGr.Length . " " . KCX_Told(AltGr[3]),
		"AltGr's chord row is off and says why")
}
_KCMN_Click(Row) => Row["action"].Call("item", 1)
Test("combination menu: each slot row shows its value and opens its picker", _KCMN_Slots)

_KCMN_Pickers() {
	KCX_World(_KCMN_PickersBody)
}
_KCMN_PickersBody() {
	global KeyCombinationChordConfig := KeyCombinationChordSettings(100, 1), KeyCombinationChords := Map("tab_then_caps_lock", "paste")
	KCX_Assign(Map("caps_lock_then_tab", "copy"), Map("caps_lock_then_tab", "ctrl"))
	Pick := 0
	Doors := Map("ShowActionPicker", (Title, Current, PickFn, Args*) => (Pick := PickFn, "open"), "SetKeyCombinationTap", "tap set",
		"SetKeyCombinationChord", "chord set", "KeyCombinationChordPickerItems", ["items"], "KeyCombinationShowHoldPicker", "hold open")
	Open := (Slot) => KCX_Play(Doors, KeyCombinationOpenPicker.Bind("caps_lock_then_tab", "Caps + Tab", Slot))
	AssertEqual("'open' | ShowActionPicker('Caps + Tab', 'copy', <function>, 0, 'combination__caps_lock_then_tab')", Open("tap"), "the tap's picker is on its action")
	AssertEqual("'tap set' | SetKeyCombinationTap('caps_lock_then_tab', 'undo')", KCX_Play(Doors, () => Pick.Call("undo")), "a pick sets the tap")
	AssertEqual("'open' | KeyCombinationChordPickerItems() ShowActionPicker('" . t("menu.shortcuts.key_combinations_chord_title_prefix")
		. "Caps + Tab', 'paste', <function>, 0, 'combination__tab_then_caps_lock', 0, ['items'])", Open("chord"), "the chord's is on the chord of the order that owns it")
	AssertEqual("'chord set' | SetKeyCombinationChord('caps_lock_then_tab', 'undo')", KCX_Play(Doors, () => Pick.Call("undo")), "a pick sets the chord")
	AssertEqual("'hold open' | KeyCombinationShowHoldPicker('caps_lock_then_tab', 'Caps + Tab')", Open("hold"), "the hold has its own picker")
}
Test("combination menu: each slot's picker opens on its value and sets it", _KCMN_Pickers)

_KCMN_ChordChoices() {
	Items := [{ Type: "category", Id: "one_shot_shift" }, { Type: "action", Id: "one_shot_shift" }, { Type: "action", Id: "copy" }]
	Kept := "[{Id: 'one_shot_shift', Type: 'category'}, {Id: 'copy', Type: 'action'}]"
	AssertEqual(Kept . " |", KCX_Play(Map("GestureActionPickerItems", []), KeyCombinationChordPickerItems.Bind(Items)), "a one-shot Shift needs its own key")
	AssertEqual(Kept . " | GestureActionPickerItems()", KCX_Play(Map("GestureActionPickerItems", (*) => Items), KeyCombinationChordPickerItems), "of the whole catalogue by default")
}
Test("combination menu: the chord picker leaves out what no chord can run", _KCMN_ChordChoices)

_KCMN_HoldPicker() {
	KCX_World(_KCMN_HoldPickerBody)
}
_KCMN_HoldPickerBody() {
	KCX_Assign(Map(), Map("caps_lock_then_tab", "ctrl"))
	Slot := 0, Pick := 0
	Doors := Map("TapHoldHoldPickerItems", ["holds"], "ShowActionPicker", (Title, Current, PickFn, Pending, Binding, Given) => (Pick := PickFn, Slot := Given, "open"),
		"MenuFollowLiveChange", "followed", "SetKeyCombinationHold", 1)
	Asked := "TapHoldHoldPickerItems()"
	Opened := "('" . t("menu.shortcuts.key_combinations_hold_hold_title_prefix") . "Caps + Tab', 'ctrl', <function>, 0, '', {after_close: <function>, items: ['holds']})"
	AssertEqual("'open' | " . Asked . " ShowActionPicker" . Opened, KCX_Play(Doors, KeyCombinationShowHoldPicker.Bind("caps_lock_then_tab", "Caps + Tab")),
		"the shared picker opens on the hold in force")
	AssertEqual("'followed' | MenuFollowLiveChange('KeyCombinations', 0)", KCX_Play(Doors, () => Slot["after_close"].Call("closed")), "the tray follows once it closes")
	AssertEqual("1 | SetKeyCombinationHold('caps_lock_then_tab', 'nav', '', <function>)", KCX_Play(Doors, () => Pick.Call("nav")), "a pick is written at once")
	Mine := (Args*) => (Slot := Args[6], "mine")
	AssertEqual("'mine' | " . Asked, KCX_Play(Doors, KeyCombinationShowHoldPicker.Bind("caps_lock_then_tab", "Caps + Tab", Mine, "other.toml", "rebuild")), "a given door")
	AssertEqual("'followed' | MenuFollowLiveChange('KeyCombinations', 'rebuild')", KCX_Play(Doors, () => Slot["after_close"].Call()), "with the rebuild given")
}
Test("combination menu: the hold picker writes each pick and rebuilds the tray once closed", _KCMN_HoldPicker)

_KCMN_HoldPicks() {
	Doors := (Answer) => Map("LoggerError", 0, "SetKeyCombinationHold", Answer)
	Commit := (Pick, Answer := 1) => KCX_Play(Doors(Answer), KeyCombinationCommitHoldPick.Bind("caps_lock_then_tab", "f.toml", Pick))
	Set := " | SetKeyCombinationHold('caps_lock_then_tab', '"
	AssertEqual("1" . Set . "ctrl', 'f.toml', <function>)", Commit("ctrl"), "a hold")
	AssertEqual("1" . Set . "none', 'f.toml', <function>)", Commit("none"), "none empties the slot")
	for Refused in [false, "1", 2]
		AssertEqual("0" . Set . "ctrl', 'f.toml', <function>)", Commit("ctrl", Refused), "a write that was not told done keeps the picker open")
	Unknown := "0 | LoggerError('KeyCombinations', 'The hold of pair `'{1}`' does not offer the picked action `'{2}`'.', 'caps_lock_then_tab', '"
	AssertEqual(Unknown . "copy')", Commit("copy"), "an action is no hold")
	AssertEqual(Unknown . "Map')", Commit(Map()), "nor is anything but a text")
	Rebuild := 0
	KCX_Watch(Map("SetKeyCombinationHold", (PairId, HoldId, Path, RebuildFn) => (Rebuild := RebuildFn.Call("item"), 1)),
		(*) => KeyCombinationCommitHoldPick("caps_lock_then_tab", "f.toml", "ctrl"))
	AssertEqual(1, Rebuild, "the tray is left alone while the picker is open")
}
Test("combination menu: a picked hold is written, an unknown one is reported", _KCMN_HoldPicks)
