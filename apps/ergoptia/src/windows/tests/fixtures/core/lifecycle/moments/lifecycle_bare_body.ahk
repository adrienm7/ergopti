; tests/fixtures/core/lifecycle/moments/lifecycle_bare_body.ahk

; ==============================================================================
; MODULE: What The Lifecycle Asks Of Windows And Of Its Timings
; DESCRIPTION:
; The real lifecycle with stand-ins that keep the arguments the other bodies
; drop: which window is looked up, which timing is read, and whether the state of
; a worker is read without interruption. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\..\stand_ins\stories.ahk
#Include ..\..\..\..\..\core\lifecycle\engine\lifecycle.ahk

global DiagCallerName := (*) => "Somebody", UIASW_Stop := (*) => 0
global SUSPEND_MARKER_FILENAME := "paused"
GetKeyState(Key, Mode) => Key == "SC11D"
SetTimer(Fn, Ms) => Story.Say("timer(" . Ms . ")")
TimingsGet(Section, Name) => Map("ui.suspend_pending_poll_ms", 25)[Section . "." . Name]
WinGetProcessName(Which) => Map("A", "active.exe").Get(Which, "other.exe")

Story.One("the poll of a held key", () => (ToggleSuspend(), ""))
Story.One("the app an exit was asked from", () => (_LifecycleLogExitRequest("Exit", 0), InStr(Story.Trace, "active app 'active.exe'") ? 1 : 0))

; Each read of the worker's state notes whether it could be interrupted.
class UIASWState {
	static Seen := []
	static handle {
		get => (this.Seen.Push(A_IsCritical ? 1 : 0), 0)
	}
	static worker_hwnd := 0, worker_process_handle := 0, pending := 0, start_deadline_fn := 0, start_failure_tick := 0
	static cleanup_debt := [], process_cleanup_debt := [], cleanup_draining := false, process_cleanup_draining := false
}
Gone() {
	Critical("Off")
	Answer := _LifecycleStopUIAWorkerForSuspend()
	return Answer . " guarded=" . UIASWState.Seen[1] . " left=" . (A_IsCritical ? 1 : 0)
}
Story.One("a worker that was not there", Gone)
