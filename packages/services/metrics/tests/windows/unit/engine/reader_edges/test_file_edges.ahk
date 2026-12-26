; tests/unit/metrics/engine/reader_edges/test_file_edges.ahk

; ==============================================================================
; MODULE: Reader File Edge Tests
; DESCRIPTION:
; The exact limits of the ledger listing, of the ledger frames and of the
; partial read scope: the last byte, a file marked read-only, a source replaced
; at the very end.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk
#Include %A_ScriptDir%/support/metrics/walker_batch.ahk

; What the scope holds before any read of this process.
global _RXF_FIRST_SCOPE := KLRPartialRead.active . " " . KLRPartialRead.refused.Length





; ==========================
; ==========================
; ======= 1/ Listing =======
; ==========================
; ==========================

; Runs a body over an empty metrics folder, given with its trailing separator.
_RXF_Folder(Body) {
	Root := _FSWL_Path() . "-listing"
	DirCreate(Root)
	try Body.Call(Root . "\")
	finally {
		loop files Root . "\*", "FR"
			FileSetAttrib("-R", A_LoopFilePath)
		DirDelete(Root, true)
	}
}

; The Windows error number a listing is refused with, or how many it found.
_RXF_Listing(Root) {
	try return "listed " . KLR_ListLedgerPaths(Root).Length
	catch KLRLedgerListingError as Err
		return "refused " . Err.Number
}

_RXF_ReadOnly(Root) {
	DirCreate(Root . "by_device\desk")
	FileAppend("-- ledger`n", Root . "by_device\desk\data.sql", "UTF-8-RAW")
	FileSetAttrib("+R", Root . "by_device\desk\data.sql")
	AssertEqual("listed 1", _RXF_Listing(Root), "a read-only ledger is still a ledger")
	Ledger := Root . "by_device\desk\data.sql"
	Row := KLR_LedgerSnapshot(Ledger)
	Row["path"] := Ledger, Row["end_offset"] := Row["size"]
	AssertEqual(1, _KLR_CacheLedgerStillValid(Row, ""), "and its image is still good")
	DirCreate(Root . "other")
	FileAppend("a file", Root . "other\by_device"), FileSetAttrib("+R", Root . "other\by_device")
	AssertEqual("refused 267", _RXF_Listing(Root . "other\"), "a read-only file is no device folder")
}
Test("Reader edges: a read-only ledger is read like another (reader-edge-read-only)", _RXF_Folder.Bind(_RXF_ReadOnly))





; ===============================
; ===============================
; ======= 2/ Partial read =======
; ===============================
; ===============================

_RXF_Scope() {
	AssertEqual("0 0", _RXF_FIRST_SCOPE, "no partial read is open before the first one")
	Saved := [KLRPartialRead.active, KLRPartialRead.refused]
	try {
		KLRPartialRead.active := false
		KLR_BeginPartialRead()
		KLRPartialRead.refused.Push(Map("part", "range", "label", "words", "rc", ""))
		AssertEqual(1, KLR_EndPartialRead().Length)
		AssertEqual(0, KLRPartialRead.refused.Length, "a closed read keeps nothing")
	} finally KLRPartialRead.active := Saved[1], KLRPartialRead.refused := Saved[2]
}
Test("Reader edges: a partial read starts and ends empty (reader-edge-partial-scope)", _RXF_Scope)





; =========================
; =========================
; ======= 3/ Frames =======
; =========================
; =========================

; Indexes Content read by Chunk bytes; Watch sees each report with the path.
; @returns {String} The frames, then the end of the last commit.
_RXF_Frames(Content, Chunk, Watch := 0) {
	Path := _FSWL_Path() . ".sql"
	Saved := [KLRRebuild.chunk_bytes, KLRRebuild.index_observer]
	try {
		if Content is Buffer {
			File := FileOpen(Path, "w", "UTF-8-RAW")
			File.RawWrite(Content), File.Close()
		} else
			FileAppend(Content, Path, "UTF-8-RAW")
		State := _KLR_RebuildNewState(0, [Path])
		KLRRebuild.chunk_bytes := Chunk
		KLRRebuild.index_observer := Watch ? Watch.Bind(Path) : 0
		_KLR_RebuildIndex(State, State["ledgers"][1])
		return _WKB_Text(State["ledgers"][1]["frames"]) . " " . State["ledgers"][1]["end"]
	} catch KLRRebuildRefusal as Err {
		return Err.Message
	} finally {
		KLRRebuild.chunk_bytes := Saved[1], KLRRebuild.index_observer := Saved[2]
		if FileExist(Path)
			FileDelete(Path)
	}
}

_RXF_Bytes() {
	Header := "-- === ingest batch 1 ===`n"
	AssertEqual("[[0 15 -1]] 15", _RXF_Frames("BEGIN;`nCOMMIT;`nSELECT 1;`n", 15), "a frame that starts at the last commit's end is dropped")
	AssertEqual("[[0 6 -1] [6 14 -1]] 14", _RXF_Frames("-- é`nCOMMIT;`n", 4), "a letter cut in two still counts its bytes")
	AssertEqual("[[0 75 0]] 75", _RXF_Frames(Header . "BEGIN;`nCOMMIT;`n" . StrReplace(Header, "1", "2") . "COMMIT;`n" . "x;", 4096),
		"the first of two headers, even at the very first byte")
	AssertEqual("[[0 15 -1]] 15", _RXF_Frames("BEGIN;`nCOMMIT;`n-- rest", 4096), "a last line without its end is a whole one")
	Torn := Buffer(24, 0)
	StrPut("BEGIN;`n", Torn, 7, "UTF-8"), StrPut("COMMIT;`n", Torn.Ptr + 16, 8, "UTF-8")
	NumPut("UChar", 10, Torn, 15)
	AssertEqual("[[0 24 -1]] 24", _RXF_Frames(Torn, 4096), "the empty bytes of an interrupted write are blanks")
}
Test("Reader edges: frames count bytes to the last one (reader-edge-frame-bytes)", _RXF_Bytes)

_RXF_Replaced() {
	Rewrite(Path, Info) {
		if Info["indexed_bytes"] != Info["index_total_bytes"]
			return
		FileAppend("BEGIN;`nCOMMIT;`n", Path . "2", "UTF-8-RAW")
		FileMove(Path . "2", Path, true)
	}
	AssertEqual("a ledger was replaced or rewritten during the rebuild", _RXF_Frames("BEGIN;`nCOMMIT;`n", 8, Rewrite),
		"even when it was read to its end")
}
Test("Reader edges: a ledger replaced after its last read is refused (reader-edge-frame-replaced)", _RXF_Replaced)
