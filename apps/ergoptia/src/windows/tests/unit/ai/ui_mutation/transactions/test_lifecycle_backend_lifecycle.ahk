; tests/unit/ai/ui_mutation/test_lifecycle_backend_lifecycle.ahk

; ==============================================================================
; MODULE: Lifecycle Mutation Tests: backend lifecycle dispatcher
; DESCRIPTION:
; Pins the captured intent, every reason that makes it stale, the exact effects
; of each backend's admission in order, and the production owner behind each
; lifecycle operation when no port is given.
; ==============================================================================

#Requires AutoHotkey v2.0

/** A complete lifecycle port that records its calls; Answers overrides results. */
_LifecycleMut_Port(Env, Answers := Map()) {
	Port := Map()
	Recorder(Name) {
		return (Args*) => (Env.Calls.Push({Name: Name, Args: Args}), Answer(Name, Args))
	}
	Answer(Name, Args) {
		Value := Answers.Get(Name, true)
		return HasMethod(Value, "Call") ? Value.Call(Args*) : Value
	}
	for Name in ["cancel_ollama", "validate_api", "start_bridge", "stop_bridge", "deps_ready",
		"deps_check", "menu_build", "warmup", "deps_failed"]
		Port[Name] := Recorder(Name)
	return Port
}





; ==================================
; ==================================
; ======= 1/ Captured Intent =======
; ==================================
; ==================================

_LifecycleMut_IntentCapture(Env) {
	global _LLM_Menu, _LLM_BackendLifecycleEpoch, _LLM_BackendLifecycleReadyContinuation
	_LLM_BackendLifecycleReadyContinuation := Map("old", 1)
	_LifecycleMut_AssertMap(Map("epoch", 11, "backend", "ollama", "enabled", true, "api_entry_id", "remote-a",
		"model", "local-a", "show_ui", true), _LLM_Menu_CaptureBackendLifecycleIntent(), "the default intent")
	AssertEqual(11, _LLM_BackendLifecycleEpoch)
	AssertEqual(0, _LLM_BackendLifecycleReadyContinuation, "a new intent drops the deferred one")
	AssertEqual(1, _LLM_Menu_CaptureBackendLifecycleIntent("yes")["show_ui"])
	AssertEqual(0, _LLM_Menu_CaptureBackendLifecycleIntent("")["show_ui"])
	_LLM_Menu := Map()
	_LifecycleMut_AssertMap(Map("epoch", 14, "backend", "", "enabled", false, "api_entry_id", "",
		"model", "", "show_ui", false), _LLM_Menu_CaptureBackendLifecycleIntent(false), "an empty menu state")
}
Test("lifecycle backend: an intent captures the exact selection under a new epoch",
	_LifecycleMut_Run.Bind(_LifecycleMut_IntentCapture))

_LifecycleMut_IntentCurrent(Env) {
	global _LLM_Menu, _LLM_BackendLifecycleEpoch
	Intent := _LLM_Menu_CaptureBackendLifecycleIntent()
	Current := (Candidate) => _LLM_Menu_BackendLifecycleIntentIsCurrent(Candidate)
	AssertEqual(1, Current(Intent))
	AssertEqual(0, Current(0))
	for Key in ["epoch", "backend", "enabled", "api_entry_id", "model"] {
		Partial := Intent.Clone()
		Partial.Delete(Key)
		AssertEqual(0, Current(Partial), "an intent without " . Key)
	}
	for Key, Value in Map("backend", "OLLAMA", "enabled", false, "api_entry_id", "REMOTE-A", "model", "LOCAL-A") {
		Kept := _LLM_Menu[Key]
		_LLM_Menu[Key] := Value
		AssertEqual(0, Current(Intent), "a changed " . Key)
		_LLM_Menu.Delete(Key)
		AssertEqual(0, Current(Intent), "a missing " . Key)
		_LLM_Menu[Key] := Kept
	}
	AssertEqual(1, Current(Intent), "the same selection again")
	for Epoch in [10, 12] {
		_LLM_BackendLifecycleEpoch := Epoch
		AssertEqual(0, Current(Intent), "epoch " . Epoch)
	}
	_LLM_Menu := Map()
	Empty := _LLM_Menu_CaptureBackendLifecycleIntent()
	AssertEqual(1, Current(Empty), "an empty state reads the same way twice")
}
Test("lifecycle backend: any changed field, missing field or epoch makes an intent stale",
	_LifecycleMut_Run.Bind(_LifecycleMut_IntentCurrent))

_LifecycleMut_Invalidation(Env) {
	global _LLM_BackendLifecycleEpoch, _LLM_BackendLifecycleReadyContinuation
	Port := _LifecycleMut_Port(Env)
	Env.Record(LLM_Menu_CancelOllamaOwnership, "own-cancel", true)
	_LLM_BackendLifecycleReadyContinuation := Map("old", 1)
	AssertEqual(11, LLM_Menu_BackendLifecycleInvalidate())
	AssertEqual("", Env.Names(), "an invalidation alone leaves Ollama's work running")
	AssertEqual(11, _LLM_BackendLifecycleEpoch)
	AssertEqual(0, _LLM_BackendLifecycleReadyContinuation)
	AssertEqual(12, LLM_Menu_BackendLifecycleInvalidate(false, Port))
	AssertEqual(0, Env.Calls.Length)
	AssertEqual(13, LLM_Menu_BackendLifecycleInvalidate(true, Port))
	AssertEqual("cancel_ollama", Env.Names())
	; A cancellation that starts a newer lifecycle is reported with its epoch.
	Newer := _LifecycleMut_Port(Env, Map("cancel_ollama", (*) => _LLM_BackendLifecycleEpoch += 1))
	AssertEqual(15, LLM_Menu_BackendLifecycleInvalidate(true, Newer))
}
Test("lifecycle backend: an invalidation advances the epoch and cancels Ollama only when asked",
	_LifecycleMut_Run.Bind(_LifecycleMut_Invalidation))

_LifecycleMut_ModelCommit(Env) {
	global _LLM_BackendLifecycleEpoch
	Port := _LifecycleMut_Port(Env)
	Scheduled := [], Applied := []
	Schedule := (Callback, Period) => Scheduled.Push({Callback: Callback, Period: Period})
	Apply := (Candidate) => (Applied.Push(Candidate), true)
	Commit := (Candidate, ApplyFn := 0) =>
		LLM_Menu_ApplyModelLifecycleCommitted(Candidate, ApplyFn, Schedule, Port)
	for Key in ["backend", "enabled", "model"] {
		Partial := _LifecycleMut_Menu()
		Partial.Delete(Key)
		AssertEqual(0, Commit(Partial, Apply), "a candidate without " . Key)
	}
	AssertEqual(0, Commit(0, Apply))
	AssertEqual(10, _LLM_BackendLifecycleEpoch, "a refused candidate retires nothing")
	AssertEqual(0, Applied.Length)
	AssertEqual(0, Scheduled.Length)

	Candidate := _LifecycleMut_Menu()
	AssertEqual(1, Commit(Candidate, Apply))
	AssertEqual("cancel_ollama", Env.Names())
	AssertEqual(1, Applied.Length)
	AssertTrue(Applied[1] == Candidate)
	AssertEqual(1, Scheduled.Length)
	AssertEqual(12, _LLM_BackendLifecycleEpoch, "one retirement, one replacement")
	Env.Calls := []
	Scheduled[1].Callback.Call()
	AssertEqual("deps_ready,menu_build,start_bridge,warmup", Env.Names(), "the port serves the replacement")

	Env.Calls := []
	AssertEqual(1, Commit(_LifecycleMut_Menu("api")), "an apply callback is optional")
	AssertEqual("", Env.Names(), "another backend's model cancels no Ollama work")
	AssertEqual(2, Scheduled.Length)
	AssertEqual(1, Commit(_LifecycleMut_Menu("ollama", false), Apply))
	AssertEqual(2, Scheduled.Length, "a switched-off AI starts nothing")
	AssertEqual(2, Applied.Length)
	Before := _LLM_BackendLifecycleEpoch
	AssertEqual(0, Commit(_LifecycleMut_Menu(), (*) => 0), "a refused application")
	AssertEqual(2, Scheduled.Length)
	AssertEqual(Before + 1, _LLM_BackendLifecycleEpoch, "the old lifecycle stays retired")
}
Test("lifecycle backend: a committed model retires the old lifecycle and starts one replacement",
	_LifecycleMut_Run.Bind(_LifecycleMut_ModelCommit))

_LifecycleMut_ModelCommitSilent(Env) {
	Port := _LifecycleMut_Port(Env, Map("deps_ready", false))
	Callbacks := []
	LLM_Menu_ApplyModelLifecycleCommitted(_LifecycleMut_Menu(), 0, (Callback, *) => Callbacks.Push(Callback), Port)
	Callbacks[1].Call()
	Check := Env.Calls[Env.Calls.Length]
	AssertEqual("deps_check", Check.Name)
	AssertEqual(0, Check.Args[4], "a model change never opens the installer by itself")
}
Test("lifecycle backend: a committed model starts its replacement without a window",
	_LifecycleMut_Run.Bind(_LifecycleMut_ModelCommitSilent))





; =======================================
; =======================================
; ======= 2/ Lifecycle Operations =======
; =======================================
; =======================================

_LifecycleMut_PortDispatch(Env) {
	Received := []
	Port := Map("warmup", (Args*) => (Received := Args, "warm"), "text", "no")
	AssertEqual("warm", _LLM_Menu_BackendLifecycleCall(Port, "warmup", 1, "two"))
	AssertEqual(2, Received.Length)
	AssertEqual(1, Received[1])
	AssertEqual("two", Received[2])
	for Item in ["text", "absent", "deps_ready"] {
		Name := Item
		_LifecycleMut_AssertRaises(() => _LLM_Menu_BackendLifecycleCall(Port, Name), Error,
			"LLM backend lifecycle port is missing '" . Name . "'.", Name)
	}
	_LifecycleMut_AssertRaises(() => _LLM_Menu_BackendLifecycleCall(0, "absent"), Error,
		"Unknown LLM backend lifecycle operation 'absent'.", "an unknown operation")
}
Test("lifecycle backend: a port serves its own operations and never falls back",
	_LifecycleMut_Run.Bind(_LifecycleMut_PortDispatch))

_LifecycleMut_DefaultDispatch(Env) {
	Env.Record(LLM_Menu_CancelOllamaOwnership, "cancel", "r1")
	Env.Record(_LLM_Menu_SelectedApiEntryIsUsable, "validate", "r2")
	Env.Record(LLM_Menu_TryStartBridge, "start", "r3")
	Env.Record(LLM_Bridge_Stop, "stop", "r4")
	Env.Record(LLM_Deps_IsReady, "ready", "r5")
	Env.Record(LLM_Deps_CheckAndInstall, "check", "r6")
	Env.Record(LLM_Menu_RequestBuild, "build", "r7")
	Env.Record(_LLM_Menu_WarmCurrentOllamaModel, "warm", "r8")
	Env.Record(_LLM_Menu_ApplyCurrentDepsFailure, "failed", "r9")
	; Operation, owner, answer, arguments given and arguments received.
	for Row in [["cancel_ollama", "cancel", "r1", [], []], ["validate_api", "validate", "r2", [], []],
		["start_bridge", "start", "r3", [], []], ["stop_bridge", "stop", "r4", [], []],
		["deps_ready", "ready", "r5", [], []], ["deps_check", "check", "r6", ["m", 1, 2, 0], ["m", 1, 2, 0]],
		["menu_build", "build", "r7", [], ["backend_lifecycle"]], ["warmup", "warm", "r8", [], []],
		["deps_failed", "failed", "r9", ["why"], ["why"]]] {
		Env.Calls := []
		AssertEqual(Row[3], _LLM_Menu_BackendLifecycleCall(0, Row[1], Row[4]*), Row[1])
		AssertEqual(Row[2], Env.Names(), Row[1])
		AssertEqual(Row[5].Length, Env.Calls[1].Args.Length, Row[1])
		for Index, Value in Row[5]
			AssertEqual(Value, Env.Calls[1].Args[Index], Row[1])
	}
}
Test("lifecycle backend: without a port each operation reaches its production owner",
	_LifecycleMut_Run.Bind(_LifecycleMut_DefaultDispatch))

; The install window's module is outside the unit suite: its close is a variable
; that only these cases set, and unset it stays absent for every other test.
global OllamaWV_Close

/** Runs Body with the window's close answered by Close. */
_LifecycleMut_WithWindow(Close, Body) {
	global OllamaWV_Close
	AssertFalse(IsSet(OllamaWV_Close), "the window module joined the suite: stub its function instead")
	OllamaWV_Close := Close
	try Body.Call()
	finally OllamaWV_Close := unset
}

_LifecycleMut_CancelOwnership(Env) {
	_LifecycleMut_WithWindow(() => Env.Calls.Push({Name: "window", Args: []}),
		_LifecycleMut_CancelOwnershipCase.Bind(Env))
}

_LifecycleMut_CancelOwnershipCase(Env) {
	global _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt, _LLM_AuxGeneration
	Env.Record(LLM_OllamaCancelWarmupRetry, "warmup", true)
	Env.Record(LLM_Deps_Cancel, "deps", true)
	Owner := LLM_AuxBegin("menu_tags")
	AssertEqual(1, LLM_Menu_CancelOllamaOwnership())
	AssertEqual("window,warmup,deps", Env.Names())
	AssertEqual(0, Env.Calls[2].Args.Length, "the warmup keeps its backoff")
	AssertEqual(42, _LLM_AuxGeneration)
	AssertFalse(LLM_AuxIsCurrent(Owner))
	AssertEqual(0, _LLM_InstalledTagsCache.Length, "the old server's list is reset with its requests")
	AssertEqual(0, _LLM_InstalledTagsCacheAt)
	AssertEqual(0, Env.Logs.Length)
}
Test("lifecycle backend: retiring Ollama ends its requests, window, warmup and installer",
	_LifecycleMut_Run.Bind(_LifecycleMut_CancelOwnership))

_LifecycleMut_CancelOwnershipFailures(Env) {
	WindowFails := false
	Close() {
		if WindowFails
			throw Error("window broke")
		Env.Calls.Push({Name: "window", Args: []})
	}
	_LifecycleMut_WithWindow(Close, Body)

	Body() {
		_LifecycleMut_CancelOwnershipFailuresCase(Env, (Fails) => WindowFails := Fails)
	}
}

_LifecycleMut_CancelOwnershipFailuresCase(Env, FailWindow) {
	Throws(*) {
		throw Error("cleanup broke")
	}
	Restore() {
		FailWindow(false)
		Env.Release()
		Env.Calls := []
		Env.ClearLogs()
		Env.Record(LLM_AuxInvalidate, "aux", 1)
		Env.Record(LLM_OllamaCancelWarmupRetry, "warmup", true)
		Env.Record(LLM_Deps_Cancel, "deps", true)
	}
	for Pair in [[LLM_AuxInvalidate, "window,warmup,deps"], ["window", "aux,warmup,deps"],
		[LLM_OllamaCancelWarmupRetry, "aux,window,deps"]] {
		Restore()
		if Pair[1] is String
			FailWindow(true)
		else
			Env.Stub(Pair[1], Throws)
		AssertEqual(0, LLM_Menu_CancelOllamaOwnership(), "failing step " . A_Index)
		AssertEqual(Pair[2], Env.Names(), "the other steps still run")
		AssertEqual(1, Env.Logs.Length)
		AssertEqual(1, Env.Logged("ERROR", "LLM",
			"Ollama lifecycle cleanup failed during backend ownership transfer."))
	}
	for Answer in [false, 2, ""] {
		Restore()
		Env.Record(LLM_Deps_Cancel, "deps", Answer)
		AssertEqual(0, LLM_Menu_CancelOllamaOwnership(), "installer answer " . A_Index)
		AssertEqual(1, Env.Logs.Length)
		AssertEqual(1, Env.Logged("ERROR", "LLM",
			"Ollama lifecycle cleanup retained the exact installer owner."))
	}
	Restore()
	Env.Stub(LLM_Deps_Cancel, Throws)
	AssertEqual(0, LLM_Menu_CancelOllamaOwnership())
	AssertEqual("backend_lifecycle", Env.Calls[1].Args[1], "the retired requests name their cause")
	AssertTrue(Env.Calls[1].Args[2] == _LLM_Menu_ResetOllamaAuxState)
	Restore()
	Env.Stub(LLM_Deps_Cancel, Throws)
	AssertEqual(0, LLM_Menu_CancelOllamaOwnership())
	AssertEqual(1, Env.Logs.Length)
	AssertEqual(1, Env.Logged("ERROR", "LLM",
		"Ollama dependency cancellation threw during backend ownership transfer."))
}
Test("lifecycle backend: one failing cleanup step is reported and hides no other",
	_LifecycleMut_Run.Bind(_LifecycleMut_CancelOwnershipFailures))

_LifecycleMut_WarmModel(Env) {
	global _LLM_Menu, _LLM_Ollama_IsReady
	Env.Stub(LLM_OllamaScheduleWarmupRetry,
		(Model) => Env.Calls.Push({Name: "warm", Args: [Model, _LLM_Ollama_IsReady]}))
	for State in [Map("model", ""), Map()] {
		_LLM_Menu := State
		_LLM_Ollama_IsReady := false
		AssertEqual(1, _LLM_Menu_WarmCurrentOllamaModel())
		AssertEqual(1, _LLM_Ollama_IsReady, "without a model there is nothing to warm")
	}
	AssertEqual(0, Env.Calls.Length)
	_LLM_Menu := Map("model", "local-a")
	AssertEqual(1, _LLM_Menu_WarmCurrentOllamaModel())
	AssertEqual(1, Env.Calls.Length)
	AssertEqual("local-a", Env.Calls[1].Args[1])
	AssertEqual(0, Env.Calls[1].Args[2], "the previous model's readiness ends before its successor warms")
	AssertEqual(0, _LLM_Ollama_IsReady)
}
Test("lifecycle backend: warming resets readiness for a model and is done without one",
	_LifecycleMut_Run.Bind(_LifecycleMut_WarmModel))

_LifecycleMut_DepsFailure(Env) {
	global _LLM_Menu
	AssertEqual(1, _LLM_Menu_ApplyCurrentDepsFailure("why"))
	AssertEqual(0, _LLM_Menu["enabled"])
	AssertEqual(1, Env.Builds.Length)
	AssertEqual("deps_failure", Env.Builds[1])
}
Test("lifecycle backend: a dependency failure switches the AI off and repaints",
	_LifecycleMut_Run.Bind(_LifecycleMut_DepsFailure))





; ==============================
; ==============================
; ======= 3/ API Entries =======
; ==============================
; ==============================

_LifecycleMut_SelectedEntry(Env) {
	global _LLM_Menu, LLM_API_PROVIDERS
	LLM_API_PROVIDERS := Map(
		"openai", Map("Format", "openai", "BaseUrl", "https://provider.invalid/v1", "DefaultModel", "d"),
		"jev", Map("Format", "decisions", "BaseUrl", "https://jev.invalid/v1", "DefaultModel", "d"))
	Entry := (Id, Provider := "openai", Token := "secret") => Map("Id", Id, "Provider", Provider,
		"BaseUrl", "https://entry.invalid/v1", "Token", Token, "Model", "m")
	Usable(Id, Entries*) {
		_LLM_Menu["api_entry_id"] := Id
		_LLM_Menu["api_entries"] := Entries
		return _LLM_Menu_SelectedApiEntryIsUsable()
	}
	AssertEqual(1, Usable("b", Entry("a", , ""), Entry("b"), Entry("c", , "")), "only the selected entry counts")
	AssertEqual(0, Usable("a", Entry("a", , ""), Entry("b")), "the selected entry has no key")
	AssertEqual(0, Usable("z", Entry("a")), "no such entry")
	AssertEqual(0, Usable("A", Entry("a")), "identifiers are exact")
	AssertEqual(0, Usable("a", Entry("a"), Entry("a")), "an ambiguous selection")
	AssertEqual(0, Usable("", Entry("")), "an empty selection selects nothing")
	AssertEqual(0, Usable(5, Entry(5)), "a selection is text")
	AssertEqual(0, Usable("a", {Provider: "openai"}), "an entry without an identifier")
	AssertEqual(0, Env.Logs.Length)
	_LLM_Menu["api_entries"] := Map("a", Entry("a"))
	AssertEqual(0, _LLM_Menu_SelectedApiEntryIsUsable(), "entries are a list")
	_LLM_Menu := Map("api_entry_id", "a")
	AssertEqual(0, _LLM_Menu_SelectedApiEntryIsUsable(), "no entries yet")
	_LLM_Menu := Map("api_entries", [Entry("")])
	AssertEqual(0, _LLM_Menu_SelectedApiEntryIsUsable(), "no selection yet")

	AssertEqual(0, Usable("a", Entry("a", "jev")))
	AssertEqual(1, Env.Logs.Length)
	AssertEqual(1, Env.Logged("INFO", "LLM",
		"The active API entry serves decisions only; it cannot answer predictions."))
	Env.Stub(_LLMRemoteResolveEntry, Throws)
	AssertEqual(0, Usable("a", Entry("a")))
	AssertEqual(2, Env.Logs.Length)
	AssertEqual(1, Env.Logged("ERROR", "LLM", "Remote API lifecycle validation failed: resolver broke."))
	Throws(*) {
		throw Error("resolver broke")
	}
}
Test("lifecycle backend: one exact, resolvable chat entry is usable and nothing else",
	_LifecycleMut_Run.Bind(_LifecycleMut_SelectedEntry))

_LifecycleMut_BackendReady(Env) {
	global _LLM_Menu, _LLM_Deps_State
	Asked := ""
	Deps(Answer) => (*) => (Asked .= "d", Answer)
	Api(Answer) => (*) => (Asked .= "a", Answer)
	Ready(Backend, DepsFn, ApiFn, Enabled := true) {
		Asked := ""
		_LLM_Menu := _LifecycleMut_Menu(Backend, Enabled)
		return _LLM_Menu_BackendIsReadyForUse(DepsFn, ApiFn)
	}
	AssertEqual(0, Ready("ollama", Deps(1), Api(1), false), "the AI is off")
	AssertEqual(0, Ready("other", Deps(1), Api(1)), "an unknown backend")
	AssertEqual(0, Ready("API", Deps(1), Api(1)), "backend names are exact")
	AssertEqual("", Asked, "a refusal asks no backend")
	for Pair in [[5, 1], ["", 0], [0, 0]] {
		AssertEqual(Pair[2], Ready("ollama", Deps(Pair[1]), Api(!Pair[1])))
		AssertEqual("d", Asked)
		AssertEqual(Pair[2], Ready("api", Deps(!Pair[1]), Api(Pair[1])))
		AssertEqual("a", Asked)
	}
	_LLM_Menu := Map("backend", "ollama")
	AssertEqual(0, _LLM_Menu_BackendIsReadyForUse(Deps(1), Api(1)), "an unknown switch reads as off")
	_LLM_Menu := Map("enabled", true)
	AssertEqual(0, _LLM_Menu_BackendIsReadyForUse(Deps(1), Api(1)), "no backend yet")
	_LLM_Menu := _LifecycleMut_Menu()
	for State, Expected in Map("pending", 0, "failed", 0, "ready", 1) {
		_LLM_Deps_State := State
		AssertEqual(Expected, _LLM_Menu_BackendIsReadyForUse(), "Ollama " . State)
	}
	Env.Record(LLM_Deps_IsReady, "ready", 5)
	AssertEqual(1, _LLM_Menu_BackendIsReadyForUse(), "readiness is a Boolean")
	Env.Record(_LLM_Menu_SelectedApiEntryIsUsable, "entry", "usable")
	_LLM_Menu := _LifecycleMut_Menu("api")
	AssertEqual("usable", _LLM_Menu_BackendIsReadyForUse(), "without a port the selected entry decides")
}
Test("lifecycle backend: readiness asks the selected backend alone",
	_LifecycleMut_Run.Bind(_LifecycleMut_BackendReady))





; ====================================
; ====================================
; ======= 4/ Backend Bootstrap =======
; ====================================
; ====================================

_LifecycleMut_Schedule(Env) {
	global _LLM_BackendLifecycleEpoch
	Port := _LifecycleMut_Port(Env)
	Scheduled := []
	Schedule := (Args*) => Scheduled.Push(Args)
	Intent := LLM_Menu_ScheduleBackendLifecycle(, Schedule, Port)
	AssertEqual(1, Intent["show_ui"], "a lifecycle shows its window unless told otherwise")
	AssertEqual(0, LLM_Menu_ScheduleBackendLifecycle(false, Schedule, Port)["show_ui"])
	AssertEqual(12, _LLM_BackendLifecycleEpoch)
	AssertEqual(2, Scheduled.Length)
	AssertEqual(2, Scheduled[2].Length)
	AssertEqual(-1, Scheduled[2][2])
	AssertEqual(0, Scheduled[1][1].Call(), "the replaced lifecycle is stale")
	AssertEqual("", Env.Names())
	AssertEqual(1, Scheduled[2][1].Call())
	AssertEqual("deps_ready,menu_build,start_bridge,warmup", Env.Names())
}
Test("lifecycle backend: scheduling hands over one owned one-shot",
	_LifecycleMut_Run.Bind(_LifecycleMut_Schedule))

_LifecycleMut_ScheduleTimerArms(Env) {
	Env.Record(SetTimer, "timer")
	LLM_Menu_ScheduleBackendLifecycle(false, 0, _LifecycleMut_Port(Env))
	AssertEqual("timer", Env.Names())
	Args := Env.Calls[1].Args
	AssertEqual(2, Args.Length)
	AssertEqual(-1, Args[2])
	AssertEqual(1, Args[1].Call())
	AssertEqual("timer,deps_ready,menu_build,start_bridge,warmup", Env.Names())
}
Test("lifecycle backend: without a scheduler the lifecycle is armed as an immediate one-shot",
	_LifecycleMut_Run.Bind(_LifecycleMut_ScheduleTimerArms))

_LifecycleMut_ScheduleTimer(Env) {
	Done := 0
	Port := _LifecycleMut_Port(Env, Map("warmup", (*) => Done += 1))
	LLM_Menu_ScheduleBackendLifecycle(false, 0, Port)
	AssertEqual(0, Env.Calls.Length, "the lifecycle never runs in its caller's thread")
	Started := A_TickCount
	while !Done && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(5)
	AssertEqual(1, Done)
	AssertEqual("deps_ready,menu_build,start_bridge,warmup", Env.Names())
}
Test("lifecycle backend: without a scheduler a native timer runs the lifecycle",
	_LifecycleMut_Run.Bind(_LifecycleMut_ScheduleTimer))

_LifecycleMut_BootstrapCurrent(Env) {
	global _LLM_BackendLifecycleEpoch
	Port := _LifecycleMut_Port(Env, Map("deps_ready", false))
	for Bootstrap in [LLM_Menu_BootstrapCurrentBackend, LLM_Menu_BootstrapOllama] {
		_LLM_BackendLifecycleEpoch := 10
		Env.Calls := []
		AssertEqual(1, Bootstrap(, Port))
		AssertEqual(11, _LLM_BackendLifecycleEpoch, "a bootstrap without an intent captures one")
		AssertEqual("deps_ready,deps_check", Env.Names())
		AssertEqual(1, Env.Calls[2].Args[4], "a bootstrap shows its window by default")
		AssertEqual(1, Bootstrap(false, Port))
		AssertEqual(0, Env.Calls[4].Args[4])
		Intent := _LLM_Menu_CaptureBackendLifecycleIntent(false)
		Env.Calls := []
		AssertEqual(1, Bootstrap(false, Port, Intent))
		AssertEqual(Intent["epoch"], _LLM_BackendLifecycleEpoch, "a given intent is used as it is")
		_LLM_BackendLifecycleEpoch += 1
		Env.Calls := []
		AssertEqual(0, Bootstrap(false, Port, Intent), "a stale intent")
		AssertEqual("", Env.Names())
	}
}
Test("lifecycle backend: both bootstraps capture an intent or honour the one given",
	_LifecycleMut_Run.Bind(_LifecycleMut_BootstrapCurrent))

_LifecycleMut_RunRefusals(Env) {
	global _LLM_Menu
	Port := _LifecycleMut_Port(Env)
	_LLM_Menu := _LifecycleMut_Menu("api", false)
	AssertEqual(0, LLM_Menu_RunBackendLifecycle(_LLM_Menu_CaptureBackendLifecycleIntent(), Port))
	AssertEqual("untouched", _LLM_Menu["bootstrap_pending"], "a switched-off lifecycle owes nothing")
	AssertEqual("", Env.Names())
	_LLM_Menu := _LifecycleMut_Menu("other")
	AssertEqual(0, LLM_Menu_RunBackendLifecycle(_LLM_Menu_CaptureBackendLifecycleIntent(), Port))
	AssertEqual(0, _LLM_Menu["bootstrap_pending"], "an admitted lifecycle settles the deferred one")
	AssertEqual("", Env.Names())
	AssertEqual(1, Env.Logs.Length)
	AssertEqual(1, Env.Logged("ERROR", "LLM", "Backend lifecycle refused unsupported backend 'other'."))
	_LLM_Menu := _LifecycleMut_Menu("api")
	Intent := _LLM_Menu_CaptureBackendLifecycleIntent()
	_LLM_Menu["model"] := "changed"
	AssertEqual(0, LLM_Menu_RunBackendLifecycle(Intent, Port))
	AssertEqual("untouched", _LLM_Menu["bootstrap_pending"])
	AssertEqual("", Env.Names())
}
Test("lifecycle backend: a switched-off, unknown or stale lifecycle starts nothing",
	_LifecycleMut_Run.Bind(_LifecycleMut_RunRefusals))

_LifecycleMut_RunApi(Env) {
	global _LLM_Menu
	_LLM_Menu := _LifecycleMut_Menu("api")
	Refused := "Remote API lifecycle refused to start because Ollama ownership could not be retired."
	Rejected := "Remote API lifecycle admission refused the selected API entry."
	; Answers, result, effects in order, error lines.
	for Row in [[Map(), 1, "cancel_ollama,validate_api,start_bridge", ""],
		[Map("start_bridge", 5), 1, "cancel_ollama,validate_api,start_bridge", ""],
		[Map("start_bridge", ""), 0, "cancel_ollama,validate_api,start_bridge", ""],
		[Map("cancel_ollama", 0), 0, "cancel_ollama,stop_bridge", Refused],
		[Map("validate_api", 0), 0, "cancel_ollama,validate_api,stop_bridge", Rejected],
		[Map("cancel_ollama", (*) => (LLM_Menu_BackendLifecycleInvalidate(), 1)), 0, "cancel_ollama", ""]] {
		Env.Calls := []
		Env.ClearLogs()
		_LLM_Menu["bootstrap_pending"] := true
		AssertEqual(Row[2], LLM_Menu_RunBackendLifecycle(_LLM_Menu_CaptureBackendLifecycleIntent(),
			_LifecycleMut_Port(Env, Row[1])), "row " . A_Index)
		AssertEqual(Row[3], Env.Names(), "row " . A_Index)
		AssertEqual(0, _LLM_Menu["bootstrap_pending"])
		AssertEqual(Row[4] == "" ? 0 : 1, Env.Logs.Length, "row " . A_Index)
		if Row[4] != ""
			AssertEqual(1, Env.Logged("ERROR", "LLM", Row[4]))
	}
}
Test("lifecycle backend: an API lifecycle retires Ollama, validates, then starts, and detaches on refusal",
	_LifecycleMut_Run.Bind(_LifecycleMut_RunApi))

_LifecycleMut_RunOllama(Env) {
	global _LLM_Menu
	Port := _LifecycleMut_Port(Env, Map("deps_ready", false))
	for ShowUi in [true, false] {
		Env.Calls := []
		_LLM_Menu["bootstrap_pending"] := true
		AssertEqual(1, LLM_Menu_RunBackendLifecycle(_LLM_Menu_CaptureBackendLifecycleIntent(ShowUi), Port))
		AssertEqual("deps_ready,deps_check", Env.Names())
		AssertEqual(0, _LLM_Menu["bootstrap_pending"])
		Args := Env.Calls[2].Args
		AssertEqual(4, Args.Length)
		AssertEqual("local-a", Args[1])
		AssertEqual(ShowUi, Args[4])
	}
	Env.Calls := []
	Args[3].Call("no network")
	AssertEqual("deps_failed", Env.Names(), "the port serves the failure")
	AssertEqual(1, Env.Calls[1].Args.Length)
	AssertEqual("no network", Env.Calls[1].Args[1])
	Env.Calls := []
	Args[2].Call("ignored")
	AssertEqual("menu_build,start_bridge,warmup", Env.Names(), "the port serves the readiness")
	_LLM_Menu["bootstrap_pending"] := true
	Env.Calls := []
	AssertEqual(0, LLM_Menu_BootstrapOllama(false, _LifecycleMut_Port(Env, Map("start_bridge", 0))),
		"a ready server answers with its bridge")
	AssertEqual("deps_ready,menu_build,start_bridge", Env.Names())
	AssertEqual(0, _LLM_Menu["bootstrap_pending"])
}
Test("lifecycle backend: an Ollama lifecycle checks its exact model and serves both outcomes",
	_LifecycleMut_Run.Bind(_LifecycleMut_RunOllama))





; ======================================
; ======================================
; ======= 5/ Dependency Outcomes =======
; ======================================
; ======================================

_LifecycleMut_OutcomeRefusals(Env) {
	global _LLM_Menu, _LLM_BackendLifecycleEpoch
	Port := _LifecycleMut_Port(Env)
	Ready := (Intent) => LLM_Menu_OnDepsReady(Intent, Port)
	Failed := (Intent) => LLM_Menu_OnDepsFailed("why", Intent, Port)
	for Outcome in [Ready, Failed] {
		for State in [_LifecycleMut_Menu("api"), _LifecycleMut_Menu("ollama", false)] {
			_LLM_Menu := State
			AssertEqual(0, Outcome(_LLM_Menu_CaptureBackendLifecycleIntent()), "a current foreign or off intent")
			AssertEqual("untouched", _LLM_Menu["bootstrap_pending"])
		}
		_LLM_Menu := _LifecycleMut_Menu()
		Intent := _LLM_Menu_CaptureBackendLifecycleIntent()
		_LLM_BackendLifecycleEpoch += 1
		AssertEqual(0, Outcome(Intent), "a stale intent")
		AssertEqual("", Env.Names())
	}
	Before := _LLM_BackendLifecycleEpoch
	AssertEqual(1, LLM_Menu_OnDepsFailed("why", , Port), "an outcome without an intent captures the current one")
	AssertEqual("deps_failed", Env.Names())
	AssertEqual("why", Env.Calls[1].Args[1])
	Env.Calls := []
	AssertEqual(1, LLM_Menu_OnDepsReady(, Port))
	AssertEqual("menu_build,start_bridge,warmup", Env.Names())
	AssertEqual(Before + 2, _LLM_BackendLifecycleEpoch)
}
Test("lifecycle backend: a dependency outcome acts only for the current enabled Ollama intent",
	_LifecycleMut_Run.Bind(_LifecycleMut_OutcomeRefusals))

_LifecycleMut_ReadyInterruptions(Env) {
	global _LLM_Menu, _LLM_BackendLifecycleReadyContinuation
	Change := (*) => (_LLM_Menu["model"] := "changed", 1)
	Replace := (*) => (_LLM_BackendLifecycleReadyContinuation := Successor, 1)
	Successor := Map("intent", 1, "port", 2)
	; Answers, effects, whether the deferred continuation outlives the call.
	for Row in [[Map("menu_build", Change), "menu_build", 0],
		[Map("start_bridge", Change), "menu_build,start_bridge", 0],
		[Map("start_bridge", Replace), "menu_build,start_bridge", Successor]] {
		_LLM_Menu := _LifecycleMut_Menu()
		_LLM_BackendLifecycleReadyContinuation := 0
		Env.Calls := []
		AssertEqual(0, LLM_Menu_OnDepsReady(_LLM_Menu_CaptureBackendLifecycleIntent(),
			_LifecycleMut_Port(Env, Row[1])), "row " . A_Index)
		AssertEqual(Row[2], Env.Names(), "row " . A_Index)
		AssertEqual(Row[3], _LLM_BackendLifecycleReadyContinuation, "row " . A_Index)
	}
	_LLM_Menu := _LifecycleMut_Menu()
	AssertEqual(1, LLM_Menu_OnDepsReady(, _LifecycleMut_Port(Env)))
	AssertEqual(0, _LLM_BackendLifecycleReadyContinuation, "a started bridge leaves nothing deferred")
}
Test("lifecycle backend: a readiness interrupted by its own effects stops there",
	_LifecycleMut_Run.Bind(_LifecycleMut_ReadyInterruptions))

_LifecycleMut_ReadyDeferred(Env) {
	global _LLM_Menu, _LLM_BackendLifecycleReadyContinuation
	Started := 0
	Port := _LifecycleMut_Port(Env, Map("start_bridge", (*) => Started))
	AssertEqual(0, LLM_Menu_OnDepsReady(, Port))
	Deferred := _LLM_BackendLifecycleReadyContinuation
	AssertEqual(2, Deferred.Count)
	AssertTrue(Deferred["port"] == Port)
	AssertEqual(0, Deferred["intent"]["show_ui"], "a readiness never opens a window")
	Started := 1
	Env.Calls := []
	AssertEqual(1, LLM_Menu_ResumeBackendLifecycleAfterTags())
	AssertEqual("menu_build,start_bridge,warmup", Env.Names())
	AssertEqual(0, _LLM_BackendLifecycleReadyContinuation)
	Env.Calls := []
	AssertEqual(0, LLM_Menu_ResumeBackendLifecycleAfterTags(), "nothing is deferred any more")

	_LLM_BackendLifecycleReadyContinuation := Deferred
	_LLM_Menu["model"] := "changed"
	AssertEqual(0, LLM_Menu_ResumeBackendLifecycleAfterTags(), "a stale lifecycle is dropped")
	AssertEqual(0, _LLM_BackendLifecycleReadyContinuation)
	AssertEqual("", Env.Names())
}
Test("lifecycle backend: a deferred readiness resumes once with its own intent and port",
	_LifecycleMut_Run.Bind(_LifecycleMut_ReadyDeferred))

_LifecycleMut_ReadyMalformed(Env) {
	global _LLM_BackendLifecycleReadyContinuation
	Intent := _LLM_Menu_CaptureBackendLifecycleIntent()
	for Item in ["", "0", 1, Map(), Map("intent", Intent), Map("intent", Intent, "port", 0, "extra", 1),
		Map("intent", Intent, "other", 0), Map("other", Intent, "port", 0)] {
		Malformed := Item
		_LLM_BackendLifecycleReadyContinuation := Malformed
		_LifecycleMut_AssertRaises(() => LLM_Menu_ResumeBackendLifecycleAfterTags(), ValueError,
			"The deferred model-cache lifecycle is malformed.", "continuation " . A_Index)
		AssertTrue(_LLM_BackendLifecycleReadyContinuation == Malformed, "the evidence stays in place")
	}
}
Test("lifecycle backend: a malformed deferred readiness is refused loudly",
	_LifecycleMut_Run.Bind(_LifecycleMut_ReadyMalformed))
