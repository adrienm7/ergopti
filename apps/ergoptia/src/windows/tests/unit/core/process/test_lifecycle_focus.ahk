; tests/unit/core/process/test_lifecycle_focus.ahk

; ==============================================================================
; MODULE: ProcessLifecycle Focus Poll Tests
; DESCRIPTION:
; The poll that tells the driver which program is in front: each change once,
; nothing during a pause, one failing listener never costs the others their
; news, and a timer Windows refuses is reported instead of believed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk

; Runs Fn(Front) as if the poll had never run. Front is the window in front.
_PLCF_With(Fn, Doubles := []) {
	global PLC_FocusCallbacks, PLC_LaunchCallbacks, PLC_QuitCallbacks, PLC_LastProcesses, PLC_LastProcessTick
	global PLC_Running, PLC_LastAppId, PLC_LastWindowTitle, PLC_TIMER_DRIVER, PLC_PROCESS_SNAPSHOT_DRIVER
	Saved := [PLC_FocusCallbacks, PLC_LaunchCallbacks, PLC_QuitCallbacks, PLC_LastProcesses, PLC_LastProcessTick,
		PLC_Running, PLC_LastAppId, PLC_LastWindowTitle, PLC_TIMER_DRIVER, PLC_PROCESS_SNAPSHOT_DRIVER]
	Front := {App: "a.exe", Title: "one", Gone: false}
	Read(Part) => (Window) => (AssertEqual("A", Window), Front.Gone ? _PLCF_NoWindow() : Front.%Part%)
	All := [[WinGetProcessName, Read("App")], [WinGetTitle, Read("Title")]]
	All.Push(Doubles*)
	try {
		PLC_FocusCallbacks := [], PLC_LaunchCallbacks := [], PLC_QuitCallbacks := [], PLC_LastProcesses := 0
		PLC_LastProcessTick := 0, PLC_Running := false, PLC_LastAppId := "", PLC_LastWindowTitle := ""
		PLC_TIMER_DRIVER := 0, PLC_PROCESS_SNAPSHOT_DRIVER := 0
		UpdaterDoubles_With(All, () => Fn(Front))
	} finally {
		PLC_FocusCallbacks := Saved[1], PLC_LaunchCallbacks := Saved[2], PLC_QuitCallbacks := Saved[3]
		PLC_LastProcesses := Saved[4], PLC_LastProcessTick := Saved[5], PLC_Running := Saved[6]
		PLC_LastAppId := Saved[7], PLC_LastWindowTitle := Saved[8], PLC_TIMER_DRIVER := Saved[9]
		PLC_PROCESS_SNAPSHOT_DRIVER := Saved[10]
	}
}

_PLCF_NoWindow() {
	throw TargetError("no window")
}

_PLCF_Changes() {
	_PLCF_With(Check)
	Check(Front) {
		Seen := []
		PLC_OnFocusChange(_PLCF_NoWindow2)
		PLC_OnFocusChange((App, Title) => Seen.Push(App . "|" . Title))
		PLC_Poll()
		PLC_Poll()
		AssertEqual(1, Seen.Length, "a window that stays in front is told once")
		AssertEqual("a.exe|one", Seen[1])
		Front.Title := "two"
		PLC_Poll()
		AssertEqual("a.exe|two", Seen[2])
		Front.App := "b.exe"
		PLC_Poll()
		AssertEqual("b.exe|two", Seen[3])
		Front.Gone := true
		PLC_Poll()
		Front.Gone := false
		PLC_Poll()
		AssertEqual(3, Seen.Length, "a window that closed under the poll changes nothing")
		Suspend(1)
		try {
			Front.App := "c.exe"
			PLC_Poll()
		} finally
			Suspend(0)
		AssertEqual(3, Seen.Length, "a paused driver observes nothing")
		PLC_Poll()
		AssertEqual("c.exe|two", Seen[4])
	}
}
_PLCF_NoWindow2(*) {
	throw Error("a listener that fails")
}
Test("ProcessLifecycle: each change of the window in front is told once", _PLCF_Changes)

; A listener that adds another one while it is told.
_PLCF_Joins() {
	_PLCF_With(Check)
	Check(Front) {
		Late := 0
		PLC_OnFocusChange((*) => PLC_OnFocusChange((*) => Late += 1))
		PLC_Poll()
		AssertEqual(0, Late, "a new listener waits for the next change")
		Front.Title := "two"
		PLC_Poll()
		AssertEqual(1, Late)
	}
}
Test("ProcessLifecycle: a listener added during the news hears the next one", _PLCF_Joins)

_PLCF_Front() {
	_PLCF_With(Check)
	Check(Front) {
		Window := PLC_GetForegroundApp()
		AssertEqual("a.exe|one|2", Window["appId"] . "|" . Window["windowTitle"] . "|" . Window.Count)
		Front.Gone := true
		Window := PLC_GetForegroundApp()
		AssertEqual("||2", Window["appId"] . "|" . Window["windowTitle"] . "|" . Window.Count)
	}
}
Test("ProcessLifecycle: without a window in front both names are empty", _PLCF_Front)

_PLCF_Refused() {
	global PLC_FocusCallbacks, PLC_LaunchCallbacks, PLC_QuitCallbacks
	_PLCF_With(Check)
	Check(Front) {
		for Pair in [[PLC_OnFocusChange, "onFocusChange"], [PLC_OnAppLaunch, "onAppLaunch"], [PLC_OnAppQuit, "onAppQuit"]] {
			Register(Fn) => () => Fn("text")
			AssertEqual("[WARNING] [ProcessLifecycle] " . Pair[2] . " rejected a non-callable callback (type String).`n",
				UpdaterLog_Of(Register(Pair[1])))
		}
		AssertEqual(0, PLC_FocusCallbacks.Length + PLC_LaunchCallbacks.Length + PLC_QuitCallbacks.Length)
		PLC_OnAppLaunch({Call: (*) => 0}), PLC_OnAppQuit({Call: (*) => 0}), PLC_OnFocusChange({Call: (*) => 0})
		AssertEqual("1 1 1", PLC_FocusCallbacks.Length . " " . PLC_LaunchCallbacks.Length . " " . PLC_QuitCallbacks.Length)
	}
}
Test("ProcessLifecycle: only what can be called may listen", _PLCF_Refused)





; ============================
; ============================
; ======= 2/ Its timer =======
; ============================
; ============================

_PLCF_Timer() {
	Armed := []
	_PLCF_With(Check, [[SetTimer, (Fn, Period) => Armed.Push([Fn, Period])]])
	Check(Front) {
		global PLC_Running, PLC_LastProcesses, PLC_LastProcessTick, PLC_FocusCallbacks, PLC_LaunchCallbacks, PLC_QuitCallbacks
		AssertEqual(true, PLC_Start())
		AssertEqual(true, PLC_Running)
		AssertEqual(true, PLC_Start())
		AssertEqual(1, Armed.Length, "one poll, however often it is started")
		AssertEqual(250, Armed[1][2])
		for Register in [PLC_OnFocusChange, PLC_OnAppLaunch, PLC_OnAppQuit]
			Register((*) => 0)
		PLC_LastProcesses := Map(), PLC_LastProcessTick := 5
		AssertEqual(true, PLC_Stop())
		AssertEqual(2, Armed.Length)
		AssertTrue(Armed[1][1] == Armed[2][1], "the timer stopped is the one started")
		AssertEqual(0, Armed[2][2])
		AssertEqual(false, PLC_Running)
		AssertEqual(0, PLC_FocusCallbacks.Length + PLC_LaunchCallbacks.Length + PLC_QuitCallbacks.Length)
		AssertEqual("0 0", PLC_LastProcesses . " " . PLC_LastProcessTick, "the next start has a baseline of its own")
		AssertEqual(true, PLC_Stop())
		AssertEqual(2, Armed.Length, "nothing is left to stop")
	}
}
Test("ProcessLifecycle: the poll has one timer and stops with its listeners", _PLCF_Timer)

_PLCF_TimerRefused() {
	_PLCF_With(Check)
	Check(Front) {
		global PLC_TIMER_DRIVER, PLC_Running, PLC_FocusCallbacks
		Answer := 0, Result := "unset", Asked := []
		PLC_TIMER_DRIVER := (Fn, Period) => (Asked.Push([Fn, Period]), Answer is Error ? _PLCF_Throw(Answer) : Answer)
		Log(Fn) => UpdaterLog_Of(() => Result := Fn())
		for Pair in [[0, "focus poller timer admission was refused"], [Error("no timer"), "no timer"]] {
			Answer := Pair[1]
			AssertEqual("[ERROR] [ProcessLifecycle] Could not start the focus poller: " . Pair[2] . ".`n", Log(PLC_Start))
			AssertEqual(false, Result)
			AssertEqual(false, PLC_Running)
		}
		Answer := true
		AssertEqual("", Log(PLC_Start))
		AssertEqual(true, Result)
		AssertTrue(Asked[3][1] == PLC_Poll)
		AssertEqual(250, Asked[3][2])
		PLC_OnFocusChange((*) => 0)
		for Pair in [[0, "focus poller timer cancellation was refused"], [Error("no timer"), "no timer"]] {
			Answer := Pair[1]
			AssertEqual("[ERROR] [ProcessLifecycle] Could not stop the focus poller: " . Pair[2] . ".`n", Log(PLC_Stop))
			AssertEqual(false, Result)
			AssertEqual(true, PLC_Running, "a poll that still runs keeps its listeners")
			AssertEqual(1, PLC_FocusCallbacks.Length)
		}
		Answer := true
		AssertEqual("", Log(PLC_Stop))
		AssertEqual(0, Asked[Asked.Length][2])
	}
}
_PLCF_Throw(Err) {
	throw Err
}
Test("ProcessLifecycle: a timer Windows refuses is reported", _PLCF_TimerRefused)





; ===============================
; ===============================
; ======= 3/ The programs =======
; ===============================
; ===============================

_PLCF_Programs() {
	_PLCF_With(Check)
	Check(Front) {
		global PLC_PROCESS_SNAPSHOT_DRIVER, PLC_LastProcessTick, PLC_PROCESS_POLL_MS
		Snapshots := 0, Names := Map("a.exe", true), Seen := []
		PLC_PROCESS_SNAPSHOT_DRIVER := () => (Snapshots += 1, Names)
		PLC_Poll()
		AssertEqual(0, Snapshots, "nobody asked for the programs")
		PLC_OnAppQuit(_PLCF_NoWindow2)
		PLC_OnAppQuit((Name) => Seen.Push("quit " . Name))
		PLC_Poll()
		AssertEqual(1, Snapshots, "one listener is enough")
		PLC_Poll()
		AssertEqual(1, Snapshots, "the list is read every two seconds only")
		PLC_OnAppLaunch(_PLCF_NoWindow2)
		PLC_OnAppLaunch((Name) => Seen.Push("launch " . Name))
		Names := Map("b.exe", true), PLC_LastProcessTick := A_TickCount - PLC_PROCESS_POLL_MS
		PLC_Poll()
		AssertEqual(2, Snapshots)
		AssertEqual("launch b.exe, quit a.exe", Seen[1] . ", " . Seen[2])
	}
}
Test("ProcessLifecycle: programs are listed only for who asked, every two seconds", _PLCF_Programs)

_PLCF_OwnSnapshot() {
	Names := _PLC_ProcessSnapshot()
	SplitPath(A_AhkPath, &Own)
	AssertTrue(Names is Map && Names.Has(Own), "this very process is listed")
	AssertTrue(Names.Has(StrUpper(Own)), "names ignore case")
	AssertFalse(Names.Has(""))
}
Test("ProcessLifecycle: the list of programs holds the one that reads it", _PLCF_OwnSnapshot)





; ==========================
; ==========================
; ======= 3/ Its end =======
; ==========================
; ==========================

; Neither an exit callback nor an open window may keep a driver that must stop at once.
_PLCF_EndsNow() {
	; A constant function name reaches DllCall as its address.
	Ends := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "Kernel32", "Ptr"), "AStr", "ExitProcess", "Ptr") . ",UInt,"
	Said := []
	; Only the line for the caller is caught: the coverage measure writes its own files.
	Written(Text, Target, Rest*) => Target == "**" ? Said.Push(Text) : (Func.Prototype.Call)(FileAppend, Text, Target, Rest*)
	_LMDB_Watching(Map("DllCall", (*) => 0, "FileAppend", Written), (Log) => (
		PLC_ExitProcessNow(3, "why"), AssertContains(_LMDB_Take(Log), "DllCall:" . Ends . 3),
		PLC_ExitProcessNow(4), AssertContains(_LMDB_Take(Log), "DllCall:" . Ends . 4)))
	AssertEqual(1, Said.Length, "a silent end writes no line")
	AssertEqual("why`n", Said[1])
}
Test("ProcessLifecycle: an immediate end says why, then ends this process", _PLCF_EndsNow)
