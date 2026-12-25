; tests/unit/ai/ui_mutation/actions/test_g6kill_isolated.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions in a fresh process
; DESCRIPTION:
; Runs the production functions in their own AutoHotkey process, where a static
; variable is still fresh and the save and reload ports can be recorded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Child Runner =======
; ===============================
; ===============================

; Runs Program with the named production functions appended; returns its output.
_G6K_RunChild(Names, Program) {
	static Retained := [], Sequence := 0
	Directory := A_Temp . "\ergopti_g6k_" . DllCall("GetCurrentProcessId", "uint") . "_" . ++Sequence
	DirCreate(Directory)
	State := {done: false, exit: "", output: "", errors: ""}
	Done(ExitCode, Output, Errors) {
		State.done := true, State.exit := ExitCode, State.output := Output, State.errors := Errors
	}
	Task := 0, Quiesced := true
	try {
		Source := '#Requires AutoHotkey v2.0`n#Warn All, Off`n#NoTrayIcon`n#SingleInstance Off`n'
			. 'OnError((Err, *) => (FileAppend("RAISED " . Err.Message, "*"), ExitApp(9)))`n'
			. Program . "`n"
		for Name in Names
			Source .= _DriverFuncBody(Name) . "`n"
		Script := Directory . "\child.ahk"
		AssertTrue(FSWriteCreateDurable(Script, Source))
		Task := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut", Script], Done, , , 65536)
		Quiesced := false
		AssertTrue(Task.start())
		Started := A_TickCount
		while !State.done && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertTrue(State.done, "the child must exit by itself")
		AssertEqual(0, State.exit, State.output . State.errors)
		return State.output
	} finally {
		if IsObject(Task) {
			try Quiesced := Task.requestTerminate() == true
			catch
				Quiesced := false
		}
		if Quiesced
			DirDelete(Directory, true)
		else {
			Retained.Push({task: Task, directory: Directory, state: State})
			throw Error("The child process retains retirement debt.")
		}
	}
}





; ============================
; ============================
; ======= 2/ Scenarios =======
; ============================
; ============================

; The first tick of a driver on an attended machine says nothing about idleness.
_G6K_FirstProbeIsSilent() {
	Program := '
(
global _DriverInputInitPending := false
global LLM_HEALTH_PROBE_IDLE_MAX_MS := 0x7FFFFFFF, LLM_HEALTH_PROBE_THROTTLE_MS := 3000
global _LLM_Menu := Map("backend", "ollama", "enabled", true)
global Lines := "", Sent := 0
LoggerDebug(Tag, Message, *) {
 global Lines
 Lines .= Message . "|"
}
TickElapsed64(Started, Now) => Now - Started
_LLM_Menu_BeginOllamaAux(*) => Map()
_LLM_Menu_OnHealthProbeDone(*) => 0
LLM_AuxFinish(*) => 0
LLM_OllamaIsRunning_Async(*) => 0
Dispatch(*) {
 global Sent
 Sent += 1
}
_LLM_Menu_FireHealthProbe(false, 100000, Dispatch)
FileAppend("sent=" . Sent . " lines=" . Lines . " done", "*")
ExitApp(0)
)'
	AssertEqual("sent=1 lines= done", _G6K_RunChild(["_LLM_Menu_FireHealthProbe"], Program))
}
Test("ai-actions g6kill: the first probe of a process announces no wake-up", _G6K_FirstProbeIsSilent)

; A save refused before it registers a generation leaves the caller's at zero,
; and the recovery reload carries the refusal callback alone.
_G6K_RefusedSaveReload() {
	Program := '
(
global _SaveFullConfigReady := true
global CONFIG_SAVE_OK := 1, CONFIG_SAVE_DEFERRED := 2
global CONFIG_SAVE_RESOLVE_RELOAD := 3, CONFIG_SAVE_RESOLVE_DEFERRED := 4
global Seen := ""
_LLM_Menu_SyncToFeatures() => 0
SaveFullConfig(WriterFn := 0, TimerFn := 0, RegisterRequest := true, ExistingOwner := 0,
  CollectFn := 0, &RequestedGeneration := 0, PreLeaseFn := 0) => 0
_ConfigFullSaveResolveFailure(Generation) {
 global Seen
 Seen .= "generation=" . Generation
 return 3
}
ReloadPreservingSuspend(SuccessFn := 0, ExistingBundle := 0, RefusedFn := 0, *) {
 global Seen
 Seen .= " success=" . (HasMethod(SuccessFn, "Call") ? "callable" : SuccessFn)
 Seen .= " refused=" . (HasMethod(RefusedFn, "Call") ? "callable" : RefusedFn)
 return true
}
_LLM_Menu_ResumeAfterRefusedReload(*) => 0
LoggerError(*) => 0
LoggerWarn(*) => 0
LoggerInfo(*) => 0
ConfigReportPersistenceFailure(*) => 0
Result := LLM_Menu_SaveConfig()
FileAppend(Seen . " result=" . Result, "*")
ExitApp(0)
)'
	AssertEqual("generation=0 success=0 refused=callable result=0",
		_G6K_RunChild(["LLM_Menu_SaveConfig"], Program))
}
Test("ai-actions g6kill: a refused save reloads with a refusal callback only", _G6K_RefusedSaveReload)
