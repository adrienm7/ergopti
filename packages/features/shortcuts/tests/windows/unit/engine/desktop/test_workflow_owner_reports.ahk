; tests/unit/shortcuts/engine/desktop/test_workflow_owner_reports.ahk

; ==============================================================================
; MODULE: Workflow Owner Reports
; DESCRIPTION:
; What the WorkflowOwner of shortcuts/engine/workflows/runner.ahk tells the
; user and its caller: a start that cannot happen says why, a second start or
; test run keeps the running one's listener, a listener is told once, and a
; step that runs another workflow reports its failure. The harness is that of
; test_runner.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

; Runs Body over an owner with a captured log.
_TWOR_Run(Files, Body) {
	H := _TWFR_Harness(Files)
	H.Lines := []
	LoggerSetTestSink((Line) => H.Lines.Push(Line))
	try Body.Call(H)
	finally LoggerClearTestSink()
}

_TWOR_Logged(H, Needle) {
	Count := 0
	for Line in H.Lines
		if InStr(Line, Needle, true)
			Count++
	return Count
}

_TWOR_Test(Name, Files, Body) {
	Test("workflow owner: " . Name . " (workflow-owner-reports)", () => _TWOR_Run(Files.Call(), Body))
}

_TWOR_Waiting() {
	return _TWFR_Files('[{"kind":"wait","duration_ms":5}]')
}

_TWOR_Listener(Seen) {
	return Map("on_step", (Effect) => Seen.Push("step " . Effect["path"]),
		"on_end", (Outcome) => Seen.Push("end " . Outcome["op"]))
}

_TWOR_Seen(Seen) {
	Out := ""
	for Item in Seen
		Out .= (Out == "" ? "" : ",") . Item
	return Out
}

_TWOR_Build(Ports) {
	return WorkflowOwner(Ports)
}

_TWOR_Construction() {
	Full := Map("after", (*) => 0, "translate", (*) => "", "notify", (*) => 0,
		"store", Map(), "effects", {}, "timeouts", Map())
	Partial := Full.Clone()
	Partial.Delete("notify")
	_TWST_Raises(_TWOR_Build.Bind(Partial), "ValueError", "A workflow owner needs the port notify.", "__New")
	for Name in ["store", "effects", "timeouts"] {
		Partial := Full.Clone()
		Partial.Delete(Name)
		_TWST_Raises(_TWOR_Build.Bind(Partial), "ValueError",
			"A workflow owner needs its store, effect and deadline ports.", "__New")
	}
}
Test("workflow owner: an owner without its ports is refused (workflow-owner-reports)", _TWOR_Construction)




; ============================================
; ============================================
; ======= 2/ Refused starts ==================
; ============================================
; ============================================

_TWOR_Missing(H) {
	AssertEqual(false, H.Owner.Start("gone"))
	AssertEqual(1, H.World.Notices.Length)
	AssertEqual(1, _TWOR_Logged(H, "[WARNING] [Workflows] Workflow gone is assigned but no longer exists."))
	AssertEqual(false, H.Owner.RunAction(Map()))
	AssertEqual(false, H.Owner.RunAction(Map("id", "a b")))
	AssertTrue(_TWOR_Logged(H, "run_workflow ignored: no valid workflow is stored for the binding.") >= 1)
	AssertEqual(1, H.World.Notices.Length)
}
_TWOR_Test("a missing workflow or binding is logged", () => Map(), _TWOR_Missing)

_TWOR_Invalid(H) {
	AssertEqual(false, H.Owner.Start("wf_1"))
	AssertEqual(1, _TWOR_Logged(H,
		"[ERROR] [Workflows] workflows.json is invalid (not_object at ): workflow wf_1 not run."))
	AssertContains(H.World.Notices[1], "<workflows.notice.file_invalid><workflows.refusal.not_object>")
	AssertContains(H.World.Notices[1], "|/|{3}", "a refusal of the whole file points at its root")
	Choices := H.Owner.Choices()
	AssertTrue((Choices is Integer) && Choices == 0)
	AssertEqual(2, H.World.Notices.Length, "the editor's choices say it too")
}
_TWOR_Test("an unreadable file is told and offers no choice", () => Map("C:\cfg\workflows.json", "{broken"),
	_TWOR_Invalid)

_TWOR_SecondStart(H) {
	Seen := [], Other := []
	AssertEqual(true, H.Owner.Start("wf_1", _TWOR_Listener(Seen)))
	AssertTrue(H.Owner.IsRunning())
	AssertEqual(false, H.Owner.Start("wf_1", _TWOR_Listener(Other)))
	AssertEqual(1, _TWOR_Logged(H, "Workflow wf_1 is already running; this start is ignored."))
	Refusal := "stale"
	Workflow := H.Owner.Store.Find("wf_1")
	AssertEqual(false, H.Owner.TestRun(Workflow, _TWOR_Listener(Other), &Refusal))
	AssertEqual(0, Refusal, "a running workflow is not an invalid one")
	AssertEqual(false, H.Owner.Begin(Workflow, _TWOR_Listener(Other)))
	AssertEqual(0, H.Owner.Listeners.Count, "a refused begin keeps no listener")
	_TWFR_Fire(H.World, 5)
	AssertEqual(0, Other.Length, "a refused start is told nothing")
}
_TWOR_Test("a second start of a running workflow is refused", _TWOR_Waiting, _TWOR_SecondStart)

_TWOR_ListenerKept(H) {
	Seen := [], Other := []
	H.Owner.Start("wf_1", _TWOR_Listener(Seen))
	H.Owner.Start("wf_1", _TWOR_Listener(Other))
	H.Owner.TestRun(H.Owner.Store.Find("wf_1"), _TWOR_Listener(Other))
	_TWFR_Fire(H.World, 5)
	AssertEqual("step 1,end done", _TWOR_Seen(Seen), "the running one still reports to its own listener")
	AssertEqual(0, Other.Length)
}
_TWOR_Test("a refused start leaves the running listener", _TWOR_Waiting, _TWOR_ListenerKept)

_TWOR_ListenerOnce(H) {
	Seen := []
	H.Owner.Start("wf_1", _TWOR_Listener(Seen))
	_TWFR_Fire(H.World, 5)
	H.Owner.Start("wf_1")
	_TWFR_Fire(H.World, 5)
	AssertEqual("step 1,end done", _TWOR_Seen(Seen), "a listener follows one run")
}
_TWOR_Test("a listener is dropped with its run", _TWOR_Waiting, _TWOR_ListenerOnce)

_TWOR_TestRunInvalid(H) {
	Refusal := 0
	Bad := JsonParseLossless('{"id":"wf_1","name":"n","origin":"local","steps":5}')
	AssertEqual(false, H.Owner.TestRun(Bad, 0, &Refusal))
	AssertEqual("bad_type", Refusal["reason"])
	AssertEqual("/steps", Refusal["path"])
	AssertFalse(H.Owner.IsRunning())
}
_TWOR_Test("a test run of an invalid workflow answers its refusal", () => Map(), _TWOR_TestRunInvalid)

_TWOR_Stopped(H) {
	H.Owner.Start("wf_1")
	H.Owner.Stop()
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(1, _TWOR_Logged(H, "Workflow owner stopped; 1 running workflow(s) aborted."))
}
_TWOR_Test("stopping the owner aborts and logs", _TWOR_Waiting, _TWOR_Stopped)




; ============================================
; ============================================
; ======= 3/ Nested runs =====================
; ============================================
; ============================================

_TWOR_NestedMissing(H) {
	H.Owner.Start("wf_1")
	AssertEqual(2, H.World.Notices.Length, "the missing one, then the step that wanted it")
	AssertContains(H.World.Notices[1], "<workflows.notice.missing>wf_9")
	AssertContains(H.World.Notices[2], "<workflows.notice.failed>")
	AssertContains(H.World.Notices[2], "<workflows.reason.step_failed>")
	AssertFalse(H.Owner.IsRunning())
	AssertEqual(0, H.Owner.Parents.Count, "no parent is remembered")
	AssertEqual(0, H.Owner.Children.Count)
	AssertEqual("", _TWFR_TypedTexts(H.World))
}
_TWOR_Test("a step that runs a missing workflow fails",
	() => _TWFR_Files("[" . _TWFR_Runs("wf_9") . "," . _TWFR_Typed("never") . "]"), _TWOR_NestedMissing)

_TWOR_NoParameter(H) {
	H.Owner.Start("wf_1")
	AssertEqual(1, H.World.Notices.Length)
	AssertContains(H.World.Notices[1], "<workflows.reason.step_failed>")
}
_TWOR_Test("a run step without a workflow fails at once",
	() => _TWFR_Files('[{"kind":"run_action","action":"run_workflow"}]'), _TWOR_NoParameter)

_TWOR_NestedBusy(H) {
	H.Owner.Start("wf_2")
	H.Owner.Start("wf_1")
	AssertEqual(1, H.World.Notices.Length)
	AssertContains(H.World.Notices[1], "<workflows.reason.already_running>")
	AssertTrue(H.Owner.IsRunning("wf_2"), "the one already running goes on")
}
_TWOR_Test("a step cannot run a workflow already running",
	() => _TWFR_Files("[" . _TWFR_Runs("wf_2") . "]", '[{"kind":"wait","duration_ms":5}]'), _TWOR_NestedBusy)

_TWOR_NestedFails(H) {
	H.Owner.Start("wf_1")
	AssertEqual(2, H.World.Notices.Length, "each of the two says its failing step")
	AssertContains(H.World.Notices[2], "<workflows.reason.step_failed>")
	AssertEqual(0, H.Owner.Parents.Count)
	AssertEqual(0, H.Owner.Children.Count)
	AssertEqual("", _TWFR_TypedTexts(H.World))
}
_TWOR_Test("a failed child fails the step that ran it",
	() => _TWFR_Files("[" . _TWFR_Runs("wf_2") . "," . _TWFR_Typed("never") . "]",
		'[{"kind":"type_text","text":"{{nope}}"}]'), _TWOR_NestedFails)

_TWOR_NestedDone(H) {
	H.Owner.Start("wf_1")
	AssertEqual(0, H.Owner.Parents.Count, "an ended child has no parent left")
	AssertEqual(0, H.Owner.Children.Count)
	AssertEqual("in,after", _TWFR_TypedTexts(H.World))
}
_TWOR_Test("a finished child is forgotten",
	() => _TWFR_Files("[" . _TWFR_Runs("wf_2") . "," . _TWFR_Typed("after") . "]", "[" . _TWFR_Typed("in") . "]"),
	_TWOR_NestedDone)
