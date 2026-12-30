; tests/meta/updater/test_download_resilience.ahk

; ==============================================================================
; MODULE: G5 Guarantee Updater Download Meta Test
; DESCRIPTION:
; Static source guard of the update download the user asked for: a pause lets it
; go on (UPD-2), a cancellation ends every process it owns, and its timers stay
; interruptible, since the disk work belongs to the worker process and not to
; Critical on the hook thread.
; ==============================================================================

#Requires AutoHotkey v2.0


_G5UD_CheckDownloadPollGuards() {
	Seg := _DriverFuncBody("_Updater_MonitorStagingWorker")
	
	Assert(Seg != "", "_Updater_MonitorStagingWorker must exist in updater.ahk")
	Assert(InStr(Seg, "Critical(") = 0,
		"_Updater_MonitorStagingWorker must keep cancellation interruptible (Garantie G5)")
	CancelBody := _DriverFuncBody("_Updater_CancelSelfUpdateTransaction")
	QuiesceBody := _DriverFuncBody("_Updater_QuiesceSelfUpdateForSuspend")
	EnterBody := _DriverFuncBody("Ergopti_OnSuspendEnter")
	Assert(InStr(CancelBody, "Worker.terminate()") > 0
		and InStr(CancelBody, "_Updater_CloseSwapOwner(Owner, true)") > 0,
		"the shared cancellation must terminate staging and exact swap owners")
	Assert(InStr(EnterBody, "_Updater_QuiesceSelfUpdateForSuspend") > 0
		and InStr(QuiesceBody, "_Updater_RetrySwapCleanupDebt()") > 0,
		"Pause must confirm the exact native cleanup of an ended install")
	StartBody := _DriverFuncBody("_Updater_StartStagingWorker")
	Assert(StartBody != "", "_Updater_StartStagingWorker must exist in updater.ahk")
	Assert(InStr(StartBody, "ProxyOverride_SpawnWorker") > 0
		&& !RegExMatch(StartBody, "\bShellRunner_Spawn\("),
		"updater staging must use the Job-owned process-tree runner; PID-only cancellation can leave PowerShell alive running")
}
Test("updater: the staging worker is owned, cancelable and interruptible", _G5UD_CheckDownloadPollGuards)
