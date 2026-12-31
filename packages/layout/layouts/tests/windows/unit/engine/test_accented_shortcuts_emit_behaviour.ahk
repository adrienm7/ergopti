; tests/unit/layouts/engine/test_accented_shortcuts_emit_behaviour.ahk

; ==============================================================================
; MODULE: Accented Shortcut Emission Behavior
; DESCRIPTION:
; The letter an emulated layout offers as a key's default, the direct scancode
; probe, the registration map, and the chord sent when a registered key fires.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body with the emulation switches, the shortcut table and the layout cache
; restored afterwards.
_ASEB_Run(Body) {
	global KLE_Ergopti, KLE_Model, LayerEnabled, _AccentedShortcutLayoutCache
	State := _LayoutEmulationState()
	Keys := _ErgoptiShortcutKeys()
	Saved := [State["on"], KLE_Ergopti, KLE_Model, LayerEnabled, _AccentedShortcutLayoutCache, Keys.Clone()]
	try {
		State["on"] := false
		KLE_Ergopti := false
		KLE_Model := 0
		LayerEnabled := false
		Keys.Clear()
		Body.Call(State, Keys)
	} finally {
		State["on"] := Saved[1]
		KLE_Ergopti := Saved[2]
		KLE_Model := Saved[3]
		LayerEnabled := Saved[4]
		_AccentedShortcutLayoutCache := Saved[5]
		Keys.Clear()
		for Id, ScanCode in Saved[6]
			Keys[Id] := ScanCode
	}
}





; =====================================
; =====================================
; ======= 2/ The default letter =======
; =====================================
; =====================================

_ASEB_DefaultLetter(State, Keys) {
	global KLE_Ergopti, KLE_Model
	Expected := AccentedShortcutLayoutLetter("e_acute")
	AssertEqual("", AccentedShortcutEmulatedLayoutLetter("e_acute"), "an OS layout offers no letter")
	State["on"] := true
	AssertEqual("", AccentedShortcutEmulatedLayoutLetter("e_acute"), "a key the emulation lacks offers none")
	; The registered key carries the letter its own layout types there.
	Keys["e_acute"] := { scan: "SC003", letter: "q", layout: "q" }
	AssertEqual("q", AccentedShortcutEmulatedLayoutLetter("e_acute"))
	State["on"] := false
	AssertEqual("", AccentedShortcutEmulatedLayoutLetter("e_acute"), "the key alone does not offer it")

	KLE_Ergopti := true
	AssertEqual("", AccentedShortcutEmulatedLayoutLetter("e_acute"), "an inactive Ergopti source offers none")
	KLE_Model := Map()
	AssertEqual(IsCategoryGated("Layout") ? Expected : "", AccentedShortcutEmulatedLayoutLetter("e_acute"))
	AssertEqual(true, !!IsCategoryGated("Layout"), "the suite keeps the Layout master on")
	_LMDB_Watching(Map("ShortcutLayout_Cells", (*) => Map("SC003", "k"), "KeylayoutEmulation_AccentedScan", (*) => "SC003"),
		(Log) => AssertEqual("k", AccentedShortcutEmulatedLayoutLetter("e_acute"), "the shortcuts of another layout give its own letter"))
	KLE_Ergopti := false
	AssertEqual("", AccentedShortcutEmulatedLayoutLetter("e_acute"), "a source of another family offers none")
}
Test("accented shortcut default letter: only an emulated Ergopti layout offers one",
	() => _ASEB_Run(_ASEB_DefaultLetter))





; =========================================
; =========================================
; ======= 3/ Probe and registration =======
; =========================================
; =========================================

_ASEB_Probe(State, Keys) {
	global _AccentedShortcutLayoutCache
	Hkl := _AccentedShortcutForegroundLayout()
	AssertTrue(AccentedShortcutDirectScanCode("a", Hkl) > 0, "a letter every layout types directly has a key")
	AssertEqual(KS_DirectScanCodeForChar(Hkl, "a"), AccentedShortcutDirectScanCode("a", Hkl))
	Native := Map(0x03, "e_acute")
	_AccentedShortcutLayoutCache := Map(Hkl . "|native", Native, Hkl . "|digits", Map(0x04, "a_grave"))
	AssertTrue(_AccentedShortcutRegistrationKeys(Hkl) == Native,
		"registration takes the native map, whatever the digit policy")
}
Test("accented shortcut registration: the native map of the layout is the one registered",
	() => _ASEB_Run(_ASEB_Probe))





; ====================================
; ====================================
; ======= 4/ The emitted chord =======
; ====================================
; ====================================

; Returns the text typed by Fn, as the keyboard hook sees it. A marker typed
; after it says when everything before it has arrived.
_ASEB_Typed(Fn) {
	Watch := InputHook("V")
	Watch.Start()
	try {
		Fn.Call()
		SendEvent("{Text}#")
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !InStr(Watch.Input, "#") && A_TickCount < Deadline
			Sleep(10)
	} finally Watch.Stop()
	AssertEqual("#", SubStr(Watch.Input, -1), "the marker arrives after the typed text")
	return SubStr(Watch.Input, 1, -1)
}

_ASEB_Emit() {
	global _AccentedShortcutLayoutCache, Features
	Hkl := _AccentedShortcutForegroundLayout()
	Map003 := Map(0x03, "e_acute")
	_AccentedShortcutLayoutCache := Map(Hkl . "|native", Map003, Hkl . "|digits", Map003)
	Features["shortcuts"]["e_acute"]["letter"] := "y"
	Before := A_IsCritical
	AssertEqual("y", _ASEB_Typed(() => _AccentedShortcutEmit("^SC003")), "the picked letter is sent")
	Critical(Before ? Before : "Off")
	AssertEqual("", _ASEB_Typed(() => _AccentedShortcutEmit("^SC004")), "a key without a letter sends nothing")
	Features["shortcuts"]["e_acute"]["letter"] := ""
	AssertEqual("", _ASEB_Typed(() => _AccentedShortcutEmit("^SC003")), "an unset letter sends nothing")
}
Test("accented shortcut emission: a fired chord sends the picked letter and nothing else",
	() => _ASEB_Run((State, Keys) => _ACS_WithShortcuts(_ACS_DefaultConfig(), _ASEB_Emit)))
