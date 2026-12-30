; tests/unit/core/text/test_toml_inline_multiline_array.ahk

; ==============================================================================
; MODULE: Multi-line Array Inside An Inline Table
; DESCRIPTION:
; An array value of an inline table may span lines. The parser collected lines
; only for a value opening with a bracket, so the settings of such a table were
; read wrong.
; ==============================================================================

#Requires AutoHotkey v2.0

_TIMA_Parse() {
	Path := A_Temp . "\ergopti_test_inline_multiline_" . A_TickCount . ".toml"
	FileAppend('[s]`nt = { a = 1, x = [`n  1,`n  2,`n], y = "z" }`nnext = 3`n', Path, "UTF-8-RAW")
	try Sections := ParseTomlFile(Path)
	finally FileDelete(Path)
	Table := Sections["s"]["t"]
	AssertEqual(1, Table["a"])
	AssertEqual(2, Table["x"].Length, "both members of the array")
	AssertEqual("z", Table["y"], "the key after the array")
	AssertEqual(3, Sections["s"]["next"], "the next key is not swallowed")
}
Test("toml: a multi-line array inside an inline table is read (toml-inline-multiline-array)", _TIMA_Parse)
