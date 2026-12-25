; keyboard/engine/keyboard_map.ahk

; ==============================================================================
; MODULE: Keyboard Map Snapshot
; DESCRIPTION:
; Builds the snapshot « My keyboard » draws (_shared/ui/keyboard_map/model.js
; describes its rows): the Windows twin of
; _shared/keyboard/engine/keyboard_map.lua, held to it by one corpus
; (_shared/tests/corpus/keyboard_map/snapshots.json). The window hands over
; what the engines hold in memory, one call per setting; nothing here reads a
; file, so the window shows what runs and not what a file says.
;
; FEATURES & RATIONALE:
; 1. An unset slot ("" or "none") adds no row, so the caller passes every slot
;    it knows without asking which one is set.
; 2. A row says what it is, never what it means: the page finds the conflicts.
; 3. The labels of the actions used travel once, in the user's language, from
;    the driver's own resolver.
; ==============================================================================

#Requires AutoHotkey v2.0

class KeyboardMapSnapshot {
	static SCHEMA := 1
	static OS := "windows"
	; The character of the star key's slots, beside the signs the sequences name.
	static STAR := Map("star", "★")

	/**
	 * Starts a snapshot.
	 * @param {Map} Opts - "paused", "layout" (the layout's name), "levels" (level -> W3C code ->
	 *   text, or Map("dead", accent)), "label" (Action) => its label, "hold_label" (Modifiers) =>
	 *   the name of held modifiers such as "ctrl+shift", "dance_hold" (Value) => what a hold
	 *   after some taps does, as AddHold's Hold, "editors" (the families whose editor the
	 *   driver opens -> true).
	 */
	__New(Opts) {
		if !(Opts is Map) || !IsObject(Opts.Get("label", 0)) || !IsObject(Opts.Get("hold_label", 0))
			throw TypeError("The keyboard map needs its label functions.")
		this.Opts := Opts
		this.Rows := []
		this.Labels := Map()
	}

	/** Whether a slot holds something. */
	static IsSet(Value) => (Value is String) && Value != "" && Value != "none"

	/**
	 * Adds a row that runs an action.
	 * @param {Map} Row - A row without its action.
	 * @param {String} Action - Action id; an unset one adds nothing.
	 * @param {Boolean} On - Whether it runs now.
	 * @param {Map|String} Ref - What opens its editor, given back by the page; "" for none.
	 */
	Add(Row, Action, On, Ref := "") {
		if !KeyboardMapSnapshot.IsSet(Action)
			return
		if !this.Labels.Has(Action)
			this.Labels[Action] := this.Opts["label"].Call(Action)
		Row["action"] := Action
		this._Push(Row, On, Ref)
	}

	/**
	 * Adds a hold: a layer to open, modifiers, or an action.
	 * @param {Map} Row - A row without its effect.
	 * @param {Map} Hold - "layer", "modifier" or "action", the first one set counting.
	 * @param {Boolean} On
	 * @param {Map|String} Ref
	 */
	AddHold(Row, Hold, On, Ref := "") {
		Layer := Hold.Get("layer", ""), Modifier := Hold.Get("modifier", "")
		Row["hold"] := LayMgrJsonBool_Of(true)
		if KeyboardMapSnapshot.IsSet(Layer) {
			Row["opens"] := Layer
			this._Push(Row, On, Ref)
		} else if KeyboardMapSnapshot.IsSet(Modifier) {
			Action := "hold:" . Modifier
			this.Labels[Action] := this.Opts["hold_label"].Call(Modifier)
			this.Add(Row, Action, On, Ref)
		} else
			this.Add(Row, Hold.Get("action", ""), On, Ref)
	}

	_Push(Row, On, Ref) {
		Row["on"] := LayMgrJsonBool_Of(On)
		if (Ref is Map) && this.Opts.Get("editors", Map()).Has(Ref["family"])
			Row["ref"] := Ref
		this.Rows.Push(Row)
	}

	/**
	 * Adds a tap-hold key: its tap, its hold, its repeated taps.
	 * @param {String} Key - Shared key id (caps_lock…).
	 * @param {Map} Fields - The key's fields as the engine runs them (tap_hold/data/SCHEMA.md).
	 * @param {Boolean} On - Whether the feature runs now.
	 */
	TapHold(Key, Fields, On) {
		Live := On && Fields.Get("enabled", true)
		Ref := (Slot) => Map("family", "tap_hold", "key", Key, "slot", Slot)
		Row := () => Map("family", "tap_hold", "keys", [Key])
		this.Add(Row(), Fields.Get("tap_action", ""), Live, Ref("tap"))
		this.AddHold(Row(), Map("layer", Fields.Get("hold_layer", ""), "modifier", Fields.Get("hold_modifier", "")), Live, Ref("hold"))
		HoldFields := TapDanceHoldFields()
		for Index, TapField in TapDanceTapFields() {
			this.Add(this._Taps(Row(), Index + 1), Fields.Get(TapField, ""), Live, Ref(TapField))
			Hold := Fields.Get(HoldFields[Index], "")
			if KeyboardMapSnapshot.IsSet(Hold)
				this.AddHold(this._Taps(Row(), Index + 1), this.Opts["dance_hold"].Call(Hold), Live, Ref(HoldFields[Index]))
		}
	}

	_Taps(Row, Count) {
		Row["taps"] := Count
		return Row
	}

	/**
	 * Adds an ordered pair of keys: its tap, its hold, and the two pressed together.
	 * @param {String} First - Shared key id held first.
	 * @param {String} Second
	 * @param {Map} Slots - "tap", "hold" (Map of "layer" or "modifier"), "chord"; an absent one is unset.
	 * @param {Boolean} On
	 */
	Pair(First, Second, Slots, On) {
		Row := (Family) => Map("family", Family, "keys", [First, Second])
		Ref := (Slot) => Map("family", "pair", "first", First, "second", Second, "slot", Slot)
		this.Add(Row("pair"), Slots.Get("tap", ""), On, Ref("tap"))
		this.AddHold(Row("pair"), Slots.Get("hold", Map()), On, Ref("hold"))
		this.Add(Row("chord"), Slots.Get("chord", ""), On, Ref("chord"))
	}

	/**
	 * Adds a chord that manages the app (AltGr with a key).
	 * @param {String} Slot - script_altgr_<key>.
	 * @param {String} Action
	 * @param {Boolean} On
	 */
	Script(Slot, Action, On) {
		this.Add(Map("family", "script", "keys", ["alt_gr", RegExReplace(Slot, "^script_altgr_")]), Action, On,
			Map("family", "script", "slot", Slot))
	}

	/**
	 * Adds a number-row key that runs an action when tapped alone.
	 * @param {String} Id - tap_keys.json id.
	 * @param {String} Code - Its physical key, a W3C code.
	 * @param {String} Action
	 * @param {Boolean} On
	 */
	TapKey(Id, Code, Action, On) {
		this.Add(Map("family", "key", "keys", [Code]), Action, On,
			Map("family", "tap_key", "id", Id))
	}

	/** A slot's key as the page reads one: by the character it types, or by its name. */
	static KeyOf(Name) {
		Character := KeyboardMapSnapshot.STAR.Get(Name,
			ShortcutSequencesData().KeySigns.Get(Name, StrLen(Name) == 1 ? Name : ""))
		return Character != "" ? "char:" . Character : Name
	}

	/**
	 * Adds a double tap, a sequence or a release; a trigger the listing cannot read is
	 * shown as a sequence, by the way it is written.
	 * @param {Map} Found - A row of ShortcutSequenceListing.
	 */
	Sequence(Found) {
		Kind := Found.Get("kind", "")
		Row := Map("family", Kind != "" ? Kind : "sequence")
		if (Found["scope"] != "all")
			Row["scope"] := Found["scope"], Row["apps"] := Found["apps"]
		if Found["refused"]
			Row["refused"] := LayMgrJsonBool_Of(true)
		if (Kind == "release")
			Row["keys"] := [Found["steps"][1]["key"], Found["steps"][2]["key"]]
		else if !Found["steps"].Length
			Row["where"] := Found["id"]
		else {
			Row["steps"] := []
			for Step in Found["steps"] {
				; A step with neither key nor modifier is the leader nobody set.
				Read := Map()
				if (Step.Get("key", "") != "")
					Read["key"] := KeyboardMapSnapshot.KeyOf(Step["key"])
				if Step["modifiers"].Length
					Read["modifiers"] := Step["modifiers"]
				Row["steps"].Push(Read)
			}
			if Found["count"] > 0
				Row["taps"] := Found["count"]
		}
		this.Add(Row, Found["action"], Found["enabled"], Map("family", "sequences"))
	}

	/**
	 * Adds a keyboard shortcut.
	 * @param {String} Slot - Slot id (primary_g, physical…).
	 * @param {String} Action
	 * @param {Boolean} On
	 * @param {Func} Physical - (Slot) => Map("code", "mods") of a slot named by its physical key.
	 */
	Shortcut(Slot, Action, On, Physical := 0) {
		if !KeyboardMapSnapshot.IsSet(Action)
			return
		Modifiers := []
		if PhysicalSlots.IsNamespace(Slot) {
			Found := Physical.Call(Slot)
			for Name in PhysicalSlots.MODIFIER_ORDER
				if Found["mods"].Has(Name)
					Modifiers.Push(Name)
			Key := Found["code"]
		} else {
			Native := SlotRoleNative(Slot)
			Modifiers := Native["modifiers"]
			Key := KeyboardMapSnapshot.KeyOf(Native["key"])
		}
		this.Add(Map("family", "shortcut", "keys", [Key], "modifiers", Modifiers), Action, On,
			Map("family", "shortcut", "slot", Slot))
	}

	/**
	 * Adds every key of the navigation layer, as the user's file writes it: the
	 * page names a binding as the layer editor does.
	 * @param {Map} Written - Key code -> binding value.
	 * @param {Boolean} On
	 */
	Layer(Written, On) {
		global NAV_LAYER_ID
		for Code, Binding in Written
			this._Push(Map("family", "layer", "layer", NAV_LAYER_ID, "keys", [Code], "binding", Binding),
				On, Map("family", "layer"))
	}

	/**
	 * Adds a gesture, whose name the driver gives.
	 * @param {String} Slot
	 * @param {String} Where - Its name.
	 * @param {String} Action
	 * @param {Boolean} On
	 */
	Gesture(Slot, Where, Action, On) {
		this.Add(Map("family", "gesture", "keys", [], "where", Where), Action, On,
			Map("family", "gesture", "slot", Slot))
	}

	/**
	 * The snapshot, ready to be encoded.
	 * @returns {Map}
	 */
	Snapshot() {
		Opts := this.Opts
		return Map("schema", KeyboardMapSnapshot.SCHEMA, "os", KeyboardMapSnapshot.OS,
			"paused", LayMgrJsonBool_Of(Opts.Get("paused", false)), "layout", Opts.Get("layout", ""),
			"levels", Opts.Get("levels", Map()), "labels", this.Labels, "rows", this.Rows)
	}
}
