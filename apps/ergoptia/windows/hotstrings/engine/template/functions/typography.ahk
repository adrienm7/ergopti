; hotstrings/engine/template/functions/typography.ahk

; ==============================================================================
; MODULE: Hotstring Template Typography
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/typography.lua:
; quotation marks and French typography.
;
; FEATURES & RATIONALE:
; 1. Same rules as the Lua module, whose header explains them.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\util.ahk
#Include %A_LineFile%\..\casing.ahk

; The spaces French typography replaces: plain, no-break, narrow no-break, thin.
global HSTPL_TYPOGRAPHY_SPACES := " " . Chr(0xA0) . Chr(0x202F) . Chr(0x2009)





; ====================================
; ====================================
; ======= 1/ French typography =======
; ====================================
; ====================================

_HsTplIsSpace(Character) {
	return Character != "" && InStr(HSTPL_TYPOGRAPHY_SPACES, Character, true) > 0
}

_HsTplIsBreak(Character) {
	return Character == "`n" || Character == "`r"
}

_HsTplIsDoubled(Character) {
	return Character == "!" || Character == "?"
}

; The item of a list at an index, "" outside it.
_HsTplItemAt(List, Index) {
	return Index >= 1 && Index <= List.Length ? List[Index] : ""
}

; Pairs the straight double quotes of each line; an odd count is left alone.
_HsTplPairQuotes(Characters) {
	Start := 1
	while (Start <= Characters.Length) {
		Stop := Start
		Places := []
		while (Stop <= Characters.Length && !_HsTplIsBreak(Characters[Stop])) {
			if (Characters[Stop] == '"')
				Places.Push(Stop)
			Stop += 1
		}
		if (Mod(Places.Length, 2) == 0) {
			for Order, Place in Places
				Characters[Place] := Mod(Order, 2) == 1 ? "«" : "»"
		}
		Start := Stop + 1
	}
}

; Curls the apostrophe between two letters (or before a guillemet).
_HsTplCurlApostrophes(Characters) {
	Index := 2
	while (Index < Characters.Length) {
		Following := Characters[Index + 1]
		if (Characters[Index] == "'" && HsTplIsLetter(Characters[Index - 1])
			&& (HsTplIsLetter(Following) || Following == "«"))
			Characters[Index] := "’"
		Index += 1
	}
}

; Whether a high mark at an index ends a word, so it takes a space before it.
_HsTplIsPunctuation(Characters, Index) {
	Following := _HsTplItemAt(Characters, Index + 1)
	if (Following == "" || _HsTplIsSpace(Following) || _HsTplIsBreak(Following) || Following == "`t")
		return true
	return _HsTplIsDoubled(Characters[Index]) && (_HsTplIsDoubled(Following) || InStr('»)]”"’…' . "'", Following, true) > 0)
}

; Puts the space a high mark needs before it.
_HsTplSpaceMark(Out, Mark, Spaces) {
	Kept := Out.Length
	while _HsTplIsSpace(_HsTplItemAt(Out, Kept))
		Kept -= 1
	Before := _HsTplItemAt(Out, Kept)
	if (Before == "" || _HsTplIsBreak(Before) || Before == "`t")
		return
	Out.Length := Kept
	if (!InStr("([¿¡", Before, true) && !_HsTplIsDoubled(Before))
		Out.Push(Spaces[Mark == ":" ? "colon" : "high"])
}

_HsTplFrenchTypography(Registry, Source) {
	Spaces := Registry.Data["french_spaces"]
	Characters := HsTplChars(StrReplace(Source, "...", "…"))
	_HsTplPairQuotes(Characters)
	_HsTplCurlApostrophes(Characters)
	Out := []
	Index := 1
	while (Index <= Characters.Length) {
		Character := Characters[Index]
		if (InStr(";!?:", Character, true) && _HsTplIsPunctuation(Characters, Index)) {
			_HsTplSpaceMark(Out, Character, Spaces)
		} else if (Character == "»") {
			while _HsTplIsSpace(_HsTplItemAt(Out, Out.Length))
				Out.Pop()
			Out.Push(Spaces["quotes"])
		} else if (InStr("%€$£¥‰°", Character, true) && _HsTplIsSpace(_HsTplItemAt(Out, Out.Length))
			&& HsTplIsDigit(_HsTplItemAt(Out, Out.Length - 1))) {
			Out[Out.Length] := Spaces["units"]
		}
		Out.Push(Character)
		if (Character == "«") {
			while _HsTplIsSpace(_HsTplItemAt(Characters, Index + 1))
				Index += 1
			Out.Push(Spaces["quotes"])
		}
		Index += 1
	}
	return HsTplJoin(Out, 1, Out.Length)
}

_HsTplQuote(Registry, Style, Value) {
	Marks := Registry.Data["quote_styles"][Style]
	return Marks[1] . Value . Marks[2]
}





; ============================
; ============================
; ======= 2/ Functions =======
; ============================
; ============================

; The functions of this module: name -> Func(Registry, Filter, Value, *).
; @returns {Map}
HsTplTypographyFilters() {
	return Map(
		"quote", (Registry, Filter, Value, *) => _HsTplQuote(Registry, Filter.text, Value),
		"french_typography", (Registry, Filter, Value, *) => _HsTplFrenchTypography(Registry, Value))
}
