; layouts/engine/shortcut_layout.ahk

; ==============================================================================
; MODULE: Shortcuts of another layout
; DESCRIPTION:
; The [layout] shortcut_layout choice: an emulated layout keeps its own Ctrl,
; Alt and Win chords ("own") or sends those of QWERTY or AZERTY on the three
; letter rows, whatever its keys type. macOS and Linux have the same in
; _shared/layouts/engine/emulation/shortcut_layout.lua, over the same data
; (_shared/layouts/data/shortcut_layouts.json).
;
; FEATURES & RATIONALE:
; 1. Only chords change: no typing layer reads this module.
; 2. The registry emulation reads the choice at each chord
;    (KeylayoutEmulation_ShortcutChar). The built-in emulation's chords are its
;    remap hotkeys, so this module creates criterion variants above them, only
;    when a boot finds another layout chosen: a user who keeps the emulated
;    layout's shortcuts pays for no hotkey.
; 3. A letter the user picked for an accented key wins over the choice, as it
;    wins over the layout's own letter.
; 4. A dead key of the chosen layout keeps the system layout's key.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Choice and data =======
; ==================================
; ==================================

; The choice that leaves every chord to the emulated layout.
SHORTCUT_LAYOUT_OWN() => "own"

/**
 * Whose shortcuts the emulated layout sends.
 * @param {Map} FeaturesSource - Features Map to read; the live one by default.
 * @returns {String} "own", "azerty" or "qwerty".
 */
ShortcutLayout_Choice(FeaturesSource := unset) {
	global Features
	if !IsSet(FeaturesSource) {
		if !IsSet(Features)
			return SHORTCUT_LAYOUT_OWN()
		FeaturesSource := Features
	}
	if !FeaturesSource.Has("layout") || !FeaturesSource["layout"].Has(ConfigLeaf.SHORTCUT_LAYOUT)
		return SHORTCUT_LAYOUT_OWN()
	return FeaturesSource["layout"][ConfigLeaf.SHORTCUT_LAYOUT]
}

/**
 * The chord characters of the chosen layout.
 * @param {Map} FeaturesSource - Features Map to read; the live one by default.
 * @returns {Map|Integer} Scan code ("SCxxx") -> character, "" for a chord that
 *   keeps the system layout's key; 0 while the emulated layout keeps its own.
 * @throws {Error} When the shared table lacks the chosen layout.
 */
ShortcutLayout_Cells(FeaturesSource := unset) {
	static Loaded := Map()
	Choice := IsSet(FeaturesSource) ? ShortcutLayout_Choice(FeaturesSource) : ShortcutLayout_Choice()
	if Choice == SHORTCUT_LAYOUT_OWN()
		return 0
	if !Loaded.Has(Choice)
		Loaded[Choice] := _ShortcutLayout_Read(Choice)
	return Loaded[Choice]
}

; Reads one layout of shortcut_layouts.json, its KeyboardEvent.code names
; turned into the driver's scan codes through the shared key table.
_ShortcutLayout_Read(Choice) {
	global _SharedDir
	Path := _SharedDir . "\layouts\data\shortcut_layouts.json"
	Root := JsonParse(FSReadStrict(Path))
	Layouts := Root is Map ? Root.Get("layouts", 0) : 0
	Texts := Layouts is Map ? Layouts.Get(Choice, 0) : 0
	if !(Texts is Map) || !Texts.Count
		throw Error("The shared table holds no " . Choice . " shortcuts: " . Path)
	Cells := Map()
	for Key in JsonParse(FSReadStrict(_SharedDir . "\layouts\data\mac_keycodes.json"))["keys"] {
		if Texts.Has(Key["code"])
			Cells[Key["ahk"]] := Texts[Key["code"]]
	}
	if Cells.Count != Texts.Count
		throw Error("The " . Choice . " shortcuts name a key the shared key table lacks: " . Path)
	return Cells
}

; What a chord sends for a character under its modifier prefix: the braces keep
; a character AutoHotkey reads as a modifier ("!" of AZERTY), and "" sends the
; key itself, for the system layout to resolve.
_ShortcutLayout_Token(Char, Sc) => "{" . (Char == "" ? Sc : Char) . "}"





; ==============================================
; ==============================================
; ======= 2/ Built-in emulation's chords =======
; ==============================================
; ==============================================

; Whether this process created the built-in emulation's chord variants.
_ShortcutLayout_State() {
	static State := Map("registered", false)
	return State
}

/**
 * The character a chord sends on a key of the built-in emulation while another
 * layout's shortcuts are chosen: the letter picked for the accented key it
 * types, else the chosen layout's.
 * @param {String} Sc - "SCxxx", a key ShortcutLayout_Cells holds.
 * @returns {String} "" when the chord keeps the system layout's key.
 */
ShortcutLayout_BuiltinChar(Sc) {
	Feature := ErgoptiShortcutFeatureOf(Sc)
	Picked := Feature != "" ? AccentedShortcutTargetLetter(Feature) : ""
	return Picked != "" ? Picked : ShortcutLayout_Cells()[Sc]
}

; Whether the user picked a letter for the accented key Sc: it borrows that letter.
_ShortcutLayout_IsPicked(Sc) {
	Feature := ErgoptiShortcutFeatureOf(Sc)
	return Feature != "" && AccentedShortcutTargetLetter(Feature) != ""
}

; Criterion of the chord variants: another layout is chosen and the emulation
; types this key.
_ShortcutLayout_Criterion(Sc, *) {
	Cells := ShortcutLayout_Cells()
	return Cells && Cells.Has(Sc) && LayoutEmulationIsOn() && LayoutRowIsEmulated(Sc)
}

; The same for the wildcard variant, which serves the chords of two modifiers
; (Win+Shift, Ctrl+Win, the left Ctrl+Alt): a plain or Shift press reaches the
; wildcard too and stays the layout's, as does AltGr's Ctrl+Alt.
_ShortcutLayout_WildCriterion(Sc, *) {
	return _ShortcutLayout_Criterion(Sc) && _ShortcutLayout_ChordHeld()
}

; The logical state: a modifier a tap-hold holds is held.
_ShortcutLayout_ChordHeld(StateFn := 0) {
	global _TextSenderKeyIsDown
	if !HasMethod(StateFn, "Call")
		StateFn := _TextSenderKeyIsDown
	if StateFn.Call("LWin") || StateFn.Call("RWin")
		return true
	return StateFn.Call("Ctrl") && StateFn.Call("LAlt") && !StateFn.Call("RAlt")
}

; One chord: the keyboard slot set on it, else the chosen layout's character.
_ShortcutLayout_Chord(EmitFn, Prefix, Sc, *) {
	if KeyboardShortcutRunLayoutChord(Prefix . StrUpper(Sc))
		return
	Char := ShortcutLayout_BuiltinChar(Sc)
	EmitFn.Call(Prefix . _ShortcutLayout_Token(Char, Sc), Char)
}

; The Win chord, whose slots the Win broker serves. A synthetic Win+L does not lock.
_ShortcutLayout_WinChord(EmitFn, LockFn, Sc, *) {
	Char := ShortcutLayout_BuiltinChar(Sc)
	if Char == "l"
		LockFn.Call()
	else
		EmitFn.Call("#" . _ShortcutLayout_Token(Char, Sc), Char)
}

_ShortcutLayout_WildChord(EmitFn, Sc, *) {
	Char := ShortcutLayout_BuiltinChar(Sc)
	EmitFn.Call("{Blind}" . _ShortcutLayout_Token(Char, Sc), Char)
}

/**
 * Creates the chord variants of the built-in emulation when another layout's
 * shortcuts are chosen at boot, before the remap hotkeys they take the chords
 * of. The Win chord joins the Win broker first for the same reason.
 * @param {Func} HotkeyFn The emulation owner's Hotkey (LayoutEmulationHotkey).
 * @param {Func} HotIfFn The emulation owner's HotIf (LayoutEmulationHotIf).
 * @param {Func} EmitFn EmitFn(Keys, Character), the serialized remap emit.
 * @param {Func} LockFn Locks the workstation.
 * @param {Func} WinFn WinFn(Sc, Callback, Criterion), the Win broker's layout fallback.
 * @returns {Integer} The variants created, 0 while the layout keeps its own.
 */
ShortcutLayout_RegisterBuiltin(HotkeyFn, HotIfFn, EmitFn, LockFn, WinFn) {
	global LAYOUT_REMAP_CHORD_PREFIXES
	Cells := ShortcutLayout_Cells()
	if !Cells
		return 0
	State := _ShortcutLayout_State()
	if State["registered"]
		throw Error("The shortcut layout's chords are already registered.")
	LoggerStart("ShortcutLayout", "Registering the {1} shortcuts of the built-in emulation…", ShortcutLayout_Choice())
	Count := 0
	try {
		for Sc in Cells {
			Criterion := _ShortcutLayout_Criterion.Bind(Sc)
			HotIfFn.Call(Criterion)
			for Prefix in LAYOUT_REMAP_CHORD_PREFIXES {
				HotkeyFn.Call(Prefix . Sc, _ShortcutLayout_Chord.Bind(EmitFn, Prefix, Sc),
					SubStr(Prefix, 1, 1) == "!" ? "I3" : "I2")
				Count += 1
			}
			WinFn.Call(Sc, _ShortcutLayout_WinChord.Bind(EmitFn, LockFn, Sc), Criterion)
			HotIfFn.Call(_ShortcutLayout_WildCriterion.Bind(Sc))
			HotkeyFn.Call("*" . Sc, _ShortcutLayout_WildChord.Bind(EmitFn, Sc), "I2")
			Count += 2
		}
	} finally {
		HotIfFn.Call()
	}
	State["registered"] := true
	LoggerSuccess("ShortcutLayout", "The {1} shortcuts are registered ({2} variants).", ShortcutLayout_Choice(), Count)
	return Count
}

/**
 * Fills the built-in emulation's letter -> scan table for the choice in force:
 * a keyboard slot follows the key whose chord names its letter. The chosen
 * layout's keys come first, then what the other keys type, then the accented
 * keys, which only borrow a letter no key has.
 * @param {Map} Remapped The table to fill (LayoutEmulationRemapped).
 * @param {Map} Mapping ErgoptiBaseMapping's result; read when omitted.
 */
ShortcutLayout_FillRemapped(Remapped, Mapping := unset) {
	if !IsSet(Mapping)
		Mapping := ErgoptiBaseMapping()
	Cells := ShortcutLayout_Cells()
	Accented := []
	Remapped.Clear()
	if Cells {
		for Sc, Char in Cells {
			if Char != "" && !_ShortcutLayout_IsPicked(Sc) && !Remapped.Has(Char)
				Remapped[Char] := Sc
		}
	}
	for ScInt, Entry in Mapping {
		Sc := Format("SC{:03X}", ScInt)
		if IsObject(Entry)
			Accented.Push(Map("scan", Sc, "feature", Entry.feature))
		else if !(Cells && Cells.Has(Sc)) && !Remapped.Has(Entry)
			Remapped[Entry] := Sc
	}
	for Key in Accented {
		Letter := ErgoptiShortcutLetter(Key["feature"], AccentedShortcutLayoutLetter(Key["feature"]), Key["scan"])
		if Letter != "" && !Remapped.Has(Letter)
			Remapped[Letter] := Key["scan"]
		ErgoptiShortcutKeyRecord(Key["feature"], Key["scan"], Letter, AccentedShortcutLayoutLetter(Key["feature"]))
	}
}



/**
 * The boot's fill: RemapKey has just recorded each key under the letter it
 * types, which is the table of the layout's own shortcuts already.
 * @param {Map} Remapped RemappedList, before the emulation's owner takes it.
 */
ShortcutLayout_BootRemapped(Remapped) {
	if ShortcutLayout_Cells()
		ShortcutLayout_FillRemapped(Remapped)
}





; ===============================
; ===============================
; ======= 3/ Menu command =======
; ===============================
; ===============================

/**
 * Stores the choice and applies it: live where the hotkeys it needs exist, else
 * through a reload, whose boot creates them.
 * @param {String} Value "own", "azerty" or "qwerty".
 * @param {Map} Ports Test seams: "write" (Path, Value), "slots", "broker",
 *   "reload" and "rebuild".
 * @returns {Boolean} False when nothing was committed.
 */
ShortcutLayout_Choose(Value, Ports := unset) {
	global Features
	Ports := IsSet(Ports) ? Ports : Map()
	if Ports.Has("write")
		Written := Ports["write"].Call(ConfigKey.LAYOUT_SHORTCUT_LAYOUT, Value)
	else
		Written := WriteFeatureV2(Features, ConfigKey.LAYOUT_SHORTCUT_LAYOUT, Value)
	if !(Written is Integer) || Written != true
		return ConfigReportPersistenceFailure("the shortcut layout")
	LoggerInfo("ShortcutLayout", "The emulated layout sends the shortcuts of '{1}' from now on.", Value)
	MenuTitlesForget()
	if !_ShortcutLayout_Follow(Ports) {
		LoggerInfo("ShortcutLayout", "The built-in emulation needs a boot for these shortcuts: reloading.")
		return Ports.Get("reload", ReloadPreservingSuspend).Call()
	}
	return MenuFollowLiveChange("Menu", Ports.Get("rebuild", 0))
}

; What the choice just published leaves to follow in this process: the letter
; table, then the keyboard slots and the Win broker that read it.
; @returns {Boolean} False when only a boot can follow.
_ShortcutLayout_Follow(Ports) {
	if ShortcutLayout_Cells() && !_ShortcutLayout_State()["registered"]
		return false
	ShortcutLayout_FillRemapped(LayoutEmulationRemapped())
	if !LayoutEmulationIsOn()
		return true
	Slots := Ports.Get("slots", KeyboardShortcutsFollowLayout).Call() == true
	Broker := Ports.Get("broker", KeyboardShortcutsFollowBroker).Call() == true
	if !(Slots && Broker)
		LoggerError("ShortcutLayout", "The keyboard slots could not follow the shortcut layout (slots={1}, Win broker={2}).",
			Slots ? "ok" : "refused", Broker ? "ok" : "refused")
	return Slots && Broker
}
