; tests/unit/hotstrings/engine/template/functions/test_numbers_in_words.ahk

; ==============================================================================
; MODULE: Template Numbers in Words
; DESCRIPTION:
; Numbers and amounts in euros in words, in French and English, then random ones
; with the answers of the shared Lua engine.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ French =======
; =========================
; =========================

_TFW_French() {
	_TFS_All("number_words", { lang: "fr" }, [["0", "zéro"], ["1", "un"], ["7", "sept"], ["16", "seize"], ["17", "dix-sept"], ["19", "dix-neuf"], ["20", "vingt"],
		["21", "vingt et un"], ["22", "vingt-deux"], ["30", "trente"], ["31", "trente et un"], ["60", "soixante"], ["61", "soixante et un"], ["69", "soixante-neuf"],
		["70", "soixante-dix"], ["71", "soixante et onze"], ["72", "soixante-douze"], ["77", "soixante-dix-sept"], ["79", "soixante-dix-neuf"], ["80", "quatre-vingts"],
		["81", "quatre-vingt-un"], ["88", "quatre-vingt-huit"], ["90", "quatre-vingt-dix"], ["91", "quatre-vingt-onze"], ["97", "quatre-vingt-dix-sept"],
		["99", "quatre-vingt-dix-neuf"], ["100", "cent"], ["101", "cent un"], ["180", "cent quatre-vingts"], ["200", "deux cents"], ["201", "deux cent un"],
		["280", "deux cent quatre-vingts"], ["999", "neuf cent quatre-vingt-dix-neuf"], ["1000", "mille"], ["1001", "mille un"], ["1100", "mille cent"],
		["2000", "deux mille"], ["1080", "mille quatre-vingts"], ["21000", "vingt et un mille"], ["80000", "quatre-vingt mille"], ["200000", "deux cent mille"],
		["80200", "quatre-vingt mille deux cents"], ["1000000", "un million"], ["1000001", "un million un"], ["2000000", "deux millions"],
		["80000000", "quatre-vingts millions"], ["200000000", "deux cents millions"], ["1000000000", "un milliard"], ["2000000000", "deux milliards"],
		["1000000000000", "un billion"], ["3000000000000", "trois billions"],
		["999999999999999", "neuf cent quatre-vingt-dix-neuf billions neuf cent quatre-vingt-dix-neuf milliards neuf cent quatre-vingt-dix-neuf millions neuf cent quatre-vingt-dix-neuf mille neuf cent quatre-vingt-dix-neuf"],
		["1002003", "un million deux mille trois"], ["-5", "moins cinq"], ["-0", "zéro"]])
	_TFS_All("number_words", { lang: "fr-BE" }, [["70", "septante"], ["71", "septante et un"], ["77", "septante-sept"], ["80", "quatre-vingts"],
		["81", "quatre-vingt-un"], ["90", "nonante"], ["91", "nonante et un"], ["99", "nonante-neuf"], ["170", "cent septante"], ["80000", "quatre-vingt mille"]])
	_TFS_All("number_words", { lang: "fr-CH" }, [["70", "septante"], ["71", "septante et un"], ["77", "septante-sept"], ["80", "huitante"], ["81", "huitante et un"],
		["90", "nonante"], ["91", "nonante et un"], ["99", "nonante-neuf"], ["170", "cent septante"], ["80000", "huitante mille"]])
	_TFS_All("number_words", { lang: "fr-CA" }, [["70", "soixante-dix"], ["71", "soixante et onze"], ["77", "soixante-dix-sept"], ["80", "quatre-vingts"],
		["81", "quatre-vingt-un"], ["90", "quatre-vingt-dix"], ["91", "quatre-vingt-onze"], ["99", "quatre-vingt-dix-neuf"], ["170", "cent soixante-dix"],
		["80000", "quatre-vingt mille"]])
	AssertExact("", HsTplWordsFor(HsTplSharedRegistry(), "de-CH"), "a language without words")
	Data := Map("number_words", Map("fr", Map("tens", ["", "dix"])), "number_words_variants", Map("wa", Map("language", "fr", "tens", Map("1", "dî"))))
	Words := HsTplWordsFor({ Data: Data }, "wa")
	AssertExact("dî", Words["tens"][2], "a variant names the language it changes")
	AssertExact(false, Words["hundred_and"], "no word after the hundreds unless a variant says so")
	AssertExact("dix", HsTplWordsFor({ Data: Data }, "fr")["tens"][2], "the language itself is unchanged")
}
Test("template functions: French numbers in words (template-number-words)", _TFW_French)





; ==========================
; ==========================
; ======= 2/ English =======
; ==========================
; ==========================

_TFW_English() {
	_TFS_All("number_words", { lang: "en" }, [["0", "zero"], ["1", "one"], ["19", "nineteen"], ["20", "twenty"], ["21", "twenty-one"], ["30", "thirty"],
		["99", "ninety-nine"], ["100", "one hundred"], ["101", "one hundred one"], ["110", "one hundred ten"], ["999", "nine hundred ninety-nine"],
		["1000", "one thousand"], ["1001", "one thousand one"], ["1100", "one thousand one hundred"], ["2345", "two thousand three hundred forty-five"],
		["1000000", "one million"], ["1000005", "one million five"], ["2000000000", "two billion"], ["1000000000000", "one trillion"],
		["999999999999999", "nine hundred ninety-nine trillion nine hundred ninety-nine billion nine hundred ninety-nine million nine hundred ninety-nine thousand nine hundred ninety-nine"],
		["-7", "minus seven"]])
	_TFS_All("number_words", { lang: "en-GB" }, [["5", "five"], ["100", "one hundred"], ["101", "one hundred and one"], ["120", "one hundred and twenty"],
		["1000", "one thousand"], ["1005", "one thousand and five"], ["1099", "one thousand and ninety-nine"], ["1100", "one thousand one hundred"],
		["1101", "one thousand one hundred and one"], ["1000001", "one million and one"], ["1005000", "one million five thousand"], ["2000100", "two million one hundred"]])
	_TFS_All("number_words", { lang: "en-US" }, [["1005", "one thousand five"]])
}
Test("template functions: English numbers in words (template-number-words)", _TFW_English)





; ===========================
; ===========================
; ======= 3/ Decimals =======
; ===========================
; ===========================

_TFW_Decimals() {
	_TFS_All("number_words", { lang: "fr", mark: "comma" }, [["1,5", "un virgule cinq"], ["1,0", "un virgule zéro"], ["1,00", "un virgule zéro zéro"],
		["1,05", "un virgule zéro cinq"], ["1,14", "un virgule quatorze"], ["1,125", "un virgule cent vingt-cinq"], ["1,005", "un virgule zéro zéro cinq"],
		["1,1254", "un virgule un deux cinq quatre"], ["1,0000", "un virgule zéro zéro zéro zéro"], ["0,1", "zéro virgule un"], ["-0,5", "moins zéro virgule cinq"],
		["2,100", "deux virgule cent"], ["3,90", "trois virgule quatre-vingt-dix"], ["1,080", "un virgule zéro quatre-vingts"]])
	_TFS_All("number_words", { lang: "en", mark: "comma" }, [["1,5", "one point five"], ["1,0", "one point zero"], ["1,00", "one point zero zero"],
		["1,05", "one point zero five"], ["1,14", "one point one four"], ["1,125", "one point one two five"], ["1,005", "one point zero zero five"],
		["1,1254", "one point one two five four"], ["1,0000", "one point zero zero zero zero"], ["0,1", "zero point one"], ["-0,5", "minus zero point five"],
		["2,100", "two point one zero zero"], ["3,90", "three point nine zero"], ["1,080", "one point zero eight zero"]])
}
Test("template functions: decimals in words (template-number-words)", _TFW_Decimals)





; ==========================
; ==========================
; ======= 4/ Amounts =======
; ==========================
; ==========================

_TFW_Amounts() {
	_TFS_All("amount_words", { lang: "fr", mark: "comma" }, [["0", "zéro euro"], ["1", "un euro"], ["2", "deux euros"], ["-1", "moins un euro"],
		["0,01", "un centime"], ["0,02", "deux centimes"], ["0,10", "dix centimes"], ["1,01", "un euro et un centime"], ["1,5", "un euro et cinquante centimes"],
		["2,30", "deux euros et trente centimes"], ["0,00", "zéro euro"], ["-0,50", "moins cinquante centimes"], ["80", "quatre-vingts euros"], ["1000", "mille euros"],
		["1000000", "un million d'euros"], ["2000000", "deux millions d'euros"], ["1000000,01", "un million d'euros et un centime"], ["1000005", "un million cinq euros"],
		["1000000000", "un milliard d'euros"], ["1200000", "un million deux cent mille euros"], ["1,2300", "un euro et vingt-trois centimes"],
		["1,234", " !number_out_of_range"], ["1,001", " !number_out_of_range"], ["99,99", "quatre-vingt-dix-neuf euros et quatre-vingt-dix-neuf centimes"],
		["€12", "douze euros"], ["12€", "douze euros"], ["12 €", "douze euros"], ["€ 12", "douze euros"], ["EUR12", "douze euros"], ["12EUR", "douze euros"],
		["12 EUR", "douze euros"], [" €12 ", "douze euros"], [" 12 EUR ", "douze euros"], ["€ 12`n", "douze euros"], ["12 eur", " !bad_number"], ["$12", " !bad_number"],
		["€€12", " !bad_number"], ["€12€", " !bad_number"], ["€", " !bad_number"], ["EUR", " !bad_number"], ["", " !bad_number"], ["12 E", " !bad_number"],
		["-€5", " !bad_number"], ["€-5", "moins cinq euros"], ["abc", " !bad_number"]])
	_TFS_All("amount_words", { lang: "en", mark: "comma" }, [["0", "zero euros"], ["1", "one euro"], ["2", "two euros"], ["-1", "minus one euro"],
		["0,01", "one cent"], ["0,02", "two cents"], ["0,10", "ten cents"], ["1,01", "one euro and one cent"], ["1,5", "one euro and fifty cents"],
		["2,30", "two euros and thirty cents"], ["0,00", "zero euros"], ["-0,50", "minus fifty cents"], ["80", "eighty euros"], ["1000", "one thousand euros"],
		["1000000", "one million euros"], ["2000000", "two million euros"], ["1000000,01", "one million euros and one cent"], ["1000005", "one million five euros"],
		["1000000000", "one billion euros"], ["1200000", "one million two hundred thousand euros"], ["1,2300", "one euro and twenty-three cents"],
		["1,234", " !number_out_of_range"], ["1,001", " !number_out_of_range"], ["99,99", "ninety-nine euros and ninety-nine cents"]])
	_TFS_All("amount_words", { lang: "de", mark: "comma" }, [["5", " !unsupported_language"], ["x", " !unsupported_language"]])
	_TFS_All("amount_words", { lang: "de", mark: "comma", language: "en" }, [["5", "five euros"]])
	_TFS_All("amount_words", { lang: "fr", mark: "comma", language: "en-GB" }, [["5", "five euros"]])
	_TFS_All("amount_words", { lang: "fr", mark: "dot" }, [["1.234", " !number_out_of_range"]])
	_TFS_All("amount_words", { lang: "fr" }, [["1.234", " !ambiguous_number"]])
	_TFS_All("amount_words", { lang: "fr", contextMark: "comma" }, [["1.234", "mille deux cent trente-quatre euros"]])
	_TFS_All("number_words", { lang: "es" }, [["5", " !unsupported_language"]])
	_TFS_All("number_words", { lang: "fr" }, [["1.234", " !ambiguous_number"], ["5 €", " !bad_number"]])
	_TFS_All("number_words", { lang: "fr", contextMark: "dot" }, [["1.234", "un virgule deux cent trente-quatre"]])
}
Test("template functions: amounts in euros in words (template-number-words)", _TFW_Amounts)





; ===============================
; ===============================
; ======= 5/ Random texts =======
; ===============================
; ===============================

_TFW_Random() {
	_TFS_SameAsLua("number_words", 218)
}
Test("template functions: numbers in words of random texts, as on macOS and Linux (template-number-words)", _TFW_Random)
