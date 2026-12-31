; tests/unit/hotstrings/engine/dynamic/typography/test_spaced_quotes.ahk

; ==============================================================================
; MODULE: Spaces Typed Inside The Quotes
; DESCRIPTION:
; A user who types a space after the opening quote also types one before the
; closing quote: that habit is read again in each quotation, never carried from the
; one before. The screens are the ones the shared Lua rules of macOS and Linux give.
; ==============================================================================

#Requires AutoHotkey v2.0

_TSQ_EachQuotation() {
	Data := _TypographyJson("\hotstrings\data\typography.json"), NoBreak := Chr(0xA0)
	First := "«" . NoBreak . "a" . NoBreak . "»"
	Nested := "«" . NoBreak . "b “"
	AssertExact(First, _TypographyReplay(Data, '" a "', Map()), "spaces inside: the quote after a space closes")
	AssertExact(Nested, _TypographyReplay(Data, '"b "', Map()), "none after the opening one: it opens a nested quotation")
	AssertExact(First . " " . Nested, _TypographyReplay(Data, '" a " "b "', Map()),
		"the second quotation is read on its own spaces")
}
Test("typography: the spaces of one quotation say nothing of the next (typography-spaced-quotes)", _TSQ_EachQuotation)
