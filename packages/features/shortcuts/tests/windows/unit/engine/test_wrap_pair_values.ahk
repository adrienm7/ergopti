; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_pair_values.ahk

; ==============================================================================
; MODULE: Wrap pair values and samples
; DESCRIPTION:
; What the « wrap the selection » prompt accepts and shows. The shared corpus
; covers the values a user usually writes; these cases hold what is refused
; (a number, a line break, a blank side, a third part) even when the catalogue
; would seem to know it, and the line of samples the prompt displays.
; ==============================================================================

#Requires AutoHotkey v2.0

; A value that names no pair gives "", and never a half-built one.
_WPV_RefusesWhatNamesNoPair() {
	Digits := [Map("left", "5", "right", "6")]
	Blank := [Map("left", "  ", "right", ")")]
	Brackets := [Map("left", "(", "right", ")")]
	Rows := [
		["a number is not text", 5, Digits],
		["a catalogue that is not a list", "(", Map("only", Brackets[1])],
		["an empty value", "", Blank],
		["a value of spaces only", " `t ", Blank],
		["a line feed inside a custom pair", "a`n|b", Brackets],
		["a carriage return inside a custom pair", "a`r|b", Brackets],
		["two separators side by side", "a||b", Brackets],
		["three parts", "a|b|c", Brackets],
		["a blank left side", " |b", Brackets],
		["a blank right side", "a|", Brackets],
		["an unknown symbol", "x", Brackets]
	]
	for _, Row in Rows
		AssertEqual("", WrapPairParse(Row[2], Row[3]), Row[1])
}
Test("wrap pair: a value that names no pair is refused", _WPV_RefusesWhatNamesNoPair)

_WPV_ReadsCatalogueAndCustomPairs() {
	Pairs := ["not a pair", Map("right", "only"), Map("left", "« ", "right", " »"), Map("left", "(", "right", ")")]
	Rows := [
		["the opening symbol, spaces ignored", " « ", "« ", " »"],
		["the closing symbol", ")", "(", ")"],
		["a custom pair of words", "<b>|</b>", "<b>", "</b>"]
	]
	for _, Row in Rows {
		Pair := WrapPairParse(Row[2], Pairs)
		AssertTrue(Pair is Map, Row[1])
		AssertEqual(Row[3], Pair["left"], Row[1])
		AssertEqual(Row[4], Pair["right"], Row[1])
	}
}
Test("wrap pair: a catalogue symbol or left|right names its pair", _WPV_ReadsCatalogueAndCustomPairs)

_WPV_PromptListsTheSamples() {
	Pairs := [Map("left", "(", "right", ")"), "not a pair", Map("left", "x"), Map("right", "y"),
		Map("left", "« ", "right", " »"), Map("left", "*", "right", "*")]
	AssertEqual("(…)   «…»   *…*", WrapPairDescribe(Pairs), "one trimmed sample per complete pair")
	AssertEqual("", WrapPairDescribe([]), "an empty catalogue has nothing to show")
}
Test("wrap pair: the prompt lists one sample per catalogue pair", _WPV_PromptListsTheSamples)
