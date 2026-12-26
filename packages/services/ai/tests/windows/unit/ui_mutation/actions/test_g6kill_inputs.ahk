; tests/unit/ai/ui_mutation/actions/test_g6kill_inputs.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions edge inputs
; DESCRIPTION:
; Missing state keys, throwing observers, boundary idle times and unheld hooks
; that the ordinary action cases never feed the handlers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; ==============================
; ==============================
; ======= 1/ Main Switch =======
; ==============================
; ==============================

_G6K_SwitchWithoutState() {
	global _LLM_Menu, _LLM_Menu_EnableAdmission
	H := _AMA_Open("[llm]`nenabled = true`n")
	Saved := _LLM_Menu_EnableAdmission
	try {
		_LLM_Menu_EnableAdmission := 0
		_LLM_Menu.Delete("enabled")
		_AMA_Forget(H)
		Probes := []
		AssertEqual(false, LLM_Menu_OnToggle(Map("probe", (Callback, Owner) => Probes.Push(Owner))))
		AssertEqual(1, _AMA_Logged(H, "Toggle state observed (enabled=0)."), "an unknown switch reads as off")
		AssertEqual(0, _AMA_Logged(H, "toggle-cancel-admission"), "an unknown switch is never flipped")
		AssertEqual(0, Probes.Length)
		AssertFalse(_LLM_Menu.Has("enabled"))
		AssertEqual(true, _AMA_Persisted(H, "llm.enabled"))
	} finally {
		LLM_Menu_CancelEnableAdmission()
		_LLM_Menu_EnableAdmission := Saved
		_AMA_Close(H)
	}
}
Test("ai-actions g6kill: a switch whose state is unknown is treated as off", _G6K_SwitchWithoutState)

; A bare try in the logger lets a thrown value that is no Error through.
_G6K_ThrowOnEntry(H, Line) {
	H.Logs.Push(Line)
	if InStr(Line, "LLMObservation.toggle-entry.enter")
		throw "g6k observer refused"
}

_G6K_SwitchObserverThrows() {
	global _LLM_Menu
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		LoggerSetTestSink(_G6K_ThrowOnEntry.Bind(H))
		_AMA_Forget(H)
		Raised := ""
		try LLM_Menu_OnToggle()
		catch Any as Thrown
			Raised := Thrown
		AssertEqual("g6k observer refused", Raised)
		AssertEqual(1, _AMA_Logged(H, "LLMObservation.toggle-entry.returned] LLM stage returned (status=not-confirmed"),
			"the entry observation is closed even when opening it raised")
		AssertTrue(_LLM_Menu["enabled"])
	} finally _AMA_Close(H)
}
Test("ai-actions g6kill: a raising entry observation is still closed", _G6K_SwitchObserverThrows)

_G6K_DeleteRowWithoutModel() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		_LLM_Menu.Delete("model")
		_AMA_Forget(H)
		AssertEqual(false, _LLM_Menu_OnOllamaDeleteModel())
		AssertEqual(1, H.Notices.Length)
		AssertEqual(t("menu.llm.ollama_runtime.no_model"), H.Notices[1].Message)
		AssertEqual(0, H.Dialogs.Length, "no deletion is offered without a selected model")
	} finally _AMA_Close(H)
}
Test("ai-actions g6kill: an absent model choice offers no deletion", _G6K_DeleteRowWithoutModel)





; ===============================
; ===============================
; ======= 2/ Health Probe =======
; ===============================
; ===============================

_G6K_ProbeDefaultsToIdleGate() {
	global _LLM_Menu, LLM_HEALTH_PROBE_IDLE_MAX_MS
	H := _AMA_Open()
	try {
		Sent := []
		Dispatch := _AMA_Dispatch.Bind(Sent)
		LLM_HEALTH_PROBE_IDLE_MAX_MS := -1
		_LLM_Menu_FireHealthProbe(, 100000, Dispatch)
		AssertEqual(0, Sent.Length, "a probe nobody forced obeys the idle gate")
		LLM_HEALTH_PROBE_IDLE_MAX_MS := 0x7FFFFFFF
		_LLM_Menu_FireHealthProbe(, 100000, Dispatch)
		AssertEqual(1, Sent.Length)
	} finally _AMA_Close(H)
}
Test("ai-actions g6kill: an unforced probe obeys the idle gate", _G6K_ProbeDefaultsToIdleGate)

_G6K_ProbeIdleCeilingIsInclusive() {
	global _LLM_Menu, LLM_HEALTH_PROBE_IDLE_MAX_MS
	H := _AMA_Open()
	try {
		Sent := []
		Dispatch := _AMA_Dispatch.Bind(Sent)
		Exact := 0
		Deadline := A_TickCount
		; A trial counts only when the idle time did not move around the call.
		while Exact < 3 && TickElapsed(Deadline) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_LLM_Menu["last_health_probe_tick"] := 0
			Before := Sent.Length
			Idle := A_TimeIdlePhysical
			LLM_HEALTH_PROBE_IDLE_MAX_MS := Idle
			_LLM_Menu_FireHealthProbe(false, 100000, Dispatch)
			if A_TimeIdlePhysical != Idle
				continue
			AssertEqual(Before + 1, Sent.Length, "idle for exactly the ceiling is still attended")
			Exact += 1
		}
		AssertEqual(3, Exact, "precondition: the idle time can be sampled")
	} finally _AMA_Close(H)
}
Test("ai-actions g6kill: the idle ceiling itself is still attended", _G6K_ProbeIdleCeilingIsInclusive)

_G6K_ProbeIdleLinesAreEdges() {
	global _LLM_Menu, LLM_HEALTH_PROBE_IDLE_MAX_MS, _LOGGER_DEDUP_KEY
	H := _AMA_Open()
	try {
		Sent := []
		Dispatch := _AMA_Dispatch.Bind(Sent)
		Tick(Ceiling, Now) {
			LLM_HEALTH_PROBE_IDLE_MAX_MS := Ceiling
			_LLM_Menu["last_health_probe_tick"] := 0
			; The logger folds an identical line into its predecessor.
			_LOGGER_DEDUP_KEY := ""
			_LLM_Menu_FireHealthProbe(false, Now, Dispatch)
		}
		Tick(0x7FFFFFFF, 100000)
		_AMA_Forget(H)
		Tick(-1, 200000)
		Tick(-1, 300000)
		AssertEqual(1, _AMA_Logged(H, "Health probe idle-gated"), "one line per quiet period")
		Tick(0x7FFFFFFF, 400000)
		Tick(0x7FFFFFFF, 500000)
		AssertEqual(1, _AMA_Logged(H, "Health probe resumed"), "one line per wake-up")
		AssertEqual(3, Sent.Length)
	} finally _AMA_Close(H)
}
Test("ai-actions g6kill: the idle gate logs its edges only", _G6K_ProbeIdleLinesAreEdges)





; ==================================
; ==================================
; ======= 3/ Profile Choices =======
; ==================================
; ==================================

_G6K_ProfileIdTypes() {
	Candidate := _AMA_Menu()
	; A Map looks a float key up by its text, so only the type check refuses it.
	Candidate["user_profiles"] := [Map("id", "1.5"), Map("id", "mutated")]
	AssertEqual(false, _LLM_Menu_SetProfileCandidate(Candidate, 1.5), "a number is no profile id")
	AssertEqual("basic", Candidate["profile_id"])
	AssertEqual(true, _LLM_Menu_SetProfileCandidate(Candidate, "1.5"))
	AssertEqual("1.5", Candidate["profile_id"])
	AssertEqual(true, _LLM_Menu_SetProfileCandidate(Candidate, "mutated"), "any non-empty id can be picked")
	AssertEqual("mutated", Candidate["profile_id"])
}
Test("ai-actions g6kill: a profile is picked by its text id only", _G6K_ProfileIdTypes)





; =========================================
; =========================================
; ======= 4/ Bridge and Model Check =======
; =========================================
; =========================================

_G6K_BridgeWithoutWatcher() {
	global _PrefixInputHook, _LLM_Bridge_DispatcherCharFn
	H := _AMA_BridgeOpen()
	try {
		for Watcher in ["none", "unset"] {
			_PrefixInputHook := Watcher == "none" ? 0 : unset
			_LLM_Bridge_RegisterDispatcherFallback()
			AssertTrue(_AMA_Subscribed(_LLM_Bridge_DispatcherCharFn), "precondition: the fallback is subscribed")
			AssertEqual(true, LLM_Menu_TryStartBridge(), Watcher)
			AssertTrue(_AMA_Subscribed(_LLM_Bridge_DispatcherCharFn),
				"without a prefix watcher the fallback keeps the keystrokes: " . Watcher)
			_LLM_Bridge_UnregisterDispatcherFallback()
		}
	} finally {
		_LLM_Bridge_UnregisterDispatcherFallback()
		_AMA_Close(H)
	}
}
Test("ai-actions g6kill: the fallback stays subscribed while no watcher exists", _G6K_BridgeWithoutWatcher)

_G6K_ModelDefaultFromTable() {
	global _LLM_Menu, LLM_Defaults, _LLM_LOCAL_DEFAULTS
	Other := ""
	for Name in LLM_GetAllModelNames() {
		if Name != _LLM_LOCAL_DEFAULTS["llm_model"] && _LLM_ResolveOllamaTagCore(Name, false) != Name {
			Other := Name
			break
		}
	}
	AssertTrue(Other != "", "precondition: the catalogue holds another model")
	H := _AMA_ModelOpen("", [_LLM_ResolveOllamaTagCore(Other, false),
		_LLM_ResolveOllamaTagCore(_LLM_LOCAL_DEFAULTS["llm_model"], false)])
	Had := IsSet(LLM_Defaults), Saved := Had ? LLM_Defaults : 0
	try {
		LLM_Defaults := Had ? Saved.Clone() : Map()
		LLM_Defaults["llm_model"] := Other
		AssertEqual(true, LLM_Menu_EnsureModelReady())
		AssertEqual(Other, _LLM_Menu["model"], "the loaded defaults name the default model")
		AssertEqual(Other, _AMA_Persisted(H, "llm.models.ollama"))
	} finally {
		LLM_Defaults := Had ? Saved : unset
		_AMA_Close(H)
	}
}
Test("ai-actions g6kill: the adopted default model comes from the defaults table", _G6K_ModelDefaultFromTable)

_G6K_ModelCorrectionWarnsOnce() {
	global _LLM_Menu, _LOGGER_DEDUP_KEY
	H := _AMA_ModelOpen("g6k-missing", ["g6k-installed:1b"])
	try {
		AssertEqual(true, LLM_Menu_EnsureModelReady())
		AssertEqual(1, _AMA_Logged(H, "Model 'g6k-missing' (tag 'g6k-missing') is not installed"))
		AssertEqual(0, _AMA_Logged(H, "Unknown model 'g6k-missing'"),
			"the correction line is the only report of the old choice")
	} finally _AMA_Close(H)
}
Test("ai-actions g6kill: a corrected model is reported once", _G6K_ModelCorrectionWarnsOnce)
