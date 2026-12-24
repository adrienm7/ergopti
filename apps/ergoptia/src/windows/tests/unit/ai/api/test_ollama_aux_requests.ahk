; tests/unit/ai/api/test_ollama_aux_requests.ahk

; ==============================================================================
; MODULE: Ollama Auxiliary Request Tests
; DESCRIPTION:
; The health check, the list of installed models and the deletion of a model
; each run one curl child and answer their caller once. These tests replace the
; launch only: the command, the private files, the polls and the cleanup are the
; real ones. They cover the answer, the refusal at every step before it, and a
; request that is superseded while it waits.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Stand-In Launch ====================
; ===============================================
; ===============================================

_LOAR_Launch(World, Self, Command, WorkingDir, Options, &Pid, &ProcessOwner, TreeFactoryFn := unset) {
	Values := Command["environment"]
	Curl := Values["_ERGOPTI_CURL_COMMAND"], Status := Values["_ERGOPTI_CURL_STATUS"]
	Run := Map("curl", Curl, "status", Status, "exit", Values["_ERGOPTI_CURL_EXIT"],
		"body", RegExReplace(Status, "\.status$"), "directory", WorkingDir, "options", Options,
		"critical", A_IsCritical > 0, "payload", "")
	if RegExMatch(Curl, '--data-binary @"([^"]+)"', &Match) {
		Run["payload_path"] := Match[1]
		Run["payload"] := FileExist(Match[1]) ? FileRead(Match[1], "UTF-8") : ""
	}
	World["runs"].Push(Run)
	if World["run_error"]
		throw World["run_error"]
	Pid := World["pid"], ProcessOwner := _LRL_TreeOwner(World)
	if World["run_action"]
		World["run_action"].Call()
}

_LOAR_Expired(World, Self, StartTick, TimeoutMs, NowTick := unset) {
	World["deadlines"].Push(TimeoutMs)
	World["start_tick"] := StartTick
	return World["expired"]
}

; Runs Body with the launch replaced; the poll deadline passes when the test says so.
_LOAR_With(Body) {
	_LRL_With(_LOAR_Run.Bind(Body))
}

_LOAR_Run(Body, World) {
	World["deadlines"] := [], World["expired"] := false
	_LRL_Patch(World, _LLM_CurlArtifactRun, _LOAR_Launch.Bind(World))
	_LRL_Patch(World, _LLM_DeadlineExpired, _LOAR_Expired.Bind(World))
	try Body.Call(World)
	finally _LOAR_DeleteFiles(World)
}

_LOAR_DeleteFiles(World) {
	for Run in World["runs"]
		for Path in [Run["body"], Run["status"], Run["exit"], Run.Get("payload_path", "")]
			if Path != "" && FileExist(Path)
				FileDelete(Path)
}

; Writes what a finished curl leaves behind, exit file last.
_LOAR_Reply(World, Body, Status := "200", ExitCode := "0") {
	Run := World["runs"][World["runs"].Length]
	FileAppend(Body, Run["body"], "UTF-8-RAW")
	FileAppend(Status, Run["status"], "UTF-8-RAW")
	FileAppend(ExitCode . "`r`n", Run["exit"], "UTF-8-RAW")
	_LLM_CurlTreeCompleted(World["process"], Integer(ExitCode))
}

_LOAR_AssertNoFiles(World, Label) {
	for Run in World["runs"]
		for Path in [Run["body"], Run["status"], Run["exit"], Run.Get("payload_path", "")]
			AssertFalse(Path != "" && FileExist(Path), Label . " must leave no private file: " . Path)
}

; One text per answer, so a table can name what its caller received.
_LOAR_Describe(Value) {
	if Value is Array
		return "list:" . _LRL_Joined(Value)
	if !(Value is Map)
		return String(Value)
	Text := "ok=" . Value["ok"]
	for Key in ["status", "body", "reason"]
		if Value.Has(Key)
			Text .= " " . Key . "=" . Value[Key]
	if Value.Has("names")
		for Name in Value["names"]
			Text .= " name=" . Name
	return Text
}

_LOAR_Receive(World, Value) {
	World["results"].Push(_LOAR_Describe(Value))
}

; The enable check always comes with an owner of its caller, without a receipt.
_LOAR_Start(World, Kind, Owner := 0, Port := 0) {
	Receive := _LOAR_Receive.Bind(World)
	if Kind == "enable" && !Owner
		Owner := LLM_AuxBegin("ollama_ping", Map("backend", "ollama", "endpoint", "http://127.0.0.1:18434"))
	switch Kind {
		case "ping": return LLM_OllamaIsRunning_Async(Receive, Owner)
		case "enable": return LLM_OllamaIsRunning_Async(Receive, Owner, true)
		case "tags": return LLM_OllamaListModels_Async(Receive, Owner)
		case "strict": return LLM_OllamaListModels_Async(Receive, Owner, true)
		case "delete": return LLM_OllamaDeleteModel_Async("model-a", Receive, Port, Owner)
	}
	throw ValueError("unknown request kind", -1, Kind)
}

_LOAR_Pump(World) {
	World["timers"][World["timers"].Length]["callback"].Call()
}

global _LOAR_KINDS := ["ping", "enable", "tags", "strict", "delete"]
; What each request answers when it could not ask.
global _LOAR_REFUSALS := Map("ping", "0", "enable", "ok=0 status=0 body=", "tags", "list:",
	"strict", "ok=0 reason=model_list_unavailable", "delete", "0")




; ===============================================
; ===============================================
; ======= 2/ Asked And Answered =================
; ===============================================
; ===============================================

_LOAR_Answers(World) {
	global _LOAR_KINDS, _LLM_AuxOwners, _LLM_AuxCleanupDebt, _LLM_CurlCleanupDebt
	Curl := '"' . A_WinDir . '\System32\curl.exe" --disable -s '
	Limit := "--max-filesize 8388608 "
	Url := '"http://127.0.0.1:18434'
	Version := '{"version":"0.12.3"}', Models := '{"models":[{"name":"a:1"}]}'
	Cases := Map(
		"ping", ["ollama_ping", "", "ergopti_ollama_ping_", Curl . "-m 1.500 " . Limit . '-o "<body>" ' . Url . '/api/version"',
			Version, "1", -150, "ping", 3000],
		"enable", ["ollama_ping", "", "ergopti_ollama_ping_", Curl . "-m 1.500 " . Limit . '-o "<body>" ' . Url . '/api/version"',
			Version, "ok=1 status=200 body=" . Version, -150, "ping", 3000],
		"tags", ["ollama_tags", "", "ergopti_ollama_tags_", Curl . "-m 2 " . Limit . '-o "<body>" ' . Url . '/api/tags"',
			Models, "list:a:1", -150, "tags", 4000],
		"strict", ["ollama_tags", "", "ergopti_ollama_tags_", Curl . "-m 2 " . Limit . '-o "<body>" ' . Url . '/api/tags"',
			Models, "ok=1 name=a:1", -150, "tags", 4000],
		"delete", ["ollama_delete:model-a", "model-a", "ergopti_ollama_delete_", Curl . "-S -m 10 " . Limit
			. '-X DELETE -H "Content-Type: application/json" --data-binary @"<payload>" ' . Url . '/api/delete" -o "<body>"',
			"", "1", -50, "delete", 15000])
	for Kind in _LOAR_KINDS {
		Plan := Cases[Kind]
		for Key in ["runs", "results", "timers", "debugs", "deadlines"]
			World[Key] := []
		Owner := _LOAR_Start(World, Kind)
		AssertEqual(Plan[1], Owner["kind"])
		AssertEqual("ollama", Owner["backend"])
		AssertEqual("http://127.0.0.1:18434", Owner["endpoint"])
		AssertEqual(Plan[2], Owner["identity"])
		if Kind != "enable"
			AssertEqual("http://127.0.0.1:18434", Owner["origin_custody"].Call("origin"))
		AssertEqual(4242, Owner["process_pid"])
		AssertTrue(_LLM_AuxOwners[Plan[1]] == Owner, Kind . " takes its slot")
		AssertEqual(0, A_IsCritical, Kind . " gives the message pump back")

		AssertEqual(1, World["runs"].Length)
		Run := World["runs"][1]
		Expected := StrReplace(StrReplace(Plan[4], "<body>", Run["body"]), "<payload>", Run.Get("payload_path", ""))
		AssertEqual(Expected, Run["curl"], Kind . " command")
		SplitPath(Run["body"], &Name, &Directory)
		AssertTrue(RegExMatch(Name, "^" . Plan[3] . "\d+_\d+\.out$"), Kind . " names its private file: " . Name)
		AssertTrue(InStr(Directory, "\ergopti_llm_"), Kind . " writes in the private directory")
		AssertEqual(Run["body"] . ".exit", Run["exit"])
		AssertEqual("", Run["directory"])
		AssertEqual("Hide", Run["options"])
		AssertEqual(true, Run["critical"], Kind . " publishes its process and its owner together")
		if Kind == "delete" {
			AssertEqual('{"name":"model-a"}', Run["payload"])
			AssertTrue(RegExMatch(Run["payload_path"], "\\ergopti_ollama_delete_\d+_\d+\.json$"))
			AssertEqual(RegExReplace(Run["body"], "\.out$"), RegExReplace(Run["payload_path"], "\.json$"))
		}
		AssertEqual(1, World["debugs"].Length)
		AssertContains(World["debugs"][1][2], "operation=" . Plan[8] . " ")
		AssertEqual(Owner["token"], World["debugs"][1][3])
		AssertEqual(41, World["debugs"][1][4])

		AssertEqual(0, World["results"].Length, Kind . " waits for curl")
		AssertEqual(1, World["timers"].Length)
		AssertEqual(Plan[7], World["timers"][1]["period"])
		AssertEqual(Plan[9], World["deadlines"][1], Kind . " gives up after its own delay")
		AssertTrue(A_TickCount - World["start_tick"] < 60000 && World["start_tick"] <= A_TickCount,
			Kind . " is dated when it starts")
		_LOAR_Pump(World)
		AssertEqual(2, World["timers"].Length, Kind . " keeps polling")

		_LOAR_Reply(World, Plan[5])
		_LOAR_Pump(World)
		AssertEqual(Plan[6], _LRL_Joined(World["results"]), Kind . " answer")
		AssertEqual(0, World["task"].Calls, Kind . " does not terminate a curl that ended")
		AssertEqual(true, World["process"]["released"])
		AssertEqual(0, _LLM_AuxOwners.Count + _LLM_AuxCleanupDebt.Count + _LLM_CurlCleanupDebt.Count)
		_LOAR_AssertNoFiles(World, Kind)
		_LOAR_Pump(World)
		AssertEqual(1, World["results"].Length, Kind . " answers once")
	}
	AssertEqual(0, World["errors"].Length)
}
Test("Ollama requests: each one asks its own address and answers once", _LOAR_With.Bind(_LOAR_Answers))

_LOAR_BadAnswers(World) {
	global _LOAR_REFUSALS
	for Row in [["ping", "500", "0", "0"], ["ping", "200", "28", "0"], ["enable", "503", "0", "ok=1 status=503 body={}"],
		["enable", "000", "7", "ok=0 status=0 body={}"], ["tags", "500", "0", "list:"], ["tags", "200", "7", "list:"],
		["strict", "500", "0", _LOAR_REFUSALS["strict"]], ["strict", "200", "7", _LOAR_REFUSALS["strict"]],
		["strict", "200", "0", "ok=0 reason=unreadable_model_list"], ["delete", "404", "0", "0"], ["delete", "200", "7", "0"]] {
		World["results"] := []
		_LOAR_Start(World, Row[1])
		_LOAR_Reply(World, "{}", Row[2], Row[3])
		_LOAR_Pump(World)
		AssertEqual(Row[4], _LRL_Joined(World["results"]), Row[1] . " with status " . Row[2] . ", exit " . Row[3])
	}
}
Test("Ollama requests: a failed transfer is never a good answer", _LOAR_With.Bind(_LOAR_BadAnswers))

_LOAR_Timeouts(World) {
	global _LOAR_KINDS, _LOAR_REFUSALS, _LLM_AuxOwners
	for Kind in _LOAR_KINDS {
		World["results"] := [], World["expired"] := false
		_LOAR_Start(World, Kind)
		World["expired"] := true
		_LOAR_Pump(World)
		AssertEqual(_LOAR_REFUSALS[Kind], _LRL_Joined(World["results"]), Kind . " timeout")
		AssertEqual(1, World["task"].Calls, Kind . " terminates the curl it gives up on")
		AssertEqual(true, World["process"]["released"])
		AssertEqual(0, _LLM_AuxOwners.Count)
	}
}
Test("Ollama requests: a silent curl is terminated and answered for", _LOAR_With.Bind(_LOAR_Timeouts))




; ===============================================
; ===============================================
; ======= 3/ Refused Before The Launch ==========
; ===============================================
; ===============================================

_LOAR_AssertSetupFailure(World, Kind, Stage, Owner, ErrorType, NativeCode, Terminations) {
	global _LOAR_REFUSALS, _LLM_AuxOwners
	Label := Kind . " failing at " . Stage
	AssertEqual(1, World["errors"].Length, Label . " is logged once")
	Line := World["errors"][1]
	AssertContains(Line[2], "Auxiliary setup failed")
	Operation := Map("ping", "ping", "enable", "ping", "tags", "tags", "strict", "tags", "delete", "delete")[Kind]
	AssertEqual(_LRL_Joined([Operation, Stage, Owner["token"], 41, ErrorType, NativeCode]),
		_LRL_Joined([Line[3], Line[4], Line[5], Line[6], Line[7], Line[8]]), Label)
	AssertEqual(_LOAR_REFUSALS[Kind], _LRL_Joined(World["results"]), Label . " still answers")
	AssertEqual(Terminations, World["task"] ? World["task"].Calls : 0, Label . " ends only a child it started")
	AssertEqual(0, _LLM_AuxOwners.Count, Label . " frees the slot")
	AssertEqual(0, A_IsCritical, Label)
	_LOAR_AssertNoFiles(World, Label)
}

_LOAR_Raise(Failure, Self, *) {
	Self.DeleteProp("Call")
	throw Failure
}

_LOAR_SetupFailures(World) {
	global _LOAR_KINDS, _LLM_Ollama_InstanceNonce
	Nonce := _LLM_Ollama_InstanceNonce
	Polls := Map("ping", _LLM_Ollama_PingPoll, "enable", _LLM_Ollama_PingPoll, "tags", _LLM_Ollama_TagsPoll,
		"strict", _LLM_Ollama_TagsPoll, "delete", _LLM_Ollama_DeletePoll)
	for Kind in _LOAR_KINDS {
		for Stage in ["private_directory", "resource_binding", "command_build", "process_launch", "poll_handoff"] {
			for Key in ["errors", "results", "runs"]
				World[Key] := []
			World["task"] := 0, World["run_error"] := 0
			Failure := Error("controlled setup failure"), Code := 0
			switch Stage {
				case "private_directory": _LLM_Ollama_InstanceNonce := "invalid"
				case "resource_binding": _LRL_Patch(World, LLM_AuxBindResources, _LOAR_Raise.Bind(Failure))
				case "command_build": _LRL_Patch(World, _LLM_CurlMaxFileSizeArg, _LOAR_Raise.Bind(Failure))
				case "process_launch": World["run_error"] := OSError(5), Code := 5
				case "poll_handoff": _LRL_Patch(World, Polls[Kind], _LOAR_Raise.Bind(Failure))
			}
			Owner := _LOAR_Start(World, Kind)
			_LLM_Ollama_InstanceNonce := Nonce
			_LOAR_AssertSetupFailure(World, Kind, Stage, Owner,
				Stage == "private_directory" ? "ValueError" : Code ? "OSError" : "Error", Code,
				Stage == "poll_handoff" ? 1 : 0)
		}
	}
}
Test("Ollama requests: a failed step is named, cleaned and answered", _LOAR_With.Bind(_LOAR_SetupFailures))

_LOAR_Superseded(World) {
	global _LOAR_KINDS, _LLM_AuxCleanupDebt
	for Kind in _LOAR_KINDS {
		World["runs"] := [], World["run_action"] := 0
		Stale := LLM_AuxBegin("stale", Map("endpoint", "http://127.0.0.1:18434"))
		LLM_AuxInvalidate()
		AssertTrue(_LOAR_Start(World, Kind, Stale) == Stale)
		AssertEqual(0, World["runs"].Length, Kind . " starts nothing for a retired owner")

		World["run_action"] := (*) => LLM_AuxInvalidate()
		Owner := _LOAR_Start(World, Kind)
		AssertEqual(1, World["runs"].Length)
		AssertEqual(1, World["task"].Calls, Kind . " retired while it launched is terminated")
		AssertEqual(true, World["process"]["released"])
		AssertEqual(false, LLM_AuxIsCurrent(Owner))

		World["run_action"] := 0
		Owner := _LOAR_Start(World, Kind)
		LLM_AuxInvalidate()
		AssertEqual(1, World["task"].Calls, Kind . " retired while it polls is terminated")
		Armed := World["timers"].Length
		_LOAR_Pump(World)
		AssertEqual(Armed, World["timers"].Length, Kind . " no longer polls")
		AssertEqual(0, _LLM_AuxCleanupDebt.Count)
		_LOAR_AssertNoFiles(World, Kind)
	}
	AssertEqual(0, World["results"].Length, "a superseded request never answers")
	AssertEqual(0, World["errors"].Length)
}
Test("Ollama requests: a superseded request ends its curl and stays silent", _LOAR_With.Bind(_LOAR_Superseded))




; ===============================================
; ===============================================
; ======= 4/ Address Custody ====================
; ===============================================
; ===============================================

; An owner whose address receipt is played by the test: Answers[n] is its n-th
; answer (a function runs first and then counts as true), and true afterwards.
_LOAR_Custody(Asked, Answers, Action, Origin := "") {
	Asked.Push(Action . "@" . Origin)
	Answer := Asked.Length <= Answers.Length ? Answers[Asked.Length] : true
	if HasMethod(Answer, "Call") {
		Answer.Call()
		return true
	}
	return Answer
}

_LOAR_CustodyOwner(Asked, Answers, Endpoint := "http://a") {
	return LLM_AuxBegin("custody", Map("endpoint", Endpoint, "origin_custody", _LOAR_Custody.Bind(Asked, Answers)))
}

_LOAR_CustodyEveryStep(World) {
	Bodies := Map("ping", '{"version":"1"}', "tags", '{"models":[]}',
		"strict", '{"models":[]}', "delete", "")
	; How often the address is confirmed before the launch, and in all.
	Counts := Map("ping", [2, 4], "tags", [1, 3], "strict", [1, 3], "delete", [1, 2])
	for Kind in ["ping", "tags", "strict", "delete"] {
		Before := Counts[Kind][1], Total := Counts[Kind][2]
		Asked := [], World["results"] := [], World["runs"] := []
		Owner := _LOAR_CustodyOwner(Asked, [])
		_LOAR_Start(World, Kind, Owner)
		AssertEqual(Before, Asked.Length, Kind . " confirms its address before the launch")
		AssertContains(World["runs"][1]["curl"], '"http://a/api/')
		_LOAR_Reply(World, Bodies[Kind])
		_LOAR_Pump(World)
		AssertEqual(Total, Asked.Length, Kind . " confirms its address again before it answers")
		for Question in Asked
			AssertEqual("current@http://a", Question)
		AssertEqual(1, World["results"].Length)

		loop Total {
			Answers := []
			loop A_Index - 1
				Answers.Push(true)
			Step := A_Index
			Answers.Push(false)
			Asked := [], World["results"] := [], World["runs"] := []
			Owner := _LOAR_CustodyOwner(Asked, Answers)
			_LOAR_Start(World, Kind, Owner)
			AssertEqual(Step > Before ? 1 : 0, World["runs"].Length, Kind . " losing its address at check " . Step)
			if Step > Before {
				_LOAR_Reply(World, Bodies[Kind])
				_LOAR_Pump(World)
				AssertEqual(0, World["results"].Length, Kind . " never answers for another server")
			}
			LLM_AuxInvalidate()
		}
	}
}
Test("Ollama requests: the captured address is confirmed at every step", _LOAR_With.Bind(_LOAR_CustodyEveryStep))

_LOAR_RetiredByReader(World) {
	for Step in [3, 4] {
		Asked := [], World["results"] := []
		Answers := [true, true, true, true]
		Answers[Step] := (*) => LLM_AuxInvalidate()
		_LOAR_Start(World, "ping", _LOAR_CustodyOwner(Asked, Answers))
		_LOAR_Reply(World, '{"version":"1"}')
		_LOAR_Pump(World)
		AssertEqual(Step, Asked.Length)
		AssertEqual(0, World["results"].Length, "a reader that retires the request also silences it")
	}
}
Test("Ollama requests: a request retired by its own address reader stays silent", _LOAR_With.Bind(_LOAR_RetiredByReader))

_LOAR_Origins(World) {
	global LLM_OLLAMA_BASE_URL
	for Endpoint in ["", 5] {
		for Kind in ["ping", "tags", "strict"] {
			Asked := [], World["results"] := []
			_LOAR_Start(World, Kind, _LOAR_CustodyOwner(Asked, [], Endpoint))
			AssertEqual(0, World["runs"].Length, Kind . " needs an address")
			AssertEqual(1, World["results"].Length)
			for Question in Asked
				AssertEqual("current@" . Endpoint, Question)
		}
	}
	for Kind in ["ping", "tags", "strict", "delete"] {
		Asked := [], World["runs"] := []
		Owner := _LOAR_CustodyOwner(Asked, [])
		Owner.Delete("endpoint")
		_LOAR_Start(World, Kind, Owner)
		AssertEqual(Kind == "delete" ? 1 : 0, World["runs"].Length)
		if Kind == "delete" {
			AssertContains(World["runs"][1]["curl"], ' "/api/delete" ')
			_LOAR_Reply(World, "")
			_LOAR_Pump(World)
		}
		AssertTrue(Asked.Length > 0)
		for Question in Asked
			AssertEqual("current@", Question, Kind . " asks for the address it was given")
		LLM_AuxInvalidate()
	}

	; Without a receipt only the strict requests follow the selected address.
	for Row in [["ping", 1], ["enable", 0], ["tags", 1], ["strict", 0], ["delete", 1]] {
		World["runs"] := []
		_LOAR_Start(World, Row[1], LLM_AuxBegin("foreign", Map("endpoint", "http://b")))
		AssertEqual(Row[2], World["runs"].Length, Row[1] . " for an address that is not selected")
		LLM_AuxInvalidate()
	}
	Plain := LLM_AuxBegin("plain")
	Plain.Delete("endpoint")
	World["runs"] := []
	_LOAR_Start(World, "ping", Plain)
	AssertContains(World["runs"][1]["curl"], ' "/api/version"')
	LLM_AuxInvalidate()

	; The selected address changes while the command is being built.
	Change(Self, *) {
		global LLM_OLLAMA_BASE_URL
		LLM_OLLAMA_BASE_URL := "http://127.0.0.1:18435"
		return ""
	}
	World["runs"] := [], World["errors"] := [], World["results"] := []
	_LRL_Patch(World, _LLM_CurlMaxFileSizeArg, Change)
	_LOAR_Start(World, "enable", LLM_AuxBegin("moved", Map("endpoint", "http://127.0.0.1:18434")))
	AssertEqual(0, World["runs"].Length, "the address is confirmed again at the launch")
	AssertEqual("process_launch", World["errors"][1][4])
	AssertEqual("ok=0 status=0 body=", _LRL_Joined(World["results"]))
}
Test("Ollama requests: only the address a request was given is asked", _LOAR_With.Bind(_LOAR_Origins))

_LOAR_TagsAddress(World) {
	Owner := LLM_AuxBegin("tags", Map("endpoint", "http://b"))
	AssertEqual("http://b", _LLM_OllamaTagsOrigin(Owner, false))
	_LRL_AssertRefused("Error", "models ownership is no longer current", _LLM_OllamaTagsOrigin.Bind(Owner, true),
		"a strict list from an address that is not selected")
	Owner["endpoint"] := "http://127.0.0.1:18434"
	AssertEqual("http://127.0.0.1:18434", _LLM_OllamaTagsOrigin(Owner, true))
	for Endpoint in ["", 5, "missing"] {
		if Endpoint == "missing"
			Owner.Delete("endpoint")
		else
			Owner["endpoint"] := Endpoint
		_LRL_AssertRefused("Error", "models ownership is no longer current", _LLM_OllamaTagsOrigin.Bind(Owner, false),
			"a list without an address")
	}
}
Test("Ollama requests: a model list needs an address it may use", _LOAR_With.Bind(_LOAR_TagsAddress))




; ===============================================
; ===============================================
; ======= 5/ Deletion ===========================
; ===============================================
; ===============================================

_LOAR_DeletePort(World) {
	return Map("temp_dir", (*) => A_Temp, "write", (Path, Text) => (World["steps"].Push("write", Path, Text), true),
		"delete", (Path) => (World["steps"].Push("delete", Path), true), "tick", (*) => 777,
		"run", (Command, Directory, Options, &Pid, &Owner) => _LLM_CurlArtifactRun.Call(Command, Directory, Options, &Pid, &Owner),
		"poll", (Args*) => World["polled"] := Args)
}

_LOAR_DeletePorts(World) {
	Receive := _LOAR_Receive.Bind(World)
	Port := _LOAR_DeletePort(World)
	Owner := LLM_OllamaDeleteModel_Async('a"b', Receive, Port)
	AssertEqual("write", World["steps"][1])
	AssertEqual('{"name":"a\"b"}', World["steps"][3], "a quote in a name stays inside its JSON text")
	Payload := World["steps"][2]
	AssertEqual(1, InStr(Payload, A_Temp . "\ergopti_ollama_delete_"))
	Polled := World["polled"], Body := RegExReplace(Payload, "\.json$", ".out")
	for Index, Value in [World["process"], Payload, Body, Body . ".status", Body . ".exit", 'a"b']
		AssertEqual(Value, Polled[Index], "poll argument " . Index)
	AssertEqual(777, Polled[8])
	AssertTrue(Polled[9] == Owner && Polled[10] == Port)
	World["steps"] := []
	LLM_AuxInvalidate()
	AssertEqual(_LRL_Joined(["delete", Payload, "delete", Body, "delete", Body . ".status", "delete", Body . ".exit"]),
		_LRL_Joined(World["steps"]), "all four private files go through the given deletion")
	AssertEqual(1, World["task"].Calls)

	Port["write"] := (*) => false
	Owner := LLM_AuxBegin("refused", Map("endpoint", "http://a")), World["runs"] := []
	LLM_OllamaDeleteModel_Async("a", Receive, Port, Owner)
	AssertEqual("0", _LRL_Joined(World["results"]), "a payload that cannot be written fails the deletion")
	AssertEqual(0, World["runs"].Length)
	Line := World["warnings"][World["warnings"].Length]
	AssertContains(Line[2], "payload write refused")
	AssertEqual(Owner["token"], Line[3])
	AssertEqual(42, Line[4])

	World["results"] := [], World["errors"] := []
	Port["write"] := _LRL_Does(World, "write", Error("controlled write failure"))
	LLM_OllamaDeleteModel_Async("a", Receive, Port)
	AssertEqual("payload_write", World["errors"][1][4])
	AssertEqual("0", _LRL_Joined(World["results"]))

	World["results"] := []
	LLM_OllamaDeleteModel_Async("", Receive, Port)
	AssertEqual("0", _LRL_Joined(World["results"]), "an empty name deletes nothing")
	AssertEqual(0, World["runs"].Length)
}
Test("Ollama deletion: the payload names the model and every file is private", _LOAR_With.Bind(_LOAR_DeletePorts))

_LOAR_DeletionRetiredWhileWriting(World) {
	Port := _LOAR_DeletePort(World)
	Port["write"] := (*) => (LLM_AuxInvalidate(), true)
	Owner := _LOAR_Start(World, "delete", 0, Port)
	AssertEqual(false, LLM_AuxIsCurrent(Owner))
	AssertEqual(0, World["runs"].Length, "a deletion retired while it writes is never sent")
	AssertEqual(0, World["results"].Length)
	AssertEqual(0, World["errors"].Length)
}
Test("Ollama deletion: a retired deletion is never sent", _LOAR_With.Bind(_LOAR_DeletionRetiredWhileWriting))

_LOAR_DeletionRetiredWhileClosing(World) {
	Owner := LLM_AuxBegin("delete")
	Port := Map("read_terminal", (*) => Map("complete", true, "exit", 0, "status", 200, "body_read", true, "body", ""),
		"close_process", (*) => (LLM_AuxInvalidate(), true))
	Process := Map("pid", 4242, "handle", 9101, "released", false, "releasing", false, "cleanup_debt_id", 0)
	_LLM_Ollama_DeletePoll(Process, "p", "b", "s", "e", "model-a", _LOAR_Receive.Bind(World), 0, Owner, Port)
	AssertEqual(true, Process["released"])
	AssertEqual(0, World["results"].Length, "a deletion retired while its handle closes stays silent")
	AssertEqual(0, World["successes"].Length)
}
Test("Ollama deletion: a result that lost its owner is dropped", _LOAR_With.Bind(_LOAR_DeletionRetiredWhileClosing))




; ===============================================
; ===============================================
; ======= 6/ Shared Steps =======================
; ===============================================
; ===============================================

_LOAR_Results(World) {
	global _LLM_AuxOwners
	Given := Map("kind", "mine")
	AssertTrue(_LLM_OllamaAuxOwner(Given, "tags") == Given, "a caller's owner is used as it is")
	Owner := LLM_AuxBegin("tags")
	Failure := _LRL_Does(World, "callback", Error("controlled callback failure"))
	AssertEqual(true, _LLM_OllamaInvokeAuxResult(Owner, Failure, 1))
	AssertEqual("on_result", World["errors"][1][3], "a failed callback is named in the log")
	AssertEqual(0, _LLM_AuxOwners.Count, "a failed callback still ends the request")
	AssertEqual(false, _LLM_OllamaInvokeAuxResult(Owner, Failure, 1))
	AssertEqual(false, _LLM_OllamaInvokeCurrentAuxCallback(Owner, Failure, 1))
	AssertEqual(1, World["steps"].Length)
	Owner := LLM_AuxBegin("tags")
	AssertEqual(true, _LLM_OllamaInvokeCurrentAuxCallback(Owner, Failure, 1))
	AssertEqual("on_result", World["errors"][2][3])
	AssertEqual(true, LLM_AuxIsCurrent(Owner), "this step leaves the slot to its caller")

	Asked := []
	Lost := _LOAR_CustodyOwner(Asked, [false])
	AssertEqual(false, _LLM_OllamaInvokeAuxResult(Lost, _LOAR_Receive.Bind(World), 1))
	AssertEqual(false, LLM_AuxIsCurrent(Lost), "a request that lost its address is over")
	Retired := _LOAR_CustodyOwner(Asked := [], [(*) => LLM_AuxInvalidate()])
	AssertEqual(false, _LLM_OllamaInvokeAuxResult(Retired, _LOAR_Receive.Bind(World), 1))
	AssertEqual(0, World["results"].Length)

	AssertEqual(true, _LLM_OllamaAuxDeletePaths(["busy"], (*) => false), "the curl ledger owns a locked file")
	AssertEqual(1, _LLM_CurlCleanupDebt.Count)
	_LLM_CurlCleanupDebt.Clear()
}
Test("Ollama requests: a result is given once and ends its request", _LOAR_With.Bind(_LOAR_Results))

_LOAR_TagsFinalizer(World) {
	Path := A_Temp . "\ergopti_tags_final_" . A_TickCount . "_" . Random(1, 1000000) . ".out"
	FileAppend("private", Path, "UTF-8-RAW")
	_LLM_Ollama_TagsFinalize([Path], Map())
	AssertFalse(FileExist(Path), "an owner without a listener is finalized")
	Owner := Map("on_retired", _LRL_Does(World, "retired"))
	_LLM_Ollama_TagsFinalize([], Owner)
	AssertEqual("retired", _LRL_Joined(World["steps"]))
	AssertEqual(0, Owner["on_retired"], "the listener is released once told")
	Next := (*) => true
	Owner["on_retired"] := (*) => Owner["on_retired"] := Next
	_LLM_Ollama_TagsFinalize([], Owner)
	AssertTrue(Owner["on_retired"] == Next, "a listener set meanwhile is kept")
	Owner["on_retired"] := (*) => Owner.Delete("on_retired")
	_LLM_Ollama_TagsFinalize([], Owner)
	AssertFalse(Owner.Has("on_retired"), "a listener that left stays gone")
}
Test("Ollama requests: a finished list tells its listener once", _LOAR_With.Bind(_LOAR_TagsFinalizer))
