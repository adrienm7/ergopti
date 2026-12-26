; tests/unit/metrics/engine/journal/test_ledger_row_format.ahk

; ==============================================================================
; MODULE: Ledger Row Format Tests
; DESCRIPTION:
; Replays ledger_row_vectors.json on the Windows mirror of the shared row rule,
; as the macOS and Linux suites do on the Lua one, and drives the hook-path
; helpers on the real Keystats buffer: a boundary marker and a silence close a
; row into the publication queue, an ordinary key keeps it open.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLRF_Vectors() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\keystats\ledger_row_vectors.json"
	return JsonParse(FileRead(Path, "UTF-8"))
}

; Expands corpus runs into keys; the segment vectors hold ASCII text only.
_KLRF_Keys(Runs) {
	Keys := []
	for Run in Runs {
		if Run.Has("token") {
			Keys.Push(Map("token", Run["token"], "gap_ms", Run["gap_ms"], "context", Run["context"],
				"at", Run.Get("at", "")))
			continue
		}
		Loop Parse Run["text"]
			Keys.Push(Map("token", A_LoopField, "gap_ms", Run["gap_ms"], "context", Run["context"]))
	}
	return Keys
}

_KLRF_Join(Values) {
	Out := ""
	for Index, Value in Values
		Out .= (Index > 1 ? "," : "") . Value
	return Out
}

_KLRF_Corpus() {
	Vectors := _KLRF_Vectors()
	AssertEqual(Vectors["format_version"], LEDGER_ROW_FORMAT_VERSION, "the driver runs the corpus format")
	for Vector in Vectors["segment"]
		AssertEqual(_KLRF_Join(Vector["rows"]), _KLRF_Join(KL_LedgerRowSegment(_KLRF_Keys(Vector["runs"]))),
			Vector["name"])
}
Test("Ledger rows: every corpus sequence is cut into its rows (ledger-row-format)", _KLRF_Corpus)

; The hook writes only keys of the compact schema the corpus holds.
_KLRF_Dates() {
	for Vector in _KLRF_Vectors()["dated"] {
		Sizes := KL_LedgerRowSegment(_KLRF_Keys(Vector["runs"]), &Dates)
		AssertEqual(_KLRF_Join(Vector["rows"]), _KLRF_Join(Sizes), Vector["name"])
		AssertEqual(_KLRF_Join(Vector["dates"]), _KLRF_Join(Dates), Vector["name"])
	}
}
Test("Ledger rows: every row is dated by its first key and cut at midnight (ledger-row-date)", _KLRF_Dates)

_KLRF_MetaKeys() {
	for Key in ["s", "st", "kc", "sk", "erase"]
		AssertTrue(LedgerRowMetaKeys().Has(Key), "the schema holds " . Key)
	AssertFalse(LedgerRowMetaKeys().Has("r"), "a repeated character is not metadata")
}
Test("Ledger rows: the hook's metadata keys are the shared schema (ledger-row-format)", _KLRF_MetaKeys)

_KLRF_HookPath() {
	Saved := Map("events", Keystats.buffer_events, "text", Keystats.buffer_text,
		"rich", Keystats.rich_chunks, "retry", Keystats._retry_snapshots,
		"activity", Keystats.row_activity_tick, "opened", Keystats.row_opened_at, "next_id", Keystats.next_event_id,
		"clicks", Keystats.session_clicks, "scrolls", Keystats.session_scrolls,
		"distance", Keystats.mouse_distance)
	try {
		Keystats.buffer_events := [], Keystats.buffer_text := "", Keystats.rich_chunks := []
		Keystats._retry_snapshots := [], Keystats.row_opened_at := ""
		Keystats.session_clicks := 0, Keystats.session_scrolls := 0, Keystats.mouse_distance := 0
		Push(Token, Gap, At := "2026-12-21 23:59:50.000") {
			KL_LedgerRowBeforePush(Gap, At)
			Keystats.buffer_events.Push([Token, Gap, Map()])
			KL_LedgerRowAfterPush(Token, A_TickCount)
		}
		Push("a", 0), Push("b", 120)
		AssertEqual(0, Keystats._retry_snapshots.Length, "an ordinary key keeps the row open")
		Push("[ENTER]", 90)
		AssertEqual(1, Keystats._retry_snapshots.Length, "Enter closes its row")
		AssertEqual(3, Keystats._retry_snapshots[1].Events.Length)
		AssertEqual(0, Keystats.row_activity_tick, "no row is open after the close")
		Push("c", 100)
		Push("d", LEDGER_ROW_IDLE_CUT_MS)
		AssertEqual(2, Keystats._retry_snapshots.Length, "a silence of the cut closes the row before the key")
		AssertEqual(1, Keystats._retry_snapshots[2].Events.Length)
		AssertEqual(1, Keystats.buffer_events.Length, "the late key opens the next row")
		AssertTrue(Keystats._retry_snapshots[1].EventId < Keystats._retry_snapshots[2].EventId,
			"closed rows queue in screen order")
		Push("e", 100, "2026-12-22 00:00:00.100")
		AssertEqual(3, Keystats._retry_snapshots.Length, "a key of the next day opens a new row")
		AssertEqual("2026-12-21 23:59:50.000", Keystats._retry_snapshots[3].OpenedAt,
			"the row typed before midnight keeps its day, whenever it is written")
		AssertEqual("2026-12-22 00:00:00.100", Keystats.row_opened_at)
		_KL_LedgerRowQueueOpen()
		AssertEqual("2026-12-22 00:00:00.100", Keystats._retry_snapshots[4].OpenedAt)
		AssertEqual("", Keystats.row_opened_at, "no row is open after the close")
	} finally {
		Keystats.buffer_events := Saved["events"], Keystats.buffer_text := Saved["text"]
		Keystats.rich_chunks := Saved["rich"], Keystats._retry_snapshots := Saved["retry"]
		Keystats.row_activity_tick := Saved["activity"], Keystats.row_opened_at := Saved["opened"]
		Keystats.next_event_id := Saved["next_id"]
		Keystats.session_clicks := Saved["clicks"], Keystats.session_scrolls := Saved["scrolls"]
		Keystats.mouse_distance := Saved["distance"]
	}
}
Test("Ledger rows: the hook path closes rows by the shared rule (ledger-row-format)", _KLRF_HookPath)
