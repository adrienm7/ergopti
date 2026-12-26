; tests/unit/ai/servers/local_models/test_local_server_fingerprint_order.ahk

; ==============================================================================
; MODULE: Repeated Fingerprints In Any Order (Windows)
; DESCRIPTION:
; The row named as the original of a repeated rule is the first by name, however
; the catalogue orders its rows, and two rows whose names differ by case only
; are two rows.
;
; ROOT CAUSE ENCODED:
; Rules were cleared while they were compared, so the rows named, and the rule
; that survived, depended on the order of the catalogue.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The First By Name =======
; ====================================
; ====================================

_LSFO_Parse(Ids) {
	Servers := Map()
	for Id in Ids
		Servers[Id] := Map("base_url", "http://127.0.0.1:8000/v1", "fingerprint", Map("model_field", "owned_by", "equals", "x"))
	return LocalServerFingerprintParse(Map("servers", Servers), Ids)
}

_LSFO_Orders() {
	for Row in [
			[["a", "b", "c"], ["b.fingerprint repeats the one of a", "c.fingerprint repeats the one of a"]],
			[["c", "b", "a"], ["b.fingerprint repeats the one of a", "c.fingerprint repeats the one of a"]],
			[["b", "a", "c"], ["b.fingerprint repeats the one of a", "c.fingerprint repeats the one of a"]],
			[["b", "B"], ["b.fingerprint repeats the one of B"]]] {
		Parsed := _LSFO_Parse(Row[1])
		AssertEqual(Row[2].Length, Parsed["errors"].Length, "errors, case " . A_Index)
		for Index, Message in Row[2]
			AssertEqual(Message, Parsed["errors"][Index])
		for Id in Row[1]
			AssertFalse(Parsed["identities"][Id]["rule"] is Map, Id . " keeps no rule")
	}
}
Test("local server fingerprint: a repeated rule names the first row by name, in any order", _LSFO_Orders)
