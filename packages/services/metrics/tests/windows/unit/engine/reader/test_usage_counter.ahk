; tests/unit/metrics/engine/reader/test_usage_counter.ahk

; ==============================================================================
; MODULE: Hotstring Counter Tests
; DESCRIPTION:
; How often each hotstring was used and what it saved, added up page by page, and
; what becomes of a trigger that cannot be read.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk

; One counted row, "family trigger uses saved".
_PFU_Rows(Usage) {
	Text := ""
	for Row in Usage["rows"]
		Text .= (A_Index > 1 ? "|" : "") . Row["family"] . " " . Row["trigger"] . " " . Row["uses"] . " " . Row["saved_chars"]
	return Text . "/" . Usage["unreadable"]
}

_PFU_New(Decrypt) => KLHotstringUsage(Decrypt)

_PFU_Counter() {
	for Wrong in [0, "KL_Enc_Decrypt", {}]
		AssertEqual("TypeError: KLHotstringUsage: Decrypt must be callable.", ReaderLedger_Refusal(_PFU_New.Bind(Wrong)))
	Asked := []
	Counter := KLHotstringUsage((Stored, Quiet) => (Asked.Push(Stored . Quiet), Stored = "broken" ? "" : Stored))
	AssertEqual("/0", _PFU_Rows(Counter.Result()))
	Counter.Add("", "rolls", 5)
	AssertEqual(0, Asked.Length, "a row without a trigger is nothing")
	Counter.Add("tel", "rolls", 5), Counter.Add("tel", "rolls", "4"), Counter.Add("tel", "rolls", ""), Counter.Add("tel", "magickey", -2), Counter.Add("Tel", "rolls", 1)
	Counter.Add("broken", "rolls", 7), Counter.Add("broken", "rolls", 7)
	Mask := PI_MASK_FALLBACK_CHAR
	Counter.Add(Mask, "rolls", 7), Counter.Add(Mask . Mask, "rolls", 7), Counter.Add(Mask . "a", "rolls", 1)
	AssertEqual("magickey tel 1 -2|rolls Tel 1 1|rolls tel 3 9|rolls " . Mask . "a 1 1/2", _PFU_Rows(Counter.Result()))
	AssertEqual("tel1", Asked[1], "without a word per unreadable row")
}
Test("Hotstring counter: uses and saved characters by family and trigger (counter-sums)", _PFU_Counter)

_PFU_Fire(Db, Id, Trigger, Kind := "fired", Day := "2026-03-04", App := "a.exe", Saved := 2) {
	ReaderStore_Put(Db, "events_hotstring", "device_id", "pc", "id", Id, "ts", Day . " 10:00:00.000", "date", Day, "app", App, "kind", Kind, "trigger", Trigger, "replacement", "x", "h_type", "rolls", "net_saved_chars", Saved)
}

_PFU_Clear(Db, Lines) {
	global KL_VAULT_State
	Saved := KL_VAULT_State
	try {
		KL_VAULT_State := "absent"
		AssertEqual('{"locked":0,"rows":[],"unreadable":0}', KLR_BuildHotstringUsageJson(Db, "", "", []))
		_PFU_Fire(Db, 1, "tel"), _PFU_Fire(Db, 2, "adr", , "2026-03-05"), _PFU_Fire(Db, 3, "tel", "suggested"), _PFU_Fire(Db, 4, "far", , , "b.exe")
		Read(From, To, Apps) => _PFU_Rows(JsonParse(KLR_BuildHotstringUsageJson(Db, From, To, Apps)))
		AssertEqual("rolls adr 1 2|rolls tel 1 2/0", Read("", "", ["a.exe"]))
		AssertEqual("rolls tel 1 2/0|rolls adr 1 2/0", Read("", "2026-03-04", ["a.exe"]) . "|" . Read("2026-03-05", "", ["a.exe"]))
		AssertEqual("rolls far 1 2/0", Read("2026-03-04", "2026-03-04", ["b.exe"]))
		Json := KLR_BuildHotstringUsageJson(Db, "2026-03-05", "2026-03-05", ["a.exe"])
		AssertEqual('{"locked":0,"rows":[{"family":"rolls","saved_chars":2,"trigger":"adr","uses":1}],"unreadable":0}', Json)
		AssertEqual(Json, KLR_OpenHotstringUsage(Json), "without a vault the page gets what the store holds")
		KL_VAULT_State := "locked"
		AssertEqual(1, JsonParse(KLR_BuildHotstringUsageJson(Db, "", "", ["a.exe"]))["locked"])
	} finally KL_VAULT_State := Saved
}
Test("Hotstring counter: the fired ones of a range and its apps (counter-range)", ReaderStore_Run.Bind(_PFU_Clear))

_PFU_Pages(Db, Lines) {
	Page := TimingsGet("keystats", "hotstring_usage_page_rows")
	for Count in [Page - 1, Page, Page + 1] {
		AssertTrue(SQLite_Exec(Db, "DELETE FROM events_hotstring; WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<" . Count . ") INSERT INTO events_hotstring(device_id,id,ts,date,app,kind,trigger,replacement,h_type,net_saved_chars)"
			. " SELECT 'pc',i,'2026-03-04 10:00:00.000','2026-03-04','a.exe','fired','ok','x','rolls',1 FROM n;"))
		AssertEqual("rolls ok " . Count . " " . Count . "/0", _PFU_Rows(KL_JsonDecode(KLR_OpenHotstringUsage(KLR_BuildHotstringUsageJson(Db, "", "", ["a.exe"])))))
	}
}
Test("Hotstring counter: a page more or less counts each row once (counter-pages)", ReaderStore_Run.Bind(_PFU_Pages))

_PFU_Sealed(Db, Lines) {
	try {
		OpenVault_Attach()
		_PFU_Fire(Db, 1, KL_Enc_Encrypt("tel")), _PFU_Fire(Db, 2, KL_Enc_Encrypt("tel")), _PFU_Fire(Db, 3, "adr")
		Json := KLR_BuildHotstringUsageJson(Db, "", "", ["a.exe"])
		for Row in JsonParse(Json)["rows"]
			AssertEqual(["adr", "tel"][A_Index] . " 1", KL_Enc_Decrypt(Row["trigger"]) . " " . (InStr(Row["trigger"], KL_ENC_MARKER) || StrLen(Row["trigger"]) > 20 ? 1 : 0))
		AssertFalse(InStr(Json, '"tel"') || InStr(Json, '"adr"'), "no trigger leaves the worker in clear")
		Opened := KL_JsonDecode(KLR_OpenHotstringUsage(Json))
		AssertEqual("rolls adr 1 2|rolls tel 2 4/0 0", _PFU_Rows(Opened) . " " . Opened["locked"])
		OpenVault_Detach()
		_KL_Vault_Lock("absent")
		AssertEqual("/3", _PFU_Rows(KL_JsonDecode(KLR_OpenHotstringUsage(Json))), "each use of what cannot be opened is counted")
	} finally OpenVault_Detach()
}
Test("Hotstring counter: an open vault seals what the worker hands over (counter-sealed)", ReaderStore_Run.Bind(_PFU_Sealed))
