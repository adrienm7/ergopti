; tests/fixtures/core/lifecycle/entry_probe_gate.ahk

; ==============================================================================
; MODULE: The Single Owner Gate Of The Entry
; DESCRIPTION:
; Runs the entry's gate in a booted driver over private mutex names, one of them
; held by another process, with the takeover and its windows replaced, so no
; running driver is ever asked to leave.
; ==============================================================================

#Requires AutoHotkey v2.0

global ENTRY_PROBE_GATE := Map("said", "", "answer", Map("wait", 0, "reason", ""), "retry", false)

EntryProbe_Say(Text) {
	ENTRY_PROBE_GATE["said"] .= Text . ";"
}

EntryProbe_GateDoubles() {
	Answer := (Name, Ports, Budget) => (EntryProbe_Say(Name . " " . (Budget == 4321 ? "takeover-budget" : Budget)
		. " suspended=" . A_IsSuspended), ENTRY_PROBE_GATE["answer"].Clone())
	EntryReplace(SecondLaunch_TakeOver, Answer.Bind("takeover"))
	EntryReplace(SecondLaunch_AwaitExit, Answer.Bind("await"))
	EntryReplace(SecondLaunch_ShowRefusal, (Reason, After := false) => (EntryProbe_Say("window "
		. (Reason == SecondLaunchText.REASON_LOCK_FAILED ? "lock-failed" : Reason) . " after=" . After
		. " suspended=" . A_IsSuspended), ENTRY_PROBE_GATE["retry"]))
	EntryReplace(SecondLaunch_Relaunch, (*) => EntryProbe_Say("relaunch"))
	EntryReplace(LoggerAppendBootstrapLine, (Severity, Source, Message) => EntryProbe_Say("line "
		. Severity . " " . Source . " " . Message))
}

; A process that owns the named mutexes until it is ended.
EntryProbe_Hold(Names) {
	Ready := EntryProbe_Data() . "\held_" . A_TickCount . ".txt"
	Script := Ready . ".ahk", Body := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n"
	for Name in Names
		Body .= 'DllCall("CreateMutexW", "Ptr", 0, "Int", 1, "Str", "' . Name . '", "Ptr")' . "`n"
	Body .= 'FileAppend("1", "' . Ready . '")' . "`nSleep(60000)`n"
	FileAppend(Body, Script, "UTF-8")
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"', , , &Pid)
	Loop 500 {
		if FileExist(Ready)
			return Pid
		Sleep(20) ; host-bound: polls for the file the holder process writes once it owns the mutexes
	}
	throw Error("the mutex holder did not start")
}

EntryProbe_Case(Name, Held, Options*) {
	global DRIVER_MUTEX_NAMES, LEGACY_DRIVER_MUTEX_NAME, _DriverOnlyWaits, _DriverAfterReload
	global _DriverMutexHandle, _DriverMutexDecision, _ReloadIsPrepared, _UpdaterInheritedBootReadyName
	Unique := "Local\EntryProbe_" . ProcessExist() . "_" . Name
	DRIVER_MUTEX_NAMES := [Unique . "_current", Unique . "_former"]
	LEGACY_DRIVER_MUTEX_NAME := DRIVER_MUTEX_NAMES[2]
	_DriverOnlyWaits := false, _DriverAfterReload := false, _ReloadIsPrepared := false
	_UpdaterInheritedBootReadyName := "", _DriverMutexHandle := 0, _DriverMutexDecision := "exempt"
	ENTRY_PROBE_GATE["said"] := "", ENTRY_PROBE_GATE["retry"] := false
	ENTRY_PROBE_GATE["answer"] := Map("wait", 0, "reason", "")
	Suspend(false)
	for Option in Options
		Option.Call()
	Pid := 0, Keep := []
	for Index in Held
		Keep.Push(DRIVER_MUTEX_NAMES[Index])
	if Keep.Length
		Pid := EntryProbe_Hold(Keep)
	Started := A_TickCount
	Outcome := EntryProbe_Outcome(() => (_DriverTakeSingleOwnership(), "kept"))
	Waited := A_TickCount - Started
	Left := A_IsSuspended
	if Pid
		ProcessClose(Pid)
	EntryFact("gate_" . Name, Outcome . "|" . _DriverMutexDecision . "|handle=" . (_DriverMutexHandle ? 1 : 0)
		. "|suspended=" . Left . "|" . ENTRY_PROBE_GATE["said"])
	EntryFact("gate_" . Name . "_waited", Waited >= 250 ? 1 : 0)
}

EntryProbe_Set(Name, Value) {
	global
	%Name% := Value
}
EntryProbe_Answer(Wait, Reason) => () => (ENTRY_PROBE_GATE["answer"] := Map("wait", Wait, "reason", Reason))
EntryProbe_With(Name, Value) => EntryProbe_Set.Bind(Name, Value)

EntryProbe_GateChecks() {
	global DRIVER_MUTEX_WAIT_MS, DRIVER_TAKEOVER_WAIT_MS
	EntryProbe_GateDoubles()
	Suspend(false)
	EntryProbe.Trap := true
	Was := [DRIVER_MUTEX_WAIT_MS, DRIVER_TAKEOVER_WAIT_MS]
	DRIVER_MUTEX_WAIT_MS := 300, DRIVER_TAKEOVER_WAIT_MS := 4321
	EntryProbe_OrdinaryCases()
	EntryProbe_RecoveryCases()
	DRIVER_MUTEX_WAIT_MS := Was[1], DRIVER_TAKEOVER_WAIT_MS := Was[2]
	EntryProbe.Trap := false
}

EntryProbe_OrdinaryCases() {
	Refused := EntryProbe_Answer(258, "asked no")
	Retry := (*) => (ENTRY_PROBE_GATE["retry"] := true)
	EntryProbe_Case("free", [])
	EntryProbe_Case("taken_over", [1])
	EntryProbe_Case("taken_over_former", [2])
	EntryProbe_Case("refused", [1], Refused)
	EntryProbe_Case("refused_former", [2], Refused)
	EntryProbe_Case("refused_retry", [1], Refused, Retry)
	EntryProbe_Case("updating", [1], Refused, EntryProbe_With("_UpdaterInheritedBootReadyName", "ready"))
	Invalid := () => (EntryProbe_Set("DRIVER_MUTEX_NAMES", ["Local\no\such"]), 0)
	EntryProbe_Case("lock_failed", [], Invalid)
	EntryProbe_Case("wait_unknown", [1], EntryProbe_Answer(5, ""))
	; The answer leaves the error the system would.
	EntryProbe_Case("wait_failed", [1], EntryProbe_Answer(0xFFFFFFFF, ""), () => EntryReplace(DriverMutex_WaitFailed,
		(Wait) => (Failed := Wait == 0xFFFFFFFF, Failed && DllCall("SetLastError", "UInt", 1234), Failed)))
	DriverMutex_WaitFailed.DeleteProp("Call")
}

EntryProbe_RecoveryCases() {
	Waits := EntryProbe_With("_DriverOnlyWaits", true)
	After := EntryProbe_With("_DriverAfterReload", true)
	Refused := EntryProbe_Answer(258, "still there")
	Keys := () => EntryReplace(ReloadTakeOver_HasOnlyKeys, (*) => true)
	EntryProbe_Case("recovery", [1], Waits)
	EntryProbe_Case("recovery_free", [], Waits)
	EntryProbe_Case("reload", [1], Waits, After)
	EntryProbe_Case("reload_refused", [1], Waits, After, Refused)
	EntryProbe_Case("reload_prepared", [1], Waits, After, EntryProbe_With("_ReloadIsPrepared", true))
	EntryProbe_Case("reload_paused", [1], Waits, After, () => Suspend(true))
	EntryProbe_Case("reload_keys", [1], Waits, After, Keys)
}
