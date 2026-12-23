; hotstrings/engine/template/functions/line_tools.ahk

; ==============================================================================
; MODULE: Hotstring Template Line Functions
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/line_tools.lua:
; joining, sorting, removing duplicates, numbering, bullets, quoting and
; counting lines.
;
; FEATURES & RATIONALE:
; 1. Same rules as the Lua module, whose header explains them.
; 2. Code point order: an UTF-16 comparison puts an emoji before U+FF21, so the
;    units above the surrogates are moved below them in the sort key.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\util.ahk
#Include %A_LineFile%\..\casing.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The lines of a text and its final line break, if any.
_HsTplBodyLines(Source, &Ending) {
	Lines := HsTplLines(Source)
	Ending := ""
	if (Lines.Length > 1 && Lines[Lines.Length] == "") {
		Lines.Pop()
		Ending := "`n"
	}
	return Lines
}

_HsTplIsBlank(Line) {
	return HsTplTrim(Line) == ""
}

; A text whose UTF-16 order is its code point order.
_HsTplOrderKey(Source) {
	Out := ""
	Address := StrPtr(Source)
	Loop StrLen(Source) {
		Unit := NumGet(Address, (A_Index - 1) * 2, "UShort")
		; Surrogates (D800-DFFF) go last, the units after them take their place.
		if (Unit >= 0xE000)
			Unit -= 0x800
		else if (Unit >= 0xD800)
			Unit += 0x2000
		Out .= Chr(Unit)
	}
	return Out
}

_HsTplCompareLines(Keys, Direction, Left, Right, *) {
	Order := StrCompare(Keys[Left][1], Keys[Right][1], true)
	if (Order == 0)
		Order := StrCompare(Keys[Left][2], Keys[Right][2], true)
	return Direction * Order
}

; Rewrites each line that holds text through Transform(Line, Count).
_HsTplMapFilled(Source, Transform) {
	Lines := _HsTplBodyLines(Source, &Ending)
	Count := 0
	for Index, Line in Lines {
		if !_HsTplIsBlank(Line) {
			Count += 1
			Lines[Index] := Transform.Call(Line, Count)
		}
	}
	return HsTplJoinWith(Lines, "`n") . Ending
}





; ============================
; ============================
; ======= 2/ Functions =======
; ============================
; ============================

_HsTplJoinLines(Source, Separator) {
	Kept := []
	for Line in HsTplLines(Source) {
		if !_HsTplIsBlank(Line)
			Kept.Push(Line)
	}
	return HsTplJoinWith(Kept, Separator)
}

_HsTplSortLines(Registry, Source, Descending) {
	Lines := _HsTplBodyLines(Source, &Ending)
	Keys := Map()
	for Line in Lines {
		if !Keys.Has(Line)
			Keys[Line] := [_HsTplOrderKey(StrLower(HsTplUnaccent(Registry, Line))), _HsTplOrderKey(Line)]
	}
	; Z keeps a blank last line as an item of its own.
	return Sort(HsTplJoinWith(Lines, "`n"), "D`n Z", _HsTplCompareLines.Bind(Keys, Descending ? -1 : 1)) . Ending
}

_HsTplUniqueLines(Source) {
	Kept := []
	Seen := Map()
	for Line in _HsTplBodyLines(Source, &Ending) {
		if !Seen.Has(Line) {
			Seen[Line] := true
			Kept.Push(Line)
		}
	}
	return HsTplJoinWith(Kept, "`n") . Ending
}

_HsTplQuoteLines(Source) {
	Lines := _HsTplBodyLines(Source, &Ending)
	for Index, Line in Lines
		Lines[Index] := _HsTplIsBlank(Line) ? ">" : "> " . Line
	return HsTplJoinWith(Lines, "`n") . Ending
}

_HsTplCountWords(Source) {
	RegExReplace(Source, "[^ \t\r\n\f\x0B]+", "", &Count)
	return String(Count)
}

; The functions of this module: name -> Func(Registry, Filter, Value, *).
; @returns {Map}
HsTplLineFilters() {
	return Map(
		"join_lines", (Registry, Filter, Value, *) => _HsTplJoinLines(Value, Filter.text),
		"sort_lines", (Registry, Filter, Value, *) => _HsTplSortLines(Registry, Value, Filter.text == "desc"),
		"unique_lines", (Registry, Filter, Value, *) => _HsTplUniqueLines(Value),
		"number_lines", (Registry, Filter, Value, *) =>
			_HsTplMapFilled(Value, (Line, Count) => String(Filter.n + Count - 1) . ". " . Line),
		"bullet_lines", (Registry, Filter, Value, *) =>
			_HsTplMapFilled(Value, (Line, Count) => Filter.text . " " . Line),
		"quote_lines", (Registry, Filter, Value, *) => _HsTplQuoteLines(Value),
		"count_lines", (Registry, Filter, Value, *) =>
			String(Value == "" ? 0 : _HsTplBodyLines(Value, &Ending).Length),
		"count_words", (Registry, Filter, Value, *) => _HsTplCountWords(Value))
}
