; hotstrings/engine/template/util.ahk

; ==============================================================================
; MODULE: Hotstring Template Text Helpers
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/util.lua: the
; small text primitives of the template engine. Characters are Unicode code
; points (a surrogate pair is one character, as one UTF-8 sequence is in Lua),
; whitespace is the six ASCII characters, and the two escape layers of a tag
; argument are kept apart.
;
; FEATURES & RATIONALE:
; 1. Code points, not UTF-16 units: length, reverse, truncate, pad and every
;    refusal position count what the Lua and JavaScript ports count.
; 2. Delimiters are ASCII, so a scan by UTF-16 unit finds the same separators
;    as the Lua scan by byte; only the positions it reports are converted.
; 3. Case-sensitive everywhere: AutoHotkey's = and InStr ignore case by
;    default, the Lua and JavaScript ports never do.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0

; The ASCII whitespace of the Lua engine: space, tab, CR, LF, form feed, vertical tab.
global HSTPL_WHITESPACE := " `t`r`n`f`v"
; Characters a backslash protects inside a tag: the tag delimiters, the pipeline
; and argument separators, and the two condition operators.
global HSTPL_PROTECTED := "{}|,:=~"





; ==============================
; ==============================
; ======= 1/ Code points =======
; ==============================
; ==============================

; Splits a text into its code points.
; @param {String} Source
; @returns {Array} One string per code point (a surrogate pair stays whole).
HsTplChars(Source) {
	Characters := []
	Size := StrLen(Source)
	Characters.Capacity := Size
	Index := 1
	while (Index <= Size) {
		Width := _HsTplPairAt(Source, Index) ? 2 : 1
		Characters.Push(SubStr(Source, Index, Width))
		Index += Width
	}
	return Characters
}

; Whether a surrogate pair starts at a unit index.
_HsTplPairAt(Source, Index) {
	High := Ord(SubStr(Source, Index, 1))
	if (High < 0xD800 || High > 0xDBFF)
		return false
	; Ord of a lone surrogate is the unit; of a pair, the whole code point.
	Low := NumGet(StrPtr(Source), Index * 2, "UShort")
	return Index < StrLen(Source) && Low >= 0xDC00 && Low <= 0xDFFF
}

; Counts the code points of a text.
; @param {String} Source
; @returns {Integer}
HsTplLength(Source) {
	Size := StrLen(Source)
	Count := Size
	Address := StrPtr(Source)
	Previous := 0
	Loop Size {
		Unit := NumGet(Address, (A_Index - 1) * 2, "UShort")
		if (Unit >= 0xDC00 && Unit <= 0xDFFF && Previous >= 0xD800 && Previous <= 0xDBFF) {
			Count -= 1
			Previous := 0
		} else {
			Previous := Unit
		}
	}
	return Count
}

; The 1-based code point position of a 1-based UTF-16 unit index.
; @param {String} Source
; @param {Integer} UnitIndex
; @returns {Integer}
HsTplPosition(Source, UnitIndex) {
	return HsTplLength(SubStr(Source, 1, UnitIndex - 1)) + 1
}

; Joins a slice of a character array.
; @param {Array} Characters
; @param {Integer} First 1-based.
; @param {Integer} Last Inclusive; an empty slice when below First.
; @returns {String}
HsTplJoin(Characters, First, Last) {
	Out := ""
	Index := First
	while (Index <= Last) {
		Out .= Characters[Index]
		Index += 1
	}
	return Out
}

; Joins a list of texts with a separator.
; @param {Array} Pieces
; @param {String} Separator
; @returns {String}
HsTplJoinWith(Pieces, Separator) {
	Out := ""
	for Index, Piece in Pieces
		Out .= (Index > 1 ? Separator : "") . Piece
	return Out
}

; Whether a character is an ASCII digit.
; @param {String} Character
; @returns {Boolean}
HsTplIsDigit(Character) {
	return StrLen(Character) == 1 && InStr("0123456789", Character, true) > 0
}

; Repeats a text.
; @param {String} Source
; @param {Integer} Times
; @returns {String}
HsTplRepeat(Source, Times) {
	if (Times <= 0)
		return ""
	return StrReplace(Format("{:" . Times . "}", ""), " ", Source)
}





; =======================================
; =======================================
; ======= 2/ Whitespace and lines =======
; =======================================
; =======================================

; Removes the ASCII whitespace at both ends.
; @param {String} Source
; @returns {String}
HsTplTrim(Source) {
	return Trim(Source, HSTPL_WHITESPACE)
}

; Splits a text into lines at LF, CRLF or CR; the last line may be empty.
; @param {String} Source
; @returns {Array}
HsTplLines(Source) {
	Normal := StrReplace(StrReplace(Source, "`r`n", "`n"), "`r", "`n")
	; StrSplit gives no part at all for an empty text, which is one empty line.
	return Normal == "" ? [""] : StrSplit(Normal, "`n")
}

; Replaces every run of ASCII whitespace by one space.
; @param {String} Source
; @returns {String}
HsTplSquash(Source) {
	return RegExReplace(Source, "[ \t\r\n\f\x0B]+", " ")
}

; Plain, case-sensitive replacement of every occurrence of one text.
; @param {String} Source
; @param {String} From Non-empty.
; @param {String} To
; @returns {String}
HsTplReplaceAll(Source, From, To) {
	Out := ""
	Start := 1
	Loop {
		Found := InStr(Source, From, true, Start)
		if !Found
			return Out . SubStr(Source, Start)
		Out .= SubStr(Source, Start, Found - Start) . To
		Start := Found + StrLen(From)
	}
}





; ==============================
; ==============================
; ======= 3/ Tag escapes =======
; ==============================
; ==============================

; Splits a text at the separators a backslash does not protect.
; @param {String} Source
; @param {String} Separator One ASCII character.
; @returns {Array} The raw pieces, backslashes intact.
HsTplSplit(Source, Separator) {
	Pieces := []
	Size := StrLen(Source)
	Start := 1
	Index := 1
	while (Index <= Size) {
		Character := SubStr(Source, Index, 1)
		if (Character == "\") {
			Index += 2
		} else if (Character == Separator) {
			Pieces.Push(SubStr(Source, Start, Index - Start))
			Start := Index + 1
			Index += 1
		} else {
			Index += 1
		}
	}
	Pieces.Push(SubStr(Source, Start))
	return Pieces
}

; Finds the first separator no backslash protects.
; @param {String} Source
; @param {String} Characters A set of ASCII characters, any of which counts.
; @returns {Integer} The 1-based unit index, 0 when there is none.
HsTplFindUnescaped(Source, Characters) {
	Size := StrLen(Source)
	Index := 1
	while (Index <= Size) {
		Character := SubStr(Source, Index, 1)
		if (Character == "\")
			Index += 2
		else if InStr(Characters, Character, true)
			return Index
		else
			Index += 1
	}
	return 0
}

; Removes the backslash in front of a tag delimiter or separator; every other
; backslash pair stays for the consumer (a regex keeps \d, a text decodes \n).
; @param {String} Source
; @returns {String}
HsTplUnescapeTag(Source) {
	Out := ""
	Size := StrLen(Source)
	Index := 1
	while (Index <= Size) {
		Character := SubStr(Source, Index, 1)
		Following := SubStr(Source, Index + 1, 1)
		if (Character == "\" && Following != "" && InStr(HSTPL_PROTECTED, Following, true)) {
			Out .= Following
			Index += 2
		} else if (Character == "\" && Following == "\") {
			Out .= "\\"
			Index += 2
		} else {
			Out .= Character
			Index += 1
		}
	}
	return Out
}

; Decodes the text escapes \\, \n and \t; any other backslash stays.
; @param {String} Source
; @returns {String}
HsTplUnescapeText(Source) {
	Out := ""
	Size := StrLen(Source)
	Index := 1
	while (Index <= Size) {
		Character := SubStr(Source, Index, 1)
		Following := SubStr(Source, Index + 1, 1)
		if (Character == "\" && Following == "\") {
			Out .= "\"
			Index += 2
		} else if (Character == "\" && Following == "n") {
			Out .= "`n"
			Index += 2
		} else if (Character == "\" && Following == "t") {
			Out .= "`t"
			Index += 2
		} else {
			Out .= Character
			Index += 1
		}
	}
	return Out
}

; The literal text of one raw argument piece (both escape layers).
; @param {String} Source
; @returns {String}
HsTplLiteral(Source) {
	return HsTplUnescapeText(HsTplUnescapeTag(Source))
}
