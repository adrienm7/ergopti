; tests/unit/updater/engine/test_boot_suspension.ahk

; ==============================================================================
; MODULE: Updater During A Slow Start Tests
; DESCRIPTION:
; What the updater does while the boot registers the hotkeys: it suspends them itself,
; and its menu is still to come. Only a pause of the user stops an update.
;
; ROOT CAUSE ENCODED:
; The updater read A_IsSuspended alone. On a hosted Windows whose start was held slow
; (29 December 2026), an update accepted before the start ended was « aborted on suspend
; entry », the first check was put off by five minutes, and a menu rebuild asked before
; the first menu was logged as an error.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Fn with the hotkeys suspended, by the boot or by the user.
_TBSU_Suspended(ByBoot, Fn) {
	Was := A_IsSuspended
	Suspend(true)
	try return UpdaterDoubles_With([[BootHotkeyWindowHoldsSuspend, () => ByBoot]], Fn)
	finally Suspend(Was)
}

_TBSU_Pause() {
	AssertEqual(false, _TBSU_Suspended(true, _Updater_IsPaused), "the boot's own window is no pause")
	AssertEqual(true, _TBSU_Suspended(false, _Updater_IsPaused), "a pause is one")
	AssertEqual(false, UpdaterDoubles_With([[BootHotkeyWindowHoldsSuspend, () => false]], _Updater_IsPaused), "nothing is suspended")
}
Test("updater slow start: the boot's own suspension is no pause (updater-slow-start)", _TBSU_Pause)

_TBSU_Download() {
	global _UpdaterDownloadInProgress
	Saved := _UpdaterDownloadInProgress
	_UpdaterDownloadInProgress := true
	Seen := ""
	Watch(ByBoot) {
		Seen := ""
		UpdaterDoubles_With([
			[_Updater_PublishDownloadProgress, (*) => 0],
			[_Updater_EnforceDownloadDeadline, (*) => Seen .= "watched"],
			[_Updater_CancelSelfUpdateForSuspend, (*) => Seen .= "canceled"]
		], () => _TBSU_Suspended(ByBoot, () => _Updater_MonitorStagingWorker()))
		return Seen
	}
	try {
		AssertEqual("watched", Watch(true), "the boot registers its hotkeys")
		AssertEqual("canceled", Watch(false), "the user paused the driver")
	} finally _UpdaterDownloadInProgress := Saved
}
Test("updater slow start: a download accepted during the start goes on (updater-slow-start)", _TBSU_Download)

_TBSU_Check() {
	May(ByBoot) => UpdaterDoubles_With([[_Updater_BackgroundOwnerCurrent, (*) => true], [Updater_IsLocalSource, (*) => false]],
		() => _TBSU_Suspended(ByBoot, () => _Updater_BackgroundMayDispatch({})))
	AssertTrue(May(true), "the first check runs during a slow start")
	AssertFalse(May(false), "a paused driver asks nothing")
}
Test("updater slow start: the first check is not put off (updater-slow-start)", _TBSU_Check)

_TBSU_Menu() {
	global _DriverMenuReady
	Had := IsSet(_DriverMenuReady), Saved := _DriverMenuReady ?? 0, Rebuilt := 0
	Rebuild() => UpdaterDoubles_With([[RebuildTrayMenu, (*) => (Rebuilt += 1, true)]], () => _Updater_RebuildMenu())
	try {
		_DriverMenuReady := false
		Log := UpdaterLog_Of(() => AssertTrue(Rebuild(), "the first menu will show the update"))
		AssertEqual(0, Rebuilt, "nothing to rebuild yet")
		AssertFalse(InStr(Log, "[ERROR]"), Log)
		_DriverMenuReady := true
		AssertTrue(Rebuild())
		AssertEqual(1, Rebuilt, "a menu that exists is rebuilt")
	} finally _DriverMenuReady := Had ? Saved : unset
}
Test("updater slow start: no menu is rebuilt before the first one (updater-slow-start)", _TBSU_Menu)
