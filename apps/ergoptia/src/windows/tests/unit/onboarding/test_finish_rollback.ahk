; tests/unit/onboarding/test_finish_rollback.ahk

; ==============================================================================
; MODULE: Onboarding Rollback And Finish Tests
; DESCRIPTION:
; A refused reload restores the files and paths a commit published, keeps a
; foreign edit, and the Finish bridge accepts or refuses the page's payload
; without writing when it refuses.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Rollback =======
; ===========================
; ===========================

; Commits a real transition of config.toml and paths.toml and returns its bundle,
; as a launched reload holds it.
_OBR_Committed(World, Next) {
	Acquired := ConfigTransitionAcquireLifecycleBundle(World.paths, [World.path, World.paths])
	AssertTrue(ConfigTransitionResultIs(Acquired, 'bundle_acquired'))
	Bundle := Acquired['bundle']
	Specs := [ConfigTransitionPresentTarget(World.path, Next, ConfigTransitionExpectedOld(1, World.source)),
		ConfigTransitionPresentTarget(World.paths, 'ConfigDirPath = "C:/new/"`n')]
	Committed := ConfigTransitionCommitOwned(World.paths, Specs, Bundle)
	AssertTrue(ConfigTransitionResultIs(Committed, 'committed_new'))
	return Bundle
}

_OBR_Restores(World) {
	global _ConfigDir, ConfigurationFile
	Bundle := _OBR_Committed(World, _CMJFixtureCurrentSource('[script]`nlocale = "fr"`n'))
	try {
		_ConfigDir := 'C:\new\', ConfigurationFile := 'C:\new\config.toml'
		Retained := _Onboarding_RollbackRefusedReload(World.folder . '\', World.path, Bundle)
		AssertEqual(0, Retained, 'a clean rollback lets the caller release the bundle')
		AssertEqual(World.source, FSReadUtf8Exact(World.path))
		AssertFalse(FileExist(World.paths), 'the locator the commit created is removed again')
		AssertEqual(World.folder . '\', _ConfigDir)
		AssertEqual(World.path, ConfigurationFile)
		AssertEqual(0, World.dialogs.Length)
	} finally _ConfigWriteTerminalRelease(Bundle)
}
Test('onboarding rollback: a refused reload restores files and paths silently', _OBF_WithWorld.Bind(_OBR_Restores))

_OBR_Blocked(World) {
	global _ConfigDir, ConfigurationFile, _ConfigTransitionRetainedBarrier
	Prior := IsSet(_ConfigTransitionRetainedBarrier) ? _ConfigTransitionRetainedBarrier : 0
	Bundle := _OBR_Committed(World, _CMJFixtureCurrentSource('[script]`nlocale = "fr"`n'))
	Foreign := _CMJFixtureCurrentSource('[script]`nlocale = "de"`n')
	try {
		AssertTrue(FSWriteDurable(World.path, Foreign), 'another program edits the file before the rollback')
		Retained := _Onboarding_RollbackRefusedReload(World.folder . '\', World.path, Bundle)
		AssertEqual(1, Retained, 'an unresolved rollback keeps the bundle held')
		AssertEqual(Foreign, FSReadUtf8Exact(World.path), 'the foreign edit is never overwritten')
		AssertEqual(World.folder . '\', _ConfigDir)
		AssertEqual(World.path, ConfigurationFile)
		_OBF_AssertDialog(World, 'onboarding.error.commit_rollback', 'a rollback that failed')
	} finally {
		_ConfigTransitionRetainedBarrier := Prior
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test('onboarding rollback: a foreign edit is kept, said, and the barrier retained', _OBF_WithWorld.Bind(_OBR_Blocked))





; ================================
; ================================
; ======= 2/ Finish bridge =======
; ================================
; ================================

_OBR_Answers(Locale, Import) {
	return Map('locale', Locale, 'config_dir', '', 'operations', [], 'import_now', Import)
}

; Runs a Finish with the host globals saved: an accepted one retires the session.
_OBR_Finish(World, Answers) {
	global _OnbWeb_SessionEpoch, _OnbWeb_ResetDone, _OnbWeb_Ready, _OnbWeb_Queue
	global _OB_ALTGR_PASSTHROUGH, _ob_gui
	Gui := IsSet(_ob_gui) ? [_ob_gui] : []
	Saved := [_OnbWeb_SessionEpoch, _OnbWeb_ResetDone, _OnbWeb_Ready, _OnbWeb_Queue, _OB_ALTGR_PASSTHROUGH]
	try {
		_OnbWeb_ResetDone := false, _OB_ALTGR_PASSTHROUGH := true, _ob_gui := 0
		Result := _OnbWeb_Finish(Answers)
		return { result: Result, reset: _OnbWeb_ResetDone, altgr: _OB_ALTGR_PASSTHROUGH }
	} finally {
		_OnbWeb_SessionEpoch := Saved[1], _OnbWeb_ResetDone := Saved[2], _OnbWeb_Ready := Saved[3]
		_OnbWeb_Queue := Saved[4], _OB_ALTGR_PASSTHROUGH := Saved[5]
		_ob_gui := Gui.Length ? Gui[1] : unset
	}
}

_OBR_Accepted(World) {
	global _ob_locale
	Key := Identifiers.HotstringImport.REQUEST_KEY
	Had := ST_Get(Key, 0)
	try {
		Outcome := _OBR_Finish(World, _OBR_Answers('fr', 1))
		AssertEqual(1, Outcome.result)
		AssertEqual('fr', _ob_locale, 'the language of the answers is shown from now on')
		AssertFalse(Outcome.altgr, 'the wizard AltGr pass-through ends')
		AssertTrue(Outcome.reset, 'the web view is retired by the accepted reload')
		AssertEqual(1, ST_Get(Key, 0), 'the reloaded driver is asked to open the import')
		AssertEqual('fr', TOML_ParseDocument(FSReadUtf8Exact(World.path))['script']['locale'])
	} finally {
		if Had
			ST_Set(Key, Had)
		else
			ST_Delete(Key)
	}
}
Test('onboarding finish: accepted answers are saved, switch the language and record the import',
	_OBF_WithWorld.Bind(_OBR_Accepted))

_OBR_Rejected(World) {
	global _ob_locale
	Outcome := _OBR_Finish(World, _OBR_Answers('xx', 0))
	AssertEqual(0, Outcome.result)
	AssertEqual('en', _ob_locale, 'a refused payload changes no language')
	AssertTrue(Outcome.altgr, 'the wizard stays open')
	AssertFalse(Outcome.reset)
	_OBF_AssertNothingWritten(World, 'refused answers')
	_OBF_AssertDialog(World, 'onboarding.error.invalid_answers', 'refused answers')
}
Test('onboarding finish: refused answers keep the wizard open and write nothing', _OBF_WithWorld.Bind(_OBR_Rejected))

_OBR_Paused(World) {
	Was := A_IsSuspended
	try {
		Suspend(true)
		Outcome := _OBR_Finish(World, _OBR_Answers('fr', 0))
		AssertEqual(0, Outcome.result)
		_OBF_AssertNothingWritten(World, 'a paused driver')
		AssertEqual(0, World.dialogs.Length)
	} finally Suspend(Was)
}
Test('onboarding finish: a paused driver commits nothing', _OBF_WithWorld.Bind(_OBR_Paused))

_OBR_Stale(World) {
	global _OnbWeb_SessionEpoch
	AssertEqual(0, _OnbWeb_Finish(_OBR_Answers('fr', 0), _OnbWeb_SessionEpoch + 1))
	_OBF_AssertNothingWritten(World, 'an old session')
}
Test('onboarding finish: an old wizard session commits nothing', _OBF_WithWorld.Bind(_OBR_Stale))

_OBR_PlanReasons() {
	Base := _OBR_Answers('fr', 0)
	Cases := [['the answers are not an object', []],
		['the language is not a shipped locale', _OBR_With(Base, 'locale', 'xx')],
		['the configuration folder is not text', _OBR_With(Base, 'config_dir', 3)],
		['the import answer is not true or false', _OBR_With(Base, 'import_now', 2)],
		['the import answer is not true or false', _OBR_With(Base, 'import_now', 'yes')]]
	for Row in Cases
		AssertEqual(Row[1], _OnbWeb_FinishPlan(Row[2]))
	for Key in ['locale', 'operations', 'import_now'] {
		Missing := Base.Clone()
		Missing.Delete(Key)
		AssertTrue(_OnbWeb_FinishPlan(Missing) is String, 'a payload without ' . Key . ' is refused')
	}
	NoFolder := Base.Clone()
	NoFolder.Delete('config_dir')
	Plan := _OnbWeb_FinishPlan(NoFolder)
	AssertEqual('', Plan['config_dir'], 'an absent folder means the default folder')
	AssertEqual(0, Plan['import_now'])
}

_OBR_With(Base, Key, Value) {
	Copy := Base.Clone()
	Copy[Key] := Value
	return Copy
}
Test('onboarding finish: each refused payload names what is wrong', _OBR_PlanReasons)

; A driver without its settings catalogue says so once, not once per check.
_OBR_RefusedOnce() {
	global FEATURES_MANIFEST
	Setting := Map('path', 'gestures.enabled', 'value', 1)
	Answers := _OBR_With(_OBR_Answers('fr', 0), 'operations', [Setting])
	AssertTrue(_OnbWeb_FinishPlan(Answers) is Map, 'the payload is a good one')
	Saved := FEATURES_MANIFEST
	FEATURES_MANIFEST := unset
	try Lines := _OBLOG_Capture(() => AssertTrue(_OnbWeb_FinishPlan(Answers) is String, 'the payload is refused'))
	finally FEATURES_MANIFEST := Saved
	AssertEqual(1, _OBLOG_Count(Lines, 'FEATURES_MANIFEST not loaded'))
}
Test('onboarding finish: a refused payload is checked once (onboarding-refused-once)', _OBR_RefusedOnce)

_OBR_ShowErrorFallsBack(World) {
	global _ob_locale, ONBOARDING_FIRST_RUN_LOCALE
	_ob_locale := ''
	Saved := IsSet(ONBOARDING_FIRST_RUN_LOCALE) ? [ONBOARDING_FIRST_RUN_LOCALE] : []
	try {
		ONBOARDING_FIRST_RUN_LOCALE := 'fr'
		_Onboarding_ShowError('onboarding.error.open_failed')
		AssertEqual(1, World.dialogs.Length)
		AssertContains(World.dialogs[1].text, _Onboarding_Translate('fr', 'onboarding.error.open_failed'),
			'before a language is chosen the first-run language is used')
	} finally {
		ONBOARDING_FIRST_RUN_LOCALE := Saved.Length ? Saved[1] : unset
	}
}
Test('onboarding finish: an error before any language choice uses the first-run language',
	_OBF_WithWorld.Bind(_OBR_ShowErrorFallsBack))
