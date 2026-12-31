; core/lifecycle/engine/shutdown/process_end.ahk

; ==============================================================================
; MODULE: The End Of The Driver's Process
; DESCRIPTION:
; The last thing an accepted exit does: takes the notification-area icon away and
; ends the process.
;
; FEATURES & RATIONALE:
; 1. Left to AutoHotkey, the process first releases every object of the script, then
;    destroys its main window. Nothing is left to do by then, yet a release that waits
;    for another program keeps the process and that window: a driver had finished its
;    shutdown in 57 ms, wrote its last line and stayed for good, and the next one asked
;    the user whether to wait (Windows, 2026-12-30).
; 2. TerminateProcess and not ExitProcess, which still runs the end of every loaded
;    library, WebView2's among them, and can wait there the same way.
; ==============================================================================

/**
 * Ends the process: the exit callback that must run after every other one, the
 * logger's last flush included. An exit that a callback refused never gets here.
 * @param {String} Reason AutoHotkey's exit reason.
 * @param {Integer} Code The exit code to leave.
 * @param {Func} HideIconFn Test seam: removes the notification-area icon.
 * @param {Func} EndFn Test seam: ends this process with an exit code.
 * @returns {Integer} 0, so that AutoHotkey goes on with its own end if Windows refused.
 */
Driver_EndProcess(Reason, Code, HideIconFn := _Driver_HideTrayIcon, EndFn := PLC_TerminateThisProcess) {
	; Windows keeps the icon of an ended process until the pointer passes over it
	try HideIconFn.Call()
	EndFn.Call(Code)
	return 0
}

_Driver_HideTrayIcon() {
	A_IconHidden := true
}
