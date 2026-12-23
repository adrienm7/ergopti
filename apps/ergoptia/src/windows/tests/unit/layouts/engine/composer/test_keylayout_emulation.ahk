; tests/unit/layouts/engine/composer/test_keylayout_emulation.ahk

; ==============================================================================
; MODULE: Registry Layout Emulation Tests
; DESCRIPTION:
; Windows emulates a registry layout by reading its macOS .keylayout, with no
; Windows version of the layout anywhere (layout-registry-emulation). These
; tests drive the real modules on the real registry files:
; - the shared keystroke vectors (_shared/tests/corpus/layouts), read by hand
;   from the XML, replayed through the emulation for Ergo-L and Ergopti (the
;   Ergopti emulation's own tables are pinned by test_ergopti_keylayout_tables);
; - the reader's rules on synthetic layouts, and its fail-fast refusals;
; - the registry client: URL, verification and the local copy read through
;   the installed record (downloads are the catalogue's, test_layout_catalogue);
; - registration (every key, no native chord taken), supersession of the
;   Ergopti emulation by the master gates, and the boot sequence.
; Non-ASCII expectations come from the JSON vectors or Chr() so the suite
; source stays ASCII-only.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\fixtures\host_capability_probes.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_KLT_RegistryDir() => RepoPaths.Abs("layouts.registry") . "\"

_KLT_IndexText() => FileRead(_KLT_RegistryDir() . "index.json", "UTF-8-RAW")

_KLT_Entry(Id) => LayoutRegistry_FindEntry(JsonParse(_KLT_IndexText()), Id)

_KLT_LayoutText(Id) {
	Entry := _KLT_Entry(Id)
	return FileRead(_KLT_RegistryDir() . StrReplace(Entry["file"], "/", "\"), "UTF-8-RAW")
}

_KLT_Load(Id) {
	Entry := _KLT_Entry(Id)
	return KeylayoutEmulation_Load(Id, _KLT_LayoutText(Id), Entry["keycode_convention"],
		LayoutRegistry_Keycodes())
}

; Runs Fn with the emulation state restored afterwards, whatever Fn loads.
_KLT_WithEmulation(Fn) {
	global KLE_Model, KLE_Id, KLE_State, KLE_KeyCodes, KLE_LevelIndex, KLE_Compositions
	Saved := [KLE_Model, KLE_Id, KLE_State, KLE_KeyCodes, KLE_LevelIndex, KLE_Compositions]
	try Fn()
	finally {
		KLE_Model := Saved[1]
		KLE_Id := Saved[2]
		KLE_State := Saved[3]
		KLE_KeyCodes := Saved[4]
		KLE_LevelIndex := Saved[5]
		KLE_Compositions := Saved[6]
	}
}

; Runs Fn with Features["layout"] replaced by Layout.
_KLT_WithLayoutFeatures(Layout, Fn) {
	global Features
	Saved := Features["layout"]
	Features["layout"] := Layout
	try Fn()
	finally Features["layout"] := Saved
}

_KLT_Press(Press) {
	Parts := StrSplit(Press, " ")
	Shift := false
	Caps := false
	Option := false
	Loop Parts.Length - 1 {
		switch Parts[A_Index] {
			case "shift": Shift := true
			case "caps": Caps := true
			case "altgr": Option := true
			default: throw ValueError("Unknown modifier in a keylayout vector.", -1, Parts[A_Index])
		}
	}
	return KeylayoutEmulation_Press(Parts[Parts.Length], Shift, Caps, Option)
}

_KLT_Join(Items, Separator := "; ") {
	Out := ""
	for Item in Items
		Out .= (A_Index > 1 ? Separator : "") . Item
	return Out
}

_KLT_TempDir() {
	Dir := A_Temp . "\ergopti_keylayout_test_" . A_TickCount . "_" . Random(1000, 9999) . "\"
	DirCreate(Dir)
	return Dir
}

_KLT_WriteRaw(Path, Text) {
	F := FileOpen(Path, "w", "UTF-8-RAW")
	F.Write(Text)
	F.Close()
}

; Replaces the first occurrence of Old by New, failing loudly if absent so a
; tampering helper can never silently serve the untouched file.
_KLT_Tamper(Text, Old, New) {
	Pos := InStr(Text, Old, true)
	if !Pos
		throw Error("tamper target not found: " . Old)
	return SubStr(Text, 1, Pos - 1) . New . SubStr(Text, Pos + StrLen(Old))
}





; =================================
; =================================
; ======= 2/ Shared vectors =======
; =================================
; =================================

Test("keylayout emulation: shared keystroke vectors type what the .keylayout says (layout-registry-emulation)",
	() => _KLT_WithEmulation(_KLT_VectorsCase))

_KLT_VectorsCase() {
	Doc := JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\keylayout_vectors.json", "UTF-8"))
	Vectors := Doc["vectors"]
	Assert(Vectors.Length >= 30, "the keystroke corpus must hold at least 30 vectors, got " . Vectors.Length)
	Loaded := ""
	Layouts := Map()
	Presses := 0
	Shortcuts := 0
	Failures := []
	for Vector in Vectors {
		if (Vector["layout"] != Loaded) {
			_KLT_Load(Vector["layout"])
			Loaded := Vector["layout"]
		}
		Layouts[Loaded] := true
		KeylayoutEmulation_ResetDeadKey()
		if Vector.Has("press") {
			Presses += 1
			Typed := ""
			for Press in Vector["press"]
				Typed .= _KLT_Press(Press)
			if (Typed !== Vector["types"])
				Failures.Push(Vector["id"] . " typed [" . Typed . "] instead of [" . Vector["types"] . "]")
		} else {
			Shortcuts += 1
			Sent := KeylayoutEmulation_ShortcutChar(Vector["shortcut"])
			if (Sent !== Vector["sends"])
				Failures.Push(Vector["id"] . " sent [" . Sent . "] instead of [" . Vector["sends"] . "]")
		}
	}
	; Further layouts (Ergopti+) may join; both conventions must stay covered.
	Assert(Layouts.Has("ergol") && Layouts.Has("ergopti"),
		"the vectors must cover both the ansi (Ergo-L) and the iso (Ergopti) conventions")
	Assert(Presses >= 25 && Shortcuts >= 4, "both vector kinds must be replayed")
	AssertEqual(0, Failures.Length, _KLT_Join(Failures))
}

Test("keylayout emulation: the shared [layout] options vectors decide as the Lua emulation does (layout-registry-emulation)",
	() => _KLT_WithEmulation(_KLT_OptionsVectorsCase))

; Modifier word of an options-vector press -> the hotkey prefix of its chord.
_KLT_ChordPrefix(Mods) => Mods.Has("ctrl") ? "^" : (Mods.Has("alt") ? "!" : "#")

; Decides one press of emulation_vectors.json the way the registered hotkeys
; do, through the production criteria and handlers' own functions: the
; criterion of the hotkey that would catch the press, then the same output
; call as its handler (_KLE_OnKey, _KLE_OnAltGr, _KLE_OnShortcut, the reset
; keys). The vectors name the OS layout's character (native=), where the
; handler reads the machine's, so the completion goes through
; KeylayoutEmulation_ComposeNative.
; @param Press {String} "[mods] SCnnn [native=text]".
; @returns {Map} "decides" (pass, type, type_pass or shortcut) and "text".
_KLT_OptionsDecide(Press) {
	global KLE_KeyCodes, KLE_DEAD_RESET_KEYS, KLE_NATIVE_CHORD_KEYS
	Mods := Map()
	Sc := ""
	NativeText := ""
	for Word in StrSplit(Press, " ") {
		if SubStr(Word, 1, 7) == "native="
			NativeText := SubStr(Word, 8)
		else if RegExMatch(Word, "^SC[0-9A-F]{3}$")
			Sc := Word
		else
			Mods[Word] := true
	}
	Assert(Sc != "", "a vector press names a scan code: " . Press)
	Pass := Map("decides", "pass", "text", "")
	for Key in KLE_DEAD_RESET_KEYS {
		if Key == Sc {
			KeylayoutEmulation_ResetDeadKey()
			return Pass
		}
	}
	; No hotkey exists for a key the layout table does not hold.
	if !KLE_KeyCodes.Has(Sc)
		return Pass
	; Ctrl+AltGr+key: the AltGr hotkey catches the press, and _KLE_OnAltGr sends
	; Ctrl and the logical key when a real Ctrl is held (ILD-2).
	if Mods.Has("altgr") && Mods.Has("ctrl") {
		if !_KLT_AltGrRowOnKanaFamily(_KLE_AltGrCriterion.Bind("SC138 & " . Sc))
			return Pass
		KeylayoutEmulation_ResetDeadKey()
		Char := KeylayoutEmulation_ShortcutChar(Sc, _KLE_AltGrShortcutMods(true, Mods.Has("shift")))
		return Char == "" ? Pass : Map("decides", "shortcut", "text", Char)
	}
	if Mods.Has("ctrl") || Mods.Has("alt") || Mods.Has("win") {
		Prefix := _KLT_ChordPrefix(Mods)
		if KLE_NATIVE_CHORD_KEYS.Has(Sc) || !_KLE_ShortcutCriterion(Prefix . Sc)
			return Pass
		KeylayoutEmulation_ResetDeadKey()
		Char := KeylayoutEmulation_ShortcutChar(Sc, Prefix)
		return Char == "" ? Pass : Map("decides", "shortcut", "text", Char)
	}
	Shift := Mods.Has("shift")
	Caps := Mods.Has("caps")
	if Mods.Has("altgr") {
		if !_KLT_AltGrRowOnKanaFamily(_KLE_AltGrCriterion.Bind("SC138 & " . Sc))
			return Pass
		return Map("decides", "type", "text", KeylayoutEmulation_Press(Sc, Shift, Caps, true))
	}
	if !_KLE_BaseCriterion(Sc, Shift)
		return Pass
	if LayoutRowIsEmulated(Sc) && KeylayoutEmulation_LayerIsActive(ConfigLeaf.ERGOPTI_BASE) && !_KLE_DigitsOwnKey(Sc, Shift)
		return Map("decides", "type", "text", KeylayoutEmulation_Press(Sc, Shift, Caps, false))
	Step := KeylayoutEmulation_ComposeNative({Count: StrLen(NativeText) > 0 ? 1 : 0, Text: NativeText})
	return Map("decides", Step["Native"] ? "type_pass" : "type", "text", Step["Output"])
}

; The vectors that order the number row (digits or symbols first) with the row
; emulated: the ordering in effect is the foreground OS layout's, which a unit
; test cannot fix, so the Lua drivers replay them and AHK pins them by name
; (number_row_levels.json and the number-row suites own the AHK side).
_KLT_OptionsVectorIsOsDependent(Vector) {
	Settings := Vector.Has("settings") ? Vector["settings"] : Map()
	return Settings.Get("number_row", "native") != "native" && Settings.Get("emulate_number_row", true) ? true : false
}

_KLT_OptionsVectorsCase() {
	global Features, CategoryEnabled, LayerEnabled
	State := MasterGateState()
	Saved := [Features, CategoryEnabled, LayerEnabled, State.Clone()]
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\emulation_vectors.json", "UTF-8"))["vectors"]
	Assert(Vectors.Length >= 12, "the options corpus holds its vectors")
	Failures := []
	Skipped := []
	Replayed := 0
	try {
		for Vector in Vectors {
			if _KLT_OptionsVectorIsOsDependent(Vector) {
				Skipped.Push(Vector["id"])
				continue
			}
			Settings := Vector.Has("settings") ? Vector["settings"] : Map()
			Layout := Map("emulated_layout", Vector["layout"], "ergopti_variant", "none",
				"ergopti_base", Settings.Get("base", true) ? true : false,
				"ergopti_alt_gr", Settings.Get("alt_gr", true) ? true : false,
				"direct_access_digits", "native")
			for Row in ["number_row", "top_row", "home_row", "bottom_row"]
				Layout["emulate_" . Row] := Settings.Get("emulate_" . Row, true) ? true : false
			Features := Map("layout", Layout)
			CategoryEnabled := Map("Layout", true)
			LayerEnabled := false
			State["initialized"] := false
			MasterGateInitialize(Features, Map("keys", Map()), (*) => true)
			_KLT_Load(Vector["layout"])
			KeylayoutEmulation_ResetDeadKey()
			Replayed += 1
			for Position, Step in Vector["steps"] {
				Label := Vector["id"] . " #" . Position . " (" . Step["press"] . ")"
				Got := _KLT_OptionsDecide(Step["press"])
				if Got["decides"] != Step["decides"]
					Failures.Push(Label . " decided " . Got["decides"] . " instead of " . Step["decides"])
				else if Step.Has("text") && Step["text"] !== Got["text"]
					Failures.Push(Label . " gave [" . Got["text"] . "] instead of [" . Step["text"] . "]")
			}
		}
	} finally {
		Features := Saved[1]
		CategoryEnabled := Saved[2]
		LayerEnabled := Saved[3]
		State.Clear()
		for Key, Value in Saved[4]
			State[Key] := Value
	}
	AssertEqual(5, Skipped.Length, "only the OS-dependent number-row orderings stay with the Lua replay: " . _KLT_Join(Skipped))
	AssertEqual(Vectors.Length - 5, Replayed, "every other options vector is replayed")
	AssertEqual(0, Failures.Length, _KLT_Join(Failures))
}

; The main keys' action completes a dead key with the OS layout's character, never
; the keypad's (Optimot gives them different results); two main keys that
; disagree are still refused.
_KLT_KeypadCompositionCase() {
	Doc := JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\keypad_composition_vectors.json", "UTF-8"))
	Assert(Doc["vectors"].Length >= 3, "the corpus holds its vectors")
	KeylayoutEmulation_Load("keypad", Doc["layout"], Doc["convention"], LayoutRegistry_Keycodes())
	for Vector in Doc["vectors"] {
		KeylayoutEmulation_ResetDeadKey()
		AssertEqual("", KeylayoutEmulation_Press("SC01A", false, false, false), Vector["id"] . ": the dead key waits")
		Step := KeylayoutEmulation_ComposeNative({Count: 1, Text: Vector["native"]})
		AssertEqual(Vector["text"], Step["Output"], Vector["id"])
		AssertFalse(Step["Native"], Vector["id"] . ": the key is consumed")
	}
	for Read in [KeylayoutEmulation_Load, KeylayoutEmulation_Check] {
		Message := ""
		try Read.Call("refused", Doc["refused"], Doc["convention"], LayoutRegistry_Keycodes())
		catch ValueError as Err
			Message := Err.Message
		Assert(InStr(Message, "ambiguous native character composition") > 0,
			"two main keys with different rules are refused by " . Read.Name . ": " . Message)
	}
}
Test("keylayout emulation: a dead key is completed by the main key's rule, never the keypad's (keypad-composition)",
	() => _KLT_WithEmulation(_KLT_KeypadCompositionCase))

Test("keylayout emulation: captured routes retain layout and modifiers after unload (todo49-captured-kle)",
	() => _KLT_WithEmulation(_KLT_CapturedReplayVectorsCase))

_KLT_CaptureReplayPress(Press) {
	Parts := StrSplit(Press, " ")
	Shift := false
	Caps := false
	Option := false
	Loop Parts.Length - 1 {
		switch Parts[A_Index] {
			case "shift": Shift := true
			case "caps": Caps := true
			case "altgr": Option := true
			default: throw ValueError("Unknown modifier in a captured keylayout vector.")
		}
	}
	return KeylayoutEmulation_CaptureReplayRoute(Parts[Parts.Length], Shift, Caps, Option)
}

_KLT_CapturedReplayVectorsCase() {
	global KLE_State, KEYLAYOUT_NEUTRAL_STATE
	Doc := JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\keylayout_vectors.json", "UTF-8"))
	Captured := 0
	for Vector in Doc["vectors"] {
		if !Vector.Has("press")
			continue
		_KLT_Load(Vector["layout"])
		Recipes := []
		for Press in Vector["press"]
			Recipes.Push(_KLT_CaptureReplayPress(Press))
		KeylayoutEmulation_Unload()
		KLE_State := "unrelated-live-state"
		State := KEYLAYOUT_NEUTRAL_STATE
		Output := ""
		for Recipe in Recipes {
			AssertEqual(Vector["layout"], Recipe["layout_id"], "the event retains its accepted layout")
			Step := KeylayoutEmulation_StepReplayRoute(Recipe, State)
			State := Step["Next"]
			Output .= Step["Output"]
		}
		AssertEqual(Vector["types"], Output, Vector["id"] . " must replay the independent corpus after unload")
		AssertEqual("unrelated-live-state", KLE_State, "queued stepping cannot mutate the current live composition")
		Captured += 1
	}
	Assert(Captured >= 25, "captured replay must cover base, modifiers, digits and dead-key corpus vectors")
}

Test("keylayout emulation: captured route refuses unowned and malformed input (todo49-captured-kle)",
	() => _KLT_WithEmulation(_KLT_CapturedReplayRefusalCase))

_KLT_CapturedReplayRefusalCase() {
	_KLT_Load("ergol")
	AssertThrows(() => KeylayoutEmulation_CaptureReplayRoute("SC777", false, false, false),
		"an unregistered physical key cannot acquire a route")
	AssertThrows(() => KeylayoutEmulation_StepReplayRoute(Map(), "none"),
		"an incomplete recipe cannot run")
	Recipe := KeylayoutEmulation_CaptureReplayRoute("SC010", false, false, false)
	AssertThrows(() => KeylayoutEmulation_StepReplayRoute(Recipe, 0),
		"the replay stream must provide an explicit composition state")
	KeylayoutEmulation_Unload()
	AssertThrows(() => KeylayoutEmulation_CaptureReplayRoute("SC010", false, false, false),
		"an unloaded layout cannot admit new recipes")
	_KLT_Load("ergopti")
	AssertEqual("q", KeylayoutEmulation_StepReplayRoute(Recipe, "none")["Output"],
		"a live layout swap cannot replace the admitted Ergo-L source")
}

; The registry emulation and the Ergopti emulation read the same .keylayout
; through two readers (keylayout_emulation.ahk steps the model per key,
; keylayout_tables.ahk flattens it into tables). The golden file records what
; the Windows Ergopti emulation typed before either reader existed, so it is an
; expectation independent of both: the registry emulation of Ergopti must type
; it on every level, and compose it after both base dead keys, wherever the
; Windows emulation does not deliberately deviate from the file.
Test("keylayout emulation: emulating the Ergopti registry layout types what the Windows Ergopti emulation types (layout-registry-emulation)",
	() => _KLT_WithEmulation(_KLT_ErgoptiGoldenCase))

_KLT_ErgoptiGoldenCase() {
	global ERGOPTI_KEY_DEVIATIONS, ERGOPTI_DEAD_KEY_DEVIATIONS
	Golden := JsonParse(FileRead(_DriverDir . "\tests\fixtures\ergopti_emulation_golden.json", "UTF-8"))
	; Level -> [Shift, CapsLock, AltGr] as the registry emulation receives them.
	Levels := Map("base", [false, false, false], "shift", [true, false, false], "caps", [false, true, false],
		"altgr_number_row", [false, false, true], "altgr_number_row_shift", [true, false, true],
		"altgr_rows", [false, false, true], "altgr_rows_shift", [true, false, true])
	_KLT_Load("ergopti")
	Failures := []
	Keys := 0
	; Base-level key typing each character, for the dead-key replay below.
	KeyOf := Map()
	for Level, Flags in Levels {
		for Sc, Descriptor in Golden["levels"][Level] {
			if !Descriptor.Has("text")
				continue
			if ERGOPTI_KEY_DEVIATIONS.Has(Level) && ERGOPTI_KEY_DEVIATIONS[Level].Has(Sc)
				continue
			Keys += 1
			KeylayoutEmulation_ResetDeadKey()
			Typed := KeylayoutEmulation_Press(Sc, Flags[1], Flags[2], Flags[3])
			if (Typed !== Descriptor["text"])
				Failures.Push(Level . " " . Sc . " typed [" . Typed . "] instead of [" . Descriptor["text"] . "]")
			if (Level == "base" || Level == "shift") && !KeyOf.Has(Descriptor["text"])
				KeyOf[Descriptor["text"]] := [Sc, Flags[1]]
		}
	}
	Composed := 0
	for DeadSc, Name in Map("SC02B", "Circumflex", "SC01B", "Diaresis") {
		AssertEqual(Name, Golden["levels"]["base"][DeadSc]["dead"], DeadSc . " must be the " . Name . " dead key")
		Deviations := ERGOPTI_DEAD_KEY_DEVIATIONS.Get(Name, Map())
		for Input, Output in Golden["dead_keys"][Name] {
			if Deviations.Has(Input) || !KeyOf.Has(Input)
				continue
			Composed += 1
			KeylayoutEmulation_ResetDeadKey()
			Started := KeylayoutEmulation_Press(DeadSc, false, false, false)
			Key := KeyOf[Input]
			Typed := Started . KeylayoutEmulation_Press(Key[1], Key[2], false, false)
			if (Typed !== Output)
				Failures.Push(Name . " then " . Key[1] . " typed [" . Typed . "] instead of [" . Output . "]")
		}
	}
	KeylayoutEmulation_ResetDeadKey()
	Assert(Keys >= 150, "the golden levels must give at least 150 typed keys, got " . Keys)
	Assert(Composed >= 80, "the two base dead keys must compose at least 80 golden entries, got " . Composed)
	AssertEqual(0, Failures.Length, _KLT_Join(Failures))
}





; =============================
; =============================
; ======= 3/ The reader =======
; =============================
; =============================

_KLT_Doc(Layouts, Modifiers, KeyMaps, Actions := "") {
	return '<?xml version="1.0" encoding="UTF-8"?><keyboard group="0" id="1" name="T">'
		. '<layouts>' . Layouts . '</layouts>'
		. '<modifierMap id="M" defaultIndex="0">' . Modifiers . '</modifierMap>'
		. '<keyMapSet id="S">' . KeyMaps . '</keyMapSet>'
		. '<actions>' . Actions . '</actions></keyboard>'
}

_KLT_Layouts() => '<layout first="0" last="0" mapSet="S" modifiers="M"/>'

_KLT_Modifiers(ShiftKeys := "anyShift caps?") {
	return '<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>'
		. '<keyMapSelect mapIndex="1"><modifier keys="' . ShiftKeys . '"/></keyMapSelect>'
}

_KLT_KeyMaps() {
	return '<keyMap index="0"><key code="0" output="a"/><key code="1" output="&#x41;&amp;"/>'
		. '<!-- <key code="2" output="z"/> --><key code="3" action="x"/>'
		. '<key code="4" output="&#x0010;"/></keyMap>'
		. '<keyMap index="1" baseMapSet="S" baseIndex="0"><key code="0" output="A"/></keyMap>'
}

Test("keylayout reader: modifier selection, entities, comments and base keyMaps (layout-registry-emulation)", () => (
	Model := Keylayout_Parse(_KLT_Doc(_KLT_Layouts(), _KLT_Modifiers(), _KLT_KeyMaps(),
		'<action id="x"><when state="none" output="x"/></action>')),
	AssertEqual(0, Keylayout_KeyMapIndex(Model, Map())),
	AssertEqual(1, Keylayout_KeyMapIndex(Model, Map("shift", true)), "anyShift selects keyMap 1"),
	AssertEqual(1, Keylayout_KeyMapIndex(Model, Map("shift", true, "caps", true)), "caps? is optional"),
	AssertEqual(0, Keylayout_KeyMapIndex(Model, Map("caps", true)), "caps alone falls back to the default index"),
	AssertEqual("a", Keylayout_Resolve(Model, 0, 0)["Text"]),
	AssertEqual("A&", Keylayout_Resolve(Model, 0, 1)["Text"], "character references are decoded"),
	AssertEqual("none", Keylayout_Resolve(Model, 0, 2)["Kind"], "a commented-out key does not exist"),
	AssertEqual("x", Keylayout_Resolve(Model, 0, 3)["Text"], "an action types its neutral-state output"),
	AssertEqual("none", Keylayout_Resolve(Model, 0, 4)["Kind"], "a control character types nothing"),
	AssertEqual("A", Keylayout_Resolve(Model, 1, 0)["Text"]),
	AssertEqual("A&", Keylayout_Resolve(Model, 1, 1)["Text"], "a key missing from keyMap 1 comes from its base keyMap")
))

Test("keylayout reader: malformed layouts are refused, not half-read (layout-registry-emulation)", () => (
	AssertThrows(() => Keylayout_Parse(_KLT_Doc('<layout first="1" last="1" mapSet="S" modifiers="M"/>',
		_KLT_Modifiers(), _KLT_KeyMaps())), "a layout without first=0 must be refused"),
	AssertThrows(() => Keylayout_Parse(_KLT_Doc(_KLT_Layouts(), _KLT_Modifiers("hyper"), _KLT_KeyMaps())),
		"an unknown modifier token must be refused"),
	AssertThrows(() => Keylayout_Parse(_KLT_Doc('<layout first="0" last="0" mapSet="Nope" modifiers="M"/>',
		_KLT_Modifiers(), _KLT_KeyMaps())), "an undefined keyMapSet must be refused"),
	AssertThrows(() => Keylayout_Resolve(Keylayout_Parse(_KLT_Doc(_KLT_Layouts(), _KLT_Modifiers(), _KLT_KeyMaps())), 0, 3),
		"a key using an undefined action must be refused"),
	AssertThrows(() => _KLT_WithEmulation(() => KeylayoutEmulation_Load("t",
		_KLT_Doc(_KLT_Layouts(), _KLT_Modifiers(), _KLT_KeyMaps()), "iso", LayoutRegistry_Keycodes())),
		"loading resolves every key, so a broken action fails at load time"),
	AssertThrows(() => KeylayoutEmulation_KeyCodes(LayoutRegistry_Keycodes(), "jis"),
		"an unknown keycode convention must be refused")
))





; ==================================
; ==================================
; ======= 4/ Registry client =======
; ==================================
; ==================================

Test("layout registry: URL, ids and verification against the index (layout-registry-emulation)", () => (
	AssertEqual("https://raw.githubusercontent.com/adrienm7/ergopti/" . _Updater_InstalledChannel() . "/packages/layout/layouts/catalog/common/index.json",
		LayoutRegistry_RawUrl("index.json"), "the URL combines shared registry defaults with the installed channel"),
	AssertTrue(LayoutRegistry_IsValidId("ergopti_plus_ansi")),
	AssertFalse(LayoutRegistry_IsValidId("..\evil"), "an id is a file name and must not escape the folder"),
	AssertFalse(LayoutRegistry_IsValidId("Ergol")),
	AssertFalse(LayoutRegistry_IsValidId("")),
	LayoutRegistry_Verify(_KLT_Entry("ergol"), _KLT_LayoutText("ergol")),
	AssertThrows(() => LayoutRegistry_Verify(_KLT_Entry("ergol"),
		_KLT_Tamper(_KLT_LayoutText("ergol"), 'output="q"', 'output="z"')),
		"a same-size edit must fail the checksum"),
	AssertThrows(() => LayoutRegistry_Verify(_KLT_Entry("ergol"), SubStr(_KLT_LayoutText("ergol"), 1, -1)),
		"a truncated file must fail the size check")
))

Test("transport: a request can write its body to a file, byte for byte (layout-registry-emulation)",
	_KLT_OutputFileCase)

; The bytes themselves are proven against real WinHTTP by
; tests/fixtures/core/winhttp_transport_controls.ps1; this guards the request surface.
_KLT_OutputFileCase() {
	Target := A_Temp . "\ergopti_keylayout_output_" . A_TickCount . ".test"
	Req := CurlAsyncRequest()
	AssertEqual("", Req.OutputPath, "without an output file the body is read back from the private response file")
	Req.SetOutputFile(Target)
	AssertEqual(Target, Req.OutputPath, "the body goes to the requested file")
	AssertThrows(() => CurlAsyncRequest().SetOutputFile(""), "an empty output path is refused")
	AssertThrows(() => CurlAsyncRequest().SetOutputFile("C:\bad`nname"), "a path with a control character is refused")
}

Test("transport: a request bounds its body by its owner's size (corpus-text-bound)", _KLT_ResponseBoundCase)

; The Windows corpus text download used to take the whole response under the
; shared 8 MiB ceiling and refuse it by size afterwards, while Linux stops it
; past the size the page asked for; a text past that ceiling and within
; max_corpus_text_bytes could not be downloaded at all.
_KLT_ResponseBoundCase() {
	global HTTP_CURL_MAX_RESPONSE_BYTES
	AssertEqual(HTTP_CURL_MAX_RESPONSE_BYTES, CurlAsyncRequest().MaxResponseBytes,
		"without an owner's bound the shared ceiling applies")
	Req := CurlAsyncRequest()
	Req.SetMaxResponseBytes(9)
	AssertEqual(9, Req.MaxResponseBytes, "an owner narrows the bound to the size it expects")
	AssertThrows(() => CurlAsyncRequest().SetMaxResponseBytes(HTTP_CURL_MAX_RESPONSE_BYTES + 1),
		"a body read into memory never exceeds the shared ceiling")
	Large := CurlAsyncRequest()
	Large.SetOutputFile(A_Temp . "\ergopti_keylayout_bound_" . A_TickCount . ".test")
	Large.SetMaxResponseBytes(16 * 1024 * 1024)
	AssertEqual(16 * 1024 * 1024, Large.MaxResponseBytes, "a body written to a file takes its owner's larger bound")
	for Bad in [0, -1, "9", 9.5, 0x80000000]
		AssertThrows(((Value) => CurlAsyncRequest().SetMaxResponseBytes(Value)).Bind(Bad),
			"a bound is a positive 32-bit integer: " . String(Bad))
}

Test("layout registry: a local copy is read only when it matches its record (layout-registry-emulation)",
	_KLT_ReadLocalCase)

_KLT_ReadLocalCase() {
	Dir := _KLT_TempDir()
	try {
		AssertThrows(() => LayoutRegistry_ReadLocal("ergol", Dir), "nothing installed yet")
		_KLT_WriteRaw(Dir . "ergol.keylayout", _KLT_LayoutText("ergol"))
		AssertThrows(() => LayoutRegistry_ReadLocal("ergol", Dir), "an unrecorded copy is not installed")
		LayoutCatalogue_WriteInstalled(Dir, Map("ergol", _KLT_Entry("ergol")))
		LocalCopy := LayoutRegistry_ReadLocal("ergol", Dir)
		AssertEqual("ergol", LocalCopy["Entry"]["id"])
		AssertEqual(_KLT_LayoutText("ergol"), LocalCopy["Text"])
		_KLT_WriteRaw(Dir . "ergol.keylayout", _KLT_Tamper(_KLT_LayoutText("ergol"), 'output="q"', 'output="z"'))
		AssertThrows(() => LayoutRegistry_ReadLocal("ergol", Dir), "an edited local copy must be refused")
	} finally DirDelete(Dir, true)
}





; ===============================================
; ===============================================
; ======= 5/ Registration, gates and boot =======
; ===============================================
; ===============================================

Test("keylayout emulation: registration covers every key and leaves native chords alone (layout-registry-emulation) (layout-row-win-registry)",
	_KLT_RegistrationCase)

Test("keylayout emulation: AltGr alone preserves native AZERTY base and Shift (layout-layer-selection)",
	() => _KLT_WithEmulation(_KLT_IndependentLayersCase))

_KLT_IndependentLayersCase() {
	global Features, CategoryEnabled, LayerEnabled, KLE_Registered
	State := MasterGateState()
	Saved := [Features, CategoryEnabled, LayerEnabled, KLE_Registered, State.Clone()]
	try {
		Desired := Map("emulated_layout", "ergol", "ergopti_base", false,
			"ergopti_alt_gr", true, "ergopti_variant", "ergopti", "direct_access_digits", "native")
		Features := Map("layout", Desired.Clone())
		CategoryEnabled := Map("Layout", true)
		LayerEnabled := false
		State["initialized"] := false
		MasterGateInitialize(Features, Map("keys", Map()), (*) => true)
		Desired := State["features"]["layout"]
		AssertTrue(Desired["ergopti_alt_gr"], "the source choice retains the requested AltGr layer")
		AssertFalse(Features["layout"]["ergopti_alt_gr"], "built-in Ergopti AltGr stands down for the registry source")
		_KLT_Load("ergol")
		KLE_Registered := false
		Capture := {Criterion: 0, Rows: Map()}
		KeylayoutEmulation_Register(LayoutRegistry_Keycodes(),
			(Name, *) => Capture.Rows[Name] := Capture.Criterion,
			(Args*) => Capture.Criterion := Args.Length ? Args[1] : 0, 0,
			(Scan, Callback, Criterion) => Capture.Rows["#" . Scan] := Criterion)
		for Name in ["SC010", "+SC010", "^SC010", "#SC010", "!SC010", "#SC010", "SC002", "+SC002"]
			AssertFalse(Capture.Rows[Name].Call(), Name . " must stay with the native Windows layout")
		Azerty := _APRL_Layout("0000040C")
		Assert(Azerty != 0, "the AZERTY preservation proof requires the installed French layout")
		AssertEqual("a", _APRL_Text(Azerty, 0x10, []), "the real Windows DLL keeps native base a")
		AssertEqual("A", _APRL_Text(Azerty, 0x10, [0x10]), "the real Windows DLL keeps native Shift+A")
		AssertEqual("&", _APRL_Text(Azerty, 0x02, []), "the disabled digit override keeps AZERTY symbols")
		AssertEqual("1", _APRL_Text(Azerty, 0x02, [0x10]), "native Shift keeps its digit")
		AssertTrue(KeylayoutEmulation_LayerIsActive("ergopti_alt_gr"), "AltGr has an independent switch")
		AssertEqual("^", KeylayoutEmulation_Press("SC010", false, false, true))
		AssertEqual(Chr(0x2081), KeylayoutEmulation_Press("SC002", false, false, true))
		AssertEqual(Chr(0xB9), KeylayoutEmulation_Press("SC002", true, false, true), "Shift+AltGr uses the selected layout")
		KeylayoutEmulation_Press("SC010", true, false, true)
		AssertTrue(Capture.Rows["SC010"].Call(), "a pending AltGr dead key owns only its native continuation")
		Step := KeylayoutEmulation_PressNative("SC010", false, false, Azerty)
		AssertEqual(Chr(0xE2), Step["Output"], "the accent composes native AZERTY a, not Ergo-L q")
		AssertFalse(Step["Native"], "a composed character consumes the physical continuation")
		AssertFalse(Capture.Rows["SC010"].Call(), "base immediately returns to Windows after composition")
		KeylayoutEmulation_Press("SC010", true, false, true)
		AssertEqual(Chr(0xC2), KeylayoutEmulation_PressNative("SC010", false, true, Azerty)["Output"],
			"native CapsLock is read without changing the user's state")
		KeylayoutEmulation_Press("SC010", true, false, true)
		AssertEqual(Chr(0xCA), KeylayoutEmulation_PressNative("SC012", true, false, Azerty)["Output"],
			"native Shift+E composes to uppercase E circumflex")
		KeylayoutEmulation_Press("SC010", true, false, true)
		Step := KeylayoutEmulation_PressNative("SC01A", false, false, Azerty)
		AssertTrue(Step["Native"], "an OS dead key is replayed to its native state machine")
		AssertEqual("^", Step["Output"], "the registry dead key terminates before a native dead key")
		AssertFalse(Capture.Rows["SC010"].Call(), "a native dead key never leaves registry state armed")
		Features["layout"]["direct_access_digits"] := "digits"
		KeylayoutEmulation_Press("SC010", true, false, true)
		; Ergo-L's digit1 action explicitly maps circumflex + 1 to superscript 1.
		AssertEqual(Chr(0xB9), KeylayoutEmulation_PressNative("SC002", false, false, Azerty)["Output"],
			"a dead-key continuation composes the direct digit, not the native ampersand")
		Features["layout"]["direct_access_digits"] := "native"
		Desired["ergopti_base"] := true
		AssertTrue(Capture.Rows["SC010"].Call(), "base can be enabled independently")
		AssertTrue(Capture.Rows["+SC010"].Call(), "the same base switch owns Shift")
		AssertTrue(Capture.Rows["^SC010"].Call(), "base owns shortcut letters")
		AssertEqual("q", KeylayoutEmulation_Press("SC010", false, false, false))
		Desired["ergopti_alt_gr"] := false
		AssertFalse(KeylayoutEmulation_LayerIsActive("ergopti_alt_gr"))
		AssertFalse(Capture.Rows["SC138 & SC010"].Call(), "disabled AltGr must not capture its key")
		Features["layout"]["direct_access_digits"] := "digits"
		; Ergo-L already types its digits unshifted: digits first is inert there
		; and the emulation keeps its own row (number-row-availability).
		AssertTrue(Capture.Rows["SC002"].Call(), "an inert digits-first choice leaves the row to the emulation")
		AssertTrue(Capture.Rows["SC010"].Call(), "direct digits do not disable letters")
		CategoryEnabled["Layout"] := false
		AssertFalse(Capture.Rows["SC010"].Call(), "the master still gates effective behavior")
		AssertTrue(Desired["ergopti_base"], "gating never mutates the user's choice")
		CategoryEnabled["Layout"] := true
		LayerEnabled := true
		AssertFalse(Capture.Rows["SC010"].Call(), "navigation owns its physical keys")
	} finally {
		Features := Saved[1]
		CategoryEnabled := Saved[2]
		LayerEnabled := Saved[3]
		KLE_Registered := Saved[4]
		State.Clear()
		for Key, Value in Saved[5]
			State[Key] := Value
	}
}

Test("keylayout emulation: a pending dead key completes with the OS character on a row switched off (layout-row-pending-dead-key)",
	() => _KLT_WithEmulation(_KLT_PendingDisabledRowCase))

; DKW-001. Ergopti+'s home-row SC02B is the circumflex dead key and its top-row
; SC012 types o. With the global base on and only the top row switched off, the
; pending accent must compose the OS layout's character on SC012 (e -> ê), not
; the selected layout's (o -> ô). The original registered callbacks are driven.
_KLT_PendingDisabledRowCase() {
	global Features, CategoryEnabled, LayerEnabled, KLE_Registered, KLE_State, KLE_Compositions
	global KEYLAYOUT_NEUTRAL_STATE, _Stub_RecordedSends, _HotstringRegistrar, _SendHook
	global _KLE_ResetObserverRegistering, _KLE_ResetObserverCohort, _KLE_ResetObserverCapture, _KLE_ResetObserverGeneration
	State := MasterGateState()
	; The suite runs with the recorder hooks installed: later cases read their
	; sends from them, so this case hands back the hooks it found.
	Saved := [Features, CategoryEnabled, LayerEnabled, KLE_Registered, State.Clone(),
		_KLE_ResetObserverRegistering, _KLE_ResetObserverCohort, _KLE_ResetObserverCapture,
		_KLE_ResetObserverGeneration, _HotstringRegistrar, _SendHook]
	try {
		Features := Map("layout", Map("emulated_layout", "ergopti_plus", "ergopti_base", true,
			"ergopti_alt_gr", true, "ergopti_variant", "none", "direct_access_digits", "native",
			"emulate_number_row", true, "emulate_top_row", false, "emulate_home_row", true,
			"emulate_bottom_row", true))
		CategoryEnabled := Map("Layout", true)
		LayerEnabled := false
		State["initialized"] := false
		MasterGateInitialize(Features, Map("keys", Map()), (*) => true)
		_KLT_Load("ergopti_plus")
		KLE_Registered := false
		Callbacks := Map()
		Criteria := Map()
		Current := {Criterion: 0}
		KeylayoutEmulation_Register(LayoutRegistry_Keycodes(),
			(Name, Callback, *) => (Callbacks[Name] := Callback, Criteria[Name] := Current.Criterion),
			(Args*) => Current.Criterion := Args.Length ? Args[1] : 0, 0,
			(Scan, Callback, Criterion) => 0)
		AssertTrue(KeylayoutEmulation_LayerIsActive("ergopti_base"), "the global base layer stays on")
		AssertFalse(LayoutRowIsEmulated("SC012"), "the top row is switched off")
		AssertTrue(LayoutRowIsEmulated("SC02B"), "the home row stays emulated")
		Hkl := GetForegroundKeyboardLayout()
		Plain := KS_KeyTextNoStateChange(KS_ScancodeToVk(0x12, Hkl), 0x12, Hkl, false, false)
		Shifted := KS_KeyTextNoStateChange(KS_ScancodeToVk(0x12, Hkl), 0x12, Hkl, true, false)
		TestRequireHostCapability(TestSc012NotOReceipt.Bind(Plain))
		Assert(Plain.Count == 1 && Plain.Text != "o", "the proof needs an OS layout whose SC012 is not o")
		Circumflex := KLE_Compositions["s1_circumflex"]
		Assert(Circumflex.Has(Plain.Text) && Circumflex.Has(Shifted.Text),
			"Ergopti+ composes the circumflex over the OS character " . Plain.Text)
		if Plain.Text == "e"
			AssertEqual(Chr(0xEA), Circumflex["e"]["Output"], "the installed US letter e composes to ê")
		AssertFalse(Criteria["SC012"].Call(), "neutral: the switched-off top row stays with the OS")
		InstallHotstringHooks()
		; Plain continuation on the switched-off row.
		_Stub_RecordedSends := []
		Callbacks["SC02B"].Call("SC02B")
		AssertEqual("s1_circumflex", KLE_State, "the home-row dead key arms its accent")
		AssertTrue(Criteria["SC012"].Call(), "the pending accent owns the native continuation")
		Callbacks["SC012"].Call("SC012")
		AssertEqual(1, _Stub_RecordedSends.Length, "the continuation sends one result")
		AssertEqual(Circumflex[Plain.Text]["Output"], _Stub_RecordedSends[1].args[1],
			"the OS character completes the accent, not the selected layout's o")
		AssertEqual(KEYLAYOUT_NEUTRAL_STATE, KLE_State, "the accent is settled")
		; Shift continuation on the same row.
		_Stub_RecordedSends := []
		Callbacks["SC02B"].Call("SC02B")
		AssertTrue(Criteria["+SC012"].Call(), "the pending accent owns the Shift continuation")
		Callbacks["+SC012"].Call("+SC012")
		AssertEqual(1, _Stub_RecordedSends.Length)
		AssertEqual(Circumflex[Shifted.Text]["Output"], _Stub_RecordedSends[1].args[1],
			"Shift composes the OS uppercase character")
		; Enabled-row control: a home-row continuation keeps the selected layout.
		KLE_State := "s1_circumflex"
		Selected := KeylayoutEmulation_Press("SC01E", false, KS_CapsLockToggleState(), false)
		_Stub_RecordedSends := []
		Callbacks["SC02B"].Call("SC02B")
		Callbacks["SC01E"].Call("SC01E")
		AssertEqual(1, _Stub_RecordedSends.Length)
		AssertEqual(Selected, _Stub_RecordedSends[1].args[1], "an emulated row composes the selected layout's key")
	} finally {
		_HotstringRegistrar := Saved[10]
		_SendHook := Saved[11]
		Features := Saved[1]
		CategoryEnabled := Saved[2]
		LayerEnabled := Saved[3]
		KLE_Registered := Saved[4]
		State.Clear()
		for Key, Value in Saved[5]
			State[Key] := Value
		_KLE_ResetObserverRegistering := Saved[6]
		_KLE_ResetObserverCohort := Saved[7]
		_KLE_ResetObserverCapture := Saved[8]
		_KLE_ResetObserverGeneration := Saved[9]
	}
}

; Evaluates the actual registered criterion with a modeled physical press.
; Host input is never injected; the physical-state port is restored on refusal.
; @param Criterion {Func} The #HotIf criterion the row was registered under.
; @param Pressed {Boolean} Whether the modeled AltGr key is physically held.
; @returns {Boolean} The criterion's answer while AltGr is held as AltGr.
_KLT_AltGrRowOnKanaFamily(Criterion, Pressed := true) {
	global TapHold, _ALTGR_PHYSICAL_STATE_QUERY
	Saved := { TapHold: TapHold, Family: _TestSetAltGrFamily(true), Query: _ALTGR_PHYSICAL_STATE_QUERY }
	try {
		TapHold := Map("keys", Map(), "layers", Map())
		_ALTGR_PHYSICAL_STATE_QUERY := (Key) => Pressed
		return Criterion.Call()
	} finally {
		_ALTGR_PHYSICAL_STATE_QUERY := Saved.Query
		TapHold := Saved.TapHold
		_TestRestoreAltGrFamily(Saved.Family)
	}
}

_KLT_RegistrationCase() {
	global KLE_Registered, KLE_DEAD_RESET_KEYS
	global _KLE_ResetObserverRegistering, _KLE_ResetObserverCohort, _KLE_ResetObserverCapture, _KLE_ResetObserverGeneration
	Saved := [KLE_Registered, _KLE_ResetObserverRegistering, _KLE_ResetObserverCohort,
		_KLE_ResetObserverCapture, _KLE_ResetObserverGeneration]
	KLE_Registered := false
	Names := []
	HotIfCalls := []
	try {
		Table := LayoutRegistry_Keycodes()
		Keys := Table["keys"].Length
		Assert(Keys >= 48, "the shared keycode table must list the whole typing area")
		BrokerRows := []
		Count := KeylayoutEmulation_Register(Table, (Name, *) => Names.Push(Name),
			(Args*) => HotIfCalls.Push(Args.Length), 0,
			(Scan, Callback, Criterion) => (Names.Push("#" . Scan),
				BrokerRows.Push(Map("scan", Scan, "callback", Callback, "criterion", Criterion))))
		; plain + Shift per key, fourteen chords per key but the space bar (every
		; non-typing modifier combination), one AltGr combination per key, one
		; passthrough per dead-key reset key.
		Expected := Keys * 2 + (Keys - 1) * 14 + Keys + KLE_DEAD_RESET_KEYS.Length
		AssertEqual(Expected, Count)
		AssertEqual(Expected, Names.Length)
		AssertEqual(Keys - 1, BrokerRows.Length, "every Win typing chord joins the physical broker exactly once")
		for Row in BrokerRows {
			AssertTrue(HasMethod(Row["callback"], "Call"), "the real layout callback is retained")
			AssertTrue(HasMethod(Row["criterion"], "Call"), "the real native admission is retained")
		}
		_LRPR_AssertBrokerRows(BrokerRows)
		Joined := " " . _KLT_Join(Names, " ") . " "
		for Name in ["SC010", "+SC010", "^SC010", "#SC010", "!+SC056", "#+SC029", "SC138 & SC010", "SC039", "+SC039",
			"SC138 & SC039", "~SC00E", "^#SC010", "!#+SC010", "<^<!SC010", "<^<!#+SC010"]
			Assert(InStr(Joined, " " . Name . " "), Name . " must be registered")
		for Name in ["^SC039", "#SC039", "!SC039"]
			AssertEqual(0, InStr(Joined, " " . Name . " "), Name . " is a system shortcut and must stay native")
		AssertEqual(0, InStr(Joined, " ^!"), "AltGr's Ctrl+Alt must stay untouched")
		AssertEqual(0, InStr(Joined, ">!"), "AltGr's right Alt is never a chord")
		AssertEqual(0, HotIfCalls[HotIfCalls.Length], "the HotIf context must be reset after registration")
		AssertThrows(() => KeylayoutEmulation_Register(Table, (*) => 0, (*) => 0),
			"a second registration must be refused")
	} finally {
		KLE_Registered := Saved[1]
		_KLE_ResetObserverRegistering := Saved[2]
		_KLE_ResetObserverCohort := Saved[3]
		_KLE_ResetObserverCapture := Saved[4]
		_KLE_ResetObserverGeneration := Saved[5]
	}
}

Test("master gates: a selected registry layout supersedes the Ergopti emulation (layout-registry-emulation)",
	_KLT_SupersedeCase)

_KLT_SupersedeCase() {
	global Features, TapHold
	Selected := Map("ergopti_base", true, "ergopti_alt_gr", true, "ergopti_variant", "ergopti_plus",
		"direct_access_digits", "digits", "emulate_bottom_row", true, "emulated_layout", "ergol")
	_KLT_WithLayoutFeatures(Selected, () => (
		ApplyMasterGatesToFeatures(Features, TapHold, IsCategoryGated),
		AssertFalse(Features["layout"]["ergopti_base"], "the Ergopti base layer stands down"),
		AssertFalse(Features["layout"]["ergopti_alt_gr"], "the Ergopti AltGr layer stands down"),
		AssertFalse(ErgoptiLayout_PlusIsActive(Features), "the Ergopti+ changes stand down"),
		AssertTrue(Features["layout"]["direct_access_digits"], "the independent digit override keeps its choice"),
		AssertEqual("digits", Features["layout"]["direct_access_digits"], "the typed intent remains digits rather than a truthy native/symbols string"),
		AssertTrue(Features["layout"]["emulate_bottom_row"], "a feature that works on any layout is kept"),
		AssertEqual("ergol", Features["layout"]["emulated_layout"], "the selection itself is kept")
	))
	NoneSelected := Map("ergopti_base", true, "ergopti_alt_gr", true, "ergopti_variant", "ergopti_plus",
		"direct_access_digits", "digits", "emulate_bottom_row", true, "emulated_layout", "")
	_KLT_WithLayoutFeatures(NoneSelected, () => (
		ApplyMasterGatesToFeatures(Features, TapHold, IsCategoryGated),
		AssertTrue(Features["layout"]["ergopti_base"], "without a registry layout the Ergopti emulation stays"),
		AssertTrue(Features["layout"]["direct_access_digits"]),
		AssertEqual("digits", Features["layout"]["direct_access_digits"])
	))
}

_KLT_BootLayout(Id) => Map("ergopti_base", false, "emulated_layout", Id)

_KLT_BootDeps(Log, ReadLocalFn, FetchFn, InstalledFn := (*) => false, ShippedFn := _KLT_ShipsNothing) {
	return Map(
		"keycodes", LayoutRegistry_Keycodes,
		"register", (Table) => (Log.Push("register"), 1),
		"read_local", ReadLocalFn,
		"install", FetchFn,
		"is_installed", InstalledFn,
		"read_shipped", ShippedFn
	)
}

_KLT_ShipsNothing(Id) {
	throw Error("the app ships no " . Id . " layout")
}

_KLT_ReadRepoLocal(Id, LocalDir) => Map("Text", _KLT_LayoutText(Id), "Entry", _KLT_Entry(Id))

_KLT_ReadNothing(Id, LocalDir) {
	throw Error("The layout '" . Id . "' is not downloaded in " . LocalDir)
}

Test("keylayout emulation: an emulated layout sends the letters picked for its accented keys (accented-emulated)",
	() => _KLT_WithEmulation(_KLT_AccentedCase))

; The built-in base reads the picked letters (ErgoptiBaseMapping); an Ergopti
; layout emulated from the registry took the Command level's z for Ctrl+è. With
; none picked, an Ergopti layout sends its own letter and another family its
; Command level (maintainer decision of 2026-12-14).
_KLT_AccentedCase() {
	global Features, KLE_Ergopti
	Had := Features.Has("shortcuts")
	SavedShortcuts := Had ? Features["shortcuts"] : 0
	Features["shortcuts"] := Map("e_grave", Map("letter", "k"))
	try {
		Boot(Id) {
			KeylayoutEmulation_Unload()
			_KLT_WithLayoutFeatures(_KLT_BootLayout(Id), () =>
				AssertTrue(KeylayoutEmulation_Boot("C:\cfg\", _KLT_BootDeps([], _KLT_ReadRepoLocal, (*) => 0))))
		}
		Boot("ergopti")
		AssertTrue(KLE_Ergopti, "the Ergopti family defines its letters")
		AssertEqual("k", KeylayoutEmulation_ShortcutChar("SC010", "^"), "Ctrl+è sends the letter chosen for è")
		AssertEqual("k", KeylayoutEmulation_ShortcutChar("SC010", "#"))
		for Prefix in KLE_SHORTCUT_PREFIXES
			AssertEqual("k", KeylayoutEmulation_ShortcutChar("SC010", Prefix), Prefix . "è sends the letter chosen for è")
		Features["shortcuts"]["e_grave"]["letter"] := ""
		AssertEqual("z", KeylayoutEmulation_ShortcutChar("SC010", "^"), "unset, the chord sends the layout's z")
		Features["shortcuts"]["e_grave"]["letter"] := "k"
		Boot("ergol")
		AssertFalse(KLE_Ergopti)
		Features["shortcuts"]["e_grave"]["letter"] := ""
		AssertFalse(KeylayoutEmulation_ShortcutChar("SC010", "^") == "k", "unset, another family keeps its Command level")
		_KLT_Load("ergopti")
		AssertFalse(KLE_Ergopti, "a load without the boot's entry reads no choice")
	} finally {
		KeylayoutEmulation_Unload()
		if Had
			Features["shortcuts"] := SavedShortcuts
		else
			Features.Delete("shortcuts")
	}
}

Test("keylayout emulation: boot registers first, then loads the local copy and never downloads it (layout-registry-emulation)",
	() => _KLT_WithEmulation(_KLT_BootCase))

_KLT_BootCase() {
	global KLE_Model, KLE_Id
	Log := []
	NoFetch := (*) => Log.Push("fetch")
	KeylayoutEmulation_Unload()
	_KLT_WithLayoutFeatures(_KLT_BootLayout(""), () =>
		AssertFalse(KeylayoutEmulation_Boot("C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch))))
	AssertEqual(0, Log.Length, "nothing selected: nothing registered, nothing downloaded")
	_KLT_WithLayoutFeatures(_KLT_BootLayout("..\evil"), () =>
		AssertFalse(KeylayoutEmulation_Boot("C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch))))
	AssertEqual(0, Log.Length, "an invalid id registers nothing")

	_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
		AssertTrue(KeylayoutEmulation_Boot("C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch))))
	AssertEqual("register", _KLT_Join(Log), "a local copy is loaded without a download")
	AssertEqual("ergol", KLE_Id)

	; Missing locally and not shipped (an uninstalled layout, then the reload):
	; the hotkeys are still registered, the layout stays chosen, and the boot
	; never downloads it (decided on 2026-11-12, as macOS and Linux); the menu
	; names it as failed.
	KeylayoutEmulation_Unload()
	Log := []
	Fetch := (*) => Log.Push("fetch")
	_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
		AssertFalse(KeylayoutEmulation_Boot("C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadNothing, Fetch)),
			"an uninstalled layout the app does not ship is not emulated"))
	AssertEqual("register", _KLT_Join(Log), "an uninstall then a reload never reinstalls the layout")
	AssertFalse(IsObject(KLE_Model), "nothing is emulated")
	AssertEqual("ergol", KeylayoutEmulation_FailedId(), "the menu is told the chosen layout is not emulated")
	_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
		AssertTrue(KeylayoutEmulation_Boot("C:\cfg\", _KLT_BootDeps([], _KLT_ReadRepoLocal, Fetch))))
	AssertEqual("", KeylayoutEmulation_FailedId(), "installed again, the layout resumes and the failure clears")
}

Test("keylayout emulation: a chosen layout without an installed copy emulates the shipped one (emu-02)",
	() => _KLT_WithEmulation(_KLT_ShippedCase))

; macOS and Linux emulate the copy the app ships when the chosen layout is not
; installed (_shared/layouts/engine/emulation/settings.lua M.source); Windows
; reported « emulation failed » instead (maintainer decision of 2026-12-12).
_KLT_ShippedCase() {
	global KLE_Id
	Log := []
	NoFetch := (*) => Log.Push("fetch")
	KeylayoutEmulation_Unload()
	; The real boot dependencies: no installed copy under C:\cfg\, the shipped registry.
	Deps := _KLE_DefaultBootDeps()
	Deps["register"] := (Table) => (Log.Push("register"), 1)
	Deps["install"] := NoFetch
	_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
		AssertTrue(KeylayoutEmulation_Boot("C:\cfg\", Deps), "the shipped ergol copy is emulated"))
	AssertEqual("register", _KLT_Join(Log), "the shipped copy is read, never downloaded")
	AssertEqual("ergol", KLE_Id)
	AssertEqual("", KeylayoutEmulation_FailedId(), "the menu reports no failure")

	; A damaged installed copy is reported, never replaced by the shipped one.
	KeylayoutEmulation_Unload()
	Damaged := _KLT_BootDeps([], _KLT_ReadNothing, NoFetch, (*) => true, _KLE_ReadShipped)
	_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
		AssertFalse(KeylayoutEmulation_Boot("C:\cfg\", Damaged), "a damaged installed copy is not emulated"))
	AssertEqual("ergol", KeylayoutEmulation_FailedId())

	; An unusable installed-layouts record is reported too.
	KeylayoutEmulation_Unload()
	BadRecord := _KLT_BootDeps([], _KLT_ReadNothing, NoFetch, (*) => _KLT_ShipsNothing("record"), _KLE_ReadShipped)
	_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
		AssertFalse(KeylayoutEmulation_Boot("C:\cfg\", BadRecord), "an unreadable record emulates nothing"))
	AssertEqual("ergol", KeylayoutEmulation_FailedId())
	AssertEqual("register", _KLT_Join(Log), "no download in any case")
}

Test("keylayout emulation: the layout manager reloads the emulated layout in place (layout-change-in-place)",
	() => _KLT_WithEmulation(_KLT_ReloadInPlaceCase))

; Linux and macOS reload their emulation in place after the layout manager
; changed the emulated layout (maintainer decision, 2026-11-25); Windows
; reloaded the driver, which closed the layout manager. The hotkeys this boot
; registered stay, the copy is resolved as the boot resolves it.
_KLT_ReloadInPlaceCase() {
	global KLE_Model, KLE_Id, KLE_Registered, KLE_BootFailedId
	SavedRegistered := KLE_Registered, SavedFailed := KLE_BootFailedId
	Log := []
	NoFetch := (*) => Log.Push("fetch")
	try {
		KeylayoutEmulation_Unload()
		KLE_BootFailedId := ""
		KLE_Registered := false
		_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
			AssertFalse(KeylayoutEmulation_ReloadInPlace("ergol", "C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch)),
				"a boot that registered no emulation hotkeys must reload the driver"))
		AssertFalse(IsObject(KLE_Model))
		KLE_Registered := true
		_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
			AssertFalse(KeylayoutEmulation_ReloadInPlace("ergol", "C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch)),
				"hotkeys registered for no layout at boot are not this layout's"))
		_KLT_Load("ergol")
		_KLT_WithLayoutFeatures(_KLT_BootLayout("ergopti"), () =>
			AssertFalse(KeylayoutEmulation_ReloadInPlace("ergol", "C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch)),
				"a layout that is not the chosen one is not reloaded"))
		; Uninstalled, not shipped: the emulation stops and the menu names it.
		_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
			AssertTrue(KeylayoutEmulation_ReloadInPlace("ergol", "C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadNothing, NoFetch))))
		AssertFalse(IsObject(KLE_Model), "an uninstalled layout is no longer emulated")
		AssertEqual("ergol", KeylayoutEmulation_FailedId())
		; Installed again: it resumes without registering anything.
		_KLT_WithLayoutFeatures(_KLT_BootLayout("ergol"), () =>
			AssertTrue(KeylayoutEmulation_ReloadInPlace("ergol", "C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch))))
		AssertTrue(IsObject(KLE_Model))
		AssertEqual("ergol", KLE_Id)
		AssertEqual("", KeylayoutEmulation_FailedId(), "installed again, the failure clears")
		AssertEqual(0, Log.Length, "the in-place reload never registers nor downloads")
		Composer := LayoutRegistry_Composer()["id"]
		_KLT_WithLayoutFeatures(_KLT_BootLayout(Composer), () =>
			AssertFalse(KeylayoutEmulation_ReloadInPlace(Composer, "C:\cfg\", _KLT_BootDeps(Log, _KLT_ReadRepoLocal, NoFetch)),
				"the composed layout's source hotkeys follow the boot"))
	} finally {
		KeylayoutEmulation_Unload()
		KLE_Registered := SavedRegistered
		KLE_BootFailedId := SavedFailed
	}
}

; Capture the actual registration boundary, including names built by concatenation.
; Resolve expectations independently from the shared physical-key registry.
_KLT_ResetKeyCase(Code) {
	global CategoryEnabled, LayerEnabled, KLE_Registered
	static Registry := JsonParse(FileRead(_SharedDir . "\layouts\data\keycodes\physical_keys.json", "UTF-8"))
	Record := Registry["keys"][Code]
	Saved := [CategoryEnabled, LayerEnabled, KLE_Registered]
	try {
		CategoryEnabled := Map("Layout", true)
		LayerEnabled := false
		KLE_Registered := false
		Capture := {Criterion: 0, Rows: Map()}
		KeylayoutEmulation_Register(LayoutRegistry_Keycodes(),
			(Name, Callback, Options) => Capture.Rows[Name] := Map("callback", Callback,
				"criterion", Capture.Criterion, "options", Options),
			(Args*) => Capture.Criterion := Args.Length ? Args[1] : 0, 0,
			(Scan, Callback, Criterion) => Capture.Rows["#" . Scan] := Criterion)
		Name := "~" . Record["ahk"]
		AssertTrue(Capture.Rows.Has(Name), Code . ": the computed reset must share its scan-code identity")
		AssertFalse(Capture.Rows.Has("~" . Record["ahk_send"]), Code . ": no shadowed name twin")
		Row := Capture.Rows[Name]
		Seeds := JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\keylayout_vectors.json", "UTF-8"))["dead_reset_seeds"]
		Assert(Seeds.Length >= 5, "all shipped dead-key seed cases must be replayed")
		for Seed in Seeds {
			_KLT_Load(Seed["layout"])
			Plain := KeylayoutEmulation_Press("SC020", false, false, false)
			AssertFalse(Row["criterion"].Call(), "a reset stays inert without a pending dead key")
			AssertEqual("", _KLT_Press(Seed["press"]),
				Seed["layout"] . " " . Seed["press"] . ": the seed starts a dead key")
			AssertTrue(Row["criterion"].Call(), Name . ": the registered reset owns a pending dead key")
			CategoryEnabled["Layout"] := false
			AssertFalse(Row["criterion"].Call(), "a disabled layout leaves navigation native")
			CategoryEnabled["Layout"] := true
			LayerEnabled := true
			AssertFalse(Row["criterion"].Call(), "an active navigation layer keeps its ownership")
			LayerEnabled := false
			Row["callback"].Call(Name)
			AssertFalse(Row["criterion"].Call(), "the actual registered callback cancels the pending accent")
			AssertEqual(Plain, KeylayoutEmulation_Press("SC020", false, false, false),
				Code . " on " . Seed["layout"] . ": the next letter must have no stale accent")
		}
	} finally {
		CategoryEnabled := Saved[1]
		LayerEnabled := Saved[2]
		KLE_Registered := Saved[3]
	}
}
for Code in ["Backspace", "Escape", "Enter", "Tab", "Delete", "ArrowLeft", "ArrowRight", "ArrowUp",
	"ArrowDown", "Home", "End", "PageUp", "PageDown"]
	Test("keylayout emulation: " . Code . " cancels pending accents by physical identity (keylayout-dead-reset-identity)",
		_KLT_WithEmulation.Bind(_KLT_ResetKeyCase.Bind(Code)))

; ILD-2: only a Ctrl other than AltGr's own turns an AltGr press into a Ctrl
; chord; the fake LCtrl of a standard AltGr layout never does.
_KLT_RealCtrlHeldCase() {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	SavedKana := _ALTGR_KANA_FIXUP, SavedProbe := _ALTGR_LAYOUT_PROBE.Clone()
	try {
		_ALTGR_KANA_FIXUP := false
		_ALTGR_LAYOUT_PROBE["altgr_level"] := true
		Down(Keys) => (Name) => InStr(" " . Keys . " ", " " . Name . " ") > 0
		AssertTrue(_KLE_RealCtrlHeld(Down("RCtrl"), (Name) => 0), "a right Ctrl is a real Ctrl")
		AssertFalse(_KLE_RealCtrlHeld(Down("LCtrl"), (Name) => 0), "AltGr's fake LCtrl is not")
		AssertTrue(_KLE_RealCtrlHeld(Down("LCtrl"), (Name) => 1), "a left Ctrl the ledger knows as real is")
		AssertFalse(_KLE_RealCtrlHeld(Down(""), (Name) => 1), "no Ctrl held, no chord")
		_ALTGR_LAYOUT_PROBE["altgr_level"] := false
		AssertTrue(_KLE_RealCtrlHeld(Down("LCtrl"), (Name) => 0), "without a fake LCtrl, a left Ctrl is real")
		AssertEqual("^", _KLE_AltGrShortcutMods(true, false))
		AssertEqual("^+", _KLE_AltGrShortcutMods(true, true))
		AssertEqual("", _KLE_AltGrShortcutMods(false, true), "AltGr alone types its level")
	} finally {
		_ALTGR_KANA_FIXUP := SavedKana
		_ALTGR_LAYOUT_PROBE := SavedProbe
	}
}
Test("keylayout emulation: Ctrl+AltGr sends Ctrl and the logical key only with a real Ctrl (ILD-2)",
	_KLT_RealCtrlHeldCase)

; SCD-3: a Ctrl slot of the logical key fires for Ctrl+AltGr+key; with none
; assigned, or set to none, the chord goes on as Ctrl and the key (ILD-2).
_KLT_AltGrCtrlSlotCase() {
	Slots := Map("primary_b", "select_line", "primary_shift_v", "paste_plain", "primary_x", "none")
	AssertEqual("primary_b", _KLE_AltGrSlotFor("b", "^", Slots), "Ctrl+AltGr+b runs the ctrl_b slot")
	AssertEqual("primary_b", _KLE_AltGrSlotFor("B", "^", Slots), "the slot follows the letter, whatever its case")
	AssertEqual("primary_shift_v", _KLE_AltGrSlotFor("v", "^+", Slots), "with Shift, the Ctrl+Shift slot")
	AssertEqual("", _KLE_AltGrSlotFor("x", "^", Slots), "a slot set to none sends the chord")
	AssertEqual("", _KLE_AltGrSlotFor("c", "^", Slots), "no slot, the chord")
	AssertEqual("", _KLE_AltGrSlotFor("", "^", Slots), "no logical key, no slot")
}
Test("keylayout emulation: a Ctrl slot fires for Ctrl+AltGr+key (SCD-3)", _KLT_AltGrCtrlSlotCase)
