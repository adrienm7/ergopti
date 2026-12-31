; tests/unit/updater/engine/test_boot_suspension.ahk

; ==============================================================================
; MODULE: Updater During A Slow Start Tests
; DESCRIPTION:
; What the updater does while the boot registers the hotkeys: it suspends them itself,
; and its menu is still to come. Only a pause of the user stops the automatic checks and
; reaches the new version; an update the user asked for goes on through both.
;
; ROOT CAUSE ENCODED:
; The updater read A_IsSuspended alone. On a hosted Windows whose start was held slow
; (29 December 2026), an update accepted before the start ended was « aborted on suspend
; entry », the first check was put off by five minutes, and a menu rebuild asked before
; the first menu was logged as an error. The network client reads that suspension as a
; pause too: a check due before the keys are served was refused unsent, and counted as
; a network failure.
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
			[_Updater_EnforceDownloadDeadline, (*) => Seen .= "watched"]
		], () => _TBSU_Suspended(ByBoot, () => _Updater_MonitorStagingWorker()))
		return Seen
	}
	try {
		AssertEqual("watched", Watch(true), "the boot registers its hotkeys")
		AssertEqual("watched", Watch(false), "the user asked for it, a pause does not stop it")
	} finally _UpdaterDownloadInProgress := Saved
}
Test("updater slow start: a download goes on during the start and a pause (updater-slow-start)", _TBSU_Download)

; The new version starts paused only after a pause, not after a start.
_TBSU_Swap() {
	Seen := ""
	Leave(ByBoot) {
		Seen := ""
		UpdaterDoubles_With([
			[_SuspendHandoffCancelMarker, (*) => Seen .= "withdrawn "],
			[_SuspendHandoffCarryPausedChords, (*) => true],
			[_SuspendHandoffPrepareMarker, (*) => (Seen .= "prepared ", true)],
			[_SuspendHandoffCommitMarker, (*) => (Seen .= "written", true)]
		], () => _TBSU_Suspended(ByBoot, () => AssertTrue(_Updater_PrepareSwapPause() && _Updater_CommitSwapPause())))
		return Seen
	}
	AssertEqual("withdrawn ", Leave(true), "the boot registers its hotkeys")
	AssertEqual("prepared written", Leave(false), "the user paused the driver")
}
Test("updater slow start: the new version is not started paused for it (updater-slow-start)", _TBSU_Swap)

_TBSU_Check() {
	May(ByBoot) => UpdaterDoubles_With([[_Updater_BackgroundOwnerCurrent, (*) => true], [Updater_IsLocalSource, (*) => false]],
		() => _TBSU_Suspended(ByBoot, () => _Updater_BackgroundMayDispatch({})))
	AssertTrue(May(true), "the first check runs during a slow start")
	AssertFalse(May(false), "a paused driver asks nothing")
}
Test("updater slow start: the first check is not put off (updater-slow-start)", _TBSU_Check)

; A check due while the boot registers its hotkeys waits for them: nothing is asked,
; nothing is recorded, and it looks again a moment later.
_TBSU_WaitsForTheKeys() {
	global _DriverInputInitPending
	Had := IsSet(_DriverInputInitPending), Saved := _DriverInputInitPending ?? 0
	Armed := [], Asked := 0, Over := false
	Tick() => UpdaterDoubles_With([
		[BootHotkeyWindowIsOver, (*) => Over],
		[_Updater_BackgroundOwnerCurrent, (*) => true],
		[_Updater_BackgroundMayDispatch, (*) => true],
		[_Updater_ScheduleDecision, (*) => {Due: true, WaitMs: 0, ReevaluateMs: 300000, Reason: "first_check"}],
		[_Updater_ArmBackgroundOrRetire, (Owner, WaitMs, *) => (Armed.Push(WaitMs), true)],
		[_Updater_FetchLatestJsonAsync, (*) => Asked += 1]
	], () => Updater_BackgroundTick({Phase: "armed", ArmEpoch: 1}, 1))
	try {
		_DriverInputInitPending := true
		Tick()
		AssertEqual(0, Asked, "the network client would refuse it")
		AssertEqual(1, Armed.Length)
		AssertEqual(TimingsGet("ui", "suspended_timer_requeue_ms"), Armed[1], "not five minutes later")
		Over := true
		Tick()
		AssertEqual(1, Asked, "the keys are served, the start goes on")
		AssertEqual(300000, Armed[2])
		Over := false, _DriverInputInitPending := false
		Tick()
		AssertEqual(2, Asked, "a start that is over holds nothing back")
	} finally _DriverInputInitPending := Had ? Saved : unset
}
Test("updater slow start: a check waits for the keys to be served (updater-slow-start)", _TBSU_WaitsForTheKeys)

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
