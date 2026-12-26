; tests/unit/ai/ui_mutation/test_menu_main_scope.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu_main settings restore
; DESCRIPTION:
; The restore scope of ai/ui/menu/menu_main.ahk: refusal before any
; transaction, the in-memory swap built from the rewritten file, and the live
; re-application.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Admission ===========
; ================================
; ================================

_MNU_ScopePorts(S) {
	C := {Refusal: "", Paths: [], Failures: [], Applied: [], Status: "committed", Follows: 0}
	S.Stub(TOML_WriteRefusal, (Path) => (C.Paths.Push(Path), C.Refusal))
	S.Stub(ConfigReportPersistenceFailure, (Args*) => C.Failures.Push(Args))
	S.Stub(ConfigScopeApply, (Args*) => (C.Applied.Push(Args), Map("status", C.Status)))
	S.Stub(_LLM_ScopeFollow, () => C.Follows += 1)
	S.Stub(_LLM_ScopeLiveState, (Args*) => Args)
	return C
}

_MNU_ApplyScopeRefusals() {
	_MNU_Run(Body)
	Body(S) {
		global ConfigurationFile
		C := _MNU_ScopePorts(S)
		C.Refusal := "newer schema"
		ConfigurationFile := "X:\live.toml"
		Result := _LLM_ApplyScope("recommended", Map("notify", "port"))
		AssertEqual("X:\live.toml", C.Paths[1], "the live file by default")
		AssertEqual("refused", Result["status"])
		AssertEqual("llm", Result["scope"])
		AssertEqual("recommended", Result["mode"])
		AssertEqual("the AI settings recommended scope", C.Failures[1][1])
		AssertEqual("port", C.Failures[1][2])
		AssertEqual("newer schema", C.Failures[1][3])
		_LLM_ApplyScope("m", Map("path", "Y:\o.toml"))
		AssertEqual("Y:\o.toml", C.Paths[2], "an explicit destination wins")
		AssertEqual(0, C.Failures[2][2], "no notifier by default")

		C.Refusal := ""
		for Bad in ["", 5] {
			Result := _LLM_ApplyScope("m", Map("path", Bad))
			AssertEqual("refused", Result["status"])
			AssertEqual("no configuration destination", C.Failures[C.Failures.Length][3])
		}
		ConfigurationFile := unset
		AssertEqual("refused", _LLM_ApplyScope("m", Map())["status"])
		AssertEqual(2, C.Paths.Length, "no destination is never probed")
		AssertEqual(0, C.Applied.Length, "a refusal never reaches the transaction")
		AssertEqual(0, C.Follows)
	}
}
Test("menu mutation: a refused destination stops the restore before any transaction", _MNU_ApplyScopeRefusals)

_MNU_ApplyScopeCommit() {
	_MNU_Run(Body)
	Body(S) {
		global ConfigurationFile
		C := _MNU_ScopePorts(S)
		ConfigurationFile := "X:\live.toml"
		Options := Map("extra", 1)
		Result := _LLM_ApplyScope("recommended", Options)
		AssertEqual("committed", Result["status"])
		Args := C.Applied[1]
		AssertEqual("llm", Args[1])
		AssertEqual("recommended", Args[2])
		AssertEqual(0, Args[3].Count)
		Given := Args[4]
		AssertTrue(Given != Options, "the caller's options are not written")
		AssertEqual(1, Options.Count)
		AssertEqual(1, Given["extra"])
		AssertTrue(Given["supplement"] == _LLM_Menu_ScopeResetOperations)
		AssertEqual("X:\live.toml", Given["live"].Call()[1], "the live state is bound to the destination")
		AssertEqual(1, C.Follows)

		Follow := {Count: 0}
		_LLM_ApplyScope("m", Map("live", 0, "follow", () => Follow.Count += 1))
		AssertEqual(0, C.Applied[2][4]["live"], "a given live option is kept")
		AssertEqual(1, Follow.Count)
		AssertEqual(1, C.Follows, "a given follow replaces the default")

		C.Status := "refused"
		_LLM_ApplyScope("m", Map("follow", () => Follow.Count += 1))
		AssertEqual(1, Follow.Count, "an uncommitted scope follows nothing")
		AssertEqual(1, C.Follows)
	}
}
Test("menu mutation: a committed restore follows the live state once", _MNU_ApplyScopeCommit)





; ====================================
; ====================================
; ======= 2/ In-memory state =========
; ====================================
; ====================================

_MNU_LivePorts(S) {
	C := {Decoded: [], Claim: 0, Rows: 0, Cache: Map("cache", 1), Swapped: 0, Overrides: true, Published: [],
		Opts: Map("enabled", true, "kept", "new"), Restored: [], Built: 0}
	S.Stub(ConfigTomlDecodeSnapshot, (Content) => (C.Decoded.Push(Content), {Cache: C.Cache}))
	S.Stub(TomlConfigForeignOwnershipRegistry, () => Map("sec", Map("mine", "LLMMenu", "other", "Else")))
	S.StubRaw(ConfigScopeDesiredStateSwap, _Swap)
	_Swap(This, Rows, Claim, Desired, &Runtime) {
		C.Rows := Rows, C.Claim := Claim
		Runtime := "runtime"
		return {Call: (*) => C.Swapped += 1}
	}
	S.Stub(LLM_Menu_BuildSavedOpts, (Cache, Runtime) => (C.Built := [Cache, Runtime], C.Opts))
	S.Stub(_LLM_Menu_LoadAppProfileOverridesFromCache, (Opts, Cache) => C.Overrides)
	S.Stub(_LLM_Menu_PersistedFieldGroups, () => [["enabled", "model"], ["n", "runtime_only"]])
	S.Stub(_LLM_Menu_RestoreSavedOpts, (State, Opts) => C.Restored := [State, Opts.Clone()])
	S.Stub(_LLM_Menu_PublishCandidate, (Args*) => (C.Published := Args, "published"))
	return C
}

_MNU_Image(Path, Content) => {path: Path, image: Map("content", Content)}

_MNU_LiveStateSwap() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu, _LLM_Menu_Defaults, Features
		C := _MNU_LivePorts(S)
		_LLM_Menu := Map("enabled", false, "model", "old", "n", 9, "runtime_only", "r", "bridge", true)
		_LLM_Menu_Defaults := Map("enabled", true, "model", ["d"], "n", 3, "bridge", false)
		Features := "features"
		Rows := [1]
		Publish := _LLM_ScopeLiveState("X:\Config.toml", Rows,
			[_MNU_Image("x:\config.TOML", "body"), _MNU_Image("x:\other.toml", "other")])
		AssertEqual("body", C.Decoded[1], "the image of the rewritten config file, whatever its case")
		AssertTrue(C.Rows == Rows)
		AssertTrue(C.Built[1] == C.Cache && C.Built[2] == "runtime")
		Claim := C.Claim
		AssertTrue(Claim.Call({Section: "sec", Key: "mine"}))
		AssertFalse(Claim.Call({Section: "sec", Key: "other"}))
		AssertFalse(Claim.Call({Section: "sec", Key: "absent"}))
		AssertFalse(Claim.Call({Section: "none", Key: "mine"}))
		State := C.Restored[1]
		AssertTrue(State != _LLM_Menu, "the live state is not written before publication")
		AssertEqual("old", _LLM_Menu["model"])
		AssertFalse(State["enabled"], "the switch is left as it is")
		AssertEqual("d", State["model"][1])
		AssertTrue(State["model"] != _LLM_Menu_Defaults["model"], "the defaults are never aliased")
		AssertEqual(3, State["n"])
		AssertEqual("r", State["runtime_only"], "a field without a default is kept")
		AssertTrue(State["bridge"], "a runtime field outside the persisted groups is kept")
		AssertFalse(C.Restored[2].Has("enabled"), "the switch is not restored")
		AssertEqual("new", C.Restored[2]["kept"])
		AssertEqual(0, C.Swapped, "nothing is swapped before publication")
		AssertEqual(0, C.Published.Length)
		AssertEqual("published", Publish.Call())
		AssertEqual(1, C.Swapped)
		AssertEqual("features", C.Published[1])
		AssertTrue(C.Published[2] == State)

		C.Opts := Map("kept", 1)
		_LLM_ScopeLiveState("p", Rows, [_MNU_Image("p", "body")])
		AssertEqual(1, C.Restored[2]["kept"], "options without a switch are accepted")
	}
}
Test("menu mutation: the restore state restarts from defaults plus the rewritten options", _MNU_LiveStateSwap)

_MNU_LiveStateRefusals() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu, _LLM_Menu_Defaults
		C := _MNU_LivePorts(S)
		_LLM_Menu := Map()
		_LLM_Menu_Defaults := Map()
		for Images in [[], [_MNU_Image("other", "x")], [_MNU_Image("p", "")], [_MNU_Image("p", 5)]] {
			Thrown := 0
			try _LLM_ScopeLiveState("p", [], Images)
			catch as Err
				Thrown := Err
			AssertEqual("The AI scope rendered no config.toml image.", Thrown.Message)
		}
		AssertEqual(0, C.Decoded.Length)
		C.Overrides := false
		Thrown := 0
		try _LLM_ScopeLiveState("p", [], [_MNU_Image("p", "body")])
		catch as Err
			Thrown := Err
		AssertTrue(InStr(Thrown.Message, "app-profile overrides") > 0)
		AssertEqual(0, C.Restored.Length)
	}
}
Test("menu mutation: the restore state refuses a missing image or bad overrides", _MNU_LiveStateRefusals)





; ====================================
; ====================================
; ======= 3/ Live follow =============
; ====================================
; ====================================

_MNU_FollowPorts(S) {
	C := {Port: true, Enabled: true, Bound: true, InitThrows: false, Order: [], Args: Map(), Critical: []}
	S.Stub(LLM_Engine_LiveStop, (Reason) => (C.Order.Push("stop"), C.Args["stop"] := Reason, C.Critical.Push(A_IsCritical)))
	S.Stub(LLM_Ollama_SetPort, (Port) => (C.Order.Push("port"), C.Args["port"] := Port, C.Port))
	S.Stub(LLM_Menu_BuildOpts, () => "opts")
	S.Stub(LLM_Engine_Init, (Opts) => C.InitThrows ? _MNU_Throw() : (C.Order.Push("init"), C.Args["init"] := Opts))
	S.Stub(LLM_Menu_AiEnabled, () => C.Enabled)
	S.Stub(LLM_Menu_BindNavHotkeys, () => (C.Order.Push("bind"), C.Bound))
	S.Stub(LLM_Menu_ScheduleBackendLifecycle, (Ui) => (C.Order.Push("backend"), C.Args["ui"] := Ui))
	S.Stub(LLM_Menu_RequestBuild, (Reason) => (C.Order.Push("build"), C.Args["build"] := Reason))
	return C
}

_MNU_ScopeFollowOrder() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_FollowPorts(S)
		_LLM_Menu := Map("ollama_port", 777)
		Critical("Off")
		AssertTrue(_LLM_ScopeFollow())
		AssertEqual("stop,port,init,bind,backend,build", _MNU_Join(C.Order))
		AssertEqual("the AI settings were restored", C.Args["stop"])
		AssertEqual(777, C.Args["port"])
		AssertEqual("opts", C.Args["init"])
		AssertFalse(C.Args["ui"], "a restore never opens an install window")
		AssertEqual("scope_restored", C.Args["build"])
		AssertEqual(0, A_IsCritical)

		C.Enabled := false, C.Order := []
		AssertTrue(_LLM_ScopeFollow())
		AssertEqual("stop,port,init,build", _MNU_Join(C.Order), "an AI that is off binds and starts nothing")

		C.Enabled := true, C.Order := [], C.Critical := []
		Critical(25)
		AssertTrue(_LLM_ScopeFollow())
		AssertEqual(25, A_IsCritical, "the caller's Critical interval is restored")
		AssertEqual(0, C.Critical[1], "the follow runs outside Critical")
		Critical("Off")
	}
}
Test("menu mutation: a restore is applied live in order, outside Critical", _MNU_ScopeFollowOrder)

_MNU_ScopeFollowFailures() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_FollowPorts(S)
		_LLM_Menu := Map("ollama_port", 1)
		Vectors := [["Port", "the Ollama port was refused", "stop,port"],
			["Bound", "the navigation hotkeys could not be bound", "stop,port,init,bind"],
			["InitThrows", "injected failure", "stop,port"]]
		for Vec in Vectors {
			C.Port := true, C.Bound := true, C.InitThrows := false, C.Order := [], S.Logs := []
			C.%Vec[1]% := Vec[1] == "InitThrows"
			AssertFalse(_LLM_ScopeFollow(), Vec[1])
			AssertEqual(Vec[3], _MNU_Join(C.Order), Vec[1] . " stops the follow")
			Errors := S.Level("error")
			AssertEqual(1, Errors.Length)
			AssertEqual(Vec[2], Errors[1][4])
		}
	}
}
Test("menu mutation: a failed live follow stops and reports its cause", _MNU_ScopeFollowFailures)
