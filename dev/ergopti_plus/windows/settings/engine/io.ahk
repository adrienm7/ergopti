; settings/engine/io.ahk

; ==============================================================================
; MODULE: Config I/O — feature toggles, persistence & shortcut config
; DESCRIPTION:
; Reading/writing the user config: the bulk feature/hotstring/category toggles,
; SaveFullConfig + _CollectFeatureUpdates, ReloadWithDefaultConfig, and the
; script/keyboard shortcut slot configuration (read/run/set/menu). Extracted
; verbatim from Ergoptia.ahk (the entry-point decomposition) and #Include'd in
; place; functions are hoisted so their boot-time call sites (SaveFullConfig
; SetTimer, ReadScript/KeyboardShortcutsConfig) are unaffected.
; ==============================================================================

#Include publication/write_lease.ahk
#Include ../../core/text/engine/toml/refusals.ahk
#Include migration/unused_keys.ahk
#Include %A_LineFile%/../../../keyboard/engine/slot_roles.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk

; Reports one user-visible error for a configuration mutation that did not
; reach disk. The TOML writer already logs its low-level failure; this adds the
; action context and the notification a boolean-returning caller otherwise
; loses. NotifyFn is injectable so behavioural tests can count the signal
; without displaying a real TrayTip.
ConfigReportPersistenceFailure(Context, NotifyFn := 0, Detail := "", StateUnchanged := true) {
	NewerSchema := ConfigNewerSchemaReadOnly()
	if NewerSchema
		Detail := "the startup configuration uses a newer schema; update Ergoptia and reload before changing settings"
	OlderSchema := ConfigOlderSchemaReadOnly()
	if OlderSchema
		Detail := "the startup configuration is too old for this build to migrate; it was left untouched"
	if (Detail != "") {
		try LoggerError("Config", "Could not persist {1}: {2}.", Context, Detail)
	} else if StateUnchanged {
		try LoggerError("Config", "Could not persist {1}; live state was left unchanged.", Context)
	} else {
		try LoggerError("Config", "Could not fully persist {1}.", Context)
	}
	CaseTwin := TOML_TakeCaseTwinRefusal()
	MessageKey := NewerSchema ? "config.read_only.newer_schema"
		: OlderSchema ? "config.read_only.older_schema"
		: (CaseTwin != "" ? "dialog.config_save.case_twin"
		: (StateUnchanged ? "dialog.bulk_toggle.save_failed" : "onboarding.error.write_failed"))
	; Failure reporting is a backstop, never a second failure source. Translation,
	; an injected UI seam, or the native notifier can each throw while the driver
	; is already handling a refused write. Preserve the false status and the
	; file-log evidence instead of escaping the menu/timer callback.
	try {
		Message := t(MessageKey)
		if MessageKey == "dialog.config_save.case_twin"
			Message := StrReplace(StrReplace(Message, "{1}", CaseTwin),
				"{2}", t("menu.global.clean_unused_keys"))
		Options := Map("title", t("paths_editor.save_failed_title"), "level", "error")
		if HasMethod(NotifyFn, "Call")
			NotifyFn.Call(Message, Options)
		else
			NotifierSend(Message, Options)
	} catch as Err {
		try LoggerError("Config", "Could not present the persistence failure notification: {1}.", Err.Message)
	}
	return false
}

; True when the startup configuration was saved by a newer schema: the boot
; migration preserved it and every write is refused for the session. The
; refused-save notice and the menus' greyed persistence rows name this cause.
ConfigNewerSchemaReadOnly() {
	global ConfigurationFile
	return IsSet(ConfigurationFile) && (ConfigurationFile is String)
		&& ConfigSchemaReadOnlyStatus(ConfigurationFile) == "newer"
}

; True when the startup configuration predates the registry's oldest supported
; version: the boot migration refused it, the file stays byte for byte, and the
; same notice and greyed rows name this cause.
ConfigOlderSchemaReadOnly() {
	global ConfigurationFile
	return IsSet(ConfigurationFile) && (ConfigurationFile is String)
		&& ConfigSchemaReadOnlyStatus(ConfigurationFile) == "unsupported"
}

; Tells the user once at boot why nothing they change will stick, as macOS and
; Linux do from read_only_notice_key: the refusal's ERROR line is for the logs.
; NotifyFn is injectable so a test can read the words without a real TrayTip.
ConfigNotifyOlderSchemaAtBoot(NotifyFn := 0) {
	if !ConfigOlderSchemaReadOnly()
		return false
	; The migration's own ERROR can fall out of the pre-logger ring on a busy boot.
	try LoggerWarn("Config", "The startup configuration is too old for this build to migrate: "
		. "it is left untouched and this session is read-only.")
	try {
		Message := t("config.read_only.older_schema")
		Options := Map("title", t("paths_editor.save_failed_title"), "level", "warning")
		if HasMethod(NotifyFn, "Call")
			NotifyFn.Call(Message, Options)
		else
			NotifierSend(Message, Options)
	} catch as Err {
		try LoggerError("Config", "Could not present the older-configuration notice: {1}.", Err.Message)
		return false
	}
	return true
}

; SaveFullConfig has three explicit outcomes. Callers must compare against the
; named constants: DEFERRED means a coalesced retry owns eventual persistence,
; never that the bytes have already reached disk.
global CONFIG_SAVE_FAILED := 0
global CONFIG_SAVE_OK := 1
global CONFIG_SAVE_DEFERRED := 2
global CONFIG_SAVE_RESOLVE_BLOCKED := 0
global CONFIG_SAVE_RESOLVE_RELOAD := 1
global CONFIG_SAVE_RESOLVE_DEFERRED := 2
global CONFIG_FULL_SAVE_RETRY_DELAY_MS := -100
global CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS := -1000
global CONFIG_FULL_SAVE_BOOT_DELAY_MS := -500

; A one-shot timer is only a wake-up mechanism: Reload terminates it. Keep the
; actual full-save obligation in a generation counter so a terminal transition
; can synchronously prove that every accepted request reached disk first.
; A final native acknowledgement may inspect only the original nine native
; data fields. Named methods/getters cannot execute from that short Critical.
_ConfigFullSaveCoordinatorDataAdmitted(State) {
	static DataOwner := _ConfigWriteLeaseDataObject
	if DataOwner != _ConfigWriteLeaseDataObject || !DataOwner.Call(State,
		["requested_generation", "committed_generation", "settled_generation",
		"terminal_required_generation", "bound_path", "bound_path_key",
		"reload_required", "timer_armed", "reported_failure_generation"])
		return false
	for Name in ["requested_generation", "committed_generation", "settled_generation",
			"terminal_required_generation", "reported_failure_generation"] {
		if !(State.%Name% is Integer) || State.%Name% < 0
			return false
	}
	return (State.bound_path is String) && (State.bound_path_key is String)
		&& (State.reload_required is Integer) && (State.reload_required == 0 || State.reload_required == 1)
		&& (State.timer_armed is Integer) && (State.timer_armed == 0 || State.timer_armed == 1)
}

_ConfigFullSaveCoordinator(Replacement := unset) {
	static State := {
		requested_generation: 0,
		committed_generation: 0,
		settled_generation: 0,
		terminal_required_generation: 0,
		bound_path: "",
		bound_path_key: "",
		reload_required: false,
		timer_armed: false,
		reported_failure_generation: 0
	}
	if IsSet(Replacement) {
		if !_ConfigFullSaveCoordinatorDataAdmitted(Replacement)
			throw ValueError("Full-save replacement requires the original native data fields")
		State := Replacement
	}
	return State
}

; Capture the already admitted boot image, never a fresh physical image as
; authority for old RAM. Invalidated/replaced boot ownership simply makes the
; optional canonicalizer dispensable; ordinary required saves keep their scope.
_ConfigFullSaveCaptureOptionalBootSource(Path) {
	global _BootConfigSnapshot
	if !IsSet(_BootConfigSnapshot) || !IsObject(_BootConfigSnapshot)
		return 0
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ConfigFullSaveCaptureOptionalBootSource(Path)
		finally Critical(InheritedCritical)
	}
	try {
		Boot := _BootConfigSnapshot
		Actual := ConfigTomlReadSnapshot(Path)
		if Actual != Boot || _BootConfigSnapshot != Boot
			return 0
		return {source: Actual.Source, present: Actual.Present}
	} catch {
		return 0
	}
}

_ConfigFullSaveRequest(TerminalRequired := true, Path := unset, InspectState := unset, RetireIntent := false) {
	static MandatoryIntents := Map()
	global ConfigurationFile
	if IsSet(InspectState) {
		PreviousCritical := Critical("On")
		try {
			if (InspectState is Integer) && InspectState == 0 {
				for ActualState, ActualIntent in MandatoryIntents {
					if ActualIntent.required > 0 && _ConfigSchemaEntrySelected(ActualIntent.path)
							&& _ConfigPublicationHasRecoveryDebt(ActualIntent.path)
						return true
				}
				return false
			}
			if !MandatoryIntents.Has(InspectState)
				return false
			Intent := MandatoryIntents[InspectState]
			if (RetireIntent is Integer) && (RetireIntent == 3 || RetireIntent == 4) {
				if !_ConfigFullSaveCoordinatorDataAdmitted(InspectState)
						|| InspectState != _ConfigFullSaveCoordinator()
						|| !IsSet(Path) || !(Path is Integer) || Path != Intent.generation
						|| Path != InspectState.requested_generation
						|| InspectState.bound_path_key != Intent.path_key
					return 0
				if RetireIntent == 3 {
					Boot := Intent.boot_source
					return {optional: Intent.required == 0, admitted: Boot is Object,
						present: Boot is Object ? Boot.present : false,
						source: Boot is Object ? Boot.source : ""}
				}
				; Only this genuine boot-optional intention can be abandoned. A
				; newer mandatory request changes the private generation/required.
				if Intent.required != 0 || !_ConfigFullSaveAbandonThrough(Path)
					return false
				MandatoryIntents.Delete(InspectState)
				return true
			}
			if (RetireIntent is Integer) && RetireIntent == 2 {
				return _ConfigFullSaveCoordinatorDataAdmitted(InspectState)
					&& InspectState.requested_generation == Intent.generation
					&& InspectState.settled_generation < Intent.generation
					&& _ConfigSchemaEntrySelected(Intent.path)
					&& _ConfigPublicationHasRecoveryDebt(Intent.path)
			}
			if RetireIntent {
				if !_ConfigFullSaveCoordinatorDataAdmitted(InspectState)
						|| InspectState.settled_generation < Intent.generation
					return false
				MandatoryIntents.Delete(InspectState)
				return true
			}
			; Malformed public metadata cannot erase an actual accepted request.
			; No descriptor is read here; both facts came from native owner stores.
			return Intent.required > 0 && IsSet(ConfigurationFile) && (ConfigurationFile is String)
				&& _ConfigSchemaEntrySelected(Intent.path)
				&& _ConfigPublicationHasRecoveryDebt(Intent.path)
		} finally Critical(PreviousCritical)
	}
	RequestPath := IsSet(Path) ? String(Path)
		: (IsSet(ConfigurationFile) ? String(ConfigurationFile) : "")
	RequestKey := _ConfigWriteLeaseKey(RequestPath)
	if (RequestKey = "") {
		try LoggerError("ConfigIO", "Refusing a full-save request without a concrete configuration path.")
		return 0
	}
	BootSource := TerminalRequired ? 0 : _ConfigFullSaveCaptureOptionalBootSource(RequestPath)
	State := _ConfigFullSaveCoordinator()
	if !_ConfigFullSaveCoordinatorDataAdmitted(State)
		return 0
	PreviousCritical := Critical("On")
	try {
		if !_ConfigFullSaveCoordinatorDataAdmitted(State) || State != _ConfigFullSaveCoordinator()
			return 0
		; Authenticating the boot reader may pump a relocation. An automatic
		; request must still belong to the selected lexical path at admission.
		if !TerminalRequired && (!IsSet(ConfigurationFile) || !(ConfigurationFile is String)
				|| _ConfigWriteLeaseKey(ConfigurationFile) != RequestKey)
			return 0
		if State.reload_required || _ConfigWriteTerminalIsActive()
			return 0
		if State.requested_generation > State.settled_generation {
			if (State.bound_path_key != RequestKey)
				return 0
		} else {
			State.bound_path := RequestPath
			State.bound_path_key := RequestKey
		}
		State.requested_generation += 1
		Required := MandatoryIntents.Has(State) ? MandatoryIntents[State].required : 0
		if TerminalRequired {
			State.terminal_required_generation := State.requested_generation
			Required := State.requested_generation
		}
		MandatoryIntents[State] := { generation: State.requested_generation, required: Required, path: RequestPath,
			path_key: RequestKey, boot_source: BootSource }
		return State.requested_generation
	} finally {
		Critical(PreviousCritical)
	}
}

_ConfigFullSaveBoundPath() {
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try return _ConfigFullSaveCoordinatorDataAdmitted(State) ? State.bound_path : ""
	finally Critical(PreviousCritical)
}

_ConfigFullSavePathMatches(Path) {
	State := _ConfigFullSaveCoordinator()
	Key := _ConfigWriteLeaseKey(Path)
	PreviousCritical := Critical("On")
	try return _ConfigFullSaveCoordinatorDataAdmitted(State)
		&& State.bound_path_key != "" && State.bound_path_key == Key
	finally Critical(PreviousCritical)
}

_ConfigFullSaveReleaseBindingIfSettled(State) {
	if State.requested_generation <= State.settled_generation
			&& !State.reload_required {
		State.bound_path := ""
		State.bound_path_key := ""
	}
}

_ConfigFullSaveHasPending() {
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try return !_ConfigFullSaveCoordinatorDataAdmitted(State)
		|| State.requested_generation > State.settled_generation
	finally Critical(PreviousCritical)
}

_ConfigFullSaveCapture() {
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try return _ConfigFullSaveCoordinatorDataAdmitted(State) ? State.requested_generation : 0
	finally Critical(PreviousCritical)
}

_ConfigFullSaveAcknowledge(TargetGeneration) {
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if !_ConfigFullSaveCoordinatorDataAdmitted(State)
			return false
		TargetGeneration := Min(TargetGeneration, State.requested_generation)
		if (TargetGeneration > State.committed_generation)
			State.committed_generation := TargetGeneration
		if (TargetGeneration > State.settled_generation)
			State.settled_generation := TargetGeneration
		_ConfigFullSaveReleaseBindingIfSettled(State)
		_ConfigFullSaveRequest(true, , State, true)
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

; Selects disk authority for one failed request only when no older accepted
; generation would be discarded with it. Settled is not committed: rejection
; is a policy decision, never a claim that the bytes reached disk.
_ConfigFullSaveRejectExact(Generation) {
	if !(Generation is Integer) || Generation <= 0
		return false
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if !_ConfigFullSaveCoordinatorDataAdmitted(State) || _ConfigFullSaveRequest(true, , 0)
			return false
		if Generation != State.requested_generation
				|| Generation != State.settled_generation + 1
			return false
		State.settled_generation := Generation
		State.reload_required := true
		State.timer_armed := false
		return true
	} finally Critical(PreviousCritical)
}

_ConfigFullSaveResolveFailure(Generation, TimerFn := 0) {
	global CONFIG_SAVE_RESOLVE_BLOCKED, CONFIG_SAVE_RESOLVE_RELOAD
	global CONFIG_SAVE_RESOLVE_DEFERRED, CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS
	if ((Generation is Integer) && Generation == 0)
		return CONFIG_SAVE_RESOLVE_RELOAD
	if _ConfigFullSaveRejectExact(Generation)
		return CONFIG_SAVE_RESOLVE_RELOAD
	if _ConfigFullSaveHasPending()
			&& _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS,
				TimerFn)
		return CONFIG_SAVE_RESOLVE_DEFERRED
	return CONFIG_SAVE_RESOLVE_BLOCKED
}

; Reload is the terminal act that makes an exact rejected generation truly
; disk-authoritative. If Reload returns because an OnExit gate refused process
; death, that decision never completed: keeping the seal would make every later
; menu save a permanent no-op while RAM still displays the rejected candidate.
; Restore only the exact single rejected generation and retain it as a pending
; user obligation. A genuinely accepted Reload never returns to call this seam.
_ConfigFullSaveResumeRejected(Generation, TimerFn := 0) {
	global CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS
	if !(Generation is Integer) || Generation <= 0
		return false
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if !State.reload_required
				|| Generation != State.requested_generation
				|| Generation != State.settled_generation
				|| Generation <= State.committed_generation
			return false
		State.settled_generation := Generation - 1
		State.reload_required := false
		State.timer_armed := false
	} finally Critical(PreviousCritical)
	return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS,
		TimerFn)
}

_ConfigFullSaveAbandonThrough(TargetGeneration) {
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if !_ConfigFullSaveCoordinatorDataAdmitted(State)
				|| _ConfigFullSaveRequest(true, , 0)
			return false
		TargetGeneration := Min(TargetGeneration, State.requested_generation)
		if (TargetGeneration > State.settled_generation)
			State.settled_generation := TargetGeneration
		State.timer_armed := false
		_ConfigFullSaveReleaseBindingIfSettled(State)
		return true
	} finally Critical(PreviousCritical)
}

_ConfigFullSaveTimerStarted() {
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if !_ConfigFullSaveCoordinatorDataAdmitted(State)
			return false
		State.timer_armed := false
		return true
	} finally Critical(PreviousCritical)
}

; Coalesces wake-ups but never erases the generation when SetTimer itself
; fails. TimerFn mirrors SetTimer(Callback, DelayMs) in behavioural tests.
_ConfigArmFullSaveRetry(DelayMs, TimerFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		; SetTimer and failure logging can yield. The coordinator lock below is
		; sufficient for memory state; never extend a caller's Critical span over
		; timer registration.
		Critical("Off")
		try return _ConfigArmFullSaveRetry(DelayMs, TimerFn)
		finally Critical(InheritedCritical)
	}
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if !_ConfigFullSaveCoordinatorDataAdmitted(State)
			return false
		if (State.requested_generation <= State.settled_generation)
			return true
		if State.timer_armed
			return true
		State.timer_armed := true
	} finally {
		Critical(PreviousCritical)
	}
	try {
		if (DelayMs = 0)
			throw ValueError("A full-save retry delay cannot be zero.")
		if HasMethod(TimerFn, "Call")
			TimerFn.Call(_SaveFullConfigDeferred, -Abs(DelayMs))
		else
			SetTimer(_SaveFullConfigDeferred, -Abs(DelayMs))
		return true
	} catch as Err {
		PreviousCritical := Critical("On")
		try State.timer_armed := false
		finally Critical(PreviousCritical)
		try LoggerError("ConfigIO", "Could not arm the pending full-save retry: {1}.", Err.Message)
		return false
	}
}

_ConfigQueueFullSave(DelayMs, TimerFn := 0, TerminalRequired := true) {
	if !_ConfigFullSaveRequest(TerminalRequired)
		return false
	return _ConfigArmFullSaveRetry(DelayMs, TimerFn)
}

; Commits one logical config mutation in one TOML read-modify-write cycle and,
; when supplied, finalizes reversible non-memory side effects and publishes the
; detached candidate before releasing ownership. FinalizeFn runs outside
; Critical (it may call a guarded OS adapter). PublishFn runs inside one short
; Critical window and must contain memory swaps only. A throw from either is a
; PARTIAL failure because the durable write has already succeeded.
ConfigCommitUpdates(Path, Updates, Context, WriterFn := 0, NotifyFn := 0,
		PublishFn := 0, FinalizeFn := 0, CompensateFn := 0, AdmissionFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		; The global path owner supplies isolation. Never inherit a caller's
		; Critical span into durable I/O, finalization, recovery or feedback.
		Critical("Off")
		try return ConfigCommitUpdates(Path, Updates, Context, WriterFn,
			NotifyFn, PublishFn, FinalizeFn, CompensateFn, AdmissionFn)
		finally Critical(InheritedCritical)
	}
	OwnerToken := _ConfigWriteLeaseTryAcquire(Path, "targeted")
	if !(OwnerToken is Object) {
		FailureDetail := "another configuration transaction is already in progress"
		StateUnchanged := true
		_ConfigRunPrecommitCompensation(CompensateFn, &FailureDetail, &StateUnchanged)
		return _ConfigReportPathPersistenceFailure(Path, Context, NotifyFn,
				FailureDetail, StateUnchanged)
	}
	return _ConfigCommitOwned(OwnerToken, Path, Updates, Context, WriterFn,
			NotifyFn, PublishFn, FinalizeFn, CompensateFn, false, 0, 0, 0, true, AdmissionFn)
}

; Executes one strict update batch while the caller retains its transition
; barrier. Paths/onboarding must keep the same owner through paths.toml or
; Reload publication, so consuming and releasing it inside _ConfigCommitOwned
; would reopen the exact interleaving window the barrier exists to close.
ConfigCommitBorrowedUpdates(OwnerToken, Path, Updates, Context,
		WriterFn := 0, NotifyFn := 0, DurableOutcome := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return ConfigCommitBorrowedUpdates(OwnerToken, Path, Updates,
			Context, WriterFn, NotifyFn, DurableOutcome)
		finally Critical(InheritedCritical)
	}
	if !_ConfigWriteLeaseOwns(OwnerToken, Path)
		return _ConfigReportPathPersistenceFailure(Path, Context, NotifyFn,
			"the borrowed configuration owner is stale or owns another path")
	FailureDetail := ""
	if !_ConfigInvokeCommitWriter(Path, Updates, WriterFn,
			"the borrowed configuration writer", &FailureDetail, 0, 0, DurableOutcome) {
		StateUnchanged := true
		_ConfigDescribeSessionPartial(Path, &FailureDetail, &StateUnchanged)
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			FailureDetail, StateUnchanged)
	}
	return true
}

; Claims the path before reading any mutable live state, then asks BuildFn for a
; detached transaction plan. This closes the read/clone -> acquire window that
; otherwise lets a sibling publish between a stale snapshot and its later write.
; BuildFn returns { updates, publish?, finalize?, compensate?, cleanup?,
; rollback_updates?, retain?, durable_outcome? }. The optional Map records a
; forward writer/noop acknowledgment before post-commit effects; it is used by
; picker plans without rollback and does not replace the final Boolean result.
; A rollback batch is written through the same
; writer while this exact lease is still held when primary finalization fails.
; ExistingOwner may borrow an exact live lease or terminal bundle. Its caller
; retains release responsibility through a subsequent WAL/reload handoff.
ConfigCommitBuilt(Path, Context, BuildFn, WriterFn := 0, NotifyFn := 0, ExistingOwner := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return ConfigCommitBuilt(Path, Context, BuildFn, WriterFn, NotifyFn, ExistingOwner)
		finally Critical(InheritedCritical)
	}
	Borrowed := ExistingOwner is Object
	if !Borrowed && (!(ExistingOwner is Integer) || ExistingOwner != 0)
		return _ConfigReportPathPersistenceFailure(Path, Context, NotifyFn, "invalid borrowed configuration owner")
	OwnerToken := Borrowed ? _ConfigWriteLeaseSelectOwner(ExistingOwner, Path)
		: _ConfigWriteLeaseTryAcquire(Path, "built")
	if !(OwnerToken is Object)
		return _ConfigReportPathPersistenceFailure(Path, Context, NotifyFn,
				"another configuration transaction is already in progress")
	Plan := 0
	FailureDetail := ""
	Transferred := false
	NoOp := false
	CompensateFn := 0
	RetainFn := 0
	StateUnchanged := true
	PlanAdmission := 0
	NoOpSourceAdmission := 0
	DurableOutcome := 0
	try {
		if _ConfigSchemaEntrySelected(Path)
			NoOpSourceAdmission := ConfigMigrateBoot(Path, "capture_noop")
		if !_ConfigSchemaEntryAdmitted(Path)
			throw Error("The native configuration source/schema refused candidate construction")
		try Plan := BuildFn.Call()
		catch as Err
			FailureDetail := "candidate construction failed: " . Err.Message
		if (FailureDetail == "" && !(Plan is Object))
			FailureDetail := "candidate construction was refused"
		if (FailureDetail == "") {
			; Resolve the two unwind callbacks before inspecting the rest of the
			; contract. Even a malformed/noop getter may follow a prepared side effect.
			CompensateFn := _ConfigPlanGet(Plan, "compensate", 0)
			RetainFn := _ConfigPlanGet(Plan, "retain", 0)
			PlanAdmission := _ConfigPlanGet(Plan, "admission", 0)
			DurableOutcome := _ConfigPlanGet(Plan, "durable_outcome", 0)
			NoOp := !!_ConfigPlanGet(Plan, "noop", false)
		}
		if (FailureDetail == "" && !NoOp) {
			Updates := _ConfigPlanGet(Plan, "updates", 0)
			if !(Updates is Array)
				FailureDetail := "candidate construction returned no update batch"
		}
		if (FailureDetail == "" && !NoOp) {
			; Resolve every optional plan property while this frame still owns the
			; release. A custom getter may throw; that must not strand the path.
			; Compensation and retention come first so a later throwing getter cannot
			; strand a side effect that BuildFn already prepared.
			PublishFn := _ConfigPlanGet(Plan, "publish", 0)
			FinalizeFn := _ConfigPlanGet(Plan, "finalize", 0)
			CleanupFn := _ConfigPlanGet(Plan, "cleanup", 0)
			RollbackUpdates := _ConfigPlanGet(Plan, "rollback_updates", 0)
			PublishOnFinalizeFailure := !!_ConfigPlanGet(Plan,
				"publish_on_finalize_failure", false)
			Transferred := true
			return _ConfigCommitOwned(OwnerToken, Path, Updates, Context, WriterFn,
					NotifyFn, PublishFn, FinalizeFn, CompensateFn,
					PublishOnFinalizeFailure, RollbackUpdates, CleanupFn, RetainFn, !Borrowed, PlanAdmission, "commit", DurableOutcome)
		}
		NativePlanAdmission := () => _ConfigWriteLeaseOwns(OwnerToken, Path) && _FSNativeAdmissionAccepted(PlanAdmission)
		if FailureDetail == "" && NoOp {
			Acknowledged := HasMethod(NoOpSourceAdmission, "Call")
				? ConfigSchemaAcknowledgeNoop(Path, NoOpSourceAdmission, NativePlanAdmission)
				: (!_ConfigSchemaEntrySelected(Path) && FSNativeAcknowledge(NativePlanAdmission))
			if !Acknowledged {
				NoOp := false
				FailureDetail := "the native source or logical owner refused the built-plan noop acknowledgement"
			}
		}
	} catch as Err {
		FailureDetail := "candidate plan inspection failed: " . Err.Message
	} finally {
		if !Transferred {
			if (FailureDetail != "") {
				Compensated := _ConfigRunPrecommitCompensation(CompensateFn,
					&FailureDetail, &StateUnchanged)
				if !Compensated
					_ConfigRunRecoveryRetention(RetainFn, "compensation_failed",
						&FailureDetail, &StateUnchanged)
			}
			if !Borrowed
				_ConfigWriteLeaseRelease(OwnerToken)
		}
	}
	if NoOp {
		if DurableOutcome is Map
			DurableOutcome["status"] := "committed", DurableOutcome["committed"] := true
		return true
	}
	return _ConfigReportPathPersistenceFailure(Path, Context, NotifyFn, FailureDetail,
		StateUnchanged)
}

_ConfigPlanGet(Plan, Key, Default := 0) {
	if (Plan is Map)
		return Plan.Get(Key, Default)
	return Plan.HasOwnProp(Key) ? Plan.%Key% : Default
}

_ConfigCommitOwned(OwnerToken, Path, Updates, Context, WriterFn, NotifyFn,
		PublishFn, FinalizeFn, CompensateFn, PublishOnFinalizeFailure := false,
		RollbackUpdates := 0, CleanupFn := 0, RetainFn := 0, ReleaseOwner := true, AdmissionFn := 0, Request := "commit", DurableOutcome := 0) {
	static PublicationDebt := Map()
	; Only these retained genuine producers may prove an already durable full-save
	; obligation. No supplied collector, writer, snapshot or registration token
	; can settle the private debt while RAM and disk disagree.
	static ReconcileOwners := { collect: _ConfigCollectFullSaveUpdates,
		build: TOML_BuildConfigUpdatedContent, prepare: _ConfigPrepareTypedUpdates,
		obsolete: ConfigFullSnapshotCaptureObsoleteSource,
		preserve: ConfigFullSnapshotPreserveObsoleteSource,
		capture: ConfigMigrateBoot, acknowledge: ConfigSchemaAcknowledgeNoop,
		coordinator: _ConfigFullSaveCoordinator, coordinator_data: _ConfigFullSaveCoordinatorDataAdmitted,
		generation_ack: _ConfigFullSaveAcknowledge, generation_capture: _ConfigFullSaveCapture,
		path_match: _ConfigFullSavePathMatches, request_owner: _ConfigFullSaveRequest }
	ReconcileOwnersLive() {
		return ReconcileOwners.collect == _ConfigCollectFullSaveUpdates
			&& ReconcileOwners.build == TOML_BuildConfigUpdatedContent
			&& ReconcileOwners.prepare == _ConfigPrepareTypedUpdates
			&& ReconcileOwners.obsolete == ConfigFullSnapshotCaptureObsoleteSource
			&& ReconcileOwners.preserve == ConfigFullSnapshotPreserveObsoleteSource
			&& ReconcileOwners.capture == ConfigMigrateBoot
			&& ReconcileOwners.acknowledge == ConfigSchemaAcknowledgeNoop
			&& ReconcileOwners.coordinator == _ConfigFullSaveCoordinator
			&& ReconcileOwners.coordinator_data == _ConfigFullSaveCoordinatorDataAdmitted
			&& ReconcileOwners.generation_ack == _ConfigFullSaveAcknowledge
			&& ReconcileOwners.generation_capture == _ConfigFullSaveCapture
			&& ReconcileOwners.path_match == _ConfigFullSavePathMatches
			&& ReconcileOwners.request_owner == _ConfigFullSaveRequest
	}
	if Request == "reconcile_full_save" {
		global ConfigurationFile, _DriverReady, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
		if !IsSet(ConfigurationFile) || !_ConfigSchemaEntrySelected(Path)
				|| !IsSet(_DriverReady) || !_DriverReady
				|| (IsSet(_ConfigBootReadFailed) && _ConfigBootReadFailed)
				|| (IsSet(_ConfigBootRejectedOverrides) && _ConfigBootRejectedOverrides)
				|| !ReconcileOwnersLive() || !_ConfigWriteLeaseOwns(OwnerToken, Path)
			return false
		CoordinatorState := ReconcileOwners.coordinator.Call()
		if !ReconcileOwners.coordinator_data.Call(CoordinatorState)
				|| !ReconcileOwners.request_owner.Call(true, , CoordinatorState, 2)
				|| !ReconcileOwners.path_match.Call(Path) || !_ConfigFullSaveHasPending()
			return false
		DebtKey := _ConfigWriteLeaseKey(Path)
		PreviousCritical := Critical("On")
		try {
			if !PublicationDebt.Has(DebtKey)
				return false
			DebtRow := PublicationDebt[DebtKey]
			TargetGeneration := ReconcileOwners.generation_capture.Call()
		} finally Critical(PreviousCritical)
		try {
			SourceAdmission := ReconcileOwners.capture.Call(Path, "capture_reconcile_noop")
			if !HasMethod(SourceAdmission, "Call")
				return false
			SourceImage := ReconcileOwners.build.Call(Path, [])
			if !(SourceImage is Map) || SourceImage.Get("status", "") != "ok"
					|| SourceImage.Get("kind", "") != "rendered"
				return false
			ObsoleteSource := ReconcileOwners.obsolete.Call(SourceImage["source_content"])
			Updates := ReconcileOwners.collect.Call()
			if !(Updates is Array)
				return false
			Updates := ReconcileOwners.prepare.Call(ReconcileOwners.preserve.Call(ObsoleteSource, Updates))
			Candidate := ReconcileOwners.build.Call(Path, Updates)
			; Byte equality alone is insufficient: use the actual semantic renderer's
			; preserve-source decision and require the same genuine source generation.
			if !(Candidate is Map) || Candidate.Get("status", "") != "ok"
					|| Candidate.Get("kind", "") != "rendered"
					|| Candidate.Get("preserve_source", 0) != 1
					|| Candidate["source_present"] != SourceImage["source_present"]
					|| StrCompare(Candidate["source_content"], SourceImage["source_content"], true) != 0
				return false
			FinalReconcileSource(Source, Present) {
				if !ReconcileOwnersLive()
						|| ReconcileOwners.coordinator.Call() != CoordinatorState
						|| !ReconcileOwners.coordinator_data.Call(CoordinatorState)
						|| !ReconcileOwners.request_owner.Call(true, , CoordinatorState, 2)
						|| !_ConfigWriteLeaseOwns(OwnerToken, Path)
						|| !ReconcileOwners.path_match.Call(Path)
						|| !PublicationDebt.Has(DebtKey) || PublicationDebt[DebtKey] != DebtRow
						|| !SourceAdmission.Call(Source, Present)
					return false
				; Called by the actual native acknowledgement inside its short restored
				; Critical span. Newer accepted requests remain pending, never over-acked.
				PublicationDebt.Delete(DebtKey)
				ReconcileOwners.generation_ack.Call(TargetGeneration)
				return true
			}
			return ReconcileOwners.acknowledge.Call(Path, FinalReconcileSource)
		} catch {
			return false
		}
	}
	if Request == "query_debt" {
		PreviousCritical := Critical("On")
		try return PublicationDebt.Has(_ConfigWriteLeaseKey(Path))
		finally Critical(PreviousCritical)
	}
	if Request != "commit"
		throw ValueError("Unknown native publication request")
	Failed := false
	FailureDetail := ""
	StateUnchanged := true
	DurableCommitted := false
	PrimaryFinalized := false
	LogicalOwnershipLost := false
	OwnerAdmission := () => _ConfigWriteLeaseOwns(OwnerToken, Path)
	PublicationAdmission := () => OwnerAdmission.Call() && _FSNativeAdmissionAccepted(AdmissionFn)
	try {
		; A misspelled plan callback used to be treated as "not supplied": the
		; writer committed, publication was skipped, and the gateway returned true.
		; Validate the complete optional-callback contract before durable I/O so a
		; malformed plan cannot split disk state from live state.
		if !_ConfigValidateCommitCallbacks(PublishFn, FinalizeFn, CompensateFn,
				CleanupFn, RetainFn, RollbackUpdates,
				&FailureDetail, &StateUnchanged)
			Failed := true
		if !Failed && !_ConfigInvokeCommitWriter(Path, Updates, WriterFn,
				"the configuration writer", &FailureDetail, AdmissionFn, OwnerAdmission, DurableOutcome) {
			Failed := true
		}
		if !Failed {
			DurableCommitted := true
			PreviousCritical := Critical("On")
			try {
				if !PublicationAdmission.Call() {
					Failed := true
					StateUnchanged := false
					LogicalOwnershipLost := true
					FailureDetail := "the durable write succeeded but logical publication ownership was withdrawn"
					PublicationDebt[_ConfigWriteLeaseKey(Path)] := { detail: FailureDetail }
				}
			} finally Critical(PreviousCritical)
			if LogicalOwnershipLost
				_ConfigRunRecoveryRetention(RetainFn, "publication_admission_withdrawn", &FailureDetail, &StateUnchanged)
		}
		if Failed && !DurableCommitted {
			Compensated := _ConfigRunPrecommitCompensation(CompensateFn,
					&FailureDetail, &StateUnchanged)
			if !Compensated
				_ConfigRunRecoveryRetention(RetainFn, "compensation_failed",
					&FailureDetail, &StateUnchanged)
		}
		if !Failed && HasMethod(FinalizeFn, "Call") {
			try {
				FinalizeResult := FinalizeFn.Call()
				if !(FinalizeResult is Integer) || FinalizeResult != 1 {
					Failed := true
					StateUnchanged := false
					FailureDetail := "the durable write succeeded but finalization was refused"
				}
			}
			catch as Err {
				Failed := true
				StateUnchanged := false
				FailureDetail := "the durable write succeeded but finalization failed: " . Err.Message
			}
		}
		if DurableCommitted && !Failed
			PrimaryFinalized := true
		if DurableCommitted && Failed && !LogicalOwnershipLost && (RollbackUpdates is Array) {
			; Activation is exception-atomic, so compensation can discard the inert
			; candidate before restoring the previous durable value. Both operations
			; remain under this owner; no full-save or sibling writer can interleave.
			Compensated := _ConfigRunPrecommitCompensation(CompensateFn,
					&FailureDetail, &StateUnchanged)
			; Never rewrite old durability while the rejected native candidate may
			; still be live. Recovery owns that ambiguity and must quiesce it first.
			RollbackWritten := false
			if Compensated
				RollbackWritten := _ConfigInvokeCommitWriter(Path, RollbackUpdates,
					WriterFn, "the durable rollback writer", &FailureDetail)
			if Compensated && RollbackWritten {
				StateUnchanged := true
			} else {
				StateUnchanged := false
				RecoveryStage := Compensated
					? "rollback_failed" : "compensation_failed"
				_ConfigRunRecoveryRetention(RetainFn, RecoveryStage,
					&FailureDetail, &StateUnchanged)
			}
		}
		if PrimaryFinalized && HasMethod(CleanupFn, "Call") {
			CleanupOk := false
			try CleanupOk := CleanupFn.Call()
			catch as Err {
				FailureDetail .= (FailureDetail != "" ? "; " : "")
					. "post-commit cleanup failed: " . Err.Message
			}
			if !(CleanupOk is Integer) || CleanupOk != 1 {
				if (FailureDetail == "")
					FailureDetail := "post-commit cleanup was refused"
				Failed := true
				StateUnchanged := false
				_ConfigRunRecoveryRetention(RetainFn, "cleanup_failed",
					&FailureDetail, &StateUnchanged)
			}
		}
		; Cleanup happens only after the forward durable value and primary native
		; authority agree. A cleanup failure therefore publishes that forward
		; authority plus its explicit recovery handle instead of losing either.
		ShouldPublish := PrimaryFinalized
			|| (DurableCommitted && PublishOnFinalizeFailure
				&& !(RollbackUpdates is Array))
		if ShouldPublish {
			PublishingAfterFailure := Failed
			PreviousCritical := Critical("On")
			try {
				if !PublicationAdmission.Call() {
					LogicalOwnershipLost := true
					PublicationDebt[_ConfigWriteLeaseKey(Path)] := { detail: "logical ownership was withdrawn after durable acknowledgement" }
					throw Error("logical publication ownership was withdrawn after durable acknowledgement")
				}
				if HasMethod(PublishFn, "Call")
					PublishFn.Call()
			}
			catch as Err {
				Failed := true
				StateUnchanged := false
				FailureDetail .= (FailureDetail != "" ? "; " : "")
					. (PublishingAfterFailure
						? "authoritative live publication after finalization failure also failed: "
						: "the durable write succeeded but live publication failed: ")
					. Err.Message
			} finally {
				Critical(PreviousCritical)
			}
			if LogicalOwnershipLost
				_ConfigRunRecoveryRetention(RetainFn, "publication_admission_withdrawn", &FailureDetail, &StateUnchanged)
		}
	} finally {
		if ReleaseOwner
			_ConfigWriteLeaseRelease(OwnerToken)
	}
	if Failed {
		_ConfigDescribeSessionPartial(Path, &FailureDetail, &StateUnchanged)
		return ConfigReportPersistenceFailure(Context, NotifyFn, FailureDetail, StateUnchanged)
	}
	return true
}

; A session latch describes a previous uncertain effect, including on retries.
; It is reporting metadata and cannot admit or acknowledge another writer.
_ConfigDescribeSessionPartial(Path, &Detail, &StateUnchanged) {
	if !_TOML_SessionHasPartialPublication(Path)
		return
	StateUnchanged := false
	Detail .= (Detail != "" ? "; " : "")
		. "a native publication in this session was not fully acknowledged; restart before further writes"
}

_ConfigReportPathPersistenceFailure(Path, Context, NotifyFn := 0, Detail := "", StateUnchanged := true) {
	_ConfigDescribeSessionPartial(Path, &Detail, &StateUnchanged)
	return ConfigReportPersistenceFailure(Context, NotifyFn, Detail, StateUnchanged)
}

; Optional result observation never stores source bytes on a long-lived UI
; receipt. The local snapshot only distinguishes a verified unchanged refusal
; from an unknown writer outcome; acknowledged durability wins before apply.
_ConfigDurableWriteStart(Outcome, Path) {
	if !(Outcome is Map)
		return 0
	Outcome["status"] := "unknown"
	try return FSReadWithStatus(Path)
	catch
		return 0
}

_ConfigDurableWriteEnd(Outcome, Path, Before, Committed) {
	if !(Outcome is Map)
		return
	if Committed {
		Outcome["status"] := "committed", Outcome["committed"] := true
		return
	}
	Unchanged := false
	if Before is Map && (Before["status"] == "ok" || Before["status"] == "absent") {
		try Unchanged := _FSSourceIsUnchanged(Path, Before)
		catch
			Unchanged := false
	}
	Outcome["status"] := Unchanged ? "refused" : "unknown"
}

_ConfigInvokeCommitWriter(Path, Updates, WriterFn, Stage, &FailureDetail, AdmissionFn := 0, OwnerAdmission := 0, DurableOutcome := 0) {
	global ConfigurationFile
	if FileReadActivityBusy(Path) {
		FailureDetail .= (FailureDetail != "" ? "; " : "") . "an exact configuration read is still in progress"
		return false
	}
	BeforeOutcome := 0, WriteEntered := false
	try {
		NativeAdmission := () => _FSNativeAdmissionAccepted(OwnerAdmission) && _FSNativeAdmissionAccepted(AdmissionFn)
		Guarded := !((AdmissionFn is Integer) && AdmissionFn == 0)
		; Typed ownership lookup can touch public binding metadata. Refuse a
		; withdrawn genuine issuer/lease before that lookup, and retain the same
		; predicate at the actual native noop or target replacement below.
		if !NativeAdmission.Call()
			throw Error("logical publication admission refused before writer invocation")
		if !_ConfigSchemaEntryAdmitted(Path)
			throw Error("The native configuration source/schema refused the writer entry")
		IsConfiguration := IsSet(ConfigurationFile) && ConfigurationFile != ""
			&& _ConfigWriteLeaseKey(Path) == _ConfigWriteLeaseKey(ConfigurationFile)
		if IsConfiguration
			Updates := _ConfigPrepareTypedUpdates(Updates)
		BeforeOutcome := _ConfigDurableWriteStart(DurableOutcome, Path)
		WriteEntered := true
		if HasMethod(WriterFn, "Call") {
			if Guarded {
				if WriterFn != TOML_ConfigBatchWrite && WriterFn != TOML_BatchWrite
					throw Error("a guarded publication cannot invoke an unqualified custom writer")
				Written := IsConfiguration ? TOML_ConfigBatchWrite(Path, Updates, [], NativeAdmission)
					: TOML_BatchWrite(Path, Updates, [], NativeAdmission)
			} else
				Written := WriterFn.Call(Path, Updates)
		} else
			Written := IsConfiguration ? TOML_ConfigBatchWrite(Path, Updates, [], NativeAdmission)
				: TOML_BatchWrite(Path, Updates, [], NativeAdmission)
	} catch as Err {
		if WriteEntered
			_ConfigDurableWriteEnd(DurableOutcome, Path, BeforeOutcome, false)
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. Stage . " failed: " . Err.Message
		return false
	}
	if !((Written is Integer) && Written == 1) {
		_ConfigDurableWriteEnd(DurableOutcome, Path, BeforeOutcome, false)
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. Stage . " refused or returned a malformed status"
		return false
	}
	_ConfigDurableWriteEnd(DurableOutcome, Path, BeforeOutcome, true)
	return true
}

; AHK erases Boolean identity into integers before producers reach persistence.
; Restore only schema-owned Boolean intent on detached update records, never on
; the live feature tree. Generic TOML files do not share this configuration schema.
_ConfigPrepareTypedUpdates(Updates) {
	if !(Updates is Array)
		throw TypeError("Configuration updates must be an Array")
	Typed := []
	for Update in Updates {
		Copy := Update.Clone()
		if !(Copy.HasOwnProp("Delete") && (Copy.Delete is Integer) && Copy.Delete == 1) {
			ExpectedType := TomlConfigExpectedType(Copy.Section, Copy.Key, &Entry)
			Dynamic := ManifestDynamicEntry(TomlConfigManifestPath(Copy.Section) . "." . Copy.Key)
			if Dynamic is Map && !Dynamic.Has("type")
				throw TypeError("Dynamic configuration metadata has no generated type.")
			DynamicBoolean := Dynamic is Map && Dynamic["type"] == "boolean"
			BooleanDomain := ExpectedType == "boolean"
				|| (ExpectedType == "enum" && TomlConfigEnumUsesBooleanLiterals(Entry)) || DynamicBoolean
			if BooleanDomain {
				if Copy.Value is TOML_Bool && (!(Copy.Value.Value is Integer)
						|| (Copy.Value.Value != 0 && Copy.Value.Value != 1))
					throw TypeError("Invalid Boolean serialization sentinel")
				Value := Copy.Value is TOML_Bool ? Copy.Value.Value : Copy.Value
				if DynamicBoolean && (!(Value is Integer) || (Value != 0 && Value != 1))
					throw TypeError("Invalid dynamic Boolean configuration value.")
				if !TomlConfigValueMatchesManifest(Copy.Section, Copy.Key, Value, &ExpectedType)
					throw TypeError("Invalid " . ExpectedType . " configuration value at "
						. Copy.Section . "." . Copy.Key)
				if Value is Integer && (Value == 0 || Value == 1)
					Copy.Value := TOML_Bool(Value)
			}
		}
		Typed.Push(Copy)
	}
	return Typed
}

_ConfigValidateCommitCallbacks(PublishFn, FinalizeFn, CompensateFn,
		CleanupFn, RetainFn, RollbackUpdates,
		&FailureDetail, &StateUnchanged) {
	Valid := true
	for Spec in [
			{ name: "live-publication", fn: PublishFn },
			{ name: "finalization", fn: FinalizeFn },
			{ name: "pre-commit compensation", fn: CompensateFn },
			{ name: "post-commit cleanup", fn: CleanupFn },
			{ name: "recovery retention", fn: RetainFn }
		] {
		Fn := Spec.fn
		if (Fn is Integer) && Fn == 0
			continue
		if HasMethod(Fn, "Call")
			continue
		Valid := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. Spec.name . " callback is not callable"
		if (Spec.name == "pre-commit compensation"
				|| Spec.name == "recovery retention")
			StateUnchanged := false
	}
	if !((RollbackUpdates is Integer) && RollbackUpdates == 0)
			&& !(RollbackUpdates is Array) {
		Valid := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. "durable rollback updates must be an Array"
		StateUnchanged := false
	}
	return Valid
}

_ConfigRunRecoveryRetention(RetainFn, Stage, &FailureDetail, &StateUnchanged) {
	if (RetainFn is Integer) && RetainFn == 0
		return true
	if !HasMethod(RetainFn, "Call") {
		StateUnchanged := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. "recovery retention callback is not callable"
		return false
	}
	Retained := false
	try Retained := RetainFn.Call(Stage)
	catch as Err {
		StateUnchanged := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. "recovery retention raised an error: " . Err.Message
		return false
	}
	if !(Retained is Integer) || Retained != 1 {
		StateUnchanged := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. "recovery retention was refused"
		return false
	}
	return true
}

; Undo a reversible effect that had to be prepared before the durable writer
; (for example reserving a replacement native hotkey Off). This runs before ownership
; is released and before a notifier can yield, so no observer sees a failed
; transaction's prepared state after the user is told it was rejected.
_ConfigRunPrecommitCompensation(CompensateFn, &FailureDetail, &StateUnchanged) {
	if (CompensateFn is Integer) && CompensateFn == 0
		return true
	if !HasMethod(CompensateFn, "Call") {
		StateUnchanged := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. "pre-commit compensation callback is not callable"
		return false
	}
	Compensated := false
	try Compensated := CompensateFn.Call()
	catch as Err {
		StateUnchanged := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. "pre-commit compensation raised an error: " . Err.Message
		return false
	}
	if !(Compensated is Integer) || Compensated != 1 {
		StateUnchanged := false
		FailureDetail .= (FailureDetail != "" ? "; " : "")
			. "pre-commit compensation was refused or returned a malformed status"
		return false
	}
	return true
}

; Timer-owned full saves drain an existing generation; they never create a new
; one. A stale one-shot left behind by a synchronous reload barrier is therefore
; a no-op. Failed writes keep their generation pending and retry with backoff.
_SaveFullConfigDeferred(WriterFn := 0, TimerFn := 0, NotifyFn := 0,
		CollectFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _SaveFullConfigDeferred(WriterFn, TimerFn, NotifyFn,
			CollectFn)
		finally Critical(InheritedCritical)
	}
	global CONFIG_SAVE_FAILED, CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS
	_ConfigFullSaveTimerStarted()
	if !_ConfigFullSaveHasPending()
		return true
	Result := _ConfigDrainFullSave(WriterFn, TimerFn, 0, CollectFn)
	if (Result = CONFIG_SAVE_FAILED) {
		_ConfigReportDeferredFullSaveFailure(NotifyFn)
		_ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS, TimerFn)
	}
	return Result
}

_ConfigReportDeferredFullSaveFailure(NotifyFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ConfigReportDeferredFullSaveFailure(NotifyFn)
		finally Critical(InheritedCritical)
	}
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if (State.reported_failure_generation >= State.requested_generation)
			return false
		State.reported_failure_generation := State.requested_generation
	} finally {
		Critical(PreviousCritical)
	}
	return ConfigReportPersistenceFailure(
		"the deferred full configuration save", NotifyFn, "", false)
}

; Applies canonical feature entries to a detached candidate and appends their
; TOML triples to the caller-owned batch. No live Map is touched here.
_ConfigStageFeatureEntries(FeaturesTarget, Entries, Updates) {
	Applied := 0
	for Entry in Entries {
		V2Path := Entry["path"]
		Value := Entry["value"]
		Prop := Entry.Has("prop") ? Entry["prop"] : ""
		Loc := FeatureLocateV2(FeaturesTarget, V2Path, Prop)
		if !(Loc is Map) {
			try LoggerWarn("Config", "Could not stage unresolved feature path '{1}'.", V2Path)
			continue
		}
		Loc["v2_node"][Loc["key"]] := Value
		Updates.Push(_ConfigSparseOperation(Loc["section"], Loc["key"], Value))
		Applied += 1
	}
	return Applied
}

; Seeds a runtime-discovered personal section only in the detached candidate.
_ConfigSeedPersonalHotstring(FeaturesTarget, SectionName) {
	SectionName := StrLower(SectionName)
	if !FeaturesTarget.Has("hotstrings")
		return false
	if !FeaturesTarget["hotstrings"].Has("personal")
		FeaturesTarget["hotstrings"]["personal"] := Map()
	if !FeaturesTarget["hotstrings"]["personal"].Has(SectionName) {
		Path := "hotstrings.personal." . SectionName
		FeaturesTarget["hotstrings"]["personal"][SectionName] := Map(
			"enabled", ManifestDefaultFor(Path . ".enabled"),
			ConfigLeaf.TIME_ACTIVATION_SECONDS, ManifestDefaultFor(Path . ".time_activation_seconds"))
	}
	return true
}

IsCategoryAllEnabled(Categories) {
	if (Categories.Length == 0)
		return true
	for Cat in Categories {
		if !IsCategoryGated(Cat)
			return false
	}
	return true
}

; Detached transaction candidates must not share mutable Maps or Arrays with
; either the desired state or the effective runtime.
_HSDeepCloneMap(M) {
		if M is Array {
				Out := []
				for V in M
						Out.Push(_HSDeepCloneMap(V))
				return Out
		}
		if (Type(M) != "Map") {
				return M
		}
		Out := Map()
		for K, V in M {
				Out[K] := _HSDeepCloneMap(V)
		}
		return Out
}

; Resolves a category gate against a detached candidate rather than the live
; global Map, so master-gate application can finish before the atomic publish.
_ConfigCandidateCategoryEnabled(CategoryTarget, Category) {
		global CATEGORY_FOLLOWS_HOTSTRINGS_MASTER
		if CATEGORY_FOLLOWS_HOTSTRINGS_MASTER.Has(Category)
				Category := "Hotstrings"
		if CategoryTarget.Has(Category)
				return CategoryTarget[Category]
		return ManifestDefaultFor("category_enabled." . _CategoryEnabledKey(Category))
}

; Whether a category gate covers hotstrings only, so flipping it rebuilds the
; registry in-process instead of reloading. RegisterAllHotstrings re-evaluates
; every section from the published Features, the Ê dead key and the « … » rule
; included (HSE raw-callback hotstrings since their move off Hotstring()), and
; re-runs UserHotstringsInit, which opens or closes the programmable hotstrings
; from the gate just published. Every hotstring category and the Hotstrings
; master therefore apply live; until 2026-12-12 a gate over the dead key, the
; « … » rule or the programmable hotstrings reloaded while that section was on.
; @param Category {String} Native category id.
; @returns {Boolean}
_IsLiveHotstringCategory(Category) {
		global CATEGORY_FOLLOWS_HOTSTRINGS_MASTER
		return Category == "Hotstrings" || CATEGORY_FOLLOWS_HOTSTRINGS_MASTER.Has(Category)
				|| _MG_LoadSubCategories().Has(Category)
}

ToggleCategoryAllFeatures(Category, Value, WriterFn := 0, NotifyFn := 0, ApplyFn := 0, RebuildFn := 0, EmulationFn := 0) {
	global ConfigurationFile
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return ToggleCategoryAllFeatures(Category, Value, WriterFn, NotifyFn, ApplyFn, RebuildFn, EmulationFn)
		finally Critical(InheritedCritical)
	}
	Bool := (Value = true or Value = 1)
	if !ConfigCommitBuilt(ConfigurationFile, "the '" . Category . "' category toggle",
			_ConfigBuildCategoryIntentPlan.Bind(Category, Bool), WriterFn, NotifyFn)
		return false
	if HasMethod(ApplyFn, "Call")
		return ApplyFn.Call()
	if _IsLiveHotstringCategory(Category) {
		LoggerStart("Menu", "Applying live category toggle for {1}…", Category)
		RebuildHotstringsLive()
		LoggerSuccess("Menu", "Live category toggle applied for {1}.", Category)
		return true
	}
	; The key combination hotkeys are static and ask KeyCombinationsAreOn, which
	; reads the gate just published, at each press: nothing to rebuild but the menu.
	if (Category == "KeyCombinations") {
		LoggerInfo("Menu", "Category {1} switched {2} live, without a reload.", Category, Bool ? "on" : "off")
		return MenuFollowLiveChange("Menu", RebuildFn)
	}
	; The commit published the projected TapHold: every tap-hold hotkey asks it at
	; each press, as after a tap-hold command.
	if (Category == "TapHolds") {
		LoggerInfo("Menu", "Category {1} switched {2} live, without a reload.", Category, Bool ? "on" : "off")
		return _TH_FollowTapHoldMenu("category_switch", "", RebuildFn)
	}
	; The keyboard slots and the sequences follow the gate just published; the other
	; shortcut layers ask it at each press. One that cannot follow leaves the reload
	; as the only owner of a coherent state.
	if (Category == "Shortcuts") {
		if KeyboardShortcutsFollowCategory() && ShortcutSequencesFollowCategory() {
			LoggerInfo("Menu", "Category {1} switched {2} live, without a reload.", Category, Bool ? "on" : "off")
			return MenuFollowLiveChange("Menu", RebuildFn)
		}
		LoggerError("Menu", "Category {1} switched {2}, but its keyboard slots could not follow live: reloading.",
			Category, Bool ? "on" : "off")
		return ReloadPreservingSuspend()
	}
	; The Layout category gates the Ergopti emulation, whose hotkeys their owner
	; turns on or off (LayoutEmulationFollow); every other layout layer asks the
	; gate at each press. A flip that cannot follow leaves the reload.
	if (Category == "Layout") {
		if (HasMethod(EmulationFn, "Call") ? EmulationFn : LayoutEmulationFollow).Call() == true {
			LoggerInfo("Menu", "Category {1} switched {2} live, without a reload.", Category, Bool ? "on" : "off")
			return MenuFollowLiveChange("Menu", RebuildFn)
		}
		LoggerError("Menu", "Category {1} switched {2}, but the Ergopti emulation could not follow live: reloading.",
			Category, Bool ? "on" : "off")
		return ReloadPreservingSuspend()
	}
	LoggerError("Menu", "Category {1} switched {2} has no live owner: reloading.", Category, Bool ? "on" : "off")
	return ReloadPreservingSuspend()
}

; The lease is already held before reading desired, effective, or category state.
_ConfigBuildCategoryIntentPlan(Category, Bool) {
	global Features, TapHold, CategoryEnabled
	Desired := _HSDeepCloneMap(MasterGateDesiredFeatures(Features))
	DesiredTapHold := _HSDeepCloneMap(MasterGateDesiredTapHold(TapHold))
	CandidateCategories := CategoryEnabled.Clone()
	if !CandidateCategories.Has(Category)
		throw Error("Unknown category gate: " . Category)
	CandidateCategories[Category] := Bool
	Projected := _HSDeepCloneMap(Desired)
	ProjectedTapHold := _HSDeepCloneMap(DesiredTapHold)
	ApplyMasterGatesToFeatures(Projected, ProjectedTapHold,
		(Name) => _ConfigCandidateCategoryEnabled(CandidateCategories, Name))
	RuntimePatches := []
	CandidateTapHold := 0
	switch Category {
		case "Layout", "Shortcuts", "Hotstrings":
			Root := StrLower(Category)
			if Projected.Has(Root)
				RuntimePatches.Push({ target: Features, key: Root, value: Projected[Root] })
		case "KeyCombinations":
			; Its families live under Features["shortcuts"], which it alone gates.
			if Projected.Has("shortcuts")
				RuntimePatches.Push({ target: Features, key: "shortcuts", value: Projected["shortcuts"] })
		case "TapHolds":
			CandidateTapHold := ProjectedTapHold
		default:
			Root := _CategoryEnabledKey(Category)
			if !Projected.Has("hotstrings") || !Projected["hotstrings"].Has(Root)
				throw Error("Unknown hotstring category state: " . Category)
			RuntimePatches.Push({ target: Features["hotstrings"], key: Root, value: Projected["hotstrings"][Root] })
	}
	Updates := [_ConfigSparseOperation(ConfigLeaf.CATEGORY_ENABLED, _CategoryEnabledKey(Category), Bool)]
	return { updates: Updates, publish: _ConfigPublishDesiredState.Bind(Desired,
		RuntimePatches, CandidateCategories, CandidateTapHold) }
}

; Publishing is a bounded reference swap. No filesystem, manifest, or native
; acquisition runs while the input thread is excluded.
_ConfigPublishDesiredState(Desired, RuntimePatches, CandidateCategories := 0, CandidateTapHold := 0) {
	global TapHold, CategoryEnabled
	PreviousCritical := Critical("On")
	try {
		MasterGateState()["features"] := Desired
		for Patch in RuntimePatches
			Patch.target[Patch.key] := Patch.value
		if CandidateCategories is Map
			CategoryEnabled := CandidateCategories
		if CandidateTapHold is Map
			TapHold := CandidateTapHold
	} finally Critical(PreviousCritical)
}

/**
 * « Check all » / « uncheck all » of one category submenu: the sections that
 * submenu draws, never a section an extension draws in its own submenu, and
 * the category gate with them, as the shared category scope plans it.
 * @param {String} V1Cat Native category id.
 * @param {Integer} Enable Explicit Boolean posture.
 * @param {Map} Options Optional "live" and "reload" ports for isolated tests.
 * @returns {Integer} True once written and applied (live) or reloading.
 */
ToggleCategoryAllSections(V1Cat, Enable, Options := unset) {
	return _ConfigCommitHotstringIntent("category", V1Cat, Enable,
		"the '" . V1Cat . "' section toggle", IsSet(Options) ? Options : Map())
}

/**
 * « Check all » / « uncheck all » of the dynamic hotstrings submenu. The
 * programmable hotstrings run the user's own code through their own start and
 * cancellation owner, so only their dedicated row switches them.
 * @param {Integer} Enable Explicit Boolean posture for every dynamic family.
 * @param {Map} Options Optional "live" and "reload" ports for isolated tests.
 * @returns {Integer} True once written and applied (live) or reloading.
 */
ToggleDynamicAllSections(Enable, Options := unset) {
	return _ConfigCommitHotstringIntent("dynamic", "", Enable,
		"the dynamic-hotstring section toggle", IsSet(Options) ? Options : Map())
}

; Select one language pack, its sections and its category gates, in a single
; transaction. The Hotstrings master above it is never changed.
ToggleLanguageAllSections(Pack, Enable, Options := unset) {
	return _ConfigCommitHotstringIntent("language", Pack, Enable,
		"the '" . Pack["id"] . "' language toggle", IsSet(Options) ? Options : Map())
}

; Personal section paths come from discovered TOML names; selection remains
; editable while the Hotstrings or Personal master is disabled.
HS_TogglePersonalAllSections(Enable, Options := unset) {
	return _ConfigCommitHotstringIntent("personal", "", Enable,
		"the personal-hotstring section toggle", IsSet(Options) ? Options : Map())
}

/**
 * Switches on the personal sections the user has just created. Undeclared
 * personal sections are neutral-off like every absent setting, so a category
 * created in an editor never loaded its hotstrings and a bundled trigger kept
 * firing over them (issue #96). Creating one is the user's choice to use it.
 * @param {Array} Sections Section names already committed to the personal file.
 * @param {Map} Options Optional "live" / "reload" continuations.
 * @returns {Integer} True when the selection was written and applied.
 */
HS_EnableNewPersonalSections(Sections, Options := unset) {
	if !(Sections is Array) || !Sections.Length
		throw ValueError("New personal sections are required.")
	return _ConfigCommitHotstringIntent("personal", Sections, true,
		"the new personal-hotstring section", IsSet(Options) ? Options : Map())
}

/**
 * The sections a save adds to the personal file, in their new order.
 * @param {Array} Before Section names on disk before the save.
 * @param {Array} After Section names the save commits.
 * @returns {Array} Names in After absent from Before (case-insensitive).
 */
HS_PersonalSectionsAdded(Before, After) {
	Known := Map()
	Known.CaseSense := false
	for Name in Before
		Known[Name] := true
	Added := []
	for Name in After {
		if Name is String && Name != "-" && !Known.Has(Name) {
			Known[Name] := true
			Added.Push(Name)
		}
	}
	return Added
}

/**
 * The manifest paths of the sections a bundled category's own submenu draws:
 * every declared section except those a layout extension binds, which its
 * « Hotstrings <extension> » submenu draws instead (InitSubMenus).
 * @param {String} V1Cat Native category id.
 * @returns {Array} Canonical v2 section paths, in manifest order.
 */
_HS_CategoryOwnSectionPaths(V1Cat) {
	global _LegacyTopCategoryMap
	if !_LegacyTopCategoryMap.Has(V1Cat)
		throw Error("Unknown hotstring category: " . V1Cat)
	Bound := HotstringsBoundSections(V1Cat)
	Paths := []
	for Entry in ManifestFeaturesForSection(_LegacyTopCategoryMap[V1Cat]) {
		Parts := StrSplit(Entry["path"], ".")
		if !Bound.Has(StrLower(Parts[Parts.Length]))
			Paths.Push(Entry["path"])
	}
	return Paths
}

/**
 * Whether the in-process rebuild applies every switched path, as it does for
 * one section's checkbox; a gate flip follows ToggleCategoryAllFeatures' rule.
 * @param {Array} Paths Switched v2 section paths.
 * @param {Array} FlippedGates Categories whose gate changes.
 * @returns {Integer} True when no path needs a reload.
 */
_HS_SelectionAppliesLive(Paths, FlippedGates) {
	for Gate in FlippedGates
		if !_IsLiveHotstringCategory(Gate)
			return false
	for Path in Paths {
		Parts := StrSplit(Path, ".")
		if Parts.Length != 3 || Parts[1] != "hotstrings" || Path == ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE
			return false
	}
	return true
}

; Section selection never changes the Hotstrings master. A selection the live
; rebuild covers applies in-process, like one section's checkbox: a reload
; restarted the whole driver for every bulk click (2026-10-17: one click took
; the driver away for minutes and every click queued behind it was refused).
_ConfigCommitHotstringIntent(Kind, Selector, Enable, Context, Options := unset) {
	global ConfigurationFile
	if !IsSet(Options)
		Options := Map()
	if !(Enable is Integer) || (Enable != 0 && Enable != 1)
		throw TypeError("A hotstring selection requires an explicit Boolean posture.")
	Plan := 0
	Build() {
		Plan := _ConfigBuildHotstringIntentPlan(Kind, Selector, Enable)
		return Plan
	}
	if !ConfigCommitBuilt(ConfigurationFile, Context, Build)
		return false
	if !Plan.live
		return Options.Get("reload", ReloadPreservingSuspend).Call()
	try LoggerInfo("Menu", "Hotstring selection ({1}) of {2} section(s) applied in-process.",
		Context, Plan.paths.Length)
	return Options.Get("live", RebuildHotstringsLive).Call()
}

; Scope enumeration and personal discovery occur under the same owner as write
; and publication, avoiding a stale pre-lease snapshot during another edit.
_ConfigBuildHotstringIntentPlan(Kind, Selector, Bool) {
	global Features, TapHold, CategoryEnabled, _LegacyTopCategoryMap, ScriptInformation
	Desired := _HSDeepCloneMap(MasterGateDesiredFeatures(Features))
	Entries := []
	Gates := []
	switch Kind {
		case "category":
			; The submenu's own sections and its gate, which the shared category
			; scope switches with them: that gate is drawn only as the parent row's
			; tick, which no tray can click.
			for Path in _HS_CategoryOwnSectionPaths(Selector)
				Entries.Push(Map("path", Path, "value", Bool))
			Gates.Push(Selector)
		case "dynamic":
			; Discover the canonical families inside the admitted lease, independent
			; of a menu preview or the mixed legacy tray map. There is no extra gate.
			; The programmable hotstrings keep their own start/cancel owner.
			for Entry in ManifestFeaturesForSection(ConfigKey.HOTSTRINGS_DYNAMIC)
				if Entry["path"] != ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE
					Entries.Push(Map("path", Entry["path"], "value", Bool))
		case "language":
			; Each category's own sections, as its submenu draws them, and each
			; category gate: a parent switch sets every switch below it, as the
			; shared scope plans a multi-category selection (bulk_scope_vectors
			; « enable-language »). Sections alone left a closed gate showing 0.
			for Category in Selector["categories"] {
				for Path in _HS_CategoryOwnSectionPaths(Category["v1"])
					Entries.Push(Map("path", Path, "value", Bool))
				Gates.Push(Category["v1"])
			}
		case "personal":
			PersonalPath := ScriptInformation.Get("PersonalTomlPath", "")
			if PersonalPath == "" || !FSExists(PersonalPath)
				throw Error("Personal hotstring configuration is unavailable.")
			; A menu preview must not freeze a later admitted scope inventory.
			; An Array selector names the only sections to switch; each must
			; still be in the file read under this lease.
			OnDisk := ReadPersonalToml(true)["sections_order"]
			Wanted := 0
			if Selector is Array {
				Wanted := Map()
				Wanted.CaseSense := false
				for Name in Selector
					Wanted[Name] := true
			}
			for Section in OnDisk {
				if Section == "-" || (Wanted is Map && !Wanted.Has(Section))
					continue
				if Wanted is Map
					Wanted.Delete(Section)
				_ConfigSeedPersonalHotstring(Desired, Section)
				Entries.Push(Map("path", "hotstrings.personal." . StrLower(Section), "value", Bool))
			}
			if Wanted is Map && Wanted.Count
				throw Error("A selected personal section is not in the personal file.")
		default:
			throw Error("Unknown hotstring scope: " . Kind)
	}
	if !Entries.Length
		throw Error("The hotstring scope contains no configurable sections.")
	Updates := []
	if _ConfigStageFeatureEntries(Desired, Entries, Updates) != Entries.Length
		throw Error("A hotstring scope feature could not be resolved.")
	CandidateCategories := 0, FlippedGates := []
	for Gate in Gates {
		if !CategoryEnabled.Has(Gate)
			throw Error("Unknown category gate: " . Gate)
		if CategoryEnabled[Gate] != Bool {
			if !(CandidateCategories is Map)
				CandidateCategories := CategoryEnabled.Clone()
			CandidateCategories[Gate] := Bool
			FlippedGates.Push(Gate)
			Updates.Push(_ConfigSparseOperation(ConfigLeaf.CATEGORY_ENABLED, _CategoryEnabledKey(Gate), Bool))
		}
	}
	Projected := _HSDeepCloneMap(Desired)
	ApplyMasterGatesToFeatures(Projected, Map(), CandidateCategories is Map
		? (Name) => _ConfigCandidateCategoryEnabled(CandidateCategories, Name) : IsCategoryGated)
	CandidateFeatures := _HSDeepCloneMap(Features)
	RuntimePatches := []
	NewPersonalRoot := false
	for Entry in Entries {
		Path := Entry["path"]
		if SubStr(Path, 1, StrLen("hotstrings.personal.")) == "hotstrings.personal."
			_ConfigSeedPersonalHotstring(CandidateFeatures, SubStr(Path, StrLen("hotstrings.personal.") + 1))
		Loc := FeatureLocateV2(CandidateFeatures, Path)
		ProjectedLoc := FeatureLocateV2(Projected, Path)
		if !(Loc is Map) || !(ProjectedLoc is Map)
			throw Error("A hotstring runtime path could not be resolved: " . Path)
		Loc["v2_node"][Loc["key"]] := ProjectedLoc["v2_node"][ProjectedLoc["key"]]
		Current := FeatureLocateV2(Features, Path)
		if Current is Map {
			RuntimePatches.Push({ target: Current["v2_node"], key: Current["key"], value: Loc["v2_node"][Loc["key"]] })
		} else if Features["hotstrings"].Has("personal") {
			Section := SubStr(Path, StrLen("hotstrings.personal.") + 1)
			RuntimePatches.Push({ target: Features["hotstrings"]["personal"], key: Section,
				value: CandidateFeatures["hotstrings"]["personal"][Section] })
		} else {
			NewPersonalRoot := true
		}
	}
	if NewPersonalRoot
		RuntimePatches.Push({ target: Features["hotstrings"], key: "personal", value: CandidateFeatures["hotstrings"]["personal"] })
	for FlippedGate in FlippedGates {
		; A gate zeroes or restores every section of its category, the ones an
		; extension draws included, exactly as ToggleCategoryAllFeatures projects.
		Root := SubStr(_LegacyTopCategoryMap[FlippedGate], StrLen("hotstrings.") + 1)
		if !Projected["hotstrings"].Has(Root) || !Features["hotstrings"].Has(Root)
			throw Error("Unknown hotstring category state: " . FlippedGate)
		RuntimePatches.Push({ target: Features["hotstrings"], key: Root, value: Projected["hotstrings"][Root] })
	}
	Paths := []
	for Entry in Entries
		Paths.Push(Entry["path"])
	return { updates: Updates, paths: Paths, live: _HS_SelectionAppliesLive(Paths, FlippedGates),
		publish: _ConfigPublishDesiredState.Bind(Desired, RuntimePatches, CandidateCategories) }
}

_CategoryEnabledKey(Category) {
		switch Category {
				case "Layout":     return "layout"
				case "Shortcuts":  return "shortcuts"
				case "Hotstrings": return "hotstrings"
				case "TapHolds":   return ConfigLeaf.TAP_HOLDS
				case "KeyCombinations": return "key_combinations"
				; Hotstring sub-category gates — snake_case to match the v2 schema.
				case "DistancesReduction": return ConfigLeaf.DISTANCES_REDUCTION
				case "SFBsReduction":      return ConfigLeaf.SFBS_REDUCTION
				case "MagicKey":           return ConfigLeaf.MAGIC_KEY
		}
		; Language-pack gates are keyed by their group id ("french_autocorrection");
		; the table is filled when the boot seeds those gates.
		if IsSet(HS_LANGUAGE_GATE_KEYS) and HS_LANGUAGE_GATE_KEYS.Has(Category)
				return HS_LANGUAGE_GATE_KEYS[Category]
		return StrLower(Category)
}

_ConfigCollectFullSaveUpdates(FeaturesSource := unset, MenuSource := unset) {
		global Features, ScriptInformation, ScriptShortcutAssignments
		global GestureAssignments, KeyboardShortcutAssignments
		global LOGGER_MIN_LEVEL, LOGGER_DEFAULT_LEVEL
		global _LLM_Menu_Loaded, _LLM_Menu
		global CategoryEnabled
		global UPDATER_CHANNEL, UPDATER_CHECK_INTERVAL
		global UPDATER_INI_SECTION, UPDATER_INI_KEY, UPDATER_INI_INTERVAL_KEY
		global _IniCache, KEYBOARD_SHORTCUT_DEFAULTS
		Updates := []
		HasFeatureCandidate := IsSet(FeaturesSource)
		FeatureState := HasFeatureCandidate ? FeaturesSource
			: (IsSet(Features) ? Features : false)
		HasMenuCandidate := IsSet(MenuSource)
		MenuState := HasMenuCandidate ? MenuSource
			: (IsSet(_LLM_Menu) ? _LLM_Menu : false)
		MenuReady := HasMenuCandidate
			|| (IsSet(_LLM_Menu_Loaded) && _LLM_Menu_Loaded)
		if (FeatureState is Map) {
				; Full-save collection is speculative until TOML_BatchWrite commits. Keep
				; LLM menu reconciliation detached so a refused writer cannot publish a
				; state that only existed in the failed serialization candidate.
				FeatureSnapshot := _HSDeepCloneMap(MasterGateDesiredFeatures(FeatureState))
				; The dedicated category owner below is authoritative for master gates.
				if FeatureSnapshot.Has(ConfigLeaf.CATEGORY_ENABLED)
						FeatureSnapshot.Delete(ConfigLeaf.CATEGORY_ENABLED)
				if IsSet(_LLM_Menu_SyncToFeatures)
						&& MenuReady && (MenuState is Map)
						&& !_LLM_Menu_SyncToFeatures(FeatureSnapshot, MenuState)
						throw Error("LLM menu state could not be reconciled into the full-save candidate")
				_CollectFeatureUpdates(Updates, "", FeatureSnapshot)
				; The version the boot migration reads (settings/engine/migration/migrate.ahk).
				Updates.Push({ Section: ConfigLeaf._META, Key: "schema_version", Value: ConfigMigrateCurrentVersion() })
		}
		; The configured locale, "" (the neutral, absent row) when none was chosen.
		Updates.Push({ Section: "script", Key: "locale", Value: I18nConfiguredLocale() })
		Updates.Push({ Section: "script", Key: ConfigLeaf.LOG_LEVEL, Value: IsSet(LOGGER_MIN_LEVEL) ? LOGGER_MIN_LEVEL : LOGGER_DEFAULT_LEVEL })
		; An untouched magic key stays sparse: its default follows the layout that
		; types (feature_state.ahk), so writing it would pin today's layout.
		if (IsSet(_IniCache) && IniCacheGet(_IniCache, "hotstrings", ConfigLeaf.TRIGGER_CHAR) != "_")
				|| ScriptInformation["MagicKey"] != ScriptInformation["MagicKeyDefault"]
				Updates.Push({ Section: "hotstrings", Key: ConfigLeaf.TRIGGER_CHAR, Value: ScriptInformation["MagicKey"] })
		if IsSet(ScriptShortcutAssignments) {
				for Slot, Action in ScriptShortcutAssignments
						Updates.Push({ Section: ConfigKey.SHORTCUTS_SCRIPT_CONTROL, Key: Slot, Value: Action })
		}
		if IsSet(KeyboardShortcutAssignments)
				CollectKeyboardShortcutUpdates(Updates, KeyboardShortcutAssignments,
						_IniCache.Get(ConfigKey.SHORTCUTS_KEYBOARD, Map()), KEYBOARD_SHORTCUT_DEFAULTS)
		if IsSet(GestureAssignments) {
				for Slot, Action in GestureAssignments
						Updates.Push({ Section: "gestures", Key: Slot, Value: Action })
		}
		apps := []
		for proc, _ in MetricsFilters.disabled_apps
				apps.Push(proc)
		Updates.Push({ Section: "metrics", Key: "enabled", Value: TOML_Bool(MetricsShortcuts.enabled) })
		Updates.Push({ Section: "metrics", Key: ConfigLeaf.PRIVATE_FILTER_ENABLED, Value: TOML_Bool(MetricsFilters.private_browsing) })
		Updates.Push({ Section: "metrics", Key: ConfigLeaf.SECURE_FILTER_ENABLED, Value: TOML_Bool(MetricsFilters.secure_field) })
		Updates.Push({ Section: "metrics", Key: ConfigLeaf.SYSTEM_AUTH_FILTER_ENABLED, Value: TOML_Bool(MetricsFilters.system_auth) })
		Updates.Push({ Section: "metrics", Key: "encrypt", Value: TOML_Bool(MetricsFilters.encrypt) })
		Updates.Push({ Section: "metrics", Key: ConfigLeaf.DISABLED_APPS, Value: apps })
		Updates.Push({ Section: "metrics", Key: WPMWidgetConst.CFG_VISIBLE, Value: WPMWidget.visible })
		Updates.Push({ Section: "metrics", Key: WPMWidgetConst.CFG_COLORS, Value: WPMWidget.use_colors })
		Updates.Push({ Section: "metrics", Key: WPMWidgetConst.CFG_GRAPH, Value: WPMWidget.show_graph })
		Updates.Push({ Section: "metrics", Key: ConfigLeaf.WPM_MENUBAR_VISIBLE, Value: WPMTrayReadout.running })
		Updates.Push({ Section: "metrics", Key: ConfigLeaf.WPM_MENUBAR_COLORS, Value: WPMTrayReadout.use_colors })
		; The flat [llm] keys below round-trip through _LLM_Menu DIRECTLY (not via
		; Features), so the _LLM_Menu_SyncToFeatures gate above does not cover them. The
		; boot-armed SaveFullConfig timer fires ~0-100 ms after _DriverReady, while
		; LLM_Menu_Init runs seconds later at the end of the deferred menu build — so
		; without this dedicated gate the first flush writes module defaults
		; (onboarding_seen=0, empty overrides, default ollama_port/…)
		; over the user's saved values. Skipping is safe: TOML_BatchWrite preserves keys
		; it does not re-collect, so the on-disk values survive until the menu has loaded.
		if (MenuReady && (MenuState is Map)) {
				if !IsSet(_LLM_Menu_AppendOwnedPersistedUpdates)
						throw Error("The LLM persistence collector is unavailable")
				_LLM_Menu_AppendOwnedPersistedUpdates(Updates, MenuState)
		}
		if IsSet(CategoryEnabled) {
				for _CatName, _CatBool in CategoryEnabled
						Updates.Push({ Section: ConfigLeaf.CATEGORY_ENABLED, Key: _CategoryEnabledKey(_CatName), Value: TOML_Bool(_CatBool) })
		}
		if IsSet(UPDATER_CHECK_INTERVAL)
				Updates.Push({ Section: UPDATER_INI_SECTION, Key: UPDATER_INI_INTERVAL_KEY, Value: UPDATER_CHECK_INTERVAL })
		if IsSet(UPDATER_CHANNEL)
				Updates.Push({ Section: UPDATER_INI_SECTION, Key: UPDATER_INI_KEY, Value: UPDATER_CHANNEL })
		return _ConfigKeepOutdatedEntries(_ConfigLastRowWins(_ConfigSparseUpdates(Updates)))
}

; The feature walk collects rows a dedicated owner below it overrules (the magic
; key, the personal file controls). The writer refuses two rows on one path, so the
; overruling is settled here, where the order means something.
_ConfigLastRowWins(Updates) {
	Last := Map()
	Last.CaseSense := "On"
	for Index, Update in Updates
		Last[_TOML_ConfigPathName(_TOML_ConfigPath(Update.Section, Update.Key))] := Index
	Kept := []
	for Index, Update in Updates
		if Last[_TOML_ConfigPathName(_TOML_ConfigPath(Update.Section, Update.Key))] == Index
			Kept.Push(Update)
	return Kept
}

; Manifest comparison uses native values; Boolean serialization sentinels belong
; to the final typed writer boundary, after neutral-value deletion is decided.
_ConfigSparseOperation(Section, Key, Value) {
	NativeValue := Value is TOML_Bool ? Value.Value : Value
	return ManifestConfigSparseOperation(Section, Key, NativeValue)
}

; Neutral values delete their previous override in the same atomic batch.
; Schema metadata is owned by migration and is never a user feature default.
_ConfigSparseUpdates(Updates) {
	Sparse := []
	for Update in Updates {
		OwnedElsewhere := TomlConfigSectionSkipKind(Update.Section) == "foreign"
			|| (TomlConfigForeignOwner(Update.Section, Update.Key) != ""
				&& !(ManifestFindEntryByPath(Update.Section . "." . Update.Key) is Map))
		if OwnedElsewhere || (Update.HasOwnProp("Delete") && Update.Delete == 1)
			Sparse.Push(Update)
		else
			Sparse.Push(_ConfigSparseOperation(Update.Section, Update.Key, Update.Value))
	}
	return Sparse
}

; A value the boot load ignored as outdated stays on disk until the user
; removes it with the configuration cleanup, which backs the file up first, or
; chooses a new value for that setting. A full save carrying only the neutral
; value the outdated entry left in memory would erase it silently and leave
; the cleanup nothing to list, so that update is dropped; any other value is
; the user's new choice and replaces the outdated one.
_ConfigKeepOutdatedEntries(Updates) {
	global _ConfigBootOutdatedEntries
	if !IsSet(_ConfigBootOutdatedEntries) || _ConfigBootOutdatedEntries.Count == 0
		return Updates
	Kept := []
	for Update in Updates {
		if _ConfigBootOutdatedEntries.Has(Update.Section . "`n" . Update.Key)
				&& _ConfigUpdateIsNeutral(Update)
			continue
		Kept.Push(Update)
	}
	return Kept
}

; Whether an update only restores its setting's manifest default: a deletion,
; or a value the sparse writer would turn into one.
_ConfigUpdateIsNeutral(Update) {
	if Update.HasOwnProp("Delete")
		return (Update.Delete is Integer) && Update.Delete == 1
	try Sparse := _ConfigSparseOperation(Update.Section, Update.Key, Update.Value)
	catch as Err {
		; No manifest default to compare with: the value is an explicit choice.
		try LoggerDebug("ConfigIO", "[{1}].{2} has no manifest default ({3}); its update is kept.",
			Update.Section, Update.Key, Err.Message)
		return false
	}
	return Sparse.HasOwnProp("Delete") && (Sparse.Delete is Integer) && Sparse.Delete == 1
}

; Targeted repairs and explicit reset do not serialize the incomplete boot tree.
; Every full-state producer, including detached candidates, shares this gate.
ConfigFullStateCanPersist() {
	global _ConfigBootReadFailed, _ConfigBootRejectedOverrides, ConfigurationFile
	PerfCount("config_io.full_state_can_persist")
	; The boot migration refused the file (a newer schema, a failed migration):
	; the loaded tree does not describe it, so it must never be serialized over it.
	if IsSet(ConfigurationFile) {
		if !ConfigSchemaCanPrepareWrite(ConfigurationFile) {
			try LoggerError("ConfigIO", "Refusing full-state persistence before a genuine current source/schema handoff.")
			return false
		}
		Refusal := TOML_WriteRefusal(ConfigurationFile)
		if (Refusal != "") {
			try LoggerError("ConfigIO", "Refusing full-state persistence: config.toml is read-only for this session ({1}).",
				Refusal)
			return false
		}
	}
	if IsSet(_ConfigBootReadFailed) && _ConfigBootReadFailed {
		try LoggerError("ConfigIO", "Refusing full-state persistence: config.toml could not be read at boot. Restart the driver once the file is readable.")
		return false
	}
	if IsSet(_ConfigBootRejectedOverrides) && _ConfigBootRejectedOverrides {
		try LoggerError("ConfigIO", "Refusing full-state persistence: boot rejected {1} override(s). Correct the configuration and restart before saving the loaded tree.",
			_ConfigBootRejectedOverrides)
		return false
	}
	return true
}

SaveFullConfig(WriterFn := 0, TimerFn := 0, RegisterRequest := true,
		ExistingOwner := 0, CollectFn := 0, &RequestedGeneration := 0, PreLeaseFn := 0) {
		InheritedCritical := A_IsCritical
		if InheritedCritical {
			; Collectors traverse live state and writers perform durable TOML I/O.
			; The path owner supplies serialization without freezing input dispatch.
			Critical("Off")
			try return SaveFullConfig(WriterFn, TimerFn, RegisterRequest,
				ExistingOwner, CollectFn, &RequestedGeneration, PreLeaseFn)
			finally Critical(InheritedCritical)
		}
		global ConfigurationFile
		global CONFIG_SAVE_FAILED, CONFIG_SAVE_OK, CONFIG_SAVE_DEFERRED
		global CONFIG_FULL_SAVE_RETRY_DELAY_MS, CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS
		; Guard: the driver must be fully initialised before writing config — prevents
		; a partial config flush triggered by the -500 ms boot timer from clobbering the
		; user's file with uninitialised defaults (e.g. before Features or GestureAssignments
		; have been populated by ApplyConfigToml and the deferred tray-menu build).
		global _DriverReady, _DriverBootTailPending
		; Guard: refuse to serialize the feature tree when boot could not READ an
		; existing config.toml. In that case ApplyConfigToml applied nothing and the
		; tree below is ManifestBuildFeaturesMap() DEFAULTS — writing it out replaces
		; the user's whole configuration with factory values. TOML_BatchWrite's own
		; TOML_ReadFailed guard cannot catch this: it re-parses at write time, and a
		; transient lock (sync client, AV scan, backup) has usually cleared by then,
		; so the write looks perfectly safe while the payload is already wrong.
		; Returns false — not a bare return — so a caller (and the regression test)
		; can tell "refused" from "deferred until ready" and from a completed save.
		PublicationDebt := IsSet(ConfigurationFile) && _ConfigPublicationHasRecoveryDebt(ConfigurationFile)
		if PublicationDebt && (RegisterRequest || HasMethod(WriterFn, "Call") || HasMethod(CollectFn, "Call")) {
			try LoggerError("ConfigIO", "A retained durable publication debt permits only a genuine default full-save reconciliation of existing requests.")
			return CONFIG_SAVE_FAILED
		}
		RequestedGeneration := 0
		if RegisterRequest {
			RequestedGeneration := _ConfigFullSaveRequest(true)
			if !RequestedGeneration {
				try LoggerError("ConfigIO", "Refusing a new full save after terminal or disk-reload authority was sealed.")
				return CONFIG_SAVE_FAILED
			}
		}
		; The exact requested intent survives a fresh source/schema refusal.
		; Admission still precedes every runtime collection and physical write.
		; A timer retry that finds the driver not ready yet can write nothing, so it does not
		; pay the admission (a registry deep compare of about 21 ms): the 100 ms retry ran it
		; 27 times per boot. A new request and every attempt once the driver is ready are
		; still admitted before anything is collected or written.
		; The request stays recorded early, but the write waits for the ready line: on
		; the boot's last message pump it stalled the tail of the boot by 860 ms.
		if !RegisterRequest && IsSet(_DriverBootTailPending) && _DriverBootTailPending && !PublicationDebt {
			PerfCount("config_io.save_retry_deferred_boot_tail")
			return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
				? CONFIG_SAVE_DEFERRED : CONFIG_SAVE_FAILED
		}
		if !RegisterRequest && !_DriverReady && !PublicationDebt {
			PerfCount("config_io.save_retry_deferred_before_admission")
			return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
				? CONFIG_SAVE_DEFERRED : CONFIG_SAVE_FAILED
		}
		; A retry that finds another configuration write in flight waits for it.
		; Its admission would read config.toml while that writer replaces it and
		; report a refusal for the very request the writer is settling: the boot
		; arms two tail retries, and the second fired inside the first one's write.
		if !RegisterRequest && !(ExistingOwner is Object) && !PublicationDebt
				&& _ConfigWriteLeaseTryAcquire("", "", 0) {
			PerfCount("config_io.save_retry_deferred_active_write")
			return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
				? CONFIG_SAVE_DEFERRED : CONFIG_SAVE_FAILED
		}
		if !PublicationDebt && !ConfigFullStateCanPersist() {
			return CONFIG_SAVE_FAILED
		}
		State := _ConfigFullSaveCoordinator()
		PreviousCritical := Critical("On")
		try {
			; Genuine accepted intent/debt cannot be abandoned by a public scalar
			; edit or valid replacement that merely looks already settled.
			if !_ConfigFullSaveCoordinatorDataAdmitted(State)
					|| (_ConfigFullSaveRequest(true, , 0)
						&& !_ConfigFullSaveRequest(true, , State, 2))
				return CONFIG_SAVE_FAILED
			if State.requested_generation <= State.settled_generation
				return CONFIG_SAVE_OK
			; A timer may acknowledge and clear the binding as soon as Critical
			; ends. Capture the path admission with the pending observation.
			; Both helpers inspect native data and lexical path keys only.
			BoundPath := _ConfigFullSaveBoundPath()
			BoundPathKey := State.bound_path_key
			SelectedPath := IsSet(ConfigurationFile) ? ConfigurationFile : 0
			BoundPathMatches := BoundPath != "" && (SelectedPath is String)
				&& _ConfigFullSavePathMatches(SelectedPath)
		} finally Critical(PreviousCritical)
		; A deferred generation belongs to the path that accepted it. Re-reading
		; ConfigurationFile here used to silently rebase old-path work onto a newly
		; selected config directory. Refuse before collecting live state: that state
		; may already describe the new path and must never overwrite the old file.
		if (BoundPath = "" || !BoundPathMatches) {
			try LoggerError("ConfigIO", "Refusing to rebase a pending full save from '{1}' onto '{2}'. Settle the original path before publishing a config relocation.",
				BoundPath, (SelectedPath is String) ? SelectedPath : "<invalid configuration path>")
			return CONFIG_SAVE_FAILED
		}
		; Preserve live relocation refusal before any readiness or lease retry.
		PreviousCritical := Critical("On")
		try {
			SelectedPath := IsSet(ConfigurationFile) ? ConfigurationFile : 0
			SelectedPathMatches := (SelectedPath is String)
				&& _ConfigWriteLeaseKey(SelectedPath) == BoundPathKey
		} finally Critical(PreviousCritical)
		if !SelectedPathMatches {
			try LoggerError("ConfigIO", "Refusing a full save after the selected configuration path changed.")
			return CONFIG_SAVE_FAILED
		}
		if !_DriverReady {
			return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
				? CONFIG_SAVE_DEFERRED
				: CONFIG_SAVE_FAILED
		}
		; Claim before reading ANY live global. Waiting here would deadlock: an AHK
		; callback that interrupted the owner cannot let that owner resume. Defer a
		; coalesced one-shot instead; it will collect the post-publication state.
		BorrowedOwner := ExistingOwner is Object
		if BorrowedOwner {
			if !_ConfigWriteLeaseOwns(ExistingOwner, BoundPath) {
				try LoggerError("ConfigIO", "Refusing a full save through a stale configuration owner.")
				return CONFIG_SAVE_FAILED
			}
			if FileReadActivityBusy(BoundPath)
				return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
					? CONFIG_SAVE_DEFERRED : CONFIG_SAVE_FAILED
			OwnerToken := ExistingOwner
		} else {
			; PreLeaseFn mirrors, in behavioural tests, a timer thread that interrupts
			; this caller here, between its pending check and its claim.
			if HasMethod(PreLeaseFn, "Call")
				PreLeaseFn.Call(BoundPath)
			OwnerToken := _ConfigWriteLeaseTryAcquire(BoundPath, "full")
		}
		if !(OwnerToken is Object) {
			return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
				? CONFIG_SAVE_DEFERRED
				: CONFIG_SAVE_FAILED
		}
		Result := CONFIG_SAVE_FAILED
		try {
				; The binding may have settled while this caller acquired its lease.
				; Compare the selected path independently of that cleared binding.
				PreviousCritical := Critical("On")
				try {
					SelectedPath := IsSet(ConfigurationFile) ? ConfigurationFile : 0
					SelectedPathMatches := (SelectedPath is String)
						&& _ConfigWriteLeaseKey(SelectedPath) == BoundPathKey
				} finally Critical(PreviousCritical)
				if !SelectedPathMatches {
					try LoggerError("ConfigIO", "Refusing a full save after the selected configuration path changed.")
					return CONFIG_SAVE_FAILED
				}
				; The pending check above ran before the claim. A deferred retry that
				; interrupted in between may have written and acknowledged this very
				; generation, which also retires its intent: the boot-intent check
				; below then read as "not admitted yet" and a drain reported DEFERRED
				; for committed work (startup smoke under load, 2026-11-22). Re-read
				; it now that no other writer can run.
				PreviousCritical := Critical("On")
				try SettledMeanwhile := _ConfigFullSaveCoordinatorDataAdmitted(State)
					&& State.requested_generation <= State.settled_generation
				finally Critical(PreviousCritical)
				if SettledMeanwhile
					return CONFIG_SAVE_OK
				TargetGeneration := _ConfigFullSaveCapture()
				if PublicationDebt {
					Reconciled := _ConfigPublicationReconcileFullSave(BoundPath, OwnerToken)
					if !Reconciled
						try LoggerError("ConfigIO", "The accepted full-save request conflicts with retained durable publication state; both remain pending until explicit reconciliation.")
					Result := Reconciled ? CONFIG_SAVE_OK : CONFIG_SAVE_FAILED
				} else {
				Phase := "source"
				try {
				SourceImage := 0
				if !HasMethod(WriterFn, "Call") {
					BootIntent := _ConfigFullSaveRequest(false, TargetGeneration, State, 3)
					if !(BootIntent is Object)
						return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
							? CONFIG_SAVE_DEFERRED : CONFIG_SAVE_FAILED
					; Bind full-snapshot preservation to one admitted generation
					; before collection can run callbacks or change live state.
					SourceImage := TOML_BuildConfigUpdatedContent(BoundPath, [])
					if !(SourceImage is Map) || SourceImage.Get("status", "") != "ok"
							|| SourceImage.Get("kind", "") != "rendered"
						throw Error("The full configuration source could not be admitted.")
					if BootIntent.optional && (!BootIntent.admitted
							|| SourceImage["source_present"] != BootIntent.present
							|| StrCompare(SourceImage["source_content"], BootIntent.source, true) != 0) {
						; Settled optional work is not committed work. Do not collect
						; stale RAM or produce a false user-facing "reverted" notice.
						if _ConfigFullSaveRequest(false, TargetGeneration, State, 4)
							return CONFIG_SAVE_OK
						return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
							? CONFIG_SAVE_DEFERRED : CONFIG_SAVE_FAILED
					}
					ObsoleteSource := ConfigFullSnapshotCaptureObsoleteSource(SourceImage["source_content"])
				}
				Phase := "collector"
				Updates := HasMethod(CollectFn, "Call")
						? CollectFn.Call()
						: _ConfigCollectFullSaveUpdates()
				if !(Updates is Array)
						throw TypeError("The full configuration collector must return an Array")
				Updates := _ConfigKeepOutdatedEntries(Updates)
				if SourceImage is Map
					Updates := ConfigFullSnapshotPreserveObsoleteSource(ObsoleteSource, Updates)
				Updates := _ConfigPrepareTypedUpdates(Updates)
				; Do NOT FileDelete before writing — TOML_BatchWrite already performs an
				; atomic write (temp file + rename). A FileDelete here creates a data-loss
				; window: if a Reload() or thread interrupt fires between the delete and the
				; write, the user's config is permanently gone with no replacement.
				if FileReadActivityBusy(BoundPath)
					return _ConfigArmFullSaveRetry(CONFIG_FULL_SAVE_RETRY_DELAY_MS, TimerFn)
						? CONFIG_SAVE_DEFERRED : CONFIG_SAVE_FAILED
				Phase := "writer"
				; RETURNED, not discarded. TOML_BatchWrite fails without throwing when
				; the staging file cannot be opened or the atomic replace is refused, and
				; every caller that dropped this boolean turned that into a silent no-op:
				; the live toggles mutate memory, re-init the engine and rebuild the menu
				; with no Reload, so memory, engine and menu all showed a state that never
				; reached disk — and the next restart silently undid it.
				if HasMethod(WriterFn, "Call")
					Written := WriterFn.Call(BoundPath, Updates)
				else
					; Ordinary saves own only collected settings; retired namespaces stay
					; on disk until the user explicitly removes them.
					Written := _TOML_BatchWriteImpl(BoundPath, Updates, [], "write",
						SourceImage["source_content"], SourceImage["source_present"], true)
				} catch as Err {
						Written := false
						try LoggerError("ConfigIO", "The full configuration {1} raised an error: {2}.",
								Phase, Err.Message)
				}
				if ((Written is Integer) && Written == 1)
					Result := CONFIG_SAVE_OK
				else
					Result := CONFIG_SAVE_FAILED
				if (Result = CONFIG_SAVE_OK) && !_ConfigFullSaveAcknowledge(TargetGeneration)
						Result := CONFIG_SAVE_FAILED
				}
		} finally {
			if !BorrowedOwner
				_ConfigWriteLeaseRelease(OwnerToken)
		}
		if _ConfigFullSaveHasPending() {
			RetryDelay := (Result = CONFIG_SAVE_OK)
				? CONFIG_FULL_SAVE_RETRY_DELAY_MS
				: CONFIG_FULL_SAVE_FAILURE_RETRY_DELAY_MS
			if !_ConfigArmFullSaveRetry(RetryDelay, TimerFn)
				Result := CONFIG_SAVE_FAILED
		}
		return Result
}

; Drains an already-recorded obligation. Both the deferred timer and the reload
; barrier use this entry so neither invents a fresh generation while checking
; whether work remains.
_ConfigDrainFullSave(WriterFn := 0, TimerFn := 0, ExistingOwner := 0,
		CollectFn := 0, PreLeaseFn := 0) {
	return SaveFullConfig(WriterFn, TimerFn, false, ExistingOwner, CollectFn, , PreLeaseFn)
}

; Resolves every accepted in-memory save before process death. Optional boot
; canonicalization and unreadable-boot state may be abandoned, but a user-facing
; obligation must reach the exact owned config path or refuse shutdown.
_ConfigFullSaveSettleTerminal(OwnerBundle, WriterFn := 0, TimerFn := 0,
		CollectFn := 0) {
	if FileReadActivityBusy()
		return false
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _ConfigFullSaveSettleTerminal(OwnerBundle, WriterFn,
			TimerFn, CollectFn)
		finally Critical(InheritedCritical)
	}
	global ConfigurationFile
	global CONFIG_SAVE_OK
	State := _ConfigFullSaveCoordinator()
	PreviousCritical := Critical("On")
	try {
		if !_ConfigFullSaveCoordinatorDataAdmitted(State)
			return false
		ActualMandatoryDebt := _ConfigFullSaveRequest(true, , 0)
		if ActualMandatoryDebt && !_ConfigFullSaveRequest(true, , State, 2)
			return false
		Requested := State.requested_generation
		Settled := State.settled_generation
		Required := State.terminal_required_generation
		BoundPath := State.bound_path
		BoundPathKey := State.bound_path_key
		SelectedPath := IsSet(ConfigurationFile) ? ConfigurationFile : 0
		; The live binding may clear when this native-data snapshot ends.
		; Optional or settled work must not inspect an unused selected path.
		BoundPathMatches := Requested > Settled && Required > Settled
			&& BoundPath != "" && (SelectedPath is String)
			&& _ConfigFullSavePathMatches(SelectedPath)
		if ActualMandatoryDebt && (Requested <= Settled || Required <= Settled)
			return false
	} finally Critical(PreviousCritical)
	if Requested <= Settled
		return true
	; Only generations admitted as terminal-optional (the boot canonicalizer)
	; may be abandoned. _ConfigBootReadFailed is not provenance: a later user
	; mutation can enqueue a mandatory repair while that flag remains true. The
	; ordinary drain will refuse unsafe serialization and therefore keep such a
	; required generation pending, which correctly refuses process death.
	if Required <= Settled
		return _ConfigFullSaveAbandonThrough(Requested)
	if (BoundPath = "" || !BoundPathMatches) {
		try LoggerError("ConfigIO", "Terminal full-save drain refused because the active configuration path no longer matches the accepted generation path.")
		return false
	}
	PreviousCritical := Critical("On")
	try {
		SelectedPath := IsSet(ConfigurationFile) ? ConfigurationFile : 0
		SelectedPathMatches := (SelectedPath is String)
			&& _ConfigWriteLeaseKey(SelectedPath) == BoundPathKey
	} finally Critical(PreviousCritical)
	if !SelectedPathMatches {
		try LoggerError("ConfigIO", "Refusing mandatory terminal full save after the selected configuration path changed.")
		return false
	}
	OwnerToken := _ConfigWriteLeaseSelectOwner(OwnerBundle, BoundPath)
	if !(OwnerToken is Object) {
		try LoggerError("ConfigIO", "Terminal full-save drain refused a bundle that did not own config.toml.")
		return false
	}
	; The admitted terminal owner prevents a subsequent real relocation.
	PreviousCritical := Critical("On")
	try {
		SelectedPath := IsSet(ConfigurationFile) ? ConfigurationFile : 0
		SelectedPathMatches := (SelectedPath is String)
			&& _ConfigWriteLeaseKey(SelectedPath) == BoundPathKey
	} finally Critical(PreviousCritical)
	if !SelectedPathMatches {
		try LoggerError("ConfigIO", "Refusing mandatory terminal full save after the selected configuration path changed.")
		return false
	}
	Result := _ConfigDrainFullSave(WriterFn, TimerFn, OwnerToken, CollectFn)
	return (Result is Integer) && Result == CONFIG_SAVE_OK
		&& !_ConfigFullSaveHasPending()
}

_CollectFeatureUpdates(Updates, SectionPath, Node) {
		if (Type(Node) != "Map")
				return
		for Key, Value in Node {
				if (SectionPath == "" and Type(Value) != "Map")
						continue
				Sub := (SectionPath == "") ? TOML_RenderKey(Key) : SectionPath "." TOML_RenderKey(Key)
				if (Type(Value) == "Map")
						_CollectFeatureUpdates(Updates, Sub, Value)
				else
						Updates.Push({ Section: SectionPath, Key: Key, Value: Value })
		}
}

; Presents one localized reset refusal without exposing a stale, deletion-only
; explanation. Typed transition results retain their exact stable status/kind
; pair so the user can identify the refused transaction in the error log.
_ConfigResetShowFailure(ReasonKey, Result := 0) {
	Reason := t(ReasonKey)
	if Result is Map {
		Status := Result.Has("status") && (Result["status"] is String)
			? Result["status"] : "malformed"
		Kind := Result.Has("kind") && (Result["kind"] is String)
			? Result["kind"] : "malformed_result"
		Reason := Format(Reason, Status, Kind)
	}
	try Ui_MsgBox(Format(t("dialog.reset_defaults.failed"), Reason),
		t("dialog.reset_defaults.failed_title"), "Iconx")
}

ReloadWithDefaultConfig(*) {
		global _ConfigDir, _AhkSubDir, ConfigurationFile, _PathsFile
		PreviousCritical := Critical("Off")
		try {
		AhkDir := _ConfigDir . _AhkSubDir
		TapHoldPath := AhkDir . "tap_hold.toml"
		ApiEntriesPath := AhkDir . "api_entries.json"
		TransitionPaths := [ConfigurationFile, TapHoldPath, ApiEntriesPath]
		AcquireResult := ConfigTransitionAcquireLifecycleBundle(_PathsFile,
			TransitionPaths)
		if !ConfigTransitionResultIs(AcquireResult, "bundle_acquired") {
			ConfigTransitionLogFailure("ConfigReset", AcquireResult)
				try LoggerError("Config", "Reset to defaults refused because another configuration transaction owns config.toml.")
				_ConfigResetShowFailure(
					"dialog.reset_defaults.reason.acquire", AcquireResult)
				return false
		}
		OwnerBundle := AcquireResult["bundle"]
		ReleaseBundle := true
		try {
		; Write a minimal config so Onboarding_Run() skips the wizard on reload.
		; The user chose "reset defaults" — there is a separate "Setup wizard"
		; menu item for re-running the first-run flow. Without this placeholder
		; the deleted config.toml triggers Onboarding_Run unconditionally.
		; All three intentions share one WAL: the placeholder is target 1, then the
		; two deletions. A failed/colliding apply rolls every file back before this
		; function can report success or invoke Reload.
		TargetSpecs := _ConfigResetTransitionTargets(ConfigurationFile,
			TapHoldPath, ApiEntriesPath)
		CommitResult := ConfigTransitionCommitOwned(_PathsFile, TargetSpecs,
			OwnerBundle)
		if !ConfigTransitionResultIs(CommitResult, "committed_new") {
			ConfigTransitionLogFailure("ConfigReset", CommitResult)
			if CommitResult.Has("barrier_retained")
					&& (CommitResult["barrier_retained"] is Integer)
					&& CommitResult["barrier_retained"] == 1
				ReleaseBundle := false
			_ConfigResetShowFailure(
				"dialog.reset_defaults.reason.commit", CommitResult)
			return false
		}
		; Keep the destructive owner through Reload. Releasing here lets an
		; interrupting menu edit repopulate the reset file or leave a fresh WAL
		; that makes Reload refuse after the user's files were already removed. A
		; launched reload owns the bundle until OnExit; a later refusal hands it
		; back to the same rollback a refused launch runs here.
		Reloaded := ReloadPreservingSuspend(0, OwnerBundle,
			ConfigTransitionSettleRefusedReload.Bind(
				_ConfigResetRollbackRefusedReload, OwnerBundle))
		if (Reloaded is Integer) && Reloaded == 1 {
			ReleaseBundle := false
			return true
		}
		if _ConfigResetRollbackRefusedReload(OwnerBundle)
			ReleaseBundle := false
		return false
		} finally {
			if ReleaseBundle
				_ConfigWriteTerminalRelease(OwnerBundle)
		}
		} finally Critical(PreviousCritical)
}

; Restores the files a reset removed after its reload was refused.
; @returns {Boolean} True when the rollback failed and the barrier stays
;   retained around the unresolved transition, so the bundle must not be released.
_ConfigResetRollbackRefusedReload(OwnerBundle) {
	global _PathsFile
	RollbackResult := ConfigTransitionRollbackOwned(_PathsFile, OwnerBundle)
	if ConfigTransitionResultIs(RollbackResult, "recovered_old")
			|| ConfigTransitionResultIs(RollbackResult, "absent") {
		_ConfigResetShowFailure("dialog.reset_defaults.reason.reload_refused")
		return false
	}
	ConfigTransitionLogFailure("ConfigResetRollback", RollbackResult)
	Retained := ConfigTransitionRetainBarrier(OwnerBundle)
	_ConfigResetShowFailure("dialog.reset_defaults.reason.rollback",
		RollbackResult)
	return Retained
}

ReadScriptShortcutsConfig() {
		global ScriptShortcutAssignments, SCRIPT_SHORTCUT_SLOTS, _IniCache, GESTURE_ACTIONS
		global ScriptShortcutChordsOn, ScriptShortcutChordsRead
		; Authored preferences retain the canonical manifest/source-kind decision;
		; detached runtime candidates keep their strict Boolean contract.
		if !ConfigTomlTryReadBootValue(_IniCache, ConfigKey.SHORTCUTS_SCRIPT_CONTROL, "chords_enabled", &Raw)
				Raw := IniCacheGet(_IniCache, ConfigKey.SHORTCUTS_SCRIPT_CONTROL, "chords_enabled")
		if (Raw != "_")
				ScriptShortcutChordsOn := _FeatureStateValidateBoolean(Raw, "shortcuts.script_control.chords_enabled")
		for Slot in SCRIPT_SHORTCUT_SLOTS {
				Value := IniCacheGet(_IniCache, ConfigKey.SHORTCUTS_SCRIPT_CONTROL, Slot)
				if (Value != "_" and (Value == "none" or GESTURE_ACTIONS.Has(Value)))
						ScriptShortcutAssignments[Slot] := Value
				else if (Value != "_")
						; Mirrors ReadKeyboardShortcutsConfig. An action retired by an
						; upgrade, or a hand-edited config, leaves the slot on its
						; compiled-in default — so AltGr+Enter fires a DIFFERENT action than
						; the one configured, with nothing in the log to explain it.
						try LoggerWarn("Shortcuts", "Script slot '{1}' has unknown action '{2}' — falling back to '{3}'.", Slot, Value,
								ScriptShortcutAssignments.Has(Slot) ? ScriptShortcutAssignments[Slot] : "(none)")
		}
		ScriptShortcutChordsRead := true
}

; Declared bare, never initialised, so no include position can reset it: only
; ReadScriptShortcutsConfig sets it, once the configured chords are published.
global ScriptShortcutChordsRead

; Whether the configured script chords are known. A reader that only shows them
; (the tray hint) asks first: a menu staged before the boot read them, or in a
; harness that never reads them, has no chord to name.
; @return {Boolean}
ScriptShortcutChordsAreRead() {
		global ScriptShortcutChordsRead
		return IsSet(ScriptShortcutChordsRead) && ScriptShortcutChordsRead == true
}

; How often the chord cleanup looks again for the release of an AltGr the user
; still held when the chord ended.
global SCRIPT_COMBO_ALTGR_RELEASE_POLL_MS := 50
; Arms that next look. A global holding a function, as _TapHoldKeyIsDown is, so
; tests arm no real timer. It names a wrapper in this file: the timer adapter is
; not included where this file is loaded alone (the feature-state boot smoke).
global _ScriptComboArmFn := _ScriptComboArmTimer

_ScriptComboArmTimer(Callback, DelayMs) {
		return TimerArmOneShotMs(Callback, DelayMs)
}

; Clears the Kana AltGr a script chord may leave logically down, once the
; chord's suffix key is up. A tap-hold that holds AltGr keeps it: its owner
; releases it, and a raw Up here ended the hold while the owner still counted it.
; A user still holding AltGr keeps it too: an Up now ended the layout's AltGr for
; the rest of that hold. Their release normally lifts the key, but one a hotkey
; swallowed would leave it latched, so the cleanup looks again once they let go.
; @param ReleaseFn {Func} Test seam; production releases through the hook.
ResetScriptComboKeys(SuffixSC, ReleaseFn := 0) {
		global _ALTGR_KANA_FIXUP
		if !(IsSet(_ALTGR_KANA_FIXUP) and _ALTGR_KANA_FIXUP)
				return
		KS_WaitReleased(SuffixSC, 2)
		if KS_IsHeld(SuffixSC)
				return
		_ScriptComboClearAltGr(KS_AltGrKeyName(), A_SendLevel,
				HasMethod(ReleaseFn, "Call") ? ReleaseFn : _ScriptComboReleaseThroughHook, false)
}

; Releases Name unless its tap-hold owner holds it, once the user no longer
; holds it physically; until then it looks again every
; SCRIPT_COMBO_ALTGR_RELEASE_POLL_MS. After such a wait (Waited) only a key the
; user's release left logically down is released: one that went through needs
; no second Up, which could land on their next press. Level is the chord
; hotkey's SendLevel, kept for the Up sent from a timer thread.
_ScriptComboClearAltGr(Name, Level, ReleaseFn, Waited) {
		global _TapHoldKeyIsDown, _ScriptComboArmFn, SCRIPT_COMBO_ALTGR_RELEASE_POLL_MS
		; A press replayed after a terminal expansion is held in the ledger alone.
		if (_TapHoldKeyIsDown.Call(Name, "P") || KS_IsHeld(Name)) {
				_ScriptComboArmFn.Call(_ScriptComboClearAltGr.Bind(Name, Level, ReleaseFn, true),
						SCRIPT_COMBO_ALTGR_RELEASE_POLL_MS)
				return
		}
		if (Waited and !_TapHoldKeyIsDown.Call(Name, ""))
				return
		PreviousLevel := A_SendLevel
		SendLevel(Level)
		try
				TapHoldReleaseUnlessOwned(Name, ReleaseFn)
		finally
				SendLevel(PreviousLevel)
}

; The chord's Up goes out as SendEvent at the chord hotkey's own SendLevel (3),
; which the driver's hook processes like a key event and so also clears its own
; record of the key being down. A TextSender Up at level 0 is hidden from it.
_ScriptComboReleaseThroughHook(Name) {
		SendEvent("{" . Name . " Up}")
		return true
}

; The ONLY actions allowed to run while the driver is suspended. The script AltGr
; chords keep a dedicated suspend-exempt hotkey set purely so script management stays
; keyboard-reachable while paused (otherwise a user who paused from the tray has no
; keyboard way back). Anything else the user assigns to those slots must obey
; "pause = tout éteint" — single source of truth for that allowlist.
global SCRIPT_SHORTCUT_SUSPEND_ALLOWED := Map(
		"script_pause_toggle", true,
		"script_reload", true,
		"script_quit", true,
		"open_personal_shortcuts", true,
)

; The script chords live when the pause began (the maintainer's decision of
; 2026-11-14): a chord changed while paused is saved at once and takes effect
; only on resume, so the chord that resumes stays the one active at pause time.
; A chord change applies live and this map keeps answering until the resume;
; any reload while paused is born suspended with the new configuration, so the
; chords of pause time travel in a file beside the suspend marker.
; Map("assignments", Map, "on", Boolean) while paused, 0 otherwise.
global ScriptShortcutPausedChords := 0
; Set by the boot's marker restore: the pause it replays takes its chords from
; the file the reload wrote, not from the configuration just loaded.
global _ScriptShortcutPausedChordsFromReload := false

; The chords a press is judged by: those of pause time while paused, the
; configured ones otherwise.
; @param Suspended {Boolean} The pause state to judge by.
; @return {Map} "assignments" (slot -> action) and "on" (the switch).
ScriptShortcutLiveChords(Suspended := A_IsSuspended) {
		global ScriptShortcutPausedChords, ScriptShortcutAssignments, ScriptShortcutChordsOn
		if Suspended && (ScriptShortcutPausedChords is Map)
				return ScriptShortcutPausedChords
		return Map("assignments", ScriptShortcutAssignments, "on", ScriptShortcutChordsOn ? true : false)
}

; Serializes chords as "chords_enabled=<0|1>" then one "<slot>=<action>" line
; per slot, in slot order.
; @param Chords {Map} As ScriptShortcutLiveChords returns.
; @return {String}
ScriptShortcutPausedChordsText(Chords) {
		global SCRIPT_SHORTCUT_SLOTS
		Text := "chords_enabled=" . (Chords["on"] ? "1" : "0") . "`n"
		for Slot in SCRIPT_SHORTCUT_SLOTS
				Text .= Slot . "=" . Chords["assignments"][Slot] . "`n"
		return Text
}

; Reads the file ScriptShortcutPausedChordsText wrote. Every slot and the
; switch must be present, each action a catalogue one or "none".
; @param Text {String}
; @return {Map} As ScriptShortcutLiveChords returns.
; @throws {ValueError} On any other content.
ScriptShortcutPausedChordsParse(Text) {
		global SCRIPT_SHORTCUT_SLOTS, GESTURE_ACTIONS
		if !(Text is String)
				throw ValueError("The paused script chords are not text.")
		Values := Map()
		for Line in StrSplit(Text, "`n") {
				if (Line == "")
						continue
				Eq := InStr(Line, "=")
				if (Eq < 2)
						throw ValueError("Malformed paused script chord line.", -1, Line)
				Values[SubStr(Line, 1, Eq - 1)] := SubStr(Line, Eq + 1)
		}
		if !Values.Has("chords_enabled") || !(Values["chords_enabled"] == "0" || Values["chords_enabled"] == "1")
				throw ValueError("The paused script chords lack their switch.")
		Assignments := Map()
		for Slot in SCRIPT_SHORTCUT_SLOTS {
				if !Values.Has(Slot)
						throw ValueError("The paused script chords lack a slot.", -1, Slot)
				Action := Values[Slot]
				if !(Action == "none" || GESTURE_ACTIONS.Has(Action))
						throw ValueError("The paused script chords hold an unknown action.", -1, Action)
				Assignments[Slot] := Action
		}
		if (Values.Count != SCRIPT_SHORTCUT_SLOTS.Length + 1)
				throw ValueError("The paused script chords hold an unknown key.")
		return Map("assignments", Assignments, "on", Values["chords_enabled"] == "1")
}

; The file that carries the chords of pause time across a reload, beside the
; suspend marker (its only reader and writer are the functions below).
; @return {String} Empty before the paths locator is known.
ScriptShortcutPausedChordsPath() {
		global _PathsFile
		if !IsSet(_PathsFile) || (_PathsFile == "")
				return ""
		return SuspendHandoffMarkerPath(_PathsFile, "suspend_restore.chords")
}

; Takes the chords of pause time as the driver pauses. A pause a reload
; carried reads them from the file that reload wrote; any other pause takes
; the configured ones and removes a stale file. A file that cannot be read is
; an error, told in the log, and the configured chords answer instead.
; @param Path {String} The chords file.
; @param ExistsFn, ReadFn, DeleteFn {Func} File system ports.
ScriptShortcutPausedChordsBegin(Path, ExistsFn, ReadFn, DeleteFn) {
		global ScriptShortcutPausedChords, _ScriptShortcutPausedChordsFromReload
		FromReload := _ScriptShortcutPausedChordsFromReload
		_ScriptShortcutPausedChordsFromReload := false
		ScriptShortcutPausedChords := ScriptShortcutLiveChords(false)
		if (Path == "")
				return
		try {
				if !ExistsFn.Call(Path)
						return
				if FromReload {
						ScriptShortcutPausedChords := ScriptShortcutPausedChordsParse(ReadFn.Call(Path))
						LoggerInfo("Shortcuts", "Script chords of pause time restored after a reload while paused.")
						return
				}
				if !DeleteFn.Call(Path)
						LoggerError("Shortcuts", "A stale paused script chords file could not be removed: {1}.", Path)
		} catch as Err {
				LoggerError("Shortcuts", "The script chords of pause time could not be restored ({1}); the configured chords answer.", Err.Message)
		}
}

; Ends the chords of pause time on resume: the configured chords answer again.
; @param Path {String} The chords file.
; @param ExistsFn, DeleteFn {Func} File system ports.
ScriptShortcutPausedChordsEnd(Path, ExistsFn, DeleteFn) {
		global ScriptShortcutPausedChords
		ScriptShortcutPausedChords := 0
		if (Path == "")
				return
		try {
				if ExistsFn.Call(Path) && !DeleteFn.Call(Path)
						LoggerError("Shortcuts", "The paused script chords file could not be removed on resume: {1}.", Path)
		} catch as Err {
				LoggerError("Shortcuts", "The paused script chords file could not be removed on resume: {1}.", Err.Message)
		}
}

; Writes the chords of pause time before a reload while paused, so the
; successor's restored pause answers with them.
; @param Path {String} The chords file.
; @param WriteFn, ReadFn {Func} File system ports.
; @return {Boolean} False when nothing was written or the read-back differs.
ScriptShortcutPausedChordsPersist(Path, WriteFn, ReadFn) {
		global ScriptShortcutPausedChords
		if (Path == "") || !(ScriptShortcutPausedChords is Map) {
				LoggerError("Shortcuts", "A reload while paused has no chords of pause time to carry.")
				return false
		}
		Text := ScriptShortcutPausedChordsText(ScriptShortcutPausedChords)
		try {
				if !WriteFn.Call(Path, Text) || ReadFn.Call(Path) != Text {
						LoggerError("Shortcuts", "The script chords of pause time could not be written: {1}.", Path)
						return false
				}
		} catch as Err {
				LoggerError("Shortcuts", "The script chords of pause time could not be written: {1}.", Err.Message)
				return false
		}
		return true
}

; The suspend reactors' entry: takes the chords of pause time as the driver
; pauses, drops them on resume, on the real chords file.
; @param Entering {Boolean} True as the driver pauses, false as it resumes.
ScriptShortcutPausedChordsOnSuspend(Entering) {
		Path := ScriptShortcutPausedChordsPath()
		if Entering
				ScriptShortcutPausedChordsBegin(Path, FSStrictExists, FSRead, FSDeleteStrict)
		else
				ScriptShortcutPausedChordsEnd(Path, FSStrictExists, FSDeleteStrict)
}

; The reload's entry: writes the chords of pause time to the real chords file.
; @return {Boolean} False when they could not be written.
ScriptShortcutPausedChordsCarry() {
		return ScriptShortcutPausedChordsPersist(ScriptShortcutPausedChordsPath(), FSWriteDurable, FSRead)
}

; Whether the chords of a script slot belong to the driver right now: the slot
; runs a catalogue action and, while the driver is paused, only a script-management
; one. Every chord hotkey asks this in its #HotIf (ScriptAltGrChordPlan), so an
; unassigned slot leaves AltGr+Enter, BackSpace, Delete or Escape to the system.
; It used to take the chord anyway and retype the bare key, so AltGr+Entrée typed
; Entrée in a configuration without an assignment, where the system gets
; AltGr+Enter (script-chord-slot-2026-09-30).
; @param Slot {String} A SCRIPT_SHORTCUT_SLOTS id; any other id is a caller bug.
; @param Suspended {Boolean} The pause state to judge by; A_IsSuspended by default.
; @return {Boolean}
ScriptShortcutSlotRunsAction(Slot, Suspended := A_IsSuspended) {
		global ScriptShortcutAssignments, GESTURE_ACTIONS, SCRIPT_SHORTCUT_SUSPEND_ALLOWED
		if !ScriptShortcutAssignments.Has(Slot)
				throw ValueError("Unknown script shortcut slot.", -1, Slot)
		; These chords are exempt from Suspend, so a quarantined smoke closes them
		; here: the resident driver keeps its pause, reload and quit.
		if Suspended && IsSet(_DriverSmokeInputQuarantined) && _DriverSmokeInputQuarantined
				return false
		; While paused, the chords of pause time answer (ScriptShortcutPausedChords).
		Live := ScriptShortcutLiveChords(Suspended)
		; The submenu's switch: off leaves every chord native and keeps the actions.
		if !Live["on"]
				return false
		Action := Live["assignments"][Slot]
		if (Action == "none" or !GESTURE_ACTIONS.Has(Action))
				return false
		; An AI action is unarmed while the AI is off: the chord stays the system's.
		if AiActionBlocked(Action)
				return false
		; While suspended these chords stay armed ONLY for script management. Without this
		; scope check the exemption silently widened to whatever the user assigned, so a
		; paused driver still fired arbitrary gesture actions.
		return !Suspended or SCRIPT_SHORTCUT_SUSPEND_ALLOWED.Has(Action)
}

RunScriptShortcutAction(Slot) {
		global ScriptShortcutAssignments, SCRIPT_SHORTCUT_FALLBACKS
		if !ScriptShortcutSlotRunsAction(Slot) {
				; The chord's #HotIf admitted this slot at the press, so only a pause
				; or an AI switch-off that began before this thread ran gets here: the chord
				; was already taken, and its key is the one thing left to give back.
				LoggerWarn("Shortcuts", "Script slot '{1}' no longer runs '{2}' (paused or AI off since the press); sending its key instead.",
						Slot, ScriptShortcutLiveChords()["assignments"][Slot])
				TextSender_SendBatch(SCRIPT_SHORTCUT_FALLBACKS[Slot])
				return
		}
		GestureInvokeAction(ScriptShortcutLiveChords()["assignments"][Slot], GestureBindingId("script", Slot))
}

; Assigns an action to a script slot, live. The assignment owner publishes the
; map once the file is durable, and every chord asks it at press time (its
; #HotIf runs ScriptShortcutSlotRunsAction, its dispatch RunScriptShortcutAction):
; the hotkeys stay registered, so only the menu has to follow. A reload here
; used to take ten seconds, and the user took the unchanged chord for a failure.
; @param Slot {String} A SCRIPT_SHORTCUT_SLOTS id.
; @param ActionName {String} A catalogue action id, or "none".
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @return {Boolean} False when nothing was committed.
SetScriptShortcutAction(Slot, ActionName, RebuildFn := 0) {
		global ScriptShortcutAssignments
		if !GestureAssignConfiguredAction(&ScriptShortcutAssignments,
				"script", ConfigKey.SHORTCUTS_SCRIPT_CONTROL, Slot, ActionName)
				return false
		LoggerInfo("Shortcuts", "Script slot '{1}' runs '{2}' from now on, without a reload.", Slot, ActionName)
		return ScriptShortcutsMenuFollow(RebuildFn)
}

; Rebuilds the tray after a live script chord change: the slot rows, the
; switch's tick and the chord hints beside « Suspendre », « Recharger » and
; « Quitter » all read the live chords.
; @param RebuildFn {Func} Replaces RebuildTrayMenu in tests.
; @return {Boolean} True: the change is live; a refused rebuild is logged.
ScriptShortcutsMenuFollow(RebuildFn := 0) {
		return MenuFollowLiveChange("Shortcuts", RebuildFn)
}

; Rebuilds the tray after a setting was applied live, so every row reads it.
; @param Source {String} The logger source of the change.
; @param RebuildFn {Func} Replaces RebuildTrayMenu in tests.
; @return {Boolean} True: the change is live; a refused rebuild is logged.
MenuFollowLiveChange(Source, RebuildFn := 0) {
		Rebuilt := HasMethod(RebuildFn, "Call") ? RebuildFn.Call() : RebuildTrayMenu()
		if !((Rebuilt is Integer) && Rebuilt == 1)
				LoggerError(Source, "The setting changed live, but the tray rebuild was refused; the menu shows it at its next rebuild.")
		return true
}

; Whether the script chords' switch is on ([shortcuts.script_control] chords_enabled).
; @return {Boolean}
ScriptShortcutChordsAreOn() {
		global ScriptShortcutChordsOn
		return ScriptShortcutChordsOn ? true : false
}

; Turns the script chords' switch on or off, live: the switch is published
; with the durable write, and every chord's criterion reads it at press time.
; The slots keep their actions either way.
; @param On {Boolean} The new state.
; @param Path {String} The config.toml to write; ConfigurationFile by default.
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @return {Boolean} False when the write was refused.
SetScriptShortcutChordsOn(On, Path := "", RebuildFn := 0) {
		global ConfigurationFile
		Row := ManifestSparseOperation("shortcuts.script_control.chords_enabled", On ? true : false)
		if !ConfigCommitUpdates(Path != "" ? Path : ConfigurationFile, [Row], "the script chords switch", 0, 0,
				_ScriptShortcutChordsOnPublish.Bind(On ? true : false))
				return false
		NotifyFeature(t("notify.script_control"), On ? true : false)
		return ScriptShortcutsMenuFollow(RebuildFn)
}

; The memory swap of the switch, run under the write's lease.
_ScriptShortcutChordsOnPublish(On) {
		global ScriptShortcutChordsOn
		ScriptShortcutChordsOn := On
		return true
}

; The rows that put « Raccourcis de gestion du script » back to its preset
; ("recommended": every slot and the switch; an entry equal to its default is a
; deletion) or clear it to the system's behaviour ("clear": every slot's
; manifest `cleared` value, "none", written explicitly because an absent slot
; starts with its preset). Both drop the parameters of script bindings.
; @param Mode {String} "recommended" or "clear".
; @return {Array} Sparse configuration rows.
ScriptShortcutScopeRows(Mode) {
		global SCRIPT_SHORTCUT_SLOTS
		if !(Mode == "recommended" or Mode == "clear")
				throw ValueError("Unknown script shortcut scope mode.", -1, Mode)
		Rows := []
		for Slot in SCRIPT_SHORTCUT_SLOTS {
				Path := "shortcuts.script_control." . Slot
				Rows.Push(Mode == "clear" ? ManifestConfigRow(Path, ManifestValueFor(Path, "cleared"))
						: ManifestSparseOperation(Path, ManifestRecommendedFor(Path)))
		}
		if (Mode == "recommended")
				Rows.Push(ManifestSparseOperation("shortcuts.script_control.chords_enabled",
						ManifestRecommendedFor("shortcuts.script_control.chords_enabled")))
		for Path in ConfigScopeActionParameterPaths() {
				if (ConfigScopeActionParameterDomain(Path) == "script")
						Rows.Push(ManifestConfigRow(Path, , true))
		}
		return Rows
}

; Restores or clears the script chords live. Like every scope row it backs the
; file up first and asks no question; then the rows are written in one targeted
; commit and published in memory under its lease, and the chords read them at
; press time. The terminal scope transaction (journal, settlement, reload) cost
; about ten seconds for a change confined to config.toml, which an atomic
; single-file commit already covers (menu-live-apply-2026-12-03).
; @param Mode {String} "recommended" or "clear".
; @param Options {Map} Ports for tests: "path", "stamp", "backup", "notify",
;   "rebuild".
; @return {Boolean} False when nothing was committed.
ScriptShortcutsApplyScope(Mode, Options := unset) {
		global ConfigurationFile
		Owned := IsSet(Options) ? Options : Map()
		Path := Owned.Get("path", ConfigurationFile)
		Stamp := Owned.Get("stamp", FormatTime(A_Now, "yyyyMMdd-HHmmss") . "-" . A_TickCount)
		Backup := Owned.Get("backup", FSWriteCreateDurable)
		Started := PhaseStats_Now()
		Committed := ConfigCommitBuilt(Path, "the script chords scope '" . Mode . "'",
				_ScriptShortcutScopePlan.Bind(Mode, Path, Stamp, Backup), 0, Owned.Get("notify", 0))
		if (Committed != true)
				return false
		LoggerInfo("Shortcuts", "Script chords scope '{1}' live in {2} ms, without a reload.", Mode,
				Format("{:.1f}", PhaseStats_Stop("shortcuts.script_scope_live", Started)))
		return ScriptShortcutsMenuFollow(Owned.Get("rebuild", 0))
}

; The built plan of a script scope, under the path lease: the exclusive backup
; of the admitted source, the rows, and the memory swap of their candidate.
_ScriptShortcutScopePlan(Mode, Path, Stamp, BackupFn) {
		Source := FileExist(Path) ? FSReadUtf8Exact(Path) : ""
		if !(Source is String)
				throw Error("The script chords scope could not read its source.")
		BackupPath := ConfigUnusedKeysBackupPath(Path, Stamp)
		BackedUp := BackupFn.Call(BackupPath, Source)
		if !(BackedUp is Integer) || BackedUp != 1 || !FSUtf8ExactMatches(BackupPath, Source)
				throw Error("The exclusive script chords scope backup could not be created and verified.")
		; Memory follows exactly the rows written: an obsolete entry the source
		; keeps drops its row from both.
		Updates := ConfigScopePreserveObsoleteSource(Source, ScriptShortcutScopeRows(Mode))
		return {
				updates: Updates,
				publish: _ScriptShortcutScopeSwap.Bind(ScriptShortcutScopeCandidate(Updates)),
		}
}

; Builds, from the rows a script scope writes, the state they leave in memory:
; a slot row sets that slot, the switch row the switch, a deleted entry its
; manifest default, and a deleted script binding parameter leaves the live
; parameters.
; @param Rows {Array} The rows of ScriptShortcutScopeRows.
; @return {Map} "assignments", "on" and "parameters".
ScriptShortcutScopeCandidate(Rows) {
		global ScriptShortcutAssignments, ScriptShortcutChordsOn, GestureActionParameters
		if !(Rows is Array)
				throw TypeError("The script scope has no rows to apply.")
		Assignments := ScriptShortcutAssignments.Clone()
		ChordsOn := ScriptShortcutChordsOn ? true : false
		Parameters := GestureActionParameters.Clone()
		for Row in Rows {
				Deleted := Row.HasOwnProp("Delete") && Row.Delete
				if (Row.Section == "action_parameters") {
						if !Deleted
								throw ValueError("A script scope row may only remove a parameter.", -1, Row.Key)
						if Parameters.Has(Row.Key)
								Parameters.Delete(Row.Key)
						continue
				}
				if (Row.Section != ConfigKey.SHORTCUTS_SCRIPT_CONTROL)
						throw ValueError("A script scope row left its section.", -1, Row.Section)
				Value := Deleted ? ManifestDefaultFor(Row.Section . "." . Row.Key) : Row.Value
				if (Row.Key == "chords_enabled")
						ChordsOn := Value ? true : false
				else if Assignments.Has(Row.Key)
						Assignments[Row.Key] := Value
				else
						throw ValueError("Unknown script shortcut slot.", -1, Row.Key)
		}
		return Map("assignments", Assignments, "on", ChordsOn, "parameters", Parameters)
}

; The memory swap of a committed script scope, run under the write's lease.
_ScriptShortcutScopeSwap(Candidate) {
		global ScriptShortcutAssignments, ScriptShortcutChordsOn, GestureActionParameters
		ScriptShortcutAssignments := Candidate["assignments"]
		ScriptShortcutChordsOn := Candidate["on"]
		GestureActionParameters := Candidate["parameters"]
		return true
}

/**
 * How many script chord slots run an action: the slots whose row names one, the
 * count of the « Raccourcis de gestion du script (n) » title.
 * @returns {Integer}
 */
ScriptShortcutAssignedCount() {
		global SCRIPT_SHORTCUT_SLOTS, ScriptShortcutAssignments, GESTURE_ACTIONS
		Count := 0
		for Slot in SCRIPT_SHORTCUT_SLOTS {
				Current := ScriptShortcutAssignments.Has(Slot) ? ScriptShortcutAssignments[Slot] : "none"
				if (Current != "none") && GESTURE_ACTIONS.Has(Current)
						Count += 1
		}
		return Count
}

; Opens the action picker of one script chord slot, on its assignment of now.
; @param Slot {String} One of SCRIPT_SHORTCUT_SLOTS.
; @returns {Any} What the picker returns.
ScriptShortcutOpenPicker(Slot) {
		global SCRIPT_SHORTCUT_LABELS, ScriptShortcutAssignments
		return ShowActionPicker(t(SCRIPT_SHORTCUT_LABELS[Slot]),
				ScriptShortcutAssignments.Has(Slot) ? ScriptShortcutAssignments[Slot] : "none",
				(Id) => SetScriptShortcutAction(Slot, Id), false, GestureBindingId("script", Slot))
}

; The four slot rows of « Raccourcis de gestion du script », each opening the
; shared action picker.
; @return {Array} Renderer rows.
ScriptShortcutRows() {
		global SCRIPT_SHORTCUT_SLOTS, SCRIPT_SHORTCUT_LABELS, ScriptShortcutAssignments, GESTURE_ACTIONS
		Rows := []
		for Slot in SCRIPT_SHORTCUT_SLOTS {
				Current := ScriptShortcutAssignments.Has(Slot) ? ScriptShortcutAssignments[Slot] : "none"
				CurrentLabel := GESTURE_ACTIONS.Has(Current) ? GestureActionDisplayLabel(Current, GestureBindingId("script", Slot)) : t("dialog.action_picker.disabled")
				SlotLabel := t(SCRIPT_SHORTCUT_LABELS[Slot])
				Rows.Push(Map(
					"label",  LabelValue(SlotLabel, CurrentLabel),
					"action", ((_s) => (*) => ScriptShortcutOpenPicker(_s))(Slot)))
		}
		return Rows
}

/**
 * Resolves a keyboard-shortcut slot id to a canonical chord string.
 *
 * The slot id is the neutral vocabulary of every driver ("primary_shift_v",
 * "meta_sc029"); the chord is the cross-driver one. Everything
 * AutoHotkey-specific — that Ctrl is "^", that Space is "{Space}" — lives in the
 * HotkeyRegistrar adapter, the only layer allowed to know it.
 * @param {String} SlotId e.g. "primary_shift_v", "meta_e", "alt_space".
 * @returns {String} The canonical chord, or "" when the slot names no modifier.
 */
_KeyboardSlotChord(SlotId) {
		Native := SlotRoleNative(SlotId)
		if !Native.Has("modifiers")
				return ""
		Mods := []
		; The chord vocabulary calls the Windows key "cmd" on every driver.
		for Modifier in Native["modifiers"]
				Mods.Push(Modifier == "win" ? "cmd" : Modifier)
		Formatted := ChordFormat(Mods, SlotRoleChordKey(Native["key"]))
		return Formatted["ok"] ? Formatted["label"] : ""
}

/**
 * The keyboard slot domain of this build's input owner: the chord groups the
 * tray offers (KEYBOARD_SLOT_GROUPS), the keys each group binds and the
 * shipped manifest slots. A function, not a global, because the boot loader
 * judges slots before this file's include position has run.
 * @returns {Map} "groups" (slot prefixes) and "keys" (slot suffixes), in order.
 */
KeyboardSlotDeclaration() {
		static Declaration := _KeyboardSlotBuildDeclaration()
		return Declaration
}

_KeyboardSlotBuildDeclaration() {
		Keys := []
		for Entry in SlotRolesData()["keys"]
				Keys.Push(Entry["id"])
		return Map("groups", SlotRoleFamilyPrefixes(), "keys", Keys)
}

/**
 * Resolves a physical Win slot (meta_SC03A, any letter case) to its canonical
 * scan when the shipped physical key registry has that key.
 * @param {String} Slot Persisted slot id.
 * @returns {String} Canonical "SCnnn", or "" when Slot is no physical slot.
 */
KeyboardSlotPhysicalScan(Slot) {
		if !(Slot is String) || !RegExMatch(Slot, "i)^meta_(SC[0-9a-f]{3})$", &Match)
				return ""
		Scan := StrUpper(Match[1])
		for Key in StarSlotPhysicalCatalogue()["keys"] {
				if StrUpper(Key["ahk"]) == Scan
						return Scan
		}
		return ""
}

; The exact ordinary slot ids, or 0 while the manifest is unavailable: without
; its slots the set is incomplete and must judge nothing.
_KeyboardSlotOrdinarySet() {
		Manifest := ManifestFeaturesForSection(ConfigKey.SHORTCUTS_KEYBOARD)
		if !(Manifest is Array) || Manifest.Length == 0
				return 0
		Slots := Map()
		Slots.CaseSense := "On"
		for Entry in Manifest
				Slots[Entry["id"]] := true
		Declaration := KeyboardSlotDeclaration()
		for Prefix in Declaration["groups"] {
				for Key in Declaration["keys"]
						Slots[Prefix . Key] := true
		}
		return Slots
}

/**
 * Whether the keyboard input owner binds this persisted slot. The boot loader,
 * the unused-key cleanup and ReadKeyboardShortcutsConfig all ask this one
 * rule, so a slot is either live and owned or unused and offered for cleanup.
 * @param {String} Slot Persisted slot id (case-exact, physical slots aside).
 * @returns {Boolean}
 */
KeyboardSlotIsCatalogued(Slot) {
		if !(Slot is String) || Slot == ""
				return false
		if KeyboardSlotPhysicalScan(Slot) != ""
				return true
		Slots := _KeyboardSlotOrdinarySet()
		return (Slots is Map) && Slots.Has(Slot)
}

/**
 * The complete published slot inventory for parameter-binding judgment: the
 * ordinary slots plus the canonical and lowercase spelling of every physical
 * Win slot. Returns 0 while the manifest is unavailable (nothing is judged).
 * @returns {Array|Integer}
 */
KeyboardSlotCatalogueIds() {
		Slots := _KeyboardSlotOrdinarySet()
		if !(Slots is Map)
				return 0
		for Key in StarSlotPhysicalCatalogue()["keys"] {
				Scan := StrUpper(Key["ahk"])
				Slots["meta_" . Scan] := true
				Slots["meta_" . StrLower(Scan)] := true
		}
		Ids := []
		for Slot in Slots
				Ids.Push(Slot)
		return Ids
}

/**
 * Collects keyboard settings without materializing implicit neutral defaults.
 * @param {Array} Updates Existing acknowledged writer's speculative rows.
 * @param {Map} Assignments Resolved runtime assignments.
 * @param {Map} Stored Actual raw keyboard records, preserving explicit none.
 * @param {Map} Defaults Actual manifest-derived initial assignments.
 */
CollectKeyboardShortcutUpdates(Updates, Assignments, Stored, Defaults) {
	for Slot, Action in Assignments {
		if Action == "none" && Defaults.Get(Slot, "none") == "none" && !Stored.Has(Slot)
			continue
		Updates.Push({ Section: ConfigKey.SHORTCUTS_KEYBOARD, Key: Slot, Value: Action })
	}
}

ReadKeyboardShortcutsConfig() {
		global KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS, _IniCache, GESTURE_ACTIONS
		for Slot, Action in KEYBOARD_SHORTCUT_DEFAULTS
				KeyboardShortcutAssignments[Slot] := Action
		; Read EVERY persisted slot, not just the shipped defaults.
		;
		; The slot picker offers every modifier chord in GESTURE_ACTIONS — roughly
		; 600 of them — while KEYBOARD_SHORTCUT_DEFAULTS holds 15. Iterating only
		; the defaults meant a slot the user added (say meta_b) was written to
		; config.toml by SetKeyboardShortcutAction, and then never read back on the
		; Reload that same function triggers: absent from KeyboardShortcutAssignments,
		; so no hotkey is registered and the entry vanishes from the menu too. The
		; value stays on disk, so nothing looks lost — the addition just appears not
		; to have taken.
		SlotsToRead := Map()
		for Slot, _ in KEYBOARD_SHORTCUT_DEFAULTS
				SlotsToRead[Slot] := true
		if IsSet(_IniCache) and _IniCache.Has(ConfigKey.SHORTCUTS_KEYBOARD) {
				for Slot, _ in _IniCache[ConfigKey.SHORTCUTS_KEYBOARD]
						SlotsToRead[Slot] := true
		}

		for Slot, _ in SlotsToRead {
				; A slot this build's owner does not bind (a hand-written primary_f1, a
				; case variant, an unknown physical key) is the unused key the boot
				; loader already warned about: it stays on disk for the cleanup and
				; must never become a live hotkey.
				if !KEYBOARD_SHORTCUT_DEFAULTS.Has(Slot) && !KeyboardSlotIsCatalogued(Slot) {
						try LoggerInfo("Shortcuts", "Keyboard slot '{1}' is not a slot of this build; it is left for the configuration cleanup.", Slot)
						continue
				}
				Value := IniCacheGet(_IniCache, ConfigKey.SHORTCUTS_KEYBOARD, Slot)
				if (Value != "_" and (Value == "none" or GESTURE_ACTIONS.Has(Value)))
						KeyboardShortcutAssignments[Slot] := Value
				else if (Value != "_")
						; Falling back to the shipped default is the right behaviour; doing
						; it silently is not. The key then fires a DIFFERENT action than the
						; one the user configured, and nothing anywhere says why. A slot with
						; no default resolves to "" here, which reads as "unassigned".
						try LoggerWarn("Shortcuts", "Keyboard slot '{1}' has unknown action '{2}' — falling back to '{3}'.", Slot, Value,
								KeyboardShortcutAssignments.Has(Slot) ? KeyboardShortcutAssignments[Slot] : "(none)")
		}
}

/**
 * The physical key a slot's letter lives on when the layout owner decides it: a
 * letter the Ergopti emulation remapped (the slot follows the letter, not the key
 * the host layout prints on it), and the apostrophe, which a host layout may type
 * with Shift while the chord means the key alone.
 * @param {String} SlotId Neutral slot id.
 * @returns {String} Canonical "SCnnn", or "" when the host layout answers.
 */
KeyboardSlotLayoutScan(SlotId) {
		global RemappedList
		Native := SlotRoleNative(SlotId)
		if !Native.Has("key")
				return ""
		Char := SlotRoleChordKey(Native["key"])
		if StrLen(Char) != 1 || !(RemappedList.Has(Char) || Char == "'")
				return ""
		return StarSlotNormalizeScan(RetrieveScancode(Char))
}

/**
 * The physical key a Win slot binds. A textual Win chord cannot be relied on:
 * AutoHotkey registers it with RegisterHotKey when the chord is free, and when
 * Windows holds it (Win+S, Win+E, Win+1, Win+Tab) falls back to its hook, which
 * reads a key carrying any scan-code hotkey from the scan-code table. The layout
 * tables give almost every key one, inert or not, so the textual variant never
 * fired and Windows kept the chord. An exact #SCnnn variant is found in that table.
 * A key already spelled by its scan (sc029, sc03a) or one the host layout does not
 * have stays with its chord.
 * @param {String} SlotId A meta_ slot id.
 * @returns {String} Canonical "SCnnn", or "" when the chord itself must be bound.
 */
KeyboardSlotWinScan(SlotId) {
		LayoutScan := KeyboardSlotLayoutScan(SlotId)
		if LayoutScan != ""
				return LayoutScan
		Native := SlotRoleNative(SlotId)
		if !Native.Has("key")
				return ""
		Key := SlotRoleChordKey(Native["key"])
		if RegExMatch(Key, "i)^(?:sc|vk)[0-9a-f]")
				return ""
		Code := GetKeySC(Key)
		return Code > 0 ? Format("SC{:03X}", Code) : ""
}

/**
 * The canonical chord a slot binds: its key is the physical one where the layout
 * owner decides it (KeyboardSlotLayoutScan).
 * @param {String} SlotId Neutral slot id.
 * @param {String} Scan The slot's layout scan, "" for none.
 * @returns {String} The chord, or "" when the slot names no modifier.
 */
_KeyboardSlotBoundChord(SlotId, Scan) {
		Chord := _KeyboardSlotChord(SlotId)
		if Scan == "" || Chord == ""
				return Chord
		Parsed := ChordParse(Chord)
		Formatted := ChordFormat(Parsed["mods"], StrLower(Scan))
		return Formatted["ok"] ? Formatted["label"] : ""
}

/**
 * Registers every configured slot. A Win slot binds its physical key
 * (KeyboardSlotWinScan) and, on a key of the physical registry, joins the broker,
 * which holds that Win variant for the remap of the same key too. A Ctrl or Alt slot
 * on a remapped key shares the layout's own variant, which asks at each press; the
 * others take their own hotkey through the registrar, which reports refusal by
 * returning "".
 * @returns {Integer} The slots bound.
 */
KeyboardShortcutsBindAll() {
		global KeyboardShortcutAssignments
		LoggerStart("KeyboardShortcuts", "Registering configurable keyboard hotkeys…")
		Bound := 0
		for Slot, Action in KeyboardShortcutAssignments {
				if Slot == StarSlot()["id"]
						continue
				Joined := _KeyboardShortcutJoinBroker(Slot, Action)
				if Joined {
						_KeyboardShortcutRecordBinding(Slot, "broker")
						Bound += Joined == 2 ? 1 : 0
						continue
				}
				if Action == "none"
						continue
				; A physical slot is the delivery owner's (shortcuts/engine/physical_delivery.ahk).
				if PhysicalSlots.IsNamespace(Slot) {
						_KeyboardShortcutRecordBinding(Slot, "physical")
						continue
				}
				IsWinSlot := SubStr(Slot, 1, 5) == "meta_"
				Scan := IsWinSlot ? KeyboardSlotWinScan(Slot) : KeyboardSlotLayoutScan(Slot)
				; The broker asks at each press; a native hotkey would swallow the chord
				; with the Shortcuts category off. Turning it on binds the slot live
				; (KeyboardShortcutsFollowCategory).
				if !IsCategoryGated("Shortcuts")
						continue
				Chord := _KeyboardSlotBoundChord(Slot, Scan)
				if Chord == "" {
						LoggerWarn("KeyboardShortcuts", "Slot '{1}' skipped — chord not resolvable.", Slot)
						continue
				}
				Variant := _KeyboardSlotLayoutVariant(Slot, Scan, Chord)
				if Variant != "" {
						_KeyboardShortcutLayoutChords()[Variant] := Slot
						_KeyboardShortcutRecordBinding(Slot, "layout")
						LoggerDebug("KeyboardShortcuts", "Hotkey '{1}' → '{2}' shares the layout's {3}.", Slot, Action, Variant)
						Bound++
						continue
				}
				Handle := HotkeyRegistrarBind(Chord, ((_s) => (*) => RunKeyboardShortcutAction(_s))(Slot))
				if Handle == "" {
						LoggerWarn("KeyboardShortcuts", "Failed to register hotkey '{1}' ({2}).", Slot, Chord)
						continue
				}
				LoggerDebug("KeyboardShortcuts", "Hotkey '{1}' → '{2}' registered.", Slot, Action)
				StarSlotRecordOrdinaryHandle(Slot, Handle)
				KeyboardShortcutRecordHandle(Slot, Action, Handle)
				_KeyboardShortcutRecordBinding(Slot, "handle", Handle, Chord)
				Bound++
		}
		LoggerSuccess("KeyboardShortcuts", "Configurable hotkeys registered ({1} active).", Bound)
		Bound += PhysicalShortcutDelivery.BindAll()
		return Bound
}

; Records a slot the physical Win broker serves into the unstarted broker, by the
; boot's rules: an explicit meta_SCnnn slot always, a Win slot whose key is a
; physical one while it holds an action.
; @param Slot {String} The keyboard slot.
; @param Action {String} Its action.
; @returns {Integer} 0 when the broker does not serve it, 1 for an explicit
;   physical slot, 2 for a Win slot on a physical key.
_KeyboardShortcutJoinBroker(Slot, Action) {
		if StarSlotRecordOrdinaryPhysical(Slot, Action)
				return 1
		if Action == "none" || SubStr(Slot, 1, 5) != "meta_" || PhysicalSlots.IsNamespace(Slot)
				return 0
		Scan := KeyboardSlotWinScan(Slot)
		if Scan == "" || KeyboardSlotPhysicalScan("meta_" . Scan) == ""
				return 0
		StarSlotRecordOrdinaryScan(Scan, Slot, Action)
		return 2
}

; Whether a Win slot would join the broker, without recording it.
; @param Slot {String} The keyboard slot.
; @returns {Integer}
_KeyboardShortcutBrokerServes(Slot) {
		if RegExMatch(Slot, "i)^meta_SC[0-9a-f]{3}$")
				return true
		if SubStr(Slot, 1, 5) != "meta_" || PhysicalSlots.IsNamespace(Slot)
				return false
		Scan := KeyboardSlotWinScan(Slot)
		return Scan != "" && KeyboardSlotPhysicalScan("meta_" . Scan) != ""
}

; Records every slot into the stopped Win broker as the boot does: the slots
; it serves, and the own hotkey of every other Win slot, which the broker takes
; over when that slot's chord is the ★ key's.
_KeyboardShortcutRecordBrokerSlots() {
		global KeyboardShortcutAssignments
		for Slot, Action in KeyboardShortcutAssignments {
				if Slot == StarSlot()["id"]
						continue
				Binding := _KeyboardShortcutBindings().Get(Slot, 0)
				if _KeyboardShortcutJoinBroker(Slot, Action) {
						; A hotkey of its own from before stays off: the broker answers now.
						if (Binding is Map) && Binding["kind"] == "handle"
								HotkeyRegistrarSetEnabled(Binding["handle"], false)
						_KeyboardShortcutRecordBinding(Slot, "broker")
						continue
				}
				if (Binding is Map) && Binding["kind"] == "handle"
						StarSlotRecordOrdinaryHandle(Slot, Binding["handle"])
		}
}

/**
 * Follows a keyboard slot change in the physical Win broker, live. Each change
 * advances the configuration generation every broker variant is bound to, so
 * without a new cohort Win+★ and every Win slot the broker serves stopped
 * answering until the next reload (menu-live-apply-2026-12-09).
 * @param RestartFn {Func} Test seam; StarSlotRestartLive by default.
 * @returns {Integer} True once the broker serves the new slots.
 */
KeyboardShortcutsFollowBroker(RestartFn := 0) {
		global ConfigurationFile, KeyboardShortcutAssignments
		Present := Map()
		; Read fresh and uncached: ParseConfigTomlFile is the boot's admission and
		; publishes its snapshot. Only a started broker claims from the file.
		if StarSlotState()["initialized"] {
				Parsed := TOML_ParseFreshFile(ConfigurationFile)
				if (Parsed is Map) && (Parsed.Get(ConfigKey.SHORTCUTS_KEYBOARD, 0) is Map)
						Present := Parsed[ConfigKey.SHORTCUTS_KEYBOARD]
		}
		Restart := HasMethod(RestartFn, "Call") ? RestartFn : StarSlotRestartLive
		if Restart.Call(_KeyboardShortcutRecordBrokerSlots, Present) != true
				return false
		; A Win slot's own hotkey the broker gave back follows its action again.
		for Slot, Binding in _KeyboardShortcutBindings() {
				if Binding["kind"] != "handle" || SubStr(Slot, 1, 5) != "meta_" || StarSlotOwnsOrdinarySlot(Slot)
						continue
				Action := KeyboardShortcutAssignments.Get(Slot, "none")
				HotkeyRegistrarSetEnabled(Binding["handle"], Action != "none" && !AiActionBlocked(Action)
						&& IsCategoryGated("Shortcuts"))
		}
		return true
}

; How each slot is bound, by slot: "handle" (its own registrar hotkey, with
; "handle"), "layout" (a layout variant), "broker" (the physical Win broker) or
; "physical" (the physical delivery owner). A function, not a global: the boot
; binds the slots before this file's include.
; @returns {Map}
_KeyboardShortcutBindings() {
		static Bindings := Map()
		return Bindings
}

_KeyboardShortcutRecordBinding(Slot, Kind, Handle := "", Chord := "") {
		_KeyboardShortcutBindings()[Slot] := Map("kind", Kind, "handle", Handle, "chord", Chord)
}

/**
 * Applies a slot's new action to the running hotkeys, as the boot would bind it.
 * Every press asks the slot's action (RunKeyboardShortcutAction, the layout
 * variant, the broker's winner), so a slot already bound only needs its own
 * hotkey turned off on "none", back on for an action, or held off for an AI
 * action while the AI is off; an unbound slot taking its first action is bound
 * now. A Win slot the broker serves is taken in by KeyboardShortcutsFollowBroker,
 * which the caller runs after every change; a physical slot follows the
 * delivery owner (PhysicalShortcutDelivery.Follow).
 * @param {String} Slot The keyboard slot.
 * @param {String} Action Its new action, already published.
 * @param {Func} SetEnabledFn Test seam; HotkeyRegistrarSetEnabled by default.
 * @param {Func} BindFn Test seam; HotkeyRegistrarBind by default.
 * @param {Func} PhysicalFn Test seam; PhysicalShortcutDelivery.Follow by default.
 * @returns {Boolean} True when the action is live, false when it needs a reload.
 */
KeyboardShortcutApplyLive(Slot, Action, SetEnabledFn := 0, BindFn := 0, PhysicalFn := 0) {
		SetEnabled := HasMethod(SetEnabledFn, "Call") ? SetEnabledFn : HotkeyRegistrarSetEnabled
		if Slot == StarSlot()["id"]
				return true
		if PhysicalSlots.IsNamespace(Slot) {
				Follow := HasMethod(PhysicalFn, "Call") ? PhysicalFn
						: ObjBindMethod(PhysicalShortcutDelivery, "Follow")
				if Follow.Call(Slot, Action) != true
						return false
				_KeyboardShortcutRecordBinding(Slot, "physical")
				return true
		}
		Binding := _KeyboardShortcutBindings().Get(Slot, 0)
		if (Binding is Map) {
				Kind := Binding["kind"]
				if (Kind == "layout" || Kind == "broker")
						return true
				if (Kind != "handle")
						return false
				Handle := Binding["handle"]
				if AiActionIsAi(Action)
						_KeyboardShortcutAiHandles()[Slot] := Handle
				; The broker keeps the hotkey of a slot it took disabled.
				if StarSlotOwnsOrdinarySlot(Slot)
						return true
				Wanted := Action != "none" && !AiActionBlocked(Action) && IsCategoryGated("Shortcuts")
				if (SetEnabled.Call(Handle, Wanted) == true)
						return true
				LoggerError("KeyboardShortcuts", "Slot '{1}' could not be turned {2} live.", Slot, Wanted ? "on" : "off")
				return false
		}
		if (Action == "none")
				return true
		return _KeyboardShortcutBindLive(Slot, Action, SetEnabled, BindFn)
}

; Binds a slot that held no action at start, by the boot's own rules.
_KeyboardShortcutBindLive(Slot, Action, SetEnabled, BindFn) {
		; The broker takes this one in when it is acquired again (KeyboardShortcutsFollowBroker).
		if _KeyboardShortcutBrokerServes(Slot)
				return true
		; The boot binds nothing while the category is off; switching it on binds
		; the slot then (KeyboardShortcutsFollowCategory).
		if !IsCategoryGated("Shortcuts")
				return true
		Scan := SubStr(Slot, 1, 5) == "meta_" ? KeyboardSlotWinScan(Slot) : KeyboardSlotLayoutScan(Slot)
		Chord := _KeyboardSlotBoundChord(Slot, Scan)
		if (Chord == "") {
				LoggerWarn("KeyboardShortcuts", "Slot '{1}' skipped — chord not resolvable.", Slot)
				return true
		}
		Variant := _KeyboardSlotLayoutVariant(Slot, Scan, Chord)
		if (Variant != "") {
				_KeyboardShortcutLayoutChords()[Variant] := Slot
				_KeyboardShortcutRecordBinding(Slot, "layout")
				return true
		}
		Bind := HasMethod(BindFn, "Call") ? BindFn : HotkeyRegistrarBind
		Handle := Bind.Call(Chord, ((_s) => (*) => RunKeyboardShortcutAction(_s))(Slot))
		if (Handle == "") {
				LoggerWarn("KeyboardShortcuts", "Failed to register hotkey '{1}' ({2}).", Slot, Chord)
				return true
		}
		KeyboardShortcutRecordHandle(Slot, Action, Handle)
		_KeyboardShortcutRecordBinding(Slot, "handle", Handle, Chord)
		if AiActionBlocked(Action) && (SetEnabled.Call(Handle, false) != true) {
				LoggerError("KeyboardShortcuts", "Slot '{1}' could not be held back while the AI is off.", Slot)
				return false
		}
		return true
}

/**
 * Follows the Shortcuts category gate just published, live: every slot's own
 * hotkey is turned on or off with the gate, a slot the boot skipped while the
 * gate was off is bound now by the boot's own rules, and the Win broker, whose
 * criterion reads the gate, is acquired again. A layout variant's slot asks the
 * gate at each press (KeyboardShortcutRunLayoutChord); a physical slot is the
 * delivery owner's. Until 2026-12-12 the switch reloaded the driver, about ten
 * seconds, because KeyboardShortcutsBindAll binds no slot while it is off.
 * @param {Func} SetEnabledFn Test seam; HotkeyRegistrarSetEnabled by default.
 * @param {Func} BindFn Test seam; HotkeyRegistrarBind by default.
 * @param {Func} BrokerFn Test seam; KeyboardShortcutsFollowBroker by default.
 * @returns {Boolean} True when every slot follows the gate; a refusal is logged.
 */
KeyboardShortcutsFollowCategory(SetEnabledFn := 0, BindFn := 0, BrokerFn := 0) {
		global KeyboardShortcutAssignments
		SetEnabled := HasMethod(SetEnabledFn, "Call") ? SetEnabledFn : HotkeyRegistrarSetEnabled
		On := IsCategoryGated("Shortcuts")
		Settled := true
		for Slot, Action in KeyboardShortcutAssignments {
				if Slot == StarSlot()["id"] || PhysicalSlots.IsNamespace(Slot)
						continue
				Binding := _KeyboardShortcutBindings().Get(Slot, 0)
				if !(Binding is Map) {
						if On && Action != "none" && !_KeyboardShortcutBindLive(Slot, Action, SetEnabled, BindFn)
								Settled := false
						continue
				}
				if Binding["kind"] != "handle" || StarSlotOwnsOrdinarySlot(Slot)
						continue
				Wanted := On && Action != "none" && !AiActionBlocked(Action)
				if SetEnabled.Call(Binding["handle"], Wanted) == true
						continue
				Settled := false
				LoggerError("KeyboardShortcuts", "Slot '{1}' could not follow the Shortcuts category (enabled={2}).",
						Slot, Wanted ? "true" : "false")
		}
		Broker := HasMethod(BrokerFn, "Call") ? BrokerFn : KeyboardShortcutsFollowBroker
		return Broker.Call() == true && Settled
}

/**
 * Follows the built-in emulation turned on or off live (LayoutEmulationFollow):
 * RemappedList, which decides the physical key of a slot's letter, has just
 * been published, so every Ctrl, Alt and Win slot not served by the Win broker
 * or the physical delivery owner is bound again by the boot's own rules. A slot
 * whose chord the emulation now owns shares its layout variant and its own
 * hotkey is released; a slot that leaves the layout variant, or whose chord
 * moved to another key, takes its own hotkey on the key it names now. The
 * caller acquires the Win broker again afterwards.
 * @param {Func} UnbindFn Test seam; HotkeyRegistrarUnbind by default.
 * @param {Func} SetEnabledFn Test seam; HotkeyRegistrarSetEnabled by default.
 * @param {Func} BindFn Test seam; HotkeyRegistrarBind by default.
 * @returns {Boolean} True when every slot follows; a refusal is logged.
 */
KeyboardShortcutsFollowLayout(UnbindFn := 0, SetEnabledFn := 0, BindFn := 0) {
		global KeyboardShortcutAssignments
		Unbind := HasMethod(UnbindFn, "Call") ? UnbindFn : HotkeyRegistrarUnbind
		SetEnabled := HasMethod(SetEnabledFn, "Call") ? SetEnabledFn : HotkeyRegistrarSetEnabled
		Bindings := _KeyboardShortcutBindings()
		Chords := _KeyboardShortcutLayoutChords()
		Settled := true
		for Slot, Action in KeyboardShortcutAssignments {
				if Slot == StarSlot()["id"] || PhysicalSlots.IsNamespace(Slot)
						continue
				Binding := Bindings.Get(Slot, 0)
				if (Binding is Map) && Binding["kind"] != "handle" && Binding["kind"] != "layout"
						continue
				; The broker holds this one's hotkey for the ★ key and hands it back itself.
				if StarSlotOwnsOrdinarySlot(Slot)
						continue
				IsWinSlot := SubStr(Slot, 1, 5) == "meta_"
				Scan := IsWinSlot ? KeyboardSlotWinScan(Slot) : KeyboardSlotLayoutScan(Slot)
				Chord := _KeyboardSlotBoundChord(Slot, Scan)
				Variant := Chord == "" ? "" : _KeyboardSlotLayoutVariant(Slot, Scan, Chord)
				if (Binding is Map) && Binding["kind"] == "handle" && Variant == "" && Binding.Get("chord", "") == Chord
						continue
				; What the slot was bound to is released before it binds anew.
				for Spec, Owner in Chords.Clone() {
						if Owner == Slot
								Chords.Delete(Spec)
				}
				if (Binding is Map) && Binding["kind"] == "handle" {
						if _KeyboardShortcutAiHandles().Has(Slot)
								_KeyboardShortcutAiHandles().Delete(Slot)
						if Unbind.Call(Binding["handle"]) != true {
								LoggerError("KeyboardShortcuts", "Slot '{1}' could not release its hotkey to follow the layout.", Slot)
								Settled := false
								continue
						}
				}
				if (Binding is Map)
						Bindings.Delete(Slot)
				if Action == "none" || Chord == ""
						continue
				if Variant != "" {
						Chords[Variant] := Slot
						_KeyboardShortcutRecordBinding(Slot, "layout")
						continue
				}
				if !_KeyboardShortcutBindLive(Slot, Action, SetEnabled, BindFn)
						Settled := false
		}
		return Settled
}

; The slots set on a Ctrl or Alt variant the layout owns, by native spec. A function,
; not a global: the boot binds the slots before this file's include.
; @returns {Map}
_KeyboardShortcutLayoutChords() {
		static Chords := Map()
		return Chords
}

; The native variant of a slot's chord when RemapKey already registered it: the
; registrar would refuse it as another producer's, and the slot would never fire.
; @param Slot {String} The slot.
; @param Scan {String} Its layout scan, "" when the host layout answers.
; @param Chord {String} Its bound chord.
; @returns {String} A LAYOUT_REMAP_CHORD_PREFIXES chord ("^SCnnn", "^+SCnnn",
;          "!SCnnn" or "!+SCnnn"), or "" when the slot takes its own hotkey.
_KeyboardSlotLayoutVariant(Slot, Scan, Chord) {
		global RemappedList
		if Scan == "" || !RemappedList.Has(SlotRoleChordKey(SlotRoleNative(Slot)["key"]))
				return ""
		Parsed := ChordParse(Chord)
		Spec := HotkeyRegistrarNativeSpec(Parsed["mods"], Parsed["key"])
		return RegExMatch(Spec, "^[\^!]\+?SC[0-9A-F]{3}$") ? Spec : ""
}

; Runs the slot set on a layout variant. An unassigned slot and an AI action held
; back leave the chord to the layout, as a released native hotkey would.
; @param Variant {String} The native spec.
; @returns {Boolean} True when a slot took the press.
KeyboardShortcutRunLayoutChord(Variant) {
		global KeyboardShortcutAssignments
		Slot := _KeyboardShortcutLayoutChords().Get(Variant, "")
		if Slot == ""
				return false
		Action := KeyboardShortcutAssignments.Get(Slot, "none")
		; The category switch applies live: a slot recorded while it was on stands
		; down once it is off, as the boot records none then.
		if Action == "none" || AiActionBlocked(Action) || !IsCategoryGated("Shortcuts")
				return false
		RunKeyboardShortcutAction(Slot)
		return true
}

RunKeyboardShortcutAction(SlotId) {
		global KeyboardShortcutAssignments, GESTURE_ACTIONS
		Action := KeyboardShortcutAssignments.Has(SlotId) ? KeyboardShortcutAssignments[SlotId] : "none"
		if (Action == "none" or !GESTURE_ACTIONS.Has(Action))
				return
		; Re-read at delivery: the switch may have turned off since the press.
		if AiActionBlocked(Action) {
				LoggerDebug("KeyboardShortcuts", "Slot '{1}' -> '{2}' held back: the AI is off.", SlotId, Action)
				return
		}
		CapsWordAutoOffRunShortcut(() => GestureInvokeAction(Action, GestureBindingId("keyboard", SlotId)))
}

; The registrar handles of the keyboard slots bound to an AI action, by slot. A
; function, not a global: the boot binds the slots before this file's include.
; @returns {Map}
_KeyboardShortcutAiHandles() {
		static Handles := Map()
		return Handles
}

; Retains the handle of a slot bound to an AI action, which follows the AI switch.
; @param SlotId {String} The keyboard slot.
; @param Action {String} Its action.
; @param Handle {String} Its registrar handle.
KeyboardShortcutRecordHandle(SlotId, Action, Handle) {
		if AiActionIsAi(Action)
				_KeyboardShortcutAiHandles()[SlotId] := Handle
}

; Follows the AI switch: the hotkeys bound to an AI action are released while the
; AI is off, so the chord reaches the application, and armed again by the
; switch-on with no reload. A native hotkey cannot ask at each press, unlike every
; other key layer. A slot the physical Win broker took stays with it: the broker's
; criterion asks at each press. A refusal is logged and the others still follow.
; @param SetEnabledFn {Func} Test seam; HotkeyRegistrarSetEnabled by default.
; @returns {Boolean} True when every handle holds the wanted state.
KeyboardShortcutsFollowAiSwitch(SetEnabledFn := 0) {
		global KeyboardShortcutAssignments
		SetEnabled := HasMethod(SetEnabledFn, "Call") ? SetEnabledFn : HotkeyRegistrarSetEnabled
		Settled := true
		for SlotId, Handle in _KeyboardShortcutAiHandles() {
				if StarSlotOwnsOrdinarySlot(SlotId)
						continue
				Wanted := !AiActionBlocked(KeyboardShortcutAssignments.Get(SlotId, "none"))
						&& IsCategoryGated("Shortcuts")
				Accepted := false
				try Accepted := SetEnabled.Call(Handle, Wanted)
				catch as Err
						LoggerError("KeyboardShortcuts", "Slot '{1}' raised while following the AI switch: {2}.", SlotId, Err.Message)
				if (Accepted == true)
						continue
				Settled := false
				LoggerError("KeyboardShortcuts", "Slot '{1}' could not follow the AI switch (enabled={2}).", SlotId, Wanted ? "true" : "false")
		}
		return Settled
}

; Assigns an action to a keyboard slot and applies it to the running hotkeys
; (KeyboardShortcutApplyLive), then acquires the Win broker's cohort again
; (KeyboardShortcutsFollowBroker), without a reload.
; @param SlotId {String} The keyboard slot.
; @param ActionName {String} A catalogue action id, or "none".
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @returns {Boolean} False when nothing was committed.
SetKeyboardShortcutAction(SlotId, ActionName, RebuildFn := 0) {
		global KeyboardShortcutAssignments
		if !GestureAssignConfiguredAction(&KeyboardShortcutAssignments,
				"keyboard", ConfigKey.SHORTCUTS_KEYBOARD, SlotId, ActionName)
				return false
		StarSlotConfigurationChanged()
		; Only a hotkey that cannot be retired or a broker that cannot be acquired
		; again still reloads: the reload's fresh boot is then the only owner left.
		if !KeyboardShortcutApplyLive(SlotId, ActionName) || !KeyboardShortcutsFollowBroker() {
				LoggerError("KeyboardShortcuts", "Slot '{1}' could not be applied live: reloading.", SlotId)
				return ReloadPreservingSuspend()
		}
		LoggerInfo("KeyboardShortcuts", "Slot '{1}' runs '{2}' from now on, without a reload.", SlotId, ActionName)
		return MenuFollowLiveChange("KeyboardShortcuts", RebuildFn)
}

_MakeKeyboardShortcutHandler(SlotId, ActionName) {
		return (*) => SetKeyboardShortcutAction(SlotId, ActionName)
}

_FormatSlotLabel(SlotId) {
		if SlotId == StarSlot()["id"]
				return StarSlotLabel()
		Native := SlotRoleNative(SlotId)
		if !Native.Has("modifiers")
				return SlotId
		; A named key (Space, Caps Lock) and every modifier read as the shared key
		; name table names them in the user's language (« Ctrl + Maj + V »); a
		; letter, digit or sign prints the catalogue's own legend.
		Suffix := Native["key"]
		if (KeyNameCanonical(Suffix) != "") {
				Key := KeyNameLabel(Suffix)
		} else {
				Key := StrUpper(Suffix)
				for Entry in SlotRolesData()["keys"] {
						if Entry["id"] == Suffix
								Key := Entry["label"]
				}
		}
		Label := ""
		for Modifier in Native["modifiers"]
				Label .= KeyNameLabel(Modifier) . " + "
		return Label . Key
}

; The modifiers of one keyboard-slot group, named as its rows name them
; (« Ctrl + Maj »), for the picker that adds a slot to the group.
; @param Prefix {String} A group prefix of KEYBOARD_SLOT_GROUPS, e.g. "primary_shift_".
; @returns {String}
_KeyboardSlotFamilyLabel(Prefix) {
		; Any key of the family carries its modifiers; "a" is in every slot domain.
		Native := SlotRoleNative(Prefix . "a")
		if !Native.Has("modifiers") || Native["modifiers"].Length == 0
				throw ValueError("The keyboard-slot group names no modifier.", -1, Prefix)
		Label := ""
		for Modifier in Native["modifiers"]
				Label .= (Label == "" ? "" : " + ") . KeyNameLabel(Modifier)
		return Label
}

; The heading or the Add row of one keyboard-slot group: the group's template
; filled with its modifiers
; (« Raccourcis Ctrl + Maj », « ⊕ Ajouter un raccourci Win + … »).
; @param GroupInfo {Map} An entry of KEYBOARD_SLOT_GROUPS.
; @param Field {String} "group_key" or "add_key".
; @returns {String}
_KeyboardSlotGroupText(GroupInfo, Field) {
		return KeyNameFill(GroupInfo[Field], _KeyboardSlotFamilyLabel(GroupInfo["prefix"]))
}

; The keyboard-shortcut groups, in display order. The i18n KEYS are stored, never
; the translated labels: a static initialised with t() would freeze the language
; at first call, and the menu is rebuilt on a language switch expecting the new one
global KEYBOARD_SLOT_GROUPS := [
		Map("prefix", "alt_", "group_key", "menu.shortcuts.alt_group", "add_key", "menu.shortcuts.alt_add"),
		Map("prefix", "primary_", "group_key", "menu.shortcuts.ctrl_group", "add_key", "menu.shortcuts.ctrl_add"),
		Map("prefix", "primary_shift_", "group_key", "menu.shortcuts.ctrl_shift_group", "add_key", "menu.shortcuts.ctrl_shift_add"),
		Map("prefix", "meta_", "group_key", "menu.shortcuts.win_group", "add_key", "menu.shortcuts.win_add"),
]

/**
 * The list provider for the manifest's "keyboard_slots" entry.
 *
 * Returns row DATA, never a Menu: the renderer owns the menu shape, which is
 * what removed the whole class of bug this used to be. It was a Menu.Insert
 * splice with no idempotence check, and AHK v2's Insert APPENDS on an existing
 * label rather than merging, so every updater-driven tray refresh grew the
 * submenu by five more rows. A provider cannot splice anything.
 * @returns {Array} Rows of Map("label", …, "items", …) for the renderer.
 */
KeyboardSlotRows() {
		global KeyboardShortcutAssignments, GESTURE_ACTIONS, KEYBOARD_SLOT_GROUPS

		Rows := []
		for GroupInfo in KEYBOARD_SLOT_GROUPS {
				Prefix := GroupInfo["prefix"]
				; The group opens with its restore and clear, declared by
				; keyboard_group_scope_controls like on the two other drivers.
				Assigned := 0
				Items := MenuRenderer_TemplateRows("keyboard_group_scope_controls", Map(
						MenuCommand.SCOPE_RESTORE, _KeyboardSlotGroupScopeCommand.Bind(Prefix, "recommended"),
						MenuCommand.SCOPE_CLEAR, _KeyboardSlotGroupScopeCommand.Bind(Prefix, "clear")),
						Map("keyboard_group_ready", (*) => true), Map())
				if !(Items is Array) || Items.Length != 3
						throw Error("The keyboard group scope rows are not declared.")
				for Slot, Action in KeyboardShortcutAssignments {
						if KeyboardSlotGroupOf(Slot) != Prefix or (Action == "none")
								continue
						Assigned += 1
						; The ★ key's slot is an ordinary Win row that also says why
						; its chord is inactive (no key types ★ directly, paused…).
						if Slot == StarSlot()["id"] {
								for Row in StarSlotRows()
										Items.Push(Row)
								continue
						}
						ActionLabel := GESTURE_ACTIONS.Has(Action) ? GestureActionDisplayLabel(Action, GestureBindingId("keyboard", Slot)) : Action
						Items.Push(Map(
								"label", LabelValue(_FormatSlotLabel(Slot), ActionLabel),
								"action", ((_s) => (*) => ShowKeyboardShortcutPicker(_s))(Slot)
						))
				}
				Items.Push(Map(
						"label", _KeyboardSlotGroupText(GroupInfo, "add_key"),
						"action", ((_p) => (*) => ShowKeyboardSlotPicker(_p))(Prefix)
				))
				; « Raccourcis Alt (n) »: the group names how many of its slots run
				; an action, counted as « Hotstrings (3 459) » is (maintainer, 2026-12-21).
				Rows.Push(Map("label", _KeyboardSlotGroupText(GroupInfo, "group_key") . " (" . FmtCount(Assigned) . ")",
						"items", Items))
		}
		return Rows
}

/**
 * The keyboard-slot group a slot is listed in: the LONGEST group prefix that
 * matches it, or "primary_shift_v" would also belong to the Ctrl group. The tray
 * and the group's restore and clear ask this one rule.
 * @param {String} Slot Persisted slot id.
 * @returns {String} The group prefix, or "" when no group lists the slot.
 */
KeyboardSlotGroupOf(Slot) {
		global KEYBOARD_SLOT_GROUPS
		Found := ""
		for GroupInfo in KEYBOARD_SLOT_GROUPS {
				Prefix := GroupInfo["prefix"]
				if SubStr(Slot, 1, StrLen(Prefix)) == Prefix && StrLen(Prefix) > StrLen(Found)
						Found := Prefix
		}
		return Found
}

; Whether one configuration row belongs to a modifier group: its slot, or an
; action parameter of the binding that slot dispatches under.
_KeyboardSlotGroupOwnsRow(Prefix, Row) {
		if Row.Section == ConfigKey.SHORTCUTS_KEYBOARD
				return KeyboardSlotGroupOf(Row.Key) == Prefix
		BindingPrefix := GestureBindingId("keyboard", "")
		if Row.Section != "action_parameters" || SubStr(Row.Key, 1, StrLen(BindingPrefix)) != BindingPrefix
				return false
		Rest := SubStr(Row.Key, StrLen(BindingPrefix) + 1)
		Separator := InStr(Rest, "__")
		return Separator > 1 && KeyboardSlotGroupOf(SubStr(Rest, 1, Separator - 1)) == Prefix
}

/**
 * The rows that put one modifier group of the keyboard slots back to its
 * preset ("recommended": each shipped slot of the group takes its recommended
 * action and the slots the user added are removed) or empty it ("clear").
 * They are the Shortcuts scope's own rows narrowed to the group, so the group
 * restores exactly what the whole Shortcuts restore would.
 * @param {String} Prefix A bindable group prefix of KEYBOARD_SLOT_GROUPS.
 * @param {String} Mode "recommended" or "clear".
 * @returns {Array} Sparse configuration rows.
 */
KeyboardSlotGroupScopeRows(Prefix, Mode) {
		global KEYBOARD_SLOT_GROUPS
		if !(Mode == "recommended" or Mode == "clear")
				throw ValueError("Unknown keyboard group scope mode.", -1, Mode)
		Bindable := false
		for GroupInfo in KEYBOARD_SLOT_GROUPS
				Bindable := Bindable || (GroupInfo["prefix"] == Prefix)
		if !Bindable
				throw ValueError("Unknown keyboard slot group.", -1, Prefix)
		Owners := Map("action_parameter_domain", ConfigScopeActionParameterDomain)
		Inventory := ManifestScopeInventory("shortcuts", Map("parameters", ConfigScopeActionParameterPaths), Owners)
		Rows := []
		for Row in ManifestScopePlan("shortcuts", Mode, Inventory, Owners).operations {
				if _KeyboardSlotGroupOwnsRow(Prefix, Row)
						Rows.Push(Row)
		}
		for Row in ConfigIOShortcutScopeOperations("shortcuts", Mode) {
				if _KeyboardSlotGroupOwnsRow(Prefix, Row)
						Rows.Push(Row)
		}
		return Rows
}

; Restores or clears one modifier group the way every scope row does: a
; backup and one conditional write (no question), settled in this process and
; followed live like the whole Shortcuts scope (ShortcutsScopeRunLive); until
; 2026-12-12 a reload read it.
; @param Prefix {String} The group prefix.
; @param Mode {String} "recommended" or "clear".
; @param Options {Map} Scope ports (path, reload, live, follow...) for tests.
; @return {Map} The scope receipt.
KeyboardSlotGroupApplyScope(Prefix, Mode, Options := unset) {
		Owned := IsSet(Options) ? Options.Clone() : Map()
		return ShortcutsScopeRunLive(Mode, Owned, (Candidate) => ConfigScopeCommitOperations("shortcuts", Mode,
				KeyboardSlotGroupScopeRows.Bind(Prefix, Mode), Candidate))
}

; Menu callback: the native menu arguments never reach the scope options.
_KeyboardSlotGroupScopeCommand(Prefix, Mode, *) {
		return KeyboardSlotGroupApplyScope(Prefix, Mode)
}

/**
 * Removes the custom keyboard slots accepted by this persistence owner's
 * grammar, and the key-combination slots the manifest does not declare.
 */
ConfigIOShortcutScopeOperations(ScopeId, Mode) {
	global KeyboardShortcutAssignments
	if ScopeId != "shortcuts" || !(Mode == "recommended" || Mode == "clear")
		throw ValueError("Shortcut persistence cannot reset another configuration scope.")
	if !IsSet(KeyboardShortcutAssignments) || !(KeyboardShortcutAssignments is Map)
		throw Error("Keyboard shortcut inventory is unavailable.")
	Rows := []
	for Slot in KeyboardShortcutAssignments {
		if TomlConfigForeignOwner(ConfigKey.SHORTCUTS_KEYBOARD, Slot) != "ConfigIO"
			continue
		if ManifestFindEntryByPath("shortcuts.keyboard." . Slot)
			continue
		Rows.Push({ Section: ConfigKey.SHORTCUTS_KEYBOARD, Key: Slot, Delete: true })
	}
	for Row in KeyCombinationScopeRows()
		Rows.Push(Row)
	return Rows
}


; Generic data-file gateway paths do not claim configuration journal authority.
; The selected configuration path has no permissive unconstructed-state fallback.
_ConfigSchemaEntrySelected(Path) {
	global ConfigurationFile
	return IsSet(ConfigurationFile) && ConfigurationFile != ""
		&& _ConfigWriteLeaseKey(Path) == _ConfigWriteLeaseKey(ConfigurationFile)
}

_ConfigSchemaEntryAdmitted(Path) {
	PerfCount("config_io.schema_entry_admitted")
	return !_ConfigSchemaEntrySelected(Path) || ConfigSchemaCanPrepareWrite(Path)
}


; This query exposes only a Boolean. Durable-withdrawal rows stay private and
; cannot be cleared by replacing a public cache/result/phase. A genuine fresh
; driver process reconciles the persisted source during its ordinary boot. A
; same-process mandatory request can settle only through the genuine default
; full-save collector and strict native source-preserving acknowledgement.
_ConfigPublicationHasRecoveryDebt(Path) {
	return _ConfigCommitOwned(0, Path, 0, "", 0, 0, 0, 0, 0, false,
		0, 0, 0, false, 0, "query_debt")
}

/** Settles only an actual source-preserving default full-save obligation. */
_ConfigPublicationReconcileFullSave(Path, OwnerToken) {
	return _ConfigCommitOwned(OwnerToken, Path, 0, "", 0, 0, 0, 0, 0, false,
		0, 0, 0, false, 0, "reconcile_full_save")
}

/** Retains only genuine unresolved mandatory intent with private durable debt. */
_ConfigFullSavePublicationDebtNeedsRetention() {
	State := _ConfigFullSaveCoordinator()
	ActualMandatoryDebt := _ConfigFullSaveRequest(true, , 0)
	if !_ConfigFullSaveCoordinatorDataAdmitted(State)
		return ActualMandatoryDebt
	if ActualMandatoryDebt
		return true
	PreviousCritical := Critical("On")
	try {
		return State.terminal_required_generation > State.settled_generation
			&& State.requested_generation > State.settled_generation
			&& State.bound_path != "" && _ConfigSchemaEntrySelected(State.bound_path)
			&& _ConfigPublicationHasRecoveryDebt(State.bound_path)
	} finally Critical(PreviousCritical)
}
