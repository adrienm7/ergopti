; tests/unit/ai/servers/test_ollama_managed_listener.ahk

; ==============================================================================
; MODULE: Managed Ollama Listener Tests
; DESCRIPTION:
; Proves where requests may go: the admitted managed listener, the configured one,
; or nowhere; and how long a captured origin stays valid.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Listener origin =======
; ==================================
; ==================================

_NBC_OriginAdmission(Rig) {
	global _LLM_ManagedBootstrap, LLM_OLLAMA_BASE_URL
	Refusal := "The exact managed Ollama listener is not currently admitted."
	AssertEqual("http://localhost:23456", LLM_OllamaRequestOrigin(), "without a flow, the configured port")
	AssertEqual(false, LLM_OllamaManagedOriginRequired())
	_LLM_ManagedBootstrap := Rig.Flow
	AssertEqual("http://localhost:23456", LLM_OllamaRequestOrigin(), "a flow that owns no runtime")
	AssertEqual(false, LLM_OllamaManagedOriginRequired())
	Rig.Launch()
	AssertEqual(true, LLM_OllamaManagedOriginRequired())
	AssertEqual(Refusal, _NFP_Caught(LLM_OllamaRequestOrigin, "a starting listener").Message)
	AssertEqual(false, LLM_OllamaOriginMatches("http://127.0.0.1:23456"), "a starting listener matches nothing")
	Rig.Answer(), Rig.Version()
	SetTimer(Rig.Flow.Timer, 0)
	AssertEqual("http://127.0.0.1:23456", LLM_OllamaRequestOrigin())
	AssertEqual(true, LLM_OllamaOriginMatches("http://127.0.0.1:23456"))
	for Other in ["http://localhost:23456", "HTTP://127.0.0.1:23456", 0, ""]
		AssertEqual(false, LLM_OllamaOriginMatches(Other), "origin " . A_Index)
	Rig.Runtime.Identity := false
	AssertEqual(Refusal, _NFP_Caught(LLM_OllamaRequestOrigin, "a dead listener").Message)
	Rig.Runtime.Identity := true
	Rig.CurrentValue := false
	AssertEqual(Refusal, _NFP_Caught(LLM_OllamaRequestOrigin, "a withdrawn listener").Message)
}
Test("managed custody: requests go to the admitted listener or nowhere", _NBF_With.Bind(_NBC_OriginAdmission))

_NBC_ProbeOwner(Rig) {
	global _LLM_ManagedBootstrap
	Origin := "http://127.0.0.1:23456"
	Rig.MakeReady()
	_LLM_ManagedBootstrap := Rig.Flow
	Kinds := ["nbc_probe_version", "nbc_probe_models", "nbc_probe_other"]
	Owners := []
	try {
		for Kind in Kinds
			Owners.Push(LLM_AuxBegin(Kind, Map("endpoint", Origin)))
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin), "a flow without its probe prefix owns none")
		Rig.Flow.AuxPrefix := "nbc_probe_"
		AssertEqual(true, LLM_ManagedBootstrapOriginIsCurrent(Owners[1], Origin))
		AssertEqual(true, LLM_ManagedBootstrapOriginIsCurrent(Owners[2], Origin))
		AssertEqual(false, LLM_ManagedBootstrapOriginIsCurrent(Owners[3], Origin), "another probe")
		AssertEqual(false, LLM_ManagedBootstrapOriginIsCurrent(0, Origin))
		AssertEqual(false, LLM_ManagedBootstrapOriginIsCurrent(Owners[1], "http://127.0.0.1:23457"))
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owners[1], Origin))
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], Origin), "a stranger's probe of a managed listener")
		Owners[2]["endpoint"] := "http://127.0.0.1:23457"
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[2], Origin), "a probe begun for another endpoint")
		Rig.Flow.ServerReady := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin), "a server that has not answered")
		Rig.Flow.ServerReady := true
		Rig.Runtime.Identity := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin))
		Rig.Runtime.Identity := true, Rig.CurrentValue := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin))
		Rig.CurrentValue := true, Rig.Runtime.Owned := false
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin))
		Rig.Runtime.Owned := true
		AssertEqual(true, Rig.Flow.OwnsProbe(Owners[1], Origin))
		LLM_AuxFinish(Owners[1])
		AssertEqual(false, Rig.Flow.OwnsProbe(Owners[1], Origin), "a finished probe")
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[1], Origin))
		; Without a managed runtime, the configured origin alone is probed.
		_LLM_ManagedBootstrap := 0
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owners[3], "http://localhost:23456"))
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], Origin))
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], "HTTP://localhost:23456"))
		Owners[3]["origin_custody"] := (Action, Expected) => Action == "current" && Expected == Origin
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owners[3], Origin), "a probe's own custody decides")
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owners[3], "http://localhost:23456"))
	} finally
		for Owner in Owners
			LLM_AuxFinish(Owner)
}
Test("managed custody: only its own two probes reach the managed listener", _NBF_With.Bind(_NBC_ProbeOwner))

_NBC_CustodyReceipts(Rig) {
	global LLM_OLLAMA_BASE_URL, _LLM_ManagedBootstrap, _LLM_AuxGeneration
	Configured := "http://localhost:23456"
	Custody := LLM_OllamaCaptureOriginCustody()
	AssertEqual(false, Custody.Call("owned"))
	AssertEqual(Configured, Custody.Call("origin"))
	AssertEqual(true, Custody.Call("current", Configured))
	AssertEqual(false, Custody.Call("current", "HTTP://localhost:23456"))
	AssertEqual(false, Custody.Call("current"))
	AssertEqual("Unknown origin currency operation.", _NFP_Caught(() => Custody.Call("renew"), "an unknown operation").Message)
	AssertEqual(true, LLM_OllamaOriginCustodyCurrent(Custody, Configured))
	for Fake in [0, (*) => "1", (*) => 2, (*) => false, (*) => _NFS_Throw("custody gone")]
		AssertEqual(false, LLM_OllamaOriginCustodyCurrent(Fake, Configured), "custody " . A_Index)
	Seen := []
	AssertEqual(true, LLM_OllamaInvokeOriginCurrent(Custody, Configured, (Values*) => Seen.Push(Values), "nbc", 1, "two"))
	AssertEqual(1, Seen.Length)
	AssertEqual("two", Seen[1][2], "the delivery keeps its arguments")
	AssertEqual(false, LLM_OllamaInvokeOriginCurrent(Custody, "http://localhost:1", (Values*) => Seen.Push(Values), "nbc"))
	AssertEqual(1, Seen.Length)
	; Readers.
	AssertEqual("Origin reader must be callable.", _NFP_Caught(() => LLM_OllamaCaptureOriginCustody("reader"), "a textual reader").Message)
	for Answer in ["http://localhost:1", 0, "HTTP://localhost:23456"] {
		Reply := Answer
		AssertEqual("Origin reader replaced its captured ownership.",
			_NFP_Caught(() => LLM_OllamaCaptureOriginCustody((*) => Reply), "reader " . A_Index).Message)
	}
	AssertEqual(Configured, LLM_OllamaCaptureOriginCustody((*) => Configured).Call("origin"))
	; The endpoint, the generation or a new managed runtime withdraw it.
	LLM_OLLAMA_BASE_URL := "http://localhost:23457"
	AssertEqual(false, Custody.Call("current", Configured))
	AssertEqual("The original origin owner is no longer current.", _NFP_Caught(() => Custody.Call("origin"), "a moved endpoint").Message)
	LLM_OLLAMA_BASE_URL := Configured
	AssertEqual(true, Custody.Call("current", Configured))
	Generation := _LLM_AuxGeneration
	try {
		_LLM_AuxGeneration += 1
		AssertEqual(false, Custody.Call("current", Configured))
	} finally _LLM_AuxGeneration := Generation
	Rig.MakeReady()
	_LLM_ManagedBootstrap := Rig.Flow
	AssertEqual(false, Custody.Call("current", Configured), "a runtime started since")
	Managed := LLM_OllamaCaptureOriginCustody()
	AssertEqual(true, Managed.Call("owned"))
	AssertEqual("http://127.0.0.1:23456", Managed.Call("origin"))
	LLM_OLLAMA_BASE_URL := ""
	_LLM_ManagedBootstrap := 0
	AssertEqual("Origin ownership changed before its reader.", _NFP_Caught(() => LLM_OllamaCaptureOriginCustody(), "no endpoint").Message)
}
Test("managed custody: a captured origin lasts as long as its owner", _NBF_With.Bind(_NBC_CustodyReceipts))

_NBC_CustodyTickets() {
	global _LLM_ManagedBootstrap
	Origin := "http://127.0.0.1:23456"
	Rows := [["generation", 0], ["generation", 2], ["ownership", "1"]]
	for Name in ["origin", "runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256"]
		Rows.Push(["target", Name], ["record", Name], ["both", Name])
	for Row in Rows {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			_LLM_ManagedBootstrap := Rig.Flow
			Custody := LLM_OllamaCaptureOriginCustody()
			AssertEqual(true, Custody.Call("current", Origin))
			switch Row[1] {
				case "generation": Rig.Runtime.Generation := Row[2]
				case "ownership": Rig.Runtime.DefineProp("HasOwner", {Call: (*) => "1"})
				default:
					if Row[1] != "record"
						Rig.Flow.Target[Row[2]] := "moved"
					if Row[1] != "target"
						Rig.Runtime.Record["target"][Row[2]] := "moved"
			}
			if Row[1] == "ownership"
				AssertEqual("Managed origin ownership must return an exact Boolean.",
					_NFP_Caught(() => LLM_OllamaCaptureOriginCustody(), "a textual ownership").Message)
			else
				AssertEqual(false, Custody.Call("current", Origin), Row[1] . " " . Row[2])
		} finally Rig.Close()
	}
}
Test("managed custody: a managed origin is bound to every ticket of its runtime", _NBC_CustodyTickets)

_NBC_CustodyGenerations() {
	global _LLM_ManagedBootstrap
	for Value in [0, -1, "1", 1] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			_LLM_ManagedBootstrap := Rig.Flow
			Rig.Runtime.Generation := Value
			if Value is Integer && Value == 1
				AssertEqual(true, LLM_OllamaCaptureOriginCustody().Call("current", "http://127.0.0.1:23456"))
			else
				AssertEqual("Origin ownership changed before its reader.",
					_NFP_Caught(() => LLM_OllamaCaptureOriginCustody(), "generation " . A_Index).Message)
		} finally Rig.Close()
	}
}
Test("managed custody: a managed origin needs a numbered runtime", _NBC_CustodyGenerations)
