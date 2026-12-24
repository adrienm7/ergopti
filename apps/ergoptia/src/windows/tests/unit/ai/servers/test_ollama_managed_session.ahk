; tests/unit/ai/servers/test_ollama_managed_session.ahk

; ==============================================================================
; MODULE: Managed Ollama Session Tests
; DESCRIPTION:
; Follows the managed Ollama runtime from its start to its end: the readiness it
; accepts, the version and model answers, the poll and its deadlines, the first
; pull, the menu pulls, and the retirement of earlier versions.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Readiness =======
; ============================
; ============================

_NBS_ReadyPath(Rig) {
	global _LLM_Deps_State, _LLM_Deps_Checking
	Rig.Launch()
	AssertEqual("C:\managed\versions\v", Rig.Runtime.Starts[1]["target"]["version_path"])
	Rig.Answer()
	AssertEqual(true, Rig.Flow.ServerReady)
	AssertEqual("45678901:4567890123456789", Rig.Flow.Target["ready_file_identity"])
	AssertEqual(_NBF_IMAGE, Rig.Flow.Target["ready_image_sha256"], "the image is the one the runtime owner hashed")
	AssertEqual(1, Rig.Versions.Length)
	AssertEqual(0, Rig.Ready, "a ready process is not yet a verified server")
	AssertEqual(true, Rig.Version())
	AssertEqual(1, Rig.Ready)
	AssertEqual(true, Rig.Flow.Ready)
	AssertEqual(0, Rig.Models.Length, "without a model no list is asked")
	AssertEqual("ready", _LLM_Deps_State)
	AssertEqual(false, _LLM_Deps_Checking)
	AssertEqual(0, Rig.Flow.OnReady, "the ready callback is spent")
	AssertEqual(0, Rig.Logged("sign-in", "WARNING") + Rig.Logged("sign-in relay", "INFO"), "no relay, no word of it")
}
Test("managed session: the pinned version answering makes the runtime ready once", _NBF_With.Bind(_NBS_ReadyPath))

_NBS_RelayStates() {
	for Row in [["relay_not_installed", 1, 0], ["running", 0, 1], ["not_applicable", 0, 0]] {
		Rig := _NBF_Rig()
		try {
			Rig.Launch()
			Rig.Answer(Row[1])
			AssertEqual(Row[2], Rig.Logged("the local relay is not installed: pulls are refused.", "WARNING"), Row[1])
			AssertEqual(Row[3], Rig.Logged("Managed Ollama proxy sign-in relay: " . Row[1] . ".", "INFO"), Row[1])
			AssertEqual(1, Rig.Versions.Length, "the relay state never stops the start")
		} finally Rig.Close()
	}
}
Test("managed session: the relay state of the proxy is logged at its own level", _NBS_RelayStates)

_NBS_ReadyRecordRefusals() {
	; Each field of the runtime's record that would make another process ready.
	Rows := [["accepted", false], ["accepted", "1"], ["ready", "1"], ["cancelled", true], ["cancelled", ""], ["cancelled", "0"],
		["terminal", true], ["terminal", "0"], ["target", 0]]
	for Name in ["origin", "runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256"]
		Rows.Push(["target." . Name, "foreign"])
	for Row in Rows {
		Rig := _NBF_Rig()
		try {
			Rig.Launch()
			Rig.Runtime.Record["ready"] := true
			AssertTrue(Rig.Flow.RuntimeIdentityReady(), "the unchanged record is ready")
			if InStr(Row[1], "target.")
				Rig.Runtime.Record["target"][SubStr(Row[1], 8)] := Row[2]
			else
				Rig.Runtime.Record[Row[1]] := Row[2]
			AssertEqual(false, Rig.Flow.RuntimeIdentityReady(), "record " . A_Index . " " . Row[1])
			AssertEqual(false, Rig.Runtime.Starts[1]["ready"].Call(Rig.Runtime.Starts[1]["target"].Clone(),
				Map("ready_file_identity", "x")), "its readiness is refused")
			AssertEqual(false, Rig.Flow.ServerReady)
			AssertEqual(0, Rig.Versions.Length)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		AssertEqual(false, Rig.Flow.RuntimeIdentityReady(), "a flow that started nothing")
		Rig.Launch()
		Rig.Runtime.Record["ready"] := true
		Foreign := Rig.Flow.Target.Clone()
		Foreign["ticket"] := "33333333333333333333333333333333"
		Rig.Runtime.Record["target"]["ticket"] := Foreign["ticket"]
		AssertEqual(false, Rig.Runtime.Starts[1]["ready"].Call(Foreign, Map("ready_file_identity", "x")),
			"a target the flow did not start, even one the record agrees with")
		AssertEqual(false, Rig.Runtime.Starts[1]["ready"].Call(0, Map("ready_file_identity", "x")), "no target")
		Rig.Runtime.Record["target"]["ticket"] := Rig.Flow.Target["ticket"]
		Rig.Runtime.Identity := false
		AssertEqual(false, Rig.Flow.RuntimeIdentityReady(), "a dead process")
		Rig.Runtime.Identity := true
		Rig.Runtime.Owned := false
		AssertEqual(false, Rig.Flow.RuntimeIdentityReady(), "a runtime nobody owns")
		Rig.Runtime.Record := 0
		Rig.Runtime.Owned := true
		AssertEqual(false, Rig.Flow.RuntimeIdentityReady(), "a retired record")
	} finally Rig.Close()
}
Test("managed session: a runtime record that differs in one field is not ready", _NBS_ReadyRecordRefusals)

_NBS_ReadyWithdrawn() {
	for Stage in ["ready", "version", "models"] {
		Rig := _NBF_Rig("qwen3:0.6b")
		try {
			Rig.Launch()
			if Stage != "ready"
				Rig.Answer()
			if Stage == "models"
				Rig.Version()
			Rig.CurrentValue := false
			Stage == "ready" ? Rig.Answer() : Stage == "version" ? Rig.Version() : Rig.Tags("qwen3:0.6b")
			AssertTrue(Rig.Flow.Cancelled, "a source withdrawn before the " . Stage . " answer ends the flow")
			AssertEqual(1, Rig.Runtime.Stops, "and stops the runtime it started")
			AssertEqual(0, Rig.Ready)
			AssertEqual(0, Rig.Failures.Length)
		} finally Rig.Close()
	}
}
Test("managed session: an answer to a withdrawn source stops the runtime", _NBS_ReadyWithdrawn)

_NBS_VersionReceipts() {
	Rig := _NBF_Rig()
	try {
		Rig.Launch(), Rig.Answer()
		AssertEqual(false, Rig.Version("0.24.1"))
		Rig.AssertFailed("configured_version", "ollama.runtime_repair_failed", "another version")
		AssertEqual(1, Rig.Runtime.Stops)
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.Launch(), Rig.Answer()
		AssertEqual(false, Rig.Versions[1].Call(Map("ok", false, "status", 0, "body", "")))
		Rig.AssertFailed("version_receipt", "ollama.runtime_repair_failed", "no version")
	} finally Rig.Close()
}
Test("managed session: a version that is absent or not the pinned one fails", _NBS_VersionReceipts)

_NBS_ModelReceipts() {
	for Receipt in [0, Map("ok", false, "names", Map()), Map("ok", "1", "names", Map()), Map("names", Map()), Map("ok", true),
			Map("ok", true, "names", ["qwen3:0.6b"])] {
		Rig := _NBF_Rig("qwen3:0.6b")
		try {
			Rig.Launch(), Rig.Answer(), Rig.Version()
			AssertEqual(1, Rig.Models.Length)
			AssertEqual(false, Rig.Models[1].Call(Receipt))
			Rig.AssertFailed("models_receipt", "ollama.runtime_repair_failed", "model receipt " . A_Index)
			AssertEqual(0, Rig.Pulls.Length)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig("qwen3:0.6b")
	try {
		Rig.MakeReady()
		AssertEqual(1, Rig.Ready, "an installed model needs no download")
		AssertEqual(0, Rig.Pulls.Length)
		AssertEqual(1, Rig.Consents.Length, "nor its consent")
	} finally Rig.Close()
}
Test("managed session: only an exact model list decides whether to download", _NBS_ModelReceipts)





; ===================================
; ===================================
; ======= 2/ First model pull =======
; ===================================
; ===================================

_NBS_ToPull(Rig) {
	Rig.Launch(), Rig.Answer(), Rig.Version()
	Rig.Now := 5000
	return Rig.Tags("another:1b")
}

_NBS_FirstPull(Rig) {
	AssertEqual(true, _NBS_ToPull(Rig))
	AssertEqual("model:qwen3:0.6b", Rig.Consents[2], "the question names the model")
	AssertEqual(1, Rig.Pulls.Length)
	AssertEqual("qwen3:0.6b", Rig.Pulls[1]["model"])
	AssertEqual("http://127.0.0.1:23456", Rig.Pulls[1]["target"]["origin"])
	AssertTrue(Rig.Pulls[1]["target"] != Rig.Flow.Target, "the pull receives its own copy of the target")
	AssertEqual(0, Rig.Ready)
	Rig.Pulls[1]["done"].Call(0, "success")
	AssertEqual(2, Rig.Models.Length, "a finished pull is checked against a fresh list")
	AssertEqual(true, Rig.Tags("qwen3:0.6b"))
	AssertEqual(1, Rig.Ready)
}
Test("managed session: the first model is pulled, then checked in a fresh list", _NBF_With.Bind(_NBS_FirstPull, "qwen3:0.6b"))

_NBS_PullStillMissing(Rig) {
	_NBS_ToPull(Rig)
	Rig.Pulls[1]["done"].Call(0, "success")
	AssertEqual(false, Rig.Tags("another:1b"))
	Rig.AssertFailed("model_missing_after_pull", "ollama.runtime_repair_failed", "a pull that installed nothing")
	AssertEqual(1, Rig.Pulls.Length, "it is not pulled forever")
}
Test("managed session: a pull that installed nothing fails", _NBF_With.Bind(_NBS_PullStillMissing, "qwen3:0.6b"))

_NBS_PullDeclined(Rig) {
	Rig.Decline := "model"
	_NBS_ToPull(Rig)
	AssertEqual(0, Rig.Pulls.Length)
	Rig.AssertDeclined("a declined model")
	AssertEqual(1, Rig.Runtime.Stops)
}
Test("managed session: a declined model stops the runtime started for it", _NBF_With.Bind(_NBS_PullDeclined, "qwen3:0.6b"))

_NBS_PullEnds() {
	ErrorLine := "pulling manifest`nError: "
	Named := (Key) => StrReplace(t(Key), "%s", "qwen3:0.6b")
	for Row in [[1, "", "model_pull;", t("ollama.runtime_repair_failed"), "ERROR"],
			["0", "", "model_pull;", t("ollama.runtime_repair_failed"), "ERROR"],
			[1, ErrorLine . "connection reset`n", "model_pull_connection;", t("ollama.runtime_repair_failed"), "ERROR"],
			[1, ErrorLine . "no space left on device`n", "model_pull_no_space;", Named.Call("ollama.pull_error.disk_full"), "ERROR"],
			[1, ErrorLine . "no such host`n", "model_pull_dns;", Named.Call("ollama.pull_error.offline"), "INFO"],
			[3, "", "model_pull_proxy_login;", t("network.failure.proxy_windows_login"), "ERROR"],
			[3, "Managed model pull refused: proxy_relay sign_in_rejected", "model_pull_proxy_login;",
				t("network.relay.sign_in_rejected"), "ERROR"]] {
		Rig := _NBF_Rig("qwen3:0.6b")
		try {
			_NBS_ToPull(Rig)
			AssertEqual(false, Rig.Pulls[1]["done"].Call(Row[1], Row[2]))
			AssertEqual(1, Rig.Logged("Managed bootstrap failed at " . Row[3], Row[5]), "pull end " . A_Index . " at " . Row[3])
			AssertEqual(1, Rig.Failures.Length)
			AssertEqual(Row[4], Rig.Failures[1], "pull end " . A_Index . " shows its cause")
			AssertEqual(1, Rig.Pulls.Length, "it is not pulled again")
			AssertEqual(1, Rig.Models.Length, "nor looked for")
		} finally Rig.Close()
	}
	; A source withdrawn while the model downloads.
	Rig := _NBF_Rig("qwen3:0.6b")
	try {
		_NBS_ToPull(Rig)
		Rig.CurrentValue := false
		Rig.Pulls[1]["done"].Call(0, "")
		AssertTrue(Rig.Flow.Cancelled)
		AssertEqual(1, Rig.Models.Length)
		AssertEqual(0, Rig.Failures.Length)
	} finally Rig.Close()
}
Test("managed session: each failed first pull names its class, words and level", _NBS_PullEnds)

_NBS_DigestRetry(Rig) {
	Output := "Error: digest mismatch, file must be downloaded again`n"
	_NBS_ToPull(Rig)
	AssertEqual(true, Rig.Pulls[1]["done"].Call(1, Output), "a corrupt layer is pulled again")
	AssertEqual(2, Rig.Pulls.Length)
	AssertEqual("qwen3:0.6b", Rig.Pulls[2]["model"])
	AssertEqual(1, Rig.Logged("The model pull failed its digest check;", "WARNING"))
	AssertEqual(false, Rig.Pulls[2]["done"].Call(1, Output))
	AssertEqual(2, Rig.Pulls.Length, "once")
	AssertEqual(1, Rig.Logged("failed at model_pull_digest_mismatch;", "ERROR"))
	AssertEqual(StrReplace(t("ollama.digest_mismatch"), "%s", "qwen3:0.6b"), Rig.Failures[1])
}
Test("managed session: a corrupt first pull is tried once more", _NBF_With.Bind(_NBS_DigestRetry, "qwen3:0.6b"))





; =====================================
; =====================================
; ======= 3/ Poll and deadlines =======
; =====================================
; =====================================

_NBS_TickObserves(Rig) {
	Rig.Flow.Begin()
	Rig.Flow._Tick()
	AssertEqual(0, Rig.Runtime.Observes, "nothing to observe before a start")
	Rig.Finish(Rig.Published())
	AssertTrue(IsObject(Rig.Flow.Timer))
	SetTimer(Rig.Flow.Timer, 0)
	Rig.Flow._Tick()
	AssertEqual(1, Rig.Runtime.Observes, "a started server is watched until it answers")
	Rig.Answer()
	Rig.Flow._Tick()
	AssertEqual(1, Rig.Runtime.Observes, "an answered one is not")
	Rig.Version()
	SetTimer(Rig.Flow.Timer, 0)
	Rig.Now += 100000
	AssertEqual(true, Rig.Flow._Tick(), "a ready runtime outlives the install budget")
	AssertEqual(1, Rig.Runtime.Observes)
	AssertEqual(0, Rig.Runtime.Stops)
}
Test("managed session: the poll watches the server until it answers", _NBF_With.Bind(_NBS_TickObserves))

_NBS_InstallDeadline() {
	; The budget runs from the inspection at 1000 for 9000 ms; a clock that went back is over too.
	for Row in [[9999, false], [10000, true], [10001, true], [1000, false], [999, true]] {
		Rig := _NBF_Rig()
		try {
			Rig.Launch()
			Rig.Now := Row[1]
			Rig.Flow._Tick()
			AssertEqual(Row[2], Rig.Flow.Failed, "clock " . Row[1])
			if Row[2] {
				Rig.AssertFailed("bootstrap_timeout", "ollama.runtime_repair_failed", "clock " . Row[1])
				AssertEqual(1, Rig.Runtime.Stops)
			}
		} finally Rig.Close()
	}
	; The pull starts at 5000 and owns 50000 ms from then on.
	for Row in [[54999, false], [55000, true], [5000, false], [4999, true]] {
		Rig := _NBF_Rig("qwen3:0.6b")
		try {
			_NBS_ToPull(Rig)
			Rig.Now := Row[1]
			Rig.Flow._Tick()
			AssertEqual(Row[2], Rig.Flow.Failed, "pull clock " . Row[1])
			if Row[2]
				Rig.AssertFailed("model_pull_timeout", "ollama.runtime_repair_failed", "pull clock " . Row[1])
		} finally Rig.Close()
	}
}
Test("managed session: the install and the first pull end at their own deadlines", _NBS_InstallDeadline)

_NBS_TickAfterEnd(Rig) {
	Rig.Launch()
	Rig.Runtime.StopAnswer := false
	AssertEqual(false, Rig.Flow.Cancel(), "a runtime that has not stopped blocks the end")
	AssertEqual(1, Rig.Runtime.Stops)
	AssertEqual(false, Rig.Flow.CanReplace())
	AssertEqual(false, Rig.Flow._Tick())
	AssertEqual(2, Rig.Runtime.Stops, "each poll asks it to stop again")
	Rig.Runtime.StopAnswer := true
	AssertEqual(true, Rig.Flow._Tick(), "the poll settles the retained runtime")
	AssertEqual(0, Rig.Flow.Timer, "and releases itself")
	AssertEqual(true, Rig.Flow.CanReplace())
}
Test("managed session: the poll settles a runtime that stopped late", _NBF_With.Bind(_NBS_TickAfterEnd))

_NBS_TickWithdrawn(Rig) {
	Rig.Launch()
	Rig.CurrentValue := false
	Rig.Flow._Tick()
	Rig.AssertDeclined("a poll of a withdrawn source")
	AssertEqual(1, Rig.Runtime.Stops)
}
Test("managed session: the poll stops the runtime of a withdrawn source", _NBF_With.Bind(_NBS_TickWithdrawn))

_NBS_ForeignEpoch() {
	global _LLM_Deps_Epoch, _LLM_Deps_State, _LLM_Deps_Checking
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		_LLM_Deps_Epoch += 1
		_LLM_Deps_State := "checking elsewhere", _LLM_Deps_Checking := true
		Rig.Flow._Tick()
		AssertTrue(Rig.Flow.Cancelled, "a newer check replaces this install")
		AssertEqual("checking elsewhere", _LLM_Deps_State, "whose state it leaves alone")
		AssertEqual(true, _LLM_Deps_Checking)
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		_LLM_Deps_Epoch += 1
		Rig.Flow._Tick()
		AssertTrue(Rig.Flow.Ready, "a ready runtime outlives a later check")
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		_LLM_Deps_Epoch += 1
		AssertEqual(false, Rig.Flow._Fail("late"))
		AssertTrue(Rig.Flow.Cancelled)
		AssertFalse(Rig.Flow.Failed, "a failure of a replaced install is not published")
		AssertEqual(0, Rig.Failures.Length)
	} finally Rig.Close()
}
Test("managed session: a newer check ends an install and spares a ready runtime", _NBS_ForeignEpoch)

_NBS_Suspended() {
	Previous := A_IsSuspended
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		AssertEqual(true, Rig.Flow._Current())
		Suspend(true)
		AssertEqual(false, Rig.Flow._Current(), "a paused application is not current")
		AssertEqual(false, Rig.Flow._Fail("paused"))
		AssertFalse(Rig.Flow.Failed, "a failure while paused is not published")
		AssertTrue(Rig.Flow.Cancelled)
		AssertEqual(0, Rig.Failures.Length)
	} finally {
		Suspend(Previous)
		Rig.Close()
	}
}
Test("managed session: a pause withdraws an install without a failure", _NBS_Suspended)

_NBS_ServerExit() {
	Rig := _NBF_Rig()
	try {
		AssertEqual(false, Rig.Flow._ServerExited(1, Map()), "an exit before any start")
		Rig.Launch()
		Exit := Rig.Runtime.Starts[1]["exit"], Target := Rig.Runtime.Starts[1]["target"]
		AssertEqual(false, Exit.Call(1, 0), "an exit of nothing")
		for Name in ["origin", "runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256"]
			for Value in ["foreign", 0] {
				Foreign := Target.Clone()
				Foreign[Name] := Value
				AssertEqual(false, Exit.Call(1, Foreign))
				AssertFalse(Rig.Flow.Cancelled, "the exit of another server by " . Name . " ends nothing")
			}
		AssertEqual(false, Exit.Call(1, Target.Clone()))
		Rig.AssertFailed("runtime_exit", "ollama.runtime_repair_failed", "its own server's exit")
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		Rig.CurrentValue := false
		AssertEqual(false, Rig.Runtime.Starts[1]["exit"].Call(0, Rig.Runtime.Starts[1]["target"].Clone()))
		AssertTrue(Rig.Flow.Cancelled)
		AssertEqual(0, Rig.Failures.Length, "a server that ends with its source is no failure")
	} finally Rig.Close()
}
Test("managed session: only the exit of its own server fails the flow", _NBS_ServerExit)





; =============================
; =============================
; ======= 4/ Menu pulls =======
; =============================
; =============================

_NBS_MenuPull(Rig) {
	Rig.MakeReady()
	Done := 0
	AssertEqual(true, Rig.Flow.PullModel("qwen3:0.6b", (*) => Done += 1))
	AssertEqual("model:qwen3:0.6b", Rig.Consents[2])
	AssertEqual("qwen3:0.6b", Rig.Pulls[1]["model"])
	AssertTrue(Rig.Pulls[1]["target"] != Rig.Flow.Target)
	AssertEqual(1, Rig.Logged("Starting bounded managed menu model download.", "TRACE"))
	AssertEqual(1, Rig.Logged("Managed menu model download shown in the progress window: no.", "INFO"))
	AssertEqual(false, Rig.Flow.PullModel("another:1b"), "one menu pull at a time")
	Rig.Pulls[1]["done"].Call(0, "success")
	AssertEqual(0, Done, "the end of the pull is not yet an installed model")
	AssertEqual(true, Rig.Tags("qwen3:0.6b"))
	AssertEqual(1, Done)
	AssertEqual(0, Rig.Flow.MenuPull)
	AssertEqual(1, Rig.Logged("Managed menu model download settled logically;", "DONE"))
	AssertEqual(true, Rig.Flow.Ready)
	AssertEqual(1, Rig.Ready, "the bootstrap's own callback is not replayed")
	AssertEqual(true, Rig.Flow.PullModel("another:1b"), "the next one may start")
}
Test("managed session: a menu pull ends once its model is listed", _NBF_With.Bind(_NBS_MenuPull))

_NBS_MenuRefusals() {
	for Row in [["before readiness", (Rig) => Rig.Launch()], ["a withdrawn source", (Rig) => (Rig.MakeReady(), Rig.CurrentValue := false)],
			["a dead server", (Rig) => (Rig.MakeReady(), Rig.Runtime.Identity := false)],
			["a running native pull", (Rig) => (Rig.MakeReady(), Rig.Flow.PullTask := Map("task", 0, "building", false))]] {
		Rig := _NBF_Rig()
		try {
			Row[2].Call(Rig)
			Consents := Rig.Consents.Length
			AssertEqual(false, Rig.Flow.PullModel("qwen3:0.6b"), Row[1])
			AssertEqual(Consents, Rig.Consents.Length, Row[1] . " asks nothing")
			AssertEqual(0, Rig.Pulls.Length)
			AssertEqual(0, Rig.Flow.MenuPull, Row[1] . " claims nothing")
		} finally Rig.Close()
	}
	for Tag in ["", "-rf", "a b", 'a"b'] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			AssertEqual(false, Rig.Flow.PullModel(Tag), "tag " . A_Index)
			AssertEqual(0, Rig.Flow.MenuPull)
			AssertEqual(1, Rig.Consents.Length)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		Rig.Decline := "model"
		AssertEqual(false, Rig.Flow.PullModel("qwen3:0.6b"))
		AssertEqual(0, Rig.Flow.MenuPull, "a declined pull leaves the menu free")
		AssertTrue(Rig.Flow.Ready, "and the runtime running")
		AssertEqual(0, Rig.Pulls.Length)
		Rig.Decline := ""
		AssertEqual(true, Rig.Flow.PullModel("qwen3:0.6b", 0, 0, true), "a repair")
		AssertEqual(2, Rig.Consents.Length, "asks nothing")
	} finally Rig.Close()
}
Test("managed session: a menu pull needs the ready runtime, a tag and a consent", _NBS_MenuRefusals)

_NBS_MenuSource() {
	; The caller's own source ends its pull alone, not the runtime.
	for Answer in [false, "1", "throw"] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			State := {Answer: true, Done: 0}
			Current := () => State.Answer == "throw" ? _NFS_Throw("caller gone") : State.Answer
			AssertEqual(true, Rig.Flow.PullModel("qwen3:0.6b", (*) => State.Done += 1, Current))
			State.Answer := Answer
			AssertEqual(false, Rig.Pulls[1]["done"].Call(0, ""), "caller answer " . A_Index)
			AssertEqual(0, Rig.Flow.MenuPull)
			AssertEqual(0, State.Done)
			AssertEqual(0, Rig.Models.Length, "no list is asked for it")
			AssertTrue(Rig.Flow.Ready, "the runtime is not the caller's to stop")
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		AssertEqual(false, Rig.Flow.PullModel("qwen3:0.6b", 0, (*) => false), "a caller already gone")
		AssertEqual(1, Rig.Consents.Length)
		AssertEqual(0, Rig.Flow.MenuPull)
	} finally Rig.Close()
}
Test("managed session: a menu pull ends with its caller and spares the runtime", _NBS_MenuSource)

_NBS_MenuDeadline() {
	for Row in [[50999, false], [51000, true], [1000, false], [999, true]] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			Rig.Flow.PullModel("qwen3:0.6b")
			Rig.Now := Row[1]
			Rig.Flow._Tick()
			AssertEqual(Row[2], Rig.Flow.Cancelled, "menu clock " . Row[1])
			AssertEqual(Row[2] ? 1 : 0, Rig.Runtime.Stops)
			AssertEqual(Row[2] ? 1 : 0, Rig.Logged("Managed menu model download failed (ollama.runtime_repair_failed);", "ERROR"))
			AssertEqual(0, Rig.Failures.Length, "the finished bootstrap reports no failure")
		} finally Rig.Close()
	}
}
Test("managed session: a menu pull ends at its captured deadline", _NBS_MenuDeadline)

_NBS_MenuEnds() {
	ErrorLine := "Error: "
	for Row in [[1, "", "ollama.runtime_repair_failed", "ERROR", ""], ["0", "", "ollama.runtime_repair_failed", "ERROR", ""],
			[1, ErrorLine . "connection reset", "ollama.runtime_repair_failed", "ERROR", "connection"],
			[1, ErrorLine . "no space left", "ollama.pull_error.disk_full", "ERROR", "no_space"],
			[1, ErrorLine . "no such host", "ollama.pull_error.offline", "INFO", "dns"],
			[3, "", "network.failure.proxy_windows_login", "ERROR", 0],
			[3, "Managed model pull refused: proxy_relay sign_in_rejected", "network.relay.sign_in_rejected", "ERROR", 0]] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			Done := 0
			Rig.Flow.PullModel("qwen3:0.6b", (*) => Done += 1)
			AssertEqual(false, Rig.Pulls[1]["done"].Call(Row[1], Row[2]))
			AssertEqual(1, Rig.Logged("Managed menu model download failed (" . Row[3] . ");", Row[4]), "menu end " . A_Index)
			if Row[5] is String
				AssertEqual(1, Rig.Logged("exited " . Row[1] . " (class '" . Row[5] . "').", Row[4]), "menu class " . A_Index)
			AssertEqual(0, Done)
			AssertEqual(1, Rig.Pulls.Length)
			AssertTrue(Rig.Flow.Cancelled)
			AssertEqual(1, Rig.Runtime.Stops)
		} finally Rig.Close()
	}
	for Receipt in [0, Map("ok", false, "names", Map()), Map("ok", true), Map("ok", true, "names", Map())] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			Done := 0
			Rig.Flow.PullModel("qwen3:0.6b", (*) => Done += 1)
			Rig.Pulls[1]["done"].Call(0, "")
			AssertEqual(false, Rig.Models[1].Call(Receipt), "menu list " . A_Index)
			AssertEqual(0, Done)
			AssertTrue(Rig.Flow.Cancelled)
		} finally Rig.Close()
	}
}
Test("managed session: each failed menu pull names its words and level", _NBS_MenuEnds)

_NBS_MenuDispatchAnswers() {
	for Answer in [false, "1", 2] {
		Rig := _NBF_Rig()
		try {
			Rig.MakeReady()
			Rig.PullAnswer := Answer
			AssertEqual(false, Rig.Flow.PullModel("qwen3:0.6b"), "dispatch answer " . A_Index)
			AssertEqual(0, Rig.Flow.MenuPull)
			AssertTrue(Rig.Flow.Cancelled)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		Rig.Port["pull"] := (*) => _NFS_Throw("spawn refused")
		Err := _NFP_Caught(() => Rig.Flow.PullModel("qwen3:0.6b"), "a throwing dispatch")
		AssertEqual("spawn refused", Err.Message, "the caller sees why")
		AssertEqual(0, Rig.Flow.MenuPull)
		AssertTrue(Rig.Flow.Cancelled)
	} finally Rig.Close()
}
Test("managed session: a refused menu dispatch ends the operation", _NBS_MenuDispatchAnswers)

_NBS_MenuDigest(Rig) {
	Output := "Error: digest mismatch`n"
	Rig.MakeReady()
	Rig.Flow.PullModel("qwen3:0.6b")
	AssertEqual(true, Rig.Pulls[1]["done"].Call(1, Output))
	AssertEqual("qwen3:0.6b", Rig.Pulls[2]["model"])
	AssertEqual(1, Rig.Logged("The model pull failed its digest check;", "WARNING"))
	AssertEqual(false, Rig.Pulls[2]["done"].Call(1, Output))
	AssertEqual(2, Rig.Pulls.Length)
	AssertEqual(1, Rig.Logged("Managed menu model download failed (ollama.digest_mismatch);", "ERROR"))
}
Test("managed session: a corrupt menu pull is tried once more", _NBF_With.Bind(_NBS_MenuDigest))





; ===================================
; ===================================
; ======= 5/ Earlier versions =======
; ===================================
; ===================================

_NBS_RetireRequest(Rig) {
	Rig.Leaves := ["0.23.0-windows-amd64-a", "0.22.0-windows-amd64-b"]
	Rig.MakeReady()
	AssertEqual("inspect retire_versions", Rig.Actions())
	Run := Rig.Files.Last()
	_NBF_AssertTicket(Run["request"]["TicketId"])
	_NFP_AssertMap(Map("ManagedRoot", "C:\managed", "CataloguePath", "C:\catalogue.json", "CatalogueSha256", _NBF_DIGEST,
		"AssetId", "windows-amd64", "TicketId", Run["request"]["TicketId"]), Run["request"], "retirement request")
	AssertEqual(1, Rig.Logged("Removing 2 earlier Ollama runtime version(s)", "START"))
	for Name in ["authorize", "is_current"]
		AssertEqual(true, Run["authority"][Name].Call("retire_versions", Run["request"]))
	AssertEqual(1, Rig.Ready, "the runtime is ready before anything is removed")
	AssertEqual(true, Rig.Finish(Map("ok", true, "removed", ["a", "b"])))
	AssertEqual(1, Rig.Logged("Removed 2 earlier Ollama runtime version(s).", "SUCCESS"))
}
Test("managed session: a ready runtime removes the versions before it", _NBF_With.Bind(_NBS_RetireRequest))

_NBS_RetireReceipts() {
	for Row in [[Map("ok", false, "removed", ["a"], "error", "leaf busy"), 0, 1, "leaf busy"],
			[Map("ok", true, "removed", ["a"], "error", "late exit"), 1, 1, "late exit"],
			[Map("ok", true, "removed", [], "error", "text exit"), "0", 0, "text exit"],
			[Map("ok", "1", "removed", 3), 0, 0, "no receipt"], [0, 0, 0, "no receipt"], [Map("ok", false), 0, 0, "no receipt"]] {
		Rig := _NBF_Rig()
		try {
			Rig.Leaves := ["old"]
			Rig.MakeReady()
			AssertEqual(false, Rig.Finish(Row[1], Row[2]))
			AssertEqual(1, Rig.Logged("kept after removing " . Row[3] . "; the next start retries: " . Row[4] . ".", "ERROR"),
				"retirement receipt " . A_Index)
			AssertTrue(Rig.Flow.Ready, "a kept version does not stop the runtime")
			AssertEqual(0, Rig.Failures.Length)
		} finally Rig.Close()
	}
}
Test("managed session: a version that could not be removed is logged with its reason", _NBS_RetireReceipts)

_NBS_RetireSkipped() {
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		AssertEqual(false, Rig.Flow._RetireEarlierVersions(), "nothing older, nothing to do")
		AssertEqual("inspect", Rig.Actions())
		Rig.Leaves := ["old"]
		Rig.Files.Owned := true
		AssertEqual(false, Rig.Flow._RetireEarlierVersions())
		AssertEqual(1, Rig.Logged("1 earlier Ollama runtime version(s) kept: the file helper is busy;", "WARNING"))
		AssertEqual("inspect", Rig.Actions())
		Rig.Files.Owned := false
		for Answer in [false, "1"] {
			Rig.Files.Admit := Answer
			AssertEqual(false, Rig.Flow._RetireEarlierVersions())
			AssertEqual(A_Index, Rig.Logged("the helper refused the dispatch; the next start retries.", "ERROR"))
		}
		Rig.Files.Admit := true
		AssertEqual(true, Rig.Flow._RetireEarlierVersions())
		Rig.Files.Owned := false
		Rig.Files.DefineProp("Run", {Call: (*) => _NFS_Throw("helper gone")})
		AssertEqual(false, Rig.Flow._RetireEarlierVersions(), "a throwing helper is a refused one")
		AssertEqual(3, Rig.Logged("the helper refused the dispatch; the next start retries.", "ERROR"))
		Rig.Port["version_leaves"] := (*) => _NFS_Throw("folder unreadable")
		AssertEqual(false, Rig.Flow._RetireEarlierVersions())
		AssertEqual(1, Rig.Logged("could not be listed; the next start retries: folder unreadable.", "ERROR"))
		Rig.Port.Delete("version_leaves")
		AssertEqual(0, Rig.Flow._EarlierVersionLeaves().Length, "a port that lists nothing has nothing older")
		AssertTrue(Rig.Flow.Ready)
	} finally Rig.Close()
}
Test("managed session: a retirement that cannot run waits for the next start", _NBS_RetireSkipped)

_NBS_LeafListing(Rig) {
	Rig.Launch()
	Root := A_Temp . "\ergopti-leaves-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount
	Port := Rig.Flow.Port
	try {
		for Name in ["current", "older", "oldest"]
			DirCreate(Root . "\" . Name)
		FileAppend("x", Root . "\stray.txt")
		Rig.Flow.Target["version_path"] := Root . "\current"
		Rig.Flow.Port := 0
		Found := Map()
		for Name in Rig.Flow._EarlierVersionLeaves()
			Found[Name] := true
		AssertEqual(3, Found.Count, "every leaf but the running one")
		AssertTrue(Found.Has("older") && Found.Has("oldest") && Found.Has("stray.txt"))
	} finally {
		Rig.Flow.Port := Port
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
Test("managed session: the versions folder is listed without the running one", _NBF_With.Bind(_NBS_LeafListing))
