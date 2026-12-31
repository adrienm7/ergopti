; tests/unit/ai/servers/test_ollama_managed_session.ahk

; ==============================================================================
; MODULE: Managed Ollama Session Tests
; DESCRIPTION:
; Follows the managed Ollama runtime from its start to its end: the readiness it
; accepts, the version and model answers, the poll and its deadlines, and the
; retirement of earlier versions.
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





; =====================================
; =====================================
; ======= 2/ Poll and deadlines =======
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
	Rig := _NBF_Rig("qwen3:0.6b")
	try {
		Rig.Now := 1
		Rig.Launch(), Rig.Answer(), Rig.Version(), Rig.Tags("another:1b")
		AssertEqual(1, Rig.Pulls.Length)
		Rig.Flow._Tick()
		AssertEqual(false, Rig.Flow.Failed, "a pull begun at the first instant of the clock is not late")
	} finally Rig.Close()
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





; ===================================
; ===================================
; ======= 3/ Earlier versions =======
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
	Root := A_Temp . "\managed-leaves-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount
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
