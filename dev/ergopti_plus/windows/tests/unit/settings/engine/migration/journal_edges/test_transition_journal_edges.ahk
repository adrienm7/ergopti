; tests/unit/settings/engine/migration/journal_edges/test_transition_journal_edges.ahk

; ==============================================================================
; MODULE: Config Transition Journal Edges
; DESCRIPTION:
; What the journal answers at its corners: named refusals, frames it never
; publishes, foreign bytes it never installs and files it leaves alone.
; ==============================================================================

#Requires AutoHotkey v2.0

; A record of one rewritten target, in the prepared phase.
_MJT_Record(Path := "D:\config\config.toml") {
	global CONFIG_TRANSITION_WAL_VERSION, CONFIG_TRANSITION_PHASE_PREPARED
	return Map("version", CONFIG_TRANSITION_WAL_VERSION, "phase", CONFIG_TRANSITION_PHASE_PREPARED,
		"tx_id", "mjt", "locator", _TJF_Locator(), "targets", [Map("path", Path,
		"old_present", 1, "old_hash", _CTT_Hash("old"), "new_present", 1, "new_hash", _CTT_Hash("new"))])
}

; A store seeded and prepared, ready to apply.
_MJT_Prepared() {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	AssertEqual("prepared", _TJF_Prepare(_CTT_Port(Store))["kind"])
	return Store
}

; How many calls of Method named Path in the store's log.
_MJT_Calls(Store, Method, Path) {
	Count := 0
	for Call in Store["calls"] {
		if Call["method"] == Method && (Call.Has("path") ? Call["path"] : Call["destination"]) == Path
			Count += 1
	}
	return Count
}





; ================================
; ================================
; ======= 1/ Typed answers =======
; ================================
; ================================

_MJT_AnswersWithoutARecordCarryFalse() {
	Result := ConfigTransitionInspect(_TJF_Locator(), _CTT_Port(_CTT_NewStore()))
	AssertEqual("absent", Result["kind"])
	AssertEqual(0, Result["record"], "no journal, no record")
}
Test("config journal answers: a result without a journal carries no record (journal-no-record)",
	_MJT_AnswersWithoutARecordCarryFalse)

_MJT_ThrowingAdaptersAreNamed() {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, "write_create_durable", "", _TJF_Throw)
	AssertContains(_TJF_Prepare(Port)["detail"], "Filesystem operation 'write_create_durable' threw: ")
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, "hash", "", _TJF_Throw)
	AssertContains(_TJF_Prepare(Port)["detail"], "Hash adapter threw: ")
}
Test("config journal answers: a throwing adapter is named in the detail (journal-throw-detail)",
	_MJT_ThrowingAdaptersAreNamed)

_MJT_IncompletePortIsNamed() {
	Result := ConfigTransitionInspect(_TJF_Locator(), Map())
	AssertEqual("fatal/invalid_arguments", Result["status"] . "/" . Result["kind"],
		"an incomplete port is a caller error, not a retry")
	Result := ConfigTransitionPrepare(_TJF_Locator(), [], Map(), "not a tx id")
	AssertEqual("invalid_arguments", Result["kind"], "the port is judged before anything else")
}
Test("config journal answers: an incomplete port is fatal (journal-inspect-port)",
	_MJT_IncompletePortIsNamed)

_MJT_OnlyAPhaseNameIsAPhase() {
	for Phase in [Map(), [], 1]
		AssertFalse(_ConfigTransitionPhaseIsValid(Phase))
}
Test("config journal answers: a phase that is no string is refused (journal-phase-type)",
	_MJT_OnlyAPhaseNameIsAPhase)

_MJT_ParserFailureIsQuarantined() {
	Store := _MJT_Prepared()
	Broken(*) {
		throw Error("parser broke")
	}
	_ConfigTransitionParse.DefineProp("Call", {Call: Broken})
	try Result := ConfigTransitionInspect(_TJF_Locator(), _CTT_Port(Store))
	finally _ConfigTransitionParse.DeleteProp("Call")
	AssertEqual("quarantine/wal_malformed", Result["status"] . "/" . Result["kind"])
	AssertContains(Result["detail"], "raised during strict validation: parser broke")
}
Test("config journal answers: a journal the parser cannot judge is quarantined with the cause (journal-parse-raise)",
	_MJT_ParserFailureIsQuarantined)

_MJT_AbsentSnapshotHasNoDetail() {
	Result := _ConfigTransitionReadSnapshot(_CTT_Port(_CTT_NewStore()), _TJF_Path("none"))
	AssertEqual("snapshot", Result["kind"])
	AssertEqual("", Result["detail"])
}
Test("config journal answers: an absent file is a plain snapshot (journal-absent-snapshot)",
	_MJT_AbsentSnapshotHasNoDetail)





; =======================================
; =======================================
; ======= 2/ Artifact publication =======
; =======================================
; =======================================

_MJT_PublicationNamesItsOutcome() {
	Store := _CTT_NewStore()
	Target := _TJF_Path("artifact")
	Result := _ConfigTransitionPublishCreate(_CTT_Port(Store), Target, "bytes", _CTT_Hash("bytes"))
	AssertEqual("ok/artifact_published", Result["status"] . "/" . Result["kind"])
	Missing := _ConfigTransitionReadArtifact(_CTT_Port(Store), _TJF_Path("lost"), _CTT_Hash("bytes"))
	AssertEqual("fatal/artifact_hash_conflict", Missing["status"] . "/" . Missing["kind"])
}
Test("config journal artifacts: a publication and a missing artifact are named (journal-artifact-kinds)",
	_MJT_PublicationNamesItsOutcome)

_MJT_RacedTempWithOtherBytesIsACollision() {
	Store := _CTT_NewStore()
	Target := _TJF_Path("artifact")
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, "write_create_durable", "", _TJF_Plant.Bind(Store, Target . ".tmp", "foreign"))
	Result := _ConfigTransitionPublishCreate(Port, Target, "bytes", _CTT_Hash("bytes"))
	AssertEqual("artifact_hash_conflict", Result["kind"])
	AssertContains(Result["detail"], "collided at", "the foreign temporary file is reported as a collision")
	AssertEqual("foreign", _CTT_GetFile(Store, Target . ".tmp"))
}
Test("config journal artifacts: a temporary name taken by other bytes is a collision (journal-temp-race)",
	_MJT_RacedTempWithOtherBytesIsACollision)

_MJT_ForeignPublishFileNeverReplacesTheTarget() {
	Store := _MJT_Prepared()
	Publish := _ConfigTransitionArtifactPaths(_TJF_Path("rewrite"), "tjf")["publish_new"]
	_CTT_SetFile(Store, Publish, "foreign")
	Record := ConfigTransitionInspect(_TJF_Locator(), _CTT_Port(Store))["record"]
	Result := _ConfigTransitionReplaceTarget(_CTT_Port(Store), Record["targets"][1], Record, "new", "rewrite-new")
	AssertEqual("artifact_hash_conflict", Result["kind"])
	AssertEqual("rewrite-old", _CTT_GetFile(Store, _TJF_Path("rewrite")), "the settings keep their bytes")
}
Test("config journal artifacts: unknown publish bytes never replace a settings file (journal-foreign-publish)",
	_MJT_ForeignPublishFileNeverReplacesTheTarget)

_MJT_PublishFilesAreNamedByTheirSide() {
	Paths := _ConfigTransitionArtifactPaths("D:\c\a.toml", "tx")
	global CONFIG_TRANSITION_ARTIFACT_TAG
	Base := "D:\c\a.toml" . CONFIG_TRANSITION_ARTIFACT_TAG . "tx"
	AssertEqual(Base . ".publish-old", Paths["publish_old"])
	AssertEqual(Base . ".publish-new", Paths["publish_new"])
}
Test("config journal artifacts: the staging files say which side they publish (journal-publish-names)",
	_MJT_PublishFilesAreNamedByTheirSide)





; =================================
; =================================
; ======= 3/ Journal frames =======
; =================================
; =================================

_MJT_UnserializableRecordIsNeverPublished() {
	for Publish in [_ConfigTransitionPublishWalCreate, _ConfigTransitionPublishWalReplace] {
		Store := _CTT_NewStore()
		Record := _MJT_Record()
		Record["phase"] := "guessed"
		Result := Publish.Call(_CTT_Port(Store), _TJF_Locator(), Record)
		AssertEqual("fatal/wal_schema_invalid", Result["status"] . "/" . Result["kind"])
		AssertEqual(0, Store["mutation_count"], "nothing is written")
	}
}
Test("config journal frames: a record that cannot be serialized writes nothing (journal-bad-record)",
	_MJT_UnserializableRecordIsNeverPublished)

_MJT_PhaseFrameHashRefusalIsARetry() {
	for Publish in [_ConfigTransitionPublishWalCreate, _ConfigTransitionPublishWalReplace] {
		Port := _CTT_Port(_CTT_NewStore())
		_TJF_Arm(Port, "hash", "", _TJF_Zero)
		Result := Publish.Call(Port, _TJF_Locator(), _MJT_Record())
		AssertEqual("retry/hash_refused", Result["status"] . "/" . Result["kind"])
	}
}
Test("config journal frames: a refused frame hash is a retry (journal-phase-hash)",
	_MJT_PhaseFrameHashRefusalIsARetry)

_MJT_PhaseStageIsReadBounded() {
	Store := _CTT_NewStore()
	_CTT_SetFile(Store, ConfigTransitionWalPath(_TJF_Locator()), "older frame")
	Record := _MJT_Record()
	Result := _ConfigTransitionPublishWalReplace(_CTT_Port(Store), _TJF_Locator(), Record)
	AssertEqual("wal_phase_published", Result["kind"])
	Stage := _ConfigTransitionWalStagePath(ConfigTransitionWalPath(_TJF_Locator()), "mjt", Record["phase"])
	for Path in [Stage, Stage . ".tmp"]
		AssertEqual(_MJT_Calls(Store, "read", Path), _MJT_Calls(Store, "read_bounded", Path),
			"a journal frame is only ever read within its size budget: " . Path)
}
Test("config journal frames: a staged phase frame is read within the budget (journal-stage-bounded)",
	_MJT_PhaseStageIsReadBounded)

_MJT_CleanupRefusesAnUnserializableRecord() {
	Record := _MJT_Record()
	Record["phase"] := "guessed"
	Result := _ConfigTransitionPreflightOwnedNamespace(_TJF_Locator(), Record, _CTT_Port(_CTT_NewStore()))
	AssertEqual("fatal/wal_schema_invalid", Result["status"] . "/" . Result["kind"])
}
Test("config journal frames: cleanup of a record it cannot frame is fatal (journal-cleanup-record)",
	_MJT_CleanupRefusesAnUnserializableRecord)





; ==============================
; ==============================
; ======= 4/ Realization =======
; ==============================
; ==============================

_MJT_TargetSettledMeanwhileIsNotRewritten() {
	Store := _MJT_Prepared()
	Born := _TJF_Path("born")
	Settle(Point) {
		if Point == "target:new:1"
			_CTT_SetFile(Store, Born, "born-new")
	}
	Result := ConfigTransitionApply(_TJF_Locator(), _CTT_Port(Store), Settle)
	AssertEqual("committed_new", Result["kind"])
	AssertEqual(0, _MJT_Calls(Store, "move_replace", Born), "a file already at its new bytes is left alone")
	AssertEqual("new", _TJF_Side(Store))
}
Test("config journal apply: a file that reached its new bytes is not rewritten (journal-already-new)",
	_MJT_TargetSettledMeanwhileIsNotRewritten)

_MJT_LateChangeFailsTheFinalVerification() {
	Store := _MJT_Prepared()
	Spoil(Point) {
		if Point == "target:new:4"
			_CTT_SetFile(Store, _TJF_Path("rewrite"), "foreign")
	}
	Result := ConfigTransitionApply(_TJF_Locator(), _CTT_Port(Store), Spoil)
	AssertEqual("fatal/target_hash_conflict", Result["status"] . "/" . Result["kind"])
}
Test("config journal apply: a file changed before the commit fails the whole apply (journal-late-change)",
	_MJT_LateChangeFailsTheFinalVerification)

_MJT_RealizedSideAnswersCleanly() {
	Store := _MJT_Prepared()
	Record := ConfigTransitionInspect(_TJF_Locator(), _CTT_Port(Store))["record"]
	Result := _ConfigTransitionExecuteRealizePlan(Record, _CTT_Port(Store), "new", [], 0)
	AssertEqual("ok/realized_new", Result["status"] . "/" . Result["kind"])
	AssertEqual("", Result["detail"])
}
Test("config journal apply: a realized side carries no diagnostic (journal-realized)",
	_MJT_RealizedSideAnswersCleanly)
