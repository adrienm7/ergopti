; keyboard/ui/keyboard_map_window.ahk

; ==============================================================================
; MODULE: My Keyboard Window (WebView2 host)
; DESCRIPTION:
; « My keyboard » (_shared/ui/keyboard_map) in its own window, as on macOS and
; Linux: gives the page what the engines hold in memory, through
; keyboard/engine/keyboard_map.ahk, and opens a setting's own editor when the
; page asks. The tray root's row and the open_keyboard_map action open it.
;
; FEATURES & RATIONALE:
; 1. Every row comes from the owner that runs it, and nothing is read from a
;    file again: a setting the driver refused is not shown.
; 2. The snapshot is built when the page asks, on ready and when the window
;    takes the focus again: a closed window costs nothing.
; 3. The window opens while paused (RunsWhilePaused): what is set is worth
;    reading then too, and the page says that none of it runs.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Contract constants =======
; =====================================
; =====================================

; The page's id in apps.manifest.json, which names its folder too.
global KEYBOARD_MAP_APP_ID := WindowApp.KEYBOARD_MAP
; The editor of each family of settings, given the reference of the row changed:
; the ones their menu rows open.
global KEYBOARD_MAP_EDITORS := Map(
	"layer", (Ref) => GestureToggleOrFocusUI("studio_nav"),
	"sequences", (Ref) => ShortcutSequencesEditor_Open(),
	"tap_hold", _KeyboardMap_EditTapHold,
	"pair", _KeyboardMap_EditPair,
	"script", (Ref) => ScriptShortcutOpenPicker(Ref["slot"]),
	"shortcut", (Ref) => ShowKeyboardShortcutPicker(Ref["slot"]),
	"tap_key", (Ref) => TapKeyOpenPicker(Ref["id"], TapKeyDisplayName(Ref["id"])),
	"gesture", (Ref) => GestureSlotOpenPicker(Ref["slot"]))





; ==========================
; ==========================
; ======= 2/ Opening =======
; ==========================
; ==========================

/**
 * Opens the window, or brings the open one to the front: the tray root's row
 * and the open_keyboard_map action.
 * @returns {Boolean} Whether the window is shown.
 */
KeyboardMap_Open(*) {
	global KEYBOARD_MAP_APP_ID
	return WebViewHost.TryOpen(KEYBOARD_MAP_APP_ID, Map(
		"Title", t("keyboard_map.window_title"),
		"RunsWhilePaused", true,
		"OnReady", _KeyboardMap_Send,
		"OnMessage", _KeyboardMap_OnMessage)) ? true : false
}

_KeyboardMap_Send(Host) {
	Host.Eval("if(window.receiveKeyboardMap)window.receiveKeyboardMap(" . _LayMgrWeb_Json(KeyboardMap_Snapshot()) . ")")
}

_KeyboardMap_OnMessage(Host, Payload) {
	global KEYBOARD_MAP_EDITORS
	KeyboardMap_HandleMessage(Payload, Map(
		"send", () => _KeyboardMap_Send(Host),
		"edit", (Ref) => KEYBOARD_MAP_EDITORS[Ref["family"]].Call(Ref),
		"close", () => Host.Close()))
}

/**
 * Handles one message of the page.
 * @param {Map} Payload - "action": "refresh", "close", or "edit" with "ref".
 * @param {Map} Ports - "send" and "close", called without argument, and "edit", called
 *   with the reference of a setting the last snapshot showed.
 * @returns {Boolean} Whether the message was accepted.
 */
KeyboardMap_HandleMessage(Payload, Ports) {
	Action := (Payload is Map) ? Payload.Get("action", "") : ""
	Ref := (Payload is Map) ? Payload.Get("ref", "") : ""
	if (Action == "refresh")
		Ports["send"].Call()
	else if (Action == "close")
		Ports["close"].Call()
	else if (Action == "edit" && KeyboardMap_Shows(Ref))
		Ports["edit"].Call(Ref)
	else {
		LoggerWarn("KeyboardMap", "Refused a keyboard map message outside the allowlist.")
		return false
	}
	return true
}

/**
 * Whether a setting set now carries this reference, so that a page can only
 * open the editor of what it was shown.
 * @param {Any} Ref
 * @returns {Boolean}
 */
KeyboardMap_Shows(Ref) {
	if !(Ref is Map)
		return false
	Asked := _LayMgrWeb_Json(Ref)
	for Row in KeyboardMap_Snapshot()["rows"]
		if Row.Has("ref") && _LayMgrWeb_Json(Row["ref"]) == Asked
			return true
	return false
}

_KeyboardMap_EditTapHold(Ref) {
	Name := _KeyboardMap_KeyLabel(TapHoldKeyDefs(), Ref["key"])
	if TapDanceIsField(Ref["slot"])
		return _TH_MakeDancePickerFn(Ref["key"], Name, Ref["slot"], _KeyboardMap_IsDanceHold(Ref["slot"])).Call()
	return (Ref["slot"] == "hold" ? _TH_MakeHoldPickerFn(Ref["key"], Name) : _TH_MakeTapPickerFn(Ref["key"], Name, "")).Call()
}

_KeyboardMap_IsDanceHold(Field) {
	for Name in TapDanceHoldFields()
		if (Name == Field)
			return true
	return false
}

_KeyboardMap_EditPair(Ref) {
	Keys := KeyCombinationKeyDefs()
	return KeyCombinationOpenPicker(KeyCombinationPairId(Ref["first"], Ref["second"]),
		_KeyboardMap_KeyLabel(Keys, Ref["first"]) . " + " . _KeyboardMap_KeyLabel(Keys, Ref["second"]), Ref["slot"])
}

; The translated name of a key of a catalogue.
_KeyboardMap_KeyLabel(Defs, Id) {
	for KeyDef in Defs
		if (KeyDef["id"] == Id)
			return t(KeyDef["i18n"])
	throw ValueError("The key catalogue has no such key.", -1, Id)
}





; ===========================
; ===========================
; ======= 3/ Snapshot =======
; ===========================
; ===========================

/**
 * What every key does now.
 * @returns {Map} The snapshot of keyboard/engine/keyboard_map.ahk.
 */
KeyboardMap_Snapshot() {
	global KEYBOARD_MAP_EDITORS
	Live := !A_IsSuspended
	Snapshot := KeyboardMapSnapshot(Map("paused", !Live, "layout", LayoutManager_ActiveId(),
		"levels", _KeyboardMap_Levels(), "editors", KEYBOARD_MAP_EDITORS,
		"label", (Action) => GestureActionDisplayLabel(Action), "hold_label", (Modifiers) => KeyNameComboLabel(Modifiers),
		"dance_hold", _KeyboardMap_DanceHold))
	_KeyboardMap_AddTapHolds(Snapshot, Live)
	_KeyboardMap_AddPairs(Snapshot, Live)
	_KeyboardMap_AddShortcuts(Snapshot, Live)
	for Found in ShortcutSequencesList()
		Snapshot.Sequence(Found)
	_KeyboardMap_AddGestures(Snapshot, Live)
	return Snapshot.Snapshot()
}

; The tap-hold keys and the navigation layer their holds open.
_KeyboardMap_AddTapHolds(Snapshot, Live) {
	global TapHold, NavLayerWritten
	On := Live && IsCategoryGated("TapHolds")
	Keys := MasterGateDesiredTapHold(TapHold)["keys"]
	for KeyDef in TapHoldKeyDefs()
		if Keys.Has(KeyDef["id"])
			Snapshot.TapHold(KeyDef["id"], Keys[KeyDef["id"]], On)
	Snapshot.Layer(NavLayerWritten, On)
}

; What a hold after some taps does, as the tap dance runs it: a layer, modifiers or an action.
_KeyboardMap_DanceHold(Value) {
	Value := Trim(Value)
	if _KeyCombinationHoldIsLayer(Value)
		return Map("layer", Value)
	Parts := _TapHoldHoldModifierParts(Value, &Invalid)
	return Map(!Invalid.Length && Parts.Length ? "modifier" : "action", Value)
}

; The ordered pairs of keys and the pairs pressed together.
_KeyboardMap_AddPairs(Snapshot, Live) {
	On := Live && KeyCombinationsAreOn()
	Ids := KeyCombinationKeyIds()
	for First in Ids
		for Second in Ids {
			if (First == Second)
				continue
			Pair := KeyCombinationPairId(First, Second)
			Hold := KeyCombinationHoldOf(Pair)
			Slots := Map("tap", KeyCombinationTapOf(Pair),
				"hold", Map(_KeyCombinationHoldIsLayer(Hold) ? "layer" : "modifier", Hold))
			; A chord has one entry for its two orders.
			if (KeyCombinationChordOwnerPair(Pair) == Pair)
				Slots["chord"] := KeyCombinationChordOf(Pair)
			Snapshot.Pair(First, Second, Slots, On)
		}
}

; The shortcuts, the chords that manage the app and the number-row tap keys.
_KeyboardMap_AddShortcuts(Snapshot, Live) {
	global KeyboardShortcutAssignments, SCRIPT_SHORTCUT_SLOTS
	global TapKeyAssignments, TAP_KEY_SCANCODES
	On := Live && IsCategoryGated("Shortcuts")
	Physical := _KeyboardMap_Keys()
	for Slot, Action in KeyboardShortcutAssignments
		Snapshot.Shortcut(Slot, Action, On, (Name) => Physical.Parse(Name))
	Chords := ScriptShortcutLiveChords()["assignments"]
	for Slot in SCRIPT_SHORTCUT_SLOTS
		; A chord that leaves the pause runs while it lasts.
		Snapshot.Script(Slot, Chords[Slot], ScriptShortcutSlotRunsAction(Slot))
	for Code, Sc in Physical.Native
		for Id, ScanCode in TAP_KEY_SCANCODES
			if (Sc == Format("SC{:03X}", ScanCode))
				Snapshot.TapKey(Id, Code, TapKeyAssignments.Get(Id, ""), On)
}

; The touchpad and mouse gestures.
_KeyboardMap_AddGestures(Snapshot, Live) {
	global GestureAssignments, Features
	On := Live && MasterGateDesiredFeatures(Features)["gestures"].Get("enabled", true)
	for Slot, Action in GestureAssignments
		Snapshot.Gesture(Slot, t("gesture.slots." . Slot), Action, On)
}

; The registry of physical keys, W3C code -> scan code, read once.
_KeyboardMap_Keys() {
	static Keys := 0
	if !IsObject(Keys)
		Keys := PhysicalSlots.Load()
	return Keys
}

; What a key types on one level, from a layout descriptor ("Kind" and "Text").
_KeyboardMap_PutCell(Cells, Code, Found) {
	if (Found["Kind"] == "text")
		Cells[Code] := Found["Text"]
	else if (Found["Kind"] == "dead")
		Cells[Code] := Map("dead", Found["Text"])
}

/**
 * What the layout in use types on each key: the four levels of the emulated
 * registry layout or of the built-in Ergopti one, over the first level of the
 * system's, the only one Windows is asked for: a key the emulation leaves alone
 * (a row switched off) shows what it types.
 * @returns {Map} Level -> W3C code -> text, or Map("dead", accent).
 */
_KeyboardMap_Levels() {
	global ERGOPTI_SPEC
	Keys := _KeyboardMap_Keys().Native
	Typed := KLPF_SystemKeycodeLayout()
	Base := Map()
	for Code, Sc in Keys {
		Scan := RegExMatch(Sc, "^SC0([0-9A-F]{2})$", &Found) ? String(Integer("0x" . Found[1])) : ""
		if Typed.Has(Scan)
			Base[Code] := Typed[Scan]
	}
	Levels := Map()
	if BuiltinNumberRowIsActive() && IsObject(ERGOPTI_SPEC)
		Levels := KeyboardMap_BuiltinLevels(ERGOPTI_SPEC, ErgoptiLayout_PlusIsActive(), Keys)
	else if KeylayoutEmulation_LayerIsActive(ConfigLeaf.ERGOPTI_BASE)
		Levels := _KeyboardMap_RegistryLevels(Keys)
	for Code, Cell in Levels.Get("base", Map())
		Base[Code] := Cell
	Levels["base"] := Base
	return Levels
}

; The four levels of the emulated registry layout, W3C code -> what it types.
_KeyboardMap_RegistryLevels(Keys) {
	global KLE_Model, KLE_KeyCodes, KLE_LevelIndex
	Levels := Map()
	for Level in [["base", false, false], ["shift", true, false], ["altgr", false, true], ["shift_altgr", true, true]] {
		Index := KLE_LevelIndex[_KLE_ComboKey(Level[2], false, Level[3])]
		Levels[Level[1]] := Cells := Map()
		for Code, Sc in Keys
			if KLE_KeyCodes.Has(Sc) && LayoutRowIsEmulated(Sc)
				_KeyboardMap_PutCell(Cells, Code, Keylayout_Resolve(KLE_Model, Index, KLE_KeyCodes[Sc]))
	}
	return Levels
}

/**
 * The four levels of the built-in Ergopti emulation.
 * @param {Map} Spec - ErgoptiLayout_BuildSpec result.
 * @param {Boolean} Plus - Whether the Plus variant is the one that runs.
 * @param {Map} Keys - W3C code -> scan code.
 * @returns {Map} As _KeyboardMap_Levels.
 */
KeyboardMap_BuiltinLevels(Spec, Plus, Keys) {
	Tables := Spec["levels"]
	Levels := Map()
	; The last table that has a key wins, as the layers register: the Plus variant over the plain one.
	for Name, Sources in Map("base", [Spec["number_row_base"], Tables["base"]], "shift", [Tables["shift"]],
		"altgr", [Tables["altgr_number_row"], Tables["altgr_rows"]],
		"shift_altgr", [Tables["altgr_number_row_shift"], Tables["altgr_rows_shift"]]) {
		Overlay := Map("base", "base_plus", "altgr", "altgr_plus", "shift_altgr", "altgr_plus_shift").Get(Name, "")
		if Plus && Overlay != ""
			Sources.Push(Tables[Overlay])
		Levels[Name] := Cells := Map()
		for Code, Sc in Keys {
			if !LayoutRowIsEmulated(Sc)
				continue
			Descriptor := 0
			for Source in Sources
				Descriptor := Source.Get(Sc, Descriptor)
			if IsObject(Descriptor)
				_KeyboardMap_PutCell(Cells, Code, _DigitRowBuiltinDescriptor(Descriptor, Spec["terminators"]))
		}
	}
	return Levels
}
