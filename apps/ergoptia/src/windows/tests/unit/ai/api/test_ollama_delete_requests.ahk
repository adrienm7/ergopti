; tests/unit/ai/api/test_ollama_delete_requests.ahk

; ==============================================================================
; MODULE: Ollama Delete Request Tests
; DESCRIPTION:
; Deleting a model cannot be undone, so its request is sent only by the owner
; that asked for it. These tests cover the private payload, a write that fails
; and an owner that is retired before the launch or before the answer.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Deletion ===========================
; ===============================================
; ===============================================

_LODR_DeletePort(World) {
	return Map("temp_dir", (*) => A_Temp, "write", (Path, Text) => (World["steps"].Push("write", Path, Text), true),
		"delete", (Path) => (World["steps"].Push("delete", Path), true), "tick", (*) => 777,
		"run", (Command, Directory, Options, &Pid, &Owner) => _LLM_CurlArtifactRun.Call(Command, Directory, Options, &Pid, &Owner),
		"poll", (Args*) => World["polled"] := Args)
}

_LODR_DeletePorts(World) {
	Receive := _LOAR_Receive.Bind(World)
	Port := _LODR_DeletePort(World)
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
Test("Ollama deletion: the payload names the model and every file is private", _LOAR_With.Bind(_LODR_DeletePorts))

_LODR_DeletionRetiredWhileWriting(World) {
	Port := _LODR_DeletePort(World)
	Port["write"] := (*) => (LLM_AuxInvalidate(), true)
	Owner := _LOAR_Start(World, "delete", 0, Port)
	AssertEqual(false, LLM_AuxIsCurrent(Owner))
	AssertEqual(0, World["runs"].Length, "a deletion retired while it writes is never sent")
	AssertEqual(0, World["results"].Length)
	AssertEqual(0, World["errors"].Length)
}
Test("Ollama deletion: a retired deletion is never sent", _LOAR_With.Bind(_LODR_DeletionRetiredWhileWriting))

_LODR_DeletionRetiredWhileClosing(World) {
	Owner := LLM_AuxBegin("delete")
	Port := Map("read_terminal", (*) => Map("complete", true, "exit", 0, "status", 200, "body_read", true, "body", ""),
		"close_process", (*) => (LLM_AuxInvalidate(), true))
	Process := Map("pid", 4242, "handle", 9101, "released", false, "releasing", false, "cleanup_debt_id", 0)
	_LLM_Ollama_DeletePoll(Process, "p", "b", "s", "e", "model-a", _LOAR_Receive.Bind(World), 0, Owner, Port)
	AssertEqual(true, Process["released"])
	AssertEqual(0, World["results"].Length, "a deletion retired while its handle closes stays silent")
	AssertEqual(0, World["successes"].Length)
}
Test("Ollama deletion: a result that lost its owner is dropped", _LOAR_With.Bind(_LODR_DeletionRetiredWhileClosing))
