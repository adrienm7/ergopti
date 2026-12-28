; tests/unit/core/ui/windows/terminal_output/test_terminal_text_failures.ahk

; ==============================================================================
; MODULE: Terminal Failures That Are No Error
; DESCRIPTION:
; Two letters whose sender or native owner fails by raising a text
; (terminal_text_failures_body.ahk). What was typed is as unknown as after an Error:
; the letters are never asked for a second time. A line is the answers, what is still
; held, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TerminalTextFailuresPiece {
	static Begun := " begin(7,901/40/77,20480,2048)"
	static Serialized := " serialize(7,901/40/77,501,81920,2048)"
	static Pending := " | kept 1 0/4 pending 4 of 501"
	static Planned := "peek(901,0,1) route checked plan(7,901,40,ab,2,24)"
	static Copied := " copy(160) copy(160)"
}

; Each line of the report.
_TerminalTextFailures_Lines() {
	P := TerminalTextFailuresPiece
	return [
		"TerminalOutputConsumer whose emitter raises a text", "raised a text, 0, 0, 0" . P.Pending . " consumer blocked attempting 0 | " . P.Planned . P.Begun . " fails",
		"TerminalOutputPacketConsumer whose emitter raises a text", "raised a text, 0, 0, 0" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Planned . P.Begun . P.Serialized . P.Copied . " fails",
		"packets whose sender raises a text", "raised a text, 0" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Planned . P.Begun . P.Serialized . P.Copied . P.Copied . " fails",
		"acknowledge raising a text", "Map, Map 501 of 4, raised a text, 0" . P.Pending . " unknown | " . P.Planned . P.Begun . " fails",
		"begin raising a text", "Map, raised a text, 0 | kept 1 0/4 pending 4 of 0 unknown | " . P.Planned . " fails",
		"cancel raising a text", "Map, raised a text, 0 | kept 1 0/4 unknown | " . P.Planned . " fails",
		"consume raising a text", "Map, Map 501 of 4, 1, raised a text, 0 | kept 1 4/4 unknown | " . P.Planned . P.Begun . " acknowledge(7,901/40/77,501,4) fails",
		"plan raising a text", "raised a text | kept 0 uncertain 901/24 0/0/0 | peek(901,0,1) route checked fails copy(24)",
		"serialize raising a text", "Map, Map 501 of 4, raised a text, 0" . P.Pending . " unknown | " . P.Planned . P.Begun . " fails"
	]
}

_TerminalTextFailures_All() {
	AssertChildReport(_TerminalTextFailures_Lines(), TestReportOfChild("fixtures\core\ui\terminal_text_failures_body.ahk"))
}
Test("terminal custody: a failure that is no Error types nothing twice (terminal-text-failures)", _TerminalTextFailures_All)
