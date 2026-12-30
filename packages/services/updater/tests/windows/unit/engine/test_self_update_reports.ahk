; tests/unit/updater/engine/test_self_update_reports.ahk

; ==============================================================================
; MODULE: Install Report Step Tests
; DESCRIPTION:
; What the end of a failed download and the reservation of the next one answer
; their caller, and what the log says of each. A step that says it told the user
; when nobody was told would leave an update that failed without a word.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/install_state.ahk
#Include %A_LineFile%\..\test_download_failure.ahk

; Ends one reserved download with a failure, and says what the step answered.
; @param Reason {String} "download" or "verify".
; @param Before {Func} Runs once the download is over, before anything is told.
_TSUP_Ended(Install, Reason := "download", Before := () => 0) {
	Request := _Updater_NewRequestContext("manual", false)
	Epoch := _Updater_TryReserveDownloadTransaction(Request, false).Epoch
	Observation := _Updater_CaptureInstallObservation()
	Owner := _Updater_NewManagedFailureOwner(UpdaterInstall_Release(), Request, "u", "d", Epoch, Observation)
	Finish(Arguments*) {
		_Updater_EndDownloadTransaction.DeleteProp("Call")
		Done := _Updater_EndDownloadTransaction(Arguments*)
		Before()
		return Done
	}
	Answer := "unset"
	UpdaterLog_Of(() => UpdaterDoubles_With([[_Updater_EndDownloadTransaction, Finish]],
		() => Answer := _Updater_PublishManagedFailure(_TDFA_Parsed(Map("reason", '"' . Reason . '"')), Owner, Epoch, "v9.9.9", Observation)))
	return Answer
}

_TSUP_Answers() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterSelfUpdateEpoch, _UpdaterInstallObserverEpoch, _UpdaterManagedFailurePresenter
		AssertEqual(true, _TSUP_Ended(Install), "a box was shown")
		AssertEqual(1, Install.Boxes.Length)
		_UpdaterManagedFailurePresenter := (*) => true
		AssertEqual(true, _TSUP_Ended(Install), "the failure window was shown")
		Install.Follow()
		AssertEqual(true, _TSUP_Ended(Install, "verify"), "the window that asked was told")
		AssertEqual("1 1", Install.Boxes.Length . " " . Install.Phases.Length)
		AssertEqual(false, _TSUP_Ended(Install, , () => _UpdaterSelfUpdateEpoch += 1), "another update has begun")
		AssertEqual(false, _TSUP_Ended(Install, , () => _UpdaterInstallObserverEpoch += 1), "another window follows")
		Request := _Updater_NewRequestContext("manual", false)
		AssertEqual(false, UpdaterDoubles_With([[_Updater_EndDownloadTransaction, (*) => false]],
			() => _Updater_PublishManagedFailure(_TDFA_Parsed(), 0, 1, "v9.9.9", _Updater_CaptureInstallObservation())), "the download is not over")
		AssertEqual("1 1", Install.Boxes.Length . " " . Install.Phases.Length, "nobody was told of those")
	}
}
Test("updater report: the end of a failed download says whether it was told", _TSUP_Answers)

; The report says true and false in one spelling, under one name.
_TSUP_Spelled() {
	for Pair in [["native_cleanup_debt", "TRUE"], ["native_cleanup_debt", "False"], ["NATIVE_CLEANUP_DEBT", "true"]]
		AssertEqual(0, _TDFA_Parsed(Map(Pair[1], Pair[2]))["valid"], Pair[1] . " " . Pair[2] . " is not understood")
}
Test("updater report: a report in another spelling is not believed", _TSUP_Spelled)

_TSUP_Retired() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterManagedFailureOwner
		Owner := _UpdaterManagedFailureOwner := Map("retired", false), Armed := []
		Retire(Expected*) => UpdaterDoubles_With([[TimerSetCallback, (Fn, Period) => Armed.Push(Period)]], () => _Updater_RetireManagedFailure(Expected*))
		AssertEqual(false, Retire(Map()), "another failure's retry is not withdrawn")
		AssertEqual(true, Retire())
		AssertEqual(0, _UpdaterManagedFailureOwner, "nothing is left to try again")
		AssertEqual("1 -1", Armed.Length . " " . Armed[1], "its window is told once, right after")
		AssertEqual(true, Owner["retired"])
		AssertEqual(true, Retire())
		AssertEqual(1, Armed.Length, "without a failure nobody is told")
	}
}
Test("updater report: a withdrawn retry is told to its window once", _TSUP_Retired)

_TSUP_Reservations() {
	UpdaterInstall_With(Check)
	Check(Install) {
		Request := _Updater_NewRequestContext("manual", false), Given := 0
		Begin(Paused := false, Asked := Request) => UpdaterLog_Of(() => Given := _Updater_BeginDownloadTransaction(Asked, Paused, "v9.9.9", "address"))
		Start := "[START] [Updater] Downloading update 'v9.9.9' from address…`n"
		Refusal := Begin(true, _Updater_NewRequestContext("background", false))
		AssertEqual(1, InStr(Refusal, Start . "[WARNING] [Updater] Download start "), Refusal)
		AssertContains(Refusal, "before reservation because request policy changed.")
		AssertEqual("0 0", Given.Reserved . " " . Given.Epoch, "a refused download has no number")
		AssertEqual(Start, Begin(), "a reserved one is not said to be refused")
		AssertEqual(1, Given.Reserved)
		AssertTrue(_Updater_EndDownloadTransaction(Given.Epoch))
		Silent := {Reserved: false, ShouldDrop: false, RecoveryBusy: false, DuplicateDownload: false, RetryStale: false, Epoch: 0}
		Log := UpdaterDoubles_With([[_Updater_TryReserveDownloadTransaction, (*) => Silent]], Begin)
		AssertEqual(Start . "[ERROR] [Updater] Download reservation returned no terminal classification after START.`n", Log)
		AssertTrue(Given == Silent)
	}
}
Test("updater report: a download is reserved or the log says why not", _TSUP_Reservations)
