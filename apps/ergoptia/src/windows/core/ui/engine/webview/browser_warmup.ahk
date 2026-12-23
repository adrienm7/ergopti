; core/ui/engine/webview/browser_warmup.ahk

; ==============================================================================
; MODULE: Shared Browser Background Warmup
; DESCRIPTION:
; Retains a blank controller on an invisible real window. Async completions own
; their exact promises; startup never awaits Chromium and teardown fences late
; controllers before destroying their native host.
; ==============================================================================

#Requires AutoHotkey v2.0

/** Owns one asynchronous environment/controller chain and its invisible host. */
class WebViewBrowserWarmup {
	__New(EnvironmentFn, ControllerFn, HostFn) {
		for Fn in [EnvironmentFn, ControllerFn, HostFn]
			if !HasMethod(Fn, "Call")
				throw TypeError("Browser warmup factories must be callable")
		this.EnvironmentFn := EnvironmentFn
		this.ControllerFn := ControllerFn
		this.HostFn := HostFn
		this.Started := false
		this.Stopped := false
		this.Host := 0
		this.EnvironmentPromise := 0
		this.ControllerPromise := 0
		this.ControllerAcquiring := false
		this.Controller := 0
		; Main-thread time spent inside this chain's own synchronous steps. The elapsed
		; wall and process CPU of the whole warm-up include everything else the driver
		; did meanwhile, so only this figure says what the warm-up itself costs input.
		this.MainThreadMs := Map("begin", 0.0, "environment", 0.0, "controller", 0.0)
	}

	/** Dispatches background creation once, without pumping or awaiting. */
	Begin() {
		if this.Stopped
			throw Error("Stopped browser warmup cannot restart")
		if this.Started
			return false
		this.Started := true
		this.BeginMs := BootClockWallMs()
		this.BeginCpuMs := BootClockCpuMs()
		BeginTicks := PerfStage_Begin()
		try {
			if this.Stopped
				return false
			this.Host := this.HostFn.Call()
			; Shutdown may retire this owner while native host construction pumps.
			; The late return remains a cleanup capability, never new browser work.
			if this.Stopped {
				this.DestroyHost()
				return false
			}
			EnvironmentPromise := this.EnvironmentFn.Call()
			this.EnvironmentPromise := EnvironmentPromise
			EnvironmentPromise.onSettled(ObjBindMethod(this, "EnvironmentReady", EnvironmentPromise),
				ObjBindMethod(this, "Failed", "environment", EnvironmentPromise))
		} catch as Err {
			this.Stop()
			throw Err
		}
		this.MainThreadMs["begin"] := PerfStage_End("WebView.warmup_begin", BeginTicks)
		LoggerInfo("WebView", "Shared browser warmup dispatched without awaiting.")
		return true
	}

	EnvironmentReady(Promise, Environment) {
		PreviousCritical := Critical("On")
		try {
			; Keep consumed references alive until native work is interruptible.
			RetainedPromise := this.EnvironmentPromise
			if RetainedPromise !== Promise
				return false
			this.EnvironmentPromise := 0
			if this.Stopped
				return false
			Host := this.Host
			this.ControllerAcquiring := true
		} finally Critical(PreviousCritical)
		try {
			; Profiling may yield just like the native controller factory.
			; Publish the actual promise before releasing its parent reservation.
			try {
				StepTicks := PerfStage_Begin()
				if this.Stopped
					return false
				NextPromise := this.ControllerFn.Call(Environment, Host.Hwnd)
				this.ControllerPromise := NextPromise
			} finally {
				this.ControllerAcquiring := false
				if this.Stopped && !this.ControllerPromise
					this.DestroyHost()
			}
			NextPromise.onSettled(ObjBindMethod(this, "ControllerReady", NextPromise),
				ObjBindMethod(this, "Failed", "controller", NextPromise))
		} catch as Err {
			this.Stop()
			LoggerError("WebView", "Shared browser warmup dispatch failed: {1}.", Err.Message)
			return false
		}
		this.MainThreadMs["environment"] := PerfStage_End("WebView.warmup_environment_ready", StepTicks)
		return true
	}

	ControllerReady(Promise, Controller) {
		PreviousCritical := Critical("On")
		try {
			RetainedPromise := this.ControllerPromise
			Retired := RetainedPromise !== Promise || this.Stopped
			if !Retired {
				; Finalizers and native close stay outside this RAM-only handoff.
				RetainedController := this.Controller
				this.ControllerPromise := 0
				this.Controller := Controller
			}
		} finally Critical(PreviousCritical)
		if Retired {
			try Controller.Close()
			catch as Err {
				PreviousCritical := Critical("On")
				try {
					if this.ControllerPromise == Promise {
						; Retain the failed close capability for a later Stop retry.
						; The promise reference stays captured outside this handoff.
						RetainedController := this.Controller
						this.Controller := Controller
						this.ControllerPromise := 0
					}
				} finally Critical(PreviousCritical)
				throw Err
			}
			if this.ControllerPromise == Promise {
				this.ControllerPromise := 0
				this.DestroyHost()
			}
			return false
		}
		StepTicks := PerfStage_Begin()
		if this.Stopped
			return false
		try Controller.IsVisible := false
		catch as Err {
			this.Stop()
			LoggerError("WebView", "Shared browser warmup visibility failed: {1}.", Err.Message)
			return false
		}
		this.MainThreadMs["controller"] := PerfStage_End("WebView.warmup_controller_ready", StepTicks)
		LoggerInfo("WebView", Format("Shared browser warm in {1:.3f} ms; cpu={2:.3f} ms.",
			BootClockWallMs() - this.BeginMs, BootClockCpuMs() - this.BeginCpuMs))
		LoggerEvidence("WebView", "Shared browser warm-up main-thread time: begin={1:.1f} ms, environment_ready={2:.1f} ms, controller_ready={3:.1f} ms.",
			this.MainThreadMs["begin"], this.MainThreadMs["environment"], this.MainThreadMs["controller"])
		return true
	}

	Failed(Stage, Promise, Reason) {
		if Stage == "environment" && this.EnvironmentPromise == Promise
			this.EnvironmentPromise := 0
		else if Stage == "controller" && this.ControllerPromise == Promise
			this.ControllerPromise := 0
		else
			return false
		LoggerError("WebView", "Shared browser warmup {1} failed: {2}.", Stage,
			IsObject(Reason) ? Reason.Message : Reason)
		this.Stop()
		return false
	}

	/** Keeps an in-flight controller's host alive until its real terminal callback. */
	Stop() {
		WasStopped := this.Stopped
		this.Stopped := true
		if this.Controller {
			this.Controller.Close()
			this.Controller := 0
		}
		if !this.ControllerAcquiring && !this.ControllerPromise
			this.DestroyHost()
		if !WasStopped
			LoggerInfo("WebView", "Shared browser warmup retired.")
		return !WasStopped
	}

	/**
	 * Stops for the exit, where no later callback can be served. A controller still
	 * being created is given up now, with its window: WebView2 answers that by calling
	 * its completion handler, which must happen while the script can run it. Left to
	 * AutoHotkey, the window went after the script's own objects, the call ran into
	 * freed memory, and Windows held the crashed process for its error report.
	 * @returns {Boolean} Whether this call stopped the warm-up.
	 */
	Retire() {
		try return this.Stop()
		finally {
			; Unpublished first: the late answer then belongs to nobody.
			this.ControllerPromise := 0
			this.DestroyHost()
		}
	}

	DestroyHost() {
		if this.Host {
			this.Host.Destroy()
			this.Host := 0
		}
	}
}

/** Dispatches the sole shared environment owner for background browser warmup. */
_WebView_BeginSharedEnvironment(Loader) {
	global _WebView_SharedEnv, _WebView_SharedEnvCreating, _WebView_SharedEnvBootPromise
	global _WebView_SharedEnvBackground, WEBVIEW_SHARED_UDIR
	if _WebView_SharedEnv
		return Promise.resolve(_WebView_SharedEnv)
	if _WebView_SharedEnvCreating {
		if IsObject(_WebView_SharedEnvBootPromise)
			return _WebView_SharedEnvBootPromise
		throw Error("Shared environment dispatch is reentrant")
	}
	_WebView_SharedEnvCreating := true
	_WebView_SharedEnvBackground := true
	try {
		FSEnsureDirectoryStrict(WEBVIEW_SHARED_UDIR)
		Pending := WebView2.CreateEnvironmentAsync(0, WEBVIEW_SHARED_UDIR, "", Loader)
		_WebView_SharedEnvBootPromise := Pending
		Pending.onSettled(_WebView_SharedEnvironmentSettled.Bind(Pending, true),
			_WebView_SharedEnvironmentSettled.Bind(Pending, false))
		return Pending
	} catch {
		_WebView_SharedEnvBootPromise := 0
		_WebView_SharedEnvCreating := false
		_WebView_SharedEnvBackground := false
		throw
	}
}

/** Builds a real, never-shown host; HWND_MESSAGE cannot reliably retain Chromium. */
_WebView_BrowserWarmHost() {
	return WMBrowserWarmHost()
}

/** Returns the unique session owner without creating native resources. */
_WebView_BrowserWarmOwner() {
	global _VendorDir
	static Owner := WebViewBrowserWarmup(
		() => _WebView_BeginSharedEnvironment(_VendorDir . "\64bit\WebView2Loader.dll"),
		(Environment, Hwnd) => Environment.CreateCoreWebView2ControllerAsync(Hwnd),
		_WebView_BrowserWarmHost)
	return Owner
}

/** Starts browser work asynchronously when WebView2 can open a page at all. */
WebView_BeginBrowserWarmup() {
	; No warmup is a user action: an unavailable runtime is told by the first
	; window that refuses, never at boot.
	Reason := WebView_UnavailableReason()
	if (Reason != "") {
		LoggerInfo("WebView", "Shared browser warmup skipped: {1}.", Reason)
		return false
	}
	try return _WebView_BrowserWarmOwner().Begin()
	catch as Err {
		LoggerError("WebView", "Shared browser warmup could not start: {1}.", Err.Message)
		return false
	}
}

/** Retires only this driver's invisible browser anchor; shared profile stays owned. */
WebView_StopBrowserWarmup() {
	global _WebView_SharedEnvRetired
	_WebView_SharedEnvRetired := true
	return _WebView_BrowserWarmOwner().Retire()
}
