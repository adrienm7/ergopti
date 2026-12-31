; tests/unit/ai/servers/test_ollama_managed_progress.ahk

; ==============================================================================
; MODULE: Managed Ollama Progress Tests
; DESCRIPTION:
; Reads the output of a running download or pull: its percentage, the class of its
; failure and the refusal of its proxy, and polls it until it ends.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Percentages =======
; ==============================
; ==============================

_NBW_PercentTexts() {
	for Row in [["", ""], [0, ""], [45, ""], [Map(), ""], ["none", ""], ["0%", 0], ["100%", 100], ["101%", ""], ["7% 101%", 7], ["1000%", ""],
			["7%8%", 8], ["10% 20%", 20], ["1.5%", ""], ["12 %", ""], ["99% 3%", 3]]
		AssertEqual(Row[2], LLM_OllamaPullPercent(Row[1]), "pull text " . A_Index)
	Line := (Bytes, Total) => '{"phase":"transfer","bytes":' . Bytes . ',"total":' . Total . "}"
	for Row in [["", ""], [0, ""], [Map(), ""], [Line(0, 1000), 0], [Line(9, 1000), 0], [Line(10, 1000), 1], [Line(989, 1000), 98], [Line(990, 1000), 99],
			[Line(1000, 1000), 99], [Line(1, 1), 99], [Line(1, 3), 33], [Line(500, 1000) . Line(100, 1000), 10], ['{"phase":"transfer"}', ""]]
		AssertEqual(Row[2], LLM_OllamaArchivePercent(Row[1]), "archive text " . A_Index)
	AssertEqual("A runtime download transfer line names no total.",
		_NFP_Caught(() => LLM_OllamaArchivePercent(Line(1, 0)), "a transfer without a total").Message)
}
Test("managed window: a percentage is read whole, last and never past its end", _NBW_PercentTexts)

/** Lengthens a JSON file with trailing spaces to an exact size. */
_NBW_PadTo(Path, Bytes) {
	Missing := Bytes - FileGetSize(Path)
	FileAppend(Format("{:" . Missing . "}", ""), Path, "UTF-8-RAW")
	AssertEqual(Bytes, FileGetSize(Path))
}

_NBW_ErrorLines() {
	for Row in [[0, ""], ["", ""], ["no closing line", ""], ["Error:", "other"], ["error: manifest", ""],
			["Error: manifest`nError: timeout", "timeout"], ["Error: odd`rmanifest", "other"], ["Error: odd`nmanifest", "other"],
			["manifest`nError: odd", "other"], ["Error: MANIFEST", "manifest"], ["Error:manifest`n", "manifest"], ["Error: broken tls`n", "certificate"], ["Error: manifest", "manifest"]]
		AssertEqual(Row[2], LLM_OllamaPullErrorClass(Row[1]), "error text " . A_Index)
	Refused := "Managed model pull refused: proxy_relay "
	for Row in [[0, "network.failure.proxy_windows_login"], ["", "network.failure.proxy_windows_login"],
			[Refused . "sign_in_unavailable", "network.relay.sign_in_unavailable"], [Refused . "unheard_of", "network.relay.failed"]]
		AssertEqual(Row[2], LLM_OllamaPullRefusalKey(Row[1]), "refusal " . A_Index)
	Path := A_Temp . "\managed-relay-contract-" . A_TickCount . ".json"
	try {
		FileAppend('{"refusals":{"own":"key.own","relay_unavailable":"key.none"}}', Path, "UTF-8-RAW")
		AssertEqual("key.own", LLM_OllamaPullRefusalKey(Refused . "own", Path))
		AssertEqual("key.none", LLM_OllamaPullRefusalKey(Refused . "other", Path))
		; The contract is read up to 8192 bytes.
		_NBW_PadTo(Path, 8192)
		AssertEqual("key.own", LLM_OllamaPullRefusalKey(Refused . "own", Path))
		_NBW_PadTo(Path, 8193)
		AssertThrows(() => LLM_OllamaPullRefusalKey(Refused . "own", Path), "a longer contract is refused")
	} finally
		if FileExist(Path)
			FileDelete(Path)
	for Tag in ["qwen3:0.6b", "_x", "9/a.b-c_d:e", ""]
		AssertEqual(Tag, LLM_ManagedModelTag(Tag))
	for Tag in ["-x", ".x", "a b", "a;b", "a`nb"] {
		Tried := Tag
		AssertEqual("Managed model admission requires a canonical literal Ollama tag.",
			_NFP_Caught(() => LLM_ManagedModelTag(Tried), "tag " . A_Index).Message)
	}
}
Test("managed window: a failed pull is read from its closing line alone", _NBW_ErrorLines)

_NBW_RelayManifest() {
	Path := A_Temp . "\managed-relay-manifest-" . A_TickCount . ".json"
	try {
		for Row in [['{"exe_sha256":"' . _NBF_DIGEST . '"}', ""], ["{}", "The bundled proxy relay manifest names no digest."],
				['{"exe_sha256":5}', "The bundled proxy relay manifest names no digest."],
				['{"exe_sha256":"' . StrUpper(_NBF_DIGEST) . '"}', "The bundled proxy relay manifest names no digest."],
				['{"exe_sha256":"' . _NBF_DIGEST . 'a"}', "The bundled proxy relay manifest names no digest."]] {
			FileAppend(Row[1], Path, "UTF-8-RAW")
			if Row[2] == ""
				AssertEqual(_NBF_DIGEST, LLM_OllamaProxyRelayDigest(Path))
			else
				AssertEqual(Row[2], _NFP_Caught(() => LLM_OllamaProxyRelayDigest(Path), "manifest " . A_Index).Message)
			FileDelete(Path)
		}
		; The manifest is read up to 4096 bytes.
		FileAppend('{"exe_sha256":"' . _NBF_DIGEST . '"}', Path, "UTF-8-RAW")
		_NBW_PadTo(Path, 4096)
		AssertEqual(_NBF_DIGEST, LLM_OllamaProxyRelayDigest(Path))
		_NBW_PadTo(Path, 4097)
		AssertEqual("The bundled proxy relay has no readable manifest.",
			_NFP_Caught(() => LLM_OllamaProxyRelayDigest(Path), "a longer manifest").Message)
	} finally
		if FileExist(Path)
			FileDelete(Path)
}
Test("managed window: the relay manifest names one exact digest", _NBW_RelayManifest)

_NBW_ArchivePoll(Rig, Native) {
	global _LLM_Deps_Epoch
	Flow := Rig.Flow, Polls := [], Previous := A_IsSuspended
	Flow.DefineProp("_RearmPercentPoll", {Call: (Self, Values*) => Polls.Push(Values)})
	Flow.UiShown := true
	Line := (Bytes) => '{"phase":"transfer","bytes":' . Bytes . ',"total":100}'
	; Tail, last told, shown, told next.
	for Row in [["", -1, "", -1], [Line(0), -1, "setProgress(0)`n", 0], [Line(5), 5, "", 5], [Line(6), 5, "setProgress(6)`n", 6],
			[Line(4), 5, "", 5]] {
		Rig.Files.Tail := Row[1]
		AssertEqual(true, Flow._PollArchivePercent("t1", Row[2]))
		AssertEqual(Row[3], Native.Shown(), "archive poll " . A_Index)
		AssertEqual(Row[4], Polls[A_Index][4])
	}
	Rig.Files.Tail := Line(50)
	try {
		Suspend(true)
		AssertEqual(true, Flow._PollArchivePercent("t1", 6), "a pause keeps reading")
		AssertEqual("", Native.Shown(), "and shows nothing")
	} finally Suspend(Previous)
	Flow.UiShown := false
	AssertEqual(true, Flow._PollArchivePercent("t1", 6))
	AssertEqual("", Native.Shown())
	Flow.UiShown := true
	Rig.Files.Tail := '{"phase":"transfer","bytes":1,"total":0}'
	AssertEqual(true, Flow._PollArchivePercent("t1", 6), "an unreadable line does not end the poll")
	AssertEqual(1, Rig.Logged("The runtime download's progress could not be read: A runtime download transfer line names no total.", "WARNING"))
	Count := Polls.Length
	Rig.Files.Tail := Line(50)
	for Name in ["Cancelled", "Failed"] {
		Flow.%Name% := true
		AssertEqual(false, Flow._PollArchivePercent("t1", 6), Name)
		Flow.%Name% := false
	}
	_LLM_Deps_Epoch += 1
	AssertEqual(false, Flow._PollArchivePercent("t1", 6), "a replaced flow")
	_LLM_Deps_Epoch -= 1
	Rig.Files.Tail := false
	AssertEqual(false, Flow._PollArchivePercent("t1", 6), "a helper that no longer runs")
	AssertEqual(Count, Polls.Length, "an ended poll is not armed again")
	AssertEqual("", Native.Shown())
}
Test("managed window: the archive's percentage only rises and stops with the download", _NBW_With.Bind(_NBW_ArchivePoll))

_NBW_PullPolls(Rig, Native) {
	global LLM_PULL_PERCENT_LISTENER, _LLM_Deps_Epoch
	Flow := Rig.Flow, Polls := [], Told := [], Reads := [], Previous := A_IsSuspended
	State := {Tail: ""}
	Task := {outputTail: (Self, MaxBytes) => (Reads.Push(MaxBytes), State.Tail == "throw" ? _NFS_Throw("capture gone") : State.Tail)}
	PullOwner := Map("task", Task), Operation := Map("tag", "qwen3:0.6b", "window", true)
	Flow.DefineProp("_RearmPercentPoll", {Call: (Self, Values*) => Polls.Push(Values)})
	Flow.PullTask := PullOwner, Flow.MenuPull := Operation, Flow.UiShown := true
	LLM_PULL_PERCENT_LISTENER := (Tag, Percent) => Told.Push(Tag . "=" . Percent)
	Rows := [["pulling manifest", -1, "", -1], ["0%", -1, 0, 0], ["7%", 7, "", 7], ["8%", 7, 8, 8], ["3%", 8, "", 8]]
	for Row in Rows {
		State.Tail := Row[1]
		AssertEqual(true, Flow._PollBootstrapPullPercent(PullOwner, Row[2]))
		AssertEqual(Row[3] == "" ? "" : "setProgress(" . Row[3] . ")`n", Native.Shown(), "first pull poll " . A_Index)
		_NFP_AssertList([TimingsGet("llm", "pull_progress_poll_ms"), "_PollBootstrapPullPercent", PullOwner, Row[4]], Polls[Polls.Length], "first pull rearm")
		Before := Told.Length
		AssertEqual(true, Flow._PollMenuPullPercent(Operation, PullOwner, Row[2]))
		AssertEqual(Row[3] == "" ? "" : "setProgress(" . Row[3] . ")`n", Native.Shown(), "menu poll " . A_Index)
		AssertEqual(Before + (Row[3] == "" ? 0 : 1), Told.Length)
		if Row[3] != ""
			AssertEqual("qwen3:0.6b=" . Row[3], Told[Told.Length])
		_NFP_AssertList([TimingsGet("llm", "pull_progress_poll_ms"), "_PollMenuPullPercent", Operation, PullOwner, Row[4]], Polls[Polls.Length], "menu rearm")
	}
	AssertEqual(4096, Reads[1])
	State.Tail := "50%"
	try {
		Suspend(true)
		Before := Told.Length
		AssertEqual(true, Flow._PollBootstrapPullPercent(PullOwner, 1))
		AssertEqual(true, Flow._PollMenuPullPercent(Operation, PullOwner, 1))
		AssertEqual("", Native.Shown(), "a pause shows nothing")
		AssertEqual(Before, Told.Length)
	} finally Suspend(Previous)
	Operation["window"] := false
	Flow._PollMenuPullPercent(Operation, PullOwner, 1)
	AssertEqual("", Native.Shown(), "a pull without its window tells the page alone")
	LLM_PULL_PERCENT_LISTENER := (*) => _NFS_Throw("page gone")
	AssertEqual(true, Flow._PollMenuPullPercent(Operation, PullOwner, 1))
	AssertEqual(1, Rig.Logged("Pull percentage observer raised: page gone.", "WARNING"))
	State.Tail := "throw"
	AssertEqual(true, Flow._PollBootstrapPullPercent(PullOwner, 1))
	AssertEqual(1, Rig.Logged("The model pull's percentage could not be read: capture gone.", "WARNING"))
	; Every way the poll ends.
	LLM_PULL_PERCENT_LISTENER := (Tag, Percent) => Told.Push(Tag . "=" . Percent)
	State.Tail := "50%", Count := Polls.Length
	for Name in ["Cancelled", "Failed"] {
		Flow.%Name% := true
		AssertEqual(false, Flow._PollBootstrapPullPercent(PullOwner, 1), Name)
		Flow.%Name% := false
	}
	_LLM_Deps_Epoch += 1
	AssertEqual(false, Flow._PollBootstrapPullPercent(PullOwner, 1))
	_LLM_Deps_Epoch -= 1
	Flow.PullTask := Map()
	AssertEqual(false, Flow._PollBootstrapPullPercent(PullOwner, 1), "another pull")
	AssertEqual(false, Flow._PollMenuPullPercent(Operation, PullOwner, 1), "another pull")
	AssertEqual("qwen3:0.6b=", Told[Told.Length], "the page learns that the pull ended")
	Flow.PullTask := PullOwner, Flow.MenuPull := 0
	AssertEqual(false, Flow._PollMenuPullPercent(Operation, PullOwner, 1), "a settled operation")
	Flow.MenuPull := Operation, PullOwner["task"] := 0
	AssertEqual(false, Flow._PollBootstrapPullPercent(PullOwner, 1), "a finished task")
	AssertEqual(false, Flow._PollMenuPullPercent(Operation, PullOwner, 1), "a finished task")
	PullOwner.Delete("task")
	AssertEqual(false, Flow._PollBootstrapPullPercent(PullOwner, 1))
	AssertEqual(Count, Polls.Length)
	AssertEqual("", Native.Shown())
	Flow.MenuPull := 0
}
Test("managed window: a model's percentage only rises and stops with its pull", _NBW_With.Bind(_NBW_PullPolls))

_NBW_RearmOnce(Rig, Native) {
	Seen := []
	Rig.Flow.DefineProp("_NBW_Poll", {Call: (Self, Values*) => Seen.Push(Values)})
	Rig.Flow._RearmPercentPoll(1, "_NBW_Poll", "a", 2)
	Started := A_TickCount
	while !Seen.Length && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(5)
	Sleep(60)  ; host-bound: a run that must not come has no event to wait for
	AssertEqual(1, Seen.Length, "each poll arms one more, never a repeating one")
	_NFP_AssertList(["a", 2], Seen[1], "poll arguments")
}
; Outside _NBW_With, which holds the timers: the real one is what is measured here.
Test("managed window: a percentage poll is armed once", _NBW_WithRig.Bind(_NBW_RearmOnce, "", false))
