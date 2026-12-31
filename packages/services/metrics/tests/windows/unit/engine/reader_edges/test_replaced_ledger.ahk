; tests/unit/metrics/engine/reader_edges/test_replaced_ledger.ahk

; ==============================================================================
; MODULE: Replaced Ledger Fixture Tests
; DESCRIPTION:
; The ledger a reader test writes over another one is another file, each time: the
; file system may give the number of a deleted file to the next one it creates.
; ==============================================================================

#Requires AutoHotkey v2.0

_RLF_EachIsAnotherFile() {
	static WRITES := 20
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	try {
		_KLRDC_WriteLedger("-- 0")
		loop WRITES {
			Before := KLR_LedgerSnapshot(_KLRDC_LedgerPath())
			_KLRDC_WriteLedger("-- " . A_Index)
			After := KLR_LedgerSnapshot(_KLRDC_LedgerPath())
			AssertTrue(Before["ok"] && After["ok"])
			AssertFalse(KLR_LedgerFileIsSame(Before, After), "write " . A_Index . " replaces the file")
			AssertEqual("-- " . A_Index, FileRead(_KLRDC_LedgerPath(), "UTF-8"))
		}
	} finally _KLRDC_Cleanup()
}
Test("Replaced ledger: each write is another file (replaced-ledger-fixture)", _RLF_EachIsAnotherFile)
