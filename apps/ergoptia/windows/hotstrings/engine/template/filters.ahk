; hotstrings/engine/template/filters.ahk

; ==============================================================================
; MODULE: Hotstring Template Filters
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/filters.lua: the
; text filters of `{value|filter|filter:argument}`: case, trimming, line and
; word selection, URL encoding, slugs, replacement, the portable regex, the
; `between` extraction and padding. Each filter takes the current text and
; returns the new one; a filter that cannot finish (a regex over its budget)
; reports a refusal reason instead.
;
; FEATURES & RATIONALE:
; 1. Character-based: length, reverse, truncate and pad count Unicode code
;    points, never UTF-16 units.
; 2. URL encoding works on the UTF-8 bytes, as Lua and JavaScript do.
; 3. Case mapping goes through StrUpper and StrLower (Windows' simple case
;    mappings); the corpus keeps its case vectors inside the characters every
;    runtime maps alike, as hotstrings/engine/text_case.ahk explains.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\util.ahk
#Include %A_LineFile%\..\regex.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The accent fold table of the slug filter, built once per registry.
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

_HsTplTitleCase(Source) {
	Out := ""
	AtStart := true
	for Character in HsTplChars(Source) {
		if InStr(HSTPL_WHITESPACE . "-", Character, true) {
			Out .= Character
			AtStart := true
		} else if AtStart {
			Out .= StrUpper(Character)
			AtStart := false
		} else {
			Out .= StrLower(Character)
		}
	}
	return Out
}

; The UTF-8 bytes of a text, without the terminator.
_HsTplUtf8(Source, &Size) {
	Size := StrPut(Source, "UTF-8") - 1
	Bytes := Buffer(Size + 1)
	StrPut(Source, Bytes, "UTF-8")
	return Bytes
}

_HsTplUrlEncode(Source) {
	Bytes := _HsTplUtf8(Source, &Size)
	Out := ""
	Loop Size {
		Byte := NumGet(Bytes, A_Index - 1, "UChar")
		if ((Byte >= 0x30 && Byte <= 0x39) || (Byte >= 0x41 && Byte <= 0x5A) || (Byte >= 0x61 && Byte <= 0x7A)
			|| Byte == 0x2D || Byte == 0x2E || Byte == 0x5F || Byte == 0x7E)
			Out .= Chr(Byte)
		else
			Out .= Format("%{:02X}", Byte)
	}
	return Out
}

_HsTplIsHexByte(Byte) {
	return (Byte >= 0x30 && Byte <= 0x39) || (Byte >= 0x41 && Byte <= 0x46) || (Byte >= 0x61 && Byte <= 0x66)
}

_HsTplUrlDecode(Source) {
	Bytes := _HsTplUtf8(Source, &Size)
	Decoded := Buffer(Size + 1)
	Length := 0
	Index := 0
	while (Index < Size) {
		Byte := NumGet(Bytes, Index, "UChar")
		if (Byte == 0x25 && Index + 2 < Size && _HsTplIsHexByte(NumGet(Bytes, Index + 1, "UChar"))
			&& _HsTplIsHexByte(NumGet(Bytes, Index + 2, "UChar"))) {
			Byte := Integer("0x" . Chr(NumGet(Bytes, Index + 1, "UChar")) . Chr(NumGet(Bytes, Index + 2, "UChar")))
			Index += 3
		} else {
			Index += 1
		}
		NumPut("UChar", Byte, Decoded, Length)
		Length += 1
	}
	return Length == 0 ? "" : StrGet(Decoded, Length, "UTF-8")
}

; Folds accents, lowers the case and joins the runs of letters and digits with
; Separator: "-" for slug, "_" for snake (the shared filters.lua joined()).
_HsTplSlug(Registry, Source, Separator := "-") {
	Fold := _HsTplFoldTable(Registry)
	Out := ""
	for Character in HsTplChars(StrLower(Source))
		Out .= Fold.Get(Character, Character)
	Out := RegExReplace(Out, "[^a-z0-9]+", Separator)
	Edge := (Separator == "-") ? "-" : Separator
	return RegExReplace(RegExReplace(Out, "^" . Edge . "+"), Edge . "+\z")
}

; Lowers the text, then capitalises its first letter and the first letter after
; each « . », « ! » or « ? » (the shared filters.lua sentence_case()). The case
; tests are case-sensitive (!==): AutoHotkey's != ignores case.
_HsTplSentence(Source) {
	Out := ""
	Start := true
	for Character in HsTplChars(StrLower(Source)) {
		Cased := StrUpper(Character) !== Character
		if (Start && Cased) {
			Character := StrUpper(Character)
			Start := false
		} else if (Character == "." || Character == "!" || Character == "?") {
			Start := true
		} else if (Cased || IsDigit(Character)) {
			Start := false
		}
		Out .= Character
	}
	return Out
}

_HsTplBetween(Source, First, Last) {
	Start := 1
	if (First != "") {
		Found := InStr(Source, First, true)
		if !Found
			return ""
		Start := Found + StrLen(First)
	}
	Rest := SubStr(Source, Start)
	if (Last != "") {
		At := InStr(Rest, Last, true)
		if At
			Rest := SubStr(Rest, 1, At - 1)
	}
	return Rest
}

_HsTplNthWord(Source, Wanted) {
	Count := 0
	Position := 1
	while (Position := RegExMatch(Source, "[^ \t\r\n\f\x0B]+", &Found, Position)) {
		Count += 1
		if (Count == Wanted)
			return Found[0]
		Position += Found.Len[0]
	}
	return ""
}





; =============================
; =============================
; ======= 2/ Public API =======
; =============================
; =============================

; Applies one filter to a text.
; @param {Object} Registry From HsTplRegistry.
; @param {Object} Filter A parsed filter node.
; @param {String} Value The current text.
; @param {String} Reason Set to a render refusal when the filter could not finish.
; @returns {String} The new text ("" with Reason set on a refusal).
HsTplFilterApply(Registry, Filter, Value, &Reason := "") {
	Reason := ""
	Name := Filter.name
	if (Name == "upper")
		return StrUpper(Value)
	if (Name == "lower")
		return StrLower(Value)
	if (Name == "title")
		return _HsTplTitleCase(Value)
	if (Name == "capitalize") {
		Characters := HsTplChars(Value)
		if (Characters.Length == 0)
			return Value
		return StrUpper(Characters[1]) . HsTplJoin(Characters, 2, Characters.Length)
	}
	if (Name == "trim")
		return HsTplTrim(Value)
	if (Name == "squash")
		return HsTplSquash(Value)
	if (Name == "first_line")
		return HsTplLines(Value)[1]
	if (Name == "line") {
		Lines := HsTplLines(Value)
		return Filter.n <= Lines.Length ? Lines[Filter.n] : ""
	}
	if (Name == "lines") {
		Lines := HsTplLines(Value)
		Kept := ""
		Loop Min(Filter.n, Lines.Length)
			Kept .= (A_Index > 1 ? "`n" : "") . Lines[A_Index]
		return Kept
	}
	if (Name == "word")
		return _HsTplNthWord(Value, Filter.n)
	if (Name == "urlencode")
		return _HsTplUrlEncode(Value)
	if (Name == "urldecode")
		return _HsTplUrlDecode(Value)
	if (Name == "slug")
		return _HsTplSlug(Registry, Value)
	if (Name == "snake")
		return _HsTplSlug(Registry, Value, "_")
	if (Name == "sentence")
		return _HsTplSentence(Value)
	if (Name == "reverse") {
		Characters := HsTplChars(Value)
		Out := ""
		Index := Characters.Length
		while (Index >= 1) {
			Out .= Characters[Index]
			Index -= 1
		}
		return Out
	}
	if (Name == "length")
		return String(HsTplLength(Value))
	if (Name == "replace")
		return HsTplReplaceAll(Value, Filter.first, Filter.second)
	if (Name == "regex") {
		Limits := Registry.Limits
		Result := HsTplRegexFind(Filter.program, Value, Limits["regex_max_steps"], Limits["regex_max_depth"], &Complex)
		if Complex
			Reason := "regex_too_complex"
		return Result
	}
	if (Name == "between")
		return _HsTplBetween(Value, Filter.first, Filter.second)
	if (Name == "truncate") {
		Characters := HsTplChars(Value)
		if (Characters.Length <= Filter.n)
			return Value
		return HsTplJoin(Characters, 1, Filter.n)
	}
	if (Name == "pad") {
		Missing := Filter.n - HsTplLength(Value)
		return Missing > 0 ? HsTplRepeat(Filter.text, Missing) . Value : Value
	}
	if (Name == "prefix")
		return Value != "" ? Filter.text . Value : Value
	if (Name == "suffix")
		return Value != "" ? Value . Filter.text : Value
	throw ValueError("template filter without implementation: " . Name)
}
