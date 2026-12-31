; tests/unit/metrics/engine/reader_edges/test_listing_answers.ahk

; ==============================================================================
; MODULE: Reader Listing Answers Tests
; DESCRIPTION:
; What the ledger listing makes of each answer Windows can give it: no entry at
; all is an empty store, and a listing that breaks off is never a short one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ==================================
; ==================================
; ======= 1/ What it answers =======
; ==================================
; ==================================

; Lists a folder of which Windows opens the listing with First (an error, or 0),
; then ends it with Last after one entry, "pc", that has a ledger, and answers Shut
; to the closing.
_RQA_List(First, Last, Shut := 1) {
	Closed := 0
	; The four calls arrive as addresses, so each is known by how many values it takes.
	Answer(This, Address, Types*) {
		if Types.Length = 3
			return InStr(Types[2], "data.sql") ? 0x20 : 0x10
		if Types.Length = 2 {
			Closed += 1, A_LastError := 6
			return Shut
		}
		A_LastError := Types.Length = 5 ? First : Last
		if Types.Length = 4
			return 0
		if First
			return -1
		NumPut("UInt", 0x10, Types[4]), StrPut("pc", Types[4].Ptr + 44, "UTF-16")
		return 5
	}
	try {
		Paths := StandIns_Run([DllCall, {call: Answer}, KL_LedgerIsNewer, (*) => false], () => KLR_ListLedgerPaths("home\"))
		Text := Type(Paths) . " of " . Paths.Length . (Paths.Length ? " " . Paths[1] : "")
	} catch KLRLedgerListingError as Failure
		Text := Failure.Message
	return Text . ", closed " . Closed
}

_RQA_Answers() {
	Refused(Code) => KLRLedgerListingError(Code).Message
	AssertEqual("Array of 1 home\by_device\pc\data.sql, closed 1", _RQA_List(0, 18), "a listing that reaches its end")
	AssertEqual("Array of 0, closed 0", _RQA_List(2, 0), "a folder without any entry, as the root of an empty volume")
	AssertEqual(Refused(3) . ", closed 0", _RQA_List(3, 0), "one that cannot be opened")
	AssertEqual(Refused(64) . ", closed 1", _RQA_List(0, 64), "a network folder lost halfway")
	AssertEqual(Refused(6) . ", closed 1", _RQA_List(0, 18, 0), "a listing Windows says was never open")
	AssertTrue(Refused(3) != Refused(64), "each refusal names its own error")
}
Test("Reader listing: only a whole listing is believed (reader-listing-whole)", _RQA_Answers)
