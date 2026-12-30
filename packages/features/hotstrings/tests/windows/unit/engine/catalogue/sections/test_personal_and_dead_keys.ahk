; tests/unit/hotstrings/engine/catalogue/sections/test_personal_and_dead_keys.ahk

; ==============================================================================
; MODULE: Personal Tags, the « ê » Key and the Dates
; DESCRIPTION:
; Which text is a personal tag and what its preview shows, when « ê » followed
; by a key becomes a symbol, and every number or date hotstring with the
; options it is registered with.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Personal tags =======
; ================================
; ================================

_PDK_Tags() {
	for Text, Letter in Map("a", 1, "É", 1, "1", 0, "@", 0, " ", 0, "", 0)
		AssertEqual(Letter, _PIPreviewIsTagChar(Text), "« " . Text . " »")
	for Text, Upper in Map("A", 1, "É", 1, "a", 0, "é", 0, "1", 0, "", 0) {
		AssertEqual(Upper, PersonalInfoTagLetterIsUpper(Text) ? 1 : 0, "« " . Text . " »")
		AssertExact(Upper ? "NOM É" : "Nom é", PersonalInfoTagCasedValue(Text, "Nom é"))
	}
	for Text, Tag in Map("@np", "np", "x @tél", "tél", "a@b@c", "c", "@", "", "np", "", "", "", "@n1", "", "@ n", "", "x@", "", "@N", "N", "@abcdefghijkl", "abcdefghijkl", "@abcdefghijklm", "", "z", "")
		AssertExact(Tag, _PIPreviewTrailingTag(Text), "« " . Text . " »")
}
Test("personal tags: a tag is « @ » and at most twelve letters (personal-and-dead-keys)", _PDK_Tags)

_PDK_Preview() {
	global PersonalInformation, PersonalInformationLetters
	Saved := [IsSet(PersonalInformation) ? [PersonalInformation] : [], IsSet(PersonalInformationLetters) ? [PersonalInformationLetters] : []]
	Fields(Tag) => _HUI_Join(_PIPreviewFieldsForTag(Tag), " ")
	Shown(Args*) => _HUI_With([[PersonalInfoMaskForPreview, (Value, Field) => Field . ":" . Value]], () => _PIPreviewMaskedText(Args*))
	try {
		PersonalInformationLetters := Map("n", "name", "p", "first", "b", "x", "i", "x", "c", "x")
		for Tag, Expected in Map("np", "name first", "NP", "name first", "n", "name", "nz", "", "", "", "bic", "bic", "CC", "credit_card", "cb", "credit_card", "iban", "iban", "RIB", "iban",
			"ss", "social_security_number", "tel", "phone_number", "tél", "phone_number", "tele", "")
			AssertExact(Expected, Fields(Tag), Tag)
		PersonalInformation := Map("name", "Nom", "first", "Jo")
		AssertExact("name:Bo", Shown(["name"], ["Bo"]), "the values of the moment the tag was typed, not the present ones")
		AssertExact("gone:1 " . Chr(0x21E5) . " name:2", Shown(["gone", "name"], ["1", "2"]))
		for Asked in ["name", 0]
			AssertExact("", Shown(Asked, ["1"]), "no fields " . A_Index)
		AssertExact("", Shown([], []))
		for Values in [[], ["1"], ["1", "2", "3"], "12", ["1", ""], [1, "2"]]
			AssertExact("", Shown(["gone", "name"], Values), "values " . A_Index)
		PersonalInformationLetters := unset
		AssertExact("iban", Fields("iban"))
		AssertExact("", Fields("np"), "no letter names a field before the user's file is read")
	} finally {
		PersonalInformation := Saved[1].Length ? Saved[1][1] : unset
		PersonalInformationLetters := Saved[2].Length ? Saved[2][1] : unset
	}
}
Test("personal tags: the preview shows every field of a tag or nothing (personal-and-dead-keys)", _PDK_Preview)

_PDK_Scope() {
	global HSE_PersonalOnly
	Saved := HSE_PersonalOnly, Calls := []
	Publish(Value) => _HUI_With([[HSE_AdvanceRuntimeDecisionGeneration, () => Calls.Push(HSE_PersonalOnly)]], () => HotstringScopePublish(Value))
	try {
		HSE_PersonalOnly := false
		Publish(false), Publish(true), Publish(true), Publish(false)
		AssertExact("1 0", _HUI_Join(Calls, " "), "the previews are retired once for each change")
	} finally HSE_PersonalOnly := Saved
	Listed(List, Platform, App) => List == App . Platform
	Personal(Off, Own) => _HUI_With([[GameChat_AppListed, Listed]], () => HotstringAppPersonalOnly(Off, Own, "w", "x"))
	for Row in [["", "xw", 1], ["xw", "xw", 0], ["xw", "", 0], ["", "", 0]]
		AssertEqual(Row[3], Personal(Row[1], Row[2]), "lists " . A_Index)
	for Row in [[{}, 0], [{ PersonalSource: 0 }, 1], [{ IsPrivate: 1 }, 1], [{ IsPrivate: 0 }, 0], [{ Category: "Personal" }, 1], [{ Category: "rolls" }, 0], [{ IsPrivate: 0, Category: "personal" }, 1]]
		AssertEqual(Row[2], HotstringSpecIsPersonal(Row[1]) ? 1 : 0, "entry " . A_Index)
}
Test("personal only: a window change retires the previews of the other one (personal-and-dead-keys)", _PDK_Scope)





; ================================
; ================================
; ======= 2/ The « ê » key =======
; ================================
; ================================

_PDK_DeadKey() {
	global ScriptInformation, HSE_Buffer, HSE_StartIsWordBoundary
	Saved := ScriptInformation, SavedBuffer := HSE_Buffer, SavedBoundary := HSE_StartIsWordBoundary
	; Before « ê », the key, too late, sent; then what is asked of the engine.
	Try_(Before, Key, Late := 0, Sent := 1, Prepare*) {
		Calls := [], HSE_Buffer := Before . "ê" . Key
		Fakes := [[IsTimeActivationExpired, (Last, Delay) => (Calls.Push(Last . Delay), Late)], [SendNewResult, _HUI_Note(Calls, "send", Sent)]]
		Found := _HUI_With(Fakes, () => ShouldActivateDeadkey("ê" . Key, "★", 3, Prepare*))
		return (Found.HasOwnProp("Prepared") ? "p" . Found.Prepared . " " : "") . Found.Ok . Found.Bs . Found.Ins . " " . _HUI_Join(Calls, " ")
	}
	Send := " ê3 send:{BackSpace 2}{Text}★|0|1|1"
	try {
		HSE_StartIsWordBoundary := false
		ScriptInformation := Map("MagicKey", "j")
		for Row in [[" ", "x", 1], ["1", "x", 1], ["★", "x", 1], ["m", "x", 0], ["M", "c", 0], ["", "x", 0], ["j", "x", 0], ["n", "c", 1], ["N", "c", 1], ["n", "C", 0], ["n", "x", 0], ["nn", "c", 1], ["le m", "m", 0], ["😀", "m", 1]] {
			Told := "« " . Row[1] . "ê" . Row[2] . " »"
			AssertExact(Row[3] ? "12★" . Send : "p0 00 ê3", Try_(Row[1], Row[2]), Told)
			AssertExact(Row[3] ? "p1 12★ ê3" : "p1 00 ê3", Try_(Row[1], Row[2], 0, 1, true), Told . " prepared")
			AssertExact(Row[3] ? "00" . Send : "p0 00 ê3", Try_(Row[1], Row[2], 0, 0), Told . " not sent")
			AssertExact("p0 00 ê3", Try_(Row[1], Row[2], 1), Told . " typed too slowly")
		}
		ScriptInformation := Map("MagicKey", "n")
		AssertExact("12★" . Send, Try_("n", "c"))
		ScriptInformation := Map("MagicKey", "]")
		AssertExact("p0 00 ê3", Try_("]", "x"))
		ScriptInformation := Map()
		AssertExact("p0 00 ê3", Try_("★", "x"), "the usual magic key")
		AssertExact("12★" . Send, Try_("]", "x"))
		HSE_StartIsWordBoundary := true
		AssertExact("12★" . Send, Try_("", "x"), "the first word of a line")
		HSE_Buffer := "été"
		Found := _HUI_With([], () => ShouldActivateDeadkey("êx", "★", 3))
		AssertExact("00", Found.Ok . Found.Bs . Found.Ins, "keys the screen does not end with")
	} finally {
		ScriptInformation := Saved, HSE_Buffer := SavedBuffer, HSE_StartIsWordBoundary := SavedBoundary
	}
	Calls := []
	Make(Flags, Trigger, Action, Options) => (Calls.Push(Flags . " " . Trigger . " " . _RGC_Options(Options)), Calls.Push(Action))
	_HUI_With([[CreateRawCallbackHotstring, Make]], () => CreateDeadkeyHotstring("x", "★", 3))
	AssertExact("*?C êx (Category=distancesreduction,Section=dead_key_e_circumflex,SupportsPreparation=1,TimeActivationSeconds=3)", Calls[1])
	Asked := []
	_HUI_With([[ShouldActivateDeadkey, _HUI_Note(Asked, "ask")]], () => (Calls[2].Call(), Calls[2].Call(" ", true)))
	AssertExact("ask:êx|★|3|0 ask:êx|★|3|1", _HUI_Join(Asked, " "))
}
Test("the « ê » key: it writes a symbol at the start of a word only (personal-and-dead-keys)", _PDK_DeadKey)

; Without the layout emulation the letters typed never reach the ring of sent
; characters: it still holds what the last expansion wrote.
_PDK_DeadKeyWithoutEmulation() {
	global HSE_Buffer, _LSC_RING, _LSC_CURSOR, _LSC_LEN
	Saved := [HSE_Buffer, _LSC_RING.Clone(), _LSC_CURSOR, _LSC_LEN]
	try {
		_LSCResetFrom(["é", " "])
		_LSCPush(" ")
		HSE_Buffer := "Thé mêm"
		Sent := []
		Found := _HUI_With([[IsTimeActivationExpired, (*) => 0], [SendNewResult, _HUI_Note(Sent, "send", 1)]],
			() => ShouldActivateDeadkey("êm", "✅", 3))
		AssertExact("0 ", Found.Ok . " " . _HUI_Join(Sent), "« même » stays as typed after an expansion")
	} finally {
		HSE_Buffer := Saved[1], _LSC_RING := Saved[2], _LSC_CURSOR := Saved[3], _LSC_LEN := Saved[4]
	}
}
Test("the « ê » key: « même » keeps its letters while no layout is emulated (personal-and-dead-keys)", _PDK_DeadKeyWithoutEmulation)





; ====================================
; ====================================
; ======= 3/ Numbers and dates =======
; ====================================
; ====================================

; What is registered for these four values: flags, trigger, what it types; a
; value is private and « ! » marks one that is not.
_PDK_Dynamic(Phone, Spaced, Social, Bank, Families) {
	global PersonalInformation, ScriptInformation
	Saved := IsSet(PersonalInformation) ? [PersonalInformation] : [], SavedInfo := ScriptInformation, Calls := []
	Dates := Map(_DateShortFr, "short", _DateLongFr, "long", _DateIso, "iso")
	Make(Flags, Trigger, Output, Options) {
		Private := Options.Get("IsPrivate", 0)
		AssertExact("(Category=dynamichotstrings,FinalResult=1," . (Private ? "IsPrivate=1," : "") . "TimeActivationSeconds=1.5)", _RGC_Options(Options))
		Calls.Push((Private ? "" : "!") . Flags . " " . Trigger . ">" . (Dates.Has(Output) ? Dates[Output] : Output.Call()))
	}
	Switches := []
	for Family in ["date_fr", "date_long_fr", "date", "phone_prefixes", "ssn_prefixes", "iban_prefixes"]
		Switches.Push((InStr(" " . Families . " ", " " . Family . " ") ? "" : "!") . "dynamic." . Family)
	try {
		PersonalInformation := Map("phone_number", Phone, "phone_number_clean", Spaced, "social_security_number", Social, "iban", Bank), ScriptInformation := Map("MagicKey", "j")
		_RGC_With(Switches, _DynHS_RegisterAll, [CreateHotstring, Make], [_DynamicHotstringDelay, () => 1.5])
	} finally PersonalInformation := Saved.Length ? Saved[1] : unset, ScriptInformation := SavedInfo
	return _HUI_Join(Calls, "; ")
}

_PDK_Numbers() {
	Dates := "!* dtj>short; !* datej>long; !* tdj>iso"
	Phone := "*C 06j>0612345678; *C +3306>+33612345678; *C 0612>0612345678; *C +33612>+33612345678; *C 6123>0612345678; *C 06 12>06 12 34 56 78"
	Social := "*C 19999>199999999; *C 1 99 99>1 99 99 99 99", Bank := "* FR7612>FR7612345; * FR76 12>FR76 1234 5"
	Of(Families) => _PDK_Dynamic("0612345678", "06 12 34 56 78", "1 99 99 99 99", "FR76 1234 5", Families)
	AssertExact(Dates . "; " . Phone . "; " . Social . "; " . Bank, Of("date_fr date_long_fr date phone_prefixes ssn_prefixes iban_prefixes"), "in this order")
	for Family, Expected in Map("date_fr", "!* dtj>short", "date_long_fr", "!* datej>long", "date", "!* tdj>iso", "phone_prefixes", Phone, "ssn_prefixes", Social, "iban_prefixes", Bank, "", "")
		AssertExact(Expected, Of(Family), Family)
	Numbers(Phone, Spaced, Social, Bank) => _PDK_Dynamic(Phone, Spaced, Social, Bank, "phone_prefixes ssn_prefixes iban_prefixes")
	NoBreak := Chr(0xA0), Narrow := Chr(0x202F)
	for Row in [[["6", "", "", ""], ""], [["61", "", "", ""], "*C 61j>61; *C +3361>+3361"], [["612", "", "", ""], "*C 61j>612; *C +3361>+33612"],
		[["6123", "", "", ""], "*C 61j>6123; *C +3361>+336123; *C 6123>6123; *C +336123>+336123"], [["61234", "", "", ""], "*C 61j>61234; *C +3361>+3361234; *C 6123>61234; *C +336123>+3361234"],
		[["612345", "", "", ""], "*C 61j>612345; *C +3361>+33612345; *C 6123>612345; *C +336123>+33612345; *C 1234>612345"],
		[["", "06 1", "", ""], ""], [["", "06 12", "", ""], "*C 06 12>06 12"], [["0600000000", "06 00 00 00 00", "", ""], "*C 06j>0600000000"],
		[["", "", "1234", ""], ""], [["", "", "12 34 5", ""], "*C 12345>12345; *C 12 34 5>12 34 5"], [["", "", "12345", ""], "*C 12345>12345"],
		[["", "", "1" . NoBreak . "2" . Narrow . "3 4`t5", ""], "*C 12345>12345; *C 1" . NoBreak . "2" . Narrow . "3 4`t5>1" . NoBreak . "2" . Narrow . "3 4`t5"],
		[["", "", "", "FR 123"], ""], [["", "", "", "FR 1234"], "* FR1234>FR1234; * FR 1234>FR 1234"], [["", "", "", "FR1234"], "* FR1234>FR1234"],
		[["", "", "", "F" . NoBreak . "R" . Narrow . "1234"], "* FR1234>FR1234; * F" . NoBreak . "R" . Narrow . "1234>F" . NoBreak . "R" . Narrow . "1234"]]
		AssertExact(Row[2], Numbers(Row[1]*), "values " . A_Index)
}
Test("numbers and dates: each one is typed from its first digits (personal-and-dead-keys)", _PDK_Numbers)

_PDK_Helpers() {
	AssertEqual("1 0 1 0 1", _DynHS_CompletesPhone("0612345678") . " " . _DynHS_CompletesPhone(PersonalInfoDefaultInfo()["phone_number"]) . " "
		. _DynHS_CompletesPhone(PersonalInfoDefaultInfo()["phone_number"], "phone_number_clean") . " " . _DynHS_CompletesPhone(PersonalInfoDefaultInfo()["phone_number_clean"], "phone_number_clean")
		. " " . _DynHS_CompletesPhone(""))
	for Row in [["12 34", 3, "12 3"], ["12 34", 2, "12"], ["12 34", 9, "12 34"], ["", 2, ""], ["a" . Chr(0xA0) . "b" . Chr(0x202F) . "c", 3, "a" . Chr(0xA0) . "b" . Chr(0x202F) . "c"], ["a`tb", 2, "a`tb"]]
		AssertExact(Row[3], SpacedPrefix(Row[1], Row[2]), "prefix " . A_Index)
	for Day, Text in Map("20260101", "jeudi 1 janvier 2026", "20260228", "samedi 28 février 2026", "20240229", "jeudi 29 février 2024", "20260301", "dimanche 1 mars 2026", "20000101", "samedi 1 janvier 2000", "20000301", "mercredi 1 mars 2000",
		"19000301", "jeudi 1 mars 1900", "20260412", "dimanche 12 avril 2026", "20260504", "lundi 4 mai 2026", "20260609", "mardi 9 juin 2026", "20260715", "mercredi 15 juillet 2026",
		"20260807", "vendredi 7 août 2026", "20260930", "mercredi 30 septembre 2026", "20261010", "samedi 10 octobre 2026", "20261111", "mercredi 11 novembre 2026", "20261231", "jeudi 31 décembre 2026")
		AssertExact(Text, _DateLongFrWithClock(((Value) => Value).Bind(Day . "120000")), Day)
	Override := { HasOverride: false, Delay: 9 }, Asked := []
	Delay() => _HUI_With([[HotstringsResolve, (Args*) => (Asked.Push(_HUI_Join(Args)), Override)]], _DynamicHotstringDelay)
	AssertEqual(DYN_HOTSTRINGS_DEFAULT_DELAY, Delay())
	Override.HasOverride := true
	AssertExact("9 dynamichotstrings|", Delay() . " " . Asked[1])
}
Test("numbers and dates: a date is written in full, whatever the day (personal-and-dead-keys)", _PDK_Helpers)
