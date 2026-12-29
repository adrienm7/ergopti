; tests/unit/hotstrings/engine/dynamic/typography/test_corrected_text.ahk

; ==============================================================================
; MODULE: Typography, A Text Corrected While It Is Typed
; DESCRIPTION:
; What the rules still know after Backspace, an undo, a pause or a mark typed by
; hand: the sign before is settled, a quotation is open only while it is, and a
; text the rules no longer see whole follows the same marks. The screens are
; those the shared Lua rules of macOS and Linux give for the same keys.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The keys =======
; ===========================
; ===========================

; Types Keys in a language and returns the screen, « _ » standing for the no-break space
; and « ~ » for the narrow one. ⌫ erases one character, ↶ undoes the last edit, ⏸ is a
; pause, after which the driver's own text is empty, and … stands for 300 letters. The
; driver keeps no more of its text than the rules see.
_TKC_Type(Keys, Language := "fr") {
	Engine := Typography_New(_TypographyJson("\hotstrings\data\typography.json"),
		{ Language: Language, Apostrophe: true, Quotes: true, Spaces: true, Ellipsis: true, Dashes: true })
	Screen := "", Buffer := "", Last := 0, Long := StrReplace(Format("{:300}", ""), " ", "m")
	loop parse StrReplace(Keys, "…", Long) {
		switch A_LoopField {
			case "⏸":
				Typography_Hold(Engine, Buffer), Buffer := ""
			case "⌫":
				Typography_Backspaced(Engine, SubStr(Buffer, -1))
				Screen := SubStr(Screen, 1, -1), Buffer := SubStr(Buffer, 1, -1), Last := 0
			case "↶":
				Screen := _TypographyReplaceTail(Screen, Last.Insert, Last.Erase), Buffer := Last.Typed
				Typography_Undone(Engine, Last.Erase), Last := 0
			default:
				Edit := Typography_Typed(Engine, A_LoopField, Buffer, true)
				Screen .= A_LoopField, Buffer .= A_LoopField, Last := 0
				if IsObject(Edit) {
					Last := { Insert: Edit.Insert, Erase: Edit.Erase, Typed: Buffer }
					Screen := _TypographyReplaceTail(Screen, Edit.Erase, Edit.Insert)
					Buffer := _TypographyReplaceTail(Buffer, Edit.Erase, Edit.Insert)
				}
				Buffer := SubStr(Buffer, -Engine.Limit)
		}
	}
	return StrReplace(StrReplace(StrReplace(Screen, Long, "…"), Chr(0xA0), "_"), Chr(0x202F), "~")
}

; Checks each « keys, screen, why » row of a language.
_TKC_Screens(Rows, Language := "fr") {
	for Row in Rows
		AssertExact(Row[2], _TKC_Type(Row[1], Language), Row[1] . ": " . Row[3])
}





; ==============================
; ==============================
; ======= 2/ Corrections =======
; ==============================
; ==============================

; A sign may still be taken back by the next key, but not once Backspace came between.
_TKC_SettledByBackspace() {
	Back := "⌫⌫⌫⌫⌫⌫", Why := "the sign the caret came back to is settled"
	_TKC_Screens([["mot ?a", "mot ?a", "right after it, a letter shows it was no punctuation"], ["mot ? fin ?" . Back . "a", "mot~?a", Why],
		["mot ! fin !" . Back . "a", "mot~!a", Why], ["mot : fin :" . Back . "a", "mot_:a", Why]])
}
Test("typography: Backspace settles the sign the caret comes back to (typography-corrected-text)", _TKC_SettledByBackspace)

; After a pause the driver's text starts empty and the rules keep the one before it.
_TKC_ErasedAfterPause() {
	_TKC_Screens([['"un⏸ abcde⌫⌫⌫⌫"', "«_un a_»", "the quotation opened before the pause is still there"], ["ml⏸⌫'", "m’", "one letter before the pause is gone"], ["l⏸⌫'", "'", "nothing is left"]])
}
Test("typography: Backspace after a pause erases the last characters only (typography-corrected-text)", _TKC_ErasedAfterPause)

_TKC_UndoneAfterPauses() {
	for Pauses in ["", "⏸", "⏸⏸", "⏸⏸⏸"]
		_TKC_Screens([['un "' . Pauses . '↶⌫x "', "un x «_", "the quotation taken back is not in the text any more"]])
}
Test("typography: an undo after several pauses gives back the text before the edit (typography-corrected-text)", _TKC_UndoneAfterPauses)





; =============================
; =============================
; ======= 3/ Quotations =======
; =============================
; =============================

; The rules see 256 characters: past them they remember whether a quotation is open.
_TKC_StillOpen() {
	_TKC_Screens([['"ab⌫… "', "«_a… “", "a letter was erased, not the mark"], ['"⌫⌫… "', "… «_", "the mark was erased"], ['"a" ab⌫… "', "«_a_» a… «_", "a closed one stays closed"]])
	_TKC_Screens([['"ab⌫…"', "”a…”", "one mark for both sides: it closes"]], "sv")
}
Test("typography: only erasing its mark ends a quotation (typography-corrected-text)", _TKC_StillOpen)

; In Hebrew the closing mark also stands inside a word: a letter after it says so.
_TKC_Hebrew() {
	_TKC_Screens([['"a" …b"', '”a” …b"', "the quotation was over: nothing to close"], ['"a"b…"', '”a"b…”', "the mark was inside a word: the quotation closes now"]], "he")
}
Test("typography: a Hebrew quotation is over once a space follows its mark (typography-corrected-text)", _TKC_Hebrew)

; Who puts spaces inside the quotes keeps closing them so, whatever is typed by hand meanwhile.
_TKC_SpacedByHabit() {
	_TKC_Screens([['" a "', "«_a_»", "the habit"], ['" a » «b "', "«_a_» «_b_»", "marks typed by hand do not end it"], ['"a » «b "', "«_a_» «_b “", "without it the mark opens"]])
}
Test("typography: a mark typed by hand keeps the habit of spaces inside the quotes (typography-corrected-text)", _TKC_SpacedByHabit)
