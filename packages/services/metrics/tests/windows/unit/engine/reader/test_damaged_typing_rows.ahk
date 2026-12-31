; tests/unit/metrics/engine/reader/test_damaged_typing_rows.ahk

; ==============================================================================
; MODULE: Damaged Typing Row Tests
; DESCRIPTION:
; A stored typing row that holds something else than text where a character is
; due: it counts for nothing and is told, and every other row is still read.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

_KDR_Row(Id, Json) => ReaderLedger_Insert("events_typing", ReaderLedger_TypingFields("pc", Id, "2026-03-04", "a.exe", Json)*)
_KDR_Read(Db) => Db ? ReaderLedger_Read(Db, "SELECT SUM(chars) FROM agg_app_day;") . " " . ReaderLedger_Read(Db, "SELECT token||c AS t FROM ngram_chars ORDER BY token;") : "none"

; The lines above DEBUG, without their time, module and source.
_KDR_Said(Home) {
	Text := ""
	for Line in ReaderLedger_Said(Home.Lines)
		if RegExMatch(Line, "\[(WARNING|ERROR)\] \[KLReader\] (.*)$", &Found)
			Text .= (Text = "" ? "" : "|") . Found[1] . " " . Found[2]
	return Text
}





; =========================
; =========================
; ======= 1/ A read =======
; =========================
; =========================

_KDR_Build(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc", ReaderLedger_Batch("2026-03-04", _KDR_Row(1, '[["a",100],["b",100]]'), _KDR_Row(2, '[["x",100],[7,100]]'), _KDR_Row(3, '[["c",100]]')))
	Told := "WARNING Typing row left out of the totals, it holds no character where one is due (device=pc id=2)."
	AssertEqual("3 a1|b1|c1", _KDR_Read(KLR_BuildDatabase(Home.Root)), "the two other rows are counted")
	AssertEqual(Told, _KDR_Said(Home), "and the damaged one is told, without its keys")
	; The next read adds its new rows the same way
	ReaderStore_ForgetLines(Home.Lines)
	FileAppend(ReaderLedger_Batch("2026-03-05", _KDR_Row(4, "[[8,100]]"), _KDR_Row(5, '[["d",100]]')), Ledger, "UTF-8-RAW")
	AssertEqual("4", ReaderLedger_Read(KLR_BuildDatabase(Home.Root), "SELECT SUM(chars) FROM agg_app_day;"))
	AssertContains(_KDR_Said(Home), "(device=pc id=4).")
}
Test("Damaged typing row: a number for a character costs its own row only (damaged-row-build)", ReaderLedger_Build.Bind(_KDR_Build))

_KDR_Shapes(Home) {
	Read(Raw) {
		ReaderStore_ForgetLines(Home.Lines)
		Answer := KLR_NormalizeTypingEventsJson(Raw, "pc", 7, &Clear, &Events)
		return Answer . " " . Clear . " " . _WKB_Text(Events) . " " . Home.Lines.Length
	}
	for Raw in ["[[7,5]]", '[["a",5],[7,5]]', '[[["a"],5]]', "[[true,5]]"]
		AssertEqual("1 [] [] 1", Read(Raw), Raw)
	AssertEqual('1 [["7",5]] [[7 5]] 0', Read('[["7",5]]'), "a typed digit is a text")
	; What the walker passes over by itself does not cost the row
	AssertEqual('1 [[7],["a",5]] [[7] [a 5]] 0', Read('[[7],["a",5]]'))
	OpenVault_Attach()
	try AssertEqual("1 [] [] 1", Read(KL_Enc_Encrypt("[[7,5]]")), "a sealed row was opened, so it is judged alike")
	finally OpenVault_Detach()
}
Test("Damaged typing row: only a text is a character (damaged-row-shapes)", ReaderHome_Run.Bind(_KDR_Shapes))
