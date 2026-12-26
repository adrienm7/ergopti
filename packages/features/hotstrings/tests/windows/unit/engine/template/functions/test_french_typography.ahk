; tests/unit/hotstrings/engine/template/functions/test_french_typography.ahk

; ==============================================================================
; MODULE: Template Typography
; DESCRIPTION:
; Quotation marks and the spaces of French typography, then random texts with the
; answers of the shared Lua engine.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Quotation marks =======
; ==================================
; ==================================

_TFT_Quotes() {
	_TFS_All("french_typography", 0, [["", ""], ['"', '"'], ['"a"', "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"], ['a "b" c', "a «" . Chr(0xA0) . "b" . Chr(0xA0) . "» c"],
		['"a', '"a'], ['"a" "b"', "«" . Chr(0xA0) . "a" . Chr(0xA0) . "» «" . Chr(0xA0) . "b" . Chr(0xA0) . "»"], ['"a" "b', '"a" "b'],
		['"a"`n"b"', "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»`n«" . Chr(0xA0) . "b" . Chr(0xA0) . "»"], ['x`n"a"', "x`n«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"],
		['x`r"a"', "x`r«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"], ['"a`nb"', '"a`nb"'], ['"a`rb"', '"a`rb"'], ['"" ', "«" . Chr(0xA0) . "» "],
		['" a "', "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"], ['"' . Chr(0xA0) . "a" . Chr(0x202F) . Chr(0x2009) . '"', "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"],
		["«a»", "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"], ["« a »", "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"], ["«  a  »", "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"],
		["»", Chr(0xA0) . "»"], ["«", "«" . Chr(0xA0)], ['"a"`n"b', "«" . Chr(0xA0) . "a" . Chr(0xA0) . '»`n"b'],
		["l'" . Chr(34) . "a" . Chr(34), "l’«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"], ["l'a", "l’a"], ["l'A", "l’A"], ["L'été", "L’été"], ["'a", "'a"], ["a'", "a'"],
		["1'a", "1'a"], ["a'1", "a'1"], ["l' a", "l' a"], ["a''b", "a''b"], ["rock 'n' roll", "rock 'n' roll"], ["aujourd'hui l'an", "aujourd’hui l’an"],
		['"a?"', "«" . Chr(0xA0) . "a" . Chr(0x202F) . "?" . Chr(0xA0) . "»"], ['"a ?"', "«" . Chr(0xA0) . "a" . Chr(0x202F) . "?" . Chr(0xA0) . "»"]])
}
Test("template functions: guillemets and apostrophes (template-typography)", _TFT_Quotes)





; =============================
; =============================
; ======= 2/ High marks =======
; =============================
; =============================

_TFT_Marks() {
	_TFS_All("french_typography", 0, [["a;", "a" . Chr(0x202F) . ";"], ["a!", "a" . Chr(0x202F) . "!"], ["a?", "a" . Chr(0x202F) . "?"], ["a:", "a" . Chr(0xA0) . ":"],
		["a :", "a" . Chr(0xA0) . ":"], ["a  !", "a" . Chr(0x202F) . "!"], ["a" . Chr(0xA0) . "!", "a" . Chr(0x202F) . "!"],
		["a" . Chr(0x202F) . "?", "a" . Chr(0x202F) . "?"], ["a" . Chr(0x2009) . ";", "a" . Chr(0x202F) . ";"], ["a ! b", "a" . Chr(0x202F) . "! b"],
		["a !`nb", "a" . Chr(0x202F) . "!`nb"], ["a !`rb", "a" . Chr(0x202F) . "!`rb"], ["a?`tb", "a" . Chr(0x202F) . "?`tb"], ["!", "!"], [" !", " !"], ["?", "?"],
		["`n !", "`n !"], ["`r !", "`r !"], ["`t !", "`t !"], ["a`n!", "a`n!"], ["(!)", "(!)"], ["(!", "(!"], ["[?", "[?"], ["¿?", "¿?"], ["¡!", "¡!"], ["( !", "(!"],
		["a!!", "a" . Chr(0x202F) . "!!"], ["a ? !", "a" . Chr(0x202F) . "?!"], ["a?!", "a" . Chr(0x202F) . "?!"], ["a??? b", "a" . Chr(0x202F) . "??? b"],
		["a!b", "a!b"], ["a?b", "a?b"], ["a;b", "a;b"], ["12:30", "12:30"], ["http://a", "http://a"], ["a:)", "a:)"], ["a!)", "a" . Chr(0x202F) . "!)"],
		["a?]", "a" . Chr(0x202F) . "?]"], ["a!”", "a" . Chr(0x202F) . "!”"], ["a?’", "a" . Chr(0x202F) . "?’"], ["a?'", "a" . Chr(0x202F) . "?'"],
		["a!…", "a" . Chr(0x202F) . "!…"], ["a;)", "a;)"], ["a?»", "a" . Chr(0x202F) . "?" . Chr(0xA0) . "»"], ["a?(", "a?("], ["a...", "a…"], ["a....", "a…."],
		["a ... !", "a …" . Chr(0x202F) . "!"], ["a…?", "a…" . Chr(0x202F) . "?"], ["a `;b", "a `;b"], ["好!", "好" . Chr(0x202F) . "!"], ["😀 !", "😀" . Chr(0x202F) . "!"],
		["a.!", "a." . Chr(0x202F) . "!"]])
}
Test("template functions: the space before a high mark (template-typography)", _TFT_Marks)





; ========================
; ========================
; ======= 3/ Units =======
; ========================
; ========================

_TFT_Units() {
	_TFS_All("french_typography", 0, [["5 %", "5" . Chr(0xA0) . "%"], ["5" . Chr(0xA0) . "%", "5" . Chr(0xA0) . "%"], ["5" . Chr(0x202F) . "€", "5" . Chr(0xA0) . "€"],
		["5" . Chr(0x2009) . "$", "5" . Chr(0xA0) . "$"], ["5 £", "5" . Chr(0xA0) . "£"], ["5 ¥", "5" . Chr(0xA0) . "¥"], ["5 ‰", "5" . Chr(0xA0) . "‰"],
		["5 °", "5" . Chr(0xA0) . "°"], ["5%", "5%"], ["a %", "a %"], ["5  %", "5  %"], ["%", "%"], [" %", " %"], ["50 € !", "50" . Chr(0xA0) . "€" . Chr(0x202F) . "!"],
		["5 €5", "5" . Chr(0xA0) . "€5"], ["x5 €", "x5" . Chr(0xA0) . "€"], ["0 %", "0" . Chr(0xA0) . "%"], ["5 #", "5 #"], ["é €", "é €"], ["5`n€", "5`n€"]])
}
Test("template functions: the space before a unit (template-typography)", _TFT_Units)





; ======================================
; ======================================
; ======= 4/ Styles of quotation =======
; ======================================
; ======================================

_TFT_Styles() {
	_TFS_All("quote", { text: "double" }, [["a", '"a"'], ["", '""']])
	_TFS_All("quote", { text: "single" }, [["a", "'a'"], ["", "''"]])
	_TFS_All("quote", { text: "curly" }, [["a", "“a”"], ["", "“”"]])
	_TFS_All("quote", { text: "french" }, [["a", "«" . Chr(0xA0) . "a" . Chr(0xA0) . "»"], ["", "«" . Chr(0xA0) . Chr(0xA0) . "»"]])
	_TFS_All("quote", { text: "german" }, [["a", "„a“"], ["", "„“"]])
}
Test("template functions: a text between quotation marks (template-typography)", _TFT_Styles)





; ===============================
; ===============================
; ======= 5/ Random texts =======
; ===============================
; ===============================

_TFT_Random() {
	_TFS_SameAsLua("typography", 242)
}
Test("template functions: typography of random texts, as on macOS and Linux (template-typography)", _TFT_Random)
