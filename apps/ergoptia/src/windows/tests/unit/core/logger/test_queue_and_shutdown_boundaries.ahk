; tests/unit/core/logger/test_queue_and_shutdown_boundaries.ahk

; ==============================================================================
; MODULE: Log Queue And Shutdown Boundary Tests
; DESCRIPTION:
; Where a queued line goes (its own day's file), what the cap sacrifices, what
; the configured level removes from the pre-init queue, and every way a flush
; before a shutdown or a read of the log can be refused.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk





; ======================================
; ======================================
; ======= 1/ Lines and their day =======
; ======================================
; ======================================

_LgQs_Grouping(Probe) {
	Groups := _LoggerGroupLinesByDate(["", "===== banner", "2026-12-23 23:59 a", "2026-12-24 00:00 b", "note",
		"2026-12-23 late", "2026-12-24", "2026-12-240 x", "tail"], "2026-12-31")
	AssertEqual(3, Groups.Count)
	AssertEqual("|===== banner|2026-12-23 23:59 a|note|2026-12-23 late|", _LgQs_Join(Groups["2026-12-23"]),
		"an undated line goes with the next dated one")
	AssertEqual("2026-12-24 00:00 b|2026-12-24|", _LgQs_Join(Groups["2026-12-24"]))
	AssertEqual("2026-12-240 x|tail|", _LgQs_Join(Groups["2026-12-31"]), "trailing undated lines go to the active day")
	AssertEqual(0, _LoggerGroupLinesByDate([], "2026-12-31").Count)
	Same := _LoggerGroupLinesByDate(["2026-12-31 a", "end"], "2026-12-31")
	AssertEqual("2026-12-31 a|end|", _LgQs_Join(Same["2026-12-31"]))
}
Test("logger queue: a line belongs to the day it was written", () => _LogIso_Run(_LgQs_Grouping))

_LgQs_Paths(Probe) {
	global LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, _LOGGER_PATH_DATE
	LOGGER_LOG_PATH := "C:\logs\main.log", LOGGER_ERRORS_LOG_PATH := "C:\logs\errors.log"
	AssertEqual("C:\logs\main.log", _LoggerDatedPathForDate("2026-12-23"), "no rotation before the paths are dated")
	_LOGGER_PATH_DATE := "2026-12-24"
	AssertEqual("C:\logs\main.log", _LoggerDatedPathForDate("2026-12-24"))
	AssertEqual("C:\logs\errors.log", _LoggerDatedPathForDate("2026-12-24", true))
	AssertEqual("C:\logs\" . AppDirsLogUnifiedPrefix() . "2026-12-23.log", _LoggerDatedPathForDate("2026-12-23"))
	AssertEqual("C:\logs\" . AppDirsLogUnifiedPrefix() . "errors_2026-12-23.log", _LoggerDatedPathForDate("2026-12-23", true))
	LOGGER_LOG_PATH := "", LOGGER_ERRORS_LOG_PATH := "no-folder.log"
	AssertEqual("", _LoggerDatedPathForDate("2026-12-23"), "an unresolved sink has no path")
	AssertEqual("", _LoggerDatedPathForDate("2026-12-23", true), "nor has one without a folder")
}
Test("logger queue: another day's line goes to that day's file", () => _LogIso_Run(_LgQs_Paths))

_LgQs_DatedAppend(Probe) {
	global LOGGER_LOG_PATH, _LOGGER_PATH_DATE
	Folder := _LgQs_Folder()
	try {
		LOGGER_LOG_PATH := Folder . "today.log", _LOGGER_PATH_DATE := "2026-12-24"
		Yesterday := "2026-12-23 10:00:00:000 [INFO] [T] y", Today := "2026-12-24 10:00:00:000 [INFO] [T] t"
		Result := _LoggerAppendDatedQueue([Yesterday, Today], false, "2026-12-24", false)
		AssertTrue(Result["wrote"])
		AssertEqual(0, Result["failed"].Length)
		AssertEqual(Yesterday . "`r`n", FileRead(Folder . AppDirsLogUnifiedPrefix() . "2026-12-23.log", "UTF-8"))
		AssertEqual(Today . "`r`n", FileRead(Folder . "today.log", "UTF-8"))
		; One day's folder is gone: its lines come back, the other day's are written.
		DirCreate(Folder . "blocked.log")
		LOGGER_LOG_PATH := Folder . "blocked.log"
		Result := _LoggerAppendDatedQueue([Yesterday, Today, Today], false, "2026-12-24", false)
		AssertTrue(Result["wrote"])
		AssertEqual(Today . "|" . Today . "|", _LgQs_Join(Result["failed"]))
		LOGGER_LOG_PATH := ""
		Result := _LoggerAppendDatedQueue([Today], false, "2026-12-24", false)
		AssertFalse(Result["wrote"])
		AssertEqual(1, Result["failed"].Length)
	} finally
		DirDelete(Folder, true)
}
Test("logger queue: only the lines of a refused file come back", () => _LogIso_Run(_LgQs_DatedAppend))





; ================================
; ================================
; ======= 2/ Cap and level =======
; ================================
; ================================

_LgQs_Cap(Probe) {
	global LOGGER_PENDING_CAP, _LOGGER_DROPPED_LINES, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	LOGGER_PENDING_CAP := 3
	_LOGGER_PENDING := ["d"], _LOGGER_PENDING_ERRORS := ["z"]
	_LoggerRequeue(["b", "c"], [])
	AssertEqual("b|c|d|", _LgQs_Join(_LOGGER_PENDING), "a full queue at its cap keeps every line")
	AssertEqual(0, _LOGGER_DROPPED_LINES)
	_LoggerRequeue(["x", "a"], ["v", "w", "x", "y"])
	AssertEqual("b|c|d|", _LgQs_Join(_LOGGER_PENDING), "past it, the oldest lines go")
	AssertEqual("x|y|z|", _LgQs_Join(_LOGGER_PENDING_ERRORS))
	AssertEqual(4, _LOGGER_DROPPED_LINES, "both queues count their losses")
}
Test("logger queue: a requeue keeps the order and drops the oldest past the cap", () => _LogIso_Run(_LgQs_Cap))

_LgQs_DroppedSummary(Probe) {
	global _LOGGER_DROPPED_LINES, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, LOGGER_PENDING_CAP, LOGGER_RING_BUFFER
	LOGGER_PENDING_CAP := 42
	_LOGGER_DROPPED_LINES := 1, _LoggerEmitDroppedSummary()
	AssertEqual(0, _LOGGER_DROPPED_LINES, "the report starts the count again")
	_LOGGER_DROPPED_LINES := 2, _LoggerEmitDroppedSummary()
	Expected := ["[WARNING] [logger] 1 pending line dropped: a queue hit the 42-line cap while the sink was failing.",
		"[WARNING] [logger] 2 pending lines dropped: a queue hit the 42-line cap while the sink was failing."]
	for Lines in [Probe.Lines, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, LOGGER_RING_BUFFER]
		_LogIso_Lines(Expected, Lines, "destination " . A_Index)
	AssertEqual(2, LoggerVolume()["warn"])
}
Test("logger queue: the lines a cap cost are reported in every sink", () => _LogIso_Run(_LgQs_DroppedSummary))

_LgQs_LevelFilter(Probe) {
	global _LOGGER_MIN_SEVERITY, _LOGGER_VOLUME
	Queue := ["", "banner", "s [DEBUG] [T] d", "s [DONE] [T] o", "s [INFO] [T] i", "s [START] [T] s", "s [WARNING] [T] w",
		"s [ERROR] [T] e", "s [NOTICE] [T] n", "s [DEBUG] untagged"]
	Rest := "s [NOTICE] [T] n|s [DEBUG] untagged|"
	for Row in [[10, "|banner|s [DEBUG] [T] d|s [DONE] [T] o|s [INFO] [T] i|s [START] [T] s|s [WARNING] [T] w|s [ERROR] [T] e|"],
		[20, "|banner|s [INFO] [T] i|s [START] [T] s|s [WARNING] [T] w|s [ERROR] [T] e|"],
		[30, "|banner|s [WARNING] [T] w|s [ERROR] [T] e|"], [40, "|banner|s [ERROR] [T] e|"]] {
		_LOGGER_MIN_SEVERITY := Row[1]
		AssertEqual(Row[2] . Rest, _LgQs_Join(_LoggerFilterQueueByLevel(Queue)), "from severity " . Row[1])
	}
	AssertEqual(0, LoggerVolume()["dropped"], "the errors queue is not counted")
	_LOGGER_VOLUME["debug"] := 2, _LOGGER_VOLUME["info"] := 2, _LOGGER_VOLUME["warn"] := 1
	_LoggerFilterQueueByLevel(Queue, true)
	AssertEqual("debug=0 info=0 warn=0 error=0 dropped=5 suppressed=0 collapsed=0", LoggerVolumeText(LoggerVolume()))
}
Test("logger queue: a pre-init line below the level is removed and counted as dropped", () => _LogIso_Run(_LgQs_LevelFilter))

_LgQs_PreInitReport(Probe) {
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_MIN_SEVERITY, LOGGER_MIN_LEVEL
	LoggerDebug("T", "a"), LoggerInfo("T", "b"), LoggerWarn("T", "c")
	_LOGGER_MIN_SEVERITY := 20, LOGGER_MIN_LEVEL := "INFO"
	_LoggerDropPreInitBelowLevel()
	_LogIso_Lines(["[INFO] [T] b", "[WARNING] [T] c", "[DEBUG] [logger] Dropped 1 pre-init line(s) below the configured level 'INFO'."],
		_LOGGER_PENDING, "one line was below INFO")
	_LOGGER_PENDING := [_LOGGER_PENDING[1], _LOGGER_PENDING[2]]
	_LoggerDropPreInitBelowLevel()
	AssertEqual(2, _LOGGER_PENDING.Length, "nothing removed, nothing reported")
	_LOGGER_MIN_SEVERITY := 40
	_LoggerDropPreInitBelowLevel()
	AssertEqual(0, _LOGGER_PENDING_ERRORS.Length, "the errors queue follows the same level")
}
Test("logger queue: the pre-init lines removed are reported once", () => _LogIso_Run(_LgQs_PreInitReport))





; ============================================
; ============================================
; ======= 3/ Pending debt and settling =======
; ============================================
; ============================================

_LgQs_Debt(Probe) {
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_APPEND_OWNERS, _LOGGER_APPEND_DEBTS
	global _LOGGER_APPEND_DEBT_REPAIRS, _LOGGER_FLUSH_ACTIVE
	AssertFalse(_LoggerHasPendingDebt())
	AssertTrue(LoggerFlushSettled())
	_LOGGER_PENDING.Push("a")
	AssertTrue(_LoggerHasPendingDebt(), "a queued line")
	AssertTrue(LoggerFlushSettled(), "is owned by nobody")
	_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS.Push("a")
	AssertTrue(_LoggerHasPendingDebt(), "a queued error")
	_LOGGER_PENDING_ERRORS := [], _LOGGER_APPEND_DEBTS["p"] := 1
	AssertTrue(_LoggerHasPendingDebt(), "an append to roll back")
	AssertTrue(LoggerFlushSettled(), "that waits for nobody either")
	_LOGGER_APPEND_DEBTS := Map(), _LOGGER_APPEND_OWNERS["p"] := true
	AssertTrue(_LoggerHasPendingDebt(), "an append under way")
	AssertFalse(LoggerFlushSettled())
	_LOGGER_APPEND_OWNERS := Map(), _LOGGER_APPEND_DEBT_REPAIRS["p"] := true
	AssertTrue(_LoggerHasPendingDebt(), "a repair under way")
	AssertFalse(LoggerFlushSettled())
	_LOGGER_APPEND_DEBT_REPAIRS := Map(), _LOGGER_FLUSH_ACTIVE := true
	AssertFalse(_LoggerHasPendingDebt())
	AssertFalse(LoggerFlushSettled(), "a flush under way")
}
Test("logger shutdown: each queue and each owner is seen as unfinished work", () => _LogIso_Run(_LgQs_Debt))

_LgQs_Snapshot(Probe) {
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_APPEND_OWNERS, _LOGGER_APPEND_DEBTS
	global _LOGGER_APPEND_DEBT_REPAIRS, _LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING
	AssertEqual(false, _LoggerRefuseAppend("write"), "a refused append answers false")
	_LOGGER_PENDING := [1, 2, 3, 4], _LOGGER_PENDING_ERRORS := [1, 2, 3, 4, 5]
	_LOGGER_APPEND_OWNERS := Map("a", 1), _LOGGER_APPEND_DEBTS := Map("a", 1, "b", 1)
	_LOGGER_APPEND_DEBT_REPAIRS := Map("a", 1, "b", 1, "c", 1)
	_LOGGER_FLUSH_ACTIVE := true, _LOGGER_FORCE_FLUSH_PENDING := false
	Expected := Map("phase", "flush", "flush_active", 1, "force_flush_pending", 0, "append_owners", 1, "append_debts", 2,
		"append_repairs", 3, "main_lines", 4, "error_lines", 5, "last_append_failure", "write")
	Actual := _LoggerShutdownRefusalSnapshot("flush")
	AssertEqual(9, Actual.Count)
	for Field, Value in Expected
		AssertEqual(Value, Actual[Field], Field)
	for Row in [[0, 0, 0, false], [1, 0, 0, true], [0, 1, 0, true], [0, 0, 1, true]]
		AssertEqual(Row[4], LoggerShutdownRefusalSettles(Map("flush_active", Row[1], "append_owners", Row[2],
			"append_repairs", Row[3])) ? true : false, "case " . A_Index)
	AssertFalse(LoggerShutdownRefusalSettles(0), "no refusal, nothing to wait for")
}
Test("logger shutdown: a refusal counts the owners and names the failed stage", () => _LogIso_Run(_LgQs_Snapshot))

; A flush that returns the next scripted answer; "+" also queues a line, "-" empties the queue.
_LgQs_Flush(Script, State, Forced) {
	global _LOGGER_PENDING
	AssertEqual(true, Forced, "a shutdown or a read asks for a durable flush")
	State.Calls += 1
	Step := State.Calls <= Script.Length ? Script[State.Calls] : Script[Script.Length]
	if (Step == "+")
		_LOGGER_PENDING := ["line"]
	else if (Step == "-")
		_LOGGER_PENDING := []
	return Step != "refuse"
}

_LgQs_Shutdown(Probe) {
	global _LOGGER_PENDING, _LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING, _LOGGER_APPEND_OWNERS, _LOGGER_APPEND_DEBT_REPAIRS
	; Script, whether the shutdown is ready, the refused phase, how many flushes ran.
	for Row in [[["-"], true, "", 1], [["+", "-"], true, "", 2], [["+", "+", "+", "-"], true, "", 4],
		[["refuse"], false, "flush", 1], [["+", "refuse"], false, "successor_flush", 2],
		[["+"], false, "pending_debt", 9], [["+", "+", "+", "+", "+", "+", "+", "+", "-"], true, "", 9]] {
		_LOGGER_PENDING := []
		State := { Calls: 0 }, Refusal := "stale"
		AssertEqual(Row[2], LoggerPrepareShutdown(&Refusal, _LgQs_Flush.Bind(Row[1], State)), "script " . A_Index)
		AssertEqual(Row[4], State.Calls, "flushes of script " . A_Index)
		if Row[2]
			AssertEqual(0, Refusal, "a ready shutdown carries no refusal")
		else
			AssertEqual(Row[3], Refusal["phase"])
	}
	_LOGGER_PENDING := []
	State := { Calls: 0 }
	for Owner in ["flush", "append", "repair"] {
		_LOGGER_FLUSH_ACTIVE := Owner == "flush"
		_LOGGER_APPEND_OWNERS := Owner == "append" ? Map("p", 1) : Map()
		_LOGGER_APPEND_DEBT_REPAIRS := Owner == "repair" ? Map("p", 1) : Map()
		_LOGGER_FORCE_FLUSH_PENDING := false
		AssertFalse(LoggerPrepareShutdown(&Refusal, _LgQs_Flush.Bind(["-"], State)), "an interrupted " . Owner)
		AssertEqual("repair", Refusal["phase"])
		AssertEqual(Owner == "flush", _LOGGER_FORCE_FLUSH_PENDING, "an active flush is asked to run again")
	}
	AssertEqual(0, State.Calls, "nothing is flushed over an interrupted owner")
}
Test("logger shutdown: the queue is drained within eight more flushes or the refusal names its phase",
	() => _LogIso_Run(_LgQs_Shutdown))

_LgQs_ReadFlush(Probe) {
	global _LOGGER_PENDING, _LOGGER_FLUSH_ACTIVE
	for Row in [[["-"], true, 1], [["+", "-"], true, 2], [["refuse"], false, 1], [["+", "refuse"], false, 2], [["+"], false, 9]] {
		_LOGGER_PENDING := []
		State := { Calls: 0 }
		AssertEqual(Row[2], LoggerFlushForRead(_LgQs_Flush.Bind(Row[1], State)), "script " . A_Index)
		AssertEqual(Row[3], State.Calls, "flushes of script " . A_Index)
	}
	_LOGGER_PENDING := [], _LOGGER_FLUSH_ACTIVE := true, State := { Calls: 0 }
	AssertFalse(LoggerFlushForRead(_LgQs_Flush.Bind(["+"], State)), "an owner still writing refuses the read")
	AssertEqual(1, State.Calls)
}
Test("logger read: the log is current once every queued line is written", () => _LogIso_Run(_LgQs_ReadFlush))

_LgQs_ReadAfterFlush(Probe) {
	global _LOGGER_PENDING
	State := { Calls: 0 }
	Fails := (Forced) => false, Passes := (Forced) => true
	Read := () => "read", Refuse := () => "refused"
	AssertEqual("read", LoggerReadAfterFlush(Read, Refuse, Map("flush", Passes)))
	AssertEqual("refused", LoggerReadAfterFlush(Read, Refuse, Map("flush", Fails, "settled", () => true)),
		"a sink that refused is not waited for")
	AssertEqual(0, Probe.Lines.Length, "neither says anything")
	Scheduled := []
	Ports := Map("flush", Fails, "settled", () => false, "attempts", 3, "retry_ms", 40,
		"schedule", (Fn, DelayMs) => Scheduled.Push([Fn, DelayMs]))
	AssertEqual(true, LoggerReadAfterFlush(Read, Refuse, Ports), "an interrupted owner is waited for")
	AssertEqual(40, Scheduled[1][2])
	_LogIso_Lines(["[DEBUG] [Logger] A log read waits for the flush an interrupted thread owns: attempt 2 of 3 in 40 ms."],
		Probe.Lines, "the wait is logged")
	AssertEqual(true, Scheduled[1][1].Call(), "the second attempt waits again")
	AssertEqual(2, Scheduled.Length)
	AssertEqual("refused", Scheduled[2][1].Call(), "the third is the last")
	AssertEqual(2, Scheduled.Length)
	Ports["flush"] := Passes, _LOGGER_PENDING := []
	AssertEqual("read", Scheduled[1][1].Call(), "a retry reads once the owner has finished")
	for Pair in [[0, Refuse], [Read, 0]] {
		Message := ""
		try LoggerReadAfterFlush(Pair[1], Pair[2], Ports)
		catch TypeError as Err
			Message := Err.Message
		AssertEqual("A log read needs its read and refusal callbacks.", Message)
	}
}
Test("logger read: a read waits for an interrupted flush a bounded number of times",
	() => _LogIso_Run(_LgQs_ReadAfterFlush))





; ==================================
; ==================================
; ======= 4/ Flush ownership =======
; ==================================
; ==================================

_LgQs_Flushing(Probe) {
	global _LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, LOGGER_LOG_PATH
	global LOGGER_ERRORS_LOG_PATH, _LOGGER_DROPPED_LINES
	_LOGGER_FLUSH_ACTIVE := true
	AssertEqual(false, _LoggerFlush(), "one flush at a time")
	AssertFalse(_LOGGER_FORCE_FLUSH_PENDING)
	AssertEqual(false, _LoggerFlush(true))
	AssertTrue(_LOGGER_FORCE_FLUSH_PENDING, "a durable one is replayed by the owner")
	_LOGGER_FLUSH_ACTIVE := false, _LOGGER_FORCE_FLUSH_PENDING := false
	Folder := _LgQs_Folder()
	try {
		LOGGER_LOG_PATH := Folder . "m.log", LOGGER_ERRORS_LOG_PATH := Folder . "e.log"
		LoggerInfo("T", "one"), LoggerWarn("T", "two")
		AssertEqual(true, _LoggerFlush())
		AssertFalse(_LOGGER_FLUSH_ACTIVE)
		AssertEqual(0, _LOGGER_PENDING.Length + _LOGGER_PENDING_ERRORS.Length)
		Stamp := "2026-12-24 10:00:00:000 "
		AssertEqual(Stamp . "[INFO] [T] one`r`n" . Stamp . "[WARNING] [T] two`r`n", FileRead(Folder . "m.log", "UTF-8"))
		AssertEqual(Stamp . "[WARNING] [T] two`r`n", FileRead(Folder . "e.log", "UTF-8"))
		_LOGGER_DROPPED_LINES := 5
		_LoggerFlush()
		AssertEqual(5, _LOGGER_DROPPED_LINES, "an empty flush proves nothing about the sink")
		LoggerInfo("T", "three")
		_LoggerFlush()
		AssertEqual(0, _LOGGER_DROPPED_LINES, "a written one reports the losses")
		AssertContains(_LOGGER_PENDING[1], "5 pending lines dropped")
		LoggerInfo("T", "last"), LoggerInfo("T", "last")
		AssertEqual(0, _LoggerOnExitFlush("Exit", 0), "the exit goes on")
		AssertEqual(0, _LOGGER_PENDING.Length)
		AssertContains(FileRead(Folder . "m.log", "UTF-8"), "[INFO] [logger] ↑ 1 identical line suppressed",
			"the exit flush closes the open streak")
	} finally
		DirDelete(Folder, true)
}
Test("logger flush: one owner drains both queues into their files", () => _LogIso_Run(_LgQs_Flushing))
