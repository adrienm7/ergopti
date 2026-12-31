; tests/unit/metrics/engine/reader_edges/test_ledger_tails.ahk

; ==============================================================================
; MODULE: Reader Ledger Tail Tests
; DESCRIPTION:
; What a ledger gained since it was read: which file it is, a read no writer can
; change under it, and what a refresh does with one it cannot trust.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ===================================
; ===================================
; ======= 1/ Which file it is =======
; ===================================
; ===================================

_RQT_File(Changes*) {
	File := Map("ok", true, "volume", 1, "index_high", 2, "index_low", 3, "size", 4, "write_high", 5, "write_low", 6)
	loop Changes.Length // 2
		File[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return File
}

_RQT_Without(Name) {
	File := _RQT_File()
	File.Delete(Name)
	return File
}

_RQT_Same() {
	AssertTrue(KLR_LedgerSnapshotIsSame(_RQT_File(), _RQT_File()), "the same file")
	for Name in ["volume", "index_high", "index_low", "size", "write_high", "write_low"] {
		AssertFalse(KLR_LedgerSnapshotIsSame(_RQT_File(), _RQT_File(Name, 9)), "another " . Name)
		AssertFalse(KLR_LedgerSnapshotIsSame(_RQT_Without(Name), _RQT_Without(Name)), Name . " that neither knows")
		for Value in [1, -2]
			AssertFalse(KLR_LedgerSnapshotIsSame(_RQT_Without(Name), _RQT_File(Name, Value)), Name . " known of the second alone")
		for Value in [2, -3]
			AssertFalse(KLR_LedgerSnapshotIsSame(_RQT_File(Name, Value), _RQT_Without(Name)), Name . " known of the first alone")
	}
}
Test("Reader tail: a file is the same when all that is known of it is (reader-tail-same)", _RQT_Same)





; ==================================
; ==================================
; ======= 2/ A guarded read ========
; ==================================
; ==================================

_RQT_Broken(Text, *) {
	throw Error(Text)
}

; Runs a read with every file answered; the reported lines follow its answer.
_RQT_Read(Home, Call, Steps*) {
	Story := "", ReaderStore_ForgetLines(Home.Lines)
	Closing(Name) => (*) => Story .= " " . Name . " closed"
	Open(Path, Mode, Encoding := "none") {
		Story .= " open " . Mode . " " . Encoding
		return {Handle: Path, Pos: 4, Close: Closing("guard"), Seek: (This, At, From) => Story .= " seek " . At,
			RawRead: (This, Bytes, Count) => (Story .= " last " . Count . " from " . This.Pos, Count)}
	}
	Reader := {Handle: "ledger", Pos: 4, Read: (This, Count := "all") => (Story .= " read " . Count, "text")}
	Answers := [FSOpenStrict, Open, KLR_LedgerSnapshotFromHandle, (Handle) => _RQT_File(), CryptoSha256Bytes, (Bytes) => "digest" . Bytes.Size, Steps*]
	Result := _WKB_Text(StandIns_Run(Answers, Call.Bind(Reader)))
	for Line in ReaderLedger_Said(Home.Lines)
		Story .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return Result . Story
}

_RQT_Guarded(Home) {
	Known := "{index_high:2 index_low:3 ok:1 size:4 tail:digest4 volume:1 write_high:5 write_low:6}"
	Stable := " // Stable ledger read failed; retaining the last-good projection: "
	Whole(Reader) => KLR_ReadStableLedgerChunk(Reader, "ledger")
	Part(Pos, Text, Reader) => (Reader.Pos := Pos, Reader.Read := (*) => Text, KLR_ReadStableLedgerChunk(Reader, "ledger", 7))
	Short(Reader) => (Reader.Pos := 3, Whole(Reader))
	AssertEqual("{ok:1 snapshot:" . Known . " text:text} open r-w UTF-8 read all last 4 from 0 guard closed", _RQT_Read(Home, Whole), "whole")
	AssertEqual("{ok:1 snapshot:" . Known . " text:text} open r-w UTF-8 read 7 last 4 from 0 guard closed", _RQT_Read(Home, (Reader) => KLR_ReadStableLedgerChunk(Reader, "ledger", 7)), "count")
	AssertEqual("{ok:0}", _RQT_Read(Home, Whole, FSOpenStrict, (*) => 0), "no guard")
	AssertEqual("{ok:0}" . Stable . "in use.", _RQT_Read(Home, Whole, FSOpenStrict, _RQT_Broken.Bind("in use")), "guard refused")
	AssertEqual("{ok:0} open r-w UTF-8 read all last 4 from 0 guard closed" . Stable . "Metrics ledger read stopped before its observed end..", _RQT_Read(Home, Short), "short")
	AssertEqual("{ok:1 snapshot:" . Known . " text:a} open r-w UTF-8 last 4 from 0 guard closed", _RQT_Read(Home, Part.Bind(3, "a")), "part")
	AssertEqual("{ok:0} open r-w UTF-8 last 4 from 0 guard closed" . Stable . "Metrics ledger read stopped before its observed end..", _RQT_Read(Home, Part.Bind(3, "")), "part empty")
	AssertEqual("{ok:1 snapshot:" . Known . " text:} open r-w UTF-8 last 4 from 0 guard closed", _RQT_Read(Home, Part.Bind(4, "")), "part end")
	Snapshot(Reader) => KLR_LedgerSnapshot("ledger")
	AssertEqual(Known . " open r none last 4 from 0 guard closed", _RQT_Read(Home, Snapshot), "snapshot")
	AssertEqual("{ok:0}", _RQT_Read(Home, Snapshot, FSOpenStrict, (*) => 0), "snapshot none")
	AssertEqual("{ok:0} // Metrics ledger snapshot open failed: in use.", _RQT_Read(Home, Snapshot, FSOpenStrict, _RQT_Broken.Bind("in use")), "snapshot refused")
	Tail(Reader) => KLR_ReadLedgerTail("ledger", 2)
	Read(Fields*) => [KLR_ReadStableLedgerChunk, (*) => Map(Fields*)]
	AssertEqual("{end_offset:4 ok:1 snapshot:{ok:1} sql:sql} open r UTF-8 seek 2 guard closed", _RQT_Read(Home, Tail, Read("ok", true, "text", "sql", "snapshot", Map("ok", true))*), "tail")
	AssertEqual("{end_offset:2 ok:0 sql:}", _RQT_Read(Home, Tail, FSOpenStrict, (*) => 0), "tail none")
	AssertEqual("{end_offset:2 ok:0 sql:} open r UTF-8 seek 2 guard closed", _RQT_Read(Home, Tail, Read("ok", false)*), "tail refused")
	AssertEqual("{end_offset:2 ok:0 sql:} open r UTF-8 seek 2 guard closed // Incremental ledger snapshot failed after reading 'ledger'.", _RQT_Read(Home, Tail, Read("ok", true, "text", "sql", "snapshot", Map())*), "tail unknown")
	AssertEqual("{end_offset:2 ok:0 sql:} open r UTF-8 seek 2 guard closed // Incremental ledger read failed: lost.", _RQT_Read(Home, Tail, KLR_ReadStableLedgerChunk, _RQT_Broken.Bind("lost")), "tail broken")
}
Test("Reader tail: a ledger is read while no writer can change it (reader-tail-guarded)", ReaderLedger_Build.Bind(_RQT_Guarded))





; ===============================
; ===============================
; ======= 3/ What it does =======
; ===============================
; ===============================

; What a refresh of the ledger "one", read up to 2 of its 4 bytes, plans.
_RQT_Plan(Home, Setup, Steps*) {
	KLR_ResetCache(), ReaderStore_ForgetLines(Home.Lines)
	KLRCache.last_sizes := Map("one", 2), KLRCache.ledger_snapshots := Map("one", _RQT_File("size", 2))
	Setup()
	Tail := Map("ok", true, "sql", "x", "end_offset", 4, "snapshot", _RQT_File())
	Answers := [KLR_ListLedgerPaths, (*) => ["one"], KLR_LedgerSnapshot, (*) => _RQT_File(), KLR_ReadLedgerTail, (*) => Tail,
		KLR_LedgerContinues, (Path, Consumed) => Path = "one" && Consumed["size"] = 2, Steps*]
	Story := _WKB_Text(StandIns_Run(Answers, KLR_PrepareIncremental.Bind(Home.Root, "log")))
	for Line in ReaderLedger_Said(Home.Lines)
		Story .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return Story
}

_RQT_Plans(Home) {
	Known := "{index_high:2 index_low:3 ok:1 size:4 volume:1 write_high:5 write_low:6}"
	Dry := " // Incremental ledger grew but produced no readable SQL bytes."
	Pass() => 0
	Tail(Fields*) => [KLR_ReadLedgerTail, (*) => Map(Fields*)]
	AssertEqual("{changed:1 ok:1 rebuild:0 tails:{one:{end_offset:4 ok:1 snapshot:" . Known . " sql:x}}}", _RQT_Plan(Home, Pass), "plan")
	AssertEqual("{changed:1 ok:0 rebuild:1 tails:{}} // Metrics ledger was rewritten in place and grew; rebuilding from source.", _RQT_Plan(Home, Pass, KLR_LedgerContinues, (*) => false), "rewritten")
	AssertEqual("{changed:0 ok:0 rebuild:0 tails:{}} // Incremental ledger snapshot failed for 'one'.", _RQT_Plan(Home, Pass, KLR_LedgerSnapshot, (*) => Map("size", 4)), "unknown")
	AssertEqual("{changed:1 ok:0 rebuild:0 tails:{}}", _RQT_Plan(Home, Pass, Tail()*), "no tail")
	AssertEqual("{changed:1 ok:0 rebuild:1 tails:{}}", _RQT_Plan(Home, Pass, Tail("ok", true, "sql", "x", "end_offset", 4, "snapshot", _RQT_File("volume", 9))*), "other")
	AssertEqual("{changed:1 ok:0 rebuild:1 tails:{}}", _RQT_Plan(Home, Pass, Tail("ok", true, "sql", "x", "end_offset", 4)*), "no snapshot")
	AssertEqual("{changed:1 ok:0 rebuild:0 tails:{}}" . Dry, _RQT_Plan(Home, Pass, Tail("ok", true, "sql", "x", "end_offset", 2, "snapshot", _RQT_File())*), "no bytes")
	AssertEqual("{changed:1 ok:0 rebuild:0 tails:{}}" . Dry, _RQT_Plan(Home, Pass, Tail("ok", true, "sql", "", "end_offset", 4, "snapshot", _RQT_File())*), "empty")
	AssertEqual("{changed:1 ok:0 rebuild:0 tails:{}}" . Dry, _RQT_Plan(Home, Pass, Tail("ok", true, "end_offset", 4, "snapshot", _RQT_File())*), "no sql")
	Waiting(End) => KLRCache.pending_snapshots := Map("one", Map("snapshot", _RQT_File("size", 2), "end_offset", End))
	AssertEqual("{changed:0 ok:1 rebuild:0 tails:{}}", _RQT_Plan(Home, Waiting.Bind(2), KLR_LedgerSnapshot, (*) => _RQT_File("size", 2)), "waiting")
	AssertEqual("{changed:1 ok:1 rebuild:0 tails:{}}", _RQT_Plan(Home, Waiting.Bind(1), KLR_LedgerSnapshot, (*) => _RQT_File("size", 2)), "no longer")
}
Test("Reader tail: a refresh takes only a tail it can trust (reader-tail-plans)", ReaderLedger_Build.Bind(_RQT_Plans))
