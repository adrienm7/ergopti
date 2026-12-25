; tests/unit/ai/api/test_curl_cleanup_debts.ahk

; ==============================================================================
; MODULE: Curl Cleanup Debt Tests
; DESCRIPTION:
; A curl request leaves private files and one exact process handle behind. When
; one of them cannot be released at once, a retry ledger owns it until it can.
; These tests cover what enters the ledger, what a retry does with it, and when
; the next retry is armed. Deletions, timers and processes are stand-ins, but
; for one case that deletes a real private file.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Private Files ======================
; ===============================================
; ===============================================

; Deletes nothing: records the path and gives the answer the test chose for it.
_LCCD_Delete(World, Answers, Path) {
	World["steps"].Push(Path)
	Answer := Answers.Get(Path, true)
	if Answer is Error
		throw Answer
	return Answer
}

_LCCD_FileCleanup(World) {
	global _LLM_CurlCleanupDebt, _LLM_CurlCleanupDebtCounter
	Paths := _LLM_CurlTerminalPaths("C:\private\a.out")
	AssertEqual(2, Paths.Count)
	AssertEqual("C:\private\a.out.status", Paths["status"])
	AssertEqual("C:\private\a.out.exit", Paths["exit"])

	_LLM_CurlCleanupDebtCounter := 3
	for Invalid in [0, "C:\a", Map()]
		AssertEqual(true, LLM_CurlCleanupPaths(Invalid), "no list is nothing to clean")
	AssertEqual(true, LLM_CurlCleanupPaths([]))
	AssertEqual(true, LLM_CurlCleanupPaths(["a", "", 5, "b"], _LCCD_Delete.Bind(World, Map())))
	AssertEqual("a,b", _LRL_Joined(World["steps"]), "only named paths reach the disk")
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)
	AssertEqual(0, World["timers"].Length)

	Answers := Map("b", false, "c", Error("controlled lock"), "d", 2)
	DeleteFn := _LCCD_Delete.Bind(World, Answers)
	AssertEqual(false, LLM_CurlCleanupPaths(["a", "b", "c", "d"], DeleteFn))
	AssertEqual(4, _LLM_CurlCleanupDebtCounter)
	Debt := _LLM_CurlCleanupDebt[4]
	AssertEqual("paths", Debt["kind"])
	AssertEqual("b,c,d", _LRL_Joined(Debt["paths"]), "only a confirmed deletion leaves the list")
	AssertTrue(Debt["delete"] == DeleteFn)
	AssertEqual(false, Debt["running"])
	AssertEqual(1, World["timers"].Length, "a debt arms its retry")
	AssertEqual(-50, World["timers"][1]["period"])
	AssertEqual(2, World["warnings"].Length, "one line for the lock, one for the debt")

	Answers["b"] := true, Answers["c"] := true
	AssertEqual(false, LLM_CurlRetryCleanupDebt())
	AssertEqual("d", _LRL_Joined(_LLM_CurlCleanupDebt[4]["paths"]), "a retry keeps only what is left")
	AssertEqual(false, _LLM_CurlCleanupDebt[4]["running"])
	Answers["d"] := true
	World["steps"] := []
	AssertEqual(true, LLM_CurlRetryCleanupDebt())
	AssertEqual("d", _LRL_Joined(World["steps"]))
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)
}
Test("curl cleanup: files that cannot go are retried until they do", _LRL_With.Bind(_LCCD_FileCleanup))

_LCCD_RealFiles(World) {
	Path := A_Temp . "\ergopti_curl_cleanup_" . A_TickCount . "_" . Random(1, 1000000) . ".out"
	try {
		FileAppend("private", Path, "UTF-8-RAW")
		AssertEqual(true, LLM_CurlCleanupPaths([Path]))
		AssertFalse(FileExist(Path), "without an injected deletion the file really goes")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("curl cleanup: the default deletion removes the private file", _LRL_With.Bind(_LCCD_RealFiles))




; ===============================================
; ===============================================
; ======= 2/ Retry Timer ========================
; ===============================================
; ===============================================

_LCCD_ReplaceTimerThenThrow(Successor, *) {
	global _LLM_CurlCleanupRetryTimer
	_LLM_CurlCleanupRetryTimer := Successor
	throw Error("controlled timer refusal")
}

_LCCD_RetryTimer(World) {
	global _LLM_CurlCleanupRetryTimer, _LLM_CurlCleanupDebt
	AssertEqual(true, _LLM_CurlScheduleCleanupRetry())
	AssertEqual(true, _LLM_CurlScheduleCleanupRetry())
	AssertEqual(1, World["timers"].Length, "one retry is armed at a time")
	Timer := World["timers"][1]["callback"]
	AssertTrue(_LLM_CurlCleanupRetryTimer == Timer)
	AssertEqual(-50, World["timers"][1]["period"])

	DeleteFn := _LCCD_Delete.Bind(World, Map("busy", false))
	_LLM_CurlCleanupDebt[1] := Map("kind", "paths", "paths", ["busy"], "delete", DeleteFn, "running", false)
	Timer.Call()
	AssertEqual("busy", _LRL_Joined(World["steps"]), "the timer retries the ledger")
	AssertEqual(2, World["timers"].Length, "an open ledger arms the next retry")
	AssertTrue(_LLM_CurlCleanupRetryTimer == World["timers"][2]["callback"])
	_LLM_CurlCleanupDebt.Delete(1)
	AssertEqual(true, LLM_CurlRetryCleanupDebt())
	AssertEqual(0, _LLM_CurlCleanupRetryTimer, "a settled ledger arms nothing")
	AssertEqual(2, World["timers"].Length)

	World["timer_error"] := Error("controlled timer refusal")
	AssertEqual(false, _LLM_CurlScheduleCleanupRetry())
	AssertEqual(0, _LLM_CurlCleanupRetryTimer, "a refused timer leaves the place free")
	AssertEqual(1, World["errors"].Length)

	Successor := (*) => 0
	_LRL_Patch(World, SetTimer, _LCCD_ReplaceTimerThenThrow.Bind(Successor))
	AssertEqual(false, _LLM_CurlScheduleCleanupRetry())
	AssertTrue(_LLM_CurlCleanupRetryTimer == Successor, "a retry armed meanwhile is kept")
}
Test("curl cleanup: one retry timer serves the whole ledger", _LRL_With.Bind(_LCCD_RetryTimer))

_LCCD_PortFunctions(World) {
	Default := (*) => "default", Mine := (*) => "mine"
	AssertTrue(_LLM_CurlArtifactPortFn(0, "run", Default) == Default)
	AssertTrue(_LLM_CurlArtifactPortFn(Map(), "run", Default) == Default)
	AssertTrue(_LLM_CurlArtifactPortFn(Map("run", Mine), "run", Default) == Mine)
	for Invalid in [0, "", "run"]
		_LRL_AssertRefused("TypeError", "curl artifact port 'run' must be callable",
			_LLM_CurlArtifactPortFn.Bind(Map("run", Invalid), "run", Default), "a port that cannot be called")
}
Test("curl cleanup: a test port is used whole or refused by name", _LRL_With.Bind(_LCCD_PortFunctions))




; ===============================================
; ===============================================
; ======= 3/ Process Debts ======================
; ===============================================
; ===============================================

_LCCD_ProcessClaims(World) {
	global _LLM_CurlCleanupDebt, _LLM_CurlCleanupDebtCounter
	Port := Map("close_process", (*) => true)
	Owner := Map("handle", 9101)
	AssertEqual(true, _LLM_CurlClaimProcessCleanupDebt(Owner, false, Port))
	AssertEqual(1, Owner["cleanup_debt_id"])
	Debt := _LLM_CurlCleanupDebt[1]
	AssertEqual("process", Debt["kind"])
	AssertTrue(Debt["owner"] == Owner && Debt["port"] == Port)
	AssertEqual(false, Debt["terminate"])
	AssertEqual(false, Debt["running"])

	for Row in [[false, false], [true, true], [false, true]] {
		AssertEqual(false, _LLM_CurlClaimProcessCleanupDebt(Owner, Row[1], 0), "one debt per process")
		AssertEqual(Row[2], Debt["terminate"], "a termination, once asked, stays asked")
	}
	AssertEqual(1, _LLM_CurlCleanupDebtCounter)

	; An id that names nothing, another process or a file list is not this debt.
	Foreign := Map("cleanup_debt_id", 1)
	AssertEqual(true, _LLM_CurlClaimProcessCleanupDebt(Foreign, true, 0))
	AssertEqual(2, Foreign["cleanup_debt_id"])
	Lost := Map("cleanup_debt_id", 77)
	AssertEqual(true, _LLM_CurlClaimProcessCleanupDebt(Lost, true, 0))
	AssertEqual(3, Lost["cleanup_debt_id"])
	for Kind in ["paths", "missing"] {
		Reused := Map("cleanup_debt_id", 50)
		Record := Map("owner", Reused, "terminate", false, "running", false)
		if Kind != "missing"
			Record["kind"] := Kind
		_LLM_CurlCleanupDebt[50] := Record
		AssertEqual(true, _LLM_CurlClaimProcessCleanupDebt(Reused, true, 0))
		AssertEqual(false, Record["terminate"], "a record of another kind is not changed")
	}
	Unmarked := Map("handle", 9102)
	_LLM_CurlCleanupDebt[1] := Map("kind", "process", "owner", Unmarked, "terminate", false, "running", false)
	AssertEqual(true, _LLM_CurlClaimProcessCleanupDebt(Unmarked, true, 0), "an owner without an id has no debt yet")
	AssertEqual(6, Unmarked["cleanup_debt_id"])
}
Test("curl cleanup: a process owes one debt, and keeps its termination request", _LRL_With.Bind(_LCCD_ProcessClaims))

_LCCD_ProcessRetirement(World) {
	global _LLM_CurlCleanupDebt
	Owner := Map("cleanup_debt_id", 1), Other := Map("cleanup_debt_id", 1)
	_LLM_CurlCleanupDebt[1] := Map("kind", "process", "owner", Owner)
	_LLM_CurlRetireProcessCleanupDebt(Other)
	AssertTrue(_LLM_CurlCleanupDebt.Has(1), "another process cannot settle this debt")
	AssertEqual(0, Other["cleanup_debt_id"])
	Unmarked := Map()
	_LLM_CurlCleanupDebt[1]["owner"] := Unmarked
	_LLM_CurlRetireProcessCleanupDebt(Unmarked)
	AssertTrue(_LLM_CurlCleanupDebt.Has(1), "an owner without an id is not looked up")
	AssertEqual(0, Unmarked["cleanup_debt_id"])
	_LLM_CurlCleanupDebt[1]["owner"] := Owner
	for Kind in ["paths", "missing"] {
		Owner["cleanup_debt_id"] := 1
		_LLM_CurlCleanupDebt[1]["kind"] := Kind
		if Kind == "missing"
			_LLM_CurlCleanupDebt[1].Delete("kind")
		_LLM_CurlRetireProcessCleanupDebt(Owner)
		AssertTrue(_LLM_CurlCleanupDebt.Has(1), "a record of another kind stays")
	}
	Owner["cleanup_debt_id"] := 77
	_LLM_CurlRetireProcessCleanupDebt(Owner)
	AssertEqual(0, Owner["cleanup_debt_id"], "an id that names nothing is forgotten")
	Owner["cleanup_debt_id"] := 1
	_LLM_CurlCleanupDebt[1]["kind"] := "process"
	_LLM_CurlRetireProcessCleanupDebt(Owner)
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)
	AssertEqual(0, Owner["cleanup_debt_id"])
}
Test("curl cleanup: only its own process settles a debt", _LRL_With.Bind(_LCCD_ProcessRetirement))




; ===============================================
; ===============================================
; ======= 4/ Retrying One Record ================
; ===============================================
; ===============================================

_LCCD_RecordAdmission(World) {
	global _LLM_CurlCleanupDebt
	DeleteFn := _LCCD_Delete.Bind(World, Map())
	Record := Map("kind", "paths", "paths", ["a"], "delete", DeleteFn, "running", false)
	AssertEqual(false, _LLM_CurlRetryCleanupRecord(1, Record), "a settled debt has nothing to retry")
	Other := Record.Clone()
	_LLM_CurlCleanupDebt[1] := Other
	AssertEqual(false, _LLM_CurlRetryCleanupRecord(1, Record), "an id reused by another record is not ours")
	Other["running"] := true
	AssertEqual(false, _LLM_CurlRetryCleanupRecord(1, Other), "a running attempt is not entered twice")
	AssertEqual(0, World["steps"].Length)

	Seen := []
	Other["running"] := false
	Other["delete"] := (Path) => (Seen.Push(Other["running"], _LLM_CurlRetryCleanupRecord(1, Other)), true)
	AssertEqual(true, _LLM_CurlRetryCleanupRecord(1, Other))
	AssertEqual("1,0", _LRL_Joined(Seen), "the attempt is marked while it runs")
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)

	; A record of no declared kind is a file list.
	Plain := Map("paths", ["a", "b"], "delete", _LCCD_Delete.Bind(World, Map("b", false)), "running", false)
	_LLM_CurlCleanupDebt[2] := Plain
	AssertEqual(false, _LLM_CurlRetryCleanupRecord(2, Plain))
	AssertEqual("b", _LRL_Joined(Plain["paths"]))
	AssertEqual(false, Plain["running"])
}
Test("curl cleanup: only the idle registered record is retried", _LRL_With.Bind(_LCCD_RecordAdmission))

; Gives the id of a running record to another one, or to none.
_LCCD_HandOver(DebtId, Successor, Result, *) {
	global _LLM_CurlCleanupDebt
	if Successor is Map
		_LLM_CurlCleanupDebt[DebtId] := Successor
	else
		_LLM_CurlCleanupDebt.Delete(DebtId)
	return Result
}

_LCCD_RecordHandedOver(World) {
	global _LLM_CurlCleanupDebt
	Successor := Map("kind", "paths", "paths", ["next"], "delete", (*) => true, "running", true)
	for Result in [true, false] {
		Record := Map("kind", "paths", "paths", ["a"], "delete", _LCCD_HandOver.Bind(1, Successor, Result),
			"running", false)
		_LLM_CurlCleanupDebt[1] := Record
		AssertEqual(Result, _LLM_CurlRetryCleanupRecord(1, Record))
		AssertTrue(_LLM_CurlCleanupDebt.Has(1) && _LLM_CurlCleanupDebt[1] == Successor,
			"the record that took the id during the cleanup stays registered")
		AssertEqual("next", _LRL_Joined(Successor["paths"]))
		AssertEqual(true, Successor["running"])
	}
	Record := Map("kind", "paths", "paths", ["a"], "delete", _LCCD_HandOver.Bind(1, 0, true), "running", false)
	_LLM_CurlCleanupDebt[1] := Record
	AssertEqual(true, _LLM_CurlRetryCleanupRecord(1, Record))
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)
}
Test("curl cleanup: a record that changed hands is left alone", _LRL_With.Bind(_LCCD_RecordHandedOver))

_LCCD_ProcessRecord(World) {
	global _LLM_CurlCleanupDebt
	Port := Map("terminate_process", _LRL_Does(World, "terminate"), "wait_process", _LRL_Does(World, "wait", 258),
		"close_process", _LRL_Does(World, "close"))
	Owner := Map("handle", 9101, "released", false, "releasing", false, "cleanup_debt_id", 1)
	Record := Map("kind", "process", "owner", Owner, "terminate", true, "port", Port, "running", false)
	_LLM_CurlCleanupDebt[1] := Record
	AssertEqual(false, _LLM_CurlRetryCleanupRecord(1, Record), "a process that still runs keeps its debt")
	AssertEqual("terminate,wait", _LRL_Joined(World["steps"]))
	AssertEqual(false, Record["running"])
	AssertEqual(1, Owner["cleanup_debt_id"])
	AssertFalse(Record.Has("paths"), "a process record never becomes a file list")

	World["steps"] := []
	Record["terminate"] := false
	AssertEqual(true, _LLM_CurlRetryCleanupRecord(1, Record))
	AssertEqual("close", _LRL_Joined(World["steps"]), "a process that ended is only closed")
	AssertEqual(0, _LLM_CurlCleanupDebt.Count)
	AssertEqual(0, Owner["cleanup_debt_id"])
	AssertEqual(true, Owner["released"])
}
Test("curl cleanup: a process record is retried through its own port", _LRL_With.Bind(_LCCD_ProcessRecord))
