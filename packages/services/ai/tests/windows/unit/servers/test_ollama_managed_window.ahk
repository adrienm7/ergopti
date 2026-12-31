; tests/unit/ai/servers/test_ollama_managed_window.ahk

; ==============================================================================
; MODULE: Managed Ollama Window Tests
; DESCRIPTION:
; Runs the managed Ollama flow without its test port, over a window that only
; records its calls: what each step, failure and menu pull shows, and the retry.
; No window opens and no process starts.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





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
		this.Path := A_Temp . "\managed-native-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount . ".toml"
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

; The check a retry starts comes by a timer: none runs before the case has put the epoch back.
_NBW_With(Body, Model := "", Silent := false) => TestTimersHeld(() => _NBW_WithRig(Body, Model, Silent))

_NBW_WithRig(Body, Model, Silent) {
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
	Flow._Ui("ollama.pull_error.disk_full")
	AssertEqual("setStep(" . StrReplace(t("ollama.pull_error.disk_full"), "%s", "") . ")`n", Native.Shown(),
		"a step that names no model leaves its place empty")
	AssertEqual(StrReplace(t("ollama.model_pull_done"), "%s", ""), Flow._Message("ollama.model_pull_done"), "so does any message")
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
Test("managed window: a retry needs the current flow, no owner and no pause", () => TestTimersHeld(_NBW_Retry))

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
	AssertEqual(true, Flow._MenuPullWindow("fail", Operation))
	AssertEqual("setError()`n", Native.Shown(), "a failure without words adds none")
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
