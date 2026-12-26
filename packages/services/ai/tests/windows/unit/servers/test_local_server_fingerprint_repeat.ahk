; tests/unit/ai/servers/test_local_server_fingerprint_repeat.ahk

; ==============================================================================
; MODULE: Repeated Local Server Fingerprint (Windows)
; DESCRIPTION:
; Three rows of one shared address declaring the same rule can none of them be
; told apart, so all three lose it.
;
; ROOT CAUSE ENCODED:
; Each pair cleared its rules as soon as it was compared, so the third row had
; nothing left to be compared with and kept its rule.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Three Equal Rules ========
; =====================================
; =====================================

_LSFR_EveryCopyIsCleared() {
	Ids := ["a", "b", "c"]
	Servers := Map()
	for Id in Ids
		Servers[Id] := Map("base_url", "http://127.0.0.1:8000/v1",
			"fingerprint", Map("model_field", "owned_by", "equals", "x"))
	Parsed := LocalServerFingerprintParse(Map("servers", Servers), Ids)
	AssertEqual(2, Parsed["errors"].Length)
	AssertEqual("b.fingerprint repeats the one of a", Parsed["errors"][1])
	AssertEqual("c.fingerprint repeats the one of a", Parsed["errors"][2])
	for Id in Ids
		AssertFalse(Parsed["identities"][Id]["rule"] is Map, Id . " keeps no rule")
}
Test("local server fingerprint: a rule repeated on three rows names none of them", _LSFR_EveryCopyIsCleared)
