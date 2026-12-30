; tests/unit/core/ui/webview/page_hosting/test_browser_start_states.ahk

; ==============================================================================
; MODULE: Shared Browser Start State Tests
; DESCRIPTION:
; The shared browser environment and its background warm-up: who may start it,
; who waits, what a refusal at each step gives back, and which late answers no
; longer count. Browser promises are doubles that settle when a test says so.
; ==============================================================================

#Requires AutoHotkey v2.0

; A promise a test settles; await answers Value or throws Failure.
class _BSS_Promise {
	Value := 0
	Failure := 0
	HookFails := false
	Done := 0
	Failed := 0
	Waited := []
	onSettled(Done, Failed) {
		if this.HookFails
			throw Error("hook refused")
		this.Done := Done, this.Failed := Failed
	}
	await(TimeoutMs) {
		this.Waited.Push(TimeoutMs)
		if this.Failure
			throw this.Failure
		return this.Value
	}
}

_BSS_Lines(Body) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body()
	finally LoggerClearTestSink()
	return Lines
}

_BSS_Find(Lines, Text) {
	for Line in Lines
		if InStr(Line, Text)
			return Line
	return ""
}

_BSS_Refusal(Action) {
	try Action()
	catch as Err
		return Err.Message
	return ""
}





; =========================================
; =========================================
; ======= 1/ The shared environment =======
; =========================================
; =========================================

; Runs Body on an environment never started, in a profile folder of its own.
_BSS_Environment(Body) {
	global _WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise, _WebView_SharedEnvBackground
	global _WebView_SharedEnvBackgroundAwaiting, _WebView_SharedEnvRetired, WEBVIEW_SHARED_UDIR, WebView2
	HadWebView2 := IsSet(WebView2)
	SavedWebView2 := HadWebView2 ? WebView2 : 0
	Saved := [_WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise,
		_WebView_SharedEnvBackground, _WebView_SharedEnvBackgroundAwaiting, _WebView_SharedEnvRetired, WEBVIEW_SHARED_UDIR]
	_WebView_SharedEnv := 0, _WebView_SharedEnvCreating := false, _WebView_SharedEnvBootPromise := 0
	_WebView_SharedEnvBackground := false, _WebView_SharedEnvBackgroundAwaiting := false
	_WebView_SharedEnvRetired := false
	WEBVIEW_SHARED_UDIR := A_Temp . "\ui_test_bss_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	Folder := WEBVIEW_SHARED_UDIR
	try Body(Folder)
	finally {
		if HadWebView2
			WebView2 := SavedWebView2
		else
			WebView2 := unset
		_WebView_SharedEnv := Saved[1], _WebView_SharedEnvCreating := Saved[2]
		_WebView_SharedEnvBootPromise := Saved[3], _WebView_SharedEnvBackground := Saved[4]
		_WebView_SharedEnvBackgroundAwaiting := Saved[5], _WebView_SharedEnvRetired := Saved[6]
		WEBVIEW_SHARED_UDIR := Saved[7]
		if DirExist(Folder)
			DirDelete(Folder, true)
	}
}

_BSS_FirstOpenBoots(Folder) {
	global _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise, _WebView_SharedEnvRetired
	Asked := []
	Pending := _BSS_Promise()
	Pending.Value := { name: "environment" }
	Create(Arguments*) {
		Asked.Push(Arguments)
		AssertTrue(DirExist(Folder) != "", "the profile folder exists before the browser starts")
		AssertTrue(_WebView_SharedEnvCreating, "a second window sees the boot in progress")
		return Pending
	}
	Lines := _BSS_Lines(() => AssertTrue(WebView_SharedEnvironment("C:\loader.dll", Create) == Pending.Value))
	AssertEqual("0," . Folder . ",,C:\loader.dll", ArrayJoin(Asked[1], ","))
	AssertEqual(15000, Pending.Waited[1], "the first window waits 15 s at most")
	AssertTrue(_BSS_Find(Lines, "Shared WebView2 environment booted in ") != "", "the boot time is logged")
	AssertFalse(_WebView_SharedEnvCreating)
	AssertEqual(0, _WebView_SharedEnvBootPromise)
	AssertTrue(WebView_SharedEnvironment("C:\loader.dll", Create) == Pending.Value, "the next window reuses it")
	AssertEqual(1, Asked.Length, "one browser for the session")
	_WebView_SharedEnvRetired := true
	AssertEqual("Shared browser ownership has retired", _BSS_Refusal(() => WebView_SharedEnvironment("C:\loader.dll", Create)))
}
Test("shared browser: the first window boots it, the next ones reuse it (browser-start-states)",
	(*) => _BSS_Environment(_BSS_FirstOpenBoots))

_BSS_BootRefusals(Folder) {
	global _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise, _WebView_SharedEnv
	Broken(*) {
		throw Error("creation refused")
	}
	AssertEqual("creation refused", _BSS_Refusal(() => WebView_SharedEnvironment("loader", Broken)))
	AssertFalse(_WebView_SharedEnvCreating, "a refused creation lets the next window try")
	Unhooked := _BSS_Promise()
	Unhooked.HookFails := true
	AssertEqual("hook refused", _BSS_Refusal(() => WebView_SharedEnvironment("loader", (*) => Unhooked)))
	AssertFalse(_WebView_SharedEnvCreating, "a promise nobody watches owns nothing")
	AssertEqual(0, _WebView_SharedEnvBootPromise)
	Late := _BSS_Promise()
	Late.Failure := Error("too slow")
	Lines := _BSS_Lines(() => AssertEqual("too slow", _BSS_Refusal(() => WebView_SharedEnvironment("loader", (*) => Late))))
	AssertTrue(InStr(_BSS_Find(Lines, "environment boot failed after "), "too slow") > 0)
	AssertEqual("WebView shared environment is still initializing",
		_BSS_Refusal(() => WebView_SharedEnvironment("loader", Broken)), "the slow boot still owns the profile")
	_WebView_SharedEnvironmentSettled(_BSS_Promise(), true, "foreign")
	AssertTrue(_WebView_SharedEnvCreating, "another promise settles nothing")
	AssertEqual(0, _WebView_SharedEnv)
	Late.Failed.Call("failed at last")
	AssertFalse(_WebView_SharedEnvCreating, "its failure lets the next window try")
	AssertEqual(0, _WebView_SharedEnv, "and publishes nothing")
}
Test("shared browser: a refused boot lets the next window try (browser-start-states)",
	(*) => _BSS_Environment(_BSS_BootRefusals))

_BSS_MissingProfileFolder(Folder) {
	global WEBVIEW_SHARED_UDIR
	WEBVIEW_SHARED_UDIR := "<no such folder>"
	Pending := _BSS_Promise()
	Pending.Value := "environment"
	Lines := _BSS_Lines(() => AssertEqual("environment", WebView_SharedEnvironment("loader", (*) => Pending)))
	AssertTrue(InStr(_BSS_Find(Lines, "Shared WebView2 profile directory could not be created"), "WARN") > 0,
		"the cause of a later refusal is logged where it is known")
}
Test("shared browser: an impossible profile folder is logged (browser-start-states)",
	(*) => _BSS_Environment(_BSS_MissingProfileFolder))

_BSS_BackgroundDispatch(Folder) {
	global _WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise, _WebView_SharedEnvBackground
	global WebView2
	Asked := []
	Pending := _BSS_Promise()
	WebView2 := { CreateEnvironmentAsync: (This, Arguments*) => (Asked.Push(Arguments), Pending) }
	AssertTrue(_WebView_BeginSharedEnvironment("C:\loader.dll") == Pending)
	AssertEqual("0," . Folder . ",,C:\loader.dll", ArrayJoin(Asked[1], ","))
	AssertTrue(DirExist(Folder) != "")
	AssertTrue(_WebView_SharedEnvCreating && _WebView_SharedEnvBackground, "a window may join the background boot")
	AssertTrue(_WebView_BeginSharedEnvironment("C:\loader.dll") == Pending, "one boot, whoever asks")
	AssertEqual(1, Asked.Length)
	Pending.Done.Call("environment")
	AssertEqual("environment", _WebView_SharedEnv)
	AssertFalse(_WebView_SharedEnvCreating || _WebView_SharedEnvBackground)
	AssertEqual("environment", _WebView_BeginSharedEnvironment("C:\loader.dll").await(1000), "a running browser answers at once")
	_WebView_SharedEnv := 0, _WebView_SharedEnvCreating := true
	AssertEqual("Shared environment dispatch is reentrant", _BSS_Refusal(() => _WebView_BeginSharedEnvironment("x")))
	_WebView_SharedEnvCreating := false
	Pending.HookFails := true
	AssertEqual("hook refused", _BSS_Refusal(() => _WebView_BeginSharedEnvironment("x")))
	AssertFalse(_WebView_SharedEnvCreating || _WebView_SharedEnvBackground, "a refused dispatch owns nothing")
	AssertEqual(0, _WebView_SharedEnvBootPromise)
}
Test("shared browser: the background boot is the only one (browser-start-states)",
	(*) => _BSS_Environment(_BSS_BackgroundDispatch))





; ======================================
; ======================================
; ======= 2/ The warm-up's steps =======
; ======================================
; ======================================

; A warm-up whose factories answer the fields of the returned world.
_BSS_Warmup() {
	World := { Log: [], Environment: _BSS_Promise(), Controller: _BSS_Promise(), Asked: "" }
	World.HostFn := () => { Hwnd: 77, Destroy: (*) => World.Log.Push("host destroyed") }
	World.EnvironmentFn := () => World.Environment
	World.ControllerFn := (Environment, Hwnd) => (World.Asked := Environment . "@" . Hwnd, World.Controller)
	World.Owner := WebViewBrowserWarmup(() => World.EnvironmentFn.Call(),
		(Environment, Hwnd) => World.ControllerFn.Call(Environment, Hwnd), () => World.HostFn.Call())
	World.Browser := { IsVisible: true, Close: (*) => World.Log.Push("controller closed") }
	return World
}

_BSS_WarmupRuns() {
	World := _BSS_Warmup(), Owner := World.Owner
	Lines := _BSS_Lines(() => (AssertTrue(Owner.Begin()), World.Environment.Done.Call("env"),
		World.Controller.Done.Call(World.Browser)))
	AssertEqual("env@77", World.Asked, "the controller is made on the hidden window")
	AssertTrue(World.Browser.IsVisible == false, "the retained page is never drawn")
	AssertTrue(Owner.Controller == World.Browser)
	AssertEqual(0, Owner.EnvironmentPromise)
	AssertEqual(0, Owner.ControllerPromise)
	AssertFalse(Owner.ControllerAcquiring)
	AssertTrue(_BSS_Find(Lines, "Shared browser warmup dispatched without awaiting.") != "")
	AssertTrue(RegExMatch(_BSS_Find(Lines, "Shared browser warm in "), "in \d+\.\d{3} ms; cpu=\d+\.\d{3} ms\.") > 0,
		"its cost is logged")
	for Step in ["begin", "environment", "controller"]
		AssertTrue(Owner.MainThreadMs[Step] >= 0 && Owner.MainThreadMs[Step] < 60000, Step . " is a duration")
	AssertFalse(World.Environment.Done.Call("again"), "a second answer changes nothing")
	AssertEqual(0, World.Log.Length)
	AssertTrue(Owner.Stop())
	AssertEqual("controller closed,host destroyed", ArrayJoin(World.Log, ","))
	AssertEqual("Stopped browser warmup cannot restart", _BSS_Refusal(() => Owner.Begin()))
}
Test("browser warm-up: a hidden browser is kept from start to stop (browser-start-states)", _BSS_WarmupRuns)

_BSS_WarmupNeedsFactories() {
	Fn := (*) => 0
	for Arguments in [[0, Fn, Fn], [Fn, "x", Fn], [Fn, Fn, Map()]]
		AssertEqual("Browser warmup factories must be callable",
			_BSS_Refusal(ObjBindMethod(WebViewBrowserWarmup, "Call", Arguments*)))
}
Test("browser warm-up: its three factories are required (browser-start-states)", _BSS_WarmupNeedsFactories)

_BSS_Throwing(Text) {
	Refuse(*) {
		throw Error(Text)
	}
	return Refuse
}

_BSS_WarmupStartRefusals() {
	World := _BSS_Warmup()
	World.HostFn := _BSS_Throwing("no window")
	AssertEqual("no window", _BSS_Refusal(() => World.Owner.Begin()))
	AssertTrue(World.Owner.Stopped)
	for Step in ["create", "hook"] {
		World := _BSS_Warmup()
		if (Step == "create")
			World.EnvironmentFn := _BSS_Throwing("refused")
		else
			World.Environment.HookFails := true
		AssertEqual(Step == "create" ? "refused" : "hook refused", _BSS_Refusal(ObjBindMethod(World.Owner, "Begin")))
		AssertTrue(World.Owner.Stopped, "a refused start is over")
		AssertEqual("host destroyed", ArrayJoin(World.Log, ","), "its hidden window is given back")
		AssertEqual(0, World.Owner.Host)
	}
}
Test("browser warm-up: a refused start gives its window back (browser-start-states)", _BSS_WarmupStartRefusals)

_BSS_WarmupControllerRefusals() {
	World := _BSS_Warmup()
	World.Owner.Begin()
	World.ControllerFn := _BSS_Throwing("no controller")
	Lines := _BSS_Lines(() => AssertFalse(World.Environment.Done.Call("env")))
	AssertTrue(InStr(_BSS_Find(Lines, "Shared browser warmup dispatch failed: no controller."), "ERROR") > 0)
	AssertTrue(World.Owner.Stopped)
	AssertFalse(World.Owner.ControllerAcquiring)
	AssertEqual("host destroyed", ArrayJoin(World.Log, ","))
	World := _BSS_Warmup()
	World.Owner.Begin()
	World.Environment.Done.Call("env")
	Browser := { Close: (*) => World.Log.Push("controller closed") }
	Browser.DefineProp("IsVisible", { set: (This, Value) => Map()["refused"] })
	Lines := _BSS_Lines(() => AssertFalse(World.Controller.Done.Call(Browser)))
	AssertTrue(InStr(_BSS_Find(Lines, "Shared browser warmup visibility failed: "), "ERROR") > 0)
	AssertEqual("controller closed,host destroyed", ArrayJoin(World.Log, ","), "a page that would show is closed")
	AssertEqual(0, World.Owner.Controller)
}
Test("browser warm-up: a refused controller ends it (browser-start-states)", _BSS_WarmupControllerRefusals)

_BSS_WarmupFailures() {
	for Stage in ["environment", "controller"] {
		World := _BSS_Warmup()
		World.Owner.Begin()
		if (Stage == "controller")
			World.Environment.Done.Call("env")
		AssertFalse(World.Owner.Failed(Stage, _BSS_Promise(), "foreign"))
		AssertFalse(World.Owner.Stopped, "another promise's failure is not this one's")
		Source := World.%Stage%
		Reason := Stage == "environment" ? Error("runtime gone") : "plain reason"
		Lines := _BSS_Lines(() => AssertFalse(Source.Failed.Call(Reason)))
		AssertTrue(_BSS_Find(Lines, "Shared browser warmup " . Stage . " failed: "
			. (Stage == "environment" ? "runtime gone." : "plain reason.")) != "")
		AssertTrue(World.Owner.Stopped)
		AssertEqual("host destroyed", ArrayJoin(World.Log, ","), "nothing is left to wait for")
	}
}
Test("browser warm-up: a failed step ends it once (browser-start-states)", _BSS_WarmupFailures)

_BSS_WarmupForeignController() {
	World := _BSS_Warmup()
	World.Owner.Begin()
	World.Environment.Done.Call("env")
	AssertFalse(World.Owner.ControllerReady(_BSS_Promise(), World.Browser), "a controller nobody asked for")
	AssertEqual("controller closed", ArrayJoin(World.Log, ","), "is closed")
	AssertEqual(0, World.Owner.Controller)
	AssertTrue(World.Owner.ControllerPromise == World.Controller, "and the awaited one is still awaited")
	AssertTrue(World.Owner.Stop())
	AssertEqual(1, World.Log.Length, "its window waits for the last answer")
	World.Controller.Done.Call(World.Browser)
	AssertEqual("controller closed,controller closed,host destroyed", ArrayJoin(World.Log, ","))
}
Test("browser warm-up: an unexpected controller is closed (browser-start-states)", _BSS_WarmupForeignController)

_BSS_WarmupEntryPoint(Folder) {
	global WebView2
	Owner := _WebView_BrowserWarmOwner()
	AssertTrue(_WebView_BrowserWarmOwner() == Owner, "one warm-up for the session")
	Saved := [Owner.Started, Owner.Stopped]
	try {
		WebView2 := unset
		Lines := _BSS_Lines(() => AssertFalse(WebView_BeginBrowserWarmup()))
		AssertTrue(_BSS_Find(Lines, "Shared browser warmup skipped: the WebView2 binding is not loaded.") != "")
		WebView2 := {}
		Owner.Started := true, Owner.Stopped := false
		AssertEqual(0, _BSS_Lines(() => AssertFalse(WebView_BeginBrowserWarmup())).Length, "a started one is not started again")
		Owner.Stopped := true
		Lines := _BSS_Lines(() => AssertFalse(WebView_BeginBrowserWarmup()))
		AssertTrue(InStr(_BSS_Find(Lines, "could not start: Stopped browser warmup cannot restart."), "ERROR") > 0)
	} finally Owner.Started := Saved[1], Owner.Stopped := Saved[2]
}
Test("browser warm-up: the boot skips it without a browser (browser-start-states)",
	(*) => _BSS_Environment(_BSS_WarmupEntryPoint))
