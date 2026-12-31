; tests/unit/onboarding/test_finish_owners.ahk

; ==============================================================================
; MODULE: Onboarding Commit Owner Tests
; DESCRIPTION:
; What a wizard commit does with every answer of the owners it asks: an image
; that is not whole is never published, the files stay owned exactly while a
; transition is unresolved, and a folder nobody named changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fixtures\onboarding\onboarding_child.ahk

_OBOW_Expect(Mode, Lines) {
	AssertEqual(OnboardingChildLines(Lines), OnboardingChildRun("onboarding\ui\finish.ahk", "finish_commit_body.ahk", Mode), Mode)
}

; A refusal leaves the commit uncritical while it runs, says one message and
; gives the files back.
_OBOW_Refused(Key) => ": 0, critical=0, told onboarding.error." . Key . ", released"

_OBOW_Rendered() {
	Lines := []
	for Label in ["1 not rendered", "2 no content", "3 odd content", "4 no presence", "5 odd presence", "6 no source",
		"7 odd source"]
		Lines.Push(Label . _OBOW_Refused("commit_candidate_render"))
	_OBOW_Expect("Rendered", Lines)
}
Test("onboarding owners: an image that is not whole is never published (onboarding-finish-owners)", _OBOW_Rendered)

_OBOW_Admitted() {
	Lines := []
	for Label in ["no judge", "refused", "no fingerprint"]
		Lines.Push(Label . _OBOW_Refused("commit_source_verification"))
	Lines.Push("admitted: 1, critical=0")
	_OBOW_Expect("Admitted", Lines)
}
Test("onboarding owners: only a file its owner still recognizes is replaced (onboarding-finish-owners)", _OBOW_Admitted)

_OBOW_Committed() {
	Said := ": 0, critical=0, failure logged for Onboarding, told onboarding.error.commit_transition"
	_OBOW_Expect("Committed", ["undone" . Said . ", released", "not retained" . Said . ", released",
		"odd answer" . Said . ", released", "retained" . Said])
}
Test("onboarding owners: only a retained transition keeps the files owned (onboarding-finish-owners)", _OBOW_Committed)

_OBOW_Reloaded() {
	Restored := ": 0, critical=0, released"
	Said := ": 0, critical=0, failure logged for OnboardingRollback, told onboarding.error.commit_rollback"
	_OBOW_Expect("Reloaded", ["refused" . Restored, "odd answer" . Restored, "odd number" . Restored,
		"nothing left" . Restored, "not undone" . Said, "not held" . Said . ", released"])
}
Test("onboarding owners: a refused reload gives the files back once they are restored (onboarding-finish-owners)",
	_OBOW_Reloaded)

_OBOW_Folder() {
	Kept := "folder=<folder>\ file=<folder>\config.toml"
	_OBOW_Expect("Folder", ["no default: 1, critical=0", Kept, "default unknown: 1, critical=0", Kept,
		"no folder at all: 1, critical=0", "folder= file=<folder>\config.toml"])
}
Test("onboarding owners: without a folder to go to the configuration stays where it is (onboarding-finish-owners)",
	_OBOW_Folder)

_OBOW_Files() {
	Written := ", written locale schema_version, published "
	; A commit that names no teardown leaves nothing for the reload to run.
	Reload := ", reload asked with teardown 0"
	_OBOW_Expect("Files", [
		"answers: 1, critical=0, claimed config.toml" . Written . "config.toml" . Reload,
		"moved: 1, critical=0, claimed config.toml paths.toml" . Written . "config.toml paths.toml" . Reload, "made=1",
		"keys: 1, critical=0, claimed config.toml tap_hold.toml layers.toml" . Written
			. "config.toml tap_hold.toml layers.toml" . Reload,
		"keys without their layer: 1, critical=0, claimed config.toml tap_hold.toml layers.toml" . Written
			. "config.toml tap_hold.toml, told onboarding.error.nav_layer_import" . Reload])
}
Test("onboarding owners: each file published was claimed first, a layer that fails is told (onboarding-finish-owners)",
	_OBOW_Files)

_OBOW_RefusedFolder() {
	_OBOW_Expect("Refused", ["refused: 0, logged Could not commit onboarding settings: the settings folder is refused."
		. ", logged Onboarding commit failed (onboarding.error.commit_unexpected)."
		. ", told onboarding.error.commit_unexpected", "made=0 file=<folder>\config.toml"])
}
Test("onboarding owners: a refused settings folder stops the commit, nothing is made below it (onboarding-finish-owners)",
	_OBOW_RefusedFolder)

; The message box says that the setup failed; only the log says why.
_OBOW_Reasons(World) {
	global _LogsDir
	AssertTrue(FSWriteDurable(World.folder . "\blocker", "a file"))
	Lines := _OBLOG_Capture(() => AssertEqual(0, _OBF_Commit(World.folder . "\blocker\inside")))
	AssertEqual(1, _OBLOG_Count(Lines, "[Onboarding] Could not commit onboarding settings: "), "a folder that cannot be made")
	_LogsDir := "relative\logs"
	Lines := _OBLOG_Capture(() => AssertEqual(0, _OBF_Commit(World.folder . "\moved")))
	AssertEqual(1, _OBLOG_Count(Lines, "[Onboarding] Could not build paths.toml transition content: "),
		"a logs folder paths.toml cannot name")
}
Test("onboarding owners: the log keeps the reason of a commit that failed (onboarding-finish-owners)",
	_OBF_WithWorld.Bind(_OBOW_Reasons))
