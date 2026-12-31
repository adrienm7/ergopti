; tests/unit/diagnostics/engine/field_run/test_field_run_in_app_edges.ahk

; ==============================================================================
; MODULE: Field Run In-App Edge Tests (Windows)
; DESCRIPTION:
; What a finished or stopped run writes and logs, how its files are replaced, what a
; session is started with, and which run the next start tells.
; ==============================================================================

#Requires AutoHotkey v2.0

; ## 1/ A Run From The Menu

; A session of its own in a fresh folder: Body(Session, Folder).
_FRIA_Session(Body, Passing := true) {
	Folder := _FRSB_Folder(), Session := 0
	try {
		Session := _FRSB_Session(Folder, Passing ? _FRSB_Passing() : Map("a", (*) => 0, "b", (*) => 0))
		Session.Start()
		Body.Call(Session, Folder)
	} finally _FRSB_Cleanup(Session, Folder)
}

_FRIA_Done(Session, Folder) {
	_FRSB_Send(Session, _FRSB_Request("r-members"))
	Path := Session.Path("results") . "\r-members\done.json"
	AssertTrue(_FRSB_WaitFor(Path))
	Done := _FRSB_Read(Path)
	AssertEqual("1|r-members|4321", Done["schema"] . "|" . Done["request_id"] . "|" . Done["pid"])
	AssertTrue(Done["elapsed_ms"] >= 0 && Done["elapsed_ms"] < TEST_NATIVE_SETTLE_TIMEOUT_MS)
	for Name in ["started_at", "finished_at"]
		AssertTrue(RegExMatch(Done[Name], "^\d{4}-\d\d-\d\dT") > 0, Name)
	AssertTrue(_CRWT_WaitUntil(() => InStr(_ENR_Logged(), "Field run r-members finished.")))
}
Test("field run in-app: a finished run tells who ran it and when (field-run-in-app-done)",
	_LEX_Isolated.Bind(_FRIA_Session.Bind(_FRIA_Done)))

_FRIA_Cancel(Session, Folder) {
	Started := Session.SubmitInApp(Map(), &Reason)
	Id := Started["request_id"]
	AssertTrue(Session.CancelInApp())
	Logged := _ENR_Logged()
	AssertContains(Logged, "In-app field run " . Id . " requested from the menu.")
	AssertTrue(RegExMatch(Logged, "\[WARNING\] \[FieldRun\] Field run " . Id . " cut short by a \w+ \(user_\w+\) during step 'first'; "
		. "closed as interrupted\.") > 0)
	AssertTrue(RegExMatch(Logged, "In-app field run " . Id . " \w+ by the person\.") > 0)
	AssertFalse(InStr(Logged, Id . " finished"), "a run that was stopped did not finish")
}
Test("field run in-app: a run the person stops is logged as such (field-run-in-app-cancel)",
	_LEX_Isolated.Bind(_FRIA_Session.Bind(_FRIA_Cancel, false)))

_FRIA_BadId(Session, Folder) {
	Session.Spec["request_id_pattern"] := "^never$"
	Said := _LXO_Message(() => Session.SubmitInApp(Map(), &Reason))
	AssertTrue(RegExMatch(Said, "^The in-app field run id breaks the shared rule: app-\d{8}T\d{6}Z$") > 0, Said)
	AssertFalse(IsObject(Session.Run))
}
Test("field run in-app: an id outside the shared rule starts nothing (field-run-in-app-id)", _FRIA_Session.Bind(_FRIA_BadId))





; =======================================
; =======================================
; ======= 2/ Files Replaced Whole =======
; =======================================
; =======================================

_FRIA_Publish() {
	Asked := []
	Publish() {
		FieldRun_PublishText("D:\r.json", "text", 9)
	}
	Failed(Moved, Written) {
		Move(Self, From, To, &Code) {
			Asked.Push("move " . From . " " . To), Code := 5
			return Moved
		}
		try _HCPW_WithStubs([[FSWriteDurable, (Path, Text) => (Asked.Push("write " . Path . " " . Text), Written)],
			[FSDelete, (Path) => Asked.Push("delete " . Path)]], () => _LXO_With(FSAtomicMoveReplace, Move, Publish))
		catch as Err
			return Err
		return 0
	}
	AssertEqual(0, Failed(true, true))
	AssertEqual("write D:\r.json.tmp-9 text|move D:\r.json.tmp-9 D:\r.json|", _CWL_Join(Asked))
	AssertEqual("The field run file could not be staged: D:\r.json", Failed(true, false).Message)
	Asked.Length := 0
	Refused := Failed(false, true)
	AssertEqual("delete D:\r.json.tmp-9", Asked[3], "no staged copy is left")
	AssertEqual("5|FieldRun_PublishText|The field run file could not be published: D:\r.json",
		Refused.Number . "|" . Refused.What . "|" . Refused.Extra)
}
Test("field run in-app: a file that cannot be replaced says which (field-run-in-app-publish)", _FRIA_Publish)





; ============================
; ============================
; ======= 3/ The Owner =======
; ============================
; ============================

; Runs Body(Root) with no session and a root folder of its own.
_FRIA_Owner(Body) {
	global _FieldRun
	Previous := _FieldRun, Root := _FRD_Folder()
	try {
		_FieldRun := 0
		Body.Call(Root)
	} finally {
		if IsObject(_FieldRun)
			FieldRun_Stop()
		_FieldRun := Previous
		try DirDelete(Root, true)
	}
}

_FRIA_Developer(Root) {
	global _FieldRun, _DriverDir
	AssertEqual("The field run runs only in developer source mode.", _LXO_Message(() => FieldRun_Start("", 0)))
	Steps := Root . "\apps\" . StrReplace(SubStr(_FRI_Spec()["steps_file"]["windows"], 6), "/", "\")
	AssertEqual("The field run steps could not be read: " . Steps, _LXO_Message(() => FieldRun_Start(Root, 0)),
		"a missing file is told by its Windows path")
	SplitPath(Steps, , &StepsDir)
	DirCreate(StepsDir)
	FileCopy(_DriverDir . "\diagnostics\data\field_run_steps.json", Steps)
	Reload := () => false
	FieldRun_Start(Root, Reload)
	AssertTrue(_FieldRun.Deps["reload"] == Reload, "a reload step asks the reload owner")
	_FRIA_Deps(_FieldRun)
	AssertEqual("The field run already has an owner.", _LXO_Message(() => FieldRun_Start(Root, Reload)))
	Count := _FieldRun.Steps["steps"].Length
	FieldRun_Stop()
	Logged := _ENR_Logged()
	AssertContains(Logged, "[START] [FieldRun] Starting the developer field run…")
	AssertContains(Logged, "[SUCCESS] [FieldRun] Developer field run ready (" . Count . " step(s)).")
	AssertContains(Logged, "Developer field run retired.")
}
_FRIA_Deps(Session) {
	AssertTrue(Session.Deps["runners"].Count > 0, "its checks can run")
	AssertTrue(Session.Deps["reload_ms"] == ReloadTimingResult, "a timed reload is read back")
	AssertTrue(FileExist(Session.Path("ready")) != "", "it is ready")
}
Test("field run in-app: a clone's session has its owner's collaborators (field-run-in-app-developer)",
	_LEX_Isolated.Bind(_FRIA_Owner.Bind(_FRIA_Developer)))

_FRIA_Installed(Root) {
	Installed := (Spec) => Root . "\installed"
	Reloads := []
	Session := _LXO_With(_FieldRun_InstalledFolder, (Self, Spec) => Installed.Call(Spec), FieldRun_StartInApp)
	_FRIA_Deps(Session)
	_LXO_With(ReloadPreservingSuspend, (*) => Reloads.Push(1), () => Session.Deps["reload"].Call())
	AssertEqual(1, Reloads.Length, "a reload step reloads the driver")
	Spec := Map("folder", Map("windows", Map("base", "FIELD_RUN_NO_SUCH_BASE", "segments", [])))
	AssertEqual("The in-app field run folder is unresolved: %FIELD_RUN_NO_SUCH_BASE% is empty.",
		_LXO_Message(_FieldRun_InstalledFolder.Bind(Spec)))
}
Test("field run in-app: an installed session has the same (field-run-in-app-installed)",
	_FRIA_Owner.Bind(_FRIA_Installed))





; =========================================
; =========================================
; ======= 4/ The Run Told Next Time =======
; =========================================
; =========================================

_FRIA_Latest() {
	Folder := _FRI_Folder()
	try {
		for Name in ["app-a", "app-_"]
			_FRI_Run(Folder, Name)
		AssertEqual("app-a", _FRI_Find(Folder)["request_id"], "the last by name, whatever order the folder gives")
	} finally DirDelete(Folder, true)
}
Test("field run in-app: the latest run is told, not the last listed (field-run-in-app-latest)", _FRIA_Latest)

_FRIA_Marker() {
	New := FieldRun_ReportedDone(Map("done", 0, "request_id", "r", "kind", "lost", "reason", "x", "step", ""), _FRI_Spec(), 9)
	AssertTrue(New["verdicts"] is Map && New["verdicts"].Count == 0)
	AssertTrue(New["order"] is Array && New["order"].Length == 0)
}
Test("field run in-app: a run without a marker is closed with no verdict (field-run-in-app-marker)", _FRIA_Marker)
