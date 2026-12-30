; tests/fixtures/metrics/journal/clean_held_body.ahk

; ==============================================================================
; MODULE: Held File While Off Cases
; DESCRIPTION:
; With the metrics off, the start looks for a purge that was not finished. A file
; another program holds at that moment (a scan, a folder that is synchronized)
; keeps neither the start from going on nor the purge from being done later.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk
#Include ../../../../metrics/engine/journal/purge_receipts.ahk

KL_Roi_Forget() => Called("counts")
KLWV_HistoryDeleted(Folder) => Called("pages")
KLPF_ForgetPurged(Folder, KeepImage := false) => Called("copies")
KLPF_CopiesHeld() => false
KLPF_PrefetchPath(Which, Folder) => Child.root . "\app\x_" . Which . ".json"
KLPF_WriteAtomic(Path, Text) => (KL_WriteAtomic(Path, Text), true)

; A history of this device, with the metrics turned off after it.
Off() {
	global KL_MIG_BOOT_DELAY_MS := 10
	Keystats.initialized := false, Keystats.device_id := "", Keystats.next_event_id := 1, Keystats.today_log_date := ""
	Folder := Child.root . "\metrics"
	Same(true, KL_Init(Folder, true))
	Keystats._pending_entries.Push(Map("type", "typing", "timestamp", "2026-01-01 10:00:00.000", "text", "zqprivatezq",
		"app", "editor.exe", "events", [], "_event_id", Keystats.next_event_id++))
	Same(true, KL_IngestOnce(true)["ok"])
	Same(true, KL_LedgerPurge_Run())
	Same(true, KL_LiveStop())
	Same(false, KL_LedgerPurge_WaitsWhileOff(RTrim(Keystats.by_device_dir, "\"), Folder), "nothing is left to do")
	return Folder
}
Held(Path, Body) {
	File := FileOpen(Path, "r-rwd")
	try return Body.Call()
	finally File.Close()
}
Cleaned() {
	loop 100
		if InStr(FileRead(Keystats.data_sql_path, "UTF-8"), "zqprivatezq") || Keystats.initialized
			Sleep(20) ; host-bound: the driver's own timer does the work
	Same(0, InStr(FileRead(Keystats.data_sql_path, "UTF-8"), "zqprivatezq"), "what the purge deletes is gone")
	Same(0, Keystats.initialized, "the journal is closed again")
}

; today.log holds a purge nobody stored, and cannot be read while the driver starts.
Case_JournalHeld() {
	Folder := Off(), Row := KL_MetricsTombstone(KL_NowTimestamp())
	Row["_event_id"] := 90, Row["app"] := "editor.exe"
	FileAppend(KL_JsonEncode(Row) . "`n", Keystats.by_device_dir . "today.log", "UTF-8-RAW")
	Child.logs := []
	Held(Keystats.by_device_dir . "today.log", () => KL_CleanWhileOff(Folder))
	Same(1, Logged("Whether a metrics purge is left to finish could not be read: "), "it says so")
	Cleaned()
}

; The list of the purges of other devices cannot be read either.
Case_ListHeld() {
	Folder := Off(), List := KLPF_PurgeListPath(Folder, "read")
	KLPF_WriteAtomic(List, "other 3 2026-01-02 10:00:00.000|2026-01-02 11:00:00.000`n")
	Child.logs := []
	Held(List, () => KL_CleanWhileOff(Folder))
	Cleaned()
}

; It is still held when the cleaning begins: it is tried again until it can be read.
Case_ListStillHeld() {
	Folder := Off(), List := KLPF_PurgeListPath(Folder, "read")
	Times := _TimingsCache["keystats"], Wait := Times["ledger_purge_retry_ms"], Times["ledger_purge_retry_ms"] := 20
	KLPF_WriteAtomic(List, "other 3 2026-01-02 10:00:00.000|2026-01-02 11:00:00.000`n")
	Child.logs := [], Told := 0
	StillHeld() {
		KL_CleanWhileOff(Folder)
		loop 100
			if !Told
				Sleep(20), Told := Logged("A metrics purge could not be finished with the metrics off: ") ; host-bound: the driver's own timer does the work
	}
	try {
		Held(List, StillHeld)
		Same(1, Told > 0, "it says that it failed")
		Cleaned()
	} finally Times["ledger_purge_retry_ms"] := Wait
}

Child_Main([Case_JournalHeld, Case_ListHeld, Case_ListStillHeld])
ExitApp(0)
