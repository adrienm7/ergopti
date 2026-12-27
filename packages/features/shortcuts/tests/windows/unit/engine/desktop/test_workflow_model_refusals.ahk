; tests/unit/shortcuts/engine/desktop/test_workflow_model_refusals.ahk

; ==============================================================================
; MODULE: Workflow Model Refusals
; DESCRIPTION:
; Refusals of shortcuts/engine/workflows/model.ahk that no shared vector
; reaches: a catalogue or timings that are not the port's, the reason and JSON
; Pointer of a value of the wrong type, the bounds at their very value, and the
; digest of the commands an import asks an approval for.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

_TWMR_Catalogue(Limits := 0) {
	Catalogue := WorkflowCatalogue()
	if !(Limits is Map)
		return Catalogue
	Copy := Catalogue.Clone()
	Copy["limits"] := Catalogue["limits"].Clone()
	for Name, Value in Limits
		Copy["limits"][Name] := Value
	return Copy
}

_TWMR_Checker() {
	return WorkflowChecker(_TWMR_Catalogue(), Map("wait_max_ms", 600000))
}

_TWMR_Workflow(Steps) {
	return Map("id", "wf_1", "name", "n", "origin", "local", "steps", Steps)
}

_TWMR_Check(Workflow, Limits := 0) {
	return WorkflowValidate(Workflow, _TWMR_Catalogue(Limits), Map("wait_max_ms", 600000))
}

_TWMR_Refused(Result, Reason, Path, Label := "") {
	AssertEqual(false, Result["ok"], Label . " " . Reason)
	AssertEqual(Reason, Result["reason"], Label)
	AssertEqual(Path, Result["path"], Label)
}

; The refusal of one field value checked against a field declaration.
_TWMR_Value(Value, Spec) {
	State := Map("count", 0, "depth", 0, "images", Map(), "variables", Map(), "steps_path", "")
	return _TWMR_Checker().Outcome(WorkflowChecker.Prototype.CheckValue, Value, Spec, "/p", State)
}

_TWMR_Note(Text) {
	return Map("kind", "notify", "text", Text)
}




; ============================================
; ============================================
; ======= 2/ Port guards =====================
; ============================================
; ============================================

_TWMR_Build(Catalogue, Timings) {
	return WorkflowChecker(Catalogue, Timings)
}

_TWMR_Guards() {
	Full := _TWMR_Catalogue()
	Cases := [0]
	for Name in ["kinds", "limits"] {
		Missing := Full.Clone()
		Missing.Delete(Name)
		Wrong := Full.Clone()
		Wrong[Name] := 1
		Cases.Push(Missing, Wrong)
	}
	for Catalogue in Cases
		_TWST_Raises(_TWMR_Build.Bind(Catalogue, Map()), "ValueError",
			"The workflow catalogue is not the decoded steps.json.", "__New")
	Changed := Full.Clone()
	Changed["workflow_id_pattern"] := "^x$"
	_TWST_Raises(_TWMR_Build.Bind(Changed, Map()), "ValueError",
		"steps.json changed workflow_id_pattern; port the new pattern.", "__New")
	_TWST_Raises(_TWMR_Build.Bind(Full, 0), "TypeError", "A workflow check needs the registry timings.", "__New")
	Checker := _TWMR_Checker()
	_TWST_Raises(() => Checker.Refuse("no_such", ""), "ValueError", "Undeclared workflow refusal no_such.", "Refuse")
	_TWST_Raises(() => Checker.Bound("no_bound"), "ValueError", "No workflow bound named no_bound.", "Bound")
	AssertEqual(600000, Checker.Bound("wait_max_ms"))
	_TWST_Raises(() => _TWMR_Value("x", Map("type", "Text")), "ValueError", "No workflow field type Text.",
		"CheckValue")
	Refusal := WorkflowRefusal("bad_type", "/p")
	AssertEqual("workflow refused: bad_type at /p", Refusal.Message)
}
Test("workflow model: a foreign catalogue or timings raise by name (workflow-model-refusals)", _TWMR_Guards)




; ============================================
; ============================================
; ======= 3/ Values ==========================
; ============================================
; ============================================

_TWMR_WrongTypes() {
	for Type in ["shortcut", "enum", "variable", "action", "menu_item", "image"]
		_TWMR_Refused(_TWMR_Value(5, Map("type", Type, "values", ["a"])), "bad_type", "/p", Type)
	Spec := Map("type", "integer", "min", 2, "max", 5)
	AssertEqual(true, _TWMR_Value(5.0, Spec)["ok"], "an integral float is an integer")
	AssertEqual(true, _TWMR_Value(2, Spec)["ok"])
	_TWMR_Refused(_TWMR_Value(6, Spec), "out_of_range", "/p")
	_TWMR_Refused(_TWMR_Value(2.5, Spec), "bad_type", "/p")
	_TWMR_Refused(_TWMR_Value("3", Spec), "bad_type", "/p")
}
Test("workflow model: a value of another type is bad_type at its pointer (workflow-model-refusals)", _TWMR_WrongTypes)

_TWMR_Texts() {
	_TWMR_Refused(_TWMR_Check(_TWMR_Workflow([_TWMR_Note("a" . Chr(31))])), "bad_text", "/steps/0/text",
		"the last control unit")
	_TWMR_Refused(_TWMR_Check(_TWMR_Workflow([_TWMR_Note("a" . Chr(0xD800))])), "bad_text", "/steps/0/text",
		"a lone surrogate")
}
Test("workflow model: control units and lone surrogates are bad_text (workflow-model-refusals)", _TWMR_Texts)

_TWMR_Shapes() {
	_TWMR_Refused(_TWMR_Check(_TWMR_Workflow([Map("kind", "wait_for", "timeout_ms", 1000,
		"target", Map("type", 5))])), "bad_type", "/steps/0/target/type")
	Bad := _TWMR_Workflow([])
	Bad["id"] := 5
	_TWMR_Refused(_TWMR_Check(Bad), "bad_type", "/id")
	Bad := _TWMR_Workflow([])
	Bad["origin"] := 5
	_TWMR_Refused(_TWMR_Check(Bad), "bad_type", "/origin")
}
Test("workflow model: a non-string type, id or origin is named (workflow-model-refusals)", _TWMR_Shapes)

_TWMR_DepthAfterABranch() {
	Branches := Map("kind", "if", "condition", Map("type", "app_front", "app", "A"),
		"then", [_TWMR_Note("t")], "else", [_TWMR_Note("e")])
	Result := _TWMR_Check(_TWMR_Workflow([Branches]), Map("depth_max", 2))
	AssertEqual(true, Result["ok"], "both branches are at the same depth")
}
Test("workflow model: a checked branch does not deepen its sibling (workflow-model-refusals)", _TWMR_DepthAfterABranch)

_TWMR_ParametersAreNotCalls() {
	Workflow := _TWMR_Workflow([Map("kind", "run_action", "action", "wrap_selection", "parameter", "wf_1")])
	Doc := Map("schema_version", 1, "workflows", [Workflow])
	Result := WorkflowValidateFile(Doc, _TWMR_Catalogue(), Map("wait_max_ms", 600000))
	AssertEqual(true, Result["ok"], "another action's parameter is no call of a workflow")
}
Test("workflow model: only run_workflow steps can loop (workflow-model-refusals)", _TWMR_ParametersAreNotCalls)

_TWMR_ImageBound() {
	Workflow := _TWMR_Workflow([])
	Workflow["images"] := Map("p", "iVBORw0KGgoA")
	AssertEqual(true, _TWMR_Check(Workflow, Map("image_base64_bytes", 12))["ok"], "exactly the bound")
	_TWMR_Refused(_TWMR_Check(Workflow, Map("image_base64_bytes", 11)), "too_long", "/images/p")
	Workflow["images"] := Map("p", "iVBORw0KGgo!")
	_TWMR_Refused(_TWMR_Check(Workflow), "bad_image", "/images/p", "a character outside base64")
}
Test("workflow model: an image of exactly its bound is accepted (workflow-model-refusals)", _TWMR_ImageBound)




; ============================================
; ============================================
; ======= 4/ Expansion, digest, JSON =========
; ============================================
; ============================================

_TWMR_Expansion() {
	Missing := "stale"
	AssertEqual("", WorkflowExpand("", Map(), &Missing))
	AssertEqual("", Missing, "nothing is missing after a success")
	AssertEqual("abc", WorkflowExpand("abc", Map()))
}
Test("workflow model: a text without placeholders expands to itself (workflow-model-refusals)", _TWMR_Expansion)

_TWMR_Shell(Command) {
	return Map("id", "wf_1", "steps", [Map("kind", "shell", "command", Command)])
}

_TWMR_Digest() {
	Catalogue := _TWMR_Catalogue()
	; SHA-256 of "wf_1", a NUL and the command, computed outside AutoHotkey.
	AssertEqual("ae6d4ec62afa54b7ad8141ca82cd37a0daaca3e862fe6bd4f0dfce42661f1567", WorkflowShellDigest(_TWMR_Shell("écho"), Catalogue), "commands are hashed as UTF-8")
	AssertEqual("68e2f19e35557de7ba112b50144b9e651b0d238b813a459b702b0bdffad4f1b6", WorkflowShellDigest(_TWMR_Shell("a"), Catalogue), "a one-byte command counts")
	Commands := WorkflowApprovedCommands([Map("kind", "run_action", "action", "run_command")], Catalogue)
	AssertEqual(1, Commands.Length)
	AssertEqual("run_command" . Chr(1), Commands[1], "an action without a value is its name and the separator")
}
Test("workflow model: the digest is of the exact approved commands (workflow-model-refusals)", _TWMR_Digest)

; The approval of an imported command is bound to the digest: a system that
; cannot hash must refuse, never hand back an empty or partial one.
_TWMR_NoDigest() {
	global CRYPTO_BCRYPT_SHA256_ALG
	Saved := CRYPTO_BCRYPT_SHA256_ALG
	try {
		CRYPTO_BCRYPT_SHA256_ALG := "ERGOPTI_NO_SUCH_ALGORITHM"
		_TWST_Raises(() => WorkflowShellDigest(_TWMR_Shell("a"), _TWMR_Catalogue()), "OSError",
			"The shell digest of a workflow could not be computed.", "WorkflowShellDigest")
	} finally CRYPTO_BCRYPT_SHA256_ALG := Saved
}
Test("workflow model: a system that cannot hash gives no approval digest (workflow-model-refusals)", _TWMR_NoDigest)

_TWMR_Encode() {
	AssertEqual('[1,2,"a"]', WorkflowJsonEncode([1, 2, "a"]))
	Unsupported := {}
	_TWST_Raises(() => WorkflowJsonEncode(Unsupported), "TypeError",
		"A workflow document holds an unsupported value.", "WorkflowJsonEncode")
}
Test("workflow model: the writer refuses what JSON cannot hold (workflow-model-refusals)", _TWMR_Encode)
