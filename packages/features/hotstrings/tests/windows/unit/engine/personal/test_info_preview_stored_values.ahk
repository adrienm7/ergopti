; tests/unit/hotstrings/engine/personal/test_info_preview_stored_values.ahk

; ==============================================================================
; MODULE: Personal-Info Preview Values
; DESCRIPTION:
; Which values the preview row of a personal tag shows: those frozen with the
; tag, even once the user's file is no longer read, else those of the file. A
; field the file does not have shows no row and is named in the log. A tag may
; spell any word the user's letters write.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body on the user's Values (0: no file read) and Letters, with every
; field shown as « field:value ». The answer: what was logged as a warning.
_IPSV_With(Values, Letters, Body) {
	global PersonalInformation, PersonalInformationLetters
	Told := []
	Saved := [IsSet(PersonalInformation) ? [PersonalInformation] : [], IsSet(PersonalInformationLetters) ? [PersonalInformationLetters] : []]
	try {
		PersonalInformation := unset
		if Values is Map
			PersonalInformation := Values
		PersonalInformationLetters := Letters
		_HUI_With([[PersonalInfoMaskForPreview, (Value, Field) => Field . ":" . Value],
			[LoggerWarn, (Module, Text, Args*) => Told.Push(Format(Text, Args*))]], Body)
	} finally {
		PersonalInformation := Saved[1].Length ? Saved[1][1] : unset
		PersonalInformationLetters := Saved[2].Length ? Saved[2][1] : unset
	}
	return Told
}

_IPSV_StoredValues() {
	Arrow := " " . Chr(0x21E5) . " "
	Told := _IPSV_With(Map("name", "Nom", "first", "Jo"), Map(), Body)
	Body() {
		AssertExact("name:Nom", _PIPreviewMaskedText(["name"]))
		AssertExact("first:Jo" . Arrow . "name:Nom", _PIPreviewMaskedText(["first", "name"]))
		AssertExact("", _PIPreviewMaskedText(["name", "city"]), "half a row is no row")
	}
	AssertEqual(1, Told.Length, "the field that stops the row is told once")
	AssertContains(Told[1], "'city'", "and named")
}
Test("personal-info preview: a row shows the values of the user's file (info-preview-stored-values)", _IPSV_StoredValues)

_IPSV_NoFile() {
	Told := _IPSV_With(0, Map(), Body)
	Body() {
		AssertExact("", _PIPreviewMaskedText(["name"]), "nothing to show before the file is read")
		AssertExact("name:Nom", _PIPreviewMaskedText(["name"], ["Nom"]), "a value frozen with its tag needs no file")
	}
	AssertEqual(0, Told.Length)
}
Test("personal-info preview: a frozen value is shown without the user's file (info-preview-stored-values)", _IPSV_NoFile)

_IPSV_AnyWord() {
	Letters := Map()
	for Letter in StrSplit("adeimnortu")
		Letters[Letter] := "field " . Letter
	_IPSV_With(0, Letters, Body)
	Body() {
		for Word in ["nom", "amie", "mutated", "motard"] {
			Fields := _PIPreviewFieldsForTag(Word)
			AssertEqual(StrLen(Word), Fields.Length, "« @" . Word . " » names one field a letter")
			for Letter in StrSplit(Word)
				AssertExact("field " . Letter, Fields[A_Index], Word)
		}
		AssertEqual(0, _PIPreviewFieldsForTag("").Length, "« @ » alone names nothing")
	}
}
Test("personal-info preview: a tag may spell any word (info-preview-stored-values)", _IPSV_AnyWord)
