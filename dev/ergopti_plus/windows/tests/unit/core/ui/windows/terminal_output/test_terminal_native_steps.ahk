; tests/unit/core/ui/windows/terminal_output/test_terminal_native_steps.ahk

; ==============================================================================
; MODULE: Terminal Native Calls
; DESCRIPTION:
; Two letters from their plan to their end in a process that has done nothing yet
; (terminal_native_body.ahk): each native call with the type and the value of each
; of its arguments. A line is the answer, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

_TerminalNative_All() {
	Planned := "peek(901,0,0) route checked PlanTerminalOutput<UInt64 7 UInt64 901 UInt64 40 Ptr 6 bytes UInt 2 Ptr 24 bytes Int> plan(7,901,40,ab,2,24)"
	Key := "UInt64 7 Ptr 24 bytes"
	Canceled := "0, 1 | kept 0 0/4 consumer retired 0 | " . Planned . " CancelTerminalOutput<" . Key . " Int> cancel(7,901/40/77)"
	Copied := " RtlMoveMemory<Ptr 160 bytes Ptr 81920 bytes UPtr 160> copy(160) RtlMoveMemory<Ptr 160 bytes Ptr 160 bytes UPtr 160> copy(160)"
	AssertChildReport(["first letters", "Map | " . Planned,
		"letters nobody takes", Canceled,
		"packets nobody takes", Canceled,
		"letters to their end", "160 1 1 | kept 0 4/4 | " . Planned
			. " BeginTerminalOutputAttempt<" . Key . " Ptr 20480 bytes UInt 2048 Ptr 4 bytes Ptr 8 bytes Int> begin(7,901/40/77,20480,2048)"
			. " SerializeTerminalOutputAttempt<" . Key . " UInt64 501 Ptr 81920 bytes UInt 2048 Ptr 4 bytes Int> serialize(7,901/40/77,501,81920,2048)"
			. Copied . " AcknowledgeTerminalOutput<" . Key . " UInt64 501 UInt 4 Int> acknowledge(7,901/40/77,501,4)"
			. " ConsumeTerminalOutput<" . Key . " Int> consume(7,901/40/77)"
	], TestReportOfChild("fixtures\core\ui\terminal_native_body.ahk"))
}
Test("terminal native calls: each letter reaches the native owner whole, from a first run (terminal-native-steps)", _TerminalNative_All)
