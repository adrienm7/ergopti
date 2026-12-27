; tests/unit/shortcuts/engine/desktop/test_workflow_run_state.ahk

; ==============================================================================
; MODULE: Workflow Run State
; DESCRIPTION:
; What one run of shortcuts/engine/workflows/interpreter.ahk answers outside
; the shared vectors: a run that cannot start says what it lacks, a misused run
; raises, an unknown variable stops the run at the step that names it, and the
; effects carry only what their step has. Also the binding a step lends to the
; action it runs (step_value.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

_TWRS_Timeouts() {
	return Map("step_timeout_ms", 10, "screen_step_timeout_ms", 20, "shell_timeout_ms", 30)
}

_TWRS_Run(Steps, Catalogue := 0, Origin := "local") {
	return WorkflowRun(Map("workflow", Map("id", "w", "origin", Origin, "steps", Steps),
		"catalogue", IsObject(Catalogue) ? Catalogue : WorkflowCatalogue(), "timeouts", _TWRS_Timeouts()))
}

; The error Fn raises, checked for its class, message and the function it names.
_TWRS_Raises(Fn, Class, Message, What) {
	try Fn.Call()
	catch Any as Err {
		AssertEqual(Class, Type(Err), Message)
		AssertEqual(Message, Err.Message)
		AssertContains(Err.What, What, "the error names the function that refused")
		return
	}
	Assert(false, "nothing was raised: " . Message)
}




; ============================================
; ============================================
; ======= 2/ Start and misuse ================
; ============================================
; ============================================

_TWRS_Start(Options) {
	return WorkflowRun(Options)
}

_TWRS_CannotStart() {
	Full := Map("workflow", Map("id", "w", "origin", "local", "steps", []), "catalogue", WorkflowCatalogue(),
		"timeouts", _TWRS_Timeouts())
	Lacking := [0]
	for Name in ["workflow", "catalogue", "timeouts"] {
		Partial := Full.Clone()
		Partial.Delete(Name)
		Lacking.Push(Partial)
	}
	for Options in Lacking
		_TWRS_Raises(_TWRS_Start.Bind(Options), "TypeError",
			"A workflow run needs its workflow, catalogue and timeouts.", "__New")
	Catalogue := WorkflowCatalogue().Clone()
	for Declared, Named in Map('{"fields":{},"timeout":"absent_ms"}', "absent_ms", '{"fields":{}}', "") {
		Catalogue["kinds"] := Map("probe_kind", JsonParse(Declared))
		_TWRS_Raises(_TWRS_Start.Bind(Map("workflow", Full["workflow"], "catalogue", Catalogue,
			"timeouts", _TWRS_Timeouts())), "ValueError",
			"A workflow run needs the timeout " . Named . " of probe_kind.", "__New")
	}
}
Test("workflow run: a run that lacks a part says which and does not start (workflow-run)", _TWRS_CannotStart)

_TWRS_Untimed() {
	Catalogue := WorkflowCatalogue().Clone()
	Catalogue["kinds"] := Map("probe_kind", JsonParse('{"fields":{},"timeout":null}'))
	Effect := _TWRS_Run([Map("kind", "probe_kind")], Catalogue).Next()
	AssertEqual("probe_kind", Effect["op"])
	AssertFalse(Effect.Has("deadline_ms"), "a kind without a registry timeout has no deadline")
	AssertFalse(Effect.Has("environment"), "only a shell step carries the variables")
}
Test("workflow run: a kind without a timeout runs without a deadline (workflow-run)", _TWRS_Untimed)

_TWRS_FreshAndDone() {
	Run := _TWRS_Run([])
	Fresh := Run.Outcome()
	AssertEqual(1, Fresh.Count, "a run not yet ended has no reason, path or kind")
	AssertEqual("running", Fresh["op"])
	AssertEqual("w", Run.Workflow["id"], "a run tells its workflow")
	Done := Run.Next()
	AssertEqual(1, Done.Count)
	AssertEqual("done", Done["op"])
}
Test("workflow run: an outcome holds only what it knows (workflow-run)", _TWRS_FreshAndDone)

_TWRS_Misused() {
	Run := _TWRS_Run([Map("kind", "clipboard_set", "text", "a"), Map("kind", "clipboard_set", "text", "b")])
	_TWRS_Raises(() => Run.Complete(Map("ok", true)), "Error", "No workflow effect is pending.", "Complete")
	Run.Next()
	_TWRS_Raises(() => Run.Next(), "Error", "A workflow effect is still pending.", "Next")
	for Result in [0, Map("value", 1)]
		_TWRS_Raises(ObjBindMethod(Run, "Complete", Result), "TypeError", "A workflow result needs ok.", "Complete")
	_TWRS_Raises(() => Run.Complete(Map("ok", false, "reason", "no_such")), "ValueError",
		"Undeclared workflow run reason no_such.", "Finish")
}
Test("workflow run: a misused run raises and names the misuse (workflow-run)", _TWRS_Misused)

_TWRS_Aborted() {
	Run := _TWRS_Run([])
	Run.Abort()
	Outcome := Run.Next()
	AssertEqual("aborted", Outcome["op"])
	AssertFalse(Outcome.Has("path"), "a run stopped between steps names none")
	AssertFalse(Outcome.Has("kind"))
	Run := _TWRS_Run([Map("kind", "clipboard_set", "text", "a")])
	Run.Next()
	Run.Abort()
	AssertEqual("1", Run.Outcome()["path"], "a run stopped during a step names it")
	AssertEqual("clipboard_set", Run.Outcome()["kind"])
	AssertEqual(0, Run.Frames.Length, "an ended run holds no step")
	AssertFalse(IsObject(Run.Pending), "nor a pending effect")
}
Test("workflow run: an abort names the pending step only (workflow-run)", _TWRS_Aborted)

_TWRS_ImportedWithoutCommands() {
	Run := _TWRS_Run([Map("kind", "clipboard_set", "text", "a")], , "import")
	AssertFalse(Run.Approved, "an import nobody approved stays unapproved")
}
Test("workflow run: an import without commands is not approved by default (workflow-run)",
	_TWRS_ImportedWithoutCommands)




; ============================================
; ============================================
; ======= 3/ Variables and effects ===========
; ============================================
; ============================================

_TWRS_UnknownVariable() {
	Target := Map("type", "text", "text", "{{nope}}")
	Cases := Map(
		"set_variable", Map("kind", "set_variable", "name", "a", "value", "{{nope}}"),
		"type_text", Map("kind", "type_text", "text", "{{nope}}"),
		"wait_for", Map("kind", "wait_for", "target", Target, "timeout_ms", 1),
		"if", Map("kind", "if", "condition", Map("type", "app_front", "app", "{{nope}}")))
	Cases2 := [Map("kind", "if", "condition", Map("type", "visible", "target", Target))]
	for Kind, Step in Cases
		Cases2.Push(Step)
	for Step in Cases2 {
		Run := _TWRS_Run([Step, Map("kind", "clipboard_set", "text", "never")])
		Outcome := Run.Next()
		AssertTrue(Outcome is Map, Step["kind"])
		AssertEqual("failed", Outcome["op"], Step["kind"])
		AssertEqual("unknown_variable", Outcome["reason"], Step["kind"])
		AssertEqual("1", Outcome["path"], Step["kind"])
		AssertEqual(Step["kind"], Outcome["kind"])
	}
	AssertEqual("{{nope}}", Target["text"], "the workflow's own target is not written")
}
Test("workflow run: an unknown variable stops at the step that names it (workflow-run)", _TWRS_UnknownVariable)

_TWRS_Effects() {
	Run := _TWRS_Run([Map("kind", "set_variable", "name", "app", "value", "Notes"),
		Map("kind", "if", "condition", Map("type", "app_front", "app", "{{app}}"),
			"then", [Map("kind", "clipboard_set", "text", "yes")], "else", [Map("kind", "clipboard_set", "text", "no")]),
		Map("kind", "clipboard_get", "into", "got"),
		Map("kind", "type_text", "text", "<{{got}}>"),
		Map("kind", "run_action", "action", "run_workflow", "parameter", "other")])
	Probe := Run.Next()
	AssertEqual("probe", Probe["op"])
	AssertEqual("if", Probe["kind"])
	AssertEqual("2", Probe["path"])
	AssertEqual("Notes", Probe["condition"]["app"], "the condition's variables are expanded")
	Run.Complete(Map("ok", true))
	Effect := Run.Next()
	AssertEqual("no", Effect["text"], "a probe without a value takes the else branch")
	AssertEqual("clipboard_set", Effect["kind"])
	AssertFalse(Effect.Has("environment"))
	Run.Complete(Map("ok", true))
	Run.Next()
	Run.Complete(Map("ok", true))
	AssertEqual("<>", Run.Next()["text"], "a step that answered no value leaves an empty variable")
	Run.Complete(Map("ok", true))
	Nested := Run.Next()
	AssertEqual("run_action", Nested["op"])
	AssertFalse(Nested.Has("deadline_ms"), "another workflow has the deadlines of its own steps")
}
Test("workflow run: effects carry their step's expanded fields only (workflow-run)", _TWRS_Effects)

_TWRS_Copy() {
	Source := Map("list", [1, Map("k", "v")], "text", "t")
	Copy := _WorkflowCopy(Source)
	AssertFalse(Copy == Source)
	AssertFalse(Copy["list"] == Source["list"])
	AssertFalse(Copy["list"][2] == Source["list"][2])
	AssertEqual(2, Copy["list"].Length)
	AssertEqual(1, Copy["list"][1])
	AssertEqual("v", Copy["list"][2]["k"])
	AssertEqual("t", Copy["text"])
}
Test("workflow run: an effect is a deep copy of its step (workflow-run)", _TWRS_Copy)

_TWRS_Matches() {
	for Row in [["equals", "", "", true], ["contains", "abc", "", true], ["contains", "abc", "a", true],
			["contains", "abc", "B", false], ["starts_with", "abc", "ab", true], ["empty", "x", "", false]]
		AssertEqual(Row[4], !!WorkflowMatches(Row[2], Map("op", Row[1], "value", Row[3])),
			Row[1] . " " . Row[2] . " " . Row[3])
	AssertTrue(WorkflowMatches("", Map("op", "equals")), "a condition without a value compares with nothing")
	_TWRS_Raises(() => WorkflowMatches("a", Map("op", "Equals", "value", "a")), "ValueError",
		"No workflow condition operator Equals.", "WorkflowMatches")
}
Test("workflow run: a matches condition compares literally, case included (workflow-run)", _TWRS_Matches)




; ============================================
; ============================================
; ======= 4/ Step values =====================
; ============================================
; ============================================

_TWRS_StepBinding() {
	Seen := []
	Before := WorkflowStepValue.Count
	Answer := WorkflowStepWithValue("send_shortcut", "ctrl+a", (Binding) => (
		Seen.Push(Binding, WorkflowStepValueOf(Binding, "send_shortcut"), WorkflowStepValueOf(Binding, "open"),
			WorkflowStepValueOf(Binding . "0", "send_shortcut")), "answered"))
	AssertEqual("answered", Answer)
	AssertEqual(Before + 1, WorkflowStepValue.Count, "each step is one new binding")
	AssertEqual(GestureBindingId("workflow_step", Before + 1), Seen[1])
	AssertEqual("ctrl+a", Seen[2])
	AssertEqual("", Seen[3], "another action has no value")
	AssertEqual("", Seen[4], "another binding has no value")
	AssertEqual("", WorkflowStepValueOf(Seen[1], "send_shortcut"), "nothing outlives the step")
	AssertTrue(WorkflowStepIsBinding(Seen[1]))
	AssertFalse(WorkflowStepIsBinding(GestureBindingId("gesture", "tap")))
	AssertFalse(WorkflowStepIsBinding("x" . Seen[1]), "the scope starts the id")
	AssertFalse(WorkflowStepIsBinding(StrUpper(Seen[1])), "a binding id is told apart by case")
	AssertFalse(WorkflowStepIsBinding(0))
}
Test("workflow run: a step lends its value to one binding while it runs (workflow-run)", _TWRS_StepBinding)
