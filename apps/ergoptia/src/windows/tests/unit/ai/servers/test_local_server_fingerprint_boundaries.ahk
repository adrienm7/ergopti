; tests/unit/ai/servers/test_local_server_fingerprint_boundaries.ahk

; ==============================================================================
; MODULE: Local Server Fingerprint Boundary Tests
; DESCRIPTION:
; Which declared fingerprint rules are refused and why, how the rows of a shared
; address are grouped, and which models bodies name a row.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Helpers ==================
; =====================================
; =====================================

_LSFB_Joined(Values) {
	Text := ""
	for Index, Value in Values
		Text .= (Index > 1 ? "|" : "") . Value
	return Text
}

_LSFB_Rule(Field := "owned_by", Equals := "vllm") {
	return Map("model_field", Field, "equals", Equals)
}

; Each row is [id, address, fingerprint?].
_LSFB_Parse(Rows*) {
	Servers := Map(), Order := []
	for Row in Rows {
		Server := Map("base_url", Row[2])
		if Row.Length > 2
			Server["fingerprint"] := Row[3]
		Servers[Row[1]] := Server
		Order.Push(Row[1])
	}
	return LocalServerFingerprintParse(Map("servers", Servers), Order)
}





; =====================================
; =====================================
; ======= 2/ Catalogue ================
; =====================================
; =====================================

_LSFB_Rules() {
	Cases := [
		["text", "b.fingerprint must be an object"],
		[[], "b.fingerprint must be an object"],
		[Map("equals", "v"), "b.fingerprint.model_field must be a field name"],
		[_LSFB_Rule(4), "b.fingerprint.model_field must be a field name"],
		[_LSFB_Rule(""), "b.fingerprint.model_field must be a field name"],
		[_LSFB_Rule("1a"), "b.fingerprint.model_field must be a field name"],
		[_LSFB_Rule("a-b"), "b.fingerprint.model_field must be a field name"],
		[_LSFB_Rule(" a"), "b.fingerprint.model_field must be a field name"],
		[Map("model_field", "f"), "b.fingerprint.equals must be a non-empty string"],
		[_LSFB_Rule("f", 4), "b.fingerprint.equals must be a non-empty string"],
		[_LSFB_Rule("f", ""), "b.fingerprint.equals must be a non-empty string"]]
	for Case_ in Cases {
		Parsed := _LSFB_Parse(["a", "http://h:1"], ["b", "http://h:1", Case_[1]])
		AssertEqual(Case_[2], _LSFB_Joined(Parsed["errors"]))
		AssertEqual(0, Parsed["identities"]["b"]["rule"], "a refused rule decides nothing")
	}
	Parsed := _LSFB_Parse(["a", "http://h:1"], ["b", "http://h:1", _LSFB_Rule("_Field9", "v")])
	AssertEqual(0, Parsed["errors"].Length)
	Rule := Parsed["identities"]["b"]["rule"]
	AssertEqual(2, Rule.Count)
	AssertEqual("_Field9", Rule["model_field"])
	AssertEqual("v", Rule["equals"])
}
Test("local server fingerprint: each malformed rule is refused with its reason", _LSFB_Rules)

_LSFB_Groups() {
	Parsed := _LSFB_Parse(["a", "http://h:1"], ["solo", "http://h:2"], ["b", "http://h:1", _LSFB_Rule()], ["c", "http://h:1"])
	AssertEqual(0, Parsed["errors"].Length)
	Identities := Parsed["identities"]
	AssertEqual(3, Identities.Count)
	AssertFalse(Identities.Has("solo"))
	for Id in ["a", "b", "c"]
		AssertEqual("a|b|c", _LSFB_Joined(Identities[Id]["group"]))
	AssertEqual(0, Identities["a"]["rule"])
	Identities["a"]["group"].Push("x")
	AssertEqual(3, Identities["b"]["group"].Length, "each row owns its own copy of the group")
}
Test("local server fingerprint: rows of one address form a group in catalogue order", _LSFB_Groups)

_LSFB_IgnoredRows() {
	Servers := Map("a", Map("base_url", "http://h:1"), "b", Map("base_url", "http://h:1"), "text", "row",
		"none", Map("fingerprint", _LSFB_Rule()), "number", Map("base_url", 4), "number2", Map("base_url", 4))
	Order := ["ghost", "a", "text", "b", "none", "number", "number2"]
	Parsed := LocalServerFingerprintParse(Map("servers", Servers), Order)
	AssertEqual(2, Parsed["identities"].Count)
	AssertEqual("a|b", _LSFB_Joined(Parsed["identities"]["a"]["group"]))
	AssertEqual("none.fingerprint is declared on an address no other row shares", _LSFB_Joined(Parsed["errors"]))
	for Root in [0, "x", Map(), Map("servers", [])] {
		Parsed := LocalServerFingerprintParse(Root, ["a"])
		AssertEqual(0, Parsed["identities"].Count)
		AssertEqual(0, Parsed["errors"].Length)
	}
}
Test("local server fingerprint: rows without a shared text address get no identity", _LSFB_IgnoredRows)

_LSFB_Alone() {
	Parsed := _LSFB_Parse(["zeta", "http://h:1", _LSFB_Rule()], ["alpha", "http://h:2", _LSFB_Rule()],
		["Beta", "http://h:3", _LSFB_Rule()], ["plain", "http://h:4"])
	AssertEqual("Beta.fingerprint is declared on an address no other row shares"
		. "|alpha.fingerprint is declared on an address no other row shares"
		. "|zeta.fingerprint is declared on an address no other row shares",
		_LSFB_Joined(Parsed["errors"]), "refusals are sorted by their exact bytes")
	AssertEqual(0, Parsed["identities"].Count)
}
Test("local server fingerprint: a rule on an unshared address is refused", _LSFB_Alone)

_LSFB_Repeats() {
	Parsed := _LSFB_Parse(["b", "http://h:1", _LSFB_Rule()], ["a", "http://h:1", _LSFB_Rule()])
	AssertEqual("b.fingerprint repeats the one of a", _LSFB_Joined(Parsed["errors"]))
	AssertEqual(0, Parsed["identities"]["a"]["rule"])
	AssertEqual(0, Parsed["identities"]["b"]["rule"])
	for Other in [_LSFB_Rule("root", "vllm"), _LSFB_Rule("owned_by", "omlx"), _LSFB_Rule("owned_by", "VLLM"), "bad"] {
		Parsed := _LSFB_Parse(["a", "http://h:1", _LSFB_Rule()], ["b", "http://h:1", Other])
		Assert(Parsed["identities"]["a"]["rule"] is Map, "a distinct rule is kept")
		AssertEqual(Other is Map ? 0 : 1, Parsed["errors"].Length)
	}
	Parsed := _LSFB_Parse(["a", "http://h:1", _LSFB_Rule()], ["A", "http://h:1", _LSFB_Rule()])
	AssertEqual("a.fingerprint repeats the one of A", _LSFB_Joined(Parsed["errors"]), "row ids are told apart by case")
	Parsed := _LSFB_Parse(["a", "http://h:1", _LSFB_Rule()], ["x", "http://h:2"], ["b", "http://h:2", _LSFB_Rule()])
	Assert(Parsed["identities"]["b"]["rule"] is Map, "the same rule on another address is no repeat")
}
Test("local server fingerprint: two rows of one address cannot declare the same rule", _LSFB_Repeats)





; =====================================
; =====================================
; ======= 3/ Identification ===========
; =====================================
; =====================================

_LSFB_Identify() {
	Identities := _LSFB_Parse(["a", "http://h:1"], ["b", "http://h:1", _LSFB_Rule()],
		["c", "http://h:1", _LSFB_Rule("root", "c-root")])["identities"]
	Cases := [
		["a", '{"data":[{"owned_by":"vllm"}]}', "b", "match"],
		["b", '{"data":["vllm",{"owned_by":4},{"owned_by":"vllm"}]}', "b", "match"],
		["a", '{"data":[{"root":"c-root"}]}', "c", "match"],
		["a", '{"data":[{"owned_by":"vllm"},{"root":"c-root"}]}', "", "ambiguous"],
		["a", '{"data":[{"owned_by":"VLLM"}]}', "", "unknown"],
		["a", '{"data":["x",{}]}', "", "unknown"],
		["a", '{"data":[]}', "", "unknown"],
		["a", '{"data":{}}', "", "invalid"],
		["a", "{}", "", "invalid"],
		["a", "[]", "", "invalid"],
		["a", "not json", "", "invalid"],
		["a", 4, "", "invalid"],
		["a", Map("data", [Map("owned_by", "vllm")]), "", "invalid"],
		["ghost", '{"data":[{"owned_by":"vllm"}]}', "", "unshared"]]
	for Case_ in Cases {
		Verdict := LocalServerFingerprintIdentify(Case_[2], Case_[1], Identities)
		AssertEqual(Case_[3], Verdict["server"], _DescribeValue(Case_[2]))
		AssertEqual(Case_[4], Verdict["decision"], _DescribeValue(Case_[2]))
	}
	for Source in [0, Map(), Map("a", "row")] {
		Verdict := LocalServerFingerprintIdentify('{"data":[]}', "a", Source)
		AssertEqual("", Verdict["server"])
		AssertEqual("unshared", Verdict["decision"])
	}
}
Test("local server fingerprint: a listing names at most one row of its address", _LSFB_Identify)

_LSFB_PartialGroup() {
	Identities := Map("a", Map("group", ["gone", "row", "a"], "rule", _LSFB_Rule()), "row", "text")
	Verdict := LocalServerFingerprintIdentify('{"data":[{"owned_by":"vllm"}]}', "a", Identities)
	AssertEqual("a", Verdict["server"], "rows without an identity are passed over")
}
Test("local server fingerprint: a group member without an identity is skipped", _LSFB_PartialGroup)
