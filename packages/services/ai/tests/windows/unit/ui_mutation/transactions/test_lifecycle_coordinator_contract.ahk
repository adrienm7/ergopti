; tests/unit/ai/ui_mutation/transactions/test_lifecycle_coordinator_contract.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu build coordinator contract
; DESCRIPTION:
; Refusal messages, the answers given while a build owns the drain, the fence
; taken while the shared state changes, strict suspend and publication values,
; and the closed list of build reasons that may be logged.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A coordinator over recorded callbacks. State keys steer what they answer.
_CRDK_New(State, ErrorFn := 0) {
	State["builds"] := 0
	State["critical"] := []
	if !State.Has("suspended")
		State["suspended"] := 0
	if !State.Has("published")
		State["published"] := 1
	Coordinator := LLMMenuBuildCoordinator(_CRDK_Build.Bind(State), _CRDK_Suspended.Bind(State), ErrorFn)
	State["coordinator"] := Coordinator
	return Coordinator
}

_CRDK_Build(State) {
	State["builds"] += 1
	if State.Has("during")
		State["during"].Call(State)
	return State["published"]
}

_CRDK_Suspended(State) {
	State["critical"].Push(A_IsCritical)
	return State["suspended"]
}

_CRDK_Throws(Fn) {
	try
		Fn.Call()
	catch Error as Caught
		return Type(Caught) . ": " . Caught.Message
	return "accepted"
}





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

_CRDK_Refusals() {
	Yes := (*) => 1
	AssertEqual("TypeError: LLM menu build coordinator requires a build callback",
		_CRDK_Throws(() => LLMMenuBuildCoordinator("", Yes)))
	AssertEqual("TypeError: LLM menu build coordinator requires a suspend callback",
		_CRDK_Throws(() => LLMMenuBuildCoordinator(Yes, "")))
	AssertEqual("TypeError: LLM menu build coordinator error callback must be callable",
		_CRDK_Throws(() => LLMMenuBuildCoordinator(Yes, Yes, {})))
	Coordinator := LLMMenuBuildCoordinator(Yes, (*) => 0)
	for Reason in ["", 0, 5, []]
		AssertEqual("ValueError: LLM menu build reason must be a non-empty string",
			_CRDK_Throws(ObjBindMethod(Coordinator, "Request", Reason)))
	AssertEqual(0, Coordinator.RequestedGeneration, "a refused reason requests nothing")
}

_CRDK_DefaultReason() {
	State := Map()
	Coordinator := _CRDK_New(State)
	AssertEqual("", Coordinator.LatestReason)
	AssertTrue(Coordinator.Request())
	AssertEqual("unspecified", Coordinator.LatestReason)
}

Test("coordinator kill: each refusal names what is wrong", _CRDK_Refusals)
Test("coordinator kill: a request without a reason is recorded as unspecified", _CRDK_DefaultReason)





; =========================================
; =========================================
; ======= 3/ Ownership of the drain =======
; =========================================
; =========================================

_CRDK_DuringOwnedBuild(State) {
	Coordinator := State["coordinator"]
	if State["builds"] > 1
		return
	State["request"] := Coordinator.Request("inside")
	State["service"] := Coordinator.Service()
	State["nested_builds"] := State["builds"]
}

_CRDK_OwnerAnswersWithoutBuilding() {
	State := Map("during", _CRDK_DuringOwnedBuild)
	Coordinator := _CRDK_New(State)
	AssertTrue(Coordinator.Request("outer"))
	AssertEqual(1, State["request"], "a request during a build is retained")
	AssertEqual(1, State["service"], "service during a build leaves it to the owner")
	AssertEqual(1, State["nested_builds"], "neither starts a second build")
	AssertEqual(2, State["builds"])
	AssertEqual(2, Coordinator.PublishedGeneration)
}

_CRDK_StateChangesAreFenced() {
	Previous := Critical("Off")
	try {
		State := Map()
		Coordinator := _CRDK_New(State)
		AssertTrue(Coordinator.Request("fenced"))
		AssertEqual(2, State["critical"].Length, "admission then the drain")
		for Seen in State["critical"]
			Assert(Seen > 0, "the generation counters are read under Critical")
		AssertEqual(0, A_IsCritical, "the caller's Critical level comes back")
		State["suspended"] := 1
		State["critical"] := []
		AssertFalse(Coordinator.Request("held"))
		AssertFalse(Coordinator.Service())
		AssertEqual(2, State["critical"].Length)
		for Seen in State["critical"]
			Assert(Seen > 0, "a suspended admission is fenced too")
		AssertEqual(0, A_IsCritical)
		AssertFalse(Coordinator.Active, "a held request owns nothing")
	} finally
		Critical(Previous)
}

Test("coordinator kill: the drain owner answers later requests itself", _CRDK_OwnerAnswersWithoutBuilding)
Test("coordinator kill: the counters change under Critical and restore it", _CRDK_StateChangesAreFenced)





; ==================================================
; ==================================================
; ======= 4/ Suspend and publication answers =======
; ==================================================
; ==================================================

_CRDK_SuspendAnswers() {
	for Held in [1, 2, -1] {
		State := Map("suspended", Held)
		Coordinator := _CRDK_New(State)
		AssertFalse(Coordinator.Request("held"), "suspended: " . Held)
		AssertEqual(0, State["builds"])
	}
	for Free in [0, "1", "", 1.5] {
		State := Map("suspended", Free)
		Coordinator := _CRDK_New(State)
		AssertTrue(Coordinator.Request("free"), "not an integer suspend flag")
		AssertEqual(1, State["builds"])
	}
	Unreadable := LLMMenuBuildCoordinator((*) => 1, (*) => _CRDK_Fail())
	AssertFalse(Unreadable.Request("unreadable"), "an unreadable suspend state holds the build")
	AssertEqual(0, Unreadable.PublishedGeneration)
}

_CRDK_Fail() {
	throw Error("broken")
}

_CRDK_PublicationMustBeExact() {
	for Answer in [0, 2, "yes", "", -1] {
		State := Map("published", Answer)
		Coordinator := _CRDK_New(State)
		AssertFalse(Coordinator.Request("refused"), "answer: " . Answer)
		AssertEqual(1, State["builds"], "a refused publication is not retried at once")
		AssertEqual(0, Coordinator.PublishedGeneration)
		AssertFalse(Coordinator.Active, "the drain is released")
	}
}

_CRDK_ReportingCannotFail() {
	Seen := []
	State := Map("published", 1, "during", (*) => _CRDK_Fail())
	Silent := _CRDK_New(State)
	AssertFalse(Silent.Request("no_reporter"))
	AssertFalse(Silent.Active)
	State := Map("during", (*) => _CRDK_Fail())
	Broken := _CRDK_New(State, (Failure) => (Seen.Push(Failure.Message), _CRDK_Fail()))
	AssertFalse(Broken.Request("broken_reporter"))
	AssertEqual(1, Seen.Length)
	AssertEqual("broken", Seen[1])
	AssertFalse(Broken.Active, "a failing reporter cannot keep the drain")
}

Test("coordinator kill: only a non-zero integer suspends the build", _CRDK_SuspendAnswers)
Test("coordinator kill: only an exact success publishes", _CRDK_PublicationMustBeExact)
Test("coordinator kill: a failed build is released even without a reporter", _CRDK_ReportingCannotFail)





; =======================================
; =======================================
; ======= 5/ Logged build reasons =======
; =======================================
; =======================================

_CRDK_KnownReasonsAreNamed() {
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_REPEAT_ENABLED
	Lines := []
	Saved := [_LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_REPEAT_ENABLED]
	Reasons := ["boot", "post_pull", "aux_completion", "backend_committed",
		"backend_lifecycle", "deps_failure", "live_mode", "local_servers_applied",
		"local_servers_deferred_discovery", "local_servers_initialized", "local_servers_lifecycle_repaired", "local_servers_published",
		"local_servers_paused", "local_servers_paused_view", "local_servers_rescan", "local_servers_view_prepared",
		"managed_post_pull", "model_committed", "ollama_port_committed", "scope_restored",
		"standard_committed", "toggle_committed"]
	State := Map()
	Coordinator := _CRDK_New(State)
	try {
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		_LOGGER_INFO_ENABLED := true, _LOGGER_REPEAT_ENABLED := false
		for Reason in Reasons {
			Lines.Length := 0
			Coordinator._ObserveBuild(Reason, 1)
			AssertEqual(1, Lines.Length, Reason)
			AssertContains(Lines[1], "[LLMBuildObservation." . Reason . "] Build entered; generation=1.")
		}
		Lines.Length := 0
		Coordinator._ObserveBuild("Boot_", 3)
		AssertContains(Lines[1], "[LLMBuildObservation.other] Build entered; generation=3.")
	} finally {
		_LOGGER_TEST_SINK := Saved[1], _LOGGER_INFO_ENABLED := Saved[2]
		_LOGGER_REPEAT_ENABLED := Saved[3]
	}
}

Test("coordinator kill: every build reason the menu uses is logged by name", _CRDK_KnownReasonsAreNamed)
