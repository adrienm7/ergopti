; hotstrings/engine/template/keystrokes.ahk

; ==============================================================================
; MODULE: Hotstring Template Keystrokes (Windows)
; DESCRIPTION:
; Turns what the template executor types into the Send string of one SendInput
; transaction: a rendered chord ({ key = "ctrl+shift+left" }, `mod` already
; resolved to ctrl for Windows) into "^+{Left}", literal text into the escaped
; characters SendInput types as written, and a caret move into Left presses.
;
; FEATURES & RATIONALE:
; 1. One vocabulary: the named keys come from the send-input vocabulary
;    (_shared/shortcuts/data/actions/send_keys.json, its `ahk` column), the
;    same table the send_key action and the hotstring output tokens read.
; 2. A letter or punctuation key is sent as its character, so AutoHotkey
;    presses the key that types it on the live layout (Ctrl+A on AZERTY is the
;    key that types « a »). F21 to F24 are AutoHotkey key names too.
; 3. Fail fast: an unknown modifier or key throws; the loader admitted only the
;    registry's keys, so a throw is a broken invariant, not user input.
; ==============================================================================

#Requires AutoHotkey v2.0

; The Send prefix of each modifier a rendered Windows chord can hold.
_HsTplChordModifier(Name) {
	static Prefixes := Map("ctrl", "^", "alt", "!", "shift", "+", "super", "#", "cmd", "#")
	if !Prefixes.Has(Name)
		throw ValueError("template chord has an unknown modifier: " . Name)
	return Prefixes[Name]
}

; The AutoHotkey name of a registry key id.
; @param {String} Id A key of the template registry (a, 5, f21, page_up, minus).
; @returns {String} The text between the braces of a Send key.
HsTplKeyName(Id) {
	static Punctuation := Map("minus", "-", "equal", "=", "comma", ",", "period", ".", "slash", "/",
		"backslash", "\", "semicolon", ";", "quote", "'", "bracket_left", "[", "bracket_right", "]",
		"backquote", Chr(96))
	if RegExMatch(Id, "^[a-z0-9]$")
		return Id
	if Punctuation.Has(Id)
		return Punctuation[Id]
	if RegExMatch(Id, "^f([0-9]{1,2})$", &Function)
		return "F" . Function[1]
	Entry := _SendKeysFindEntry(SendKeysVocabulary()["keys"], Id)
	if !(Entry is Map)
		throw ValueError("template chord has an unknown key: " . Id)
	return Entry["ahk"]
}

; The Send string of a rendered chord.
; @param {String} Chord "ctrl+alt+shift+super" modifiers in that order, then the key.
; @returns {String}
HsTplChordKeys(Chord) {
	Parts := StrSplit(Chord, "+")
	if (Parts.Length == 0 || Parts[Parts.Length] == "")
		throw ValueError("a template chord names a key")
	Key := Parts.Pop()
	Prefix := ""
	for Part in Parts {
		Symbol := _HsTplChordModifier(Part)
		if !InStr(Prefix, Symbol)
			Prefix .= Symbol
	}
	return Prefix . "{" . HsTplKeyName(Key) . "}"
}

; Literal text as SendInput types it: Send metacharacters escaped, a line break
; as one Enter whatever its form.
; @param {String} Text
; @returns {String}
HsTplLiteralKeys(Text) {
	return SendEscapeLiteral(StrReplace(StrReplace(Text, "`r`n", "`n"), "`r", "`n"))
}

; The Left presses that put the caret before Text: one per user-perceived
; character, the count the hotstring caret steps use.
; @param {String} Text
; @returns {String} "" when Text is empty.
HsTplCaretKeys(Text) {
	Steps := _TextCaretSteps(Text)
	return Steps > 0 ? "{Left " . Steps . "}" : ""
}
