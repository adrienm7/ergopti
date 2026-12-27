; tests/fixtures/metrics/journal/keystats_edges_body.ahk

; ==============================================================================
; MODULE: Journal Limit Cases
; DESCRIPTION:
; The limits of what counts and stores typing: the first state of a process, very
; fast rows, rows an exit closes, the stage of a replaced file, and every reason
; the statistics refuse to open or to close.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; The child's own time limit goes to the system's timer, every other is recorded.
global Armed := []
SetTimer(Callback := 0, Period := 250, Priority := 0) {
	if Period = -30000
		DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", 30000, "Ptr", CallbackCreate((*) => ExitApp(3), , 4))
	else {
		Called("timer", Period)
		Armed.Push({callback: Callback, period: Period})
	}
}

; What Body is refused with, "" when it is not.
Failure_(Body) {
	try Body.Call()
	catch Any as Err
		return Err.Message
	return ""
}
Broken_(Text := "it broke") {
	throw Error(Text)
}

; A journal opened in the case's own metrics folder, without its boot timers.
Folder_() => Child.root . "\metrics"
Open_Journal() {
	Keystats.initialized := false, Keystats.today_log_date := "", Keystats.next_event_id := 1
	Same(true, KL_Init(Folder_(), true))
	Child.calls := [], Child.logs := []
}
System_(Action) => KL_AppendLog(Map("type", "system_event", "action", Action))
Ledger_Text() => FileRead(Keystats.data_sql_path, "UTF-8")





; =======================
; =======================
; ======= 1/ Rows =======
; =======================
; =======================

global Untouched := ""
for Name in ["initialized", "lifecycle_generation", "device_id", "metrics_dir", "by_device_dir", "device_json_path", "data_sql_path",
	"today_log_path", "gitignore_path", "state_json_path", "next_event_id", "today_log_offset", "today_log_date", "rollover_pending",
	"data_sql_receipt", "rollover_in_progress", "buffer_text", "scalar_fragment", "scalar_history", "scalar_epoch", "last_time",
	"last_flush_time", "row_activity_tick", "row_opened_at", "_flush_in_progress", "session_app", "session_title", "session_layout",
	"session_url", "session_field_role", "session_clicks", "session_scrolls", "mouse_distance", "synth_active", "synth_type",
	"synth_private", "_shutting_down", "_ingest_deferred", "_ingest_drained_mark", "_journal_handoff_tick", "health_events_session",
	"health_privacy_hits", "_today_fh_date", "_device_id_lit"]
	Untouched .= Keystats.%Name% . ","

Case_Untouched() {
	Same("0,0,,,,,,,,,1,0,,0,0,0,,0,0,1,0,0,0,,0,Unknown,,,,,0,0,0,0,none,0,0,0,,0,0,0,,,", Untouched)
}

Speed_Row(Events) {
	Keystats.buffer_events := Events, Keystats.buffer_text := "x"
	Same(true, KL_FlushBuffer())
	return Keystats._pending_entries.Pop()["wpm"]
}

Case_Speed() {
	Same("60000.0", Speed_Row([["a", 1, Map()], ["b", 0, Map()], ["c", 0, ""], ["d", 0, 0], ["e", 0, Map("s", 0)]]), "one word in a millisecond")
	Same("2.4", Speed_Row([["a", 5000, Map()]]))
	Same("2.4", Speed_Row([["a", 5001, Map()]]))
	Same("2.4", Speed_Row([["a", 4999, Map()]]))
}

; While a row is written another flush waits, whether it is written again or not.
Case_OneFlush() {
	Seen := ""
	Guard() => (Seen .= Keystats._flush_in_progress, true)
	Keystats.buffer_events := [["a", 100, Map()]], Keystats.buffer_text := "a"
	Same(true, KL_FlushBuffer(Guard))
	Same("011 0", Seen . " " . Keystats._flush_in_progress)
	Keystats.buffer_events := [["b", 100, Map()]], Keystats.buffer_text := "b"
	Keystats._retry_snapshots.Push(_KL_DetachBufferSnapshot())
	Seen := ""
	Same(true, KL_FlushBuffer(Guard))
	Same("0110 0", Seen . " " . Keystats._flush_in_progress)
	Row(Id, Text) => {EventId: Id, Text: Text, LastFlushTime: 3}
	Keystats._retry_snapshots := [Row(5, "a"), Row(6, "b")]
	_KL_RestoreBufferSnapshot(Row(5, "c"), 0)
	Same("acb", Keystats._retry_snapshots[1].Text . Keystats._retry_snapshots[2].Text . Keystats._retry_snapshots[3].Text)
}

; The row an exit writes for an accepted session of 20: [row, receipt].
Closing_Draft() {
	KLWatch.is_session_active := true, KLWatch.session_started_at := 1000, KLWatch.session_generation := 3
	Keystats._shutting_down := true, KLWatch.session_close_draining := true
	Owner := Map("session_end", 20)
	Owner.DefineProp("CloseAuthority", {Value: KLSessionCloseAuthority(Owner)})
	KLWatch.session_close := Owner
	Receipt := KLSessionClosePublication(Owner.CloseAuthority, "session_end")
	return [Receipt.Entry, Receipt]
}

Case_ClosingRow() {
	Asked := 0
	Ask(Guard, CommitFn := 0) {
		Pair := Closing_Draft()
		Later := "stale"
		Said := KL_AppendLog(Pair[1], &Later, Guard.Bind(Pair[1]), CommitFn || Pair[2].CommitFn, Pair[2])
		return Said . Later . " " . Keystats._pending_entries.Length . " " . Keystats.next_event_id . " " . KLWatch.is_session_active
	}
	MetricsFilters.disabled_apps := Map("editor.exe", true)
	Same("00 0 100 1 0", Ask((*) => ++Asked, (*) => 0) . " " . Asked, "another commit: nobody is asked")
	Same("00 0 100 1", Ask((Row) => Row["duration_ms"] := 21), "the row changed before it was written")
	Same("10 1 101 0", Ask((*) => true), "the window in front says nothing of it")
}





; ========================
; ========================
; ======= 2/ Files =======
; ========================
; ========================

File_Names(Folder) {
	Text := ""
	loop files Folder . "\*"
		Text .= A_LoopFileName . " "
	return Text
}

Case_Sweep() {
	Stage := Child.root . "\kept.json.1-1.tmp", Own := Child.root . "\kept.json." . A_ScriptHwnd . "-1.tmp", Path := Child.root . "\kept.json"
	; A hundred thousand seconds old, asked for fifty more
	FileAppend("x", Stage), FileSetTime(DateAdd(A_Now, -100000, "Seconds"), Stage)
	_KL_ReapStaleTemps(Path, 100050000)
	Same("kept.json.1-1.tmp ", File_Names(Child.root))
	_KL_ReapStaleTemps(Path, 100000000)
	Same("", File_Names(Child.root))
	FileAppend("x", Stage), FileAppend("x", Own), FileSetTime(DateAdd(A_Now, -3, "Days"), Own)
	_KL_ReapStaleTemps(Path, 0)
	Same("kept.json." . A_ScriptHwnd . "-1.tmp ", File_Names(Child.root), "a driver that runs keeps its own")
}

Case_Stage() {
	Path := Child.root . "\kept.json"
	KL_WriteAtomic(Path, "old")
	Same("Atomic state stage bytes did not verify.", Failure_(() => KL_WriteAtomic(Path, "a" . Chr(0xD800))))
	Same("old kept.json ", FileRead(Path) . " " . File_Names(Child.root))
	; Somebody reads the file: its stage waits beside it under a name of its own
	Holder := FileOpen(Path, "r-rwd"), Seen := ""
	Look() => Seen .= File_Names(Child.root)
	Timer := CallbackCreate((*) => Look(), , 4), Id := DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", 1, "Ptr", Timer, "UPtr")
	try Message := Failure_(() => KL_WriteAtomic(Path, "new"))
	finally DllCall("KillTimer", "Ptr", 0, "UPtr", Id), Holder.Close()
	Same(1, RegExMatch(Seen, "^kept\.json kept\.json\." . A_ScriptHwnd . "-\d+\.tmp "), Seen)
	Failed := 0
	Holder := FileOpen(Path, "r-rwd")
	try KL_WriteAtomic(Path, "new")
	catch OSError as Err
		Failed := Err
	finally Holder.Close()
	Same("MoveFileExW failed for '" . Path . "'.", Failed.Extra)
}

Case_Ignore() {
	Keystats.gitignore_path := Child.root . "\.gitignore"
	KL_EnsureGitignore()
	Same("# Local hot-path log — never commit, never sync.`n# One writer per device; another machine appending here would`n"
		. "# corrupt the file. Ingested into data.sql by the keystats.`ntoday.log`n", FileRead(Keystats.gitignore_path, "UTF-8"))
}





; ==========================
; ==========================
; ======= 3/ Opening =======
; ==========================
; ==========================

Case_Timers() {
	global Armed, KL_VAULT_State, _ConfigDir := Child.root . "\config"
	Keystats.initialized := false, Armed := []
	KL_VAULT_State := ""
	Critical(23)
	Same("1 23", KL_Init(Folder_()) . " " . A_IsCritical), Critical("Off")
	Same("timer 5000, timer 60000, timer -" . TimingsGet("keystats", "initial_ingest_delay_ms") . ", timer -" . KL_MIG_BOOT_DELAY_MS
		. ", timer -" . KL_MIG_BOOT_DELAY_MS, Calls("timer"), "a new state says nothing of a purge: the history is looked at once")
	System_("lock")
	Armed[3].callback.Call()
	Same(1, InStr(Ledger_Text(), "'lock'") > 0, "the first pass writes the ledger")
	KLHook.last_tick := 0
	System_("unlock")
	Armed[1].callback.Call()
	Same(1, InStr(Ledger_Text(), "'unlock'") > 0, "and so does each one after it")
	Keystats.today_log_date := "2026-01-02"
	Armed[2].callback.Call()
	Same(KL_Today(), Keystats.today_log_date, "the other timer changes the day")
	Same(1, KLMigration.syncPending)
	Same("1 0", KL_LiveStop() . " " . KLMigration.syncPending, "a stop leaves no conversion waiting")
	Calls()
	Open_Journal()
	Same(true, KL_IngestStart())
	Same("timer -" . TimingsGet("keystats", "initial_ingest_delay_ms") . ", timer 5000", Calls("timer"))
}

Case_Vault() {
	Open_Journal()
	Same("absent", KL_VAULT_State, "the vault's file was looked for")
	Same(KL_VAULT_FilePath, KL_VAULT_FilePath == "" ? "none" : KL_VAULT_FilePath)
}

; Opens again a folder a former run left with these files.
Open_Again(Files) {
	Id := "01234567-89ab-cdef-0123-456789abcdef", Own := Folder_() . "\by_device\" . Id . "\"
	if DirExist(Folder_())
		DirDelete(Folder_(), true)
	DirCreate(Own)
	FileAppend(KL_JsonEncode(Map("device_id", Id, "host_signature", "this computer")), Own . "device.json", "UTF-8-RAW")
	for Name, Text in Files {
		if Text == "folder"
			DirCreate(Own . Name)
		else
			FileAppend(Text, Own . Name, "UTF-8-RAW")
	}
	Keystats.initialized := false, Keystats.today_log_date := "", Keystats.next_event_id := 1, Child.logs := []
	return KL_Init(Folder_(), true) . " " . Keystats.initialized . " " . Keystats.today_log_date
}

Case_FormerDay() {
	Same("1 1 2026-01-02", Open_Again(Map("state.json", '{"next_event_id":4,"today_log_offset":0,"today_log_date":"2026-01-02"}')), "its day is closed later")
	Same(true, KL_LiveStop())
	; A day change the former run had prepared is finished first
	Same("1 1 2026-01-03", Open_Again(Map("state.json", '{"next_event_id":4,"today_log_offset":0,"today_log_date":"2026-01-02",'
		. '"rollover_pending":{"version":1,"date":"2026-01-03","snapshot":{"present":0}}}')))
	Same("0 1", Keystats.rollover_pending . " " . KL_LiveStop(), "and the journal is free again")
}

Case_NoIdentity() {
	Same("0 0 ", Open_Again(Map("today.log", "folder")))
	Same(1, Logged("error Keystats Initialization refused: event identity recovery failed ("))
}

Case_NoLedger() {
	Open_Journal()
	Keystats.initialized := false
	FileSetAttrib("+R", Keystats.data_sql_path)
	try Same("0 0", KL_Init(Folder_(), true) . " " . Keystats.initialized)
	finally FileSetAttrib("-R", Keystats.data_sql_path)
	Same(1, Logged("error Keystats Initialization refused because the durable ledger is unavailable."))
}

Case_OpeningDebt() {
	Keystats.initialized := false, Keystats._midnight_timer := () => 0
	Same("0 0", KL_Init(Folder_(), true) . " " . Keystats.initialized)
	Same("error Keystats Initialization rolled back: keystats timer cleanup debt blocks initialization.", Child.logs[-1])
	Same(0, Keystats.HasOwnProp("_midnight_timer"), "the next try can start")
	; No timer can be had
	Child.answers["timer"] := (*) => Broken_("no timer")
	Same(false, KL_Init(Folder_()))
	Text := ""
	for Line in Child.logs
		Text .= InStr(Line, " core ") ? Line . "|" : ""
	for Name in ["_ingest_timer", "_midnight_timer", "_initial_ingest_timer"] {
		Same(1, InStr(Text, "error Keystats Cannot roll back core timer group (" . Name . ": no timer).") > 0, Name)
		Same(1, InStr(Text, "error Keystats Cannot stop core timer group (" . Name . ": no timer).") > 0, Name)
	}
	Same("error Keystats Initialization rolled back: no timer.", Child.logs[-1])
}

Case_Posture() {
	Refused := (Period) => Period = -KL_MIG_BOOT_DELAY_MS ? Broken_("no timer") : 1
	Child.answers["timer"] := Refused
	Keystats.initialized := false
	Same(false, KL_Init(Folder_(), true))
	Same("error Keystats Initialization rolled back: at-rest posture sync could not be scheduled.", Child.logs[-1])
	Child.answers := Map(), KLMigration.paused := false
	Suspend(true)
	try Same("1 1", KL_Init(Folder_(), true) . " " . KLMigration.paused, "a paused driver converts later")
	finally Suspend(false)
	KLMigration.paused := false
}





; ==========================
; ==========================
; ======= 4/ Closing =======
; ==========================
; ==========================

Case_StopBusy() {
	global _KL_SQL_ACTIVE_APPENDS
	Generation := Keystats.lifecycle_generation
	Keystats.initialized := false
	Same("1 " . Generation, KL_LiveStop() . " " . Keystats.lifecycle_generation, "closed already")
	Open_Journal()
	_KL_SQL_ACTIVE_APPENDS := 1
	try Same("0 0", KL_Stop() . " " . Keystats._shutting_down)
	finally _KL_SQL_ACTIVE_APPENDS := 0
	Same("error Keystats Shutdown retained pending SQL append compensation.", Child.logs[-1])
	Scope := _KL_JournalEnter()
	Same("0 1 0", KL_Stop() . " " . Keystats.initialized . " " . Keystats._shutting_down, "somebody else writes")
	Same("1 0", KL_Stop(Scope.Token) . " " . Keystats.initialized)
	_KL_JournalLeave(Scope)
}

; The parts a refused stop names, "name name".
Unfinished_Stop() {
	Same(1, RegExMatch(Child.logs[-1], "^error Keystats Shutdown incomplete \((.*)\)\.$", &Parts), Child.logs[-1])
	Text := ""
	for Part in StrSplit(Parts[1], ", ")
		Text .= SubStr(Part, -2) == "=0" ? (Text == "" ? "" : " ") . SubStr(Part, 1, -2) : ""
	return Text
}

; Opens, spoils one part and says what the stop could not finish.
Stop_(Prepare) {
	Open_Journal()
	Prepare()
	Same(false, KL_Stop())
	Said := Unfinished_Stop()
	Child.answers := Map()
	return Said
}

; One part fails at a time; the next try ends all.
Case_StopModules() {
	Break_(Name) => Child.answers[Name . "-stop"] := (*) => Broken_()
	for Name in ["sensors", "topology"] {
		Same(Name, Stop_(Break_.Bind(Name)))
		Same(true, KL_LiveStop())
	}
	Same("core_timers", Stop_((*) => Child.answers["timer"] := (*) => Broken_()))
	Same(3, Logged("error Keystats Cannot stop core timer group ("))
	Same(true, KL_LiveStop())
}

Case_StopWatchers() {
	; A session that starts later than now cannot be measured
	Same("watchers", Stop_((*) => (KLWatch.is_session_active := true, KLWatch.session_started_at := A_TickCount + 90000000, KLWatch.last_authorized_tick := A_TickCount)))
	Same(1, Logged("error Keystats Shutdown watcher teardown failed: "))
	KLWatch.is_session_active := false, KLWatch.session_close := false
	Same(true, KL_LiveStop())
}

Case_StopState() {
	Same("state", Stop_((*) => Keystats.state_json_path := Child.root . "\absent\state.json"))
}

Case_StopHook() {
	Same("hook", Stop_((*) => (KL_Hook_Start(), Child.answers["unregister"] := (*) => Broken_())))
	Same(true, KL_LiveStop())
	Same("hook", Stop_((*) => KLHook.capture_generation := "lost"))
	Same(1, Logged("error Keystats Shutdown hook teardown failed: "))
}

Case_StopBacklog() {
	Open_Journal()
	loop 5
		System_("a" . A_Index)
	_KL_JournalPendingEntries()
	Batch := KeystatsConst.INGEST_BATCH_LINES
	KeystatsConst.INGEST_BATCH_LINES := 2
	try Same(true, KL_LiveStop())
	finally KeystatsConst.INGEST_BATCH_LINES := Batch
	Same("1 1", (InStr(Ledger_Text(), "'a1'") > 0) . " " . (InStr(Ledger_Text(), "'a5'") > 0), "every line, however many")
	; The day changed while the driver ran
	Open_Journal()
	Keystats.today_log_date := "2026-01-02"
	Same(true, KL_LiveStop())
	Same(1, InStr(Ledger_Text(), "-- === day rollover 2026-01-02 -> " . KL_Today()) > 0)
}

Case_StopHandedOver() {
	Open_Journal()
	KL_SaveState()
	Before := FileRead(Keystats.state_json_path)
	System_("a1"), System_("a2")
	_KL_NextDriverState()["waits"] := true
	try Same(true, KL_LiveStop())
	finally _KL_NextDriverState()["waits"] := false
	Same(Before, FileRead(Keystats.state_json_path), "the next driver reads the state as it was")
	Same("1 1", (InStr(FileRead(Keystats.today_log_path, "UTF-8"), "a2") > 0) . " " . (InStr(Ledger_Text(), "'a1'") = 0))
}

Case_StopStages() {
	Timing := {Wall: BootClockWallMs() + 5000000000, Cpu: BootClockCpuMs() + 5000000000}
	Tell(Cpu) {
		Timing.Wall := BootClockWallMs() + 5000000000, Timing.Cpu := Cpu
		_KL_StopTimingMark("some", Timing)
		return RegExReplace(Child.logs[-1], "\.\d{3} ms", ".000 ms")
	}
	Same(1, RegExMatch(Said := Tell(BootClockCpuMs() + 5000000000), "^info Shutdown stage 'some': wall=-(4999999|5000000)\d{3}\.000 ms, process_cpu=-(4999999|5000000)\d{3}\.000 ms\.$"), Said)
	Same("latency Shutdown.some 5", Calls())
	Same(1, Abs(Timing.Wall - BootClockWallMs()) < 100000 && Timing.Cpu <= BootClockCpuMs() && Timing.Cpu >= 0, "the next stage starts here")
	Same(1, InStr(Tell(-1), ", process_cpu=unknown ms.") > 0)
	Same(0, InStr(Tell(0), "unknown"))
}

; At each look the vault is tried again and the daily copy is made.
Case_Midnight() {
	global _ConfigDir := Child.root . "\config", KL_VAULT_State, KL_VAULT_LockedReason
	Open_Journal()
	Saved := [KL_VAULT_State, KL_VAULT_LockedReason]
	KL_VAULT_State := "locked", KL_VAULT_LockedReason := "needs-recovery"
	KLBackup.state := Map("folder", Child.root . "\copy", "copied_at", 0), KLBackup.tried_at := 0
	try KL_MidnightCheck()
	finally KL_VAULT_State := Saved[1], KL_VAULT_LockedReason := Saved[2], KLBackup.state := Map("folder", "", "copied_at", 0)
	Same("needs-recovery 1", KLVaultKeeper.refused . " " . (KLBackup.tried_at > 0))
	Same(true, KL_LiveStop())
}

Child_Main([Case_Untouched, Case_Speed, Case_OneFlush, Case_ClosingRow, Case_Sweep, Case_Stage, Case_Ignore, Case_Vault, Case_Timers, Case_FormerDay,
	Case_NoIdentity, Case_NoLedger, Case_OpeningDebt, Case_Posture, Case_StopBusy, Case_StopState, Case_StopHook, Case_StopModules, Case_StopWatchers, Case_StopBacklog, Case_StopHandedOver,
	Case_StopStages, Case_Midnight])
ExitApp(0)
