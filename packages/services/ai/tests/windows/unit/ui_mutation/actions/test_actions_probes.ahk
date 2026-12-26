; tests/unit/ai/ui_mutation/test_actions_probes.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: actions background probes
; DESCRIPTION:
; Every gate of the health and installed-model probes, and what they dispatch.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include actions_fixture.ahk





; ===============================
; ===============================
; ======= 1/ Health Probe =======
; ===============================
; ===============================

_AMA_Dispatch(Sent, Callback, Owner) {
	Sent.Push({Callback: Callback, Owner: Owner})
}

_AMA_Raise(Sent, Callback, Owner) {
	Sent.Push({Callback: Callback, Owner: Owner})
	throw Error("ama dispatch refused")
}

_AMA_HealthGates() {
	global _LLM_Menu, _DriverInputInitPending, LLM_HEALTH_PROBE_THROTTLE_MS
	H := _AMA_Open()
	try {
		Sent := []
		Dispatch := _AMA_Dispatch.Bind(Sent)
		Refused(What) {
			_LLM_Menu_FireHealthProbe(true, 100000, Dispatch)
			AssertEqual(0, Sent.Length, What)
		}
		_DriverInputInitPending := true
		Refused("boot input not ready")
		_DriverInputInitPending := false
		Suspend(true)
		Refused("paused")
		Suspend(false)
		_LLM_Menu["backend"] := "api"
		Refused("remote backend")
		_LLM_Menu["backend"] := "ollama"
		_LLM_Menu["enabled"] := false
		Refused("AI off")
		_LLM_Menu["enabled"] := true
		AssertFalse(_LLM_Menu.Has("last_health_probe_tick"), "a refused probe stamps nothing")

		_DriverInputInitPending := unset
		_LLM_Menu_FireHealthProbe(true, 100000, Dispatch)
		AssertEqual(1, Sent.Length, "an unset boot flag does not block")
		AssertEqual(100000, _LLM_Menu["last_health_probe_tick"])
		AssertEqual("menu_health", Sent[1].Owner["kind"])
		AssertTrue(LLM_AuxIsCurrent(Sent[1].Owner))

		LLM_HEALTH_PROBE_THROTTLE_MS := 3000
		_LLM_Menu_FireHealthProbe(true, 102999, Dispatch)
		AssertEqual(1, Sent.Length, "one millisecond inside the window")
		AssertEqual(100000, _LLM_Menu["last_health_probe_tick"])
		_LLM_Menu_FireHealthProbe(true, 103000, Dispatch)
		AssertEqual(2, Sent.Length, "the window has elapsed")
		_LLM_Menu["last_health_probe_tick"] := 0
		_LLM_Menu_FireHealthProbe(true, 100, Dispatch)
		AssertEqual(3, Sent.Length, "no earlier probe means no window")
		_LLM_Menu["last_health_probe_tick"] := 1
		_LLM_Menu_FireHealthProbe(true, 100, Dispatch)
		AssertEqual(3, Sent.Length, "an early tick is still a probe")

		_LLM_Menu["last_health_probe_tick"] := 0
		Before := A_TickCount
		_LLM_Menu_FireHealthProbe(true, , Dispatch)
		AssertTrue(_LLM_Menu["last_health_probe_tick"] >= Before)
		AssertTrue(_LLM_Menu["last_health_probe_tick"] <= A_TickCount)
	} finally _AMA_Close(H)
}
Test("ai-actions: the health probe obeys every gate and its throttle", _AMA_HealthGates)

_AMA_HealthResult() {
	global _LLM_Menu
	H := _AMA_Open()
	try {
		Sent := []
		_AMA_Forget(H)
		_LLM_Menu_FireHealthProbe(true, 100000, _AMA_Dispatch.Bind(Sent))
		Sent[1].Callback.Call(true)
		AssertEqual("ok", _LLM_Menu["last_health_status"])
		AssertEqual(1, H.Builds.Length)
		AssertEqual("aux_completion", H.Builds[1])
		AssertFalse(LLM_AuxIsCurrent(Sent[1].Owner))

		_LLM_Menu["last_health_probe_tick"] := 0
		_LLM_Menu_FireHealthProbe(true, 100000, _AMA_Raise.Bind(Sent))
		AssertEqual(2, Sent.Length)
		AssertFalse(LLM_AuxIsCurrent(Sent[2].Owner), "a refused dispatch releases its owner")
	} finally _AMA_Close(H)
}
Test("ai-actions: the health probe publishes its answer and releases a failed dispatch", _AMA_HealthResult)

_AMA_HealthIdleGate() {
	global _LLM_Menu, LLM_HEALTH_PROBE_IDLE_MAX_MS
	H := _AMA_Open()
	try {
		Sent := []
		Dispatch := _AMA_Dispatch.Bind(Sent)
		LLM_HEALTH_PROBE_IDLE_MAX_MS := 0x7FFFFFFF
		_LLM_Menu_FireHealthProbe(false, 100000, Dispatch)
		AssertEqual(1, Sent.Length, "an attended machine is probed")
		_AMA_Forget(H)
		_LLM_Menu["last_health_probe_tick"] := 0

		LLM_HEALTH_PROBE_IDLE_MAX_MS := -1
		_LLM_Menu_FireHealthProbe(false, 200000, Dispatch)
		_LOGGER_DEDUP_KEY := ""
		_LLM_Menu_FireHealthProbe(false, 210000, Dispatch)
		AssertEqual(1, Sent.Length, "an unattended machine is not probed")
		AssertEqual(0, _LLM_Menu["last_health_probe_tick"], "a gated tick stamps nothing")
		AssertEqual(1, _AMA_Logged(H, "Health probe idle-gated"), "one line per quiet period")
		AssertEqual(0, _AMA_Logged(H, "Health probe resumed"))

		_LLM_Menu_FireHealthProbe(true, 220000, Dispatch)
		AssertEqual(2, Sent.Length, "a forced refresh passes the idle gate")

		LLM_HEALTH_PROBE_IDLE_MAX_MS := 0x7FFFFFFF
		_LLM_Menu["last_health_probe_tick"] := 0
		_LOGGER_DEDUP_KEY := ""
		_LLM_Menu_FireHealthProbe(false, 300000, Dispatch)
		_LOGGER_DEDUP_KEY := ""
		_LLM_Menu["last_health_probe_tick"] := 0
		_LLM_Menu_FireHealthProbe(false, 400000, Dispatch)
		AssertEqual(4, Sent.Length)
		AssertEqual(1, _AMA_Logged(H, "Health probe resumed"), "one line when input returns")

		; The next quiet period is announced again.
		LLM_HEALTH_PROBE_IDLE_MAX_MS := -1
		_LOGGER_DEDUP_KEY := ""
		_AMA_Forget(H)
		_LLM_Menu_FireHealthProbe(false, 500000, Dispatch)
		AssertEqual(1, _AMA_Logged(H, "Health probe idle-gated"))
		LLM_HEALTH_PROBE_IDLE_MAX_MS := 0x7FFFFFFF
		_LLM_Menu["last_health_probe_tick"] := 0
		_LLM_Menu_FireHealthProbe(false, 600000, Dispatch)
	} finally _AMA_Close(H)
}
Test("ai-actions: the idle gate quiets an unattended machine and only it", _AMA_HealthIdleGate)





; ===================================
; ===================================
; ======= 2/ Installed Models =======
; ===================================
; ===================================

_AMA_TagsGates() {
	global _LLM_Menu, _DriverInputInitPending, _LLM_Deps_State
	global _LLM_InstalledTagsCacheAt, LLM_INSTALLED_CACHE_TTL_MS
	H := _AMA_Open()
	try {
		LLM_INSTALLED_CACHE_TTL_MS := 5000
		_LLM_Deps_State := "ready"
		_LLM_InstalledTagsCacheAt := 0
		Sent := []
		Dispatch := _AMA_Dispatch.Bind(Sent)
		Refused(What) {
			_LLM_Menu_FireInstalledTagsProbe(100000, Dispatch)
			AssertEqual(0, Sent.Length, What)
		}
		_DriverInputInitPending := true
		Refused("boot input not ready")
		_DriverInputInitPending := false
		Suspend(true)
		Refused("paused")
		Suspend(false)
		_LLM_Menu["backend"] := "api"
		Refused("remote backend")
		_LLM_Menu["backend"] := "ollama"
		_LLM_Menu["enabled"] := false
		Refused("AI off")
		_LLM_Menu.Delete("enabled")
		Refused("switch unknown")
		_LLM_Menu["enabled"] := true
		_LLM_Deps_State := "pending"
		Refused("daemon not confirmed")
		_LLM_Deps_State := "ready"

		_DriverInputInitPending := unset
		_LLM_Menu_FireInstalledTagsProbe(100, Dispatch)
		AssertEqual(1, Sent.Length, "an empty cache has no age")
		AssertEqual("menu_tags", Sent[1].Owner["kind"])
		AssertTrue(LLM_AuxIsCurrent(Sent[1].Owner))

		_LLM_InstalledTagsCacheAt := 100000
		_LLM_Menu_FireInstalledTagsProbe(104999, Dispatch)
		AssertEqual(1, Sent.Length, "one millisecond inside the lifetime")
		_LLM_Menu_FireInstalledTagsProbe(105000, Dispatch)
		AssertEqual(2, Sent.Length, "the lifetime has elapsed")
		_LLM_InstalledTagsCacheAt := 1
		_LLM_Menu_FireInstalledTagsProbe(100, Dispatch)
		AssertEqual(2, Sent.Length, "an early stamp still ages")
		_LLM_InstalledTagsCacheAt := A_TickCount
		_LLM_Menu_FireInstalledTagsProbe(, Dispatch)
		AssertEqual(2, Sent.Length, "the current tick is used when none is given")
		_LLM_InstalledTagsCacheAt := A_TickCount - 6000
		_LLM_Menu_FireInstalledTagsProbe(, Dispatch)
		AssertEqual(3, Sent.Length)

		_LLM_InstalledTagsCacheAt := 0
		_LLM_Menu_FireInstalledTagsProbe(200000, _AMA_Raise.Bind(Sent))
		AssertEqual(4, Sent.Length)
		AssertFalse(LLM_AuxIsCurrent(Sent[4].Owner), "a refused dispatch releases its owner")
	} finally _AMA_Close(H)
}
Test("ai-actions: the installed-model probe obeys every gate and its cache age", _AMA_TagsGates)

_AMA_TagsResult() {
	global _LLM_Deps_State, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	H := _AMA_Open()
	try {
		_LLM_Deps_State := "ready"
		_LLM_InstalledTagsCache := []
		_LLM_InstalledTagsCacheAt := 0
		Sent := []
		_LLM_Menu_FireInstalledTagsProbe(100000, _AMA_Dispatch.Bind(Sent))
		Sent[1].Callback.Call(["ama-tag:1b"])
		AssertEqual(1, _LLM_InstalledTagsCache.Length)
		AssertEqual("ama-tag:1b", _LLM_InstalledTagsCache[1])
		AssertFalse(LLM_AuxIsCurrent(Sent[1].Owner))
	} finally _AMA_Close(H)
}
Test("ai-actions: the installed-model probe publishes the listed models", _AMA_TagsResult)
