; tests/unit/core/ui/windows/terminal_output/test_terminal_doubles_steps.ahk

; ==============================================================================
; MODULE: Terminal Custody In Other Hands
; DESCRIPTION:
; Two letters whose native owner answers a wrong number, a wrong size or a wrong
; byte, one at a time; then somebody who comes back during a call, or who changes
; the record between two steps of a delivery (terminal_doubles_body.ahk). A line is
; the answer, what is still held, then what was asked: nothing is sent, asked twice
; or settled after a wrong answer.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TerminalDoublesPiece {
	static Published := "raised The published packet copy changed its bound or current owner."
	static Letter := "raised The caller changed an immutable output unit."
	static Differ := "raised Native packet bytes differ from the retained canonical output suffix."
	static Identity := "raised The native packet receipt changed its exact owned ABI identity."
	static Instance := "raised The terminal custody registry changed its retained record instance."
	static Number := "raised The output attempt identity or suffix count is invalid."
	static Bound := "raised The canonical terminal output exceeds its ABI bound."
	static Outside := "raised The terminal output modifier is outside its natural subset."
	static Replaced := "raised The callback replaced the original terminal record binding."
	static Untouched := " | kept 1 0/4"
	static Pending := " | kept 1 0/4 pending 4 of 501"
	static Uncertain := " unknown uncertain 901/24 901/40/77 of its record"
	static Settling := " acknowledge(7,901/40/77,501,4)"
	static Watched := " before_owned 0 copy(160) after_owned 1 before_public 0 copy(160) after_public 1"
	static Copied := " copy(160) copy(160)"
	static Serialized := " serialize(7,901/40/77,501,81920,2048)"
	static Begun := " begin(7,901/40/77,20480,2048)"
	static Asked := "peek(901,0,1) route checked"
	static Alone := "peek(901,0,0) route checked plan(7,901,40,ab,2,24)"
	static Planned := "peek(901,0,1) route checked plan(7,901,40,ab,2,24)"
}

; What may be planned.
_TerminalDoubles_Plan() {
	P := TerminalDoublesPiece
	return [
		"plan number one", "Map" . P.Untouched . " | " . P.Asked . " port plan(2)",
		"plan of another sequence", "raised Terminal output planning returned an invalid owned key. | kept 0 uncertain 901/24 901/1/77 | " . P.Asked . " copy(24)",
		"plan of the second kind", "Map" . P.Untouched . " | " . P.Asked . " port plan(2)",
		"plan of the third kind", P.Outside . " | kept 0 | " . P.Asked,
		"plan of a letter as a modifier", P.Outside . " | kept 0 | " . P.Asked,
		"plan of a capture that names no owner", "raised Terminal output is outside the owned neutral subset. | kept 0 | peek(901,0,1)",
		"plan that enters a composition", "raised The owned terminal character unexpectedly entered composition. | kept 0 | " . P.Asked,
		"plan of a number", P.Bound . " | kept 0 | " . P.Asked,
		"plan of 1024 letters", "Map | kept 1 0/2048 | " . P.Asked . " port plan(1024)",
		"plan of 1025 letters", P.Bound . " | kept 0 | " . P.Asked
	]
}

; What the native owner says of an attempt, and somebody back meanwhile.
_TerminalDoubles_Attempt() {
	P := TerminalDoublesPiece
	return [
		"attempt without a number", P.Number . P.Untouched . " pending 4 of 0 unknown | " . P.Planned . P.Begun,
		"attempt number one", "Map 1 of 4" . P.Untouched . " pending 4 of 1 | " . P.Planned . P.Begun,
		"attempt of five units", P.Number . P.Pending . " unknown | " . P.Planned . P.Begun,
		"attempt of another letter", "raised The native output suffix differs from its canonical receipt." . P.Pending . " unknown | " . P.Planned . P.Begun,
		"attempt refused", "0" . P.Untouched . " | " . P.Planned . P.Begun,
		"attempt cut short, raising", "raised no attempt" . P.Untouched . " pending 4 of 0 unknown | " . P.Planned . P.Begun,
		"attempt cut short, unknown", "raised Terminal output attempt returned an unknown ACK." . P.Untouched . " pending 4 of 0 unknown | " . P.Planned . P.Begun,
		"attempt of a forgotten record, raising", "raised no attempt | kept 0 0/4 pending 4 of 501" . P.Uncertain . " | " . P.Planned . P.Begun . " copy(24)",
		"attempt whose number is not written", P.Number . P.Untouched . " pending 4 of 0 unknown | " . P.Planned . P.Begun,
		"second attempt of another size", "Map 501 of 4, 1, raised The output attempt buffers violate their exact ABI bounds. | kept 1 1/4 pending 3 of 0 unknown | " . P.Planned . P.Begun . " acknowledge(7,901/40/77,501,1)" . P.Begun,
		"attempt asked again meanwhile", "Map 501 of 4" . P.Pending . " | " . P.Planned . P.Begun . " meanwhile 0, 0, 0",
		"acknowledged again meanwhile", "Map 501 of 4, 1 | kept 1 1/4 | " . P.Planned . P.Begun . " acknowledge(7,901/40/77,501,1) meanwhile 0, 0, 0, 0",
		"acknowledged and copied while busy", "Map 501 of 4, marked, 0, 0" . P.Pending . " busy | " . P.Alone . P.Begun,
		"acknowledged and copied while unknown", "Map 501 of 4, marked, 0, 0" . P.Pending . " unknown | " . P.Alone . P.Begun,
		"settled while busy", "Map 501 of 4, 1, marked, 0 | kept 1 4/4 busy | " . P.Alone . P.Begun . P.Settling,
		"settled while unknown", "Map 501 of 4, 1, marked, 0 | kept 1 4/4 unknown | " . P.Alone . P.Begun . P.Settling,
		"settled while pending", "Map 501 of 4, 1, marked, 0 | kept 1 4/4 pending 4 of 501 | " . P.Alone . P.Begun . P.Settling,
		"record numbered by a text", P.Instance . P.Untouched . " | " . P.Alone,
		"record that is a number", P.Instance . P.Untouched . " | " . P.Alone,
		"status of nobody", "0 | kept 0 |",
		"a number is no record", "0 | kept 0 |",
		"shift repeated", "key 160 repeated 1 taken 1 | kept 1 1/1 | " . P.Asked . " plan(7,901,40,,0,24) acknowledge(7,901/40/77,9,1)",
		"shift held already", "0, 1 | kept 0 0/0 | " . P.Asked . " port plan(0) consume(7,901/40/77)",
		"canceled by a port", "1 | kept 0 0/4 | " . P.Planned . " port cancel_terminal_output(7,901/40/77)",
		"settled by a port", "Map 501 of 4, 1, 1 | kept 0 4/4 | " . P.Planned . P.Begun . P.Settling . " port consume_terminal_output(7,901/40/77)"
	]
}

; The packets, their copies, and a copy shown again.
_TerminalDoubles_Packets() {
	P := TerminalDoublesPiece
	return [
		"packets refused", "0" . P.Pending . " | " . P.Planned . P.Begun . P.Serialized,
		"packets with a longer count", P.Identity . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with a longer key", P.Identity . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with another byte", P.Differ . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with another count", P.Identity . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with another mark", P.Differ . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with another plan", P.Identity . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with another sequence", P.Identity . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with another token", P.Identity . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets with longer packets", P.Identity . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"packets watched", "Map 501 of 4" . P.Pending . " | " . P.Planned . P.Begun . P.Serialized . P.Watched,
		"letter changed before the copies", P.Letter . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized,
		"letter changed before the first copy", P.Letter . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . " before_owned 0",
		"packets, first copy changed", P.Differ . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . " before_owned 0 copy(160) after_owned 1",
		"packets, first copy longer", "raised The detached native packet copy changed its exact bound." . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . " before_owned 0 copy(160) after_owned 1",
		"packets, its source changed", P.Differ . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . P.Watched,
		"packets, its source longer", P.Published . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . P.Watched,
		"packets, second copy changed", P.Differ . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . P.Watched,
		"packets, second copy longer", P.Published . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . P.Watched,
		"copy shown again", "1" . P.Pending . " | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"copy shown with its proof", "1" . P.Pending . " | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"copy renumbered everywhere", P.Replaced . P.Pending . P.Uncertain . " | " . P.Planned . P.Begun . P.Serialized . P.Copied . " copy(24)",
		"copy whose letter changed", P.Letter . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"copy of a record that changed hands", "raised Terminal custody has no exact original handle binding." . P.Pending . " | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"letters acknowledged on a changed copy", "raised The caller changed an immutable native packet byte." . P.Pending . " unknown | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"left control", "itself | kept 0 |",
		"left control as the right one", P.Differ . " | kept 0 |",
		"right control", "itself | kept 0 |"
	]
}

; The consumers, and the entries they go through.
_TerminalDoubles_Consumers() {
	P := TerminalDoublesPiece
	return [
		"letters, Busy", "0, 0" . P.Untouched . " consumer busy 0 | " . P.Planned,
		"packets, Busy", "0, 0" . P.Untouched . " consumer busy 0 | " . P.Planned,
		"letters, Blocked", "0, 0" . P.Untouched . " consumer blocked 0 | " . P.Planned,
		"packets, Blocked", "0, 0" . P.Untouched . " consumer blocked 0 | " . P.Planned,
		"letters, Retired", "0, 0" . P.Untouched . " consumer retired 0 | " . P.Planned,
		"packets, Retired", "0, 0" . P.Untouched . " consumer retired 0 | " . P.Planned,
		"letters canceled with an attempt", "0" . P.Untouched . " consumer attempting 0 | " . P.Planned,
		"packets, clone after the status", P.Replaced . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets, both after the status", P.Replaced . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets, clone after the status, raising", "raised no status" . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets, both after the status, raising", "raised no status" . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets canceled, clone", P.Replaced . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets canceled, both", P.Replaced . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets canceled, clone, raising", "raised no cancel" . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets canceled, both, raising", "raised no cancel" . P.Untouched . P.Uncertain . " consumer blocked 0 | " . P.Planned . " copy(24)",
		"packets of a copied receipt", "raised The packet receipt is foreign, stale or uncertain." . P.Pending . " unknown consumer blocked attempting 0 | " . P.Planned . P.Begun . P.Serialized . P.Copied,
		"packets refused by another record", P.Replaced . P.Pending . P.Uncertain . " consumer blocked attempting 0 | " . P.Planned . P.Begun . P.Serialized . P.Copied . " copy(24)"
	]
}

_TerminalDoubles_All() {
	Expected := _TerminalDoubles_Plan()
	Expected.Push(_TerminalDoubles_Attempt()*)
	Expected.Push(_TerminalDoubles_Packets()*)
	Expected.Push(_TerminalDoubles_Consumers()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\terminal_doubles_body.ahk"))
}
Test("terminal custody: a wrong answer or a changed record sends and settles nothing (terminal-doubles-steps)", _TerminalDoubles_All)
