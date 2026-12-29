; tests/unit/settings/engine/migration/journal/test_transition_realize_answers.ahk

; ==============================================================================
; MODULE: Config Transition Realization Answers
; DESCRIPTION:
; Applying, recovering and cleaning a transition: every step's whole answer,
; the seams it calls, and the rule that a file already on the wanted side is
; acknowledged instead of rewritten.
; ==============================================================================

#Requires AutoHotkey v2.0

; The shared four-file transition, prepared, with one adapter call broken.
; Targets: 1 rewrite, 2 born, 3 gone, 4 the locator.
_TRZ_Setup(Method := "", Match := "", Fault := 0, Nth := 1) {
	Store := _TJR_Prepared(), Port := _CTT_Port(Store)
	Record := ConfigTransitionInspect(_TJF_Locator(), Port)["record"]
	if Method != ""
		_TJF_Arm(Port, Method, Match, Fault, Nth)
	return {store: Store, port: Port, record: Record}
}

; Asserts one answer and that it carries the journal it judged.
_TRZ_Is(Expected, Result, WithRecord := true) {
	AssertEqual(Expected, _TCV_Say(Result))
	if WithRecord
		AssertEqual("tjf", Result["record"]["tx_id"], Expected)
	else
		AssertEqual(0, Result["record"], Expected)
}

_TRZ_Artifact(Name, Side) {
	return _ConfigTransitionArtifactPaths(_TJF_Path(Name), "tjf")[Side]
}





; ==================================
; ==================================
; ======= 1/ Apply preflight =======
; ==================================
; ==================================

_TRZ_Preflight() {
	Path := _TJF_Path("rewrite")
	Fix := _TRZ_Setup()
	_TRZ_Is("ok|apply_preflight|", _ConfigTransitionApplyPreflight(Fix.record, Fix.port))
	for Match in [Path, _TRZ_Artifact("rewrite", "old")] {
		Fix := _TRZ_Setup("exists", Match, _TJF_No)
		_TRZ_Is(_TCV_Unseen(Match), _ConfigTransitionApplyPreflight(Fix.record, Fix.port), false)
	}
	for Row in [
		[Path, "fatal|target_conflict|Prepared target no longer matches its old snapshot: '"],
		[_TRZ_Artifact("rewrite", "new"), "fatal|artifact_hash_conflict|Transition artifact failed apply preflight: '"],
		[_TRZ_Artifact("born", "old"), "fatal|artifact_conflict|Unexpected artifact exists for an absent state: '"]] {
		Fix := _TRZ_Setup()
		_CTT_SetFile(Fix.store, Row[1], "foreign")
		_TRZ_Is(Row[2] . Row[1] . "'.", _ConfigTransitionApplyPreflight(Fix.record, Fix.port))
	}
}
Test("config journal preflight: a changed file or copy is named before any write (journal-preflight-answers)",
	_TRZ_Preflight)





; ===========================
; ===========================
; ======= 2/ Planning =======
; ===========================
; ===========================

_TRZ_Plan() {
	Fix := _TRZ_Setup()
	New := _ConfigTransitionBuildRealizePlan(Fix.record, Fix.port, "new")
	_TRZ_Is("ok|realize_plan|", New)
	Seen := ""
	for Entry in New["plan"]
		Seen .= Entry["index"] . "=" . Entry["content"] . ";"
	AssertEqual("1=rewrite-new;2=born-new;3=;4=locator-new;", Seen, "a deletion carries no bytes")
	; Every file is already old: nothing to do, and nobody to tell
	Points := []
	Old := _ConfigTransitionBuildRealizePlan(Fix.record, Fix.port, "old", 0, _CTT_PauseAt.Bind(Points, ""))
	_TRZ_Is("ok|realize_plan|", Old)
	AssertEqual(0, Old["plan"].Length)
	AssertEqual(0, Points.Length, "no observer, no acknowledgment point")
	AssertEqual("ok|realize_plan|", _TCV_Say(_ConfigTransitionBuildRealizePlan(
		Fix.record, Fix.port, "old")), "an unchanged file needs no observer")
	AssertEqual("ok|realize_plan|", _TCV_Say(_ConfigTransitionBuildRealizePlan(
		Fix.record, Fix.port, "old", _TJP_Return.Bind(1))), "an observer needs no pause seam")
}
Test("config journal plan: only files on the wrong side are planned (journal-plan)",
	_TRZ_Plan)

_TRZ_PlanRefusals() {
	Path := _TJF_Path("rewrite"), Stage := _TRZ_Artifact("rewrite", "new")
	for Match in [Path, Stage] {
		Fix := _TRZ_Setup("exists", Match, _TJF_No)
		_TRZ_Is(_TCV_Unseen(Match), _ConfigTransitionBuildRealizePlan(Fix.record, Fix.port, "new"), false)
	}
	Fix := _TRZ_Setup()
	_CTT_SetFile(Fix.store, Path, "foreign")
	_TRZ_Is("fatal|target_conflict|Target matches neither journal side: '" . Path . "'.",
		_ConfigTransitionBuildRealizePlan(Fix.record, Fix.port, "new"))
}
Test("config journal plan: a file on neither side stops the plan (journal-plan-refusals)",
	_TRZ_PlanRefusals)





; ============================
; ============================
; ======= 3/ Executing =======
; ============================
; ============================

; Runs one planned entry of the shared transition.
_TRZ_Execute(Fix, Side, Index, Content := "", PauseFn := 0, NoopFn := unset) {
	return _ConfigTransitionExecuteRealizePlan(Fix.record, Fix.port, Side,
		[Map("index", Index, "content", Content)], PauseFn, NoopFn?)
}

_TRZ_ExecuteAnswers() {
	Path := _TJF_Path("rewrite"), Gone := _TJF_Path("gone")
	Fix := _TRZ_Setup()
	_TRZ_Is("ok|realized_new|", _TRZ_Execute(Fix, "new", 3))
	AssertFalse(_CTT_GetFile(Fix.store, Gone) is String, "a deletion alone is a whole plan")
	; The third probe of a file is the one after its replacement
	for Nth in [1, 3] {
		Fix := _TRZ_Setup("exists", Path, _TJF_No, Nth)
		_TRZ_Is(_TCV_Unseen(Path), _TRZ_Execute(Fix, "new", 1, "rewrite-new"), false)
	}
	for Row in [["move_replace", Path, 1, "target_replace_failed"],
		["delete", Gone, 3, "target_delete_failed"]] {
		Fix := _TRZ_Setup(Row[1], Row[2], _TJF_Zero)
		_TRZ_Is("retry|" . Row[4] . "|" . _TWA_Refused(Row[1]),
			_TRZ_Execute(Fix, "new", Row[3], "rewrite-new"), false)
	}
	Fix := _TRZ_Setup("delete", Gone, _TJF_LieDone)
	_TRZ_Is("fatal|target_hash_conflict|Target did not commit before its pause seam: '" . Gone . "'.",
		_TRZ_Execute(Fix, "new", 3))
	Fix := _TRZ_Setup()
	_CTT_SetFile(Fix.store, Path, "foreign")
	_TRZ_Is("fatal|target_conflict|Target changed after transition preflight: '" . Path . "'.",
		_TRZ_Execute(Fix, "new", 1, "rewrite-new"))
	AssertEqual("foreign", _CTT_GetFile(Fix.store, Path), "the user's edit stays")
}
Test("config journal execute: each write is checked and named (journal-execute-answers)",
	_TRZ_ExecuteAnswers)

_TRZ_SettledFile() {
	Path := _TJF_Path("rewrite")
	Fix := _TRZ_Setup(), Points := [], Seen := []
	Pause := _CTT_PauseAt.Bind(Points, "")
	_TRZ_Is("ok|realized_old|", _TRZ_Execute(Fix, "old", 1, , Pause))
	AssertEqual(0, Points.Length, "no observer, no acknowledgment point")
	_TRZ_Is("ok|realized_old|", _TRZ_Execute(Fix, "old", 1, , Pause, _TJP_Note.Bind(Seen)))
	AssertEqual(1, Points.Length)
	AssertEqual("noop:old:1", Points[1])
	AssertEqual(1, Seen.Length)
	AssertEqual(Path . "|rewrite-old|1", Seen[1])
	_TRZ_Is("retry|target_noop_admission_refused|",
		_TRZ_Execute(Fix, "old", 1, , Pause, _TJP_Return.Bind(0)), false)
}
Test("config journal execute: a file settled meanwhile is acknowledged by its observer (journal-execute-settled)",
	_TRZ_SettledFile)

; Answers any method name, yet offers no Call of its own.
class _TRZ_AnswersAnything {
	__Call(Name, Args) {
		return 1
	}
}

_TRZ_Observers() {
	for Observer in [5, "", "text", _TRZ_AnswersAnything()]
		AssertEqual(0, _ConfigTransitionAcknowledgeNoop(Observer, "p", "c", 1), Type(Observer))
	AssertEqual(1, _ConfigTransitionAcknowledgeNoop(0, "p", "c", 1), "no observer at all")
}
Test("config journal execute: only a real observer can acknowledge a file (journal-observer-type)",
	_TRZ_Observers)

_TRZ_Verify() {
	Path := _TJF_Path("rewrite")
	Fix := _TRZ_Setup()
	_TRZ_Is("ok|verified_old|", _ConfigTransitionVerifySide(Fix.record, Fix.port, "old"))
	_TRZ_Is("fatal|target_hash_conflict|Target did not settle to the journal's new hash: '" . Path . "'.",
		_ConfigTransitionVerifySide(Fix.record, Fix.port, "new"))
	Fix := _TRZ_Setup("exists", Path, _TJF_No)
	_TRZ_Is(_TCV_Unseen(Path), _ConfigTransitionVerifySide(Fix.record, Fix.port, "old"), false)
}
Test("config journal execute: the final reading names the file that did not settle (journal-verify-answers)",
	_TRZ_Verify)





; ===========================
; ===========================
; ======= 4/ Applying =======
; ===========================
; ===========================

_TRZ_Apply() {
	_TRZ_Is("fatal|invalid_arguments|", ConfigTransitionApply(_TJF_Locator(), Map()), false)
	Fix := _TRZ_Setup()
	_TRZ_Is("ok|committed_new|", ConfigTransitionApply(_TJF_Locator(), Fix.port))
	_TRZ_Is("fatal|phase_conflict|Apply requires the prepared phase.",
		ConfigTransitionApply(_TJF_Locator(), Fix.port))
	; The journal is replaced twice: applying, then committed
	Fix := _TRZ_Setup("move_replace", _TWA_Wal(), _TJF_Zero, 2)
	_TRZ_Is("retry|wal_phase_publish_failed|" . _TWA_Refused("move_replace"),
		ConfigTransitionApply(_TJF_Locator(), Fix.port), false)
	Temp := _TRZ_Artifact("rewrite", "new") . ".tmp"
	Fix := _TRZ_Setup("delete", Temp, _TJF_Zero)
	_CTT_SetFile(Fix.store, Temp, "torn")
	_TRZ_Is("retry|temp_discard_failed|" . _TWA_Refused("delete"),
		ConfigTransitionApply(_TJF_Locator(), Fix.port))
	AssertEqual("old", _TJF_Side(Fix.store), "nothing is applied over a torn copy")
	; A transition that changes nothing needs no observer
	Store := _CTT_NewStore(), Port := _CTT_Port(Store)
	_CTT_SetFile(Store, "D:\config\a.toml", "same")
	ConfigTransitionPrepare(_TJF_Locator(), [_TJP_Spec("new_content", "same")], Port, "tjf")
	_TRZ_Is("ok|committed_new|", ConfigTransitionApply(_TJF_Locator(), Port))
	_TRZ_Is("ok|recovered_new|", ConfigTransitionRecover(_TJF_Locator(), Port))
}
Test("config journal apply: each outcome is answered in full (journal-apply-answers)",
	_TRZ_Apply)
