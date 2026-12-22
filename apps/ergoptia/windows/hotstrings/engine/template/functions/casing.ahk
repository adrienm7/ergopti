; hotstrings/engine/template/functions/casing.ahk

; ==============================================================================
; MODULE: Hotstring Template Letter Case
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/casing.lua: sentence
; case, swapped case, the programming cases and the removal of accents.
;
; FEATURES & RATIONALE:
; 1. Same word rule as the Lua module, whose header explains it.
; 2. Case mapping is StrUpper and StrLower, as in filters.ahk: the corpus keeps
;    its case vectors inside the characters every runtime maps alike.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\util.ahk





; =============================
; =============================
; ======= 1/ Characters =======
; =============================
; =============================

; Whether a character is a combining accent.
_HsTplIsCombining(Character) {
	Code := Ord(Character)
	return Code >= 0x0300 && Code <= 0x036F
}

_HsTplIsUpper(Character) {
	return StrLower(Character) !== Character
}

; Whether a character has an uppercase or a lowercase form.
; @param {String} Character One code point.
; @returns {Boolean}
HsTplIsLetter(Character) {
	return _HsTplIsUpper(Character) || StrUpper(Character) !== Character
}

; Whether a character separates words.
_HsTplIsSeparator(Registry, Character) {
	Code := Ord(Character)
	for Range in Registry.Data["word_separators"] {
		if (Code >= Range[1] && Code <= Range[2])
			return true
	}
	return false
}

; The accent fold table (é -> e, œ -> oe), built once per registry.
_HsTplFoldTable(Registry) {
	if IsObject(Registry.Fold)
		return Registry.Fold
	Fold := Map()
	for Target, Group in Registry.Data["slug_fold"] {
		for Character in HsTplChars(Group)
			Fold[Character] := Target
	}
	Registry.Fold := Fold
	return Fold
}

; The plain form of one character; Following decides Œuvre -> Oeuvre.
_HsTplPlainLetter(Fold, Character, Following) {
	if Fold.Has(Character)
		return Fold[Character]
	Small := StrLower(Character)
	if (Small == Character || !Fold.Has(Small))
		return Character
	Target := Fold[Small]
	if (Following != "" && StrUpper(Following) !== Following)
		return StrUpper(SubStr(Target, 1, 1)) . SubStr(Target, 2)
	return StrUpper(Target)
}

; Removes the accents of a text: Œuvre à Łódź becomes Oeuvre a Lodz.
; @param {Object} Registry From HsTplRegistry.
; @param {String} Source
; @returns {String}
HsTplUnaccent(Registry, Source) {
	Fold := _HsTplFoldTable(Registry)
	Characters := HsTplChars(Source)
	Out := ""
	for Index, Character in Characters {
		if !_HsTplIsCombining(Character)
			Out .= _HsTplPlainLetter(Fold, Character, Index < Characters.Length ? Characters[Index + 1] : "")
	}
	return Out
}





; ==================================
; ==================================
; ======= 2/ Words of a name =======
; ==================================
; ==================================

; The class of a character for the word rule.
_HsTplClassOf(Registry, Character) {
	if _HsTplIsSeparator(Registry, Character)
		return "separator"
	return _HsTplIsUpper(Character) ? "upper" : "other"
}

; Whether a new word starts at a capital.
_HsTplStartsWord(Classes, Index) {
	if (Classes[Index] != "upper")
		return false
	if (Index == 1 || Classes[Index - 1] != "upper")
		return true
	return Index < Classes.Length && Classes[Index + 1] == "other"
}

; Splits a text into the words of the programming cases, accents folded.
_HsTplWords(Registry, Source) {
	Characters := HsTplChars(HsTplUnaccent(Registry, Source))
	Classes := []
	for Character in Characters
		Classes.Push(_HsTplClassOf(Registry, Character))
	Words := []
	Current := ""
	for Index, Character in Characters {
		Separates := Classes[Index] == "separator"
		if (Separates || _HsTplStartsWord(Classes, Index)) {
			if (Current != "")
				Words.Push(Current)
			Current := ""
		}
		if !Separates
			Current .= Character
	}
	if (Current != "")
		Words.Push(Current)
	return Words
}

; One word with a capital first letter and small others.
_HsTplCapitalWord(Word, Index := 0) {
	Characters := HsTplChars(StrLower(Word))
	return StrUpper(Characters[1]) . HsTplJoin(Characters, 2, Characters.Length)
}

_HsTplCamelWord(Word, Index) {
	return Index == 1 ? StrLower(Word) : _HsTplCapitalWord(Word)
}

; Joins the words of a text, each through Transform(Word, Index).
_HsTplJoinWords(Registry, Source, Separator, Transform) {
	Out := ""
	for Index, Word in _HsTplWords(Registry, Source)
		Out .= (Index > 1 ? Separator : "") . Transform.Call(Word, Index)
	return Out
}





; ============================
; ============================
; ======= 3/ Functions =======
; ============================
; ============================

; Capitalises the start of each sentence; every other letter becomes small.
_HsTplSentence(Source) {
	Out := ""
	AtStart := true
	Pending := false
	for Character in HsTplChars(StrLower(Source)) {
		if (Character == "`n" || Character == "`r" || (Pending && InStr(HSTPL_WHITESPACE, Character, true))) {
			AtStart := true
		} else if InStr(".!?…", Character, true) {
			Pending := true
		} else if (HsTplIsLetter(Character) || HsTplIsDigit(Character)) {
			if AtStart
				Character := StrUpper(Character)
			AtStart := false
			Pending := false
		}
		Out .= Character
	}
	return Out
}

_HsTplSwapCase(Source) {
	Out := ""
	for Character in HsTplChars(Source)
		Out .= _HsTplIsUpper(Character) ? StrLower(Character) : StrUpper(Character)
	return Out
}

; The functions of this module: name -> Func(Registry, Filter, Value, *).
; @returns {Map}
HsTplCasingFilters() {
	static Lower := (Word, Index) => StrLower(Word), Upper := (Word, Index) => StrUpper(Word)
	return Map(
		"sentence", (Registry, Filter, Value, *) => _HsTplSentence(Value),
		"swap_case", (Registry, Filter, Value, *) => _HsTplSwapCase(Value),
		"unaccent", (Registry, Filter, Value, *) => HsTplUnaccent(Registry, Value),
		"snake", (Registry, Filter, Value, *) => _HsTplJoinWords(Registry, Value, "_", Lower),
		"kebab", (Registry, Filter, Value, *) => _HsTplJoinWords(Registry, Value, "-", Lower),
		"constant", (Registry, Filter, Value, *) => _HsTplJoinWords(Registry, Value, "_", Upper),
		"pascal", (Registry, Filter, Value, *) => _HsTplJoinWords(Registry, Value, "", _HsTplCapitalWord),
		"camel", (Registry, Filter, Value, *) => _HsTplJoinWords(Registry, Value, "", _HsTplCamelWord))
}
