; tests/unit/metrics/engine/reader_edges/test_frame_reads.ahk

; ==============================================================================
; MODULE: Ledger Frame Read Tests
; DESCRIPTION:
; The ledger index between two reads: the quote a line left open is closed by
; the next one, the bytes past a read never count, and the worker handles its
; messages before it reads on.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk
#Include %A_ScriptDir%/support/metrics/walker_batch.ahk

; Indexes Content by Chunk bytes; Watch is called after each read.
; @returns {Map} The indexed ledger.
_RXR_Index(Content, Chunk, Watch) {
	Path := _FSWL_Path() . ".sql"
	Saved := [KLRRebuild.chunk_bytes, KLRRebuild.index_observer]
	try {
		FileAppend(Content, Path, "UTF-8-RAW")
		State := _KLR_RebuildNewState(0, [Path])
		KLRRebuild.chunk_bytes := Chunk
		KLRRebuild.index_observer := Watch
		_KLR_RebuildIndex(State, State["ledgers"][1])
		return State["ledgers"][1]
	} finally {
		KLRRebuild.chunk_bytes := Saved[1], KLRRebuild.index_observer := Saved[2]
		if FileExist(Path)
			FileDelete(Path)
	}
}

_RXR_OpenQuotes() {
	SQLite_EnsureModule()
	for Sample in [['a"`n', 3], ["a``;`n", 4], ["a'b]`n", 5]] {
		Index := Map("lexical", Sample[2], "probe_calls", 0, "probe_bytes", 0)
		AssertEqual(StrLen(Sample[1]), _KLR_RebuildFrameState(Sample[1], Index), "the bytes of the text alone")
		AssertEqual(1, Index["lexical"], "the name left open is closed by <" . Sample[1] . ">")
	}
}
Test("Reader edges: each kind of quoted name closes on a later read (reader-edge-frame-quotes)", _RXR_OpenQuotes)

; A short read may get the block an earlier, longer one gave back, whose last bytes
; are still there past its own end. Here those are line ends, and the short read
; starts inside a letter: a line end that is not its own would move every frame.
_RXR_ShorterRead() {
	static LONG := 24, SHORT := 20, ROUNDS := 40
	Text := ""
	loop ROUNDS
		; Two reads of 24 bytes ending with line ends, the second one also with the
		; first byte of a letter, then one of 20 bytes without a line end.
		Text .= "-- 4567890123456789`n`n`n`n`n-- 4567890123456789`n`n`n`né-- 4567890123456789"
	Content := Text . "`nBEGIN;`nCOMMIT;`n"
	Reads := 0
	Resize(Info) {
		Reads += 1
		KLRRebuild.chunk_bytes := Mod(Reads, 3) = 2 ? SHORT : LONG
	}
	Ledger := _RXR_Index(Content, LONG, Resize)
	Size := StrPut(Content, "UTF-8") - 1
	AssertEqual(Size, Ledger["end"], "the last commit ends the ledger")
	Next := 0
	for Frame in Ledger["frames"] {
		AssertEqual(Next, Frame[1], "frames follow each other without a hole")
		Next := Frame[2]
	}
	AssertEqual(Size, Next)
}
Test("Reader edges: a read counts its own bytes only (reader-edge-frame-short-read)", _RXR_ShorterRead)

; While a critical thread runs, a posted message waits for the next pause.
_RXR_Messages() {
	static PROBE := 0x02B0, LONG_CRITICAL_MS := 60000
	Handled := 0, Counts := ""
	Receive(*) => Handled += 1
	Post(Info) {
		Counts .= Handled . " "
		DllCall("user32\PostMessageW", "Ptr", A_ScriptHwnd, "UInt", PROBE, "Ptr", 0, "Ptr", 0)
	}
	Previous := A_IsCritical
	OnMessage(PROBE, Receive)
	try {
		Critical(LONG_CRITICAL_MS)
		_RXR_Index("-- 456`n-- 456`n-- 456`n", 7, Post)
		AssertEqual("0 1 2 ", Counts, "each read starts with the messages of the previous one handled")
		AssertEqual(3, Handled, "the last read leaves none waiting")
	} finally {
		Critical(Previous ? Previous : "Off")
		OnMessage(PROBE, Receive, 0)
	}
}
Test("Reader edges: an index answers its messages between two reads (reader-edge-frame-messages)", _RXR_Messages)
