; tests/unit/metrics/engine/reader/test_ledger_frames.ahk

; ==============================================================================
; MODULE: Ledger Frame Index Tests
; DESCRIPTION:
; The replay frames of a ledger read forward: whole lines, the last committed
; byte, the first real batch header of each frame, and the same ledger whatever
; the size of one read, a character split between two reads included.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk
#Include %A_ScriptDir%/support/metrics/walker_batch.ahk

; Indexes Content read by Chunk bytes; the body receives what it answered.
_KLF_Index(Content, Chunk, Cursor := unset) {
	Path := _FSWL_Path() . ".sql"
	Saved := [KLRRebuild.chunk_bytes, KLRRebuild.index_observer]
	Seen := []
	try {
		FileAppend(Content, Path, "UTF-8-RAW")
		State := _KLR_RebuildNewState(0, [Path])
		Ledger := State["ledgers"][1]
		if IsSet(Cursor)
			Ledger["cursor"] := Cursor
		KLRRebuild.chunk_bytes := Chunk
		KLRRebuild.index_observer := (Info) => Seen.Push(Info)
		_KLR_RebuildIndex(State, Ledger)
		return {Ledger: Ledger, Seen: Seen, Path: Path}
	} finally {
		KLRRebuild.chunk_bytes := Saved[1], KLRRebuild.index_observer := Saved[2]
		if FileExist(Path)
			FileDelete(Path)
	}
}

_KLF_Summary(Ledger) {
	return _WKB_Text(Ledger["frames"]) . " end " . Ledger["end"] . " cursor " . Ledger["cursor"] . " at " . Ledger["frame_cursor"]
		. " trimmed " . Ledger["trimmed"] . " finished " . Ledger["finished"]
}

_KLF_Batch(Name, Body) => "-- === ingest batch " . Name . " ===`nBEGIN;`n" . Body . "COMMIT;`n"

; What a refused call says, "" when it was accepted.
_KLF_Refusal(Callback) {
	try Callback()
	catch KLRRebuildRefusal as Err
		return Err.Message
	return ""
}

_KLF_OneRead() {
	First := "PRAGMA x;`n" . _KLF_Batch(1, "SELECT 'é';`n")
	Whole := First . _KLF_Batch(2, "SELECT 2;`n")
	Size := StrPut(Whole, "UTF-8") - 1
	AssertEqual("[[0 " . Size . " 10]] end " . Size . " cursor " . Size . " at 1 trimmed 1 finished 0",
		_KLF_Summary(_KLF_Index(Whole, 4096).Ledger), "one read is one frame, from its first header")
	AssertEqual("[[0 " . Size . " 10]] end " . Size . " cursor " . Size . " at 1 trimmed 1 finished 0",
		_KLF_Summary(_KLF_Index(Whole . "-- === ingest batch 3 ===`nBEGIN;`nSELECT 3;", 4096).Ledger), "an unfinished batch is left for the next read")
	AssertEqual("[[0 " . Size . " 10]] end " . Size . " cursor 12 at 1 trimmed 1 finished 0",
		_KLF_Summary(_KLF_Index(Whole, 4096, 12).Ledger), "a resumed replay keeps its place")
	AssertEqual("[[0 14 -1]] end 14 cursor 14 at 1 trimmed 1 finished 0",
		_KLF_Summary(_KLF_Index("BEGIN;`nCOMMIT;", 4096).Ledger), "a last line without an end still commits")
	AssertEqual("[[0 15 -1]] end 15 cursor 15 at 1 trimmed 1 finished 0",
		_KLF_Summary(_KLF_Index("BEGIN;`nCOMMIT;`n" . "-- === ingest batch 2 ===`nBEGIN;`n", 4096).Ledger), "a header after the last commit opens nothing")
}
Test("Ledger frames: one read keeps the committed batches and their first header (ledger-frames-one-read)", _KLF_OneRead)

_KLF_NothingCommitted() {
	for Content in ["", "-- === ingest batch 1 ===`nBEGIN;`nSELECT 1;`n", " COMMIT;`n", "COMMIT; x;`n", "SELECT 'a`nCOMMIT;`n';`n"]
		AssertEqual("[] end 0 cursor 0 at 0 trimmed 1 finished 1", _KLF_Summary(_KLF_Index(Content, 4096).Ledger), "nothing to replay in <" . Content . ">")
	AssertEqual("[[0 17 -1]] end 17 cursor 17 at 1 trimmed 1 finished 0", _KLF_Summary(_KLF_Index("BEGIN;`nCOMMIT; `t`n", 4096).Ledger),
		"blanks after a commit belong to it")
}
Test("Ledger frames: a ledger without a whole transaction has nothing to replay (ledger-frames-none)", _KLF_NothingCommitted)

_KLF_AnyReadSize() {
	Quoted := "SELECT 'é😀`n-- === ingest batch fake ===`nCOMMIT;`n漢';`n"
	Whole := "PRAGMA x;`n" . _KLF_Batch(1, Quoted) . _KLF_Batch(2, "SELECT 2;`n")
	Bytes := Buffer(StrPut(Whole, "UTF-8"))
	StrPut(Whole, Bytes, "UTF-8")
	Size := Bytes.Size - 1
	Second := StrPut("PRAGMA x;`n" . _KLF_Batch(1, Quoted), "UTF-8") - 1
	for Chunk in [1, 2, 3, 5, 11, 32, 64, Size - 1, Size, Size + 1] {
		Ledger := _KLF_Index(Whole . "BEGIN;`nSELECT 'torn 漢", Chunk).Ledger
		AssertEqual(Size, Ledger["end"], "the last commit, read by " . Chunk)
		Next := 0, Headers := ""
		for Frame in Ledger["frames"] {
			AssertEqual(Next, Frame[1], "frames follow each other without a hole, read by " . Chunk)
			AssertTrue(Frame[1] = 0 || NumGet(Bytes, Frame[1] - 1, "UChar") = 10, "a frame starts a line")
			AssertTrue(Frame[3] = -1 || (Frame[3] >= Frame[1] && Frame[3] < Frame[2]), "a header lies in its frame")
			Headers .= Frame[3] = -1 ? "" : Frame[3] . " "
			Next := Frame[2]
		}
		AssertEqual(Size, Next, "the frames cover the whole ledger")
		AssertTrue(Headers == "10 " . Second . " " || Headers == "10 ", "only a real batch header is one, read by " . Chunk . ": " . Headers)
		if Chunk <= 11
			AssertEqual("10 " . Second . " ", Headers, "short reads see both batches")
	}
}
Test("Ledger frames: the read size never moves a batch (ledger-frames-read-size)", _KLF_AnyReadSize)

_KLF_Progress() {
	Content := "BEGIN;`nCOMMIT;`nSELECT 1;`n"
	Result := _KLF_Index(Content, 10, 4)
	AssertEqual(3, Result.Seen.Length, "each read reports once")
	Expected := [[10, 1, 1, 8], [20, 2, 2, 17], [25, 3, 3, 0]]
	for Index, Info in Result.Seen {
		AssertEqual(Expected[Index][1] . " " . Expected[Index][2], Info["indexed_bytes"] . " " . Info["frame_count"])
		AssertEqual("0 indexing 25 21 0 0  25", Info["final"] . " " . Info["phase"] . " " . Info["total_bytes"] . " " . Info["done_bytes"] . " "
			. Info["run_bytes"] . " " . Info["elapsed_ms"] . " " . Info["oldest_complete"] . " " . Info["index_total_bytes"])
		AssertEqual(Result.Path, Info["path"])
	}
	Last := Result.Seen[3]
	AssertEqual("4 29", Last["probe_calls"] . " " . Last["probe_bytes"], "every byte is probed once, and each probe adds its closing mark")
	AssertEqual("[[0 7 -1] [7 15 -1]]", _WKB_Text(Result.Ledger["frames"]))
}
Test("Ledger frames: the index reports each read, without a replayed byte (ledger-frames-progress)", _KLF_Progress)

_KLF_NoObserver() {
	Saved := KLRRebuild.index_observer
	try {
		KLRRebuild.index_observer := 0
		_KLR_RebuildIndexNotify(Map(), Map(), Map(), 0)
		Calls := 0
		KLRRebuild.index_observer := (Info) => Calls += 1
		_KLR_RebuildIndexNotify(Map("ledgers", [], "oldest_complete", ""), Map("path", "p"),
			Map("read_bytes", 0, "frames", [], "probe_calls", 0, "probe_bytes", 0), 0)
		AssertEqual(1, Calls)
	} finally KLRRebuild.index_observer := Saved
}
Test("Ledger frames: nobody has to watch the index (ledger-frames-observer)", _KLF_NoObserver)

_KLF_Refusals() {
	Saved := KLRRebuildConst.MAX_FRAME_BYTES
	try {
		AssertEqual("the ledger frame read size must be positive", _KLF_Refusal(() => _KLF_Index("COMMIT;`n", 0)))
		KLRRebuildConst.MAX_FRAME_BYTES := 12
		AssertEqual("", _KLF_Refusal(() => _KLF_Index("-- 456789012`nCOMMIT;`n", 6)), "a line may be as long as the bound")
		AssertEqual("a ledger incomplete physical line exceeds the frame carry bound",
			_KLF_Refusal(() => _KLF_Index("-- 45678901234567`nCOMMIT;`n", 13)), "one byte more is refused")
	} finally KLRRebuildConst.MAX_FRAME_BYTES := Saved
	AssertEqual("a ledger is outside the canonical statement framing contract",
		_KLF_Refusal(() => _KLF_Index("CREATE TRIGGER t AFTER INSERT ON x BEGIN SELECT 1;`n", 4096)))
}
Test("Ledger frames: an endless line and a foreign statement are refused (ledger-frames-refusals)", _KLF_Refusals)

_KLF_LexicalStates() {
	SQLite_EnsureModule()
	for Sample in [["SELECT 1;`n", 1, 1, 1, 11], ["é'a`n", 1, 2, 2, 13], ["a'`n", 2, 1, 1, 5], ["``a`n", 1, 4, 4, 19],
		["[a`n", 1, 5, 5, 24], ["/*`n", 1, 6, 6, 30], ["x`n", 6, 6, 6, 36], ["", 1, 1, 1, 1]] {
		Index := Map("lexical", Sample[2], "probe_calls", 0, "probe_bytes", 0)
		Size := _KLR_RebuildFrameState(Sample[1], Index)
		AssertEqual(StrPut(Sample[1], "UTF-8") - 1, Size, "the bytes of the text alone")
		AssertEqual(Sample[3] . " " . Sample[4] . " " . Sample[5], Index["lexical"] . " " . Index["probe_calls"] . " " . Index["probe_bytes"],
			"the state after <" . Sample[1] . "> from " . Sample[2])
	}
}
Test("Ledger frames: quotes and comments decide where a statement ends (ledger-frames-lexer)", _KLF_LexicalStates)

_KLF_Scan() {
	SQLite_EnsureModule()
	Text := "SELECT 'é';`n" . _KLF_Batch("é", "") . _KLF_Batch(2, "") . "SELECT 3"
	Index := Map("frames", [], "lexical", 1, "commit", 0, "probe_calls", 0, "probe_bytes", 0)
	_KLR_RebuildFrameScan(Text, 100, 999, Index)
	AssertEqual("[[100 999 113]] " . 100 + StrPut(Text, "UTF-8") - 1 - 8, _WKB_Text(Index["frames"]) . " " . Index["commit"],
		"offsets count bytes from the start of the ledger")
	AssertEqual(1, Index["lexical"])
	Index := Map("frames", [], "lexical", 2, "commit", 7, "probe_calls", 0, "probe_bytes", 0)
	_KLR_RebuildFrameScan("-- === ingest batch 1 ===`nCOMMIT;`n", 0, 34, Index)
	AssertEqual("[[0 34 -1]] 7 2", _WKB_Text(Index["frames"]) . " " . Index["commit"] . " " . Index["lexical"], "inside a typed text neither line is real")
}
Test("Ledger frames: a scan places headers and commits by their byte (ledger-frames-scan)", _KLF_Scan)

_KLF_Logged() {
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_DEDUP_KEY
	Saved := [_LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED]
	Lines := []
	try {
		_LOGGER_INFO_ENABLED := true
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => InStr(Line, "[KLReader]") ? Lines.Push(Line) : 0)
		_KLF_Index("BEGIN;`nCOMMIT;`n-- rest`n", 9)
	} finally {
		LoggerSetTestSink(Saved[1])
		_LOGGER_INFO_ENABLED := Saved[2]
	}
	AssertEqual(2, Lines.Length, "an index logs its start and its end")
	AssertContains(Lines[1], "[START] [KLReader] Indexing 23 ledger byte(s) before newest-first metrics replay.")
	AssertContains(Lines[2], "[SUCCESS] [KLReader] Indexed 23 ledger byte(s) into 2 replay frame(s).")
}
Test("Ledger frames: an index logs its start and what it found (ledger-frames-logged)", _KLF_Logged)
