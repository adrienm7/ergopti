; tests/unit/core/process/shell_runner/test_terminal_claim.ahk

; ==============================================================================
; MODULE: Terminal Claim Tests
; DESCRIPTION:
; The record that takes over a task which ends: it alone holds the handles and the
; reader, and what the task did not say takes the quiet value. A wrong one closes
; a handle twice, calls a reader twice or hides a failure.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRTC_Test(Name, Fn) => Test("terminal claim: " . Name, () => ScriptedProcesses_With(Fn))

; The least a task says of itself.
_SRTC_State(Changes*) => Map("TaskId", 7, "Executable", "C:\tools\worker.exe", "RootReaped", false, "TmpFile", "",
	"ProcessHandle", 0, "ThreadHandle", 0, "JobHandle", 0, "ExitCode", 0, Changes*)





; ================================
; ================================
; ======= 1/ What it holds =======
; ================================
; ================================

_SRTC_Defaults(World) {
	Claim := _SR_TreeNewTerminalClaim(_SRTC_State(), 0, false)
	AssertEqual("0|0||0||0", Claim["PrivateDiagnostics"] . "|" . Claim["AllowWhileSuspended"] . "|" . Claim["PhaseProgram"] . "|" . Claim["PhaseStartedTick"]
		. "|" . Claim["CaptureDir"] . "|" . Claim["MaxOutputBytes"], "what a task does not say is off, empty or without limit")
	AssertEqual(false, Claim["Assigned"], "a task without a job is in none")
	AssertEqual(true, _SR_TreeNewTerminalClaim(_SRTC_State("JobHandle", ScriptedProcesses.JOB), 0, false)["Assigned"])
}
_SRTC_Test("what a task does not say takes the quiet value", _SRTC_Defaults)

_SRTC_Reader(World) {
	Reader := (*) => 0
	State := _SRTC_State("TerminalClaimed", false, "PendingTerminationCallback", Reader, "Detached", false, "OnDone", 0)
	Claim := _SR_TreeClaimTask(State, false)
	AssertTrue(Claim["CallbackToken"]["Callback"] == Reader, "the reader that waited for the end is the claim's")
	AssertEqual("0 0", State["PendingTerminationCallback"] . " " . State["OnDone"], "the task keeps none")
	AssertEqual(0, _SR_TreeClaimTask(State, true), "a task ends once")
}
_SRTC_Test("the reader has one owner", _SRTC_Reader)

_SRTC_Unlimited(World) {
	Path := A_Temp . "\terminal_claim_" . A_TickCount . ".tmp"
	FileAppend("two lines`r`nof text", Path)
	Results := []
	State := _SRTC_State("TmpFile", Path)
	Claim := _SR_TreeNewTerminalClaim(State, (Code, Output, *) => Results.Push(Code . "/" . Output), false)
	Claim["TreeQuiesced"] := true
	Claim.Delete("MaxOutputBytes")
	AssertEqual(true, _SR_TreeFinishClaim(Claim))
	AssertEqual("0/two lines`r`nof text", Results[1], "an output without a stated limit is read whole")
	AssertEqual("", FileExist(Path))
}
_SRTC_Test("an output without a limit is read whole", _SRTC_Unlimited)





; =================================
; =================================
; ======= 2/ What it closes =======
; =================================
; =================================

_SRTC_Nothing(World) {
	Errors := []
	AssertEqual(true, _SR_TreeCloseNativeHandle("process", 0, Errors), "nothing to close is closed")
	AssertEqual("", World.Asked)
	AssertEqual(0, Errors.Length)
}
_SRTC_Test("a handle that was never given is not closed", _SRTC_Nothing)

_SRTC_NoProcess(World) {
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", ["x"])
	AssertEqual(true, Handle.start())
	for Id, State in _SR_TreeOwnedTasks
		Task := State
	World.Calls := []
	Task["ProcessHandle"] := 0
	AssertEqual("", UpdaterLog_Of(() => _SR_TreePoll()), "there is no process to ask about")
	AssertEqual("", World.Asked)
	Task["ProcessHandle"] := ScriptedProcesses.PROCESS
	AssertEqual(true, Handle.terminate())
	AssertEqual(0, World.Held())
}
_SRTC_Test("a task without its process is not looked at", _SRTC_NoProcess)
