; tests/unit/ai/ui_mutation/test_hotkeys_chords.ahk

; ==============================================================================
; MODULE: AI Hotkey Chord Translation Mutation Tests
; DESCRIPTION:
; Pins the grammar of the LLM menu chords: what is refused as native AutoHotkey
; syntax, as a pointer key or as a modifier without a Windows equivalent, and
; the exact warning each refusal logs.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Native Syntax =======
; ================================
; ================================

_HKM_NativeSyntaxRefusals() {
	for Key in ["", "vk41", "VK4F", "vk7", "vk41sc01e", "vk4sc1", "sc01e", "SC1F",
			"lctrl", "RWin", "shift", "a b", "a`tb", "*a", "~a", "$a", "<a", ">a",
			"^a", "a!", "a#", "a&b", "&"]
		AssertEqual(true, _LLM_Menu_ShortcutKeyUsesNativeSyntax(Key),
			"<" . Key . "> must be refused as native syntax")
	for Value in [5, 0, Map(), ["a"]]
		AssertEqual(true, _LLM_Menu_ShortcutKeyUsesNativeSyntax(Value),
			"a " . Type(Value) . " is not a key name")
}
Test("[hotkeys-chords] native AutoHotkey spellings are refused as chord keys",
	_HKM_NativeSyntaxRefusals)

_HKM_PlainKeysAccepted() {
	for Key in ["a", "Z", "0", "f12", "space", "numpadenter", "scrolllock", "vk",
			"sc", "vkz", "xvk41", "vk41x", "xsc01e", "sc01ex", "vk41sc", "+", "é", "-"]
		AssertEqual(false, _LLM_Menu_ShortcutKeyUsesNativeSyntax(Key),
			"<" . Key . "> is an ordinary key name")
}
Test("[hotkeys-chords] ordinary key names are not mistaken for native syntax",
	_HKM_PlainKeysAccepted)





; ==============================
; ==============================
; ======= 2/ Translation =======
; ==============================
; ==============================

_HKM_TranslationAccepts() {
	_HKM_AssertTranslation("a", "a")
	_HKM_AssertTranslation("win+shift+alt+ctrl+k", "^!+#k")
	_HKM_AssertTranslation(" ctrl + Return ", "^enter")
	; One character away from a reserved pointer key on each side.
	for Key in ["xlbutton", "lbuttonx", "button", "xbutton3", "xbutton", "wheel",
			"wheelupx", "xwheelup"]
		_HKM_AssertTranslation("ctrl+" . Key, "^" . Key)
}
Test("[hotkeys-chords] an accepted chord translates without any warning",
	_HKM_TranslationAccepts)

_HKM_TranslationEmpty() {
	_HKM_AssertTranslation("", "")
	_HKM_AssertTranslation(" `t ", "")
}
Test("[hotkeys-chords] an empty chord means no hotkey and is not a warning",
	_HKM_TranslationEmpty)

_HKM_TranslationParseRefusals() {
	_HKM_AssertTranslation("crtl+a", "",
		"Rejected LLM shortcut 'crtl+a': unknown modifier: crtl.")
	_HKM_AssertTranslation("ctrl+", "",
		"Rejected LLM shortcut 'ctrl+': a chord cannot contain an empty token.")
	_HKM_AssertTranslation(5, "",
		"Rejected LLM shortcut '5': a chord must be a non-empty string.")
	Result := "unset"
	Lines := _HKM_Warnings(() => Result := LLM_Menu_ShortcutToAhk(Map()))
	AssertEqual("", Result, "an object is refused, not thrown on")
	AssertEqual(1, Lines.Length, "an object is refused with one warning")
}
Test("[hotkeys-chords] a chord the grammar refuses is reported with its reason",
	_HKM_TranslationParseRefusals)

_HKM_TranslationNativeRefusals() {
	for Raw in ["ctrl+vk41", "ctrl+~a", "alt+a up", "ctrl+lshift"]
		_HKM_AssertTranslation(Raw, "", "Rejected LLM shortcut '" . Raw
			. "': native AutoHotkey key syntax is not allowed.")
}
Test("[hotkeys-chords] a chord on native syntax is refused with one warning",
	_HKM_TranslationNativeRefusals)

_HKM_TranslationPointerRefusals() {
	for Key in ["LButton", "rbutton", "mbutton", "xbutton1", "XButton2",
			"wheelup", "wheeldown", "WheelLeft", "wheelright"] {
		for Raw in [Key, "ctrl+" . Key]
			_HKM_AssertTranslation(Raw, "", "Rejected LLM shortcut '" . Raw
				. "': the pointer key is reserved by the input dispatcher.")
	}
}
Test("[hotkeys-chords] every pointer key stays with the input dispatcher",
	_HKM_TranslationPointerRefusals)

_HKM_TranslationWithoutWindowsModifier() {
	_HKM_AssertTranslation("fn+a", "",
		"Rejected LLM shortcut 'fn+a': a modifier has no Windows equivalent.")
}
Test("[hotkeys-chords] a modifier Windows does not have is refused with its reason",
	_HKM_TranslationWithoutWindowsModifier)





; ===================================
; ===================================
; ======= 3/ Modifier Strings =======
; ===================================
; ===================================

_HKM_AssertModifiers(Raw, Expected, WarningCount) {
	Actual := "unset"
	Lines := _HKM_Warnings(() => Actual := LLM_Menu_IsValidModifierString(Raw))
	Label := Raw is String ? Raw : Type(Raw)
	AssertEqual(Expected, Actual, "validity of <" . Label . ">")
	AssertEqual(WarningCount, Lines.Length, "warnings for <" . Label . ">")
}

_HKM_ModifierStrings() {
	_HKM_AssertModifiers("", true, 0)
	_HKM_AssertModifiers("  ", true, 0)
	_HKM_AssertModifiers("alt", true, 0)
	_HKM_AssertModifiers(" ctrl + shift ", true, 0)
	_HKM_AssertModifiers("fn", false, 1)
	_HKM_AssertModifiers("ctrl+a", false, 1)
}
Test("[hotkeys-chords] a modifier string holds only modifiers Windows can hold",
	_HKM_ModifierStrings)

; An unfinished string is refused before translation, so it logs nothing.
_HKM_ModifierStringRefusedEarly() {
	for Raw in ["+", "ctrl+", "+ctrl", "ctrl++shift", "ctrl+ +shift", 5, 0, Map()]
		_HKM_AssertModifiers(Raw, false, 0)
}
Test("[hotkeys-chords] an unfinished or non-text modifier string is refused silently",
	_HKM_ModifierStringRefusedEarly)
