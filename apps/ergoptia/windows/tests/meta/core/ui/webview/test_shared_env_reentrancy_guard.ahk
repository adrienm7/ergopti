; tests/meta/core/ui/webview/test_shared_env_reentrancy_guard.ahk

; ==============================================================================
; MODULE: WebView2 Shared-Environment Reentrancy Guard Meta Test
; DESCRIPTION:
; Regression guard for finding F36: WebView_SharedEnvironment's guard used to
; be checked/assigned only around the blocking await() call. Promise.await()
; explicitly pumps the Windows message queue while blocked, so a second
; WebView2 host opened during the first's boot could reach the unguarded
; check before the first published its result, issuing a second
; CreateEnvironmentAsync against the same locked user-data folder.
;
; The fix sets _WebView_SharedEnvCreating BEFORE the await begins (not just
; around it) and makes a second caller poll until the flag clears instead of
; racing its own CreateEnvironmentAsync call. This is a meta-static test
; because there is no live WebView2/COM runtime in the headless test harness
; to drive a genuine concurrent boot (same class as SendInstant's clipboard
; reentrancy guard).
;
; SCOPE: source introspection of core/ui/engine/webview/utils.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0




; ==================================================
; ==================================================
; ======= 1/ Reentrancy-guard assertions ===========
; ==================================================
; ==================================================

_WSERG_AssertGuardDeclared() {
	Body := _DriverFuncBody("WebView_SharedEnvironment")
	Assert(Body != "", "WebView_SharedEnvironment must exist in core/ui/engine/webview/utils.ahk")
	Assert(InStr(Body, "_WebView_SharedEnvCreating") > 0,
		"WebView_SharedEnvironment must declare/use a _WebView_SharedEnvCreating reentrancy guard (webview-shared-env-reentrancy)")
}
Test("webview_utils: WebView_SharedEnvironment declares a shared-env creation guard (webview-shared-env-reentrancy)",
	_WSERG_AssertGuardDeclared)

_WSERG_AssertFlagSetBeforeAwait() {
	Body := _DriverFuncBody("WebView_SharedEnvironment")

	SetPos := InStr(Body, "_WebView_SharedEnvCreating := true")
	Assert(SetPos > 0,
		"WebView_SharedEnvironment must set _WebView_SharedEnvCreating := true BEFORE calling CreateEnvironmentAsync (webview-shared-env-reentrancy)")

	AwaitPos := InStr(Body, "CreateEnvironmentAsync(")
	Assert(AwaitPos > 0, "WebView_SharedEnvironment must still call CreateEnvironmentAsync(...)")

	Assert(SetPos < AwaitPos,
		"WebView_SharedEnvironment must arm the guard BEFORE the await() call begins, not just around it -- await() pumps the message queue while blocked, so a second caller must see the flag before CreateEnvironmentAsync is dispatched (webview-shared-env-reentrancy)")
}
Test("webview_utils: creation guard is armed BEFORE CreateEnvironmentAsync/await, not just around it (webview-shared-env-reentrancy)",
	_WSERG_AssertFlagSetBeforeAwait)

_WSERG_AssertSecondCallerFailsFastInsteadOfDeadlocking() {
	Body := _DriverFuncBody("WebView_SharedEnvironment")

	GuardCheckPos := InStr(Body, "if _WebView_SharedEnvCreating")
	Assert(GuardCheckPos > 0,
		"WebView_SharedEnvironment must check 'if _WebView_SharedEnvCreating' for a second caller arriving mid-boot (webview-shared-env-reentrancy)")

	AwaitPos := InStr(Body, "CreateEnvironmentAsync(")
	Assert(GuardCheckPos < AwaitPos,
		"WebView_SharedEnvironment: the in-progress check must precede CreateEnvironmentAsync so a second caller cannot race it (webview-shared-env-reentrancy)")

	; A nested thread that sleeps here blocks the first await from receiving its
	; completion. The second open must return through its existing fallback.
	GuardBody := SubStr(Body, GuardCheckPos, AwaitPos - GuardCheckPos)
	Assert(!InStr(GuardBody, "Sleep("),
		"WebView_SharedEnvironment must not Sleep in a re-entrant creation branch (webview-shared-env-reentrancy)")
	Assert(InStr(GuardBody, 'throw Error("WebView shared environment is still initializing")') > 0,
		"a second opener must fail fast to its existing fallback rather than deadlock the first environment boot")
}
Test("webview_utils: a second caller fails fast instead of deadlocking shared-environment boot (webview-shared-env-reentrancy)",
	_WSERG_AssertSecondCallerFailsFastInsteadOfDeadlocking)

_WSERG_AssertGuardClearedInFinally() {
	Body := _DriverFuncBody("WebView_SharedEnvironment")
	Assert(InStr(Body, "finally") > 0,
		"WebView_SharedEnvironment must close synchronous setup ownership in a finally block")

	; The foreground join also has a finally; creation owns the last one.
	FinallyPos := InStr(Body, "} finally {", true, -1)
	Assert(FinallyPos > 0, "creation must retain its terminal finally block")
	FinallyBody := SubStr(Body, FinallyPos, 300)
	OwnerCheck := InStr(FinallyBody, "_WebView_SharedEnvBootPromise == 0")
	ClearGuard := InStr(FinallyBody, "_WebView_SharedEnvCreating := false")
	Assert(OwnerCheck > 0 && ClearGuard > OwnerCheck,
		"the finally block must release the guard only when no asynchronous promise owner survives")
}
Test("webview_utils: synchronous setup failure releases an unowned creation guard (webview-shared-env-reentrancy)",
	_WSERG_AssertGuardClearedInFinally)

global _WSERG_TIMEOUT_SEEN := -1
global _WSERG_FAKE_PROMISE := 0
global _WSERG_CREATE_CALLS := 0

class _WSERG_NeverCompletes {
	SuccessFn := 0
	FailureFn := 0

	onSettled(SuccessFn, FailureFn) {
		this.SuccessFn := SuccessFn
		this.FailureFn := FailureFn
	}

	await(TimeoutMs) {
		global _WSERG_TIMEOUT_SEEN
		_WSERG_TIMEOUT_SEEN := TimeoutMs
		throw TimeoutError("fixture timeout")
	}

	Resolve(Value) {
		this.SuccessFn.Call(Value)
	}
}

_WSERG_CreateNeverCompletes(*) {
	global _WSERG_FAKE_PROMISE, _WSERG_CREATE_CALLS
	_WSERG_CREATE_CALLS += 1
	_WSERG_FAKE_PROMISE := _WSERG_NeverCompletes()
	return _WSERG_FAKE_PROMISE
}

_WSERG_SharedBootHasFiniteDeadline() {
	global _WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise
	global WEBVIEW_SHARED_ENV_BOOT_TIMEOUT_MS, _WSERG_TIMEOUT_SEEN, _WSERG_FAKE_PROMISE
	global _WSERG_CREATE_CALLS
	PreviousEnv := _WebView_SharedEnv
	PreviousCreating := _WebView_SharedEnvCreating
	PreviousPromise := _WebView_SharedEnvBootPromise
	_WebView_SharedEnv := 0
	_WebView_SharedEnvCreating := false
	_WebView_SharedEnvBootPromise := 0
	_WSERG_TIMEOUT_SEEN := -1
	_WSERG_FAKE_PROMISE := 0
	_WSERG_CREATE_CALLS := 0
	TimedOut := false
	try {
		try WebView_SharedEnvironment("fixture-loader", _WSERG_CreateNeverCompletes)
		catch as Err
			TimedOut := Err is TimeoutError
		Assert(TimedOut, "a missing WebView2 completion must propagate a timeout")
		Assert(WEBVIEW_SHARED_ENV_BOOT_TIMEOUT_MS is Integer
			&& WEBVIEW_SHARED_ENV_BOOT_TIMEOUT_MS > 0,
			"the shared environment boot timeout must be a positive named constant")
		AssertEqual(WEBVIEW_SHARED_ENV_BOOT_TIMEOUT_MS, _WSERG_TIMEOUT_SEEN,
			"the actual Promise wait must receive the shared environment boot budget")
		AssertEqual(0, _WebView_SharedEnv,
			"a timed-out environment must never publish a cache entry")
		AssertTrue(_WebView_SharedEnvCreating,
			"a timed-out but live COM operation must retain creation ownership")
		Assert(_WebView_SharedEnvBootPromise == _WSERG_FAKE_PROMISE,
			"the exact timed-out promise must block a duplicate environment boot")
		SecondRefused := false
		try WebView_SharedEnvironment("fixture-loader", _WSERG_CreateNeverCompletes)
		catch
			SecondRefused := true
		Assert(SecondRefused && _WSERG_CREATE_CALLS == 1,
			"a second opener must fail fast without starting another environment")
		ResolvedEnv := {name: "fixture-environment"}
		_WSERG_FAKE_PROMISE.Resolve(ResolvedEnv)
		Assert(_WebView_SharedEnv == ResolvedEnv,
			"a late successful terminal must publish the reusable environment")
		AssertFalse(_WebView_SharedEnvCreating,
			"the real terminal must release shared creation ownership")
		AssertEqual(0, _WebView_SharedEnvBootPromise,
			"the terminal must retire the exact promise owner")
	} finally {
		_WebView_SharedEnv := PreviousEnv
		_WebView_SharedEnvCreating := PreviousCreating
		_WebView_SharedEnvBootPromise := PreviousPromise
	}
}
Test("webview_utils: shared environment boot has a finite deadline "
	. "(webview-shared-env-unbounded-await)",
	_WSERG_SharedBootHasFiniteDeadline)

_WSERG_WarmupFixture() {
	State := {Env: _WSERG_NeverCompletes(), ControllerPromise: _WSERG_NeverCompletes(),
		Calls: [], EnvironmentCalls: 0, ControllerCalls: 0}
	State.Controller := {IsVisible: true, Close: (*) => State.Calls.Push("close")}
	Owner := WebViewBrowserWarmup(
		(*) => (State.EnvironmentCalls += 1, State.Env),
		(Env, Hwnd) => (State.ControllerCalls += 1, State.ControllerPromise),
		(*) => {Hwnd: 123, Destroy: (*) => State.Calls.Push("destroy")})
	return {Owner: Owner, State: State}
}

_WSERG_AsyncWarmupOwnsOneChain() {
	Fixture := _WSERG_WarmupFixture()
	Owner := Fixture.Owner
	State := Fixture.State
	try {
		AssertTrue(Owner.Begin())
		AssertFalse(Owner.Begin())
		AssertEqual(1, State.EnvironmentCalls)
		AssertEqual(0, State.ControllerCalls, "Begin never awaits its unresolved environment")
		State.Env.Resolve({})
		AssertEqual(1, State.ControllerCalls)
		AssertEqual(0, State.Calls.Length)
		State.ControllerPromise.Resolve(State.Controller)
		AssertFalse(State.Controller.IsVisible)
		AssertTrue(Owner.Controller == State.Controller)
		AssertTrue(Owner.Stop())
		AssertFalse(Owner.Stop())
		AssertEqual("close", State.Calls[1])
		AssertEqual("destroy", State.Calls[2], "host remains alive until controller Close")
		AssertEqual(2, State.Calls.Length, "retirement runs once")
	} finally Owner.Stop()
}
Test("webview_utils: browser warmup dispatches one async retained chain (webview-browser-warmup)",
	_WSERG_AsyncWarmupOwnsOneChain)

_WSERG_WarmupLateCompletion() {
	for StopAt in ["environment", "controller"] {
		Fixture := _WSERG_WarmupFixture()
		Owner := Fixture.Owner
		State := Fixture.State
		try {
			Owner.Begin()
			if StopAt == "controller"
				State.Env.Resolve({})
			Owner.Stop()
			if StopAt == "environment" {
				State.Env.Resolve({})
				AssertEqual(0, State.ControllerCalls, "late environment cannot create another native owner")
				AssertEqual("destroy", State.Calls[1])
			} else {
				AssertEqual(0, State.Calls.Length, "pending controller retains its hidden HWND")
				State.ControllerPromise.Resolve(State.Controller)
				AssertEqual("close", State.Calls[1])
				AssertEqual("destroy", State.Calls[2])
			}
			AssertEqual(0, Owner.Controller, "late completion cannot publish a retained controller")
		} finally Owner.Stop()
	}
}
Test("webview_utils: late warmup completions close before host retirement (webview-browser-warmup)",
	_WSERG_WarmupLateCompletion)

; An exit while the browser still starts: WebView2 answers the destruction of the
; parent window by calling the completion handler, inside that call.
_WSERG_ExitGivesUpAPendingController() {
	Fixture := _WSERG_WarmupFixture()
	Owner := Fixture.Owner
	State := Fixture.State
	Owner.HostFn := (*) => {Hwnd: 123, Destroy: (*) => (State.Calls.Push("destroy"),
		State.ControllerPromise.FailureFn.Call(OSError(0x80004004)), State.Calls.Push("aborted"))}
	Owner.Begin()
	State.Env.Resolve({})
	AssertTrue(Owner.Retire())
	AssertEqual(2, State.Calls.Length, "the window goes during the exit, not after the script")
	AssertEqual("aborted", State.Calls[2], "and the script is still there for its last call")
	AssertEqual(0, Owner.Host)
	State.ControllerPromise.Resolve(State.Controller)
	AssertEqual("close", State.Calls[3], "a controller that still arrives is closed")
	AssertEqual(0, Owner.Controller)
	AssertFalse(Owner.Retire(), "a second exit step has nothing left to give up")
	AssertEqual(3, State.Calls.Length)
	_WSERG_TheExitStepGivesItUp()
}

; The step the exit runs, on the driver's own owner.
_WSERG_TheExitStepGivesItUp() {
	global _WebView_SharedEnvRetired
	Owner := _WebView_BrowserWarmOwner()
	Saved := { Retired: _WebView_SharedEnvRetired, Stopped: Owner.Stopped, Host: Owner.Host, Pending: Owner.ControllerPromise }
	Destroyed := []
	try {
		Owner.Stopped := false
		Owner.Host := {Hwnd: 123, Destroy: (*) => Destroyed.Push(true)}
		Owner.ControllerPromise := _WSERG_NeverCompletes()
		AssertTrue(WebView_StopBrowserWarmup())
		AssertEqual(1, Destroyed.Length, "the exit cannot wait for the late completion")
	} finally {
		_WebView_SharedEnvRetired := Saved.Retired
		Owner.Stopped := Saved.Stopped
		Owner.Host := Saved.Host
		Owner.ControllerPromise := Saved.Pending
	}
}
Test("webview_utils: an exit gives up a controller still being created (exit-during-browser-warmup)",
	_WSERG_ExitGivesUpAPendingController)

_WSERG_ForegroundJoinsBackground() {
	global _WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise
	global _WebView_SharedEnvBackground, _WebView_SharedEnvBackgroundAwaiting
	global _WebView_SharedEnvRetired
	Saved := [_WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise,
		_WebView_SharedEnvBackground, _WebView_SharedEnvBackgroundAwaiting, _WebView_SharedEnvRetired]
	try {
		_WebView_SharedEnvRetired := false
		_WebView_SharedEnv := 0
		_WebView_SharedEnvCreating := true
		_WebView_SharedEnvBootPromise := _WSERG_NeverCompletes()
		_WebView_SharedEnvBackground := true
		_WebView_SharedEnvBackgroundAwaiting := false
		TimedOut := false
		try WebView_SharedEnvironment("fixture-loader", (*) => _MSC_Throw())
		catch as Err
			TimedOut := Err is TimeoutError
		AssertTrue(TimedOut, "foreground joins the owned background promise without creating an environment")
		AssertFalse(_WebView_SharedEnvBackgroundAwaiting, "timeout releases only foreground wait ownership")
		AssertTrue(_WebView_SharedEnvCreating, "the outstanding COM creation remains owned")
		_WebView_SharedEnvBackgroundAwaiting := true
		Refused := false
		try WebView_SharedEnvironment("fixture-loader")
		catch as Err
			Refused := !(Err is TimeoutError)
		AssertTrue(Refused, "nested foreground waits must fail fast")
		_WebView_SharedEnvRetired := true
		_WebView_SharedEnvironmentSettled(_WebView_SharedEnvBootPromise, true, {})
		AssertEqual(0, _WebView_SharedEnv, "late environment completion cannot publish after shutdown")
		AssertFalse(_WebView_SharedEnvCreating, "terminal completion still releases creation ownership")
	} finally {
		_WebView_SharedEnv := Saved[1]
		_WebView_SharedEnvCreating := Saved[2]
		_WebView_SharedEnvBootPromise := Saved[3]
		_WebView_SharedEnvBackground := Saved[4]
		_WebView_SharedEnvBackgroundAwaiting := Saved[5]
		_WebView_SharedEnvRetired := Saved[6]
	}
}
Test("webview_utils: foreground joins background creation without nested awaiting (webview-browser-warmup)",
	_WSERG_ForegroundJoinsBackground)


_WSERG_FactoryDestroy(State, *) {
	State.Calls.Push("destroy")
	State.NativeHost.Destroy.Call()
}

_WSERG_FactoryHost(State) {
	State.NativeHost := WMBrowserWarmHost()
	State.Hwnd := State.NativeHost.Hwnd
	if State.Phase == "host" {
		State.Owner.Stop()
		State.StoppedInFactory := true
	}
	return {Hwnd: State.Hwnd, Destroy: _WSERG_FactoryDestroy.Bind(State)}
}

_WSERG_FactoryEnvironment(State) {
	State.EnvironmentCalls += 1
	return State.Env
}

_WSERG_FactoryController(State, Environment, Hwnd) {
	State.ControllerCalls += 1
	AssertEqual(State.Hwnd, Hwnd, "the actual parent identity reaches controller acquisition")
	State.Owner.Stop()
	State.StoppedInFactory := true
	State.ParentAliveDuringFactory := WMHandleExists(Hwnd)
	return State.ControllerPromise
}

_WSERG_WarmupFactoryRetirement(Phase) {
	State := {Phase: Phase, Owner: 0, NativeHost: 0, Hwnd: 0,
		Env: _WSERG_NeverCompletes(), ControllerPromise: _WSERG_NeverCompletes(),
		EnvironmentCalls: 0, ControllerCalls: 0, Calls: [],
		StoppedInFactory: false, ParentAliveDuringFactory: false,
		EnvironmentResolved: false, ControllerResolved: false}
	Controller := {IsVisible: true, Close: (*) => State.Calls.Push("close")}
	Owner := WebViewBrowserWarmup(_WSERG_FactoryEnvironment.Bind(State),
		_WSERG_FactoryController.Bind(State), _WSERG_FactoryHost.Bind(State))
	State.Owner := Owner
	try {
		Owner.Begin()
		if Phase == "host" {
			AssertTrue(State.StoppedInFactory, "retirement occurs before the host factory returns")
			AssertEqual(0, State.EnvironmentCalls,
				"a host returned after retirement cannot dispatch browser creation")
			AssertEqual(0, Owner.Host, "a late native parent cannot remain owned after retirement")
			AssertFalse(WMHandleExists(State.Hwnd), "the actual late native parent must be destroyed")
			AssertEqual(1, State.Calls.Length)
			AssertEqual("destroy", State.Calls[1])
		} else {
			State.EnvironmentResolved := true
			State.Env.Resolve({})
			AssertTrue(State.StoppedInFactory, "retirement occurs before the controller factory returns")
			AssertEqual(1, State.ControllerCalls)
			AssertTrue(State.ParentAliveDuringFactory,
				"the actual HWND must survive retirement while controller acquisition is in flight")
			AssertEqual(0, State.Calls.Length, "native parent retirement waits for the actual terminal callback")
			State.ControllerResolved := true
			State.ControllerPromise.Resolve(Controller)
			AssertEqual("close", State.Calls[1], "late controller closes before its real native parent")
			AssertEqual("destroy", State.Calls[2])
			AssertEqual(2, State.Calls.Length)
			AssertFalse(WMHandleExists(State.Hwnd))
			AssertEqual(0, Owner.Controller, "a cancelled late controller cannot publish")
		}
	} finally {
		Owner.Stop()
		if !State.EnvironmentResolved && HasMethod(State.Env.SuccessFn, "Call")
			State.Env.Resolve({})
		if !State.ControllerResolved && HasMethod(State.ControllerPromise.SuccessFn, "Call")
			State.ControllerPromise.Resolve(Controller)
		if State.Hwnd && WMHandleExists(State.Hwnd)
			State.NativeHost.Destroy.Call()
		; Release external promise observation edges only after actual retirement.
		State.Env.SuccessFn := 0, State.Env.FailureFn := 0
		State.ControllerPromise.SuccessFn := 0, State.ControllerPromise.FailureFn := 0
		State.Owner := 0
	}
}
Test("webview_utils: warmup retires a host returned after cancellation (webview-warmup-factory-reentry)",
	_WSERG_WarmupFactoryRetirement.Bind("host"))
Test("webview_utils: warmup retains the native parent during controller factory cancellation (webview-warmup-factory-reentry)",
	_WSERG_WarmupFactoryRetirement.Bind("controller"))


_WSERG_ProfileRetire(State, Self, Params*) {
	; Observe the genuine QPC-backed function, never answer for its value.
	Self.DeleteProp("Call")
	try Counter := Self.Call(Params*)
	finally Self.DefineProp("Call", {Call: State.Observer})
	if State.Armed {
		State.Armed := false
		State.Observed := true
		State.Counter := Counter
		State.Owner.Stop()
		State.ParentAliveAfterStop := WMHandleExists(State.Hwnd)
	}
	return Counter
}

_WSERG_WarmupProfileBoundaryRetirement() {
	AssertFalse(PerfStage_Begin.HasOwnProp("Call"),
		"the fixture cannot replace a foreign performance observation owner")
	State := {Phase: "profiling", Owner: 0, NativeHost: 0, Hwnd: 0,
		Env: _WSERG_NeverCompletes(), ControllerPromise: _WSERG_NeverCompletes(),
		EnvironmentCalls: 0, ControllerCalls: 0, Calls: [], StoppedInFactory: false,
		ParentAliveDuringFactory: false, Armed: false, Observed: false,
		ParentAliveAfterStop: false, Counter: 0, Observer: 0}
	Controller := {IsVisible: true, Close: (*) => State.Calls.Push("close")}
	Owner := WebViewBrowserWarmup(_WSERG_FactoryEnvironment.Bind(State),
		_WSERG_FactoryController.Bind(State), _WSERG_FactoryHost.Bind(State))
	State.Owner := Owner
	State.Observer := _WSERG_ProfileRetire.Bind(State)
	PerfStage_Begin.DefineProp("Call", {Call: State.Observer})
	try {
		Owner.Begin()
		State.Armed := true
		State.Env.Resolve({})
		AssertTrue(State.Observed, "the actual environment-ready profiling boundary must execute")
		AssertTrue(State.Counter is Integer && State.Counter > 0,
			"the real performance owner must supply the native QPC observation")
		AssertTrue(State.ParentAliveAfterStop,
			"the native parent reservation must precede profiling that can yield to retirement")
		AssertEqual(0, State.ControllerCalls,
			"retirement during profiling must be observed before native controller dispatch")
		AssertEqual(1, State.Calls.Length)
		AssertEqual("destroy", State.Calls[1], "the cancelled reserved parent must still be released once")
		AssertFalse(WMHandleExists(State.Hwnd))
		AssertEqual(0, Owner.ControllerPromise)
	} finally {
		if PerfStage_Begin.HasOwnProp("Call") {
			Descriptor := PerfStage_Begin.GetOwnPropDesc("Call")
			AssertTrue(Descriptor.Call == State.Observer,
				"the fixture may retire only its exact performance observer")
			PerfStage_Begin.DeleteProp("Call")
		}
		Owner.Stop()
		if HasMethod(State.ControllerPromise.SuccessFn, "Call")
			State.ControllerPromise.Resolve(Controller)
		if State.Hwnd && WMHandleExists(State.Hwnd)
			State.NativeHost.Destroy.Call()
		State.Env.SuccessFn := 0, State.Env.FailureFn := 0
		State.ControllerPromise.SuccessFn := 0, State.ControllerPromise.FailureFn := 0
		State.Owner := 0, State.Observer := 0
	}
}
Test("webview_utils: native warmup reservation precedes profiling retirement (webview-warmup-profile-retirement)",
	_WSERG_WarmupProfileBoundaryRetirement)

_WSERG_WarmupBeginProfileRetirement() {
	AssertFalse(PerfStage_Begin.HasOwnProp("Call"),
		"the fixture cannot replace a foreign performance observation owner")
	State := {Phase: "profiling", Owner: 0, NativeHost: 0, Hwnd: 0,
		Env: _WSERG_NeverCompletes(), ControllerPromise: _WSERG_NeverCompletes(),
		EnvironmentCalls: 0, ControllerCalls: 0, Calls: [], StoppedInFactory: false,
		ParentAliveDuringFactory: false, Armed: true, Observed: false,
		ParentAliveAfterStop: false, Counter: 0, Observer: 0}
	Owner := WebViewBrowserWarmup(_WSERG_FactoryEnvironment.Bind(State),
		_WSERG_FactoryController.Bind(State), _WSERG_FactoryHost.Bind(State))
	State.Owner := Owner
	State.Observer := _WSERG_ProfileRetire.Bind(State)
	PerfStage_Begin.DefineProp("Call", {Call: State.Observer})
	try {
		AssertFalse(Owner.Begin())
		AssertTrue(State.Observed, "the genuine initial profiling boundary must execute")
		AssertTrue(State.Counter is Integer && State.Counter > 0)
		AssertEqual(0, State.Hwnd,
			"retirement during initial profiling cannot dispatch new native host construction")
		AssertEqual(0, State.EnvironmentCalls)
		AssertEqual(0, State.Calls.Length)
	} finally {
		if PerfStage_Begin.HasOwnProp("Call") {
			Descriptor := PerfStage_Begin.GetOwnPropDesc("Call")
			AssertTrue(Descriptor.Call == State.Observer)
			PerfStage_Begin.DeleteProp("Call")
		}
		Owner.Stop()
		if State.Hwnd && WMHandleExists(State.Hwnd)
			State.NativeHost.Destroy.Call()
		State.Env.SuccessFn := 0, State.Env.FailureFn := 0
		State.ControllerPromise.SuccessFn := 0, State.ControllerPromise.FailureFn := 0
		State.Owner := 0, State.Observer := 0
	}
}
Test("webview_utils: initial profiling retirement prevents native warmup dispatch (webview-warmup-begin-profile-retirement)",
	_WSERG_WarmupBeginProfileRetirement)

_WSERG_ProfileController(State, Environment, Hwnd) {
	State.ControllerCalls += 1
	AssertEqual(State.Hwnd, Hwnd)
	return State.ControllerPromise
}

_WSERG_ProfileClose(State, *) {
	State.Closed := true
	State.Calls.Push("close")
}

_WSERG_ProfileVisibility(State, Self, Value) {
	State.VisibilityCalls += 1
}

_WSERG_WarmupControllerProfileRetirement() {
	AssertFalse(PerfStage_Begin.HasOwnProp("Call"),
		"the fixture cannot replace a foreign performance observation owner")
	State := {Phase: "profiling", Owner: 0, NativeHost: 0, Hwnd: 0,
		Env: _WSERG_NeverCompletes(), ControllerPromise: _WSERG_NeverCompletes(),
		EnvironmentCalls: 0, ControllerCalls: 0, Calls: [], StoppedInFactory: false,
		ParentAliveDuringFactory: false, Armed: false, Observed: false,
		ParentAliveAfterStop: false, Counter: 0, Observer: 0, Closed: false, VisibilityCalls: 0}
	Owner := WebViewBrowserWarmup(_WSERG_FactoryEnvironment.Bind(State),
		_WSERG_ProfileController.Bind(State), _WSERG_FactoryHost.Bind(State))
	State.Owner := Owner
	State.Observer := _WSERG_ProfileRetire.Bind(State)
	Controller := {Close: _WSERG_ProfileClose.Bind(State)}
	Controller.DefineProp("IsVisible", {Set: _WSERG_ProfileVisibility.Bind(State)})
	PerfStage_Begin.DefineProp("Call", {Call: State.Observer})
	try {
		Owner.Begin()
		State.Env.Resolve({})
		AssertEqual(1, State.ControllerCalls)
		State.Armed := true
		State.ControllerPromise.Resolve(Controller)
		AssertTrue(State.Observed, "the genuine controller-ready profiling boundary must execute")
		AssertTrue(State.Counter is Integer && State.Counter > 0)
		AssertTrue(State.Closed, "retirement must close the exact acquired controller")
		AssertFalse(WMHandleExists(State.Hwnd), "the real native parent must retire after controller close")
		AssertEqual(0, State.VisibilityCalls,
			"retirement during profiling cannot invoke visibility on the already closed controller")
		AssertEqual(2, State.Calls.Length)
		AssertEqual("close", State.Calls[1])
		AssertEqual("destroy", State.Calls[2])
	} finally {
		if PerfStage_Begin.HasOwnProp("Call") {
			Descriptor := PerfStage_Begin.GetOwnPropDesc("Call")
			AssertTrue(Descriptor.Call == State.Observer)
			PerfStage_Begin.DeleteProp("Call")
		}
		Owner.Stop()
		if State.Hwnd && WMHandleExists(State.Hwnd)
			State.NativeHost.Destroy.Call()
		State.Env.SuccessFn := 0, State.Env.FailureFn := 0
		State.ControllerPromise.SuccessFn := 0, State.ControllerPromise.FailureFn := 0
		State.Owner := 0, State.Observer := 0
	}
}
Test("webview_utils: controller profiling retirement fences closed native visibility (webview-warmup-controller-profile-retirement)",
	_WSERG_WarmupControllerProfileRetirement)

_WSERG_RefusingClose(State, *) {
	State.CloseCalls += 1
	if State.FailClose
		throw State.Failure
	State.Closed := true
	State.Calls.Push("close")
}

_WSERG_WarmupCloseRefusalRetry(Phase) {
	State := {Phase: "close-refusal", Owner: 0, NativeHost: 0, Hwnd: 0,
		Env: _WSERG_NeverCompletes(), ControllerPromise: _WSERG_NeverCompletes(),
		EnvironmentCalls: 0, ControllerCalls: 0, Calls: [], CloseCalls: 0,
		Closed: false, FailClose: true, Failure: Error("Injected native controller close refusal")}
	Controller := {IsVisible: true, Close: _WSERG_RefusingClose.Bind(State)}
	Owner := WebViewBrowserWarmup(_WSERG_FactoryEnvironment.Bind(State),
		_WSERG_ProfileController.Bind(State), _WSERG_FactoryHost.Bind(State))
	State.Owner := Owner
	try {
		Owner.Begin()
		State.Env.Resolve({})
		Failure := 0
		if Phase == "late-completion" {
			AssertTrue(Owner.Stop())
			AssertTrue(WMHandleExists(State.Hwnd), "the actual parent must survive pending acquisition")
			try State.ControllerPromise.Resolve(Controller)
			catch as Err
				Failure := Err
		} else {
			State.ControllerPromise.Resolve(Controller)
			AssertTrue(Owner.Controller == Controller)
			AssertFalse(Controller.IsVisible)
			try Owner.Stop()
			catch as Err
				Failure := Err
		}
		AssertTrue(Failure == State.Failure, "the exact native refusal must survive retirement")
		AssertTrue(Owner.Stopped)
		AssertTrue(WMHandleExists(State.Hwnd),
			"an uncertain controller close still owns its real native parent")
		AssertEqual(1, State.CloseCalls)
		State.FailClose := false
		AssertFalse(Owner.Stop(), "an already retired owner may still finish its cleanup debt")
		AssertFalse(WMHandleExists(State.Hwnd),
			"retrying retirement must release the actual parent after the controller acknowledges close")
		AssertTrue(State.Closed)
		AssertEqual(2, State.CloseCalls, "the exact failed controller close must be retried once")
		AssertEqual(0, Owner.Controller)
		AssertEqual(0, Owner.Host)
		AssertEqual(2, State.Calls.Length)
		AssertEqual("close", State.Calls[1])
		AssertEqual("destroy", State.Calls[2])
		AssertFalse(Owner.Stop())
		AssertEqual(2, State.CloseCalls)
	} finally {
		State.FailClose := false
		try Owner.Stop()
		finally {
			; Retire only this fixture's external capability and actual private GUI.
			; Never clear SUT fields or replay an already settled external promise.
			if !State.Closed
				Controller.Close()
			if State.Hwnd && WMHandleExists(State.Hwnd)
				State.NativeHost.Destroy.Call()
			State.Env.SuccessFn := 0, State.Env.FailureFn := 0
			State.ControllerPromise.SuccessFn := 0, State.ControllerPromise.FailureFn := 0
			State.Owner := 0
		}
	}
}
for _WSERG_ClosePhase in ["fully-owned", "late-completion"]
	Test("webview_utils: " . _WSERG_ClosePhase . " close refusal retains exact native parent retry ownership (webview-warmup-close-refusal-retry)",
		_WSERG_WarmupCloseRefusalRetry.Bind(_WSERG_ClosePhase))
