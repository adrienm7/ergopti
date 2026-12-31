; tests/unit/core/text/toml/steps/test_toml_reader_alone.ahk

; ==============================================================================
; MODULE: TOML Reader Without the Profiler
; DESCRIPTION:
; A worker loads the TOML reader and not the profiler: a file reads right all the
; same, and the number of documents read starts at zero (toml_alone_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_TomlAlone_Reads() => AssertChildReport(["profiler", "absent", "documents read", "0", "a", "1"],
	TestReportOfChild("fixtures\core\text\toml_alone_body.ahk"))
Test("toml: a file reads right without the profiler, and no document was read before (toml-alone)", _TomlAlone_Reads)
