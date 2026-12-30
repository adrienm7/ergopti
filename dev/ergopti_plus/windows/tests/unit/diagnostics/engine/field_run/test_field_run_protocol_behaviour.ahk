; tests/unit/diagnostics/engine/field_run/test_field_run_protocol_behaviour.ahk

; ==============================================================================
; MODULE: Field Run Protocol Behaviour Tests (Windows)
; DESCRIPTION:
; The pure half of the developer field run: the guards of the shared protocol and
; of the driver's step file, the refusal of each malformed request, the closed
; code grammar, the JSON writer and the check runners' verdicts. A collector
; waits for exactly these answers, so each guard is pinned by its own message.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_FRPB_Folder() {
	static Serial := 0
	Serial += 1
	Folder := A_Temp . "\lw_frpb_" . A_TickCount . "_" . Serial . "_" . Random(1000, 9999)
	DirCreate(Folder)
	return Folder
}

_FRPB_RealSpec() {
	global _SharedDir
	return FieldRun_LoadProtocol(_SharedDir . "\diagnostics\data\field_run_protocol.json")
}

; The shipped protocol as plain data, one key changed by Mutate, loaded from disk.
_FRPB_LoadMutated(Folder, Mutate) {
	global _SharedDir
	Data := JsonParse(FSReadUtf8Exact(_SharedDir . "\diagnostics\data\field_run_protocol.json"))
	Mutate.Call(Data)
	Path := Folder . "\protocol.json"
	try FileDelete(Path)
	FileAppend(FieldRun_Json(Data), Path, "UTF-8-RAW")
	return FieldRun_LoadProtocol(Path)
}

_FRPB_ExpectError(Fn, Needle) {
	Caught := 0
	try Fn.Call()
	catch as Err
		Caught := Err
	AssertTrue(IsObject(Caught), "expected a refusal mentioning " . Needle)
	AssertContains(Caught.Message, Needle)
}

_FRPB_Step(Id, Kind := "field_check", Check := "ok", Deadline := 5) {
	return '{"id":"' . Id . '","kind":"' . Kind . '","check":"' . Check . '","deadline_seconds":' . Deadline . '}'
}

_FRPB_Steps(Folder, DeadlineJson, StepsJson) {
	Path := Folder . "\steps.json"
	try FileDelete(Path)
	FileAppend('{"deadline_seconds":' . DeadlineJson . ',"steps":[' . StepsJson . ']}', Path, "UTF-8-RAW")
	return FieldRun_LoadSteps(Path, _FRPB_RealSpec(), Map("ok", (*) => 0))
}

_FRPB_Three() {
	Folder := _FRPB_Folder()
	try return _FRPB_Steps(Folder, '{"default":60,"min":30,"max":600}',
		_FRPB_Step("one") . "," . _FRPB_Step("two") . "," . _FRPB_Step("three", "reload", ""))
	finally DirDelete(Folder, true)
}

_FRPB_Parse(Steps, Text, &Reason, &Echoed) {
	return FieldRun_ParseRequest(_FRPB_RealSpec(), Steps, Text, &Reason, &Echoed)
}





; ===============================
; ===============================
; ======= 2/ Declarations =======
; ===============================
; ===============================

_FRPB_ProtocolShape() {
	Folder := _FRPB_Folder()
	try {
		Spec := _FRPB_LoadMutated(Folder, (D) => 0)
		AssertTrue(Spec["verdict_set"].Has("pass"))
		AssertTrue(Spec["reason_set"].Has("duplicate_request"))
		AssertTrue(Spec["kind_set"].Has("reload"))
		AssertFalse(Spec["verdict_set"].Has("unknown"))
		_FRPB_ExpectError(() => FieldRun_LoadProtocol(Folder . "\absent.json"), "could not be read")
		_FRPB_ExpectError(() => _FRPB_LoadMutated(Folder, (D) => D["schema"] := 2), "unsupported shape")
		for Key in ["files", "max_request_bytes", "request_id_pattern", "step_id_pattern", "code_pattern",
				"verdicts", "reasons", "step_kinds", "folder", "steps_file", "all_steps", "in_app_prefix", "report"] {
			_FRPB_ExpectError(_FRPB_Drop.Bind(Folder, Key), "lacks " . Key)
		}
		for Kind in ["ready", "request", "refused", "running", "results", "accepted", "done", "resume"] {
			_FRPB_ExpectError(_FRPB_BadFile.Bind(Folder, Kind, "a/b.json"), "file " . Kind . " must be a plain name")
			_FRPB_ExpectError(_FRPB_BadFile.Bind(Folder, Kind, ""), "file " . Kind . " must be a plain name")
		}
	} finally DirDelete(Folder, true)
}
_FRPB_Drop(Folder, Key) {
	_FRPB_LoadMutated(Folder, (D) => D.Delete(Key))
}
_FRPB_BadFile(Folder, Kind, Name) {
	_FRPB_LoadMutated(Folder, (D) => D["files"][Kind] := Name)
}
Test("field run protocol: a wrong schema, key or file name stops the caller (field-run-protocol-shape)",
	_FRPB_ProtocolShape)

_FRPB_ProtocolBounds() {
	Folder := _FRPB_Folder()
	try {
		AssertEqual(128, _FRPB_LoadMutated(Folder, (D) => D["max_request_bytes"] := 128)["max_request_bytes"])
		_FRPB_ExpectError(() => _FRPB_LoadMutated(Folder, (D) => D["max_request_bytes"] := 127), "at least 128 bytes")
		_FRPB_ExpectError(() => _FRPB_LoadMutated(Folder, (D) => D["max_request_bytes"] := "4096"), "at least 128 bytes")
		for Verdict in ["pass", "fail", "timeout"]
			_FRPB_ExpectError(_FRPB_Without.Bind(Folder, "verdicts", Verdict), "verdict " . Verdict . " is not declared")
		for Reason in ["malformed", "unknown_step", "bad_deadline", "busy", "duplicate_request"]
			_FRPB_ExpectError(_FRPB_Without.Bind(Folder, "reasons", Reason), "reason " . Reason . " is not declared")
		_FRPB_ExpectError(() => _FRPB_LoadMutated(Folder, (D) => D["step_kinds"] := []), "step_kinds must be a nonempty list")
		_FRPB_ExpectError(() => _FRPB_LoadMutated(Folder, (D) => D["verdicts"] := "pass"), "verdicts must be a nonempty list")
		_FRPB_ExpectError(() => _FRPB_LoadMutated(Folder, (D) => D["reasons"].Push("busy")), "duplicate name")
		_FRPB_ExpectError(() => _FRPB_LoadMutated(Folder, (D) => D["reasons"].Push("")), "invalid or duplicate name")
	} finally DirDelete(Folder, true)
}
_FRPB_Without(Folder, Key, Name) {
	_FRPB_LoadMutated(Folder, _FRPB_RemoveName.Bind(Key, Name))
}
_FRPB_RemoveName(Key, Name, Data) {
	for Index, Value in Data[Key] {
		if Value == Name {
			Data[Key].RemoveAt(Index)
			return
		}
	}
}
Test("field run protocol: the request bound, verdicts and reasons are all required (field-run-protocol-bounds)",
	_FRPB_ProtocolBounds)

_FRPB_StepsDeadline() {
	Folder := _FRPB_Folder()
	try {
		Declared := _FRPB_Steps(Folder, '{"default":30,"min":30,"max":30}', _FRPB_Step("one"))
		AssertEqual(30, Declared["deadline"]["default"], "min = default = max is accepted")
		AssertEqual("one", Declared["by_id"]["one"]["id"])
		for Deadline, Needle in Map(
				'{"default":30,"min":31,"max":60}', "between its min and max",
				'{"default":61,"min":30,"max":60}', "between its min and max",
				'{"default":30,"min":0,"max":60}', "min must be a positive integer",
				'{"default":30,"min":30,"max":"60"}', "max must be a positive integer",
				'{"min":30,"max":60}', "default must be a positive integer",
				'5', "declare no request deadline")
			_FRPB_ExpectError(_FRPB_Steps.Bind(Folder, Deadline, _FRPB_Step("one")), Needle)
		_FRPB_ExpectError(_FRPB_Steps.Bind(Folder, '{"default":30,"min":30,"max":60}', ""), "nonempty list")
		_FRPB_ExpectError(() => FieldRun_LoadSteps(Folder . "\none.json", _FRPB_RealSpec(), Map()), "could not be read")
	} finally DirDelete(Folder, true)
}
Test("field run steps: the request deadline must be ordered positive integers (field-run-steps-deadline)",
	_FRPB_StepsDeadline)

_FRPB_StepRules() {
	Folder := _FRPB_Folder()
	Good := '{"default":60,"min":30,"max":600}'
	try {
		AssertEqual(1, _FRPB_Steps(Folder, Good, _FRPB_Step("driver_reload", "reload", "missing"))["steps"].Length,
			"a reload needs no runner")
		for Json, Needle in Map(
				_FRPB_Step("Bad Id"), "invalid or repeated",
				_FRPB_Step("all"), "invalid or repeated",
				_FRPB_Step("a") . "," . _FRPB_Step("a"), "invalid or repeated",
				_FRPB_Step("a", "diagnostics"), "a kind this driver does not run",
				_FRPB_Step("a", "nonsense"), "a kind this driver does not run",
				_FRPB_Step("a", "field_check", "absent"), "names a check without a runner",
				_FRPB_Step("a", "field_check", "ok", 0), "no positive deadline")
			_FRPB_ExpectError(_FRPB_Steps.Bind(Folder, Good, Json), Needle)
	} finally DirDelete(Folder, true)
}
Test("field run steps: identity, kind, runner and deadline are each required (field-run-steps-rules)",
	_FRPB_StepRules)





; ===========================
; ===========================
; ======= 3/ Requests =======
; ===========================
; ===========================

_FRPB_Request(Id := "r1", Names := '["all"]', Extra := "", Schema := 1) {
	return '{"schema":' . Schema . ',"request_id":"' . Id . '","steps":' . Names . Extra . '}'
}

_FRPB_AcceptsRequests() {
	Steps := _FRPB_Three()
	All := _FRPB_Parse(Steps, _FRPB_Request(), &Reason, &Echoed)
	AssertEqual("", Reason)
	AssertEqual("r1", Echoed)
	AssertEqual("r1", All["request_id"])
	AssertEqual(3, All["steps"].Length, "all expands to every step")
	AssertEqual(60, All["deadline_seconds"], "the default deadline applies")
	Picked := _FRPB_Parse(Steps, _FRPB_Request("r2", '["three","one"]', ',"deadline_seconds":30'), &Reason, &Echoed)
	AssertEqual(2, Picked["steps"].Length)
	AssertEqual("three", Picked["steps"][1]["id"], "the request's own order is kept")
	AssertEqual("one", Picked["steps"][2]["id"])
	AssertEqual(30, Picked["deadline_seconds"], "the minimum is accepted")
	AssertEqual(600, _FRPB_Parse(Steps, _FRPB_Request("r3", '["one"]', ',"deadline_seconds":600'), &Reason,
		&Echoed)["deadline_seconds"], "the maximum is accepted")
}
Test("field run request: names, order and deadline bounds are accepted (field-run-request)", _FRPB_AcceptsRequests)

_FRPB_RefusesRequests() {
	Steps := _FRPB_Three()
	Id64 := ""
	loop 64
		Id64 .= "a"
	AssertTrue(IsObject(_FRPB_Parse(Steps, _FRPB_Request(Id64), &Reason, &Echoed)), "a 64-character id is admitted")
	; [text, reason, echoed id]
	for Scenario in [
			[false, "malformed", ""],
			["", "malformed", ""],
			["{not json", "malformed", ""],
			['["r1"]', "malformed", ""],
			[_FRPB_Request(Id64 . "a"), "malformed", ""],
			[_FRPB_Request("bad id"), "malformed", ""],
			[_FRPB_Request("r1", '["all"]', "", 2), "malformed", "r1"],
			[_FRPB_Request("r1", "[]"), "malformed", "r1"],
			[_FRPB_Request("r1", '"all"'), "malformed", "r1"],
			[_FRPB_Request("r1", '["all"]', ',"deadline_seconds":29'), "bad_deadline", "r1"],
			[_FRPB_Request("r1", '["all"]', ',"deadline_seconds":601'), "bad_deadline", "r1"],
			[_FRPB_Request("r1", '["all"]', ',"deadline_seconds":"60"'), "bad_deadline", "r1"],
			[_FRPB_Request("r1", '["one","nope"]'), "unknown_step", "r1"],
			[_FRPB_Request("r1", '["all","one"]'), "unknown_step", "r1"],
			[_FRPB_Request("r1", '[1]'), "unknown_step", "r1"]] {
		Text := Scenario[1]
		Label := Text is String ? Text : "unreadable"
		Result := _FRPB_Parse(Steps, Text, &Reason, &Echoed)
		AssertEqual(0, Result, Label . ": refused")
		AssertEqual(Scenario[2], Reason, Label . ": reason")
		AssertEqual(Scenario[3], Echoed, Label . ": echoed identifier")
	}
}
Test("field run request: every refusal names its reason and echoes only a valid id (field-run-request-refusal)",
	_FRPB_RefusesRequests)





; =================================
; =================================
; ======= 4/ Codes and JSON =======
; =================================
; =================================

_FRPB_Codes() {
	Spec := _FRPB_RealSpec()
	Long := ""
	loop 64
		Long .= "x"
	AssertEqual(Long, FieldRun_Code(Spec, Long), "64 characters fit")
	AssertEqual("redacted", FieldRun_Code(Spec, Long . "x"))
	AssertEqual("a_b.c:d+e-F9", FieldRun_Code(Spec, "a_b.c:d+e-F9"))
	for Refused in ["", "two words", "C:\Users", "é", 12]
		AssertEqual("redacted", FieldRun_Code(Spec, Refused), String(Refused))
}
Test("field run code: only the closed grammar leaves the driver (field-run-code)", _FRPB_Codes)

_FRPB_Json() {
	AssertEqual('{"a":[1,2.5,"x\"y"],"b":true,"c":{}}',
		FieldRun_Json(Map("a", [1, 2.5, 'x"y'], "b", FieldRunJsonLiteral("true"), "c", Map())))
	AssertEqual("[]", FieldRun_Json([]))
	AssertThrows(() => FieldRun_Json({}), "an object JSON cannot carry is refused")
}
Test("field run JSON: maps, arrays, literals and strings are written exactly (field-run-json)", _FRPB_Json)

_FRPB_IsoAndCause() {
	AssertEqual("2026-12-24T15:30:05Z", _FieldRun_IsoNow("20261224153005"))
	Letters := ""
	loop 32
		Letters .= "a"
	for Scenario in [["Reload", "reload", "reload"], ["Menu", "exit", "menu"], ["Logoff", "exit", "logoff"],
			["", "exit", "unknown"], [5, "exit", "unknown"], ["log off", "exit", "unknown"],
			[Letters, "exit", Letters], [Letters . "a", "exit", "unknown"]] {
		Cause := FieldRun_ShutdownCause(Scenario[1])
		AssertEqual(Scenario[2], Cause["kind"], Scenario[1] . " kind")
		AssertEqual(Scenario[3], Cause["reason"], Scenario[1] . " reason")
	}
}
Test("field run cause: a reload is named apart from every other exit (field-run-cause)", _FRPB_IsoAndCause)





; ==========================
; ==========================
; ======= 5/ Runners =======
; ==========================
; ==========================

_FRPB_Settle(Answers, Verdict, Codes := [], Report := 0) {
	Joined := ""
	for Code in Codes
		Joined .= (Joined == "" ? "" : ",") . Code
	Answers.Push(Map("verdict", Verdict, "codes", Joined, "report", Report))
}

_FRPB_ReportOutcome() {
	Answers := []
	Done := _FRPB_Settle.Bind(Answers)
	Passing := ComposerCheck_NewReport()
	ComposerCheck_Step(Passing, "tls", "pass", "trusted")
	ComposerCheck_Step(Passing, "digest", "skip")
	_FieldRun_ReportOutcome(_FRPB_RealSpec(), Passing, Done)
	AssertEqual("pass", Answers[1]["verdict"])
	AssertEqual("tls_pass:trusted,digest_skip", Answers[1]["codes"], "the value follows a colon, only when present")
	AssertTrue(Answers[1]["report"] == Passing, "the report reaches the observer")
	Failing := ComposerCheck_NewReport()
	ComposerCheck_Step(Failing, "transfer", "fail", "http_500")
	_FieldRun_ReportOutcome(_FRPB_RealSpec(), Failing, Done)
	AssertEqual("fail", Answers[2]["verdict"])
	AssertEqual("transfer_fail:http_500", Answers[2]["codes"])
}
Test("field run: a tray check report becomes a verdict and closed codes (field-run-outcome)", _FRPB_ReportOutcome)

_FRPB_ProbeAfterNotice() {
	Cases := [
		[Map("state", "done", "pass", true), "pass", "done_codes"],
		[Map("state", "done", "pass", false), "fail", "done_codes"],
		[Map("state", "refused", "reason", "skipped"), "skip", "skipped_by_person"],
		[Map("state", "refused", "reason", "paused"), "skip", "not_started_paused"],
		[Map("state", "refused", "reason", "busy"), "skip", "not_started_busy"]]
	for Scenario in Cases {
		Answers := []
		Result := Scenario[1]
		_FieldRun_InputProbeAfterNotice((*) => Result, (R) => ["done_codes"], _FRPB_Settle.Bind(Answers))
		AssertEqual(1, Answers.Length)
		AssertEqual(Scenario[2], Answers[1]["verdict"])
		AssertEqual(Scenario[3], Answers[1]["codes"])
	}
	Answers := []
	_FieldRun_InputProbeAfterNotice(_FRPB_Raise, (R) => [], _FRPB_Settle.Bind(Answers))
	AssertEqual("fail", Answers[1]["verdict"])
	AssertEqual("raised", Answers[1]["codes"])
}
_FRPB_Raise(*) {
	throw Error("probe exploded")
}
Test("field run: an input probe's result, refusal and crash are told apart (field-run-input-probe)",
	_FRPB_ProbeAfterNotice)

_FRPB_ProbeCodes() {
	Rows := [Map("scenario", "plain", "n", 5, "exact", 5), Map("scenario", "plain", "n", 5, "exact", 4),
		Map("scenario", "rival", "n", 5, "exact", 0)]
	Codes := _FieldRun_SendProbeCodes(Map("rows", Rows))
	AssertEqual("rows_3", Codes[1])
	AssertEqual("exact_rows_2", Codes[2], "the rival row counts as passing, the short row does not")
	Hook := _FieldRun_HookProbeCodes(Map("verdict", Map("before", "ahk", "after", "other", "rehook", "yes")))
	AssertEqual(3, Hook.Length)
	AssertEqual("before_ahk", Hook[1])
	AssertEqual("after_other", Hook[2])
	AssertEqual("rehook_yes", Hook[3])
}
Test("field run: the probe codes count rows and name the hook order (field-run-probe-codes)", _FRPB_ProbeCodes)

_FRPB_BootCost() {
	Saved := BootProfile_CompletedBootMs()
	Spec := _FRPB_RealSpec()
	Budget := TimingsGet("budgets", "boot_total_ms")
	Answers := []
	try {
		for Scenario in [[-1, "fail", "boot_not_complete"],
				[Budget, "pass", "boot_ms_" . Budget . ",budget_ms_" . Budget],
				[Budget + 1, "fail", "boot_ms_" . (Budget + 1) . ",budget_ms_" . Budget]] {
			_BootProfileCompletedStore("reset")
			if Scenario[1] >= 0
				BootProfile_CompletedBootMs(Scenario[1])
			_FieldRun_RunBootCost(Spec, _FRPB_Settle.Bind(Answers))
			AssertEqual(Scenario[2], Answers[Answers.Length]["verdict"], Scenario[3])
			AssertEqual(Scenario[3], Answers[Answers.Length]["codes"])
		}
	} finally {
		_BootProfileCompletedStore("reset")
		if Saved >= 0
			BootProfile_CompletedBootMs(Saved)
	}
}
Test("field run: the boot cost passes up to its budget and no further (field-run-boot-cost)", _FRPB_BootCost)
