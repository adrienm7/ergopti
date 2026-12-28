; tests/unit/metrics/engine/journal_edges/test_history_receipts.ahk

; ==============================================================================
; MODULE: History Receipt Tests
; DESCRIPTION:
; Which proof of the history a page already holds is believed, and when today's
; news alone may be sent to it instead of everything.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/prefetch_home.ahk

_PFS_Snapshot() => Map("ok", true, "volume", 1, "index_high", 0, "index_low", 7, "size", 90, "write_high", 3, "write_low", 4)

; A receipt of one ledger read up to 90, as a capture writes it.
_PFS_Seed(Offset := 90) {
	return Map("version", 2, "store", "C:\m\", "day", "2026-03-04", "projection_format", KLR_CACHE_FORMAT_VERSION, "walker_timings", KL_JsonEncode(KLW_TimingValues()),
		"ledgers", Map("C:\m\by_device\pc\data.sql", Map("offset", Offset, "snapshot", _PFS_Snapshot())))
}
_PFS_Same(Seed) => KLPF_HistorySeedAllowsDelta(Seed, Seed) . (_KLPF_HistorySeedValid(Seed) ? 1 : 0)





; ============================
; ============================
; ======= 1/ A receipt =======
; ============================
; ============================

_PFS_Fields() {
	AssertEqual("11", _PFS_Same(_PFS_Seed()), "a whole receipt is believed")
	Wrong := Map("version", [1, 3, "2", 2.0, "none"], "store", [5, "", "none", "C:\m", "c:/m/", "m\"], "day", [20260304, "", "none", "2026-02-30", "2026-3-04", "2026-03-04 ", "x2026-03-04", "2026-13-01"],
		"ledgers", [[], "", "none"], "projection_format", [KLR_CACHE_FORMAT_VERSION . "0", 5, "", "none"], "walker_timings", ["[]", "none"])
	for Field, Values in Wrong
		for Value in Values {
			Seed := _PFS_Seed()
			if Value = "none"
				Seed.Delete(Field)
			else
				Seed[Field] := Value
			AssertEqual("00", _PFS_Same(Seed), Field . " " . A_Index)
			AssertFalse(KLPF_HistorySeedAllowsDelta(_PFS_Seed(), Seed), "the new receipt is checked too")
		}
	for Seed in [0, "", [], Map()]
		AssertEqual("00", _PFS_Same(Seed))
	for Day in ["2026-02-28", "2024-02-29"]
		AssertTrue(_KLPF_HistorySeedDayValid(Day), Day)
	Seed := _PFS_Seed(), Seed["ledgers"] := Map()
	AssertEqual("11", _PFS_Same(Seed), "a store without a ledger has a receipt too")
}
Test("History receipts: one wrong field and the receipt is not believed (receipt-fields)", _PFS_Fields)

_PFS_Ledgers() {
	With(Path, Change := (*) => 0) {
		Seed := _PFS_Seed(), Ledger := Seed["ledgers"].Delete("C:\m\by_device\pc\data.sql")
		Change(Ledger)
		Seed["ledgers"][Path] := Ledger
		return _PFS_Same(Seed)
	}
	for Path in ["C:\m\by_device\pc\data.sql", "C:/m/by_device/pc/data.sql", "C:\m\by_device\..pc\data.sql"]
		AssertEqual("11", With(Path), Path)
	for Path in [5, "C:\n\by_device\pc\data.sql", "C:\M\by_device\pc\data.sql", "C:\m\by_device\pc\more\data.sql", "C:\m\by_device\data.sql", "C:\m\by_device\.\data.sql", "C:\m\by_device\..\data.sql",
		"C:\m\by_device\pc\data.sql.old", "C:\m\by_device\pc\dataxsql"]
		AssertEqual("00", With(Path), Path)
	Known := "C:\m\by_device\pc\data.sql"
	for Offset in [-1, "90", 90.0, 91]
		AssertEqual("00", With(Known, _PFS_Set.Bind("offset", Offset)), "offset " . A_Index)
	for Offset in [0, 89, 90]
		AssertEqual("11", With(Known, _PFS_Set.Bind("offset", Offset)), "offset " . Offset)
	AssertEqual("00 00 00", With(Known, (Ledger) => Ledger.Delete("offset")) . " " . With(Known, (Ledger) => Ledger.Delete("snapshot")) . " " . With(Known, _PFS_Set.Bind("snapshot", "x")))
	for Field in ["ok", "volume", "index_high", "index_low", "size", "write_high", "write_low"]
		for Value in [-1, "1", 1.5, "none"] {
			if Field = "ok" && Value = "1"
				continue
			AssertEqual("00", With(Known, _PFS_Within.Bind(Field, Value)), Field . " " . Value)
		}
	AssertEqual("00", With(Known, _PFS_Within.Bind("ok", false)))
	for Field in ["volume", "index_high", "index_low", "write_high", "write_low"]
		AssertEqual("11", With(Known, _PFS_Within.Bind(Field, 0)), Field . " may be 0")
	Seed := _PFS_Seed(), Seed["ledgers"][Known] := "x"
	AssertEqual("00", _PFS_Same(Seed))
}
_PFS_Set(Field, Value, Ledger) => Ledger[Field] := Value
_PFS_Within(Field, Value, Ledger) => Value = "none" ? Ledger["snapshot"].Delete(Field) : Ledger["snapshot"][Field] := Value
Test("History receipts: a ledger's place and identity are checked (receipt-ledgers)", _PFS_Ledgers)





; =============================
; =============================
; ======= 2/ Taking one =======
; =============================
; =============================

_PFS_Capture(Home) {
	Bare := RTrim(Home.Root, "\"), Wrong := "ValueError: History seed requires a live projection, absolute store and valid day."
	Take(Root, Day) => ReaderLedger_Refusal(() => KLPF_CaptureHistorySeed(Root, Day))
	Ledger := ReaderHome_Ledger(Home, "pc", ReaderLedger_Batch("2026-03-04", ReaderLedger_Typing(1, "2026-03-04", "a.exe", "ab")))
	AssertEqual(Wrong, Take(Home.Root, "2026-03-04"), "nothing was read yet")
	KLR_BuildDatabase(Home.Root)
	AssertEqual(Wrong . Wrong, Take("relative", "2026-03-04") . Take(Home.Root, "2026-02-30"))
	Seed := KLPF_CaptureHistorySeed(Bare, "2026-03-04")
	Expected := Map("version", 2, "store", Home.Root, "day", "2026-03-04", "projection_format", KLR_CACHE_FORMAT_VERSION, "walker_timings", KL_JsonEncode(KLW_TimingValues()),
		"ledgers", Map(Ledger, Map("offset", FileGetSize(Ledger), "snapshot", KLR_LedgerSnapshot(Ledger))))
	AssertEqual(_WKB_Text(Expected), _WKB_Text(Seed))
	Kept := KLRCache.ledger_snapshots[Ledger]
	KLRCache.ledger_snapshots := Map()
	AssertEqual("Error: History seed offsets and consumed identities disagree.", Take(Home.Root, "2026-03-04"))
	KLRCache.ledger_snapshots := Map("other", Kept)
	AssertEqual("Error: History seed is missing a consumed ledger identity.", Take(Home.Root, "2026-03-04"))
	KLRCache.ledger_snapshots := Map(Ledger, Map("ok", false))
	AssertEqual("Error: History seed contains invalid consumed ledger metadata.", Take(Home.Root, "2026-03-04"))
	KLRCache.ledger_snapshots := Map(Ledger, Kept)
}
Test("History receipts: a receipt states what was read (receipt-capture)", PrefetchHome_Run.Bind(_PFS_Capture))





; ===============================
; ===============================
; ======= 3/ Today's news =======
; ===============================
; ===============================

_PFS_Compared() {
	Known := "C:\m\by_device\pc\data.sql"
	Against(Change) {
		After := _PFS_Seed()
		Change(After)
		return KLPF_HistorySeedAllowsDelta(_PFS_Seed(), After)
	}
	AssertEqual(1, Against((*) => 0))
	AssertEqual("0 0", Against((After) => After["day"] := "2026-03-05") . " " . Against((After) => After["ledgers"]["C:\m\by_device\mac\data.sql"] := After["ledgers"][Known].Clone()))
	Elsewhere(After) {
		After["store"] := "C:\n\", After["ledgers"] := Map()
	}
	Empty := _PFS_Seed(), Empty["ledgers"] := Map(), Other := _PFS_Seed()
	Elsewhere(Other)
	AssertEqual("0 1", KLPF_HistorySeedAllowsDelta(Empty, Other) . " " . KLPF_HistorySeedAllowsDelta(Empty, Empty))
	Renamed(After) {
		After["ledgers"]["C:\m\by_device\mac\data.sql"] := After["ledgers"].Delete(Known)
	}
	AssertEqual("0 0", Against(Renamed) . " " . Against((After) => After["ledgers"][Known]["offset"] := 89))
	for Field in ["volume", "index_high", "index_low", "size", "write_high", "write_low"]
		AssertEqual(0, Against(_PFS_Moved.Bind(Known, Field)), Field)
}
_PFS_Moved(Known, Field, After) => After["ledgers"][Known]["snapshot"][Field] += 1
Test("History receipts: another day, store or file asks for everything (receipt-compared)", _PFS_Compared)

_PFS_News(Home) {
	Today := "2026-03-04"
	Batch(Id, Day) => ReaderLedger_Batch(Day, ReaderLedger_Typing(Id, Day, "a.exe", "ab"))
	Ledger := ReaderHome_Ledger(Home, "pc", Batch(1, "2026-03-03"))
	Take() => (KLR_BuildDatabase(Home.Root), KLPF_CaptureHistorySeed(Home.Root, Today))
	Before := Take()
	AssertEqual(1, KLPF_HistorySeedAllowsDelta(Before, Take()), "no news at all")
	FileAppend(Batch(2, Today), Ledger, "UTF-8-RAW")
	Next := Take()
	AssertEqual("1 0", KLPF_HistorySeedAllowsDelta(Before, Next) . " " . KLPF_HistorySeedAllowsDelta(Next, Before))
	FileAppend(Batch(3, Today), Ledger, "UTF-8-RAW")
	AssertEqual(0, KLPF_HistorySeedAllowsDelta(Before, Next), "the file moved on since it was read")
	Later := Take()
	AssertEqual(1, KLPF_HistorySeedAllowsDelta(Next, Later))
	Later["ledgers"][Ledger]["snapshot"]["write_low"] ^= 1
	AssertEqual(0, KLPF_HistorySeedAllowsDelta(Next, Later), "it must be the very file that was read")
	Later := Take()
	FileAppend(Batch(4, Today) . Batch(5, "2026-03-03"), Ledger, "UTF-8-RAW")
	AssertEqual(0, KLPF_HistorySeedAllowsDelta(Later, Take()), "one row of another day changes the history")
	Later := Take()
	FileAppend("`n-- nothing`nBEGIN TRANSACTION;`nCOMMIT;`n", Ledger, "UTF-8-RAW")
	AssertEqual(0, KLPF_HistorySeedAllowsDelta(Later, Take()), "news without a day proves nothing")
	Last := Take(), Grown := Take()
	Grown["ledgers"][Ledger]["offset"] += 1, Grown["ledgers"][Ledger]["snapshot"]["size"] += 1
	FileMove(Ledger, Home.Root . "away.sql")
	AssertEqual(0, KLPF_HistorySeedAllowsDelta(Last, Grown), "a ledger that went away")
	FileMove(Home.Root . "away.sql", Ledger)
}
Test("History receipts: only rows of today are news (receipt-news)", PrefetchHome_Run.Bind(_PFS_News))
