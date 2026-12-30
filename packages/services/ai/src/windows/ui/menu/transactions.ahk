; ai/ui/menu/transactions.ahk

; ==============================================================================
; MODULE: LLM Menu Configuration Transactions
; DESCRIPTION:
; Serializes every user-visible LLM menu mutation behind the process-wide
; terminal configuration barrier. A click mutates a detached deep clone, writes
; the complete candidate through the retained config owner, and only then swaps
; live Features and tray state in one short Critical section.
;
; FEATURES & RATIONALE:
; 1. Global admission prevents sibling config writers and lifecycle transitions
;    from interleaving with a menu action, even when they own another path.
; 2. Deep candidates keep nested profile arrays and override Maps unchanged when
;    a writer refuses the transaction.
; 3. Strict status checks reject false, string and malformed adapter results.
; 4. Inherited Critical is disabled across settlement, I/O and live callbacks.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk





; =========================================
; =========================================
; ======= 1/ Detached State Helpers =======
; =========================================
; =========================================

; Clones the complete mutable LLM state graph. Map.Clone() is shallow and would
; leave user_profiles/api_entries arrays shared with the live state, so a failed
; candidate edit could still leak through an aliased child.
LLM_Menu_DeepClone(Value) {
	if Value is Map {
		Copy := Map()
		for Key, Child in Value
			Copy[Key] := LLM_Menu_DeepClone(Child)
		return Copy
	}
	if Value is Array {
		Copy := []
		for Child in Value
			Copy.Push(LLM_Menu_DeepClone(Child))
		return Copy
	}
	return Value
}

/**
 * Converts the current tray state into a Map suitable for LLM_Engine_Init().
 * Kept in this definitions-only transaction module so the complete projection
 * can be exercised without registering actions.ahk's rescue hotkey.
 * @returns {Map} Options map.
 */
LLM_Menu_BuildOpts() {
	global _LLM_Menu
	return Map(
		"model",                   _LLM_Menu["model"],
		"profile_id",              _LLM_Menu["profile_id"],
		ConfigLeaf.USER_PROFILES,           _LLM_Menu[ConfigLeaf.USER_PROFILES],
		"n_predictions",           _LLM_Menu["n_predictions"],
		ConfigLeaf.MIN_WORDS,               _LLM_Menu[ConfigLeaf.MIN_WORDS],
		ConfigLeaf.MAX_WORDS,               _LLM_Menu[ConfigLeaf.MAX_WORDS],
		"language",                I18nGetLocale(),
		ConfigLeaf.DEBOUNCE_MS,             _LLM_Menu[ConfigLeaf.DEBOUNCE_MS],
		ConfigLeaf.MIN_REQUEST_INTERVAL_MS, _LLM_Menu[ConfigLeaf.MIN_REQUEST_INTERVAL_MS],
		"ctx_chars",               _LLM_Menu["ctx_chars"],
		"temperature",             _LLM_Menu["temperature"],
		ConfigLeaf.INSTANT_ON_WORD_END,     _LLM_Menu[ConfigLeaf.INSTANT_ON_WORD_END],
		ConfigLeaf.AFTER_HOTSTRING,         _LLM_Menu[ConfigLeaf.AFTER_HOTSTRING],
		ConfigLeaf.WHILE_HOTSTRING_TOOLTIP, LLM_Menu_WhileHotstringTooltip(),
		ConfigLeaf.RESET_ON_NAV,           _LLM_Menu[ConfigLeaf.RESET_ON_NAV],
		"disable_url_bars",        _LLM_Menu["disable_url_bars"],
		"disable_password_fields", _LLM_Menu["disable_password_fields"],
		ConfigLeaf.DISABLED_APPS,           _LLM_Menu[ConfigLeaf.DISABLED_APPS],
		ConfigLeaf.SHOW_INFO_BAR,           _LLM_Menu[ConfigLeaf.SHOW_INFO_BAR],
		"streaming",               _LLM_Menu["streaming"],
		"show_all_at_once",        _LLM_Menu["show_all_at_once"],
		ConfigLeaf.PRED_INDENT,             _LLM_Menu[ConfigLeaf.PRED_INDENT],
		ConfigLeaf.AUTO_RAISE_TEMP,         _LLM_Menu[ConfigLeaf.AUTO_RAISE_TEMP],
		ConfigLeaf.NAV_MODIFIERS,           _LLM_Menu[ConfigLeaf.NAV_MODIFIERS],
		ConfigLeaf.VAL_MODIFIERS,           _LLM_Menu[ConfigLeaf.VAL_MODIFIERS],
		"backend",                 _LLM_Menu["backend"],
		"ollama_port",             _LLM_Menu["ollama_port"],
		"api_entries",             _LLM_Menu["api_entries"],
		"api_entry_id",            _LLM_Menu["api_entry_id"],
		ConfigLeaf.INLINE_AUTOTYPE,         _LLM_Menu[ConfigLeaf.INLINE_AUTOTYPE],
		ConfigLeaf.APP_PROFILE_OVERRIDES,   _LLM_Menu[ConfigLeaf.APP_PROFILE_OVERRIDES]
	)
}

/**
 * Reads what an automatic prediction does while a hotstring tooltip shows: the
 * menu's value once the user's settings are restored, the manifest default
 * before (the option is not part of the tray's placeholder state).
 * @returns {String} One of the manifest's enum values ("wait" or "both").
 */
LLM_Menu_WhileHotstringTooltip() {
	global _LLM_Menu
	if IsSet(_LLM_Menu) && (_LLM_Menu is Map) && _LLM_Menu.Has(ConfigLeaf.WHILE_HOTSTRING_TOOLTIP)
		return _LLM_Menu[ConfigLeaf.WHILE_HOTSTRING_TOOLTIP]
	return ManifestDefaultFor(ConfigKey.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP)
}

; Candidate mutation of the hotstring tooltip choice: the key may be absent
; from a state that still carries the manifest default.
_LLM_Menu_SetCandidateWhileHotstringTooltip(Value, Candidate) {
	if !(Candidate is Map)
		return false
	Candidate[ConfigLeaf.WHILE_HOTSTRING_TOOLTIP] := Value
	return true
}

_LLM_Menu_SetCandidateValue(Candidate, Key, Value) {
	if !(Candidate is Map) || !(Key is String) || !Candidate.Has(Key)
		return false
	Candidate[Key] := Value
	return true
}

_LLM_Menu_ToggleCandidateBool(Candidate, Key) {
	if !(Candidate is Map) || !(Key is String) || !Candidate.Has(Key)
		return false
	Candidate[Key] := !Candidate[Key]
	return true
}

_LLM_Menu_ApplyAppPickerSelection(Candidate, Selected, Receipt) {
	if !(Candidate is Map) || !(Selected is Array)
			|| !Candidate.Has(ConfigLeaf.DISABLED_APPS)
		return false
	if !AppPicker_ClaimReceipt(Receipt, Candidate[ConfigLeaf.DISABLED_APPS])
		return false
	Candidate[ConfigLeaf.DISABLED_APPS] := LLM_Menu_DeepClone(Selected)
	return true
}

_LLM_Menu_PublishCandidate(CandidateFeatures, CandidateMenu) {
	global Features, _LLM_Menu, _LLM_Menu_ApiPrivateAuthorityGeneration
	if !(CandidateFeatures is Map) || !(CandidateMenu is Map)
		return false
	DisabledAppsChanged := _LLM_Menu.Has(ConfigLeaf.DISABLED_APPS)
		&& CandidateMenu.Has(ConfigLeaf.DISABLED_APPS)
		&& !AppPicker_SelectionsEqual(_LLM_Menu[ConfigLeaf.DISABLED_APPS],
			CandidateMenu[ConfigLeaf.DISABLED_APPS])
	PreviousCritical := Critical("On")
	try {
		Features := CandidateFeatures
		_LLM_Menu := CandidateMenu
		_LLM_Menu_ApiPrivateAuthorityGeneration += 1
		if DisabledAppsChanged
			AppPicker_AdvanceOwner("llm:disabled_apps")
	} finally Critical(PreviousCritical)
	; The AI switch or the agent mode may have changed: the next start's graph
	; follows. The selection owner is absent from an isolated menu fixture.
	if IsSet(AiOffVariant_ScheduleRefresh)
		AiOffVariant_ScheduleRefresh()
	return true
}





; =============================================
; =============================================
; ======= 2/ Single-Target Menu Commits =======
; =============================================
; =============================================

/**
 * Applies a durable manual profile choice without a temporary prompt override.
 * @returns {Boolean} True after the existing runtime application commits.
 */
_LLM_Menu_ApplyManualProfileCommitted(*) {
	LLM_Engine_LiveStop("the active profile was selected")
	if LLM_Engine_LiveIsActive()
		return false
	return _LLM_Menu_ApplyStandardCommitted()
}

; Applies the ordinary post-commit tail shared by scalar LLM settings.
_LLM_Menu_ApplyStandardCommitted(*) {
	LLM_Engine_Init(LLM_Menu_BuildOpts())
	LLM_Menu_RequestBuild("standard_committed")
	return true
}

; Runs one detached config.toml transaction. Optional callables are narrow test
; seams; production uses the terminal bundle, pending-generation settlement,
; full collector and strict TOML writer.
LLM_Menu_CommitMutation(Context, MutateFn, ApplyFn := 0, WriterFn := 0,
		NotifyFn := 0, AcquireFn := 0, SettleFn := 0, CollectFn := 0,
		PrepareFn := 0, PublishFn := 0, DurableOutcome := 0) {
	PreviousCritical := Critical("Off")
	MutationStarted := _LLM_Menu_ObservationBegin("mutation-return")
	MutationResult := "not-confirmed"
	try {
		MutationResult := _LLM_Menu_CommitMutationNonCritical(Context, MutateFn, ApplyFn,
			WriterFn, NotifyFn, AcquireFn, SettleFn, CollectFn, PrepareFn,
			PublishFn, DurableOutcome)
		return MutationResult
	} finally {
		try _LLM_Menu_ObservationEnd("mutation-return", MutationStarted, MutationResult)
		finally Critical(PreviousCritical)
	}
}

_LLM_Menu_CommitMutationNonCritical(Context, MutateFn, ApplyFn, WriterFn,
		NotifyFn, AcquireFn, SettleFn, CollectFn, PrepareFn, PublishFn, DurableOutcome) {
	global ConfigurationFile, Features, _LLM_Menu
	AdmissionStarted := _LLM_Menu_ObservationBegin("schema-admission")
	Admitted := ConfigFullStateCanPersist()
	_LLM_Menu_ObservationEnd("schema-admission", AdmissionStarted, Admitted)
	if !Admitted
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"the boot configuration was not completely loaded")
	if !(Context is String) || Context == "" || !HasMethod(MutateFn, "Call")
		return ConfigReportPersistenceFailure("the LLM menu mutation", NotifyFn,
			"the candidate mutation contract is invalid")
	if HasMethod(PrepareFn, "Call") != HasMethod(PublishFn, "Call")
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"candidate preparation requires a matching publication owner")
	if !IsSet(ConfigurationFile) || !(ConfigurationFile is String)
			|| ConfigurationFile == "" || !IsSet(Features) || !(Features is Map)
			|| !IsSet(_LLM_Menu) || !(_LLM_Menu is Map) {
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"the live LLM configuration state is not initialized")
	}
	BundleStarted := _LLM_Menu_ObservationBegin("bundle-admission")
	try Bundle := HasMethod(AcquireFn, "Call")
		? AcquireFn.Call([ConfigurationFile])
		: ConfigWriteAcquireLifecycleBundle([ConfigurationFile])
	catch as Err {
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"terminal configuration admission raised: " . Err.Message)
	}
	_LLM_Menu_ObservationEnd("bundle-admission", BundleStarted, Bundle is Object)
	if !(Bundle is Object) {
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"another configuration transaction owns the global barrier")
	}
	PreparedOwner := 0
	PreparedProfileOwner := 0
	ProfileOwnerCommitted := false
	try {
		SettleStarted := _LLM_Menu_ObservationBegin("pending-settlement")
		try Settled := HasMethod(SettleFn, "Call")
			? SettleFn.Call(Bundle) : _ConfigFullSaveSettleTerminal(Bundle)
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"pending full-save settlement raised: " . Err.Message)
		}
		_LLM_Menu_ObservationEnd("pending-settlement", SettleStarted, Settled)
		if !((Settled is Integer) && Settled == 1) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"an older accepted full save could not be made durable")
		}

		CloneStarted := _LLM_Menu_ObservationBegin("candidate-clone")
		CandidateFeatures := LLM_Menu_DeepClone(Features)
		CandidateMenu := LLM_Menu_DeepClone(_LLM_Menu)
		_LLM_Menu_ObservationEnd("candidate-clone", CloneStarted, true)
		try Mutated := MutateFn.Call(CandidateMenu)
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate construction raised: " . Err.Message)
		}
		if !((Mutated is Integer) && Mutated == 1) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate construction was refused")
		}
		if !_LLM_Menu_SyncToFeatures(CandidateFeatures, CandidateMenu) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the detached LLM state could not be reconciled into Features")
		}
		try PreparedProfileOwner :=
			_LLM_Menu_PrepareProfileOwnerCandidate(CandidateMenu)
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"profile hotkey owner preparation raised: " . Err.Message)
		}
		if !(PreparedProfileOwner is Map) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"profile hotkey owner preparation was refused")
		}
		CollectStarted := _LLM_Menu_ObservationBegin("candidate-collector")
		try Updates := HasMethod(CollectFn, "Call")
			? CollectFn.Call(CandidateFeatures, CandidateMenu)
			: _ConfigCollectFullSaveUpdates(CandidateFeatures, CandidateMenu)
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate serialization raised: " . Err.Message)
		}
		_LLM_Menu_ObservationEnd("candidate-collector", CollectStarted, Updates is Array)
		if !(Updates is Array) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate serialization returned no update batch")
		}
		if HasMethod(PrepareFn, "Call") {
			; A false result is an ordinary native refusal. An exception means the
			; preparation owner could not restore a process-wide invariant (for
			; example the current HotIf criterion), so it must escape fail-fast.
			; The surrounding finally still releases terminal admission.
			PreparedOwner := PrepareFn.Call(CandidateMenu)
			if !(PreparedOwner is Object) {
				return ConfigReportPersistenceFailure(Context, NotifyFn,
					"candidate preparation was refused")
			}
		}
		OwnerToken := _ConfigWriteLeaseSelectOwner(Bundle, ConfigurationFile)
		if !(OwnerToken is Object) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the terminal bundle does not own config.toml")
		}
		DurableStarted := _LLM_Menu_ObservationBegin("durable-writer")
		if !ConfigCommitBorrowedUpdates(OwnerToken, ConfigurationFile, Updates,
				Context, WriterFn, NotifyFn, DurableOutcome) {
			_LLM_Menu_ObservationEnd("durable-writer", DurableStarted, false)
			return false
		}
		_LLM_Menu_ObservationEnd("durable-writer", DurableStarted, true)
		PublishStarted := _LLM_Menu_ObservationBegin("live-publication")
		try {
			PreviousCritical := Critical("On")
			try {
				if !_LLM_Menu_CommitProfileOwnerCandidate(
						PreparedProfileOwner)
					return ConfigReportPersistenceFailure(Context, NotifyFn,
						"config.toml is durable but the profile hotkey owner commit was refused",
						false)
				ProfileOwnerCommitted := true
				Published := HasMethod(PublishFn, "Call")
					? PublishFn.Call(CandidateFeatures, CandidateMenu, PreparedOwner)
					: _LLM_Menu_PublishCandidate(CandidateFeatures, CandidateMenu)
			} finally Critical(PreviousCritical)
		}
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"config.toml is durable but live publication raised: "
				. Err.Message, false)
		}
		_LLM_Menu_ObservationEnd("live-publication", PublishStarted, Published)
		if !((Published is Integer) && Published == 1) {
			if PreparedProfileOwner.Get("changed", false)
				_LLM_NavEventOwnerQuarantine(
					"Durable profile state could not be published after its native owner commit")
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"config.toml is durable but live publication was refused", false)
		}
		if HasMethod(ApplyFn, "Call") {
			ApplyStarted := _LLM_Menu_ObservationBegin("live-application")
			try Applied := ApplyFn.Call(CandidateMenu)
			catch as Err {
				return ConfigReportPersistenceFailure(Context, NotifyFn,
					"config.toml is durable but live application raised: "
					. Err.Message, false)
			}
			_LLM_Menu_ObservationEnd("live-application", ApplyStarted, Applied)
			if !((Applied is Integer) && Applied == 1) {
				return ConfigReportPersistenceFailure(Context, NotifyFn,
					"config.toml is durable but live application was refused", false)
			}
		}
		if DurableOutcome is Map
			DurableOutcome["applied"] := true
		return true
	} finally {
		if PreparedProfileOwner is Map && !ProfileOwnerCommitted
			_LLM_Menu_AbortProfileOwnerCandidate(PreparedProfileOwner)
		_ConfigWriteTerminalRelease(Bundle)
	}
}





; ===========================================
; ===========================================
; ======= 3/ API Multi-Target Commits =======
; ===========================================
; ===========================================

; Reports a typed transition failure through both the developer log and the
; ordinary user-visible persistence backstop. Result details are diagnostic;
; only ConfigTransitionResultIs authorizes a state transition.
_LLM_Menu_ReportApiTransitionFailure(Context, Result, NotifyFn := 0,
		StateUnchanged := true) {
	ConfigTransitionLogFailure("LLM.ApiEntries", Result)
	Detail := (Result is Map) && Result.Has("kind")
		&& (Result["kind"] is String)
		? "the API-entry transition ended as '" . Result["kind"] . "'"
		: "the API-entry transition returned a malformed result"
	return ConfigReportPersistenceFailure(Context, NotifyFn, Detail,
		StateUnchanged)
}

; Commits config.toml and api_entries.json as one crash-recoverable authority
; change. The candidate is cloned only after global admission and stale-WAL
; recovery; neither global becomes observable until both new images are durable
; and the committed-new journal has been verified and removed.
LLM_Menu_CommitApiEntriesMutation(Context, MutateFn, ApplyFn := 0,
		Port := 0, NotifyFn := 0, AcquireFn := 0, SettleFn := 0,
		CollectFn := 0, BuildConfigFn := 0, SerializeFn := 0,
		PauseFn := 0, SourceReceipt := 0, SourceOwner := 0, AdmissionFn := 0) {
	PreviousCritical := Critical("Off")
	try return _LLM_Menu_CommitApiEntriesMutationNonCritical(Context,
		MutateFn, ApplyFn, Port, NotifyFn, AcquireFn, SettleFn, CollectFn,
		BuildConfigFn, SerializeFn, PauseFn, SourceReceipt, SourceOwner, AdmissionFn)
	finally Critical(PreviousCritical)
}

_LLM_Menu_CommitApiEntriesMutationNonCritical(Context, MutateFn, ApplyFn,
		Port, NotifyFn, AcquireFn, SettleFn, CollectFn, BuildConfigFn,
		SerializeFn, PauseFn, SourceReceipt, SourceOwner, AdmissionFn) {
	global _PathsFile, ConfigurationFile, Features, _LLM_Menu
	if !ConfigFullStateCanPersist()
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"the boot configuration was not completely loaded")
	if !(Context is String) || Context == "" || !HasMethod(MutateFn, "Call")
		return ConfigReportPersistenceFailure("the LLM API-entry mutation",
			NotifyFn, "the candidate mutation contract is invalid")
	RetainedSource := !((SourceReceipt is Integer) && SourceReceipt == 0)
	if RetainedSource {
		if !(SourceOwner is LLM_Menu_ApiPrivateSourceOwner) || !HasMethod(AdmissionFn, "Call")
				|| !_LLM_Menu_ApiRetainedSourceAdmitted(SourceReceipt, SourceOwner, AdmissionFn)
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the originating private API source or model view is no longer current")
	} else if !((SourceOwner is Integer) && SourceOwner == 0)
			|| !((AdmissionFn is Integer) && AdmissionFn == 0)
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"private API source admission requires its exact originating receipt")
	if !IsSet(_PathsFile) || !(_PathsFile is String) || _PathsFile == ""
			|| !IsSet(ConfigurationFile) || !(ConfigurationFile is String)
			|| ConfigurationFile == "" || !IsSet(Features) || !(Features is Map)
			|| !IsSet(_LLM_Menu) || !(_LLM_Menu is Map) {
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"the live LLM configuration state is not initialized")
	}
	ApiPath := _LLM_Menu_ApiEntriesPath()
	if !(ApiPath is String) || ApiPath == "" {
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"api_entries.json has no resolved path")
	}
	try ResolvedPort := _ConfigTransitionRuntimePort(Port)
	catch as Err {
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"the transition filesystem port raised: " . _LLM_Menu_ApiTransactionError(Err, RetainedSource))
	}
	try AcquireResult := ConfigTransitionAcquireLifecycleBundle(_PathsFile,
		[ConfigurationFile, ApiPath], ResolvedPort, AcquireFn, SettleFn)
	catch as Err {
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"terminal transition admission raised: " . _LLM_Menu_ApiTransactionError(Err, RetainedSource))
	}
	if !ConfigTransitionResultIs(AcquireResult, "bundle_acquired")
		return _LLM_Menu_ReportApiTransitionFailure(Context, AcquireResult,
			NotifyFn)
	Bundle := AcquireResult["bundle"]
	ReleaseBundle := true
	try {
		if RetainedSource {
			if !SourceOwner.BindBundle(SourceReceipt, Bundle)
					|| !_LLM_Menu_ApiRetainedSourceAdmitted(SourceReceipt, SourceOwner, AdmissionFn)
				return ConfigReportPersistenceFailure(Context, NotifyFn,
					"the originating private source changed during terminal admission")
		}
		CandidateFeatures := LLM_Menu_DeepClone(Features)
		CandidateMenu := LLM_Menu_DeepClone(_LLM_Menu)
		try Mutated := MutateFn.Call(CandidateMenu)
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate construction raised: " . _LLM_Menu_ApiTransactionError(Err, RetainedSource))
		}
		if !((Mutated is Integer) && Mutated == 1) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate construction was refused")
		}
		if RetainedSource && !_LLM_Menu_ApiRetainedSourceAdmitted(SourceReceipt, SourceOwner, AdmissionFn)
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the originating private source changed during candidate construction")
		if !_LLM_Menu_SyncToFeatures(CandidateFeatures, CandidateMenu) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the detached LLM state could not be reconciled into Features")
		}
		try Updates := HasMethod(CollectFn, "Call")
			? CollectFn.Call(CandidateFeatures, CandidateMenu)
			: _ConfigCollectFullSaveUpdates(CandidateFeatures, CandidateMenu)
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate serialization raised: " . _LLM_Menu_ApiTransactionError(Err, RetainedSource))
		}
		if !(Updates is Array) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"candidate serialization returned no update batch")
		}
		if RetainedSource && !_LLM_Menu_ApiRetainedSourceAdmitted(SourceReceipt, SourceOwner, AdmissionFn)
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the originating private source changed during configuration collection")

		try {
			Updates := _ConfigPrepareTypedUpdates(Updates)
			ConfigBuild := HasMethod(BuildConfigFn, "Call")
				? BuildConfigFn.Call(ConfigurationFile, Updates)
				: TOML_BuildConfigUpdatedContent(ConfigurationFile, Updates)
		} catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"config.toml rendering raised: " . _LLM_Menu_ApiTransactionError(Err, RetainedSource))
		}
		if !(ConfigBuild is Map) || !ConfigBuild.Has("status")
				|| !ConfigBuild.Has("kind") || !ConfigBuild.Has("content")
				|| !ConfigBuild.Has("source_present")
				|| !ConfigBuild.Has("source_content")
				|| !(ConfigBuild["status"] is String)
				|| ConfigBuild["status"] != "ok"
				|| !(ConfigBuild["kind"] is String)
				|| ConfigBuild["kind"] != "rendered"
				|| !(ConfigBuild["content"] is String) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"config.toml could not be rendered from its exact old image")
		}
		if RetainedSource && !_LLM_Menu_ApiRetainedSourceAdmitted(SourceReceipt, SourceOwner, AdmissionFn)
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the originating private source changed during configuration rendering")
		try ApiContent := HasMethod(SerializeFn, "Call")
			? SerializeFn.Call(CandidateMenu)
			: _LLM_Menu_SerializeApiEntries(CandidateMenu)
		catch as Err {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"api_entries.json serialization raised: " . _LLM_Menu_ApiTransactionError(Err, RetainedSource))
		}
		if !(ApiContent is String) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"api_entries.json serialization was refused")
		}
		if RetainedSource && !_LLM_Menu_ApiRetainedSourceAdmitted(SourceReceipt, SourceOwner, AdmissionFn)
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the originating private source changed during API serialization")

		ConfigExpected := ConfigTransitionExpectedOld(
			ConfigBuild["source_present"], ConfigBuild["source_content"],
			ResolvedPort)
		ApiSnapshotResult := _ConfigTransitionReadSnapshot(ResolvedPort, ApiPath)
		if !(ConfigExpected is Map)
				|| !(ApiSnapshotResult is Map)
				|| !ApiSnapshotResult.Has("status")
				|| !(ApiSnapshotResult["status"] is String)
				|| ApiSnapshotResult["status"] != "ok"
				|| !ApiSnapshotResult.Has("snapshot")
				|| !(ApiSnapshotResult["snapshot"] is Map) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the exact pre-transition file images could not be verified")
		}
		ApiSnapshot := ApiSnapshotResult["snapshot"]
		if ApiSnapshot["present"] && !_LLM_Menu_ApiSourceOwned(ApiSnapshot["content"]) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"the API-entry source contains unsupported records; its exact bytes were retained")
		}
		ApiExpected := Map("present", ApiSnapshot["present"],
			"hash", ApiSnapshot["hash"])
		if RetainedSource {
			OriginalExpected := SourceOwner.Expected(SourceReceipt)
			if !(OriginalExpected is Map)
					|| !_ConfigTransitionSnapshotMatches(ConfigExpected,
						OriginalExpected["config"]["present"], OriginalExpected["config"]["hash"])
					|| !_ConfigTransitionSnapshotMatches(ApiExpected,
						OriginalExpected["api"]["present"], OriginalExpected["api"]["hash"])
					|| !_LLM_Menu_ApiRetainedSourceAdmitted(SourceReceipt, SourceOwner, AdmissionFn)
				return ConfigReportPersistenceFailure(Context, NotifyFn,
					"the final private file images differ from the retained source")
			ConfigExpected := OriginalExpected["config"]
			ApiExpected := OriginalExpected["api"]
		}
		TargetSpecs := [
			ConfigTransitionPresentTarget(ConfigurationFile,
				ConfigBuild["content"], ConfigExpected),
			ConfigTransitionPresentTarget(ApiPath, ApiContent, ApiExpected)
		]
		CommitResult := ConfigTransitionCommitOwned(_PathsFile, TargetSpecs,
			Bundle, ResolvedPort, PauseFn)
		if !ConfigTransitionResultIs(CommitResult, "committed_new") {
			if CommitResult.Has("barrier_retained")
					&& (CommitResult["barrier_retained"] is Integer)
					&& CommitResult["barrier_retained"] == 1
				ReleaseBundle := false
			return _LLM_Menu_ReportApiTransitionFailure(Context, CommitResult,
				NotifyFn)
		}
		if RetainedSource
			return _LLM_Menu_FinishRetainedApiCandidate(Context, CandidateFeatures,
				CandidateMenu, ConfigBuild["content"], ApiContent, SourceReceipt,
				SourceOwner, AdmissionFn, ApplyFn, Bundle, ResolvedPort,
				NotifyFn, &ReleaseBundle)

		; This action keeps running, unlike a paths change followed by Reload.
		; Resolve committed-new now so no discoverable WAL or artifact survives
		; after global admission reopens.
		CleanupResult := ConfigTransitionRecoverOwned(_PathsFile, Bundle,
			ResolvedPort)
		if !ConfigTransitionResultIs(CleanupResult, "recovered_new") {
			ReleaseBundle := false
			ConfigTransitionRetainBarrier(Bundle)
			; committed_new already proves both targets durable. Publish the same
			; candidate so RAM never advertises the rolled-back old authority while
			; the retained barrier forces lifecycle recovery of the WAL.
			Published := _LLM_Menu_PublishApiEntriesCandidate(CandidateFeatures,
				CandidateMenu)
			if Published && HasMethod(ApplyFn, "Call")
				try ApplyFn.Call(CandidateMenu)
			return _LLM_Menu_ReportApiTransitionFailure(Context, CleanupResult,
				NotifyFn, false)
		}
		if !_LLM_Menu_PublishApiEntriesCandidate(CandidateFeatures, CandidateMenu) {
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"both files are durable but live publication was refused", false)
		}
		if HasMethod(ApplyFn, "Call") {
			try Applied := ApplyFn.Call(CandidateMenu)
			catch as Err {
				return ConfigReportPersistenceFailure(Context, NotifyFn,
					"both files are durable but live application raised: "
					. _LLM_Menu_ApiTransactionError(Err, RetainedSource), false)
			}
			if !((Applied is Integer) && Applied == 1) {
				return ConfigReportPersistenceFailure(Context, NotifyFn,
					"both files are durable but live application was refused", false)
			}
		}
		return true
	} finally {
		if RetainedSource
			SourceOwner.UnbindBundle(Bundle)
		if ReleaseBundle
			_ConfigWriteTerminalRelease(Bundle)
	}
}

; The admission callback may cross native boundaries. Bracket it with the
; privately owned receipt so source and model/view provenance both survive.
_LLM_Menu_ApiRetainedSourceAdmitted(Receipt, Owner, AdmissionFn) {
	if !(Owner is LLM_Menu_ApiPrivateSourceOwner) || !HasMethod(AdmissionFn, "Call")
			|| !Owner.Current(Receipt)
		return false
	try Admitted := AdmissionFn.Call()
	catch {
		try LoggerWarn("LLM", "Retained private API admission was refused.")
		return false
	}
	return (Admitted is Integer) && Admitted == 1 && Owner.Current(Receipt)
}

; Private decoder/native error messages can include source bytes or credentials.
_LLM_Menu_ApiTransactionError(Err, RetainedSource) {
	return RetainedSource ? "the retained private operation raised" : Err.Message
}

; Keep the original WAL until the distinct final view/source claim publishes
; RAM. A refused claim can still conditionally restore both exact old images.
_LLM_Menu_FinishRetainedApiCandidate(Context, CandidateFeatures, CandidateMenu,
		ConfigContent, ApiContent, SourceReceipt, SourceOwner, AdmissionFn,
		ApplyFn, Bundle, Port, NotifyFn, &ReleaseBundle) {
	global _PathsFile
	try {
		Capability := SourceOwner.CaptureCandidate(SourceReceipt, Bundle, ConfigContent, ApiContent)
		Admitted := (Capability is LLM_Menu_ApiPrivateCandidateReceipt)
			&& SourceOwner.CandidateAdmitted(Capability, AdmissionFn)
	} catch {
		Admitted := false
		try LoggerWarn("LLM", "Private API durable candidate admission was refused.")
	}
	if !Admitted
		return _LLM_Menu_RefuseRetainedApiCandidate(Context, Bundle, Port, NotifyFn, &ReleaseBundle, SourceReceipt, SourceOwner)
	try Published := _LLM_Menu_PublishApiEntriesCandidate(CandidateFeatures, CandidateMenu,
		(FeatureState, MenuState) => SourceOwner.PublishCandidate(FeatureState,
			MenuState, Capability, AdmissionFn))
	catch {
		try LoggerWarn("LLM", "Private API candidate publication was refused.")
		Published := false
	}
	if !((Published is Integer) && Published == 1)
		return _LLM_Menu_RefuseRetainedApiCandidate(Context, Bundle, Port, NotifyFn, &ReleaseBundle, SourceReceipt, SourceOwner)
	if HasMethod(ApplyFn, "Call") {
		try Applied := ApplyFn.Call(CandidateMenu)
		catch {
			Applied := false
			try LoggerWarn("LLM", "Private API candidate application was refused.")
		}
		if !((Applied is Integer) && Applied == 1) {
			ReleaseBundle := false
			ConfigTransitionRetainBarrier(Bundle)
			return ConfigReportPersistenceFailure(Context, NotifyFn,
				"both files are durable but native application was refused", false)
		}
	}
	try CleanupResult := ConfigTransitionRecoverOwned(_PathsFile, Bundle, Port)
	catch {
		CleanupResult := Map("status", "fatal", "kind", "private_cleanup_refused")
		try LoggerWarn("LLM", "Private API candidate cleanup was refused.")
	}
	if !ConfigTransitionResultIs(CleanupResult, "recovered_new") {
		ReleaseBundle := false
		ConfigTransitionRetainBarrier(Bundle)
		return _LLM_Menu_ReportApiTransitionFailure(Context, CleanupResult, NotifyFn, false)
	}
	return true
}

; Conditional native recovery retains unknown foreign bytes and its exact
; barrier. A durable-new refusal never becomes synthetic saved success.
_LLM_Menu_RefuseRetainedApiCandidate(Context, Bundle, Port, NotifyFn, &ReleaseBundle, SourceReceipt, SourceOwner) {
	global _PathsFile
	try RolledBack := ConfigTransitionRollbackOwned(_PathsFile, Bundle, Port)
	catch {
		RolledBack := Map("status", "fatal", "kind", "private_rollback_refused")
		try LoggerWarn("LLM", "Private API candidate rollback was refused.")
	}
	if ConfigTransitionResultIs(RolledBack, "recovered_old")
			|| (ConfigTransitionResultIs(RolledBack, "absent") && SourceOwner.Current(SourceReceipt))
		return ConfigReportPersistenceFailure(Context, NotifyFn,
			"the final private source or model view was refused; both original images were restored")
	ReleaseBundle := false
	ConfigTransitionRetainBarrier(Bundle)
	return _LLM_Menu_ReportApiTransitionFailure(Context, RolledBack, NotifyFn, false)
}





/** Records a closed stage through the normal buffered INFO path, without forced disk I/O. */
_LLM_Menu_ObservationBegin(Stage) {
	Started := A_TickCount
	try LoggerInfo("LLMObservation." Stage ".enter", "LLM stage entered.")
	return Started
}

/** Completes the observation, not an authorization or a durable-success claim. */
_LLM_Menu_ObservationEnd(Stage, Started, Result) {
	Status := ((Result is Integer) && (Result == 1 || Result == 0))
		? (Result == 1 ? "confirmed" : "refused")
		: ((Result is String) && Result == "reentrant-refusal" ? "reentrant-refusal" : "not-confirmed")
	try LoggerInfo("LLMObservation." Stage ".returned", "LLM stage returned (status={1}, elapsed_ms={2}).",
		Status, TickElapsed(Started))
}
