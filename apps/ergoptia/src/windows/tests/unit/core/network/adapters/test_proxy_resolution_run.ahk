; tests/unit/core/network/adapters/test_proxy_resolution_run.ahk

; ==============================================================================
; MODULE: Proxy Resolution Run
; DESCRIPTION:
; Drives one automatic proxy resolution from its request to its callback, with the
; resolver child replaced by the test: what the child is given, how its answer is
; read, what a failure, a timeout or a change of settings leaves, and that every
; waiter is answered exactly once. No process starts and no host is reached.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fs\captured_log.ahk

; Short enough for the deadline timer of a finished run to expire inside its test.
global _PROXRUN_TIMEOUT_MS := 25
; Long enough for a strict budget never to be spent by a slow machine.
global _PROXRUN_STRICT_MS := 60000

; The windows settings and the child of one test.
class _ProxRunWorld {
	__New(Settings) {
		this.Settings := Settings
		this.Spawned := []
		this.Inputs := []
		this.Answers := []
		this.Terminations := 0
		this.TerminateResult := true
		this.StartResult := true
		this.Strict := false
	}

	Reader() => this.Settings.Clone()

	Spawn(Executable, Arguments, OnDone) {
		global _SYSTEM_PROXY_PAC_PENDING
		this.Spawned.Push({exe: Executable, args: Arguments, done: OnDone, run: _SYSTEM_PROXY_PAC_PENDING})
		this.Inputs.Push(FileRead(_SYSTEM_PROXY_PAC_PENDING.Capture["TmpFile"], "UTF-8"))
		return {start: (*) => this.Start(), terminate: (*) => (this.Terminations += 1, this.TerminateResult)}
	}

	; A strict run arms its deadline from its remaining budget just after this: none
	; left makes that timer expire with the test, while Settle gives the budget back.
	Start() {
		global SYSTEM_PROXY_RESOLVE_TIMEOUT_MS
		if this.Strict
			SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := 0
		return this.StartResult
	}

	Settle() {
		global SYSTEM_PROXY_RESOLVE_TIMEOUT_MS, _PROXRUN_STRICT_MS
		if this.Strict
			SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := _PROXRUN_STRICT_MS
	}

	Answer(Result) => this.Answers.Push(Result)

	Resolve(Urls, Strict := false, Budget := 0) {
		Accepted := SystemProxy_ResolveAsync(Urls, (Result) => this.Answer(Result), () => this.Reader(),
			(Args*) => this.Spawn(Args*), Strict, Budget)
		this.Settle()
		return Accepted
	}

	; Ends the latest child.
	Finish(ExitCode, Stdout) {
		this.Spawned[this.Spawned.Length].done.Call(ExitCode, Stdout, "")
		this.Settle()
	}
}

_ProxRun_Settings(Proxy := "p:80", Bypass := "skip.example", PacUrl := "http://pac.invalid/p", AutoDetect := false) {
	return Map("auto_detect", AutoDetect, "pac_url", PacUrl, "proxy", Proxy, "bypass", Bypass)
}

; Runs Body(World) with an automatic override, an empty cache and a short deadline,
; then lets the last timers expire and puts the process state back. The timers are
; held during the body unless it waits for one: a slow machine must not end a child
; the body is still using.
_ProxRun_In(Settings, Body, Strict := false, Timers := false) {
	global _SYSTEM_PROXY_PAC_CACHE, _SYSTEM_PROXY_PAC_CONFIG, _SYSTEM_PROXY_PAC_PENDING, _PROXRUN_TIMEOUT_MS
	global SYSTEM_PROXY_RESOLVE_TIMEOUT_MS, HTTP_CURL_CLEANUP_RETRY_MS, _ProxyOverridePublished
	Saved := [_SYSTEM_PROXY_PAC_CACHE, _SYSTEM_PROXY_PAC_CONFIG, _SYSTEM_PROXY_PAC_PENDING,
		SYSTEM_PROXY_RESOLVE_TIMEOUT_MS, HTTP_CURL_CLEANUP_RETRY_MS, _ProxyOverridePublished]
	World := _ProxRunWorld(Settings)
	try {
		_SYSTEM_PROXY_PAC_CACHE := Map(), _SYSTEM_PROXY_PAC_CONFIG := "", _SYSTEM_PROXY_PAC_PENDING := 0
		SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := _PROXRUN_TIMEOUT_MS, HTTP_CURL_CLEANUP_RETRY_MS := 1
		_ProxyOverridePublished := ""
		World.Strict := Strict, World.Settle()
		if !Timers
			Critical("On")
		Body.Call(World)
	} finally {
		Critical("Off")
		World.TerminateResult := true
		Sleep(_PROXRUN_TIMEOUT_MS + 20)
		_SYSTEM_PROXY_PAC_CACHE := Saved[1], _SYSTEM_PROXY_PAC_CONFIG := Saved[2], _SYSTEM_PROXY_PAC_PENDING := Saved[3]
		SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := Saved[4], HTTP_CURL_CLEANUP_RETRY_MS := Saved[5]
		_ProxyOverridePublished := Saved[6]
	}
}





; ====================================
; ====================================
; ======= 1/ A complete answer =======
; ====================================
; ====================================

_ProxRun_Complete(World) {
	global _SYSTEM_PROXY_PAC_CACHE, _SYSTEM_PROXY_PAC_PENDING
	Accepted := World.Resolve(["http://go.example/a?key=1", "http://skip.example/b"])
	AssertTrue(Accepted is Integer && Accepted == 1, "the resolution is accepted")
	AssertEqual(0, World.Answers.Length, "nobody is answered before the child")
	AssertEqual(1, World.Spawned.Length, "one child for both destinations")
	Child := World.Spawned[1]
	AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Child.exe)
	AssertEqual("http://go.example/a?key=1`nhttp://skip.example/b`n", World.Inputs[1], "the child reads the destinations")
	AssertEqual(5, Child.args.Length)
	for Index, Argument in ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command"]
		AssertEqual(Argument, Child.args[Index])
	Input := Child.run.Capture["TmpFile"], Folder := Child.run.Capture["CaptureDir"]
	AssertContains(Child.args[5], "} '" . Input . "'", "the command names the input file")
	AssertFalse(InStr(Child.args[5], "key=1"), "and no destination")

	World.Finish(0, "DIRECT`r`nrelay:81/`r`n")
	AssertEqual(1, World.Answers.Length, "one answer")
	Answer := World.Answers[1]
	AssertEqual("", Answer["http://go.example/a?key=1"], "a direct answer replaces the static proxy")
	AssertEqual("http://relay:81", Answer["http://skip.example/b"], "a named relay gets its scheme")
	AssertTrue(Answer["_proxy_resolved"], "resolved")
	AssertEqual("system_static", Answer["_proxy_receipts"]["http://go.example/a?key=1"]["source"])
	AssertEqual("system_direct", Answer["_proxy_receipts"]["http://skip.example/b"]["source"])
	AssertEqual(0, Answer["_proxy_receipts"]["http://skip.example/b"]["native_error"])
	AssertEqual("", _SYSTEM_PROXY_PAC_CACHE["http://go.example/a?key=1"], "the answers are kept for the session")
	AssertEqual("http://relay:81", _SYSTEM_PROXY_PAC_CACHE["http://skip.example/b"])
	AssertEqual(0, _SYSTEM_PROXY_PAC_PENDING, "the run is over")
	AssertEqual("", FileExist(Input) . DirExist(Folder), "the destinations leave the disk")
	World.Finish(0, "DIRECT`nDIRECT")
	AssertEqual(1, World.Answers.Length, "a second completion answers nobody")

	World.Resolve(["http://go.example/a?key=1"])
	AssertEqual(1, World.Spawned.Length, "a kept answer starts no child")
	AssertEqual("", World.Answers[2]["http://go.example/a?key=1"], "and is given at once")
}
Test("proxy resolution: the child's answers reach the caller once and are kept",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_Complete))

_ProxRun_NoScript(World) {
	Accepted := World.Resolve(["http://go.example/", "http://skip.example/"])
	AssertTrue(Accepted is Integer && Accepted == 1)
	AssertEqual(0, World.Spawned.Length, "nothing to resolve")
	AssertEqual("http://p:80", World.Answers[1]["http://go.example/"])
	AssertEqual("", World.Answers[1]["http://skip.example/"])
	AssertTrue(World.Answers[1]["_proxy_resolved"], "a static setting is an answer")
}
Test("proxy resolution: settings without a script answer at once",
	() => _ProxRun_In(_ProxRun_Settings("p:80", "skip.example", ""), _ProxRun_NoScript))

_ProxRun_Logs(World) {
	Lines := CoreCapturedLog(() => (World.Resolve(["http://a.example/", "http://b.example/"]), World.Finish(0, "DIRECT`nDIRECT")))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[HttpClient]", "Resolving the Windows PAC proxy for 2 destination(s)"), "a start")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[HttpClient]", "Windows PAC proxy resolved for 2 destination(s)"), "its success")
	Lines := CoreCapturedLog(() => (World.Resolve(["http://c.example/"]), World.Finish(7, "")))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[HttpClient]", "resolution failed (exit 7); using the static proxy settings"),
		"a failure names the exit code")
	AssertEqual(0, CoreCapturedLogCount(Lines, "c.example"), "and no destination")
}
Test("proxy resolution: a run logs its start and its end", () => _ProxRun_In(_ProxRun_Settings(), _ProxRun_Logs))





; ===========================
; ===========================
; ======= 2/ Failures =======
; ===========================
; ===========================

_ProxRun_BadAnswers(World) {
	global _SYSTEM_PROXY_PAC_CACHE
	for Row in [[1, "DIRECT"], [0, ""], [0, "DIRECT`nDIRECT"], [0, "ftp://relay"]] {
		World.Resolve(["http://go.example/"])
		World.Finish(Row[1], Row[2])
		AssertEqual(A_Index, World.Answers.Length, "a failure still answers")
		AssertFalse(World.Answers[A_Index]["_proxy_resolved"], "unresolved, case " . A_Index)
		AssertEqual("http://p:80", World.Answers[A_Index]["http://go.example/"], "the static proxy stays, case " . A_Index)
		AssertEqual(0, _SYSTEM_PROXY_PAC_CACHE.Count, "nothing is kept, case " . A_Index)
	}
}
Test("proxy resolution: a failed or unreadable answer keeps the static proxy",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_BadAnswers))

_ProxRun_NoChild(World) {
	global _SYSTEM_PROXY_PAC_PENDING
	World.StartResult := false
	Accepted := World.Resolve(["http://go.example/"])
	AssertTrue(Accepted is Integer && Accepted == 1)
	AssertEqual(1, World.Answers.Length, "a child that does not start answers at once")
	AssertFalse(World.Answers[1]["_proxy_resolved"])
	AssertEqual(0, _SYSTEM_PROXY_PAC_PENDING, "and leaves no run")
	SystemProxy_ResolveAsync(["http://go.example/"], (Result) => World.Answer(Result), () => World.Reader(), (*) => 0)
	AssertFalse(World.Answers[2]["_proxy_resolved"], "no child at all")
	World.Resolve(["http://go.example/`tkey"])
	AssertEqual(1, World.Spawned.Length, "a destination with a control character starts no child")
	AssertFalse(World.Answers[3]["_proxy_resolved"])
}
Test("proxy resolution: a child that cannot start is an answer too",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_NoChild))

_ProxRun_Timeout(World) {
	World.Resolve(["http://go.example/"])
	Sleep(_PROXRUN_TIMEOUT_MS + 20)
	AssertEqual(1, World.Terminations, "the child is ended at the deadline")
	AssertEqual(1, World.Answers.Length, "and the caller answered")
	AssertFalse(World.Answers[1]["_proxy_resolved"])
	World.Finish(0, "DIRECT")
	AssertEqual(1, World.Answers.Length, "a late completion answers nobody")
}
Test("proxy resolution: the deadline ends the child and answers",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_Timeout, false, true))

_ProxRun_RefusedTermination(World) {
	World.TerminateResult := false
	World.Resolve(["http://go.example/"])
	Run := World.Spawned[1].run
	Lines := CoreCapturedLog(() => (_SystemProxy_PacDeadline(Run), _SystemProxy_PacDeadline(Run)))
	AssertEqual(2, World.Terminations, "each deadline tries again")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [HttpClient]", "has not acknowledged retirement"), "said once")
	AssertEqual(0, World.Answers.Length, "a child that may live answers nobody")
	; The child ends by itself: what it printed after its deadline is not trusted.
	World.Finish(0, "DIRECT")
	AssertEqual(1, World.Answers.Length)
	AssertFalse(World.Answers[1]["_proxy_resolved"], "a late answer is not a resolution")
	AssertEqual("http://p:80", World.Answers[1]["http://go.example/"])
	_SystemProxy_PacDeadline(Run)
	AssertEqual(2, World.Terminations, "a finished run is not ended again")
}
Test("proxy resolution: a child that refuses to end is retried and its answer refused",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_RefusedTermination))

_ProxRun_InputCleanup(World) {
	Run := {Capture: 0}
	Answer := _SystemProxy_CleanupInput(Run)
	AssertTrue(Answer is Integer && Answer == 1, "nothing was staged")
	Folder := A_Temp . "\ergopti_proxrun_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	FileAppend("http://h/?key=1", Folder . "\input")
	Run.Capture := Map("TmpFile", Folder . "\input", "CaptureDir", Folder)
	Held := FileOpen(Folder . "\input", "r-d")
	Refused := _SystemProxy_CleanupInput(Run)
	Held.Close()
	AssertTrue(Refused is Integer && Refused == 0, "an input in use is not removed")
	AssertTrue(Run.Capture is Map, "and stays owned")
	AssertEqual(1, _SystemProxy_CleanupInput(Run), "once free it is")
	AssertEqual(0, Run.Capture)
	AssertEqual("", DirExist(Folder), "with its folder")

	; A folder where the input should be is refused outright: said once.
	DirCreate(Folder . "\input")
	Run.Capture := Map("TmpFile", Folder . "\input", "CaptureDir", Folder)
	Lines := CoreCapturedLog(() => (_SystemProxy_CleanupInput(Run), _SystemProxy_CleanupInput(Run)))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [HttpClient]", "input cleanup was refused"))
	AssertTrue(Run.Capture is Map, "it stays owned")
	Run.Capture := 0
	DirDelete(Folder, true)
}
Test("proxy resolution: the destinations are removed as soon as they are free",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_InputCleanup))

_ProxRun_ThrowingCallback(World) {
	Lines := CoreCapturedLog(() => (
		SystemProxy_ResolveAsync(["http://go.example/"], (*) => _ProxRun_Raise(), () => World.Reader(), (Args*) => World.Spawn(Args*)),
		World.Finish(0, "DIRECT")))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [HttpClient]", "System proxy callback threw"), "the caller's bug is logged")
}
_ProxRun_Raise() {
	throw Error("caller")
}
Test("proxy resolution: a callback that throws is logged", () => _ProxRun_In(_ProxRun_Settings(), _ProxRun_ThrowingCallback))





; ==========================
; ==========================
; ======= 3/ Waiters =======
; ==========================
; ==========================

_ProxRun_Queue(World) {
	World.Resolve(["http://one.example/"])
	Accepted := World.Resolve(["http://two.example/"])
	AssertTrue(Accepted is Integer && Accepted == 1, "a second caller waits")
	AssertEqual(1, World.Spawned.Length, "one child at a time")
	World.Finish(0, "relay:1")
	AssertEqual(1, World.Answers.Length, "the first caller has its answer")
	AssertEqual("http://relay:1", World.Answers[1]["http://one.example/"])
	AssertEqual(2, World.Spawned.Length, "then the second child starts")
	AssertEqual("http://two.example/`n", World.Inputs[2])
	World.Finish(0, "relay:2")
	AssertEqual("http://relay:2", World.Answers[2]["http://two.example/"])
}
Test("proxy resolution: callers wait for the child under way, then get their own",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_Queue))

_ProxRun_ChangedSettings(World) {
	global _SYSTEM_PROXY_PAC_CACHE
	World.Resolve(["http://go.example/"])
	_SystemProxy_RefreshCache(_ProxRun_Settings("other:80"))
	World.Finish(0, "relay:1")
	AssertEqual("http://relay:1", World.Answers[1]["http://go.example/"], "the caller has its answer")
	AssertEqual(0, _SYSTEM_PROXY_PAC_CACHE.Count, "an answer to the former settings is not kept")
}
Test("proxy resolution: an answer to former settings is not kept",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_ChangedSettings))

_ProxRun_BestAnswerStartsOne(World) {
	Read := () => World.Reader(), Spawn := (Args*) => World.Spawn(Args*)
	AssertEqual("http://p:80", SystemProxy_ForUrl("http://go.example/", Read, Spawn), "the static proxy until then")
	AssertEqual(1, World.Spawned.Length, "the script is asked for the next request")
	AssertEqual("http://go.example/`n", World.Inputs[1])
	World.Finish(0, "relay:1")
	AssertEqual("http://relay:1", SystemProxy_ForUrl("http://go.example/", Read, Spawn), "which has its answer")
	AssertEqual(1, World.Spawned.Length, "without another child")
}
Test("proxy resolution: the best answer known now asks the script for the next one",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_BestAnswerStartsOne))





; ====================================
; ====================================
; ======= 4/ Strict resolution =======
; ====================================
; ====================================

_ProxRun_Native(Kind, Fields*) {
	Item := Map("kind", '"' . Kind . '"', "ok", "true", "native_error", "0", "access_type", "1", "proxy", '""', "bypass", '""')
	loop Fields.Length // 2
		Item[Fields[2 * A_Index - 1]] := Fields[2 * A_Index]
	Text := ""
	for Name, Value in Item
		Text .= (Text == "" ? "" : ",") . '"' . Name . '":' . Value
	return "{" . Text . "}"
}

_ProxRun_Receipt(Items*) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : ",") . Item
	return '{"version":1,"status":"completed","results":[' . Text . ']}'
}

_ProxRun_Strict(World) {
	global _SYSTEM_PROXY_PAC_CACHE, _SharedDir, _VendorDir
	_SystemProxy_RefreshCache(World.Settings)
	_SYSTEM_PROXY_PAC_CACHE["http://a.example/"] := "http://kept:1"
	Before := DllCall("Kernel32\GetTickCount64", "UInt64")
	World.Resolve(["http://a.example/", "http://b.example/"], true, Map("start", A_TickCount))
	AssertEqual(1, World.Spawned.Length, "a kept answer is not a strict one")
	Child := World.Spawned[1], Count := Child.args.Length
	AssertEqual("-File", Child.args[Count - 3])
	AssertEqual(_VendorDir . "\ergopti_system_proxy_worker.ps1", Child.args[Count - 2])
	AssertEqual("-InputPath", Child.args[Count - 1])
	AssertEqual(Child.run.Capture["TmpFile"], Child.args[Count])
	Input := JsonParse(World.Inputs[1])
	AssertEqual(1, Input["version"])
	AssertTrue(Input["auto_detect"] is Integer && Input["auto_detect"] == 1, "detection as the settings say")
	AssertEqual("http://pac.invalid/p", Input["pac_url"])
	AssertEqual(_SharedDir . "\core\network\data\proxy_policy.json", Input["policy_path"])
	AssertEqual(_SharedDir . "\updater\data\defaults.json", Input["updater_defaults_path"])
	AssertTrue(Input["deadline_tick"] >= Before, "the deadline is ahead")
	AssertEqual(2, Input["urls"].Length)
	AssertEqual("http://a.example/", Input["urls"][1])
	AssertEqual("http://b.example/", Input["urls"][2])
	World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy"),
		_ProxRun_Native("named_proxy", "access_type", "3", "proxy", '"n:8"')))
	Answer := World.Answers[1]
	AssertTrue(Answer["_proxy_resolved"])
	AssertEqual("", Answer["http://a.example/"])
	AssertEqual("native_direct", Answer["_proxy_receipts"]["http://a.example/"]["source"])
	AssertEqual("http://n:8", Answer["http://b.example/"])
	AssertEqual("native_proxy", Answer["_proxy_receipts"]["http://b.example/"]["source"])
	AssertEqual("http://kept:1", _SYSTEM_PROXY_PAC_CACHE["http://a.example/"], "a strict answer is not kept for others")
}
Test("proxy resolution: a strict run gives the child its settings and reads its receipt",
	() => _ProxRun_In(_ProxRun_Settings("p:80", "", "http://pac.invalid/p", true), _ProxRun_Strict, true))

_ProxRun_StrictRefusals(World) {
	World.Resolve(["http://a.example/"], true, Map("start", A_TickCount - _PROXRUN_STRICT_MS))
	AssertEqual(0, World.Spawned.Length, "a spent budget starts no child")
	AssertFalse(World.Answers[1]["_proxy_resolved"], "and is no resolution")
	Budget := Map("start", A_TickCount)
	Lines := CoreCapturedLog(() => (World.Resolve(["http://a.example/"], true, Budget), World.Finish(0, "[]")))
	AssertFalse(World.Answers[2]["_proxy_resolved"], "a receipt that is none")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "Native automatic proxy receipt was refused"))
	AssertEqual(1, CoreCapturedLogCount(Lines, "Native automatic proxy admission failed (exit 0)"))
	World.Resolve(["http://a.example/"], true, Budget)
	World.Finish(1, _ProxRun_Receipt(_ProxRun_Native("no_proxy")))
	AssertFalse(World.Answers[3]["_proxy_resolved"], "a child that failed")
}
Test("proxy resolution: a strict run refuses a spent budget and a damaged receipt",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_StrictRefusals, true))

_ProxRun_StrictSettingsMoved(World) {
	Budget := Map("start", A_TickCount)
	World.Resolve(["http://a.example/"], true, Budget)
	World.Settings["proxy"] := "moved:80"
	World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy")))
	AssertEqual(0, World.Answers.Length, "the settings moved: the answer is not given")
	AssertEqual(2, World.Spawned.Length, "the question is asked again")
	World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy")))
	AssertTrue(World.Answers[1]["_proxy_resolved"], "and answered under the settings in force")

	World.Resolve(["http://a.example/"], true, Budget)
	World.Settings := 0
	World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy")))
	AssertEqual(3, World.Spawned.Length, "unreadable settings ask nothing again")
	AssertFalse(World.Answers[2]["_proxy_resolved"], "and resolve nothing")
}
Test("proxy resolution: a strict answer holds only for the settings still in force",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_StrictSettingsMoved, true))





; =================================
; =================================
; ======= 5/ Native answers =======
; =================================
; =================================

; "proxy|source|error" of one destination, or the refusal's type.
_ProxRun_Read(Settings, Url, Text) {
	Run := {Urls: [Url], Config: Settings}
	try Answers := _SystemProxy_ParseNativeAnswers(Run, Text, &Metadata)
	catch as Err
		return Type(Err) . (Metadata.Has(Url) ? "|" . Metadata[Url]["source"] . "|" . Metadata[Url]["native_error"] : "")
	return Answers[Url] . "|" . Metadata[Url]["source"] . "|" . Metadata[Url]["native_error"]
}

_ProxRun_NativeKinds() {
	Url := "http://go.example/", Settings := _ProxRun_Settings()
	for Row in [[_ProxRun_Native("no_proxy"), "|native_direct|0"],
			[_ProxRun_Native("named_proxy", "access_type", "3", "proxy", '"n:8"'), "http://n:8|native_proxy|0"],
			[_ProxRun_Native("named_proxy", "access_type", "3", "proxy", '"n:8"', "bypass", '"*.example"'), "|native_bypass|0"],
			[_ProxRun_Native("named_proxy", "access_type", "3", "proxy", '"n:8"', "bypass", '"other"'), "http://n:8|native_proxy|0"],
			[_ProxRun_Native("named_proxy", "access_type", "3", "proxy", '"n:8"', "bypass", '"<-loopback>"'), "http://n:8|native_proxy|0"]]
		AssertEqual(Row[2], _ProxRun_Read(Settings, Url, _ProxRun_Receipt(Row[1])), Row[1])
	for Item in [_ProxRun_Native("no_proxy", "access_type", "3"), _ProxRun_Native("no_proxy", "proxy", '"n:8"'),
			_ProxRun_Native("named_proxy", "access_type", "1", "proxy", '"n:8"'), _ProxRun_Native("named_proxy", "access_type", "3"),
			_ProxRun_Native("other"), _ProxRun_Native("no_proxy", "ok", "false"),
			_ProxRun_Native("named_proxy", "access_type", "3", "proxy", '"n:8;m:9"')]
		AssertEqual("ValueError|native_refused|0", _ProxRun_Read(Settings, Url, _ProxRun_Receipt(Item)), "refused: " . Item)
	AssertEqual("ValueError|native_refused|5", _ProxRun_Read(Settings, Url,
		_ProxRun_Receipt(_ProxRun_Native("no_proxy", "native_error", "5"))), "an error code is kept for the diagnosis")
}
Test("native proxy receipt: each access type and its refusals", _ProxRun_NativeKinds)

_ProxRun_NativeShape() {
	Url := "http://go.example/", Settings := _ProxRun_Settings(), Good := _ProxRun_Native("no_proxy")
	for Text in ["[]", '{"version":2,"status":"completed","results":[' . Good . ']}',
			'{"version":1,"status":"started","results":[' . Good . ']}', '{"version":1,"status":"completed","results":{}}',
			'{"version":1,"status":"completed"}', _ProxRun_Receipt(), _ProxRun_Receipt(Good, Good), _ProxRun_Receipt("1"),
			_ProxRun_Receipt(_ProxRun_Native("no_proxy", "proxy", "0")), _ProxRun_Receipt(_ProxRun_Native("no_proxy", "bypass", "0")),
			_ProxRun_Receipt(_ProxRun_Native("no_proxy", "proxy", '"a\u0007"')),
			_ProxRun_Receipt(_ProxRun_Native("no_proxy", "bypass", '"a\u0007"')),
			_ProxRun_Receipt(_ProxRun_Native("no_proxy", "native_error", "-1")),
			_ProxRun_Receipt(_ProxRun_Native("no_proxy", "native_error", '"0"'))]
		AssertEqual("ValueError", _ProxRun_Read(Settings, Url, Text), "refused: " . Text)
}
Test("native proxy receipt: a receipt of another shape is refused whole", _ProxRun_NativeShape)

_ProxRun_NativeAbsence() {
	Url := "http://go.example/"
	Absent := (Fields*) => _ProxRun_Receipt(_ProxRun_Native("no_auto_proxy", "ok", "false", "native_error", "12180",
		"access_type", "0", "stage", '"lookup"', Fields*))
	AssertEqual("http://p:80|wpad_absent_static|12180", _ProxRun_Read(_ProxRun_Settings("p:80", "", "", true), Url, Absent()),
		"no script found: the static proxy")
	AssertEqual("|wpad_absent_direct|12180", _ProxRun_Read(_ProxRun_Settings("", "", "", true), Url, Absent()),
		"no script found and no proxy: direct")
	AssertEqual("ValueError|native_refused|12180", _ProxRun_Read(_ProxRun_Settings("p:80", "", "http://pac.invalid/", true),
		Url, Absent()), "a configured script never falls back")
	AssertEqual("ValueError|native_refused|12180", _ProxRun_Read(_ProxRun_Settings("p:80", "", "", false), Url, Absent()),
		"detection was not asked for")
	for Fields in [["ok", "true"], ["stage", '"open"'], ["access_type", "1"], ["proxy", '"n:8"'], ["bypass", '"b"']]
		AssertEqual("ValueError|native_refused|12180", _ProxRun_Read(_ProxRun_Settings("p:80", "", "", true), Url,
			Absent(Fields*)), "a contradictory absence: " . Fields[1])
	AssertEqual("ValueError|native_refused|12167", _ProxRun_Read(_ProxRun_Settings("p:80", "", "", true), Url,
		Absent("native_error", "12167")), "another error is no absence")
}
Test("native proxy receipt: only a proven absent script falls back to the settings", _ProxRun_NativeAbsence)





; ======================================
; ======================================
; ======= 6/ One request's route =======
; ======================================
; ======================================

_ProxRun_Route(World) {
	Routes := [], Exported := Map()
	Env := (Name) => Exported.Get(Name, "")
	Ask := (Url) => (SystemProxy_ResolveCurlAsync(Url, (Route) => Routes.Push(Route), () => World.Reader(),
		(Args*) => World.Spawn(Args*), Env), World.Settle())
	Ask("http://go.example/")
	AssertEqual(1, World.Spawned.Length, "the script is asked")
	World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("named_proxy", "access_type", "3", "proxy", '"n:8"')))
	Route := Routes[1]
	AssertTrue(Route["ok"], "a route")
	AssertFalse(Route["inherit"], "selected here, not exported")
	AssertEqual("http://n:8", Route["proxy"])
	AssertEqual("native_proxy", Route["source"])
	AssertEqual(0, Route["native_error"])
	AssertTrue(Route["current"].Call(), "still the route of these settings")
	Exported["all_proxy"] := "http://e:1"
	AssertFalse(Route["current"].Call(), "an exported relay now wins")
	Exported.Clear(), World.Settings["bypass"] := "moved"
	AssertFalse(Route["current"].Call(), "the settings moved")

	Ask("http://go.example/")
	World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy", "native_error", "12007")))
	AssertFalse(Routes[2]["ok"], "a refused lookup is no route")
	AssertEqual("native_refused", Routes[2]["source"])
	AssertEqual(12007, Routes[2]["native_error"], "and says which error Windows gave")
	AssertEqual("", Routes[2]["proxy"], "the settings name no proxy")

	Exported["HTTPS_PROXY"] := "http://e:1"
	Ask("https://go.example/")
	AssertTrue(Routes[3]["ok"] && Routes[3]["inherit"], "an exported relay is inherited")
	AssertEqual("environment", Routes[3]["source"])
	AssertEqual("", Routes[3]["proxy"], "and its address is not copied")
	Ask("http://localhost:1/")
	AssertTrue(Routes[4]["ok"] && !Routes[4]["inherit"], "this machine is direct")
	AssertEqual("loopback", Routes[4]["source"])
	AssertEqual("", Routes[4]["proxy"])
}
Test("proxy route: loopback, then an exported relay, then the system's answer",
	() => _ProxRun_In(_ProxRun_Settings("", "", "http://pac.invalid/p"), _ProxRun_Route, true))

_ProxRun_OverrideAnswers(World) {
	global _ProxyOverridePublished
	Urls := ["http://go.example/", "http://localhost/"]
	_ProxyOverridePublished := "http://o:9"
	World.Resolve(Urls)
	Answer := World.Answers[1]
	AssertEqual("http://o:9", Answer[Urls[1]])
	AssertEqual("", Answer[Urls[2]], "this machine stays direct")
	AssertEqual("override", Answer["_proxy_receipts"][Urls[1]]["source"])
	AssertEqual(0, Answer["_proxy_receipts"][Urls[1]]["native_error"])
	AssertTrue(Answer["_proxy_resolved"])
	AssertEqual("override", Answer["_proxy_config_identity"])
	_ProxyOverridePublished := "invalid"
	World.Resolve(Urls)
	AssertFalse(World.Answers[2]["_proxy_resolved"], "a refused override resolves nothing")
	AssertEqual("override_refused", World.Answers[2]["_proxy_receipts"][Urls[1]]["source"])
	AssertEqual("", World.Answers[2][Urls[1]], "and names no relay")
	AssertEqual(0, World.Spawned.Length, "the system is never asked")
	_ProxyOverridePublished := ""
	Automatic := _SystemProxy_OverrideAnswer(Urls)
	AssertTrue(Automatic is Integer && Automatic == 0, "automatic leaves the choice to the system")
}
Test("proxy route: an override answers every destination at once",
	() => _ProxRun_In(_ProxRun_Settings(), _ProxRun_OverrideAnswers))
