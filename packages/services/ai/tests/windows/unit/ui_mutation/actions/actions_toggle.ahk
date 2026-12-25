; tests/unit/ai/ui_mutation/actions_toggle.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions main switch
; DESCRIPTION:
; LLM_Menu_OnToggle admission, re-entry, observations and the committed tail.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; ================================
; ================================
; ======= 1/ Click Handler =======
; ================================
; ================================

_AMA_EnablePortFake(Seen) {
	return Map("probe", (Callback, Owner) => Seen.Push(Owner))
}

; An enable waits until every earlier request gave its files back. On a real Windows the
; process of an earlier test may still hold one for a moment.
_AMA_AwaitSettledRequests() {
	Started := A_TickCount
	while !(LLM_AuxRetryCleanupDebt() && LLM_CurlRetryCleanupDebt())
		&& A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	AssertTrue(LLM_AuxRetryCleanupDebt(), "an earlier request still owes its cleanup")
	AssertTrue(LLM_CurlRetryCleanupDebt(), "an earlier curl still owes its files")
	AssertFalse(A_IsSuspended, "an earlier test left the driver paused")
}

_AMA_ToggleAdmitsOllamaEnable() {
	global _LLM_Menu, _LLM_Menu_EnableAdmission
	H := _AMA_Open("[llm]`nenabled = false`n")
	Saved := _LLM_Menu_EnableAdmission
	try {
		_LLM_Menu_EnableAdmission := 0
		_LLM_Menu["enabled"] := false
		_AMA_AwaitSettledRequests()
		_AMA_Forget(H)
		Probes := []
		AssertTrue(LLM_Menu_OnToggle(_AMA_EnablePortFake(Probes)))
		AssertEqual(1, Probes.Length, "switching Ollama on goes through the version probe")
		AssertFalse(_LLM_Menu["enabled"], "nothing is committed before the receipt")
		AssertEqual(false, _AMA_Persisted(H, "llm.enabled"))
		AssertEqual(1, _AMA_Logged(H, "Toggle state observed (enabled=0)."))
		AssertEqual(1, _AMA_Logged(H, "LLMObservation.toggle-entry.returned"))
		AssertEqual(1, _AMA_Logged(H, "status=confirmed"))
		AssertEqual(0, _AMA_Logged(H, "toggle-cancel-admission"))
		AssertEqual(0, _AMA_Logged(H, "Toggle clicked"))
	} finally {
		LLM_Menu_CancelEnableAdmission()
		_LLM_Menu_EnableAdmission := Saved
		_AMA_Close(H)
	}
}
Test("ai-actions: enabling Ollama from off requests admission only", _AMA_ToggleAdmitsOllamaEnable)

_AMA_ToggleDisables() {
	global _LLM_Menu, _LLM_Menu_EnableAdmission
	H := _AMA_Open("[llm]`nenabled = true`n")
	Saved := _LLM_Menu_EnableAdmission
	try {
		Request := Map("active", true, "aux", 0)
		_LLM_Menu_EnableAdmission := Request
		_AMA_Forget(H)
		AssertTrue(LLM_Menu_OnToggle())
		AssertFalse(Request["active"], "switching off retires the pending admission")
		AssertFalse(IsObject(_LLM_Menu_EnableAdmission))
		AssertFalse(_LLM_Menu["enabled"])
		AssertEqual(false, _AMA_Persisted(H, "llm.enabled"))
		AssertEqual(1, _AMA_Logged(H, "Toggle state observed (enabled=1)."))
		AssertEqual(1, _AMA_Logged(H, "LLMObservation.toggle-cancel-admission.enter"))
		AssertEqual(1, _AMA_Logged(H, "LLMObservation.toggle-cancel-admission.returned"))
		AssertEqual(1, _AMA_Logged(H, "LLMObservation.toggle-entry.enter"))
		AssertEqual(1, _AMA_Logged(H, "LLMObservation.toggle-entry.returned"))
		AssertEqual(1, _AMA_Logged(H, "Toggle clicked — enabled: false."))
		AssertEqual(1, H.Builds.Length)
		AssertEqual("toggle_committed", H.Builds[1])
	} finally {
		_LLM_Menu_EnableAdmission := Saved
		_AMA_Close(H)
	}
}
Test("ai-actions: switching the AI off cancels admission and commits", _AMA_ToggleDisables)

_AMA_ToggleEnablesRemoteDirectly() {
	global _LLM_Menu, _LLM_Menu_HotkeysAwaitEnable
	H := _AMA_Open('[llm]`nenabled = false`n[llm.models]`nselected = "api"`n')
	Saved := _LLM_Menu_HotkeysAwaitEnable
	try {
		_LLM_Menu_HotkeysAwaitEnable := false
		_LLM_Menu["enabled"] := false
		_LLM_Menu["backend"] := "api"
		_AMA_Forget(H)
		Probes := []
		AssertTrue(LLM_Menu_OnToggle(_AMA_EnablePortFake(Probes)))
		AssertEqual(0, Probes.Length, "a remote backend needs no local probe")
		AssertTrue(_LLM_Menu["enabled"])
		AssertEqual(true, _AMA_Persisted(H, "llm.enabled"))
		AssertEqual(1, _AMA_Logged(H, "Toggle clicked — enabled: true."))
	} finally {
		_LLM_Menu_HotkeysAwaitEnable := Saved
		_AMA_Close(H)
	}
}
Test("ai-actions: enabling a remote backend commits without a probe", _AMA_ToggleEnablesRemoteDirectly)

_AMA_ToggleRefusedCommit() {
	global _LLM_Menu, _ConfigBootReadFailed
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		_ConfigBootReadFailed := true
		_AMA_Forget(H)
		AssertFalse(LLM_Menu_OnToggle())
		AssertTrue(_LLM_Menu["enabled"])
		AssertEqual(1, _AMA_Logged(H, "Could not persist the LLM enabled-state change:"))
		AssertEqual(0, _AMA_Logged(H, "Toggle clicked"))
		AssertEqual(0, H.Builds.Length)
		AssertEqual(1, _AMA_Logged(H, "LLMObservation.toggle-entry.returned] LLM stage returned (status=refused"))
	} finally _AMA_Close(H)
}
Test("ai-actions: a refused switch leaves the AI as it was", _AMA_ToggleRefusedCommit)

_AMA_ToggleReentry(H, Seen, Line) {
	H.Logs.Push(Line)
	if Seen.Length == 0 && InStr(Line, "Toggle state observed") {
		Seen.Push("entered")
		Seen.Push(LLM_Menu_OnToggle())
	}
}

_AMA_ToggleRefusesReentry() {
	global _LLM_Menu
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		Seen := []
		LoggerSetTestSink(_AMA_ToggleReentry.Bind(H, Seen))
		_AMA_Forget(H)
		AssertTrue(LLM_Menu_OnToggle())
		AssertEqual(2, Seen.Length)
		AssertEqual(false, Seen[2], "a click landing inside the first is refused")
		AssertEqual(1, _AMA_Logged(H, "status=reentrant-refusal"))
		AssertEqual(1, _AMA_Logged(H, "Toggle clicked"), "only one switch happened")
		AssertFalse(_LLM_Menu["enabled"])

		; The guard is released afterwards.
		_LLM_Menu["backend"] := "api"
		_AMA_Forget(H)
		global _LLM_Menu_HotkeysAwaitEnable := false
		AssertTrue(LLM_Menu_OnToggle(), "the next click is served")
		AssertTrue(_LLM_Menu["enabled"])
	} finally _AMA_Close(H)
}
Test("ai-actions: a re-entrant switch click is refused once", _AMA_ToggleRefusesReentry)

_AMA_ToggleReleasesAfterThrow() {
	global _LLM_Menu
	H := _AMA_Open("[llm]`nenabled = true`n")
	try {
		Live := _LLM_Menu
		_LLM_Menu := ""
		_AMA_Forget(H)
		AssertThrows(() => LLM_Menu_OnToggle())
		AssertEqual(1, _AMA_Logged(H, "status=not-confirmed"))
		_LLM_Menu := Live
		AssertTrue(LLM_Menu_OnToggle(), "a raising click must not lock the switch")
		AssertFalse(_LLM_Menu["enabled"])
	} finally _AMA_Close(H)
}
Test("ai-actions: the switch guard is released when a click raises", _AMA_ToggleReleasesAfterThrow)





; ===================================
; ===================================
; ======= 2/ Committed Switch =======
; ===================================
; ===================================

; Counts the health probe's reads of the backend, which is how its timer shows.
class _AMA_ProbeWitness extends Map {
	Reads := 0
	__Item[Key] {
		get {
			if Key == "backend"
				this.Reads += 1
			return super[Key]
		}
		set => super[Key] := value
	}
}

_AMA_Witness() {
	Witness := _AMA_ProbeWitness()
	for Key, Value in _AMA_Menu()
		Witness[Key] := Value
	Witness["backend"] := "api"
	return Witness
}

_AMA_CommittedOnArmsRuntime() {
	global _LLM_Menu, _LLM_Menu_HotkeysAwaitEnable, _LLM_Menu_FirstRestoreHotkeysDeferred
	global LLM_HEALTH_PROBE_INTERVAL_MS, HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION
	global _LLM_Bridge_Active, KeyboardShortcutAssignments
	H := _AMA_Open()
	SavedAwait := _LLM_Menu_HotkeysAwaitEnable, SavedDeferred := _LLM_Menu_FirstRestoreHotkeysDeferred
	SavedVersion := HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION
	try {
		HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION := "999.0.0"
		LLM_HEALTH_PROBE_INTERVAL_MS := 30
		Witness := _AMA_Witness()
		Witness["backend"] := "ama-unsupported"
		_LLM_Menu := Witness
		_KeyboardShortcutAiHandles()["ama_slot"] := "ama-unknown-handle"
		_LLM_Bridge_Active := true
		_LLM_Menu_HotkeysAwaitEnable := true
		_AMA_Forget(H)
		Epoch := _AMA_Epoch()
		Critical("On")
		Result := _LLM_Menu_ApplyToggleCommitted(Map("enabled", true))
		; Keep the deferred hotkey activation from binding anything real.
		Deferred := _LLM_Menu_FirstRestoreHotkeysDeferred
		_LLM_Menu_FirstRestoreHotkeysDeferred := false
		Critical("Off")
		AssertTrue(Result)
		AssertTrue(Deferred, "the hotkeys left inactive at boot are scheduled")
		AssertFalse(_LLM_Menu_HotkeysAwaitEnable)
		AssertEqual(Epoch + 1, _AMA_Epoch(), "one backend lifecycle is captured")
		AssertTrue(_AMA_Await(() => _AMA_Logged(H, "unsupported backend 'ama-unsupported'") == 1),
			"the captured lifecycle runs")
		AssertTrue(_AMA_Await(() => _AMA_Logged(H, "curl 999.0.0 or later is required") == 1),
			"the curl requirement is checked")
		Reads := Witness.Reads
		AssertTrue(_AMA_Await(() => Witness.Reads >= Reads + 3), "the health probe repeats")
		AssertTrue(_LLM_Bridge_Active, "switching on stops nothing")
		AssertEqual(0, _AMA_Logged(H, "the AI was switched off"))
		AssertEqual(1, H.Builds.Length)
		AssertEqual("toggle_committed", H.Builds[1])
		AssertEqual(1, _AMA_Logged(H, "Toggle clicked — enabled: true."))
	} finally {
		if _KeyboardShortcutAiHandles().Has("ama_slot")
			_KeyboardShortcutAiHandles().Delete("ama_slot")
		_LLM_Menu_HotkeysAwaitEnable := SavedAwait
		_LLM_Menu_FirstRestoreHotkeysDeferred := SavedDeferred
		HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION := SavedVersion
		_AMA_Close(H)
	}
}
Test("ai-actions: a committed switch-on arms probe, lifecycle, hotkeys and curl check", _AMA_CommittedOnArmsRuntime)

_AMA_CommittedOnShowsUiByDefault() {
	global _LLM_Menu, _LLM_Deps_State, _LLM_Deps_Checking, _LLM_Menu_HotkeysAwaitEnable
	H := _AMA_Open()
	Saved := _LLM_Menu_HotkeysAwaitEnable
	try {
		_LLM_Menu_HotkeysAwaitEnable := false
		for ShowUi in [true, false] {
			_LLM_Deps_State := "pending", _LLM_Deps_Checking := false
			_AMA_Forget(H)
			if ShowUi
				_LLM_Menu_ApplyToggleCommitted(Map("enabled", true))
			else
				_LLM_Menu_ApplyToggleCommitted(Map("enabled", true), false)
			Expected := "show_ui=" . (ShowUi ? "true" : "false")
			AssertTrue(_AMA_Await(() => _AMA_Logged(H, Expected) == 1), Expected)
		}
	} finally {
		_LLM_Menu_HotkeysAwaitEnable := Saved
		_AMA_Close(H)
	}
}
Test("ai-actions: the switch-on lifecycle keeps the caller's install visibility", _AMA_CommittedOnShowsUiByDefault)

_AMA_CommittedOffRetiresRuntime() {
	global _LLM_Menu, _LLM_Bridge_Active, _LLM_Engine, LLM_HEALTH_PROBE_INTERVAL_MS
	H := _AMA_Open()
	try {
		LLM_HEALTH_PROBE_INTERVAL_MS := 30
		Witness := _AMA_Witness()
		Witness["enabled"] := false
		_LLM_Menu := Witness
		SetTimer(_LLM_Menu_FireHealthProbe, 30)
		AssertTrue(_AMA_Await(() => Witness.Reads >= 2), "precondition: the probe timer runs")
		_KeyboardShortcutAiHandles()["ama_slot"] := "ama-unknown-handle"
		_LLM_Bridge_Active := true
		_LLM_Engine["enabled"] := true
		_AMA_Forget(H)
		Epoch := _AMA_Epoch(), Generation := LLM_AuxGeneration()
		AssertTrue(_LLM_Menu_ApplyToggleCommitted(Map("enabled", false)))
		Reads := Witness.Reads
		; A second timer of the same period outlives several probe periods.
		Beats := []
		Beat := () => Beats.Push(1)
		SetTimer(Beat, 30)
		try AssertTrue(_AMA_Await(() => Beats.Length >= 4))
		finally SetTimer(Beat, 0)
		AssertEqual(Reads, Witness.Reads, "the health probe timer is disarmed")
		AssertEqual(Epoch + 1, _AMA_Epoch(), "the pending lifecycle is invalidated")
		AssertTrue(LLM_AuxGeneration() > Generation, "Ollama ownership is cancelled")
		AssertFalse(_LLM_Bridge_Active, "the bridge stops")
		AssertFalse(_LLM_Engine["enabled"])
		AssertEqual(1, _AMA_Logged(H, "(the AI was switched off)"), "the agent is retired")
		AssertEqual(1, _AMA_Logged(H, "Slot 'ama_slot' could not follow the AI switch"),
			"the keyboard shortcuts follow the switch")
		AssertEqual(1, H.Builds.Length)
		AssertEqual("toggle_committed", H.Builds[1])
		AssertEqual(1, _AMA_Logged(H, "Toggle clicked — enabled: false."))
	} finally {
		if _KeyboardShortcutAiHandles().Has("ama_slot")
			_KeyboardShortcutAiHandles().Delete("ama_slot")
		_AMA_Close(H)
	}
}
Test("ai-actions: a committed switch-off disarms probe and retires the runtime", _AMA_CommittedOffRetiresRuntime)
