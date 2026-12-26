; tests/unit/hotstrings/engine/template/dates/test_formats.ahk

; ==============================================================================
; MODULE: Template Date Formats
; DESCRIPTION:
; What each letter of a date format writes, which letters stay letters, and the
; names of days and months in the language of the driver.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Each letter =======
; ==============================
; ==============================

; « Format » written for a moment (year month day hour minute second) in a language.
_TDF_Written(Pattern, Moment := "20260205140907", Lang := "en") {
	Registry := HsTplSharedRegistry()
	return HsTplDateFormat(_TCA_Time(Moment), HsTplDateParseFormat(Pattern, Registry), Registry.Data["locales"][Lang])
}

_TDF_Tokens() {
	; Thursday 5 February 2026, 14:09:07.
	_TXP_AssertAll("the format", _TDF_Written, [["YYYY", "2026"], ["YY", "26"], ["Q", "1"], ["MMMM", "February"], ["MMM", "Feb"], ["MM", "02"], ["M", "2"], ["WW", "06"], ["DDD", "36"], ["DD", "05"], ["D", "5"],
		["dddd", "Thursday"], ["ddd", "Thu"], ["HH", "14"], ["H", "14"], ["mm", "09"], ["ss", "07"], ["hh A", "02 PM"], ["h A", "2 PM"], ["h a", "2 pm"], ["YYYY-MM-DD HH:mm:ss", "2026-02-05 14:09:07"],
		["DDDD", "365"], ["MMMMM", "February2"], ["YYY", "26Y"], ["Y", "Y"], ["d", "d"], ["dd", "dd"], ["s", "s"], ["m", "m"], ["W", "W"], ["", ""], ["😀D", "😀5"], ["é D", "é 5"]])
	_TXP_AssertAll("the format", _TDF_Written, [["YYYY YY", "00070101000000", "0007 07"], ["YYYY YY", "19000101000000", "1900 00"], ["DDD WW", "20241231000000", "366 01"], ["DDD D", "20260101000000", "1 1"], ["WW", "20270101000000", "53"], ["WW", "20041231000000", "53"], ["WW", "20050101000000", "53"], ["WW", "40091231000000", "53"], ["H HH", "20260101030000", "3 03"]])
	Quarters := ""
	loop 12
		Quarters .= _TDF_Written("Q", Format("2026{:02}01000000", A_Index))
	AssertExact("111222333444", Quarters, "the quarters of the year")
	Hours := ""
	loop 24
		Hours .= _TDF_Written("h hh A a ", Format("20260101{:02}0000", A_Index - 1))
	AssertExact("12 12 AM am 1 01 AM am 2 02 AM am 3 03 AM am 4 04 AM am 5 05 AM am 6 06 AM am 7 07 AM am 8 08 AM am 9 09 AM am 10 10 AM am 11 11 AM am "
		. "12 12 PM pm 1 01 PM pm 2 02 PM pm 3 03 PM pm 4 04 PM pm 5 05 PM pm 6 06 PM pm 7 07 PM pm 8 08 PM pm 9 09 PM pm 10 10 PM pm 11 11 PM pm ", Hours, "the hours on a clock face")
}
Test("template dates: what each letter writes (template-date-formats)", _TDF_Tokens)





; ============================================
; ============================================
; ======= 2/ Letters that stay letters =======
; ============================================
; ============================================

_TDF_Letters() {
	_TXP_AssertAll("the format", _TDF_Written, [["HHhmm", "14h09"], ["h", "h"], ["hh", "hh"], ["A", "A"], ["a", "a"], ["h:mm", "h:09"], ["A a", "A a"], ["H h A", "14 h A"], ["HH hh a", "14 hh a"], ["hh:mm a", "02:09 pm"], ["hh A", "02 PM"],
		["[h] A", "h A"], ["[h]A", "hA"], ["h [A]", "h A"], ["[H] h A", "H 2 PM"], ["[HH] h A", "HH 2 PM"], ["[at] H", "at 14"], ["[D]D", "D5"], ["D[D]", "5D"], ["[]D", "5"], ["[D", "[5"], ["D]", "5]"], ["[[D]D", "[D5"], ["[D]]", "D]"], ["a[b]c", "abc"], ["[YYYY]-YYYY", "YYYY-2026"], ["[DD", "[05"]])
}
Test("template dates: letters in brackets, and an h without a half of the day (template-date-formats)", _TDF_Letters)

; The pieces a format is cut into: literal texts stand in < >.
_TDF_Pieces() {
	Cut(Pattern) {
		Text := ""
		for Piece in HsTplDateParseFormat(Pattern, HsTplSharedRegistry())
			Text .= Piece.kind == "literal" ? "<" . Piece.text . ">" : Piece.kind == "token" ? Piece.text . "/" : "?" . Piece.kind
		return Text
	}
	_TXP_AssertAll("the pieces", Cut, [["YYYY-MM", "YYYY/<->MM/"], ["le D/M", "<le >D/</>M/"], ["[le ]x[y]D", "<le xy>D/"], ["D[x]", "D/<x>"], ["h:mm", "<h><:>mm/"], ["h:mm A", "h/<:>mm/< >A/"], ["", ""], ["[]", "<>"], ["DDDDDDD", "DDD/DDD/D/"]])
}
Test("template dates: a format is cut once, letters together (template-date-formats)", _TDF_Pieces)





; ============================
; ============================
; ======= 3/ Languages =======
; ============================
; ============================

_TDF_Languages() {
	_TXP_AssertAll("the format", _TDF_Written, [["dddd D MMMM YYYY", "20261201000000", "fr", "mardi 1 décembre 2026"], ["ddd DD MMM", "20260802000000", "fr", "dim. 02 août"],
		["MMMM", "20260301000000", "ru", "март"], ["D MMMM", "20260301000000", "ru", "1 марта"], ["DD MMMM", "20260301000000", "ru", "01 марта"], ["MMMM D", "20260301000000", "ru", "марта 1"], ["[D] MMMM", "20260301000000", "ru", "D март"], ["DDD MMMM", "20260301000000", "ru", "60 март"],
		["MMM", "20260301000000", "ru", "март"], ["D MMM", "20260301000000", "ru", "1 мар."], ["MMMM", "20260301000000", "fr", "mars"], ["dddd ddd", "20260207000000", "en", "Saturday Sat"], ["dddd ddd", "20260208000000", "en", "Sunday Sun"]])
	Months := "", Short := ""
	loop 12
		Months .= _TDF_Written("MMMM ", Format("2026{:02}01000000", A_Index)), Short .= _TDF_Written("MMM ", Format("2026{:02}01000000", A_Index))
	AssertExact("January February March April May June July August September October November December ", Months)
	AssertExact("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec ", Short)
}
Test("template dates: names of days and months, alone or beside a day (template-date-formats)", _TDF_Languages)
