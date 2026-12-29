; tests/unit/onboarding/test_finish_reports.ahk

; ==============================================================================
; MODULE: Onboarding Commit Report Tests
; DESCRIPTION:
; What a wizard commit tells the log and the user about the files it backed up,
; kept, refused or could not restore.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fixtures\onboarding\onboarding_child.ahk





; ==========================
; ==========================
; ======= 1/ Imports =======
; ==========================
; ==========================

_OBRP_Unverified() {
	Why := "the bytes of 'tap_hold.toml' could not be verified"
	AssertEqual("The tap-hold keys cannot be imported into 'tap_hold.toml': " . Why
		. ". The other answers are saved without them.`nanswer=" . Why,
		OnboardingChildRun("onboarding\ui\finish.ahk", "tap_hold_target_body.ahk", ""), "a file whose bytes are not proven is not replaced")
}
Test("onboarding report: an unproven tap-hold file is refused with its reason (onboarding-finish-report)", _OBRP_Unverified)

_OBRP_Kept(World) {
	Keys := World.folder . "\tap_hold.toml", Layers := World.folder . "\layers.toml"
	AssertTrue(FSWriteDurable(Keys, '[tap_hold.keys.tab]`ntap_action = "escape"`n'))
	AssertTrue(FSWriteDurable(Layers, '[_meta]`nschema_version = 1`n`n[layers.nav.all]`n"KeyJ" = "keystroke:ArrowDown"`n'))
	Lines := _OBLOG_Capture(() => AssertEqual(1, _OBF_Commit(World.folder, ["left_alt"])))
	Backup := ""
	loop files World.folder . "\tap_hold.backup*"
		Backup := A_LoopFileFullPath
	Assert(Backup != "", "the replaced file has a backup")
	AssertEqual(1, _OBLOG_Count(Lines, "Backed up '" . Keys . "' to '" . Backup . "' before the tap-hold import."),
		"the log says where the user's keys were kept")
	AssertEqual(1, _OBLOG_Count(Lines, "'" . Layers . "' is kept: the wizard never replaces a layer file."))
}
Test("onboarding report: the log names the backup and the layer file kept (onboarding-finish-report)",
	_OBF_WithWorld.Bind(_OBRP_Kept))





; ===========================
; ===========================
; ======= 2/ Rollback =======
; ===========================
; ===========================

_OBRP_NothingToRestore(World) {
	Acquired := ConfigTransitionAcquireLifecycleBundle(World.paths, [World.path, World.paths])
	Bundle := Acquired["bundle"]
	try {
		Lines := _OBLOG_Capture(() => AssertEqual(0,
			_Onboarding_RollbackRefusedReload(World.folder . "\", World.path, Bundle), "the caller may release the files"))
		AssertEqual(0, World.dialogs.Length, "a transition already gone is no failure to report")
		AssertEqual(0, _OBLOG_Count(Lines, "[OnboardingRollback]"))
	} finally _ConfigWriteTerminalRelease(Bundle)
}
Test("onboarding report: a rollback with nothing left to restore is silent (onboarding-finish-report)",
	_OBF_WithWorld.Bind(_OBRP_NothingToRestore))

_OBRP_FailedRollback(World) {
	global _ConfigTransitionRetainedBarrier
	Prior := IsSet(_ConfigTransitionRetainedBarrier) ? _ConfigTransitionRetainedBarrier : 0
	Bundle := _OBR_Committed(World, _CMJFixtureCurrentSource('[script]`nlocale = "fr"`n'))
	Seen := []
	TestMsgBoxResponder((Text, Title, Options) => (Seen.Push(Options), "OK"))
	try {
		AssertTrue(FSWriteDurable(World.path, _CMJFixtureCurrentSource('[script]`nlocale = "de"`n')))
		Lines := _OBLOG_Capture(() => _Onboarding_RollbackRefusedReload(World.folder . "\", World.path, Bundle))
		AssertEqual(1, _OBLOG_Count(Lines, "[OnboardingRollback] Configuration transition failed"),
			"the log tells a failed rollback from a failed commit")
		AssertEqual(1, _OBLOG_Count(Lines, "Onboarding commit failed (onboarding.error.commit_rollback)."))
		AssertEqual(1, Seen.Length)
		AssertEqual("Icon!", Seen[1], "the message shows the warning icon")
	} finally {
		_ConfigTransitionRetainedBarrier := Prior
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("onboarding report: a failed rollback is logged as one and warned about (onboarding-finish-report)",
	_OBF_WithWorld.Bind(_OBRP_FailedRollback))
