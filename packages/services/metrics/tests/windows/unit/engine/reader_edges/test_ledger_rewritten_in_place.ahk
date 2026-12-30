; tests/unit/metrics/engine/reader_edges/test_ledger_rewritten_in_place.ahk

; ==============================================================================
; MODULE: Ledger Rewritten In Place Tests
; DESCRIPTION:
; A synchronization tool or a restored copy can write another content into the very
; file the dashboard has read, longer than it was. Its size and its identity then look
; like an ordinary append: only the bytes already read tell that they changed.
; ==============================================================================

#Requires AutoHotkey v2.0

; One batch: the typed letter carries the row, so that each one is counted.
_LRIP_Batch(Id, Letter, Day := "2026-01-01") {
	return _KLRDC_TypingBatch(Id, Day . " 10:00:0" . Id . ".000", Day, "code.exe", [Letter])
}

; Writes another text into the same native file.
_LRIP_Rewrite(Text) {
	Ledger := _KLRDC_LedgerPath(), Before := KLR_LedgerSnapshot(Ledger)
	Writer := FileOpen(Ledger, "rw", "UTF-8-RAW")
	try Writer.Write(Text), Writer.Length := Writer.Pos
	finally Writer.Close()
	After := KLR_LedgerSnapshot(Ledger)
	AssertTrue(KLR_LedgerFileIsSame(Before, After), "positive control: it is the same file")
	AssertTrue(After["size"] > Before["size"], "positive control: it looks like an append")
}

; Each typed letter with how often it was counted.
_LRIP_Letters(Db) {
	Text := ""
	for Row in SQLite_Query(Db, "SELECT token, SUM(c) AS n FROM ngram_chars GROUP BY token ORDER BY token;")
		Text .= Row["token"] . Row["n"] . " "
	return RTrim(Text)
}

_LRIP_Run(Body) {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	try {
		_KLRDC_WriteLedger(_KLRDC_Header() . _LRIP_Batch(1, "a") . _LRIP_Batch(2, "b"))
		AssertEqual("a1 b1", _LRIP_Letters(_KLRDC_BuildAsWorker()))
		Body.Call(_KLRDC_Root())
	} finally _KLRDC_Cleanup()
}

; The same rows under other numbers, after one more: read as an append, the last one would
; count twice and the first one never.
_LRIP_Renumbered() => _KLRDC_Header() . _LRIP_Batch(1, "x") . _LRIP_Batch(2, "a") . _LRIP_Batch(3, "b")

_LRIP_Refresh(Build, Root) {
	_LRIP_Rewrite(_LRIP_Renumbered())
	AssertEqual("a1 b1 x1", _LRIP_Letters(Build.Call(Root)), "every row counts once")
	_KLRDC_AppendLedger(_LRIP_Batch(4, "c"))
	AssertEqual("a1 b1 c1 x1", _LRIP_Letters(KLR_BuildDatabase(Root)), "and the next append is read on")
}
Test("Ledger rewritten in place: an open dashboard counts every row once (ledger-in-place)",
	_KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Refresh.Bind(KLR_BuildDatabase))))
Test("Ledger rewritten in place: the next dashboard counts every row once (ledger-in-place)",
	_KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Refresh.Bind((*) => _KLRDC_BuildAsWorker()))))

_LRIP_Saved(Root) {
	_LRIP_Rewrite(_LRIP_Renumbered())
	AssertEqual(0, KLR_CacheSave(KLRCache.db, KLRCache.last_sizes, Root, Root . "probe.log", KLRCache.ledger_snapshots),
		"an image of the old content is not saved for the new one")
}
Test("Ledger rewritten in place: what was read before is not saved for it (ledger-in-place)",
	_KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Saved)))

; An append keeps what was read: nothing is rebuilt for it.
_LRIP_Append(Root) {
	Stored := KLRCache.ledger_snapshots[_KLRDC_LedgerPath()]
	_KLRDC_AppendLedger(_LRIP_Batch(3, "c"))
	Update := KLR_PrepareIncremental(Root, Root . "probe.log")
	AssertTrue(Update["ok"] && !Update["rebuild"], "an ordinary append is read on")
	AssertEqual(1, KLR_CacheSave(KLRCache.db, KLRCache.last_sizes, Root, Root . "probe.log", KLRCache.ledger_snapshots))
	AssertEqual("a1 b1 c1", _LRIP_Letters(KLR_BuildDatabase(Root)))
}
Test("Ledger rewritten in place: an ordinary append is no rewrite (ledger-in-place)",
	_KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Append)))

; The page keeps the past days it was given: only the present one is sent again when the
; past ones did not change.
_LRIP_Seed(Root) {
	Today := "2026-01-02"
	_KLRDC_AppendLedger(_LRIP_Batch(3, "c", Today))
	KLR_BuildDatabase(Root)
	Seed := KLPF_CaptureHistorySeed(Root, Today)
	_KLRDC_AppendLedger(_LRIP_Batch(4, "d", Today))
	KLR_BuildDatabase(Root)
	Current := KLPF_CaptureHistorySeed(Root, Today), Read := Seed["ledgers"][_KLRDC_LedgerPath()]["snapshot"]
	AssertTrue(KLPF_HistorySeedAllowsDelta(Seed, Current), "an append of today")
	Tail := Read.Delete("tail")
	AssertFalse(KLPF_HistorySeedAllowsDelta(Seed, Current), "what cannot be compared proves nothing")
	Read["tail"] := Tail
	_LRIP_Rewrite(_KLRDC_Header() . _LRIP_Batch(1, "x") . _LRIP_Batch(2, "y") . _LRIP_Batch(3, "c", Today)
		. _LRIP_Batch(4, "d", Today) . _LRIP_Batch(5, "e", Today))
	KLR_ResetCache()
	KLR_BuildDatabase(Root)
	AssertEqual("c1 d1 e1 x1 y1", _LRIP_Letters(KLRCache.db))
	AssertFalse(KLPF_HistorySeedAllowsDelta(Seed, KLPF_CaptureHistorySeed(Root, Today)), "the past days changed: all is sent")
}
Test("Ledger rewritten in place: the past days of an open page are sent again (ledger-in-place)",
	_KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Seed)))

; The snapshots of what was read, where the ledger is locked just before it is compared.
class _LRIP_Locking extends Map {
	Taken := 0, Asked := 0

	__Item[Key] {
		get {
			this.Asked += 1
			; The first one is the comparison of the sizes
			if this.Asked = 2
				this.Taken := FSOpenExclusiveGuard(Key)
			return super[Key]
		}
		set => super[Key] := Value
	}
}

; What the reader plans after Act changed the ledger, and what it logs.
_LRIP_Plan(Root, Act) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Act.Call(), Plan := KLR_PrepareIncremental(Root, Root . "probe.log")
	finally LoggerClearTestSink()
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return {Plan: _WKB_Text(Plan), Said: Text}
}

_LRIP_Told(Root) {
	Result := _LRIP_Plan(Root, () => _LRIP_Rewrite(_LRIP_Renumbered()))
	AssertEqual("{changed:1 ok:0 rebuild:1 tails:{}}", Result.Plan)
	AssertContains(Result.Said, "[WARNING] [KLReader] Metrics ledger was rewritten in place and grew; rebuilding from source.")
}
Test("Ledger rewritten in place: the rebuild says why (ledger-in-place)", _KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Told)))

; Locked in between, the ledger proves nothing: the last good image stays and no long
; rebuild begins.
_LRIP_Locked(Root) {
	Ledger := _KLRDC_LedgerPath()
	Watched := KLRCache.ledger_snapshots := _LRIP_Locking(Ledger, KLRCache.ledger_snapshots[Ledger])
	try Result := _LRIP_Plan(Root, () => _KLRDC_AppendLedger(_LRIP_Batch(3, "c")))
	finally {
		if Watched.Taken
			FSCloseExclusiveGuard(Watched.Taken)
	}
	AssertTrue(Watched.Taken != 0, "the ledger must be locked before the comparison")
	AssertEqual("{changed:1 ok:0 rebuild:0 tails:{}}", Result.Plan)
	AssertContains(Result.Said, "[ERROR] [KLReader] Incremental ledger comparison failed: Metrics ledger could not be compared with what was read: ")
	AssertEqual("a1 b1 c1", _LRIP_Letters(KLR_BuildDatabase(Root)), "the next refresh reads it on")
}
Test("Ledger rewritten in place: a locked ledger is read later (ledger-in-place)",
	_KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Locked)))

_LRIP_Bytes(Root) {
	Ledger := _KLRDC_LedgerPath()
	_KLRDC_WriteLedger("")
	Empty := KLR_LedgerSnapshot(Ledger)
	_KLRDC_AppendLedger("0123456789")
	AssertTrue(KLR_LedgerContinues(Ledger, Empty), "any text continues an empty ledger")
	AssertFalse(KLR_LedgerContinues(Ledger, Map("size", 11, "tail", "")), "what is no longer there is not continued")
	File := FileOpen(Ledger, "r")
	try AssertEqual("", _KLR_LedgerTail(File, 11))
	finally File.Close()
}
Test("Ledger rewritten in place: only bytes that are there are compared (ledger-in-place)",
	_KLRDC_CheckTeardown.Bind(_LRIP_Run.Bind(_LRIP_Bytes)))

; A name that opens and is no file has neither an identity nor bytes to compare.
_LRIP_NoFile() {
	AssertEqual("{ok:0}", _WKB_Text(KLR_LedgerSnapshot("NUL")))
}
Test("Ledger rewritten in place: what is no file has no snapshot (ledger-in-place)", _LRIP_NoFile)
