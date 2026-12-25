; tests/fixtures/metrics/reader/usage_seal_body.ahk

; ==============================================================================
; MODULE: Hotstring Usage Seal Child
; DESCRIPTION:
; Counts one used hotstring for the dashboard while the vault gives in or not: a
; trigger that cannot be sealed stops the count, it is never handed over in clear.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/view/hotstring_usage.ahk

global PI_MASK_FALLBACK_CHAR := "*", KL_VAULT_State := "unlocked"

KLR_BuildNgramFilter(From, To, Apps) => "WHERE app"
TimingsGet(Section, Name) => 2
KeystatsQuery(Name, Values) => Called("query", Name, Values["where"], Values["conjunction"], Values["after"], Values["page_rows"])
SQLite_Query(Db, Sql) => [Map("trigger", "tel", "h_type", "rolls", "net_saved_chars", 3, "position", 7)]
KL_Enc_Decrypt(Stored, Quiet := false) => Stored
KL_JsonEncode(Usage) => Usage["rows"][1]["trigger"] . " " . Usage["rows"][1]["uses"] . " " . Usage["locked"] . " " . Usage["unreadable"]
KL_Vault_SealText(Text, &Reason := "") {
	Reason := "locked"
	return Called("seal", Text)
}

Case_Sealed() {
	Child.answers["seal"] := "envelope"
	Same("envelope 1 0 0", KLR_BuildHotstringUsageJson(0, "", "", []))
	Same("query hotstring.fired WHERE app  AND  0 2, seal tel", Calls())
}

Case_Refused() {
	Child.answers["seal"] := ""
	Said := ""
	try Said := KLR_BuildHotstringUsageJson(0, "", "", [])
	catch Error as Failure
		Said := "refused: " . Failure.Message
	Same("refused: A counted hotstring could not be sealed (locked).", Said)
}

Child_RunCases((*) => 0, Case_Sealed, Case_Refused)
