; tests/unit/hotstrings/engine/expander/test_quick_answers.ahk

; ==============================================================================
; MODULE: Quick Answers
; DESCRIPTION:
; The port of the quick answers (hotstrings/engine/expander/quick_answers.ahk)
; replays every shared question, written and drawn, which macOS and Linux replay too.
; ==============================================================================

#Requires AutoHotkey v2.0

_QuickAnswer_Asked(Rule, Language, Typed) => Rule(Typed, Language == "fr", QuickAnswers_Prepared(Language))

_QuickAnswer_Corpus(Name) {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\" . Name, "UTF-8"))["vectors"]
}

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

TestQuickAnswer_Variant() {
	Prepared := QuickAnswers_Prepared("en")
	QuickAnswers_Of("1 gallon in liters =", false, Prepared, &Variant)
	AssertEqual("US", Variant, "a gallon has another size elsewhere")
	QuickAnswers_Of("1 imperial gallon in liters =", false, Prepared, &Variant)
	AssertEqual("", Variant)
}

TestQuickAnswer_UnknownLanguage() {
	AssertEqual("6.21371 mi", _QuickAnswer_Asked(QuickAnswers_Of, "xx", "10 km to miles ="))
}

Test("(quick-answers) the shared cases", TestQuickAnswer_Cases)
Test("(quick-answers) one answer in every order of the parts", TestQuickAnswer_Orders)
Test("(quick-answers) what is typed keeps the space before « = »", TestQuickAnswer_Written)
Test("(quick-answers) the currencies, at fixed rates", TestQuickAnswer_Currencies)
Test("(quick-answers) an American unit is told", TestQuickAnswer_Variant)
Test("(quick-answers) a language without words is read in English", TestQuickAnswer_UnknownLanguage)
