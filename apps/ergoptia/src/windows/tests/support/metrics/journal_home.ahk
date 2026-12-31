; tests/support/metrics/journal_home.ahk

; ==============================================================================
; MODULE: Journal Home Fixture
; DESCRIPTION:
; Runs a test body over a fresh journal folder: every Keystats field, the walker's
; context, the open dashboards and the log sink are put back afterwards, and the
; folder is removed. The body receives the folder and the lines logged so far.
; It works on copies of the lists: what it adds to one would stay after it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../filesystem_write_lock.ahk

; @param Body {Func} Called with a Home: Root {String} and Lines {Array}.
JournalHome_Run(Body) {
	Saved := Map()
	for Name in Keystats.OwnProps() {
		if !Keystats.GetOwnPropDesc(Name).HasOwnProp("Value") || Name = "Prototype" || Name = "__Init"
			continue
		Saved[Name] := Keystats.%Name%
		if Type(Saved[Name]) = "Array" || Type(Saved[Name]) = "Map"
			Keystats.%Name% := Saved[Name].Clone()
	}
	; What production declares and the headless store may not hold yet.
	for Name in ["_today_fh", "_today_fh_date", "state_json_path", "today_log_date", "rollover_in_progress"]
		if !Saved.Has(Name)
			Saved[Name] := JournalHome_Run
	Others := {Windows: KLWV.windows, Context: KLW.ctx, Batch: KLW.batch, LastTick: KLHook.last_tick,
		Settled: KLSetAside.settled}
	Home := {Root: _FSWL_Path() . "-home", Lines: []}
	DirCreate(Home.Root)
	try {
		_JournalHome_Open(Home)
		JournalHome_ForgetLines(Home)
		LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		Body.Call(Home)
	} finally {
		LoggerClearTestSink()
		if Keystats.HasOwnProp("_today_fh") && IsObject(Keystats._today_fh)
			Keystats._today_fh.Close()
		for Name, Value in Saved {
			if Value == JournalHome_Run
				Keystats.DeleteProp(Name)
			else
				Keystats.%Name% := Value
		}
		KLWV.windows := Others.Windows, KLW.ctx := Others.Context, KLW.batch := Others.Batch
		KLHook.last_tick := Others.LastTick, KLSetAside.settled := Others.Settled
		DirDelete(Home.Root, true)
	}
}

_JournalHome_Open(Home) {
	Keystats.initialized := true
	Keystats._shutting_down := false
	Keystats.rollover_in_progress := false
	Keystats.rollover_pending := 0
	Keystats.data_sql_receipt := 0
	Keystats.ledger_purge := "", KLLedgerPurge.cleaned := "", KLLedgerPurge.copies_of := ""
	Keystats.today_log_path := Home.Root . "\today.log"
	Keystats.state_json_path := Home.Root . "\state.json"
	Keystats.data_sql_path := Home.Root . "\data.sql"
	Keystats.today_log_offset := 0
	Keystats.today_log_date := KL_Today()
	Keystats._today_fh := unset
	Keystats._today_fh_date := ""
	Keystats._pending_entries := []
	Keystats._ingest_drained_mark := ""
	Keystats._journal_handoff_tick := 0
	Keystats.next_event_id := 100
	KLWV.windows := Map()
	KLW.ctx := Map()
	KLHook.last_tick := 0
	KLSetAside.settled := ""
}

; One journal entry of an ordinary event.
JournalHome_Entry(Id, Key := "Ctrl+C") {
	return Map("type", "shortcut", "_event_id", Id, "timestamp", KL_NowTimestamp(),
		"app", "fixture.exe", "key", Key)
}

; Starts the list of logged lines again: a line said before is then logged anew
; rather than withheld as a repeat of the last one.
JournalHome_ForgetLines(Home) {
	global _LOGGER_DEDUP_KEY
	Home.Lines.Length := 0
	_LOGGER_DEDUP_KEY := ""
}

; How many logged lines hold a text.
JournalHome_Logged(Home, Text) {
	Count := 0
	for Line in Home.Lines
		Count += InStr(Line, Text, true) ? 1 : 0
	return Count
}
