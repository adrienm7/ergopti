; tests/unit/core/ui/windows/terminal_output/test_sender_doubles_steps.ahk

; ==============================================================================
; MODULE: Terminal Sender In Other Hands
; DESCRIPTION:
; The sender of the packets asked by itself, without the consumer that watches it
; (terminal_sender_doubles_body.ahk): a record that changed, a number of packets out
; of its bounds or a copy that came out wrong sends nothing. A line is the answer,
; what is still held, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class SenderDoublesPiece {
	static Bounded := "raised The terminal key packets requires a bounded nonempty owned suffix."
	static Observer := "raised The copy observer changed retained native attempt custody."
	static Differ := "raised Native packet bytes differ from the retained canonical output suffix."
	static Given := " send(4x40 in 160)"
	static Pending := " | kept 1 0/4 pending 4 of 501"
	static Copied := "RtlMoveMemory<Ptr Ptr UPtr 160 > copy(160)"
}

; Each line of the report.
_SenderDoubles_Lines() {
	P := SenderDoublesPiece
	return [
		"sent", "4" . P.Pending . " busy | " . P.Copied . " " . P.Copied . P.Given,
		"sent, the sender raising", "raised no keys" . P.Pending . " busy unknown | " . P.Copied . " " . P.Copied . P.Given,
		"record forgotten", "raised The callback replaced the original terminal record binding. | kept 0 0/4 pending 4 of 501 busy unknown uncertain 901/24 901/40/77 of its record | RtlMoveMemory<Ptr Ptr UPtr 24 > copy(24)",
		"record nobody holds", P.Observer . P.Pending . " unknown |",
		"count in words", P.Bounded . P.Pending . " busy unknown |",
		"first copy wrong", P.Differ . P.Pending . " busy unknown | " . P.Copied,
		"second copy wrong", P.Differ . P.Pending . " busy unknown | " . P.Copied . " " . P.Copied,
		"first copy changed at the second", P.Differ . P.Pending . " busy unknown | " . P.Copied . " " . P.Copied,
		"record changed at the first copy", P.Observer . " | kept 1 0/4 busy unknown | " . P.Copied,
		"0 packets", P.Bounded . " | kept 1 0/4 pending 0 of 501 busy unknown |",
		"1 packets", "1 | kept 1 0/4 pending 1 of 501 busy | RtlMoveMemory<Ptr Ptr UPtr 40 > copy(40) RtlMoveMemory<Ptr Ptr UPtr 40 > copy(40) send(1x40 in 40)",
		"2048 packets", "2048 | kept 1 0/4 pending 2048 of 501 busy | RtlMoveMemory<Ptr Ptr UPtr 81920 > copy(81920) RtlMoveMemory<Ptr Ptr UPtr 81920 > copy(81920) send(2048x40 in 81920)",
		"2049 packets", P.Bounded . " | kept 1 0/4 pending 2049 of 501 busy unknown |",
		"windows", "2 | SendInput<UInt 2 Ptr Int 40 UInt>"
	]
}

_SenderDoubles_All() {
	Expected := _SenderDoubles_Lines()
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\terminal_sender_doubles_body.ahk"))
}
Test("terminal sender: packets that are not exactly the kept ones are not sent (sender-doubles-steps)", _SenderDoubles_All)
