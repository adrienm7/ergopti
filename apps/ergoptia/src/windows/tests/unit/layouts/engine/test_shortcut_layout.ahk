; tests/unit/layouts/engine/test_shortcut_layout.ahk

; The shortcuts of another layout ([layout] shortcut_layout,
; layouts/engine/shortcut_layout.ahk): the registry emulation over the shared
; vectors, then the built-in emulation's chord variants, letter table and menu
; command (shortcut-layout-2026-12-24).

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body with an emulated layout, the given choice and picked letters, the
; built-in emulation's hotkeys on; every state it touches is restored.
_SCL_With(Choice, Picked, Body) {
	global Features, RemappedList
	Owner := _LayoutEmulationState(), Chords := _ShortcutLayout_State(), Keys := _ErgoptiShortcutKeys()
	Saved := [Features, RemappedList, Owner.Clone(), Chords.Clone(), Keys.Clone()]
	Shortcuts := Map()
	for Id, Letter in Picked
		Shortcuts[Id] := Map("letter", Letter)
	try {
		Features := Map("shortcuts", Shortcuts, "layout", Map(ConfigLeaf.ERGOPTI_BASE, true, ConfigLeaf.SHORTCUT_LAYOUT, Choice,
			"emulate_number_row", true, "emulate_top_row", true, "emulate_home_row", true, "emulate_bottom_row", true))
		Owner["stage"] := "ready", Owner["on"] := true, Owner["remapped"] := Map()
		RemappedList := Owner["remapped"]
		Chords["registered"] := false
		Body.Call()
	} finally {
		Features := Saved[1], RemappedList := Saved[2]
		for Index, Live in Map(3, Owner, 4, Chords, 5, Keys) {
			Live.Clear()
			for Key, Value in Saved[Index]
				Live[Key] := Value
		}
	}
}

; Three keys of a built-in layout: è on KeyQ, a letter on KeyV's place, a digit.
_SCL_Mapping() => Map(0x10, { c: "z", alt: "è", feature: "e_grave" }, 0x2F, "g", 0x02, "1")

; Registers the built-in chords through ports that record them.
; @returns {Map} "count", "chords" (name -> callback), "criteria" (name ->
;   criterion), "win" (scan -> Map(callback, criterion)), "sent" and "locks".
_SCL_Register() {
	Out := Map("chords", Map(), "criteria", Map(), "win", Map(), "sent", [], "locks", 0)
	Current := 0
	Select(Criterion := 0) {
		Current := Criterion
	}
	Create(Name, Callback, Options) {
		Out["chords"][Name] := Callback
		Out["criteria"][Name] := Current
	}
	Out["count"] := ShortcutLayout_RegisterBuiltin(Create, Select, (Keys, Char) => Out["sent"].Push(Keys),
		() => Out["locks"] += 1,
		(Sc, Callback, Criterion) => Out["win"][Sc] := Map("callback", Callback, "criterion", Criterion))
	AssertEqual(0, Current, "the criterion is reset")
	return Out
}

; What the recorded chord Name sends.
_SCL_Send(Recorded, Name) {
	Recorded["chords"][Name].Call(Name)
	return Recorded["sent"].Pop()
}





; =========================================
; =========================================
; ======= 2/ The registry emulation =======
; =========================================
; =========================================

_SCL_VectorsCase() {
	global KLE_Ergopti
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\shortcut_layout_vectors.json", "UTF-8"))["vectors"]
	Failures := []
	Loaded := ""
	Replay(Vector) {
		Parts := StrSplit(Vector["press"], " ")
		Sc := Parts.Pop()
		if Vector.Has("types") {
			KeylayoutEmulation_ResetDeadKey()
			Got := KeylayoutEmulation_Press(Sc, Parts.Length == 1, false, false), Wanted := Vector["types"]
		} else if KLE_NATIVE_CHORD_KEYS.Has(Sc)
			; No chord hotkey exists on this key.
			Got := "", Wanted := Vector["sends"]
		else {
			Prefix := Map("ctrl", "^", "alt", "!", "win", "#")[Parts[1]] . (Parts.Length > 1 ? "+" : "")
			Got := KeylayoutEmulation_ShortcutChar(Sc, Prefix), Wanted := Vector["sends"]
		}
		if Got !== Wanted
			Failures.Push(Vector["id"] . " gave [" . Got . "] instead of [" . Wanted . "]")
	}
	for Vector in Vectors {
		if Vector["layout"] != Loaded {
			Loaded := Vector["layout"]
			_KLT_Load(Loaded)
		}
		KLE_Ergopti := SubStr(Loaded, 1, 7) == "ergopti"
		_SCL_With(Vector["choice"], Vector.Get("picked", Map()), Replay.Bind(Vector))
	}
	Assert(Vectors.Length >= 15, "the corpus is read")
	AssertEqual(0, Failures.Length, _KLT_Join(Failures))
}
Test("shortcut layout: the registry emulation sends the chosen layout's shortcuts and types the same (shortcut-layout-2026-12-24)",
	() => _KLT_WithEmulation(_SCL_VectorsCase))





; =========================================
; =========================================
; ======= 3/ The built-in emulation =======
; =========================================
; =========================================

_SCL_OwnCreatesNothing() {
	Recorded := _SCL_Register()
	AssertEqual(0, Recorded["count"], "the layout's own shortcuts need no hotkey")
	AssertEqual(0, Recorded["chords"].Count + Recorded["win"].Count)
}
Test("shortcut layout: a user who keeps the emulated layout's shortcuts gets no hotkey (shortcut-layout-2026-12-24)",
	() => _SCL_With("own", Map(), _SCL_OwnCreatesNothing))

_SCL_BuiltinCase() {
	ShortcutLayout_FillRemapped(LayoutEmulationRemapped(), _SCL_Mapping())
	Recorded := _SCL_Register()
	AssertEqual(Recorded["count"], Recorded["chords"].Count + Recorded["win"].Count, "one variant per chord")
	AssertEqual("^{v}", _SCL_Send(Recorded, "^SC02F"), "Ctrl on QWERTY's V pastes")
	AssertEqual("^+{v}", _SCL_Send(Recorded, "^+SC02F"))
	AssertEqual("!{q}", _SCL_Send(Recorded, "!SC010"), "the accented key's own letter is replaced")
	AssertEqual("{Blind}{v}", _SCL_Send(Recorded, "*SC02F"), "a chord of two modifiers keeps them")
	Recorded["win"]["SC02F"]["callback"].Call()
	AssertEqual("#{v}", Recorded["sent"].Pop(), "the Win chord")
	Recorded["win"]["SC026"]["callback"].Call()
	AssertEqual(1, Recorded["locks"], "Win+L locks: a synthetic one does not")
	AssertTrue(Recorded["criteria"]["^SC02F"].Call("^SC02F"), "the key is emulated")
	AssertTrue(Recorded["win"]["SC02F"]["criterion"].Call(), "the Win broker asks without a name")
	AssertFalse(Recorded["chords"].Has("^SC002"), "the number row keeps the layout's chords")
	Features["layout"]["emulate_bottom_row"] := false
	AssertFalse(Recorded["criteria"]["^SC02F"].Call("^SC02F"), "a row switched off is the system layout's")
	Features["layout"]["emulate_bottom_row"] := true
	Features["layout"][ConfigLeaf.SHORTCUT_LAYOUT] := "own"
	AssertFalse(Recorded["criteria"]["^SC02F"].Call("^SC02F"), "back to the layout's own, live")
}
Test("shortcut layout: the built-in emulation sends QWERTY's shortcuts (shortcut-layout-2026-12-24)",
	() => _SCL_With("qwerty", Map(), _SCL_BuiltinCase))

_SCL_AzertyCase() {
	ShortcutLayout_FillRemapped(LayoutEmulationRemapped(), _SCL_Mapping())
	Recorded := _SCL_Register()
	AssertEqual("^{k}", _SCL_Send(Recorded, "^SC010"), "the letter picked for è wins")
	AssertEqual("^{!}", _SCL_Send(Recorded, "^SC035"), "a character AutoHotkey reads as a modifier is sent as itself")
	AssertEqual("^{SC01A}", _SCL_Send(Recorded, "^SC01A"), "AZERTY's dead key keeps the system layout's key")
}
Test("shortcut layout: a picked letter, a punctuation key and a dead key on AZERTY (shortcut-layout-2026-12-24)",
	() => _SCL_With("azerty", Map("e_grave", "k"), _SCL_AzertyCase))

_SCL_WildCase() {
	Held := Map()
	State(Name) => Held.Get(Name, 0)
	AssertFalse(_ShortcutLayout_ChordHeld(State), "a plain press types the layout")
	Held["Ctrl"] := 1, Held["RAlt"] := 1
	AssertFalse(_ShortcutLayout_ChordHeld(State), "AltGr adds a Ctrl: it types the layout")
	Held.Clear(), Held["Ctrl"] := 1, Held["LAlt"] := 1
	AssertTrue(_ShortcutLayout_ChordHeld(State), "the left Ctrl+Alt is a shortcut")
	Held.Clear(), Held["RWin"] := 1
	AssertTrue(_ShortcutLayout_ChordHeld(State), "so is any Win chord")
}
Test("shortcut layout: the wildcard variant takes the chords of two modifiers alone (shortcut-layout-2026-12-24)", _SCL_WildCase)

_SCL_LettersCase() {
	Remapped := LayoutEmulationRemapped()
	ShortcutLayout_FillRemapped(Remapped, _SCL_Mapping())
	AssertEqual("SC02F", Remapped["v"], "a slot on V follows QWERTY's V key")
	AssertEqual("SC022", Remapped["g"], "not the key that types g")
	AssertEqual("SC010", Remapped["q"])
	AssertEqual("SC002", Remapped["1"], "the number row keeps its keys")
	AssertEqual("q", AccentedShortcutEmulatedLayoutLetter("e_grave"), "the menu's default row names the letter sent")
	Features["shortcuts"]["e_grave"] := Map("letter", "k")
	AssertTrue(ErgoptiShortcutLetterFollow("e_grave"))
	AssertFalse(Remapped.Has("q"), "a pick moves the key's letter")
	AssertEqual("SC025", Remapped["k"], "a letter another key has keeps that key")
	Features["layout"][ConfigLeaf.SHORTCUT_LAYOUT] := "own"
	Features["shortcuts"].Delete("e_grave")
	ShortcutLayout_FillRemapped(Remapped, _SCL_Mapping())
	AssertEqual("SC02F", Remapped["g"], "the layout's own letters again")
	AssertEqual("SC010", Remapped["z"], "and the accented key's")
	AssertEqual(3, Remapped.Count)
}
Test("shortcut layout: a keyboard slot follows the key whose chord names its letter (shortcut-layout-2026-12-24)",
	() => _SCL_With("qwerty", Map(), _SCL_LettersCase))





; ====================================
; ====================================
; ======= 4/ The menu's choice =======
; ====================================
; ====================================

_SCL_ChooseCase() {
	Calls := []
	Write(Path, Value) {
		AssertEqual("layout.shortcut_layout", Path)
		Features["layout"][ConfigLeaf.SHORTCUT_LAYOUT] := Value
		return true
	}
	Ports := Map("write", Write, "slots", () => (Calls.Push("slots"), true), "broker", () => (Calls.Push("broker"), true),
		"reload", () => (Calls.Push("reload"), 1), "rebuild", () => (Calls.Push("rebuild"), 1))
	ShortcutLayout_Choose("qwerty", Ports)
	AssertEqual("reload", _KLT_Join(Calls, " "), "no chord hotkey exists yet: a boot creates them")
	_ShortcutLayout_State()["registered"] := true
	Calls.Length := 0
	AssertTrue(ShortcutLayout_Choose("azerty", Ports))
	AssertEqual("slots broker rebuild", _KLT_Join(Calls, " "), "another layout applies live")
	Calls.Length := 0
	AssertTrue(ShortcutLayout_Choose("own", Ports))
	AssertEqual("slots broker rebuild", _KLT_Join(Calls, " "), "so does the layout's own")
}
Test("shortcut layout: the menu's choice applies live once its hotkeys exist, else reloads (shortcut-layout-2026-12-24)",
	() => _SCL_With("own", Map(), _SCL_ChooseCase))
