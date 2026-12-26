; tests/unit/ai/servers/test_ollama_runtime_launch_order.ahk

; ==============================================================================
; MODULE: Owned Ollama Runtime Launch Order
; DESCRIPTION:
; What an admitted launch does and in which order: its exact command line, the
; task it adopts, and what a failure or a withdrawal at each step leaves. The
; recording runtime of the capture tests answers every port.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Command Line =======
; ===============================
; ===============================

_LORO_CommandLine() {
	W := _LORO_World()
	try {
		AssertEqual(true, W.Run())
		AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", W.Executable)
		AssertEqual(_LORO_Join(_LORO_ExpectedArguments(), "`n"), _LORO_Join(W.Arguments, "`n"))
	} finally W.Close()
	Proxy := _LORO_Proxy()
	Proxy["ProxyRelayPath"] := "C:\kit\relay.exe", Proxy["ProxyRelaySha256"] := _LORO_Digits("e", 64)
	W := _LORO_World(Map("proxy", Proxy, "powershell", "E:\ps\powershell.exe"))
	try {
		AssertEqual(true, W.Run())
		AssertEqual("E:\ps\powershell.exe", W.Executable)
		Expected := _LORO_ExpectedArguments()
		Expected.Push("-ProxyRelayPath", "C:\kit\relay.exe", "-ProxyRelaySha256", _LORO_Digits("e", 64))
		AssertEqual(_LORO_Join(Expected, "`n"), _LORO_Join(W.Arguments, "`n"), "an installed relay ends the command line")
	} finally W.Close()
	W := _LORO_World(Map("powershell", "powershell.exe"))
	try {
		AssertEqual(false, W.Run(), "a PowerShell found through PATH is refused")
		AssertEqual("start: ValueError: The native PowerShell executable must be local and absolute.", _LORO_Join(W.Errors, "|"))
		AssertEqual("current authorize current retire", W.Take())
	} finally W.Close()
}
Test("owned runtime admission: the launcher receives its exact command line (ollama-runtime-launch-order)", _LORO_CommandLine)

_LORO_ExpectedArguments() {
	return ["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "RemoteSigned", "-File", "C:\kit\launch.ps1",
		"-ManagedHelperPath", "D:\kit\files.ps1", "-ManagedHelperSha256", _LORO_Digits("a", 64),
		"-ManagedRoot", "C:\own", "-RootIdentity", "0a1b2c3d:0123456789abcdef",
		"-PublishedPath", "C:\own\versions\v1", "-StageIdentity", "1a1b2c3d:1123456789abcdef",
		"-TicketId", _LORO_Digits("6", 32), "-ManifestSha256", _LORO_Digits("c", 64),
		"-RuntimeTicket", _LORO_Digits("7", 32), "-Port", "23456", "-StartedTick", "1000", "-DeadlineMs", "500",
		"-ServeEnvironmentPath", "C:\kit\environment.json", "-ServeEnvironmentSha256", _LORO_Digits("b", 64),
		"-VendorDirectory", "C:\kit\vendor", "-VendorSha256", _LORO_Digits("1", 64),
		"-ProxyPolicyPath", "C:\kit\policy.json", "-ProxyPolicySha256", _LORO_Digits("2", 64),
		"-UpdaterDefaultsPath", "C:\kit\defaults.json", "-UpdaterDefaultsSha256", _LORO_Digits("3", 64),
		"-RouteOriginsPath", "C:\kit\origins.json", "-RouteOriginsSha256", _LORO_Digits("4", 64),
		"-ProxyRelayContractPath", "C:\kit\relay.json", "-ProxyRelayContractSha256", _LORO_Digits("5", 64),
		"-ProxyRelayDialMs", "11", "-ProxyRelayHandshakeMs", "12", "-ProxyRelayIdleMs", "13", "-ProxyRelayProbeMs", "14",
		"-ProxyListProbeMs", "15"]
}

_LORO_NativeFactory() {
	Seen := Map()
	W := _LORO_World()
	Factory(Executable, Arguments, Done, Chunk?, Adopt?, MaxBytes?, Capture?, Private?) {
		Seen["executable"] := Executable, Seen["arguments"] := Arguments.Length, Seen["done"] := Done
		Seen["rest"] := (IsSet(Chunk) ? "chunk" : "none") . " " . (IsSet(Adopt) ? "adopt" : "none")
			. " " . MaxBytes . " " . Capture . " " . Private
		return W.Task
	}
	W.Owner.Options.Delete("spawn")
	W.Owner.Options["factory"] := Factory
	try {
		AssertEqual(true, W.Run(), "the shared worker factory launches the runtime")
		AssertEqual("none none 0 0 1", Seen["rest"], "no output cap, no capture, private diagnostics")
		AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Seen["executable"])
		AssertEqual(_LORO_ExpectedArguments().Length, Seen["arguments"])
		AssertEqual(true, W.Owner.Record["task"] == W.Task, "the factory's task is the one held")
		W.Take()
		Seen["done"].Call(3, "", "")
		AssertEqual("current exit retire", W.Take(), "its end reaches this owner")
	} finally W.Close()
}
Test("owned runtime admission: the shared worker factory gets a private uncaptured launch (ollama-runtime-launch-order)", _LORO_NativeFactory)

_LORO_LaunchFailures() {
	Exact := "TypeError: Runtime launch requires its exact adopted tree-owned task."
	Lazy := "TypeError: Runtime construction requires one exact lazy task."
	for Row in [["a refused start", (W) => W.StartAnswer := false, "start current", ""],
			["a textual start receipt", (W) => W.StartAnswer := "1", "start", ""],
			["a start that throws", (W) => W.StartAnswer := OSError("no process"), "start", "start: OSError: no process"],
			["a returned value that is no task", (W) => W.Returned := "task", "", "start: " . Exact],
			["another returned task", (W) => W.Returned := W.Task.Clone(), "", "start: " . Exact],
			["a task whose start vanished", (W) => W.At("adopted", () => W.Task.DeleteProp("start")), "", "start: " . Exact],
			["a task whose identity vanished", (W) => W.At("adopted", () => W.Task.DeleteProp("processId")), "", "start: " . Exact
				. '|retirement receipt: MethodError: This value of type "Object" has no method named "processId".'],
			["an adopted task without start", (W) => W.Task.DeleteProp("start"), "", "start: " . Lazy],
			["an adopted task without termination", (W) => W.Task.DeleteProp("requestTerminate"), "", "start: " . Lazy],
			["an adopted task without identity", (W) => W.Task.DeleteProp("processId"), "", "start: " . Lazy],
			["a second adoption", (W) => W.At("adopted", () => W.Adopt.Call(W.Task)), "", "start: " . Lazy]] {
		W := _LORO_World()
		try {
			Row[2].Call(W)
			AssertEqual(false, W.Run(), Row[1])
			AssertEqual(Row[3] == "" ? 0 : 1, W.Counts.Get("start", 0), Row[1] . " starts at most once")
			AssertEqual(Row[4], _LORO_Join(W.Errors, "|"), Row[1])
			AssertEqual(1, W.Counts["retire"], Row[1] . " releases the version once")
			AssertEqual(InStr(Row[1], "an adopted") ? 0 : 1, W.Counts.Get("terminate", 0), Row[1] . " retires the adopted task")
			AssertEqual(false, W.Owner.HasOwner(), Row[1])
			AssertEqual(0, W.Counts.Get("exit", 0) + W.Counts.Get("ready", 0), Row[1] . " tells no observer")
		} finally W.Close()
	}
	; Without its termination the task cannot be retired: the owner keeps it.
	W := _LORO_World()
	try {
		W.At("adopted", () => W.Task.DeleteProp("requestTerminate"))
		AssertEqual(false, W.Run())
		AssertEqual("start: " . Exact, W.Errors[1])
		AssertEqual(true, W.Owner.HasOwner(), "a task that cannot be terminated stays owned")
		W.Task.requestTerminate := ObjBindMethod(W, "Terminate")
	} finally W.Close()
}
Test("owned runtime admission: a launch that fails retires the adopted task once (ollama-runtime-launch-order)", _LORO_LaunchFailures)





; =============================
; =============================
; ======= 2/ Withdrawal =======
; =============================
; =============================

/** The four ways a source is withdrawn while a port runs. */
_LORO_Withdrawals(W) {
	return Map("stop", () => W.Owner.Stop(),
		"refused stop", () => (W.StopAnswer := false, W.Owner.Stop()),
		"end", () => W.Done.Call(9, "", ""),
		"held end", () => (W.RetireAnswer := false, W.Done.Call(9, "", "")),
		"pause", () => Suspend(true),
		"stale", () => W.Current := false)
}

_LORO_WithdrawnDuringLaunch() {
	for Row in [["current", 1, 0], ["authorize", 1, 0], ["current", 2, 0], ["spawn", 1, 1], ["adopted", 1, 1], ["current", 3, 1],
			["start", 1, 2], ["current", 4, 2]]
		for Kind in ["stop", "refused stop", "end", "held end", "pause", "stale"] {
			if Row[3] == 0 && InStr(Kind, "end")
				continue
			Label := Kind . " during " . Row[1] . " " . Row[2]
			W := _LORO_World()
			try {
				W.At(Row[1], _LORO_Withdrawals(W)[Kind], Row[2])
				; A currentness port that turns stale answers its new value at once.
				AssertEqual(false, W.Run(), Label . " refuses the launch")
				AssertEqual(Row[3] == 2 ? 1 : 0, W.Counts.Get("start", 0), Label . " starts nothing further")
				AssertEqual(0, W.Counts.Get("exit", 0), Label . " publishes no exit")
				; A task already gone when its adoption returns is refused as a foreign one.
				if Row[1] != "adopted"
					AssertEqual(0, W.Errors.Length, Label . " is no failure")
				Suspend(false)
				Held := Kind == "refused stop" && Row[3] > 0 || Kind == "held end"
				AssertEqual(Held, W.Owner.HasOwner(), Label)
				W.StopAnswer := true, W.RetireAnswer := true, W.Current := true
				AssertEqual(true, W.Owner.Stop(), Label . " settles")
				AssertEqual(Kind == "held end" ? 2 : 1, W.Counts["retire"], Label . " releases the version once")
			} finally W.Close()
		}
}
Test("owned runtime admission: a source withdrawn at any launch step launches nothing more (ollama-runtime-launch-order)",
	_LORO_WithdrawnDuringLaunch)

_LORO_CriticalCaller() {
	Previous := Critical("On")
	W := _LORO_World()
	try {
		AssertEqual(true, W.Run())
		AssertTrue(A_IsCritical, "a launch gives the caller its Critical back")
		W.Take()
		AssertEqual(true, W.Owner.Stop())
		AssertTrue(A_IsCritical, "and so does a stop")
		AssertEqual("read pid terminate retire", W.Take(), "a stop captures the receipt, ends the task, then releases the files")
		AssertEqual(true, W.Run(), "a settled owner launches again")
		AssertEqual(2, W.Owner.Generation)
		W.Done.Call(5, "", "")
		AssertTrue(A_IsCritical, "and so does a terminal delivery")
		AssertEqual(5, W.ExitCode)
		AssertEqual("", W.CriticalPorts, "every port ran outside it")
	} finally {
		Critical(Previous)
		W.Close()
	}
}
Test("owned runtime admission: a Critical caller keeps its state while ports run free (ollama-runtime-launch-order)", _LORO_CriticalCaller)
