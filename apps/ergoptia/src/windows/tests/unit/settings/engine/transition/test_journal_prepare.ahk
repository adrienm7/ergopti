; tests/unit/settings/engine/transition/test_journal_prepare.ahk

; ==============================================================================
; MODULE: Config Transition Prepare and Apply Refusals
; DESCRIPTION:
; The answer of Prepare and Apply to a bad request, a changed target or a bad
; collaborator, each with the guarantee that no settings file changes.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Requests =======
; ===========================
; ===========================

_TJP_Refused(Kind, Specs, TxId := "tjp", Status := "fatal") {
	Store := _CTT_NewStore()
	_CTT_SetFile(Store, "D:\config\a.toml", "old")
	Result := ConfigTransitionPrepare("C:\stable\paths.toml", Specs,
		_CTT_Port(Store), TxId)
	AssertEqual(Kind, Result["kind"])
	AssertEqual(Status, Result["status"], Kind)
	AssertEqual(0, Store["mutation_count"], Kind . " must write nothing")
}

_TJP_Spec(Extra*) {
	Spec := Map("path", "D:\config\a.toml", "new_present", 1, "new_content", "new")
	Loop Extra.Length // 2
		Spec[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
	return Spec
}

_TJP_BadTargets() {
	_TJP_Refused("target_count_invalid", [])
	_TJP_Refused("target_count_invalid", Map())
	Missing := Map("path", "D:\config\a.toml", "new_present", 1, "content", "x")
	Short := Map("path", "D:\config\a.toml", "new_present", 1)
	Five := _TJP_Spec("expected_old", 1, "note", 1)
	for Spec in ["text", Short, Five, Missing, _TJP_Spec("note", 1),
		_TJP_Spec("path", "a.toml"), _TJP_Spec("new_present", "1"),
		_TJP_Spec("new_present", 2), _TJP_Spec("new_content", 5),
		_TJP_Spec("new_present", 0)]
		_TJP_Refused("target_schema_invalid", [Spec])
	_TJP_Refused("target_collision", [_TJP_Spec(), _TJP_Spec()])
	_TJP_Refused("tx_id_invalid", [_TJP_Spec()], "bad id")
}
Test("config journal prepare: a malformed request writes nothing (journal-request)",
	_TJP_BadTargets)

_TJP_ExpectedOld() {
	Hash := _CTT_Hash("old")
	Three := Map("present", 1, "hash", Hash, "note", 1)
	for Expected in ["text", Three, Map("present", 1, "other", Hash),
		Map("other", 1, "hash", Hash), Map("present", "1", "hash", Hash),
		Map("present", 2, "hash", Hash), Map("present", 1, "hash", 5),
		Map("present", 0, "hash", Hash), Map("present", 1, "hash", "-")]
		_TJP_Refused("expected_old_schema_invalid",
			[_TJP_Spec("expected_old", Expected)])
	_TJP_Refused("expected_old_conflict",
		[_TJP_Spec("expected_old", Map("present", 0, "hash", "-"))], , "retry")
	_TJP_Refused("expected_old_conflict",
		[_TJP_Spec("path", "D:\config\gone.toml", "expected_old",
			Map("present", 1, "hash", Hash))], , "retry")
	Store := _CTT_NewStore()
	_CTT_SetFile(Store, "D:\config\a.toml", "old")
	Specs := [_TJP_Spec("expected_old", Map("present", 1, "hash", Hash)),
		_TJP_Spec("path", "D:\config\b.toml", "expected_old",
			Map("present", 0, "hash", "-"))]
	Result := ConfigTransitionPrepare("C:\stable\paths.toml", Specs,
		_CTT_Port(Store), "tjp")
	AssertEqual("prepared", Result["kind"], "matching expectations are admitted")
}
Test("config journal prepare: the expected old image is enforced (journal-expected)",
	_TJP_ExpectedOld)

_TJP_WhatPrepareLeaves() {
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	Locator := "C:\stable\paths.toml"
	Kept := "D:\config\kept.toml", Born := "D:\config\born.toml"
	Gone := "D:\config\gone.toml"
	_CTT_SetFile(Store, Kept, "kept-old"), _CTT_SetFile(Store, Gone, "gone-old")
	Specs := [Map("path", "D:/config/kept.toml", "new_present", 1, "new_content", "kept-new"),
		Map("path", Born, "new_present", 1, "new_content", "born-new"),
		Map("path", Gone, "new_present", 0, "new_content", "")]
	Result := ConfigTransitionPrepare(Locator, Specs, Port)
	AssertEqual("ok", Result["status"])
	Record := Result["record"]
	AssertTrue(_ConfigTransitionTxIdIsValid(Record["tx_id"]), "an id is minted")
	AssertEqual(Kept, Record["targets"][1]["path"])
	AssertEqual(1, Record["targets"][1]["old_present"])
	AssertEqual(_CTT_Hash("kept-old"), Record["targets"][1]["old_hash"])
	AssertEqual(_CTT_Hash("kept-new"), Record["targets"][1]["new_hash"])
	AssertEqual(0, Record["targets"][2]["old_present"])
	AssertEqual("-", Record["targets"][2]["old_hash"])
	AssertEqual("-", Record["targets"][3]["new_hash"])
	for Index, Sides in [["kept-old", "kept-new"], [false, "born-new"], ["gone-old", false]] {
		Artifacts := _ConfigTransitionArtifactPaths(Record["targets"][Index]["path"],
			Record["tx_id"])
		AssertEqual(Sides[1], _CTT_GetFile(Store, Artifacts["old"]), "backup " . Index)
		AssertEqual(Sides[2], _CTT_GetFile(Store, Artifacts["new"]), "stage " . Index)
	}
	AssertEqual("kept-old", _CTT_GetFile(Store, Kept))
	AssertEqual("gone-old", _CTT_GetFile(Store, Gone))
	Again := ConfigTransitionPrepare(Locator, Specs, Port, "second")
	AssertEqual("fatal", Again["status"])
	AssertEqual("active_transition", Again["kind"])
	AssertEqual(Record["tx_id"], Again["record"]["tx_id"],
		"the refusal names the transition that holds the files")
}
Test("config journal prepare: backups and stages hold each side (journal-prepared)",
	_TJP_WhatPrepareLeaves)





; ================================
; ================================
; ======= 2/ Collaborators =======
; ================================
; ================================

_TJP_IncompletePort() {
	Locator := "C:\stable\paths.toml"
	for Method in ["exists", "read", "read_bounded", "write_create_durable",
		"move_create", "move_replace", "delete", "hash"] {
		for Broken in [false, "text"] {
			Port := _CTT_Port(_CTT_NewStore())
			if Broken
				Port[Method] := Broken
			else
				Port.Delete(Method)
			AssertEqual(0, _ConfigTransitionResolvePort(Port), Method)
		}
	}
	AssertEqual(0, _ConfigTransitionResolvePort("port"))
	for Result in [ConfigTransitionPrepare(Locator, [_TJP_Spec()], Map()),
		ConfigTransitionPrepare("relative", [_TJP_Spec()], _CTT_Port(_CTT_NewStore())),
		ConfigTransitionInspect(Locator, Map()),
		ConfigTransitionInspect("relative", _CTT_Port(_CTT_NewStore())),
		ConfigTransitionApply(Locator, Map()),
		ConfigTransitionRecover(Locator, Map())] {
		AssertEqual("fatal", Result["status"])
		AssertEqual("invalid_arguments", Result["kind"])
	}
}
Test("config journal prepare: an incomplete port is refused (journal-port)",
	_TJP_IncompletePort)

_TJP_ApplyRefusals() {
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	Locator := "C:\stable\paths.toml", Path := "D:\config\a.toml"
	AssertEqual("absent", ConfigTransitionApply(Locator, Port)["kind"])
	_CTT_SetFile(Store, Path, "old")
	ConfigTransitionPrepare(Locator, [_TJP_Spec()], Port, "tjp")
	_CTT_SetFile(Store, Path, "typed by the user meanwhile")
	Before := Store["mutation_count"]
	Result := ConfigTransitionApply(Locator, Port)
	AssertEqual("fatal", Result["status"])
	AssertEqual("target_conflict", Result["kind"])
	AssertEqual(Before, Store["mutation_count"])
	AssertEqual("typed by the user meanwhile", _CTT_GetFile(Store, Path))
	_CTT_SetFile(Store, Path, "old")
	AssertEqual("committed_new", ConfigTransitionApply(Locator, Port)["kind"])
	Twice := ConfigTransitionApply(Locator, Port)
	AssertEqual("fatal", Twice["status"])
	AssertEqual("phase_conflict", Twice["kind"])
}
Test("config journal prepare: apply refuses a changed target and a second run (journal-apply)",
	_TJP_ApplyRefusals)

_TJP_MissingArtifact() {
	for Side in ["old", "new"] {
		Store := _CTT_NewStore(), Port := _CTT_Port(Store)
		Path := "D:\config\a.toml"
		_CTT_SetFile(Store, Path, "old")
		ConfigTransitionPrepare("C:\stable\paths.toml", [_TJP_Spec()], Port, "tjp")
		Store["files"].Delete(_CTT_Key(_ConfigTransitionArtifactPaths(Path, "tjp")[Side]))
		Result := ConfigTransitionApply("C:\stable\paths.toml", Port)
		AssertEqual("fatal", Result["status"])
		AssertEqual("artifact_hash_conflict", Result["kind"], Side)
		AssertEqual("old", _CTT_GetFile(Store, Path), "nothing is published")
	}
}
Test("config journal prepare: apply needs both the backup and the stage (journal-artifacts)",
	_TJP_MissingArtifact)





; ========================
; ========================
; ======= 3/ Seams =======
; ========================
; ========================

_TJP_Return(Value, Args*) {
	return Value
}

_TJP_Note(Seen, Path, Content, Present) {
	Seen.Push(Path . "|" . Content . "|" . Present)
	return 1
}

_TJP_NoopSeam() {
	AssertTrue(_ConfigTransitionAcknowledgeNoop(0, "p", "c", 1))
	AssertTrue(_ConfigTransitionAcknowledgeNoop(_TJP_Return.Bind(1), "p", "c", 1))
	for Answer in [0, "1", 2, ""]
		AssertFalse(_ConfigTransitionAcknowledgeNoop(_TJP_Return.Bind(Answer),
			"p", "c", 1), "answer '" . Answer . "'")
	AssertFalse(_ConfigTransitionAcknowledgeNoop("text", "p", "c", 1))
	AssertFalse(_ConfigTransitionAcknowledgeNoop(_TJP_Note.Bind(0), "p", "c", 1),
		"a throwing observer is a refusal")
	Seen := []
	AssertTrue(_ConfigTransitionAcknowledgeNoop(_TJP_Note.Bind(Seen), "p", "c", 1))
	AssertEqual("p|c|1", Seen[1])
	Threw := false
	try _ConfigTransitionPause("text", "point")
	catch TypeError
		Threw := true
	AssertTrue(Threw, "a pause seam that cannot be called is a programming error")
	_ConfigTransitionPause(0, "point")
}
Test("config journal prepare: only an exact 1 acknowledges an unchanged file (journal-noop)",
	_TJP_NoopSeam)

_TJP_UnchangedTarget() {
	for Refuse in [false, true] {
		Store := _CTT_NewStore(), Port := _CTT_Port(Store)
		Locator := "C:\stable\paths.toml", Path := "D:\config\a.toml"
		_CTT_SetFile(Store, Path, "same")
		ConfigTransitionPrepare(Locator, [_TJP_Spec("new_content", "same")], Port, "tjp")
		Seen := [], Points := []
		Noop := Refuse ? _TJP_Return.Bind(0) : _TJP_Note.Bind(Seen)
		Result := ConfigTransitionApply(Locator, Port,
			_CTT_PauseAt.Bind(Points, ""), Noop)
		if Refuse {
			AssertEqual("retry", Result["status"])
			AssertEqual("target_noop_admission_refused", Result["kind"])
			continue
		}
		AssertEqual("committed_new", Result["kind"])
		AssertEqual(Path . "|same|1", Seen[1])
		AssertEqual(1, Seen.Length, "one unchanged file, one acknowledgement")
		AssertEqual("phase:applying", Points[1])
		AssertEqual("noop:new:1", Points[2])
		AssertEqual("phase:committed_new", Points[3])
		AssertEqual(3, Points.Length, "an unchanged file is not republished")
	}
}
Test("config journal prepare: an unchanged target is acknowledged, not rewritten (journal-unchanged)",
	_TJP_UnchangedTarget)
