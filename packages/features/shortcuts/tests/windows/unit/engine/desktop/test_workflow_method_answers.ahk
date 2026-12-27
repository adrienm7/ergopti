; tests/unit/shortcuts/engine/desktop/test_workflow_method_answers.ahk

; ==============================================================================
; MODULE: Workflow Method Answers
; DESCRIPTION:
; What single methods of the Windows workflow engine answer to inputs a whole
; run does not give them: an expansion that fails, a screen refusal that names
; no reason, a run that ends for a state no longer held, an outcome without a
; step, and the digest of empty parts.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Interpreter =====================
; ============================================
; ============================================

_TWMA_Expansions() {
	Run := _TWRS_Run([])
	Ended := 0
	Answer := Run.Expand("{{x}}", "1", "type_text", &Ended)
	AssertTrue((Answer is Integer) && Answer == 0, "a failed expansion answers 0")
	AssertEqual("unknown_variable", Ended["reason"])
	for Condition in [Map("type", "app_front", "app", "{{x}}"),
			Map("type", "visible", "target", Map("type", "text", "text", "{{x}}"))] {
		Answer := _TWRS_Run([]).ExpandCondition(Condition, "1", &Ended)
		AssertTrue((Answer is Integer) && Answer == 0, Condition["type"] . " that cannot expand answers 0")
	}
	Run := _TWRS_Run([])
	Run.EnterBranch(Map("then", []), true, "1")
	AssertEqual(1, Run.Frames.Length, "an empty branch opens no frame")
}
Test("workflow methods: a failed expansion answers 0 and an empty branch nothing (workflow-methods)", _TWMA_Expansions)

; A catalogue whose untimed kind reads the deadline filed under the empty key.
_TWMA_EmptyTimeoutKey() {
	Catalogue := WorkflowCatalogue().Clone()
	Catalogue["kinds"] := Map("probe_kind", Map("fields", Map()))
	Timeouts := _TWRS_Timeouts()
	Timeouts[""] := 44
	Run := WorkflowRun(Map("workflow", Map("id", "w", "origin", "local", "steps", [Map("kind", "probe_kind")]),
		"catalogue", Catalogue, "timeouts", Timeouts))
	AssertEqual(44, Run.Next()["deadline_ms"])
}
Test("workflow methods: a kind without a timeout entry reads the empty key (workflow-methods)", _TWMA_EmptyTimeoutKey)




; ============================================
; ============================================
; ======= 2/ Screen ==========================
; ============================================
; ============================================

; A screen over a catalogue that tells a refusal without a reason apart.
_TWMA_Screen(World, Overrides := 0) {
	global WORKFLOW_SCREEN_PORTS
	Vision := Map()
	for Name in WORKFLOW_SCREEN_PORTS
		Vision[Name] := (*) => 0
	Vision["window_image"] := (Done) => Done.Call(Map("frame", 1, "scale", 1))
	Vision["after"] := (*) => (*) => 0
	if Overrides is Map
		for Name, Port in Overrides
			Vision[Name] := Port
	Catalogue := WorkflowCatalogue().Clone()
	Catalogue["screen_reasons"] := Map("", "no_reason", "template_unreadable", "unreadable")
	Catalogue["screen_reason_other"] := "other"
	return WorkflowScreen(Vision, Map("catalogue", Catalogue, "poll_ms", 5, "text_max_distance", 1, "threshold", 0.5))
}

_TWMA_Workflow(Data := "iVBORyBmYWtl") {
	return Map("id", "w", "images", Map("pic", Data))
}

_TWMA_Reasonless() {
	Refuse := (Args*) => Args[Args.Length].Call(0)
	Give := (Args*) => Args[Args.Length].Call(Map())
	Picture := Map("type", "image", "image", "pic")
	Text := Map("type", "text", "text", "OK")
	Cases := [["click_target", Map("target", Text), Map("window_image", Refuse)],
		["click_target", Map("target", Picture), Map("template", Refuse)],
		["click_target", Map("target", Text), Map("recognize", Refuse)],
		["capture", Map("mode", "full"), Map("capture", Refuse)],
		["capture", Map("mode", "full"), Map("capture", Give, "save", Refuse)],
		["ocr", Map("mode", "full"), Map("capture", Give, "recognize", Refuse)]]
	for Index, Row in Cases {
		Results := []
		Name := Row[1]
		_TWMA_Screen(0, Row[3]).%Name%(Row[2], (Result) => Results.Push(Result), _TWMA_Workflow())
		AssertEqual(1, Results.Length, "case " . Index)
		AssertEqual("no_reason", Results[1]["reason"], "case " . Index)
	}
}
Test("workflow methods: a refusal naming no reason is mapped as one (workflow-methods)", _TWMA_Reasonless)

_TWMA_Keep(Seen, Args*) {
	Seen.Push(Args)
}

_TWMA_Refused(Seen, Reason, Label) {
	Args := Seen.Pop()
	AssertTrue((Args[1] is Integer) && Args[1] == 0, Label . ": no point")
	AssertEqual(Reason, Args[2], Label)
}

_TWMA_NoPoint() {
	Seen := []
	Done := _TWMA_Keep.Bind(Seen)
	Guard := WorkflowScreenAnswer(Done)
	Screen := _TWMA_Screen(0, Map("match", (Image, Templates, Matched) =>
		Matched.Call([], Map("workflow_image", "template_uniform"))))
	Picture := Map("type", "image", "image", "pic")
	Screen.FindIn(Picture, _TWMA_Workflow(), Guard, Done, 0, "why")
	_TWMA_Refused(Seen, "why", "no window")
	Screen.FindIn(Picture, _TWMA_Workflow("!!!!"), Guard, Done, Map())
	_TWMA_Refused(Seen, "template_unreadable", "bytes that do not decode")
	Screen.MatchIn(Map(), Guard, Done, 0, "why")
	_TWMA_Refused(Seen, "why", "no template")
	Screen.Matched(Map(), Guard, Done, [], Map("workflow_image", "why"))
	_TWMA_Refused(Seen, "why", "a refused match")
	Screen.ReadIn(Map(), Map(), Guard, Done, 0, "why")
	_TWMA_Refused(Seen, "why", "no words")
	Results := []
	Screen.Looked(Picture, _TWMA_Workflow(), WorkflowScreenAnswer((Result) => Results.Push(Result)), 0, 0)
	AssertEqual("no_reason", Results[1]["reason"], "a look refused without a reason")
}
Test("workflow methods: a screen refusal hands no point and its reason (workflow-methods)", _TWMA_NoPoint)




; ============================================
; ============================================
; ======= 3/ Runner, owner and model =========
; ============================================
; ============================================

_TWMA_ForeignEnd(World) {
	Flow := _TWRC_Workflow([_TWRC_Set("a")])
	World.Runner.Start(Flow)
	World.Runner.Finish({ Workflow: Flow, CancelTimer: 0 }, Map("op", "done"))
	AssertTrue(World.Runner.IsRunning("w"), "ending another run of the id leaves the held one")
}
Test("workflow methods: the end of a run no longer held keeps the current one (workflow-methods)",
	_TWRC_Logged.Bind(_TWMA_ForeignEnd))

_TWMA_NestedAnswers() {
	H := _TWFR_Harness(_TWFR_Files("[" . _TWFR_Typed("a") . "]"))
	Results := []
	Done := (Result) => Results.Push(Result)
	H.Owner.RunNested(Map("parameter", "wf_9"), Done, Map("id", "wf_1"))
	Effect := Map()
	H.Owner.Children[Effect] := "wf_2"
	H.Owner.Parents["wf_2"] := "wf_1"
	H.Owner.NestedEnded(Effect, Done, "wf_1", "wf_2", Map("op", "failed"))
	AssertEqual(2, Results.Length)
	for Result in Results {
		AssertEqual(false, Result["ok"])
		AssertEqual("step_failed", Result["reason"])
	}
}
Test("workflow methods: a nested run that fails answers step_failed (workflow-methods)", _TWMA_NestedAnswers)

_TWMA_BareOutcome() {
	H := _TWFR_Harness(Map())
	H.Owner.OnEnd(Map("id", "w", "name", "N"), Map("op", "failed"))
	AssertEqual("<workflows.notice.failed>N|?|<workflows.step.>{1}|{2}|{3}|{4}|<workflows.reason.>{1}|{2}|{3}|{4}",
		H.World.Notices[1], "an outcome without a step names none")
}
Test("workflow methods: an outcome without a step is told as unknown (workflow-methods)", _TWMA_BareOutcome)

_TWMA_NoListener() {
	H := _TWFR_Harness(_TWFR_Files('[{"kind":"wait","duration_ms":5}]'))
	AssertTrue(H.Owner.Start("wf_1"))
	AssertEqual(0, H.Owner.Listeners.Count, "a start without a listener keeps none")
	H.Owner.AbortAll()
}
Test("workflow methods: a start without a listener keeps none (workflow-methods)", _TWMA_NoListener)

_TWMA_ModelAnswers() {
	Catalogue := WorkflowCatalogue().Clone()
	Catalogue.Delete("png_base64_prefix")
	Result := WorkflowValidate(Map("id", "w", "name", "n", "origin", "local", "steps", []), Catalogue, Map())
	AssertEqual(true, Result["ok"], "a workflow without images reads no image rule")
	; SHA-256 of one NUL byte: an empty id and an empty command, computed outside AutoHotkey.
	AssertEqual("6e340b9cffb37a989ca544e6bb780a2c78901d3fb33738768511a30617afa01d", WorkflowShellDigest(Map("id", "", "steps", [Map("kind", "shell", "command", "")]),
		WorkflowCatalogue()), "empty parts add no byte")
}
Test("workflow methods: no image rule without images, and empty digest parts (workflow-methods)", _TWMA_ModelAnswers)
