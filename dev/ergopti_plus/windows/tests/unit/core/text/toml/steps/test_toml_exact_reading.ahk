; tests/unit/core/text/toml/steps/test_toml_exact_reading.ahk

; ==============================================================================
; MODULE: TOML Without Its Shortcuts
; DESCRIPTION:
; The document reader takes a plain line, and a plain list of members, by one
; native match. When the engine gives up on a very long one, the lexer reads it
; character by character: every text must give the same document either way.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_TomlExact_SameReport() {
	Expected := [], Exact := TestReportOfChild("fixtures\core\text\toml_exact_body.ahk")
	for Label, Told in TestReportOfChild("fixtures\core\text\toml_reading_body.ahk")
		; What the shortcuts save is the only thing that may differ.
		if InStr(Label, "counted") == 1
			Exact.Delete(Label)
		else
			Expected.Push(Label, Told)
	AssertTrue(Expected.Length > 400, "the report holds every text")
	AssertChildReport(Expected, Exact)
}
Test("toml: every text is read the same when the native matches give up (toml-exact)", _TomlExact_SameReport)
