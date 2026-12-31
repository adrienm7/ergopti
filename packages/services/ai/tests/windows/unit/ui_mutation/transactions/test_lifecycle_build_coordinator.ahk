; tests/unit/ai/ui_mutation/test_lifecycle_build_coordinator.ahk

; ==============================================================================
; MODULE: Lifecycle Mutation Tests: menu build coordinator
; DESCRIPTION:
; Pins the coordinator's constructor contract, its strict publication and
; suspend answers, the exact interruption boundary around each state change and
; the closed list of observable build reasons.
; ==============================================================================

#Requires AutoHotkey v2.0

/** A coordinator whose suspend answers follow Script, then stay false. */
_LifecycleMut_Scripted(BuildFn, Script, Seen := 0) {
	Next := 0
	Suspended() {
		Next += 1
		if IsObject(Seen)
			Seen.Push(A_IsCritical)
		return Next <= Script.Length ? Script[Next] : false
	}
	return LLMMenuBuildCoordinator(BuildFn, Suspended)
}

_LifecycleMut_CoordinatorConstructor(Env) {
	Good := () => 1
	_LifecycleMut_AssertRaises(() => LLMMenuBuildCoordinator(0, Good), TypeError,
		"LLM menu build coordinator requires a build callback", "a missing build callback")
	_LifecycleMut_AssertRaises(() => LLMMenuBuildCoordinator(Good, {}), TypeError,
		"LLM menu build coordinator requires a suspend callback", "a missing suspend callback")
	_LifecycleMut_AssertRaises(() => LLMMenuBuildCoordinator(Good, Good, {}), TypeError,
		"LLM menu build coordinator error callback must be callable", "an uncallable error object")
	Reporter := (Err) => 0
	Coordinator := LLMMenuBuildCoordinator(Good, Reporter, Good)
	AssertTrue(Coordinator.BuildFn == Good)
	AssertTrue(Coordinator.IsSuspendedFn == Reporter)
	AssertTrue(Coordinator.ErrorFn == Good)
	AssertEqual(0, Coordinator.RequestedGeneration)
	AssertEqual(0, Coordinator.PublishedGeneration)
	AssertEqual(0, Coordinator.Active)
	AssertEqual("", Coordinator.LatestReason)
	AssertEqual(0, LLMMenuBuildCoordinator(Good, Good).ErrorFn, "the error callback is optional")
}
Test("lifecycle coordinator: the constructor names each refused callback and starts settled",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorConstructor))

_LifecycleMut_CoordinatorReason(Env) {
	Builds := 0
	Coordinator := LLMMenuBuildCoordinator(() => (Builds += 1, 1), () => false)
	for Item in ["", 5, 0, Map()] {
		Invalid := Item
		_LifecycleMut_AssertRaises(() => Coordinator.Request(Invalid), ValueError,
			"LLM menu build reason must be a non-empty string", "reason " . A_Index)
	}
	AssertEqual(0, Coordinator.RequestedGeneration, "a refused reason requests nothing")
	AssertEqual(0, Builds)
	AssertEqual(1, Coordinator.Request())
	AssertEqual("unspecified", Coordinator.LatestReason)
	AssertEqual(1, Coordinator.Request("model"))
	AssertEqual("model", Coordinator.LatestReason, "the newest reason is retained")
	AssertEqual(2, Builds)
	AssertEqual(2, Coordinator.RequestedGeneration)
}
Test("lifecycle coordinator: only a non-empty text reason requests a build",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorReason))

_LifecycleMut_CoordinatorActiveOwner(Env) {
	Builds := 0
	Coordinator := LLMMenuBuildCoordinator(() => (Builds += 1, 1), () => true)
	Coordinator.Active := true
	AssertEqual(1, Coordinator.Request("second"), "the active owner takes the request, even under a pause")
	AssertEqual(1, Coordinator.RequestedGeneration)
	AssertEqual("second", Coordinator.LatestReason)
	AssertEqual(1, Coordinator.Service(), "a service call leaves the pending request to the active owner")
	AssertEqual(1, Coordinator.Active)
	AssertEqual(0, Builds)
	Coordinator.Active := false
	AssertEqual(0, Coordinator.Service(), "without an owner the pause refuses the pending build")
	AssertEqual(0, Coordinator.Active, "a refused service takes no ownership")
	AssertEqual(0, Coordinator.Request("third"), "a paused request is retained, not built")
	AssertEqual(0, Coordinator.Active)
	AssertEqual(2, Coordinator.RequestedGeneration)
	AssertEqual(0, Builds)
}
Test("lifecycle coordinator: an active owner absorbs requests and a pause takes no ownership",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorActiveOwner))

_LifecycleMut_CoordinatorServiceBoundary(Env) {
	Builds := 0
	Coordinator := LLMMenuBuildCoordinator(() => (Builds += 1, 1), () => false)
	Coordinator.RequestedGeneration := 4
	for Published in [5, 4] {
		Coordinator.PublishedGeneration := Published
		AssertEqual(1, Coordinator.Service())
		AssertEqual(0, Builds, "generation " . Published . " of 4 is already published")
		AssertEqual(0, Coordinator.Active)
	}
	Coordinator.PublishedGeneration := 3
	AssertEqual(1, Coordinator.Service())
	AssertEqual(1, Builds)
	AssertEqual(4, Coordinator.PublishedGeneration)
	AssertEqual(0, Coordinator.Active)
	; A settled coordinator does not consult the pause.
	Paused := LLMMenuBuildCoordinator(() => 1, () => true)
	AssertEqual(1, Paused.Service(), "nothing requested is settled, paused or not")
	Paused.PublishedGeneration := 1
	AssertEqual(1, Paused.Service(), "nor does one published past its requests")
}
Test("lifecycle coordinator: a service builds only below the requested generation",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorServiceBoundary))

_LifecycleMut_CoordinatorSuspendAnswers(Env) {
	Throws(*) {
		throw Error("pause state unknown")
	}
	Constant(Answer) => () => Answer
	Held(Answer) => LLMMenuBuildCoordinator(() => 1, Answer)._IsSuspended()
	for Answer in [1, 2, -1]
		AssertEqual(1, Held(Constant(Answer)), "integer " . Answer . " holds the build")
	for Answer in [0, "1", 1.0, "", "yes"]
		AssertEqual(0, Held(Constant(Answer)), "answer " . A_Index . " is not a pause")
	AssertEqual(1, Held(Throws), "an unreadable pause state holds the build")
}
Test("lifecycle coordinator: only a nonzero integer or an unreadable state holds a build",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorSuspendAnswers))

_LifecycleMut_CoordinatorStrictPublication(Env) {
	for Item in [0, 2, -1, "1", 1.0, "", Map()] {
		Answer := Item
		Builds := 0, Reports := 0
		Coordinator := LLMMenuBuildCoordinator(() => (Builds += 1, Answer), () => false, (*) => Reports += 1)
		AssertEqual(0, Coordinator.Request("strict"), "answer " . A_Index . " publishes nothing")
		AssertEqual(1, Builds, "a refused build is not retried at once")
		AssertEqual(0, Coordinator.PublishedGeneration)
		AssertEqual(1, Coordinator.RequestedGeneration, "the generation stays requested")
		AssertEqual(0, Coordinator.Active, "a refused build releases its owner")
		AssertEqual(0, Reports, "a refusal is no exception")
	}
}
Test("lifecycle coordinator: only the integer one publishes a generation",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorStrictPublication))

_LifecycleMut_CoordinatorReports(Env) {
	Failure := Error("build broke")
	Reported := []
	Fail(*) {
		throw Failure
	}
	FailReport(Err) {
		Reported.Push(Err)
		throw Error("reporter broke")
	}
	for Reporter in [(Err) => Reported.Push(Err), FailReport] {
		Coordinator := LLMMenuBuildCoordinator(Fail, () => false, Reporter)
		AssertEqual(0, Coordinator.Request("failure"))
		AssertEqual(A_Index, Reported.Length)
		AssertTrue(Reported[A_Index] == Failure, "the exact failure reaches its reporter")
		AssertEqual(0, Coordinator.Active, "a failed build releases its owner")
		AssertEqual(0, Coordinator.PublishedGeneration)
	}
	Silent := LLMMenuBuildCoordinator(Fail, () => false)
	AssertEqual(0, Silent.Request("failure"), "a coordinator without a reporter still settles")
	AssertEqual(0, Silent.Active)
}
Test("lifecycle coordinator: a failed build reaches its reporter once and always settles",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorReports))

_LifecycleMut_CoordinatorPauseAfterBuild(Env) {
	Builds := 0, Checks := []
	Requeue() {
		Builds += 1
		if Builds == 1
			AssertEqual(1, Coordinator.Request("during"))
		return 1
	}
	; Admission, drain, then a pause that is over again at the next question.
	Coordinator := _LifecycleMut_Scripted(Requeue, [0, 0, 1], Checks)
	AssertEqual(0, Coordinator.Request("first"), "a pause seen after a build stops the drain")
	AssertEqual(1, Builds)
	AssertEqual(3, Checks.Length, "the drain stops at the pause it saw")
	AssertEqual(1, Coordinator.PublishedGeneration, "the finished build stays published")
	AssertEqual(2, Coordinator.RequestedGeneration)
	AssertEqual(0, Coordinator.Active)
	AssertEqual(1, Coordinator.Service())
	AssertEqual(2, Builds)
	AssertEqual(2, Coordinator.PublishedGeneration)
}
Test("lifecycle coordinator: a pause seen after a build keeps the newer request",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorPauseAfterBuild))

_LifecycleMut_CoordinatorAlreadyPublished(Env) {
	Builds := 0, Checks := 0
	Suspended() {
		Checks += 1
		if Checks == 2
			Coordinator.PublishedGeneration := Published
		return false
	}
	for Item in [1, 2] {
		Published := Item
		Checks := 0
		Coordinator := LLMMenuBuildCoordinator(() => (Builds += 1, 1), Suspended)
		AssertEqual(1, Coordinator.Request("raced"))
		AssertEqual(0, Builds, "a generation published before the drain is not built again")
		AssertEqual(0, Coordinator.Active)
		AssertEqual(Published, Coordinator.PublishedGeneration)
	}
	; The pause that would follow is not consulted: nothing is left to build.
	Newer := _LifecycleMut_Scripted(() => (Newer.PublishedGeneration := 9, 1), [0, 0, 1])
	AssertEqual(1, Newer.Request("newer"))
	AssertEqual(9, Newer.PublishedGeneration, "a published generation never goes back")
}
Test("lifecycle coordinator: a generation published meanwhile is neither rebuilt nor lowered",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorAlreadyPublished))

_LifecycleMut_CoordinatorInterruption(Entry, Env) {
	; The caller's own setting is told apart from the coordinator's "On" (16).
	Caller := 50
	Checks := [], AtBuild := [], AtWrite := [], Stored := false
	Build() {
		AtBuild.Push(A_IsCritical)
		if AtBuild.Length == 1
			Coordinator.RequestedGeneration += 1
		return AtBuild.Length < 3 ? 1 : 0
	}
	Coordinator := _LifecycleMut_Scripted(Build, [], Checks)
	Coordinator.DefineProp("Active", {Get: (*) => Stored,
		Set: (Self, Value) => (AtWrite.Push(Value . ":" . A_IsCritical), Stored := Value)})
	Critical(Caller)
	if Entry == "Service"
		Coordinator.RequestedGeneration := 1
	AssertEqual(1, Entry == "Service" ? Coordinator.Service() : Coordinator.Request("critical"))
	AssertEqual(Caller, A_IsCritical, Entry . " restores the caller's setting")
	AssertEqual(2, AtBuild.Length)
	for Setting in AtBuild
		AssertEqual(Caller, Setting, "a build never runs under the coordinator's own Critical")
	AssertEqual(4, Checks.Length, "admission, first pass, after the first build, second pass")
	for Setting in Checks
		AssertEqual(16, Setting, "pause question " . A_Index . " is uninterruptible")
	AssertEqual(2, AtWrite.Length)
	AssertEqual("1:16", AtWrite[1], "ownership is taken uninterruptibly")
	AssertEqual("0:16", AtWrite[2], "ownership is given back uninterruptibly")

	Coordinator.RequestedGeneration += 1
	AssertEqual(0, Coordinator.Service(), "the third build refuses")
	AssertEqual(4, AtWrite.Length)
	AssertEqual("0:16", AtWrite[4], "a refused build releases ownership uninterruptibly")
	AssertEqual(Caller, A_IsCritical, "the release restores the caller's setting")
}
Test("lifecycle coordinator: Request changes state uninterruptibly and builds under the caller's setting",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorInterruption.Bind("Request")))
Test("lifecycle coordinator: Service changes state uninterruptibly and builds under the caller's setting",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorInterruption.Bind("Service")))

_LifecycleMut_CoordinatorSettings(Env) {
	; Every early return gives the caller its own setting back.
	Settled := LLMMenuBuildCoordinator(() => 1, () => false)
	Paused := LLMMenuBuildCoordinator(() => 1, () => true)
	Owned := LLMMenuBuildCoordinator(() => 1, () => false)
	Owned.Active := true
	Critical(50)
	for Action in [() => Settled.Service(), () => Paused.Request("paused"), () => Paused.Service(),
		() => Owned.Request("owned"), () => Owned.Service()] {
		Action.Call()
		AssertEqual(50, A_IsCritical, "path " . A_Index)
	}
}
Test("lifecycle coordinator: every early return restores the caller's interruption setting",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorSettings))

_LifecycleMut_CoordinatorReasons(Env) {
	Coordinator := LLMMenuBuildCoordinator(() => 1, () => false)
	Known := ["boot", "post_pull", "aux_completion", "backend_committed", "backend_lifecycle", "deps_failure",
		"live_mode", "local_servers_applied", "local_servers_deferred_discovery", "local_servers_initialized",
		"local_servers_lifecycle_repaired", "local_servers_paused", "local_servers_paused_view",
		"local_servers_published", "local_servers_rescan", "local_servers_view_prepared", "managed_post_pull",
		"model_committed", "ollama_port_committed", "scope_restored", "standard_committed", "toggle_committed"]
	for Reason in Known {
		AssertEqual(1, Coordinator.Request(Reason))
		AssertEqual(A_Index, Env.Logs.Length, "one line per build")
		AssertEqual(1, Env.Logged("INFO", "LLMBuildObservation." . Reason,
			"Build entered; generation=" . A_Index . "."), Reason)
	}
	Coordinator.Request("a user's own words")
	AssertEqual(1, Env.Logged("INFO", "LLMBuildObservation.other",
		"Build entered; generation=" . (Known.Length + 1) . "."), "an unknown reason is never written")
}
Test("lifecycle coordinator: each known reason is observed by name and any other as other",
	_LifecycleMut_Run.Bind(_LifecycleMut_CoordinatorReasons))
