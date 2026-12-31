; tests/unit/onboarding/test_finish_imports.ahk

; ==============================================================================
; MODULE: Onboarding Commit Import Tests
; DESCRIPTION:
; The tap-hold keys and the navigation layer a wizard commit publishes beside
; config.toml: what is written, what is kept because it is the user's, and what
; the user is told when only the other answers could be saved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Published imports =======
; ====================================
; ====================================

_OBI_TapHoldFiles(World) {
	global _SharedDir
	AssertEqual(1, _OBF_Commit(World.folder, ['caps_lock', 'left_alt']))
	Keys := FSReadUtf8Exact(World.folder . '\tap_hold.toml')
	AssertContains(Keys, '[tap_hold.keys.caps_lock]')
	AssertContains(Keys, '[tap_hold.keys.left_alt]')
	AssertEqual(FSReadUtf8Exact(_SharedDir . '\layouts\data\layers.recommended.toml'),
		FSReadUtf8Exact(World.folder . '\layers.toml'), 'the key holding the layer brings the recommended layer')
	AssertEqual('fr', TOML_ParseDocument(FSReadUtf8Exact(World.path))['script']['locale'])
	AssertEqual(0, World.dialogs.Length)
}
Test('onboarding finish: checked keys and their layer are published with the answers', _OBF_WithWorld.Bind(_OBI_TapHoldFiles))

_OBI_NoLayerKey(World) {
	AssertEqual(1, _OBF_Commit(World.folder, ['caps_lock']))
	AssertTrue(FileExist(World.folder . '\tap_hold.toml'))
	AssertFalse(FileExist(World.folder . '\layers.toml'), 'no key enters the layer, so no layer file is created')
}
Test('onboarding finish: a key that holds no layer creates no layer file', _OBF_WithWorld.Bind(_OBI_NoLayerKey))

_OBI_NoKeys(World) {
	AssertEqual(1, _OBF_Commit(World.folder))
	AssertFalse(FileExist(World.folder . '\tap_hold.toml'), 'no checked key leaves the tap-hold file alone')
	AssertFalse(FileExist(World.folder . '\layers.toml'))
}
Test('onboarding finish: no checked key writes no tap-hold file', _OBF_WithWorld.Bind(_OBI_NoKeys))

_OBI_KeysRefused(World) {
	Own := '[tap_hold.keys.left_alt]`ntap_action = "escape"`n'
	AssertTrue(FSWriteDurable(World.folder . '\tap_hold.toml', Own))
	AssertEqual(1, _OBF_Commit(World.folder, ['caps_lock', 'left_alt']), 'the other answers are still saved')
	AssertEqual(Own, FSReadUtf8Exact(World.folder . '\tap_hold.toml'))
	AssertFalse(FileExist(World.folder . '\layers.toml'), 'the layer never goes without its key')
	AssertEqual('fr', TOML_ParseDocument(FSReadUtf8Exact(World.path))['script']['locale'])
	_OBF_AssertDialog(World, 'onboarding.error.tap_holds_import', 'keys that cannot be imported')
}
Test('onboarding finish: keys the user configured stay, the rest is saved and said', _OBF_WithWorld.Bind(_OBI_KeysRefused))

_OBI_LayerRefused(World) {
	global _SharedDir
	; A shared tree holding everything a commit reads but the recommended layer.
	Real := _SharedDir
	Fake := World.folder . '\shared'
	DirCopy(Real . '\tap_hold', Fake . '\tap_hold')
	DirCopy(Real . '\core\i18n\data\locales', Fake . '\core\i18n\data\locales')
	try {
		_SharedDir := Fake
		Result := _OBF_Commit(World.folder, ['left_alt'])
	} finally _SharedDir := Real
	AssertEqual(1, Result, 'the keys and answers are still saved')
	AssertContains(FSReadUtf8Exact(World.folder . '\tap_hold.toml'), '[tap_hold.keys.left_alt]')
	AssertFalse(FileExist(World.folder . '\layers.toml'))
	_OBF_AssertDialog(World, 'onboarding.error.nav_layer_import', 'a layer that cannot be read')
}
Test('onboarding finish: an unreadable recommended layer keeps the keys and says the layer failed',
	_OBF_WithWorld.Bind(_OBI_LayerRefused))

_OBI_LayerKept(World) {
	Own := '[_meta]`nschema_version = 1`n`n[layers.nav.all]`n"KeyJ" = "keystroke:ArrowDown"`n'
	AssertTrue(FSWriteDurable(World.folder . '\layers.toml', Own))
	AssertEqual(1, _OBF_Commit(World.folder, ['left_alt']))
	AssertEqual(Own, FSReadUtf8Exact(World.folder . '\layers.toml'))
	AssertEqual(0, World.dialogs.Length, 'keeping the user layer is not an error')
}
Test('onboarding finish: the user layer file is kept without a message', _OBF_WithWorld.Bind(_OBI_LayerKept))





; ==========================
; ==========================
; ======= 2/ Targets =======
; ==========================
; ==========================

_OBI_TargetForAbsentFile(World) {
	Path := World.folder . '\tap_hold.toml'
	Target := _Onboarding_TapHoldTarget(Path, ['caps_lock'])
	AssertTrue(Target is Map)
	AssertEqual(Path, Target['path'])
	AssertEqual(0, Target['expected_old']['present'], 'the file is created only while it is absent')
	loop files World.folder . '\tap_hold*'
		Assert(false, 'nothing to back up: ' . A_LoopFileName)
}
Test('onboarding finish: a missing tap-hold file is prepared without a backup', _OBF_WithWorld.Bind(_OBI_TargetForAbsentFile))

_OBI_TargetBacksUp(World) {
	Path := World.folder . '\tap_hold.toml'
	Own := '[tap_hold.keys.tab]`ntap_action = "escape"`n'
	AssertTrue(FSWriteDurable(Path, Own))
	AssertTrue(_Onboarding_TapHoldTarget(Path, ['caps_lock']) is Map)
	Backups := 0
	loop files World.folder . '\*', 'F' {
		if A_LoopFileName == 'tap_hold.toml' || InStr(A_LoopFileName, 'tap_hold') == 0
			continue
		Backups += 1
		AssertEqual(Own, FSReadUtf8Exact(A_LoopFileFullPath), 'the backup holds the bytes about to be replaced')
	}
	AssertEqual(1, Backups)
}
Test('onboarding finish: a tap-hold file about to change is backed up', _OBF_WithWorld.Bind(_OBI_TargetBacksUp))

_OBI_TargetRefusesDirectory(World) {
	Path := World.folder . '\tap_hold.toml'
	DirCreate(Path)
	Result := _Onboarding_TapHoldTarget(Path, ['caps_lock'])
	AssertTrue(Result is String && Result != '', 'the reason is returned instead of thrown')
}
Test('onboarding finish: a folder at the tap-hold path is reported with a reason', _OBF_WithWorld.Bind(_OBI_TargetRefusesDirectory))

_OBI_LayerTargetRefuses(World) {
	global _SharedDir
	Real := _SharedDir
	try {
		_SharedDir := World.folder . '\no-shared-tree'
		Result := _Onboarding_NavLayerTarget(World.folder . '\layers.toml')
	} finally _SharedDir := Real
	AssertTrue(Result is String, 'a reason is returned, never a target')
	AssertContains(Result, 'layers.recommended.toml')
}
Test('onboarding finish: an unreadable recommended layer yields a reason, not a target',
	_OBF_WithWorld.Bind(_OBI_LayerTargetRefuses))

; The layer file cannot be prepared: the keys and the answers are saved, and it is said.
_OBI_LayerTargetLost(World) {
	_LMDB_Watching(Map("_Onboarding_NavLayerTarget", (*) => "why", "_Onboarding_NavLayerPath", (*) => World.folder . "\layers.toml"),
		(Log) => _OBF_Commit("", ["caps_lock"]))
	_OBF_AssertDialog(World, "onboarding.error.nav_layer_import", "the layer is missing")
	AssertTrue(FileExist(World.folder . "\tap_hold.toml"))
	AssertFalse(FileExist(World.folder . "\layers.toml"))
}
Test('onboarding finish: a layer file that cannot be prepared is said, the rest is saved', _OBF_WithWorld.Bind(_OBI_LayerTargetLost))
