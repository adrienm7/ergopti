; tests/unit/diagnostics/engine/field_run/test_field_run_declaration.ahk

; ==============================================================================
; MODULE: Developer Field Run Declaration Tests (Windows)
; DESCRIPTION:
; The protocol, steps and request readers: what they accept, what they refuse
; and the reason a refusal carries.
; ==============================================================================

#Requires AutoHotkey v2.0

_FRD_Folder() {
	Folder := A_Temp . "\field_run_decl_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Folder)
	return Folder
}

; A path no other write of the test has: FileAppend would add a second document to
; a file already there, and a drawn number does come twice.
_FRD_NewPath(Folder, Prefix) {
	static Serial := 0
	Serial += 1
	return Folder . "\" . Prefix . Serial . ".json"
}

_FRD_Shared() {
	global _SharedDir
	return _SharedDir . "\diagnostics\data\field_run_protocol.json"
}

; The shipped protocol with one change, written to a file and loaded.
_FRD_Load(Folder, Change) {
	Spec := JsonParse(FSReadUtf8Exact(_FRD_Shared()))
	Change.Call(Spec)
	Path := _FRD_NewPath(Folder, "p")
	FileAppend(FieldRun_Json(Spec), Path, "UTF-8-RAW")
	return FieldRun_LoadProtocol(Path)
}

_FRD_Protocol() {
	Folder := _FRD_Folder()
	try {
		AssertThrows(() => FieldRun_LoadProtocol(Folder . "\none.json"))
		FileAppend("[1]", Folder . "\list.json", "UTF-8-RAW")
		AssertThrows(() => FieldRun_LoadProtocol(Folder . "\list.json"), "a list")
		Good := _FRD_Load(Folder, (S) => 0)
		AssertTrue(Good["verdict_set"].Has("needs_typing"))
		AssertTrue(Good["reason_set"].Has("failed"))
		AssertTrue(Good["kind_set"].Has("guard"))
		AssertThrows(() => _FRD_Load(Folder, (S) => S["schema"] := 2), "another schema")
		for Key in ["files", "max_request_bytes", "request_id_pattern", "step_id_pattern", "code_pattern",
				"verdicts", "reasons", "step_kinds", "folder", "steps_file", "all_steps", "in_app_prefix", "report"]
			AssertThrows(_FRD_Load.Bind(Folder, ((Name, S) => S.Delete(Name)).Bind(Key)), "without " . Key)
		for Kind in ["ready", "request", "refused", "running", "results", "accepted", "done", "resume"] {
			AssertThrows(_FRD_Load.Bind(Folder, ((Name, S) => S["files"].Delete(Name)).Bind(Kind)), "no " . Kind)
			AssertThrows(_FRD_Load.Bind(Folder, ((Name, S) => S["files"][Name] := "a/b").Bind(Kind)), "a path " . Kind)
		}
		AssertThrows(() => _FRD_Load(Folder, (S) => S["files"] := "x"), "files that are no map")
		AssertThrows(() => _FRD_Load(Folder, (S) => S["max_request_bytes"] := 127))
		AssertThrows(() => _FRD_Load(Folder, (S) => S["max_request_bytes"] := "4096"))
		AssertEqual(128, _FRD_Load(Folder, (S) => S["max_request_bytes"] := 128)["max_request_bytes"])
	} finally
		DirDelete(Folder, true)
}
Test("field run declaration: a malformed protocol stops the caller", _FRD_Protocol)

_FRD_Required() {
	Folder := _FRD_Folder()
	try {
		for Verdict in ["pass", "fail", "timeout"]
			AssertThrows(_FRD_Load.Bind(Folder, ((V, S) => _FRD_Remove(S["verdicts"], V)).Bind(Verdict)), Verdict)
		for Reason in ["malformed", "unknown_step", "bad_deadline", "busy", "duplicate_request"]
			AssertThrows(_FRD_Load.Bind(Folder, ((R, S) => _FRD_Remove(S["reasons"], R)).Bind(Reason)), Reason)
		AssertThrows(() => _FRD_Load(Folder, (S) => S["step_kinds"] := []), "an empty list")
		AssertThrows(() => _FieldRun_NameSet("a", "x"), "no list")
		AssertThrows(() => _FieldRun_NameSet(["a", "a"], "x"), "a duplicate")
		AssertThrows(() => _FieldRun_NameSet(["a", ""], "x"), "an empty name")
		AssertThrows(() => _FieldRun_NameSet([1], "x"), "a number")
		Set := _FieldRun_NameSet(["a", "b"], "x")
		AssertEqual(2, Set.Count)
		AssertTrue(Set["a"] && Set["b"])
	} finally
		DirDelete(Folder, true)
}
Test("field run declaration: the required verdicts and reasons must be declared", _FRD_Required)

_FRD_Remove(List, Value) {
	for Index, Item in List
		if Item == Value
			return List.RemoveAt(Index)
}

; Loads a steps file of the given text against one runner named "ok".
_FRD_Steps(Folder, Text) {
	Path := _FRD_NewPath(Folder, "s")
	FileAppend(Text, Path, "UTF-8-RAW")
	return FieldRun_LoadSteps(Path, FieldRun_LoadProtocol(_FRD_Shared()), Map("ok", (*) => 0))
}

_FRD_StepsText(Steps, Deadline := '{"default":60,"min":30,"max":600}') {
	return '{"deadline_seconds":' . Deadline . ',"steps":' . Steps . '}'
}

global _FRD_OneStep := '[{"id":"a","kind":"field_check","check":"ok","deadline_seconds":1}]'

_FRD_StepsRefused() {
	global _FRD_OneStep
	Folder := _FRD_Folder()
	try {
		Loaded := _FRD_Steps(Folder, _FRD_StepsText('[{"id":"a","kind":"field_check","check":"ok","deadline_seconds":1},'
			. '{"id":"r","kind":"reload","deadline_seconds":2}]'))
		AssertEqual(2, Loaded["steps"].Length)
		AssertEqual(2, Loaded["by_id"]["r"]["deadline_seconds"])
		AssertEqual(60, Loaded["deadline"]["default"])
		AssertThrows(() => FieldRun_LoadSteps(Folder . "\none.json", Map(), Map()))
		for Bad in ['[1]', '{}', _FRD_StepsText('[]'), _FRD_StepsText('"a"'), '{"steps":' . _FRD_OneStep . '}',
				_FRD_StepsText('["a"]'), _FRD_StepsText('[{"id":"A","kind":"field_check","check":"ok","deadline_seconds":1}]'),
				_FRD_StepsText('[{"id":"all","kind":"field_check","check":"ok","deadline_seconds":1}]'),
				_FRD_StepsText('[{"id":"a","kind":"reload","deadline_seconds":1},{"id":"a","kind":"reload","deadline_seconds":1}]'),
				_FRD_StepsText('[{"id":"a","kind":"guard","deadline_seconds":1}]'),
				_FRD_StepsText('[{"id":"a","kind":"other","deadline_seconds":1}]'),
				_FRD_StepsText('[{"id":"a","kind":"field_check","check":"none","deadline_seconds":1}]'),
				_FRD_StepsText('[{"id":"a","kind":"reload","deadline_seconds":0}]'),
				_FRD_StepsText('[{"id":"a","kind":"reload","deadline_seconds":"5"}]')]
			AssertThrows(_FRD_Steps.Bind(Folder, Bad), Bad)
	} finally
		DirDelete(Folder, true)
}
Test("field run declaration: a step the driver cannot run stops the caller", _FRD_StepsRefused)

_FRD_DeadlineRefused() {
	global _FRD_OneStep
	Folder := _FRD_Folder()
	try {
		for Bad in ['{"min":30,"max":600}', '{"default":60,"max":600}', '{"default":60,"min":30}',
				'{"default":60,"min":0,"max":600}', '{"default":"60","min":30,"max":600}',
				'{"default":29,"min":30,"max":600}', '{"default":601,"min":30,"max":600}', '5']
			AssertThrows(_FRD_Steps.Bind(Folder, _FRD_StepsText(_FRD_OneStep, Bad)), Bad)
		for Good in ['{"default":30,"min":30,"max":600}', '{"default":600,"min":30,"max":600}']
			AssertEqual(1, _FRD_Steps(Folder, _FRD_StepsText(_FRD_OneStep, Good))["steps"].Length, Good)
	} finally
		DirDelete(Folder, true)
}
Test("field run declaration: the request deadline bounds are inclusive", _FRD_DeadlineRefused)

_FRD_Parse(Text) {
	static Spec := 0, Steps := 0
	if !Spec {
		Spec := FieldRun_LoadProtocol(_FRD_Shared())
		One := Map("id", "a"), Two := Map("id", "b")
		Steps := Map("steps", [One, Two], "by_id", Map("a", One, "b", Two),
			"deadline", Map("default", 60, "min", 30, "max", 600))
	}
	Request := FieldRun_ParseRequest(Spec, Steps, Text, &Reason, &Echoed)
	Ids := ""
	if IsObject(Request) {
		for Step in Request["steps"]
			Ids .= (Ids == "" ? "" : "+") . Step["id"]
		return "ok:" . Request["request_id"] . ":" . Ids . ":" . Request["deadline_seconds"]
	}
	return Request . ":" . Reason . ":" . Echoed
}

_FRD_Requests() {
	Head := '{"schema":1,"request_id":"r-1",'
	AssertEqual("ok:r-1:a+b:60", _FRD_Parse(Head . '"steps":["all"]}'))
	AssertEqual("ok:r-1:b+a:30", _FRD_Parse(Head . '"steps":["b","a"],"deadline_seconds":30}'))
	AssertEqual("ok:r-1:a:600", _FRD_Parse(Head . '"steps":["a"],"deadline_seconds":600}'))
	AssertEqual("0:bad_deadline:r-1", _FRD_Parse(Head . '"steps":["a"],"deadline_seconds":29}'))
	AssertEqual("0:bad_deadline:r-1", _FRD_Parse(Head . '"steps":["a"],"deadline_seconds":601}'))
	AssertEqual("0:bad_deadline:r-1", _FRD_Parse(Head . '"steps":["a"],"deadline_seconds":"60"}'))
	AssertEqual("0:unknown_step:r-1", _FRD_Parse(Head . '"steps":["a","zz"]}'))
	AssertEqual("0:unknown_step:r-1", _FRD_Parse(Head . '"steps":["all","a"]}'), "all stands alone")
	AssertEqual("0:unknown_step:r-1", _FRD_Parse(Head . '"steps":[4]}'))
	for Bad in ["", "nope", "[1]"]
		AssertEqual("0:malformed:", _FRD_Parse(Bad), Bad)
	AssertEqual("0:malformed:", _FRD_Parse(false))
	AssertEqual("0:malformed:r-1", _FRD_Parse('{"schema":2,"request_id":"r-1","steps":["a"]}'))
	AssertEqual("0:malformed:", _FRD_Parse('{"schema":1,"request_id":"bad id","steps":["a"]}'))
	AssertEqual("0:malformed:", _FRD_Parse('{"schema":1,"request_id":7,"steps":["a"]}'))
	AssertEqual("0:malformed:r-1", _FRD_Parse(Head . '"steps":[]}'))
	AssertEqual("0:malformed:r-1", _FRD_Parse(Head . '"steps":"all"}'))
}
Test("field run declaration: each request is taken or refused with its reason", _FRD_Requests)
