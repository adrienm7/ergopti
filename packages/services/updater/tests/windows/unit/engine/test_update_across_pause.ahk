; tests/unit/updater/engine/test_update_across_pause.ahk

; ==============================================================================
; MODULE: Update Across A Pause Tests
; DESCRIPTION:
; The restart of an update keeps the pause the user made: it is written down
; before the driver leaves, published as its last step, and an update that cannot
; carry it stops while the driver still runs.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/swap_process.ahk
#Include %A_ScriptDir%/support/updater/lifecycle_doubles.ahk

; Runs Fn(Install, Stand, Owner, Marker) with an answered worker and a marker of its own.
_TUAP_With(Fn, Doubles := []) {
	All := [[_Updater_ArmSwapHandshakePoll, (*) => 0]]
	All.Push(Doubles*)
	SwapStand_With(Run, All)
	Run(Install, Stand) {
		global _PathsFile, _UpdaterSwapOwner
		Saved := _PathsFile
		_PathsFile := Install.Folder . "\paths.toml"
		Install.Follow()
		Owner := SwapStand_Started(Install)
		try {
			AssertTrue(_Updater_PublishExitIntent(Owner["Id"], Owner))
			Fn(Install, Stand, Owner, _SuspendMarkerPath())
		} finally {
			Suspend(0)
			if _UpdaterSwapOwner is Map
				_Updater_CloseSwapOwner(_Updater_ClaimSwapOwner(_UpdaterSwapOwner["Id"]), true)
			SetTimer(_Updater_ShowDeferredSwapFailureNotice, 0)
			_PathsFile := Saved
		}
	}
}

; What the shutdown does with the swap, inside the exit it asked for.
_TUAP_Leave(Owner, Before := () => 0) {
	Gone := 0
	During() {
		Before()
		Gone := _Updater_SignalFinalExitForIntent() && _Updater_TransferExitIntentAfterShutdownGates()
	}
	UpdaterExit_Asked(() => _Updater_RequestExitForIntent(Owner["Id"]), During)
	return Gone
}

_TUAP_Carried(Install, Stand, Owner, Marker) {
	Carried := 0
	Suspend(1)
	UpdaterDoubles_With([[_SuspendHandoffCarryPausedChords, (*) => (Carried += 1, true)]], () => AssertTrue(_TUAP_Leave(Owner,
		() => AssertEqual("", FileExist(Marker), "nothing is promised while the exit may still be refused"))))
	AssertTrue(FileExist(Marker) != "", "the new version starts paused")
	AssertEqual("", FileExist(Marker . ".pending"))
	AssertEqual(1, Carried, "with the chords of the pause, the one that resumes among them")
	AssertEqual(0, Stand.Ended.Length)
	SwapStand_End(Stand.Process)
}
Test("update across a pause: the new version comes back paused (update-asked-while-paused)", () => _TUAP_With(_TUAP_Carried))

_TUAP_Running(Install, Stand, Owner, Marker) {
	FileAppend("1", Marker . ".pending")
	AssertTrue(_TUAP_Leave(Owner))
	AssertEqual("", FileExist(Marker) . FileExist(Marker . ".pending"), "a driver that types comes back typing, whatever an earlier try wrote")
	SwapStand_End(Stand.Process)
}
Test("update across a pause: a driver that is not paused promises no pause (update-asked-while-paused)", () => _TUAP_With(_TUAP_Running))

_TUAP_Refused() {
	Refused(Doubles, NoPlace := false) {
		_TUAP_With(Check)
		Check(Install, Stand, Owner, Marker) {
			global _PathsFile, _UpdaterDownloadInProgress
			Suspend(1)
			if NoPlace
				_PathsFile := ""
			Asked := 0
			Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles, () => Asked := UpdaterExit_Asked(() => _Updater_RequestExitForIntent(Owner["Id"]))))
			AssertEqual(0, Asked, "the driver stays")
			AssertContains(Log, "aborted: the pause could not be carried over to the new version.")
			AssertEqual("failed|changelog_window.install_error_install", Install.Phases[1])
			AssertFalse(_UpdaterDownloadInProgress, "another install may start")
			AssertEqual(1, Stand.Ended.Length)
			AssertEqual("", FileExist(Marker))
		}
	}
	Refused([], true)
	Refused([[_SuspendHandoffCarryPausedChords, (*) => false]])
	Refused([[_SuspendHandoffPrepareMarker, (*) => false]])
}
Test("update across a pause: one that cannot keep the pause stops before the exit (update-asked-while-paused)", _TUAP_Refused)

_TUAP_LateRefusal(Install, Stand, Owner, Marker) {
	Suspend(1)
	Log := UpdaterLog_Of(() => UpdaterDoubles_With([[_SuspendHandoffCommitMarker, (*) => false],
		[TimerArmOneShotMs, (*) => true]], () => AssertFalse(_TUAP_Leave(Owner))))
	AssertContains(Log, "the pause, ownership, or exact-child liveness revoked final transfer")
	AssertEqual(1, Stand.Ended.Length, "the worker replaces nothing")
}
Test("update across a pause: a pause that cannot be published at the end keeps the driver (update-asked-while-paused)",
	() => _TUAP_With(_TUAP_LateRefusal))
