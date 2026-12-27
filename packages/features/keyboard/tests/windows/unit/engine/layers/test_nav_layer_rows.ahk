; packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_rows.ahk

; ==============================================================================
; MODULE: Navigation Layer Row Tests
; DESCRIPTION:
; Each field of the hotkey row a binding becomes, each row the table refuses, and
; what a boot logs and keeps when a layer file is right, partly wrong or useless.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk
#Include %A_ScriptDir%/support/log_capture.ahk





; =======================
; =======================
; ======= 1/ Rows =======
; =======================
; =======================

; A registry whose keys carry their AutoHotkey names, as physical_keys.json does.
_NLR_Context() {
	Keys := Map()
	for Row in [["KeyA", "key", "SC010", 0], ["ArrowUp", "key", "SC148", "Up"], ["End", "key", "SC14F", "End"],
		["AltRight", "key", "SC138", "RAlt"], ["WheelUp", "wheel", "WheelUp", "WheelUp"],
		["MouseBack", "mouse_button", "XButton1", "XButton1"]]
		Keys[Row[1]] := Map("kind", Row[2], "ahk", Row[3], "ahk_send", Row[4])
	return Map("keys", Keys)
}

; Every field of a row, in one line.
_NLR_Text(Row) {
	Out := ""
	for Field in ["code", "hotkey", "criterion", "action", "send_open", "counted", "count", "handler", "kana_guard", "pointer"]
		Out .= (A_Index == 1 ? "" : " | ") . Row[Field]
	return Out
}

_NLR_Chord(Key, Mods*) => Map("mods", Mods, "key", Key)

_NLR_EveryFieldOfARow() {
	Rows := [
		["KeyA", Map("kind", "keystroke", "repeatable", 0, "chords", [_NLR_Chord("KeyA")]),
			"KeyA | *SC010 | layer | send:{SC010} | {SC010 | 0 | 0 |  | 0 | 0"],
		["KeyA", Map("kind", "keystroke", "repeatable", 1, "chords",
			[_NLR_Chord("End", "shift", "ctrl"), _NLR_Chord("ArrowUp", "meta", "alt")]),
			"KeyA | *SC010 | layer | send:^+{End}#!{Up N} | ^+{End}#!{Up | 1 | 0 |  | 0 | 0"],
		["WheelUp", Map("kind", "repeat_count", "count", 7),
			"WheelUp | *WheelUp | layer | repeat_count:7 |  | 0 | 7 |  | 0 | 1"],
		["MouseBack", Map("kind", "call", "handler", "maximize_window"),
			"MouseBack | *XButton1 | layer | call:maximize_window |  | 0 | 0 | maximize_window | 0 | 1"],
		["KeyA", Map("kind", "none"), "KeyA | *SC010 | layer | none |  | 0 | 0 |  | 0 | 0"]]
	for Row in Rows {
		Built := NavLayer_BuildTable(Map(Row[1], Row[2]), _NLR_Context())
		AssertEqual(1, Built.Length)
		AssertEqual(Row[3], _NLR_NormalPrefix(_NLR_Text(Built[1])), "row " . A_Index)
	}
	AltGr := NavLayer_BuildTable(Map("AltRight", Map("kind", "none")), _NLR_Context())
	AssertEqual("AltRight | ~SC01D & ~SC138 | layer | none |  | 0 | 0 |  | 0 | 0", _NLR_Text(AltGr[1]))
	AssertEqual("AltRight | *SC138 | layer | none |  | 0 | 0 |  | 0 | 0", _NLR_Text(AltGr[2]))
}
; Send reads modifier symbols in any order; the registrar owns the one used.
_NLR_NormalPrefix(Text) => StrReplace(StrReplace(Text, "+^", "^+"), "!#", "#!")
Test("nav layer rows: each kind of binding fills its own fields and leaves the others empty", _NLR_EveryFieldOfARow)

_NLR_RefusedRows() {
	Ctx := _NLR_Context()
	Key := (Resolution) => NavLayer_BuildTable.Bind(Map("KeyA", Resolution), Ctx)
	Rows := [
		[NavLayer_BuildTable.Bind("text", Ctx), "NavLayer_BuildTable: NavLayer_BuildTable needs the layer's bindings as a Map."],
		[NavLayer_BuildTable.Bind(Map("KeyQ", 0), Ctx),
			"NavLayer_BuildTable: The layer binds 'KeyQ', which is not in the physical-key registry."],
		[Key(Map("kind", "call", "handler", "explode")), "_NavLayer_Row: No Windows handler implements call:explode."],
		[Key(Map("kind", "sing")), "_NavLayer_Row: Unknown layer resolution kind 'sing'."],
		[Key(Map("kind", "keystroke", "repeatable", 0, "chords", [])),
			"_NavLayer_SendOpen: A keystroke resolution needs at least one chord."],
		[Key(Map("kind", "keystroke", "repeatable", 0, "chords", "KeyA")),
			"_NavLayer_SendOpen: A keystroke resolution needs at least one chord."],
		[Key(Map("kind", "keystroke", "repeatable", 0, "chords", [_NLR_Chord("End", "fn")])),
			"_NavLayer_ModifierPrefix: Windows cannot send the modifier 'fn'."],
		[NavLayer_Callback.Bind(Map("action", "sing:la")), "NavLayer_Callback: Unknown navigation-layer action 'sing:la'."]]
	for Row in Rows
		AssertEqual("ValueError at " . Row[2], TestLayerThrown(Row[1]), "row " . A_Index)
	_NLT_ResetRegistration()
	Calls := []
	AssertEqual("ValueError at NavLayer_Register: Unknown navigation-layer criterion 'always'.",
		TestLayerThrown(NavLayer_Register.Bind([Map("criterion", "always", "action", "none")], (Args*) => Calls.Push(1), (*) => 0)))
	AssertEqual(0, Calls.Length, "a bad row stops the table before any hotkey exists")
}
Test("nav layer rows: a row Windows cannot run is refused by name before any hotkey", _NLR_RefusedRows)

_NLR_SwallowedKey() {
	Sent := []
	Swallow := NavLayer_Callback(Map("action", "none"), (Text) => Sent.Push(Text), (Count) => Sent.Push(Count))
	AssertEqual("", Swallow.Call("*SC010"), "the key is taken")
	AssertEqual(0, Sent.Length, "and does nothing")
}
Test("nav layer rows: a key bound to nothing is swallowed", _NLR_SwallowedKey)

_NLR_ErrorPlace() {
	for Row in [["nav", "", "", "nav"], ["nav", "all", "", "nav.all"], ["", "_meta", "x", "_meta.x"]]
		AssertEqual(Row[4], _NavLayer_ErrorWhere(Map("layer", Row[1], "section", Row[2], "key", Row[3])))
}
Test("nav layer rows: the place of an error names only the parts it has", _NLR_ErrorPlace)





; ===================================
; ===================================
; ======= 2/ What a boot says =======
; ===================================
; ===================================

; Boots the layer on File and answers the log, the registered labels and the return.
_NLR_Boot(File) {
	global NavLayerWritten
	Dir := A_Temp . "\ergopti_nav_rows_" . ProcessExist() . "_" . A_TickCount
	DirCreate(Dir)
	Out := {Labels: "", Count: "", Lines: [], Written: 0}, Saved := NavLayerWritten
	HotkeyFn := (Name, Second, Options := "") => Out.Labels .= Name . (Second == "Off" ? " Off" : "") . ","
	_NLT_ResetRegistration()
	try {
		NavLayerWritten := Map("KeyZ", "stale")
		TestLayerWriteShared(Dir)
		FileAppend(File, Dir . "\mine.toml", "UTF-8-RAW")
		Out.Lines := TestCaptureLog(() => Out.Count := NavLayer_Init(Dir, Dir, HotkeyFn, (*) => 0))
		Out.Written := NavLayerWritten
		for Index, Line in Out.Lines
			Out.Lines[Index] := StrReplace(Line, Dir, "DIR")
	} finally {
		_NLT_ResetRegistration()
		NavLayerWritten := Saved
		DirDelete(Dir, true)
	}
	return Out
}

_NLR_BootKeepsWhatWorks() {
	Boot := _NLR_Boot("[_meta]`nschema_version = 1`n[layers.nav.all]`nKeyZ = 'a'`nWheel = 'a'`nKeyQ = 'a'`n[layers.sym.all]`nKeyZ = 'a'`n")
	AssertEqual(2, Boot.Count, "the keys that are right are registered")
	AssertEqual("*SC02C,*WheelUp,*WheelUp Off,", Boot.Labels, "the wheel is off outside the layer")
	AssertEqual(2, Boot.Written.Count, "and kept as the file writes them")
	AssertEqual("a", Boot.Written["KeyZ"])
	AssertEqual(4, Boot.Lines.Length)
	AssertContains(Boot.Lines[1], "Loading the navigation layer from 'DIR'")
	AssertEqual("[WARNING] [NavLayer] DIR\mine.toml: unknown_key (nav.all.KeyQ) " . Chr(0x2014)
		. " 'KeyQ' is not in the physical-key registry.", Boot.Lines[2], "the wrong key is named with its place")
	AssertEqual("[WARNING] [NavLayer] Layer 'sym' in 'DIR\mine.toml' has no hold key to activate it on Windows; only 'nav' does.",
		Boot.Lines[3], "and so is a layer nothing opens")
	AssertContains(Boot.Lines[4], "Navigation layer registered: 2 hotkey(s) for 2 key(s).")
}
Test("nav layer boot: a partly wrong file keeps what works and names the rest", _NLR_BootKeepsWhatWorks)

_NLR_BootWithoutTheLayer() {
	Boot := _NLR_Boot("[_meta]`nschema_version = 1`n[layers.sym.all]`nKeyZ = 'a'`n")
	AssertEqual(0, Boot.Count)
	AssertEqual(0, Boot.Written.Count, "no navigation layer, nothing to show")
	AssertContains(Boot.Lines[Boot.Lines.Length], "Navigation layer registered: 0 hotkey(s) for 0 key(s).")
}
Test("nav layer boot: a file without a navigation layer registers none", _NLR_BootWithoutTheLayer)
