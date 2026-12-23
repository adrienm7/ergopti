; _shared/settings/data/features/caps_word_auto_off_policy.ahk

; ==============================================================================
; MODULE: CapsWord Auto-Off Policy
; DESCRIPTION:
; AutoHotkey port of _shared/keyboard/engine/caps_word_auto_off.lua: decides what ends
; CapsWord on its own from the [shortcuts.caps_word] settings (a delay without
; a keystroke, the word delimiters of the hotstring delimiter catalogue, the
; pointer kinds of [shortcuts.caps_word.pointer]). Both ports replay
; _shared/tests/corpus/caps_word/auto_off_vectors.json. The driver keeps event
; detection, timers and the deactivation itself.
;
; FEATURES & RATIONALE:
; 1. One Catalogue: the delimiters are the generated Terminators class's
;    built-in entries (_generated/terminators.ahk, from Terminators.spec.js),
;    never a list of this module's own.
; 2. Typed Values: AutoHotkey's `is Integer` admits numeric strings, so every
;    check reads Type(): a quoted "5" stays a refused delay, as in Lua.
; 3. Fail Fast: CapsWordAutoOffCompile refuses with the Lua reasons; asking
;    about an unknown delimiter key or an undeclared pointer kind throws.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Catalogue =======
; ============================
; ============================

; The built-in catalogue entries in their order, separators included, read
; once from the generated class (a fresh instance: user custom delimiters and
; the magic-key rename belong to the hotstring engine's own instance).
_CapsWordAutoOffCatalogue() {
	static Entries := Terminators().all()
	return Entries
}

; Built-in delimiter key -> its characters.
_CapsWordAutoOffCharsByKey() {
	static ByKey := ""
	if !(ByKey is Map) {
		ByKey := Map()
		for Entry in _CapsWordAutoOffCatalogue() {
			if Entry.Get("type", "") != "separator"
				ByKey[Entry["key"]] := Entry["chars"]
		}
	}
	return ByKey
}

; Whether Key names a built-in delimiter of the hotstring catalogue.
; @param Key {Any} Candidate delimiter key.
; @returns {Boolean}
CapsWordAutoOffIsTerminatorKey(Key) {
	return Type(Key) == "String" && _CapsWordAutoOffCharsByKey().Has(Key)
}

; AutoHotkey keeps TOML and JSON booleans as the integers 0 and 1.
_CapsWordAutoOffIsBoolean(Value) {
	return Type(Value) == "Integer" && (Value == 0 || Value == 1)
}





; ======================================
; ======================================
; ======= 2/ Settings Validation =======
; ======================================
; ======================================

; Validates the stored inactivity delay (seconds, 0 = never).
; @param Value {Any} Candidate number of seconds.
; @param Reason {VarRef} Receives the stable refusal reason.
; @returns {Boolean}
CapsWordAutoOffValidateIdleTimeout(Value, &Reason := "") {
	Reason := ""
	; Type and range are the shared value schema declaration (0 to 3600 s).
	if !ValueCheckValue(ValueCheckEntryFor(ConfigKey.SHORTCUTS_CAPS_WORD_IDLE_TIMEOUT_SECONDS), Value)["ok"] {
		Reason := "invalid_idle_timeout"
		return false
	}
	; A positive delay rounding to 0 ms would mean "never" here and expire at
	; once on the Lua drivers: refuse it rather than quantize it.
	if Value > 0 && Value * 1000 < 0.5 {
		Reason := "invalid_idle_timeout"
		return false
	}
	return true
}

; Validates the stored delimiter list: unique built-in catalogue keys.
; @param Value {Any} Candidate Array of delimiter keys.
; @param Reason {VarRef} Receives the stable refusal reason.
; @returns {Boolean}
CapsWordAutoOffValidateTerminators(Value, &Reason := "") {
	Reason := ""
	if !(Value is Array) {
		Reason := "invalid_terminators"
		return false
	}
	Seen := Map()
	for Key in Value {
		if !CapsWordAutoOffIsTerminatorKey(Key) {
			Reason := "unknown_terminator"
			return false
		}
		if Seen.Has(Key) {
			Reason := "duplicate_terminator"
			return false
		}
		Seen[Key] := true
	}
	return true
}

; Compiles validated settings into a policy Map.
; @param Values {Map} "idle_timeout_seconds", "terminators", "pointer", "key_kinds".
;   Without key_kinds the policy answers no key question: asking one throws.
; @param PointerKinds {Array} The declared pointer kind ids.
; @param Reason {VarRef} Receives the stable refusal reason.
; @returns {Map|String} The policy, or "" when refused.
CapsWordAutoOffCompile(Values, PointerKinds, &Reason := "") {
	Reason := ""
	if !(Values is Map) {
		Reason := "invalid_settings"
		return ""
	}
	if !(PointerKinds is Array) || PointerKinds.Length == 0 {
		Reason := "invalid_pointer_kinds"
		return ""
	}
	if !CapsWordAutoOffValidateIdleTimeout(Values.Get("idle_timeout_seconds", ""), &Reason)
		return ""
	if !CapsWordAutoOffValidateTerminators(Values.Get("terminators", ""), &Reason)
		return ""
	Pointer := Values.Get("pointer", "")
	if !(Pointer is Map) {
		Reason := "invalid_pointer"
		return ""
	}
	Declared := Map()
	Kinds := Map()
	for Kind in PointerKinds {
		if Type(Kind) != "String" || Kind == "" || Declared.Has(Kind) {
			Reason := "invalid_pointer_kinds"
			return ""
		}
		Declared[Kind] := true
		if !Pointer.Has(Kind) || !_CapsWordAutoOffIsBoolean(Pointer[Kind]) {
			Reason := "invalid_pointer"
			return ""
		}
		Kinds[Kind] := Pointer[Kind] == 1
	}
	for Kind in Pointer {
		if !Declared.Has(Kind) {
			Reason := "unknown_pointer_kind"
			return ""
		}
	}
	KeyKinds := ""
	if Values.Has("key_kinds") {
		if !_CapsWordAutoOffValidateKeyKinds(Values["key_kinds"], &Reason)
			return ""
		KeyKinds := Map()
		for Kind, On in Values["key_kinds"]
			KeyKinds[Kind] := On == 1
	}
	Keys := Map()
	Chars := Map()
	ByKey := _CapsWordAutoOffCharsByKey()
	for Key in Values["terminators"] {
		Keys[Key] := true
		for Char in ByKey[Key]
			Chars[Char] := true
	}
	Seconds := Values["idle_timeout_seconds"]
	return Map(
		"idle_ms", Seconds > 0 ? Round(Seconds * 1000) : 0,
		"keys", Keys,
		"chars", Chars,
		"pointer", Kinds,
		"key_kinds", KeyKinds)
}





; =====================================
; =====================================
; ======= 3/ Deactivation Rules =======
; =====================================
; =====================================

_CapsWordAutoOffRequirePolicy(Policy) {
	if !(Policy is Map) || !Policy.Has("keys") || !Policy.Has("chars") || !Policy.Has("pointer")
		throw ValueError("CapsWord auto-off: a compiled policy is required")
}

; Whether one typed payload ends CapsWord: any of its characters belongs to a
; checked delimiter (a spaced punctuation carrier or an IME commit is read
; character by character).
; @param Policy {Map} Compiled policy.
; @param Text {Any} Characters of one typed event.
; @returns {Boolean}
CapsWordAutoOffEndsOnText(Policy, Text) {
	_CapsWordAutoOffRequirePolicy(Policy)
	if Type(Text) != "String" || Text == ""
		return false
	Chars := Policy["chars"]
	if Chars.Has(Text)
		return true
	; Every catalogue character is in the BMP, so a UTF-16 unit is a character.
	Loop Parse Text {
		if Chars.Has(A_LoopField)
			return true
	}
	return false
}

; Whether a native key the driver binds itself ends CapsWord, by the delimiter
; key it types.
; @param Policy {Map} Compiled policy.
; @param Key {String} Built-in delimiter key.
; @returns {Boolean}
CapsWordAutoOffEndsOnKey(Policy, Key) {
	_CapsWordAutoOffRequirePolicy(Policy)
	if !CapsWordAutoOffIsTerminatorKey(Key)
		throw ValueError("CapsWord auto-off: unknown delimiter key " . String(Key))
	return Policy["keys"].Has(Key)
}

; The Lua policy's lists, spelled once here and pinned to it by
; test-capsword-fixed-exits-single-source.cjs. Its comments explain each one.
_CapsWordAutoOffList(Name) {
	static Lists := Map(
		"KEY_KINDS", ["navigation", "shortcut", "tap_action", "other_key", "deletion"],
		"DELETION_KEYS", ["backspace", "delete"],
		"NAVIGATION_KEYS", ["up", "down", "left", "right", "home", "end", "page_up", "page_down"],
		"WAITING_KEYS", ["shift", "ctrl", "alt", "meta", "altgr", "caps_lock"],
		"CONTINUING_ACTIONS", ["none", "one_shot_shift", "send_text", "caps_word", "capsword", "caps_lock", "toggle_capslock"],
		"DELETION_ACTIONS", ["backspace", "ctrl_backspace", "opt_backspace", "cmd_backspace",
			"delete", "ctrl_delete", "opt_delete_fwd", "cmd_delete_fwd", "delete_line_end"],
		"NAVIGATION_ACTIONS", ["arrow_up", "arrow_down", "arrow_left", "arrow_right", "home", "end", "page_up", "page_down"],
		"OTHER_KEY_ACTIONS", ["escape"])
	return Lists[Name]
}

; Name -> kind, "" for one that decides nothing, built once from the lists.
_CapsWordAutoOffKindMap(Pairs) {
	Kinds := Map()
	for Pair in Pairs {
		for Name in _CapsWordAutoOffList(Pair[1])
			Kinds[Name] := Pair[2]
	}
	return Kinds
}

_CapsWordAutoOffKeyKinds() {
	static Kinds := _CapsWordAutoOffKindMap([["DELETION_KEYS", "deletion"],
		["NAVIGATION_KEYS", "navigation"], ["WAITING_KEYS", ""]])
	return Kinds
}

_CapsWordAutoOffActionKinds() {
	static Kinds := _CapsWordAutoOffKindMap([["CONTINUING_ACTIONS", ""], ["DELETION_ACTIONS", "deletion"],
		["NAVIGATION_ACTIONS", "navigation"], ["OTHER_KEY_ACTIONS", "other_key"]])
	return Kinds
}

; Validates the key switches: one boolean for each kind, nothing else.
; @param Value {Any} Candidate Map of kind -> boolean.
; @param Reason {VarRef} Receives the stable refusal reason.
; @returns {Boolean}
_CapsWordAutoOffValidateKeyKinds(Value, &Reason := "") {
	Reason := "invalid_key_kinds"
	if !(Value is Map)
		return false
	Kinds := _CapsWordAutoOffList("KEY_KINDS")
	for Kind in Kinds {
		if !Value.Has(Kind) || !_CapsWordAutoOffIsBoolean(Value[Kind])
			return false
	}
	Reason := Value.Count == Kinds.Length ? "" : "unknown_key_kind"
	return Reason == ""
}

; Whether the settings end CapsWord on one kind of key.
_CapsWordAutoOffEndsOnKeyKind(Policy, Kind) {
	if !(Policy["key_kinds"] is Map)
		throw ValueError("CapsWord auto-off: the policy was compiled without key settings")
	return Policy["key_kinds"][Kind]
}

; Whether held modifiers make a shortcut of the key they are held with. Shift
; and AltGr only choose the character; AltGr is always reported as "altgr",
; never as the Ctrl+Alt Windows sends for it.
_CapsWordAutoOffMakesShortcut(Mods) {
	static Modifiers := Map("shift", false, "altgr", false, "ctrl", true, "alt", true, "meta", true)
	if !(Mods is Array)
		throw TypeError("CapsWord auto-off: the held modifiers are required")
	Shortcut := false
	for Name in Mods {
		if Type(Name) != "String" || !Modifiers.Has(Name)
			throw ValueError("CapsWord auto-off: unknown modifier " . (IsObject(Name) ? Type(Name) : String(Name)))
		if Modifiers[Name]
			Shortcut := true
	}
	return Shortcut
}

; Whether a character key ends CapsWord by the modifiers held with it.
; @param Policy {Map} Compiled policy.
; @param Mods {Array} Neutral modifier names.
; @returns {Boolean}
CapsWordAutoOffEndsOnChord(Policy, Mods) {
	_CapsWordAutoOffRequirePolicy(Policy)
	return _CapsWordAutoOffMakesShortcut(Mods) ? _CapsWordAutoOffEndsOnKeyKind(Policy, "shortcut") : false
}

; Whether a key that types no letter ends CapsWord, by the key that comes out
; (of a tap-hold, a layer or a remap too). A deletion stays one under any
; modifier; another key under Ctrl, Alt or Win is a shortcut; a bare delimiter
; key follows its own box. A key that types a character is judged by
; CapsWordAutoOffEndsOnText, and by CapsWordAutoOffEndsOnChord under modifiers.
; @param Policy {Map} Compiled policy.
; @param Key {String} Neutral key name.
; @param Mods {Array} Neutral modifier names held with it.
; @returns {Boolean}
CapsWordAutoOffEndsOnKeystroke(Policy, Key, Mods) {
	_CapsWordAutoOffRequirePolicy(Policy)
	if Type(Key) != "String" || Key == ""
		throw ValueError("CapsWord auto-off: a named key is required")
	Shortcut := _CapsWordAutoOffMakesShortcut(Mods)
	Kind := _CapsWordAutoOffKeyKinds().Get(Key, "other_key")
	if Kind == ""
		return false
	if Kind == "deletion"
		return _CapsWordAutoOffEndsOnKeyKind(Policy, Kind)
	if Shortcut
		return _CapsWordAutoOffEndsOnKeyKind(Policy, "shortcut")
	if CapsWordAutoOffIsTerminatorKey(Key)
		return CapsWordAutoOffEndsOnKey(Policy, Key)
	return _CapsWordAutoOffEndsOnKeyKind(Policy, Kind)
}

; Whether the catalogue action a tap-hold's tap runs ends CapsWord. An action
; that only presses a key follows that key's box, any other the tap-hold one. A
; tap whose output is a key the caller knows is judged by
; CapsWordAutoOffEndsOnKeystroke instead.
; @param Policy {Map} Compiled policy.
; @param Action {String} Catalogue action id.
; @returns {Boolean}
CapsWordAutoOffEndsOnAction(Policy, Action) {
	_CapsWordAutoOffRequirePolicy(Policy)
	if Type(Action) != "String" || Action == ""
		throw ValueError("CapsWord auto-off: a catalogue action is required")
	Kind := _CapsWordAutoOffActionKinds().Get(Action, "tap_action")
	; A sticky_* action only arms modifiers: the next key decides.
	if Kind == "" || SubStr(Action, 1, 7) == "sticky_"
		return false
	if CapsWordAutoOffIsTerminatorKey(Action)
		return CapsWordAutoOffEndsOnKey(Policy, Action)
	return _CapsWordAutoOffEndsOnKeyKind(Policy, Kind)
}

; Watches the contacts of touch devices for one that is new. A device repeats
; its frames while a finger rests, so a contact seen within RestingMs of the
; activation was already there: it ends nothing until it lifts and lands again,
; and moving it is pointer motion. A contact the device names a palm is no touch.
class CapsWordContactWatch {
	; @param ArmedMs {Number} Clock of the activation.
	; @param RestingMs {Number} How long after it a contact counts as already there.
	__New(ArmedMs, RestingMs) {
		if !(ArmedMs is Number) || !(RestingMs is Number) || RestingMs < 0
			throw ValueError("CapsWord auto-off: a contact watch needs its clock and its delay")
		this._armed := ArmedMs
		this._resting := RestingMs
		this._known := Map()
	}

	; Records one frame of one device: every contact it reports now.
	; @param Source {Any} Device identity.
	; @param Contacts {Array} Maps with "id" and "palm".
	; @param NowMs {Number} Clock of the frame.
	; @returns {Boolean} Whether a finger landed.
	Observe(Source, Contacts, NowMs) {
		Before := this._known.Get(Source, "")
		Now := Map()
		Landed := false
		for Contact in Contacts {
			if Contact["palm"]
				continue
			Now[Contact["id"]] := true
			if !(Before is Map) || !Before.Has(Contact["id"])
				Landed := true
		}
		this._known[Source] := Now
		return Landed && NowMs - this._armed >= this._resting
	}
}

; Whether a pointer event of a declared kind ends CapsWord.
; @param Policy {Map} Compiled policy.
; @param Kind {String} Declared pointer kind id.
; @returns {Boolean}
CapsWordAutoOffEndsOnPointer(Policy, Kind) {
	_CapsWordAutoOffRequirePolicy(Policy)
	if Type(Kind) != "String" || !Policy["pointer"].Has(Kind)
		throw ValueError("CapsWord auto-off: undeclared pointer kind " . String(Kind))
	return Policy["pointer"][Kind]
}

; The inactivity delay in milliseconds, 0 when CapsWord never times out.
; @param Policy {Map} Compiled policy.
; @returns {Integer}
CapsWordAutoOffIdleDelayMs(Policy) {
	_CapsWordAutoOffRequirePolicy(Policy)
	return Policy["idle_ms"]
}

; Whether the delay has passed since the last keystroke.
; @param Policy {Map} Compiled policy.
; @param LastMs {Number} Clock of the last keystroke (or the activation).
; @param NowMs {Number} Same clock, now.
; @returns {Boolean}
CapsWordAutoOffIdleExpired(Policy, LastMs, NowMs) {
	_CapsWordAutoOffRequirePolicy(Policy)
	for Value in [LastMs, NowMs] {
		if Type(Value) != "Integer" && Type(Value) != "Float"
			throw ValueError("CapsWord auto-off: IdleExpired needs two clock readings")
	}
	return Policy["idle_ms"] > 0 && NowMs - LastMs >= Policy["idle_ms"]
}





; ===============================
; ===============================
; ======= 4/ Menu Helpers =======
; ===============================
; ===============================

; The delimiter checkbox rows, in catalogue order with its separators.
; @returns {Array} Maps with "key" and "label_key", or "separator" = true.
CapsWordAutoOffTerminatorRows() {
	Rows := []
	for Entry in _CapsWordAutoOffCatalogue() {
		if Entry.Get("type", "") == "separator"
			Rows.Push(Map("separator", true))
		else
			Rows.Push(Map("key", Entry["key"], "label_key", Entry["label_key"]))
	}
	return Rows
}

; The delimiter list with Key checked or unchecked, in catalogue order, so
; every driver stores the same array for the same choice.
; @param List {Array} Valid current delimiter list.
; @param Key {String} Built-in delimiter key.
; @param Checked {Integer} Wanted state, 1 or 0.
; @param Reason {VarRef} Receives the stable refusal reason.
; @returns {Array|String} The new list, or "" when refused.
CapsWordAutoOffWithTerminator(List, Key, Checked, &Reason := "") {
	Reason := ""
	if !CapsWordAutoOffValidateTerminators(List, &Reason)
		return ""
	if !CapsWordAutoOffIsTerminatorKey(Key) {
		Reason := "unknown_terminator"
		return ""
	}
	if !_CapsWordAutoOffIsBoolean(Checked) {
		Reason := "invalid_state"
		return ""
	}
	Wanted := Map()
	for Current in List
		Wanted[Current] := true
	if Checked
		Wanted[Key] := true
	else if Wanted.Has(Key)
		Wanted.Delete(Key)
	Out := []
	for Entry in _CapsWordAutoOffCatalogue() {
		if Entry.Get("type", "") != "separator" && Wanted.Has(Entry["key"])
			Out.Push(Entry["key"])
	}
	return Out
}
