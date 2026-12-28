; tests/unit/core/logger/edges/test_text_without_values.ahk

; ==============================================================================
; MODULE: Log Text Without Values Test
; DESCRIPTION:
; A text logged alone is written as it is: a brace the user typed, written « {{} »
; in what Windows is sent, must read the same in the log.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\isolated_logger.ahk

_LgEd_BracesAlone(Probe) {
	LoggerInfo("T", "sent {{}a{}} {1}")
	LoggerInfo("T", "sent {{}{1}{}}", "a")
	_LogIso_Lines(["[INFO] [T] sent {{}a{}} {1}", "[INFO] [T] sent {a}"], Probe.Lines, "alone, then with a value")
}
Test("logger lines: a text without values keeps its braces (text-without-values)", () => _LogIso_Run(_LgEd_BracesAlone))
