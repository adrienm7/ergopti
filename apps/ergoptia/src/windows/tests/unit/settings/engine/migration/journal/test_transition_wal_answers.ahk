; tests/unit/settings/engine/migration/journal/test_transition_wal_answers.ahk

; ==============================================================================
; MODULE: Config Transition Journal Frame Answers
; DESCRIPTION:
; Publishing, replacing and inspecting the live journal, and what Prepare tells
; a caller: the whole answer at each step, and the bytes left on disk.
; ==============================================================================

#Requires AutoHotkey v2.0

; The live journal of the shared fixture, and one of its phase stages.
_TWA_Wal() {
	return ConfigTransitionWalPath(_TJF_Locator())
}

_TWA_Stage(Phase, TxId := "mjt") {
	return _ConfigTransitionWalStagePath(_TWA_Wal(), TxId, Phase)
}

_TWA_Refused(Method) {
	return "Filesystem operation '" . Method . "' returned a malformed or refused status."
}

; Publishes one frame through Publish with one broken adapter call.
_TWA_Frame(Publish, Method := "", Match := "", Fault := 0, Nth := 1, Seed := 0, Record := 0) {
	Store := _CTT_NewStore()
	if Seed
		Seed(Store)
	Port := _CTT_Port(Store)
	if Method != ""
		_TJF_Arm(Port, Method, Match, Fault, Nth)
	Result := Publish(Port, _TJF_Locator(), Record ? Record : _MJT_Record())
	return Map("say", _TCV_Say(Result), "result", Result, "store", Store)
}

_TWA_Frameless() {
	Record := _MJT_Record()
	Record["tx_id"] := "not an id"
	return Record
}





; ==================================
; ==================================
; ======= 1/ The first frame =======
; ==================================
; ==================================

_TWA_CreateAnswers() {
	Create := _ConfigTransitionPublishWalCreate
	Done := _TWA_Frame(Create)
	AssertEqual("ok|wal_published|", Done["say"])
	AssertEqual("mjt", Done["result"]["record"]["tx_id"])
	for Path in [_TWA_Stage("prepared"), _TWA_Stage("prepared") . ".tmp"]
		AssertEqual(_MJT_Calls(Done["store"], "read", Path),
			_MJT_Calls(Done["store"], "read_bounded", Path), "within the budget: " . Path)
	AssertEqual("fatal|wal_schema_invalid|Prepared journal could not be serialized.",
		_TWA_Frame(Create, , , , , , _TWA_Frameless())["say"])
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	_TJF_Arm(Port, "move_create", _TWA_Wal(), _TJF_ThenCorrupt.Bind(Store, _TWA_Wal()))
	AssertEqual("fatal|wal_publish_conflict|Live journal differs from its verified create-only frame.",
		_TCV_Say(_ConfigTransitionPublishWalCreate(Port, _TJF_Locator(), _MJT_Record())))
	; Another run's valid journal lands first
	Other := _MJT_Record()
	Other["tx_id"] := "other"
	Frame := _ConfigTransitionSerialize(Other, _TJF_Locator())
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	_TJF_Arm(Port, "move_create", _TWA_Wal(), _TJF_Plant.Bind(Store, _TWA_Wal(), Frame))
	AssertEqual("fatal|active_transition|Create-only live journal publication collided with an active WAL.",
		_TCV_Say(_ConfigTransitionPublishWalCreate(Port, _TJF_Locator(), _MJT_Record())))
	AssertEqual(Frame, _CTT_GetFile(Store, _TWA_Wal()))
}
Test("config journal live frame: each first publication is answered in full (journal-first-frame)",
	_TWA_CreateAnswers)





; ================================
; ================================
; ======= 2/ A later phase =======
; ================================
; ================================

_TWA_ReplaceSteps() {
	Replace := _ConfigTransitionPublishWalReplace
	Stage := _TWA_Stage("prepared")
	Done := _TWA_Frame(Replace)
	AssertEqual("ok|wal_phase_published|", Done["say"])
	AssertEqual("mjt", Done["result"]["record"]["tx_id"])
	AssertEqual("fatal|wal_schema_invalid|Replacement journal frame could not be serialized.",
		_TWA_Frame(Replace, , , , , , _TWA_Frameless())["say"])
	for Row in [
		["exists", Stage, _TJF_No, "retry|wal_stage_probe_failed|Existence probe returned a malformed status for '"
			. Stage . "'."],
		["write_create_durable", Stage . ".tmp", _TJF_Zero,
			"retry|artifact_write_failed|" . _TWA_Refused("write_create_durable")],
		["move_replace", _TWA_Wal(), _TJF_Zero,
			"retry|wal_phase_publish_failed|" . _TWA_Refused("move_replace")],
		["read_bounded", _TWA_Wal(), _TJF_Zero,
			"retry|wal_phase_unreadable|Bounded journal read was refused for '" . _TWA_Wal() . "'."]]
		AssertEqual(Row[4], _TWA_Frame(Replace, Row[1], Row[2], Row[3])["say"], Row[1])
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	_TJF_Arm(Port, "move_replace", _TWA_Wal(), _TJF_ThenCorrupt.Bind(Store, _TWA_Wal()))
	AssertEqual("fatal|wal_phase_conflict|Published journal phase differs from its verified frame.",
		_TCV_Say(_ConfigTransitionPublishWalReplace(Port, _TJF_Locator(), _MJT_Record())))
}
Test("config journal live frame: each later phase is answered in full (journal-later-frame)",
	_TWA_ReplaceSteps)

_TWA_StagedPhase() {
	Stage := _TWA_Stage("prepared")
	Frame := _ConfigTransitionSerialize(_MJT_Record(), _TJF_Locator())
	Done := _TWA_Frame(_ConfigTransitionPublishWalReplace, , , , , (Store) => _CTT_SetFile(Store, Stage, Frame))
	AssertEqual("ok|wal_phase_published|", Done["say"], "a verified stage of a lost run is used")
	AssertEqual(Frame, _CTT_GetFile(Done["store"], _TWA_Wal()))
	AssertEqual(1, _MJT_Calls(Done["store"], "read_bounded", Stage), "read within the journal's budget")
	Foreign := _TWA_Frame(_ConfigTransitionPublishWalReplace, , , , , (Store) => _CTT_SetFile(Store, Stage, "x"))
	AssertEqual("fatal|artifact_hash_conflict|Required artifact is absent or has an unknown hash: '"
		. Stage . "'.", Foreign["say"])
	AssertFalse(_CTT_GetFile(Foreign["store"], _TWA_Wal()) is String, "foreign bytes never become the journal")
}
Test("config journal live frame: a staged phase is verified before use (journal-staged-phase)",
	_TWA_StagedPhase)





; =============================
; =============================
; ======= 3/ Inspecting =======
; =============================
; =============================

_TWA_InspectAnswers() {
	Invalid := "fatal|invalid_arguments|Config transition locator or port is invalid."
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	AssertEqual(Invalid, _TCV_Say(ConfigTransitionInspect("relative", Port)))
	AssertEqual(Invalid, _TCV_Say(ConfigTransitionInspect(_TJF_Locator(), Map())))
	AssertEqual("ok|absent|", _TCV_Say(ConfigTransitionInspect(_TJF_Locator(), Port)))
	_CTT_SetFile(Store, _TWA_Wal(), "junk")
	AssertEqual("quarantine|wal_malformed|Live config transition journal failed strict validation.",
		_TCV_Say(ConfigTransitionInspect(_TJF_Locator(), Port)))
	Ready := ConfigTransitionInspect(_TJF_Locator(), _CTT_Port(_TJR_Prepared()))
	AssertEqual("ok|ready|", _TCV_Say(Ready))
	AssertEqual("tjf", Ready["record"]["tx_id"])
}
Test("config journal live frame: an inspection says what it found (journal-inspect-answers)",
	_TWA_InspectAnswers)





; ============================
; ============================
; ======= 4/ Preparing =======
; ============================
; ============================

_TWA_NamespaceNames() {
	Record := _MJT_Record(), Path := Record["targets"][1]["path"]
	Names := []
	for Phase in ["prepared", "applying", "committed_new", "committed_old"]
		Names.Push(_TWA_Stage(Phase), _TWA_Stage(Phase) . ".tmp")
	for Side in ["old", "new", "publish-old", "publish-new"]
		Names.Push(Path . ".ergopti-transition-mjt." . Side,
			Path . ".ergopti-transition-mjt." . Side . ".tmp")
	for Name in Names {
		Store := _CTT_NewStore()
		_CTT_SetFile(Store, Name, "foreign")
		AssertEqual("fatal|artifact_conflict|Transition artifact namespace is already occupied: '"
			. Name . "'.", _TCV_Say(_ConfigTransitionNamespaceIsFree(_TJF_Locator(), Record, _CTT_Port(Store))))
	}
	AssertEqual("ok|namespace_free|", _TCV_Say(_ConfigTransitionNamespaceIsFree(
		_TJF_Locator(), Record, _CTT_Port(_CTT_NewStore()))))
}
Test("config journal prepare: any owned name already taken is refused by name (journal-owned-names)",
	_TWA_NamespaceNames)

_TWA_PrepareAnswers() {
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	_TJF_Seed(Store)
	Spec := _TJP_Spec("expected_old", Map("present", 1, "hash", _CTT_Hash("old")))
	AssertEqual("retry|expected_old_conflict|The target changed after its detached candidate was built.",
		_TCV_Say(ConfigTransitionPrepare(_TJF_Locator(), [Spec], Port)))
	Done := ConfigTransitionPrepare(_TJF_Locator(), _TJF_Specs(), Port)
	AssertEqual("ok|prepared|", _TCV_Say(Done))
	AssertTrue(RegExMatch(Done["record"]["tx_id"], "^\d{14}_") > 0, "an omitted identifier is minted")
	Again := ConfigTransitionPrepare(_TJF_Locator(), _TJF_Specs(), Port)
	AssertEqual("fatal|active_transition|A valid config transition is already active.", _TCV_Say(Again))
	; The backup is written first, so a refused stage is the second failure
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	_TJF_Seed(Store)
	Stage := _ConfigTransitionArtifactPaths(_TJF_Path("rewrite"), "tjf")["new"]
	_TJF_Arm(Port, "write_create_durable", Stage . ".tmp", _TJF_Zero)
	AssertEqual("retry|artifact_write_failed|" . _TWA_Refused("write_create_durable"),
		_TCV_Say(_TJF_Prepare(Port)))
}
Test("config journal prepare: each answer carries its sentence (journal-prepare-answers)",
	_TWA_PrepareAnswers)

_TWA_IntentTooLarge() {
	Deep := "D:"
	Loop 10
		Deep .= "\" . _CTT_Repeat("d", 200)
	Specs := []
	Loop 17
		Specs.Push(Map("path", Deep . "\" . A_Index, "new_present", 1, "new_content", "x"))
	Store := _CTT_NewStore()
	AssertEqual("fatal|wal_size_invalid|Prepared intent cannot fit the bounded journal.",
		_TCV_Say(ConfigTransitionPrepare(_TJF_Locator(), Specs, _CTT_Port(Store), "twa")))
	AssertEqual(0, Store["mutation_count"], "nothing is written")
}
Test("config journal prepare: an intent larger than the journal writes nothing (journal-intent-size)",
	_TWA_IntentTooLarge)

; A path of Length characters whose folders are 100 characters long.
_TWA_PathOf(Length) {
	Text := ""
	loop Length - 3
		Text .= Mod(A_Index, 101) ? "p" : "\"
	return "D:\" . RegExReplace(Text, "\\$", "p")
}

; The files and the identifier of an intent whose first frame holds Bytes bytes.
_TWA_IntentOf(Bytes) {
	Specs := [], Port := _CTT_Port(_CTT_NewStore())
	loop 15
		Specs.Push(Map("path", _TWA_PathOf(2010) . A_Index, "new_present", 1, "new_content", "x"))
	Specs.Push(Map("path", _TWA_PathOf(100), "new_present", 1, "new_content", "x"))
	Size() {
		Record := _ConfigTransitionBuildPreparedRecord(_TJF_Locator(), Specs, Port, "t")["record"]
		return StrLen(_ConfigTransitionSerialize(Record, _TJF_Locator()))
	}
	; Each character of a path takes two bytes, one of the identifier takes one.
	Specs[16]["path"] := _TWA_PathOf(100 + (Bytes - 30 - Size()) // 2)
	return [Specs, _CTT_Repeat("t", 1 + Bytes - Size())]
}

; The last phase has the longest name: a first frame that fits is not enough.
_TWA_EveryPhaseFits() {
	Limit := CONFIG_TRANSITION_MAX_WAL_BYTES, Longer := StrLen("committed_new") - StrLen("prepared")
	Store := _CTT_NewStore(), Intent := _TWA_IntentOf(Limit - Longer + 1)
	AssertEqual("fatal|wal_size_invalid|Prepared intent cannot fit the bounded journal.",
		_TCV_Say(ConfigTransitionPrepare(_TJF_Locator(), Intent[1], _CTT_Port(Store), Intent[2])))
	AssertEqual(0, Store["mutation_count"], "nothing is written that could never be finished")
	Store := _CTT_NewStore(), Port := _CTT_Port(Store), Intent := _TWA_IntentOf(Limit - Longer)
	AssertEqual("ok|prepared|", _TCV_Say(ConfigTransitionPrepare(_TJF_Locator(), Intent[1], Port, Intent[2])))
	AssertEqual("ok|committed_new|", _TCV_Say(ConfigTransitionApply(_TJF_Locator(), Port)))
	AssertEqual("ok|recovered_new|", _TCV_Say(ConfigTransitionRecover(_TJF_Locator(), Port)), "the largest intent is finished")
	AssertEqual("absent", ConfigTransitionInspect(_TJF_Locator(), Port)["kind"], "and its journal is gone")
}
Test("config journal prepare: an intent is refused unless its last phase fits too (journal-last-phase-size)",
	_TWA_EveryPhaseFits)

; Settings files carry no size budget: only the journal does.
_TWA_LargeSettings() {
	Path := _TJF_Path("rewrite")
	Old := "old" . _CTT_Repeat("o", 70000), New := "new" . _CTT_Repeat("n", 70000)
	Quick(Content) {
		return _CTT_Hash(StrLen(Content) . SubStr(Content, 1, 40))
	}
	for Point, Wanted in Map("target:new:1", Old, "phase:committed_new", New) {
		Store := _CTT_NewStore(), Port := _CTT_Port(Store)
		Port["hash"] := Quick
		_CTT_SetFile(Store, Path, Old)
		AssertEqual("ok|prepared|", _TCV_Say(ConfigTransitionPrepare(_TJF_Locator(),
			[Map("path", Path, "new_present", 1, "new_content", New)], Port, "twa")))
		Reached := false
		try ConfigTransitionApply(_TJF_Locator(), Port, _CTT_PauseAt.Bind([], Point))
		catch as Err
			Reached := InStr(Err.Message, Point) > 0
		AssertTrue(Reached, "the apply reaches " . Point)
		AssertEqual("ok", ConfigTransitionRecover(_TJF_Locator(), Port)["status"], Point)
		AssertTrue(_CTT_GetFile(Store, Path) == Wanted, Point . " settles the whole file")
	}
}
Test("config journal prepare: a settings file larger than the journal's budget moves whole (journal-large-settings)",
	_TWA_LargeSettings)
