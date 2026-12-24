; tests/unit/ai/prediction/flow/test_prediction_fire_flow.ahk

; ==============================================================================
; MODULE: From the Debounce to the Backend Call (Windows)
; DESCRIPTION:
; Fires LLM_Engine_FirePrediction on recorded ports: nothing leaves the engine
; while a gate holds, and a request that passes records who it is, where it was
; typed and which prompt it names.
;
; FEATURES & RATIONALE:
; 1. One gate, one scenario where it alone holds and one where it does not.
; 2. The fixtures are those of test_prediction_request_admission.ahk; the ones
;    of an Ollama server and of a request plan are shared from here.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

; The typed text of most scenarios; its last five words are the tail.
global LXF_BUFFER := "Demain je vais au marché"

; Fires one request from this process' own window.
_LXF_Fire(Buffer := LXF_BUFFER, Override := 0) {
	LLM_Engine_FirePrediction(Buffer, _LXA_Source(), Override)
}

; Asserts that a fire left the engine as it was and reached no port.
_LXF_AssertNothingHappened(World, Why) {
	global _LLM_Engine
	AssertEqual("", World.Order(), Why . ": no port is called")
	AssertEqual(40, _LLM_Engine["request_id"], Why . ": the current request stays current")
}

; A request plan that gives one fixed dispatch decision and records what is sent.
class _LXF_Plan {
	__New(Decision) {
		this.Decision := Decision
		this.Sent := []
		this.Asked := []
	}

	OnDispatch(Request, NowMs) {
		this.Asked.Push(Request["explicit"])
		return [this.Decision]
	}

	OnSent(NowMs) {
		this.Sent.Push(NowMs)
	}

	OnCancel() {
		return []
	}
}

/**
 * Runs Body() with an admitted Ollama origin, and puts the transport back.
 * @param {Integer} Busy Whether another request holds the single slot, so that
 *     the engine's job is parked, readable and never launched.
 * @param {Func} Body The scenario.
 */
_LXF_WithOllama(Busy, Body) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams, _LLM_Ollama_LastSweepTick
	global _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_AuxCleanupDebt, _LLM_ManagedBootstrap
	global LLM_Defaults, LLM_OLLAMA_PORT, LLM_OLLAMA_BASE_URL, LLM_OLLAMA_KEEP_ALIVE
	Names := ["_LLM_Ollama_LastSweepTick", "_LLM_AuxGeneration", "_LLM_AuxOwners", "_LLM_AuxCleanupDebt",
		"_LLM_ManagedBootstrap", "LLM_OLLAMA_PORT", "LLM_OLLAMA_BASE_URL", "LLM_OLLAMA_KEEP_ALIVE"]
	Saved := Map()
	for Name in Names
		Saved[Name] := %Name%
	HadDefaults := IsSet(LLM_Defaults)
	if HadDefaults
		SavedDefaults := LLM_Defaults
	try {
		SetTimer(_LLM_Ollama_StreamCleanupOrphans, 0)
		_LLM_Ollama_LastSweepTick := A_TickCount
		_LLM_AuxOwners := Map(), _LLM_AuxCleanupDebt := Map(), _LLM_ManagedBootstrap := 0
		LLM_Defaults_Load()
		AssertTrue(LLM_Ollama_LoadDefaults(), "the shipped defaults give an admitted server origin")
		if Busy
			_LLM_Ollama_Async[1000000] := Map("cancelled", false)
		Body()
	} finally {
		_LLM_Ollama_Pending := ""
		if _LLM_Ollama_Async.Has(1000000)
			_LLM_Ollama_Async.Delete(1000000)
		for RequestId, Entry in _LLM_Ollama_Async.Clone() {
			Entry["cancelled"] := true
			_LLM_Ollama_CleanupCurlFiles(Entry)
			_LLM_Ollama_DeleteAsyncOwned(RequestId, Entry)
		}
		_LLM_Ollama_ActiveStreams := []
		for Name in Names
			%Name% := Saved[Name]
		LLM_Defaults := HadDefaults ? SavedDefaults : unset
	}
}





; =========================================
; =========================================
; ======= 2/ Gates before a request =======
; =========================================
; =========================================

; A timer may outlive the engine it was armed for.
_LXF_TornDownEngine() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Warning := "A debounce timer fired against a torn-down engine — prediction dropped."
		for Index, Remains in ["", Map(), Map("request_id", 3)] {
			World.Clear()
			_LLM_Engine := Remains
			_LXF_Fire()
			AssertEqual(1, World.Logged(Warning), "torn-down engine " . Index)
			AssertEqual("", World.Order())
			if (Remains is Map)
				AssertFalse(Remains.Has("timer_active"), "a stale timer writes nothing into what is left")
		}
	}
}
Test("LLM fire: a timer that outlives its engine is dropped", _LXF_TornDownEngine)

_LXF_ClosedGates() {
	for Index, Row in [["disabled", Map("enabled", false), LXF_BUFFER], ["empty text", Map(), ""]]
		_LXA_Run(Row[2], _LXF_AssertClosedGate.Bind(Row[1], Row[3]))
	_LXA_Run(Map(), _Open)
	_Open(World) {
		global _LLM_Engine
		_LLM_Engine["timer_active"] := true
		_LXF_Fire()
		AssertEqual("chain_start loading post", World.Order(), "the open gates let the request through")
		AssertEqual(41, _LLM_Engine["request_id"])
		AssertFalse(_LLM_Engine["timer_active"], "the timer that fired is no longer armed")
	}
}
_LXF_AssertClosedGate(Why, Buffer, World) {
	global _LLM_Engine
	_LLM_Engine["timer_active"] := true
	_LXF_Fire(Buffer)
	_LXF_AssertNothingHappened(World, Why)
	AssertFalse(_LLM_Engine["timer_active"], Why . ": the timer that fired is no longer armed")
}
Test("LLM fire: a disabled engine and an empty text send nothing", _LXF_ClosedGates)

_LXF_PausedDriver() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		Suspend(true)
		try
			_LXF_Fire()
		finally
			Suspend(false)
		_LXF_AssertNothingHappened(World, "paused")
	}
}
Test("LLM fire: a timer armed before the pause sends nothing during it", _LXF_PausedDriver)

; The preview switch governs the automatic bubble only.
_LXF_PreviewSwitch() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global HSE_PreviewSwitches
		HSE_PreviewSwitches := Map("preview_ai_enabled", false)
		_LXF_Fire()
		_LXF_AssertNothingHappened(World, "preview switched off")
		AssertEqual(1, World.Logged("Automatic prediction skipped: the AI preview switch is off."))
		_LXF_Fire(, Map("profile_id", "basic"))
		AssertEqual(1, World.Posts.Length, "a prompt asked for by name is no preview")
	}
}
Test("LLM fire: the preview switch stops automatic predictions only", _LXF_PreviewSwitch)

_LXF_HotstringTooltipFirst() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _TooltipActiveSurface
		_TooltipActiveSurface := {}
		AssertTrue(TooltipIsVisible(), "precondition: a hotstring tooltip is shown")
		_LXF_Fire()
		_LXF_AssertNothingHappened(World, "hotstring tooltip")
		AssertEqual(1, World.Logged("Automatic prediction deferred: a hotstring tooltip is shown."))
		_LXF_Fire(, Map("profile_id", "basic", "live", true))
		_LXF_AssertNothingHappened(World, "hotstring tooltip, live")
		AssertEqual(1, World.Logged("Live prediction deferred: a hotstring tooltip is shown."))
		_LXF_Fire(, Map("profile_id", "basic", "live", false))
		AssertEqual(1, World.Posts.Length, "a prompt asked for by name does not wait")
	}
}
Test("LLM fire: a hotstring tooltip keeps the surface, and the log names who waited", _LXF_HotstringTooltipFirst)

; Runs one fire from a focused field with the password gate as given.
_LXF_FireFromField(FieldOptions, Settings, Source, Body) {
	global SFD_FIELD_CACHE, SFD_PASSWORD_LATCH
	SavedCache := SFD_FIELD_CACHE, SavedLatch := SFD_PASSWORD_LATCH
	SFD_FIELD_CACHE := SavedCache.Clone()
	try
		_LXA_WithFocusedField(FieldOptions, _Focused)
	finally
		SFD_FIELD_CACHE := SavedCache, SFD_PASSWORD_LATCH := SavedLatch
	_Focused(Window, Field) {
		_LXA_Run(Settings, _Body)
	}
	_Body(World) {
		LLM_Engine_FirePrediction(LXF_BUFFER, Source)
		Body(World)
	}
}

_LXF_PasswordFields() {
	Suppressed(World) {
		_LXF_AssertNothingHappened(World, "password field")
		AssertEqual(1, World.Logged("Prediction suppressed — password field detected."))
	}
	Sent(World) {
		Reported := World.Lines.Length ? World.Lines[World.Lines.Length] : ""
		AssertEqual(1, World.Posts.Length, "a public field, or no such preference, lets it through; last line: " . Reported)
	}
	On := Map("disable_password_fields", true), Off := Map("disable_password_fields", false)
	Secure := _LXA_Source(), Public := _LXA_Source()
	Secure["source_secure"] := true, Public["source_secure"] := false
	_LXF_FireFromField("", On, _LXA_Source(), Sent)
	_LXF_FireFromField("Password", On, _LXA_Source(), Suppressed)
	_LXF_FireFromField("Password", On, Public, Suppressed)
	_LXF_FireFromField("", On, Secure, Suppressed)
	_LXF_FireFromField("Password", Off, Secure, Sent)
}
Test("LLM fire: text typed in a password field never leaves, whether read then or now", _LXF_PasswordFields)

; A detector that cannot answer counts as a password field.
_LXF_BrokenDetector() {
	global SFD_FIELD_CACHE
	SavedCache := SFD_FIELD_CACHE
	try
		_LXA_WithFocusedField("", _Focused)
	finally
		SFD_FIELD_CACHE := SavedCache
	_Focused(Window, Field) {
		_LXA_Run(Map("disable_password_fields", true), _Body)
	}
	_Body(World) {
		global SFD_FIELD_CACHE
		SFD_FIELD_CACHE := 0
		Raised := _LXA_Outcome(SFD_IsSecureField)
		AssertFalse(Raised == "accepted", "precondition: the detector raises")
		_LXF_Fire()
		_LXF_AssertNothingHappened(World, "broken detector")
	}
}
Test("LLM fire: a password detector that fails keeps the text here", _LXF_BrokenDetector)

; Excluded by where it was typed, after the older request was superseded.
_LXF_ExcludedSource() {
	_LXA_Run(Map("disabled_apps", [_LXA_OwnProgram()]), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Fire()
		AssertEqual("", World.Order(), "an excluded application sends nothing")
		AssertEqual(41, _LLM_Engine["request_id"], "but its text supersedes the request in flight")
		AssertEqual("preparing", _LLM_Engine["performance_request"].Path)
	}
}
Test("LLM fire: an excluded application sends nothing and still supersedes", _LXF_ExcludedSource)





; ============================================
; ============================================
; ======= 3/ The identity of a request =======
; ============================================
; ============================================

_LXF_RequestIdentity() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Fire()
		Perf := _LLM_Engine["performance_request"]
		AssertEqual(41, Perf.Id)
		AssertTrue(Perf.FirstVisible == false && Perf.FinalLogged == false, "nothing was shown yet")
		AssertEqual("network_sequential", Perf.Path)
		Source := _LLM_Engine["request_accept_source"]
		AssertEqual(41, Source["request_id"])
		AssertEqual(A_ScriptHwnd . "/7", _LXA_Pair(Source))
		AssertEqual(_LXA_OwnProgram(), Source["app_name"])
		AssertEqual("", _LLM_Engine["request_prompt_override"], "an ordinary request names no prompt")
		AssertEqual(_LLM_Engine_RequestSemanticSignature("basic", LLM_FindProfile("basic")),
			_LLM_Engine["active_request_signature"], "its signature is that of its prompt and configuration alone")
		_LLM_Engine.Delete("request_id")
		_LXF_Fire(, Map("profile_id", "translate", "translation_target", "en"))
		Named := _LLM_Engine["request_prompt_override"]
		AssertEqual(1, _LLM_Engine["request_id"], "an engine that never fired starts at one")
		AssertEqual(1, Named["request_id"])
		AssertEqual("translate", Named["profile_id"])
		AssertEqual("en", Named["translation_target"])
		AssertTrue(Named["live"] == false)
		_LXF_Fire(, Map("profile_id", "advanced", "live", true, "num_predictions", 2))
		Named := _LLM_Engine["request_prompt_override"]
		AssertEqual(2, Named["request_id"])
		AssertTrue(Named["live"] == true)
		AssertFalse(Named.Has("translation_target"))
	}
}
Test("LLM fire: a request records who it is, where it came from and which prompt it names", _LXF_RequestIdentity)

; The transport asks again before it sends: the request must still be wanted.
_LXF_TransportAdmission() {
	_LXA_Run(Map("disabled_apps", []), _Body)
	_Body(World) {
		global _LLM_Engine
		_LXF_Fire()
		Current := World.Posts[1]["current"]
		AssertTrue(Current.Call())
		_LLM_Engine["disabled_apps"] := [_LXA_OwnProgram()]
		AssertFalse(Current.Call(), "its application was excluded meanwhile")
		_LLM_Engine["disabled_apps"] := []
		_LLM_Engine["request_id"] += 1
		AssertFalse(Current.Call(), "a newer request took over")
	}
}
Test("LLM fire: the backend call carries the admission of its own request", _LXF_TransportAdmission)
