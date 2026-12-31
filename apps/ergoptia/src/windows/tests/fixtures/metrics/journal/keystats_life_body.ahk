; tests/fixtures/metrics/journal/keystats_life_body.ahk

; ==============================================================================
; MODULE: Journal Life Cases
; DESCRIPTION:
; Opening the journal on a new computer and after a crash, arming its timers,
; starting and stopping every capture module, and the change of day.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; A journal not opened yet, in the case's own metrics folder.
Closed_() {
	Keystats.initialized := false, Keystats.device_id := "", Keystats.today_log_date := "", Keystats.next_event_id := 1
	return Child.root . "\metrics"
}

Failure(Body) {
	try Body.Call()
	catch Any as Err
		return Err.Message
	return "no failure"
}

Kinds() {
	Text := ""
	for Row in Keystats._pending_entries
		Text .= Row["type"] . " "
	return RTrim(Text)
}

HasTimers() => Keystats.HasOwnProp("_ingest_timer") . Keystats.HasOwnProp("_midnight_timer") . Keystats.HasOwnProp("_initial_ingest_timer")

StopTimers() => KL_TimerGroupStop(Keystats, ["_initial_ingest_timer", "_ingest_timer", "_midnight_timer"])





; ==========================
; ==========================
; ======= 1/ Opening =======
; ==========================
; ==========================

Case_NewComputer() {
	Folder := Closed_()
	Child.answers["categories-ready"] := 0
	Cut := Folder . "\.device-a.importing", Running := Folder . "\.device-b.importing"
	for Import in [Cut, Running]
		DirCreate(Import), FileAppend("typed", Import . "\data.sql")
	FileSetTime("20250101", Cut, "M", "D")
	Keystats.health_events_session := 4, Keystats.health_privacy_hits := 5, Keystats._shutting_down := true, KLW.batch := 5
	Same(true, KL_Init(Folder))
	Id := Keystats.device_id
	Same(1, RegExMatch(Id, "^[0-9a-f]{8}-"))
	Same("'" . Id . "'", Keystats._device_id_lit)
	Same(Id . " " . Folder . "\", Keystats.device_obj["device_id"] . " " . Keystats.metrics_dir)
	Own := Folder . "\by_device\" . Id . "\"
	Same("X X X D", (FileExist(Folder . "\.gitignore") ? "X" : "") . " " . (FileExist(Own . "device.json") ? "X" : "") . " "
		. (FileExist(Own . "data.sql") ? "X" : "") . " " . FileExist(KL_ResolveTmpdir() . "ergopti_metrics\" . Id))
	DirDelete(KL_ResolveTmpdir() . "ergopti_metrics\" . Id)
	Same("-- ergopti metrics — device " . Id . " — schema_version 1`n-- This file is APPEND-ONLY. Do not edit by hand.`n"
		. "-- The launcher rebuilds db.sqlite from this file on demand.`nPRAGMA foreign_keys = OFF;`n", FileRead(Own . "data.sql", "UTF-8"))
	Same("1 0 0 0 6 1 " . KL_Today(), Keystats.initialized . " " . Keystats._shutting_down . " " . Keystats.health_events_session . " "
		. Keystats.health_privacy_hits . " " . Keystats.lifecycle_generation . " " . Keystats.next_event_id . " " . Keystats.today_log_date)
	Same("categories-ready, categories-init store, span KL.IngestTick", Calls())
	Same(Folder, LeftCopiesOf, "what an unfinished write left beside the copies is looked for")
	Same("- D", (FileExist(Cut) || "-") . " " . FileExist(Running), "an import that was cut goes, one that may still run stays")
	Same("111 0", HasTimers() . " " . Keystats._ingest_deferred)
	Same(true, KLW.batch is Map)
	Same(0, A_IsCritical)
	Same(true, KL_Init(Child.root . "\elsewhere"), "opened once")
	Same("", FileExist(Child.root . "\elsewhere") . Calls())
	Same(true, StopTimers())
}

; What an older version kept in the state leaves at the start, with the metrics on or off.
Case_TypedState() {
	Old := '{"next_event_id":7,"ngram_ctx":{"contexts":{"editor.exe":{"prev_word":"secret"}}}}'
	Folder := Closed_()
	Same(true, KL_Init(Folder, true)), StopTimers()
	Path := Keystats.state_json_path, Mine := Keystats.by_device_dir
	Write(Text) => (FileOpen(Path, "w", "UTF-8-RAW").Write(Text), Path)
	Keystats.initialized := false, Write(Old)
	Same(true, KL_Init(Folder, true)), StopTimers()
	Same(0, InStr(FileRead(Path), "secret"), "before anything is counted")
	Keystats.initialized := false, Write(Old)
	Other := Folder . "\by_device\other", Cut := Folder . "\.device-a.importing"
	DirCopy(RTrim(Mine, "\"), Other), DirCreate(Cut), FileSetTime("20250101", Cut, "M", "D")
	FileOpen(Other . "\device.json", "w").Write('{"host_signature":"elsewhere"}')
	KL_CleanWhileOff(Folder)
	Same("0 1", (InStr(FileRead(Path), "secret") ? 1 : 0) . " " . (InStr(FileRead(Other . "\state.json"), "secret") ? 1 : 0),
		"this computer's own, not another's")
	Same("-", FileExist(Cut) || "-", "and what a stopped driver left")
	Same(Folder, LeftCopiesOf)
	Child.logs := [], KL_CleanWhileOff(Folder . "\absent")
	Same(0, Child.logs.Length, "metrics that never ran")
	; One that fails keeps none of the others from being cleaned
	Third := Folder . "\by_device\zother"
	DirCopy(RTrim(Mine, "\"), Third)
	for Device in [Path, Third . "\state.json"]
		FileOpen(Device, "w", "UTF-8-RAW").Write(Old)
	DirCreate(Cut), FileSetTime("20250101", Cut, "M", "D"), Child.answers["left-copies"] := "a file is missing"
	Keystats.initialized := false, Held := FileOpen(Path, "r-wd")
	try KL_CleanWhileOff(Folder)
	finally Held.Close()
	Same("1 0", (InStr(FileRead(Path), "secret") ? 1 : 0) . " " . (InStr(FileRead(Third . "\state.json"), "secret") ? 1 : 0))
	Same("-", FileExist(Cut) || "-")
	Lines := Child.logs.Clone(), Said(Text) => (Child.logs := Lines.Clone(), Logged(Text))
	Same("1 1 0", Said("error Keystats The clean-up of the saved copies failed (a file is missing).") . " "
		. Said("error Keystats The clean-up of by_device\" . Keystats.device_id . "\state.json failed (") . " " . Said("secret"),
		"each is named, never what it holds")
	Child.logs := [], Held := FileOpen(Path, "r-r")
	try KL_CleanWhileOff(Folder)
	finally Held.Close()
	Same(1, Logged("error Keystats The clean-up of by_device\" . Keystats.device_id . "\state.json failed (a file is in use)."))
	FileDelete(Path), DirDelete(Third, true)
	; The start with the metrics on goes on as well
	Keystats.initialized := false, DirCreate(Cut), FileSetTime("20250101", Cut, "M", "D")
	Write(Old), Held := FileOpen(Path, "r-wd")
	try KL_Init(Folder, true)
	finally Held.Close(), StopTimers()
	Same("-", FileExist(Cut) || "-", "what follows a state that is held")
}

Case_Deferred() {
	Same(false, (Keystats.initialized := false) || KL_IngestStart(), "metrics are off")
	Child.answers["left-copies"] := "a file is missing"
	Same(true, KL_Init(Closed_(), true), "it opens whatever could not be cleaned")
	Same("error Keystats The clean-up of the saved copies failed (a file is missing).", Child.logs[1])
	Same("111 1", HasTimers() . " " . Keystats._ingest_deferred)
	Same("categories-ready, span KL.IngestTick", Calls())
	Critical(23)
	Same(true, KL_IngestStart())
	Same("23 0", A_IsCritical . " " . Keystats._ingest_deferred), Critical("Off")
	Same("keystats ingest is already armed: KL_IngestStart follows only a deferring KL_Init", Failure(KL_IngestStart))
	for Name in ["_ingest_timer", "_initial_ingest_timer"] {
		Keystats._ingest_deferred := true
		Kept := Keystats.%Name%, Keystats.%Name% := 0
		Same("keystats ingest timers were not published by KL_Init", Failure(KL_IngestStart))
		Keystats.%Name% := Kept
	}
	; The first pass comes shortly after, by its own timer
	Keystats._ingest_deferred := true
	Same(true, KL_IngestStart())
	KL_AppendLog(Map("type", "system_event", "action", "lock"))
	; The child ends by itself if the pass never comes
	while Keystats._pending_entries.Length
		Sleep(10)
	Same(1, InStr(FileRead(Keystats.data_sql_path, "UTF-8"), "'lock'") > 0)
	StopTimers()
}

; Opens a folder that holds what a previous run left: files of its device by name.
Reopen(Files) {
	Folder := Closed_(), Id := "01234567-89ab-cdef-0123-456789abcdef"
	Own := Folder . "\by_device\" . Id . "\"
	if DirExist(Folder)
		DirDelete(Folder, true)
	DirCreate(Own)
	FileAppend(KL_JsonEncode(Map("device_id", Id, "host_signature", "this computer")), Own . "device.json", "UTF-8-RAW")
	for Name, Text in Files
		FileAppend(Text, Own . Name, "UTF-8-RAW")
	Child.logs := [], Child.calls := []
	Opened := KL_Init(Folder, true)
	StopTimers()
	return Opened . " " . Keystats.next_event_id
}

; The counter that names each row starts after every one already written.
Case_Identities() {
	Id := "01234567-89ab-cdef-0123-456789abcdef"
	Ledger(Number) => "INSERT OR IGNORE INTO events_system (device_id, id, timestamp) VALUES ('" . Id . "', " . Number . ", 'x');`n"
	Line(Number) => KL_JsonEncode(Map("type", "system_event", "_event_id", Number, "timestamp", "2026-01-02 03:04:05.006", "action", "a")) . "`n"
	State(Next, Offset := 0) => KL_JsonEncode(Map("next_event_id", Next, "today_log_offset", Offset, "today_log_date", KL_Today()))
	Same("1 40", Reopen(Map("state.json", State(40))))
	Same("1 71", Reopen(Map("state.json", State(40), "data.sql", Ledger(70))), "written after the state was saved")
	Same("1 81", Reopen(Map("state.json", State(40), "data.sql", Ledger(70), "today.log", Line(80))), "not in the ledger yet")
	Same("1 71", Reopen(Map("state.json", State(40, StrLen(Line(80))), "data.sql", Ledger(70), "today.log", Line(80))), "read already")
	Same("1 1000", Reopen(Map("state.json", State(1000), "data.sql", Ledger(70))))
	Same(0, Logged("Allocation state unavailable"))
	Long := Ledger(900)
	loop 1200
		Long .= Ledger(5)
	Same("1 901", Reopen(Map("data.sql", Long)), "without a state the whole ledger is read")
	Same(1, Logged("warn Keystats Allocation state unavailable; recovering identities from complete SQL history."))
	Same("1 40", Reopen(Map("state.json", State(40), "data.sql", Long)), "with one, only its end")
	Same("1 81", Reopen(Map("today.log", Line(80))))
	Same(0, Logged("Allocation state unavailable"), "a new ledger has no history")
}

Case_Refused() {
	Same("0 1", Reopen(Map("state.json", '{"next_event_id":1,"today_log_date":"2026-01-02","rollover_pending":5}')))
	Same(1, Logged("error Keystats Initialization refused: pending journal rotation could not finish."))
	Same("0 000", Keystats.initialized . " " . HasTimers())
	Keystats.rollover_pending := 0
	Child.answers["categories-ready"] := 0, Child.answers["categories-init"] := 0
	Same("0 1", Reopen(Map()))
	Same(1, Logged("error Keystats Initialization rolled back: application category initialization failed."))
	Same("0 000 0", Keystats.initialized . " " . HasTimers() . " " . A_IsCritical)
}

Case_NoLedger() {
	Folder := Closed_()
	Keystats.device_id := "d"
	KL_ResolvePaths(Folder, "d")
	Same(false, KL_BootstrapDataSql(), "its folder is missing")
	Same(1, Logged("error Keystats Could not create data.sql: "))
	DirCreate(Keystats.by_device_dir)
	Same(true, KL_BootstrapDataSql())
	Size := FileGetSize(Keystats.data_sql_path)
	FileSetAttrib("+R", Keystats.data_sql_path)
	try Same(false, KL_BootstrapDataSql(), "it cannot be written")
	finally FileSetAttrib("-R", Keystats.data_sql_path)
	Same(1, Logged("error Keystats data.sql is not writable: "))
	Same(true, KL_BootstrapDataSql())
	Same(Size, FileGetSize(Keystats.data_sql_path), "an existing ledger is left as it is")
}

; A first start that was cut leaves a part of the heading: what is written after half a
; statement could never be read again.
Case_HalfLedger() {
	Folder := Closed_()
	Keystats.device_id := "d"
	KL_ResolvePaths(Folder, "d"), DirCreate(Keystats.by_device_dir)
	Path := Keystats.data_sql_path
	Write(Text) => (FileOpen(Path, "w", "UTF-8").Write(Text), Path)
	Same(true, KL_BootstrapDataSql())
	Whole := FileRead(Path, "UTF-8")
	for Part in ["", SubStr(Whole, 1, 5), SubStr(Whole, 1, -9), SubStr(Whole, 1, -1)] {
		Write(Part)
		Same(true, KL_BootstrapDataSql())
		Same(Whole, FileRead(Path, "UTF-8"), StrLen(Part) . " characters")
	}
	Write(Whole . "INSERT")
	Same(true, KL_BootstrapDataSql())
	Same(Whole, FileRead(Path, "UTF-8"), "half a statement after the heading goes")
	for Other in ["-- another heading", StrUpper(SubStr(Whole, 1, 9))] {
		Write(Other)
		Same(true, KL_BootstrapDataSql())
		Same(Other, FileRead(Path, "UTF-8"), "anything else is a history")
	}
}





; ==================================
; ==================================
; ======= 2/ Capture modules =======
; ==================================
; ==================================

global STARTS := "mouse-start, sensors-start, topology-start, av-start, network-start, clipboard-start, roi-start"
global STOPS := "mouse-stop, sensors-stop, topology-stop, av-stop, network-stop, clipboard-stop, roi-stop"

; The calls of the capture doubles alone.
Modules(Suffix) {
	Text := ""
	for Line in Child.calls
		if RegExMatch(Line, "^\w+-" . Suffix . "$")
			Text .= (Text == "" ? "" : ", ") . Line
	return Text
}

Case_Modules() {
	Keystats.initialized := false
	Same("keystats capture cannot start before KL_Init", Failure(KL_CaptureStart))
	Same(true, KL_Init(Closed_(), true))
	Calls()
	Steps := ""
	Child.answers["sensors-start"] := 0, Child.answers["roi-start"] := 0, Child.answers["av-start"] := ""
	Refused := KL_CaptureStart((Label) => Steps .= Label . "|")
	Same("2 sensors regions of interest", Refused.Length . " " . Refused[1] . " " . Refused[2])
	Same("keyboard capture|session watchers|mouse|sensors|window topology|audio and video|network|clipboard|regions of interest|", Steps)
	Same("", Modules("start") == STARTS ? "" : Modules("start"))
	Same(1, KLHook.registered)
	Calls()
	; Wine answers no to the end of the session notices, whoever asks
	KLWatch.wts_registered := false
	Same(true, KL_LiveStop())
	Same("categories-stop", Modules("stop") == "prefetch-stop, " . STOPS . ", categories-stop" ? "categories-stop" : Modules("stop"))
	Same("leftovers", Calls("leftovers"), "turned off, a dead driver's typed words go at once")
	Same(1, Logged("info Metrics are off: "), "and the log says what stays")
	Same("0 0 8 0 000", Keystats.initialized . " " . Keystats._shutting_down . " " . Keystats.lifecycle_generation . " "
		. KLHook.registered . " " . HasTimers())
	; The same process opens it again
	Same(true, KL_Init(Keystats.metrics_dir, true))
	Same(9, Keystats.lifecycle_generation)
	Child.answers := Map()
	Same(0, KL_CaptureStart().Length)
	KLWatch.wts_registered := false
	Same(true, KL_LiveStop())
	Same(0, Logged("The next driver ingests"), "no other driver waits: this one stored its last rows")
}





; ===========================
; ===========================
; ======= 3/ Stopping =======
; ===========================
; ===========================

; An open journal with one row typed and one event waiting.
Opened() {
	Same(true, KL_Init(Closed_(), true))
	Keystats.buffer_events := [["a", 100, Map()]], Keystats.buffer_text := "a", Keystats.session_app := "editor.exe"
	KL_AppendLog(Map("type", "system_event", "action", "lock"))
	Child.calls := [], Child.logs := []
}

Case_Stop() {
	Keystats.initialized := false
	Same(true, KL_Stop(), "nothing is open")
	Opened()
	Same(true, KL_Stop())
	Ledger := FileRead(Keystats.data_sql_path, "UTF-8")
	Same("1 1", (InStr(Ledger, "'lock'") > 0) . " " . (InStr(Ledger, "events_typing") > 0), "the last row reaches the ledger")
	Same(0, Keystats._pending_entries.Length)
	State := KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))
	Same(Keystats.next_event_id . " " . FileGetSize(Keystats.today_log_path), State["next_event_id"] . " " . State["today_log_offset"])
	Same("0 1 7", Keystats.initialized . " " . Keystats._shutting_down . " " . Keystats.lifecycle_generation)
	Stages := ""
	for Line in Child.calls
		if InStr(Line, "latency ") == 1
			Stages .= SubStr(Line, 9) . "|"
	Same("Shutdown.prepare 5|Shutdown.hook 5|Shutdown.watchers 5|Shutdown.sensors_and_timers 5|Shutdown.flush_and_journal 5|"
		. "Shutdown.categories 5|Shutdown.ingest_and_state 5|Shutdown.handle 5|", Stages)
	Times := 0
	for Line in Child.logs
		Times += RegExMatch(Line, "^info Shutdown stage '\w+': wall=\d+\.\d{3} ms, process_cpu=(\d+\.\d{3}|unknown) ms\.$") ? 1 : 0
	Same(8, Times)
	FileDelete(Keystats.today_log_path)
}

; A module that did not stop keeps the journal open: the next try finishes it.
Case_StopRefused() {
	for Name in ["prefetch", "sensors", "topology", "av", "network", "roi"] {
		Opened()
		Child.answers[Name . "-stop"] := A_Index < 4 ? 0 : (*) => Broken_()
		Same(false, KL_LiveStop(), Name)
		Same("1 1", Keystats.initialized . " " . Keystats._shutting_down)
		Same("error Keystats Shutdown incomplete (" . Outcomes(Name) . ").", Child.logs[-1])
		Child.answers := Map()
		Same(true, KL_LiveStop(), Name . " again")
	}
}
; How a shutdown says that every part ended but this one.
Outcomes(Refused) {
	Text := ""
	for Name in ["core_timers", "sensors", "topology", "av", "network", "roi", "prefetch", "watchers", "ingest", "state", "close", "hook"]
		Text .= (Text == "" ? "" : ", ") . Name . "=" . (Name != Refused)
	return Text
}
Broken_() {
	throw Error("no answer")
}

Case_StopDebts() {
	Opened()
	Child.answers["categories-stop"] := 0
	Same(false, KL_Stop())
	Same(1, Logged("error Keystats Shutdown retained pending app-category persistence debt."))
	Child.answers := Map()
	Same(1, Keystats.initialized)
	; Another flush holds the last row
	Keystats.buffer_events := [["b", 100, Map()]], Keystats.buffer_text := "b"
	Keystats._flush_in_progress := true
	Same(false, KL_Stop())
	Same(1, Logged("error Keystats Shutdown retained durable debt (flush=0, journal=1)."))
	Keystats._flush_in_progress := false
	; The ledger cannot be written
	Path := Keystats.data_sql_path
	Keystats.data_sql_path := Child.root . "\absent\data.sql"
	Same(false, KL_Stop())
	Same(1, Logged("error Keystats Shutdown ingest failed (sql_failed)."))
	Keystats.data_sql_path := Path
	Same(true, KL_Stop())
	StrReplace(FileRead(Path, "UTF-8"), "INTO events_typing", , , &Typed)
	Same(2, Typed, "both rows, each once")
}

; The next driver reads the journal itself when the state is already on the disk.
Case_StopHandedOver() {
	Opened()
	KL_IngestOnce(true)
	Keystats.buffer_events := [["b", 100, Map()]], Keystats.buffer_text := "b"
	Offset := Keystats.today_log_offset
	_KL_NextDriverState()["waits"] := true
	try Same(true, KL_Stop())
	finally _KL_NextDriverState()["waits"] := false
	Same(1, Logged("info The next driver ingests today.log from byte " . Offset . ": its last events are on the disk."))
	Same(Offset, KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))["today_log_offset"])
	Same(true, FileGetSize(Keystats.today_log_path) > Offset)
}

Case_StopWhilePaused() {
	Opened()
	Suspend(true)
	try Same(true, KL_Stop())
	finally Suspend(false)
	Same(1, InStr(FileRead(Keystats.data_sql_path, "UTF-8"), "events_typing") > 0, "what was typed before the pause is kept")
}





; ===========================
; ===========================
; ======= 4/ Midnight =======
; ===========================
; ===========================

Case_Midnight() {
	global _ConfigDir := Child.root . "\config"
	Opened()
	KL_MidnightCheck()
	Same(0, Logged("Midnight"))
	Same(KL_Today(), Keystats.today_log_date)
	Yesterday := FormatTime(DateAdd(A_Now, -1, "Days"), "yyyy-MM-dd")
	Keystats.today_log_date := Yesterday
	KLHook.prev_app := "editor.exe", KLHook.prev_title := "", KLHook.app_entered_at := A_TickCount - 9000
	Child.clock := KL_Today() . " 00:00:02.500"
	Suspend(true)
	try KL_MidnightCheck()
	finally Suspend(false)
	Same(Yesterday, Keystats.today_log_date, "a paused driver changes no day")
	KL_MidnightCheck()
	Same(KL_Today(), Keystats.today_log_date)
	Ledger := FileRead(Keystats.data_sql_path, "UTF-8")
	; The instant is written in UTC, and the day beside it is the local one.
	Same("1 1", (InStr(Ledger, "59.999', '" . Yesterday . "', 'editor.exe', NULL, ") > 0) . " " . (InStr(Ledger, "-- === day rollover " . Yesterday . " -> " . KL_Today()) > 0),
		"the open window's share of the closed day goes with that day")
	Keystats.today_log_date := ""
	KL_MidnightCheck()
	Same("", Keystats.today_log_date)
	KL_Stop()
}

Child_Main([Case_NewComputer, Case_TypedState, Case_Deferred, Case_Identities, Case_Refused, Case_NoLedger, Case_HalfLedger, Case_Modules, Case_Stop, Case_StopRefused,
	Case_StopDebts, Case_StopHandedOver, Case_StopWhilePaused, Case_Midnight])
ExitApp(0)
