; tests/unit/core/lifecycle/engine/reload/test_driver_launch_ownership_behaviour.ahk

; ==============================================================================
; MODULE: Driver Launch Ownership Behavior Tests
; DESCRIPTION:
; Starts the shipped entry and reads what a launch does with the single-owner
; locks: it takes both and boots, waits for the copy that runs, takes over once
; that copy ends, or leaves with a reason for the user and a line in the log.
; The observer it is started with (fixtures/core/lifecycle/driver_launch_observer.ahk)
; gives the locks private names and ends the launch where the boot would begin.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ A launch =======
; ===========================
; ===========================

global _DLO_LAUNCH_DEADLINE_MS := 60000

; One launch of the driver over the locks this process holds.
; @param Held {Array} The names of the locks another copy owns.
; @param Options {Map} "env" variables of the launch, "release" to end that copy
;     once the launch waits for it, "story" what the observer calls before the boot.
; @returns {Object} Lines, what the launch did in order, Log, its bootstrap log, and Code.
_DLO_Launch(Held, Options := Map()) => TestWithEntryBootLock(_DLO_LaunchAlone.Bind(Held, Options))
_DLO_LaunchAlone(Held, Options) {
	global _DriverDir, _DLO_LAUNCH_DEADLINE_MS
	static Sequence := 0
	Sequence += 1
	Dir := A_Temp . "\ergopti_launch_" . ProcessExist() . "_" . Sequence
	DirCreate(Dir)
	Out := Dir . "\out.txt", Suffix := "-test-" . ProcessExist() . "-" . Sequence, Locks := [], Process := 0
	Env := Map("LOCALAPPDATA", Dir, "ERGOPTI_STARTUP_SMOKE_DIR", "", "ERGOPTI_LAUNCH_TEST_OUT", Out,
		"ERGOPTI_LAUNCH_TEST_SUFFIX", Suffix, "ERGOPTI_LAUNCH_TEST_ANSWER", "OK", "ERGOPTI_LAUNCH_TEST_FAILS", "",
		"ERGOPTI_LAUNCH_TEST_STORY", Options.Get("story", ""))
	for Name, Value in Options.Get("env", Map())
		Env[Name] := Value
	Previous := Map()
	try {
		for Name in Held
			Locks.Push(DllCall("CreateMutexW", "Ptr", 0, "Int", true, "Str", Name . Suffix, "Ptr"))
		for Name, Value in Env
			Previous[Name] := EnvGet(Name), EnvSet(Name, Value)
		try Run('"' . A_AhkPath . '" /force /ErrorStdOut /include "' . _DriverDir
			. '\tests\fixtures\core\lifecycle\driver_launch_observer.ahk" "' . _DriverDir . "\" . SecondLaunchEntryScripts()[1] . '"', , , &Pid)
		finally
			for Name, Value in Previous
				EnvSet(Name, Value)
		Process := PLC_OpenProcessHandle(Pid, 0x101000)
		Deadline := A_TickCount + _DLO_LAUNCH_DEADLINE_MS, Released := !Options.Get("release", false)
		while DllCall("WaitForSingleObject", "Ptr", Process, "UInt", 50, "UInt") {
			if !Released && InStr(_DLO_Read(Out), "waiting") {
				DllCall("ReleaseMutex", "Ptr", Locks[1])
				Released := true
			}
			if A_TickCount > Deadline {
				ProcessClose(Pid)
				throw Error("the launch did not end: " . _DLO_Read(Out))
			}
		}
		Code := 0
		DllCall("GetExitCodeProcess", "Ptr", Process, "UInt*", &Code)
		return { Lines: StrSplit(RTrim(_DLO_Read(Out), "`n"), "`n"), Code: Code, Log: _DLO_ReadLog(Dir) }
	} finally {
		if Process
			PLC_CloseNativeHandle(Process)
		for Lock in Locks {
			DllCall("ReleaseMutex", "Ptr", Lock)
			DllCall("CloseHandle", "Ptr", Lock)
		}
		DirDelete(Dir, true)
	}
}
_DLO_Read(Path) => FileExist(Path) ? FileRead(Path, "UTF-8") : ""
_DLO_ReadLog(Dir) {
	Text := ""
	loop files Dir . "\*bootstrap*", "FR"
		Text .= FileRead(A_LoopFileFullPath, "UTF-8")
	return Text
}
_DLO_Refusal(Reason) => StrReplace(SecondLaunchMessage(NativeSystemUiLanguageCode(), Reason), "`n", " ")





; ==========================
; ==========================
; ======= 2/ Stories =======
; ==========================
; ==========================

global _DLO_LOCK := "Local\" . AppDirsFolderName() . "Driver"

_DLO_Alone() {
	global _DLO_LOCK, LEGACY_DRIVER_MUTEX_NAME
	Launch := _DLO_Launch([])
	AssertEqual("lock " . _DLO_LOCK . "|lock " . LEGACY_DRIVER_MUTEX_NAME . "|boots suspended=0", _LCC_Join(Launch.Lines),
		"a launch that meets nobody takes both locks and boots with its keys")
	AssertEqual("", Launch.Log)
}
Test("driver launch: alone, it takes both locks and boots", _DLO_Alone)

_DLO_TakesOver() {
	global _DLO_LOCK
	Launch := _DLO_Launch([_DLO_LOCK], Map("release", true))
	AssertEqual("waiting suspended=1", Launch.Lines[2], "its own keys are off beside the copy that serves them")
	AssertEqual("boots suspended=0", Launch.Lines[Launch.Lines.Length], "and are back once that copy ended")
	AssertEqual(77, Launch.Code)
}
Test("driver launch: it takes the keys once the running copy ends", _DLO_TakesOver)

_DLO_YieldsToARunningCopy() {
	global _DLO_LOCK
	Launch := _DLO_Launch([_DLO_LOCK])
	AssertEqual(0, Launch.Code, "leaving the lock to its owner is no failure")
	AssertEqual("box suspended=1 Icon! " . _DLO_Refusal("unidentified"), Launch.Lines[3], "the user is told why nothing opened")
	AssertEqual(3, Launch.Lines.Length, "and nothing else starts")
	AssertContains(Launch.Log, "] " . SecondLaunch_YieldLine(false, 1500))
	AssertContains(Launch.Log, " [WARNING] [")
}
Test("driver launch: it leaves the lock to a copy that stays and says so", _DLO_YieldsToARunningCopy)

_DLO_YieldsToAFormerVersion() {
	global LEGACY_DRIVER_MUTEX_NAME
	Launch := _DLO_Launch([LEGACY_DRIVER_MUTEX_NAME])
	AssertEqual(0, Launch.Code)
	AssertContains(Launch.Log, SecondLaunch_YieldLine(true, 1500), "the log names the former version")
}
Test("driver launch: a version of before the rename keeps the keyboard too", _DLO_YieldsToAFormerVersion)

; A reload's successor starts while the driver it replaces still ends.
_DLO_AfterAReload() {
	global _DLO_LOCK
	Env := Map(ReloadTimingEnvName(), "1", "ERGOPTI_LAUNCH_TEST_ANSWER", "Retry")
	Launch := _DLO_Launch([_DLO_LOCK], Map("env", Env, "release", true))
	AssertEqual("waiting suspended=1", Launch.Lines[2])
	AssertEqual("boots suspended=0", Launch.Lines[Launch.Lines.Length])
	Launch := _DLO_Launch([_DLO_LOCK], Map("env", Env))
	AssertEqual("box suspended=1 RetryCancel Icon! " . _DLO_Refusal("still_running"), Launch.Lines[3],
		"no driver is left after a reload: another try is offered")
	AssertEqual("again", Launch.Lines[4], "and made when the user asks for it")
}
Test("driver launch: a reload waits for the driver it replaces, and offers another try", _DLO_AfterAReload)

_DLO_LockFailures() {
	Launch := _DLO_Launch([], Map("env", Map("ERGOPTI_LAUNCH_TEST_FAILS", "create")))
	AssertEqual(1, Launch.Code, "a lock Windows does not give is a failure")
	AssertContains(Launch.Lines[2], "box suspended=1 Icon! " . _DLO_Refusal("lock_failed"))
	AssertContains(Launch.Log, "] Single-owner mutex acquisition failed (wait=0xFFFFFFFF, error=")
	Launch := _DLO_Launch([], Map("env", Map("ERGOPTI_LAUNCH_TEST_FAILS", "wait")))
	AssertEqual(1, Launch.Code, "neither is a wait that fails")
	AssertFalse(InStr(_LCC_Join(Launch.Lines), "boots"), "no driver starts without its lock")
}
Test("driver launch: without proof that it is alone, no driver starts", _DLO_LockFailures)





; ============================================
; ============================================
; ======= 3/ What only the entry holds =======
; ============================================
; ============================================

; The lines a story wrote, once the driver alone took its locks.
_DLO_Told(Story, Code := 77) {
	Launch := _DLO_Launch([], Map("story", Story))
	AssertEqual(Code, Launch.Code, _LCC_Join(Launch.Lines))
	Launch.Lines.RemoveAt(1, 3)
	return _LCC_Join(Launch.Lines)
}

_DLO_LayoutPollTold() {
	Told := _DLO_Told("poll")
	AssertContains(Told, "MF_ShouldFilter|GetForegroundKeyboardLayout|AltGrFamilyFollow 1036|",
		"the AltGr layer follows the layout of the window in front, even in an application left alone")
	AssertTrue(RegExMatch(Told, "\|LayoutPollTick 1036 0 1 0 0 \d+ 0 Map\|") > 0, "the poll knows the pause, the filter and the idle time: " . Told)
	AssertContains(Told, "|ReloadPreservingSuspend 0 0 Func Func|", "a changed layout reloads and keeps the pause")
	AssertContains(Told, "|NumberRowLayoutObserved 1036 Func|RebuildTrayMenu|", "a number row found on the layout shows in the menu")
	AssertContains(Told, "|clock 1")
}
Test("driver launch: the layout poll looks at the window in front and reloads through the lifecycle", _DLO_LayoutPollTold)

_DLO_PersonalFileTold() => TestWithEntryBootLock(_DLO_PersonalFileToldAlone)
_DLO_PersonalFileToldAlone() {
	Stub := TestEntryStubPath()
	Before := _DLO_Read(Stub)
	Told := _DLO_Told("personal")
	AssertEqual(Before, _DLO_Read(Stub), "PRECONDITION: the test leaves the driver's own folder alone")
	AssertContains(Told, "critical during=0 after=1", "a disk is never written with the keyboard held back")
	AssertContains(Told, "kept MsgBox('mine')", "a file someone created meanwhile is kept")
	AssertFalse(InStr(Told, " Could not create"), "and that is no failure")
	AssertContains(Told, "empty path 0")
}
Test("driver launch: the personal shortcuts file is created once, in a folder made for it", _DLO_PersonalFileTold)

; Another test file boots the entry with a stub of its own and puts the former one back.
_DLO_BesideAnotherBoot() {
	Stub := TestEntryStubPath()
	_TestEntryBootLockTake()
	Former := FileExist(Stub) ? FileRead(Stub, "RAW") : "", Ended := false
	FileOpen(Stub, "w").Write("; Another boot's stub.`n")
	SetTimer(End, -200)
	try _DLO_PersonalFileTold()
	finally {
		if !Ended
			End()
	}
	End() {
		SetTimer(End, 0)
		Ended := true
		if IsObject(Former)
			FileOpen(Stub, "w").RawWrite(Former)
		else
			FileDelete(Stub)
		DirDelete(TestEntryBootLockPath())
	}
}
Test("driver launch: it waits for the boot another test file makes of the same checkout", _DLO_BesideAnotherBoot)

_DLO_BootRefusals() {
	AssertContains(_DLO_Told("save"), "ConfigReportPersistenceFailure the boot full-configuration save wake-up")
	Told := _DLO_Told("hook", 1)
	AssertContains(Told, " Startup aborted: unified keyboard hook could not start.")
	AssertFalse(InStr(Told, "the boot went on"), "a driver without its keyboard hook ends")
}
Test("driver launch: a boot that loses its save or its keyboard hook says so", _DLO_BootRefusals)
