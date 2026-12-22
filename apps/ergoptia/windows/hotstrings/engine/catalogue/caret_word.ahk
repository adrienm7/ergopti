; hotstrings/engine/catalogue/caret_word.ahk

; ==============================================================================
; MODULE: Word at the Caret (Windows)
; DESCRIPTION:
; The word the caret is inside, or touches at its start or its end, from the
; text on both sides of it: the rule of the macOS and Linux drivers
; (_shared/hotstrings/engine/catalogue/caret_word.lua). One corpus holds the
; three (_shared/tests/corpus/hotstrings/caret_word_vectors.json).
; ==============================================================================

; Finds the word at the caret.
; @param {Map} Around "before", "after": the text on each side of the caret;
;   "cut_before", "cut_after": whether more text exists beyond it.
; @returns {String} "" when there is none.
CaretWord_Find(Around) {
	Characters := []
	loop parse Around["before"]
		_CaretWord_Add(Characters, A_LoopField)
	Caret := Characters.Length
	Following := []
	loop parse Around["after"]
		_CaretWord_Add(Following, A_LoopField)
	Characters.Push(Following*)
	First := Caret + 1, Last := Caret
	while First > 1 && _CaretWord_Belongs(Characters, First - 1)
		First -= 1
	while Last < Characters.Length && _CaretWord_Belongs(Characters, Last + 1)
		Last += 1
	if (Last < First || First == 1 && Around["cut_before"] || Last == Characters.Length && Around["cut_after"])
		return ""
	Word := ""
	loop Last - First + 1
		Word .= Characters[First + A_Index - 1]
	return Word
}

; Adds one UTF-16 unit, joining the second half of a pair to the first.
_CaretWord_Add(Characters, Unit) {
	Code := Ord(Unit)
	if (Code >= 0xDC00 && Code <= 0xDFFF && Characters.Length && StrLen(Characters[Characters.Length]) == 1)
		Characters[Characters.Length] .= Unit
	else
		Characters.Push(Unit)
}

; Whether a character is part of a word on its own: the hotstrings' rule, minus the
; Unicode punctuation and spaces it lets through and the character accessibility
; puts in place of an image (U+FFFC).
_CaretWord_IsWord(Characters, At) {
	if (At < 1 || At > Characters.Length)
		return false
	Character := Characters[At]
	if (Character == "_")
		return true
	return HSE_IsWordChar(Character) && !RegExMatch(Character, "[\p{P}\p{Z}\x{FFFC}]")
}

; An apostrophe, a hyphen or the Catalan middle dot belongs to the word it is inside.
_CaretWord_Belongs(Characters, At) {
	return _CaretWord_IsWord(Characters, At)
		|| RegExMatch(Characters[At], "^['\-\x{2019}\x{2010}\x{2011}\x{B7}]$")
			&& _CaretWord_IsWord(Characters, At - 1) && _CaretWord_IsWord(Characters, At + 1)
}
