; tests/unit/hotstrings/engine/personal/test_info_mask_every_word.ahk

; ==============================================================================
; MODULE: Personal-Info Masking Of Any Word
; DESCRIPTION:
; No spelling of a private value makes it readable: a value that is an ordinary
; word is hidden like any other, on the screen and in the records. A field whose
; name was lost, or is no name, stays private even when the rules hold a public
; field under that very key.
; ==============================================================================

#Requires AutoHotkey v2.0

; Every value is hidden whole: two characters at each end from thirty on.
_IMEW_Policy() => Map("mask_char", "*", "reveal_head", 2, "reveal_tail", 2, "min_length_to_reveal", 30, "preserve_separators", 1)

_IMEW_Dots(Text, Dot) {
	Hidden := ""
	loop StrLen(Text)
		Hidden .= Dot
	return Hidden
}

; Runs Body on rules that hold these public fields, then puts the shared ones back.
_IMEW_WithPublic(Names, Body) {
	global _PIMaskDeclaration
	Saved := _PIMaskDeclaration, Fields := Map()
	for Name in Names
		Fields[Name] := false
	_PIMaskDeclaration := { Policy: _IMEW_Policy(), Fields: Fields }
	try return Body.Call()
	finally _PIMaskDeclaration := Saved
}

_IMEW_Values() {
	Bullet := Chr(0x2022)
	Rules := { Policy: _IMEW_Policy(), Fields: Map("iban", true) }
	for Word in ["secret", "masked", "mutated", "policy", "unset", "0", "false"] {
		Stars := _IMEW_Dots(Word, "*"), Bullets := _IMEW_Dots(Word, Bullet)
		AssertExact(Stars, PersonalInfoMaskValue(Word, _IMEW_Policy()), "« " . Word . " » under the rules")
		AssertExact(Bullets, PersonalInfoMaskValue(Word, 0), "« " . Word . " » without rules")
		AssertExact(Stars, PersonalInfoMaskFieldWith(Word, "iban", Rules), "« " . Word . " » of a private field")
		AssertExact(Bullets, PersonalInfoMaskFieldWith(Word, "iban", 0), "« " . Word . " » of a field without rules")
		AssertExact(Bullets, PersonalInfoRedactForLog(Word), "« " . Word . " » in a record")
	}
}
Test("personal-info mask: a private value is hidden whatever word it spells (info-mask-every-word)", _IMEW_Values)

; The public fields hold the empty name and a number: neither names a field.
_IMEW_LostName() {
	_IMEW_WithPublic(["", 5, "city", "mutated"], Body)
	Body() {
		AssertTrue(PersonalInfoMaskIsMasked("") == true, "no name")
		AssertTrue(PersonalInfoMaskIsMasked(5) == true, "a number is no name")
		AssertTrue(PersonalInfoMaskIsMasked("unknown") == true, "a field nobody declared")
		AssertExact("******", PersonalInfoMaskForPreview("secret", ""), "a value whose field was lost")
		AssertExact("******", PersonalInfoMaskForPreview("secret"), "a value given without its field")
		AssertExact("******", PersonalInfoMaskForPreview("secret", 5))
		for Name in ["city", "mutated"] {
			AssertTrue(PersonalInfoMaskIsMasked(Name) == false, "« " . Name . " » is declared public")
			AssertExact("Lyon", PersonalInfoMaskForPreview("Lyon", Name), "« " . Name . " » is shown")
		}
	}
}
Test("personal-info mask: a value without a field name stays hidden (info-mask-every-word)", _IMEW_LostName)

; What is hidden is measured in characters, at the end of the value too.
_IMEW_LastCharacter() {
	Half := Chr(0xD83D), Face := Chr(0x1F600)
	Policy := Map("mask_char", "*", "reveal_head", 0, "reveal_tail", 1, "min_length_to_reveal", 2, "preserve_separators", 1)
	AssertExact("**" . Half, PersonalInfoMaskValue("ab" . Half, Policy), "half a character ends the value")
	AssertExact("**" . Face, PersonalInfoMaskValue("ab" . Face, Policy))
	AssertExact("*", PersonalInfoMaskValue(Half, _IMEW_Policy()))
}
Test("personal-info mask: the last character is one character (info-mask-every-word)", _IMEW_LastCharacter)
