; tests/unit/ai/ui_mutation/test_lifecycle_aux_ownership.ahk

; ==============================================================================
; MODULE: Lifecycle Mutation Tests: auxiliary publication ownership
; DESCRIPTION:
; Pins what each health, installed-tags, deletion, port and API-entry completion
; may publish, on both sides of every ownership condition, and the absence of
; any effect on the refusal paths.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Ownership Admission =======
; ======================================
; ======================================

_LifecycleMut_AuxBegin(Env) {
	global _LLM_AuxOwners
	for Item in ["text", 1, Map()] {
		Refused := Item
		_LifecycleMut_AssertRaises(() => _LLM_Menu_BeginOllamaAux("menu_tags", "id", Refused), TypeError,
			"Ollama origin custody must be callable or zero.", "custody " . A_Index)
	}
	AssertEqual(0, _LLM_AuxOwners.Count, "a refused custody registers no owner")

	Plain := _LLM_Menu_BeginOllamaAux("menu_health")
	AssertTrue(LLM_AuxIsCurrent(Plain))
	AssertEqual("menu_health", Plain["kind"])
	AssertEqual("ollama", Plain["backend"])
	AssertEqual("http://127.0.0.1:18148", Plain["endpoint"], "without custody the configured origin is used")
	AssertEqual("", Plain["identity"])
	AssertFalse(Plain.Has("origin_custody"))

	Asked := []
	Custody := (Operation) => (Asked.Push(Operation), "http://127.0.0.1:29999")
	Held := _LLM_Menu_BeginOllamaAux("menu_delete:a", "model-a", Custody)
	AssertEqual(1, Asked.Length)
	AssertEqual("origin", Asked[1])
	AssertEqual("http://127.0.0.1:29999", Held["endpoint"], "the held origin wins over the configured one")
	AssertEqual("model-a", Held["identity"])
	AssertEqual("ollama", Held["backend"])
	AssertTrue(Held["origin_custody"] == Custody)
}
Test("lifecycle aux: a request carries its exact kind, origin, identity and custody",
	_LifecycleMut_Run.Bind(_LifecycleMut_AuxBegin))

_LifecycleMut_AuxOwnerCurrent(Env) {
	global _LLM_Menu
	Owner := LLM_AuxBegin("menu_health")
	AssertEqual(1, _LLM_Menu_AuxOwnerIsCurrent(Owner))
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner, "api"), "another backend's completion")
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner, "OLLAMA"), "backend names are exact")
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(0))
	_LLM_Menu["enabled"] := false
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner), "the AI is off")
	_LLM_Menu.Delete("enabled")
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner), "an unknown switch reads as off")
	_LLM_Menu["enabled"] := true
	_LLM_Menu["backend"] := "api"
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner))
	AssertEqual(1, _LLM_Menu_AuxOwnerIsCurrent(Owner, "api"))
	_LLM_Menu.Delete("backend")
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner))
	AssertEqual(1, _LLM_Menu_AuxOwnerIsCurrent(Owner, ""), "an unknown backend reads as empty")
	_LLM_Menu := 0
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner), "no menu state yet")
	_LLM_Menu := _LifecycleMut_Menu()
	Suspend(true)
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner), "a paused driver publishes nothing")
	Suspend(false)
	AssertEqual(1, _LLM_Menu_AuxOwnerIsCurrent(Owner))
	LLM_AuxFinish(Owner)
	AssertEqual(0, _LLM_Menu_AuxOwnerIsCurrent(Owner), "a finished request")
}
Test("lifecycle aux: a completion needs its owner, the switch, the backend and no pause",
	_LifecycleMut_Run.Bind(_LifecycleMut_AuxOwnerCurrent))

_LifecycleMut_DeleteOwnerCurrent(Env) {
	global _LLM_Menu
	Owner := LLM_AuxBegin("menu_delete:a")
	_LLM_Menu["enabled"] := false
	Suspend(true)
	AssertEqual(1, _LLM_Menu_DeleteOwnerIsCurrent(Owner), "a deletion settles while off or paused")
	Suspend(false)
	for Backend in ["api", "OLLAMA"] {
		_LLM_Menu["backend"] := Backend
		AssertEqual(0, _LLM_Menu_DeleteOwnerIsCurrent(Owner), Backend)
	}
	_LLM_Menu.Delete("backend")
	AssertEqual(0, _LLM_Menu_DeleteOwnerIsCurrent(Owner))
	_LLM_Menu := 0
	AssertEqual(0, _LLM_Menu_DeleteOwnerIsCurrent(Owner))
	_LLM_Menu := _LifecycleMut_Menu()
	AssertEqual(1, _LLM_Menu_DeleteOwnerIsCurrent(Owner))
	AssertEqual(0, _LLM_Menu_DeleteOwnerIsCurrent(Map("token", Owner["token"])), "a look-alike owner")
}
Test("lifecycle aux: a deletion needs its exact owner and the Ollama backend only",
	_LifecycleMut_Run.Bind(_LifecycleMut_DeleteOwnerCurrent))





; =======================================
; =======================================
; ======= 2/ Deletion Obligations =======
; =======================================
; =======================================

_LifecycleMut_ReconcileRecords(Env) {
	global _LLM_Menu_DeleteReconcilePending
	Pending := _LifecycleMut_ObservedMap()
	_LLM_Menu_DeleteReconcilePending := Pending
	Settings := []
	Pending.OnWrite := (*) => Settings.Push(A_IsCritical)
	for Owner in [0, Map(), "token"] {
		AssertEqual(0, _LLM_Menu_RecordDeleteReconcile(Owner, "A", "a"))
		AssertEqual(0, _LLM_Menu_UpdateDeleteReconcile(Owner, true))
		AssertEqual(0, _LLM_Menu_ClearDeleteReconcile(Owner))
	}
	AssertEqual(0, Pending.Count, "an owner without a token records nothing")
	Critical(50)
	AssertEqual(1, _LLM_Menu_RecordDeleteReconcile(Map("token", 7), "Model A", "model-a"))
	AssertEqual(50, A_IsCritical, "the caller's setting is restored")
	Critical("Off")
	AssertEqual(1, Settings.Length)
	AssertEqual(16, Settings[1], "the obligation is recorded uninterruptibly")
	_LifecycleMut_AssertMap(Map("name", "Model A", "tag", "model-a", "has_result", false, "ok", false),
		Pending[7], "a fresh obligation")
	AssertEqual(1, _LLM_Menu_RecordDeleteReconcile(Map("token", 8), "Model B", "model-b"))

	AssertEqual(0, _LLM_Menu_UpdateDeleteReconcile(Map("token", 9), true), "an unknown deletion")
	AssertEqual(2, Pending.Count)
	AssertEqual(1, _LLM_Menu_UpdateDeleteReconcile(Map("token", 7), 5))
	_LifecycleMut_AssertMap(Map("name", "Model A", "tag", "model-a", "has_result", true, "ok", true),
		Pending[7], "a settled success")
	AssertEqual(1, _LLM_Menu_UpdateDeleteReconcile(Map("token", 7), ""))
	AssertEqual(1, Pending[7]["has_result"])
	AssertEqual(0, Pending[7]["ok"], "an empty answer is a failure")
	AssertEqual(0, Pending[8]["has_result"], "the other deletion is untouched")

	AssertEqual(0, _LLM_Menu_ClearDeleteReconcile(Map("token", 9)))
	AssertEqual(2, Pending.Count)
	AssertEqual(1, _LLM_Menu_ClearDeleteReconcile(Map("token", 7)))
	AssertFalse(Pending.Has(7))
	AssertTrue(Pending.Has(8))
}
Test("lifecycle aux: a deletion obligation is recorded, answered and cleared by its own token",
	_LifecycleMut_Run.Bind(_LifecycleMut_ReconcileRecords))

_LifecycleMut_Pending() {
	return Map(
		1, Map("name", "Unanswered", "tag", "t1", "has_result", false, "ok", false),
		2, Map("name", "Deleted", "tag", "t2", "has_result", true, "ok", true),
		3, Map("name", "Refused", "tag", "t3", "has_result", true, "ok", false),
		4, Map("name", "Last", "tag", "t4", "has_result", true, "ok", false))
}

_LifecycleMut_ReconcileService(Env) {
	global _LLM_Menu_DeleteReconcilePending, _LLM_InstalledTagsCacheAt
	Builds := [], Warned := ""
	Build := () => (Builds.Push(A_IsCritical), 1)
	Warn := (Name, Tag) => Warned .= Name . "/" . Tag . "/" . A_IsCritical . ";"
	AssertEqual(0, _LLM_Menu_ServiceDeleteReconcile(Build, Warn), "nothing is owed")
	AssertEqual(777, _LLM_InstalledTagsCacheAt, "nothing owed keeps the installed list fresh")

	Pending := _LifecycleMut_Pending()
	_LLM_Menu_DeleteReconcilePending := Pending
	Suspend(true)
	AssertEqual(0, _LLM_Menu_ServiceDeleteReconcile(Build, Warn), "a pause defers the obligation")
	Suspend(false)
	AssertTrue(_LLM_Menu_DeleteReconcilePending == Pending)
	AssertEqual(777, _LLM_InstalledTagsCacheAt)
	AssertEqual(0, Builds.Length)
	AssertEqual("", Warned)

	Critical(50)
	AssertEqual(1, _LLM_Menu_ServiceDeleteReconcile(Build, Warn))
	AssertEqual(50, A_IsCritical)
	Critical("Off")
	AssertEqual("Refused/t3/50;Last/t4/50;", Warned, "only the answered failures are reported, all of them")
	AssertEqual(1, Builds.Length)
	AssertEqual(50, Builds[1], "the rebuild runs under the caller's setting")
	AssertEqual(0, _LLM_InstalledTagsCacheAt, "the installed list expires")
	AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count)
	AssertEqual(4, Pending.Count, "the taken obligations are detached, not emptied")
}
Test("lifecycle aux: owed deletions report each failure once and rebuild once",
	_LifecycleMut_Run.Bind(_LifecycleMut_ReconcileService))

_LifecycleMut_ReconcileDefaults(Env) {
	global _LLM_Menu_DeleteReconcilePending
	Settings := []
	Pending := _LifecycleMut_ObservedMap()
	Pending.DefineProp("Count", {Get: (Self) => (Settings.Push(A_IsCritical), 4)})
	for Token, Record in _LifecycleMut_Pending()
		Pending[Token] := Record
	_LLM_Menu_DeleteReconcilePending := Pending
	AssertEqual(1, _LLM_Menu_ServiceDeleteReconcile())
	AssertEqual(1, Settings.Length)
	AssertEqual(16, Settings[1], "the obligations are taken uninterruptibly")
	AssertEqual(2, Env.LevelCount("WARNING"))
	AssertEqual(1, Env.Logged("WARNING", "LLM", "Model cache delete failed for 'Refused' (tag 't3')."))
	AssertEqual(1, Env.Logged("WARNING", "LLM", "Model cache delete failed for 'Last' (tag 't4')."))
	AssertEqual(1, Env.Builds.Length)
	AssertEqual("aux_completion", Env.Builds[1])
}
Test("lifecycle aux: without ports owed deletions go to the log and the shared menu build",
	_LifecycleMut_Run.Bind(_LifecycleMut_ReconcileDefaults))

_LifecycleMut_AuxBuild(Env) {
	Calls := 0
	Build := () => (Calls += 1, "built")
	AssertEqual("built", _LLM_Menu_AuxBuild(Build), "the build's own answer is returned")
	Suspend(true)
	AssertEqual(0, _LLM_Menu_AuxBuild(Build))
	AssertEqual(1, Calls, "a paused driver runs no injected build")
	AssertEqual(1, _LLM_Menu_AuxBuild(), "the shared coordinator decides about a pause itself")
	Suspend(false)
	AssertEqual(1, Env.Builds.Length)
	AssertEqual("aux_completion", Env.Builds[1])
}
Test("lifecycle aux: a repaint goes to its port unless paused, else to the coordinator",
	_LifecycleMut_Run.Bind(_LifecycleMut_AuxBuild))

_LifecycleMut_AuxReset(Env) {
	global _LLM_Menu, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt, _LLM_Menu_DeleteReconcilePending
	for State in [0, _LifecycleMut_Menu()] {
		_LLM_Menu := State
		_LLM_InstalledTagsCache := ["old"], _LLM_InstalledTagsCacheAt := 5
		_LLM_Menu_DeleteReconcilePending := _LifecycleMut_Pending()
		AssertEqual(1, _LLM_Menu_ResetOllamaAuxState("reason"))
		AssertEqual(0, _LLM_InstalledTagsCache.Length)
		AssertEqual(0, _LLM_InstalledTagsCacheAt)
		AssertEqual(0, _LLM_Menu_DeleteReconcilePending.Count, "obligations towards the old server are void")
	}
	AssertEqual(0, _LLM_Menu["last_health_probe_tick"])
	AssertEqual("", _LLM_Menu["last_health_status"])
}
Test("lifecycle aux: a reset voids the old server's list, health and obligations",
	_LifecycleMut_Run.Bind(_LifecycleMut_AuxReset))





; ==================================
; ==================================
; ======= 3/ Port Candidates =======
; ==================================
; ==================================

_LifecycleMut_PortRefusals(Env) {
	Calls := 0
	Count := (*) => (Calls += 1, 1)
	for Candidate in [0, Map(), Map("ollama_port", "abc"), Map("ollama_port", 0)]
		AssertEqual(0, _LLM_Menu_PrepareOllamaPortCandidate(Candidate, Count, Count, Count), "candidate " . A_Index)
	AssertEqual(0, Calls, "an invalid port stops nothing")

	Throws(*) {
		throw Error("stop refused")
	}
	Candidate := Map("ollama_port", "12434")
	AssertEqual(0, _LLM_Menu_PrepareOllamaPortCandidate(Candidate, Throws, Count, Count))
	AssertEqual(0, Calls, "a generation that did not stop keeps its lifecycle")
	for Item in [0, ""] {
		Answer := Item
		Calls := 0
		AssertEqual(0, _LLM_Menu_PrepareOllamaPortCandidate(Candidate, Count, Count, (*) => Answer))
		AssertEqual(2, Calls)
	}
}
Test("lifecycle aux: a port change refuses an invalid port and any owner that stays",
	_LifecycleMut_Run.Bind(_LifecycleMut_PortRefusals))

_LifecycleMut_PortPrepared(Env) {
	Steps := []
	Candidate := Map("ollama_port", "12434", "model", "kept")
	Prepared := _LLM_Menu_PrepareOllamaPortCandidate(Candidate, (Args*) => Steps.Push(["stop", Args]),
		(Args*) => Steps.Push(["invalidate", Args]), (Args*) => (Steps.Push(["cancel", Args]), 1))
	_LifecycleMut_AssertMap(Map("ollama_port", 12434), Prepared, "the prepared owner")
	_LifecycleMut_AssertMap(Map("ollama_port", 12434, "model", "kept"), Candidate, "the normalized candidate")
	AssertEqual(3, Steps.Length)
	for Index, Name in ["stop", "invalidate", "cancel"]
		AssertEqual(Name, Steps[Index][1])
	AssertEqual(0, Steps[1][2].Length)
	AssertEqual(1, Steps[2][2].Length)
	AssertEqual(0, Steps[2][2][1], "the lifecycle is invalidated without its own cancellation")
	AssertEqual(0, Steps[3][2].Length)
}
Test("lifecycle aux: a port change normalizes the port, then stops, invalidates and cancels",
	_LifecycleMut_Run.Bind(_LifecycleMut_PortPrepared))

_LifecycleMut_PortDefaults(Env) {
	Env.Record(LLM_Engine_StopGeneration, "stop", 1)
	Env.Record(LLM_Menu_BackendLifecycleInvalidate, "invalidate", 1)
	Env.Record(LLM_Menu_CancelOllamaOwnership, "cancel", true)
	AssertTrue(_LLM_Menu_PrepareOllamaPortCandidate(Map("ollama_port", 12434)) is Map)
	AssertEqual("stop,invalidate,cancel", Env.Names(), "without ports the driver's own owners are retired")
	AssertEqual(1, Env.Calls[2].Args.Length)
	AssertEqual(0, Env.Calls[2].Args[1])
	Env.Record(LLM_Menu_CancelOllamaOwnership, "cancel", false)
	AssertEqual(0, _LLM_Menu_PrepareOllamaPortCandidate(Map("ollama_port", 12434)))
}
Test("lifecycle aux: a port change without ports retires the driver's own owners",
	_LifecycleMut_Run.Bind(_LifecycleMut_PortDefaults))

_LifecycleMut_PortPublication(Env) {
	Env.Record(_LLM_Menu_PublishCandidate, "publish", "published")
	NewFeatures := Map(), NewMenu := Map("ollama_port", 12434)
	for Pair in [[NewMenu, 0], [NewMenu, Map()], [0, Map("ollama_port", 12434)], [Map(), Map("ollama_port", 12434)],
		[NewMenu, Map("ollama_port", 12435)]]
		AssertEqual(0, _LLM_Menu_PublishOllamaPortCandidate(NewFeatures, Pair[1], Pair[2]), "case " . A_Index)
	AssertEqual(0, Env.Calls.Length, "an unprepared port is never published")
	AssertEqual("published", _LLM_Menu_PublishOllamaPortCandidate(NewFeatures, NewMenu, Map("ollama_port", 12434)))
	AssertEqual(1, Env.Calls.Length)
	AssertTrue(Env.Calls[1].Args[1] == NewFeatures)
	AssertTrue(Env.Calls[1].Args[2] == NewMenu)
}
Test("lifecycle aux: only the exact prepared port is published",
	_LifecycleMut_Run.Bind(_LifecycleMut_PortPublication))

_LifecycleMut_ApiPublication(Env) {
	NewFeatures := Map(), NewMenu := Map()
	Validation := LLM_AuxBegin("api_validation:prod")
	Neighbour := LLM_AuxBegin("api_validation")
	Env.Stub(_LLM_Menu_PublishCandidate, (Args*) => (Env.Calls.Push(
		{Name: "publish", Args: Args, Current: LLM_AuxIsCurrent(Validation)}), "default"))
	AssertEqual("default", _LLM_Menu_PublishApiEntriesCandidate(NewFeatures, NewMenu))
	AssertEqual(1, Env.Calls.Length)
	AssertTrue(Env.Calls[1].Args[1] == NewFeatures)
	AssertTrue(Env.Calls[1].Args[2] == NewMenu)
	AssertEqual(0, Env.Calls[1].Current, "the old validation is retired before the entries change")
	AssertTrue(LLM_AuxIsCurrent(Neighbour), "only entry validations are retired")
	Received := []
	AssertEqual("ported", _LLM_Menu_PublishApiEntriesCandidate(NewFeatures, NewMenu,
		(Args*) => (Received := Args, "ported")))
	AssertEqual(2, Received.Length)
	AssertTrue(Received[1] == NewFeatures)
	AssertTrue(Received[2] == NewMenu)
	AssertEqual(1, Env.Calls.Length, "a publication port replaces the default")
}
Test("lifecycle aux: publishing API entries retires their validations first",
	_LifecycleMut_Run.Bind(_LifecycleMut_ApiPublication))





; ==============================
; ==============================
; ======= 4/ Completions =======
; ==============================
; ==============================

_LifecycleMut_HealthCompletion(Env) {
	global _LLM_Menu
	Settings := [], Builds := []
	_LLM_Menu := _LifecycleMut_ObservedMap("enabled", true, "backend", "ollama")
	_LLM_Menu.OnWrite := (*) => Settings.Push(A_IsCritical)
	Build := () => (Builds.Push(A_IsCritical), 1)
	AssertEqual(0, _LLM_Menu_OnHealthProbeDone(true, 0, Build))
	AssertFalse(_LLM_Menu.Has("last_health_status"), "an unowned answer publishes nothing")
	Critical(50)
	for Step in [[1, "ok", 1], [5, "ok", 1], [0, "ko", 2], ["", "ko", 2], [1, "ok", 3]] {
		Owner := LLM_AuxBegin("menu_health")
		AssertEqual(1, _LLM_Menu_OnHealthProbeDone(Step[1], Owner, Build), "step " . A_Index)
		AssertEqual(Step[2], _LLM_Menu["last_health_status"], "step " . A_Index)
		AssertEqual(Step[3], Builds.Length, "only a changed status repaints, step " . A_Index)
		AssertFalse(LLM_AuxIsCurrent(Owner), "the request is finished")
		AssertEqual(50, A_IsCritical)
	}
	Critical("Off")
	for Setting in Settings
		AssertEqual(16, Setting, "the status is published uninterruptibly")
	for Setting in Builds
		AssertEqual(50, Setting, "the repaint runs under the caller's setting")
	Owner := LLM_AuxBegin("menu_health")
	AssertEqual(1, _LLM_Menu_OnHealthProbeDone(false, Owner))
	AssertEqual(1, Env.Builds.Length)
	AssertEqual("aux_completion", Env.Builds[1])
	Env.Record(LLM_AuxFinish, "finish", false)
	Owner := LLM_AuxBegin("menu_health")
	AssertEqual(0, _LLM_Menu_OnHealthProbeDone(true, Owner, Build), "a request taken over meanwhile")
	AssertEqual(1, Env.Calls.Length)
	AssertTrue(Env.Calls[1].Args[1] == Owner)
	AssertEqual(3, Builds.Length, "does not repaint")
}
Test("lifecycle aux: a health answer publishes its status and repaints only on a change",
	_LifecycleMut_Run.Bind(_LifecycleMut_HealthCompletion))

_LifecycleMut_TagsCompletion(Env) {
	global _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	Settings := [], Builds := []
	Env.Record(LLM_Menu_EnsureModelReady, "ensure", true)
	Env.Record(LLM_Menu_ResumeBackendLifecycleAfterTags, "resume", true)
	Env.Stub(LLM_SetInstalledTagsCache, (Tags) => (Settings.Push(A_IsCritical), _LLM_InstalledTagsCache := Tags))
	Build := () => (Builds.Push(A_IsCritical), 1)
	AssertEqual(0, _LLM_Menu_OnInstalledTagsProbeDone(["other"], 0, Build))
	AssertEqual("initial", _LLM_InstalledTagsCache[1], "an unowned list is dropped")
	AssertEqual(0, Settings.Length)
	Critical(50)
	; Each step: the answer, the list it leaves, the repaints so far.
	for Step in [[["initial"], ["initial"], 0], [["a", "b"], ["a", "b"], 1], [["b", "a"], ["b", "a"], 1],
		["", [], 2], [Map(), [], 2]] {
		Owner := LLM_AuxBegin("menu_tags")
		AssertEqual(1, _LLM_Menu_OnInstalledTagsProbeDone(Step[1], Owner, Build), "step " . A_Index)
		AssertEqual(Step[2].Length, _LLM_InstalledTagsCache.Length, "step " . A_Index)
		for Index, Tag in Step[2]
			AssertEqual(Tag, _LLM_InstalledTagsCache[Index])
		AssertEqual(Step[3], Builds.Length, "only a changed list repaints, step " . A_Index)
		AssertFalse(LLM_AuxIsCurrent(Owner))
		AssertEqual(50, A_IsCritical)
	}
	AssertEqual(0, Env.Calls.Length, "a list that was already known resumes nothing")
	Critical("Off")
	for Setting in Settings
		AssertEqual(16, Setting, "the list is published uninterruptibly")
	for Setting in Builds
		AssertEqual(50, Setting)
	AssertEqual(1, _LLM_Menu_OnInstalledTagsProbeDone(["new"], LLM_AuxBegin("menu_tags")))
	AssertEqual(1, Env.Builds.Length)
	AssertEqual("aux_completion", Env.Builds[1])
}
Test("lifecycle aux: an installed list is published once and repaints only on a change",
	_LifecycleMut_Run.Bind(_LifecycleMut_TagsCompletion))

_LifecycleMut_TagsFirstList(Env) {
	global _LLM_InstalledTagsCache
	Builds := []
	Resume(Name) {
		return (*) => (Env.Calls.Push({Name: Name, Args: [LLM_InstalledTagsCacheReady(), A_IsCritical]}), true)
	}
	Env.Stub(LLM_Menu_EnsureModelReady, Resume("ensure"))
	Env.Stub(LLM_Menu_ResumeBackendLifecycleAfterTags, Resume("resume"))
	Build := () => (Env.Calls.Push({Name: "build"}), 1)
	_LLM_InstalledTagsCache := unset
	AssertEqual(1, _LLM_Menu_OnInstalledTagsProbeDone([], LLM_AuxBegin("menu_tags"), Build))
	AssertEqual("ensure,resume", Env.Names(), "a first empty list resumes the bridge without a repaint")
	for Entry in Env.Calls {
		AssertEqual(1, Entry.Args[1], "the resumed work sees the admitted list")
		AssertEqual(0, Entry.Args[2], "the resumed work is interruptible")
	}
	Env.Calls := []
	_LLM_InstalledTagsCache := unset
	AssertEqual(1, _LLM_Menu_OnInstalledTagsProbeDone(["a"], LLM_AuxBegin("menu_tags"), Build))
	AssertEqual("ensure,resume,build", Env.Names())
	Env.Calls := []
	_LLM_InstalledTagsCache := unset
	Env.Record(LLM_AuxFinish, "finish", false)
	Owner := LLM_AuxBegin("menu_tags")
	AssertEqual(0, _LLM_Menu_OnInstalledTagsProbeDone(["b"], Owner, Build), "a request taken over meanwhile")
	AssertEqual("finish", Env.Names(), "resumes and repaints nothing")
	AssertTrue(Env.Calls[1].Args[1] == Owner)
}
Test("lifecycle aux: the first installed list readies the model, then the lifecycle, then the menu",
	_LifecycleMut_Run.Bind(_LifecycleMut_TagsFirstList))

_LifecycleMut_DeleteCompletion(Env) {
	global _LLM_InstalledTagsCacheAt, _LLM_Menu_DeleteReconcilePending
	Builds := 0, Warned := ""
	Build := () => (Builds += 1, 1)
	Warn := (Name, Tag) => Warned .= Name . "/" . Tag . ";"
	Begin(Name) {
		Owner := LLM_AuxBegin("menu_delete:" . Name)
		_LLM_Menu_RecordDeleteReconcile(Owner, Name, "tag-" . Name)
		_LLM_InstalledTagsCacheAt := 777
		return Owner
	}
	Kept := Begin("kept")
	AssertEqual(0, _LLM_Menu_OnDeleteCachedModelDone("x", "y", true, 0, Build, Warn))
	AssertEqual(777, _LLM_InstalledTagsCacheAt, "an unowned answer expires nothing")
	AssertEqual(0, Builds)

	Critical(50)
	Owner := Begin("a")
	AssertEqual(1, _LLM_Menu_OnDeleteCachedModelDone("a", "tag-a", true, Owner, Build, Warn))
	AssertEqual(50, A_IsCritical)
	Critical("Off")
	AssertEqual(0, _LLM_InstalledTagsCacheAt)
	AssertEqual(1, Builds)
	AssertEqual("", Warned, "a success warns about nothing")
	AssertFalse(LLM_AuxIsCurrent(Owner))
	AssertEqual(1, _LLM_Menu_DeleteReconcilePending.Count, "only its own obligation is settled")
	AssertTrue(_LLM_Menu_DeleteReconcilePending.Has(Kept["token"]))

	AssertEqual(1, _LLM_Menu_OnDeleteCachedModelDone("b", "tag-b", false, Begin("b"), Build, Warn))
	AssertEqual("b/tag-b;", Warned)
	AssertEqual(2, Builds)
	AssertEqual(0, Env.Logs.Length, "a warning port replaces the log")
	AssertEqual(1, _LLM_Menu_OnDeleteCachedModelDone("c", "tag-c", false, Begin("c")))
	AssertEqual(1, Env.LevelCount("WARNING"))
	AssertEqual(1, Env.Logged("WARNING", "LLM", "Model cache delete failed for 'c' (tag 'tag-c')."))
	AssertEqual(1, Env.Builds.Length)
	AssertEqual("aux_completion", Env.Builds[1])
}
Test("lifecycle aux: a deletion settles its own obligation, warns on failure and repaints",
	_LifecycleMut_Run.Bind(_LifecycleMut_DeleteCompletion))

_LifecycleMut_DeleteInterrupted(Env) {
	global _LLM_Menu_DeleteReconcilePending
	Builds := 0, Settings := []
	Build := () => (Builds += 1, 1)
	Finish := (Owner) => (Settings.Push(A_IsCritical), false)
	Owner := LLM_AuxBegin("menu_delete:a")
	_LLM_Menu_RecordDeleteReconcile(Owner, "a", "tag-a")
	Env.Stub(LLM_AuxFinish, Finish)
	AssertEqual(0, _LLM_Menu_OnDeleteCachedModelDone("a", "tag-a", true, Owner, Build), "taken over meanwhile")
	AssertEqual(1, Settings.Length)
	AssertEqual(16, Settings[1], "the answer is settled uninterruptibly")
	AssertEqual(0, Builds)
	_LifecycleMut_AssertMap(Map("name", "a", "tag", "tag-a", "has_result", true, "ok", true),
		_LLM_Menu_DeleteReconcilePending[Owner["token"]], "the answer stays owed")
	Env.Release()
	Suspend(true)
	AssertEqual(1, _LLM_Menu_OnDeleteCachedModelDone("a", "tag-a", false, Owner, Build))
	Suspend(false)
	AssertEqual(0, Builds)
	AssertEqual(0, Env.Logs.Length, "a paused driver warns later")
	_LifecycleMut_AssertMap(Map("name", "a", "tag", "tag-a", "has_result", true, "ok", false),
		_LLM_Menu_DeleteReconcilePending[Owner["token"]], "the failure waits for the resume")
}
Test("lifecycle aux: an interrupted deletion keeps its answer owed",
	_LifecycleMut_Run.Bind(_LifecycleMut_DeleteInterrupted))
