; tests/unit/metrics/engine/journal_edges/test_receipt_ends.ahk

; ==============================================================================
; MODULE: History Receipt End Tests
; DESCRIPTION:
; The last day a receipt may name, and the place where today's news must end for
; the page to take them alone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

_REN_News(Home) {
	Today := "2026-03-04"
	Batch(Id, Day) => ReaderLedger_Batch(Day, ReaderLedger_Typing(Id, Day, "a.exe", "ab"))
	Take() => (KLR_BuildDatabase(Home.Root), KLPF_CaptureHistorySeed(Home.Root, Today))
	Ledger := ReaderHome_Ledger(Home, "pc", Batch(1, "2026-03-03")), Before := Take()
	FileAppend(Batch(2, Today), Ledger, "UTF-8-RAW")
	After := Take()
	AssertEqual(1, KLPF_HistorySeedAllowsDelta(Before, After), "rows of today were added")
	After["ledgers"][Ledger]["offset"] -= 1
	AssertEqual(0, KLPF_HistorySeedAllowsDelta(Before, After), "a receipt that stops before the end of the ledger")
	AssertEqual("1 0", _KLPF_HistorySeedDayValid("9999-12-31") . " " . _KLPF_HistorySeedDayValid("9999-12-32"), "the last day there is")
}
Test("Receipt ends: news end where the receipt says (receipt-ends)", PrefetchHome_Run.Bind(_REN_News))
