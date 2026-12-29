; tests/unit/shortcuts/engine/system_native/test_sysa3_quit.ahk

; ==============================================================================
; MODULE: System Actions, quit and force quit (Windows)
; DESCRIPTION:
; Which applications are closed or terminated, what the user reads when one is
; refused, and that nothing is terminated once its approval no longer holds. No
; window is closed and no process is touched.
; ==============================================================================

#Requires AutoHotkey v2.0

_SysA3_RigOn(Active) {
	Rig := _SysA3Rig()
	Rig.Fake.Active := Active
	return Rig
}

_SysA3_Notepad() => _SysA3_RigOn({ Hwnd: 0x100, Pid: 812, Class: "Notepad" })

_SysA3_QuitRefusals() {
	AssertEqual("there is no active window", GestureSysQuitRefusal("", 1))
	AssertEqual(0, GestureSysForceQuitTarget("", _SysActionsFake()).Pid, "a refusal names no process")
	for Class in ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd"]
		AssertEqual("it is the Windows shell", GestureSysQuitRefusal({ Hwnd: 1, Pid: 5, Class: Class }, 1), Class)
	Rig := _SysA3_RigOn("").Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(0, Rig.Calls("PostClose").Length)
	AssertEqual(1, Rig.Logged("WARNING", "quit_frontmost_app refused: there is no active window."))
}
Test("system actions: every shell window is refused by name (sysa3-quit)", _SysA3_QuitRefusals)

_SysA3_QuitCounts() {
	Rig := _SysA3_Notepad()
	Rig.Fake.Windows := [1, 2]
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(1, Rig.Logged("INFO", "Asked process 812 to close its 2 window(s)."))

	Rig := _SysA3_Notepad()
	Rig.Fake.Windows := [1, 2, 3, 4, 5]
	Rig.Fake.RefusedCloses := Map(4, true, 5, true)
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("WARNING", "Asked process 812 to close 3 window(s); 2 refused."))

	Rig.Fake.RefusedCloses := Map(1, true, 2, true, 3, true, 4, true, 5, true)
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("ERROR", "No window of process 812 could be asked to close (5 refused)."))

	Rig.Fake.Windows := []
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("WARNING", "process 812 has no window to close."))

	Rig := _SysA3_Notepad()
	Rig.Fake.Windows := [1, 2]
	Rig.Hooks["PostClose"] := _SysA3_Retire
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Calls("PostClose").Length, "no further window is closed after a reload")
	AssertEqual(1, Rig.Logged("INFO", "cancel"))
}
Test("system actions: quitting says how many windows were asked and refused (sysa3-quit)", _SysA3_QuitCounts)

_SysA3_QuitSharedHost() {
	Rig := _SysA3_RigOn({ Hwnd: 0x300, Pid: 900, Class: "CabinetWClass" })
	Rig.Fake.ShellPidValue := 900
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(1, Rig.Logged("INFO", "Asked the active window of shared process 900 to close."))
	Rig.Fake.RefusedCloses := Map(0x300, true)
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(1, Rig.Logged("ERROR", "The active window of process 900 could not be asked to close."))
	Rig.Hooks["ShellPid"] := _SysA3_Retire
	Rig.Fake.Calls := []
	Rig.Run(() => GestureSysQuitFrontmostApp())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("PostClose").Length)
	AssertEqual(1, Rig.Logged("INFO", "before its shared window close"))
}
Test("system actions: a shared process is asked to close one window only (sysa3-quit)", _SysA3_QuitSharedHost)

_SysA3_ForceRefusalTexts() {
	Rig := _SysA3Rig()
	Rig.Fake.ShellPidValue := 900
	Frame := { Hwnd: 0x400, Pid: 610, Class: "ApplicationFrameWindow" }
	for Row in [
		{ Active: { Hwnd: 1, Pid: 900, Class: "Notepad" }, App: 1,
			Why: "its process also runs the desktop and the taskbar" },
		{ Active: Frame, App: 0, Why: "the packaged app behind its frame could not be found" },
		{ Active: Frame, App: 4000, Why: "it is " . Identifiers.ProductNames.ByName["app"] . " itself (use its Quit command)" },
		{ Active: Frame, App: 900, Why: "its process also runs the desktop and the taskbar" }] {
		Rig.Fake.FramedApp := Row.App
		Target := GestureSysForceQuitTarget(Row.Active, Rig.Fake)
		AssertEqual(Row.Why, Target.Refusal)
		AssertEqual(0, Target.Pid)
		Rig.Fake.Active := Row.Active
		Rig.Run(() => GestureSysForceQuitFrontmost())
		AssertEqual(1, Rig.Logged("WARNING", "force_quit_frontmost refused: " . Row.Why . "."))
		AssertEqual(0, Rig.Calls("CloseProcess").Length, Row.Why)
	}
}
Test("system actions: force quit says why it spares a process (sysa3-quit)", _SysA3_ForceRefusalTexts)

_SysA3_ForceOutcomes() {
	Rig := _SysA3_Notepad().Run(() => GestureSysForceQuitFrontmost())
	AssertEqual(1, Rig.Calls("CloseProcess").Length)
	AssertEqual(1, Rig.Logged("INFO", "Process 812 terminated."))

	Rig := _SysA3_Notepad()
	Rig.Overrides["TerminateProcessTarget"] := (*) => false
	Rig.Run(() => GestureSysForceQuitFrontmost())
	AssertEqual(1, Rig.Logged("ERROR", "Process 812 could not be terminated."))

	Rig := _SysA3_Notepad()
	Rig.Overrides["ProcessTargetIsLive"] := (*) => false
	Rig.Run(() => GestureSysForceQuitFrontmost())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("CloseProcess").Length)
	AssertEqual(1, Rig.Logged("WARNING", "before termination: its original process target is no longer owned."))

	Rig := _SysA3_Notepad()
	Rig.Hooks["ProcessTargetIsLive"] := _SysA3_Retire
	Rig.Run(() => GestureSysForceQuitFrontmost())
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("CloseProcess").Length)
	AssertEqual(1, Rig.Logged("INFO", "force_quit_frontmost was cancel"))
}
Test("system actions: force quit terminates once, or says why not (sysa3-quit)", _SysA3_ForceOutcomes)

; The approval the runner holds: the window asked about and its process.
_SysA3_Approved(Rig, Class := "Notepad", Pid := 812) {
	Target := { Hwnd: 0x100, Pid: 812, Class: Class, TargetPid: Pid }
	Target.ProcessLease := Rig.Fake.AcquireProcessTarget(Pid)
	Rig.Fake.Snapshots[0x100] := { Hwnd: 0x100, Pid: 812, Class: Class }
	return Target
}

_SysA3_ConfirmedForce() {
	Rig := _SysA3Rig()
	Target := _SysA3_Approved(Rig)
	Rig.Run(() => GestureSysForceQuitFrontmost(0, Target))
	AssertEqual(1, Rig.Calls("CloseProcess").Length)
	AssertEqual(812, Target.ProcessLease.Handle, "the lease stays with the confirmation that owns it")

	for Missing in ["TargetPid", "ProcessLease"] {
		Rig := _SysA3Rig()
		Target := _SysA3_Approved(Rig)
		Target.DeleteProp(Missing)
		Rig.Run(() => GestureSysForceQuitFrontmost(0, Target))
		AssertEqual(false, Rig.Answer, Missing)
		AssertEqual(0, Rig.Calls("CloseProcess").Length, Missing)
		AssertEqual(1, Rig.Logged("WARNING", "requires its already-owned process lease."), Missing)
	}

	Rig := _SysA3Rig()
	Target := _SysA3_Approved(Rig)
	Rig.Fake.Snapshots.Clear()
	Rig.Run(() => GestureSysForceQuitFrontmost(0, Target))
	AssertEqual(false, Rig.Answer)
	AssertEqual(1, Rig.Logged("WARNING", "force_quit_frontmost refused: its original window target is no longer owned."))
}
Test("system actions: a confirmed force quit needs the lease and window approved (sysa3-quit)", _SysA3_ConfirmedForce)

; A packaged app replaced behind its frame after the ownership check.
_SysA3_ConfirmedForceRetargeted() {
	Rig := _SysA3Rig()
	Target := _SysA3_Approved(Rig, "ApplicationFrameWindow", 7120)
	Rig.Fake.FramedApp := 7120
	Rig.Hooks["FramedAppPid"] := () => Rig.Fake.FramedApp := 7121
	Rig.Run(() => GestureSysForceQuitFrontmost(0, Target))
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Rig.Calls("CloseProcess").Length)
	AssertEqual(1, Rig.Logged("WARNING", "the resolved process differs from its approved target."))
}
Test("system actions: a force quit never follows a replaced packaged app (sysa3-quit)", _SysA3_ConfirmedForceRetargeted)

; The wrapper the registry gives a confirmed action.
_SysA3_ConfirmedRunner() {
	global GESTURE_ACTIONS
	for Id, Entry in GESTURE_ACTIONS {
		for Plain in ["sleep_displays", "toggle_dark_mode", "clear_clipboard", "quit_frontmost_app", "empty_trash",
			"eject_all_disks", "open_terminal_here", "new_text_file_here"]
			if (Id = Plain)
				AssertFalse(Entry.HasOwnProp("ConfirmedFn"), Id . " reads no approved window")
	}
	for Id in ["force_quit_frontmost", "unblock_file_selection"]
		AssertTrue(GESTURE_ACTIONS[Id].HasOwnProp("ConfirmedFn"), Id)

	Rig := _SysA3Rig()
	Target := _SysA3_Approved(Rig)
	Rig.Run(() => GESTURE_ACTIONS["force_quit_frontmost"].ConfirmedFn.Call(Target, 0))
	AssertEqual(true, Rig.Answer)
	AssertEqual(true, Target.ProcessLeaseDeferred)
	Rig.Run(Rig.Fake.Deferred[1])
	AssertEqual(1, Rig.Calls("CloseProcess").Length)
	AssertFalse(Target.HasOwnProp("ProcessLease"), "the lease is released once the action ran")
}
Test("system actions: only the window actions carry their approved target (sysa3-quit)", _SysA3_ConfirmedRunner)

_SysA3_ConfirmedRunnerRefusals() {
	Rig := _SysA3Rig()
	Target := _SysA3_Approved(Rig)
	Rig.Run(() => _GestureScheduleConfirmedSystemAction("force_quit_frontmost", GestureSysForceQuitFrontmost, Target, 0))
	Rig.Fake.Snapshots.Clear()
	Rig.Run(Rig.Fake.Deferred[1])
	AssertEqual(1, Rig.Logged("WARNING",
		"'force_quit_frontmost' was refused before execution: its original window target is no longer owned."))
	Rig.Run(() => _GestureInvokeConfirmedSystemAction("probe", (*) => true, Target, SystemControl(),
		_SysA3_Transition()))
	AssertEqual(false, Rig.Answer, "the refusal answers that nothing ran")

	Rig := _SysA3Rig()
	Target := _SysA3_Approved(Rig)
	Rig.Hooks["WindowSnapshot"] := _SysA3_Retire
	Ran := []
	Rig.Run(() => _GestureInvokeConfirmedSystemAction("probe", (*) => Ran.Push(1), Target, SystemControl(),
		_SysA3_Transition()))
	AssertEqual(false, Rig.Answer)
	AssertEqual(0, Ran.Length, "a reload during the ownership check stops the action")
	AssertEqual(1, Rig.Logged("INFO", "'probe' was cancel"))

	Rig := _SysA3Rig()
	Target := _SysA3_Approved(Rig)
	Rig.Overrides["Defer"] := _SysA3_Throw.Bind("no timer")
	Failure := ""
	Schedule() {
		try _GestureScheduleConfirmedSystemAction("probe", (*) => 0, Target, SystemControl())
		catch as Err
			Failure := Err.Message
	}
	Rig.Run(Schedule)
	AssertEqual("no timer", Failure)
	AssertFalse(Target.HasOwnProp("ProcessLease"), "a runner that cannot be queued releases the lease")
}
Test("system actions: an approval that no longer holds runs nothing (sysa3-quit)", _SysA3_ConfirmedRunnerRefusals)

_SysA3_Transition() {
	global _LifecycleLatestTransition
	return _LifecycleLatestTransition
}
