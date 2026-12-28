; tests/fixtures/platform_child_system_control_calls.ahk

; ==============================================================================
; MODULE: SystemControl Program, Process And Window Calls
; DESCRIPTION:
; What control.ahk asks Windows for programs, messages, process capabilities,
; the microphone and windows (recorders: platform_child_system_control_recorders.ahk).
; ==============================================================================

#Include %A_LineFile%\..\platform_child_system_control_recorders.ahk

; ---------- Programs and messages ----------

Programs() {
	Native := SystemControl()
	Nul := "a" . Chr(0) . "b"
	Ask(() => Native.Launch("prog.exe"))
	Ask(() => Native.Launch("prog.exe", "C:\work", "Hide"))
	Ask(() => Native.Launch("abcdefgh" . Chr(0)))
	for Arguments in [[Nul, "", ""], ["prog.exe", Nul, ""], ["prog.exe", "", Nul]]
		Ask(ObjBindMethod(Native, "Launch", Arguments*))
	Ask(() => Native.SpawnObserved("C:\worker.exe", ["-a", "-b"], (*) => 0))
	Set("started", false)
	Ask(() => Native.SpawnObserved("C:\worker.exe", [], (*) => 0))
	for Posted in [1, 0] {
		Set("PostMessageW", Posted)
		Ask(() => Native.PostBroadcast(0x10, 2, 3))
		Ask(() => Native.PostClose(600))
		Ask(() => Native.MinimizeWindow(600))
	}
	for Delivered in [1, 0] {
		Set("SendMessageTimeoutW", Delivered)
		Ask(() => Native.BroadcastSettingChange("ImmersiveColorSet"))
	}
	Ask(() => Native.ReadDword("HKCU\Key", "Name"))
	Native.WriteDword("HKCU\Key", "Name", 5)
	Ask(() => Native.CloseProcess(31))
	Set("ProcessClose", 0)
	Ask(() => Native.CloseProcess(31))
	Ask(() => Native.RemovableDrives())
	Ask(() => Native.ClearClipboard())
	Set("CB_Write", 0)
	Ask(() => Native.ClearClipboard())
	Native.Defer((*) => 0)
	Native.Defer((*) => 0, 250)
	Native.Notify("done")
	Ask(() => Native.Ask("Delete?", "Title"))
	Ask(() => Native.SleepCapabilities())
	for Offsets in [[2, 6], [3], [4], [5], [20]] {
		Set("sleep", Offsets)
		Ask(() => Native.SleepCapabilities())
	}
	Set("GetPwrCapabilities", 0)
	Ask(() => Native.SleepCapabilities())
	for Accepted in [1, 0] {
		Set("SetSuspendState", Accepted)
		Ask(() => Native.Suspend())
	}
}

; ---------- Audio endpoint ----------

NoDevice() {
	throw Error("No capture device.")
}

Microphone() {
	OwnCall := ComObject.GetOwnPropDesc("Call")
	ComObject.DefineProp("Call", {Call: (Self, A*) => (Log("ComObject", A), "enumerator")})
	Native := SystemControl()
	Ask(() => Native.CaptureMuted())
	Set("muted", 0)
	Ask(() => Native.CaptureMuted())
	Ask(() => Native.ShellApplication())
	; A toggle writes the endpoint it read, then forgets it; a new instance, or
	; one whose read failed, writes the current default.
	Native.SetCaptureMuted(true)
	Native.SetCaptureMuted(false)
	SystemControl().SetCaptureMuted(true)
	Native.CaptureMuted()
	ComObject.DefineProp("Call", {Call: (Self, *) => NoDevice()})
	Ask(() => Native.CaptureMuted())
	ComObject.DefineProp("Call", {Call: (Self, A*) => (Log("ComObject", A), "enumerator")})
	Native.SetCaptureMuted(true)
	ComObject.DefineProp("Call", OwnCall)
}

; ---------- Process capabilities ----------

; A lease whose handle reads say whether the thread could be interrupted.
Watched(Handle) {
	Lease := {Value: Handle}
	Lease.DefineProp("Handle", {
		Get: (Self) => (Out("read handle, critical " . (A_IsCritical ? "on" : "off")), Self.Value),
		Set: (Self, New) => (Out("write handle, critical " . (A_IsCritical ? "on" : "off")), Self.Value := New)})
	return Lease
}

Processes() {
	Native := SystemControl()
	for Bad in [0, -1, "12", 1.5, 0x100000000]
		Ask(ObjBindMethod(Native, "AcquireProcessTarget", Bad))
	Ask(() => Native.AcquireProcessTarget(1))
	Ask(() => Native.AcquireProcessTarget(0xFFFFFFFF))
	Set("OpenProcess", 0)
	Ask(() => Native.AcquireProcessTarget(31))
	for Lease in ["", {}, {Handle: 0}] {
		Ask(ObjBindMethod(Native, "ProcessTargetIsLive", Lease))
		Ask(ObjBindMethod(Native, "TerminateProcessTarget", Lease))
		Native.ReleaseProcessTarget(Lease)
	}
	Live := {Handle: 900, Pid: 31}
	for Status in [258, 0, 0xFFFFFFFF] {
		Set("WaitForSingleObject", Status)
		Ask(() => Native.ProcessTargetIsLive(Live))
	}
	for Ended in [1, 0] {
		Set("TerminateProcess", Ended)
		Ask(() => Native.TerminateProcessTarget(Live))
	}
	Lease := Watched(900)
	Native.ReleaseProcessTarget(Lease)
	Out("handle " . Lease.Value . " critical " . A_IsCritical)
	Critical("On")
	Native.ReleaseProcessTarget({Handle: 901})
	Out("still critical " . (A_IsCritical != 0))
	Critical("Off")
	Set("CloseHandle", 0)
	Ask(() => Native.ReleaseProcessTarget({Handle: 902}))
	Ask(() => Native.OwnPid())
	Ask(() => Native.SessionId())
	Set("ProcessIdToSessionId", 0)
	Ask(() => Native.SessionId())
	for Status in [0, 2, 3, 5] {
		Set("RegOpenKeyExW", Status)
		Ask(() => Native.CurrentUserKeyExists("Software\Fixture"))
	}
}

; ---------- Windows ----------

Windows() {
	Native := SystemControl()
	Ask(() => Native.ActiveWindow())
	Set("vanished", "WinGetClass")
	Ask(() => Native.ActiveWindow())
	Clear("vanished")
	Set("WinExist", 0)
	Ask(() => Native.ActiveWindow())
	Ask(() => Native.Activate(600))
	Set("WinExist", 600)
	Ask(() => Native.Activate(600))
	Set("WinWaitActive", 0)
	Ask(() => Native.Activate(600))
	Ask(() => Native.WindowSnapshot("600"))
	Ask(() => Native.WindowSnapshot(0))
	Ask(() => Native.WindowSnapshot(600))
	Set("windows", [0])
	Ask(() => Native.WindowSnapshot(600))
	Set("windows", [1, 0])
	Ask(() => Native.WindowSnapshot(600))
	Set("vanished", "WinGetPID")
	Ask(() => Native.WindowSnapshot(600))
	Clear("vanished")
	Set("pids", Map(500, 11, 700, 100, 11, 100, 12, 0, 13, 200, 14, 300))
	Ask(() => Native.ShellPid())
	Set("GetShellWindow", 0)
	Ask(() => Native.ShellPid())
	Set("children", [11, 12, 13, 14])
	Ask(() => Native.FramedAppPid(700))
	Set("children", [11, 12])
	Ask(() => Native.FramedAppPid(700))
	; A child that closes during the walk has no process.
	Set("pids", Map(700, 100, 11, ""))
	Set("children", [11])
	Ask(() => Native.FramedAppPid(700))
	Ask(() => Native.WindowsOfProcess(9))
	Ask(() => Native.ActiveExplorerTab(700))
	Set("vanished", "ControlGetHwnd")
	Ask(() => Native.ActiveExplorerTab(700))
	Ask(() => Native.ExplorerTabOf("window"))
	for Style in [0x8, 0x108, 0x100, 0x1, 0] {
		Set("GetWindowLongW", Style)
		Ask(() => Native.WindowIsTopmost(600))
	}
	for Accepted in [1, 0] {
		Set("SetWindowPos", Accepted)
		Ask(() => Native.SetWindowTopmost(600, true))
		Ask(() => Native.SetWindowTopmost(600, false))
		Ask(() => Native.PlaceWindow(600, {X: 100, Y: 90, W: 300, H: 200}, {Left: 4, Top: 2, Right: 6, Bottom: 8}))
	}
	Ask(() => Native.MousePosition())
	Native.MoveMouse(31, 41)
}

; ---------- Window measures ----------

Placement() {
	Native := SystemControl()
	Measure() {
		Result := Native.WindowPlacement(600)
		if !IsObject(Result)
			return Out("-> <" . Result . ">")
		for Part in ["Area", "Frame"]
			Out(Part . " " . Result.%Part%.X . " " . Result.%Part%.Y . " " . Result.%Part%.W . " " . Result.%Part%.H)
		Out("Border " . Result.Border.Left . " " . Result.Border.Top . " " . Result.Border.Right . " " . Result.Border.Bottom)
	}
	Measure()
	; Without composition the frame is the window itself.
	Set("DwmGetWindowAttribute", 1)
	Measure()
	for Shown in [1, -1] {
		Set("WinGetMinMax", Shown)
		Measure()
	}
	Set("vanished", "WinGetMinMax")
	Measure()
	Clear("vanished")
	Set("WinGetMinMax", 0)
	for Name in ["IsHungAppWindow", "GetWindowRect", "MonitorFromWindow", "GetMonitorInfoW"] {
		Set(Name, Name == "IsHungAppWindow" ? 1 : 0)
		Measure()
		Clear(Name)
	}
	; A system without per-monitor awareness answers nothing to restore.
	Set("SetThreadDpiAwarenessContext", 0)
	Ask(() => Native._Physical(() => 9))
	Clear("SetThreadDpiAwarenessContext")
	Ask(() => Native._Physical(() => 9))
	Ask(() => Native._Physical(() => (_ := [])[1]))
	Set("no dpi", 1)
	Ask(() => Native._Physical(() => 9))
}

ChildMain(Map("programs", Programs, "microphone", Microphone, "processes", Processes, "windows", Windows,
	"placement", Placement))
