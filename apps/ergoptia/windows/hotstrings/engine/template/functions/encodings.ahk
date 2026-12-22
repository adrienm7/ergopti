; hotstrings/engine/template/functions/encodings.ahk

; ==============================================================================
; MODULE: Hotstring Template Encodings
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/encodings.lua: HTML
; to plain text, Base64 both ways and the escapes of a JSON string.
;
; FEATURES & RATIONALE:
; 1. Same rules as the Lua module, whose header explains them.
; 2. Base64 goes through the driver's CryptoBase64Encode and CryptoBase64Decode;
;    the checks around them refuse what is not canonical or not UTF-8 text.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\util.ahk

; Control characters no text holds, used as marks while the HTML is read.
global HSTPL_PARAGRAPH_MARK := Chr(1)
global HSTPL_BLOCK_MARK := Chr(2)
global HSTPL_BREAK_MARK := Chr(3)





; =======================
; =======================
; ======= 1/ HTML =======
; =======================
; =======================

; The index of the > that ends the tag starting at Start, quoted attributes respected; 0 when none.
_HsTplTagEnd(Html, Start) {
	Quote := ""
	Index := Start + 1
	Size := StrLen(Html)
	while (Index <= Size) {
		Character := SubStr(Html, Index, 1)
		if (Quote != "") {
			if (Character == Quote)
				Quote := ""
		} else if (Character == '"' || Character == "'") {
			Quote := Character
		} else if (Character == ">") {
			return Index
		}
		Index += 1
	}
	return 0
}

; The mark an element leaves in the text.
_HsTplMarkOf(Registry, Tag) {
	if !RegExMatch(Tag, "^</?([A-Za-z][A-Za-z0-9]*)", &Found)
		return ""
	Name := StrLower(Found[1])
	if (Name == "br")
		return HSTPL_BREAK_MARK
	if (Name == "td" || Name == "th")
		return SubStr(Tag, 2, 1) == "/" ? "`t" : ""
	Kind := Registry.HtmlBreak.Get(Name, "")
	return Kind == "paragraph" ? HSTPL_PARAGRAPH_MARK : Kind == "block" ? HSTPL_BLOCK_MARK : ""
}

; Drops an element and everything in it.
_HsTplWithoutElement(Html, Name) {
	Out := ""
	Index := 1
	Loop {
		Opened := RegExMatch(Html, "i)<" . Name . "[ \t\r\n\f\x0B>/]", &Opening, Index)
		if !Opened
			return Out . SubStr(Html, Index)
		Out .= SubStr(Html, Index, Opened - Index)
		Closed := RegExMatch(Html, "i)</" . Name . "[ \t\r\n\f\x0B]*>", &Closing, Opened + Opening.Len[0])
		if !Closed
			return Out
		Index := Closed + Closing.Len[0]
	}
}

; Replaces every tag and comment by its mark.
_HsTplWithoutTags(Registry, Html) {
	Out := ""
	Index := 1
	Loop {
		First := RegExMatch(Html, "<[A-Za-z/!?]", , Index)
		if !First
			return Out . SubStr(Html, Index)
		if (SubStr(Html, First, 4) == "<!--") {
			Closed := InStr(Html, "-->", true, First + 4)
			Last := Closed ? Closed + 2 : StrLen(Html)
		} else {
			Last := _HsTplTagEnd(Html, First)
		}
		if !Last
			return Out . SubStr(Html, Index)
		Out .= SubStr(Html, Index, First - Index) . _HsTplMarkOf(Registry, SubStr(Html, First, Last - First + 1))
		Index := Last + 1
	}
}

; The character of a numeric entity body such as #233; "" when it names none.
_HsTplNumericEntity(Body) {
	if RegExMatch(Body, "^#[xX]([0-9A-Fa-f]{1,6})\z", &Hex)
		Code := Integer("0x" . Hex[1])
	else if RegExMatch(Body, "^#([0-9]{1,7})\z", &Digits)
		Code := Integer(Digits[1])
	else
		return ""
	if (Code == 0 || Code > 0x10FFFF || (Code >= 0xD800 && Code <= 0xDFFF))
		return ""
	return Code == 0xA0 ? " " : Chr(Code)
}

; Replaces the entities; one the registry does not know stays as written.
_HsTplDecodeEntities(Registry, Source) {
	Names := Registry.Data["html_entities"]
	Out := ""
	Index := 1
	while (Position := RegExMatch(Source, "&(#?[A-Za-z0-9]+);", &Found, Index)) {
		Out .= SubStr(Source, Index, Position - Index)
		if Names.Has(Found[1]) {
			Out .= Names[Found[1]]
		} else {
			Character := _HsTplNumericEntity(Found[1])
			Out .= Character == "" ? Found[0] : Character
		}
		Index := Position + Found.Len[0]
	}
	return Out . SubStr(Source, Index)
}

; Replaces each run of marks and spaces by the line break it stands for.
_HsTplBreakMarks(Source) {
	Out := ""
	Index := 1
	while (Position := RegExMatch(Source, "[ \t]*[\x01-\x03][ \t\x01-\x03]*", &Found, Index)) {
		Out .= SubStr(Source, Index, Position - Index)
		if InStr(Found[0], HSTPL_PARAGRAPH_MARK, true) {
			Out .= "`n`n"
		} else {
			StrReplace(Found[0], HSTPL_BREAK_MARK, "", true, &Count)
			Out .= Count >= 2 ? "`n`n" : "`n"
		}
		Index := Position + Found.Len[0]
	}
	return Out . SubStr(Source, Index)
}

_HsTplStripHtml(Registry, Source) {
	Html := RegExReplace(Source, "[\x01-\x03]", "")
	for Name in ["script", "style", "head"]
		Html := _HsTplWithoutElement(Html, Name)
	Out := _HsTplBreakMarks(_HsTplWithoutTags(Registry, HsTplSquash(Html)))
	return HsTplTrim(_HsTplDecodeEntities(Registry, RegExReplace(Out, " +", " ")))
}





; ==================================
; ==================================
; ======= 2/ Base64 and JSON =======
; ==================================
; ==================================

; Decodes Base64 (the URL alphabet too, spaces ignored, padding optional) into a text.
_HsTplBase64Decode(Source, &Reason) {
	Compact := RegExReplace(Source, "[ \t\r\n\f\x0B]+", "")
	Compact := StrReplace(StrReplace(Compact, "-", "+"), "_", "/")
	Reason := "bad_base64"
	if !RegExMatch(Compact, "^([A-Za-z0-9+/]*)(=*)\z", &Parts)
		return ""
	if (Mod(StrLen(Parts[1]), 4) == 1 || (Parts[2] != "" && Mod(StrLen(Compact), 4) != 0))
		return ""
	Padded := Parts[1] . HsTplRepeat("=", Mod(4 - Mod(StrLen(Parts[1]), 4), 4))
	if (Parts[2] != "" && Padded !== Compact)
		return ""
	if (Padded == "") {
		Reason := ""
		return ""
	}
	Bytes := CryptoBase64Decode(Padded)
	; Encoding again refuses stray bits, and refuses bytes that are not a UTF-8 text.
	if !(Bytes is Buffer)
		return ""
	Decoded := StrGet(Bytes, Bytes.Size, "UTF-8")
	if (CryptoBase64EncodeUtf8(Decoded) !== Padded)
		return ""
	Reason := ""
	return Decoded
}

_HsTplJsonEscape(Source) {
	static Named := [["\", "\\"], ['"', '\"'], ["`b", "\b"], ["`f", "\f"], ["`n", "\n"], ["`r", "\r"], ["`t", "\t"]]
	Out := Source
	for Pair in Named
		Out := StrReplace(Out, Pair[1], Pair[2], true)
	Loop 31
		Out := StrReplace(Out, Chr(A_Index), Format("\u{:04x}", A_Index), true)
	return Out
}

; The functions of this module: name -> Func(Registry, Filter, Value, Context, &Reason).
; @returns {Map}
HsTplEncodingFilters() {
	return Map(
		"strip_html", (Registry, Filter, Value, *) => _HsTplStripHtml(Registry, Value),
		"base64", (Registry, Filter, Value, *) => Value == "" ? "" : CryptoBase64EncodeUtf8(Value),
		"base64_decode", (Registry, Filter, Value, Context, &Reason) => _HsTplBase64Decode(Value, &Reason),
		"json_escape", (Registry, Filter, Value, *) => _HsTplJsonEscape(Value))
}
