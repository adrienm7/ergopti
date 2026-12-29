; tests/unit/settings/engine/migration/journal/test_transition_publication_answers.ahk

; ==============================================================================
; MODULE: Config Transition Publication Answers
; DESCRIPTION:
; What each adapter failure and each artifact publication answers: the status,
; the reason and the whole sentence a support log shows, for every step at which
; a private copy or a journal frame can go wrong.
; ==============================================================================

#Requires AutoHotkey v2.0

; An answer on one line: status, reason and diagnostic.
_TCV_Say(Result) {
	return Result["status"] . "|" . Result["kind"] . "|" . Result["detail"]
}

_TCV_Raise(Base, Args*) {
	throw Error("adapter down")
}

_TCV_Path() {
	return "D:\config\copy"
}

; Publishes "bytes" at _TCV_Path over a store that already holds Files, with one
; broken adapter call.
; @return {Map} "say", "result" and the "store" left behind.
_TCV_Publish(Files := Map(), Method := "", Match := "", Fault := 0, Nth := 1, Bounded := unset) {
	Store := _CTT_NewStore()
	for Path, Content in Files
		_CTT_SetFile(Store, Path, Content)
	Port := _CTT_Port(Store)
	if Method != ""
		_TJF_Arm(Port, Method, Match, Fault, Nth)
	Result := _ConfigTransitionPublishCreate(Port, _TCV_Path(), "bytes", _CTT_Hash("bytes"), Bounded?)
	return Map("say", _TCV_Say(Result), "result", Result, "store", Store)
}

; The sentence of a refused existence probe.
_TCV_Unseen(Path) {
	return "retry|existence_unreadable|Existence probe returned a malformed status for '" . Path . "'."
}





; =================================
; =================================
; ======= 1/ Adapter errors =======
; =================================
; =================================

_TCV_SnapshotRefusals() {
	Path := _TCV_Path()
	for Row in [
		["exists", false, _TCV_Raise, "existence_unreadable", "Existence probe threw for '" . Path . "': adapter down"],
		["exists", false, _TJF_No, "existence_unreadable", "Existence probe returned a malformed status for '" . Path . "'."],
		["read", false, _TCV_Raise, "content_unreadable", "Read threw for '" . Path . "': adapter down"],
		["read", false, _TJF_Zero, "content_unreadable", "Read was refused for '" . Path . "'."],
		["read_bounded", true, _TCV_Raise, "content_unreadable", "Bounded journal read threw for '" . Path . "': adapter down"],
		["read_bounded", true, _TJF_Zero, "content_unreadable", "Bounded journal read was refused for '" . Path . "'."],
		["hash", false, _TCV_Raise, "hash_refused", "Hash adapter threw: adapter down"],
		["hash", false, _TJF_Zero, "hash_refused", "Hash adapter did not return canonical SHA-256."]] {
		Store := _CTT_NewStore()
		_CTT_SetFile(Store, Path, "bytes")
		Port := _CTT_Port(Store)
		_TJF_Arm(Port, Row[1], "", Row[3])
		Result := _ConfigTransitionReadSnapshot(Port, Path, Row[2])
		AssertEqual("retry|" . Row[4] . "|" . Row[5], _TCV_Say(Result))
		AssertEqual(0, Result["record"])
	}
}
Test("config journal answers: an unreadable file says which step refused it (journal-snapshot-details)",
	_TCV_SnapshotRefusals)

_TCV_SnapshotShapes() {
	Store := _CTT_NewStore()
	Absent := _ConfigTransitionReadSnapshot(_CTT_Port(Store), _TCV_Path())
	_CTT_SetFile(Store, _TCV_Path(), "bytes")
	Present := _ConfigTransitionReadSnapshot(_CTT_Port(Store), _TCV_Path())
	for Row in [[Absent, 0, "-", ""], [Present, 1, _CTT_Hash("bytes"), "bytes"]] {
		AssertEqual("ok|snapshot|", _TCV_Say(Row[1]))
		AssertEqual(0, Row[1]["record"], "a plain file belongs to no journal")
		AssertEqual(Row[2], Row[1]["snapshot"]["present"])
		AssertEqual(Row[3], Row[1]["snapshot"]["hash"])
		AssertEqual(Row[4], Row[1]["snapshot"]["content"])
	}
}
Test("config journal answers: a snapshot tells an absent file from a present one (journal-snapshot-shapes)",
	_TCV_SnapshotShapes)

_TCV_WriteStatus() {
	for Row in [[_TCV_Raise, "Filesystem operation 'delete' threw: adapter down"],
		[_TJF_No, "Filesystem operation 'delete' returned a malformed or refused status."],
		[_TJF_Zero, "Filesystem operation 'delete' returned a malformed or refused status."]] {
		Port := _CTT_Port(_CTT_NewStore())
		_TJF_Arm(Port, "delete", "", Row[1])
		AssertEqual(0, _ConfigTransitionPortStatus(Port, "delete", &Detail, _TCV_Path()))
		AssertEqual(Row[2], Detail)
	}
}
Test("config journal answers: a refused write names its operation (journal-write-details)",
	_TCV_WriteStatus)

_TCV_PauseSeam() {
	for Seam in [5, "", "text"] {
		Message := ""
		try _ConfigTransitionPause(Seam, "point")
		catch TypeError as Err
			Message := Err.Message
		AssertEqual("Config transition pause seam must be callable.", Message)
	}
}
Test("config journal answers: a pause seam is absent or callable (journal-pause-type)",
	_TCV_PauseSeam)





; =======================================
; =======================================
; ======= 2/ Artifact publication =======
; =======================================
; =======================================

_TCV_Published() {
	Path := _TCV_Path(), Temp := Path . ".tmp"
	AssertEqual("ok|artifact_published|", _TCV_Publish()["say"])
	Again := _TCV_Publish(Map(Path, "bytes"))
	AssertEqual("ok|artifact_already_published|", Again["say"])
	AssertEqual(0, Again["store"]["mutation_count"], "a finished copy is left alone")
	; A verified copy of an interrupted run is moved, never written again
	Resumed := _TCV_Publish(Map(Temp, "bytes"))
	AssertEqual("ok|artifact_published|", Resumed["say"])
	AssertEqual(0, _MJT_Calls(Resumed["store"], "write_create_durable", Temp))
	AssertEqual("ok|artifact_published|",
		_TCV_Publish(, "write_create_durable", Temp, _TJF_LieFailed)["say"],
		"a write that landed although it reported a failure is used")
	AssertEqual("ok|artifact_already_published|",
		_TCV_Publish(, "move_create", Path, _TJF_LieFailed)["say"],
		"a move that landed although it reported a failure is accepted")
}
Test("config journal copies: a copy already on disk is reused (journal-copy-reuse)",
	_TCV_Published)

_TCV_PublishRefusals() {
	Path := _TCV_Path(), Temp := Path . ".tmp"
	Refused := "Filesystem operation '{}' returned a malformed or refused status."
	for Row in [
		["exists", Path, _TJF_No, 1, _TCV_Unseen(Path)],
		["exists", Temp, _TJF_No, 1, _TCV_Unseen(Temp)],
		["exists", Temp, _TJF_No, 2, _TCV_Unseen(Temp)],
		["exists", Path, _TJF_No, 2, _TCV_Unseen(Path)],
		["write_create_durable", Temp, _TJF_Zero, 1,
			"retry|artifact_write_failed|" . Format(Refused, "write_create_durable")],
		["write_create_durable", Temp, _TJF_LieDone, 1,
			"fatal|artifact_hash_conflict|Private artifact stage failed hash verification: '" . Temp . "'."],
		["move_create", Path, _TJF_Zero, 1,
			"retry|artifact_publish_failed|" . Format(Refused, "move_create")],
		["move_create", Path, _TJF_LieDone, 1,
			"fatal|artifact_hash_conflict|Published artifact failed hash verification: '" . Path . "'."]]
		AssertEqual(Row[5], _TCV_Publish(, Row[1], Row[2], Row[3], Row[4])["say"],
			Row[1] . " " . Row[2] . " call " . Row[4])
}
Test("config journal copies: every step of a copy names its failure (journal-copy-steps)",
	_TCV_PublishRefusals)

_TCV_PublishCollisions() {
	Path := _TCV_Path(), Temp := Path . ".tmp"
	Taken := _TCV_Publish(Map(Path, "foreign"))
	AssertEqual("fatal|artifact_conflict|Create-only artifact has an unknown hash: '" . Path . "'.",
		Taken["say"])
	Torn := _TCV_Publish(Map(Temp, "foreign"))
	AssertEqual("fatal|artifact_hash_conflict|Private artifact stage failed hash verification: '"
		. Temp . "'.", Torn["say"])
	AssertFalse(_CTT_GetFile(Torn["store"], Path) is String, "torn bytes are never published")
	; Both names can also be taken between the check and the write
	for Row in [["write_create_durable", Temp,
			"fatal|artifact_hash_conflict|Create-only private write collided at '" . Temp . "'."],
		["move_create", Path,
			"fatal|artifact_conflict|Create-only publication collided at '" . Path . "'."]] {
		Store := _CTT_NewStore(), Port := _CTT_Port(Store)
		_TJF_Arm(Port, Row[1], Row[2], _TJF_Plant.Bind(Store, Row[2], "foreign"))
		Result := _ConfigTransitionPublishCreate(Port, Path, "bytes", _CTT_Hash("bytes"))
		AssertEqual(Row[3], _TCV_Say(Result))
		AssertEqual("foreign", _CTT_GetFile(Store, Row[2]), "foreign bytes stay")
	}
	for Row in [["write_create_durable", Temp], ["move_create", Path]] {
		; The probe that follows the refused step is refused too
		Store := _CTT_NewStore(), Port := _CTT_Port(Store)
		_TJF_Arm(Port, Row[1], Row[2], _TJF_Zero)
		_TJF_Arm(Port, "exists", Row[2], _TJF_No, 2)
		Result := _ConfigTransitionPublishCreate(Port, Path, "bytes", _CTT_Hash("bytes"))
		AssertEqual(_TCV_Unseen(Row[2]), _TCV_Say(Result), Row[1])
	}
}
Test("config journal copies: a name taken by other bytes is reported in full (journal-copy-collisions)",
	_TCV_PublishCollisions)

_TCV_RequiredArtifact() {
	Path := _TCV_Path()
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	AssertEqual("fatal|artifact_hash_conflict|Required artifact is absent or has an unknown hash: '"
		. Path . "'.", _TCV_Say(_ConfigTransitionReadArtifact(Port, Path, _CTT_Hash("bytes"))))
	_CTT_SetFile(Store, Path, "bytes")
	Found := _ConfigTransitionReadArtifact(Port, Path, _CTT_Hash("bytes"))
	AssertEqual("ok|artifact|", _TCV_Say(Found))
	AssertEqual(0, Found["record"])
	AssertEqual("bytes", Found["content"])
	_TJF_Arm(Port, "exists", Path, _TJF_No)
	AssertEqual(_TCV_Unseen(Path),
		_TCV_Say(_ConfigTransitionReadArtifact(Port, Path, _CTT_Hash("bytes"))))
}
Test("config journal copies: a required copy is read back or named (journal-copy-read)",
	_TCV_RequiredArtifact)





; ============================
; ============================
; ======= 3/ Replacing =======
; ============================
; ============================

; Publishes the new bytes of the "rewrite" file with one broken adapter call.
_TCV_Replace(Method := "", Match := "", Fault := 0, Nth := 1) {
	Store := _TJR_Prepared()
	Record := ConfigTransitionInspect(_TJF_Locator(), _CTT_Port(Store))["record"]
	Port := _CTT_Port(Store)
	if Method != ""
		_TJF_Arm(Port, Method, Match, Fault, Nth)
	return _TCV_Say(_ConfigTransitionReplaceTarget(Port, Record["targets"][1], Record,
		"new", "rewrite-new"))
}

_TCV_ReplaceAnswers() {
	Path := _TJF_Path("rewrite")
	Temp := _ConfigTransitionArtifactPaths(Path, "tjf")["publish_new"] . ".tmp"
	AssertEqual("ok|target_replaced|", _TCV_Replace())
	AssertEqual("retry|artifact_write_failed|Filesystem operation 'write_create_durable' "
		. "returned a malformed or refused status.",
		_TCV_Replace("write_create_durable", Temp, _TJF_Zero))
	AssertEqual(_TCV_Unseen(Path), _TCV_Replace("exists", Path, _TJF_No))
	AssertEqual("fatal|target_hash_conflict|Published target failed hash verification: '" . Path . "'.",
		_TCV_Replace("move_replace", Path, _TJF_LieDone))
}
Test("config journal copies: a replaced settings file is read back (journal-replace-answers)",
	_TCV_ReplaceAnswers)
