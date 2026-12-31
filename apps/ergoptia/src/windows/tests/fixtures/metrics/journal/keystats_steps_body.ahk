; tests/fixtures/metrics/journal/keystats_steps_body.ahk

; ==============================================================================
; MODULE: Journal Step Cases
; DESCRIPTION:
; What the journal does when something changes in the middle of one step, and how
; it writes a file it replaces: the names of its stages, the folder it tidies and
; the time it takes.
;
; FEATURES & RATIONALE:
; 1. A change is put inside a step by a field that tells when it is read: no
;    timer, so the same step is met each time.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; Stands in for the system's timers: each one set is written down, and none runs.
class Timers {
	static set := []
}
SetTimer(Fn := 0, Period := 250, Priority := 0) => Timers.set.Push({Fn: Fn, Period: Period})

; How many of the timers set, and not turned off, call this one.
Armed(Fn) {
	Count := 0
	for Timer in Timers.set
		Count += Timer.Fn == Fn && Timer.Period != 0
	return Count
}

; Calls Look as often as the system can while Body runs, even inside a pause of the script.
While_(Look, Body) {
	Address := CallbackCreate((*) => Look(), , 4)
	Id := DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", 1, "Ptr", Address, "UPtr")
	try return Body.Call()
	finally DllCall("KillTimer", "Ptr", 0, "UPtr", Id), CallbackFree(Address)
}





; ========================
; ========================
; ======= 1/ Files =======
; ========================
; ========================

; First of the cases: the stages of a process are counted from its first write.
Case_StageNumbers() {
	Path := Child.root . "\kept.json"
	FileAppend("old", Path)
	Seen := ""
	Look() {
		loop files Child.root . "\*.tmp"
			if !InStr(Seen, A_LoopFileName . " ")
				Seen .= A_LoopFileName . " "
	}
	Holder := FileOpen(Path, "r-rwd")
	try {
		loop 2 {
			try While_(Look, () => KL_WriteAtomic(Path, "new"))
		}
	} finally Holder.Close()
	Stage := "kept.json." . A_ScriptHwnd . "-"
	Same(Stage . "1.tmp " . Stage . "2.tmp ", Seen)
}

; Nobody holds the file: it is replaced at once, without the pause of a second try.
Case_NoPause() {
	Path := Child.root . "\kept.json"
	KL_WriteAtomic(Path, "old")
	Looks := 0
	Critical("On")
	try While_(() => Looks += 1, () => KL_WriteAtomic(Path, "new"))
	finally Critical("Off")
	Same("new 0", FileRead(Path) . " " . Looks)
}

; Runs Body on the root of a drive where a file can be written: a drive put on the
; case's own folder, or, where the system cannot enter one, the first root that takes a file.
On_Root(Body) {
	Drive := "", Former := A_WorkingDir
	loop parse "QRSTUVWXY" {
		if DirExist(A_LoopField . ":\")
			continue
		Drive := A_LoopField . ":"
		break
	}
	DllCall("DefineDosDeviceW", "UInt", 0, "Str", Drive, "Str", Child.root)
	try {
		for Root in [Drive . "\", "C:\"] {
			if !DirExist(Root)
				continue
			SetWorkingDir(Root)
			return Body.Call(Root)
		}
	} finally {
		SetWorkingDir(Former)
		DllCall("DefineDosDeviceW", "UInt", 2, "Str", Drive, "Ptr", 0)
	}
	throw Error("no drive root to write on")
}

; A name without a folder is not looked for at the root of the drive.
Case_SweepNoFolder() {
	Name := "ergopti-case-" . A_ScriptHwnd . ".json"
	Look(Root) {
		Stage := Root . Name . ".1-1.tmp"
		FileAppend("x", Stage), FileSetTime(DateAdd(A_Now, -3, "Days"), Stage)
		try {
			_KL_ReapStaleTemps(Name, 0)
			Same(true, FileExist(Stage) != "", "a name alone")
			_KL_ReapStaleTemps(Root . Name, 0)
			Same("", FileExist(Stage), "named with its folder")
		} finally {
			try FileDelete(Stage)
		}
	}
	On_Root(Look)
}

; The temporary folder is the one the session names, as it is written there.
Case_TemporaryFolder() {
	Former := [EnvGet("TMP"), EnvGet("TEMP")]
	try {
		EnvSet("TMP", "C:\first"), EnvSet("TEMP", "C:\second")
		Same("C:\first\", KL_ResolveTmpdir())
		EnvSet("TMP"), EnvSet("TEMP", "C:\one\..\second\")
		Same("C:\one\..\second\", KL_ResolveTmpdir())
		EnvSet("TEMP")
		Same(RTrim(A_Temp, "\") . "\", KL_ResolveTmpdir(), "without a name, the system's")
	} finally EnvSet("TMP", Former[1]), EnvSet("TEMP", Former[2])
}





; =======================
; =======================
; ======= 2/ Rows =======
; =======================
; =======================

; The row an exit writes is changed while it receives its number: it is refused.
Case_ClosingRowNumbered() {
	KLWatch.is_session_active := true, KLWatch.session_started_at := 1000, KLWatch.session_generation := 3
	Keystats._shutting_down := true, KLWatch.session_close_draining := true
	Owner := Map("session_end", 20)
	Owner.DefineProp("CloseAuthority", {Value: KLSessionCloseAuthority(Owner)})
	KLWatch.session_close := Owner
	Receipt := KLSessionClosePublication(Owner.CloseAuthority, "session_end")
	Next := 100
	Get_(This) => (Receipt.Entry["duration_ms"] := 21, Next)
	Set_(This, Value) => Next := Value
	Keystats.DefineProp("next_event_id", {Get: Get_, Set: Set_})
	try Said := KL_AppendLog(Receipt.Entry, , , Receipt.CommitFn, Receipt)
	finally Keystats.DefineProp("next_event_id", {Value: Next})
	Same("0 0 1", Said . " " . Keystats._pending_entries.Length . " " . KLWatch.is_session_active)
}





; ==================================
; ==================================
; ======= 3/ Opening and end =======
; ==================================
; ==================================

StopTimers() => KL_TimerGroupStop(Keystats, ["_initial_ingest_timer", "_ingest_timer", "_midnight_timer"])

; Opens the journal in the case's own folder, its timers not armed.
Open_() {
	Keystats.initialized := false
	Timers.set.Length := 0
	return KL_Init(Child.root . "\metrics", true)
}

; What a failed clean-up says names what it was cleaning.
Case_CleanUpNames() {
	Same(true, Open_()), StopTimers()
	FileOpen(Keystats.state_json_path, "w", "UTF-8-RAW").Write("{}")
	Cut := Child.root . "\metrics\.device-a.importing"
	DirCreate(Cut), FileAppend("x", Cut . "\data.sql"), FileSetTime("20250101", Cut, "M", "D")
	Held := [FileOpen(Keystats.state_json_path, "r-rwd"), FileOpen(Cut . "\data.sql", "r-rwd")]
	Child.logs := []
	try Open_()
	finally {
		for File in Held
			File.Close()
		StopTimers()
	}
	Lines := Child.logs.Clone()
	Same(1, Logged("error Keystats The clean-up of the journal state failed ("))
	Child.logs := Lines
	Same(1, Logged("error Keystats The clean-up of the cut imports failed ("))
}

; No rotation waits: a journal that somebody holds does not keep it from opening.
Case_OpenWhileHeld() {
	Scope := _KL_JournalEnter()
	try Same(true, Open_())
	finally _KL_JournalLeave(Scope), StopTimers()
}

; A start that defers reads nothing before the driver is ready, by neither of its timers.
Case_Deferred() {
	Same(true, Open_())
	Every() => Armed(Keystats._ingest_timer) . Armed(Keystats._initial_ingest_timer) . Armed(Keystats._midnight_timer)
	Same("001", Every())
	Same(true, KL_IngestStart())
	Same("111", Every())
}

; A start with nothing to clean plans no cleaning: one asked for later waits for the ingest that records it.
Case_NoPurgePlanned() {
	Same(true, Open_())
	Same("? 1", Keystats.ledger_purge . " " . Armed(KL_LedgerPurge_Tick), "a first start cannot tell what was cleaned")
	StopTimers()
	Keystats.ledger_purge := ""
	Same(true, KL_SaveState())
	Same(true, Open_())
	Same(" 0", Keystats.ledger_purge . " " . Armed(KL_LedgerPurge_Tick))
}

; Turned off, the saved copies are cleaned from the folder without its last separator.
Case_LiveStopFolder() {
	Same(true, Open_())
	KLBackup.state := Map("folder", "copies", "copied_at", 0, "purge_due", "device")
	Same(true, KL_LiveStop())
	Same(Child.root . "\metrics", KLBackup.metrics_dir)
}

; A stop has nothing to do on a journal that is not open, whoever holds it.
Case_StopNotOpen() {
	Scope := _KL_JournalEnter()
	Keystats.initialized := false
	try Same(true, KL_Stop())
	finally _KL_JournalLeave(Scope)
	Same("", Calls("prefetch") . Calls("latency"))
}

; Another stop ends the journal while this one enters it: there is nothing left to do.
Case_StoppedWhileEntering() {
	Keystats.DefineProp("rollover_pending", {Get: (*) => (Keystats.initialized := false, 0)})
	try Same(true, KL_Stop())
	finally Keystats.DefineProp("rollover_pending", {Value: 0})
	Same("", Calls())
}

; It ends just before this one closes the journal to new rows: this one does not claim the stop.
Case_StoppedBeforeClosing() {
	Open := true
	Ends() {
		Keystats.DefineProp("initialized", {Get: (*) => (Was := Open, Open := false, Was)})
		return 0
	}
	Keystats.DefineProp("rollover_pending", {Get: (*) => Ends()})
	try Same(false, KL_Stop())
	finally Keystats.DefineProp("rollover_pending", {Value: 0}), Keystats.DefineProp("initialized", {Value: false})
	Same("", Calls())
}

; A paused driver does none of the daily work, not even the reminder of the vault.
Case_MidnightPaused() {
	global KL_VAULT_State, _ConfigDir := Child.root . "\config"
	Former := KL_VAULT_State, KL_VAULT_State := "unlocked"
	KLVaultKeeper.noted := "another code", KLVaultKeeper.reminded := false
	KLVaultKeeper.ports := Map("remind", () => Called("reminder"))
	try {
		Suspend(true)
		try KL_MidnightCheck()
		finally Suspend(false)
		Same("", Calls())
		KL_MidnightCheck()
		Same("reminder", Calls())
	} finally KL_VAULT_State := Former
}

; The system's own timer: a child that a change makes endless must not hold the suite.
DllCall("SetTimer", "Ptr", 0, "Ptr", 0, "UInt", 30000, "Ptr", CallbackCreate((*) => ExitApp(3), , 4))
Child_Main([Case_StageNumbers, Case_NoPause, Case_SweepNoFolder, Case_TemporaryFolder, Case_ClosingRowNumbered, Case_CleanUpNames,
	Case_OpenWhileHeld, Case_Deferred, Case_NoPurgePlanned, Case_LiveStopFolder, Case_StopNotOpen, Case_StoppedWhileEntering,
	Case_StoppedBeforeClosing, Case_MidnightPaused])
ExitApp(0)
