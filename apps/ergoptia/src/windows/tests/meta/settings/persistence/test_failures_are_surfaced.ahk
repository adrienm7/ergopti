; tests/meta/settings/persistence/test_failures_are_surfaced.ahk

; ==============================================================================
; MODULE: Config-Write Failure Surfacing Meta Test
; DESCRIPTION:
; Four places in settings/engine/io.ahk where an operation the user explicitly asked
; for could fail, or decline to run, without saying anything.
;
; ReloadWithDefaultConfig was the worst of them. Its delete loop sat in a bare
; try, so a config.toml held by an editor or a cloud-sync client survived — and
; the FSAppend afterwards then APPENDED a second [_meta] section to the file it
; had failed to delete. "Reset to defaults" produced neither a reset nor an
; error, and left the config in a state it had never been in. FSAppend also
; REPORTS failure by return value rather than throwing, and that return was
; discarded, so the guarantee its own comment promises (the wizard is skipped on
; reload) could quietly not hold.
;
; The other three are drifted twins: one copy of a pair learned to report and
; the other did not. ReadScriptShortcutsConfig fell back silently where its
; keyboard twin logs — and the keyboard twin carries a comment explaining that
; falling back silently is wrong. HS_TogglePersonalAllSections returned bare
; where its sibling ToggleCategoryAllSections warns. _GlobalClearAllBindings
; swallowed the one write that disables tap-holds, so "tout desactiver" could
; report success while they stayed enabled on disk.
;
; SCOPE: source introspection of settings/engine/io.ahk.
;   The shortcut readers and the reset's placeholder are proved by behavior:
;   test_keyboard_binding_identity.ahk and transition/test_runtime.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================================
; ===============================================
; ======= 1/ Reset to defaults fails loud =======
; ===============================================
; ===============================================

_CFAS_ResetReportsUndeletedFiles() {
	Body := _DriverFuncBody("ReloadWithDefaultConfig")
	NoticeBody := _DriverFuncBody("_ConfigResetShowFailure")
	Assert(Body != "" && NoticeBody != "",
		"ReloadWithDefaultConfig() and its refusal presenter must exist")
	AcquirePos := InStr(Body, "ConfigTransitionAcquireLifecycleBundle(")
	BuildPos := InStr(Body, "_ConfigResetTransitionTargets(")
	CommitPos := InStr(Body, "ConfigTransitionCommitOwned(")
	StrictPos := InStr(Body,
		'ConfigTransitionResultIs(CommitResult, "committed_new")')
	ReloadPos := InStr(Body, "ReloadPreservingSuspend(0, OwnerBundle,")
	; The rollback runs from one helper: synchronously when no successor
	; launched, and from the refusal callback when a launched Reload is refused.
	RefusedPos := InStr(Body, "ConfigTransitionSettleRefusedReload.Bind(")
	RollbackPos := InStr(Body, "_ConfigResetRollbackRefusedReload(OwnerBundle)")
	ReleasePos := InStr(Body, "_ConfigWriteTerminalRelease(OwnerBundle)")
	RollbackBody := _DriverFuncBody("_ConfigResetRollbackRefusedReload")
	Assert(AcquirePos > 0 && BuildPos > AcquirePos
		&& CommitPos > BuildPos && StrictPos > CommitPos && ReloadPos > StrictPos
		&& RefusedPos > ReloadPos && RollbackPos > RefusedPos
		&& ReleasePos > RollbackPos
		&& InStr(RollbackBody, "ConfigTransitionRollbackOwned(") > 0,
		"reset must hold one terminal owner from acquisition through strict commit, Reload, rollback, then release")
	Assert(InStr(Body, "ConfigTransitionLogFailure") > 0
		&& InStr(Body, "_ConfigResetShowFailure(") > 0
		&& InStr(NoticeBody, "MsgBox(") > 0
		&& InStr(Body, "return false") > 0,
		"a refused reset transition must be logged, shown, and abort before Reload")
	Assert(InStr(Body, "FileDelete(") == 0 && InStr(Body, "FSAppend(") == 0,
		"reset must not bypass its WAL with raw delete/append operations")
}

; Every refusal branch must explain the operation that failed. The shared
; template still owns the sentence structure, while typed results contribute
; their exact status/kind instead of inheriting the old deletion-only text.
_CFAS_ResetFailureMessagesCarryPreciseReasons() {
	; The refused-reload branches live in the rollback helper both refusal paths
	; share, so the enumerated class spans the entry point and that helper.
	Body := _StripFullLineComments(_DriverFuncBody("ReloadWithDefaultConfig"))
		. _StripFullLineComments(
			_DriverFuncBody("_ConfigResetRollbackRefusedReload"))
	Helper := _StripFullLineComments(
		_DriverFuncBody("_ConfigResetShowFailure"))
	Assert(Body != "" && Helper != "",
		"reset and its localized failure helper must remain source-visible")
	RegExReplace(Body, "_ConfigResetShowFailure\(", "", &FailureCallCount)
	AssertEqual(4, FailureCallCount,
		"the complete reset refusal class must remain enumerated")
	for Key in [
		"dialog.reset_defaults.reason.acquire",
		"dialog.reset_defaults.reason.commit",
		"dialog.reset_defaults.reason.reload_refused",
		"dialog.reset_defaults.reason.rollback"
	] {
		Assert(InStr(Body, Key) > 0,
			"every reset refusal branch must pass its precise reason key: " . Key)
	}
	Assert(InStr(Body, 'MsgBox(t("dialog.reset_defaults.failed")') == 0,
		"reset branches must not display the unformatted placeholder directly")
	Assert(InStr(Helper,
		'Format(t("dialog.reset_defaults.failed"), Reason)') > 0,
		"the shared reset template must always receive the localized reason")
	Assert(InStr(Helper, 'Result.Has("status")') > 0
		&& InStr(Helper, 'Result.Has("kind")') > 0
		&& InStr(Helper, "Format(Reason, Status, Kind)") > 0,
		"typed transition refusals must preserve their exact status/kind")
}




; =================================================
; =================================================
; ======= 2/ Drifted twins both report now ========
; =================================================
; =================================================

; Both "toggle all sections" entry points must explain a refusal to act.
_CFAS_BothSectionTogglesReport() {
	for Name in ["HS_TogglePersonalAllSections", "ToggleCategoryAllSections"] {
		Body := _DriverFuncBody(Name)
		Assert(Body != "" && InStr(Body, "return _ConfigCommitHotstringIntent(") > 0,
			Name . " must consume the reporting transaction result")
	}
	Owner := _DriverFuncBody("_ConfigCommitHotstringIntent")
	Gateway := _DriverFuncBody("ConfigCommitBuilt")
	Assert(Owner != "" && Gateway != "", "the common reporting path must exist")
	; The gateway reports through the path-aware wrapper, which adds the session
	; detail and then reaches the one explicit reporter.
	PathReporter := _DriverFuncBody("_ConfigReportPathPersistenceFailure")
	Assert(InStr(Owner, "if !ConfigCommitBuilt(") > 0 && InStr(Gateway, "_ConfigReportPathPersistenceFailure(") > 0
		&& InStr(PathReporter, "return ConfigReportPersistenceFailure(") > 0,
		"every construction or durable refusal must reach the explicit failure reporter")
}

; The bulk toggle now owns only the config.toml master gate. The standalone
; destructive action still owns tap_hold.toml, so its false result must abort
; before the detached candidate reaches live state
_CFAS_TapHoldDisableIsNotSwallowed() {
	Body := _DriverFuncBody("_TH_WriteTapHoldDisabled")
	Assert(Body != "", "_TH_WriteTapHoldDisabled() must exist")

	Assert(InStr(Body, "_TH_CommitTapHoldMutation(") > 0,
		"the standalone disable must consume the shared admitted transaction result")
	Assert(InStr(Body, "TapHold :=") == 0,
		"the standalone disable must not publish live state outside the shared transaction")
	CommitBody := _DriverFuncBody("_TH_CommitTapHoldMutation")
	WriterBody := _DriverFuncBody("_TH_WriteTapHoldToml")
	Publisher := _DriverFuncBody("_TH_PublishTapHoldCandidate")
	Assert(CommitBody != "" && WriterBody != "" && Publisher != "")
	Assert(InStr(CommitBody, "Result := _TH_WriteTapHoldToml(Candidate") > 0,
		"the transaction result must be retained through owner release")
	Assert(InStr(WriterBody, "if !Written") > 0
		&& InStr(WriterBody, "if !Replaced") > 0
		&& InStr(WriterBody, "if !Published") > 0,
		"every non-throwing persistence refusal must abort explicitly")
	Assert(InStr(Publisher, "TapHold := RuntimeCandidate") > 0,
		"only the post-replacement publisher may swap live TapHold")
}


Test("meta config: a failed reset reports and aborts before the placeholder write",
	_CFAS_ResetReportsUndeletedFiles)
Test("meta config: every reset refusal formats its precise transaction reason "
	. "(reset-failure-reason-i18n)",
	_CFAS_ResetFailureMessagesCarryPreciseReasons)
Test("meta config: both section toggles explain a refusal to act",
	_CFAS_BothSectionTogglesReport)
Test("meta config: the tap-hold disable failure is not swallowed",
	_CFAS_TapHoldDisableIsNotSwallowed)

; A boolean-returning write failure must be detected BEFORE any candidate is
; published. Reload is not recovery: it is itself a side effect and cannot be
; used to hide a mutation that never committed.
_CFAS_BulkTogglesRecoverFromAFailedWrite() {
	Body := _StripFullLineComments(_DriverFuncBody("ToggleCategoryAllFeatures"))
	Assert(Body != "", "the category writer must exist")
	PersistPos := InStr(Body, "if !ConfigCommitBuilt(")
	RefusalPos := InStr(Body, "return false",, PersistPos)
	RebuildPos := InStr(Body, "RebuildHotstringsLive(")
	ReloadPos := InStr(Body, "ReloadPreservingSuspend(")
	Assert(PersistPos > 0 && RefusalPos > PersistPos,
		"a non-throwing commit refusal must return false")
	Assert(RebuildPos > RefusalPos && ReloadPos > RefusalPos,
		"native effects must occur only after the refused-commit exit")
	Assert(InStr(Body, "Features :=") == 0, "the writer must delegate publication to the durable gateway")
}
Test("meta config: a bulk toggle recovers when its write fails",
	_CFAS_BulkTogglesRecoverFromAFailedWrite)
