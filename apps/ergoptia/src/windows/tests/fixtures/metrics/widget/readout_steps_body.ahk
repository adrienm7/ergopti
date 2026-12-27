; tests/fixtures/metrics/widget/readout_steps_body.ahk

; ==============================================================================
; MODULE: Notification-Area Readout Steps Child
; DESCRIPTION:
; What the readout answers when its worker starts, when it stops, and when Explorer
; refuses more updates after it had refused some. The worker is a double.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../_generated/config_keys.ahk
#Include ../../../../metrics/ui/wpm/tray_readout.ahk

global NOTIFY_ICON_WORKER_OK := 1
global NOTIFY_ICON_WORKER_ALREADY_STARTED := -3
global NOTIFY_ICON_WORKER_STOP_TIMED_OUT := -5

class MetricsShortcuts {
	static enabled := false
}

TimingsGet(Section, Key) => 800
NotifyIcon_WorkerStart(Hwnd, Id) => 1
NotifyIcon_WorkerStop(TimeoutMs) => 1
NotifyIcon_WorkerReset() => 1
NotifyIcon_WorkerHide() => 1
NotifyIcon_WorkerStats() => {failures: Child.answers["failures"], lastOsError: 5}

Case_Worker() {
	Child.answers["failures"] := 2
	Same(true, _WPMTrayReadout_StartWorker())
	Same(true, _WPMTrayReadout_StartWorker(), "it runs already")
	Same(true, _WPMTrayReadout_Remove())
	Same(true, _WPMTrayReadout_Remove(), "it is gone already")
}

Case_MoreRefusals() {
	Child.answers["failures"] := 2
	_WPMTrayReadout_StartWorker()
	WPMTrayReadout.running := true
	WPMTrayReadout_Tick()
	Same("", Logs(), "what was refused before the start is not told")
	Child.answers["failures"] := 5
	WPMTrayReadout_Tick()
	Same("warn WPMTrayReadout Explorer refused 3 readout update(s) (Win32 5); repainting.", Logs())
}

Child_RunCases(() => 0, Case_Worker, Case_MoreRefusals)
