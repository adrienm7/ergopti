; packages/features/keyboard/tests/windows/unit/engine/test_keyboard_map_rows.ahk

; ==============================================================================
; MODULE: Rows of « My keyboard »
; DESCRIPTION:
; What the snapshot builder writes beside the rows the shared corpus replays: the
; reference that opens each setting's editor, the labels, the state of the driver,
; and the settings it leaves out because nobody set them.
; ==============================================================================

#Requires AutoHotkey v2.0

; A builder whose every family has an editor. Counts holds the labels asked for.
_KMR_Builder(Counts := []) {
	Editors := Map()
	for Family in ["tap_hold", "pair", "script", "tap_key", "sequences", "shortcut", "layer", "gesture"]
		Editors[Family] := true
	return KeyboardMapSnapshot(Map("editors", Editors, "label", (Action) => (Counts.Push(Action), "do " . Action),
		"hold_label", (Modifiers) => "hold " . Modifiers,
		"dance_hold", (Value) => (Counts.Push("dance " . Value), Map("modifier", Value))))
}

; Each row's reference, as JSON with single quotes.
_KMR_Refs(Snapshot) {
	Text := ""
	for Row in Snapshot.Snapshot()["rows"]
		Text .= StrReplace(_LayMgrWeb_Json(Row["ref"]), Chr(34), "'") . "`n"
	return RTrim(Text, "`n")
}

_KMR_NeedsItsLabels() {
	Label := (Action) => Action
	for Opts in [5, Map(), Map("label", Label), Map("hold_label", Label)] {
		Message := ""
		try KeyboardMapSnapshot(Opts)
		catch TypeError as Err
			Message := Err.Message
		AssertEqual("The keyboard map needs its label functions.", Message)
	}
}
Test("keyboard map rows: a snapshot without its label functions is refused", _KMR_NeedsItsLabels)

_KMR_ReferencesNameTheirSetting() {
	Snapshot := _KMR_Builder()
	Snapshot.TapHold("caps_lock", Map("tap_action", "enter", "hold_modifier", "ctrl"), true)
	Snapshot.Pair("tab", "space", Map("tap", "copy", "hold", Map("layer", "nav"), "chord", "paste"), true)
	Snapshot.Script("script_altgr_enter", "reload", true)
	Snapshot.TapKey("number_row_left", "Backquote", "caps_word", true)
	Snapshot.Sequence(Map("kind", "sequence", "scope", "all", "refused", false, "steps", [], "id", "a b",
		"action", "copy", "enabled", true, "count", 0))
	Snapshot.Shortcut("primary_g", "search", true)
	Snapshot.Gesture("tap_3", "Three fingers", "copy", true)
	AssertEqual("
		(
		{'family':'tap_hold','key':'caps_lock','slot':'tap'}
		{'family':'tap_hold','key':'caps_lock','slot':'hold'}
		{'family':'pair','first':'tab','second':'space','slot':'tap'}
		{'family':'pair','first':'tab','second':'space','slot':'hold'}
		{'family':'pair','first':'tab','second':'space','slot':'chord'}
		{'family':'script','slot':'script_altgr_enter'}
		{'family':'tap_key','id':'number_row_left'}
		{'family':'sequences'}
		{'family':'shortcut','slot':'primary_g'}
		{'family':'gesture','slot':'tap_3'}
		)", _KMR_Refs(Snapshot), "each row leads to its own setting")
}
Test("keyboard map rows: each row names the setting its editor opens", _KMR_ReferencesNameTheirSetting)

_KMR_UnsetSlotsAddNothing() {
	Counts := []
	Snapshot := _KMR_Builder(Counts)
	Snapshot.TapHold("caps_lock", Map(), true)
	Snapshot.Pair("tab", "space", Map(), true)
	Snapshot.Shortcut(PhysicalSlots.PREFIX . "x", "none", true, (*) => Counts.Push("physical"))
	AssertEqual(0, Snapshot.Snapshot()["rows"].Length, "a slot nobody set has no row")
	AssertEqual(0, Counts.Length, "and nothing is looked up for it")
}
Test("keyboard map rows: an unset slot adds no row", _KMR_UnsetSlotsAddNothing)

_KMR_LabelsAndState() {
	Counts := []
	Snapshot := _KMR_Builder(Counts)
	Snapshot.TapKey("number_row_left", "Backquote", "copy", true)
	Snapshot.TapKey("number_row_right_1", "Minus", "copy", true)
	Snapshot.TapHold("caps_lock", Map("enabled", false, "tap_action", "enter", "hold_modifier", "ctrl"), true)
	Built := Snapshot.Snapshot()
	AssertEqual("copy", Counts[1])
	AssertEqual("enter", Counts[2], "the label of an action used twice is asked once")
	AssertEqual("hold ctrl", Built["labels"]["hold:ctrl"], "held modifiers have their own names")
	On := ""
	for Row in Built["rows"]
		On .= Row["on"].Value ? "1" : "0"
	AssertEqual("1100", On, "a key switched off keeps its rows, marked off")
}
Test("keyboard map rows: labels are asked once and a switched-off key says so", _KMR_LabelsAndState)

_KMR_PhysicalShortcut() {
	Snapshot := _KMR_Builder()
	Slot := PhysicalSlots.PREFIX . "x"
	Snapshot.Shortcut(Slot, "copy", true, (Asked) => Map("code", Asked == Slot ? "KeyX" : "?", "mods", Map("shift", 1, "ctrl", 1)))
	Row := Snapshot.Snapshot()["rows"][1]
	AssertEqual("KeyX", Row["keys"][1], "a physical shortcut is shown on its key")
	AssertEqual('["ctrl","shift"]', _LayMgrWeb_Json(Row["modifiers"]), "with the modifiers it needs, in the usual order")
}
Test("keyboard map rows: a physical shortcut keeps its key and modifiers", _KMR_PhysicalShortcut)

_KMR_SequenceTaps() {
	Step := Map("key", "star", "modifiers", [])
	Snapshot := _KMR_Builder()
	for Count in [0, 1, 2]
		Snapshot.Sequence(Map("kind", "tap", "scope", "all", "refused", false, "steps", [Step], "id", "x",
			"action", "copy", "enabled", true, "count", Count))
	Rows := Snapshot.Snapshot()["rows"]
	AssertFalse(Rows[1].Has("taps"), "a trigger that counts no tap")
	AssertEqual(1, Rows[2].Get("taps", ""), "one tap")
	AssertEqual(2, Rows[3].Get("taps", ""), "two taps")
	AssertEqual("char:★", Rows[1]["steps"][1]["key"], "the star key is shown by its sign")
}
Test("keyboard map rows: a sequence says how many taps it takes", _KMR_SequenceTaps)

_KMR_Header() {
	Label := (Value) => Value
	Plain := StrReplace(_LayMgrWeb_Json(KeyboardMapSnapshot(Map("label", Label, "hold_label", Label)).Snapshot()), Chr(34), "'")
	AssertEqual("{'labels':{},'layout':'','levels':{},'os':'windows','paused':false,'rows':[],'schema':1}", Plain)
	Full := StrReplace(_LayMgrWeb_Json(KeyboardMapSnapshot(Map("label", Label, "hold_label", Label, "paused", true,
		"layout", "ergopti", "levels", Map("base", Map("KeyQ", "a")))).Snapshot()), Chr(34), "'")
	AssertEqual("{'labels':{},'layout':'ergopti','levels':{'base':{'KeyQ':'a'}},'os':'windows','paused':true,'rows':[],'schema':1}", Full)
}
Test("keyboard map rows: the snapshot says the system, the layout and the pause", _KMR_Header)
