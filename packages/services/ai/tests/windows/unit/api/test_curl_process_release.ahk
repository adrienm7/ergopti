; tests/unit/ai/api/test_curl_process_release.ahk

; ==============================================================================
; MODULE: Curl Process Release Tests
; DESCRIPTION:
; A retained curl handle is closed once, after the process it names has ended.
; These tests cover the termination and close that are not confirmed, the debt
; they leave, and who may say that a process has ended and with which exit code.
; The kernel is the recording stand-in of the curl process custody tests.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Release ============================
; ===============================================
; ===============================================

_LCPR_ReleaseAttempt(World) {
	for Absent in [0, ""]
		AssertEqual(true, _LLM_CurlTryReleaseProcess(Absent), "nothing owned is nothing to release")
	Owner := _LCPC_Owner()
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, false, _LCPC_Port(World)))
	AssertEqual("close", _LRL_Joined(World["steps"]), "an ended process is only closed")
	AssertEqual(0, Owner["handle"])
	AssertEqual(true, Owner["released"])
	AssertEqual(false, Owner["releasing"])
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, true, _LCPC_Port(World)))
	AssertEqual(1, World["steps"].Length, "a released handle is never closed again")

	World["steps"] := []
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Map("handle", 9101), true, _LCPC_Port(World)),
		"absent marks mean idle")
	AssertEqual("terminate,wait,close", _LRL_Joined(World["steps"]))

	World["steps"] := []
	Busy := _LCPC_Owner(), Busy["releasing"] := true
	AssertEqual(false, _LLM_CurlTryReleaseProcess(Busy, true, _LCPC_Port(World)), "one release at a time")
	AssertEqual(false, _LLM_CurlTryReleaseProcess(_LCPC_Owner(0), true, _LCPC_Port(World)))
	AssertEqual(false, _LLM_CurlTryReleaseProcess(Map(), true, _LCPC_Port(World)), "no handle proves nothing")
	AssertEqual(0, World["steps"].Length)
	AssertEqual(0, A_IsCritical)
}
Test("curl process: a handle is closed once, by one release at a time", _LRL_With.Bind(_LCPR_ReleaseAttempt))

_LCPR_ReleaseRefusals(World) {
	Failure := Error("controlled native failure")
	for Row in [
		["wait", 258, "terminate,wait"], ["wait", 1, "terminate,wait"], ["wait", "0", "terminate,wait"],
		["wait", Failure, "terminate,wait"], ["close", 0, "terminate,wait,close"],
		["close", 2, "terminate,wait,close"], ["close", Failure, "terminate,wait,close"]
	] {
		World["steps"] := []
		Port := _LCPC_Port(World), Port[Row[1] . "_process"] := _LRL_Does(World, Row[1], Row[2])
		Owner := _LCPC_Owner()
		AssertEqual(false, _LLM_CurlTryReleaseProcess(Owner, true, Port), Row[1] . " did not confirm")
		AssertEqual(Row[3], _LRL_Joined(World["steps"]))
		AssertEqual(9101, Owner["handle"], "the handle stays for the retry")
		AssertEqual(false, Owner["released"])
		AssertEqual(false, Owner["releasing"], "the next retry may enter")
	}
	World["steps"] := []
	Port := _LCPC_Port(World), Port["terminate_process"] := _LRL_Does(World, "terminate", Failure)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(_LCPC_Owner(), true, Port),
		"a termination refused because the process had ended is not a failure")

	Owner := _LCPC_Owner(), Seen := []
	Port["close_process"] := (Handle) => (Seen.Push(Handle, Owner["releasing"],
		_LLM_CurlTryReleaseProcess(Owner, false, Port)), true)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, false, Port))
	AssertEqual("9101,1,0", _LRL_Joined(Seen), "a release that re-enters is refused")

	_LCPC_PatchKernel(World, Map("Kernel32\TerminateProcess", 1, "Kernel32\WaitForSingleObject", 0,
		"Kernel32\CloseHandle", 1))
	try Released := _LLM_CurlTryReleaseProcess(_LCPC_Owner(), true)
	finally _LCPC_RestoreKernel()
	AssertEqual(true, Released)
	AssertEqual("TerminateProcess,WaitForSingleObject,CloseHandle", _LRL_Joined(World["steps"]))
}
Test("curl process: an unconfirmed step keeps the handle", _LRL_With.Bind(_LCPR_ReleaseRefusals))

_LCPR_TreeRelease(World) {
	Owner := _LRL_TreeOwner(World), Task := World["task"]
	AssertEqual(false, _LLM_CurlTryReleaseProcess(Owner, false, _LCPC_Port(World)), "a running tree stays owned")
	AssertEqual(0, Task.Calls)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, true, _LCPC_Port(World)))
	AssertEqual(1, Task.Calls, "a tree is ended through its own task")
	AssertEqual(0, World["steps"].Length, "never through a process handle")
	AssertEqual(false, Owner["releasing"])
	AssertEqual(true, _LLM_CurlProcessExited(Owner))
}
Test("curl process: a wrapped tree is released by its task", _LRL_With.Bind(_LCPR_TreeRelease))

_LCPR_ReleaseWithDebt(World) {
	global _LLM_CurlCleanupDebt
	for Absent in [0, ""]
		AssertEqual(true, _LLM_CurlReleaseProcess(Absent))
	Owner := _LCPC_Owner(), Port := _LCPC_Port(World, 258)
	AssertEqual(false, _LLM_CurlReleaseProcess(Owner, true, Port))
	AssertEqual(1, Owner["cleanup_debt_id"])
	Debt := _LLM_CurlCleanupDebt[1]
	AssertTrue(Debt["owner"] == Owner && Debt["port"] == Port)
	AssertEqual(true, Debt["terminate"])
	AssertEqual(1, World["timers"].Length, "a refused release arms its retry")
	AssertEqual(1, World["warnings"].Length)
	AssertContains(World["warnings"][1][2], "Retaining an exact curl process handle")
	AssertEqual(false, _LLM_CurlReleaseProcess(Owner, true, Port))
	AssertEqual(1, World["warnings"].Length, "one debt is announced once")
	Port["wait_process"] := (*) => 0
	AssertEqual(true, _LLM_CurlReleaseProcess(Owner, true, Port))
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)
	AssertEqual(0, Owner["cleanup_debt_id"])

	Unmarked := Map("handle", 9102)
	AssertEqual(false, _LLM_CurlReleaseProcess(Unmarked, false, _LCPC_Port(World, 0, false)))
	AssertEqual(false, _LLM_CurlCleanupDebt[Unmarked["cleanup_debt_id"]]["terminate"])

	; Another thread closes the handle while this attempt is being refused.
	Raced := _LCPC_Owner(), Before := _LLM_CurlCleanupDebt.Count
	Lose(*) {
		Raced["released"] := true
		return false
	}
	AssertEqual(true, _LLM_CurlReleaseProcess(Raced, false, Map("close_process", Lose)))
	AssertEqual(Before, _LLM_CurlCleanupDebt.Count, "a release won elsewhere leaves no debt")
	AssertEqual(0, A_IsCritical)
}
Test("curl process: a refused release is owed once and retried", _LRL_With.Bind(_LCPR_ReleaseWithDebt))

_LCPR_EntryRelease(World) {
	for Absent in [0, "", Map()]
		AssertEqual(true, _LLM_CurlReleaseEntryProcess(Absent), "a request without a process is released")
	Owner := _LCPC_Owner()
	AssertEqual(true, _LLM_CurlReleaseEntryProcess(Map("process_owner", Owner), true, _LCPC_Port(World)))
	AssertEqual("terminate,wait,close", _LRL_Joined(World["steps"]))
	AssertEqual(true, Owner["released"])
	AssertEqual(false, _LLM_CurlReleaseEntryProcess(Map("process_owner", _LCPC_Owner()), true,
		_LCPC_Port(World, 258)))
}
Test("curl process: a request entry releases its own process", _LRL_With.Bind(_LCPR_EntryRelease))




; ===============================================
; ===============================================
; ======= 2/ Exit ===============================
; ===============================================
; ===============================================

_LCPR_ExitObservation(World) {
	AssertEqual(true, _LLM_CurlProcessExited(0))
	Released := _LCPC_Owner(), Released["released"] := true
	AssertEqual(true, _LLM_CurlProcessExited(Released, _LCPC_Port(World, 258)), "a released process is over")
	AssertEqual(false, _LLM_CurlProcessExited(_LCPC_Owner(0), _LCPC_Port(World)), "no handle proves nothing")
	AssertEqual(false, _LLM_CurlProcessExited(Map(), _LCPC_Port(World)))
	AssertEqual(0, World["steps"].Length, "an absent handle is never waited on")
	for Row in [[0, true], [1, false], [258, false], [0xFFFFFFFF, false], [Error("controlled wait"), false]]
		AssertEqual(Row[2], _LLM_CurlProcessExited(Map("handle", 9101), _LCPC_Port(World, Row[1])),
			"only a signaled handle has exited")
	AssertEqual(5, World["steps"].Length)

	Tree := _LRL_TreeOwner(World)
	AssertEqual(false, _LLM_CurlProcessExited(Tree, _LCPC_Port(World)), "a tree ends with its completion")
	Tree.Delete("terminal")
	AssertEqual(false, _LLM_CurlProcessExited(Tree, _LCPC_Port(World)))
	_LLM_CurlTreeCompleted(Tree, 0)
	AssertEqual(true, _LLM_CurlProcessExited(Tree, _LCPC_Port(World, 258)))
	AssertEqual(5, World["steps"].Length)
	_LCPC_PatchKernel(World, Map("Kernel32\WaitForSingleObject", 0))
	try Exited := _LLM_CurlProcessExited(_LCPC_Owner())
	finally _LCPC_RestoreKernel()
	AssertEqual(true, Exited)
}
Test("curl process: only the exact handle or tree says that it ended", _LRL_With.Bind(_LCPR_ExitObservation))

_LCPR_ExitCodeRefused(Owner, Phrase) {
	_LRL_AssertRefused("Error", Phrase, _LLM_CurlProcessExitCode.Bind(Owner), "an exit code")
	AssertEqual(0, A_IsCritical, "a refusal gives the message pump back")
}

_LCPR_WriteExitCode(Code, HandleType, Handle, CodeType, CodeRef, *) {
	%CodeRef% := Code
	return 1
}

_LCPR_ExitCodes(World) {
	Released := _LCPC_Owner(), Released["released"] := true
	Busy := _LCPC_Owner(), Busy["releasing"] := true
	for Owner in [0, Released, Busy]
		_LCPR_ExitCodeRefused(Owner, "cannot provide a terminal exit receipt")
	Tree := _LRL_TreeOwner(World)
	_LCPR_ExitCodeRefused(Tree, "has not acknowledged exit")
	for Code in [0, 7, 259, -1] {
		_LLM_CurlTreeCompleted(Tree, Code)
		AssertEqual(Code, _LLM_CurlProcessExitCode(Tree))
	}
	for Code in ["7", ""] {
		_LLM_CurlTreeCompleted(Tree, Code)
		_LCPR_ExitCodeRefused(Tree, "process tree returned an invalid exit receipt")
	}
	Tree["terminal"] := Map()
	_LCPR_ExitCodeRefused(Tree, "process tree returned an invalid exit receipt")
	Tree["terminal"] := Map("exit", 28), Tree.Delete("released"), Tree.Delete("releasing")
	AssertEqual(28, _LLM_CurlProcessExitCode(Tree), "absent marks mean a live idle owner")

	Answers := Map("Kernel32\WaitForSingleObject", 0, "Kernel32\GetExitCodeProcess", _LCPR_WriteExitCode.Bind(259))
	_LCPC_PatchKernel(World, Answers)
	try {
		AssertEqual(259, _LLM_CurlProcessExitCode(_LCPC_Owner()), "259 is an exit code once the process ended")
		AssertEqual(9101, World["native"][2][2])
		Answers["Kernel32\GetExitCodeProcess"] := 0
		_LCPR_ExitCodeRefused(_LCPC_Owner(), "GetExitCodeProcess failed (Win32 ")
		Answers["Kernel32\WaitForSingleObject"] := 258
		_LCPR_ExitCodeRefused(_LCPC_Owner(), "has not acknowledged exit")
	} finally _LCPC_RestoreKernel()
}
Test("curl process: an exit code is read only from an ended process", _LRL_With.Bind(_LCPR_ExitCodes))

_LCPR_Clock() {
	Before := A_TickCount
	Observed := _LLM_CurlArtifactTick("ignored")
	AssertTrue(Before <= Observed && Observed <= A_TickCount, "the default clock is the native tick")
}
Test("curl process: requests are dated by the native tick", _LCPR_Clock)
