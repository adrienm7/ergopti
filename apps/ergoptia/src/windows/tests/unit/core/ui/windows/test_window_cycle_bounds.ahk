; tests/unit/core/ui/windows/test_window_cycle_bounds.ahk

; ==============================================================================
; MODULE: Window Cycle Bound Tests
; DESCRIPTION:
; Which pixels belong to a monitor, and that a cycle limited to one monitor
; never takes a window of another. No window is activated: the monitor asked
; for does not exist.
; ==============================================================================

#Requires AutoHotkey v2.0

_WCB_MonitorEdges() {
	MonitorGet(1, &Left, &Top, &Right, &Bottom)
	for Point in [[Left, Top], [Right - 1, Top], [Left, Bottom - 1], [Right - 1, Bottom - 1]]
		AssertEqual(1, GetMonitorFromPoint(Point[1], Point[2]), "a corner pixel of the first monitor")
	for Point in [[Left - 1, Top], [Left, Top - 1], [Right, Top], [Left, Bottom]]
		AssertFalse(GetMonitorFromPoint(Point[1], Point[2]) == 1, "just outside the first monitor")
	; Mirrored monitors share their pixels, which then belong to the first of them.
	Loop MonitorGetCount() {
		MonitorGet(A_Index, &Left, &Top, &Right, &Bottom)
		Found := GetMonitorFromPoint(Right - 1, Bottom - 1)
		AssertTrue(Found >= 1 && Found <= A_Index, "the last pixel of monitor " . A_Index . " has a monitor")
	}
}
Test("window cycle: a monitor owns its pixels, edges included (window-cycle-bounds)", _WCB_MonitorEdges)

_WCB_OtherMonitorIsLeftAlone() {
	Window := Gui("+ToolWindow -DPIScale", "Window cycle probe")
	Window.Show("NoActivate x40 y40 w300 h200")
	try {
		Listed := false
		for Hwnd in WinGetList()
			Listed := Listed || Hwnd == Window.Hwnd
		AssertTrue(Listed, "positive control: the probe can be cycled to")
		Before := WinExist("A")
		AssertTrue(_AltTabCycle(MonitorGetCount() + 1, "probe") == false, "no window is on a monitor that does not exist")
		AssertEqual(Before, WinExist("A"), "the front window is unchanged")
	} finally Window.Destroy()
}
Test("window cycle: a window of another monitor is never taken (window-cycle-bounds)", _WCB_OtherMonitorIsLeftAlone)
