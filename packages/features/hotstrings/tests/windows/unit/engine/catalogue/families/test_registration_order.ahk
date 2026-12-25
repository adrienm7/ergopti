; tests/unit/hotstrings/engine/catalogue/families/test_registration_order.ahk

; ==============================================================================
; MODULE: Text Expansion and Full Registration
; DESCRIPTION:
; What a user reads after typing a personal tag, a magic-key abbreviation, an
; emoji or a repeat correction, with only its own switch on; which of two
; hotstrings on the same trigger wins; and what the boot leaves for later.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/hotstrings.ahk

global _TRO_INFO := Map("bic", "BICXFRPP", "credit_card", "4970 0000", "iban", "FR76 3000 6000 01",
	"social_security_number", "2 90 01 75 001 001 01", "phone_number", "0712345678",
	"phone_number_clean", "07 12 34 56 78", "last_name", "Dupont", "email_address", "a+b@x.org", "nickname", "")
global _TRO_LETTERS := Map("n", "last_name", "m", "email_address", "s", "nickname")





; ===================================
; ===================================
; ======= 1/ Registration bed =======
; ===================================
; ===================================

; Every switch off, then the ones named « group.section » on.
_TRO_Switches(Enabled) {
	Switches := ManifestBuildFeaturesMap()
	for Name in Enabled {
		Parts := StrSplit(Name, ".")
		Switches["hotstrings"][Parts[1]][Parts[2]] := Map("enabled", true)
	}
	return Switches
}

; Runs Body with fictitious personal data and the shipped extension's files.
_TRO_WithBed(Body) {
	global PersonalInformation, PersonalInformationLetters, PersonalInformationHotstrings
	global HSE_PersonalInfoCombosEnabled, Features, _HotstringsOverrides
	Names := ["PersonalInformation", "PersonalInformationLetters", "PersonalInformationHotstrings",
		"HSE_PersonalInfoCombosEnabled"]
	Saved := Map()
	for Name in Names
		Saved[Name] := IsSet(%Name%) ? [%Name%] : []
	PersonalInformation := _TRO_INFO.Clone(), PersonalInformationLetters := _TRO_LETTERS.Clone()
	try _DRT_WithShippedExtension(Body)
	finally {
		HSE_DeferredRegistrationCancel()
		for Name, Value in Saved
			%Name% := Value.Length ? Value[1] : unset
	}
}

; Registers the text expansions with the switches given, in a fresh registry.
_TRO_Load(Enabled, Defer := false) {
	global Features
	Features := _TRO_Switches(Enabled)
	HotstringsResolveBumpGen()
	HSE_DeferredRegistrationCancel()
	HSE_TestReset()
	_HS_RegisterTextExpansionAndDynamic(Defer)
}

; The registered rule a text completes, or "".
_TRO_Rule(Text) {
	_DRT_Type(Text, &Fired)
	return Fired
}





; ================================
; ================================
; ======= 2/ Personal tags =======
; ================================
; ================================

_TRO_PersonalTagsTypeTheirField() {
	_TRO_WithBed(Body)
	Body() {
		global PersonalInformation, HSE_PersonalInfoCombosEnabled, _HotstringsOverrides
		_HotstringsOverrides["dynamichotstrings"] := _HotstringsNewOverrideEntry()
		_HotstringsOverrides["dynamichotstrings"].Delay := 1.75
		HSE_PersonalInfoCombosEnabled := false
		_TRO_Load(["dynamic.text_expansion_personal_information"])
		AssertTrue(HSE_PersonalInfoCombosEnabled, "the longer tags are answered as they are typed")
		for Tag, Field in Map("bic", "bic", "cb", "credit_card", "cc", "credit_card", "iban", "iban", "rib", "iban",
				"ss", "social_security_number", "tel", "phone_number", "tél", "phone_number") {
			_DRT_AssertTyped(_TRO_INFO[Field], "@" . Tag . "★", "named tag")
			Rule := _TRO_Rule("@" . Tag . "★")
			AssertTrue(Rule.IsPrivate, "@" . Tag . " is never written to the statistics")
			AssertTrue(Rule.FinalResult, "@" . Tag . " completes nothing else")
			AssertEqual("personal", Rule.Category, "@" . Tag . " belongs to the personal hotstrings")
			AssertEqual(1.75, Rule.TimeActivationSeconds, "@" . Tag . " follows the delay of the dynamic hotstrings")
			AssertEqual(Field, Rule.PreviewFields[1], "the preview names the field of @" . Tag)
			AssertEqual(_TRO_INFO[Field], Rule.PreviewValues[1], "the preview shows the value @" . Tag . " types")
		}
	}
}
Test("personal tags: each named tag types its field, privately (personal-tags)", _TRO_PersonalTagsTypeTheirField)

_TRO_LetterTags() {
	_TRO_WithBed(Body)
	Body() {
		_TRO_Load(["dynamic.text_expansion_personal_information"])
		_DRT_AssertTyped("keys:Dupont", "@n★", "the small letter types the field as stored")
		_DRT_AssertTyped("keys:DUPONT", "@N★", "the capital letter types it in capitals")
		_DRT_AssertTyped("keys:a{+}b@x.org", "@m★", "a plus sign is typed, not taken for Shift")
		_DRT_AssertTyped("@s★", "@s★", "an empty field types nothing")
		Rule := _TRO_Rule("@N★")
		AssertTrue(Rule.IsPrivate && Rule.FinalResult, "a letter tag is private and final")
		AssertEqual("personal", Rule.Category)
		AssertEqual(DYN_HOTSTRINGS_DEFAULT_DELAY, Rule.TimeActivationSeconds)
		AssertEqual("last_name", Rule.PreviewFields[1])
		AssertEqual("DUPONT", Rule.PreviewValues[1], "the preview shows what is typed")
	}
}
Test("personal tags: a letter tag types its field, in capitals for a capital letter (personal-tags)", _TRO_LetterTags)

_TRO_PersonalTagsOff() {
	_TRO_WithBed(Body)
	Body() {
		global HSE_PersonalInfoCombosEnabled
		HSE_PersonalInfoCombosEnabled := true
		_TRO_Load([])
		AssertFalse(HSE_PersonalInfoCombosEnabled, "turning the tags off also stops the longer ones")
		for Typed in ["@tel★", "@n★"]
			_DRT_AssertTyped(Typed, Typed, "the tags are off")
		AssertEqual(0, HSE_Size(), "no switch, no rule")
	}
}
Test("personal tags: nothing answers a tag once they are off (personal-tags)", _TRO_PersonalTagsOff)

; A field the user's file lacks costs its own tag only.
_TRO_UnknownFieldSkipsItsTag() {
	_TRO_WithBed(Body)
	Body() {
		global PersonalInformation, PERSONAL_INFO_TAGS
		PersonalInformation.Delete("bic")
		SavedTags := PERSONAL_INFO_TAGS
		PERSONAL_INFO_TAGS := SavedTags.Clone()
		PERSONAL_INFO_TAGS.Delete("cb")
		try {
			_TRO_Load(["dynamic.text_expansion_personal_information"])
			_DRT_AssertTyped("@bic★", "@bic★", "no such field")
			_DRT_AssertTyped("@cb★", "@cb★", "no such tag")
			_DRT_AssertTyped(_TRO_INFO["phone_number"], "@tel★", "the later tags still work")
		} finally PERSONAL_INFO_TAGS := SavedTags
	}
}
Test("personal tags: a missing field or tag never stops the others (personal-tags)", _TRO_UnknownFieldSkipsItsTag)





; ======================================
; ======================================
; ======= 3/ Magic-key expansion =======
; ======================================
; ======================================

_TRO_EachExpansionSwitch() {
	Rows := Map(
		"magic_key.text_expansion_brands", ["ahk★", "AutoHotkey"],
		"magic_key.text_expansion_git", ["feat★", "feature"],
		"magic_key.text_expansion_symbols", ["<-★", "←"],
		"magic_key.text_expansion_symbols_typst", ["$AA$", "𝔸"],
		"magic_key.text_expansion_emoji_shortcodes", [":+1:", "👍"],
		"magic_key.repeat_corrections", ["accê", "accu"],
		"french_magickey.text_expansion_emojis", ["(y)★", "👍"],
		"french_magickey.places", ["fr★", "France"],
		"english_magickey.abbreviations", ["abt★", "about"],
		"french_distancesreduction.suffixes_a", ["fàa", "faire"])
	_TRO_WithBed(Body)
	Body() {
		for Choice, Row in Rows {
			_TRO_Load([Choice])
			Shown := _DRT_Type(Row[1])
			; The Typst symbols are written as keys.
			AssertTrue(StrReplace(Shown, "keys:") == Row[2], Choice . ": « " . Row[1] . " » gives « " . Shown . " »")
			AssertEqual(Choice == "magic_key.text_expansion_symbols_typst", SubStr(Shown, 1, 5) == "keys:", Choice)
			_TRO_Load([])
			_DRT_AssertTyped(Row[1], Row[1], Choice . " is off")
		}
	}
}
Test("text expansion: each switch gives its own expansions (text-expansion)", _TRO_EachExpansionSwitch)

; One section loads once: the ones registered apart are not loaded twice.
_TRO_EachRowOnce() {
	_TRO_WithBed(Body)
	Body() {
		global HSE_RegistryByGroup
		for Choice in ["magic_key.repeat_corrections", "french_magickey.text_expansion_emojis",
				"magic_key.text_expansion_symbols", "magic_key.text_expansion_symbols_typst",
				"magic_key.text_expansion_emoji_shortcodes"] {
			_TRO_Load([Choice])
			Seen := Map()
			Seen.CaseSense := "On"
			for Group, Specs in HSE_RegistryByGroup
				for Spec in Specs {
					Key := Spec.Trigger . "|" . Spec.CaseSensitive
					AssertFalse(Seen.Has(Key), Choice . " registers « " . Spec.Trigger . " » once")
					Seen[Key] := true
				}
			AssertTrue(Seen.Count > 0, Choice . " registers rules")
		}
	}
}
Test("text expansion: a section registered apart is not registered twice (text-expansion)", _TRO_EachRowOnce)





; =================================
; =================================
; ======= 4/ Boot and order =======
; =================================
; =================================

; The boot leaves the emojis and symbols for its slices, at the rank they have inline.
_TRO_BootDefersEmojis() {
	_TRO_WithBed(Body)
	Body() {
		Switches := ["french_magickey.text_expansion_emojis", "magic_key.text_expansion_emoji_shortcodes",
			"magic_key.repeat_corrections"]
		_TRO_Load(Switches, true)
		AssertTrue(HSE_DeferredRegistrationPending(), "the emojis wait for the driver to be ready")
		_DRT_AssertTyped("(y)★", "(y)★", "not registered yet")
		_DRT_AssertTyped("accu", "accê", "the repeat corrections are there at once")
		PreviousCritical := Critical("On")
		try while HSE_DeferredRegistrationPending()
			HSE_DeferredRegistrationSlice(60000)
		finally Critical(PreviousCritical)
		_DRT_AssertTyped("👍", "(y)★", "registered by the slices")
		_DRT_AssertTyped("👍", ":+1:", "every section is")
		AssertTrue(_TRO_Rule("(y)★").Seq < _TRO_Rule("accê").Seq, "an emoji ranks before the repeat corrections")
		_TRO_Load([], true)
		AssertFalse(HSE_DeferredRegistrationPending(), "nothing waits when they are all off")
	}
}
Test("text expansion: the boot registers the emojis after ready, at their own rank (text-expansion)",
	_TRO_BootDefersEmojis)

; A section read from a user's own file cannot wait for a slice.
_TRO_UncachedSectionLoadsAtOnce() {
	_TRO_WithBed(Body)
	Body() {
		global _GENERATED_HOTSTRINGS, Features
		_TRO_Load(["french_magickey.text_expansion_emojis"])
		AssertTrue(RegisterEmojisSymbolsDeferred(), "the cache serves the emojis")
		HSE_DeferredRegistrationCancel()
		Bound := FileRead(HotstringsBundledTomlPath("french_magickey"), "UTF-8")
		Path := A_Temp . "\ergopti_uncached_" . ProcessExist() . ".toml"
		FileOpen(Path, "w", "UTF-8-RAW").Write(Bound)
		global _HotstringBoundSources
		Saved := _HotstringBoundSources
		_HotstringBoundSources := Saved.Clone()
		_HotstringBoundSources["frenchmagickey"] := Map("path", "", "sections", Map("text_expansion_emojis", Path),
			"section_extensions", Map(), "extension", "")
		try {
			HSE_TestReset()
			AssertFalse(RegisterEmojisSymbolsDeferred(), "a bound section is not left for later")
			AssertFalse(HSE_DeferredRegistrationPending())
			_DRT_AssertTyped("👍", "(y)★", "it is loaded at once")
		} finally {
			_HotstringBoundSources := Saved
			FileDelete(Path)
		}
	}
}
Test("text expansion: a section the cache does not hold loads before ready (text-expansion)",
	_TRO_UncachedSectionLoadsAtOnce)
