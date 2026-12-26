; tests/unit/core/ui/windows/terminal_output/test_terminal_sender_steps.ahk

; ==============================================================================
; MODULE: Terminal Sender
; DESCRIPTION:
; The packets of two letters given to a chosen sender over a stand-in of the
; native owner (terminal_sender_body.ahk), then with the record or the copies
; changed while each call lasts. A line is the answer of each turn, what is still
; held, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TerminalSenderPiece {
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
	static Given := " send(4x40 in 160 a4 a6 b4 b6)"
	static Bounds := "raised The native key packet call requires exact bounded 64-bit INPUT40 arguments."
}

; What the sender takes.
_TerminalSender_Sent() {
	P := TerminalSenderPiece
	return ["send", "1, 0 | kept 0 4/4 consumer retired 4 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given . P.Acknowledged . P.Settled,
		"send in two", "0, 1, 0 | kept 0 4/4 consumer retired 2 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given . " acknowledge(7,901/40/77,501,2)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(80) copy(80) copy(80) copy(80) send(2x40 in 80 b4 b6) acknowledge(7,901/40/77,502,2)" . P.Settled,
		"send, Integer 0 taken", "0, 0 | kept 1 0/4 consumer 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given . " acknowledge(7,901/40/77,501,0)" . P.Begun . " serialize(7,901/40/77,502,81920,2048)" . P.Copied . P.Copied . P.Given . " acknowledge(7,901/40/77,502,0)",
		"send, Integer 1 taken", "0, 0 | kept 1 2/4 consumer 1 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given . " acknowledge(7,901/40/77,501,1)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(120) copy(120) copy(120) copy(120) send(3x40 in 120 a6 b4 b6) acknowledge(7,901/40/77,502,1)",
		"send, Integer 3 taken", "0, raised The terminal key packets did not return an exact inserted prefix. | kept 1 3/4 pending 1 of 502 unknown consumer blocked attempting 3 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given . " acknowledge(7,901/40/77,501,3)" . P.Begun . " serialize(7,901/40/77,502,81920,2048) copy(40) copy(40) copy(40) copy(40) send(1x40 in 40 b6)",
		"send, Integer 5 taken", "raised The terminal key packets did not return an exact inserted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given,
		"send, Integer -1 taken", "raised The terminal key packets did not return an exact inserted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given,
		"send, String 4 taken", "raised The terminal key packets did not return an exact inserted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given,
		"send, Float 4.0 taken", "raised The terminal key packets did not return an exact inserted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given,
		"send, the sender raising", "raised no keys, 0 |" . P.Pending . " unknown consumer blocked attempting 0 | " . P.Ported . P.Begun . P.Serialized . P.Copied . P.Copied . P.Given]
}

; Somebody else at work before and while the packets are sent.
_TerminalSender_Changed() {
	P := TerminalSenderPiece
	return ["owner during copy3", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"generation during copy3", "1, 0 | kept 0 4/4 consumer retired 4 |" . P.Given . P.Acknowledged . P.Settled,
		"handle during copy3", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"record during copy3", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"both during copy3", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"clone during copy3", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"forgotten during copy3", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 0 |",
		"handles during copy3", "raised Packet delivery did not retain an exact owned accepted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"attempt during copy3", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"again during copy3", "1, 0 | kept 0 4/4 consumer retired 4 |" . P.Given . P.Acknowledged . P.Settled,
		"kept byte during copy3", "raised Native packet bytes differ from the retained canonical output suffix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"shown byte during copy3", "raised The caller changed an immutable native packet byte., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"kept length during copy3", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"shown length during copy3", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"both lengths during copy3", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"count during copy3", "raised The output attempt has an invalid suffix or delivery guard., 0 | kept 1 0/4 pending 3 of 501 unknown consumer blocked attempting 0 |",
		"count as a text during copy3", "raised The terminal key packets changed the original attempt bounds., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"receipt during copy3", "raised The packet receipt is foreign, stale or uncertain., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"its handle during copy3", "raised The terminal key packets changed its retained original handle., 0 |" . P.Pending . P.Uncertain . "attempting 0 |",
		"its flags during copy3", "raised The copy observer changed retained native attempt custody., 0 | kept 1 0/4 unknown consumer blocked attempting 0 |",
		"owner during copy4", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"generation during copy4", "1, 0 | kept 0 4/4 consumer retired 4 |" . P.Given . P.Acknowledged . P.Settled,
		"handle during copy4", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"record during copy4", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"both during copy4", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"clone during copy4", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 |",
		"forgotten during copy4", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 0 |",
		"handles during copy4", "raised Packet delivery did not retain an exact owned accepted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"attempt during copy4", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"again during copy4", "1, 0 | kept 0 4/4 consumer retired 4 |" . P.Given . P.Acknowledged . P.Settled,
		"kept byte during copy4", "raised Native packet bytes differ from the retained canonical output suffix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"shown byte during copy4", "raised The caller changed an immutable native packet byte., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"kept length during copy4", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"shown length during copy4", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"both lengths during copy4", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"count during copy4", "raised The output attempt has an invalid suffix or delivery guard., 0 | kept 1 0/4 pending 3 of 501 unknown consumer blocked attempting 0 |",
		"count as a text during copy4", "raised The terminal key packets changed the original attempt bounds., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"receipt during copy4", "raised The packet receipt is foreign, stale or uncertain., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |",
		"its handle during copy4", "raised The terminal key packets changed its retained original handle., 0 |" . P.Pending . P.Uncertain . "attempting 0 |",
		"its flags during copy4", "raised The copy observer changed retained native attempt custody., 0 | kept 1 0/4 unknown consumer blocked attempting 0 |",
		"owner during send1", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"generation during send1", "1, 0 | kept 0 4/4 consumer retired 4 |" . P.Given . P.Acknowledged . P.Settled,
		"handle during send1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 |" . P.Given . " copy(24)",
		"record during send1", P.Changed . " |" . P.Pending . P.Uncertain . "attempting 0 |" . P.Given . " copy(24)",
		"both during send1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 |" . P.Given . " copy(24)",
		"clone during send1", P.Replaced . " |" . P.Pending . P.Uncertain . "attempting 0 |" . P.Given . " copy(24)",
		"forgotten during send1", P.Replaced . " | kept 0 0/4 pending 4 of 501" . P.Uncertain . "attempting 0 |" . P.Given . " copy(24)",
		"handles during send1", "raised Packet delivery did not retain an exact owned accepted prefix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"attempt during send1", "raised The copy observer changed retained native attempt custody., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"again during send1", "1, 0 | kept 0 4/4 consumer retired 4 |" . P.Given . " service again 0, cancel 0" . P.Acknowledged . P.Settled,
		"sent byte during send1", "raised Native packet bytes differ from the retained canonical output suffix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"kept byte during send1", "raised Native packet bytes differ from the retained canonical output suffix., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"shown byte during send1", "raised The caller changed an immutable native packet byte., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"sent length during send1", "raised The terminal key packets changed detached buffer bounds., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"kept length during send1", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"shown length during send1", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"both lengths during send1", "raised The public packet buffer changed its exact bounds or delivery guards., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"count during send1", "raised The output attempt has an invalid suffix or delivery guard., 0 | kept 1 0/4 pending 3 of 501 unknown consumer blocked attempting 0 |" . P.Given,
		"count as a text during send1", "raised The terminal key packets changed the original attempt bounds., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"receipt during send1", "raised The packet receipt is foreign, stale or uncertain., 0 |" . P.Pending . " unknown consumer blocked attempting 0 |" . P.Given,
		"its handle during send1", "raised The terminal key packets changed its retained original handle., 0 |" . P.Pending . P.Uncertain . "attempting 0 |" . P.Given . " copy(24)",
		"its flags during send1", "raised The copy observer changed retained native attempt custody., 0 | kept 1 0/4 unknown consumer blocked attempting 0 |" . P.Given]
}

; Who may have a sender, and what Windows is given.
_TerminalSender_Asked() {
	P := TerminalSenderPiece
	return ["emitter", "BoundFunc | kept 1 0/4 | peek(901,0,0) route checked plan(7,901,40,ab,2,24)",
		"emitter of a text", "raised The terminal key packets requires an explicitly selected sender callback. | kept 1 0/4 | peek(901,0,0) route checked plan(7,901,40,ab,2,24)",
		"emitter of nobody", "raised The terminal key packets requires an existing original custody record. | kept 0 |",
		"emitter of an uncertain record", "raised The terminal key packets requires an existing original custody record. | kept 1 0/4 unknown | peek(901,0,0) route checked plan(7,901,40,ab,2,24)",
		"emitter given nothing", "raised The packet receipt is foreign, stale or uncertain. | kept 1 0/4 unknown | peek(901,0,0) route checked plan(7,901,40,ab,2,24)",
		"windows", "2 | kept 0 | SendInput(2,1,40)",
		"windows, one refused", "1 | kept 0 | SendInput(2,1,40)",
		"windows, none", "0 | kept 0 |",
		"windows, 2048", "2048 | kept 0 | SendInput(2048,1,40)",
		"windows, wrong 1", P.Bounds . " | kept 0 |",
		"windows, wrong 2", P.Bounds . " | kept 0 |",
		"windows, wrong 3", P.Bounds . " | kept 0 |",
		"windows, wrong 4", P.Bounds . " | kept 0 |",
		"windows, wrong 5", P.Bounds . " | kept 0 |",
		"windows, wrong 6", P.Bounds . " | kept 0 |",
		"windows, wrong 7", P.Bounds . " | kept 0 |",
		"windows, wrong 8", P.Bounds . " | kept 0 |"]
}

_TerminalSender_All() {
	Expected := _TerminalSender_Sent()
	Expected.Push(_TerminalSender_Changed()*)
	Expected.Push(_TerminalSender_Asked()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\terminal_sender_body.ahk"))
}
Test("terminal sender: packets changed by anybody are never acknowledged (terminal-sender-steps)", _TerminalSender_All)
