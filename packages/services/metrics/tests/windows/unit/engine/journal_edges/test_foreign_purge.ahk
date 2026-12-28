; tests/unit/metrics/engine/journal_edges/test_foreign_purge.ahk

; ==============================================================================
; MODULE: Purge of Another Device Tests
; DESCRIPTION:
; A history deleted on one computer leaves no copy on the others: the worker that reads
; the purge saves an image without the deleted words, and the driver removes the other
; copies, once, and tells the open dashboards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

_FPU_Lists(Home) => [KLPF_PurgeListPath(Home.Root, "read"), KLPF_PurgeListPath(Home.Root, "done")]

_FPU_Driver(Home) {
	Lists := _FPU_Lists(Home), Device := Keystats.device_id, Generation := KL_MetricsPurgeGeneration()
	Snapshot := KLPF_PrefetchPath("typing", Home.Root), Image := KLR_CachePath(Home.Root)
	Keystats.device_id := "me"
	try {
		Dashboard_Window(Home, "typing"), Dashboard_Window(Home, "apps")
		DirCreate(KLR_CacheDir(Home.Root))
		for Path in [Snapshot, Image]
			FileAppend("typed words", Path)
		_FPU_Read(Home, "")
		AssertEqual("ok 1", _FPU_Asked(Home) . " " . FSExists(Snapshot), "a store nobody purged")
		_FPU_Read(Home, "me 7`n")
		AssertEqual("ok", _FPU_Asked(Home), "this computer's own purge was dealt with")
		AssertEqual("", Dashboard_Posts(Home))
		FSDelete(Snapshot), FileAppend("typed words", Snapshot)
		Forgotten := _Stub_RoiForgotten
		_FPU_Read(Home, "me 7`nother 3`n")
		AssertEqual("canceled", _FPU_Asked(Home), "what was read meanwhile is read again")
		AssertEqual("0 1", FSExists(Snapshot) . " " . FSExists(Image), "the image that applied it stays")
		AssertEqual('{"type":"history_deleted"}', Dashboard_Posts(Home), "the page that keeps a history drops it")
		AssertEqual("0 0", KLWV.windows["typing"]["full_build_done"] . " " . KLWV.windows["apps"]["full_build_done"], "both are read again in full")
		AssertTrue(KL_MetricsPurgeGeneration() > Generation)
		AssertEqual(Forgotten + 1, _Stub_RoiForgotten, "nor do the words and triggers counted so far go on")
		AssertEqual("ok", _FPU_Asked(Home), "once only")
		AssertEqual("", Dashboard_Posts(Home))
		_FPU_Read(Home, "me 7`nother 3`nother 30`n")
		AssertEqual("canceled", _FPU_Asked(Home), "each purge counts")
	} finally {
		Keystats.device_id := Device
		for Path in [Lists[1], Lists[2], Snapshot]
			FSDelete(Path)
	}
}
_FPU_Read(Home, Text) {
	KLPF_WriteAtomic(KLPF_PurgeListPath(Home.Root, "read"), Text)
}

; How a read of the store ends.
_FPU_Asked(Home) {
	Heard := ""
	AssertEqual(1, KLPF_RequestBuild("apps", Home.Root, "full", 0, (Status, *) => Heard .= Status))
	Dashboard_Finish(Home)
	return Heard
}
Test("Foreign purge: this computer's copies go once, and the open pages drop theirs (foreign-purge)", Dashboard_Run.Bind(Dashboard_MetricsOn.Bind(_FPU_Driver)))

; The lists survive a full disk and a cleaned temporary folder.
_FPU_ListsLost(Home) {
	Lists := _FPU_Lists(Home), Device := Keystats.device_id
	Keystats.device_id := "me"
	try {
		Dashboard_Window(Home, "typing")
		; It can be read, not replaced
		FileAppend("", Lists[2]), Held := FileOpen(Lists[2], "r-d")
		_FPU_Read(Home, "other 1`n")
		AssertEqual("canceled ok ok", _FPU_Asked(Home) . " " . _FPU_Asked(Home) . " " . _FPU_Asked(Home), "a list that cannot be written does not start it again")
		AssertEqual('{"type":"history_deleted"}', Dashboard_Posts(Home), "the page is told once")
		Held.Close()
		AssertEqual("ok", _FPU_Asked(Home))
		AssertEqual("other 1`n", FileRead(Lists[2], "UTF-8"), "it is written once it can be")
		FSDelete(Lists[1])
		AssertEqual("ok", _FPU_Asked(Home), "an empty list holds no purge")
		AssertEqual("other 1`n", FileRead(Lists[2], "UTF-8"), "what was dealt with is not forgotten")
		_FPU_Read(Home, "other 2`n")
		AssertEqual("canceled", _FPU_Asked(Home))
		AssertEqual("other 1`nother 2`n", FileRead(Lists[2], "UTF-8"))
	} finally {
		Keystats.device_id := Device
		if IsSet(Held)
			Held.Close()
		for Path in Lists
			FSDelete(Path)
	}
}
Test("Foreign purge: a lost or refused list starts nothing again (foreign-purge)", Dashboard_Run.Bind(Dashboard_MetricsOn.Bind(_FPU_ListsLost)))

; With the metrics off, the journal is closed: its state is not ours to write, and the
; files wait for the first start that has them on.
_FPU_Off(Home) {
	Lists := _FPU_Lists(Home), State := Home.Root . "\state.json"
	Keystats.initialized := false
	try {
		FileAppend('{"next_event_id":7}', State)
		_FPU_Read(Home, "other 1 2026-01-01 10:00:00.000|2026-01-01 11:00:00.000`n")
		AssertEqual("canceled ok", _FPU_Asked(Home) . " " . _FPU_Asked(Home), "the saved copies go all the same, once")
		AssertEqual('{"next_event_id":7} 0', FileRead(State) . " " . FSExists(Lists[2]), "nothing says that it is dealt with")
	} finally {
		for Path in Lists
			FSDelete(Path)
	}
}
Test("Foreign purge: with the metrics off, the files wait (foreign-purge)", Dashboard_Run.Bind(Dashboard_MetricsOn.Bind(_FPU_Off)))

; The purge of another device, as its ledger holds it.
_FPU_Tombstone() {
	return ReaderLedger_Batch("2026-01-02", ReaderLedger_Insert("events_system", "device_id", "dev-two", "id", 3, "ts", "2026-01-02 10:00:00.000",
		"date", "2026-01-02", "action", "metrics_purge", "metadata_json", '{"utc":"2026-01-02 10:00:00.000"}', "utc_offset_min", 0))
}

_FPU_Holds(Path, Word) {
	Bytes := FileRead(Path, "RAW")
	loop Bytes.Size - StrLen(Word)
		if NumGet(Bytes, A_Index - 1, "UChar") = Ord(Word) && StrGet(Bytes.Ptr + A_Index - 1, StrLen(Word), "CP0") == Word
			return true
	return false
}

; Saved into a folder of its own: some systems replace no file that is still read.
_FPU_Worker() {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	Root := _KLRDC_Root(), Other := Root . "by_device\dev-two\data.sql", Apart := Root . "apart\", List := KLPF_PurgeListPath(Apart, "read")
	Save() => KLR_CacheSaveIfOwned(Apart, Root . "reader.log")
	try {
		_KLRDC_WriteLedger(_KLRDC_Header() . ReaderLedger_Batch("2026-01-01",
			ReaderLedger_Insert("events_typing", ReaderLedger_TypingFields("dev-one", 1, "2026-01-01", "zqprivatezq.exe", ReaderLedger_Keys("abc"))*)))
		DirCreate(Root . "by_device\dev-two")
		FileAppend(StrReplace(_KLRDC_Header(), "dev-one", "dev-two"), Other, "UTF-8-RAW")
		_KLRDC_BuildAsWorker()
		AssertTrue(_FPU_Holds(KLR_CachePath(Root), "zqprivatezq"), "the image holds what was typed")
		AssertEqual("0 0", FSExists(KLPF_PurgeListPath(Root, "read")) . " " . Save(), "no purge: no list, and a recent image is not saved again")
		FileAppend(_FPU_Tombstone(), Other, "UTF-8-RAW")
		Db := _KLRDC_BuildAsWorker()
		AssertEqual(0, SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_typing;")[1]["n"])
		AssertEqual(1, Save(), "a purge does not wait for the next save")
		AssertFalse(_FPU_Holds(KLR_CachePath(Apart), "zqprivatezq"), "no page of it keeps a deleted word")
		Beside := 0
		loop files KLR_CacheDir(Apart) . "*", "F"
			Beside += _FPU_Holds(A_LoopFileFullPath, "zqprivatezq")
		AssertEqual(0, Beside, "nor does any file the database left beside it")
		AssertEqual("dev-two 3 2026-01-02 10:00:00.000|2026-01-02 10:00:00.000`n", FileRead(List, "UTF-8"), "with its time, for the files of this computer")
		AssertEqual(0, Save(), "and it is saved once for the same purge")
	} finally {
		for Folder in [Root, Apart]
			FSDelete(KLPF_PurgeListPath(Folder, "read"))
		_KLRDC_Cleanup()
	}
}
Test("Foreign purge: the image that is saved keeps nothing of what was deleted (foreign-purge)", _KLRDC_CheckTeardown.Bind(_FPU_Worker))
