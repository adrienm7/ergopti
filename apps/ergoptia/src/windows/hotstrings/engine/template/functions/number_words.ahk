; hotstrings/engine/template/functions/number_words.ahk

; ==============================================================================
; MODULE: Hotstring Template Numbers in Words
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/number_words.lua: a
; number or an amount in euros in words, in French (France, Belgium,
; Switzerland) and English.
;
; FEATURES & RATIONALE:
; 1. The words are data of the registry; this file holds only the two grammars,
;    whose rules the Lua module's header explains.
; 2. A language without a grammar is refused (unsupported_language).
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\util.ahk
#Include %A_LineFile%\..\numbers.ahk





; ============================
; ============================
; ======= 1/ Languages =======
; ============================
; ============================

; The word table of a language tag, its regional differences applied; "" when there is none.
; @param {Object} Registry From HsTplRegistry.
; @param {String} Tag Such as fr, fr-BE or en-GB.
; @returns {Map|String}
HsTplWordsFor(Registry, Tag) {
	Data := Registry.Data
	Variant := Data["number_words_variants"].Get(Tag, Map())
	Language := Variant.Get("language", StrSplit(Tag, "-")[1])
	if !Data["number_words"].Has(Language)
		return ""
	Words := Data["number_words"][Language].Clone()
	Words["tens"] := Words["tens"].Clone()
	for Digit, Word in Variant.Get("tens", Map())
		Words["tens"][Integer(Digit) + 1] := Word
	Words["hundred_and"] := Variant.Get("hundred_and", false)
	return Words
}





; =========================
; =========================
; ======= 2/ French =======
; =========================
; =========================

; French below one hundred. Ends is true when a noun or nothing follows.
_HsTplFrenchTens(Words, Number, Ends) {
	if (Number < Words["units"].Length)
		return Words["units"][Number + 1]
	Ten := Number // 10
	Unit := Mod(Number, 10)
	Name := Words["tens"][Ten + 1]
	if (Name == "" && Ten >= 8) {
		; Four twenties: quatre-vingts, quatre-vingt-un, quatre-vingt-dix.
		Stem := Words["units"][5] . "-" . Words["tens"][3]
		return Number == 80 ? Stem . (Ends ? "s" : "") : Stem . "-" . _HsTplFrenchTens(Words, Number - 80, Ends)
	}
	Rest := Unit
	if (Name == "") {
		Name := Words["tens"][Ten]
		Rest := Unit + 10
	}
	if (Rest == 0)
		return Name
	Joint := Unit == 1 && Ten > 1 ? " " . Words["and"] . " " : "-"
	return Name . Joint . _HsTplFrenchTens(Words, Rest, Ends)
}

_HsTplFrenchHundreds(Words, Number, Ends) {
	Hundreds := Number // 100
	Rest := Mod(Number, 100)
	if (Hundreds == 0)
		return _HsTplFrenchTens(Words, Rest, Ends)
	Out := (Hundreds == 1 ? "" : Words["units"][Hundreds + 1] . " ") . Words["hundred"]
	if (Rest == 0)
		return Out . (Hundreds > 1 && Ends ? "s" : "")
	return Out . " " . _HsTplFrenchTens(Words, Rest, Ends)
}

; One group of three digits with its scale (0 is the units).
_HsTplFrenchGroup(Words, Number, Scale) {
	if (Scale == 0)
		return _HsTplFrenchHundreds(Words, Number, true)
	Name := Words["scales"][Scale]
	if (Scale == 1)
		return Number == 1 ? Name : _HsTplFrenchHundreds(Words, Number, false) . " " . Name
	return _HsTplFrenchHundreds(Words, Number, true) . " " . Name . (Number > 1 ? "s" : "")
}





; ==========================
; ==========================
; ======= 3/ English =======
; ==========================
; ==========================

_HsTplEnglishTens(Words, Number) {
	if (Number < Words["units"].Length)
		return Words["units"][Number + 1]
	Unit := Mod(Number, 10)
	return Words["tens"][Number // 10 + 1] . (Unit == 0 ? "" : "-" . Words["units"][Unit + 1])
}

_HsTplEnglishHundreds(Words, Number) {
	Hundreds := Number // 100
	Rest := Mod(Number, 100)
	if (Hundreds == 0)
		return _HsTplEnglishTens(Words, Rest)
	Out := Words["units"][Hundreds + 1] . " " . Words["hundred"]
	if (Rest == 0)
		return Out
	return Out . (Words["hundred_and"] ? " " . Words["and"] : "") . " " . _HsTplEnglishTens(Words, Rest)
}

_HsTplEnglishGroup(Words, Number, Scale, Follows) {
	Out := _HsTplEnglishHundreds(Words, Number)
	if (Scale > 0)
		return Out . " " . Words["scales"][Scale]
	; British `one thousand and five`.
	return (Follows && Words["hundred_and"] && Number < 100 ? Words["and"] . " " : "") . Out
}





; ======================================
; ======================================
; ======= 4/ Numbers and amounts =======
; ======================================
; ======================================

; A whole number (digits as text) in words; ScaleEnds says it ends with a noun such as million.
_HsTplWholeWords(Words, Digits, &ScaleEnds := false) {
	ScaleEnds := false
	if (Digits == "0")
		return Words["units"][1]
	Out := ""
	Scale := (StrLen(Digits) - 1) // 3
	while (Scale >= 0) {
		Last := StrLen(Digits) - 3 * Scale
		First := Max(1, Last - 2)
		Triple := Integer(SubStr(Digits, First, Last - First + 1))
		if (Triple > 0) {
			Piece := Words["rules"] == "fr" ? _HsTplFrenchGroup(Words, Triple, Scale)
				: _HsTplEnglishGroup(Words, Triple, Scale, Out != "")
			Out .= (Out != "" ? " " : "") . Piece
			ScaleEnds := Scale > 1
		}
		Scale -= 1
	}
	return Out
}

; The decimals in words, after the word for the mark.
_HsTplDecimalWords(Words, Decimals) {
	; Up to three decimals are read as one number in French (virgule quatorze).
	Spoken := Words["rules"] == "fr" && StrLen(Decimals) <= 3
	RegExMatch(Decimals, Spoken ? "^(0*)([0-9]*)\z" : "^([0-9]*)()\z", &Found)
	Out := []
	for Digit in StrSplit(Found[1])
		Out.Push(Words["units"][Integer(Digit) + 1])
	if (Found[2] != "")
		Out.Push(_HsTplWholeWords(Words, Found[2]))
	return HsTplJoinWith(Out, " ")
}

; The singular or plural of a currency word: French counts zero as singular.
_HsTplNoun(Words, Forms, Digits) {
	return Digits == "1" || (Words["rules"] == "fr" && Digits == "0") ? Forms[1] : Forms[2]
}

_HsTplNumberInWords(Words, Number) {
	return (Number.negative ? Words["minus"] . " " : "") . _HsTplWholeWords(Words, Number.whole)
		. (Number.decimals != "" ? " " . Words["point"] . " " . _HsTplDecimalWords(Words, Number.decimals) : "")
}

_HsTplAmountInWords(Words, Number) {
	Cents := LTrim(Number.decimals, "0")
	Parts := []
	if (Number.whole != "0" || Cents == "") {
		Out := _HsTplWholeWords(Words, Number.whole, &ScaleEnds)
		Parts.Push(Out . " " . (ScaleEnds ? Words["currency"]["unit_after_scale"]
			: _HsTplNoun(Words, Words["currency"]["unit"], Number.whole)))
	}
	if (Cents != "")
		Parts.Push(_HsTplWholeWords(Words, Cents) . " " . _HsTplNoun(Words, Words["currency"]["cent"], Cents))
	return (Number.negative ? Words["minus"] . " " : "") . HsTplJoinWith(Parts, " " . Words["and"] . " ")
}

; The amount without its euro sign or EUR; another currency stays and is refused.
_HsTplWithoutEuro(Source) {
	Out := HsTplTrim(Source)
	for Name in ["€", "EUR"] {
		if (SubStr(Out, 1, StrLen(Name)) == Name)
			return SubStr(Out, StrLen(Name) + 1)
		if (SubStr(Out, -StrLen(Name)) == Name)
			return SubStr(Out, 1, -StrLen(Name))
	}
	return Out
}

_HsTplWriteWords(IsAmount, Registry, Filter, Value, Context, &Reason) {
	Words := HsTplWordsFor(Registry, Filter.language != "" ? Filter.language : Context.lang)
	if !(Words is Map) {
		Reason := "unsupported_language"
		return ""
	}
	Parsed := HsTplNumberRead(IsAmount ? _HsTplWithoutEuro(Value) : Value, Registry.Limits,
		Filter.mark != "" ? Filter.mark : Context.mark, &Reason)
	if (Reason != "")
		return ""
	if !IsAmount
		return _HsTplNumberInWords(Words, Parsed)
	if RegExMatch(SubStr(Parsed.decimals, 3), "[1-9]") {
		Reason := "number_out_of_range"
		return ""
	}
	return _HsTplAmountInWords(Words, HsTplNumberRound(Parsed, 2))
}

; The functions of this module: name -> Func(Registry, Filter, Value, Context, &Reason).
; @returns {Map}
HsTplNumberWordFilters() {
	return Map("number_words", _HsTplWriteWords.Bind(false), "amount_words", _HsTplWriteWords.Bind(true))
}
