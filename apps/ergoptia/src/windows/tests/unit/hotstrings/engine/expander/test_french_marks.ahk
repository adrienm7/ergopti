; tests/unit/hotstrings/engine/expander/test_french_marks.ahk

; ==============================================================================
; MODULE: French Marks Typed by Hand
; DESCRIPTION:
; A French keyboard types a no-break space before « : » and « ; », and may type « » »
; itself. A longer hotstring still waits for the mark behind that space, and a
; quotation closed by hand is over, as on macOS and Linux.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The space =======
; ============================
; ============================

; What the screen shows once « ab » (at once) and « abc » (by its end) are typed over.
_HFM_Typed(Text, Longer := "", LongerText := "LONG") {
	Shown := ""
	Body() {
		global _HCA_Screen
		_HCA_Register(Longer, "abc", LongerText)
		_HCA_Register("*", "ab", "XY")
		_HCA_Type(Text)
		Shown := _HCA_Screen . "|" . HSE_Buffer
	}
	_HCA_Run(1, Body)
	return Shown
}

_HFM_Waits() {
	for Space in [Chr(0x202F), Chr(0xA0)] {
		for Mark in [":", Chr(0x3B)]
			AssertExact("LONG" . Mark . "|LONG" . Mark, _HFM_Typed("abc" . Space . Mark), "the longer one takes its text back at « " . Mark . " »")
		AssertExact("XYc" . Space . "x|XYc" . Space . "x", _HFM_Typed("abc" . Space . "x"), "another key ends the wait")
		AssertExact("XY" . Space . "|XY" . Space, _HFM_Typed("ab" . Space, "*"), "one that needs no end does not wait for it")
	}
	AssertExact("LONG.|LONG.", _HFM_Typed("abc."), "without the space")
	AssertExact("XYc" . Chr(0x202F) . "!|XYc" . Chr(0x202F) . "!", _HFM_Typed("abc" . Chr(0x202F) . "!"), "only those two marks take the space with them")
}
Test("french marks: a longer hotstring still waits past the no-break space (french-marks)", _HFM_Waits)





; =============================
; =============================
; ======= 2/ The quotes =======
; =============================
; =============================

_HFM_Engine(Language := "fr") => Typography_New(_TypographyJson("\hotstrings\data\typography.json"),
	{ Language: Language, Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true, Dashes: true })

; The quote typed after a text longer than the rules still see, Between(Engine) being
; what came after the opening one.
_HFM_NextQuote(Between, Language := "fr") {
	Engine := _HFM_Engine(Language)
	Typography_Typed(Engine, '"', "", true)
	Between(Engine)
	Edit := Typography_Typed(Engine, '"', StrReplace(Format("{:" . Engine.Limit + 1 . "}", ""), " ", "a") . " ", true)
	return IsObject(Edit) ? Edit.Insert : Edit
}

_HFM_ClosedByHand() {
	Profile := _TypographyJson("\hotstrings\data\typography.json")["languages"]["fr"]
	Opening := Profile["quote_open"] . Profile["quote_space"]
	ByHand(Before) => (Engine) => Typography_Typed(Engine, "»", Before, true)
	for Before in ["« mot ", "« mot" . Chr(0x202F)]
		AssertExact(Opening, _HFM_NextQuote(ByHand(Before)), "the next quote opens a new quotation")
	AssertExact(Profile["inner_open"], _HFM_NextQuote((Engine) => 0), "one that is still open holds an inner one")
}
Test("french marks: a quotation closed by hand is over (french-marks)", _HFM_ClosedByHand)

; The marks after Backspace took back a quotation: from the text on screen, from the
; text a pause kept, or by giving the straight quote back first.
_HFM_ErasedMark() {
	Opening := "«" . Chr(0xA0), Long := StrReplace(Format("{:300}", ""), " ", "a") . " "
	for Pauses in [false, true]
		AssertExact(Opening, SubStr(_TLS_Erased('un "', Pauses, 2, Long . '"'), -2), "the next quote opens a new quotation, pause " . Pauses)
	AssertExact("“", SubStr(_TLS_Erased('un "ab', false, 1, Long . '"'), -1), "one whose mark is still there holds an inner one")
	Engine := _HFM_Engine()
	Undo(Before) {
		Edit := Typography_Typed(Engine, '"', Before, true)
		Typography_Hold(Engine, Before . Edit.Insert)
		Typography_Undone(Engine, Edit.Erase)
	}
	Typography_Hold(Engine, "l'eau. ")
	Undo("")
	AssertExact("l'eau. ", Engine.Held, "the text kept before the undone mark stays")
	AssertExact(Opening, Typography_Typed(Engine, '"', Long, true).Insert, "a quotation taken back is not open")
	Engine := _HFM_Engine()
	Typography_Typed(Engine, '"', "", true)
	Typography_Undone(Engine, "another text")
	AssertExact("“", Typography_Typed(Engine, '"', Long, true).Insert, "the undo of another text takes nothing back")
}
Test("french marks: a quotation whose mark was erased is over (french-marks)", _HFM_ErasedMark)
