; tests/unit/settings/engine/io/test_io_commit_reports.ahk

; ==============================================================================
; MODULE: What a refused commit reports
; DESCRIPTION:
; The sentence the log carries for each way a commit, its callbacks or a
; recovery step can fail, and the answers that must stay false.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A built commit of Plan on a private file; answers [result, log, path].
_TIOE_Commit(Plan, Writer := 0) {
	Path := _TIOC_File()
	Result := ""
	Log := _TIOC_Logged(() => Result := ConfigCommitBuilt(Path, "the case", (*) => Plan,
		Writer, _TIOC_Notify))
	return [Result, Log, Path]
}

; A plan refused before any write: it has no update batch.
_TIOE_Refused(Plan) {
	Outcome := _TIOE_Commit(Plan)
	AssertFalse(Outcome[1])
	FileDelete(Outcome[3])
	return Outcome[2]
}





; =====================================
; =====================================
; ======= 2/ Recovery callbacks =======
; =====================================
; =====================================

_TIOE_ThrowingRetainGetter() {
	global _TIOC_Notices
	Plan := { compensate: (*) => false }
	Plan.DefineProp("retain", { Get: _TIOC_Raise.Bind("retain getter") })
	Log := _TIOE_Refused(Plan)
	AssertContains(Log, "candidate plan inspection failed: retain getter")
	AssertEqual(1, _TIOC_Notices.Length, "the refusal still reaches the user")
}
Test("io reports: a plan whose retention cannot be read is refused, not raised", _TIOE_ThrowingRetainGetter)

_TIOE_RecoveryStepsAreNamed() {
	AssertContains(_TIOE_Refused({ compensate: (*) => false, retain: "no" }),
		"recovery retention callback is not callable")
	AssertContains(_TIOE_Refused({ compensate: (*) => false, retain: _TIOC_Raise.Bind("boom") }),
		"recovery retention raised an error: boom")
	AssertContains(_TIOE_Refused({ compensate: "no" }),
		"; pre-commit compensation callback is not callable")
	AssertContains(_TIOE_Refused({ compensate: _TIOC_Raise.Bind("boom") }),
		"candidate construction returned no update batch; pre-commit compensation raised an error: boom")
	AssertContains(_TIOE_Refused({ compensate: (*) => false }),
		"candidate construction returned no update batch; pre-commit compensation was refused or returned a malformed status")
	AssertContains(_TIOE_Refused({ compensate: (*) => false, retain: (*) => false }),
		"; recovery retention was refused")
}
Test("io reports: each failed recovery step is named in the log", _TIOE_RecoveryStepsAreNamed)

_TIOE_RollbackShapeIsNamed() {
	Outcome := _TIOE_Commit({ updates: _TIOC_Rows("v"), rollback_updates: "no" },
		_TIOC_Writer.Bind([true]))
	AssertFalse(Outcome[1])
	AssertContains(Outcome[2], "durable rollback updates must be an Array")
	FileDelete(Outcome[3])
}
Test("io reports: a malformed rollback batch is named", _TIOE_RollbackShapeIsNamed)

_TIOE_SecondFailureIsNamed() {
	Outcome := _TIOE_Commit({ updates: _TIOC_Rows("v"), finalize: (*) => false,
		publish_on_finalize_failure: true, publish: _TIOC_Raise.Bind("boom") },
		_TIOC_Writer.Bind([true]))
	AssertFalse(Outcome[1])
	AssertContains(Outcome[2], "authoritative live publication after finalization failure also failed: boom")
	FileDelete(Outcome[3])
}
Test("io reports: a publication failing after finalization is told apart", _TIOE_SecondFailureIsNamed)





; ===========================================
; ===========================================
; ======= 3/ Writer and noop refusals =======
; ===========================================
; ===========================================

_TIOE_RefusedNoopIsNotSuccess() {
	global _TIOC_Notices
	Outcome := _TIOE_Commit({ noop: true, admission: (*) => false })
	AssertFalse(Outcome[1], "a change nobody acknowledged is not saved")
	AssertEqual(1, _TIOC_Notices.Length)
	AssertContains(Outcome[2], "refused the built-plan noop acknowledgement")
	FileDelete(Outcome[3])
}
Test("io reports: a refused noop is reported as a failed save", _TIOE_RefusedNoopIsNotSuccess)

_TIOE_WriterFailure(Writer, Sentence) {
	Path := _TIOC_File()
	Log := _TIOC_Logged(() => AssertFalse(ConfigCommitUpdates(Path, _TIOC_Rows("v"), "the case",
		Writer, _TIOC_Notify)))
	AssertContains(Log, "Could not persist the case: " . Sentence . ".")
	FileDelete(Path)
}

_TIOE_WriterFailuresReadCleanly() {
	_TIOE_WriterFailure(_TIOC_Raise.Bind("disk"), "the configuration writer failed: disk")
	_TIOE_WriterFailure((*) => 0, "the configuration writer refused or returned a malformed status")
}
Test("io reports: a writer failure is one clean sentence", _TIOE_WriterFailuresReadCleanly)

_TIOE_UnadmittedSelectedFile() {
	global ConfigurationFile
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Path := _TIOC_File()
	try {
		ConfigurationFile := Path
		Log := _TIOC_Logged(() => AssertFalse(ConfigCommitUpdates(Path, _TIOC_Rows("v"), "the case",
			_TIOC_Writer.Bind([true]), _TIOC_Notify)))
		AssertContains(Log, "The native configuration source/schema refused the writer entry")
		AssertEqual("", _TIOC_Trace(), "the writer is never entered")
	} finally {
		ConfigurationFile := IsSet(Saved) ? Saved : unset
		FileDelete(Path)
	}
}
Test("io reports: a selected file the schema owner never admitted says so", _TIOE_UnadmittedSelectedFile)

_TIOE_UnknownPublicationRequest() {
	Caught := ""
	try _ConfigCommitOwned(0, "unused", 0, "", 0, 0, 0, 0, 0, false, 0, 0, 0, false, 0, "bogus")
	catch ValueError as Err
		Caught := Err.Message
	AssertContains(Caught, "Unknown native publication request")
}
Test("io reports: an unknown publication request is named", _TIOE_UnknownPublicationRequest)





; ==================================
; ==================================
; ======= 4/ Other sentences =======
; ==================================
; ==================================

_TIOE_DynamicBooleanAcceptsFalse() {
	Typed := _ConfigPrepareTypedUpdates([{ Section: "hotstrings.personal.mine", Key: "enabled", Value: 0 }])
	AssertTrue(Typed[1].Value is TOML_Bool, "switching a personal section off is a Boolean")
	AssertEqual(0, Typed[1].Value.Value)
}
Test("io reports: a runtime-discovered switch can be turned off", _TIOE_DynamicBooleanAcceptsFalse)

_TIOE_DeferredSaveIsNamed() {
	Prior := _ConfigFullSaveCoordinator()
	_ConfigFullSaveCoordinator(_TIOI_BootState.Clone())
	try {
		_ConfigFullSaveRequest(true, TestLongTemp() . "\io_reports_deferred.toml")
		Log := _TIOC_Logged(() => _ConfigReportDeferredFullSaveFailure((*) => 0))
		AssertContains(Log, "Could not fully persist the deferred full configuration save.")
	} finally _ConfigFullSaveCoordinator(Prior)
}
Test("io reports: a failed deferred save names itself", _TIOE_DeferredSaveIsNamed)

_TIOE_CategoryToggleIsNamed() {
	Log := _TIOC_Logged(() => AssertFalse(ToggleCategoryAllFeatures("Layout", true, (*) => false,
		(*) => 0, (*) => true)))
	AssertContains(Log, "Could not persist the 'Layout' category toggle: ")
}
Test("io reports: a refused category toggle names the category",
	_A1_WithDesiredFixture.Bind(_TIOE_CategoryToggleIsNamed))

_TIOE_OlderNoticeThatCannotShow() {
	global ConfigurationFile
	Dir := _CMG_NewDir()
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	try {
		ConfigurationFile := Dir . "\config.toml"
		AssertTrue(FSWriteDurable(ConfigurationFile, "[_meta]`nschema_version = 16`n"))
		AssertEqual("unsupported", ConfigMigrateBoot(ConfigurationFile)["status"])
		Answer := ""
		Log := _TIOC_Logged(() => Answer := ConfigNotifyOlderSchemaAtBoot(_TIOC_Raise.Bind("no tray")))
		AssertEqual(false, Answer, "a notice that never appeared is not reported as shown")
		AssertContains(Log, "Could not present the older-configuration notice: no tray.")
	} finally {
		ConfigurationFile := IsSet(Saved) ? Saved : unset
		DirDelete(Dir, true)
	}
}
Test("io reports: a boot notice that cannot be shown answers false", _TIOE_OlderNoticeThatCannotShow)
