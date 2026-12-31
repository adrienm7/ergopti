; tests/unit/onboarding/test_finish_commit.ahk

; ==============================================================================
; MODULE: Onboarding Commit Tests
; DESCRIPTION:
; What the wizard leaves on disk and tells the user when it commits: the file in
; the current or a new configuration folder, paths.toml, and every refusal that
; must leave the user's files as they were. The reload is the runner stub.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Stands for the user in front of a message box: records what it says and closes it.
_OBF_Answer(Seen, Text, Title, *) {
	Seen.Push({ title: Title, text: Text })
	return 'OK'
}

_OBF_AssertDialog(World, Key, Message) {
	AssertEqual(1, World.Dialogs.Length, Message . ': exactly one message is shown')
	AssertContains(World.Dialogs[1].text, _Onboarding_Translate('en', Key), Message)
	AssertEqual(WindowTitle(_Onboarding_Translate('en', 'common.error_title')), World.Dialogs[1].title,
		Message . ': the message is titled as an error')
}

_OBF_Source() => _CMJFixtureCurrentSource('script = {locale = "en", future = "retain"}`n[future]`nold = "retain" # user data`n')

; A private configuration folder with the driver globals pointed at it; Body
; receives the world, and every global is restored whatever it does.
_OBF_WithWorld(Body) {
	global _ConfigDir, _DefaultConfigDir, _DefaultLogsDir, _LogsDir, _AhkSubDir, _PathsFile
	global ConfigurationFile, _Stub_SentText, _ob_locale
	global _ConfigBootRejectedOverrides, _ConfigBootOutdatedEntries
	global _ParseTomlCache, _TomlFileCache, _ConfigTomlSnapshots
	static Serial := 0
	Runtime := _CFGFS_CaptureRuntime(), Coordinator := _ConfigFullSaveCoordinator()
	Saved := Map()
	Saved['dir'] := IsSet(_ConfigDir) ? [_ConfigDir] : [], Saved['default'] := IsSet(_DefaultConfigDir) ? [_DefaultConfigDir] : []
	Saved['logs'] := IsSet(_DefaultLogsDir) ? [_DefaultLogsDir] : [], Saved['live_logs'] := IsSet(_LogsDir) ? [_LogsDir] : []
	Saved['sub'] := IsSet(_AhkSubDir) ? [_AhkSubDir] : [], Saved['paths'] := IsSet(_PathsFile) ? [_PathsFile] : []
	Saved['locale'] := IsSet(_ob_locale) ? [_ob_locale] : []
	Sent := _Stub_SentText, Rejected := _ConfigBootRejectedOverrides, Outdated := _ConfigBootOutdatedEntries
	Folder := TestLongTemp() . '\ergopti-onboarding-finish-' . A_ScriptHwnd . '-' . A_TickCount . '-' . ++Serial
	World := { folder: Folder, path: Folder . '\config.toml', paths: Folder . '\paths.toml', source: _OBF_Source(), dialogs: [] }
	DirCreate(Folder)
	try {
		_ConfigDir := Folder . '\', _DefaultConfigDir := Folder . '\', _DefaultLogsDir := Folder . '\logs\'
		_LogsDir := _DefaultLogsDir, _AhkSubDir := '', _PathsFile := World.paths, _ob_locale := 'en'
		_Stub_SentText := [], _ConfigBootRejectedOverrides := 0, _ConfigBootOutdatedEntries := Map()
		AssertEqual(1, FSWriteCreateDurable(World.path, World.source))
		_CFGFS_Prepare(World.path)
		TestMsgBoxResponder(_OBF_Answer.Bind(World.dialogs))
		Body.Call(World)
	} finally {
		TestMsgBoxResponder('')
		_ConfigFullSaveCoordinator(Coordinator)
		_CFGFS_RestoreRuntime(Runtime)
		_ConfigDir := Saved['dir'].Length ? Saved['dir'][1] : unset
		_DefaultConfigDir := Saved['default'].Length ? Saved['default'][1] : unset
		_DefaultLogsDir := Saved['logs'].Length ? Saved['logs'][1] : unset
		_LogsDir := Saved['live_logs'].Length ? Saved['live_logs'][1] : unset
		_AhkSubDir := Saved['sub'].Length ? Saved['sub'][1] : unset
		_PathsFile := Saved['paths'].Length ? Saved['paths'][1] : unset
		_ob_locale := Saved['locale'].Length ? Saved['locale'][1] : unset
		_Stub_SentText := Sent, _ConfigBootRejectedOverrides := Rejected, _ConfigBootOutdatedEntries := Outdated
		for Store in [_ParseTomlCache, _TomlFileCache, _ConfigTomlSnapshots]
			for Key in [World.path, Folder . '\moved\config.toml', Folder . '\moved\ahk\config.toml']
				if Store.Has(Key)
					Store.Delete(Key)
		DirDelete(Folder, true)
	}
}

; The commit of a locale and nothing else, unless a test names more.
_OBF_Commit(ConfigDir, Keys := [], Rows := []) => _Onboarding_Commit('fr', ConfigDir, Rows, Keys)

_OBF_AssertNothingWritten(World, Message) {
	global ConfigurationFile, _ConfigDir, _Stub_SentText
	AssertEqual(World.source, FSReadUtf8Exact(World.path), Message . ': the configuration keeps its bytes')
	AssertFalse(FileExist(World.paths), Message . ': no locator is written')
	AssertEqual(World.path, ConfigurationFile, Message . ': the live configuration path is unchanged')
	AssertEqual(World.folder . '\', _ConfigDir, Message . ': the live configuration folder is unchanged')
	AssertEqual(0, _Stub_SentText.Length, Message . ': no reload is asked for')
	AssertFalse(_ConfigWriteTerminalIsActive(), Message . ': the write ownership is released')
}





; ===================================
; ===================================
; ======= 2/ Accepted commits =======
; ===================================
; ===================================

_OBF_UpdatesOrder() {
	Updates := _Onboarding_CommitUpdates('es', [{ Section: 'layout', Key: 'a', Value: 1 }, { Section: 'llm', Key: 'b', Value: 2 }])
	AssertEqual(3, Updates.Length)
	AssertEqual('script', Updates[1].Section)
	AssertEqual('locale', Updates[1].Key)
	AssertEqual('es', Updates[1].Value)
	AssertEqual('a', Updates[2].Key)
	AssertEqual('b', Updates[3].Key)
	AssertEqual(1, _Onboarding_CommitUpdates('es', []).Length, 'no answer still records the language')
}
Test('onboarding finish: the language is written first, then every answer in order', _OBF_UpdatesOrder)

_OBF_SameFolder(World) {
	global _Stub_SentText
	Result := _OBF_Commit(World.folder, [], [{ Section: 'layout', Key: 'ergopti_base', Value: false }])
	AssertEqual(1, Result, 'the commit reports the reload was launched')
	Document := TOML_ParseDocument(FSReadUtf8Exact(World.path))
	AssertEqual('fr', Document['script']['locale'])
	AssertEqual('retain', Document['future']['old'], 'the user keys the wizard does not ask about survive')
	AssertEqual(0, Document['layout']['ergopti_base'].Value)
	AssertFalse(FileExist(World.paths), 'staying in the folder never rewrites paths.toml')
	AssertEqual(1, _Stub_SentText.Length)
	AssertEqual('reload_preserving_suspend', _Stub_SentText[1].kind)
	AssertEqual(0, World.dialogs.Length, 'a successful commit shows nothing')
}
Test('onboarding finish: a commit in the current folder keeps the neighbours and reloads', _OBF_WithWorld.Bind(_OBF_SameFolder))

_OBF_MoveToNewFolder(World) {
	global ConfigurationFile, _ConfigDir, _AhkSubDir, _LogsDir
	_AhkSubDir := 'ahk\'
	_LogsDir := World.folder . '\my-logs\'
	AssertEqual(1, _OBF_Commit(World.folder . '\moved'))
	Target := World.folder . '\moved\ahk\config.toml'
	Document := TOML_ParseDocument(FSReadUtf8Exact(Target))
	AssertEqual('fr', Document['script']['locale'])
	AssertEqual(ConfigMigrateCurrentVersion(), Document['_meta']['schema_version'], 'a created file is stamped with this build schema')
	Locator := ReadPathsToml(World.paths)
	AssertEqual(World.folder . '\moved\', Locator['ConfigDirPath'])
	AssertContains(FSReadUtf8Exact(World.paths), StrReplace(World.folder . '\my-logs\', '\', '/'), 'the user logs folder survives the move')
	AssertEqual(Target, ConfigurationFile)
	AssertEqual(World.folder . '\moved\', _ConfigDir)
	AssertEqual(World.source, FSReadUtf8Exact(World.path), 'the folder left behind keeps its file')
}
Test('onboarding finish: a new folder gets the stamped file and paths.toml points to it', _OBF_WithWorld.Bind(_OBF_MoveToNewFolder))

_OBF_BackToDefault(World) {
	global _ConfigDir, _DefaultConfigDir
	_DefaultConfigDir := World.folder . '\default\'
	AssertEqual(1, _OBF_Commit(''))
	AssertEqual(World.folder . '\default\', _ConfigDir, 'an emptied field leaves the custom folder')
	AssertTrue(FileExist(World.folder . '\default\config.toml'))
	AssertEqual(World.folder . '\default\', ReadPathsToml(World.paths)['ConfigDirPath'])
	AssertEqual(World.source, FSReadUtf8Exact(World.path))
}
Test('onboarding finish: an emptied folder field moves back to the default folder', _OBF_WithWorld.Bind(_OBF_BackToDefault))





; ==================================
; ==================================
; ======= 3/ Refused commits =======
; ==================================
; ==================================

_OBF_RefuseRelativeFolder(World) {
	AssertEqual(0, _OBF_Commit('relative\folder'))
	_OBF_AssertNothingWritten(World, 'a relative folder')
	_OBF_AssertDialog(World, 'onboarding.error.commit_invalid_config_dir', 'a relative folder')
}
Test('onboarding finish: a relative folder is refused with its reason', _OBF_WithWorld.Bind(_OBF_RefuseRelativeFolder))

_OBF_RefuseBusy(World) {
	Bundle := _ConfigWriteTerminalTryAcquire([World.path, World.paths])
	AssertTrue(Bundle is Object)
	try {
		AssertEqual(0, _OBF_Commit(World.folder))
		AssertEqual(World.source, FSReadUtf8Exact(World.path))
		_OBF_AssertDialog(World, 'onboarding.error.commit_transaction_busy', 'another writer owns the file')
	} finally _ConfigWriteTerminalRelease(Bundle)
}
Test('onboarding finish: a configuration another writer owns is left alone', _OBF_WithWorld.Bind(_OBF_RefuseBusy))

_OBF_RefuseForeignTarget(Content, World) {
	DirCreate(World.folder . '\moved')
	Target := World.folder . '\moved\config.toml'
	AssertTrue(FSWriteDurable(Target, Content))
	AssertEqual(0, _OBF_Commit(World.folder . '\moved'))
	AssertEqual(Content, FSReadUtf8Exact(Target), 'the chosen folder keeps the file it holds')
	_OBF_AssertNothingWritten(World, 'an unusable file in the chosen folder')
	_OBF_AssertDialog(World, 'onboarding.error.commit_source_verification', 'an unusable file in the chosen folder')
}
Test('onboarding finish: an older file in the chosen folder is never rewritten',
	_OBF_WithWorld.Bind(_OBF_RefuseForeignTarget.Bind('_meta.schema_version = 0`n[private]`nkeep = "yes"`n')))
Test('onboarding finish: a damaged file in the chosen folder is never rewritten',
	_OBF_WithWorld.Bind(_OBF_RefuseForeignTarget.Bind('[private]`nkeep = [`n')))

_OBF_RefuseBadLogsFolder(World) {
	global _LogsDir
	_LogsDir := 'relative\logs'
	AssertEqual(0, _OBF_Commit(World.folder . '\moved'))
	AssertFalse(FileExist(World.folder . '\moved\config.toml'), 'no file is left in a folder the locator cannot name')
	_OBF_AssertNothingWritten(World, 'an unrenderable paths.toml')
	_OBF_AssertDialog(World, 'onboarding.error.commit_redirect_render', 'an unrenderable paths.toml')
}
Test('onboarding finish: a paths.toml that cannot be built publishes no file', _OBF_WithWorld.Bind(_OBF_RefuseBadLogsFolder))

_OBF_RefuseUncreatableFolder(World) {
	AssertTrue(FSWriteDurable(World.folder . '\blocker', 'a file'))
	AssertEqual(0, _OBF_Commit(World.folder . '\blocker\inside'))
	_OBF_AssertNothingWritten(World, 'a folder that cannot be created')
	_OBF_AssertDialog(World, 'onboarding.error.commit_unexpected', 'a folder that cannot be created')
}
Test('onboarding finish: a folder that cannot be created is reported, not thrown', _OBF_WithWorld.Bind(_OBF_RefuseUncreatableFolder))

; onboarding-refused-then-retried: a refused commit kept the configuration for an
; attempt that was over. The next click was told another save was running, and no
; setting could be saved until the driver was restarted.
_OBF_RetryAfterLogsFolder(World) {
	global _LogsDir
	Good := _LogsDir, _LogsDir := 'relative\logs'
	AssertEqual(0, _OBF_Commit(World.folder . '\moved'), 'setup: the first click is refused')
	_LogsDir := Good, World.dialogs.Length := 0
	AssertEqual(1, _OBF_Commit(World.folder . '\moved'), 'the next click saves')
	AssertEqual(0, World.dialogs.Length, 'and says nothing')
}
Test('onboarding finish: a click after a refused one saves (onboarding-refused-then-retried)', _OBF_WithWorld.Bind(_OBF_RetryAfterLogsFolder))

; Each proof of a commit that does not hold stops it before a file changes.
_OBF_LostProofs(World) {
	; Another program writes the file between its reading and its admission.
	Changed(Args*) {
		Rendered := (Func.Prototype.Call)(TOML_BuildConfigUpdatedContent, Args*).Clone()
		Rendered["source_content"] .= "# more`n"
		return Rendered
	}
	for Row in [["TOML_BuildConfigUpdatedContent", (*) => Map(), "commit_candidate_render"], ["TOML_BuildConfigUpdatedContent", Changed, "commit_source_verification"],
		["ConfigSchemaPrepareOwnedSource", (*) => false, "commit_source_verification"], ["ConfigTransitionExpectedOld", (*) => 0, "commit_source_verification"]] {
		World.Dialogs.Length := 0
		_LMDB_Watching(Map(Row[1], Row[2]), (Log) => AssertFalse(_OBF_Commit("")))
		_OBF_AssertNothingWritten(World, Row[1])
		_OBF_AssertDialog(World, "onboarding.error." . Row[3], Row[1])
	}
	AssertTrue(_LMDB_WatchedAnswer(Map("ConfigTransitionExpectedOld", (*) => 0), () => _Onboarding_TapHoldTarget(World.folder . "\tap_hold.toml", ["caps_lock"])) is String,
		"a tap-hold file whose bytes cannot be proved is not replaced")
}
_LMDB_WatchedAnswer(Answers, Work) {
	Answer := ""
	_LMDB_Watching(Answers, (Log) => Answer := Work.Call())
	return Answer
}
Test('onboarding finish: a proof that does not hold writes nothing', _OBF_WithWorld.Bind(_OBF_LostProofs))

; onboarding-source-return-fails: a source that could not be given back, because
; reading it failed, kept the files owned and no setting could be saved any more.
_OBF_ReturnFails(World) {
	global _LogsDir := 'relative\logs'
	Broken(*) {
		throw OSError(5)
	}
	ConfigTransitionRecoverOwned.DefineProp('Call', { Call: Broken })
	try AssertEqual(0, _OBF_Commit(World.folder . '\moved'))
	finally ConfigTransitionRecoverOwned.DeleteProp('Call')
	AssertEqual(1, World.dialogs.Length, 'the refusal is told once')
	AssertFalse(_ConfigWriteTerminalIsActive(), 'the files are free for the next save')
}
Test('onboarding finish: a source that cannot be given back frees the files all the same (onboarding-source-return-fails)',
	_OBF_WithWorld.Bind(_OBF_ReturnFails))
