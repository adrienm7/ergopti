; tests/unit/ai/actions/test_agent_payload_bytes.ahk

; ==============================================================================
; MODULE: AI Agent Payload Bytes (Windows)
; DESCRIPTION:
; The bytes the connectors hand to the system: iCalendar lines folded at 75
; octets whatever the width of their characters, escaped texts, mailto: links,
; and the threshold an outcome moves.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ iCalendar line folds =======
; =======================================
; =======================================

; Repeats "0" Count times: one octet each.
_LAPB_Ascii(Count) {
	return Format("{:0" . Count . "}", 0)
}

; @returns {String} The folded line, its folds written as "|".
_LAPB_Folded(Line) {
	return StrReplace(_LLM_Agent_IcsFold(Line), "`r`n ", "|")
}

_LAPB_AsciiFolds() {
	A74 := _LAPB_Ascii(74), A75 := _LAPB_Ascii(75)
	AssertEqual("", _LAPB_Folded(""), "an empty line")
	AssertEqual("x", _LAPB_Folded("x"), "one character")
	AssertEqual(A75, _LAPB_Folded(A75), "75 octets are one line")
	AssertEqual(A75 . "|0", _LAPB_Folded(A75 . "0"), "76 are two")
	AssertEqual(A75 . "|" . A74, _LAPB_Folded(A75 . A74), "a continuation holds 74 after its space")
	AssertEqual(A75 . "|" . A74 . "|x", _LAPB_Folded(A75 . A74 . "x"), "then a third one starts")
	AssertEqual(A75 . "|" . A74 . "|" . A74 . "|x", _LAPB_Folded(A75 . A74 . A74 . "x"), "and a fourth")
}
Test("LLM agent iCalendar: a line folds at 75 octets, its continuations at 74", _LAPB_AsciiFolds)

_LAPB_WideFolds() {
	; The last character of each UTF-8 width, the first of the next one, and
	; the octets each takes
	Lone := Chr(0xD800)
	for Row in [[Chr(0x7F), 1], [Chr(0x80), 2], [Chr(0x7FF), 2], [Chr(0x800), 3], [Chr(0xD7FF), 3],
		[Chr(0xDC00), 3], [Chr(0xFFFD), 3], [Chr(0x10000), 4], [Chr(0x10FFFF), 4]] {
		Char := Row[1]
		Fits := _LAPB_Ascii(75 - Row[2])
		AssertEqual(Fits . Char . "|z", _LAPB_Folded(Fits . Char . "z"), "row " . A_Index . " ends its line")
		AssertEqual(Fits . "0|" . Char . "z", _LAPB_Folded(Fits . "0" . Char . "z"),
			"row " . A_Index . " moves whole to the next line")
	}
	AssertEqual(_LAPB_Ascii(72) . Lone, _LAPB_Folded(_LAPB_Ascii(72) . Lone),
		"half a pair at the very end is written as one 3-octet character")
}
Test("LLM agent iCalendar: a fold counts octets and never splits a character", _LAPB_WideFolds)

_LAPB_FileLines() {
	Config := Map("ics", Map("prodid", "-//Acme//Agent//EN"))
	Action := Map("type", "calendar", "title", "a\b;c,d", "start", "2027-01-31T09:05", "end", "2027-01-31T10:00",
		"location", "L`r`n1", "notes", "N`r2`n3", "attendees", ["a@b.fr", "c@d.fr"])
	Expected := "BEGIN:VCALENDAR|VERSION:2.0|PRODID:-//Acme//Agent//EN|BEGIN:VEVENT|UID:u|DTSTAMP:s|"
		. "DTSTART:20270131T090500|DTEND:20270131T100000|SUMMARY:a\\b\;c\,d|LOCATION:L\n1|DESCRIPTION:N\n2\n3|"
		. "ATTENDEE:mailto:a@b.fr|ATTENDEE:mailto:c@d.fr|END:VEVENT|END:VCALENDAR|"
	AssertEqual(Expected, StrReplace(LLM_Agent_Ics(Config, Action, "u", "s"), "`r`n", "|"),
		"an event, one line per field")
	Task := Map("type", "reminder", "title", "T", "notes", "N")
	Expected := "BEGIN:VCALENDAR|VERSION:2.0|PRODID:-//Acme//Agent//EN|BEGIN:VTODO|UID:u|DTSTAMP:s|"
		. "SUMMARY:T|DESCRIPTION:N|END:VTODO|END:VCALENDAR|"
	AssertEqual(Expected, StrReplace(LLM_Agent_Ics(Config, Task, "u", "s"), "`r`n", "|"),
		"a task without a due time")
}
Test("LLM agent iCalendar: an event and a task write their fields, escaped, one per line", _LAPB_FileLines)





; ===============================================
; ===============================================
; ======= 2/ Mail links, quotes, learning =======
; ===============================================
; ===============================================

_LAPB_MailLinks() {
	for Row in [
		[Map("body", "aZ09-._~"), "mailto:?body=aZ09-._~"],
		[Map("body", "é" . Chr(0x20AC) . Chr(0x1F642)), "mailto:?body=%C3%A9%E2%82%AC%F0%9F%99%82"],
		[Map("body", "a@b?&=+%/"), "mailto:?body=a%40b%3F%26%3D%2B%25%2F"],
		[Map("body", "1`n2`r3`r`n4"), "mailto:?body=1%0D%0A2%0D%0A3%0D%0A4"],
		[Map("body", Chr(0x7F) . Chr(0x80)), "mailto:?body=%7F%C2%80"],
		[Map("subject", "s@", "body", ""), "mailto:?subject=s%40&body="],
		[Map("to", ["a+b@c.fr", "d@e.fr", "f@g.fr"], "body", "x"), "mailto:a%2Bb@c.fr,d@e.fr,f@g.fr?body=x"],
		[Map("to", [], "body", "x"), "mailto:?body=x"]]
		AssertEqual(Row[2], LLM_Agent_Mailto(Row[1]), "link " . A_Index)
	AssertEqual('"\\\"a\\"', LLM_Agent_AppleScriptString('\"a\'), "backslashes first, then quotes")
	AssertEqual('""', LLM_Agent_AppleScriptString(""), "an empty literal")
}
Test("LLM agent mail links: only unreserved characters stay, an address keeps its @", _LAPB_MailLinks)

_LAPB_Learning() {
	Config := JsonParse('{"learning":{"step":0.004,"min_threshold":0.2,"max_threshold":0.8}}')
	; Threshold, whether the suggestion was accepted, the next threshold
	for Row in [[0.5, true, 0.496], [0.5, false, 0.504], [0.2004, false, 0.204], [0.2006, false, 0.205],
		[0.205, true, 0.201], [0.204, true, 0.2], [0.203, true, 0.2], [0.2, true, 0.2],
		[0.795, false, 0.799], [0.796, false, 0.8], [0.797, false, 0.8], [0.8, false, 0.8]]
		AssertTrue(Row[3] == LLM_Agent_Learn(Config, Row[1], Row[2]), "row " . A_Index)
}
Test("LLM agent learning: a step to the thousandth, within its bounds", _LAPB_Learning)
