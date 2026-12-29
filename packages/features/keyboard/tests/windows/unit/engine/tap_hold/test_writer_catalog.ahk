; tests/unit/keyboard/engine/tap_hold/test_writer_catalog.ahk

; ==============================================================================
; MODULE: Tap-Hold Tray Catalogue
; DESCRIPTION:
; What the tray offers comes from the shared defaults: the keys of this driver,
; in order, and every hold a key can take. A broken entry is left out and named
; in the log, so the submenu never shows a guessed key.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Key rows =======
; ===========================
; ===========================

; Runs Body while the shared folder is a private one whose tap-hold defaults
; hold Text; "" leaves the file out. Each call has its own folder, since the
; TOML readers remember a file by its path.
_THWR_Shared(Target, Text, Body, Pairs := []) {
	global _SharedDir
	static Sequence := 0
	SplitPath(Target, , &Folder)
	Shared := Folder . "\shared" . (++Sequence)
	DirCreate(Shared . "\tap_hold\data")
	Path := Shared . "\tap_hold\data\defaults.toml"
	if (Text != "")
		Assert(FSWriteDurable(Path, Text))
	Saved := _SharedDir
	_SharedDir := Shared
	try Heard := _THWR_Listen(Body, Pairs)
	finally _SharedDir := Saved
	Heard.path := Path
	return Heard
}

_THWR_KeyRow(KeyDef) {
	AssertEqual(4, KeyDef.Count)
	return KeyDef["id"] . " " . KeyDef["i18n"] . " " . KeyDef["hand"] . " " . Type(KeyDef["combinations"]) . KeyDef["combinations"]
}

_THWR_KeyCatalogue(Target) {
	Rows(Label, Entries, Expected, Errors) {
		Heard := _THWR_Shared(Target, "[tap_hold.catalog]`nkeys = [`n" . Entries . "`n]`n", _TH_BuildKeyDefs)
		AssertEqual("", Heard.thrown, Label)
		Lines := []
		for KeyDef in Heard.result
			Lines.Push(_THWR_KeyRow(KeyDef))
		AssertEqual(Expected, _THWR_Lines(Lines), Label)
		AssertEqual(Errors, _THWR_Lines(Heard.errors), Label)
	}
	Tab := '{ id = "tab", hand = "left", ahk = "space" }'
	TabRow := "space " . KeyNameI18n("tab") . " left Integer1"
	Rows("one key", Tab, TabRow, "")
	Rows("a key of the right hand without pairs", '{ id = "enter", hand = "right", ahk = "enter", combinations = false },' . Tab,
		"enter " . KeyNameI18n("enter") . " right Integer0`n" . TabRow, "")
	Rows("a key of another system", '{ id = "fn", hand = "left", hs = "fn" },' . Tab, TabRow, "")
	Incomplete := "[tap_hold.catalog] keys[1] needs an id and a hand — left out."
	for Entry in ['"tab"', '{ hand = "left", ahk = "tab" }', '{ id = "tab", ahk = "tab" }']
		Rows("incomplete entry " . A_Index, Entry . "," . Tab, TabRow, Incomplete)
	Rows("an unknown hand", '{ id = "enter", hand = "middle", ahk = "enter" },' . Tab, TabRow,
		"[tap_hold.catalog] key 'enter' has hand 'middle', not left or right — left out.")
	for Value in ["true", '"no"', "2"]
		Rows("combinations = " . Value, '{ id = "enter", hand = "left", ahk = "enter", combinations = ' . Value . ' },' . Tab,
			TabRow, "[tap_hold.catalog] key 'enter' sets combinations to something other than false — left out.")
}
Test("tap-hold catalogue: the tray lists this driver's keys and leaves a broken entry out by name",
	() => _THWR_In(_THWR_KeyCatalogue))

_THWR_NoKeyCatalogue(Target) {
	for Text in ["[other]`nx = 1`n", "[tap_hold.catalog]`nx = 1`n", '[tap_hold.catalog]`nkeys = "tab"`n', "[tap_hold.catalog]`nkeys = []`n"] {
		Heard := _THWR_Shared(Target, Text, _TH_BuildKeyDefs)
		AssertEqual("", Heard.thrown, "catalogue " . A_Index)
		Assert(Heard.result is Array && Heard.result.Length == 0, "no key row is invented")
		AssertEqual("'" . Heard.path . "' declares no [tap_hold.catalog] keys — the Tap-Hold submenu has no key rows.",
			_THWR_Lines(Heard.errors))
	}
}
Test("tap-hold catalogue: a file without keys gives an empty submenu and says so",
	() => _THWR_In(_THWR_NoKeyCatalogue))

_THWR_ShippedCatalogue() {
	Expected := _THWR_Listen(_TH_BuildKeyDefs)
	AssertEqual("", _THWR_Lines(Expected.errors), "the shipped catalogue has no broken entry")
	AssertEqual(TapHoldKeyDefs().Length, Expected.result.Length, "the tray's table is the shipped one")
	for Index, KeyDef in TapHoldKeyDefs()
		AssertEqual(_THWR_KeyRow(Expected.result[Index]), _THWR_KeyRow(KeyDef), "row " . Index)
	Assert(TapHoldKeyDefs().Length > 10, "the shipped catalogue has its keys")
}
Test("tap-hold catalogue: the table built at start is the shipped catalogue", _THWR_ShippedCatalogue)





; ===================================
; ===================================
; ======= 2/ Hold picker rows =======
; ===================================
; ===================================

_THWR_PickerArrays(Target) {
	Read(Text, Pairs := []) => _THWR_Shared(Target, Text, _TH_ReadHoldPickerArray.Bind("modifiers"), Pairs)
	Expect(Label, Text, Items) {
		Heard := Read(Text)
		AssertEqual("", Heard.thrown . _THWR_Lines(Heard.errors), Label)
		AssertEqual(Items, StrReplace(_THWR_Lines(Heard.result), "`n", "|"), Label)
	}
	Head := "[tap_hold.hold_picker]`n"
	Expect("double and single quotes, spaces, a last comma", Head . 'modifiers = [ "ctrl" , ' . "'alt'" . ',"win", ]`n', "ctrl|alt|win")
	Expect("Windows line ends", StrReplace(Head . '# a note`n`nmodifiers = ["ctrl"]`n', "`n", "`r`n"), "ctrl")
	Expect("only the section's own field", 'modifiers = ["root"]`n[other]`nmodifiers = ["other"]`n' . Head
		. '# modifiers = ["note"]`nleft_modifiers = ["left"]`nmodifiers = ["ctrl"]`n', "ctrl")
	Empty(Label, Heard, Line) {
		AssertEqual("", Heard.thrown, Label)
		Assert(Heard.result is Array && Heard.result.Length == 0, Label . " offers nothing")
		AssertEqual(Line, _THWR_Lines(Heard.errors), Label)
	}
	Empty("no field", Read(Head . 'layers = ["nav"]`n'),
		"[tap_hold.hold_picker] declares no 'modifiers' — the hold picker is short.")
	Empty("a field of a later section", Read(Head . '[after]`nmodifiers = ["after"]`n'),
		"[tap_hold.hold_picker] declares no 'modifiers' — the hold picker is short.")
	Missing := Read("")
	Empty("no file", Missing, "Cannot read '" . Missing.path . "' — the hold picker has no modifiers.")
	Failed := Read(Head, [[ReadTomlFile, _THWR_Fail.Bind("closed")]])
	Empty("a read that throws", Failed, "Cannot read '" . Failed.path . "' — the hold picker has no modifiers.")
}
Test("tap-hold catalogue: the picker reads its own arrays, or names the file or field it misses",
	() => _THWR_In(_THWR_PickerArrays))

_THWR_HoldOptions(Target) {
	Heard := _THWR_Shared(Target, '[tap_hold.hold_picker]`nmodifiers = ["a", "b", "c"]`nlayers = ["nav", "sym"]`n', _TH_BuildHoldOptions)
	Lines := []
	for Opt in Heard.result {
		AssertEqual(3, Opt.Count)
		Lines.Push(Opt["kind"] . "<" . Opt["id"] . ">" . Opt["i18n"])
	}
	AssertEqual("none<>tap_hold.hold.none`nmodifier<a>`nmodifier<a+b>`nmodifier<a+b+c>`nmodifier<a+c>`nmodifier<b>`n"
		. "modifier<b+c>`nmodifier<c>`nlayer<nav>tap_hold.hold.nav_layer`nlayer<sym>tap_hold.hold.sym_layer",
		_THWR_Lines(Lines), "no hold first, each set of modifiers once, then the layers")
}
Test("tap-hold catalogue: the hold picker offers no hold, every set of modifiers and the layers",
	() => _THWR_In(_THWR_HoldOptions))
