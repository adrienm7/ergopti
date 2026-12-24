; tests/unit/ai/servers/test_ollama_managed_native_pull.ahk

; ==============================================================================
; MODULE: Managed Ollama Native Pull Tests
; DESCRIPTION:
; Checks the native model pull over an injected task: its exact arguments, the end
; it reports, a start that is refused, and when its percentage is polled.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Native pull =======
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
