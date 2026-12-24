; tests/unit/ai/api/test_ollama_request_addresses.ahk

; ==============================================================================
; MODULE: Ollama Request Address Tests
; DESCRIPTION:
; An Ollama request asks and answers for one server address. These tests make
; that address change at every step, and check that nothing is sent to another
; server and that nothing is answered for it.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Address Custody ====================
; ===============================================
; ===============================================

; An owner whose address receipt is played by the test: Answers[n] is its n-th
; answer (a function runs first and then counts as true), and true afterwards.
_LORA_Custody(Asked, Answers, Action, Origin := "") {
	Asked.Push(Action . "@" . Origin)
	Answer := Asked.Length <= Answers.Length ? Answers[Asked.Length] : true
	if HasMethod(Answer, "Call") {
		Answer.Call()
		return true
	}
	return Answer
}

_LORA_CustodyOwner(Asked, Answers, Endpoint := "http://a") {
	return LLM_AuxBegin("custody", Map("endpoint", Endpoint, "origin_custody", _LORA_Custody.Bind(Asked, Answers)))
}

_LORA_CustodyEveryStep(World) {
	Bodies := Map("ping", '{"version":"1"}', "tags", '{"models":[]}',
		"strict", '{"models":[]}', "delete", "")
	; How often the address is confirmed before the launch, and in all.
	Counts := Map("ping", [2, 4], "tags", [1, 3], "strict", [1, 3], "delete", [1, 2])
	for Kind in ["ping", "tags", "strict", "delete"] {
		Before := Counts[Kind][1], Total := Counts[Kind][2]
		Asked := [], World["results"] := [], World["runs"] := []
		Owner := _LORA_CustodyOwner(Asked, [])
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
			Owner := _LORA_CustodyOwner(Asked, Answers)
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
Test("Ollama requests: the captured address is confirmed at every step", _LOAR_With.Bind(_LORA_CustodyEveryStep))

_LORA_RetiredByReader(World) {
	for Step in [3, 4] {
		Asked := [], World["results"] := []
		Answers := [true, true, true, true]
		Answers[Step] := (*) => LLM_AuxInvalidate()
		_LOAR_Start(World, "ping", _LORA_CustodyOwner(Asked, Answers))
		_LOAR_Reply(World, '{"version":"1"}')
		_LOAR_Pump(World)
		AssertEqual(Step, Asked.Length)
		AssertEqual(0, World["results"].Length, "a reader that retires the request also silences it")
	}
}
Test("Ollama requests: a request retired by its own address reader stays silent", _LOAR_With.Bind(_LORA_RetiredByReader))

_LORA_Origins(World) {
	global LLM_OLLAMA_BASE_URL
	for Endpoint in ["", 5] {
		for Kind in ["ping", "tags", "strict"] {
			Asked := [], World["results"] := []
			_LOAR_Start(World, Kind, _LORA_CustodyOwner(Asked, [], Endpoint))
			AssertEqual(0, World["runs"].Length, Kind . " needs an address")
			AssertEqual(1, World["results"].Length)
			for Question in Asked
				AssertEqual("current@" . Endpoint, Question)
		}
	}
	for Kind in ["ping", "tags", "strict", "delete"] {
		Asked := [], World["runs"] := []
		Owner := _LORA_CustodyOwner(Asked, [])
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
Test("Ollama requests: only the address a request was given is asked", _LOAR_With.Bind(_LORA_Origins))

_LORA_TagsAddress(World) {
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
Test("Ollama requests: a model list needs an address it may use", _LOAR_With.Bind(_LORA_TagsAddress))
