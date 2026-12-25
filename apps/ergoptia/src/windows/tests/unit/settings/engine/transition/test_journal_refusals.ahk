; tests/unit/settings/engine/transition/test_journal_refusals.ahk

; ==============================================================================
; MODULE: Config Transition Named Refusals
; DESCRIPTION:
; Each broken filesystem step answers its own reason and retry or fatal status,
; so the caller knows whether another try can help.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Prepare =======
; ==========================
; ==========================

_TJR_Check(Result, Status, Kind, Label := "") {
	AssertEqual(Kind, Result["kind"], Label)
	AssertEqual(Status, Result["status"], Kind)
}

_TJR_PrepareWith(Method, Match, Fault, Status, Kind, Nth := 1) {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, Method, Match, Fault, Nth)
	_TJR_Check(_TJF_Prepare(Port), Status, Kind, Method . " " . Match)
	AssertEqual("old", _TJF_Side(Store), Kind)
	return Store
}

_TJR_PrepareReasons() {
	Path := _TJF_Path("rewrite")
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	Stage := _ConfigTransitionWalStagePath(Wal, "tjf", "prepared")
	Old := _ConfigTransitionArtifactPaths(Path, "tjf")["old"]
	_TJR_PrepareWith("exists", Wal, _TJF_No, "retry", "wal_probe_failed")
	_TJR_PrepareWith("exists", Path, _TJF_No, "retry", "existence_unreadable")
	_TJR_PrepareWith("read", Path, _TJF_Zero, "retry", "content_unreadable")
	_TJR_PrepareWith("read", Path, _TJF_Throw, "retry", "content_unreadable")
	_TJR_PrepareWith("hash", "rewrite-old", _TJF_Zero, "retry", "hash_refused")
	_TJR_PrepareWith("hash", "rewrite-new", _TJF_Zero, "retry", "hash_refused")
	_TJR_PrepareWith("hash", "rewrite-new", _TJF_Throw, "retry", "hash_refused")
	_TJR_PrepareWith("exists", Stage, _TJF_No, "retry", "namespace_probe_failed")
	_TJR_PrepareWith("write_create_durable", Stage . ".tmp", _TJF_Zero,
		"retry", "artifact_write_failed")
	_TJR_PrepareWith("move_create", Stage, _TJF_Zero, "retry", "artifact_publish_failed")
	_TJR_PrepareWith("move_create", Wal, _TJF_Zero, "retry", "wal_publish_failed")
	_TJR_PrepareWith("read_bounded", Wal, _TJF_Zero,
		"retry", "wal_unreadable_after_publish")
	_TJR_PrepareWith("move_create", Old, _TJF_Zero, "retry", "artifact_publish_failed")
}
Test("config journal refusals: each broken prepare step names itself (journal-prepare-reasons)",
	_TJR_PrepareReasons)

_TJR_Collisions() {
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	Stage := _ConfigTransitionWalStagePath(Wal, "tjf", "prepared")
	Old := _ConfigTransitionArtifactPaths(_TJF_Path("rewrite"), "tjf")["old"]
	for Collision in [[Wal, "garbage", "quarantine", "wal_malformed"],
		[Stage, "foreign", "fatal", "artifact_conflict"],
		[Old, "foreign", "fatal", "artifact_conflict"]] {
		Store := _CTT_NewStore()
		_TJF_Seed(Store)
		Port := _CTT_Port(Store)
		_TJF_Arm(Port, "move_create", Collision[1],
			_TJF_Plant.Bind(Store, Collision[1], Collision[2]))
		_TJR_Check(_TJF_Prepare(Port), Collision[3], Collision[4], Collision[1])
		AssertEqual(Collision[2], _CTT_GetFile(Store, Collision[1]), "foreign bytes stay")
		AssertEqual("old", _TJF_Side(Store))
	}
	; A competing valid journal of another run holds the files
	Other := _CTT_NewStore()
	_TJF_Seed(Other)
	ConfigTransitionPrepare(_TJF_Locator(), _TJF_Specs(), _CTT_Port(Other), "other")
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, "move_create", Wal,
		_TJF_Plant.Bind(Store, Wal, _CTT_GetFile(Other, Wal)))
	_TJR_Check(_TJF_Prepare(Port), "fatal", "active_transition")
	AssertEqual(_CTT_GetFile(Other, Wal), _CTT_GetFile(Store, Wal))
}
Test("config journal refusals: a name taken during publication is never replaced (journal-collision)",
	_TJR_Collisions)

_TJR_LyingPublication() {
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	Old := _ConfigTransitionArtifactPaths(_TJF_Path("rewrite"), "tjf")["old"]
	for Match in [Wal, Old] {
		Store := _CTT_NewStore()
		_TJF_Seed(Store)
		Port := _CTT_Port(Store)
		_TJF_Arm(Port, "move_create", Match, _TJF_LieFailed)
		_TJR_Check(_TJF_Prepare(Port), "ok", "prepared", Match)
	}
	_TJR_Corrupt("move_create", Wal, Wal, "fatal", "wal_publish_conflict")
	_TJR_Corrupt("move_create", Old, Old, "fatal", "artifact_hash_conflict")
	_TJR_Corrupt("write_create_durable", Old . ".tmp", Old . ".tmp",
		"fatal", "artifact_hash_conflict")
}

_TJR_Corrupt(Method, Match, Victim, Status, Kind) {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, Method, Match, _TJF_ThenCorrupt.Bind(Store, Victim))
	_TJR_Check(_TJF_Prepare(Port), Status, Kind, Match)
	AssertEqual("old", _TJF_Side(Store))
}
Test("config journal refusals: published bytes are read back and verified (journal-readback)",
	_TJR_LyingPublication)





; ========================
; ========================
; ======= 2/ Apply =======
; ========================
; ========================

_TJR_Prepared() {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	AssertEqual("prepared", _TJF_Prepare(_CTT_Port(Store))["kind"])
	return Store
}

_TJR_ApplyWith(Method, Match, Fault, Status, Kind, Nth := 1) {
	Store := _TJR_Prepared()
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, Method, Match, Fault, Nth)
	_TJR_Check(ConfigTransitionApply(_TJF_Locator(), Port), Status, Kind,
		Method . " " . Match)
	_TJF_AssertSettled(Store, "old", Kind)
}

_TJR_ApplyReasons() {
	AssertEqual("committed_new", ConfigTransitionApply(_TJF_Locator(),
		_CTT_Port(_TJR_Prepared()))["kind"], "the undamaged baseline commits")
	Path := _TJF_Path("rewrite"), Gone := _TJF_Path("gone")
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	Stage := _ConfigTransitionWalStagePath(Wal, "tjf", "applying")
	Publish := _ConfigTransitionArtifactPaths(Path, "tjf")["publish_new"]
	_TJR_ApplyWith("exists", Stage, _TJF_No, "retry", "existence_unreadable")
	_TJR_ApplyWith("exists", Stage, _TJF_No, "retry", "wal_stage_probe_failed", 2)
	_TJR_ApplyWith("move_replace", Wal, _TJF_Zero, "retry", "wal_phase_publish_failed")
	_TJR_ApplyWith("read_bounded", Wal, _TJF_Zero, "retry", "wal_cleanup_unreadable", 2)
	_TJR_ApplyWith("read_bounded", Wal, _TJF_Zero, "retry", "wal_phase_unreadable", 3)
	_TJR_ApplyWith("exists", Publish, _TJF_No, "retry", "publish_probe_failed", 2)
	_TJR_ApplyWith("move_replace", Path, _TJF_Zero, "retry", "target_replace_failed")
	_TJR_ApplyWith("delete", Gone, _TJF_Zero, "retry", "target_delete_failed")
	_TJR_ApplyWith("delete", Gone, _TJF_LieDone, "fatal", "target_hash_conflict")
}
Test("config journal refusals: each broken apply step names itself (journal-apply-reasons)",
	_TJR_ApplyReasons)

_TJR_ApplyReadBack() {
	Path := _TJF_Path("rewrite")
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	for Case_ in [["move_replace", Wal, Wal, "wal_phase_conflict"],
		["move_replace", Path, Path, "target_hash_conflict"]] {
		Store := _TJR_Prepared()
		Port := _CTT_Port(Store)
		_TJF_Arm(Port, Case_[1], Case_[2], _TJF_ThenCorrupt.Bind(Store, Case_[3]))
		_TJR_Check(ConfigTransitionApply(_TJF_Locator(), Port), "fatal", Case_[4])
		AssertEqual("corrupted", _CTT_GetFile(Store, Case_[3]))
	}
	; A file the user edits after the preflight is never overwritten
	Store := _TJR_Prepared()
	Port := _CTT_Port(Store)
	Born := _TJF_Path("born")
	_TJF_Arm(Port, "move_replace", Path, _TJF_ThenCorrupt.Bind(Store, Born))
	_TJR_Check(ConfigTransitionApply(_TJF_Locator(), Port), "fatal", "target_conflict")
	AssertEqual("corrupted", _CTT_GetFile(Store, Born))
	AssertEqual("gone-old", _CTT_GetFile(Store, _TJF_Path("gone")))
}
Test("config journal refusals: apply verifies what it published (journal-apply-readback)",
	_TJR_ApplyReadBack)

_TJR_ResumesPublishedImages() {
	Path := _TJF_Path("rewrite")
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	Publish := _ConfigTransitionArtifactPaths(Path, "tjf")["publish_new"]
	Stage := _ConfigTransitionWalStagePath(Wal, "tjf", "applying")
	Store := _TJR_Prepared()
	_CTT_SetFile(Store, Publish, "rewrite-new")
	_CTT_SetFile(Store, Stage, StrReplace(_CTT_GetFile(Store, Wal),
		"phase=prepared", "phase=applying"))
	_TJR_Check(ConfigTransitionApply(_TJF_Locator(), _CTT_Port(Store)),
		"ok", "committed_new")
	AssertEqual("new", _TJF_Side(Store))
}
Test("config journal refusals: verified leftovers of a lost run are reused (journal-resume)",
	_TJR_ResumesPublishedImages)





; ===========================
; ===========================
; ======= 3/ Recovery =======
; ===========================
; ===========================

_TJR_RecoverWith(Point, Method, Match, Fault, Status, Kind, Nth := 1) {
	Store := _TJF_Interrupted(Point)
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, Method, Match, Fault, Nth)
	_TJR_Check(ConfigTransitionRecover(_TJF_Locator(), Port), Status, Kind,
		Method . " " . Match)
	AssertTrue(_CTT_GetFile(Store, ConfigTransitionWalPath(_TJF_Locator())) is String,
		Kind . " keeps the journal")
}

_TJR_RecoveryReasons() {
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	Old := _ConfigTransitionArtifactPaths(_TJF_Path("rewrite"), "tjf")["old"]
	Stage := _ConfigTransitionWalStagePath(Wal, "tjf", "committed_new")
	Point := "phase:committed_new"
	_TJR_RecoverWith(Point, "read", Old, _TJF_Zero, "retry", "content_unreadable")
	_TJR_RecoverWith(Point, "hash", "rewrite-old", _TJF_Zero, "retry", "hash_refused")
	_TJR_RecoverWith(Point, "delete", Old, _TJF_Zero, "retry", "artifact_cleanup_failed")
	_TJR_RecoverWith(Point, "delete", Wal, _TJF_Zero, "retry", "wal_cleanup_failed")
	_TJR_RecoverWith(Point, "read_bounded", Wal, _TJF_Zero,
		"retry", "wal_cleanup_unreadable", 2)
	Store := _TJF_Interrupted(Point)
	_CTT_SetFile(Store, Stage, "half a frame")
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, "read_bounded", Stage, _TJF_Zero)
	_TJR_Check(ConfigTransitionRecover(_TJF_Locator(), Port),
		"fatal", "cleanup_hash_conflict")
	AssertEqual("half a frame", _CTT_GetFile(Store, Stage))
}
Test("config journal refusals: each broken recovery step names itself (journal-recovery-reasons)",
	_TJR_RecoveryReasons)

_TJR_ChangedJournal() {
	Wal := ConfigTransitionWalPath(_TJF_Locator())
	Store := _TJF_Interrupted("phase:committed_new")
	Frame := StrReplace(_CTT_GetFile(Store, Wal), "phase=committed_new", "phase=applying")
	Port := _CTT_Port(Store)
	_TJF_Arm(Port, "read_bounded", Wal, _TJR_Return.Bind(Frame), 2)
	_TJR_Check(ConfigTransitionRecover(_TJF_Locator(), Port),
		"fatal", "wal_cleanup_conflict")
	AssertTrue(_CTT_GetFile(Store, Wal) is String)
}

_TJR_Return(Value, Base, Args*) {
	return Value
}
Test("config journal refusals: a journal changed under recovery stops it (journal-swapped)",
	_TJR_ChangedJournal)

_TJR_StuckTemp() {
	Temp := _ConfigTransitionArtifactPaths(_TJF_Path("rewrite"), "tjf")["new"] . ".tmp"
	for Case_ in [[_TJF_Zero, "retry"], [_TJF_LieDone, "retry"]] {
		Store := _TJR_Prepared()
		_CTT_SetFile(Store, Temp, "torn")
		Port := _CTT_Port(Store)
		_TJF_Arm(Port, "delete", Temp, Case_[1])
		_TJR_Check(ConfigTransitionRecover(_TJF_Locator(), Port),
			Case_[2], "temp_discard_failed")
		AssertEqual("torn", _CTT_GetFile(Store, Temp))
		_TJF_AssertSettled(Store, "old", "torn temp")
		AssertFalse(_CTT_GetFile(Store, Temp) is String)
	}
	for Preflight in [0, Map(), Map("discard", "x")]
		_TJR_Check(_ConfigTransitionDiscardInterruptedTemps(Preflight, Map(), false),
			"fatal", "discard_schema_invalid")
}
Test("config journal refusals: a torn temp that will not go is reported (journal-temp)",
	_TJR_StuckTemp)
