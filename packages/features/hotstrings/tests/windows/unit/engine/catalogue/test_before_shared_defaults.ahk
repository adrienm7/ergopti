; tests/unit/hotstrings/engine/catalogue/test_before_shared_defaults.ahk

; ==============================================================================
; MODULE: The Hotstring Defaults Before They Are Read
; DESCRIPTION:
; Until the shared defaults are read, the delay, the color and the glyph are empty: what
; reads one too early shows nothing or stops, and never a made-up value. The suite has
; read them long before its first test, hence a process of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

_BSD_NothingInvented() {
	AssertChildReport([
		"delay", "<>", "color", "<>", "dynamic delay", "<>", "glyph", "<>", "glyph name", "<>",
		"longest glyph", "<>", "former word delimiters", "<>", "former consumed delimiters", "<>",
		"trigger", "checked §", "refused trigger", "ValueError: refused, magic key still checked §"
	], TestReportOfChild("fixtures\hotstrings\before_shared_defaults_body.ahk"))
}
Test("hotstring defaults: nothing is made up before the shared defaults are read (hotstring-defaults-start)", _BSD_NothingInvented)
