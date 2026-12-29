; tests/unit/core/text/edges/test_json_member_runs.ahk

; ==============================================================================
; MODULE: Runs of Unwanted JSON Members
; DESCRIPTION:
; A selection skips the members nobody asked for in one native match. The match
; must take every such member, or their keys are decoded for nothing, and must
; leave to the exact walk the text it cannot judge.
; ==============================================================================

#Requires AutoHotkey v2.0

_TJMR_NothingAsked() {
	for Text in ['{"abc":1}', '{"":1,"abc":"x"}', '{"abc":1,"":2}'] {
		Before := JsonDecodeTally()["string_units"]
		AssertEqual(0, JsonObjectMembers(Text, []).Count, Text)
		AssertEqual(Before, JsonDecodeTally()["string_units"], "no key is decoded: " . Text)
	}
	for Text in ['"":1}', '"abc":1,"":2}'] {
		AssertEqual(1, RegExMatch(Text, _JsonSkipMembersRun([], true), &Run))
		AssertEqual(StrLen(Text), Run.Len, "the whole run is one match: " . Text)
	}
}
Test("json members: a selection of nothing decodes no key (json-member-runs)", _TJMR_NothingAsked)

; Half a character may swallow the quote after it in a native match: without the
; word of the caller that the text holds none, the text is taken to hold one.
_TJMR_HalfCharacter() {
	Text := '{"k":"' . Chr(0xD800) . '","z":1}', Position := 1
	Members := _JsonParseObject(&Text, &Position, 0, { Keys: Map("z", true), Run: "" })
	AssertEqual(1, Members.Count)
	AssertEqual(1, Members["z"])
	AssertEqual(StrLen(Text) + 1, Position)
}
Test("json members: half a character does not hide the member after it (json-member-runs)", _TJMR_HalfCharacter)
