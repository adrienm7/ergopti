; tests/fixtures/metrics/journal/purge_while_off_body.ahk

; ==============================================================================
; MODULE: Purge While Off Cases
; DESCRIPTION:
; With the metrics off, a purge asked on another device still cleans this one's files:
; the real journal is opened for it, by the start or by the read that found the purge,
; and closed again with its places as they were.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk
#Include ../../../../metrics/engine/journal/purge_receipts.ahk

global WORD := "zqprivatezq"

KL_Roi_Forget() => Called("counts")
KLWV_HistoryDeleted(Folder) => Called("pages")
KLPF_ForgetPurged(Folder, KeepImage := false) => Called("copies")
KLPF_CopiesHeld() => false
KLPF_PrefetchPath(Which, Folder) => Child.root . "\app\x_" . Which . ".json"
KLPF_WriteAtomic(Path, Text) => (KL_WriteAtomic(Path, Text), true)

Typed(Timestamp, Text) {
	Keystats._pending_entries.Push(Map("type", "typing", "timestamp", Timestamp, "text", Text, "app", "editor.exe", "events", [],
		"_event_id", Keystats.next_event_id++))
}

; A history of this device, with the metrics turned off after it.
Off() {
	global KL_MIG_BOOT_DELAY_MS := 10
	Keystats.initialized := false, Keystats.device_id := "", Keystats.next_event_id := 1, Keystats.today_log_date := ""
	Folder := Child.root . "\metrics"
	Same(true, KL_Init(Folder, true))
	Typed("2026-01-01 10:00:00.000", WORD), Typed("2099-01-01 10:00:00.000", "later")
	Same(true, KL_IngestOnce(true)["ok"])
	; What this start had to look for is done
	Same(true, KL_LedgerPurge_Run())
	Same(true, KL_LiveStop())
	Same("1", InStr(Text_("data.sql"), WORD) > 0)
	return Folder
}
Text_(Name) => FSExists(Keystats.by_device_dir . Name) ? FileRead(Keystats.by_device_dir . Name, "UTF-8") : ""
Places() {
	State := KL_JsonDecode(Text_("state.json"))
	return State["next_event_id"] . " " . State["today_log_date"] . " " . State.Get("ledger_purge", "?")
}
; The purge this looks at deletes and replaces these files meanwhile: one that is gone
; between its name and its bytes holds nothing.
Holding(Read := FileRead) {
	static GONE := 2
	Names := ""
	loop files Keystats.by_device_dir . "*", "F"
		try {
			if InStr(Read(A_LoopFileFullPath, "UTF-8"), WORD)
				Names .= A_LoopFileName . " "
		} catch OSError as Refusal {
			if Refusal.Number != GONE
				throw Refusal
		}
	return Names
}
Read_(Folder) => KLPF_WriteAtomic(KLPF_PurgeListPath(Folder, "read"), "other 3 2026-01-02 10:00:00.000|2026-01-02 11:00:00.000`n")

Cleaned(Label) {
	loop 100
		if Holding() != "" || Keystats.initialized
			Sleep(20) ; host-bound: the driver's own timer does the work
	Same("", Holding(), Label . ": no byte of it is left")
	Same(1, InStr(Text_("data.sql"), "later") > 0, Label . ": what is later stays")
	Same(0, Keystats.initialized, Label . ": the journal is closed again")
	Same(0, InStr(Calls("register"), "register"), Label . ": nothing was captured")
}

; Read by a dashboard that was open: at once.
Case_FoundWhileOff() {
	Folder := Off(), Before := Places()
	Read_(Folder)
	Same(true, KL_FinishForeignPurges(Folder . "\"))
	Same(1, InStr(Calls(), "copies") > 0, "the saved copies go first")
	Same("", KLPF_ReadPurgeList(Folder, "done"), "not dealt with yet: a stop here forgets nothing")
	Cleaned("found")
	Same(Before, Places(), "the places it goes on from")
	Same(1, InStr(KLPF_ReadPurgeList(Folder, "done"), "other 3 ") > 0)
	Same(false, KL_FinishForeignPurges(Folder . "\"), "once")
	; The metrics come back on
	Same(true, KL_Init(Folder, true))
	Typed("2099-01-02 10:00:00.000", "back")
	Same(true, KL_IngestOnce(true)["ok"])
	Same(1, InStr(Text_("data.sql"), "back") > 0)
	Same(true, KL_LiveStop())
}

; The purge deletes a file while its bytes are asked for.
Case_GoneMeanwhile() {
	Off()
	Same("data.sql today.log ", Holding(), "setup: both hold it")
	Same("data.sql ", Holding(LateRead))
	LateRead(Path, Encoding) {
		if InStr(Path, "today.log")
			FileDelete(Path)
		return FileRead(Path, Encoding)
	}
}

; The driver stopped before that, and starts again with the metrics off.
Case_StartWhileOff() {
	Folder := Off()
	Read_(Folder)
	KL_CleanWhileOff(Folder)
	Cleaned("start")
	Calls()
	Ledger := FileGetTime(Keystats.data_sql_path) . FileGetSize(Keystats.data_sql_path)
	Same(false, KL_LedgerPurge_WaitsWhileOff(RTrim(Keystats.by_device_dir, "\"), Folder), "nothing is left to do")
	Same(Ledger, FileGetTime(Keystats.data_sql_path) . FileGetSize(Keystats.data_sql_path))
}

; A state of an older version says nothing: the history is looked at once.
Case_OlderVersion() {
	Folder := Off()
	State := KL_JsonDecode(Text_("state.json"))
	State.Delete("ledger_purge")
	KL_WriteAtomic(Keystats.state_json_path, KL_JsonEncode(State))
	Same(true, KL_LedgerPurge_WaitsWhileOff(RTrim(Keystats.by_device_dir, "\"), Folder))
	KL_CleanWhileOff(Folder)
	loop 100
		if SubStr(Places(), -1) == "?" || Keystats.initialized
			Sleep(20) ; host-bound: the driver's own timer does the work
	Same("data.sql today.log ", Holding(), "nobody purged it")
	Same(0, Keystats.initialized)
	Same(false, KL_LedgerPurge_WaitsWhileOff(Child.root . "\nowhere", Folder), "a device that never ran")
}

; A driver stopped after it wrote a purge down, before it stored its row.
Case_UnreadPurge() {
	Folder := Off()
	Same(false, KL_LedgerPurge_WaitsWhileOff(RTrim(Keystats.by_device_dir, "\"), Folder), "nothing is left to do")
	Row := KL_MetricsTombstone(KL_NowTimestamp())
	Row["_event_id"] := 90, Row["app"] := "editor.exe"
	FileAppend(KL_JsonEncode(Row) . "`n", Keystats.by_device_dir . "today.log", "UTF-8-RAW")
	Calls()
	KL_CleanWhileOff(Folder)
	loop 100
		if Holding() != ""
			Sleep(20) ; host-bound: the driver's own timer does the work
	Same(1, InStr(Calls(), "copies") > 0, "the saved copies go too")
	Cleaned("unread")
}

Failures() {
	Count := 0
	for Line in Child.logs
		Count += SubStr(Line, 1, 6) == "error "
	return Count
}

; The history file is held while the purge is asked for: it is taken up again in this run.
Case_HeldWhileOff() {
	Folder := Off()
	Times := _TimingsCache["keystats"], Wait := Times["ledger_purge_retry_ms"], Times["ledger_purge_retry_ms"] := 50
	Held := 0
	Ask() => (Held := FileOpen(Keystats.data_sql_path, "r-wd"), KL_AppendLog(KL_MetricsTombstone(KL_NowTimestamp())), KL_SettleMetricsWriter())
	try {
		try Same(false, KL_LedgerPurge_WithJournal(Folder, Ask), "its row cannot be stored")
		finally {
			; Still held at the first try, which says that it failed
			Told := Failures()
			loop 100
				if Failures() == Told
					Sleep(20) ; host-bound: the driver's own timer does the work
			Same(1, Failures() > Told, "it was tried while the file was held")
			Held.Close()
		}
		loop 100
			if Holding() != ""
				Sleep(20) ; host-bound: the driver's own timer does the work
		Cleaned("held")
	} finally Times["ledger_purge_retry_ms"] := Wait
}

; The window in front says nothing of a purge: it may be one that is never recorded.
Case_AnyWindow() {
	MetricsFocusCache.state := {valid: false, last_at: 0, hwnd: 0, process_name: "", app: "", title: "", class: "", failure_reason: "x", timed_out: false}
	Same(false, KL_AppendLog(Map("type", "system_event", "action", "lock")))
	Same(true, KL_AppendLog(KL_MetricsTombstone(KL_NowTimestamp())))
}

Child_Main([Case_FoundWhileOff, Case_StartWhileOff, Case_OlderVersion, Case_UnreadPurge, Case_HeldWhileOff, Case_AnyWindow, Case_GoneMeanwhile])
ExitApp(0)
