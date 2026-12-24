; tests/unit/ai/ui_mutation/panel_fixture.ahk

; ==============================================================================
; MODULE: Local Server Panel Mutation Test Fixture
; DESCRIPTION:
; A panel wired to recording doubles of the private source owner, the models
; owner and the native controller, so every generation, verdict and port answer
; is a settable field. Every global the panel reads is saved and restored.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Recording Doubles ========
; =====================================
; =====================================

class _PNL_Source extends LLM_Menu_ApiPrivateSourceOwner {
	__New(World) {
		this.World := World
		this.Receipt := {name: "source-receipt"}
		this.Admitted := true
		this.CaptureOk := true
		this.CurrentAnswers := []
		this.CurrentOk := true
		this.Entries := Map()
		this.OnAdmit := 0
		this.OnCapture := 0
		this.OnCurrent := 0
		this.AdmitCalls := 0
		this.CaptureCalls := 0
		this.CurrentCalls := 0
	}

	Ports() {
		return Map("entry", ObjBindMethod(this, "Entry"), "capture_source", ObjBindMethod(this, "Capture"),
			"source_current", ObjBindMethod(this, "Current"), "admit", ObjBindMethod(this, "Admit"),
			"apply", (*) => Map("saved", 1))
	}

	Admit() {
		this.AdmitCalls += 1
		if HasMethod(this.OnAdmit, "Call")
			this.OnAdmit.Call()
		return this.Admitted
	}

	Capture() {
		this.CaptureCalls += 1
		if HasMethod(this.OnCapture, "Call")
			this.OnCapture.Call()
		return this.CaptureOk ? this.Receipt : 0
	}

	Current(Source) {
		this.CurrentCalls += 1
		this.World.Observed.Push(A_IsCritical)
		if HasMethod(this.OnCurrent, "Call")
			this.OnCurrent.Call(this.CurrentCalls)
		if this.CurrentAnswers.Length
			return this.CurrentAnswers.RemoveAt(1)
		return this.CurrentOk && Source == this.Receipt
	}

	Entry(Id) {
		return this.Entries.Get(Id, 0)
	}
}

class _PNL_Models extends LocalServerModelsOwner {
	__New() {
	}
}

class _PNL_Native extends LocalServersOwner {
	__New(World) {
		this.World := World
		this.Closed := false
		this.ViewGeneration := 11
		this.ModelGeneration := 22
		this.ConfigurationGeneration := 33
		this.RescanGeneration := 44
		this.Cache := {name: "cache"}
		this.Controller := {Generation: 55}
		this.CurrentOk := true
		this.OnIsCurrent := 0
		this.IsCurrentCalls := []
		this.Applied := []
		this.ApplyResult := Map("saved", 1)
		this.ApplyThrows := false
		this.OnApply := 0
		this.RescanCalls := []
		this.RescanResult := 1
		this.OnRescan := 0
		this.TargetResult := Map("base_url", "http://127.0.0.1:4321/v1")
		this.OnTarget := 0
		this.Projection := 0
		this.ViewThrows := false
		this.OnView := 0
		this.ViewSources := []
		this.Receipts := Map()
		this.ResultOf := Map()
		this.OnResult := 0
		this.PauseResult := true
		this.PauseCalls := 0
		this.CancelCalls := []
		this.CancelThrows := false
		this.RetryResult := true
		this.RetryCalls := 0
		this.OnRetry := 0
	}

	IsCurrent(Receipt, Model := "") {
		this.IsCurrentCalls.Push([Receipt, Model])
		if HasMethod(this.OnIsCurrent, "Call")
			this.OnIsCurrent.Call()
		return this.CurrentOk
	}

	Apply(Receipt, Fields) {
		this.Applied.Push([Receipt, Fields, this.World.Panel.Writing, A_IsCritical])
		if HasMethod(this.OnApply, "Call")
			this.OnApply.Call()
		if this.ApplyThrows
			throw Error("independent native apply failure")
		return this.ApplyResult
	}

	Rescan(OnDone := 0) {
		this.RescanCalls.Push(OnDone)
		this.World.Observed.Push(A_IsCritical)
		if HasMethod(this.OnRescan, "Call")
			this.OnRescan.Call()
		return this.RescanResult
	}

	Target(Id, Source := unset) {
		if HasMethod(this.OnTarget, "Call")
			this.OnTarget.Call()
		return this.TargetResult
	}

	CaptureView(Source) {
		this.ViewSources.Push(Source)
		if HasMethod(this.OnView, "Call")
			this.OnView.Call()
		if this.ViewThrows
			throw Error("independent view failure")
		return this.Projection
	}

	Capture(Id) {
		return this.Receipts.Get(Id, 0)
	}

	Result(Id) {
		if HasMethod(this.OnResult, "Call")
			this.OnResult.Call()
		return this.ResultOf.Get(Id, 0)
	}

	Pause() {
		this.PauseCalls += 1
		return this.PauseResult
	}

	Cancel(Shutdown := false) {
		this.CancelCalls.Push(Shutdown)
		if this.CancelThrows
			throw Error("independent cancel failure")
		return true
	}

	RetryPending() {
		this.RetryCalls += 1
		if HasMethod(this.OnRetry, "Call")
			this.OnRetry.Call()
		return this.RetryResult
	}
}





; ================================
; ================================
; ======= 2/ Panel World =========
; ================================
; ================================

_PNL_Catalogue() {
	return Map("alpha", Map("label", "Alpha", "base_url", "http://127.0.0.1:1111/v1"),
		"beta", Map("label", "Beta", "base_url", "http://127.0.0.1:2222/v1"))
}

_PNL_Verdict(Status := "up", Models := unset) {
	return Map("status", Status, "base_url", "http://127.0.0.1:1111/v1",
		"models", IsSet(Models) ? Models : ["model-one", "model-two"])
}

/** A panel world owns every global the panel reads and restores them all. */
class _PNL_World {
	__New(PanelOptions := unset) {
		global LLM_LOCAL_API_SERVERS, LLM_API_PROVIDER_ORDER, _LLM_Menu, _LLM_Menu_Loaded, _LLM_Menu_RuntimeActivated
		global _LLM_Menu_ApiPrivateAuthorityGeneration, _LifecycleLatestTransition, _DriverReady
		global _LLM_MenuBuildCoordinator, _LLM_LocalServerPanel, _LLM_LocalServerPanelInitBusy, _LOGGER_TEST_SINK
		global _LOGGER_WARN_ENABLED, _LOGGER_FLUSH_ACTIVE, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_REPEAT_ENABLED
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime
		this.Saved := Map()
		this.Had := Map()
		for Name in ["LLM_LOCAL_API_SERVERS", "LLM_API_PROVIDER_ORDER", "_LLM_Menu", "_LLM_Menu_Loaded",
			"_LLM_Menu_RuntimeActivated", "_LLM_Menu_ApiPrivateAuthorityGeneration", "_LifecycleLatestTransition",
			"_DriverReady", "_LLM_MenuBuildCoordinator", "_LLM_LocalServerPanel", "_LLM_LocalServerPanelInitBusy",
			"_LOGGER_TEST_SINK", "_LOGGER_WARN_ENABLED", "_LOGGER_FLUSH_ACTIVE", "_LOGGER_PENDING",
			"_LOGGER_PENDING_ERRORS", "_LOGGER_REPEAT_ENABLED",
			"_LOGGER_DEDUP_KEY", "_LOGGER_DEDUP_LEVEL", "_LOGGER_DEDUP_COUNT", "_LastErrTime"] {
			this.Had[Name] := IsSet(%Name%)
			if this.Had[Name]
				this.Saved[Name] := %Name%
		}
		State := _LLM_Menu_ApiPrivateLifecycleState()
		this.SavedLifecycle := State.Clone()
		this.WasSuspended := A_IsSuspended
		State["generation"] := 100
		State["attempt"] := 0
		this.State := State
		this.Observed := []
		this.Builds := []
		this.Direct := []
		this.Timers := Map()
		this.TimerLog := []
		this.OnTimer := 0
		this.TimerAnswer := 1
		this.Formats := []
		this.OnFormat := 0
		this.FormatReturn := unset
		this.Notices := []
		this.Logs := []
		LLM_LOCAL_API_SERVERS := _PNL_Catalogue()
		LLM_API_PROVIDER_ORDER := ["openai", "beta", "alpha"]
		this.MenuState := Map("enabled", true, "backend", "api", "api_entry_id", "entry-1")
		_LLM_Menu := this.MenuState
		_LLM_Menu_Loaded := true
		_LLM_Menu_RuntimeActivated := true
		_LLM_Menu_ApiPrivateAuthorityGeneration := 7
		_LifecycleLatestTransition := 0
		_DriverReady := true
		_LLM_MenuBuildCoordinator := LLMMenuBuildCoordinator(ObjBindMethod(this, "DirectBuild"), (*) => false)
		_LLM_LocalServerPanelInitBusy := false
		_LOGGER_TEST_SINK := ObjBindMethod(this, "Log")
		_LOGGER_WARN_ENABLED := true
		_LOGGER_FLUSH_ACTIVE := true
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := []
		_LOGGER_REPEAT_ENABLED := false
		this.ClearLogs()
		this.Source := _PNL_Source(this)
		this.Native := _PNL_Native(this)
		this.Models := _PNL_Models()
		Options := Map("source_owner", this.Source, "models_owner", this.Models, "native_owner", this.Native,
			"format", ObjBindMethod(this, "Format"), "notify", ObjBindMethod(this, "Notify"),
			"build", ObjBindMethod(this, "Build"), "timer", ObjBindMethod(this, "Timer"))
		if IsSet(PanelOptions)
			for Key, Value in PanelOptions
				Options[Key] := Value
		this.PanelOptions := Options
		this.Panel := LLM_LocalServerPanel(Options)
		_LLM_LocalServerPanel := this.Panel
		this.Native.Projection := this.Projection()
	}

	Projection(Overrides := unset) {
		Entries := Map("alpha", Map("Id", "entry-1", "Provider", "alpha", "Model", "model-two"),
			"beta", 0)
		Result := Map("order", ["beta", "alpha"], "servers", _PNL_Catalogue(), "stale", false,
			"entries", Map("entries", Entries, "authority", 7, "backend", "api",
				"menu_owner", this.MenuState, "active_id", "entry-1"),
			"receipts", Map("alpha", "receipt-alpha", "beta", "receipt-beta"),
			"view", 11, "models", 22, "configuration", 33, "cache", this.Native.Cache, "rescan", 44,
			"controller", 55, "results", Map("alpha", _PNL_Verdict(), "beta", 0),
			"detected", ["alpha"], "sweeping", false)
		if IsSet(Overrides)
			for Key, Value in Overrides
				Result[Key] := Value
		return Result
	}

	/** Forgets recorded lines and the logger's repeat memory, so each case logs afresh. */
	ClearLogs() {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_LEVEL := "INFO", _LOGGER_DEDUP_COUNT := 0
		_LastErrTime := 0
		this.Logs := []
	}

	Log(Line) {
		this.Logs.Push(Line)
	}

	Logged(Text) {
		for Line in this.Logs
			if InStr(Line, Text, true)
				return Line
		return ""
	}

	DirectBuild() {
		global _LLM_MenuBuildCoordinator
		this.Direct.Push(_LLM_MenuBuildCoordinator.LatestReason)
		return true
	}

	Build(Reason) {
		this.Builds.Push(Reason)
		this.Observed.Push(A_IsCritical)
		return this.HasOwnProp("BuildAnswer") ? this.BuildAnswer : 1
	}

	Format(Key, Values*) {
		this.Observed.Push(A_IsCritical)
		Text := Key
		for Value in Values
			Text .= "|" . Value
		this.Formats.Push(Text)
		if HasMethod(this.OnFormat, "Call")
			this.OnFormat.Call()
		return this.HasOwnProp("FormatReturn") ? this.FormatReturn : Text
	}

	Notify(Body, Title, Icon) {
		this.Observed.Push(A_IsCritical)
		this.Notices.Push([Body, Title, Icon])
	}

	Timer(Callback, Period) {
		this.Observed.Push(A_IsCritical)
		this.TimerLog.Push([Callback, Period])
		if HasMethod(this.OnTimer, "Call")
			this.OnTimer.Call(Callback, Period)
		if Period == 0 {
			if this.Timers.Has(ObjPtr(Callback))
				this.Timers.Delete(ObjPtr(Callback))
		} else
			this.Timers[ObjPtr(Callback)] := Callback
		return this.TimerAnswer
	}

	Arms() {
		Count := 0
		for Item in this.TimerLog
			if Item[2] < 0
				Count += 1
		return Count
	}

	/** A published view as _PrepareRows would leave it, for action-level tests. */
	Owner() {
		Panel := this.Panel
		Owner := Map("source", this.Source.Receipt, "receipts", Map("alpha", "receipt-alpha", "beta", "receipt-beta"),
			"native_view", 11, "native_models", 22, "native_configuration", 33, "native_cache", this.Native.Cache,
			"native_rescan", 44, "native_controller", 55, "authority", 7, "generation", Panel.Generation)
		Panel.View := Owner
		return Owner
	}

	Snapshot(Overrides := unset) {
		Result := Map("results", Map("alpha", _PNL_Verdict()), "detected", ["alpha"],
			"active", Map("provider", "alpha", "id", "entry-1", "model", "model-two"),
			"entry_ids", Map("alpha", "entry-1", "beta", ""), "backend", "api", "sweeping", false,
			"authority", 7, "menu_owner", this.MenuState, "active_id", "entry-1")
		if IsSet(Overrides)
			for Key, Value in Overrides
				Result[Key] := Value
		return Result
	}

	Transition(Phase := "resume", Finished := true) {
		global _LifecycleLatestTransition
		_LifecycleLatestTransition := {phase: Phase, finished: Finished, debt: []}
		return _LifecycleLatestTransition
	}

	Dispose() {
		global LLM_LOCAL_API_SERVERS, LLM_API_PROVIDER_ORDER, _LLM_Menu, _LLM_Menu_Loaded, _LLM_Menu_RuntimeActivated
		global _LLM_Menu_ApiPrivateAuthorityGeneration, _LifecycleLatestTransition, _DriverReady
		global _LLM_MenuBuildCoordinator, _LLM_LocalServerPanel, _LLM_LocalServerPanelInitBusy, _LOGGER_TEST_SINK
		global _LOGGER_WARN_ENABLED, _LOGGER_FLUSH_ACTIVE, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_REPEAT_ENABLED
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime
		Suspend(this.WasSuspended)
		for Name, Had in this.Had {
			if Had
				%Name% := this.Saved[Name]
			else
				%Name% := unset
		}
		State := _LLM_Menu_ApiPrivateLifecycleState()
		State["generation"] := this.SavedLifecycle["generation"]
		State["attempt"] := this.SavedLifecycle["attempt"]
	}
}

/** Runs Body(World) and always restores the world. */
_PNL_With(Body, PanelOptions := unset) {
	World := IsSet(PanelOptions) ? _PNL_World(PanelOptions) : _PNL_World()
	try Body.Call(World)
	finally World.Dispose()
}

/** Every port observation so far ran outside Critical. */
_PNL_AssertObservedOutsideCritical(World) {
	AssertTrue(World.Observed.Length > 0, "a port must have been observed")
	for Value in World.Observed
		AssertEqual(0, Value)
}

/** Calls Body with an inherited Critical and checks it is put back. */
_PNL_UnderCritical(Body) {
	Previous := Critical("On")
	try {
		Inherited := A_IsCritical
		Result := Body.Call()
		AssertEqual(Inherited, A_IsCritical, "the inherited Critical is restored")
		return Result
	} finally Critical(Previous)
}
