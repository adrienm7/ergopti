; static/ergopti_plus/windows/tests/unit/shortcuts/engine/test_wrap_symbols_single_symbol.ahk

; ==============================================================================
; MODULE: Wrap-symbol single-symbol domain regression
; DESCRIPTION:
; A custom wrap symbol is one user-perceived character, as on macOS and Linux
; (_shared/keyboard/engine/wrap_symbol_input.lua). A supplementary scalar (two
; UTF-16 units), an emoji with its skin tone, a flag and a letter with its
; combining accent are one; an empty value, two characters, a lone surrogate,
; a control character and a non-string stay refused (wrap-symbol-grapheme).
; ==============================================================================

#Requires AutoHotkey v2.0

_WSSS_AcceptsOneScalar() {
	AssertEqual(true, WrapSymbols_IsSingleSymbol("("))
	AssertEqual(true, WrapSymbols_IsSingleSymbol("«"))
	AssertEqual(true, WrapSymbols_IsSingleSymbol(Chr(0x1F600)))
	AssertEqual(true, WrapSymbols_IsSingleSymbol(Chr(0x1D54F)))
}
Test("WrapSymbols_IsSingleSymbol: one scalar, supplementary included", _WSSS_AcceptsOneScalar)

_WSSS_RefusesOtherShapes() {
	AssertEqual(false, WrapSymbols_IsSingleSymbol(""))
	AssertEqual(false, WrapSymbols_IsSingleSymbol("ab"))
	AssertEqual(false, WrapSymbols_IsSingleSymbol(Chr(0x1F600) . Chr(0x1F600)))
	AssertEqual(false, WrapSymbols_IsSingleSymbol(Chr(0xD83D)))
	AssertEqual(false, WrapSymbols_IsSingleSymbol(5))
}
Test("WrapSymbols_IsSingleSymbol: refuses empty, several scalars, orphan surrogate", _WSSS_RefusesOtherShapes)

_WSSS_AcceptsOneGrapheme() {
	AssertEqual(true, WrapSymbols_IsSingleSymbol("e" . Chr(0x0301)), "a letter with its combining accent is one")
	AssertEqual(true, WrapSymbols_IsSingleSymbol(Chr(0x1F44D) . Chr(0x1F3FD)), "an emoji with its skin tone is one")
	AssertEqual(true, WrapSymbols_IsSingleSymbol(Chr(0x1F1EB) . Chr(0x1F1F7)), "a flag is one")
	AssertEqual(true, WrapSymbols_IsSingleSymbol("1" . Chr(0xFE0F) . Chr(0x20E3)), "a keycap is one")
	AssertEqual(true, WrapSymbols_IsSingleSymbol(Chr(0x1F468) . Chr(0x200D) . Chr(0x1F469)), "a ZWJ sequence is one")
	AssertEqual(false, WrapSymbols_IsSingleSymbol("e" . Chr(0x0301) . "a"), "an accented letter and a letter are two")
	AssertEqual(false, WrapSymbols_IsSingleSymbol("`t"), "a control character is no symbol")
}
Test("WrapSymbols_IsSingleSymbol: one user-perceived character (wrap-symbol-grapheme)", _WSSS_AcceptsOneGrapheme)

_WSSS_DialogAcceptance() {
	AssertEqual(true, WrapSymbols_AcceptsInput("(", false))
	AssertEqual(false, WrapSymbols_AcceptsInput("", false), "the opening symbol cannot be empty")
	AssertEqual(true, WrapSymbols_AcceptsInput("", true), "an empty closing symbol means symmetric")
	AssertEqual(false, WrapSymbols_AcceptsInput("ab", true), "two characters keep OK disabled")
}
Test("WrapSymbols_AcceptsInput: the rule that enables the dialog's OK (wrap-symbol-grapheme)", _WSSS_DialogAcceptance)
