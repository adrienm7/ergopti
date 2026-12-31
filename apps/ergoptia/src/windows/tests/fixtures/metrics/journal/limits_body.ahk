; tests/fixtures/metrics/journal/limits_body.ahk

; ==============================================================================
; MODULE: Journal Limit Cases
; DESCRIPTION:
; What each limit of the journal does to the real owner: when it reads today.log,
; how much of it at once, when it lets the user type, and how far back it looks.
; ==============================================================================

#Requires AutoHotkey v2.0

; Read while the file below loads, which arms the limit of this process.
global TimerPeriods := ""

#Include keystats_core.ahk

; Stands for the timers of AutoHotkey, whose period nothing else can read. The first one
; is the limit of this process, and is real.
SetTimer(Callback := 0, Period := 250, Priority := 0) {
	global TimerPeriods
	if TimerPeriods == ""
		DllCall("SetTimer", "Ptr", 0, "UPtr", 0, "UInt", -Period, "Ptr", CallbackCreate((*) => Callback.Call()))
	TimerPeriods .= Period . " "
}
global OWN_ID := "01234567-89ab-cdef-0123-456789abcdef"

; Opens the journal of this computer over these files; answers the next event number.
Reopen(Files) {
	Folder := Child.root . "\metrics", Own := Folder . "\by_device\" . OWN_ID . "\"
	Keystats.initialized := false, Keystats.device_id := "", Keystats.today_log_date := "", Keystats.next_event_id := 1
	if DirExist(Folder)
		DirDelete(Folder, true)
	DirCreate(Own)
	FileAppend(KL_JsonEncode(Map("device_id", OWN_ID, "host_signature", "this computer")), Own . "device.json", "UTF-8-RAW")
	for Name, Text in Files
		FileAppend(Text, Own . Name, "UTF-8-RAW")
	Same(true, KL_Init(Folder))
	KL_TimerGroupStop(Keystats, ["_initial_ingest_timer", "_ingest_timer", "_midnight_timer"])
	return Keystats.next_event_id
}





; ========================
; ========================
; ======= 1/ Cases =======
; ========================
; ========================

Case_ReadsEveryFiveSeconds() {
	global TimerPeriods := "case "
	Reopen(Map())
	Same(true, InStr(" " . TimerPeriods, " 5000 ") > 0, TimerPeriods)
	Same(true, InStr(" " . TimerPeriods, " 60000 ") > 0, "and looks for midnight every minute: " . TimerPeriods)
}

Case_ReadsFiveThousandLines() {
	FileAppend(StrReplace(Format("{:5001}", ""), " ", "`n"), Keystats.today_log_path, "UTF-8-RAW")
	First := KL_ReadNewTodayLog()
	Same("1 0 5000", First["ok"] . " " . First["eof"] . " " . First["offset"], "a long journal is read in several passes")
	Keystats.today_log_offset := First["offset"], Rest := KL_ReadNewTodayLog()
	Same("1 5001", Rest["eof"] . " " . Rest["offset"])
}

; A long absence between two keys counts for five seconds in the speed: two keys in
; 5,052 ms are 4.7506 words a minute.
Case_CapsAnAbsence() {
	Snapshot := {Events: [["a", 9000, Map()], ["b", 52, Map()]], Clicks: 0, Scrolls: 0, Distance: 0, App: "editor.exe",
		EventId: 7, OpenedAt: KL_NowTimestamp(), Text: "ab", Title: "Letter", Url: "", FieldRole: "", Layout: "", Pause: 0}
	Same(true, _KL_PublishBufferSnapshot(Snapshot, A_TickCount))
	Same("4.8", Keystats._pending_entries[1]["wpm"])
}

; The open pages are told once the user stopped typing for half a second.
Case_TellsAfterHalfASecond() {
	Told := ""
	KLHook.DefineProp("last_tick", {get: (*) => A_TickCount - 500})
	try loop 5 {
		; The clock may move on between its two reads: the pause is then shorter
		Keystats._pending_entries := [Map("type", "shortcut", "_event_id", A_Index, "timestamp", KL_NowTimestamp(), "app", "editor.exe", "key", "Ctrl+C")]
		Same(true, KL_IngestOnce(true)["ok"])
		Told .= Calls("notify")
	} until Told != ""
	finally KLHook.DefineProp("last_tick", {value: 0})
	Same("notify", Told)
}

; The files are written once the user stopped typing for two seconds.
Case_WritesAfterTwoSeconds() {
	Answer := "typing"
	KLHook.DefineProp("last_tick", {get: (*) => A_TickCount - 2000})
	try loop 5
		Answer := KL_IngestOnce().Get("reason", "none")
	until InStr(Answer, "typing") != 1
	finally KLHook.DefineProp("last_tick", {value: 0})
	Same(0, InStr(Answer, "typing"), Answer)
}

; A stop reads at most twenty passes of what is left, then says that it is not finished.
Case_StopsAfterTwentyPasses() {
	Batch := KeystatsConst.INGEST_BATCH_LINES
	KeystatsConst.INGEST_BATCH_LINES := 1
	try {
		FileAppend(StrReplace(Format("{:30}", ""), " ", "`n"), Keystats.today_log_path, "UTF-8-RAW")
		Same(false, KL_Stop())
		Same(20, Keystats.today_log_offset)
	} finally KeystatsConst.INGEST_BATCH_LINES := Batch
}

; With a saved state, only the last 64 KB of the history are searched for a later number.
Case_LooksBackSixtyFourKilobytes() {
	State := KL_JsonEncode(Map("next_event_id", 40, "today_log_offset", 0, "today_log_date", KL_Today()))
	Row := "VALUES ('" . OWN_ID . "', 900, 'x');`n"
	Ledger(Reach) => "INSERT OR IGNORE INTO events_system (device_id, id, timestamp) " . Row
		. "-- " . Format("{:" . Reach - StrLen(Row) - 4 . "}", "") . "`n"
	Same(901, Reopen(Map("state.json", State, "data.sql", Ledger(65536))), "the first byte read")
	Same(40, Reopen(Map("state.json", State, "data.sql", Ledger(65537))), "one byte before")
}

Child_Main([Case_ReadsEveryFiveSeconds, Case_ReadsFiveThousandLines, Case_CapsAnAbsence, Case_TellsAfterHalfASecond,
	Case_WritesAfterTwoSeconds, Case_StopsAfterTwentyPasses, Case_LooksBackSixtyFourKilobytes])
ExitApp(0)
