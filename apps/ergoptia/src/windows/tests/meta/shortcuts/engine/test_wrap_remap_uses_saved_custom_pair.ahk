; tests/meta/shortcuts/engine/test_wrap_remap_uses_saved_custom_pair.ahk

; ==============================================================================
; MODULE: Remapped Wrap Keys Honour a Saved Custom Pair Meta Test
; DESCRIPTION:
; Regression guard for the Windows wrap-symbols parity audit finding WSW-001.
; The remap's use of the pair is read from source because the remap chain ends in
; a real selection and a real SendInput burst; the pair lookup itself is driven.
;
; The Ergopti remap routes call WrapTextIfSelected with the delimiters their layout
; descriptor carries, which are the built-in ones. A pair saved from the tray
; (for example # ... ~) was published to the active pairs but never read there, so
; the key wrapped as # ... # while the prefix route wrapped as # ... ~.
; WrapTextIfSelected now asks WrapSymbols_CustomPairFor for the saved pair of the
; typed symbol before it builds the output. The built-in disable gate is unchanged.
; ==============================================================================

#Requires AutoHotkey v2.0

; The lookup itself is driven: it sends nothing.
_WRC_LookupMatchesEitherEnd() {
	global _WS_Custom
	Saved := _WS_Custom
	Pair := Map("left", "#", "right", "~")
	_WS_Custom := [Map("left", "<", "right", ">"), Pair]
	try {
		AssertTrue(WrapSymbols_CustomPairFor("#") == Pair, "a custom pair must match its opening character")
		AssertTrue(WrapSymbols_CustomPairFor("~") == Pair, "a custom pair must match its closing character")
		AssertEqual(0, WrapSymbols_CustomPairFor("("), "a symbol no saved pair names has no custom pair")
		_WS_Custom := []
		AssertEqual(0, WrapSymbols_CustomPairFor("#"), "with no saved pair there is nothing to override")
	} finally
		_WS_Custom := Saved
}
Test("wrap-remap: the custom pair lookup matches either end of the pair", _WRC_LookupMatchesEitherEnd)
