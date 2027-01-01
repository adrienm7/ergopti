; tests/unit/hotstrings/engine/expander/test_quick_answers.ahk

; ==============================================================================
; MODULE: Quick Answers
; DESCRIPTION:
; The port of the quick answers (hotstrings/engine/expander/quick_answers.ahk)
; replays every shared question, written and drawn, which macOS and Linux replay too.
; ==============================================================================

#Requires AutoHotkey v2.0

_QuickAnswer_Asked(Rule, Language, Typed) => Rule(Typed, Language == "fr", QuickAnswers_Prepared(Language))

_QuickAnswer_File(Name) {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\" . Name, "UTF-8"))
}

_QuickAnswer_Corpus(Name) => _QuickAnswer_File(Name)["vectors"]

TestQuickAnswer_Cases() {
	Vectors := _QuickAnswer_Corpus("quick_answers.cases.json")
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		Expected := Vector["expected"] is String ? Vector["expected"] : ""
		AssertEqual(Expected, _QuickAnswer_Asked(QuickAnswers_Of, Vector["language"], Vector["typed"]), Vector["typed"])
	}
}

TestQuickAnswer_Orders() {
	Vectors := _QuickAnswer_Corpus("_generated\quick_answers_random.cases.json")
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		for Typed in Vector["typed"]
			AssertEqual(Vector["expected"], _QuickAnswer_Asked(QuickAnswers_Of, Vector["language"], Typed), Typed)
	}
}

TestQuickAnswer_Written() {
	AssertEqual(" 10000 m", _QuickAnswer_Asked(QuickAnswers_Written, "fr", "10 km en m ="))
	AssertEqual("10000 m", _QuickAnswer_Asked(QuickAnswers_Written, "fr", "10 km en m="))
	AssertEqual("", _QuickAnswer_Asked(QuickAnswers_Written, "fr", "10 km ="))
}

TestQuickAnswer_Currencies() {
	global _QuickPrepared, _QuickRates
	SavedPrepared := _QuickPrepared, SavedRates := _QuickRates
	_QuickPrepared := Map()
	; Rates that never change, whatever ships.
	_QuickRates := Map("source", "ECB", "day", "2026-12-31", "rates", Map("EUR", 1, "USD", 2, "GBP", 0.5, "JPY", 160,
		"CHF", 1, "IDR", 20000, "SEK", 10, "NOK", 11, "CNY", 8, "CAD", 1.6))
	try
		_QuickAnswer_EachCurrency()
	finally {
		_QuickPrepared := SavedPrepared
		_QuickRates := SavedRates
	}
}

_QuickAnswer_EachCurrency() {
	Vectors := _QuickAnswer_Corpus("quick_currencies.cases.json")
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		Answer := QuickAnswers_Of(Vector["typed"], Vector["language"] == "fr",
			QuickAnswers_Prepared(Vector["language"], "currencies"), &Shown)
		AssertEqual(Vector["expected"] is String ? Vector["expected"] : "", Answer, Vector["typed"])
		AssertEqual(Vector.Get("shown", ""), Shown, Vector["typed"])
	}
}

; The clock of the cases about the hour, which never moves.
_QuickAnswer_FixedClock(Data) {
	Now := DateDiff(RegExReplace(Data["now"], "\D") . "00", "19700101000000", "Minutes")
	Zone := _Quick_Data("places.json")["zones"][Data["here"]]
	; The first parameter of a method is the clock itself.
	return { Now: (*) => Now, OffsetAt: (_, Instant) => _QuickZone_OffsetAt(Zone, Instant) }
}

TestQuickAnswer_Times() {
	Data := _QuickAnswer_File("quick_times.cases.json"), Vectors := Data["vectors"]
	Clock := _QuickAnswer_FixedClock(Data)
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		Answer := QuickAnswers_Of(Vector["typed"], Vector["language"] == "fr",
			QuickAnswers_Prepared(Vector["language"], "times"), &Shown, Clock)
		AssertEqual(Vector["expected"] is String ? Vector["expected"] : "", Answer, Vector["typed"])
		AssertEqual(Vector.Get("shown", ""), Shown, Vector["typed"])
	}
}

TestQuickAnswer_TimeOrders() {
	Clock := _QuickAnswer_FixedClock(_QuickAnswer_File("quick_times.cases.json"))
	Vectors := _QuickAnswer_Corpus("_generated\quick_times_random.cases.json")
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		for Typed in Vector["typed"]
			AssertEqual(Vector["expected"], QuickAnswers_Of(Typed, Vector["language"] == "fr",
				QuickAnswers_Prepared(Vector["language"], "times"), , Clock), Typed)
	}
}

TestQuickAnswer_Dates() {
	Data := _QuickAnswer_File("quick_dates.cases.json"), Vectors := Data["vectors"]
	Clock := _QuickAnswer_FixedClock(Data)
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		Answer := QuickAnswers_Of(Vector["typed"], Vector["language"] == "fr",
			QuickAnswers_Prepared(Vector["language"], "dates"), &Shown, Clock)
		AssertEqual(Vector["expected"] is String ? Vector["expected"] : "", Answer, Vector["typed"])
		AssertEqual(Vector.Get("shown", ""), Shown, Vector["typed"])
	}
}

TestQuickAnswer_DateOrders() {
	Clock := _QuickAnswer_FixedClock(_QuickAnswer_File("quick_dates.cases.json"))
	Vectors := _QuickAnswer_Corpus("_generated\quick_dates_random.cases.json")
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		for Typed in Vector["typed"]
			AssertEqual(Vector["expected"], QuickAnswers_Of(Typed, Vector["language"] == "fr",
				QuickAnswers_Prepared(Vector["language"], "dates"), , Clock), Typed)
	}
}

TestQuickAnswer_HoldsDate() {
	for Typed in ["25/12/2027 - 01/03/2027 =", "2027-12-25 - today =", "25.12.2027 ="]
		AssertTrue(QuickAnswers_HoldsDate(Typed), Typed)
	for Typed in ["25/12 =", "1/2 + 1/4 =", "12,5 × 4 ="]
		AssertFalse(QuickAnswers_HoldsDate(Typed), Typed)
}

; Each draw gives the largest number it may.
class _QuickAnswer_LargestDraw {
	static Draw(Most) => Most
}

TestQuickAnswer_Numbers() {
	Vectors := _QuickAnswer_File("quick_numbers.cases.json")["vectors"]
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		Answer := QuickAnswers_Of(Vector["typed"], Vector["language"] == "fr",
			QuickAnswers_Prepared(Vector["language"], "numbers"), &Shown, _QuickAnswer_LargestDraw)
		AssertEqual(Vector["expected"] is String ? Vector["expected"] : "", Answer, Vector["typed"])
		AssertEqual(Vector.Get("shown", ""), Shown, Vector["typed"])
	}
}

TestQuickAnswer_NumberOrders() {
	Vectors := _QuickAnswer_Corpus("_generated\quick_numbers_random.cases.json")
	AssertTrue(Vectors.Length > 0, "the file holds questions")
	for Vector in Vectors {
		for Typed in Vector["typed"]
			AssertEqual(Vector["expected"], QuickAnswers_Of(Typed, Vector["language"] == "fr",
				QuickAnswers_Prepared(Vector["language"], "numbers")), Typed)
	}
}

TestQuickAnswer_Draws() {
	Prepared := QuickAnswers_Prepared("en", "numbers"), Seen := Map()
	loop 200 {
		Drawn := Integer(QuickAnswers_Of("random number between 3 and 7 =", false, Prepared))
		AssertTrue(Drawn >= 3 && Drawn <= 7, "a whole number from 3 to 7")
		Seen[Drawn] := true
	}
	AssertEqual(5, Seen.Count, "each number of the range comes")
}

TestQuickAnswer_Zones() {
	Proof := _QuickAnswer_File("zone_offsets.cases.json"), Zones := _Quick_Data("places.json")["zones"]
	AssertTrue(Proof["offsets"].Count > 0, "the file holds zones")
	for Name, Offsets in Proof["offsets"] {
		for Offset in Offsets
			AssertEqual(Offset, _QuickZone_OffsetAt(Zones[Name], Proof["instants"][A_Index]), Name . " " . A_Index)
	}
}

TestQuickAnswer_Clock() {
	Now := _QuickClock.Now()
	AssertTrue(Abs(DateDiff(A_NowUTC, "19700101000000", "Minutes") - Now) <= 1, "it is now")
	AssertEqual(NativeTimeZoneOffsetMinutesEast(), _QuickClock.OffsetAt(Now))
}

TestQuickAnswer_Variant() {
	Prepared := QuickAnswers_Prepared("en")
	QuickAnswers_Of("1 gallon in liters =", false, Prepared, &Variant)
	AssertEqual("US", Variant, "a gallon has another size elsewhere")
	QuickAnswers_Of("1 imperial gallon in liters =", false, Prepared, &Variant)
	AssertEqual("", Variant)
}

TestQuickAnswer_UnknownLanguage() {
	AssertEqual("6.21371 mi", _QuickAnswer_Asked(QuickAnswers_Of, "xx", "10 km to miles ="))
	AssertEqual("10000 m", _QuickAnswer_Asked(QuickAnswers_Of, "fr-CA", "combien font 10 km en m ="), "a variant reads its language")
}

Test("(quick-answers) the shared cases", TestQuickAnswer_Cases)
Test("(quick-answers) one answer in every order of the parts", TestQuickAnswer_Orders)
Test("(quick-answers) what is typed keeps the space before « = »", TestQuickAnswer_Written)
Test("(quick-answers) the currencies, at fixed rates", TestQuickAnswer_Currencies)
Test("(quick-answers) the hour somewhere else, at a fixed one", TestQuickAnswer_Times)
Test("(quick-answers) one hour in every order of the parts", TestQuickAnswer_TimeOrders)
Test("(quick-answers) a day, at a fixed one", TestQuickAnswer_Dates)
Test("(quick-answers) one day in every order of the parts", TestQuickAnswer_DateOrders)
Test("(quick-answers) a date typed with its year is asked before a sum", TestQuickAnswer_HoldsDate)
Test("(quick-answers) a number, each draw the largest", TestQuickAnswer_Numbers)
Test("(quick-answers) one number in every order of the parts", TestQuickAnswer_NumberOrders)
Test("(quick-answers) a draw stays in its range and changes", TestQuickAnswer_Draws)
Test("(quick-answers) the offset of each zone, year after year", TestQuickAnswer_Zones)
Test("(quick-answers) the clock of the computer", TestQuickAnswer_Clock)
Test("(quick-answers) an American unit is told", TestQuickAnswer_Variant)
Test("(quick-answers) a language without words is read in English", TestQuickAnswer_UnknownLanguage)
