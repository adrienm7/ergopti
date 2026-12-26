; tests/unit/ai/servers/managed/test_managed_pull_edges.ahk

; ==============================================================================
; MODULE: Managed Ollama Pull Edges (Windows)
; DESCRIPTION:
; What a model download answers when its operation is replaced, refused or has
; nobody to tell. The rigs are those of test_ollama_managed_install_steps.ahk
; and test_ollama_managed_window.ahk.
;
; ROOT CAUSE ENCODED:
; An operation told about the end of another one closes the wrong window and
; leaves its own download without an end.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Operation Custody =======
; ====================================
; ====================================

; A menu operation of the rig's ready flow, published as the current one.
_MPE_Operation(Rig, Source := 0) {
	Operation := Map("tag", "qwen3:0.6b", "callback", 0, "started_tick", Rig.Now, "deadline_ms", 50000, "failed", false,
		"source_current", Source)
	Rig.Flow.MenuPull := Operation
	return Operation
}

_MPE_Current(Rig) {
	Rig.MakeReady()
	Flow := Rig.Flow, State := {Asked: 0, Act: () => 0}
	Source := (*) => (State.Asked += 1, State.Act.Call(), true)
	Operation := _MPE_Operation(Rig, Source)
	AssertEqual(true, Flow._MenuPullCurrent(Operation)), AssertEqual(1, State.Asked)
	State.Asked := 0
	AssertEqual(false, Flow._MenuPullCurrent(0), "no operation")
	AssertEqual(false, Flow._MenuPullCurrent(Operation.Clone()), "another operation")
	Operation["failed"] := true
	AssertEqual(false, Flow._MenuPullCurrent(Operation), "a failed one")
	AssertEqual(0, State.Asked, "none of them asks its caller")
	Operation["failed"] := false
	State.Act := () => Flow.MenuPull := 0
	AssertEqual(false, Flow._MenuPullCurrent(Operation), "an operation settled while its caller answers")
	Flow.MenuPull := Operation, State.Act := () => Operation["failed"] := true
	AssertEqual(false, Flow._MenuPullCurrent(Operation), "one that failed meanwhile")
	Operation["failed"] := false, State.Act := () => 0
	Flow.Ready := false
	AssertEqual(false, Flow._MenuPullCurrent(Operation), "a runtime no longer ready")
	Flow.Ready := true, Rig.CurrentValue := false
	AssertEqual(false, Flow._MenuPullCurrent(Operation), "a withdrawn source")
	Rig.CurrentValue := true, Rig.Runtime.Identity := false
	AssertEqual(false, Flow._MenuPullCurrent(Operation), "a dead server")
	Rig.Runtime.Identity := true
	AssertEqual(true, Flow._MenuPullCurrent(Operation))
}
Test("managed pull edges: an operation is current for its own request alone", _NBF_With.Bind(_MPE_Current))

_MPE_Retire(Rig) {
	Rig.MakeReady()
	Operation := _MPE_Operation(Rig)
	AssertEqual(false, Rig.Flow._MenuPullRetire(Operation.Clone()), "another operation settles nothing")
	AssertTrue(Rig.Flow.MenuPull == Operation)
	AssertEqual(0, Rig.Logged("settled logically", "DONE"))
	AssertEqual(true, Rig.Flow._MenuPullRetire(Operation))
	AssertEqual(0, Rig.Flow.MenuPull)
	AssertEqual(false, Rig.Flow._MenuPullFail(0), "no operation fails")
	AssertEqual(false, Rig.Flow._MenuPullFail(Operation.Clone()), "nor does one already replaced")
	AssertFalse(Rig.Flow.Cancelled, "and the runtime goes on")
	Rig.Flow.Cancel()
	AssertEqual(1, Rig.Logged("settled logically", "DONE"), "a stop without a menu download settles none")
}
Test("managed pull edges: an operation is settled once, by itself", _NBF_With.Bind(_MPE_Retire))

_MPE_ConsentReplaced(Rig) {
	Rig.MakeReady()
	Other := Map("tag", "other:1b", "failed", false, "started_tick", 1000, "deadline_ms", 50000)
	Rig.OnConsent := (Kind) => Rig.Flow.MenuPull := Other
	AssertEqual(false, Rig.Flow.PullModel("qwen3:0.6b"), "a download replaced during its question does not start")
	AssertEqual(0, Rig.Pulls.Length)
	AssertTrue(Rig.Flow.MenuPull == Other)
}
Test("managed pull edges: a download replaced during its question is refused", _NBF_With.Bind(_MPE_ConsentReplaced))

_MPE_ModelAnswers() {
	Tag := "qwen3:0.6b", Names := Map(LLM_LocalModelNormalize(Tag), true)
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		AssertEqual(true, Rig.Flow.PullModel(Tag))
		Rig.Pulls[1]["done"].Call(0)
		AssertEqual(true, Rig.Models[1].Call(Map("ok", true, "names", Names)), "a download may have nobody to tell")
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		Rig.Flow.PullModel(Tag), Rig.Pulls[1]["done"].Call(0)
		AssertEqual(false, Rig.Models[1].Call(Map("names", Names)), "a list that says nothing of its success proves no model")
		AssertEqual(1, Rig.Logged("Managed menu model download failed", "ERROR"))
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		Rig.Flow.PullModel(Tag), Rig.Pulls[1]["done"].Call(0)
		Rig.CurrentValue := false
		AssertEqual(false, Rig.Models[1].Call(0))
		AssertEqual(0, Rig.Logged("Managed menu model download failed", "ERROR"), "a withdrawn operation has no list to judge")
	} finally Rig.Close()
}
Test("managed pull edges: only an exact list ends a menu download", _MPE_ModelAnswers)

_MPE_WindowlessEnd(Rig, Native) {
	Flow := Rig.Flow, Flow.Silent := true, Flow.Ready := true
	Flow.DefineProp("_MenuPullCurrent", {Call: (*) => true})
	Operation := Map("tag", "qwen3:0.6b", "failed", false, "callback", 0)
	Flow.MenuPull := Operation
	AssertEqual(true, Flow._MenuPullModels(Operation, Map("ok", true, "names", Map(LLM_LocalModelNormalize("qwen3:0.6b"), true))))
	AssertEqual("", Native.Shown(), "a download without a window ends without one")
	Flow.MenuPull := Operation
	AssertEqual(false, Flow._MenuPullFail(Operation))
	AssertEqual("", Native.Shown(), "and fails without one")
}
Test("managed pull edges: a download without a window opens none at its end", _NBW_With.Bind(_MPE_WindowlessEnd))





; ===========================
; ===========================
; ======= 2/ Progress =======
; ===========================
; ===========================

_MPE_QuietPoll(Rig, Native) {
	Flow := Rig.Flow, Polls := []
	Flow.DefineProp("_RearmPercentPoll", {Call: (Self, Values*) => Polls.Push(Values)})
	Tail := {Fails: false}
	Task := {outputTail: (*) => Tail.Fails ? _NFS_Throw("capture gone") : "40%"}
	Owner := Map("task", Task), Operation := Map("tag", "qwen3:0.6b")
	Flow.PullTask := Owner, Flow.MenuPull := Operation
	AssertEqual(true, Flow._PollMenuPullPercent(Operation, Owner, -1))
	AssertEqual(40, Polls[1][5], "the percentage is kept for the next poll")
	Flow.MenuPull := 0
	AssertEqual(false, Flow._PollMenuPullPercent(Operation, Owner, -1))
	AssertEqual(0, Rig.Logged("Pull percentage observer raised", "WARNING"), "a page that is not open is no failed page")
	Flow.MenuPull := Operation, Tail.Fails := true
	AssertEqual(true, Flow._PollMenuPullPercent(Operation, Owner, 7), "an unreadable capture is read again")
	AssertEqual(7, Polls[2][5])
	AssertEqual("", Native.Shown())
	Flow.MenuPull := 0, Flow.PullTask := 0
}
Test("managed pull edges: a poll without a page or a readable capture says nothing", _NBW_With.Bind(_MPE_QuietPoll))

_MPE_ArchivePoll(Rig, Native) {
	Flow := Rig.Flow
	Flow.DefineProp("_Consent", {Call: (*) => true})
	Flow.DefineProp("_RearmPercentPoll", {Call: (*) => 0})
	Flow.Plan["download"]["DeadlineMs"] := 5000
	Rig.Files.Tail := '{"phase":"transfer","bytes":0,"total":1000}'
	Flow._Run("inspect", Flow._BaseRequest(), ObjBindMethod(Flow, "_Inspected"))
	Rig.Finish(Map("ok", true, "phase", "missing"))
	AssertTrue(InStr(Native.Shown(), "setProgress(0)`n"), "a download that starts shows 0 %")
	Rig.Files.Tail := Error("tail gone")
	AssertEqual(true, Flow._PollArchivePercent("t", 4), "an unreadable output is read again")
	AssertEqual("", Native.Shown())
	Rig.Files.Tail := 0
	AssertEqual(false, Flow._PollArchivePercent("t", 4), "no output, no download")
}
Test("managed pull edges: the archive's bar starts at zero", _NBW_With.Bind(_MPE_ArchivePoll))

_MPE_ArchiveWindowless(Rig) {
	Rig.Reach("download")
	AssertEqual(0, Rig.Files.Tails.Length, "without a window the archive's progress is not read")
}
Test("managed pull edges: an install without a window reads no progress", _NBF_With.Bind(_MPE_ArchiveWindowless))





; ===============================
; ===============================
; ======= 3/ Native Pulls =======
; ===============================
; ===============================

_MPE_FirstPull(Rig, Native) {
	Flow := Rig.Flow, Pulls := 0
	Flow.DefineProp("_Consent", {Call: (*) => true})
	Flow.DefineProp("_BootstrapPull", {Call: (*) => (Pulls += 1, "pulled")})
	AssertEqual("pulled", Flow._ModelsReceived(Map("ok", true, "names", Map())), "the missing model is pulled natively")
	AssertEqual(_NBW_Opening("ollama.install_subtitle") . "setStep(" . t("ollama.downloading") . ")`n", Native.Shown())
	AssertEqual("pulled", Flow._PullResult(1, "Error: digest mismatch, expected a, got b"), "so is its second try")
	AssertEqual(2, Pulls)
	SetTimer(Flow.Timer, 0)
}
Test("managed pull edges: the first model is pulled by the native worker", _NBW_With.Bind(_MPE_FirstPull, "qwen3:0.6b"))

_MPE_PollNeedsAcceptance(Rig, Native) {
	Flow := Rig.Flow, Polls := 0
	Operation := Map("tag", "qwen3:0.6b", "failed", false)
	Flow.MenuPull := Operation
	Flow.DefineProp("_NativePull", {Call: (Self, *) => (Self.PullTask := Map("task", {}), Self.MenuPull := 0, false)})
	Flow.DefineProp("_PollMenuPullPercent", {Call: (*) => Polls += 1})
	AssertEqual(false, Flow._MenuPullDispatch(Operation))
	AssertEqual(0, Polls, "a refused download has no progress")
	Flow.PullTask := 0
}
Test("managed pull edges: a refused download is not polled", _NBW_With.Bind(_MPE_PollNeedsAcceptance))

_MPE_DispatchFailure() {
	; Which operation a refused native start fails: the menu's or the install's.
	for Menu in [true, false] {
		Rig := _NBF_Rig()
		try {
			_NBW_PullReady(Rig)
			Operation := _MPE_Operation(Rig)
			AssertEqual(false, Rig.Flow._NativePull("qwen3:0.6b", Menu ? (*) => 0 : 0, (*) => {start: (*) => false, requestTerminate: (*) => true}))
			AssertEqual(Menu ? 1 : 0, Rig.Logged("Managed menu model download failed", "ERROR"), "menu " . Menu)
			AssertEqual(Menu ? 0 : 1, Rig.Logged("Managed bootstrap failed at model_dispatch;", "ERROR"), "menu " . Menu)
		} finally Rig.Close()
	}
}
Test("managed pull edges: a refused start fails the download that asked for it", _MPE_DispatchFailure)

_MPE_EndedThenThrew(Rig) {
	_NBW_PullReady(Rig)
	Ends := 0, Spawned := 0
	Spawn(Executable, Arguments, Done, *) {
		Spawned := {start: (*) => (Done.Call(0, "success"), _NFS_Throw("start broke")), requestTerminate: (*) => true}
		return Spawned
	}
	Rig.Flow._NativePull("qwen3:0.6b", (*) => Ends += 1, Spawn)
	AssertTrue(IsObject(Spawned))
	AssertEqual(0, Ends, "a start that broke after an inline end delivers no model")
	AssertEqual(1, Rig.Logged("Managed model_dispatch failed: start broke.", "ERROR"))
}
Test("managed pull edges: a start that broke is never a finished download", _NBF_With.Bind(_MPE_EndedThenThrew))

_MPE_TaskReleased(Rig) {
	_NBW_PullReady(Rig)
	Slots := 0
	Rig.Flow._NativePull("qwen3:0.6b", (*) => 0, (Values*) => (Slots := Values, {start: (*) => true, requestTerminate: (*) => true}))
	Owner := Rig.Flow.PullTask
	AssertTrue(IsObject(Owner["task"]))
	Slots[3].Call(0, "success")
	AssertEqual(0, Owner["task"], "a finished download holds its process no more")
}
Test("managed pull edges: a finished download lets its process go", _NBF_With.Bind(_MPE_TaskReleased))
