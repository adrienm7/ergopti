; tests/unit/ai/servers/test_ollama_managed_origin_capture.ahk

; ==============================================================================
; MODULE: Managed Ollama Origin Capture Tests
; DESCRIPTION:
; Changes the owner of the Ollama origin at each moment it is being captured or
; read back: before the reader, inside it, and between the checks of a later
; use. Each change alone must withdraw the capture.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Capture =======
; ==========================
; ==========================

global _NBO_ORIGIN := "http://127.0.0.1:23456"
global _NBO_CONFIGURED := "http://localhost:23456"
global _NBO_BEFORE := "Origin ownership changed before its reader."
global _NBO_DURING := "Origin reader replaced its captured ownership."

/** Applies one change to the owner of the origin. */
_NBO_Change(Rig, Kind) {
	global _LLM_ManagedBootstrap, LLM_OLLAMA_BASE_URL, _LLM_AuxGeneration
	Runtime := Rig.Flow.Runtime
	switch Kind {
		case "none": return
		case "flow": _LLM_ManagedBootstrap := 0
		case "url": LLM_OLLAMA_BASE_URL := "http://localhost:23457"
		case "generation": _LLM_AuxGeneration += 1
		case "runtime": Rig.Flow.Runtime := Runtime.Clone()
		case "record": Runtime.Record := Runtime.Record.Clone()
		case "record target": Runtime.Record["target"] := Runtime.Record["target"].Clone()
		case "task": Runtime.Record["task"] := {}
		case "runtime generation": Runtime.Generation += 1
		case "target": Rig.Flow.Target := Rig.Flow.Target.Clone()
		case "ticket": Rig.Flow.Target["ticket"] := "moved"
		case "record ticket": Runtime.Record["target"]["ticket"] := "moved"
		case "started": Runtime.Owned := true
		default: throw ValueError("Unknown change: " . Kind)
	}
}

/** Runs one case with its own rig and gives the auxiliary generation back. */
_NBO_With(Body) {
	global _LLM_AuxGeneration
	Generation := _LLM_AuxGeneration
	Rig := _NBF_Rig()
	Runtime := Rig.Runtime
	try Body.Call(Rig)
	finally {
		_LLM_AuxGeneration := Generation
		Rig.Flow.Runtime := Runtime
		Rig.Close()
	}
}

_NBO_ReaderChanges() {
	; The reader answers the right origin each time: only the ownership tells.
	for Kind in ["none", "flow", "url", "generation", "runtime", "record", "record target", "task", "runtime generation", "target",
			"ticket", "record ticket"]
		_NBO_With(_NBO_ManagedReader.Bind(Kind))
	for Kind in ["none", "url", "generation", "started"]
		_NBO_With(_NBO_ConfiguredReader.Bind(Kind))
}
_NBO_ManagedReader(Kind, Rig) {
	global _LLM_ManagedBootstrap, _NBO_ORIGIN, _NBO_DURING
	Rig.MakeReady()
	_LLM_ManagedBootstrap := Rig.Flow
	Rig.Runtime.Record["task"] := {}
	Capture := () => LLM_OllamaCaptureOriginCustody((*) => (_NBO_Change(Rig, Kind), _NBO_ORIGIN))
	if Kind == "none"
		AssertEqual(true, Capture.Call().Call("current", _NBO_ORIGIN))
	else
		AssertEqual(_NBO_DURING, _NFP_Caught(Capture, "a managed reader changing the " . Kind).Message)
}
_NBO_ConfiguredReader(Kind, Rig) {
	global _LLM_ManagedBootstrap, _NBO_CONFIGURED, _NBO_DURING
	; A finished flow keeps its last target; it no longer names the origin.
	Rig.MakeReady()
	Rig.Runtime.Owned := false
	_LLM_ManagedBootstrap := Rig.Flow
	Capture := () => LLM_OllamaCaptureOriginCustody((*) => (_NBO_Change(Rig, Kind), _NBO_CONFIGURED))
	if Kind == "none" {
		Custody := Capture.Call()
		AssertEqual(_NBO_CONFIGURED, Custody.Call("origin"), "a flow without its runtime leaves the configured origin")
		AssertEqual(true, Custody.Call("current", _NBO_CONFIGURED))
	} else
		AssertEqual(_NBO_DURING, _NFP_Caught(Capture, "a configured reader changing the " . Kind).Message)
}
Test("managed origin capture: any change inside the reader withdraws it", _NBO_ReaderChanges)

_NBO_IncompleteOwner() {
	for Kind in ["target", "record target", "ticket", "none"]
		_NBO_With(_NBO_Incomplete.Bind(Kind))
}
_NBO_Incomplete(Kind, Rig) {
	global _LLM_ManagedBootstrap, _NBO_ORIGIN, _NBO_BEFORE
	Rig.MakeReady()
	_LLM_ManagedBootstrap := Rig.Flow
	switch Kind {
		case "target": Rig.Flow.Target := 0
		case "record target": Rig.Runtime.Record["target"] := 0
		case "ticket": Rig.Flow.Target.Delete("ticket"), Rig.Runtime.Record["target"].Delete("ticket")
	}
	Capture := () => LLM_OllamaCaptureOriginCustody((*) => _NBO_ORIGIN)
	if Kind == "none"
		AssertEqual(true, Capture.Call().Call("owned"))
	else
		AssertEqual(_NBO_BEFORE, _NFP_Caught(Capture, "a runtime without its " . Kind).Message)
}
Test("managed origin capture: a runtime missing one identity is not captured", _NBO_IncompleteOwner)





; =============================================
; =============================================
; ======= 2/ Changes between two checks =======
; =============================================
; =============================================

/** Applies a change at the numbered ownership question, as a pumped timer would. */
_NBO_ChangeAt(Rig, Count, Kind) {
	State := {Asked: 0}
	Rig.Runtime.DefineProp("HasOwner", {Call: (Self) => (++State.Asked == Count ? _NBO_Change(Rig, Kind) : 0, Self.Owned)})
	return State
}

_NBO_BeforeReader() {
	; The first question captures the ownership, the second one checks it.
	for Kind in ["flow", "url", "generation", "runtime"]
		_NBO_With(_NBO_Second.Bind(Kind))
}
_NBO_Second(Kind, Rig) {
	global _LLM_ManagedBootstrap, _NBO_CONFIGURED, _NBO_BEFORE
	_LLM_ManagedBootstrap := Rig.Flow
	_NBO_ChangeAt(Rig, 2, Kind)
	AssertEqual(_NBO_BEFORE, _NFP_Caught(() => LLM_OllamaCaptureOriginCustody((*) => _NBO_CONFIGURED), "a late change").Message, Kind)
}
Test("managed origin capture: a change between two checks is seen before the reader", _NBO_BeforeReader)

_NBO_LaterUse(Rig) {
	global _LLM_ManagedBootstrap, _NBO_CONFIGURED
	_LLM_ManagedBootstrap := Rig.Flow
	Custody := LLM_OllamaCaptureOriginCustody()
	State := _NBO_ChangeAt(Rig, 2, "generation")
	AssertEqual(false, Custody.Call("current", _NBO_CONFIGURED), "a change made while the origin is read")
	AssertTrue(State.Asked >= 2, "the change did happen during the use")
}
Test("managed origin capture: a change during a later use withdraws it", _NBO_With.Bind(_NBO_LaterUse))

_NBO_DeadServer(Rig) {
	global _LLM_ManagedBootstrap, _NBO_ORIGIN
	Rig.MakeReady()
	_LLM_ManagedBootstrap := Rig.Flow
	Custody := LLM_OllamaCaptureOriginCustody()
	AssertEqual(true, Custody.Call("current", _NBO_ORIGIN))
	Rig.Runtime.Identity := false
	AssertEqual(false, Custody.Call("current", _NBO_ORIGIN), "every ticket is unchanged, but the server is gone")
}
Test("managed origin capture: a dead server withdraws it", _NBO_With.Bind(_NBO_DeadServer))

_NBO_ProbeEdges(Rig) {
	global _NBO_CONFIGURED
	Owner := LLM_AuxBegin("nbo_probe", Map("endpoint", _NBO_CONFIGURED))
	try {
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owner, _NBO_CONFIGURED))
		AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owner, Map()), "an origin that is no text")
		Owner["origin_custody"] := (*) => true
		AssertEqual(true, LLM_OllamaProbeOriginCurrent(Owner, _NBO_CONFIGURED))
	} finally LLM_AuxFinish(Owner)
	AssertEqual(false, LLM_OllamaProbeOriginCurrent(Owner, _NBO_CONFIGURED), "a finished probe, whatever its custody says")
}
Test("managed origin capture: a probe needs a text origin and a live owner", _NBO_With.Bind(_NBO_ProbeEdges))
