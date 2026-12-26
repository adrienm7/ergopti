; tests/unit/gestures/engine/test_assignment_batch.ahk

; ==============================================================================
; MODULE: Assignment Batch, Reset, Setup Marker and Menu Labels
; DESCRIPTION:
; Saving every gesture at once, clearing the queued touchpad setup, consuming
; the onboarding marker, and the label a menu shows for a configured gesture.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Whole batch =========
; ================================
; ================================

; Runs Body over a private configuration file holding Source.
_GAB_WithFile(Source, Body) {
	global ConfigurationFile, GestureAssignments
	SavedPath := ConfigurationFile, SavedAssignments := GestureAssignments
	Root := A_Temp . "\ergopti_gab_" . A_TickCount . "_" . Random(1, 999999)
	Path := Root . "\config.toml"
	DirCreate(Root)
	try {
		Assert(FSWriteCreateDurable(Path, Source))
		ConfigurationFile := Path
		AssertEqual("current", ConfigMigrateBoot(Path)["status"])
		GestureAssignments := Map("tap_3", "none", "tap_4", "none")
		Body.Call(Path)
	} finally {
		ConfigurationFile := SavedPath, GestureAssignments := SavedAssignments
		try _TOML_InvalidateParseCache(Path)
		finally DirDelete(Root, true)
	}
}

_GAB_Source() => "_meta.schema_version = " . ConfigMigrateCurrentVersion()
	. '`n[gestures]`ntap_3 = "paste"`nunknown_user = "keep"`n'

_GAB_SaveAll() {
	_GAB_WithFile(_GAB_Source(), _GAB_SaveAllBody)
}
_GAB_SaveAllBody(Path) {
	global GestureAssignments
	AssertTrue(GestureSaveAllAssignments(Map("tap_3", "copy", "tap_4", "paste")))
	Saved := TOML_ParseDocument(FSReadUtf8Exact(Path))["gestures"]
	AssertEqual("copy", Saved["tap_3"])
	AssertEqual("paste", Saved["tap_4"])
	AssertEqual("keep", Saved["unknown_user"], "what the batch does not name is left")
	AssertEqual(3, Saved.Count, "exactly the two changed slots are written")
	AssertEqual("copy", GestureAssignments["tap_3"])
	AssertEqual("paste", GestureAssignments["tap_4"])
}
Test("gestures: saving every assignment writes exactly the changed slots (gesture-assignment-batch)",
	_GAB_SaveAll)

_GAB_SaveAllRefused() {
	_GAB_WithFile(_GAB_Source(), _GAB_SaveAllRefusedBody)
}
_GAB_SaveAllRefusedBody(Path) {
	global GestureAssignments
	Before := FSReadUtf8Exact(Path)
	Notes := []
	AssertFalse(GestureSaveAllAssignments(Map("tap_3", "copy"), (*) => false, (Message, *) => Notes.Push(Message)))
	AssertEqual(Before, FSReadUtf8Exact(Path), "a refused write keeps the old file")
	AssertEqual("none", GestureAssignments["tap_3"])
	AssertEqual(1, Notes.Length)
	AssertContains(UpdaterLog_Of(_GAB_RefusedAgain), "the gesture assignment batch")
}
_GAB_RefusedAgain() {
	GestureSaveAllAssignments(Map("tap_3", "copy"), (*) => false, (*) => 0)
}
Test("gestures: a refused batch keeps the old file and tells the user (gesture-assignment-batch)",
	_GAB_SaveAllRefused)





; =========================
; =========================
; ======= 2/ Reset ========
; =========================
; =========================

_GAB_Reset() {
	Operations := GestureScopeResetOperations("gestures", "clear")
	AssertEqual(1, Operations.Length)
	AssertEqual("gestures", Operations[1].Section)
	AssertEqual("auto_configure_on_next_start", Operations[1].Key)
	AssertEqual(true, Operations[1].Delete)
	AssertEqual(0, GestureScopeResetOperations("gestures", "recommended").Length,
		"restoring the recommended gestures keeps a queued setup")
	AssertThrows(GestureScopeResetOperations.Bind("shortcuts", "clear"), "another scope is not this one's")
	AssertThrows(GestureScopeResetOperations.Bind("gestures", "erase"), "an unknown mode is refused")
	AssertThrows(GestureScopeResetOperations.Bind("shortcuts", "recommended"))
	UpdaterDoubles_With([[TomlConfigForeignOwner, (*) => "Other"]], _GAB_ForeignReset)
}
_GAB_ForeignReset() {
	AssertThrows(GestureScopeResetOperations.Bind("gestures", "clear"),
		"a marker this module does not own is never deleted")
}
Test("gestures: clearing cancels the queued touchpad setup, restoring keeps it (gesture-scope-reset)",
	_GAB_Reset)





; ================================
; ================================
; ======= 3/ Setup marker ========
; ================================
; ================================

_GAB_Consume() {
	_GAB_WithFile(_GAB_Source(), _GAB_ConsumeBody)
}
_GAB_ConsumeBody(Path) {
	global GESTURE_AUTO_CONFIGURE_BOOT_DELAY_MS
	Armed := []
	Schedule(Action, Delay) => Armed.Push([Action.Name, Delay])
	Log := UpdaterLog_Of(() => AssertTrue(GestureConsumeAutoConfigureFlag(Path, 0, (*) => 0, Schedule)))
	AssertEqual(1, Armed.Length)
	AssertEqual("_DeferredGestureAutoConfigure", Armed[1][1])
	AssertEqual(-GESTURE_AUTO_CONFIGURE_BOOT_DELAY_MS, Armed[1][2], "once, after the boot delay")
	Saved := TOML_ParseDocument(FSReadUtf8Exact(Path))["gestures"]["auto_configure_on_next_start"]
	AssertFalse(Saved.Value, "the marker is consumed")
	AssertContains(Log, "[START]")
	AssertContains(Log, "[SUCCESS]")
	Timers := []
	Note(Action, Delay := "") => Timers.Push([Action.Name, Delay])
	UpdaterDoubles_With([[SetTimer, Note]], () => GestureConsumeAutoConfigureFlag(Path))
	AssertEqual(1, Timers.Length, "without a test port the real timer is armed")
	AssertEqual("_DeferredGestureAutoConfigure", Timers[1][1])
	AssertEqual(-GESTURE_AUTO_CONFIGURE_BOOT_DELAY_MS, Timers[1][2])
}
Test("gestures: the onboarding marker is consumed and the setup armed once (gesture-auto-configure-marker)",
	_GAB_Consume)

_GAB_ConsumeRefused() {
	_GAB_WithFile(_GAB_Source(), _GAB_ConsumeRefusedBody)
}
_GAB_ConsumeRefusedBody(Path) {
	Armed := [], Notes := []
	Refused() {
		AssertFalse(GestureConsumeAutoConfigureFlag(Path, (*) => false, (Message, *) => Notes.Push(Message),
			(*) => Armed.Push(1)))
	}
	Log := UpdaterLog_Of(Refused)
	AssertEqual(0, Armed.Length, "an uncleared marker arms nothing")
	AssertEqual(1, Notes.Length)
	AssertContains(Log, "onboarding auto-configuration marker")
	AssertContains(Log, "AutoConfigureOnNextStart")
}
Test("gestures: a marker that cannot be cleared arms no setup (gesture-auto-configure-marker)",
	_GAB_ConsumeRefused)





; ===============================
; ===============================
; ======= 4/ Menu labels ========
; ===============================
; ===============================

_GAB_WithParameters(Values, Body) {
	global GestureActionParameters
	Saved := GestureActionParameters
	try {
		GestureActionParameters := Map()
		GestureActionParameters.CaseSense := "On"
		for Action, Value in Values
			GestureActionParameters[GestureActionParameterKey("gesture__tap_3", Action)] := Value
		Body.Call()
	} finally GestureActionParameters := Saved
}

_GAB_Labels() {
	_GAB_WithParameters(Map("open_url", "https://example.org", "open_path", "C:\Folder\note.txt",
		"run_command", UserActionSpellCommand("secret", "hidden", "none"), "run_workflow", "flow"), _GAB_LabelsBody)
}
_GAB_LabelsBody() {
	Url := GestureActionDisplayLabel("open_url", "gesture__tap_3")
	Plain := _GestureActionLabel("open_url")
	AssertContains(Url, "[https://example.org]", "the configured value is shown in the label's brackets")
	AssertEqual(SubStr(Plain, 1, InStr(Plain, "[",, -1) - 1) . "[https://example.org]", Url)
	AssertContains(GestureActionDisplayLabel("open_path", "gesture__tap_3"), "[note.txt]",
		"a path shows its last part")
	for Action in ["run_command", "run_workflow", "run_program"]
		AssertEqual(_GestureActionLabel(Action), GestureActionDisplayLabel(Action, "gesture__tap_3"), Action)
	AssertEqual(Plain, GestureActionDisplayLabel("open_url"), "no binding, no value")
	AssertEqual(Plain, GestureActionDisplayLabel("open_url", "gesture__tap_4"), "nothing configured yet")
	AssertEqual(_GestureActionLabel("copy"), GestureActionDisplayLabel("copy", "gesture__tap_3"))
}
Test("gestures: a menu shows the configured value, never a command's text (gesture-action-label)",
	_GAB_Labels)

_GAB_LabelWithoutMarker() {
	_GAB_WithParameters(Map("open_url", "https://example.org"), _GAB_LabelWithoutMarkerBody)
}
_GAB_LabelWithoutMarkerBody() {
	UpdaterDoubles_With([[_GestureActionLabel, (*) => "No marker here"]], _GAB_MarkerThrows)
}
_GAB_MarkerThrows() {
	AssertThrows(GestureActionDisplayLabel.Bind("open_url", "gesture__tap_3"),
		"a label that cannot show the value is a defect")
}
Test("gestures: a parameterized label without brackets is refused (gesture-action-label)",
	_GAB_LabelWithoutMarker)
