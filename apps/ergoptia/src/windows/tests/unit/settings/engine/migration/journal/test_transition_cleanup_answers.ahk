; tests/unit/settings/engine/migration/journal/test_transition_cleanup_answers.ahk

; ==============================================================================
; MODULE: Config Transition Recovery and Cleanup Answers
; DESCRIPTION:
; Which files a journal owns, what its cleanup refuses to touch, and what a
; recovery answers when one of its steps fails.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Owned files =======
; ==============================
; ==============================

_TCA_OwnedFiles() {
	Fix := _TRZ_Setup()
	Result := _ConfigTransitionBuildOwnedEntries(_TJF_Locator(), Fix.record, Fix.port)
	_TRZ_Is("ok|cleanup_entries|", Result)
	Seen := []
	for Entry in Result["entries"]
		Seen.Push(Entry["path"] . " " . Entry["allowed"] . Entry["bounded"] . Entry["disposable"])
	; Flags: the file may exist, it is a bounded journal frame, a torn copy may go
	Wanted := []
	for Phase in ["prepared", "applying", "committed_new", "committed_old"]
		Wanted.Push(_TWA_Stage(Phase, "tjf") . ".tmp 111", _TWA_Stage(Phase, "tjf") . " 110")
	for Row in [[_TJF_Path("rewrite"), 1, 1], [_TJF_Path("born"), 0, 1],
		[_TJF_Path("gone"), 1, 0], [_TJF_Locator(), 1, 1]] {
		for SideIndex, Side in ["old", "new"] {
			for Name in [Side, "publish-" . Side] {
				File := Row[1] . ".ergopti-transition-tjf." . Name, Kept := Row[SideIndex + 1]
				Wanted.Push(File . ".tmp " . Kept . "0" . Kept, File . " " . Kept . "00")
			}
		}
	}
	AssertEqual(Wanted.Length, Seen.Length)
	for Index, Line in Wanted
		AssertEqual(Line, Seen[Index])
}
Test("config journal cleanup: a journal owns exactly these files (journal-owned-files)",
	_TCA_OwnedFiles)

_TCA_UnframedRecord() {
	Record := _TWA_Frameless(), Port := _CTT_Port(_CTT_NewStore())
	Wanted := "fatal|wal_schema_invalid|A cleanup phase frame could not be serialized."
	for Judge in [_ConfigTransitionBuildOwnedEntries, _ConfigTransitionPreflightOwnedNamespace,
		_ConfigTransitionCleanup] {
		Result := Judge(_TJF_Locator(), Record, Port)
		AssertEqual(Wanted, _TCV_Say(Result))
		AssertEqual("not an id", Result["record"]["tx_id"])
	}
	; Only the phase is wrong, so the frames of the legal phases still build
	Record := _MJT_Record()
	Record["phase"] := "guessed"
	Result := _ConfigTransitionPreflightOwnedNamespace(_TJF_Locator(), Record, Port)
	AssertEqual("fatal|wal_schema_invalid|", _TCV_Say(Result))
	Port := _CTT_Port(_CTT_NewStore())
	_TJF_Arm(Port, "hash", "", _TJF_Zero)
	Result := _ConfigTransitionBuildOwnedEntries(_TJF_Locator(), _MJT_Record(), Port)
	AssertEqual("retry|hash_refused|Hash adapter did not return canonical SHA-256.", _TCV_Say(Result))
	AssertEqual("mjt", Result["record"]["tx_id"])
}
Test("config journal cleanup: a journal that cannot be framed deletes nothing (journal-unframed)",
	_TCA_UnframedRecord)





; ===================================
; ===================================
; ======= 2/ Cleanup refusals =======
; ===================================
; ===================================

_TCA_PreflightAnswers() {
	Fix := _TRZ_Setup()
	Result := _ConfigTransitionPreflightOwnedNamespace(_TJF_Locator(), Fix.record, Fix.port)
	_TRZ_Is("ok|cleanup_preflight|", Result)
	AssertEqual(40, Result["entries"].Length)
	AssertEqual(0, Result["discard"].Length)
	Stage := _TWA_Stage("prepared", "tjf")
	for Row in [
		[_TRZ_Artifact("born", "old"), "fatal|cleanup_namespace_conflict|Unexpected file occupies an absent-state cleanup name: '"],
		[_TRZ_Artifact("rewrite", "old"), "fatal|cleanup_hash_conflict|Cleanup candidate has an unknown hash: '"]] {
		Fix := _TRZ_Setup()
		_CTT_SetFile(Fix.store, Row[1], "foreign")
		for Judge in [_ConfigTransitionPreflightOwnedNamespace, _ConfigTransitionCleanup]
			_TRZ_Is(Row[2] . Row[1] . "'.", Judge(_TJF_Locator(), Fix.record, Fix.port))
		AssertEqual("foreign", _CTT_GetFile(Fix.store, Row[1]))
	}
	Fix := _TRZ_Setup("read_bounded", Stage, _TJF_Zero)
	_CTT_SetFile(Fix.store, Stage, "foreign")
	_TRZ_Is("fatal|cleanup_hash_conflict|Bounded WAL-stage bytes cannot be validated: '" . Stage . "'.",
		_ConfigTransitionPreflightOwnedNamespace(_TJF_Locator(), Fix.record, Fix.port))
	Fix := _TRZ_Setup()
	_CTT_SetFile(Fix.store, _TWA_Wal(), "changed")
	_TRZ_Is("fatal|wal_cleanup_conflict|The live WAL changed before cleanup could begin.",
		_ConfigTransitionPreflightOwnedNamespace(_TJF_Locator(), Fix.record, Fix.port))
}
Test("config journal cleanup: a foreign file stops the cleanup by name (journal-cleanup-answers)",
	_TCA_PreflightAnswers)

_TCA_Cleaned() {
	Fix := _TRZ_Setup()
	_TRZ_Is("ok|cleaned|", _ConfigTransitionCleanup(_TJF_Locator(), Fix.record, Fix.port))
	AssertEqual(3, Fix.store["files"].Count, "only the three settings files remain")
	AssertEqual("old", _TJF_Side(Fix.store))
}
Test("config journal cleanup: nothing owned by the journal remains (journal-cleaned)",
	_TCA_Cleaned)

_TCA_TornCopies() {
	Temp := _TRZ_Artifact("rewrite", "new") . ".tmp"
	Torn := Map("discard", [Map("path", Temp, "bounded", 0)])
	Fix := _TRZ_Setup()
	_CTT_SetFile(Fix.store, Temp, "torn")
	_TRZ_Is("ok|temps_discarded|", _ConfigTransitionDiscardInterruptedTemps(Torn, Fix.port, Fix.record))
	AssertFalse(_CTT_GetFile(Fix.store, Temp) is String)
	_TRZ_Is("fatal|discard_schema_invalid|",
		_ConfigTransitionDiscardInterruptedTemps(Map(), Fix.port, Fix.record))
	Fix := _TRZ_Setup("exists", Temp, _TJF_No)
	_TRZ_Is(_TCV_Unseen(Temp),
		_ConfigTransitionDiscardInterruptedTemps(Torn, Fix.port, Fix.record), false)
	Fix := _TRZ_Setup("delete", Temp, _TJF_LieDone)
	_CTT_SetFile(Fix.store, Temp, "torn")
	_TRZ_Is("retry|temp_discard_failed|Interrupted private temp remained after deletion: '" . Temp . "'.",
		_ConfigTransitionDiscardInterruptedTemps(Torn, Fix.port, Fix.record))
}
Test("config journal cleanup: a torn copy goes or is reported (journal-torn-answers)",
	_TCA_TornCopies)





; =============================
; =============================
; ======= 3/ Recovering =======
; =============================
; =============================

; Recovers a run lost at Point and lists the seams it reached.
_TCA_Points(Store) {
	Points := [], Said := ""
	Result := ConfigTransitionRecover(_TJF_Locator(), _CTT_Port(Store), _CTT_PauseAt.Bind(Points, ""))
	for Point in Points
		Said .= Point . " "
	return _TCV_Say(Result) . " " . Said
}

_TCA_RecoveryPhases() {
	_TRZ_Is("fatal|invalid_arguments|", ConfigTransitionRecover(_TJF_Locator(), Map()), false)
	AssertEqual("ok|recovered_old| phase:committed_old ", _TCA_Points(_TJR_Prepared()))
	AssertEqual("ok|recovered_new| ", _TCA_Points(_TJF_Interrupted("phase:committed_new")),
		"a committed change is only cleaned up")
	; A recovery lost after it committed the old side is only cleaned up either
	Store := _TJR_Prepared()
	Lost := false
	try ConfigTransitionRecover(_TJF_Locator(), _CTT_Port(Store),
		_CTT_PauseAt.Bind([], "phase:committed_old"))
	catch
		Lost := true
	AssertTrue(Lost)
	AssertEqual("ok|recovered_old| ", _TCA_Points(Store))
	AssertEqual("old", _TJF_Side(Store))
	_TRZ_Is("ok|recovered_old|", ConfigTransitionRecover(_TJF_Locator(), _TRZ_Setup().port))
}
Test("config journal recovery: a committed side is not committed again (journal-recovery-phases)",
	_TCA_RecoveryPhases)

_TCA_RecoveryRefusals() {
	Path := _TJF_Path("rewrite")
	Store := _TJF_Interrupted("target:new:2"), Port := _CTT_Port(Store)
	_TJF_Arm(Port, "move_replace", Path, _TJF_Zero)
	_TRZ_Is("retry|target_replace_failed|" . _TWA_Refused("move_replace"),
		ConfigTransitionRecover(_TJF_Locator(), Port), false)
	; Nothing to restore: the second probe of the file is the final verification
	Fix := _TRZ_Setup("exists", Path, _TJF_No, 2)
	_TRZ_Is(_TCV_Unseen(Path), ConfigTransitionRecover(_TJF_Locator(), Fix.port), false)
	Fix := _TRZ_Setup("move_replace", _TWA_Wal(), _TJF_Zero)
	_TRZ_Is("retry|wal_phase_publish_failed|" . _TWA_Refused("move_replace"),
		ConfigTransitionRecover(_TJF_Locator(), Fix.port), false)
}
Test("config journal recovery: a failed step is answered as it is (journal-recovery-answers)",
	_TCA_RecoveryRefusals)
