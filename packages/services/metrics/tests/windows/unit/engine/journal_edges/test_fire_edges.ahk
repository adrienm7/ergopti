; tests/unit/metrics/engine/journal_edges/test_fire_edges.ahk

; ==============================================================================
; MODULE: Expansion Row Edge Tests
; DESCRIPTION:
; The row an expansion leaves in the journal: none before the journal is open, none
; once the driver is paused in the middle, and the group of one that names none.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; Runs Body with a journal that keeps the rows it is given.
_FED_Run(Body, Home) {
	global _Stub_AppendLogRows, _Stub_FlushBufferCalls
	Rows := _Stub_AppendLogRows, Flushes := _Stub_FlushBufferCalls
	_Stub_AppendLogRows := [], _Stub_FlushBufferCalls := 0
	try Body.Call()
	finally {
		Suspend(false)
		_Stub_AppendLogRows := Rows, _Stub_FlushBufferCalls := Flushes
	}
}

_FED_NotOpen() {
	Keystats.initialized := false
	AssertTrue(KL_LogHotstring("abc", "a b c"), "an expansion nobody records is over")
	AssertEqual("0 0", _Stub_AppendLogRows.Length . " " . _Stub_FlushBufferCalls, "a journal that is not open takes nothing")
	Keystats.initialized := true
	AssertTrue(KL_LogHotstring("abc", "a b c"))
	AssertEqual("1 " . KL_HotstringFamily("unknown"), _Stub_AppendLogRows.Length . " " . _Stub_AppendLogRows[1]["h_type"])
}
Test("Expansion row: a journal that is not open takes none (fire-edges)", JournalHome_Run.Bind(_FED_Run.Bind(_FED_NotOpen)))

; The pause comes while the words typed before the expansion are written.
_FED_PausedMidway() {
	Asked := 0
	StillMine() {
		Asked += 1
		if Asked = 2
			Suspend(true)
		return true
	}
	AssertFalse(KL_LogHotstring("abc", "a b c", , , , , , StillMine), "the expansion waits for the end of the pause")
	AssertEqual("1 0", _Stub_FlushBufferCalls . " " . _Stub_AppendLogRows.Length)
	Keystats._shutting_down := true
	AssertTrue(KL_LogHotstring("abc", "a b c"), "a paused driver that quits writes what it holds")
	AssertEqual(1, _Stub_AppendLogRows.Length)
}
Test("Expansion row: a pause in the middle writes none (fire-edges)", JournalHome_Run.Bind(_FED_Run.Bind(_FED_PausedMidway)))
