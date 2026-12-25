; layouts/engine/keylayout/source_emulation.ahk

; ==============================================================================
; MODULE: Layout Source Emulation Engine (Windows)
; DESCRIPTION:
; Performs the records of an Ergopti layout source that no .keylayout holds:
; custom modifiers (held or locked) and the layers they select, key-chord
; mappings, shortcuts sending another key, tap-holds and remaps of system keys.
; It reads the emulation table the one source compiler writes
; (_shared/ui/layout_composer/source_compiler.js, compileEmulation) and is the
; AutoHotkey port of _shared/layouts/engine/composer/source_emulation.lua: every driver and
; the web emulation replay the same vectors
; (_shared/tests/corpus/layouts/source/emulation_vectors.json).
;
; FEATURES & RATIONALE:
; 1. Pure: no hotkey, no file, no clock. The caller passes the press time in
;    milliseconds and performs the returned actions in order
;    (emulation.ahk owns the hotkeys and the sends).
; 2. TN2056 selection: the first layer whose selector the held modifiers match
;    wins, a required modifier must be held and every held one must be allowed;
;    an unsided id (alt) matches either side, two sides never match. An
;    emulated layer types nothing on a key it does not map.
; 3. Tap-holds follow the shared typing rule: a press under a pending key
;    before its threshold types the tap first, a press after it, or the
;    threshold passing (tick), starts the hold.
; 4. Fail fast: a table of another format or version, or one naming an
;    undeclared layer or modifier, throws at compile time, never on a key.
; 5. A dead key of an emulated layer composes with the next key, native layers
;    included (the table's compose_keys), as TN2056 does: a rule's text or next
;    dead key, else the terminator before the key. Its auto-repeat and release
;    type nothing. While AltGr holds a custom modifier, the AltGr the driver
;    reports (alt_right) is that key's, never a level of its own.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

/**
 * The table format and version the engine performs.
 * @param {String} Name - "format" or "version".
 * @returns {String|Integer}
 */
SourceEmulation_Contract(Name) {
	switch Name {
		case "format": return "ergopti-layout-emulation"
		case "version": return 1
	}
	throw ValueError("Unknown source emulation contract field.", -1, Name)
}

/**
 * The built-in modifiers a driver reports, in the order key actions name them.
 * @returns {Array}
 */
SourceEmulation_Reported() {
	static Reported := ["shift", "control", "alt", "alt_right", "meta", "caps_lock"]
	return Reported
}

; The layout table field that lists tap-hold keys. It is a field of the emulation table,
; not the [tap_holds] configuration section that shares its spelling.
_SrcEmu_TapHoldsField() {
	return "tap_holds" ; config-key-literal-ok
}

; The built-in modifiers that have a left and a right key.
_SrcEmu_Sided() {
	static Sided := Map("shift", true, "control", true, "alt", true, "meta", true)
	return Sided
}

; The key whose AltGr the driver reports as alt_right.
_SrcEmu_AltGrKey() => "AltRight"





; ===========================
; ===========================
; ======= 2/ Matching =======
; ===========================
; ===========================

; The modifier family of an id: shift for shift_left and shift_right. A custom
; id is its own family, whatever its spelling.
_SrcEmu_Family(Id) {
	if RegExMatch(Id, "^(.*?)_(left|right)$", &Match) && _SrcEmu_Sided().Has(Match[1])
		return Match[1]
	return Id
}

; Whether a selector modifier id stands for a held one.
_SrcEmu_Covers(Spec, Held) {
	if Spec == Held
		return true
	if _SrcEmu_Family(Spec) != _SrcEmu_Family(Held)
		return false
	return _SrcEmu_Family(Spec) == Spec || _SrcEmu_Family(Held) == Held
}

_SrcEmu_AnyCovers(List, Held) {
	for Spec in List
		if _SrcEmu_Covers(Spec, Held)
			return true
	return false
}

/**
 * Whether a selector matches the held modifier ids exactly (TN2056).
 * @param {Map} Selector - "required" and "optional" Arrays of ids.
 * @param {Array} Pressed - The held modifier ids.
 * @returns {Boolean}
 */
SourceEmulation_SelectorMatches(Selector, Pressed) {
	for Required in Selector["required"] {
		Held := false
		for Id in Pressed {
			if _SrcEmu_Covers(Required, Id) {
				Held := true
				break
			}
		}
		if !Held
			return false
	}
	for Id in Pressed
		if !_SrcEmu_AnyCovers(Selector["required"], Id) && !_SrcEmu_AnyCovers(Selector["optional"], Id)
			return false
	return true
}





; ==============================
; ==============================
; ======= 3/ Compilation =======
; ==============================
; ==============================

; Checks one mapping of the table and copies it. A dead key must be one of the
; table's; a text's compose identity, when it differs from the text, is kept.
; A repeat key reaches one or two characters back; a magic key names one of
; the table's magic tables (an empty Map admits none).
_SrcEmu_MappingOf(Value, Where, DeadKeys, MagicTables) {
	if Value is Map {
		Depth := Value.Get("repeat", 0)
		if (Depth is Integer) && (Depth == 1 || Depth == 2) {
			; With a text of its own, the key types it where there is nothing to repeat.
			if !Value.Has("text")
				return Map("repeat", Depth)
			if !(Value["text"] is String) || Value["text"] == ""
				throw Error("The emulation table holds a malformed mapping at " . Where . ".")
			return Map("repeat", Depth, "text", Value["text"])
		}
		if (Value.Get("magic", 0) is String) && MagicTables.Has(Value["magic"]) {
			; With a text of its own, the key types it where no rule applies.
			if !Value.Has("text")
				return Map("magic", Value["magic"])
			if !(Value["text"] is String) || Value["text"] == ""
				throw Error("The emulation table holds a malformed mapping at " . Where . ".")
			return Map("magic", Value["magic"], "text", Value["text"])
		}
		if Value.Get("text", 0) is String {
			if !Value.Has("compose")
				return Map("text", Value["text"])
			if Value["compose"] is String
				return Map("text", Value["text"], "compose", Value["compose"])
			throw Error("The emulation table holds a malformed mapping at " . Where . ".")
		}
		if Value.Get("key", 0) is String {
			Modifiers := []
			if Value.Get("modifiers", 0) is Array
				for Id in Value["modifiers"]
					Modifiers.Push(Id)
			return Map("key", Value["key"], "modifiers", Modifiers)
		}
		if Value.Get("disabled", "") == 1
			return Map("disabled", true)
		if (Value.Get("dead_key", 0) is String) && DeadKeys.Has(Value["dead_key"])
			return Map("dead_key", Value["dead_key"])
	}
	throw Error("The emulation table holds a malformed mapping at " . Where . ".")
}

; What a native layer's key answers a pending dead key with: a text, or a dead
; key of the .keylayout, named whether the table emulates it or not.
_SrcEmu_ComposeKeyOf(Value, Where, DeadKeys) {
	if (Value is Map) && (Value.Get("dead_key", 0) is String)
		return Map("dead_key", Value["dead_key"])
	Mapping := _SrcEmu_MappingOf(Value, Where, DeadKeys, Map())
	if !Mapping.Has("text")
		throw Error("The emulation table holds a malformed mapping at " . Where . ".")
	return Mapping
}

; Checks one rule table of a dead key: input -> its text, its next dead key, or both.
_SrcEmu_DeadOutcomes(Rules, Where, Source) {
	if !(Rules is Map)
		throw Error("The emulation table holds a malformed dead key at " . Where . ".")
	Out := Map()
	for Input, Rule in Rules {
		Valid := (Rule is Map) && (!Rule.Has("text") || Rule["text"] is String)
			&& (!Rule.Has("next") || ((Rule["next"] is String) && Source.Has(Rule["next"])))
			&& (Rule.Has("text") || Rule.Has("next"))
		if !Valid
			throw Error("The emulation table holds a malformed dead key at " . Where . "." . Input . ".")
		Out[Input] := Map("text", Rule.Get("text", 0), "next", Rule.Get("next", ""))
	}
	return Out
}

; How many characters (code points, a surrogate pair counting one) a text holds.
_SrcEmu_CodePoints(Text) {
	Count := 0
	Pos := 1
	while Pos <= StrLen(Text) {
		Count += 1
		Pos += (Ord(SubStr(Text, Pos, 2)) > 0xFFFF) ? 2 : 1
	}
	return Count
}

; Checks the table's magic keys' tables: each rule types one text after its
; context; the fallback when no rule's context ends the text typed. A rule or
; fallback types at most "magic_types_max" characters (the source model's
; context_keys.types_max).
_SrcEmu_MagicOf(Table) {
	Out := Map()
	if !Table.Has("magic")
		return Out
	Source := Table["magic"]
	if !(Source is Map)
		throw Error("The emulation table holds malformed magic keys.")
	if Source.Count > 0 && !(Table.Get("magic_types_max", 0) is Integer && Table["magic_types_max"] > 0)
		throw Error("The emulation table holds magic keys without magic_types_max.")
	Longest := Source.Count > 0 ? Table["magic_types_max"] : 0
	for Id, Entry in Source {
		if !(Entry is Map) || !(Entry.Get("rules", 0) is Array) || !(Entry.Get("fallback", 0) is String)
			throw Error("The emulation table holds a malformed magic key at magic." . Id . ".")
		if _SrcEmu_CodePoints(Entry["fallback"]) > Longest
			throw Error("The emulation table holds a fallback longer than " . Longest . " characters at magic." . Id . ".")
		Rules := []
		for Index, Rule in Entry["rules"] {
			if !(Rule is Map) || !(Rule.Get("after", 0) is String) || Rule["after"] == ""
					|| !(Rule.Get("types", 0) is String) || Rule["types"] == ""
					|| _SrcEmu_CodePoints(Rule["types"]) > Longest
				throw Error("The emulation table holds a malformed rule at magic." . Id . ".rules[" . Index . "].")
			Rules.Push(Map("after", Rule["after"], "types", Rule["types"]))
		}
		Out[Id] := Map("rules", Rules, "fallback", Entry["fallback"])
	}
	return Out
}

/**
 * What a repeat or magic key types after a text: the character "repeat"
 * places back (a surrogate pair is one character), or the rule whose context
 * is the longest end of the text, else the table's fallback; "" when it types
 * nothing. The definition of _shared/tests/corpus/layouts/magic_vectors.json,
 * as the web and Lua engines and the Studio's analysis.
 * @param {Map} MagicTables - Id -> Map("rules", [Map("after", "types")], "fallback").
 * @param {Map} Mapping - Map("repeat", 1|2) or Map("magic", Id).
 * @param {String} Before - The text typed so far.
 * @returns {String}
 */
SourceEmulation_ContextText(MagicTables, Mapping, Before) {
	if Mapping.Has("repeat") {
		At := StrLen(Before) + 1, Width := 0
		Loop Mapping["repeat"] {
			At -= 1
			if At < 1
				return Mapping.Has("text") ? Mapping["text"] : ""
			Width := 1
			Unit := Ord(SubStr(Before, At, 1))
			; Ord reads a whole pair at its high half: a low half steps back onto it.
			if At > 1 && Unit >= 0xDC00 && Unit <= 0xDFFF {
				High := NumGet(StrPtr(Before), (At - 2) * 2, "UShort")
				if High >= 0xD800 && High <= 0xDBFF
					At -= 1, Width := 2
			}
		}
		return SubStr(Before, At, Width)
	}
	Table := MagicTables[Mapping["magic"]]
	Best := 0
	for Rule in Table["rules"] {
		Length := StrLen(Rule["after"])
		if StrLen(Before) >= Length && SubStr(Before, -Length) == Rule["after"]
				&& (!(Best is Map) || Length > StrLen(Best["after"]))
			Best := Rule
	}
	if Best is Map
		return Best["types"]
	; A magic key with a text of its own types it, not the table's fallback.
	return Mapping.Has("text") ? Mapping["text"] : Table["fallback"]
}

; Checks the table's dead keys: each rule types a text, leads to a dead key, or both.
_SrcEmu_DeadKeysOf(Table) {
	DeadKeys := Map()
	if !Table.Has("dead_keys")
		return DeadKeys
	Source := Table["dead_keys"]
	if !(Source is Map)
		throw Error("The emulation table holds malformed dead keys.")
	for Id, Dead in Source {
		Where := "dead_keys." . Id
		if !(Dead is Map) || !(Dead.Get("terminator", 0) is String)
			throw Error("The emulation table holds a malformed dead key at " . Where . ".")
		DeadKeys[Id] := Map("terminator", Dead["terminator"],
			"inputs", _SrcEmu_DeadOutcomes(Dead.Get("inputs", 0), Where . ".inputs", Source),
			"dead_inputs", _SrcEmu_DeadOutcomes(Dead.Get("dead_inputs", 0), Where . ".dead_inputs", Source))
	}
	return DeadKeys
}

; Copies an array of modifier ids, refusing an undeclared one.
_SrcEmu_IdsOf(List, Known, Where) {
	if !(List is Array)
		throw Error("The emulation table holds no modifier list at " . Where . ".")
	Out := []
	for Id in List {
		if !(Id is String) || !Known.Call(Id)
			throw Error("The emulation table names the unknown modifier '" . String(Id) . "' at " . Where . ".")
		Out.Push(Id)
	}
	return Out
}

_SrcEmu_List(Table, Name) {
	Value := Table.Get(Name, [])
	if !(Value is Array)
		throw Error("The emulation table holds a malformed " . Name . " list.")
	return Value
}

/**
 * Compiles a decoded emulation table into the lookups the key path walks.
 * @param {Map} Table - The decoded JSON of compileEmulation.
 * @returns {Map} The model.
 * @throws {Error} On any malformed or inconsistent record.
 */
SourceEmulation_Compile(Table) {
	if !(Table is Map) || Table.Get("format", "") !== SourceEmulation_Contract("format")
			|| !(Table.Get("version", "") is Integer) || Table["version"] != SourceEmulation_Contract("version")
		throw Error("The layout emulation table is not an " . SourceEmulation_Contract("format") . " version "
			. SourceEmulation_Contract("version") . " table.")
	Model := Map("layout", Table.Get("layout", ""), "modifier_keys", Map(), "custom", Map(), "layers", [],
		"layer_by_id", Map(), "shortcuts", [], _SrcEmu_TapHoldsField(), Map(), "remaps", Map(),
		"dead_keys", _SrcEmu_DeadKeysOf(Table), "magic", _SrcEmu_MagicOf(Table))
	for Modifier in _SrcEmu_List(Table, "modifiers") {
		if !(Modifier is Map) || !(Modifier.Get("id", 0) is String)
				|| (Modifier.Get("mode", "") !== "held" && Modifier.Get("mode", "") !== "locked")
			throw Error("The emulation table holds a malformed custom modifier.")
		Model["custom"][Modifier["id"]] := Modifier["mode"]
		for Key in _SrcEmu_List(Modifier, "keys") {
			if Model["modifier_keys"].Has(Key)
				throw Error("Two custom modifiers share the key " . Key . ".")
			Model["modifier_keys"][Key] := Map("id", Modifier["id"], "mode", Modifier["mode"])
		}
	}
	; Kana is a built-in no driver reports: the targets compile its layers to
	; their native AltGr level, so a selector naming it never matches here.
	Known(Id) {
		for Reported in SourceEmulation_Reported()
			if Reported == Id
				return true
		return Id == "kana" || Model["custom"].Has(Id) || _SrcEmu_Sided().Has(_SrcEmu_Family(Id))
	}
	for Index, Layer in _SrcEmu_List(Table, "layers") {
		if !(Layer is Map) || !(Layer.Get("id", 0) is String) || !(Layer.Get("selectors", 0) is Array)
				|| !(Layer.Get("keys", 0) is Map)
			throw Error("The emulation table holds a malformed layer.")
		Selectors := []
		for Position, Selector in Layer["selectors"] {
			Where := "layers[" . Index . "].selectors[" . Position . "]"
			if !(Selector is Map)
				throw Error("The emulation table holds no modifier list at " . Where . ".")
			Selectors.Push(Map("required", _SrcEmu_IdsOf(Selector.Get("required", 0), Known, Where),
				"optional", _SrcEmu_IdsOf(Selector.Get("optional", 0), Known, Where)))
		}
		Keys := Map()
		for Code, Value in Layer["keys"]
			Keys[Code] := _SrcEmu_MappingOf(Value, "layers." . Layer["id"] . "." . Code, Model["dead_keys"],
				Model["magic"])
		ComposeKeys := Map()
		if Layer.Has("compose_keys") {
			if !(Layer["compose_keys"] is Map)
				throw Error("The emulation table holds malformed compose keys at layers." . Layer["id"] . ".")
			for Code, Value in Layer["compose_keys"]
				ComposeKeys[Code] := _SrcEmu_ComposeKeyOf(Value, "layers." . Layer["id"] . ".compose_keys." . Code,
					Model["dead_keys"])
		}
		Native := Layer.Get("native", 0)
		Selectable := Layer.Get("selectable", 1)
		Compiled := Map("id", Layer["id"], "native", (Native is Integer) && Native == 1,
			"selectable", !((Selectable is Integer) && Selectable == 0), "selectors", Selectors, "keys", Keys,
			"compose_keys", ComposeKeys)
		Model["layers"].Push(Compiled)
		Model["layer_by_id"][Layer["id"]] := Compiled
	}
	for Index, Shortcut in _SrcEmu_List(Table, "shortcuts") {
		Where := "shortcuts[" . Index . "]"
		if !(Shortcut is Map) || !(Shortcut.Get("key", 0) is String) || !(Shortcut.Get("send_key", 0) is String)
			throw Error("The emulation table holds a malformed shortcut at " . Where . ".")
		Model["shortcuts"].Push(Map("key", Shortcut["key"],
			"modifiers", _SrcEmu_IdsOf(Shortcut.Get("modifiers", 0), Known, Where),
			"send_key", Shortcut["send_key"],
			"send_modifiers", _SrcEmu_IdsOf(Shortcut.Get("send_modifiers", 0), Known, Where)))
	}
	for Index, Entry in _SrcEmu_List(Table, _SrcEmu_TapHoldsField()) {
		Where := "tap_holds[" . Index . "]"
		Threshold := (Entry is Map) ? Entry.Get("threshold_ms", 0) : 0
		if !(Entry is Map) || !(Entry.Get("key", 0) is String) || !(Threshold is Integer) || Threshold <= 0
			throw Error("The emulation table holds a malformed tap-hold at " . Where . ".")
		if Entry.Has("hold_layer") == Entry.Has("hold_modifier")
			throw Error("A tap-hold of the emulation table needs one hold at " . Where . ".")
		if Entry.Has("hold_layer") && !Model["layer_by_id"].Has(Entry["hold_layer"])
			throw Error("A tap-hold holds the unknown layer '" . String(Entry["hold_layer"]) . "'.")
		if Entry.Has("hold_modifier") && !((Entry["hold_modifier"] is String) && Known(Entry["hold_modifier"]))
			throw Error("A tap-hold holds the unknown modifier '" . String(Entry["hold_modifier"]) . "'.")
		if Model[_SrcEmu_TapHoldsField()].Has(Entry["key"]) || Model["modifier_keys"].Has(Entry["key"])
			throw Error("The key " . Entry["key"] . " has two roles in the emulation table.")
		; A tap's text is chosen at its release, with no text typed before it to read.
		Tap := _SrcEmu_MappingOf(Entry.Get("tap", 0), Where . ".tap", Model["dead_keys"], Map())
		if Tap.Has("repeat")
			throw Error("The emulation table holds a malformed mapping at " . Where . ".tap.")
		Model[_SrcEmu_TapHoldsField()][Entry["key"]] := Map("key", Entry["key"],
			"tap", Tap,
			"hold_layer", Entry.Get("hold_layer", ""), "hold_modifier", Entry.Get("hold_modifier", ""),
			"threshold_ms", Threshold)
	}
	for Remap in _SrcEmu_List(Table, "remaps") {
		if !(Remap is Map) || !(Remap.Get("key", 0) is String) || !(Remap.Get("to", 0) is String)
			throw Error("The emulation table holds a malformed remap.")
		Model["remaps"][Remap["key"]] := Remap["to"]
	}
	return Model
}

/**
 * Whether a compiled table does anything a .keylayout does not.
 * @param {Map} Model - From SourceEmulation_Compile.
 * @returns {Boolean}
 */
SourceEmulation_HasRecords(Model) {
	if Model["modifier_keys"].Count || Model[_SrcEmu_TapHoldsField()].Count || Model["remaps"].Count
			|| Model["shortcuts"].Length
		return true
	for Layer in Model["layers"]
		if Layer["keys"].Count
			return true
	return false
}

/**
 * Every physical key (KeyboardEvent.code) the table gives a role, so the host
 * registers a hotkey on each: modifier, tap-hold, shortcut, remap and layer keys.
 * @param {Map} Model - From SourceEmulation_Compile.
 * @returns {Map} Code -> true.
 */
SourceEmulation_Keys(Model) {
	Codes := Map()
	for Code in Model["modifier_keys"]
		Codes[Code] := true
	for Code in Model[_SrcEmu_TapHoldsField()]
		Codes[Code] := true
	for Code in Model["remaps"]
		Codes[Code] := true
	for Shortcut in Model["shortcuts"]
		Codes[Shortcut["key"]] := true
	for Layer in Model["layers"]
		for Code in Layer["keys"]
			Codes[Code] := true
	return Codes
}

/**
 * Whether the table holds a custom modifier on a key, so the host takes that key
 * (Caps Lock, AltGr) as a plain key instead of its own role.
 * @param {Map} Model - From SourceEmulation_Compile.
 * @param {String} Code - KeyboardEvent.code.
 * @returns {Boolean}
 */
SourceEmulation_HoldsModifierKey(Model, Code) => Model["modifier_keys"].Has(Code)

/**
 * Whether one of the layers is emulated (no keyMap of the OS behind it): such a
 * layer types nothing on the keys it does not map, so the host takes every key.
 * @param {Map} Model - From SourceEmulation_Compile.
 * @returns {Boolean}
 */
SourceEmulation_HasEmulatedLayer(Model) {
	for Layer in Model["layers"]
		if !Layer["native"]
			return true
	return false
}





; ==========================
; ==========================
; ======= 4/ Session =======
; ==========================
; ==========================

/**
 * Starts performing a compiled table.
 * @param {Map} Model - From SourceEmulation_Compile.
 * @returns {Map} The session.
 */
SourceEmulation_NewSession(Model) {
	if !(Model is Map) || !(Model.Get("layers", 0) is Array)
		throw Error("A session needs a compiled table.")
	return Map("model", Model, "active", Map(), "held_keys", Map(), "pending", 0, "holds", [], "dead", "")
}

; Whether the driver reports a built-in modifier held, the AltGr a custom
; modifier holds left out.
_SrcEmu_Reports(Session, Held, Id) {
	if !Held.Get(Id, false)
		return false
	return Id != "alt_right" || Session["held_keys"].Get(_SrcEmu_AltGrKey(), "") != "modifier"
}

; The modifier ids held now: the driver's built-ins, then the active customs.
_SrcEmu_PressedIds(Session, Held) {
	Pressed := []
	for Id in SourceEmulation_Reported()
		if _SrcEmu_Reports(Session, Held, Id)
			Pressed.Push(Id)
	for Id in Session["active"]
		Pressed.Push(Id)
	return Pressed
}

; The built-in modifiers a key action keeps from the hand (Caps Lock is a lock).
_SrcEmu_HeldModifiers(Session, Held) {
	Out := []
	for Id in SourceEmulation_Reported()
		if Id != "caps_lock" && _SrcEmu_Reports(Session, Held, Id)
			Out.Push(Id)
	return Out
}

; The rule of the pending dead key a mapping answers, 0 when none.
_SrcEmu_DeadRule(Session, Mapping) {
	Dead := Session["model"]["dead_keys"][Session["dead"]]
	if Mapping.Has("dead_key")
		return Dead["dead_inputs"].Get(Mapping["dead_key"], 0)
	if !Mapping.Has("text")
		return 0
	Identity := Mapping.Has("compose") ? Mapping["compose"] : Mapping["text"]
	return Identity == "" ? 0 : Dead["inputs"].Get(Identity, 0)
}

; Follows a dead-key rule: its text, then the dead key it leads to.
_SrcEmu_Follow(Session, Rule, Actions) {
	Session["dead"] := Rule["next"]
	if Rule["text"] is String
		Actions.Push(Map("type", "text", "text", Rule["text"]))
}

; Ends a pending dead key with its terminator.
_SrcEmu_Terminate(Session, Actions) {
	if Session["dead"] == ""
		return
	Terminator := Session["model"]["dead_keys"][Session["dead"]]["terminator"]
	Session["dead"] := ""
	if Terminator != ""
		Actions.Push(Map("type", "text", "text", Terminator))
}

; The actions of one mapping, composing with a pending dead key.
_SrcEmu_Perform(Session, Mapping, Actions) {
	if Session["dead"] != "" {
		Rule := _SrcEmu_DeadRule(Session, Mapping)
		if Rule is Map {
			_SrcEmu_Follow(Session, Rule, Actions)
			return
		}
		_SrcEmu_Terminate(Session, Actions)
	}
	if Mapping.Has("dead_key")
		Session["dead"] := Mapping["dead_key"]
	else if Mapping.Has("text")
		Actions.Push(Map("type", "text", "text", Mapping["text"]))
	else if Mapping.Has("key")
		Actions.Push(Map("type", "key", "key", Mapping["key"], "modifiers", Mapping["modifiers"].Clone()))
}

; Whether a held key or a running hold still holds a modifier: like the two
; Shift keys, it stays on until the last one is released.
_SrcEmu_StillHeld(Session, Id) {
	for Hold in Session["holds"]
		if Hold["entry"]["hold_modifier"] == Id
			return true
	for Code, Role in Session["held_keys"] {
		if Role != "modifier"
			continue
		Held := Session["model"]["modifier_keys"][Code]
		if Held["id"] == Id && Held["mode"] == "held"
			return true
	}
	return false
}

; Starts the pending tap-hold's hold, beside the holds already running.
_SrcEmu_StartHold(Session, Actions) {
	Entry := Session["pending"]["entry"]
	Id := Entry["hold_modifier"]
	Down := Id != "" && !_SrcEmu_StillHeld(Session, Id)
	Session["holds"].Push(Map("entry", Entry, "code", Session["pending"]["code"]))
	Session["pending"] := 0
	if Id == ""
		return
	if Session["model"]["custom"].Has(Id)
		Session["active"][Id] := true
	else if Down
		Actions.Push(Map("type", "modifier", "id", Id, "down", true))
}

; Ends the running hold at a position of the session's holds.
_SrcEmu_EndHold(Session, Index, Actions) {
	Id := Session["holds"].RemoveAt(Index)["entry"]["hold_modifier"]
	if Id == "" || _SrcEmu_StillHeld(Session, Id)
		return
	if !Session["model"]["custom"].Has(Id)
		Actions.Push(Map("type", "modifier", "id", Id, "down", false))
	else if Session["active"].Has(Id)
		Session["active"].Delete(Id)
}

; The layer the most recent layer hold still running reaches, or "".
_SrcEmu_HeldLayer(Session) {
	Index := Session["holds"].Length
	while Index >= 1 {
		Layer := Session["holds"][Index]["entry"]["hold_layer"]
		if Layer != ""
			return Layer
		Index -= 1
	}
	return ""
}

; Settles a pending tap-hold before another key: the tap before its threshold,
; the hold from it on.
_SrcEmu_Settle(Session, Now, Actions) {
	Pending := Session["pending"]
	if !(Pending is Map)
		return
	if Now - Pending["at"] < Pending["entry"]["threshold_ms"] {
		Session["pending"] := 0
		_SrcEmu_Perform(Session, Pending["entry"]["tap"], Actions)
	} else {
		_SrcEmu_StartHold(Session, Actions)
	}
}

; The layer a press types on: a running layer hold, else the first match.
_SrcEmu_SelectedLayer(Session, Pressed) {
	Held := _SrcEmu_HeldLayer(Session)
	if Held != ""
		return Session["model"]["layer_by_id"][Held]
	for Layer in Session["model"]["layers"] {
		if !Layer["selectable"]
			continue
		for Selector in Layer["selectors"]
			if SourceEmulation_SelectorMatches(Selector, Pressed)
				return Layer
	}
	return 0
}

; The shortcut a press of Code matches, Caps Lock ignored unless named.
_SrcEmu_ShortcutFor(Session, Code, Pressed) {
	for Shortcut in Session["model"]["shortcuts"] {
		if Shortcut["key"] != Code
			continue
		NamesCaps := false
		for Id in Shortcut["modifiers"]
			NamesCaps := NamesCaps || Id == "caps_lock"
		Chord := []
		for Id in Pressed
			if Id != "caps_lock" || NamesCaps
				Chord.Push(Id)
		if SourceEmulation_SelectorMatches(Map("required", Shortcut["modifiers"], "optional", []), Chord)
			return Shortcut
	}
	return 0
}

_SrcEmu_Result(Consumed, Actions) => Map("consumed", Consumed ? true : false, "actions", Actions)

/**
 * Decides one physical key press (a repeat of a held one included).
 * @param {Map} Session - From SourceEmulation_NewSession.
 * @param {String} Code - KeyboardEvent.code of the key.
 * @param {Map} Held - Built-in modifier id -> true for those the driver reports
 *   held (shift, control, alt, alt_right, meta) and caps_lock when it is on.
 * @param {Integer} Now - Milliseconds of the press, on any monotonic clock.
 * @param {String} [Before] - The text typed so far (the driver's last typed
 *   text), which a repeat or magic key reads; required for such a key.
 * @returns {Map} "consumed" (the key itself must not reach the OS or the
 *   keylayout emulation) and "actions", ordered Maps of type text (text), key
 *   (key, modifiers) or modifier (id, down).
 * @throws {Error} When a repeat or magic key is pressed without the text before.
 */
SourceEmulation_Press(Session, Code, Held, Now, Before := 0) {
	Model := Session["model"]
	Actions := []
	if Session["held_keys"].Has(Code)
		return _SrcEmu_Result(true, Actions)
	Modifier := Model["modifier_keys"].Get(Code, 0)
	TapHoldEntry := Model[_SrcEmu_TapHoldsField()].Get(Code, 0)
	if !(Modifier is Map) && !(TapHoldEntry is Map)
		_SrcEmu_Settle(Session, Now, Actions)
	if Modifier is Map {
		Session["held_keys"][Code] := "modifier"
		if Modifier["mode"] == "locked" {
			if Session["active"].Has(Modifier["id"])
				Session["active"].Delete(Modifier["id"])
			else
				Session["active"][Modifier["id"]] := true
		} else {
			Session["active"][Modifier["id"]] := true
		}
		return _SrcEmu_Result(true, Actions)
	}
	if TapHoldEntry is Map {
		; A second tap-hold key settles the first, as any other key does.
		_SrcEmu_Settle(Session, Now, Actions)
		Session["held_keys"][Code] := "tap_hold"
		Session["pending"] := Map("entry", TapHoldEntry, "code", Code, "at", Now)
		return _SrcEmu_Result(true, Actions)
	}
	Pressed := _SrcEmu_PressedIds(Session, Held)
	Shortcut := _SrcEmu_ShortcutFor(Session, Code, Pressed)
	if Shortcut is Map {
		_SrcEmu_Terminate(Session, Actions)
		Actions.Push(Map("type", "key", "key", Shortcut["send_key"], "modifiers", Shortcut["send_modifiers"].Clone()))
		return _SrcEmu_Result(true, Actions)
	}
	if Model["remaps"].Has(Code) {
		Remap := Model["remaps"][Code]
		_SrcEmu_Terminate(Session, Actions)
		if Remap != ""
			Actions.Push(Map("type", "key", "key", Remap, "modifiers", _SrcEmu_HeldModifiers(Session, Held)))
		return _SrcEmu_Result(true, Actions)
	}
	Layer := _SrcEmu_SelectedLayer(Session, Pressed)
	if !(Layer is Map) {
		_SrcEmu_Terminate(Session, Actions)
		return _SrcEmu_Result(false, Actions)
	}
	if Layer["keys"].Has(Code) {
		Mapping := Layer["keys"][Code]
		if Mapping.Has("repeat") || Mapping.Has("magic") {
			if !(Before is String)
				throw Error("A repeat or magic key needs the text typed before it.")
			; Its text types as a text key would; typing nothing leaves a dead key pending.
			Text := SourceEmulation_ContextText(Model["magic"], Mapping, Before)
			if Text != ""
				_SrcEmu_Perform(Session, Map("text", Text), Actions)
			return _SrcEmu_Result(true, Actions)
		}
		_SrcEmu_Perform(Session, Mapping, Actions)
		; A dead key's auto-repeat and release are its own: they type nothing.
		if Mapping.Has("dead_key")
			Session["held_keys"][Code] := "dead"
		return _SrcEmu_Result(true, Actions)
	}
	; A pending dead key composes with a native layer's key, else ends with its
	; terminator and lets the key type as the .keylayout does.
	if Session["dead"] != "" {
		NativeKey := Layer["compose_keys"].Get(Code, 0)
		Rule := (NativeKey is Map) ? _SrcEmu_DeadRule(Session, NativeKey) : 0
		if Rule is Map {
			_SrcEmu_Follow(Session, Rule, Actions)
			if NativeKey.Has("dead_key")
				Session["held_keys"][Code] := "dead"
			return _SrcEmu_Result(true, Actions)
		}
		_SrcEmu_Terminate(Session, Actions)
	}
	; An emulated layer has no keyMap for the OS to fall back on.
	if !Layer["native"]
		return _SrcEmu_Result(true, Actions)
	; A hold reaching a native layer: no modifier selects it on the OS, so the
	; key goes out with the modifiers of the layer's first selector.
	if _SrcEmu_HeldLayer(Session) == Layer["id"] {
		Required := Layer["selectors"].Length ? Layer["selectors"][1]["required"] : []
		Sent := Map()
		for Id in _SrcEmu_HeldModifiers(Session, Held)
			Sent[Id] := true
		for Id in Required
			Sent[Id] := true
		Modifiers := []
		for Id in SourceEmulation_Reported()
			if Sent.Has(Id)
				Modifiers.Push(Id), Sent.Delete(Id)
		for Id in Required
			if Sent.Has(Id)
				Modifiers.Push(Id), Sent.Delete(Id)
		Actions.Push(Map("type", "key", "key", Code, "modifiers", Modifiers))
		return _SrcEmu_Result(true, Actions)
	}
	return _SrcEmu_Result(false, Actions)
}

/**
 * Decides one physical key release.
 * @param {Map} Session
 * @param {String} Code - KeyboardEvent.code.
 * @param {Integer} Now - Milliseconds of the release.
 * @returns {Map} As SourceEmulation_Press: consumed when the press was the engine's.
 */
SourceEmulation_Release(Session, Code, Now) {
	Actions := []
	Role := Session["held_keys"].Get(Code, "")
	if Role == ""
		return _SrcEmu_Result(false, Actions)
	Session["held_keys"].Delete(Code)
	if Role == "modifier" {
		Modifier := Session["model"]["modifier_keys"][Code]
		if Modifier["mode"] == "held" && Session["active"].Has(Modifier["id"]) && !_SrcEmu_StillHeld(Session, Modifier["id"])
			Session["active"].Delete(Modifier["id"])
		return _SrcEmu_Result(true, Actions)
	}
	Pending := Session["pending"]
	if (Pending is Map) && Pending["code"] == Code {
		Session["pending"] := 0
		if Now - Pending["at"] < Pending["entry"]["threshold_ms"]
			_SrcEmu_Perform(Session, Pending["entry"]["tap"], Actions)
		return _SrcEmu_Result(true, Actions)
	}
	for Index, Hold in Session["holds"] {
		if Hold["code"] == Code {
			_SrcEmu_EndHold(Session, Index, Actions)
			break
		}
	}
	return _SrcEmu_Result(true, Actions)
}

/**
 * Starts the hold of a pending tap-hold whose threshold has passed, so a held
 * modifier is down before any key comes under it.
 * @param {Map} Session
 * @param {Integer} Now - Milliseconds now.
 * @returns {Array} Actions as SourceEmulation_Press.
 */
SourceEmulation_Tick(Session, Now) {
	Actions := []
	Pending := Session["pending"]
	if (Pending is Map) && Now - Pending["at"] >= Pending["entry"]["threshold_ms"]
		_SrcEmu_StartHold(Session, Actions)
	return Actions
}

/**
 * Drops every pending and held state (stop, pause, reload), releasing a held
 * built-in modifier the engine pressed.
 * @param {Map} Session
 * @returns {Array} Actions as SourceEmulation_Press.
 */
SourceEmulation_Reset(Session) {
	Actions := []
	while Session["holds"].Length
		_SrcEmu_EndHold(Session, 1, Actions)
	Session["pending"] := 0
	Session["held_keys"] := Map(), Session["active"] := Map(), Session["dead"] := ""
	return Actions
}

/**
 * Whether a custom modifier is active, for a menu or a test.
 * @param {Map} Session
 * @param {String} Id
 * @returns {Boolean}
 */
SourceEmulation_Active(Session, Id) => Session["active"].Has(Id)

/**
 * The milliseconds left before the pending tap-hold's threshold, 0 when none.
 * @param {Map} Session
 * @param {Integer} Now
 * @returns {Integer}
 */
SourceEmulation_PendingDelay(Session, Now) {
	Pending := Session["pending"]
	if !(Pending is Map)
		return 0
	return Max(1, Pending["entry"]["threshold_ms"] - (Now - Pending["at"]))
}
