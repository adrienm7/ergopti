; tests/unit/core/text/toml/test_uppercase_key_escapes.ahk

; ==============================================================================
; MODULE: Uppercase Key Escapes
; DESCRIPTION:
; TOML spells its short escapes in lowercase. A strict key with « \B » or « \N »
; is malformed and refused, as on macOS and Linux; the escape letters were looked
; up without case, so the key was accepted under another name.
; ==============================================================================

#Requires AutoHotkey v2.0

_TUKE_Refused() {
	for Letter in ["B", "T", "N", "F", "R", "x", "0"]
		AssertThrows(TOML_ParseKeyPath.Bind('"a\' . Letter . 'c"', true), "refused: \" . Letter)
	AssertThrows(() => TOML_ParseDocument('"a\Bc" = 1' . "`n"), "the document reader refuses the key")
}
Test("toml keys: an uppercase short escape is malformed (uppercase-key-escapes)", _TUKE_Refused)

_TUKE_Accepted() {
	for Letter, Code in Map("b", 8, "t", 9, "n", 10, "f", 12, "r", 13, '"', 34, "\", 92) {
		Parts := TOML_ParseKeyPath('"a\' . Letter . 'c"', true)
		AssertEqual(1, Parts.Length)
		AssertEqual("a" . Chr(Code) . "c", Parts[1], "\" . Letter)
	}
	AssertEqual("a" . Chr(0xE9) . "c", TOML_ParseKeyPath('"a\u00E9c"', true)[1])
	AssertEqual("a" . Chr(0xE9) . "c", TOML_ParseKeyPath('"a\U000000E9c"', true)[1], "\U is the long escape, not a case of \u")
}
Test("toml keys: every lowercase escape is still read (uppercase-key-escapes)", _TUKE_Accepted)
