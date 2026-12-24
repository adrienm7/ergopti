; tests/unit/ai/servers/test_ollama_managed_window.ahk

; ==============================================================================
; MODULE: Managed Ollama Window Tests
; DESCRIPTION:
; Runs the managed Ollama flow without its test port, over a window that only
; records its calls: what each step shows, the percentages of a download, the
; native pull's arguments and custody, and the retry. No window opens and no
; process starts.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Production rig =======
; =================================
; =================================

/**
 * Lifts the test port of a rig: real settings, menu and clock. The headless suite
 * does not load the window module, so its functions are unset names here; each
 * one records its call for the length of the case.
 */
class _NBW_Native {
	__New(Rig) {
		global ConfigurationFile, _LLM_Menu
		global OllamaWV_Show, OllamaWV_SetStep, OllamaWV_SetDetail, OllamaWV_SetProgress, OllamaWV_Done, OllamaWV_SetError
		global OllamaWV_IsAlive, OllamaWV_Close
		this.Rig := Rig, this.Lines := "", this.Alive := true, this.Closes := 0
		this.OnCancel := 0, this.OnRetry := 0
		this.Path := A_Temp . "\ergopti-native-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount . ".toml"
		AssertTrue(FSWrite(this.Path, "[llm]`nenabled = false`n"))
		this.Saved := [ConfigurationFile, _LLM_Menu]
		ConfigurationFile := this.Path
		_LLM_Menu := Map("backend", "ollama", "model", "m", "enabled", false, "api_entry_id", "")
		OllamaWV_Show := ObjBindMethod(this, "Show")
		OllamaWV_SetStep := (Text) => this.Lines .= "setStep(" . Text . ")`n"
		OllamaWV_SetDetail := (Text) => this.Lines .= "setDetail(" . Text . ")`n"
		OllamaWV_SetProgress := (Percent) => this.Lines .= "setProgress(" . Percent . ")`n"
		OllamaWV_Done := (Success, Text) => this.Lines .= "done(" . Success . "," . Text . ")`n"
		OllamaWV_SetError := (Text) => this.Lines .= "setError(" . Text . ")`n"
		OllamaWV_IsAlive := (*) => this.Alive
		OllamaWV_Close := (*) => this.Closes += 1
		Flow := Rig.Flow
		Flow.Source := _LLM_Menu_EnableReadSource()
		Flow.MenuIntent := _LLM_Menu.Clone()
		Flow.AuxGeneration := LLM_AuxGeneration()
		Flow.AuxPrefix := "nbw_managed_"
		Flow.StartedTick := OllamaRuntime_Now()
		this.Port := Flow.Port
		Flow.Port := 0
	}
	Show(Kind, Subtitle, OnCancel, OnRetry := 0) {
		this.Lines .= "show(" . Kind . "," . Subtitle . ")`n"
		this.OnCancel := OnCancel, this.OnRetry := OnRetry
	}
	/** The window calls made since the last reading, one per line. */
	Shown() {
		Lines := this.Lines
		this.Lines := ""
		return Lines
	}
	Close() {
		global ConfigurationFile, _LLM_Menu
		global OllamaWV_Show, OllamaWV_SetStep, OllamaWV_SetDetail, OllamaWV_SetProgress, OllamaWV_Done, OllamaWV_SetError
		global OllamaWV_IsAlive, OllamaWV_Close
		this.Rig.Flow.Port := this.Port
		OllamaWV_Show := unset, OllamaWV_SetStep := unset, OllamaWV_SetDetail := unset, OllamaWV_SetProgress := unset
		OllamaWV_Done := unset, OllamaWV_SetError := unset, OllamaWV_IsAlive := unset, OllamaWV_Close := unset
		ConfigurationFile := this.Saved[1], _LLM_Menu := this.Saved[2]
		if FileExist(this.Path)
			FileDelete(this.Path)
	}
}

_NBW_With(Body, Model := "", Silent := false) {
	Rig := _NBF_Rig(Model, Silent)
	Native := 0
	try {
		Native := _NBW_Native(Rig)
		Body.Call(Rig, Native)
	} finally {
		try {
			if IsObject(Native)
				Native.Close()
		} finally Rig.Close()
	}
}

_NBW_Opening(Subtitle) {
	return "show(ollama_install," . t(Subtitle) . ")`n"
}





; =========================
; =========================
; ======= 2/ Window =======
; =========================
; =========================

_NBW_FirstStep(Rig, Native) {
	global _LLM_Deps_Epoch
	Flow := Rig.Flow
	Flow._Ui("ollama.deps_step_installing")
	AssertEqual(_NBW_Opening("ollama.install_subtitle") . "setStep(" . t("ollama.deps_step_installing") . ")`n",
		Native.Shown(), "the first step opens the window")
	AssertTrue(Flow.UiShown)
	Flow._Ui("ollama.pull_error.disk_full", "qwen3:0.6b")
	AssertEqual("setStep(" . StrReplace(t("ollama.pull_error.disk_full"), "%s", "qwen3:0.6b") . ")`n", Native.Shown(),
		"the next one only changes its text")
	; Its retry button replaces the check in progress, then checks again with the window.
	Before := _LLM_Deps_Epoch
	Native.OnRetry.Call()
	AssertEqual(Before + 2, _LLM_Deps_Epoch)
	AssertEqual(1, Rig.Logged("show_ui=true", "INFO"))
	Flow._Ui("ollama.deps_step_starting")
	AssertEqual("", Native.Shown(), "a flow replaced by the retry shows nothing more")
}
Test("managed window: the first step opens the window and the next ones update it", _NBW_With.Bind(_NBW_FirstStep))

_NBW_SilentShowsNothing(Rig, Native) {
	Rig.Flow._Ui("ollama.deps_step_installing")
	AssertEqual("", Native.Shown())
	AssertFalse(Rig.Flow.UiShown)
	Rig.Flow.Silent := false
	Rig.Flow.Cancelled := true
	Rig.Flow._Ui("ollama.deps_step_installing")
	AssertEqual("", Native.Shown(), "nor does an ended flow")
}
Test("managed window: a silent restart opens no window", _NBW_With.Bind(_NBW_SilentShowsNothing, "", true))

_NBW_Retry() {
	global _LLM_Deps_Epoch, _LLM_Deps_Checking
	Previous := A_IsSuspended
	for Kind in ["epoch", "owner", "paused"] {
		Rig := _NBF_Rig()
		try {
			_LLM_Deps_Checking := false
			Rig.Files.Owned := Kind == "owner"
			if Kind == "epoch"
				_LLM_Deps_Epoch += 1
			Before := _LLM_Deps_Epoch
			if Kind == "paused"
				Suspend(true)
			AssertEqual(false, Rig.Flow._Retry(), Kind)
			AssertEqual(Before, _LLM_Deps_Epoch, "a refused retry checks nothing")
			AssertEqual(false, _LLM_Deps_Checking)
		} finally {
			Suspend(Previous)
			Rig.Close()
		}
	}
	; Callbacks already spent are left out.
	Rig := _NBF_Rig()
	try {
		_LLM_Deps_Checking := false
		Rig.Flow.OnReady := 0, Rig.Flow.OnFailed := 0
		Before := _LLM_Deps_Epoch
		Rig.Flow._Retry()
		AssertEqual(Before + 1, _LLM_Deps_Epoch)
		AssertEqual(true, _LLM_Deps_Checking)
	} finally Rig.Close()
}
Test("managed window: a retry needs the current flow, no owner and no pause", _NBW_Retry)

_NBW_InstallShown(Rig, Native) {
	Flow := Rig.Flow
	Flow.DefineProp("_Consent", {Call: (Self, Kind, Model := "") => (Rig.Consents.Push(Kind), true)})
	Polls := []
	Flow.DefineProp("_RearmPercentPoll", {Call: (Self, Values*) => Polls.Push(Values)})
	Flow.Plan["download"]["DeadlineMs"] := 5000
	Rig.Files.Tail := '{"phase":"transfer","bytes":120,"total":1000}'
	Flow._Run("inspect", Flow._BaseRequest(), ObjBindMethod(Flow, "_Inspected"))
	AssertEqual(true, Rig.Finish(Map("ok", true, "phase", "missing")))
	Request := Rig.Files.Last()["request"]
	AssertEqual(5000, Request["DeadlineMs"], "the transfer's own ceiling, the smaller of the two")
	AssertEqual(_NBW_Opening("ollama.install_subtitle") . "setStep(" . t("ollama.install_subtitle") . ")`nsetProgress(12)`n",
		Native.Shown(), "the download opens the window and shows its first percentage")
	AssertEqual("download", Rig.Files.Tails[1][1])
	AssertEqual(Request["TicketId"], Rig.Files.Tails[1][2])
	AssertEqual(4096, Rig.Files.Tails[1][3])
	AssertEqual(1, Polls.Length)
	_NFP_AssertList([TimingsGet("llm", "install_progress_poll_ms"), "_PollArchivePercent", Request["TicketId"], 12], Polls[1], "next poll")
	AssertEqual(true, Rig.Finish(Map("ok", true, "phase", "downloaded", "archive", "C:\managed\a.zip")))
	AssertEqual("setProgress(100)`nsetStep(" . t("ollama.deps_step_installing") . ")`n", Native.Shown(),
		"only the verified archive fills the bar")
	Rig.Finish(Rig.Prepared())
	AssertEqual("", Native.Shown())
	Rig.Finish(Rig.Published())
	AssertEqual("setStep(" . t("ollama.deps_step_starting") . ")`n", Native.Shown())
	SetTimer(Flow.Timer, 0)
	Flow.DefineProp("_RetireEarlierVersions", {Call: (*) => 0})
	AssertEqual(true, Flow._Complete())
	SetTimer(Flow.Timer, 0)
	AssertEqual("done(1," . t("ollama.deps_step_ready") . ")`n", Native.Shown())
	AssertEqual(1, Rig.Ready)
}
Test("managed window: an install shows its steps, its percentage and its end", _NBW_With.Bind(_NBW_InstallShown))

_NBW_RemainingBudget(Rig, Native) {
	Flow := Rig.Flow
	Flow.DefineProp("_Consent", {Call: (*) => true})
	Flow.DefineProp("_RearmPercentPoll", {Call: (*) => 0})
	Flow.Plan["download"]["DeadlineMs"] := 20000
	Flow.StartedTick -= 2000
	Flow._Run("inspect", Flow._BaseRequest(), ObjBindMethod(Flow, "_Inspected"))
	Rig.Finish(Map("ok", true, "phase", "missing"))
	Budget := Rig.Files.Last()["request"]["DeadlineMs"]
	AssertTrue(Budget <= 7000 && Budget > 2000, "the download has what the install left: " . Budget)
}
Test("managed window: a download never outlasts the install budget", _NBW_With.Bind(_NBW_RemainingBudget))

_NBW_FailureShown(Rig, Native) {
	Flow := Rig.Flow
	Flow._Ui("ollama.deps_step_installing")
	Native.Shown()
	AssertEqual(false, Flow._Fail("fixture", "ollama.pull_error.disk_full", "qwen3:0.6b"))
	Words := StrReplace(t("ollama.pull_error.disk_full"), "%s", "qwen3:0.6b")
	AssertEqual("setStep(" . Words . ")`nsetError(" . Words . ")`n", Native.Shown())
	AssertEqual(1, Rig.Failures.Length)
	AssertEqual(StrReplace(t("ollama.pull_error.disk_full"), "%s", "qwen3:0.6b"), Rig.Failures[1])
	AssertEqual(false, Flow._Fail("again"))
	AssertEqual("", Native.Shown(), "a failure is shown once")
	AssertEqual(1, Rig.Failures.Length)
}
Test("managed window: a failure shows its words in the open window", _NBW_With.Bind(_NBW_FailureShown))

_NBW_ClosedWindow(Rig, Native) {
	Rig.Flow.Target := 0
	Rig.Flow._Tick()
	AssertFalse(Rig.Flow.Cancelled, "a flow that never opened its window does not miss it")
	Rig.Flow.UiShown := true
	Rig.Flow._Tick()
	AssertFalse(Rig.Flow.Cancelled, "an open window keeps the install")
	Native.Alive := false
	Rig.Flow._Tick()
	Rig.AssertDeclined("a window closed by the user")
}
Test("managed window: closing the window ends the install", _NBW_With.Bind(_NBW_ClosedWindow))

_NBW_SettingsHashed(Rig, Native) {
	; Until ready, each poll reads the settings and every captured helper again.
	Flow := Rig.Flow
	Flow.Sources[Native.Path] := CryptoSha256Bytes(FSReadBytesStrict(Native.Path))
	AssertEqual(true, Flow._Current())
	Flow.Sources[Native.Path] := _NBF_DIGEST
	AssertEqual(false, Flow._Current(), "a helper that changed withdraws the install")
	Flow.Sources[Native.Path . ".missing"] := _NBF_DIGEST
	Flow.Sources.Delete(Native.Path)
	AssertEqual(false, Flow._Current())
	AssertEqual(1, Rig.Logged("Managed source_revalidation failed:", "ERROR"), "an unreadable helper is logged")
	Flow.Ready := true
	AssertEqual(true, Flow._Current(), "a ready runtime no longer reads them")
	_LLM_Menu["enabled"] := true
	AssertEqual(false, Flow._Current(), "it still follows the menu")
	_LLM_Menu["enabled"] := false
	Flow.Ready := false, Flow.Sources := Map()
	AssertEqual(true, Flow._Current())
	_LLM_Menu["model"] := "other"
	AssertEqual(false, Flow._Current())
}
Test("managed window: the install rereads its settings and helpers", _NBW_With.Bind(_NBW_SettingsHashed))





; ===================================
; ===================================
; ======= 3/ Menu pull window =======
; ===================================
; ===================================

_NBW_MenuWindow(Rig, Native) {
	global LLM_PULL_PERCENT_LISTENER
	Flow := Rig.Flow, Operation := Map("tag", "qwen3:0.6b")
	AssertEqual(true, Flow._MenuPullWindowOpen(Operation))
	AssertEqual(true, Operation["window"])
	AssertEqual(1, Rig.Logged("shown in the progress window: yes.", "INFO"))
	AssertEqual(_NBW_Opening("ollama.download_subtitle") . "setStep(" . t("ollama.downloading") . ")`nsetDetail("
		. "qwen3:0.6b" . ")`n", Native.Shown())
	AssertEqual(true, Flow._MenuPullWindow("progress", Operation, 40))
	AssertEqual("setProgress(40)`n", Native.Shown())
	AssertEqual(true, Flow._MenuPullWindow("done", Operation))
	AssertEqual("done(1," . StrReplace(t("ollama.model_pull_done"), "%s", "qwen3:0.6b") . ")`n", Native.Shown())
	AssertEqual(true, Flow._MenuPullWindow("fail", Operation, "why"))
	AssertEqual("setError(why)`n", Native.Shown())
	AssertEqual("Unknown menu pull window action: hide", _NFP_Caught(() => Flow._MenuPullWindow("hide", Operation), "an unknown action").Message)
	Native.OnCancel.Call()
	AssertEqual(1, Native.Closes, "its cancel only hides the window")
	AssertFalse(Flow.Cancelled, "the pull goes on")
	LLM_PULL_PERCENT_LISTENER := (*) => 0
	Heard := Map("tag", "qwen3:0.6b")
	AssertEqual(false, Flow._MenuPullWindowOpen(Heard), "the open model page shows the pull itself")
	AssertEqual("", Native.Shown())
	AssertFalse(Heard.Has("window"))
}
Test("managed window: a menu pull shows its opening, progress and end", _NBW_With.Bind(_NBW_MenuWindow))

_NBW_MenuFailure(Rig, Native) {
	Previous := A_IsSuspended
	Words := StrReplace(t("ollama.pull_error.disk_full"), "%s", "qwen3:0.6b")
	Fail(Shown, Window) {
		Rig.Flow.Cancelled := false, Rig.Flow.UiShown := Shown
		Operation := Map("tag", "qwen3:0.6b", "failed", false, "window", Window)
		Rig.Flow.MenuPull := Operation
		AssertEqual(false, Rig.Flow._MenuPullFail(Operation, "ollama.pull_error.disk_full"))
		AssertEqual(true, Operation["failed"])
		AssertEqual(false, Rig.Flow._MenuPullFail(Operation, "ollama.pull_error.disk_full"), "a failure is told once")
		return Native.Shown()
	}
	AssertEqual("setStep(" . Words . ")`nsetError(" . Words . ")`n", Fail(true, false), "in the bootstrap's window")
	; Silent, no bootstrap window can open: the pull's own one shows the failure.
	Rig.Flow.Silent := true
	AssertEqual("setError(" . Words . ")`n", Fail(false, true), "in the pull's own window")
	AssertEqual("", Fail(false, false), "nowhere without a window")
	AssertEqual(false, Rig.Flow._MenuPullFail(0))
	Rig.Flow.MenuPull := Map()
	AssertEqual(false, Rig.Flow._MenuPullFail(Map("tag", "x", "failed", false)), "another operation's failure")
	Rig.Flow.MenuPull := 0
	try {
		Suspend(true)
		AssertEqual("", Fail(true, false), "nor while paused")
	} finally Suspend(Previous)
}
Test("managed window: a failed menu pull is shown where it was started", _NBW_With.Bind(_NBW_MenuFailure))





; ==============================
; ==============================
; ======= 4/ Percentages =======
; ==============================
; ==============================

_NBW_PercentTexts() {
	for Row in [["", ""], [0, ""], [45, ""], ["none", ""], ["0%", 0], ["100%", 100], ["101%", ""], ["7% 101%", 7], ["1000%", ""],
			["7%8%", 8], ["10% 20%", 20], ["1.5%", ""], ["12 %", ""], ["99% 3%", 3]]
		AssertEqual(Row[2], LLM_OllamaPullPercent(Row[1]), "pull text " . A_Index)
	Line := (Bytes, Total) => '{"phase":"transfer","bytes":' . Bytes . ',"total":' . Total . "}"
	for Row in [["", ""], [0, ""], [Line(0, 1000), 0], [Line(9, 1000), 0], [Line(10, 1000), 1], [Line(989, 1000), 98], [Line(990, 1000), 99],
			[Line(1000, 1000), 99], [Line(1, 1), 99], [Line(1, 3), 33], [Line(500, 1000) . Line(100, 1000), 10], ['{"phase":"transfer"}', ""]]
		AssertEqual(Row[2], LLM_OllamaArchivePercent(Row[1]), "archive text " . A_Index)
	AssertEqual("A runtime download transfer line names no total.",
		_NFP_Caught(() => LLM_OllamaArchivePercent(Line(1, 0)), "a transfer without a total").Message)
}
Test("managed window: a percentage is read whole, last and never past its end", _NBW_PercentTexts)

_NBW_ErrorLines() {
	for Row in [[0, ""], ["", ""], ["no closing line", ""], ["Error:", "other"], ["error: manifest", ""],
			["Error: manifest`nError: timeout", "timeout"], ["Error: odd`rmanifest", "other"], ["Error: odd`nmanifest", "other"],
			["manifest`nError: odd", "other"], ["Error: MANIFEST", "manifest"], ["Error: manifest", "manifest"]]
		AssertEqual(Row[2], LLM_OllamaPullErrorClass(Row[1]), "error text " . A_Index)
	Refused := "Managed model pull refused: proxy_relay "
	for Row in [[0, "network.failure.proxy_windows_login"], ["", "network.failure.proxy_windows_login"],
			[Refused . "sign_in_unavailable", "network.relay.sign_in_unavailable"], [Refused . "unheard_of", "network.relay.failed"]]
		AssertEqual(Row[2], LLM_OllamaPullRefusalKey(Row[1]), "refusal " . A_Index)
	Path := A_Temp . "\ergopti-relay-contract-" . A_TickCount . ".json"
	try {
		FileAppend('{"refusals":{"own":"key.own","relay_unavailable":"key.none"}}', Path, "UTF-8-RAW")
		AssertEqual("key.own", LLM_OllamaPullRefusalKey(Refused . "own", Path))
		AssertEqual("key.none", LLM_OllamaPullRefusalKey(Refused . "other", Path))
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
	Path := A_Temp . "\ergopti-relay-manifest-" . A_TickCount . ".json"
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
	Sleep(60)
	AssertEqual(1, Seen.Length, "each poll arms one more, never a repeating one")
	_NFP_AssertList(["a", 2], Seen[1], "poll arguments")
}
Test("managed window: a percentage poll is armed once", _NBW_With.Bind(_NBW_RearmOnce))





; ==============================
; ==============================
; ======= 5/ Native pull =======
; ==============================
; ==============================

/** Prepares a ready flow whose native pull spawns the case's own task. */
_NBW_PullReady(Rig) {
	Rig.MakeReady()
	for Name, Value in Map("directory", "C:\workers", "helper", "C:\workers\files.ps1", "helper_sha256", "h1",
			"environment", "C:\env.json", "environment_sha256", "e1")
		Rig.Flow.Plan[Name] := Value
	Rig.Flow.Sources["C:\workers\ollama-runtime-launch.ps1"] := "l1"
}

_NBW_NativePullArguments(Rig) {
	global LLM_OLLAMA_PULL_CAPTURE_BYTES
	_NBW_PullReady(Rig)
	Slots := 0, Ends := []
	Spawn(Values*) {
		Slots := Values
		return {start: (*) => true, requestTerminate: (*) => true}
	}
	AssertEqual(true, Rig.Flow._NativePull("qwen3:0.6b", (Values*) => (Ends.Push(Values), "delivered"), Spawn))
	AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Slots[1])
	_NFP_AssertList(["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "RemoteSigned", "-File",
		"C:\workers\ollama-model-pull.ps1", "-ManagedHelperPath", "C:\workers\files.ps1", "-ManagedHelperSha256", "h1",
		"-ManagedRoot", "C:\managed", "-RuntimeLauncherPath", "C:\workers\ollama-runtime-launch.ps1", "-RuntimeLauncherSha256", "l1",
		"-ServeEnvironmentPath", "C:\env.json", "-ServeEnvironmentSha256", "e1", "-ReadyFileIdentity", "45678901:4567890123456789",
		"-ReadyImageSha256", _NBF_IMAGE, "-RootIdentity", "12345678:1234567890123456", "-PublishedPath", "C:\managed\versions\v",
		"-StageIdentity", "34567890:3456789012345678", "-TicketId", "22222222222222222222222222222222",
		"-ManifestSha256", _NBF_MANIFEST, "-RuntimeTicket", Rig.Flow.Target["runtime_ticket"], "-Port", "23456",
		"-Model", "qwen3:0.6b"], Slots[2], "pull arguments")
	AssertEqual(8, Slots.Length)
	AssertFalse(Slots.Has(4) || Slots.Has(5))
	AssertEqual(LLM_OLLAMA_PULL_CAPTURE_BYTES, Slots[6])
	AssertEqual(true, Slots[7])
	AssertEqual(true, Slots[8])
	AssertTrue(IsObject(Rig.Flow.PullTask["task"]))
	AssertEqual("delivered", Slots[3].Call(4, "out", "err"))
	AssertEqual(0, Rig.Flow.PullTask, "a finished pull frees its slot before it is told")
	_NFP_AssertList([4, "out"], Ends[1], "pull end")
	AssertEqual(false, Slots[3].Call(4, "out", "err"), "a repeated end is ignored")
	AssertEqual(1, Ends.Length)
}
Test("managed window: the native pull carries the exact running server", _NBF_With.Bind(_NBW_NativePullArguments))

_NBW_NativePullDefaults(Rig) {
	; The first pull names no model and no callback: the flow's own.
	_NBW_PullReady(Rig)
	Slots := 0
	Spawn(Values*) {
		Slots := Values
		return {start: (*) => true, requestTerminate: (*) => true}
	}
	AssertEqual(true, Rig.Flow._NativePull(, , Spawn))
	AssertEqual("own:1b", Slots[2][Slots[2].Length])
	Results := []
	Rig.Flow.DefineProp("_PullResult", {Call: (Self, Values*) => (Results.Push(Values), "own result")})
	AssertEqual("own result", Slots[3].Call(0, "out", ""))
	_NFP_AssertList([0, "out"], Results[1], "own result")
}
Test("managed window: the first pull uses the flow's own model and end", _NBF_With.Bind(_NBW_NativePullDefaults, "own:1b"))

_NBW_InlineEnd(Rig) {
	; The task may end inside its own start.
	_NBW_PullReady(Rig)
	Ends := []
	Spawn(Executable, Arguments, Done, *) {
		return {start: (*) => (AssertEqual(false, Done.Call(0, "inline")), AssertTrue(IsObject(Rig.Flow.PullTask)), true),
			requestTerminate: (*) => true}
	}
	Rig.Flow._NativePull("qwen3:0.6b", (Values*) => Ends.Push(Values), Spawn)
	AssertEqual(1, Ends.Length, "it is told once the start returned")
	_NFP_AssertList([0, "inline"], Ends[1], "inline end")
	AssertEqual(0, Rig.Flow.PullTask)
}
Test("managed window: a pull that ends inside its start is told afterwards", _NBF_With.Bind(_NBW_InlineEnd))

_NBW_PullStartAnswers() {
	for Kind in ["false", "text", "throw", "withdrawn"] {
		Rig := _NBF_Rig("own:1b")
		try {
			_NBW_PullReady(Rig)
			Rig.Flow.Ready := false
			Kept := Kind
			Start(*) {
				if Kept == "throw"
					throw Error("spawn refused")
				if Kept == "withdrawn"
					Rig.CurrentValue := false
				return Kept == "false" ? false : Kept == "text" ? "1" : true
			}
			AssertEqual(false, Rig.Flow._NativePull(, , (*) => {start: Start, requestTerminate: (*) => true}), Kind)
			AssertEqual(Kind == "throw" ? 1 : 0, Rig.Logged("Managed model_dispatch failed: spawn refused.", "ERROR"))
			AssertEqual(1, Rig.Logged("Managed bootstrap failed at model_dispatch;", "ERROR"), Kind . " fails the dispatch")
			AssertEqual(0, Rig.Flow.PullTask, "its task is stopped")
			AssertTrue(Rig.Flow.Cancelled)
		} finally Rig.Close()
	}
}
Test("managed window: a pull that did not start exactly fails its dispatch", _NBW_PullStartAnswers)

_NBW_PolledStarts(Rig, Native) {
	Flow := Rig.Flow, Polls := []
	State := {Answer: true}
	Flow.DefineProp("_NativePull", {Call: (Self, Values*) => (Self.PullTask := Map("task", {}), State.Values := Values, State.Answer)})
	Flow.DefineProp("_PollBootstrapPullPercent", {Call: (Self, Values*) => Polls.Push(Values)})
	Flow.DefineProp("_PollMenuPullPercent", {Call: (Self, Values*) => Polls.Push(Values)})
	AssertEqual(true, Flow._BootstrapPull())
	AssertEqual(0, Polls.Length, "without its window the first pull is not polled")
	Flow.UiShown := true
	AssertEqual(true, Flow._BootstrapPull())
	AssertEqual(1, Polls.Length)
	AssertTrue(Polls[1][1] == Flow.PullTask)
	AssertEqual(-1, Polls[1][2])
	Operation := Map("tag", "qwen3:0.6b", "failed", false)
	Flow.MenuPull := Operation
	AssertEqual(true, Flow._MenuPullDispatch(Operation))
	AssertEqual("qwen3:0.6b", State.Values[1])
	AssertTrue(HasMethod(State.Values[2], "Call"))
	AssertEqual(2, Polls.Length)
	AssertTrue(Polls[2][1] == Operation && Polls[2][2] == Flow.PullTask)
	AssertEqual(-1, Polls[2][3])
	for Answer in [false, "1"] {
		State.Answer := Answer
		AssertEqual(false, Flow._BootstrapPull())
	}
	AssertEqual(2, Polls.Length, "a refused start is not polled")
	Flow.MenuPull := Map(), Operation["failed"] := false
	AssertEqual(false, Flow._MenuPullDispatch(Operation))
	AssertFalse(Operation["failed"], "an operation replaced meanwhile is not failed")
	Flow.MenuPull := 0, Flow.PullTask := 0
}
Test("managed window: an accepted pull is polled from below every percentage", _NBW_With.Bind(_NBW_PolledStarts))
