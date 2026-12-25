; tests/unit/ai/servers/test_ollama_managed_model_pulls.ahk

; ==============================================================================
; MODULE: Managed Ollama Model Pull Tests
; DESCRIPTION:
; Follows the first model pull of an install and the pulls a menu starts on the
; ready runtime: who may start one, how each ends, and what its failure says.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ First model pull =======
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





; =============================
; =============================
; ======= 2/ Menu pulls =======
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
