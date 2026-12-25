; tests/unit/ai/ui_mutation/test_lifecycle_enable_admission.ahk

; ==============================================================================
; MODULE: Lifecycle Mutation Tests: confirmed local AI enable
; DESCRIPTION:
; Pins the enable request from its snapshot to its commit: each refusal before
; the probe, before the write and before the retry, the exact borrowed handoff of
; a running managed daemon, and the absence of effects whenever one refuses.
; ==============================================================================

#Requires AutoHotkey v2.0

/** A snapshot the shared policy admits, with Changes applied. */
_LifecycleMut_Snapshot(Changes*) {
	Snapshot := Map("backend", "ollama", "model", "local-a", "origin", "http://127.0.0.1:18148",
		"generation", 41, "enabled", false, "paused", false, "blocked", false)
	if Changes.Length
		Snapshot.Set(Changes*)
	return Snapshot
}

_LifecycleMut_Bytes(Text) {
	Bytes := Buffer(StrPut(Text, "UTF-8") - 1)
	if Bytes.Size
		StrPut(Text, Bytes, Bytes.Size, "UTF-8")
	return Bytes
}

_LifecycleMut_Source(Text := "source", Path := "C:\fixture.toml") {
	return Map("path", Path, "bytes", _LifecycleMut_Bytes(Text))
}

/** Answers each call with the next of Values, the last one from then on. */
_LifecycleMut_Sequence(Env, Name, Values) {
	Next := 0
	return (*) => (Env.Calls.Push({Name: Name}), Next := Min(Next + 1, Values.Length), Values[Next])
}

/** A pending request holding an admitted snapshot and source. */
_LifecycleMut_Request(Port) {
	global _LLM_Menu_EnableAdmission
	_LLM_Menu_EnableAdmission := Map("active", true, "captured", _LifecycleMut_Snapshot(),
		"source", _LifecycleMut_Source(), "port", Port, "aux", 0)
	return _LLM_Menu_EnableAdmission
}





; ============================
; ============================
; ======= 1/ Snapshots =======
; ============================
; ============================

_LifecycleMut_EnableSnapshot(Env) {
	global _LLM_Menu, _LLM_AuxCleanupDebt, _LLM_CurlCleanupDebt
	_LLM_Menu["enabled"] := false
	_LifecycleMut_AssertMap(_LifecycleMut_Snapshot(), _LLM_Menu_EnableSnapshot(), "a settled driver")
	_LLM_Menu := Map()
	_LifecycleMut_AssertMap(_LifecycleMut_Snapshot("backend", "", "model", "", "enabled", true),
		_LLM_Menu_EnableSnapshot(), "an empty menu state never reads as off")
	Suspend(true)
	AssertEqual(1, _LLM_Menu_EnableSnapshot()["paused"])
	Suspend(false)
	_LLM_AuxCleanupDebt[1] := Map("resources", Map("cancel", (*) => false), "cancel_work", true, "running", false)
	AssertEqual(1, _LLM_Menu_EnableSnapshot()["blocked"], "a request that would not end")
	_LLM_AuxCleanupDebt := Map()
	AssertEqual(0, _LLM_Menu_EnableSnapshot()["blocked"])
	_LLM_CurlCleanupDebt[1] := Map("kind", "paths", "paths", ["C:\fixture.out"], "delete", (*) => false,
		"running", false)
	AssertEqual(1, _LLM_Menu_EnableSnapshot()["blocked"], "a transfer file that would not go")
	_LLM_CurlCleanupDebt := Map()
	AssertEqual(0, _LLM_Menu_EnableSnapshot()["blocked"])
}
Test("lifecycle enable: a snapshot reads the settings, the pause and both cleanup debts",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableSnapshot))

_LifecycleMut_EnablePort(Env) {
	Own := () => "own", Default := () => "default"
	AssertTrue(_LLM_Menu_EnablePort(Map("probe", Own), "probe", Default) == Own)
	AssertTrue(_LLM_Menu_EnablePort(Map("other", Own), "probe", Default) == Default)
	for Port in [0, "", {probe: Own}]
		AssertTrue(_LLM_Menu_EnablePort(Port, "probe", Default) == Default, "port " . A_Index)
	for Item in [0, "text", {}] {
		Value := Item
		_LifecycleMut_AssertRaises(() => _LLM_Menu_EnablePort(Map("probe", Value), "probe", Default), TypeError,
			"Enable admission port requires callable 'probe'.", "value " . A_Index)
	}
}
Test("lifecycle enable: a port replaces exactly the callables it names",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnablePort))

_LifecycleMut_EnableSource(Env) {
	global ConfigurationFile
	ConfigurationFile := A_Temp . "\ergopti_lifecycle_source_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	try {
		FileAppend('[llm]`nmodel = "é"`n', ConfigurationFile, "UTF-8-RAW")
		Source := _LLM_Menu_EnableReadSource()
		AssertEqual(2, Source.Count)
		AssertEqual(ConfigurationFile, Source["path"])
		AssertEqual(FileGetSize(ConfigurationFile), Source["bytes"].Size)
		AssertEqual('[llm]`nmodel = "é"`n', StrGet(Source["bytes"], "UTF-8"))
	} finally {
		if FileExist(ConfigurationFile)
			FileDelete(ConfigurationFile)
	}
	Same := (A, B) => _LLM_Menu_EnableSourceMatches(A, B)
	Reference := _LifecycleMut_Source("abc")
	AssertEqual(1, Same(Reference, _LifecycleMut_Source("abc")))
	AssertEqual(1, Same(Reference, _LifecycleMut_Source("abc", "c:\FIXTURE.toml")), "Windows paths ignore case")
	AssertEqual(1, Same(_LifecycleMut_Source(""), _LifecycleMut_Source("")), "two empty documents")
	AssertEqual(0, Same(Reference, _LifecycleMut_Source("abc", "C:\other.toml")))
	for Text in ["xbc", "axc", "abx", "ab", "abcd", ""]
		AssertEqual(0, Same(Reference, _LifecycleMut_Source(Text)), "bytes '" . Text . "'")
	AssertEqual(0, Same(0, Reference))
	AssertEqual(0, Same(Reference, 0))
	NoBytes := Map("path", "C:\fixture.toml")
	AssertEqual(0, Same(NoBytes, Reference))
	AssertEqual(0, Same(Reference, NoBytes))
	AssertEqual(0, Same(NoBytes, NoBytes), "an unread document matches nothing")
	NoPath := Map("bytes", _LifecycleMut_Bytes("abc"))
	AssertEqual(0, Same(NoPath, Reference))
	AssertEqual(0, Same(Reference, NoPath))
	AssertEqual(1, Same(NoPath, NoPath.Clone()), "an absent path reads as the same absence")
}
Test("lifecycle enable: a source is its path and its exact bytes",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableSource))

_LifecycleMut_EnableStillCurrent(Env) {
	global _LLM_Menu, _LLM_Menu_EnableAdmission
	Port := Map("snapshot", _LifecycleMut_Sequence(Env, "snapshot", [_LifecycleMut_Snapshot()]))
	Request := _LifecycleMut_Request(Port)
	AssertEqual(1, _LLM_Menu_EnableStillCurrent(Request))
	AssertEqual(1, Env.Calls.Length)
	AssertEqual(0, _LLM_Menu_EnableStillCurrent(0))
	AssertEqual(0, _LLM_Menu_EnableStillCurrent(Request.Clone()), "a copy is not the owner")
	Request["active"] := false
	AssertEqual(0, _LLM_Menu_EnableStillCurrent(Request))
	Request.Delete("active")
	AssertEqual(0, _LLM_Menu_EnableStillCurrent(Request), "an unmarked request is not active")
	Request["active"] := true
	_LLM_Menu_EnableAdmission := 0
	AssertEqual(0, _LLM_Menu_EnableStillCurrent(Request))
	AssertEqual(1, Env.Calls.Length, "a request that lost its slot reads no settings")
	_LLM_Menu_EnableAdmission := Request
	Request["captured"] := _LifecycleMut_Snapshot("model", "other")
	AssertEqual(0, _LLM_Menu_EnableStillCurrent(Request), "changed settings")
	Request["captured"] := _LifecycleMut_Snapshot()
	Request["port"] := 0
	_LLM_Menu["enabled"] := false
	AssertEqual(1, _LLM_Menu_EnableStillCurrent(Request), "without a port the live settings decide")
	_LLM_Menu["model"] := "other"
	AssertEqual(0, _LLM_Menu_EnableStillCurrent(Request))
}
Test("lifecycle enable: only the active owner of unchanged settings is current",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableStillCurrent))





; ==========================
; ==========================
; ======= 2/ Request =======
; ==========================
; ==========================

_LifecycleMut_EnableCancel(Env) {
	global _LLM_Menu_EnableAdmission, _LLM_AuxCleanupDebt, _LLM_CurlCleanupDebt
	AuxDebt := () => Map(1, Map("resources", Map("cancel", (*) => false), "cancel_work", true, "running", false))
	CurlDebt := () => Map(1, Map("kind", "paths", "paths", ["C:\fixture.out"], "delete", (*) => false,
		"running", false))
	_LLM_AuxCleanupDebt := AuxDebt()
	AssertEqual(1, LLM_Menu_CancelEnableAdmission(), "nothing pending is cancelled, whatever is owed elsewhere")
	_LLM_AuxCleanupDebt := Map()

	Foreign := LLM_AuxBegin("ollama_enable_admission")
	Request := _LifecycleMut_Request(0)
	AssertEqual(1, LLM_Menu_CancelEnableAdmission())
	AssertEqual(0, _LLM_Menu_EnableAdmission)
	AssertEqual(0, Request["active"])
	AssertTrue(LLM_AuxIsCurrent(Foreign), "a request that began no probe retires none")

	Request := _LifecycleMut_Request(0)
	Request["aux"] := Foreign
	Other := LLM_AuxBegin("menu_tags")
	AssertEqual(1, LLM_Menu_CancelEnableAdmission())
	AssertFalse(LLM_AuxIsCurrent(Foreign))
	AssertTrue(LLM_AuxIsCurrent(Other), "other requests go on")
	AssertEqual(0, Request["aux"], "the retired request holds no probe")

	_LifecycleMut_Request(0)
	_LLM_AuxCleanupDebt := AuxDebt()
	AssertEqual(0, LLM_Menu_CancelEnableAdmission(), "a request that would not end")
	_LLM_AuxCleanupDebt := Map()
	_LifecycleMut_Request(0)
	_LLM_CurlCleanupDebt := CurlDebt()
	AssertEqual(0, LLM_Menu_CancelEnableAdmission(), "a transfer file that would not go")
	_LLM_CurlCleanupDebt := Map()
}
Test("lifecycle enable: a cancellation retires its own probe and reports what is still owed",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableCancel))

/** A request port whose every step is recorded. */
_LifecycleMut_RequestPort(Env, Snapshots, Probe := 0) {
	Port := Map("snapshot", _LifecycleMut_Sequence(Env, "snapshot", Snapshots),
		"read_source", _LifecycleMut_Sequence(Env, "read", [_LifecycleMut_Source()]),
		"probe", (Args*) => (Env.Calls.Push({Name: "probe", Args: Args}), Probe ? Probe.Call() : 0))
	return Port
}

_LifecycleMut_EnableRequest(Env) {
	global _LLM_Menu_EnableAdmission
	Snapshot := _LifecycleMut_Snapshot()
	Port := _LifecycleMut_RequestPort(Env, [Snapshot])
	AssertEqual(1, LLM_Menu_RequestEnableAdmission(Port))
	AssertEqual("snapshot,read,snapshot,probe", Env.Names())
	Request := _LLM_Menu_EnableAdmission
	AssertEqual(1, Request["active"])
	AssertTrue(Request["port"] == Port)
	AssertTrue(_LLM_Menu_EnableSourceMatches(Request["source"], _LifecycleMut_Source()))
	Snapshot["model"] := "later"
	_LifecycleMut_AssertMap(_LifecycleMut_Snapshot(), Request["captured"], "the captured settings are a copy")
	Owner := Request["aux"]
	AssertTrue(LLM_AuxIsCurrent(Owner))
	AssertEqual("ollama_enable_admission", Owner["kind"])
	AssertEqual("ollama", Owner["backend"])
	AssertEqual("http://127.0.0.1:18148", Owner["endpoint"])
	Args := Env.Calls[4].Args
	AssertEqual(2, Args.Length)
	AssertTrue(Args[2] == Owner)

	Env.Calls := []
	AssertEqual(0, LLM_Menu_RequestEnableAdmission(Port, false), "a restart never disturbs a pending request")
	AssertTrue(_LLM_Menu_EnableAdmission == Request)
	AssertEqual(1, Request["active"])
	AssertEqual(0, LLM_Menu_RequestEnableAdmission(Port), "a second click cancels")
	AssertEqual(0, _LLM_Menu_EnableAdmission)
	AssertEqual(0, Request["active"])
	AssertFalse(LLM_AuxIsCurrent(Owner))
	AssertEqual("", Env.Names(), "and starts no successor")
	; The probe's answer belongs to the request it was given for.
	AssertEqual(0, Args[1].Call(Map("ok", true, "status", 200, "body", '{"version":"1"}')))
}
Test("lifecycle enable: a request owns one probe and a second click only cancels it",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableRequest))

_LifecycleMut_EnableRequestRefusals(Env) {
	global _LLM_Menu_EnableAdmission, _LLM_AuxOwners
	Refuse(Port, Names, Message) {
		Env.Calls := []
		AssertEqual(0, LLM_Menu_RequestEnableAdmission(Port), Message)
		AssertEqual(Names, Env.Names(), Message)
		AssertEqual(0, _LLM_Menu_EnableAdmission, Message)
		AssertEqual(0, _LLM_AuxOwners.Count, Message . ": no probe owner stays")
	}
	Throws(*) {
		throw Error("refused")
	}
	Refuse(_LifecycleMut_RequestPort(Env, [_LifecycleMut_Snapshot("blocked", true)]), "snapshot", "a blocked driver")
	Unreadable := _LifecycleMut_RequestPort(Env, [_LifecycleMut_Snapshot()])
	Unreadable["read_source"] := Throws
	Refuse(Unreadable, "snapshot", "an unreadable configuration")
	Refuse(_LifecycleMut_RequestPort(Env, [_LifecycleMut_Snapshot(), _LifecycleMut_Snapshot("model", "other")]),
		"snapshot,read,snapshot", "settings changed while the request began")
	Refuse(_LifecycleMut_RequestPort(Env, [_LifecycleMut_Snapshot()], Throws),
		"snapshot,read,snapshot,probe", "a probe that could not start")
}
Test("lifecycle enable: a request refused before or by its probe leaves nothing pending",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableRequestRefusals))

_LifecycleMut_EnableProbeDefaults(Env) {
	Callback := (*) => 0
	Env.Record(LLM_OllamaIsRunning_Async, "async", "async-result")
	Env.Record(_LLM_Menu_EnableStartOwned, "start", "start-result")
	Env.Record(LLM_OllamaManagedOriginRequired, "owned", true)
	AssertEqual("async-result", _LLM_Menu_EnableProbe(Callback, "owner"))
	AssertEqual("owned,async", Env.Names())
	Args := Env.Calls[2].Args
	AssertEqual(3, Args.Length)
	AssertTrue(Args[1] == Callback)
	AssertEqual("owner", Args[2])
	AssertEqual(1, Args[3], "the enable needs the structured receipt")
	Env.Record(LLM_OllamaManagedOriginRequired, "owned", false)
	Env.Calls := []
	AssertEqual("start-result", _LLM_Menu_EnableProbe(Callback, "owner"))
	AssertEqual("owned,start", Env.Names())
	AssertEqual(0, Env.Calls[2].Args.Length)
	Env.Calls := []
	AssertEqual("own-start", _LLM_Menu_EnableProbe(Callback, "owner", (*) => "own-probe", () => "own-start", () => 0))
	AssertEqual("own-probe", _LLM_Menu_EnableProbe(Callback, "owner", (*) => "own-probe", () => "own-start", () => 1))
	AssertEqual("", Env.Names(), "given callables replace the driver's own")
}
Test("lifecycle enable: only a live owned daemon is probed, otherwise it is started",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableProbeDefaults))

_LifecycleMut_EnableStartOwned(Env) {
	global _LLM_Menu, _LLM_Menu_EnableAdmission
	Env.Stub(LLM_Deps_CheckAndInstall, (Args*) => (Env.Calls.Push(
		{Name: "check", Args: Args, Pending: _LLM_Menu_EnableAdmission}), "checking"))
	Env.Record(LLM_Menu_RequestEnableAdmission, "request", true)
	Request := _LifecycleMut_Request(0)
	AssertEqual("checking", _LLM_Menu_EnableStartOwned())
	AssertEqual("check", Env.Names())
	AssertEqual(0, Request["active"])
	AssertEqual(0, Env.Calls[1].Pending, "the request is retired before the daemon starts")
	Args := Env.Calls[1].Args
	AssertEqual(2, Args.Length, "the start keeps its visible window")
	AssertEqual("local-a", Args[1])
	Env.Calls := []
	AssertEqual(1, Args[2].Call("ready"))
	AssertEqual("request", Env.Names(), "a READY daemon asks again")
	AssertEqual(2, Env.Calls[1].Args.Length)
	AssertEqual(0, Env.Calls[1].Args[1])
	AssertEqual(0, Env.Calls[1].Args[2], "without cancelling a newer request")
	Env.Calls := []
	_LLM_Menu.Delete("model")
	_LLM_Menu_EnableStartOwned()
	AssertEqual("", Env.Calls[1].Args[1])
}
Test("lifecycle enable: starting the owned daemon retires the request and asks again once ready",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableStartOwned))





; =========================
; =========================
; ======= 3/ Commit =======
; =========================
; =========================

/** A running managed daemon as the enable writer sees it. */
_LifecycleMut_Flow(Env, Token, Finish := true) {
	return {Ready: true, MenuIntent: Map("enabled", false),
		PrepareEnableHandoff: (Self, Args*) => (Env.Calls.Push({Name: "prepare", Args: Args}), Token),
		FinishEnableHandoff: (Self, Args*) => (Env.Calls.Push({Name: "finish", Args: Args}), Finish),
		AbortEnableHandoff: (Self, Args*) => Env.Calls.Push({Name: "abort", Args: Args})}
}

/** A write port recording its reads and its writer, on given sequences. */
_LifecycleMut_WritePort(Env, Snapshots := 0, Sources := 0, Written := true) {
	return Map("snapshot", _LifecycleMut_Sequence(Env, "snapshot", Snapshots || [_LifecycleMut_Snapshot()]),
		"read_source", _LifecycleMut_Sequence(Env, "read", Sources || [_LifecycleMut_Source()]),
		"writer", (Args*) => (Env.Calls.Push({Name: "write", Args: Args}),
			HasMethod(Written, "Call") ? Written.Call() : Written))
}

_LifecycleMut_EnableWriteDirect(Env) {
	global _LLM_ManagedBootstrap
	Updates := [1]
	Changed := _LifecycleMut_Snapshot("model", "other"), Edited := _LifecycleMut_Source("edited")
	; Snapshots, sources, the steps reached.
	for Row in [[[Changed, _LifecycleMut_Snapshot()], 0, "snapshot"],
		[0, [Edited], "snapshot,read"],
		[[_LifecycleMut_Snapshot(), Changed], 0, "snapshot,read,snapshot"]] {
		Env.Calls := []
		Request := _LifecycleMut_Request(_LifecycleMut_WritePort(Env, Row[1], Row[2]))
		AssertEqual(0, _LLM_Menu_EnableWrite(Request, "path", Updates), "row " . A_Index)
		AssertEqual(Row[3], Env.Names(), "row " . A_Index)
	}
	; No running daemon awaiting this enable: the writer publishes alone.
	Token := Map()
	NotReady := _LifecycleMut_Flow(Env, Token), NotReady.Ready := false
	Enabled := _LifecycleMut_Flow(Env, Token), Enabled.MenuIntent["enabled"] := true
	NoIntent := _LifecycleMut_Flow(Env, Token), NoIntent.DeleteProp("MenuIntent")
	for Flow in [0, NotReady, Enabled, NoIntent] {
		_LLM_ManagedBootstrap := Flow
		for Written in [true, false, "written"] {
			Env.Calls := []
			Request := _LifecycleMut_Request(_LifecycleMut_WritePort(Env, , , Written))
			AssertEqual(Written, _LLM_Menu_EnableWrite(Request, "path", Updates))
			AssertEqual("snapshot,read,snapshot,write", Env.Names())
			AssertEqual(2, Env.Calls[4].Args.Length)
			AssertEqual("path", Env.Calls[4].Args[1])
			AssertTrue(Env.Calls[4].Args[2] == Updates)
			AssertFalse(Request.Has("managed_handoff"))
		}
	}
}
Test("lifecycle enable: the writer runs only for the unchanged settings and document",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableWriteDirect))

_LifecycleMut_EnableWriteHandoff(Env) {
	global _LLM_ManagedBootstrap
	Updates := [1], Token := Map()
	Env.Stub(TOML_BuildConfigUpdatedContent, (Args*) => (Env.Calls.Push({Name: "build", Args: Args}), Built))
	Built := Map("status", "ok", "content", "rendered é")
	Throws(*) {
		throw OSError("disk full")
	}
	; The writer's answer, and whether the prepared handoff survives it.
	for Row in [[true, true], [false, false], [2, false], ["1", false], [Throws, false]] {
		Env.Calls := []
		Flow := _LifecycleMut_Flow(Env, Token)
		_LLM_ManagedBootstrap := Flow
		Request := _LifecycleMut_Request(_LifecycleMut_WritePort(Env, , , Row[1]))
		Steps := "snapshot,read,snapshot,build,read,prepare,write" . (Row[2] ? "" : ",abort")
		if Row[1] == Throws
			AssertThrows(() => _LLM_Menu_EnableWrite(Request, "path", Updates))
		else
			AssertEqual(Row[1], _LLM_Menu_EnableWrite(Request, "path", Updates))
		AssertEqual(Steps, Env.Names(), "row " . A_Index)
		AssertEqual("path", Env.Calls[4].Args[1])
		AssertTrue(Env.Calls[4].Args[2] == Updates)
		Prepared := Env.Calls[6].Args
		AssertEqual(2, Prepared.Length)
		AssertTrue(Prepared[1] == Request["source"])
		AssertEqual(2, Prepared[2].Count)
		AssertEqual("path", Prepared[2]["path"])
		AssertTrue(_LLM_Menu_EnableSourceMatches(Map("path", "path", "bytes", Prepared[2]["bytes"]),
			_LifecycleMut_Source("rendered é", "path")), "the daemon expects the rendered bytes")
		AssertEqual(2, Request["managed_handoff"].Count)
		AssertTrue(Request["managed_handoff"]["flow"] == Flow)
		AssertTrue(Request["managed_handoff"]["token"] == Token)
		if !Row[2]
			AssertTrue(Env.Calls[8].Args[1] == Token)
	}
}
Test("lifecycle enable: a running daemon is handed the exact document before it is written",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableWriteHandoff))

_LifecycleMut_EnableWriteHandoffRefusals(Env) {
	global _LLM_ManagedBootstrap
	Env.Stub(TOML_BuildConfigUpdatedContent, (*) => (Env.Calls.Push({Name: "build"}), Built))
	Good := Map("status", "ok", "content", "rendered")
	Refused := Map("status", "error", "content", "rendered")
	Before := _LifecycleMut_Source()
	; Rendering, sources read, token, the steps reached.
	for Row in [[Refused, [Before], Map(), "snapshot,read,snapshot,build"],
		[Map("content", "rendered"), [Before], Map(), "snapshot,read,snapshot,build"],
		[false, [Before], Map(), "snapshot,read,snapshot,build"],
		[Good, [Before, _LifecycleMut_Source("edited")], Map(), "snapshot,read,snapshot,build,read"],
		[Good, [Before], 0, "snapshot,read,snapshot,build,read,prepare"]] {
		Env.Calls := []
		Built := Row[1]
		_LLM_ManagedBootstrap := _LifecycleMut_Flow(Env, Row[3])
		Request := _LifecycleMut_Request(_LifecycleMut_WritePort(Env, , Row[2]))
		AssertEqual(0, _LLM_Menu_EnableWrite(Request, "path", [1]), "row " . A_Index)
		AssertEqual(Row[4], Env.Names(), "row " . A_Index . " never reaches the writer")
		AssertFalse(Request.Has("managed_handoff"))
	}
}
Test("lifecycle enable: a refused handoff writes nothing",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableWriteHandoffRefusals))

_LifecycleMut_EnableApply(Env) {
	Candidate := Map(), Token := Map()
	Port := Map("apply", (Args*) => (Env.Calls.Push({Name: "apply", Args: Args}), "applied"))
	AssertEqual("applied", _LLM_Menu_EnableApplyOwned(Map("port", Port), Candidate))
	AssertEqual("apply", Env.Names())
	AssertEqual(1, Env.Calls[1].Args.Length)
	AssertTrue(Env.Calls[1].Args[1] == Candidate)
	for Pair in [[true, "finish,apply"], [false, "finish"]] {
		Env.Calls := []
		Request := Map("port", Port, "managed_handoff",
			Map("flow", _LifecycleMut_Flow(Env, Token, Pair[1]), "token", Token))
		AssertEqual(Pair[1] ? "applied" : 0, _LLM_Menu_EnableApplyOwned(Request, Candidate))
		AssertEqual(Pair[2], Env.Names())
		AssertTrue(Env.Calls[1].Args[1] == Token)
	}
	; Without ports the enable ends in the tray's own committed tail, silently.
	Env.Calls := []
	Env.Record(_LLM_Menu_ApplyToggleCommitted, "toggle", "toggled")
	AssertEqual("toggled", _LLM_Menu_EnableApplyOwned(Map("port", 0), Candidate))
	AssertEqual("toggle", Env.Names())
	AssertEqual(2, Env.Calls[1].Args.Length)
	AssertTrue(Env.Calls[1].Args[1] == Candidate)
	AssertEqual(0, Env.Calls[1].Args[2], "no installer window")
}
Test("lifecycle enable: activation follows an accepted handoff and stays silent",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableApply))

_LifecycleMut_EnableCandidate(Env) {
	Request := _LifecycleMut_Request(Map("snapshot", _LifecycleMut_Sequence(Env, "snapshot",
		[_LifecycleMut_Snapshot(), _LifecycleMut_Snapshot("enabled", true)])))
	Candidate := Map("enabled", false)
	AssertEqual(1, _LLM_Menu_EnableCandidate(Request, Candidate))
	AssertEqual(1, Candidate["enabled"])
	Candidate := Map("enabled", false)
	AssertEqual(0, _LLM_Menu_EnableCandidate(Request, Candidate))
	AssertEqual(0, Candidate["enabled"], "a request that is no longer current changes nothing")
}
Test("lifecycle enable: only a current request switches its candidate on",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableCandidate))





; ===========================
; ===========================
; ======= 4/ Receipts =======
; ===========================
; ===========================

_LifecycleMut_EnableNotify(Env) {
	Asked := []
	Request := Map("captured", _LifecycleMut_Snapshot("origin", "http://127.0.0.1:29999"))
	for Pair in [["Retry", 1], ["Cancel", 0], ["", 0]] {
		Answer := Pair[1]
		TestMsgBoxResponder((Args*) => (Asked.Push(Args), Answer))
		AssertEqual(Pair[2], _LLM_Menu_EnableNotify(Request), "answer '" . Pair[1] . "'")
	}
	AssertEqual(3, Asked.Length)
	AssertEqual(WindowTitle(StrReplace(t("llm.unreachable.title"), "{1}", "Ollama")), Asked[1][2])
	AssertEqual(StrReplace(StrReplace(t("llm.unreachable.body_unconfirmed"), "{1}", "Ollama"),
		"{2}", "http://127.0.0.1:29999"), Asked[1][1])
	AssertContains(Asked[1][1], "http://127.0.0.1:29999")
	AssertContains(Asked[1][1] . Asked[1][2], "Ollama")
	AssertFalse(InStr(Asked[1][1] . Asked[1][2], "{"), "no placeholder reaches the user")
	AssertEqual("Icon! RetryCancel", Asked[1][3])
}
Test("lifecycle enable: a refusal names the server and offers one retry",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableNotify))

_LifecycleMut_ReceiptGood() {
	return Map("ok", true, "status", 200, "body", '{"version":"0.12.3"}')
}

_LifecycleMut_EnableReceiptRefused(Env) {
	global _LLM_Menu_EnableAdmission
	Env.Record(LLM_Menu_CommitMutation, "commit", true)
	Env.Record(_LLM_Menu_EnableRetry, "retry", true)
	Bad := Map("ok", false, "status", 0, "body", "")
	; The user's answer and whether it asks for a new request.
	for Pair in [[true, 1], [false, 0], [2, 0], ["1", 0], ["Retry", 0]] {
		Env.Calls := []
		Asked := [], Answer := Pair[1]
		Request := _LifecycleMut_Request(Map("snapshot", (*) => _LifecycleMut_Snapshot(),
			"notify", (Args*) => (Asked.Push(Args), Answer)))
		AssertEqual(0, _LLM_Menu_EnableOnReceipt(Request, Bad))
		AssertEqual(1, Asked.Length)
		AssertTrue(Asked[1][1] == Request)
		AssertEqual(Pair[2] ? "retry" : "", Env.Names(), "answer " . A_Index)
		if Pair[2]
			AssertTrue(Env.Calls[1].Args[1] == Request)
		AssertEqual(0, Request["active"])
		AssertEqual(0, _LLM_Menu_EnableAdmission)
	}
	; Another request that took the slot during the question keeps it.
	Env.Calls := []
	Newer := Map("active", true)
	Request := _LifecycleMut_Request(Map("snapshot", (*) => _LifecycleMut_Snapshot(),
		"notify", (*) => (_LLM_Menu_EnableAdmission := Newer, true)))
	AssertEqual(0, _LLM_Menu_EnableOnReceipt(Request, Bad))
	AssertTrue(_LLM_Menu_EnableAdmission == Newer)
	AssertEqual(1, Newer["active"])
	AssertEqual(0, Request["active"])
	AssertEqual("", Env.Names(), "a superseded request is not retried")
	; So does a slot emptied by a cancellation during the question.
	Cancelled := _LifecycleMut_Request(Map("snapshot", (*) => _LifecycleMut_Snapshot(),
		"notify", (*) => (LLM_Menu_CancelEnableAdmission(), true)))
	AssertEqual(0, _LLM_Menu_EnableOnReceipt(Cancelled, Bad))
	AssertEqual(0, _LLM_Menu_EnableAdmission)
	AssertEqual("", Env.Names(), "a cancelled request is not retried")
	_LLM_Menu_EnableAdmission := Newer
	; A late answer neither asks nor commits.
	AssertEqual(0, _LLM_Menu_EnableOnReceipt(Request, _LifecycleMut_ReceiptGood()))
	AssertEqual("", Env.Names())
	AssertTrue(_LLM_Menu_EnableAdmission == Newer)
}
Test("lifecycle enable: a refused receipt asks once and retries only on an exact yes",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableReceiptRefused))

_LifecycleMut_EnableReceiptCommit(Env) {
	global _LLM_Menu_EnableAdmission
	Env.Record(LLM_Menu_CommitMutation, "commit", "committed")
	Env.Record(_LLM_Menu_EnableRetry, "retry", true)
	Env.Record(_LLM_Menu_EnableCandidate, "candidate")
	Env.Record(_LLM_Menu_EnableApplyOwned, "apply")
	Env.Record(_LLM_Menu_EnableWrite, "write")
	Port := Map("snapshot", (*) => _LifecycleMut_Snapshot())
	for Name in ["persistence_notify", "acquire", "settle", "collect"]
		Port[Name] := ((Own, *) => Own).Bind(Name)
	Request := _LifecycleMut_Request(Port)
	AssertEqual("committed", _LLM_Menu_EnableOnReceipt(Request, _LifecycleMut_ReceiptGood()))
	AssertEqual("commit", Env.Names())
	Args := Env.Calls[1].Args
	AssertEqual(8, Args.Length)
	AssertEqual("the confirmed LLM enabled-state change", Args[1])
	for Index, Name in ["persistence_notify", "acquire", "settle", "collect"]
		AssertTrue(Args[Index + 4] == Port[Name], Name)
	Env.Calls := []
	Args[2].Call("c"), Args[3].Call("c"), Args[4].Call("p", "u")
	AssertEqual("candidate,apply,write", Env.Names())
	for Entry in Env.Calls
		AssertTrue(Entry.Args[1] == Request, Entry.Name . " serves this request")
	AssertEqual("c", Env.Calls[1].Args[2])
	AssertEqual("c", Env.Calls[2].Args[2])
	AssertEqual("p", Env.Calls[3].Args[2])
	AssertEqual("u", Env.Calls[3].Args[3])
	AssertEqual(0, Request["active"])
	AssertEqual(0, _LLM_Menu_EnableAdmission)

	Env.Calls := []
	AssertEqual("committed", _LLM_Menu_EnableOnReceipt(_LifecycleMut_Request(
		Map("snapshot", (*) => _LifecycleMut_Snapshot())), _LifecycleMut_ReceiptGood()))
	for Index in [5, 6, 7, 8]
		AssertEqual(0, Env.Calls[1].Args[Index], "production owners by default")
}
Test("lifecycle enable: a confirmed receipt enters one transaction with this request's owners",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableReceiptCommit))

_LifecycleMut_EnableReceiptHandoff(Env) {
	global _LLM_Menu_EnableAdmission
	Token := Map()
	Throws(*) {
		throw Error("commit broke")
	}
	for Commit in [(*) => true, Throws] {
		Env.Calls := []
		Env.Stub(LLM_Menu_CommitMutation, Commit)
		Request := _LifecycleMut_Request(Map("snapshot", (*) => _LifecycleMut_Snapshot()))
		Request["managed_handoff"] := Map("flow", _LifecycleMut_Flow(Env, Token), "token", Token)
		if Commit == Throws
			AssertThrows(() => _LLM_Menu_EnableOnReceipt(Request, _LifecycleMut_ReceiptGood()))
		else
			AssertEqual(1, _LLM_Menu_EnableOnReceipt(Request, _LifecycleMut_ReceiptGood()))
		AssertEqual("abort", Env.Names(), "whatever the outcome, no handoff stays open")
		AssertTrue(Env.Calls[1].Args[1] == Token)
		AssertEqual(0, Request["active"])
		AssertEqual(0, _LLM_Menu_EnableAdmission)
	}
}
Test("lifecycle enable: every outcome closes the handoff and the request",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableReceiptHandoff))

_LifecycleMut_EnableRetry(Env) {
	global _LLM_Menu_EnableAdmission
	Good := _LifecycleMut_Snapshot(), Changed := _LifecycleMut_Snapshot("model", "other")
	Retry(Snapshots, Text := "source") {
		Env.Calls := []
		Port := _LifecycleMut_RequestPort(Env, Snapshots)
		Port["read_source"] := _LifecycleMut_Sequence(Env, "read", [_LifecycleMut_Source(Text)])
		Request := _LifecycleMut_Request(Port)
		Request["active"] := false
		_LLM_Menu_EnableAdmission := 0
		return _LLM_Menu_EnableRetry(Request)
	}
	; The later readings are valid on their own: each check must refuse alone.
	AssertEqual(0, Retry([Changed, Good]))
	AssertEqual("snapshot", Env.Names(), "settings changed during the question")
	AssertEqual(0, Retry([Good], "edited"))
	AssertEqual("snapshot,read", Env.Names(), "a document changed during the question")
	AssertEqual(0, Retry([Good, Changed, Good]))
	AssertEqual("snapshot,read,snapshot", Env.Names(), "settings changed during the reading")
	AssertEqual(0, _LLM_Menu_EnableAdmission)
	AssertEqual(1, Retry([Good]))
	AssertEqual("snapshot,read,snapshot,snapshot,read,snapshot,probe", Env.Names(), "a retry is a whole new request")
	Pending := _LLM_Menu_EnableAdmission
	AssertEqual(1, Pending["active"])

	Env.Calls := []
	Old := Map("captured", Good, "source", _LifecycleMut_Source(), "port", Pending["port"])
	AssertEqual(0, _LLM_Menu_EnableRetry(Old))
	AssertTrue(_LLM_Menu_EnableAdmission == Pending, "a retry never cancels a newer request")
	AssertEqual(1, Pending["active"])
	AssertEqual("snapshot,read,snapshot", Env.Names())
}
Test("lifecycle enable: a retry starts over only from the unchanged settings and document",
	_LifecycleMut_Run.Bind(_LifecycleMut_EnableRetry))
