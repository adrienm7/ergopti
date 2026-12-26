; tests/unit/updater/engine/test_self_update_install.ahk

; ==============================================================================
; MODULE: Install Guard Tests
; DESCRIPTION:
; The checks repeated between two steps of an install. Each one is met here on its
; own, with the others out of the way: an install overtaken between two steps
; starts no process, checks no signature and replaces nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\swap_process.ahk
#Include %A_LineFile%\..\test_install_admission.ahk
#Include %A_LineFile%\..\test_download_completion.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\chosen_install.ahk

; Lets the real function answer, then runs After with its answer.
_TSUI_Then(Function, After) {
	Real(Arguments*) {
		Function.DeleteProp("Call")
		Answer := Function(Arguments*)
		After(Answer)
		return Answer
	}
	return [Function, Real]
}

_TSUI_Cancel(*) => _Updater_CancelSelfUpdateTransaction("test cancel", false)





; ====================================
; ====================================
; ======= 1/ Before the worker =======
; ====================================
; ====================================

_TSUI_Reserved() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadInProgress
		; The reservation succeeds, then says one thing more.
		Refused(Name, Value, Message) {
			UpdaterDoubles_With([_TSUI_Then(_Updater_TryReserveDownloadTransaction, (Outcome) => Outcome.%Name% := Value),
				[_Updater_BeginDownloadTransaction, (Request, Paused, Tag, Url, Owner, Seen) => _Updater_TryReserveDownloadTransaction(Request, Paused, Owner, Seen)]],
				() => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()), Message))
			AssertEqual(false, Install.Result, Message)
			AssertEqual(0, Install.Workers.Length, Message)
			_TSUI_Cancel()
		}
		Refused("RetryStale", true, "a retry that is not the user's any more starts nothing")
		Refused("Reserved", false, "an install that is not reserved starts nothing")
		AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()))
		AssertEqual(1, Install.Workers.Length, "the next one starts")
	}
}
Test("updater guard: an install without its reservation starts nothing", _TSUI_Reserved)

_TSUI_Registered() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadInProgress
		Started := 0
		Try_(Doubles) {
			Doubles.Push([_Updater_StartStagingWorker, (*) => Started += 1])
			UpdaterDoubles_With(Doubles, () => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release())))
			AssertEqual(false, Install.Result)
		}
		Try_([_TSUI_Then(_Updater_BeginDownloadTransaction, _TSUI_Cancel), [_Updater_RegisterDownloadArtifacts, (*) => true]])
		AssertEqual(0, Started, "a canceled install prepares no process")
		Try_([[_Updater_RegisterDownloadArtifacts, (*) => false]])
		AssertEqual(0, Started, "nor does one whose files are not its own")
		_TDCO_Free("an install without its files")
	}
}
Test("updater guard: an install without its files is over", _TSUI_Registered)

_TSUI_Signature() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterChannelEpoch
		Checked := 0
		UpdaterDoubles_With([_TSUI_Then(_Updater_FindAsset, (*) => _UpdaterChannelEpoch += 1),
			[AssetSignature_AllowsInstall, (*) => (Checked += 1, true)]], () => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release())))
		AssertEqual("0 0 0", Install.Result . " " . Checked . " " . Install.Workers.Length, "a release of the former channel is not even checked")
	}
}
Test("updater guard: a release of another channel is not checked", _TSUI_Signature)

_TSUI_Prepared() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadArtifacts
		Allocated := 0
		Acquire := _UpdaterCurlCaptureLedger.Prototype.GetOwnPropDesc("Acquire")
		_UpdaterCurlCaptureLedger.Prototype.DefineProp("Acquire", {Call: (This, Parent) => ((Acquire.Call)(This, Parent), _TSUI_Cancel(), This)})
		try
			UpdaterDoubles_With([[_Updater_AcquireStagingArtifacts, (*) => (Allocated += 1, 0)]],
				() => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release())))
		finally
			_UpdaterCurlCaptureLedger.Prototype.DefineProp("Acquire", Acquire)
		AssertEqual(0, Allocated, "a canceled install makes no executable")
		UpdaterDoubles_With([_TSUI_Then(_Updater_BindCurlCaptureTransport, _TSUI_Cancel)], () => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release())))
		AssertEqual(0, Install.Workers.Length, "nor any process")
		_TDCO_Free("a canceled preparation")
		_TDCO_Started(Install)
		AssertEqual(6000000, _UpdaterDownloadArtifacts.AuthenticatedSize, "the progress is measured on the signed size")
		_TSUI_Cancel()
		UpdaterDoubles_With([[_Updater_FindAsset, (*) => {Url: "address", Digest: "", Size: 1}], [AssetSignature_AllowsInstall, (*) => true]],
			() => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release())))
		AssertEqual(true, Install.Result, "a signed size is any number of bytes")
	}
}
Test("updater guard: an install canceled while it is prepared makes nothing", _TSUI_Prepared)

; Files being made cannot be removed at once: their maker does it as it ends.
_TSUI_WhileMade() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterCurlCaptureDebt
		Owed := "none"
		Snapshot := _UpdaterCurlCaptureLedger.Prototype.GetOwnPropDesc("Snapshot")
		Look(This, Handle) {
			if This.Acquiring && Owed == "none" {
				_TSUI_Cancel()
				Owed := _UpdaterCurlCaptureDebt.Count
			}
			return (Snapshot.Call)(This, Handle)
		}
		_UpdaterCurlCaptureLedger.Prototype.DefineProp("Snapshot", {Call: Look})
		try
			AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()))
		finally
			_UpdaterCurlCaptureLedger.Prototype.DefineProp("Snapshot", Snapshot)
		AssertEqual(1, Owed)
		_TDCO_Free("files made for a canceled install")
	}
}
Test("updater guard: files made for a canceled install go with it", _TSUI_WhileMade)

_TSUI_Started() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadArtifacts
		Worker := 0, State := Map()
		ChosenInstall_Undivided(() => Worker := _TDCO_Started(Install))
		Worker.OnAdopt.Call(State, Map("Assigned", true))
		AssertTrue(_UpdaterDownloadArtifacts.CurlCapture.NativeState == State, "the files belong to the process that writes them")
		_TSUI_Cancel()
		Install.Starts := false
		AssertEqual("failed|changelog_window.install_error_download", _TIAD_Try(Install, UpdaterInstall_Release(), true),
			"the window that asked learns that nothing is downloaded")
		_TDCO_Free("a worker that does not start")
	}
}
Test("updater guard: the files of a download belong to its process", _TSUI_Started)





; ===================================
; ===================================
; ======= 2/ After the worker =======
; ===================================
; ===================================

; The worker's last word, for a download that is over.
_TSUI_LateWord() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSelfUpdateEpoch, _UpdaterDownloadWorker, _UpdaterDownloadInProgress
		Worker := _TDCO_Started(Install)
		Old := _UpdaterSelfUpdateEpoch
		_TSUI_Cancel()
		Finished := 0
		Word() => UpdaterLog_Of(() => _Updater_PollDownloadAsync(0, "READY", "", "s", "n", "c", "v9.9.9", Old))
		; Each later step would let it through.
		UpdaterDoubles_With([[_Updater_EnforceDownloadDeadline, (*) => false], [_Updater_AdmitStagingCompletion, (*) => true],
			[_Updater_FinishDownloadProgress, (*) => Finished += 1]], () => AssertEqual("", Word()))
		AssertEqual("0 0", Finished . " " . Stand.Created, "an older download is not read any further")
		Worker := _TDCO_Started(Install)
		Overtaken(*) {
			_TSUI_Cancel()
			return false
		}
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[_Updater_EnforceDownloadDeadline, Overtaken],
			[_Updater_FinishDownloadProgress, (*) => Finished += 1]], () => Worker.OnDone.Call(0, "READY", "")))
		AssertFalse(InStr(Log, "[SUCCESS]"))
		AssertEqual(1, Finished, "the cancellation alone closed its window")
		Worker := _TDCO_Started(Install)
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[LoggerSuccess, _TSUI_Cancel]], () => Worker.OnDone.Call(0, "READY", "")))
		AssertFalse(InStr(Log, "Could not"), "a swap that nobody wants any more is not tried: " . Log)
		AssertEqual("0 0", Stand.Created . " " . Install.Boxes.Length)
		_TDCO_Free("a download canceled at its last word")
	}
}
Test("updater guard: the last word of a canceled download replaces nothing", _TSUI_LateWord)

_TSUI_Owned() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadArtifacts, _UpdaterDownloadInProgress, _UpdaterSelfUpdateEpoch, UPDATER_LAST_NOTIFIED_TAG
		_TDCO_Started(Install)
		Epoch := _UpdaterSelfUpdateEpoch
		AssertEqual("Error: Staged artifact ownership has already been published.", _PLCH_Refusal(() => _Updater_AcquireStagingArtifacts(Epoch)),
			"the files of one download are made once")
		AssertEqual(0, _Updater_AcquireStagingArtifacts(Epoch - 1))
		AssertEqual(0, _Updater_RetainVerifiedStagingArtifacts(Epoch - 1))
		UPDATER_LAST_NOTIFIED_TAG := "v9.9.9"
		AssertEqual(false, _Updater_ClearNotifiedTagForStaging(Epoch - 1), "an older download forgets nothing")
		AssertEqual("v9.9.9", UPDATER_LAST_NOTIFIED_TAG)
		AssertEqual(true, _Updater_ClearNotifiedTagForStaging(Epoch))
		AssertEqual("", UPDATER_LAST_NOTIFIED_TAG)
		_TSUI_Cancel()
		_UpdaterDownloadInProgress := true, _UpdaterDownloadArtifacts := {}
		AssertEqual(0, _Updater_RetainVerifiedStagingArtifacts(_UpdaterSelfUpdateEpoch), "a download without files has none to give")
		Allocate := _UpdaterStagedArtifactRetirement.Prototype.GetOwnPropDesc("AcquireExclusive")
		_UpdaterStagedArtifactRetirement.Prototype.DefineProp("AcquireExclusive", {Call: (*) => false})
		try
			AssertEqual(0, _Updater_AcquireStagingArtifacts(_UpdaterSelfUpdateEpoch), "files another program holds are nobody's")
		finally
			_UpdaterStagedArtifactRetirement.Prototype.DefineProp("AcquireExclusive", Allocate)
	}
}
Test("updater guard: the files of a download have one owner", _TSUI_Owned)

_TSUI_Canceled() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterExitIntent, _UpdaterExitInvocation, _UpdaterSelfUpdateEpoch, _UpdaterDownloadArtifacts, _UpdaterDownloadRequest
		_TDCO_Started(Install)
		_UpdaterExitIntent := Map("Owner", 0), _UpdaterExitInvocation := Map("Owner", 0)
		AssertEqual(true, _TSUI_Cancel())
		AssertEqual("0 0", _UpdaterExitIntent . " " . _UpdaterExitInvocation, "a canceled update asks for no exit")
		_TDCO_Started(Install)
		Asked := 0
		AssertEqual(false, _Updater_EnforceDownloadDeadline(0x7FFFFFFFFFFF, false, , (*) => (Asked += 1, false), _UpdaterSelfUpdateEpoch + 1))
		AssertEqual(0, Asked, "the deadline of another download cancels nothing")
		; A completion without its record of who asked is no pause.
		_UpdaterDownloadArtifacts.DeleteProp("InstallObservation")
		Told := 0
		UpdaterLog_Of(() => UpdaterDoubles_With([[_Updater_RequestMayPublish, (*) => (Told += 1, true)]],
			() => _Updater_PollDownloadAsync(0, "READY", "", "", "", "", "v9.9.9", _UpdaterSelfUpdateEpoch)))
		AssertEqual(0, Told, "no pause is announced")
		AssertEqual(0, _UpdaterDownloadRequest)
	}
}
Test("updater guard: a cancellation ends its own update and announces no pause", _TSUI_Canceled)

_TSUI_Progress() {
	_TUDP_With(Check)
	Check(Window) {
		global _UpdaterDownloadProgressPresenter, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		_UpdaterDownloadProgressPresenter := Window
		AssertEqual("Error: The update download progress window was configured twice", _PLCH_Refusal(() => Updater_ConfigureDownloadProgressPresenter(Window)))
		_UpdaterSelfUpdateEpoch := 5
		_Updater_ShowDownloadProgress("v9.9.9", 5)
		Capture := _UpdaterTestProgressCapture()
		Capture.Bytes := 500
		for Artifacts in [{CurlCapture: Capture}, {AuthenticatedSize: 1000}] {
			_UpdaterDownloadArtifacts := Artifacts
			AssertEqual("", UpdaterLog_Of(() => AssertEqual(false, _Updater_PublishDownloadProgress())), "a download not known whole yet is no failure")
		}
	}
}
Test("updater guard: a progress that cannot be known yet is not said to fail", _TSUI_Progress)
