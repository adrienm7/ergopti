; tests/unit/core/ui/windows/terminal_output/test_terminal_measures.ahk

; ==============================================================================
; MODULE: Terminal Buffers That Act When Measured
; DESCRIPTION:
; Two letters whose native owner, watcher or sender keeps a buffer it was given, and
; acts at each moment the custody measures it (terminal_measures_body.ahk): the owner,
; the record or a letter changes, or the buffer tells another size. None of these
; moments gives packets, or takes letters, that are no longer the planned ones. A line
; is the answer, what is still held, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TerminalMeasuresPiece {
	static Begun := " begin(7,901/40/77,20480,2048)"
	static Serialized := " serialize(7,901/40/77,501,81920,2048)"
	static Pending := " | kept 1 0/4 pending 4 of 501"
	static Planned := "peek(901,0,1) route checked plan(7,901,40,ab,2,24)"
	static Copied := " copy(160) copy(160)"
	static Replaced := "raised The callback replaced the original terminal record binding."
	static Uncertain := " unknown uncertain 901/24 901/40/77 of its record"
	static Refused := "several moments, accepted at none, then "
}

; Each line of the report.
_TerminalMeasures_Lines() {
	P := TerminalMeasuresPiece
	return [
		"copies, owner while a buffer is measured", P.Refused . "Map 501 of 4 |",
		"copies, clone while a buffer is measured", P.Refused . "Map 501 of 4 |",
		"copies, forgotten while a buffer is measured", P.Refused . "Map 501 of 4 |",
		"copies, record while a buffer is measured", P.Refused . "Map 501 of 4 |",
		"copies, letter changed while a buffer is measured", P.Refused . "Map 501 of 4 |",
		"record replaced while the native packets are measured", P.Replaced . P.Pending . P.Uncertain . " | " . P.Planned . P.Begun . P.Serialized . " copy(24)",
		"letters sent, private copy of another size", P.Refused . "1 |",
		"letters sent, public copy of another size", P.Refused . "1 |",
		"kept copy changed while the sent one is measured", "raised The terminal key packets changed an immutable detached packet byte." . P.Pending . " unknown consumer blocked attempting 0 | " . P.Planned . P.Begun . P.Serialized . " before_owned copy(160) after_owned before_public copy(160) after_public" . P.Copied,
		"letters counted again once compared", "sent all the same after 1 of the comparisons |",
		"record forgotten once the packets are made", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . " consumer blocked attempting 0 | " . P.Planned . P.Begun . P.Serialized . P.Copied . " copy(24)",
		"attempt whose count is half written", "Map 501 of 4" . P.Pending . " | " . P.Planned . P.Begun,
		"packets whose count is half written", "Map 501 of 4" . P.Pending . " | " . P.Planned . P.Begun . P.Serialized . P.Copied
	]
}

_TerminalMeasures_All() {
	AssertChildReport(_TerminalMeasures_Lines(), TestReportOfChild("fixtures\core\ui\terminal_measures_body.ahk"))
}
Test("terminal custody: nothing passes while a buffer is being measured (terminal-measures)", _TerminalMeasures_All)
