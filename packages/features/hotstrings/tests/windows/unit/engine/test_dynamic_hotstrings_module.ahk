; packages/features/hotstrings/tests/windows/unit/engine/test_dynamic_hotstrings_module.ahk

; ==============================================================================
; MODULE: Dynamic Hotstrings Module Tests
; DESCRIPTION:
; Covers hotstrings/engine/dynamic/hotstrings.ahk — the dates and the
; phone / SSN / IBAN prefix expansions, which are computed at fire time rather
; than read from a TOML.
;
; WHY THIS EXISTS:
; the code was moved out of section 5 of hotstrings_text_expansion.ahk so the
; three drivers name this subsystem the same way. Nothing in the suite exercised
; it: SpacedPrefix, the three date formatters and the delay resolver had ZERO
; references outside their own file, so a pure move could have broken any of
; them and every one of the 3 833 tests would still have passed. A move with no
; behavioral coverage is exactly where a silent break hides, so the coverage is
; part of the move.
;
; WHAT IS PINNED:
;   1. SpacedPrefix — the trigger builder for SSN and IBAN. Its contract is
;      "shortest prefix containing exactly N non-space characters", which is NOT
;      the same as "first N characters", and the difference is the whole reason
;      the function exists: an SSN is stored with decorative spaces, so the
;      6-raw-character trigger is 7 characters long on screen.
;   2. The three date formatters return today's date in the three declared
;      shapes. Asserted against FormatTime rather than a literal, because a
;      literal makes the test fail at midnight for a reason that is not a bug.
;   3. The module still declares the ordering contract, since the call site's
;      position feeds the engine's collision tiebreak.
;   4. The activation delay: the shared defaults.toml value, unless the user
;      set a category override.
;
; SCOPE: pure functions and actual in-memory registration/matching. Synthetic
;   Features/personal values exercise the HSE word boundary without input hooks,
;   GUI, personal configuration, or a positive keyboard/output dispatch.
; ==============================================================================

#Requires AutoHotkey v2.0




; ==================================
; ==================================
; ======= 1/ SpacedPrefix ==========
; ==================================
; ==================================

_DynHSTest_SpacedPrefixSkipsSpaces() {
	; A French SSN as PersonalInformation stores it: decorative spaces, and the
	; distinguishing prefix is the first 5 DIGITS. "1 99 99" is 7 characters wide
	; and holds exactly those 5 digits, which is the point — SubStr(s, 1, 5) would
	; stop two digits short and register a trigger that never fires.
	AssertEqual("1 99 99", SpacedPrefix("1 99 99 99 999 999 99", 5),
		"SpacedPrefix must count non-space characters, not characters")
}
Test("dynamic hotstrings: SpacedPrefix counts raw characters, not screen width",
	_DynHSTest_SpacedPrefixSkipsSpaces)

_DynHSTest_SpacedPrefixIbanShape() {
	; An IBAN's first 6 raw characters span 7 on screen ("FR76 12" -> F,R,7,6,1,2).
	AssertEqual("FR76 12", SpacedPrefix("FR76 1234 5678 9012 3456 789", 6),
		"the IBAN spaced trigger must stop at the 6th raw character")
}
Test("dynamic hotstrings: SpacedPrefix builds the IBAN spaced trigger",
	_DynHSTest_SpacedPrefixIbanShape)

_DynHSTest_SpacedPrefixNoSpaces() {
	; With no spaces the answer degenerates to a plain substring — pinned so an
	; "optimization" to SubStr looks correct here and still fails the two above.
	AssertEqual("12345", SpacedPrefix("1234567890", 5),
		"a string without spaces must yield its plain prefix")
}
Test("dynamic hotstrings: SpacedPrefix on a space-free string is a plain prefix",
	_DynHSTest_SpacedPrefixNoSpaces)

_DynHSTest_SpacedPrefixShortInput() {
	; Fewer raw characters than requested: return everything rather than throwing.
	; The caller guards on StrLen before using the result, so the fallback must be
	; a value, not an error.
	AssertEqual("1 2", SpacedPrefix("1 2", 9),
		"a string shorter than the requested count must come back whole")
}
Test("dynamic hotstrings: SpacedPrefix returns the whole string when it is too short",
	_DynHSTest_SpacedPrefixShortInput)





; ==================================
; ==================================
; ======= 2/ Date formatters =======
; ==================================
; ==================================

_DynHSTest_DateFormats() {
	; Compared against FormatTime, not against a written-out date: a literal here
	; would turn every midnight into a red suite for no defect.
	AssertEqual(FormatTime(, "dd/MM/yyyy"), _DateShortFr(),
		"dt must expand to the short French date")
	AssertEqual(FormatTime(, "yyyy_MM_dd"), _DateIso(),
		"td must expand to the ISO date")

	; The long form is assembled by hand from French day and month names, so the
	; shape is pinned rather than the text: day name, day number, month name,
	; four-digit year, separated by single spaces.
	Long := _DateLongFr()
	Assert(InStr(Long, FormatTime(, "yyyy")) > 0,
		"the long French date must carry the four-digit year")
	Assert(InStr(Long, " ") > 0, "the long French date must be space-separated")
	Parts := StrSplit(Long, " ")
	AssertEqual(4, Parts.Length,
		"the long French date must be '<day> <n> <month> <year>' — four parts")
	Assert(Parts[2] == FormatTime(, "d"),
		"the long French date must carry the un-padded day number")
}
Test("dynamic hotstrings: the three date formatters return today in their declared shapes",
	_DynHSTest_DateFormats)

class _DynHSTest_ClockSequence {
	__New(Items) {
		this.Items := Items
		this.Index := 0
	}

	Call() {
		this.Index += 1
		return this.Items[this.Index]
	}
}

_DynHSTest_LongDateUsesOneInstant() {
	Cases := [
		Map("instants", ["20260828235959", "20260829000000"],
			"expected", "vendredi 28 août 2026"),
		Map("instants", ["20260930235959", "20261001000000"],
			"expected", "mercredi 30 septembre 2026"),
		Map("instants", ["20261231235959", "20270101000000"],
			"expected", "jeudi 31 décembre 2026")
	]
	for Fixture in Cases {
		Clock := _DynHSTest_ClockSequence(Fixture["instants"])
		Actual := _DateLongFrWithClock(Clock)
		AssertEqual(Fixture["expected"], Actual,
			"weekday, day, month, and year must all derive from the first instant")
		AssertEqual(1, Clock.Index,
			"long-date formatting must sample the clock exactly once")
	}
}
Test("dynamic hotstrings: long French date derives every field from one instant (date-single-instant)",
	_DynHSTest_LongDateUsesOneInstant)




; =========================================
; =========================================
; ======= 3/ The ordering contract ========
; =========================================
; =========================================

_DynHSTest_OrderingContractIsStated() {
	; The call site's POSITION is load-bearing: the engine's collision tiebreak
	; falls through to registration order, so moving _DynHS_RegisterAll() past the
	; repeat-key registration would change which of two equal-length triggers
	; wins — with no error and no failing test anywhere else. The contract cannot
	; be asserted behaviorally without standing up the engine, so what is checked
	; is that the caller still calls it, and still calls it before the repeat key.
	Body := _DriverFuncBody("_HS_RegisterTextExpansionAndDynamic")
	CallPos := InStr(Body, "_DynHS_RegisterAll()")
	Assert(CallPos > 0,
		"_HS_RegisterTextExpansionAndDynamic must still call _DynHS_RegisterAll() — "
		. "dropping the call silently disables every date and prefix expansion")
	RepeatPos := InStr(Body, "repeat_corrections")
	Assert(RepeatPos > 0,
		"the repeat-key registration must still be in this function — if it moved, "
		. "this test is measuring the wrong ordering")
	Assert(CallPos < RepeatPos,
		"_DynHS_RegisterAll() must run BEFORE the repeat-key registration: the magic "
		. "key is the lowest-priority hotstring and registering it first would let it "
		. "win ties against the dynamic entries")
}
Test("dynamic hotstrings: the registration call keeps its position in the boot order",
	_DynHSTest_OrderingContractIsStated)





; ==================================================
; ==================================================
; ======= 4/ Actual registration word boundaries ====
; ==================================================
; ==================================================

; Synthetic personal values and a cached configuration receipt keep registration
; on its real in-memory path. Matching never invokes a keyboard/output owner.
_DynHSTest_WithWordRegistry(Body, DisabledNames := [], Personal := 0) {
	global Features, ScriptInformation, PersonalInformation, _HotstringRegistrar
	global _HSResolveCache, _HSResolveGen
	Saved := [IsSet(Features) ? Features : unset,
		IsSet(ScriptInformation) ? ScriptInformation : unset,
		IsSet(PersonalInformation) ? PersonalInformation : unset,
		IsSet(_HotstringRegistrar) ? _HotstringRegistrar : unset,
		IsSet(_HSResolveCache) ? _HSResolveCache : unset]
	global HSE_RegistryByLastChar, HSE_StarSpecs
	global HSE_RegistryByGroup, HSE_DisabledGroups
	global HSE_SeqCounter, HSE_StarByTriggerCI, HSE_StarByTriggerCS
	global HSE_EndByTriggerCI, HSE_EndByTriggerCS
	global HSE_RegistryGeneration, HSE_Buffer
	global HSE_StartIsWordBoundary, HSE_LastMatch, HSE_LastEndChar
	global HSE_Suppressed, HSE_TypoNbspStripped, _PrefixWatcherSuppressed
	SavedRegistry := [IsSet(HSE_RegistryByLastChar) ? HSE_RegistryByLastChar : unset,
		IsSet(HSE_StarSpecs) ? HSE_StarSpecs : unset,
		IsSet(HSE_RegistryByGroup) ? HSE_RegistryByGroup : unset,
		IsSet(HSE_DisabledGroups) ? HSE_DisabledGroups : unset,
		IsSet(HSE_SeqCounter) ? HSE_SeqCounter : unset,
		IsSet(HSE_StarByTriggerCI) ? HSE_StarByTriggerCI : unset,
		IsSet(HSE_StarByTriggerCS) ? HSE_StarByTriggerCS : unset,
		IsSet(HSE_EndByTriggerCI) ? HSE_EndByTriggerCI : unset,
		IsSet(HSE_EndByTriggerCS) ? HSE_EndByTriggerCS : unset,
		IsSet(HSE_RegistryGeneration) ? HSE_RegistryGeneration : unset,
		IsSet(HSE_Buffer) ? HSE_Buffer : unset,
		IsSet(HSE_StartIsWordBoundary) ? HSE_StartIsWordBoundary : unset,
		IsSet(HSE_LastMatch) ? HSE_LastMatch : unset,
		IsSet(HSE_LastEndChar) ? HSE_LastEndChar : unset,
		IsSet(HSE_Suppressed) ? HSE_Suppressed : unset,
		IsSet(HSE_TypoNbspStripped) ? HSE_TypoNbspStripped : unset,
		IsSet(_PrefixWatcherSuppressed) ? _PrefixWatcherSuppressed : unset]
	try {
		Features := Map("hotstrings", Map("dynamic", Map()))
		DisabledSet := Map()
		for Name in DisabledNames
			DisabledSet[Name] := true
		for Name in ["date_fr", "date_long_fr", "date", "phone_prefixes", "ssn_prefixes", "iban_prefixes"]
			Features["hotstrings"]["dynamic"][Name] := Map("enabled", !DisabledSet.Has(Name))
		ScriptInformation := Map("MagicKey", Chr(0x2605))
		PersonalInformation := Personal ? Personal : Map("phone_number", "0612345678", "phone_number_clean", "06 12 34 56 78",
			"social_security_number", "1 99 99 99 999 999 99", "iban", "FR76 1234 5678 9012 3456 789")
		_HotstringRegistrar := 0
		_HSResolveCache := Map("dynamichotstrings|", { gen: _HSResolveGen,
			val: { Delay: 0, HasOverride: true, Priority: 10 } })
		HSE_TestReset()
		_DynHS_RegisterAll()
		Body.Call()
	} finally {
		HSE_TestReset()
		Features := Saved.Has(1) ? Saved[1] : unset
		ScriptInformation := Saved.Has(2) ? Saved[2] : unset
		PersonalInformation := Saved.Has(3) ? Saved[3] : unset
		_HotstringRegistrar := Saved.Has(4) ? Saved[4] : unset
		_HSResolveCache := Saved.Has(5) ? Saved[5] : unset
		HSE_RegistryByLastChar := SavedRegistry.Has(1) ? SavedRegistry[1] : unset
		HSE_StarSpecs := SavedRegistry.Has(2) ? SavedRegistry[2] : unset
		HSE_RegistryByGroup := SavedRegistry.Has(3) ? SavedRegistry[3] : unset
		HSE_DisabledGroups := SavedRegistry.Has(4) ? SavedRegistry[4] : unset
		HSE_SeqCounter := SavedRegistry.Has(5) ? SavedRegistry[5] : unset
		HSE_StarByTriggerCI := SavedRegistry.Has(6) ? SavedRegistry[6] : unset
		HSE_StarByTriggerCS := SavedRegistry.Has(7) ? SavedRegistry[7] : unset
		HSE_EndByTriggerCI := SavedRegistry.Has(8) ? SavedRegistry[8] : unset
		HSE_EndByTriggerCS := SavedRegistry.Has(9) ? SavedRegistry[9] : unset
		HSE_RegistryGeneration := SavedRegistry.Has(10) ? SavedRegistry[10] : unset
		HSE_Buffer := SavedRegistry.Has(11) ? SavedRegistry[11] : unset
		HSE_StartIsWordBoundary := SavedRegistry.Has(12) ? SavedRegistry[12] : unset
		HSE_LastMatch := SavedRegistry.Has(13) ? SavedRegistry[13] : unset
		HSE_LastEndChar := SavedRegistry.Has(14) ? SavedRegistry[14] : unset
		HSE_Suppressed := SavedRegistry.Has(15) ? SavedRegistry[15] : unset
		HSE_TypoNbspStripped := SavedRegistry.Has(16) ? SavedRegistry[16] : unset
		_PrefixWatcherSuppressed := SavedRegistry.Has(17) ? SavedRegistry[17] : unset
	}
}

_DynHSTest_WordFeed(Text, KnownBoundary := true) {
	HSE_HardReset()
	HSE_FeedReset(KnownBoundary)
	Match := ""
	for Char in StrSplit(Text)
		Match := HSE_FeedChar(Char)
	return Match
}

_DynHSTest_RejectDateWordsBody() {
	; The bare triggers follow the shared word-start rule: a trigger glued to a
	; word character never acquires a candidate, and the bare word without the
	; magic key is only text.
	for Word in ["update", "updates", "date", "td", "dt", "xtd", "xdt", "1date", "_date", "édate"] {
		Match := _DynHSTest_WordFeed(Word)
		AssertFalse(IsObject(Match), "an ordinary word without the magic key does not acquire a date candidate")
	}
	Star := Chr(0x2605)
	for Trigger in ["dt", "date", "td"] {
		for Left in ["up", "x", "1", "_", "é", "@"] {
			Match := _DynHSTest_WordFeed(Left . Trigger . Star)
			AssertFalse(IsObject(Match), "a date trigger inside a larger word must not fire: " . Left . Trigger)
			AssertFalse(HSE_DispatchMatch(Match, ""), "a missing dynamic candidate cannot dispatch output")
		}
	}
}
Test("dynamic hotstrings: bare date triggers never acquire or dispatch a candidate inside a word (dynamic-word-boundary)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_RejectDateWordsBody))

; What the match of a date writes on a given day.
_DynHSTest_DateOn(Match, Instant) {
	switch Match.Replacement {
		case _DateShortFr: return _DateShortFrAt(Instant)
		case _DateLongFr: return _DateLongFrWithClock(() => Instant)
		case _DateIso: return _DateIsoAt(Instant)
	}
	throw Error("no date formatter behind " . Match.Trigger)
}

_DynHSTest_SharedDateCasesBody() {
	Star := Chr(0x2605)
	Path := A_ScriptDir . "\..\..\common\tests\corpus\dynamic_hotstrings\date_vectors.json"
	Cases := JsonParse(FileRead(Path, "UTF-8"))["cases"]
	Assert(Cases.Length > 0, "the shared cases must be read")
	for Entry in Cases {
		Before := Entry["before"]
		Match := _DynHSTest_WordFeed(Before . Star)
		if !(Entry["after"] is String) || Entry["after"] == "" {
			AssertFalse(IsObject(Match), "no date is asked for by « " . Before . " »")
			continue
		}
		Assert(IsObject(Match), "a date is asked for by « " . Before . " »")
		Day := Entry["day"]
		Written := _DynHSTest_DateOn(Match, Format("{:04}{:02}{:02}120000", Day[1], Day[2], Day[3]))
		; The trigger of the match ends with the star, which the case does not hold.
		Kept := SubStr(Before, 1, StrLen(Before) - (StrLen(Match.Trigger) - 1))
		AssertEqual(Entry["after"], Kept . Written, Before)
	}
}
Test("dynamic hotstrings: each day of the shared cases is written as on every other system (date_vectors)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_SharedDateCasesBody))

_DynHSTest_PrivatePrefixes() {
	return ["06" . Chr(0x2605), "+3306", "0612", "+33612", "6123", "06 12",
		"19999", "1 99 99", "FR7612", "FR76 12"]
}

_DynHSTest_RejectPersonalInsideWordsBody() {
	for Trigger in _DynHSTest_PrivatePrefixes() {
		for Left in ["update", "x", "1", "_", "é", "@"] {
			Match := _DynHSTest_WordFeed(Left . Trigger)
			AssertFalse(IsObject(Match), "personal numeric prefixes must not acquire a candidate inside a larger word")
			AssertFalse(HSE_DispatchMatch(Match, ""), "rejected personal prefixes cannot dispatch output")
		}
	}
}
Test("dynamic hotstrings: personal numeric prefixes reject every larger-word predecessor (dynamic-word-boundary)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_RejectPersonalInsideWordsBody))

_DynHSTest_BareDatesFollowWordStartBody() {
	Star := Chr(0x2605)
	for Name in ["dt", "date", "td"] {
		Trigger := Name . Star
		Match := _DynHSTest_WordFeed(Trigger, true)
		AssertTrue(IsObject(Match), "the bare date trigger fires at a known word start: " . Trigger)
		AssertEqual(Trigger, Match.Trigger, "the registration owns the bare spelling, without an @")
		AssertFalse(Match.InWord, "a bare date is a word-start trigger, not an in-word one")
		AssertTrue(HasMethod(Match.Replacement), "date output remains resolved at fire time")
		AssertFalse(IsObject(_DynHSTest_WordFeed(Trigger, false)), "an unknown buffer start refuses the bare trigger")
		for Left in [" ", "(", "'", "."]
			AssertTrue(IsObject(_DynHSTest_WordFeed(Left . Trigger, false)), "a boundary before the trigger admits it: '" . Left . "'")
		AssertFalse(IsObject(_DynHSTest_WordFeed("@" . Trigger)), "the retired @ spelling is not a date trigger: @" . Trigger)
	}
}
Test("dynamic hotstrings: bare date triggers follow the shared word-start rule and drop the @ vocabulary (dynamic-word-boundary)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_BareDatesFollowWordStartBody))

_DynHSTest_PersonalAtBoundaryBody() {
	for Trigger in _DynHSTest_PrivatePrefixes() {
		for Left in ["", " ", Chr(0x27), "!"] {
			Match := _DynHSTest_WordFeed(Left . Trigger)
			AssertTrue(IsObject(Match), "personal prefixes remain available at a genuine word boundary")
			AssertEqual(Trigger, Match.Trigger)
			AssertFalse(Match.InWord, "ordinary numeric registration never uses the in-word flag")
			AssertTrue(Match.IsPrivate, "personal registration retains its privacy marker")
		}
	}
	for Trigger in ["fr7612", "fr76 12"] {
		Match := _DynHSTest_WordFeed(Trigger)
		AssertTrue(IsObject(Match), "IBAN prefixes preserve their original case-insensitive admission")
		AssertFalse(Match.CaseSensitive)
	}
}
Test("dynamic hotstrings: personal prefixes keep genuine boundary positives and IBAN case behavior (dynamic-word-boundary)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_PersonalAtBoundaryBody))

_DynHSTest_PersonalUnknownBoundaryBody() {
	for Trigger in _DynHSTest_PrivatePrefixes() {
		Match := _DynHSTest_WordFeed(Trigger, false)
		AssertFalse(IsObject(Match), "a fresh buffer with unknown left context cannot authorize an ordinary personal prefix")
		AssertFalse(HSE_DispatchMatch(Match, ""))
	}
}
Test("dynamic hotstrings: unknown left context refuses ordinary personal prefixes (dynamic-word-boundary)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_PersonalUnknownBoundaryBody))





; =========================================
; =========================================
; ======= 5/ Replacements and gates =======
; =========================================
; =========================================

; The word-boundary tests above prove WHEN a candidate is admitted. These prove
; WHAT it expands to and that each feature switch owns its own registrations:
; a prefix that expanded to the wrong spelling, or a switch that gated the
; wrong family, would leave every admission test green.

_DynHSTest_ExpandsTo(Trigger) {
	Match := _DynHSTest_WordFeed(Trigger)
	AssertTrue(IsObject(Match), "the trigger '" . Trigger . "' must be admitted")
	return Match.Replacement.Call()
}

_DynHSTest_PhoneReplacementsBody() {
	Phone := "0612345678"
	International := "+33612345678"
	AssertEqual(Phone, _DynHSTest_ExpandsTo("06" . Chr(0x2605)), "the 2-digit trigger types the national number")
	AssertEqual(International, _DynHSTest_ExpandsTo("+3306"), "+33 and the first 2 digits type the international number")
	AssertEqual(Phone, _DynHSTest_ExpandsTo("0612"), "the 4-digit trigger types the national number")
	AssertEqual(International, _DynHSTest_ExpandsTo("+33612"), "+33 and digits 2 to 4 type the international number")
	AssertEqual(Phone, _DynHSTest_ExpandsTo("6123"), "digits 2 to 5 type the national number")
	AssertEqual("06 12 34 56 78", _DynHSTest_ExpandsTo("06 12"), "the spaced trigger types the spaced number")
}
Test("dynamic hotstrings: every phone trigger expands to its national, international or spaced number",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_PhoneReplacementsBody))

_DynHSTest_InternationalPhoneDropsOnlyTheTrunkZero() {
	AssertEqual("+33612345678", _DynHS_InternationalPhone("0612345678"), "a leading national 0 is dropped after +33")
	AssertEqual("+33712345678", _DynHS_InternationalPhone("712345678"), "a number without the trunk 0 keeps its first digit (macOS and Linux parity)")
	AssertEqual("+33", _DynHS_InternationalPhone(""), "an empty number yields the bare dial prefix without throwing")
}
Test("dynamic hotstrings: the +33 form drops only a leading 0, never another first digit",
	_DynHSTest_InternationalPhoneDropsOnlyTheTrunkZero)

_DynHSTest_InternationalPrefixReplaysCorpus() {
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\dynamic_hotstrings\prefix_vectors.json", "UTF-8"))
	Assert(Corpus["international_prefix_vectors"].Length >= 2, "the corpus must hold its international prefix vectors")
	for Vector in Corpus["international_prefix_vectors"]
		AssertEqual(Vector["expected"], _DynHS_InternationalPrefix(Vector["phone"], Vector["plain_count"]), Vector["id"])
}
Test("dynamic hotstrings: every international_prefix vector replays on the +33 trigger builder (HCM-007)",
	_DynHSTest_InternationalPrefixReplaysCorpus)

; A number stored without its trunk zero registered +33 and digits 2 to 4
; (+33123 for 612345678), skipping its first digit, where macOS and Linux
; register +336123. The registry is read directly: typed, +336123 is shadowed
; by the shorter +3361 star trigger of the same number on every driver.
_DynHSTest_IntlShortTriggerKeepsEveryDigitBody() {
	global HSE_StarSpecs
	Triggers := Map()
	for Spec in HSE_StarSpecs
		Triggers[Spec.Trigger] := Spec
	AssertTrue(Triggers.Has("+336123"), "+33 and the first three national digits are registered")
	AssertEqual("+33612345678", Triggers["+336123"].Replacement.Call(), "the +33 trigger types the international number")
	AssertFalse(Triggers.Has("+33123"), "no trigger skips the first digit of a number stored without its 0")
}
Test("dynamic hotstrings: the short +33 trigger of a number stored without its 0 keeps every digit (intl-short-trigger)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_IntlShortTriggerKeepsEveryDigitBody, [],
		Map("phone_number", "612345678", "phone_number_clean", "6 12 34 56 78",
			"social_security_number", "1 99 99 99 999 999 99", "iban", "FR76 1234 5678 9012 3456 789")))

; The first-boot example number (defaults.json) completes nothing while typed:
; « 6000 » became « 0600000000 » (maintainer report of 2026-12-06). Its explicit
; magic-key trigger stays, and a real number keeps every completion.
_DynHSTest_ExampleNumberCompletesNothingBody() {
	Defaults := PersonalInfoDefaultInfo()
	for Typed in ["6000", "600", "60000", "0600", "+3306", "+33600", "06 00", "1990", "2026", "75001"]
		AssertFalse(IsObject(_DynHSTest_WordFeed(Typed)), "the example number completes nothing on '" . Typed . "'")
	AssertEqual(Defaults["phone_number"], _DynHSTest_ExpandsTo("06" . Chr(0x2605)),
		"the explicit magic-key trigger of the example number stays")
}
Test("dynamic hotstrings: the first-boot example number registers no typing completion (example-phone)",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_ExampleNumberCompletesNothingBody, [],
		Map("phone_number", PersonalInfoDefaultInfo()["phone_number"],
			"phone_number_clean", PersonalInfoDefaultInfo()["phone_number_clean"],
			"social_security_number", "1 99 99 99 999 999 99", "iban", "FR76 1234 5678 9012 3456 789")))

_DynHSTest_SsnAndIbanReplacementsBody() {
	AssertEqual("199999999999999", _DynHSTest_ExpandsTo("19999"), "the raw SSN trigger types the SSN without spaces")
	AssertEqual("1 99 99 99 999 999 99", _DynHSTest_ExpandsTo("1 99 99"), "the spaced SSN trigger types the SSN with spaces")
	AssertEqual("FR76123456789012345" . "6789", _DynHSTest_ExpandsTo("FR7612"), "the raw IBAN trigger types the IBAN without spaces")
	AssertEqual("FR76 1234 5678 9012 3456 789", _DynHSTest_ExpandsTo("FR76 12"), "the spaced IBAN trigger types the IBAN with spaces")
}
Test("dynamic hotstrings: SSN and IBAN triggers expand to the spaced or unspaced identifier they spell",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_SsnAndIbanReplacementsBody))

_DynHSTest_DateReplacementsBody() {
	Star := Chr(0x2605)
	AssertEqual(FormatTime(, "dd/MM/yyyy"), _DynHSTest_ExpandsTo("dt" . Star), "dt expands to the short French date")
	AssertEqual(FormatTime(, "yyyy_MM_dd"), _DynHSTest_ExpandsTo("td" . Star), "td expands to the ISO date")
	AssertEqual(4, StrSplit(_DynHSTest_ExpandsTo("date" . Star), " ").Length, "date expands to the long French date")
}
Test("dynamic hotstrings: the three date triggers resolve through their own formatter",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_DateReplacementsBody))

_DynHSTest_DatePrivacyBody() {
	Star := Chr(0x2605)
	for Trigger in ["dt" . Star, "td" . Star, "date" . Star]
		AssertFalse(_DynHSTest_WordFeed(Trigger).IsPrivate, "a date is not a secret and keeps its trigger loggable")
	for Trigger in _DynHSTest_PrivatePrefixes()
		AssertTrue(_DynHSTest_WordFeed(Trigger).IsPrivate, "a personal prefix is the secret itself and must be marked private")
}
Test("dynamic hotstrings: only the personal prefixes carry the privacy marker",
	(*) => _DynHSTest_WithWordRegistry(_DynHSTest_DatePrivacyBody))

_DynHSTest_GateRefusesBody(Triggers) {
	for Trigger in Triggers
		AssertFalse(IsObject(_DynHSTest_WordFeed(Trigger)), "a switched-off family must register nothing for '" . Trigger . "'")
}

_DynHSTest_GatesOwnTheirFamilies() {
	Star := Chr(0x2605)
	Families := [
		Map("name", "date_fr", "off", ["dt" . Star], "on", ["td" . Star, "date" . Star, "0612"]),
		Map("name", "date_long_fr", "off", ["date" . Star], "on", ["dt" . Star, "td" . Star]),
		Map("name", "date", "off", ["td" . Star], "on", ["dt" . Star, "date" . Star]),
		Map("name", "phone_prefixes", "off", ["06" . Star, "+3306", "0612", "6123", "06 12"], "on", ["19999", "FR7612"]),
		Map("name", "ssn_prefixes", "off", ["19999", "1 99 99"], "on", ["0612", "FR7612"]),
		Map("name", "iban_prefixes", "off", ["FR7612", "FR76 12"], "on", ["0612", "19999"])
	]
	for Family in Families {
		Off := Family["off"]
		On := Family["on"]
		_DynHSTest_WithWordRegistry(() => _DynHSTest_GateRefusesBody(Off), [Family["name"]])
		_DynHSTest_WithWordRegistry(() => _DynHSTest_GateAdmitsBody(On), [Family["name"]])
	}
}
Test("dynamic hotstrings: each feature switch removes exactly its own family",
	_DynHSTest_GatesOwnTheirFamilies)

_DynHSTest_GateAdmitsBody(Triggers) {
	for Trigger in Triggers
		AssertTrue(IsObject(_DynHSTest_WordFeed(Trigger)), "a sibling family must stay registered for '" . Trigger . "'")
}






; ==================================================
; ==================================================
; ======= 6/ The corpus through registration =======
; ==================================================
; ==================================================

; The corpus consumer proves CountDynamicSection, the menu's hand-written count.
; This proves the registrations themselves: the menu must announce as many
; triggers as actually fire (PAR-63). Each family registers alone, so the registry
; size is its count. The corpus gives an SSN or IBAN as it is stored: a value with
; no spaces has one trigger, because its spaced trigger IS the raw one and is not
; registered twice.
_DynHSTest_CorpusFamilyCount(Vector, Family, Key) {
	global HSE_StarSpecs
	AllFamilies := ["date_fr", "date_long_fr", "date", "phone_prefixes", "ssn_prefixes", "iban_prefixes"]
	Disabled := []
	for Name in AllFamilies
		if Name != Family
			Disabled.Push(Name)
	Personal := Map("phone_number", Vector["phone"], "phone_number_clean", Vector["fphone"],
		"social_security_number", Vector["ssn"],
		"iban", Vector["iban"])
	Count := -1
	Read() {
		Count := HSE_StarSpecs.Length
	}
	_DynHSTest_WithWordRegistry(Read, Disabled, Personal)
	AssertEqual(Vector["expected"][Key], Count, Vector["id"] . ": registered " . Key)
}

_DynHSTest_CorpusMatchesRegistration() {
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\dynamic_hotstrings\prefix_vectors.json", "UTF-8"))
	Assert(Corpus["prefix_count_vectors"].Length >= 15, "the corpus must hold its vectors")
	for Vector in Corpus["prefix_count_vectors"] {
		_DynHSTest_CorpusFamilyCount(Vector, "phone_prefixes", "phoneprefixes")
		_DynHSTest_CorpusFamilyCount(Vector, "ssn_prefixes", "ssnprefixes")
		_DynHSTest_CorpusFamilyCount(Vector, "iban_prefixes", "ibanprefixes")
	}
}
Test("dynamic hotstrings: every prefix vector registers exactly the triggers it counts (PAR-63)",
	_DynHSTest_CorpusMatchesRegistration)

_DynHSTest_CorpusSpacedPrefixFires() {
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\dynamic_hotstrings\prefix_vectors.json", "UTF-8"))
	for Vector in Corpus["spaced_prefix_vectors"]
		AssertEqual(Vector["expected"], SpacedPrefix(Vector["spaced"], Vector["raw_count"]), Vector["id"])
}
Test("dynamic hotstrings: every spaced_prefix vector replays on the trigger builder (PAR-63)",
	_DynHSTest_CorpusSpacedPrefixFires)

_DynHSTest_LongDateNamesEveryMonthAndDay() {
	; Each month's first day, on a calendar checked by hand: the weekday arithmetic
	; and both name tables, which the shape test above cannot see.
	Vectors := Map("20260101", "jeudi 1 janvier 2026", "20260201", "dimanche 1 février 2026",
		"20260301", "dimanche 1 mars 2026", "20260401", "mercredi 1 avril 2026",
		"20260501", "vendredi 1 mai 2026", "20260601", "lundi 1 juin 2026",
		"20260701", "mercredi 1 juillet 2026", "20260801", "samedi 1 août 2026",
		"20260901", "mardi 1 septembre 2026", "20261001", "jeudi 1 octobre 2026",
		"20261101", "dimanche 1 novembre 2026", "20261201", "mardi 1 décembre 2026")
	for Instant, Expected in Vectors
		AssertEqual(Expected, _DateLongFrWithClock(_DynHSTest_ClockSequence([Instant . "120000"])))
}
Test("dynamic hotstrings: the long French date names every month and weekday (PAR-63)",
	_DynHSTest_LongDateNamesEveryMonthAndDay)





; ======================================
; ======================================
; ======= 7/ Activation delay ==========
; ======================================
; ======================================

; The delay every built-in dynamic expansion registers with. No category TOML
; backs it, so only the user's tray override can replace the shared default.
_DynHSTest_DelayDefault() {
	global _SharedDir, _HotstringsOverrides
	Shared := ParseTomlFile(_SharedDir . "\hotstrings\data\catalogue\defaults.toml")["delays"]["dynamichotstrings_sec"]
	Saved := _HotstringsOverrides.Has("dynamichotstrings") ? _HotstringsOverrides["dynamichotstrings"] : ""
	try {
		if (Saved != "")
			_HotstringsOverrides.Delete("dynamichotstrings")
		HotstringsResolveBumpGen()
		AssertEqual(Float(Shared), _DynamicHotstringDelay(), "no override means the shared defaults.toml delay")
	} finally {
		if (Saved != "")
			_HotstringsOverrides["dynamichotstrings"] := Saved
		HotstringsResolveBumpGen()
	}
}
Test("dynamic hotstrings: the activation delay defaults to the shared dynamichotstrings_sec (dynamic-delay)",
	_DynHSTest_DelayDefault)

_DynHSTest_DelayOverride() {
	global _HotstringsOverrides
	Saved := _HotstringsOverrides.Has("dynamichotstrings") ? _HotstringsOverrides["dynamichotstrings"] : ""
	try {
		_HotstringsOverrides["dynamichotstrings"] := { Delay: 0.6, Color: "", ShowTooltip: "", Priority: "",
			Sections: Map() }
		HotstringsResolveBumpGen()
		AssertEqual(0.6, _DynamicHotstringDelay(), "the user's category override wins")
	} finally {
		if (Saved != "")
			_HotstringsOverrides["dynamichotstrings"] := Saved
		else
			_HotstringsOverrides.Delete("dynamichotstrings")
		HotstringsResolveBumpGen()
	}
}
Test("dynamic hotstrings: a category delay override replaces the shared default (dynamic-delay)",
	_DynHSTest_DelayOverride)
