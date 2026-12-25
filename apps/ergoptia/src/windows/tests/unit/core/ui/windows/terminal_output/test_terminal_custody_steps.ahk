; tests/unit/core/ui/windows/terminal_output/test_terminal_custody_steps.ahk

; ==============================================================================
; MODULE: Terminal Custody
; DESCRIPTION:
; Two letters planned, attempted, serialized, acknowledged and settled over a
; stand-in of the native owner (terminal_custody_body.ahk), with each call refused,
; unknown, raising, or during which somebody else changes the record. A line is the
; answer of each turn, what is still held, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TerminalCustodyPiece {
	static Planned := "peek(901,0,0) route checked plan(7,901,40,ab,2,24)"
	static Ported := "peek(901,0,1) route checked plan(7,901,40,ab,2,24)"
	static Begun := " begin(7,901/40/77,20480,2048)"
	static Serialized := " serialize(7,901/40/77,501,81920,2048)"
	static Copied := " copy(160) copy(160)"
	static Settled := " consume(7,901/40/77)"
	static Acknowledged := " acknowledge(7,901/40/77,501,4)"
	static Uncertain := " unknown uncertain 901/24 901/40/77 of its record consumer blocked "
	static Replaced := "raised The callback replaced the original terminal record binding., 0"
	static Changed := "raised The terminal custody handle changed its owned identity., 0"
	static Pending := " kept 1 0/4 pending 4 of 501"
	static Port := "raised An injected output emitter requires an explicit protocol test port."
}

; The letters, each call refused.
_TerminalCustody_Refused() {
	P := TerminalCustodyPiece
	return ["letters without plan1 answering Integer 2", "no plan | kept 0 consumer 0 |",
		"letters without begin1 answering Integer 2", "0, 1 | kept 0 4/4 consumer retired 4 |" . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,502,4)" . P.Settled,
		"letters without emit1 answering Integer 2", "0, raised The emitter did not return an exact accepted prefix. | kept 1 2/4 pending 2 of 502 consumer blocked attempting 4 | acknowledge(7,901/40/77,501,2)" . P.Begun . " emit(2 units 2)",
		"letters without acknowledge1 answering Integer 2", "0, 1 | kept 0 4/4 consumer retired 4 |" . P.Acknowledged . P.Settled,
		"letters without consume1 answering Integer 2", "0, 1 | kept 0 4/4 consumer retired 4 |" . P.Settled,
		"letters without plan1 answering Integer 1", "raised Terminal output custody answered 1 | kept 0 |",
		"letters without begin1 answering Integer 1", "raised Terminal output custody answered 1, 0 | kept 1 0/4 consumer blocked 0 |",
		"letters without emit1 answering Integer 1", "0, raised The emitter did not return an exact accepted prefix. | kept 1 1/4 pending 3 of 502 consumer blocked attempting 4 | acknowledge(7,901/40/77,501,1)" . P.Begun . " emit(3 units 3)",
		"letters without acknowledge1 answering Integer 1", "raised Terminal output custody answered 1, 0 |" . P.Pending . " consumer blocked attempting 4 |",
		"letters without consume1 answering Integer 1", "raised Terminal output custody answered 1, 0 | kept 1 4/4 consumer blocked 4 |",
		"letters without plan1 answering Integer 3", "raised Terminal output planning returned an unknown ACK. | kept 0 uncertain 901/24 901/40/77 | copy(24)",
		"letters without begin1 answering Integer 3", "raised Terminal output attempt returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked 0 |",
		"letters without emit1 answering Integer 3", "0, raised The emitter did not return an exact accepted prefix. | kept 1 3/4 pending 1 of 502 consumer blocked attempting 4 | acknowledge(7,901/40/77,501,3)" . P.Begun . " emit(1 units 1)",
		"letters without acknowledge1 answering Integer 3", "raised Terminal output acknowledgement returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked attempting 4 |",
		"letters without consume1 answering Integer 3", "raised Terminal output retirement returned an unknown ACK., 0 | kept 1 4/4 unknown consumer blocked 4 |",
		"letters without plan1 answering String 0", "raised Terminal output planning returned an unknown ACK. | kept 0 uncertain 901/24 901/40/77 | copy(24)",
		"letters without begin1 answering String 0", "raised Terminal output attempt returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked 0 |",
		"letters without emit1 answering String 0", "raised The emitter did not return an exact accepted prefix., 0 |" . P.Pending . " consumer blocked attempting 0 |",
		"letters without acknowledge1 answering String 0", "raised Terminal output acknowledgement returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked attempting 4 |",
		"letters without consume1 answering String 0", "raised Terminal output retirement returned an unknown ACK., 0 | kept 1 4/4 unknown consumer blocked 4 |",
		"letters without plan1 raising", "raised no plan1 | kept 0 uncertain 901/24 901/40/77 | copy(24)",
		"letters without begin1 raising", "raised no begin1, 0 |" . P.Pending . " unknown consumer blocked 0 |",
		"letters without emit1 raising", "raised no emit1, 0 |" . P.Pending . " consumer blocked attempting 0 |",
		"letters without acknowledge1 raising", "raised no acknowledge1, 0 |" . P.Pending . " unknown consumer blocked attempting 4 |",
		"letters without consume1 raising", "raised no consume1, 0 | kept 1 4/4 unknown consumer blocked 4 |",
		"letters in two without begin2 answering Integer 2", "0, 0, 1 | kept 0 4/4 consumer retired 2 |" . P.Begun . " emit(2 units 2) acknowledge(7,901/40/77,503,2)" . P.Settled,
		"letters in two without emit2 answering Integer 2", "0, 1, 0 | kept 0 4/4 consumer retired 2 | acknowledge(7,901/40/77,502,2)" . P.Settled,
		"letters in two without acknowledge2 answering Integer 2", "0, 0, 1 | kept 0 4/4 consumer retired 2 | acknowledge(7,901/40/77,502,2)" . P.Settled,
		"letters in two without begin2 answering Integer 1", "0, raised Terminal output custody answered 1, 0 | kept 1 2/4 consumer blocked 2 |",
		"letters in two without emit2 answering Integer 1", "0, 0, raised The emitter did not return an exact accepted prefix. | kept 1 3/4 pending 1 of 503 consumer blocked attempting 2 | acknowledge(7,901/40/77,502,1)" . P.Begun . " emit(1 units 1)",
		"letters in two without acknowledge2 answering Integer 1", "0, raised Terminal output custody answered 1, 0 | kept 1 2/4 pending 2 of 502 consumer blocked attempting 2 |",
		"letters in two without begin2 answering Integer 3", "0, raised Terminal output attempt returned an unknown ACK., 0 | kept 1 2/4 pending 2 of 502 unknown consumer blocked 2 |",
		"letters in two without emit2 answering Integer 3", "0, raised The emitter did not return an exact accepted prefix., 0 | kept 1 2/4 pending 2 of 502 consumer blocked attempting 3 |",
		"letters in two without acknowledge2 answering Integer 3", "0, raised Terminal output acknowledgement returned an unknown ACK., 0 | kept 1 2/4 pending 2 of 502 unknown consumer blocked attempting 2 |",
		"letters in two without begin2 answering String 0", "0, raised Terminal output attempt returned an unknown ACK., 0 | kept 1 2/4 pending 2 of 502 unknown consumer blocked 2 |",
		"letters in two without emit2 answering String 0", "0, raised The emitter did not return an exact accepted prefix., 0 | kept 1 2/4 pending 2 of 502 consumer blocked attempting 0 |",
		"letters in two without acknowledge2 answering String 0", "0, raised Terminal output acknowledgement returned an unknown ACK., 0 | kept 1 2/4 pending 2 of 502 unknown consumer blocked attempting 2 |",
		"letters in two without begin2 raising", "0, raised no begin2, 0 | kept 1 2/4 pending 2 of 502 unknown consumer blocked 2 |",
		"letters in two without emit2 raising", "0, raised no emit2, 0 | kept 1 2/4 pending 2 of 502 consumer blocked attempting 2 |",
		"letters in two without acknowledge2 raising", "0, raised no acknowledge2, 0 | kept 1 2/4 pending 2 of 502 unknown consumer blocked attempting 2 |"]
}

; The letters, somebody else at work.
_TerminalCustody_Changed() {
	P := TerminalCustodyPiece
	return ["letters, owner during peek1", "raised The terminal route owner changed before planning. | kept 0 | peek(901,0,0) route checked",
		"letters, generation during peek1", "raised The terminal route owner changed before planning. | kept 0 | peek(901,0,0) route checked",
		"letters, again during peek1", "1, 0 | kept 0 4/4 consumer retired 4 | peek(901,0,0) plan again 0 route checked plan(7,901,40,ab,2,24)" . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, owner during plan1", "raised Terminal output planning returned an invalid owned key. | kept 0 uncertain 901/24 901/40/77 | " . P.Planned . " copy(24)",
		"letters, generation during plan1", "raised Terminal output planning returned an invalid owned key. | kept 0 uncertain 901/24 901/40/77 | " . P.Planned . " copy(24)",
		"letters, again during plan1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . " plan again 0" . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, owner during begin1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, generation during begin1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, handle during begin1", P.Changed . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Planned . P.Begun . " copy(24)",
		"letters, record during begin1", P.Changed . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Planned . P.Begun . " copy(24)",
		"letters, both during begin1", P.Replaced . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Planned . P.Begun . " copy(24)",
		"letters, clone during begin1", P.Replaced . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Planned . P.Begun . " copy(24)",
		"letters, forgotten during begin1", P.Replaced . " | kept 0 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Planned . P.Begun . " copy(24)",
		"letters, handles during begin1", "0, 0 |" . P.Pending . " consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters, attempt during begin1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, again during begin1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " service again 0, cancel 0 emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, owner during emit1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, generation during emit1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, handle during emit1", P.Changed . " |" . P.Pending . " consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters, record during emit1", P.Changed . " |" . P.Pending . " consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters, both during emit1", "raised The output attempt changed its immutable identity., 0 |" . P.Pending . " consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters, clone during emit1", "1, 0 | kept 0 0/4 pending 4 of 501 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, forgotten during emit1", "0, 0 | kept 0 0/4 pending 4 of 501 consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters, handles during emit1", "0, 0 |" . P.Pending . " consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters, attempt during emit1", "raised Item has no value., 0 |" . P.Pending . " consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters, again during emit1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4) service again 0, cancel 0" . P.Acknowledged . P.Settled,
		"letters, owner during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, generation during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, handle during acknowledge1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . " copy(24)",
		"letters, record during acknowledge1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . " copy(24)",
		"letters, both during acknowledge1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . " copy(24)",
		"letters, clone during acknowledge1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . " copy(24)",
		"letters, forgotten during acknowledge1", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . " copy(24)",
		"letters, handles during acknowledge1", 'raised This value of type "Integer" has no property named "__Item"., 0 | kept 1 4/4 consumer blocked 4 | ' . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged,
		"letters, attempt during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, again during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . " service again 0, cancel 0" . P.Settled,
		"letters, owner during consume1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, generation during consume1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, handle during consume1", P.Changed . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled . " copy(24)",
		"letters, record during consume1", P.Changed . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled . " copy(24)",
		"letters, both during consume1", P.Replaced . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled . " copy(24)",
		"letters, clone during consume1", P.Replaced . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled . " copy(24)",
		"letters, forgotten during consume1", P.Replaced . " | kept 0 4/4" . P.Uncertain . "4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled . " copy(24)",
		"letters, handles during consume1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, attempt during consume1", "1, 0 | kept 0 4/4 consumer retired attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"letters, again during consume1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled . " service again 0, cancel 0"]
}

; The packets of Windows, each call refused.
_TerminalCustody_PacketsRefused() {
	P := TerminalCustodyPiece
	return ["packets without plan1 answering Integer 2", "no plan | kept 0 consumer 0 |",
		"packets without begin1 answering Integer 2", "0, 1 | kept 0 4/4 consumer retired 4 |" . P.Begun . " serialize(7,901/40/77,502,81920,2048)" . P.Copied . " emit(4 packets 160) acknowledge(7,901/40/77,502,4)" . P.Settled,
		"packets without serialize1 answering Integer 2", "raised Native packet serialization refused; the unsent attempt remains pending., 0 |" . P.Pending . " consumer blocked attempting 0 |",
		"packets without emit1 answering Integer 2", "0, raised Packet delivery did not retain an exact owned accepted prefix. | kept 1 2/4 pending 2 of 502 unknown consumer blocked attempting 2 | acknowledge(7,901/40/77,501,2)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(80) copy(80) emit(2 packets 80)",
		"packets without acknowledge1 answering Integer 2", "0, 1 | kept 0 4/4 consumer retired 4 |" . P.Acknowledged . P.Settled,
		"packets without consume1 answering Integer 2", "0, 1 | kept 0 4/4 consumer retired 4 |" . P.Settled,
		"packets without plan1 answering Integer 1", "raised Terminal output custody answered 1 | kept 0 |",
		"packets without begin1 answering Integer 1", "raised Terminal output custody answered 1, 0 | kept 1 0/4 consumer blocked 0 |",
		"packets without serialize1 answering Integer 1", "raised Terminal output custody answered 1, 0 |" . P.Pending . " consumer blocked attempting 0 |",
		"packets without emit1 answering Integer 1", "0, raised Packet delivery did not retain an exact owned accepted prefix. | kept 1 1/4 pending 3 of 502 unknown consumer blocked attempting 1 | acknowledge(7,901/40/77,501,1)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(120) copy(120) emit(3 packets 120)",
		"packets without acknowledge1 answering Integer 1", "raised Terminal output custody answered 1, 0 |" . P.Pending . " consumer blocked attempting 4 |",
		"packets without consume1 answering Integer 1", "raised Terminal output custody answered 1, 0 | kept 1 4/4 consumer blocked 4 |",
		"packets without plan1 answering Integer 3", "raised Terminal output planning returned an unknown ACK. | kept 0 uncertain 901/24 901/40/77 | copy(24)",
		"packets without begin1 answering Integer 3", "raised Terminal output attempt returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked 0 |",
		"packets without serialize1 answering Integer 3", "raised Native packet serialization returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"packets without emit1 answering Integer 3", "0, raised Packet delivery did not retain an exact owned accepted prefix. | kept 1 3/4 pending 1 of 502 unknown consumer blocked attempting 3 | acknowledge(7,901/40/77,501,3)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(40) copy(40) emit(1 packets 40)",
		"packets without acknowledge1 answering Integer 3", "raised Terminal output acknowledgement returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked attempting 4 |",
		"packets without consume1 answering Integer 3", "raised Terminal output retirement returned an unknown ACK., 0 | kept 1 4/4 unknown consumer blocked 4 |",
		"packets without plan1 answering String 0", "raised Terminal output planning returned an unknown ACK. | kept 0 uncertain 901/24 901/40/77 | copy(24)",
		"packets without begin1 answering String 0", "raised Terminal output attempt returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked 0 |",
		"packets without serialize1 answering String 0", "raised Native packet serialization returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"packets without emit1 answering String 0", "raised Packet delivery did not retain an exact owned accepted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"packets without acknowledge1 answering String 0", "raised Terminal output acknowledgement returned an unknown ACK., 0 |" . P.Pending . " unknown consumer blocked attempting 4 |",
		"packets without consume1 answering String 0", "raised Terminal output retirement returned an unknown ACK., 0 | kept 1 4/4 unknown consumer blocked 4 |",
		"packets without plan1 raising", "raised no plan1 | kept 0 uncertain 901/24 901/40/77 | copy(24)",
		"packets without begin1 raising", "raised no begin1, 0 |" . P.Pending . " unknown consumer blocked 0 |",
		"packets without serialize1 raising", "raised no serialize1, 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"packets without emit1 raising", "raised no emit1, 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"packets without acknowledge1 raising", "raised no acknowledge1, 0 |" . P.Pending . " unknown consumer blocked attempting 4 |",
		"packets without consume1 raising", "raised no consume1, 0 | kept 1 4/4 unknown consumer blocked 4 |"]
}

; The packets, somebody else at work.
_TerminalCustody_PacketsChanged1() {
	P := TerminalCustodyPiece
	return ["packets, owner during peek1", "raised The terminal route owner changed before planning. | kept 0 | peek(901,0,1) route checked",
		"packets, generation during peek1", "raised The terminal route owner changed before planning. | kept 0 | peek(901,0,1) route checked",
		"packets, again during peek1", "1, 0 | kept 0 4/4 consumer retired 4 | peek(901,0,1) plan again 0 route checked plan(7,901,40,ab,2,24)" . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, owner during plan1", "raised Terminal output planning returned an invalid owned key. | kept 0 uncertain 901/24 901/40/77 | " . P.Ported . " copy(24)",
		"packets, generation during plan1", "raised Terminal output planning returned an invalid owned key. | kept 0 uncertain 901/24 901/40/77 | " . P.Ported . " copy(24)",
		"packets, again during plan1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . " plan again 0" . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, owner during begin1", "raised The native packet receipt changed its exact owned ABI identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized,
		"packets, generation during begin1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, handle during begin1", P.Changed . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Ported . P.Begun . " copy(24)",
		"packets, record during begin1", P.Changed . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Ported . P.Begun . " copy(24)",
		"packets, both during begin1", P.Replaced . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Ported . P.Begun . " copy(24)",
		"packets, clone during begin1", P.Replaced . " | kept 1 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Ported . P.Begun . " copy(24)",
		"packets, forgotten during begin1", P.Replaced . " | kept 0 0/4 pending 0 of 0" . P.Uncertain . "0 | " . P.Ported . P.Begun . " copy(24)",
		"packets, handles during begin1", "raised Packet delivery has no retained original record., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun,
		"packets, attempt during begin1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, again during begin1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . " service again 0, cancel 0" . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, owner during serialize1", "raised The native packet receipt changed its exact owned ABI identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized,
		"packets, generation during serialize1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, handle during serialize1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(24)",
		"packets, record during serialize1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(24)",
		"packets, both during serialize1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(24)",
		"packets, clone during serialize1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(24)",
		"packets, forgotten during serialize1", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(24)",
		"packets, handles during serialize1", "raised Serialization changed the original consumer identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied,
		"packets, attempt during serialize1", "raised Serialization changed the original consumer identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied,
		"packets, again during serialize1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . " service again 0, cancel 0" . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, owner during copy1", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(160)",
		"packets, generation during copy1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, handle during copy1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(160) copy(24)",
		"packets, record during copy1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(160) copy(24)",
		"packets, both during copy1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(160) copy(24)",
		"packets, clone during copy1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(160) copy(24)",
		"packets, forgotten during copy1", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . " copy(160) copy(24)",
		"packets, handles during copy1", "raised Serialization changed the original consumer identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied,
		"packets, attempt during copy1", "raised Serialization changed the original consumer identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied,
		"packets, again during copy1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . " copy(160) service again 0, cancel 0 copy(160) emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, owner during copy2", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied,
		"packets, generation during copy2", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, handle during copy2", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " copy(24)",
		"packets, record during copy2", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " copy(24)",
		"packets, both during copy2", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " copy(24)",
		"packets, clone during copy2", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " copy(24)",
		"packets, forgotten during copy2", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " copy(24)",
		"packets, handles during copy2", "raised Serialization changed the original consumer identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied,
		"packets, attempt during copy2", "raised Serialization changed the original consumer identity., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied,
		"packets, again during copy2", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " service again 0, cancel 0 emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, owner during emit1", "raised The packet receipt is foreign, stale or uncertain., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)",
		"packets, generation during emit1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, handle during emit1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) copy(24)",
		"packets, record during emit1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) copy(24)",
		"packets, both during emit1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) copy(24)",
		"packets, clone during emit1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) copy(24)",
		"packets, forgotten during emit1", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) copy(24)",
		"packets, handles during emit1", "raised Packet delivery did not retain an exact owned accepted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)",
		"packets, attempt during emit1", "raised Packet delivery did not retain an exact owned accepted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)",
		"packets, again during emit1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) service again 0, cancel 0" . P.Acknowledged . P.Settled,
		"packets, owner during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, generation during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, handle during acknowledge1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . " copy(24)",
		"packets, record during acknowledge1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . " copy(24)",
		"packets, both during acknowledge1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . " copy(24)",
		"packets, clone during acknowledge1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . " copy(24)",
		"packets, forgotten during acknowledge1", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . " copy(24)",
		"packets, handles during acknowledge1", 'raised This value of type "Integer" has no property named "__Item"., 0 | kept 1 4/4 unknown consumer blocked 4 | ' . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged,
		"packets, attempt during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, again during acknowledge1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . " service again 0, cancel 0" . P.Settled,
		"packets, owner during consume1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, generation during consume1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, handle during consume1", P.Changed . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled . " copy(24)",
		"packets, record during consume1", P.Changed . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled . " copy(24)"]
}

; The packets, somebody else at work.
_TerminalCustody_PacketsChanged2() {
	P := TerminalCustodyPiece
	return ["packets, both during consume1", P.Replaced . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled . " copy(24)",
		"packets, clone during consume1", P.Replaced . " | kept 1 4/4" . P.Uncertain . "4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled . " copy(24)",
		"packets, forgotten during consume1", P.Replaced . " | kept 0 4/4" . P.Uncertain . "4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled . " copy(24)",
		"packets, handles during consume1", "raised Terminal delivery replaced the original consumer handle., 0 | kept 0 4/4" . P.Uncertain . "retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled . " copy(24)",
		"packets, attempt during consume1", "1, 0 | kept 0 4/4 consumer retired attempting 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"packets, again during consume1", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled . " service again 0, cancel 0"]
}

; What the emitter takes, and the cancellation.
_TerminalCustody_Taken() {
	P := TerminalCustodyPiece
	return ["letters taken by 0", "0, 0, 0 | kept 1 0/4 consumer 0 | " . P.Planned . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,501,0)" . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,502,0)" . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,503,0)",
		"letters taken by 1", "0, 0, 0 | kept 1 3/4 consumer 1 | " . P.Planned . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,501,1)" . P.Begun . " emit(3 units 3) acknowledge(7,901/40/77,502,1)" . P.Begun . " emit(2 units 2) acknowledge(7,901/40/77,503,1)",
		"letters taken by 3", "0, raised The emitter did not return an exact accepted prefix., 0 | kept 1 3/4 pending 1 of 502 consumer blocked attempting 3 | " . P.Planned . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,501,3)" . P.Begun . " emit(1 units 1)",
		"letters taken by 5", "raised The emitter did not return an exact accepted prefix., 0, 0 |" . P.Pending . " consumer blocked attempting 5 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters taken by -1", "raised The emitter did not return an exact accepted prefix., 0, 0 |" . P.Pending . " consumer blocked attempting -1 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters taken by 4", "raised The emitter did not return an exact accepted prefix., 0, 0 |" . P.Pending . " consumer blocked attempting 4 | " . P.Planned . P.Begun . " emit(4 units 4)",
		"letters taken by nobody", "0, 0, 0 | kept 1 0/4 consumer 0 | " . P.Planned,
		"packets taken by 0", "0, 0, 0 | kept 1 0/4 consumer 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) acknowledge(7,901/40/77,501,0)" . P.Begun . " serialize(7,901/40/77,502,81920,2048)" . P.Copied . " emit(4 packets 160) acknowledge(7,901/40/77,502,0)" . P.Begun . " serialize(7,901/40/77,503,81920,2048)" . P.Copied . " emit(4 packets 160) acknowledge(7,901/40/77,503,0)",
		"packets taken by 1", "0, 0, 0 | kept 1 3/4 consumer 1 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) acknowledge(7,901/40/77,501,1)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(120) copy(120) emit(3 packets 120) acknowledge(7,901/40/77,502,1)" . P.Begun . " serialize(7,901/40/77,503,81920,2048) copy(80) copy(80) emit(2 packets 80) acknowledge(7,901/40/77,503,1)",
		"packets taken by 3", "0, raised Packet delivery did not retain an exact owned accepted prefix., 0 | kept 1 3/4 pending 1 of 502 unknown consumer blocked attempting 3 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) acknowledge(7,901/40/77,501,3)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(40) copy(40) emit(1 packets 40)",
		"packets taken by 5", "raised Packet delivery did not retain an exact owned accepted prefix., 0, 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)",
		"packets taken by -1", "raised Packet delivery did not retain an exact owned accepted prefix., 0, 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)",
		"packets taken by 4", "raised Packet delivery did not retain an exact owned accepted prefix., 0, 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)",
		"packets taken by nobody", "0, 0, 0 | kept 1 0/4 consumer 0 | " . P.Ported,
		"letters cancelled", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Planned . " cancel(7,901/40/77)",
		"letters cancelled without cancel1 answering Integer 2", "0, 1, 0 | kept 0 0/4 consumer retired 0 | cancel(7,901/40/77)",
		"letters cancelled without cancel1 answering Integer 1", "raised Terminal output custody answered 1, 1, 0 | kept 0 0/4 consumer retired 0 | cancel(7,901/40/77)",
		"letters cancelled without cancel1 answering Integer 3", "raised Terminal output retirement returned an unknown ACK., 0, 0 | kept 1 0/4 unknown consumer blocked 0 |",
		"letters cancelled without cancel1 answering String 0", "raised Terminal output retirement returned an unknown ACK., 0, 0 | kept 1 0/4 unknown consumer blocked 0 |",
		"letters cancelled without cancel1 raising", "raised no cancel1, 0, 0 | kept 1 0/4 unknown consumer blocked 0 |",
		"letters cancelled after a part", "0, 0 | kept 1 1/4 consumer 1 | " . P.Planned . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,501,1)",
		"letters cancelled, owner during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Planned . " cancel(7,901/40/77)",
		"letters cancelled, generation during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Planned . " cancel(7,901/40/77)",
		"letters cancelled, handle during cancel1", P.Changed . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Planned . " cancel(7,901/40/77) copy(24)",
		"letters cancelled, record during cancel1", P.Changed . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Planned . " cancel(7,901/40/77) copy(24)",
		"letters cancelled, both during cancel1", P.Replaced . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Planned . " cancel(7,901/40/77) copy(24)",
		"letters cancelled, clone during cancel1", P.Replaced . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Planned . " cancel(7,901/40/77) copy(24)",
		"letters cancelled, forgotten during cancel1", P.Replaced . ", 0 | kept 0 0/4" . P.Uncertain . "0 | " . P.Planned . " cancel(7,901/40/77) copy(24)",
		"letters cancelled, handles during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Planned . " cancel(7,901/40/77)",
		"letters cancelled, attempt during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired attempting 0 | " . P.Planned . " cancel(7,901/40/77)",
		"letters cancelled, again during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Planned . " cancel(7,901/40/77) service again 0, cancel 0",
		"packets cancelled", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Ported . " cancel(7,901/40/77)",
		"packets cancelled without cancel1 answering Integer 2", "0, 1, 0 | kept 0 0/4 consumer retired 0 | cancel(7,901/40/77)",
		"packets cancelled without cancel1 answering Integer 1", "raised Terminal output custody answered 1, 0, 0 | kept 1 0/4 consumer blocked 0 |",
		"packets cancelled without cancel1 answering Integer 3", "raised Terminal output retirement returned an unknown ACK., 0, 0 | kept 1 0/4 unknown consumer blocked 0 |",
		"packets cancelled without cancel1 answering String 0", "raised Terminal output retirement returned an unknown ACK., 0, 0 | kept 1 0/4 unknown consumer blocked 0 |",
		"packets cancelled without cancel1 raising", "raised no cancel1, 0, 0 | kept 1 0/4 unknown consumer blocked 0 |",
		"packets cancelled after a part", "0, 0 | kept 1 1/4 consumer 1 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160) acknowledge(7,901/40/77,501,1)",
		"packets cancelled, owner during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Ported . " cancel(7,901/40/77)",
		"packets cancelled, generation during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Ported . " cancel(7,901/40/77)",
		"packets cancelled, handle during cancel1", P.Changed . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Ported . " cancel(7,901/40/77) copy(24)",
		"packets cancelled, record during cancel1", P.Changed . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Ported . " cancel(7,901/40/77) copy(24)",
		"packets cancelled, both during cancel1", P.Replaced . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Ported . " cancel(7,901/40/77) copy(24)",
		"packets cancelled, clone during cancel1", P.Replaced . ", 0 | kept 1 0/4" . P.Uncertain . "0 | " . P.Ported . " cancel(7,901/40/77) copy(24)",
		"packets cancelled, forgotten during cancel1", P.Replaced . ", 0 | kept 0 0/4" . P.Uncertain . "0 | " . P.Ported . " cancel(7,901/40/77) copy(24)",
		"packets cancelled, handles during cancel1", "raised Terminal cancellation replaced the original consumer handle., 0, 0 | kept 0 0/4" . P.Uncertain . "retired 0 | " . P.Ported . " cancel(7,901/40/77) copy(24)",
		"packets cancelled, attempt during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired attempting 0 | " . P.Ported . " cancel(7,901/40/77)",
		"packets cancelled, again during cancel1", "1, 0, 0 | kept 0 0/4 consumer retired 0 | " . P.Ported . " cancel(7,901/40/77) service again 0, cancel 0",
		"an emitter without a port", P.Port . " | kept 0 |"]
}

; The entries out of their order, and the sizes of the native answers.
_TerminalCustody_Order() {
	P := TerminalCustodyPiece
	return ["letters", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Planned . P.Begun . " emit(4 units 4)" . P.Acknowledged . P.Settled,
		"packets", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . " emit(4 packets 160)" . P.Acknowledged . P.Settled,
		"letters in two", "0, 1, 0 | kept 0 4/4 consumer retired 2 | " . P.Planned . P.Begun . " emit(4 units 4) acknowledge(7,901/40/77,501,2)" . P.Begun . " emit(2 units 2) acknowledge(7,901/40/77,502,2)" . P.Settled,
		"no plan", "0, 0, 0, 0, 0 | kept 0 |",
		"plan twice", "Map, 0 | kept 1 0/4 | " . P.Planned,
		"settle early", "Map, 0, Map 501 of 4, 0, 0, 1, 0, 0 | kept 1 1/4 | " . P.Planned . P.Begun . " acknowledge(7,901/40/77,501,1)",
		"begin twice", "Map, Map 501 of 4, 0 |" . P.Pending . " | " . P.Planned . P.Begun,
		"begin at the end", "Map, Map 501 of 4, 1, 0, 0, 1, 0 | kept 0 4/4 | " . P.Planned . P.Begun . P.Acknowledged . P.Settled,
		"acknowledge before", "Map, 0 | kept 1 0/4 | " . P.Planned,
		"acknowledge too much", "Map, Map 501 of 4, raised An exact output acceptance prefix is required., raised An exact output acceptance prefix is required., raised An exact output acceptance prefix is required., 1 | kept 1 4/4 | " . P.Planned . P.Begun . P.Acknowledged,
		"serialize before", "Map, 0 | kept 1 0/4 | " . P.Planned,
		"serialize another", "Map, Map 501 of 4, raised Only the exact retained attempt may receive native packets. |" . P.Pending . " | " . P.Planned . P.Begun,
		"serialize twice", "Map, Map 501 of 4, Map 501 of 4, 0 |" . P.Pending . " | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"acknowledge a copy", "Map, Map 501 of 4, Map 501 of 4, raised A foreign attempt cannot acknowledge an owned packet copy. |" . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"acknowledge a copy of letters", "Map, Map 501 of 4, 1 | kept 1 1/4 | " . P.Planned . P.Begun . " acknowledge(7,901/40/77,501,1)",
		"cancel at once", "Map, 1, 0, Map | kept 1 0/4 | " . P.Planned . " cancel(7,901/40/77) " . P.Planned,
		"everything while busy", "Map, 1, 0, 0, 0, 0, 0 | kept 1 0/4 busy | " . P.Planned,
		"everything while unknown", "Map, 1, 0, 0, 0, 0, 0 | kept 1 0/4 unknown | " . P.Planned,
		"everything while pending", "Map, 1, 0, raised An owned output attempt receipt is required., raised The output attempt changed its immutable identity., 0, 0 | kept 1 0/4 pending 0 of 0 | " . P.Planned,
		"plan of nothing", "0 | kept 0 | peek(901,0,0)",
		"plan by a port, number 0", "raised Terminal output planning returned an invalid owned key. | kept 0 uncertain 901/24 901/40/0 | peek(901,0,1) route checked port plan(2) copy(24)",
		"plan by a port, refused", "0 | kept 0 | peek(901,0,1) route checked port plan(2)",
		"plan with a key of 0", "raised The native terminal key changed its ABI size. | kept 0 uncertain 901/0 0/0/0 | peek(901,0,1) route checked",
		"plan with a key of 16", "raised The native terminal key changed its ABI size. | kept 0 uncertain 901/16 0/0/0 | peek(901,0,1) route checked copy(16)",
		"plan with a key of 32", "raised The native terminal key changed its ABI size. | kept 0 uncertain 901/32 0/0/0 | peek(901,0,1) route checked copy(24)",
		"begin with other Units", "Map, raised The output attempt buffers violate their exact ABI bounds. | kept 1 0/4 pending 4 of 0 unknown | " . P.Ported . P.Begun,
		"begin with other Count", "Map, raised The output attempt buffers violate their exact ABI bounds. | kept 1 0/4 pending 4 of 0 unknown | " . P.Ported . P.Begun,
		"begin with other Attempt", "Map, raised The output attempt buffers violate their exact ABI bounds. | kept 1 0/4 pending 4 of 0 unknown | " . P.Ported . P.Begun,
		"status 0", "1, 1 | kept 0 |",
		"status 1", "1, raised Terminal output custody answered 1 | kept 0 |",
		"status 2", "1, 0 | kept 0 |",
		"status 3", "0, raised Terminal output custody answered 3 | kept 0 |",
		"status 4", "1, 0 | kept 0 |",
		"status 5", "1, 0 | kept 0 |",
		"status 6", "1, raised Terminal output custody answered 6 | kept 0 |",
		"status 7", "0, raised Terminal output custody answered 7 | kept 0 |",
		"status 8", "1, 0 | kept 0 |"]
}

_TerminalCustody_All() {
	Expected := _TerminalCustody_Refused()
	Expected.Push(_TerminalCustody_Changed()*)
	Expected.Push(_TerminalCustody_PacketsRefused()*)
	Expected.Push(_TerminalCustody_PacketsChanged1()*)
	Expected.Push(_TerminalCustody_PacketsChanged2()*)
	Expected.Push(_TerminalCustody_Taken()*)
	Expected.Push(_TerminalCustody_Order()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\terminal_custody_body.ahk"))
}
Test("terminal custody: a letter whose fate is unknown is never sent again nor settled (terminal-custody-steps)", _TerminalCustody_All)
