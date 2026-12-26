; tests/unit/updater/engine/test_install_interruptions.ahk

; ==============================================================================
; MODULE: Interrupted Install Tests
; DESCRIPTION:
; An install is prepared while the rest of the driver goes on: a cancellation, a
; pause or another install may come between any two steps. The interrupted one
; then starts nothing, touches nothing of the next one and is told at most once.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_download_completion.ahk
#Include %A_LineFile%\..\test_install_admission.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\chosen_install.ahk

; Runs Fn, and Action once in the first gap between two critical sections where
; When() holds, as a waiting thread would.
_TIIN_Between(When, Action, Fn) {
	Native := Func.Prototype.Call
	Done := false
	Leave(This, Asked) {
		Before := Native.Call(This, Asked)
		if Asked != "On" && !Done && When.Call() {
			Done := true
			Action.Call()
		}
		return Before
	}
	Critical.DefineProp("Call", {Call: Leave})
	try Fn.Call()
	finally Critical.DeleteProp("Call")
	AssertTrue(Done, "the gap was never met")
}

; Cancels the install under way and lets another one begin.
; @returns {Object} What the next one owns.
_TIIN_Next() {
	global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterDownloadWorker
	_Updater_CancelSelfUpdateTransaction("test cancel", false)
	_UpdaterDownloadInProgress := true
	_UpdaterDownloadArtifacts := {InstallObservation: {Observer: 0, Epoch: 0}}
	_UpdaterDownloadWorker := {terminate: (*) => true}
	return {Files: _UpdaterDownloadArtifacts, Worker: _UpdaterDownloadWorker}
}

; Expects the next install as it began, and ends it.
_TIIN_Untouched(Next, Message) {
	global _UpdaterDownloadArtifacts, _UpdaterDownloadWorker, _UpdaterDownloadInProgress
	AssertTrue(_UpdaterDownloadInProgress && _UpdaterDownloadArtifacts == Next.Files && _UpdaterDownloadWorker == Next.Worker, Message)
	AssertEqual(1, ObjOwnPropCount(Next.Files), Message)
	_Updater_CancelSelfUpdateTransaction("test end", false)
	_TDCO_Free(Message)
}

_TIIN_Preparation() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadWorker
		Next := 0
		Overtaken(Message, Doubles) {
			UpdaterDoubles_With(Doubles, () => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()), Message))
			AssertEqual(false, Install.Result, Message)
			_TIIN_Untouched(Next, Message)
		}
		Overtaken("before its files are made", [[_Updater_NewManagedFailureOwner, (*) => (Next := _TIIN_Next(), 0)]])
		Attach := _UpdaterCurlCaptureLedger.Prototype.GetOwnPropDesc("Attach")
		_UpdaterCurlCaptureLedger.Prototype.DefineProp("Attach", {Call: (This, Worker) => ((Attach.Call)(This, Worker), Next := _TIIN_Next())})
		try
			Overtaken("once its worker is known", [])
		finally
			_UpdaterCurlCaptureLedger.Prototype.DefineProp("Attach", Attach)
		Refuses(Args*) {
			Worker := UpdaterInstall_Spawn(Install, Args*)
			Worker.start := (This) => (Next := _TIIN_Next(), false)
			return Worker
		}
		Overtaken("while its worker starts", [[ProxyOverride_SpawnWorker, Refuses]])
		for Worker in Install.Workers
			AssertEqual(0, Worker.Started, "an overtaken worker never runs")
	}
}
Test("updater interruptions: a canceled preparation leaves the next install alone", _TIIN_Preparation)

_TIIN_BeforeStart() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadWorker
		; As the real one, a worker already ended refuses its start.
		Made(Args*) {
			Worker := UpdaterInstall_Spawn(Install, Args*)
			Worker.start := (This) => This.Ended == 0 && (This.Started += 1, true)
			return Worker
		}
		UpdaterDoubles_With([[ProxyOverride_SpawnWorker, Made]], () => _TIIN_Between(() => IsObject(_UpdaterDownloadWorker),
			() => _Updater_CancelSelfUpdateTransaction("test", false), () => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()))))
		AssertEqual(1, Install.Workers.Length)
		AssertTrue(Install.Workers[1].Ended > 0)
		AssertEqual(0, Install.Workers[1].Started, "a worker already ended does not start")
		_TDCO_Free("a cancellation just before the start")
	}
}
Test("updater interruptions: a cancellation just before the start wins", _TIIN_BeforeStart)

; The files cannot be removed while they are being made: they go right after.
_TIIN_WhileMade() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadArtifacts, _UpdaterCurlCaptureDebt
		Snapshot := _UpdaterCurlCaptureLedger.Prototype.GetOwnPropDesc("Snapshot")
		Cancelled := 0
		Interrupted(This, Handle) {
			if This.Acquiring && !Cancelled {
				Cancelled := 1
				_Updater_CancelSelfUpdateTransaction("test", false)
				AssertEqual(1, _UpdaterCurlCaptureDebt.Count, "nothing may start meanwhile")
			}
			return (Snapshot.Call)(This, Handle)
		}
		_UpdaterCurlCaptureLedger.Prototype.DefineProp("Snapshot", {Call: Interrupted})
		try
			AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()))
		finally
			_UpdaterCurlCaptureLedger.Prototype.DefineProp("Snapshot", Snapshot)
		AssertEqual(1, Cancelled)
		_TDCO_Free("a cancellation while the files are made")
	}
}
Test("updater interruptions: files made for a canceled install go at once", _TIIN_WhileMade)

_TIIN_Started() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadArtifacts, _UpdaterDownloadProgressPresenter, _UpdaterDownloadWorker
		ChosenInstall_Undivided(() => _TDCO_Started(Install))
		Capture := _UpdaterDownloadArtifacts.CurlCapture, State := Map()
		Install.Workers[1].OnAdopt.Call(State, Map("Assigned", true))
		AssertEqual(ObjPtr(State), ObjPtr(Capture.NativeState), "the download is read from the process that runs")
		Capture.DefineProp("ObserveBody", {Call: (This, Worker, Size) => Size // 2})
		AssertTrue(_Updater_PublishDownloadProgress())
		AssertEqual("show:v9.9.9,update:50", _TDCO_LastWindow(), "half of the signed size is half of the download")
		_Updater_CancelSelfUpdateTransaction("test", false)
		Tiny := {Url: "https://example.invalid/x", Digest: "", Size: 1}
		UpdaterDoubles_With([[_Updater_FindAsset, (*) => Tiny], [AssetSignature_AllowsInstall, (*) => true]], () => _TIAD_Try(Install, UpdaterInstall_Release()))
		AssertEqual(true, Install.Result, "any size above zero can be followed")
		_Updater_CancelSelfUpdateTransaction("test", false)
		Install.Starts := false
		AssertEqual("failed|changelog_window.install_error_download", _TIAD_Try(Install, UpdaterInstall_Release(), true))
		_TDCO_Free("a worker that does not start")
	}
}
Test("updater interruptions: a started download is followed from its own process", _TIIN_Started)





; ====================================
; ====================================
; ======= 2/ The reservation =========
; ====================================
; ====================================

_TIIN_Reserved() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadRetirement
		_TIAD_Try(Install, UpdaterInstall_Release())
		AssertFalse(InStr(Install.Log, "[WARNING] [Updater] Download "), "an install that starts is not said to be refused")
		_Updater_CancelSelfUpdateTransaction("test", false)
		Other := Map("terminal", true)
		Refused(Words, Owner := 0) {
			Install.Boxes := [], Install.Result := 0
			Log := UpdaterLog_Of(() => Install.Result := Updater_DownloadAndInstall(UpdaterInstall_Release(), , , , , Owner))
			AssertEqual(false, Install.Result, Words)
			AssertContains(Log, "[WARNING] [Updater] " . Words)
			AssertEqual(0, Install.Boxes.Length, Words)
		}
		Refused("Download retry cancelled because its exact terminal owner changed.", Other)
		Overtake(*) {
			global _UpdaterChannelEpoch
			_UpdaterChannelEpoch += 1
		}
		UpdaterDoubles_With([[LoggerStart, Overtake]],
			() => Refused("Download start cancelled before reservation because request policy changed."))
		_UpdaterDownloadRetirement := {}
		Refused("Download reservation lost to a concurrent install request.")
		_UpdaterDownloadRetirement := 0
		Raises(*) {
			throw Error("no memory")
		}
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[_Updater_TryReserveDownloadTransaction, Raises]],
			() => AssertThrows(() => Updater_DownloadAndInstall(UpdaterInstall_Release()))))
		AssertContains(Log, "[ERROR] [Updater] Download reservation failed after START: no memory.")
		AssertEqual(1, Install.Workers.Length)
	}
}
Test("updater interruptions: an install that is not reserved says why", _TIIN_Reserved)

; A pause while the release is being checked: the click is answered for.
_TIIN_PausedPreparation() {
	UpdaterInstall_With(Check)
	Check(Install) {
		Said := []
		Notify(Message, Options) => (Said.Push(Message . "|" . Options["level"]), true)
		Paused(*) {
			global _UpdaterPauseGeneration
			_UpdaterPauseGeneration += 1
			return true
		}
		UpdaterDoubles_With([[AssetSignature_AllowsInstall, Paused]],
			() => AssertEqual(false, Updater_DownloadAndInstall(UpdaterInstall_Release(), , , 0, Notify)))
		AssertEqual(1, Said.Length, "the user learns that the pause stopped the install")
		AssertEqual(t("script_control.paused") . "|warning", Said[1])
		AssertEqual(0, Install.Workers.Length)
	}
}
Test("updater interruptions: an install stopped by a pause during its checks is told", _TIIN_PausedPreparation)
