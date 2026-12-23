; hotstrings/engine/template/functions/numbers.ahk

; ==============================================================================
; MODULE: Hotstring Template Numbers
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/numbers.lua: reads
; one number written by a person and writes it with the separators of a
; language.
;
; FEATURES & RATIONALE:
; 1. Never a guess: `1,234` alone is refused as ambiguous_number until the
;    pipeline names the decimal mark.
; 2. Digits stay text, so no rounding of a Float changes an amount.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\util.ahk





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

; Splits a text into digit runs and the separators between them; false when it holds anything else.
_HsTplNumberTokens(Source, &Runs, &Separators) {
	Runs := [""]
	Separators := []
	for Character in HsTplChars(Source) {
		if HsTplIsDigit(Character) {
			Runs[Runs.Length] .= Character
			continue
		}
		if InStr(" " . Chr(0xA0) . Chr(0x202F) . Chr(0x2009) . "'’", Character, true)
			Separators.Push(" ")
		else if (Character == "." || Character == ",")
			Separators.Push(Character)
		else
			return false
		Runs.Push("")
	}
	return true
}

; Whether the first Last digit runs are groups: by three, or the Indian two-two-three.
_HsTplAreGroups(Runs, Last) {
	if (StrLen(Runs[1]) < 1 || StrLen(Runs[1]) > 3 || StrLen(Runs[Last]) != 3)
		return false
	Width := StrLen(Runs[2])
	if (Width != 3 && Width != 2)
		return false
	Index := 2
	while (Index < Last) {
		if (StrLen(Runs[Index]) != Width)
			return false
		Index += 1
	}
	return Last > 2 || Width == 3
}

; The decimal mark, "" when there is none; Reason is set when two readings hold.
_HsTplDecimalMark(Runs, Separators, Hint, &Reason) {
	Reason := ""
	if (Separators.Length == 0)
		return ""
	Last := Separators[Separators.Length]
	if (Hint != "")
		return Last == Hint ? Last : ""
	if (Last == " ")
		return ""
	if (Separators.Length > 1)
		return Separators[1] == Last ? "" : Last
	if (StrLen(Runs[2]) == 3 && RegExMatch(Runs[1], "^[1-9][0-9]{0,2}\z"))
		Reason := "ambiguous_number"
	return Last
}

; Checks and joins the digits before the decimal mark; false when their groups are irregular.
_HsTplWholePart(Runs, Separators, Last, &Digits) {
	Digits := Runs[1]
	if (Last == 1)
		return true
	Index := 2
	while (Index < Last) {
		if (Separators[Index] != Separators[1])
			return false
		Index += 1
	}
	if !_HsTplAreGroups(Runs, Last)
		return false
	Digits := HsTplJoin(Runs, 1, Last)
	return true
}

; Reads a number.
; @param {String} Source The text, which must hold the number and nothing else.
; @param {Map} Limits The registry limits.
; @param {String} Mark "dot" or "comma": the mark that writes the decimals; "" when not said.
; @param {String} Reason Set to a render refusal, "" when read.
; @returns {Object} negative, whole, decimals: digits as text, no leading zero.
HsTplNumberRead(Source, Limits, Mark, &Reason) {
	Digits := HsTplTrim(Source)
	Sign := SubStr(Digits, 1, 1)
	Negative := Sign == "-" || Sign == "−"
	if (Negative || Sign == "+")
		Digits := HsTplTrim(SubStr(Digits, 2))
	Reason := "bad_number"
	if !_HsTplNumberTokens(Digits, &Runs, &Separators)
		return ""
	Decimal := _HsTplDecimalMark(Runs, Separators, Mark == "dot" ? "." : Mark == "comma" ? "," : "", &Ambiguous)
	if (Ambiguous != "") {
		Reason := Ambiguous
		return ""
	}
	Last := Decimal == "" ? Runs.Length : Runs.Length - 1
	Decimals := Decimal == "" ? "" : Runs[Runs.Length]
	if (!_HsTplWholePart(Runs, Separators, Last, &Whole) || (Decimal != "" && Decimals == "")
		|| Whole . Decimals == "" || (Decimal != "" && Last > 1 && Separators[1] == Decimal))
		return ""
	Whole := LTrim(Whole, "0")
	if (Whole == "")
		Whole := "0"
	if (StrLen(Whole) > Limits["number_max_digits"] || StrLen(Decimals) > Limits["number_max_decimals"]) {
		Reason := "number_out_of_range"
		return ""
	}
	Reason := ""
	return { negative: Negative && RegExMatch(Whole . Decimals, "[1-9]") > 0, whole: Whole, decimals: Decimals }
}





; ==========================
; ==========================
; ======= 2/ Writing =======
; ==========================
; ==========================

; Adds one to a digit text: 199 -> 200.
_HsTplIncrement(Digits) {
	RegExMatch(Digits, "^(.*?)(9*)\z", &Found)
	Zeros := HsTplRepeat("0", StrLen(Found[2]))
	if (Found[1] == "")
		return "1" . Zeros
	return SubStr(Found[1], 1, -1) . String(Integer(SubStr(Found[1], -1)) + 1) . Zeros
}

; Rounds half away from zero to a number of decimals; pads with zeros.
; @param {Object} Number From HsTplNumberRead.
; @param {Integer} Count
; @returns {Object}
HsTplNumberRound(Number, Count) {
	Missing := Count - StrLen(Number.decimals)
	if (Missing >= 0)
		return { negative: Number.negative, whole: Number.whole, decimals: Number.decimals . HsTplRepeat("0", Missing) }
	Kept := Number.whole . SubStr(Number.decimals, 1, Count)
	if (Integer(SubStr(Number.decimals, Count + 1, 1)) >= 5)
		Kept := _HsTplIncrement(Kept)
	WholeSize := StrLen(Kept) - Count
	return { negative: Number.negative && RegExMatch(Kept, "[1-9]") > 0, whole: SubStr(Kept, 1, WholeSize),
		decimals: SubStr(Kept, WholeSize + 1) }
}

; Writes a number with the separators of a language.
; @param {Object} Number From HsTplNumberRead or HsTplNumberRound.
; @param {Map} Style The number record of a locale.
; @returns {String}
HsTplNumberWrite(Number, Style) {
	Whole := Number.whole
	if (StrLen(Whole) >= 3 + Style["min_leading"]) {
		Out := SubStr(Whole, -3)
		Rest := SubStr(Whole, 1, -3)
		Width := Style["secondary"]
		while (Rest != "") {
			Out := SubStr(Rest, -Min(Width, StrLen(Rest))) . Style["group"] . Out
			Rest := StrLen(Rest) > Width ? SubStr(Rest, 1, -Width) : ""
		}
		Whole := Out
	}
	return (Number.negative ? "-" : "") . Whole
		. (Number.decimals != "" ? Style["decimal"] . Number.decimals : "")
}

; The locale record of a language tag: the tag itself, else its language.
; @param {Object} Registry From HsTplRegistry.
; @param {String} Tag Such as fr or fr-CH.
; @returns {Map|String} "" when the registry has none.
HsTplLocaleFor(Registry, Tag) {
	Locales := Registry.Data["locales"]
	return Locales.Get(Tag, Locales.Get(StrSplit(Tag, "-")[1], ""))
}

_HsTplFormatNumber(Registry, Filter, Value, Context, &Reason) {
	Parsed := HsTplNumberRead(Value, Registry.Limits, Filter.mark != "" ? Filter.mark : Context.mark, &Reason)
	if (Reason != "")
		return ""
	if (Filter.decimals !== "")
		Parsed := HsTplNumberRound(Parsed, Filter.decimals)
	Locale := HsTplLocaleFor(Registry, Filter.language != "" ? Filter.language : Context.lang)
	return HsTplNumberWrite(Parsed, Locale["number"])
}

; The functions of this module: name -> Func(Registry, Filter, Value, Context, &Reason).
; @returns {Map}
HsTplNumberFilters() {
	return Map("number", _HsTplFormatNumber)
}
