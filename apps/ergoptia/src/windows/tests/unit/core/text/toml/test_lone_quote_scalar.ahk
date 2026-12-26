; tests/unit/core/text/toml/test_lone_quote_scalar.ahk

; ==============================================================================
; MODULE: Lone Quote Scalar
; DESCRIPTION:
; One double quote is no string: it has no closing quote. The flat reader took the
; same character for both ends and answered an empty string, while the catalogue
; reader and the literal check of the same module keep it as unknown text.
; ==============================================================================

#Requires AutoHotkey v2.0

_TLQS_LoneQuote() {
	AssertEqual('"', TOML_CoerceValue('"'), "one quote is not an empty string")
	AssertEqual('"', TOML_CoerceValue('  "  '))
	AssertEqual('"', TomlCoerceValue('"'), "the catalogue reader answers the same")
	AssertEqual("unknown", TOML_LiteralKind('"'))
	AssertEqual("", TOML_CoerceValue('""'), "two quotes are the empty string")
	AssertEqual("a", TOML_CoerceValue('"a"'))
}
Test("toml scalars: one quote alone is not an empty string (lone-quote-scalar)", _TLQS_LoneQuote)
