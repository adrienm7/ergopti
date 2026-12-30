; tests/unit/onboarding/test_finish_logs.ahk

; ==============================================================================
; MODULE: Onboarding Commit Diagnostics Tests
; DESCRIPTION:
; What the log keeps of a wizard commit, and what stays owned when the commit
; or its reload fails.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; ==============================
; ==============================
; ======= 1/ Log capture =======
; ==============================
; ==============================

; Runs Body and returns every log line it produced; OnLine sees each as it comes.
_OBLOG_Capture(Body, OnLine := 0) {
	global _LOGGER_TEST_SINK
	Previous := _LOGGER_TEST_SINK
	Lines := []
	Sink(Line) {
		Lines.Push(Line)
		if IsObject(OnLine)
			OnLine.Call(Line)
	}
	_LoggerFlushRepeats(true)
	LoggerSetTestSink(Sink)
	try {
		Body.Call()
		_LoggerFlushRepeats(true)
	} finally {
		if IsObject(Previous)
			LoggerSetTestSink(Previous)
		else
			LoggerClearTestSink()
	}
	return Lines
}

_OBLOG_Count(Lines, Needle) {
	Count := 0
	for Line in Lines
		if InStr(Line, Needle)
			Count += 1
	return Count
}





; ==========================
; ==========================
; ======= 2/ Imports =======
; ==========================
; ==========================

_OBLOG_NoBackupNoClaim(World) {
	Lines := _OBLOG_Capture(() => _Onboarding_TapHoldTarget(World.folder . '\tap_hold.toml', ['caps_lock']))
	AssertEqual(0, _OBLOG_Count(Lines, 'before the tap-hold import'), 'no file existed, so no backup is announced')
}
Test('onboarding finish log: a new tap-hold file announces no backup', _OBF_WithWorld.Bind(_OBLOG_NoBackupNoClaim))

_OBLOG_LayerRefusal(World) {
	global _SharedDir
	Saved := _SharedDir
	Answer := ''
	try {
		_SharedDir := World.folder . '\no-shared-tree'
		Lines := _OBLOG_Capture(() => Answer := _Onboarding_NavLayerTarget(World.folder . '\layers.toml'))
	} finally _SharedDir := Saved
	AssertTrue(Answer is String && Answer != '', 'the reason is returned')
	AssertEqual(1, _OBLOG_Count(Lines, 'The recommended navigation layer cannot be imported into'),
		'a refused layer import is logged with its file')
}
Test('onboarding finish log: a layer that cannot be imported says so', _OBF_WithWorld.Bind(_OBLOG_LayerRefusal))





; ==================================
; ==================================
; ======= 3/ Refused commits =======
; ==================================
; ==================================

_OBLOG_Busy(World) {
	Bundle := _ConfigWriteTerminalTryAcquire([World.path, World.paths])
	try {
		Lines := _OBLOG_Capture(() => _OBF_Commit(World.folder))
		AssertEqual(1, _OBLOG_Count(Lines, '[Onboarding] Configuration transition failed'),
			'the transition failure is filed under the wizard')
	} finally _ConfigWriteTerminalRelease(Bundle)
}
Test('onboarding finish log: a busy configuration is logged under the wizard', _OBF_WithWorld.Bind(_OBLOG_Busy))

; A journal nobody can read appears after the bundle is held: the transition
; cannot be resolved, so the barrier stays retained and the files stay owned.
_OBLOG_Unresolved(World) {
	global _ConfigTransitionRetainedBarrier
	Prior := IsSet(_ConfigTransitionRetainedBarrier) ? _ConfigTransitionRetainedBarrier : 0
	_ConfigTransitionRetainedBarrier := 0
	Bundle := 0
	Plant(Line) {
		if InStr(Line, 'The tap-hold keys cannot be imported')
			FileAppend('not a journal', ConfigTransitionWalPath(World.paths), 'UTF-8-RAW')
	}
	try {
		AssertTrue(FSWriteDurable(World.folder . '\tap_hold.toml', '[tap_hold.keys.left_alt]`ntap_action = "escape"`n'))
		_OBLOG_Capture(() => AssertEqual(0, _OBF_Commit(World.folder, ['left_alt'])), Plant)
		Bundle := ConfigTransitionRetainedBarrier()
		AssertTrue(Bundle is Object, 'the unresolved transition retains its barrier')
		AssertTrue(_ConfigWriteTerminalIsActive(), 'and the commit does not release it')
		AssertEqual(World.source, FSReadUtf8Exact(World.path))
		_OBF_AssertDialog(World, 'onboarding.error.commit_transition', 'an unresolved transition')
	} finally {
		_ConfigTransitionRetainedBarrier := Prior
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
	}
}
Test('onboarding finish: an unresolved transition keeps the files owned', _OBF_WithWorld.Bind(_OBLOG_Unresolved))

_OBLOG_RefusedReload(World) {
	global _Stub_ReloadRefused, ConfigurationFile
	_Stub_ReloadRefused := true
	try {
		AssertEqual(0, _OBF_Commit(World.folder), 'a refused reload is not a commit')
		AssertEqual(World.source, FSReadUtf8Exact(World.path), 'the files are restored')
		AssertEqual(World.path, ConfigurationFile)
		AssertFalse(_ConfigWriteTerminalIsActive(), 'a clean rollback releases the files for a retry')
	} finally _Stub_ReloadRefused := false
}
Test('onboarding finish: a refused reload restores and releases the files', _OBF_WithWorld.Bind(_OBLOG_RefusedReload))

; The reload is refused and the files cannot be put back: they stay owned, so nothing
; writes over them until the next start resolves the transition.
_OBLOG_BlockedRollback(World) {
	global _Stub_ReloadRefused
	Bundle := 0
	_Stub_ReloadRefused := true
	try {
		_LMDB_Watching(Map("_Onboarding_RollbackRefusedReload", (PreviousDir, PreviousFile, Owner) => (Bundle := Owner, true)),
			(Log) => AssertEqual(0, _OBF_Commit(World.folder)))
		AssertTrue(Bundle is Object)
		AssertTrue(_ConfigWriteTerminalIsActive())
	} finally {
		_Stub_ReloadRefused := false
		if Bundle is Object
			_ConfigWriteTerminalRelease(Bundle)
	}
}
Test('onboarding finish: a rollback that is blocked keeps the files owned', _OBF_WithWorld.Bind(_OBLOG_BlockedRollback))

_OBLOG_FirstStart(World) {
	AssertTrue(EnsureUserConfigsExist())
	AssertTrue(DirExist(World.folder . "\autohotkey"))
	AssertTrue(EnsureUserConfigsExist(), "a folder already there is ready")
	DirDelete(World.folder . "\autohotkey")
	FileAppend("in the way", World.folder . "\autohotkey")
	Said := ""
	Work() {
		try EnsureUserConfigsExist()
		catch as Err
			Said := Err.Message
	}
	Lines := CoreCapturedLog(Work)
	Assert(Said != "", "the driver does not start on a folder it could not make")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [FirstBoot]", "User configuration directory creation failed"))
	AssertEqual("in the way", FileRead(World.folder . "\autohotkey"))
}
Test('first start: the configuration folder is made, or the start stops and says why', _OBF_WithWorld.Bind(_OBLOG_FirstStart))

; The settings stay locked when a refused commit cannot give them back: the log
; must say so, the window cannot.
_OBLOG_SettingsKept(World) {
	Refused := false
	Refuse(*) {
		Refused := true
		return 0
	}
	; The real recovery still runs, so nothing stays owned after the test.
	Recover(Args*) {
		Answer := (Func.Prototype.Call)(ConfigTransitionRecoverOwned, Args*)
		return Refused ? Map("status", "refused", "kind", "kept_by_test", "detail", "still lent") : Answer
	}
	Lines := _OBLOG_Capture(() => _LMDB_Watching(Map("ConfigTransitionExpectedOld", Refuse,
		"ConfigTransitionRecoverOwned", Recover), (Log) => AssertFalse(_OBF_Commit(""))))
	AssertEqual(1, _OBLOG_Count(Lines, "Configuration transition failed (refused/kept_by_test): still lent"),
		"the settings a refused commit keeps are named in the log")
	Lines := _OBLOG_Capture(() => _LMDB_Watching(Map("ConfigTransitionExpectedOld", Refuse), (Log) => AssertFalse(_OBF_Commit(""))))
	AssertEqual(0, _OBLOG_Count(Lines, "Configuration transition failed"), "settings given back are not reported")
}
Test('onboarding finish log: settings a refused commit cannot give back are reported', _OBF_WithWorld.Bind(_OBLOG_SettingsKept))
