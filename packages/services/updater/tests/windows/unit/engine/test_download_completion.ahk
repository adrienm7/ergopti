; tests/unit/updater/engine/test_download_completion.ahk

; ==============================================================================
; MODULE: Download Completion Tests
; DESCRIPTION:
; Every way an update's download ends: verified, refused, canceled by the user,
; by its deadline. Each is told once, frees the files and lets the
; next install start; only a verified download reaches the swap.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/swap_process.ahk

; Starts a real download transaction with a double for its worker.
; @returns {Object} The worker.
_TDCO_Started(Install, Follow := false) {
	global _UpdaterDownloadInProgress
	Install.Boxes := [], Install.Phases := []
	if Follow
		Install.Follow()
	AssertTrue(Updater_DownloadAndInstall(UpdaterInstall_Release(), , , () => 0))
	AssertTrue(_UpdaterDownloadInProgress)
	return Install.Workers[Install.Workers.Length]
}

; What the user was told, or "".
_TDCO_Told(Install) => Install.Boxes.Length ? Install.Boxes[1] : Install.Phases.Length ? Install.Phases[Install.Phases.Length] : ""

; Expects the transaction over, its files gone and the next one possible.
_TDCO_Free(Message) {
	global _UpdaterDownloadInProgress, _UpdaterDownloadWorker, _UpdaterDownloadRequest, _UpdaterDownloadArtifacts
	global _UpdaterDownloadStartedTick, _UpdaterDownloadRetirement, _UpdaterCurlCaptureDebt
	AssertFalse(_UpdaterDownloadInProgress || _UpdaterDownloadWorker || _UpdaterDownloadRequest || _UpdaterDownloadArtifacts
		|| _UpdaterDownloadStartedTick || _UpdaterDownloadRetirement, Message)
	AssertEqual(0, _UpdaterCurlCaptureDebt.Count)
	loop files AppFoldersRoot() . "updates\*", "FD"
		throw Error(Message . ": " . A_LoopFileName . " stays behind")
}





; ==================================
; ==================================
; ======= 1/ A verified file =======
; ==================================
; ==================================

_TDCO_Verified() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global UPDATER_LAST_NOTIFIED_TAG, _UpdaterSwapOwner, _UpdaterDownloadProgressPresenter
		Worker := _TDCO_Started(Install, true)
		UPDATER_LAST_NOTIFIED_TAG := "v9.9.9"
		Log := UpdaterLog_Of(() => Worker.OnDone.Call(0, "READY", ""))
		AssertContains(Log, "[SUCCESS] [Updater] Update downloaded and verified for 'v9.9.9'.`n")
		AssertEqual(2, Install.Phases.Length)
		AssertEqual("installing| restarting|", Install.Phases[1] . " " . Install.Phases[2])
		AssertEqual("show:v9.9.9,done:ok", _TUDP_Join(_UpdaterDownloadProgressPresenter.Calls))
		AssertEqual("", UPDATER_LAST_NOTIFIED_TAG, "the next start may announce this release again")
		AssertTrue(_UpdaterSwapOwner is Map, "the swap has started")
		AssertEqual(1, Stand.Created)
		AssertContains(Stand.Command, "_new.exe")
		AssertTrue(RegExMatch(Stand.Command, ' "a{64}"$') > 0, "with what the file must be: " . Stand.Command)
		AssertTrue(_Updater_CancelSelfUpdateTransaction("test", false), "and can still be canceled")
		AssertEqual(1, Stand.Ended.Length)
		_TDCO_Free("a canceled swap")
	}
}
Test("updater download: a verified release is handed to the swap", _TDCO_Verified)

_TDCO_NotHandedOver() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Install_ := "failed|changelog_window.install_error_install", Download := "failed|changelog_window.install_error_download"
		Ready(Doubles, Told, Message) {
			for Follow in [true, false] {
				Worker := _TDCO_Started(Install, Follow)
				Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles, () => Worker.OnDone.Call(0, "READY", "")))
				Wanted := Follow ? Told : t(Told == Install_ ? "updater.install_error" : "updater.install_error_download") . "|Icon!"
				AssertEqual(Wanted, _TDCO_Told(Install), Message)
				_TDCO_Free(Message)
			}
			AssertEqual(0, Stand.Created, Message)
			return Log
		}
		Ready([[_Updater_StartSwapTransaction, (*) => false]], Install_, "the swap could not start")
		Ready([[_Updater_RetainVerifiedStagingArtifacts, (*) => 0]], Download, "nobody owns the file")
		Ready([[_Updater_RetainVerifiedStagingArtifacts, (*) => {Validate: (*) => false}]], Download, "another file took its place")
		Real(Args*) {
			_Updater_RetireCurlCaptureArtifacts.DeleteProp("Call")
			_Updater_RetireCurlCaptureArtifacts(Args*)
			return false
		}
		for Follow in [true, false] {
			Worker := _TDCO_Started(Install, Follow)
			UpdaterDoubles_With([[_Updater_RetireCurlCaptureArtifacts, Real]], () => Worker.OnDone.Call(0, "READY", ""))
			AssertEqual(Follow ? Download : t("updater.install_error_download") . "|Icon!", _TDCO_Told(Install))
			_TDCO_Free("the download's own files are held")
		}
	}
}
Test("updater download: a verified release that cannot be installed is told and removed", _TDCO_NotHandedOver)

; The update is canceled inside each step of its own completion.
_TDCO_CancelledInside() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Cancel(*) => _Updater_CancelSelfUpdateTransaction("test cancel", false)
		Inside(Doubles, Message, Phase := "failed|changelog_window.install_error_download") {
			Worker := _TDCO_Started(Install, true)
			UpdaterDoubles_With(Doubles, () => Worker.OnDone.Call(0, "READY", ""))
			AssertEqual(Phase, _TDCO_Told(Install), Message)
			AssertEqual(0, Install.Boxes.Length, Message)
			_TDCO_Free(Message)
		}
		Inside([[_Updater_RetainVerifiedStagingArtifacts, (*) => {Validate: (*) => (Cancel(), true)}]], "while the file is checked")
		Inside([[LoggerSuccess, Cancel]], "while the success is logged")
		AssertEqual(0, Stand.Created, "no swap starts for a canceled update")
		Inside([[_Updater_StartSwapTransaction, (*) => (Cancel(), false)]], "while the swap starts")
		Inside([[_Updater_StartSwapTransaction, (*) => (Cancel(), true)]], "once the swap has started")
		Worker := _TDCO_Started(Install, true)
		Cancel()
		Install.Phases := []
		AssertEqual("", UpdaterLog_Of(() => Worker.OnDone.Call(0, "READY", "")), "a canceled download's last word is ignored")
		AssertEqual(0, Install.Phases.Length + Install.Boxes.Length)
	}
}
Test("updater download: a cancellation inside the completion wins", _TDCO_CancelledInside)





; ============================
; ============================
; ======= 2/ A failure =======
; ============================
; ============================

_TDCO_Failed() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Report := '{"schema_version":1,"state":"failed","operation":"download","reason":"verify","receipt":{}}'
		Ends(Worker, Code, Words) => UpdaterLog_Of(() => Worker.OnDone.Call(Code, Words, "private words"))
		for Pair in [[1, Report], [0, "READY "], [1, "READY"]] {
			Log := Ends(_TDCO_Started(Install), Pair[1], Pair[2])
			AssertContains(Log, "[ERROR] [Updater] Update staging worker failed (exit " . Pair[1] . "); private output omitted.`n")
			AssertFalse(InStr(Log, "private words"), "the worker's own words stay out of the log")
			Wanted := A_Index == 1 ? StrReplace(t("changelog_window.install_error_verify"), "{tag}", "v9.9.9")
				: t("updater.install_error_download")
			AssertEqual(Wanted . "|Icon!", _TDCO_Told(Install))
			AssertEqual("show:v9.9.9,close", _TDCO_LastWindow())
			_TDCO_Free("a failed download")
		}
		AssertEqual(0, Stand.Created)
	}
}

; The last two calls the progress window received.
_TDCO_LastWindow() {
	global _UpdaterDownloadProgressPresenter
	Calls := _UpdaterDownloadProgressPresenter.Calls
	return Calls[Calls.Length - 1] . "," . Calls[Calls.Length]
}
Test("updater download: a failed worker is told without its own words", _TDCO_Failed)

_TDCO_Paused() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Worker := _TDCO_Started(Install, true)
		AssertTrue(Worker.ThroughPause, "its end is told during a pause")
		Suspend(1)
		try
			Worker.OnDone.Call(0, "READY", "")
		finally
			Suspend(0)
		AssertEqual("installing| restarting|", Install.Phases[1] . " " . Install.Phases[2])
		AssertEqual(1, Stand.Created, "the update goes on to its restart")
		AssertTrue(_Updater_CancelSelfUpdateTransaction("test", false))
		_TDCO_Free("an update that ended during a pause")
	}
}
Test("updater download: a download that ends during a pause is installed", _TDCO_Paused)

; A transaction that lost the record of who asked for it.
_TDCO_NoRecord() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		_UpdaterDownloadInProgress := true, _UpdaterDownloadArtifacts := {}
		Drawn := 0
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[_Updater_RebuildMenuSoon, (*) => Drawn += 1]],
			() => _Updater_PollDownloadAsync(0, "READY", "", "", "", "", "v9.9.9", _UpdaterSelfUpdateEpoch)))
		AssertEqual(1, Drawn, "the tray row offers the update again")
		AssertContains(Log, "[ERROR] [Updater] Staging completion lacked its original install observation.`n")
		_TDCO_Free("an unowned completion")
		_UpdaterDownloadInProgress := true
		AssertFalse(_Updater_RegisterDownloadArtifacts(_UpdaterSelfUpdateEpoch, "n", "s"))
		_UpdaterDownloadArtifacts := {InstallObservation: {Observer: 0, Epoch: 0}}
		AssertFalse(_Updater_RegisterDownloadArtifacts(_UpdaterSelfUpdateEpoch + 1, "n", "s"), "another transaction's files")
		AssertTrue(_Updater_RegisterDownloadArtifacts(_UpdaterSelfUpdateEpoch, "n", "s"))
		AssertEqual("n s", _UpdaterDownloadArtifacts.NewExe . " " . _UpdaterDownloadArtifacts.SwapScript)
		_UpdaterDownloadInProgress := false
		AssertFalse(_Updater_RegisterDownloadArtifacts(_UpdaterSelfUpdateEpoch, "n", "s"))
		_UpdaterDownloadArtifacts := 0
	}
}
Test("updater download: an install nobody asked for is stopped", _TDCO_NoRecord)





; ====================================
; ====================================
; ======= 3/ The cancellations =======
; ====================================
; ====================================

_TDCO_Cancelled() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterSelfUpdateEpoch, _UpdaterDownloadRetirement, _UpdaterDownloadProgressPresenter
		AssertFalse(_Updater_CancelSelfUpdateTransaction("nothing", false))
		AssertEqual("", UpdaterLog_Of(() => _Updater_CancelSelfUpdateTransaction("nothing", true)), "nothing to cancel, nothing to say")
		Worker := _TDCO_Started(Install, true)
		Epoch := _UpdaterSelfUpdateEpoch
		AssertFalse(_Updater_CancelSelfUpdateTransaction("old", false, Epoch - 1), "an older update's cancel")
		_UpdaterDownloadRetirement := {}
		AssertFalse(_Updater_CancelSelfUpdateTransaction("busy", false), "a cancel under way")
		_UpdaterDownloadRetirement := 0
		Window := _UpdaterDownloadProgressPresenter
		Log := UpdaterLog_Of(() => AssertTrue(Window.OnCancel.Call()))
		AssertEqual("[INFO] [Updater] Update download cancelled from its window.`n", Log, "the user's own choice is no error")
		AssertTrue(Worker.Ended > 0)
		AssertEqual("failed|changelog_window.install_error_download", _TDCO_Told(Install))
		AssertFalse(_Updater_SelfUpdateEpochIsCurrent(Epoch))
		AssertEqual(Epoch + 1, _UpdaterSelfUpdateEpoch)
		_TDCO_Free("a canceled download")
		AssertFalse(Window.OnCancel.Call(), "cancelled once")
		_TDCO_Started(Install)
		Log := UpdaterLog_Of(() => _Updater_CancelSelfUpdateTransaction("Stopped by the test.", false))
		AssertContains(Log, "[ERROR] [Updater] Stopped by the test.`n")
		AssertFalse(InStr(Log, "[INFO]"), "a stop nobody asked for is an error: " . Log)
	}
}
Test("updater download: a cancel ends exactly its own download", _TDCO_Cancelled)

; The tray's update row must leave its « downloading » words after any end.
_TDCO_MenuRebuilt() {
	Rebuilt := 0, Later := []
	Arm(Callback, DelayMs := 0, *) {
		if Callback != _Updater_MonitorStagingWorker && DelayMs != 0
			Later.Push(Callback)
		return true
	}
	UpdaterInstall_With(Check, [[_Updater_RebuildMenu, (*) => Rebuilt += 1], [SetTimer, Arm]])
	Check(Install) {
		global _UpdaterSelfUpdateEpoch
		Redraws(Fn) {
			Later := [], Rebuilt := 0
			Fn()
			AssertEqual(0, Rebuilt, "the end itself does not wait for the tray")
			for Callback in Later
				Callback()
			return Rebuilt
		}
		_TDCO_Started(Install)
		AssertEqual(1, Redraws(() => _Updater_CancelSelfUpdateTransaction("test")))
		_TDCO_Started(Install)
		AssertEqual(0, Redraws(() => _Updater_CancelSelfUpdateTransaction("test", false)), "an exiting driver has no tray to redraw")
		_TDCO_Started(Install)
		AssertEqual(0, Redraws(() => AssertFalse(_Updater_EndDownloadTransaction(_UpdaterSelfUpdateEpoch - 1))), "another download ends nothing")
		AssertEqual(1, Redraws(() => AssertTrue(_Updater_EndDownloadTransaction(_UpdaterSelfUpdateEpoch))))
	}
}
Test("updater download: the tray is redrawn when a download ends", _TDCO_MenuRebuilt)

_TDCO_PauseGoesOn() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadStartedTick, UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
		Worker := _TDCO_Started(Install)
		Suspend(1)
		try {
			AssertTrue(_Updater_QuiesceSelfUpdateForSuspend(), "the pause may go on")
			_Updater_MonitorStagingWorker()
			AssertEqual(0, Worker.Ended, "the download the user asked for goes on")
			AssertTrue(_Updater_SelfUpdateEpochIsCurrent(_UpdaterSelfUpdateEpoch))
			for Function in [_Updater_RetrySwapCleanupDebt, _Updater_RetryCurlCaptureDebt]
				UpdaterDoubles_With([[Function, (*) => false]], () => AssertFalse(_Updater_QuiesceSelfUpdateForSuspend(),
					"what an ended install still holds keeps the pause waiting"))
			UpdaterDoubles_With([[TickExpired64, (*) => true]], _Updater_MonitorStagingWorker)
			AssertTrue(Worker.Ended > 0, "its deadline still ends it")
		} finally
			Suspend(0)
		_TDCO_Free("a download past its deadline")
	}
}
Test("updater download: a pause lets the download go on, its deadline still ends it", _TDCO_PauseGoesOn)

_TDCO_Deadline() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadStartedTick, _UpdaterSelfUpdateEpoch, UPDATER_HTTP_DOWNLOAD_DEADLINE_MS, _UpdaterDownloadInProgress
		Said := []
		Notify(Text, Options) => (Said.Push(Text . "|" . Options["level"]), true)
		AssertFalse(_Updater_EnforceDownloadDeadline(0x7FFFFFFFFFFF, false, Notify), "no download, no deadline")
		_TDCO_Started(Install)
		Last := _UpdaterDownloadStartedTick + UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
		AssertFalse(_Updater_EnforceDownloadDeadline(Last - 1, false, Notify))
		AssertFalse(_Updater_EnforceDownloadDeadline(Last, false, Notify, , _UpdaterSelfUpdateEpoch + 1), "another download's deadline")
		AssertFalse(_Updater_EnforceDownloadDeadline(), "the clock is read when none is given")
		Log := UpdaterLog_Of(() => AssertTrue(_Updater_EnforceDownloadDeadline(Last, false, Notify, , _UpdaterSelfUpdateEpoch)))
		AssertContains(Log, "[ERROR] [Updater] Update download exceeded its absolute wall-clock deadline.`n")
		AssertContains(Log, "[ERROR] [Updater] Absolute download deadline exceeded.`n")
		AssertEqual(1, Said.Length)
		AssertEqual(t("updater.install_error_download") . "|error", Said[1])
		_TDCO_Free("a download that never ends")
		_UpdaterDownloadInProgress := true
		AssertFalse(_Updater_EnforceDownloadDeadline(0x7FFFFFFFFFFF, false, Notify), "a download not yet started has no deadline")
		_UpdaterDownloadInProgress := false
	}
}
Test("updater download: a download that never ends is stopped at its deadline", _TDCO_Deadline)

; The same deadline, seen by the timer that watches the download.
_TDCO_WatchedDeadline() {
	Set := [], Redraws := 0
	UpdaterInstall_With(Check, [[NotifierSend, (*) => true], [_Updater_RebuildMenuSoon, (*) => Redraws += 1]])
	Check(Install) {
		global _UpdaterDownloadStartedTick, UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
		Deadline := UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
		Worker := _TDCO_Started(Install)
		_Updater_MonitorStagingWorker()
		AssertEqual(0, Worker.Ended, "a download in time goes on")
		; A machine just switched on has no tick as old as the deadline: the deadline moves.
		UPDATER_HTTP_DOWNLOAD_DEADLINE_MS := 1, _UpdaterDownloadStartedTick := A_TickCount - 1
		try UpdaterDoubles_With([[SetTimer, (Fn, Period := 250) => Set.Push([Fn, Period])]], _Updater_MonitorStagingWorker)
		finally UPDATER_HTTP_DOWNLOAD_DEADLINE_MS := Deadline
		AssertTrue(Worker.Ended > 0)
		AssertEqual(1, Redraws, "the tray row leaves its « downloading » words")
		Stopped := 0
		for Timer in Set
			Stopped += Timer[1] == _Updater_MonitorStagingWorker && Timer[2] == 0
		AssertEqual(1, Stopped, "nothing is left to watch")
		_TDCO_Free("a download past its deadline")
	}
}
Test("updater download: the watch ends a download past its deadline", _TDCO_WatchedDeadline)

; The worker's last word can come after its deadline and before the monitor's.
_TDCO_LateWord() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterDownloadStartedTick, _UpdaterSelfUpdateEpoch, UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
		_TDCO_Started(Install)
		Late := _UpdaterDownloadStartedTick + UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
		_Updater_PollDownloadAsync(0, "READY", "", "", "", "", "v9.9.9", _UpdaterSelfUpdateEpoch, 0, Late, (*) => true)
		AssertEqual(0, Stand.Created, "a late file is not installed")
		_TDCO_Free("a late download")
	}
}
Test("updater download: a file that arrives after the deadline is not installed", _TDCO_LateWord)





; ===============================
; ===============================
; ======= 4/ The progress =======
; ===============================
; ===============================

_TDCO_Progress() {
	_TUDP_With(Check)
	Check(Window) {
		global _UpdaterDownloadProgressPresenter, _UpdaterDownloadProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		for Pair in [["9", 10], [9, "10"], [9, -1], [-1, 10], [9, 0]]
			AssertEqual(-1, _Updater_DownloadProgressPercent(Pair[1], Pair[2]))
		AssertEqual("0 1 33", _Updater_DownloadProgressPercent(1, 1000) . " " . _Updater_DownloadProgressPercent(1, 100) . " "
			. _Updater_DownloadProgressPercent(1, 3))
		_UpdaterSelfUpdateEpoch := 5
		_UpdaterDownloadProgress := 0
		AssertFalse(_Updater_PublishDownloadProgress(), "no window, no progress")
		_UpdaterDownloadProgressPresenter := 0
		Log := UpdaterLog_Of(() => AssertFalse(_Updater_ShowDownloadProgress("v9.9.9", 5)))
		AssertEqual("[ERROR] [Updater] No update download window is configured; v9.9.9 downloads without its progress.`n", Log)
		AssertFalse(_Updater_FinishDownloadProgress(5, true), "without a window, none is told the end")
		Busy := _UpdaterTestProgressWindow(false)
		_UpdaterDownloadProgressPresenter := Busy
		Log := UpdaterLog_Of(() => AssertFalse(_Updater_ShowDownloadProgress("v9.9.9", 5)))
		AssertEqual("[INFO] [Updater] The download window is busy; v9.9.9 downloads with its progress in the tray only.`n", Log)
		Capture := _UpdaterTestProgressCapture()
		Capture.Bytes := 500
		_UpdaterDownloadArtifacts := {CurlCapture: Capture, AuthenticatedSize: 1000}
		AssertFalse(_Updater_PublishDownloadProgress())
		AssertFalse(_Updater_FinishDownloadProgress(5, true), "a window that did not open is not closed")
		AssertEqual("show:v9.9.9", _TUDP_Join(Busy.Calls))
		_UpdaterDownloadProgressPresenter := Window
		AssertTrue(_Updater_ShowDownloadProgress("v9.9.9", 5))
		for Artifacts in [0, {CurlCapture: Capture}, {AuthenticatedSize: 1000}] {
			_UpdaterDownloadArtifacts := Artifacts
			AssertFalse(_Updater_PublishDownloadProgress())
		}
		_UpdaterDownloadArtifacts := {CurlCapture: Capture, AuthenticatedSize: 1000}
		Capture.Bytes := 0
		AssertFalse(_Updater_PublishDownloadProgress())
		Capture.Bytes := 500
		AssertTrue(_Updater_PublishDownloadProgress())
		AssertEqual("show:v9.9.9,update:50", _TUDP_Join(Window.Calls))
		AssertTrue(_Updater_FinishDownloadProgress(5, false))
		AssertEqual(0, _UpdaterDownloadProgress)
	}
}
Test("updater download: the progress is shown only where a window is open", _TDCO_Progress)

_TDCO_ProgressFailures() {
	_TUDP_With(Check)
	Check(Window) {
		global _UpdaterDownloadProgressPresenter, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		_UpdaterSelfUpdateEpoch := 5
		Raises(*) {
			throw Error("closed")
		}
		Broken := {Show: Raises, Update: Raises, Done: Raises, Close: Raises}
		_UpdaterDownloadProgressPresenter := Broken
		Log := UpdaterLog_Of(() => AssertFalse(_Updater_ShowDownloadProgress("v9.9.9", 5)))
		AssertContains(Log, "[ERROR] [Updater] The update download window could not open: closed.`n")
		Broken.Show := (*) => true
		_Updater_ShowDownloadProgress("v9.9.9", 5)
		_UpdaterDownloadArtifacts := {CurlCapture: {ObserveBody: Raises}, AuthenticatedSize: 1000}
		Log := UpdaterLog_Of(() => AssertFalse(_Updater_PublishDownloadProgress()))
		AssertEqual("[WARNING] [Updater] The update download progress could not be read: closed.`n", Log)
		_UpdaterDownloadArtifacts := {CurlCapture: {ObserveBody: (*) => 100}, AuthenticatedSize: 1000}
		Log := UpdaterLog_Of(() => AssertTrue(_Updater_PublishDownloadProgress()))
		AssertEqual("[WARNING] [Updater] The update download progress could not be shown: closed.`n", Log)
		Log := UpdaterLog_Of(() => AssertTrue(_Updater_FinishDownloadProgress(5, false)))
		AssertEqual("[WARNING] [Updater] The update download window could not be closed: closed.`n", Log)
		for Missing in ["Show", "Update", "Done", "Close"] {
			Partial := {Show: Raises, Update: Raises, Done: Raises, Close: Raises}
			Partial.DeleteProp(Missing)
			_UpdaterDownloadProgressPresenter := 0
			try Updater_ConfigureDownloadProgressPresenter(Partial)
			catch TypeError as Failure
				AssertContains(Failure.Message, "no " . Missing)
			AssertEqual(0, _UpdaterDownloadProgressPresenter)
		}
	}
}
Test("updater download: a broken progress window never stops the download", _TDCO_ProgressFailures)
