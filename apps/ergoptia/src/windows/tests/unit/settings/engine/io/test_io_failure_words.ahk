; tests/unit/settings/engine/io/test_io_failure_words.ahk

; ==============================================================================
; MODULE: The words and answers of one failed recovery step
; DESCRIPTION:
; What each small recovery helper answers on its own: the sentence it adds to
; the report, how it joins an earlier one, and whether the user may still be
; told that nothing changed.
;
; FEATURES & RATIONALE:
; 1. Every sentence is compared whole, alone and behind an earlier one, so a
;    lost separator or a doubled word shows.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Step(&Detail, &Unchanged) alone, then behind an earlier sentence. Words is
; what it adds, "" when it must add nothing; a step that adds words answers false.
_TIFW_Step(Step, Words, Unchanged := false) {
	for Earlier in ["", "earlier"] {
		Detail := Earlier, Kept := true
		Answer := Step.Call(&Detail, &Kept)
		Joined := Words == "" ? Earlier : (Earlier == "" ? Words : Earlier . "; " . Words)
		AssertEqual(Joined, Detail)
		AssertEqual(Words == "" ? 1 : 0, Answer, "answer for « " . Words . " »")
		AssertEqual(Words == "" || Unchanged ? 1 : 0, Kept, "untouched state after « " . Words . " »")
	}
}

; The log lines of Callback, each one kept: the logger folds a repeated line, and
; which test ran before must not decide what this one reads.
_TIFW_Logged(Callback) {
	global _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY
	Folding := _LOGGER_REPEAT_ENABLED
	_LOGGER_REPEAT_ENABLED := false, _LOGGER_DEDUP_KEY := ""
	try return _TIOC_Logged(Callback)
	finally _LOGGER_REPEAT_ENABLED := Folding
}

; A file the session no longer trusts, as after a rename whose durability was
; not confirmed; the record is dropped afterwards.
_TIFW_Partial(Body) {
	Path := TestLongTemp() . "\io_words_partial_" . A_TickCount . ".toml"
	_TOML_RecordPartialPublication(Path, { renamed: true, durable: false })
	try Body.Call(Path)
	finally _TOML_WriteRefusals().Delete(_TOML_WriteRefusalKey(Path))
}

_TIFW_PartialWords() => "a native publication in this session was not fully acknowledged; restart before further writes"





; =====================================
; =====================================
; ======= 2/ Recovery callbacks =======
; =====================================
; =====================================

_TIFW_Retention() {
	Stages := []
	Row(RetainFn, Words) => _TIFW_Step((&Detail, &Kept) =>
		_ConfigRunRecoveryRetention(RetainFn, "the_stage", &Detail, &Kept), Words)
	Row(0, "")
	Row((Stage) => (Stages.Push(Stage), 1), "")
	AssertEqual("the_stage", Stages[1], "the keeper is told which step failed")
	for Bad in [5, "no"]
		Row(Bad, "recovery retention callback is not callable")
	Row(_TIOC_Raise.Bind("boom"), "recovery retention raised an error: boom")
	for Answer in [0, 2, "1", ""]
		Row(((Value, *) => Value).Bind(Answer), "recovery retention was refused")
}
Test("io failure words: a recovery handle is kept, or the reason is told", _TIFW_Retention)

_TIFW_Compensation() {
	Row(CompensateFn, Words) => _TIFW_Step((&Detail, &Kept) =>
		_ConfigRunPrecommitCompensation(CompensateFn, &Detail, &Kept), Words)
	Row(0, "")
	Row((*) => 1, "")
	for Bad in [5, "no"]
		Row(Bad, "pre-commit compensation callback is not callable")
	Row(_TIOC_Raise.Bind("boom"), "pre-commit compensation raised an error: boom")
	for Answer in [0, 2, "1"]
		Row(((Value, *) => Value).Bind(Answer),
			"pre-commit compensation was refused or returned a malformed status")
}
Test("io failure words: an undone preparation is silent, a failed one is told", _TIFW_Compensation)

; Only an undo or a recovery handle nobody can call leaves the state in doubt:
; the other callbacks are refused before anything happened.
_TIFW_PlanShape() {
	Names := ["live-publication", "finalization", "pre-commit compensation", "post-commit cleanup",
		"recovery retention"]
	for Index, Name in Names {
		Fns := [0, 0, 0, 0, 0], Fns[Index] := "no"
		_TIFW_Step(_TIFW_ValidateShape.Bind(Fns, 0), Name . " callback is not callable",
			Index != 3 && Index != 5)
	}
	_TIFW_Step(_TIFW_ValidateShape.Bind([0, 0, 0, 0, 0], 0), "")
	_TIFW_Step(_TIFW_ValidateShape.Bind([0, 0, 0, 0, 0], []), "")
	for Bad in ["no", 5, Map()]
		_TIFW_Step(_TIFW_ValidateShape.Bind([0, 0, 0, 0, 0], Bad), "durable rollback updates must be an Array")
	_TIFW_Step(_TIFW_ValidateShape.Bind([1, "no", 0, 0, 0], 0),
		"live-publication callback is not callable; finalization callback is not callable", true)
}
_TIFW_ValidateShape(Fns, Rollback, &Detail, &Kept) {
	return _ConfigValidateCommitCallbacks(Fns[1], Fns[2], Fns[3], Fns[4], Fns[5], Rollback, &Detail, &Kept)
}
Test("io failure words: each malformed part of a plan is named", _TIFW_PlanShape)





; ========================================
; ========================================
; ======= 3/ Session and reporting =======
; ========================================
; ========================================

_TIFW_PartialSession(Path) {
	for Earlier in ["", "earlier"] {
		Detail := Earlier, Kept := true
		_ConfigDescribeSessionPartial(Path, &Detail, &Kept)
		AssertEqual((Earlier == "" ? "" : "earlier; ") . _TIFW_PartialWords(), Detail)
		AssertEqual(0, Kept)
	}
	Notices := []
	Log := _TIFW_Logged(() => _ConfigReportPathPersistenceFailure(Path, "the case",
		(Message, *) => Notices.Push(Message)))
	AssertContains(Log, "Could not persist the case: " . _TIFW_PartialWords() . ".")
	AssertEqual(t("onboarding.error.write_failed"), Notices[1], "not « it has been reverted »")
}
Test("io failure words: an unconfirmed earlier write is told with the next failure",
	_TIFW_Partial.Bind(_TIFW_PartialSession))

_TIFW_BareReports() {
	Notices := [], Notify := (Message, *) => Notices.Push(Message)
	Path := TestLongTemp() . "\io_words_bare.toml"
	for Report in [_ConfigReportPathPersistenceFailure.Bind(Path, "the case", Notify),
			ConfigReportPersistenceFailure.Bind("the case", Notify)] {
		Call := Report
		Log := _TIFW_Logged(() => AssertEqual(0, Call.Call()))
		AssertContains(Log, "Could not persist the case; live state was left unchanged.")
		AssertEqual(t("dialog.bulk_toggle.save_failed"), Notices.Pop())
	}
	Log := _TIFW_Logged(() => ConfigReportPersistenceFailure("the case", Notify, "", false))
	AssertContains(Log, "Could not fully persist the case.")
	AssertEqual(t("onboarding.error.write_failed"), Notices.Pop())
	Log := _TIFW_Logged(() => AssertEqual(0, ConfigReportPersistenceFailure("the case", _TIOC_Raise.Bind("no tray"))))
	AssertContains(Log, "Could not present the persistence failure notification: no tray.")
}
Test("io failure words: a failure without a detail says the state is as it was", _TIFW_BareReports)

; Shown through the driver's own notifier, whose desktop is replaced.
_TIFW_Desktop(Body) {
	global _NotifierDisplaySink
	Saved := _NotifierDisplaySink, Shown := []
	NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push([Message, Title, Flag]), 1))
	try Body.Call(Shown)
	finally _NotifierDisplaySink := Saved
}

_TIFW_AssertShown(Shown, Key, Level) {
	AssertEqual(1, Shown.Length, "one notice reaches the desktop")
	AssertEqual(t(Key), Shown[1][1])
	AssertEqual(t("paths_editor.save_failed_title"), Shown[1][2])
	AssertEqual(_NotifierKindToFlag(Level), Shown[1][3] & ~NOTIFIER_MUTE_FLAG)
	Shown.Pop()
}

; Boots a configuration this build must not write, then runs Body(status, shown).
_TIFW_ReadOnlyBoot(Version, Body) {
	global ConfigurationFile
	Dir := _CMG_NewDir()
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	try {
		ConfigurationFile := Dir . "\config.toml"
		AssertTrue(FSWriteDurable(ConfigurationFile, "[_meta]`nschema_version = " . Version . "`n"))
		Status := ConfigMigrateBoot(ConfigurationFile)["status"]
		_TIFW_Desktop(Body.Bind(Status))
	} finally {
		ConfigurationFile := IsSet(Saved) ? Saved : unset
		DirDelete(Dir, true)
	}
}

_TIFW_OlderFile(Status, Shown) {
	AssertEqual("unsupported", Status)
	Log := _TIFW_Logged(() => AssertEqual(1, ConfigNotifyOlderSchemaAtBoot()))
	AssertContains(Log, "The startup configuration is too old for this build to migrate: "
		. "it is left untouched and this session is read-only.")
	_TIFW_AssertShown(Shown, "config.read_only.older_schema", "warning")
	Seen := []
	AssertEqual(1, ConfigNotifyOlderSchemaAtBoot((Message, Options) => Seen.Push(Options)))
	AssertEqual(t("paths_editor.save_failed_title"), Seen[1]["title"])
	AssertEqual("warning", Seen[1]["level"])
	AssertEqual(0, Shown.Length)
	Log := _TIFW_Logged(() => ConfigReportPersistenceFailure("the case"))
	AssertContains(Log, "Could not persist the case: the startup configuration is too old "
		. "for this build to migrate; it was left untouched.")
	_TIFW_AssertShown(Shown, "config.read_only.older_schema", "error")
}
Test("io failure words: a configuration too old to migrate is announced and named",
	_TIFW_ReadOnlyBoot.Bind(16, _TIFW_OlderFile))

_TIFW_NewerFile(Status, Shown) {
	AssertEqual("newer", Status)
	AssertEqual(0, ConfigNotifyOlderSchemaAtBoot(), "a newer file is not announced as an old one")
	AssertEqual(0, Shown.Length)
	Log := _TIFW_Logged(() => ConfigReportPersistenceFailure("the case"))
	AssertContains(Log, "Could not persist the case: the startup configuration uses a newer schema; "
		. "update " . Identifiers.ProductNames.ByName["app"] . " and reload before changing settings.")
	_TIFW_AssertShown(Shown, "config.read_only.newer_schema", "error")
}
Test("io failure words: a configuration saved by a newer build is named",
	_TIFW_ReadOnlyBoot.Bind(ConfigMigrateCurrentVersion() + 1, _TIFW_NewerFile))





; ==================================
; ==================================
; ======= 4/ Durable outcome =======
; ==================================
; ==================================

; A path that names a folder can be opened by no reader: its state is unknown.
_TIFW_OutcomeStart() {
	AssertEqual(0, _ConfigDurableWriteStart(0, TestLongTemp()), "nothing is read for nobody")
	Outcome := Map()
	AssertEqual("absent", _ConfigDurableWriteStart(Outcome, TestLongTemp() . "\io_words_absent.toml")["status"])
	AssertEqual("unknown", Outcome["status"], "until the writer answers, nothing is known")
	AssertEqual(1, Outcome.Count)
}
Test("io failure words: an outcome is unknown until the writer answers", _TIFW_OutcomeStart)

_TIFW_OutcomeEnd() {
	Folder := TestLongTemp(), File := _TIOC_File()
	Unreadable := FSReadWithStatus(Folder)
	AssertEqual("error", Unreadable["status"], "the fixture needs a source nobody can read")
	for Row in [["no snapshot", Folder, 0], ["an unreadable source", Folder, Unreadable],
			["a snapshot that lost its content", File, Map("status", "ok")]] {
		Outcome := Map()
		_ConfigDurableWriteEnd(Outcome, Row[2], Row[3], false)
		AssertEqual("unknown", Outcome["status"], Row[1] . " proves no clean refusal")
	}
	FileDelete(File)
}
Test("io failure words: only a proven unchanged file is a clean refusal", _TIFW_OutcomeEnd)
