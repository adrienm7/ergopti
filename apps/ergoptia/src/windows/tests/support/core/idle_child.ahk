; tests/support/core/idle_child.ahk

; ==============================================================================
; MODULE: Idle Child
; DESCRIPTION:
; A real process for a test to own and end. PowerShell asked to sleep 30 seconds
; was that process: Wine's own PowerShell ends at once, and a busy Windows can
; take longer than its sleep, so the test then owned a process already gone.
; ==============================================================================

#Requires AutoHotkey v2.0

; @returns {String} The command line of a process that lives as long as this one.
TestIdleChildCommand() {
	global _DriverDir
	return '"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\core\idle_child_body.ahk" '
		. DllCall("GetCurrentProcessId", "UInt")
}
