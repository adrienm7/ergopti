; tests/unit/keyboard/engine/test_keyboard_map.ahk

; ==============================================================================
; MODULE: My Keyboard (Windows)
; DESCRIPTION:
; The snapshot of « My keyboard » (keyboard/engine/keyboard_map.ahk) turns each
; case of _shared/tests/corpus/keyboard_map/snapshots.json into its rows, as the
; Lua builder does on macOS and Linux; its window
; (keyboard/ui/keyboard_map_window.ahk) shows what the engines hold in memory
; and accepts the page's three messages only.
; ==============================================================================

#Requires AutoHotkey v2.0





; Encodes a value as the parser gives it back, so a JSON true compares with one.
_KMAP_Plain(Value) => _LayMgrWeb_Json(JsonParse(_LayMgrWeb_Json(Value)))

_KMAP_Builder(Labels) => KeyboardMapSnapshot(Map("layout", "Test", "label", (Action) => Labels[Action],
	"hold_label", (Modifiers) => "held " . Modifiers,
	"dance_hold", (Value) => Map(Value == "ctrl" ? "modifier" : "action", Value)))

_KMAP_Replay(Labels, Vector) {
	State := Vector["state"]
	Snapshot := _KMAP_Builder(Labels)
	for Key in State.Get("tap_holds", [])
		Snapshot.TapHold(Key["id"], Key["fields"], Key.Get("on", true))
	for Pair in State.Get("pairs", [])
		Snapshot.Pair(Pair["first"], Pair["second"], Pair, Pair.Get("on", true))
	for Chord in State.Get("script", [])
		Snapshot.Script(Chord["slot"], Chord["action"], true)
	for Shortcut in State.Get("shortcuts", [])
		Snapshot.Shortcut(Shortcut["slot"], Shortcut["action"], true)
	for Key in State.Get("tap_keys", [])
		Snapshot.TapKey(Key["id"], Key["code"], Key["action"], true)
	if State.Has("layer")
		Snapshot.Layer(State["layer"], true)
	for Found in State.Get("sequences", [])
		Snapshot.Sequence(Found)
	for Gesture in State.Get("gestures", [])
		Snapshot.Gesture(Gesture["slot"], Gesture["where"], Gesture["action"], true)
	Built := Snapshot.Snapshot()
	AssertEqual(KeyboardMapSnapshot.SCHEMA, Built["schema"])
	AssertEqual(Vector["rows"].Length, Built["rows"].Length, "as many rows")
	for Index, Row in Vector["rows"]
		AssertEqual(_KMAP_Plain(Row), _KMAP_Plain(Built["rows"][Index]), "row " . Index)
	for Row in Built["rows"]
		AssertTrue(!Row.Has("action") || Built["labels"].Has(Row["action"]), "every action has its label")
}

_KMAP_RegisterCorpus() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\keyboard_map\snapshots.json", "UTF-8"))
	Replayed := 0
	for Vector in Corpus["cases"] {
		if (Vector["os"] != KeyboardMapSnapshot.OS)
			continue
		Replayed += 1
		Test("keyboard map corpus: " . Vector["id"] . " (keyboard-map-snapshot)", _KMAP_Replay.Bind(Corpus["labels"], Vector))
	}
	if !Replayed
		throw Error("The keyboard map corpus lost its Windows cases.")
}
_KMAP_RegisterCorpus()

_KMAP_Editors() {
	Snapshot := KeyboardMapSnapshot(Map("label", (Action) => Action, "hold_label", (Modifiers) => Modifiers,
		"editors", Map("layer", true)))
	Snapshot.Layer(Map("KeyW", "doc_start"), true)
	Snapshot.TapKey("number_row_left", "Backquote", "caps_word", true)
	Rows := Snapshot.Snapshot()["rows"]
	AssertEqual("layer", Rows[1]["ref"]["family"], "the layer opens its editor")
	AssertFalse(Rows[2].Has("ref"), "a family without an editor names none")
	AssertThrows(() => KeyboardMapSnapshot(Map()), "a snapshot without its label functions is refused")
}
Test("keyboard map: only the settings whose editor opens carry its reference (keyboard-map-edit)", _KMAP_Editors)

; Runs a body with one setting of each family in memory.
_KMAP_WithSettings(Body, *) {
	global TapHold, NavLayerWritten, KeyboardShortcutAssignments, GestureAssignments, TapKeyAssignments
	global ScriptShortcutAssignments, ScriptShortcutChordsOn, SCRIPT_SHORTCUT_SLOTS
	; Some of them are the boot's, which the suite does not run: they stay unassigned,
	; for a full save takes an assigned one as the sign that the boot has run.
	SavedTapHold := TapHold, SavedLayer := NavLayerWritten, SavedTapKeys := TapKeyAssignments
	SavedShortcuts := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	SavedGestures := IsSet(GestureAssignments) ? GestureAssignments : unset
	SavedChords := IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset
	SavedChordsOn := IsSet(ScriptShortcutChordsOn) ? ScriptShortcutChordsOn : unset
	SavedSlots := IsSet(SCRIPT_SHORTCUT_SLOTS) ? SCRIPT_SHORTCUT_SLOTS : unset
	try {
		TapHold := Map("keys", Map("caps_lock", Map("enabled", true, "tap_action", "enter", "hold_modifier", "ctrl",
			"tap_action_2", "copy", "hold_after_taps_1", "nav")))
		NavLayerWritten := Map("KeyW", "doc_start")
		KeyboardShortcutAssignments := Map("primary_g", "search", "physical_ctrl_KeyG", "paste")
		GestureAssignments := Map("tap_3", "copy")
		TapKeyAssignments := Map("number_row_left", "caps_word")
		ScriptShortcutChordsOn := true
		SCRIPT_SHORTCUT_SLOTS := ["script_altgr_enter", "script_altgr_backspace"]
		ScriptShortcutAssignments := Map("script_altgr_enter", "script_reload", "script_altgr_backspace", "none")
		Body.Call()
	} finally {
		TapHold := SavedTapHold, NavLayerWritten := SavedLayer
		KeyboardShortcutAssignments := IsSet(SavedShortcuts) ? SavedShortcuts : unset
		GestureAssignments := IsSet(SavedGestures) ? SavedGestures : unset, TapKeyAssignments := SavedTapKeys
		ScriptShortcutAssignments := IsSet(SavedChords) ? SavedChords : unset
		ScriptShortcutChordsOn := IsSet(SavedChordsOn) ? SavedChordsOn : unset
		SCRIPT_SHORTCUT_SLOTS := IsSet(SavedSlots) ? SavedSlots : unset
	}
}

_KMAP_Live() {
	Snapshot := KeyboardMap_Snapshot()
	Families := ""
	Opened := 0
	for Row in Snapshot["rows"]
		Opened += Row["family"] == "tap_hold" && Row.Get("taps", 1) == 2 && Row.Get("opens", "") == "nav"
	AssertEqual(1, Opened, "a hold after one tap opens its layer")
	for Row in Snapshot["rows"]
		Families .= Row["family"] . ":" . Row.Get("action", Row.Get("binding", "")) . " "
	for Wanted in ["tap_hold:enter ", "tap_hold:hold:ctrl ", "layer:doc_start ", "shortcut:search ", "key:caps_word ", "script:script_reload ", "gesture:copy "]
		AssertTrue(InStr(Families, Wanted) > 0, Wanted . "is in " . Families)
	Placed := ""
	for Row in Snapshot["rows"]
		if Row["family"] == "shortcut" && Row.Get("action", "") == "paste"
			Placed .= Row["modifiers"][1] . "+" . Row["keys"][1]
	AssertEqual("ctrl+KeyG", Placed, "a shortcut bound to a position is on that key")
	AssertTrue(Snapshot["levels"].Has("base"), "the first level is always given")
	AssertTrue(JsonParse(_LayMgrWeb_Json(Snapshot)) is Map, "the snapshot can be sent")
	for Action, Label in Snapshot["labels"]
		AssertTrue(Label is String && Label != "", Action . " has a name")
}
Test("keyboard map: the window shows what the engines hold in memory (keyboard-map-live)", _KMAP_WithSettings.Bind(_KMAP_Live))

_KMAP_BuiltinLevels() {
	Text := (Value) => Map("text", Value)
	Spec := Map("terminators", Map("Diaresis", "¨"), "number_row_base", Map("SC002", Text("1")), "levels", Map(
		"base", Map("SC010", Map("dead", "Diaresis"), "SC011", Text("e")), "base_plus", Map("SC010", Text("j")),
		"shift", Map("SC011", Map("wrap", "E")), "altgr_number_row", Map(), "altgr_number_row_shift", Map(),
		"altgr_rows", Map("SC011", Map("none", true)), "altgr_rows_shift", Map(),
		"altgr_plus", Map("SC011", Map("word", "ou")), "altgr_plus_shift", Map("SC010", Map("dead", "Diaresis"))))
	Keys := Map("Digit1", "SC002", "KeyQ", "SC010", "KeyW", "SC011")
	Plain := KeyboardMap_BuiltinLevels(Spec, false, Keys)
	AssertEqual('{"altgr":{},"base":{"Digit1":"1","KeyQ":{"dead":"¨"},"KeyW":"e"},"shift":{"KeyW":"E"},"shift_altgr":{}}',
		_LayMgrWeb_Json(Plain))
	Plus := KeyboardMap_BuiltinLevels(Spec, true, Keys)
	AssertEqual("j", Plus["base"]["KeyQ"], "the Plus variant replaces the keys it moves")
	AssertEqual("ou", Plus["altgr"]["KeyW"])
	AssertEqual("¨", Plus["shift_altgr"]["KeyQ"]["dead"])
}
Test("keyboard map: the built-in layout gives its four levels (keyboard-map-levels)", _KMAP_BuiltinLevels)

; Each key the real Ergopti layouts type on is shown: none looks empty.
_KMAP_RealLayouts() {
	Keys := PhysicalSlots.Load().Native
	for Plus in [false, true] {
		Base := KeyboardMap_BuiltinLevels(_EKT_Spec(), Plus, Keys)["base"]
		Missing := ""
		for Code in StrSplit("KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight Backslash KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote IntlBackslash KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash Backquote Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal", " ")
			if !Base.Has(Code)
				Missing .= Code . " "
		AssertEqual("", Missing, "a key the layout has must not look empty")
	}
}
Test("keyboard map: every character key of the built-in layouts is shown (keyboard-map-levels)", _KMAP_RealLayouts)

_KMAP_Messages() {
	Calls := []
	Ports := Map("send", () => Calls.Push("send"), "edit", (Ref) => Calls.Push(Ref["family"]), "close", () => Calls.Push("close"))
	AssertTrue(KeyboardMap_HandleMessage(Map("action", "refresh"), Ports))
	AssertTrue(KeyboardMap_HandleMessage(Map("action", "edit", "ref", Map("family", "tap_hold", "key", "caps_lock", "slot", "tap")), Ports))
	AssertTrue(KeyboardMap_HandleMessage(Map("action", "close"), Ports))
	AssertEqual(3, Calls.Length)
	AssertEqual("send", Calls[1])
	AssertEqual("tap_hold", Calls[2])
	AssertEqual("close", Calls[3])
	for Refused in [Map("action", "edit", "ref", "layer"), Map("action", "edit", "ref", Map("family", "tap_hold", "key", "tab", "slot", "tap")), Map("action", "run"), ""]
		AssertFalse(KeyboardMap_HandleMessage(Refused, Ports), "refused")
	AssertEqual(3, Calls.Length, "a refused message calls nothing")
}
Test("keyboard map: the page's messages reach their owner, the others are refused (keyboard-map-messages)", _KMAP_WithSettings.Bind(_KMAP_Messages))
