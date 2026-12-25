; tests/unit/updater/engine/test_download_failure.ahk

; ==============================================================================
; MODULE: Download Failure Report Tests
; DESCRIPTION:
; The one line the download worker leaves when it fails: what of it is
; believed, what the user is then told, and who may try again. The line comes
; from another process, so anything unexpected in it makes the failure an
; ordinary download failure and nothing of it is shown or logged.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\install_state.ahk





; =============================
; =============================
; ======= 1/ The report =======
; =============================
; =============================

; The report the worker writes, with some fields replaced ("" leaves one out).
_TDFA_Report(Changes := Map()) {
	Fields := Map("schema_version", "1", "state", '"failed"', "operation", '"download"', "reason", '"download"', "receipt", "{}")
	for Name, Value in Changes
		Fields[Name] := Value
	Text := ""
	for Name, Value in Fields
		if Value != ""
			Text .= (Text == "" ? "" : ",") . '"' . Name . '":' . Value
	return "{" . Text . "}"
}

_TDFA_Parsed(Changes := Map()) => _Updater_ParseStagingFailure(_TDFA_Report(Changes))

_TDFA_Fields() {
	Whole := _TDFA_Parsed()
	AssertTrue(Whole["valid"])
	AssertEqual("download 0 0", Whole["reason"] . " " . Whole["cleanup_debt"].Length . " " . Whole["native_cleanup_debt"])
	for Reason in ["verify", "deadline"]
		AssertEqual(Reason, _TDFA_Parsed(Map("reason", '"' . Reason . '"'))["reason"])
	Wrong := [["schema_version", "2"], ["schema_version", "1.0"], ["schema_version", '"1"'], ["state", '"Failed"'], ["state", "[]"],
		["operation", '"Download"'], ["operation", "7"], ["reason", '"Verify"'], ["reason", '"other"'], ["reason", "{}"],
		["receipt", "[]"], ["receipt", "7"], ["surprise", "1"], ["RECEIPT", "{}"]]
	for Pair in Wrong {
		Refused := _TDFA_Parsed(Map(Pair[1], Pair[2]))
		AssertFalse(Refused["valid"], Pair[1] . " " . Pair[2])
		AssertEqual("download", Refused["reason"], "a report nobody understands is a failed download")
		AssertEqual(0, Refused["receipt"].Count + Refused["cleanup_debt"].Length + Refused["native_cleanup_debt"])
	}
	for Name in ["schema_version", "state", "operation", "reason", "receipt"]
		AssertFalse(_TDFA_Parsed(Map(Name, ""))["valid"], "a report without its " . Name)
	for Text in [7, "", "ERR:disk", "[]", "{", "7", '"text"', "null", "[7]"]
		AssertFalse(_Updater_ParseStagingFailure(Text)["valid"])
	Long := _TDFA_Report()
	Padded := (Length) => Long . StrReplace(Format("{:0" . (Length - StrLen(Long)) . "}", 0), "0", " ")
	AssertTrue(_Updater_ParseStagingFailure(Padded(4096))["valid"])
	AssertFalse(_Updater_ParseStagingFailure(Padded(4097))["valid"], "a longer line is not read")
}
Test("updater download failure: only the exact report of the worker is believed", _TDFA_Fields)

_TDFA_Debts() {
	Flag := (Value) => _TDFA_Parsed(Map("native_cleanup_debt", Value))
	AssertTrue(Flag("true")["native_cleanup_debt"])
	AssertTrue(Flag("false")["valid"] && !Flag("false")["native_cleanup_debt"])
	for Value in ["1", "0", '"true"', "null", "[]"]
		AssertFalse(Flag(Value)["valid"], "a flag is true or false: " . Value)
	Spaced := ' { "schema_version" : 1 , "state" : "failed" , "operation" : "download" , "reason" : "download" , "receipt" : { } , "native_cleanup_debt" : true } '
	AssertTrue(_Updater_ParseStagingFailure(Spaced)["native_cleanup_debt"], "blanks do not matter")
	Twice := StrReplace(_TDFA_Report(), "{}", '{},"reason":"verify"')
	AssertFalse(_Updater_ParseStagingFailure(Twice)["valid"], "a field written twice is refused")
	Debt := (Text) => _TDFA_Parsed(Map("cleanup_debt", Text))
	One := '{"resource":"output","receipt":{}}'
	AssertEqual("output", Debt("[" . One . "]")["cleanup_debt"][1]["resource"])
	Seven := "", Names := ["request", "output", "input", "response", "staged_executable", "swap_worker", "staging_directory"]
	for Name in Names
		Seven .= (A_Index > 1 ? "," : "") . StrReplace(One, "output", Name)
	All := Debt("[" . Seven . "]")
	AssertEqual(7, All["cleanup_debt"].Length)
	AssertEqual("staging_directory", All["cleanup_debt"][7]["resource"])
	for Text in ["[" . Seven . "," . One . "]", "7", "-1", "[7]", '[{"resource":"output"}]', '[{"resource":"other","receipt":{}}]',
		'[{"resource":"Output","receipt":{}}]', '[{"resource":7,"receipt":{}}]', '[{"resource":"output","receipt":7}]',
		'[{"resource":"output","receipt":{},"more":1}]', '[{"receipt":{},"more":1}]']
		AssertFalse(Debt(Text)["valid"], "debt " . A_Index)
}
Test("updater download failure: what could not be cleaned up is listed exactly", _TDFA_Debts)

; A receipt holds only what the shared contract names.
_TDFA_Receipts() {
	_UMF_WithContract(Check)
	Check(Contract) {
		Admit(Receipt) => _Updater_AdmitStagingReceipt(Receipt, Contract)
		Good := Admit(Map("backend", "dotnet", "stage", "http", "http_status", 407))
		AssertEqual("dotnet http 407 3", Good["backend"] . " " . Good["stage"] . " " . Good["http_status"] . " " . Good.Count)
		AssertEqual(0, Admit("text"))
		AssertEqual(0, Admit(Map("private_url", "x")), "an unnamed field")
		AssertEqual(0, Admit(Map("http_status", "407 ")), "a value of another kind")
		Fake := {Policy: Map("fields", Map())}
		Many := Map()
		loop 17
			Many["f" . A_Index] := 1, Fake.Policy["fields"]["f" . A_Index] := Contract.Policy["fields"]["http_status"]
		AssertEqual(0, _Updater_AdmitStagingReceipt(Many, Fake), "a receipt of more than sixteen fields")
		Many.Delete("f1")
		for Name in Many
			Many[Name] := 407
		AssertEqual(16, _Updater_AdmitStagingReceipt(Many, Fake).Count)
		AssertEqual(0, _Updater_AdmitStagingReceipt(Map("backend", "dotnet"), 0).Count, "without the contract nothing is kept")
		Texts := {Policy: Map("fields", Map("note", Map("type", "string")))}
		UpdaterDoubles_With([[_ManagedNetwork_Scalar, (*) => true]], Lengths)
		Lengths() {
			AssertEqual(1, _Updater_AdmitStagingReceipt(Map("note", Format("{:0128}", 0)), Texts).Count)
			AssertEqual(0, _Updater_AdmitStagingReceipt(Map("note", Format("{:0129}", 0)), Texts), "a long text is no receipt")
			AssertEqual(1, _Updater_AdmitStagingReceipt(Map("note", 12), Texts).Count)
		}
	}
}
Test("updater download failure: a receipt keeps only what the contract names", _TDFA_Receipts)





; ===================================
; ===================================
; ======= 2/ Telling the user =======
; ===================================
; ===================================

; The outcome of a failed worker: what was shown, with a presenter that answers.
_TDFA_Publish(Install, Failure, Presented := unset, WithOwner := true) {
	global _UpdaterManagedFailurePresenter, _UpdaterManagedFailureOwner
	Install.Boxes := [], Install.Phases := [], Install.Presented := 0
	Request := _Updater_NewRequestContext("manual", false)
	Reservation := _Updater_TryReserveDownloadTransaction(Request, false)
	AssertTrue(Reservation.Reserved)
	Observation := _Updater_CaptureInstallObservation()
	Owner := WithOwner ? _Updater_NewManagedFailureOwner(UpdaterInstall_Release(), Request, "u", "d", Reservation.Epoch, Observation) : 0
	Present(Given, By) {
		Install.Presented += 1
		AssertTrue(Given == Failure && By == Owner)
		return Presented is Func ? Presented() : Presented
	}
	_UpdaterManagedFailurePresenter := IsSet(Presented) ? Present : 0
	Install.Log := UpdaterLog_Of(() => Install.Result := _Updater_PublishManagedFailure(Failure, Owner, Reservation.Epoch, "v9.9.9", Observation))
	Install.Owner := Owner
	return Install.Boxes.Length ? Install.Boxes[1] : Install.Phases.Length ? Install.Phases[1] : ""
}

_TDFA_Told() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterManagedFailureOwner, _UpdaterDownloadInProgress
		Download := _TDFA_Parsed(), Verify := _TDFA_Parsed(Map("reason", '"verify"'))
		Box := t("updater.install_error_download") . "|Icon!"
		Named := StrReplace(t("changelog_window.install_error_verify"), "{tag}", "v9.9.9") . "|Icon!"
		AssertEqual(Box, _TDFA_Publish(Install, Download))
		AssertEqual("", Install.Log)
		AssertFalse(_UpdaterDownloadInProgress)
		AssertTrue(_UpdaterManagedFailureOwner == Install.Owner && Install.Owner["terminal"], "the same install may be tried again")
		AssertTrue(Install.Owner["failure"] == Download)
		AssertEqual(Box, _TDFA_Publish(Install, Download, , false), "an install without a retry is told too")
		AssertEqual("", _TDFA_Publish(Install, Download, true), "the failure window replaces the box")
		AssertEqual(1, Install.Presented)
		AssertEqual(Box, _TDFA_Publish(Install, Download, false), "a window that could not open leaves the box")
		Raises() {
			throw Error("no window")
		}
		AssertEqual(Box, _TDFA_Publish(Install, Download, Raises))
		AssertEqual(Named, _TDFA_Publish(Install, Verify, true), "a refused digest names the integrity check")
		AssertEqual(0, Install.Presented, "and is not a network failure")
		Overtake() {
			global _UpdaterInstallObserverEpoch
			_UpdaterInstallObserverEpoch += 1
			return false
		}
		AssertEqual("", _TDFA_Publish(Install, Download, Overtake), "another install started meanwhile: nothing more is told")
		Install.Follow()
		AssertEqual("failed|changelog_window.install_error_download", _TDFA_Publish(Install, Download, true))
		AssertEqual(0, Install.Presented, "the Versions window tells it alone")
		Install.Follow()
		AssertEqual("failed|changelog_window.install_error_verify", _TDFA_Publish(Install, Verify))
		Debts := _TDFA_Parsed(Map("native_cleanup_debt", "true", "cleanup_debt", '[{"resource":"output","receipt":{}}]'))
		_TDFA_Publish(Install, Debts)
		AssertContains(Install.Log, "[WARNING] [Updater] Staging reported native resolver retirement debt; its owned process tree has physically retired.`n")
		AssertContains(Install.Log, "[WARNING] [Updater] Staging reported 1 cleanup refusal(s); its process tree has physically retired.`n")
	}
}
Test("updater download failure: the failure is told once, in the right place", _TDFA_Told)

; Nothing is told for an update that is no longer the current one.
_TDFA_Overtaken() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterSelfUpdateEpoch, _UpdaterPauseGeneration, _UpdaterInstallObserverEpoch
		Download := _TDFA_Parsed()
		Real(Args*) {
			_Updater_EndDownloadTransaction.DeleteProp("Call")
			return _Updater_EndDownloadTransaction(Args*)
		}
		After(Change) => UpdaterDoubles_With([[_Updater_EndDownloadTransaction, (Args*) => (Done := Real(Args*), Change(), Done)]],
			() => _TDFA_Publish(Install, Download))
		AssertEqual("", After(() => _UpdaterSelfUpdateEpoch += 1))
		AssertEqual(false, Install.Result)
		AssertFalse(Install.Owner["terminal"], "an overtaken install cannot be tried again")
		AssertEqual("", After(() => _UpdaterPauseGeneration += 1), "a pause ends the consent to retry")
		AssertEqual(false, Install.Result)
		AssertEqual("", After(() => _UpdaterInstallObserverEpoch += 1))
		AssertEqual(false, Install.Result)
		AssertEqual("", UpdaterDoubles_With([[_Updater_EndDownloadTransaction, (*) => false]], () => _TDFA_Publish(Install, Download)))
		AssertEqual(false, Install.Result)
	}
}
Test("updater download failure: an overtaken download tells nothing", _TDFA_Overtaken)





; ===============================
; ===============================
; ======= 3/ Trying again =======
; ===============================
; ===============================

_TDFA_Retry() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterManagedFailureOwner, BUNDLE_RELEASE_ASSET
		Had := IsSet(BUNDLE_RELEASE_ASSET), Saved := Had ? BUNDLE_RELEASE_ASSET : ""
		BUNDLE_RELEASE_ASSET := _Updater_ReleaseAssetName()
		try {
			Release := UpdaterInstall_Release()
			Asset := _Updater_FindAsset(Release.RawJson, BUNDLE_RELEASE_ASSET, "v9.9.9")
			Failed(Url, Digest) {
				_TDFA_Publish(Install, _TDFA_Parsed())
				Install.Owner["asset_url"] := Url, Install.Owner["digest"] := Digest
				return Install.Owner
			}
			AssertFalse(_Updater_RetryManagedFailure(Failed("https://example.invalid/x", Asset.Digest)), "another address")
			AssertFalse(_Updater_RetryManagedFailure(Failed(Asset.Url, "00")), "another digest")
			AssertFalse(_Updater_RetryManagedFailure(0))
			AssertEqual(0, Install.Workers.Length)
			Owner := Failed(Asset.Url, Asset.Digest)
			AssertTrue(_Updater_RetryManagedFailure(Owner))
			AssertEqual(1, Install.Workers.Length, "the same release is downloaded again")
			AssertTrue(Owner["retired"], "one failure is tried again once")
			AssertFalse(_Updater_RetryManagedFailure(Owner))
			_Updater_CancelSelfUpdateTransaction("test", false)
			Seen := []
			AssertTrue(_Updater_RetryManagedFailure(Failed(Asset.Url, Asset.Digest), (Phase, *) => Seen.Push(Phase)))
			_Updater_CancelSelfUpdateTransaction("test", false)
			AssertEqual("failed", Seen[1], "the window that asked follows the new try")
		} finally
			BUNDLE_RELEASE_ASSET := Had ? Saved : unset
	}
}
Test("updater download failure: the same verified release can be tried again once", _TDFA_Retry)

_TDFA_Owners() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterManagedFailureOwner, _UpdaterManagedFailureRetireFn, _UpdaterDownloadWorker
		Request := _Updater_NewRequestContext("manual", false)
		for Release in ["v9.9.9", {}, {Tag: "v"}, {RawJson: "{}"}, {Tag: 7, RawJson: "{}"}, {Tag: "v", RawJson: 7}]
			AssertEqual(0, _Updater_NewManagedFailureOwner(Release, Request, "u", "d", 1), "release " . A_Index)
		AssertEqual(0, _Updater_NewManagedFailureOwner(UpdaterInstall_Release(), {}, "u", "d", 1))
		_TDFA_Publish(Install, _TDFA_Parsed())
		Owner := Install.Owner, Same := UpdaterInstall_Release()
		AssertTrue(_Updater_GetManagedFailureOwnerFor(Owner["request"], Same) == Owner)
		AssertEqual(0, _Updater_GetManagedFailureOwnerFor(Owner["request"], {Tag: "V9.9.9", RawJson: Same.RawJson}))
		AssertEqual(0, _Updater_GetManagedFailureOwnerFor(Owner["request"], {Tag: "v9.9.9", RawJson: StrUpper(Same.RawJson)}))
		AssertEqual(0, _Updater_GetManagedFailureOwnerFor(Owner["request"], "v9.9.9"))
		_UpdaterDownloadWorker := {terminate: (*) => true}
		AssertFalse(_Updater_ManagedFailureOwnerIsCurrent(Owner), "a running download cannot be tried again")
		_UpdaterDownloadWorker := 0
		Told := []
		_UpdaterManagedFailureRetireFn := (Which) => Told.Push(Which)
		AssertTrue(_Updater_RetireManagedFailure())
		AssertEqual(0, _UpdaterManagedFailureOwner)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while Told.Length == 0 && A_TickCount < Deadline
			Sleep(10)
		AssertTrue(Told[1] == Owner, "the failure window learns that its retry is gone")
		Armed := 0
		UpdaterDoubles_With([[TimerSetCallback, (*) => Armed += 1]], () => AssertTrue(_Updater_RetireManagedFailure()))
		AssertEqual(0, Armed, "nothing to retire, nobody to tell")
		Raises(*) {
			throw TypeError("closed")
		}
		_UpdaterManagedFailureRetireFn := Raises
		Log := UpdaterLog_Of(() => _Updater_DispatchManagedFailureRetirement(Owner))
		AssertEqual("[WARNING] [Updater] Managed failure retirement callback raised TypeError; the old owner remains revoked.`n", Log)
	}
}
Test("updater download failure: a retry belongs to its exact release and request", _TDFA_Owners)

_TDFA_Configure() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterManagedFailureContract, _UpdaterManagedFailurePresenter, _UpdaterManagedFailureRetireFn
		Contract := {Classify: (*) => 0, Actions: (*) => 0}, Presenter := (*) => true, Retire := (*) => 0
		for Pair in [[{Actions: (*) => 0}, Presenter], [{Classify: (*) => 0}, Presenter], [Contract, 0]]
			AssertThrows(Updater_ConfigureManagedFailurePresenter.Bind(Pair*), "an incomplete failure window is refused at the start")
		AssertEqual(0, _UpdaterManagedFailureContract)
		Updater_ConfigureManagedFailurePresenter(Contract, Presenter, Retire)
		AssertTrue(_UpdaterManagedFailureContract == Contract && _UpdaterManagedFailurePresenter == Presenter
			&& _UpdaterManagedFailureRetireFn == Retire)
		try Updater_ConfigureManagedFailurePresenter(Contract, 0)
		catch TypeError as Failure
			AssertContains(Failure.Message, "failure presenter")
	}
}
Test("updater download failure: the failure window is configured whole", _TDFA_Configure)
