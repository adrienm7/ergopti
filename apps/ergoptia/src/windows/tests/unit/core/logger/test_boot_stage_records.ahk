; tests/unit/core/logger/test_boot_stage_records.ahk

; ==============================================================================
; MODULE: Boot Stage Record Tests
; DESCRIPTION:
; The lines the boot profiler writes for its marks, stamps, stages and steps.
; The clocks are native, so each origin is moved back by a known amount and the
; figures are compared with it; the profiler's own state is put back.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk

; How much later than expected a native reading may come on a busy host, in ms.
_LgBt_SlackMs() {
	return 30000
}

; Runs Body(Probe) with an empty stage registry, summary and phase store.
_LgBt_Run(Body) {
	_LogIso_Run(_LgBt_Isolated.Bind(Body))
}
_LgBt_Isolated(Body, Probe) {
	global _BOOT_PROFILE_LAST, _BOOT_PROFILE_START, _BOOT_PROFILE_BEGUN
	Saved := [_BOOT_PROFILE_LAST, _BOOT_PROFILE_START, _BOOT_PROFILE_BEGUN]
	Open := _BootStagesInFlight(), Closed := _BootStageDurations(), Clock := _BootProfileMenuClock(), Store := PhaseStats()
	Completed := BootProfile_CompletedBootMs()
	OpenBefore := Open.Clone(), ClosedBefore := Closed.Clone()
	Menu := [Clock.Waiting, Clock.StartedMs, Clock.CompletedMs], Phases := [Store.Phases, Store.Counters, Store.Ring, Store.RingHead]
	try {
		_BootProfileStampStore("drain")
		Open.Clear(), Closed.Length := 0
		Clock.Waiting := false, Clock.CompletedMs := 0
		Store.Reset()
		Body.Call(Probe)
	} finally {
		_BootProfileStampStore("drain")
		Open.Clear(), Closed.Length := 0
		for Name, Stage in OpenBefore
			Open[Name] := Stage
		Closed.Push(ClosedBefore*)
		Clock.Waiting := Menu[1], Clock.StartedMs := Menu[2], Clock.CompletedMs := Menu[3]
		Store.Phases := Phases[1], Store.Counters := Phases[2], Store.Ring := Phases[3], Store.RingHead := Phases[4]
		_BootProfileCompletedStore("reset")
		if (Completed >= 0)
			BootProfile_CompletedBootMs(Completed)
		_BOOT_PROFILE_LAST := Saved[1], _BOOT_PROFILE_START := Saved[2], _BOOT_PROFILE_BEGUN := Saved[3]
	}
}

; Matches line Index without its stamp and returns the captured figures.
_LgBt_Match(Probe, Index, Pattern) {
	Line := SubStr(Probe.Lines[Index], 25)
	AssertTrue(RegExMatch(Line, "^" . Pattern . "$", &Found), "line " . Index . ": " . Line)
	return Found
}

_LgBt_Near(Expected, Actual, Label) {
	Assert(Actual >= Expected && Actual < Expected + _LgBt_SlackMs(), Label . ": " . Actual . " for " . Expected)
}





; ===================================
; ===================================
; ======= 1/ Marks and stamps =======
; ===================================
; ===================================

_LgBt_Marks(Probe) {
	global _BOOT_PROFILE_LAST, _BOOT_PROFILE_START
	_BOOT_PROFILE_START := 0, _BOOT_PROFILE_LAST := 5
	BootProfile_Mark("first")
	AssertEqual("[INFO] [BootProfile] first: +0 ms (total 0 ms).", SubStr(Probe.Lines[1], 25), "a mark before the origin becomes it")
	AssertEqual(_BOOT_PROFILE_START, _BOOT_PROFILE_LAST)
	_BOOT_PROFILE_START := A_TickCount - 500, _BOOT_PROFILE_LAST := _BOOT_PROFILE_START + 300
	BootProfile_Mark("second")
	Found := _LgBt_Match(Probe, 2, "\[INFO\] \[BootProfile\] second: \+(\d+) ms \(total (\d+) ms\)\.")
	_LgBt_Near(200, Integer(Found[1]), "since the previous mark")
	AssertEqual(300, Found[2] - Found[1], "the total starts at the origin")
	AssertEqual(Integer(Found[2]), _BOOT_PROFILE_LAST - _BOOT_PROFILE_START, "the next mark starts here")
}
Test("boot records: a mark gives its phase and the running total", () => _LgBt_Run(_LgBt_Marks))

; Waits on the clock the stamps read. Sleep counts another one, by steps of 15 ms that a
; busy host delivers late: it once came back after 1.9 ms of this clock.
_LgBt_Wait(Ms) {
	Frequency := 0, Started := 0, Now := 0
	DllCall("QueryPerformanceFrequency", "Int64*", &Frequency)
	DllCall("QueryPerformanceCounter", "Int64*", &Started)
	loop {
		DllCall("QueryPerformanceCounter", "Int64*", &Now)
	} until (Now - Started) * 1000 >= Ms * Frequency
}

_LgBt_Stamps(Probe) {
	; Near enough to hold on a computer that has just started, whose clock is near 0.
	ProcessStart := A_TickCount - 1000
	BootProfile_Stamp("one"), _LgBt_Wait(20), BootProfile_Stamp("two")
	_BootProfileReplayStamps(ProcessStart)
	AssertEqual(4, Probe.Lines.Length)
	First := _LgBt_Match(Probe, 1, "\[INFO\] \[BootProfile\] \(pre-logger\) one: \+(\d+) ms \(at (\d+) ms since process start\)\.")
	_LgBt_Near(1000, Integer(First[1]), "from the process start")
	AssertEqual(First[1], First[2])
	_LgBt_Match(Probe, 2, "\[INFO\] \[BootProfile\] Process CPU at first boot stamp: \d+\.\d{3} ms\.")
	Second := _LgBt_Match(Probe, 3, "\[INFO\] \[BootProfile\] \(pre-logger\) two: \+(\d+) ms \(at (\d+) ms since process start\)\.")
	AssertEqual(First[2] + Second[1], Integer(Second[2]))
	Resources := _LgBt_Match(Probe, 4, "\[INFO\] \[BootProfile\] Pre-logger phase 'two' resources: wall=(\d+\.\d{3}) ms, process_cpu=(\d+\.\d{3}) ms\.")
	Assert(Resources[1] >= 20 && Resources[1] < _LgBt_SlackMs(), "the wall time between the two stamps: " . Resources[1])
	Assert(Resources[2] < _LgBt_SlackMs())
	_BootProfileReplayStamps(5)
	AssertEqual(4, Probe.Lines.Length, "a stamp is replayed once")
	BootProfile_Stamp("alone")
	_BootProfileReplayStamps(0)
	AssertEqual("[INFO] [BootProfile] (pre-logger) alone: +0 ms (at 0 ms since process start).", SubStr(Probe.Lines[5], 25),
		"without a process start, the first stamp is the origin")
	loop 70
		AssertEqual(0, _BootProfileStampStore("push", "s" . A_Index).Length)
	Stamps := _BootProfileStampStore("drain")
	AssertEqual(64, Stamps.Length, "the store is bounded")
	AssertEqual("s1", Stamps[1].Name)
	AssertEqual("s64", Stamps[64].Name)
	AssertEqual(0, _BootProfileStampStore("drain").Length)
}
Test("boot records: the stamps taken before the logger are replayed once", () => _LgBt_Run(_LgBt_Stamps))

_LgBt_Begin(Probe) {
	global _BOOT_PROFILE_BEGUN, _BOOT_PROFILE_START, _BOOT_PROFILE_LAST
	_BootProfileResetForTest()
	AssertEqual(0, _BOOT_PROFILE_START + _BOOT_PROFILE_LAST)
	AssertFalse(_BOOT_PROFILE_BEGUN)
	BootProfile_Stamp("early")
	Before := A_TickCount
	BootProfile_Begin()
	_LgBt_Near(Before, _BOOT_PROFILE_START, "the origin is now")
	AssertEqual(_BOOT_PROFILE_START, _BOOT_PROFILE_LAST)
	AssertEqual("[INFO] [BootProfile] Boot timing started.", SubStr(Probe.Lines[1], 25))
	Loaded := _LgBt_Match(Probe, 2, "\[INFO\] \[BootProfile\] Pre-logger initialization \(including script parse \+ load\): ~(\d+) ms\.")
	Early := _LgBt_Match(Probe, 3, "\[INFO\] \[BootProfile\] \(pre-logger\) early: \+(\d+) ms \(at (\d+) ms since process start\)\.")
	Assert(Abs(Loaded[1] - Early[1]) < _LgBt_SlackMs(), "both count from the process creation")
	Message := ""
	try BootProfile_Begin()
	catch as Err
		Message := Err.Message
	AssertEqual("BootProfile_Begin() called twice — boot has a single owner.", Message)
}
Test("boot records: the boot begins once and replays what came before", () => _LgBt_Run(_LgBt_Begin))

_LgBt_Totals(Probe) {
	Age := ProcessAgeMs()
	; The coarse system time may trail the precise one by a clock interrupt.
	_LgBt_Near(Age - 50, BootProfile_ProcessUptimeMs(), "since the process creation")
	_LgBt_Near(Age - 50, BootProfile_TotalBootMs(), "the boot total")
	_BootProfileCompletedStore("reset")
	AssertEqual(-1, BootProfile_CompletedBootMs())
	AssertEqual(0, BootProfile_CompletedBootMs(0), "a boot of 0 ms is complete")
	Message := ""
	try BootProfile_CompletedBootMs(0)
	catch as Err
		Message := Err.Message
	AssertEqual("BootProfile_CompletedBootMs() recorded twice — boot completes once.", Message)
}
Test("boot records: the total runs from the process creation and is recorded once", () => _LgBt_Run(_LgBt_Totals))





; =========================================
; =========================================
; ======= 2/ Stages and their steps =======
; =========================================
; =========================================

_LgBt_Stage(Probe) {
	BootProfile_StageBegin("tray menu")
	Started := _BootStagesInFlight()["tray menu"]
	Assert(Abs(Started.WallMs - BootClockWallMs()) < _LgBt_SlackMs())
	Started.Tick -= 100000, Started.WallMs -= 200000
	; From 0, the stage used all the CPU of the process so far.
	Started.CpuMs := 0, Cpu := BootClockCpuMs()
	_BootProfileMenuClock().CompletedMs := 40000
	BootProfile_StageEnd("tray menu", "12 rows")
	AssertEqual("[START] [BootProfile] Boot stage 'tray menu'…", SubStr(Probe.Lines[1], 25))
	Done := _LgBt_Match(Probe, 2, "\[SUCCESS\] \[BootProfile\] Boot stage 'tray menu' done in (\d+) ms: 12 rows\.")
	_LgBt_Near(100000, Integer(Done[1]), "the stage")
	Used := _LgBt_Match(Probe, 3, "\[INFO\] \[BootProfile\] Boot stage 'tray menu' resources: wall=(\d+\.\d{3}) ms, "
		. "process_cpu=(\d+\.\d{3}) ms, native_menu_wait=40000\.000 ms, wall_without_menu=(\d+\.\d{3}) ms\.")
	_LgBt_Near(200000, Used[1], "wall")
	_LgBt_Near(Cpu - 0.001, Used[2], "cpu")
	AssertTrue(Abs(Used[1] - Used[3] - 40000) < 0.01, "the menu's time is taken off the wall")
	AssertEqual("tray_menu=" . Done[1], BootProfile_StageSummary())
	AssertEqual(0, _BootStagesInFlight().Count)
	_LgBt_Near(200000, PhaseStats().Figures("boot.stage").TotalMs, "boot.stage")
	_LgBt_Near(Cpu, PhaseStats().Figures("boot.stage_cpu").TotalMs, "boot.stage_cpu")
	BootProfile_StageBegin("i18n")
	_BootStagesInFlight()["i18n"].CpuMs := -1, _BootStagesInFlight()["i18n"].MenuWaitMs := 90000
	BootProfile_StageEnd("i18n")
	_LgBt_Match(Probe, 5, "\[SUCCESS\] \[BootProfile\] Boot stage 'i18n' done in \d+ ms\.")
	_LgBt_Match(Probe, 6, ".*, process_cpu=unknown ms, native_menu_wait=0\.000 ms, .*")
	AssertEqual(1, PhaseStats().Figures("boot.stage_cpu").N, "an unread CPU clock is no duration")
	AssertEqual(2, PhaseStats().Figures("boot.stage").N)
	; A wait longer than the stage leaves no negative time.
	BootProfile_StageBegin("short")
	_BootProfileMenuClock().CompletedMs := 900000
	BootProfile_StageEnd("short")
	_LgBt_Match(Probe, 9, ".* native_menu_wait=860000\.000 ms, wall_without_menu=0\.000 ms\.")
}
Test("boot records: a closed stage gives its duration, resources and menu wait", () => _LgBt_Run(_LgBt_Stage))

_LgBt_Unfinished(Probe) {
	AssertEqual("", BootProfile_OpenStageNames())
	BootProfile_StageEnd("never")
	AssertEqual("[ERROR] [BootProfile] Boot stage 'never' closed without being opened.", SubStr(Probe.Lines[1], 25))
	AssertEqual(0, _BootStageDurations().Length)
	BootProfile_StageBegin("a"), BootProfile_StageBegin("b")
	AssertEqual("a, b", BootProfile_OpenStageNames())
	_BootStagesInFlight()["a"].Tick -= 100000
	BootProfile_StageAbort("a", "no file")
	Aborted := _LgBt_Match(Probe, 4, "\[WARNING\] \[BootProfile\] Boot stage 'a' did not complete after (\d+) ms: no file\.")
	_LgBt_Near(100000, Integer(Aborted[1]), "until the abort")
	AssertEqual("b", BootProfile_OpenStageNames())
	AssertEqual("", BootProfile_StageSummary(), "an aborted stage has no figure")
	BootProfile_StageAbort("unknown", "why")
	Late := _LgBt_Match(Probe, 5, "\[WARNING\] \[BootProfile\] Boot stage 'unknown' did not complete after (\d+) ms: why\.")
	Assert(Late[1] < _LgBt_SlackMs())
	_BootStageDurations().Push({ Name: "i18n", Ms: 47 }, { Name: "menu row 1", Ms: 5 }, { Name: "a b c", Ms: 0 })
	AssertEqual("i18n=47 a_b_c=0", BootProfile_StageSummary(), "a nested menu row is left out")
}
Test("boot records: an unfinished stage is named, never summarised", () => _LgBt_Run(_LgBt_Unfinished))

_LgBt_Steps(Probe) {
	Line := "\[INFO\] \[BootProfile\] Boot stage 'steps' step '{1}': wall=(\d+\.\d{3}) ms, process_cpu={2} ms\."
	BootProfile_StageBegin("steps")
	_BootStagesInFlight()["steps"].WallMs -= 200000, _BootStagesInFlight()["steps"].CpuMs := 0
	Cpu := BootClockCpuMs()
	BootProfile_Step("steps", "read"), BootProfile_Step("steps", "build")
	First := _LgBt_Match(Probe, 2, StrReplace(StrReplace(Line, "{1}", "read"), "{2}", "(\d+\.\d{3})"))
	_LgBt_Near(200000, First[1], "since the opening")
	_LgBt_Near(Cpu - 0.001, First[2], "since the opening")
	Second := _LgBt_Match(Probe, 3, StrReplace(StrReplace(Line, "{1}", "build"), "{2}", "(\d+\.\d{3})"))
	Assert(Second[1] < _LgBt_SlackMs() && Second[2] < Cpu, "since the previous step")
	; A stage opened again counts from its own opening, not from the old step.
	BootProfile_StageBegin("steps")
	_BootStagesInFlight()["steps"].WallMs -= 300000, _BootStagesInFlight()["steps"].CpuMs := -1
	BootProfile_Step("steps", "again")
	Again := _LgBt_Match(Probe, 5, StrReplace(StrReplace(Line, "{1}", "again"), "{2}", "unknown"))
	_LgBt_Near(300000, Again[1], "since the second opening")
	BootProfile_StageAbort("steps", "end")
	Message := ""
	try BootProfile_Step("steps", "late")
	catch as Err
		Message := Err.Message
	AssertEqual("Boot stage 'steps' is not open; its step 'late' cannot be timed.", Message)
}
Test("boot records: a step is timed from the previous one of its stage", () => _LgBt_Run(_LgBt_Steps))

_LgBt_MenuWait(Probe) {
	Clock := _BootProfileMenuClock()
	Clock.CompletedMs := 1000
	AssertEqual(1000, BootProfile_MenuWaitMs())
	BootProfile_MenuNavigation(true)
	AssertTrue(Clock.Waiting)
	Clock.StartedMs -= 200000
	_LgBt_Near(201000, BootProfile_MenuWaitMs(), "an open menu counts")
	BootProfile_MenuNavigation(false)
	AssertFalse(Clock.Waiting)
	_LgBt_Near(201000, Clock.CompletedMs, "a closed one too")
	AssertEqual(Clock.CompletedMs, BootProfile_MenuWaitMs())
	for Row in [[false, "Native menu wait is not active"], [true, "Native menu wait already active"]] {
		Clock.Waiting := Row[1]
		Message := ""
		try BootProfile_MenuNavigation(Row[1])
		catch as Err
			Message := Err.Message
		AssertEqual(Row[2], Message)
	}
	Clock.Waiting := false
}
Test("boot records: the time inside a native menu is counted apart", () => _LgBt_Run(_LgBt_MenuWait))
