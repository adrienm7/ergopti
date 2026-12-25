; tests/unit/ai/api/test_ollama_boot_defaults.ahk

; ==============================================================================
; MODULE: Ollama Client Boot Defaults Tests
; DESCRIPTION:
; The Ollama client starts on sentinels that no request may use, then takes its
; port, keep-alive and timings from the shared registries. These tests record
; the values the module starts with, and check which registry entry reaches each
; setting, that an incomplete registry changes nothing, and that a port change
; retires the requests of the old address.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Values Before The Boot =============
; ===============================================
; ===============================================

; Read while the script loads, before any test can call a boot loader.
global _LOBD_Start := Map(
	"port", LLM_OLLAMA_PORT, "base_url", LLM_OLLAMA_BASE_URL,
	"generation", _LLM_AuxGeneration, "owner_counter", _LLM_AuxOwnerCounter,
	"debt_counter", _LLM_AuxCleanupDebtCounter, "keep_alive", LLM_OLLAMA_KEEP_ALIVE,
	"delete_timeout", LLM_OLLAMA_DELETE_TIMEOUT_MS, "poll", LLM_OLLAMA_POLL_MS,
	"preflight_port", _LLM_Ollama_PreflightPort, "async_counter", _LLM_Ollama_AsyncCounter,
	"pending", _LLM_Ollama_Pending, "last_sweep", _LLM_Ollama_LastSweepTick,
	"ready", _LLM_Ollama_IsReady, "retry_model", _LLM_Ollama_WarmupRetryModel,
	"repair_port", _LLM_Ollama_RepairPort, "warmup_started", _LLM_Ollama_WarmupStartedTick,
	"warmup_generation", _LLM_Ollama_WarmupGeneration, "warmup_http", _LLM_Ollama_WarmupHttp,
	"warmup_pending", _LLM_Ollama_WarmupPendingFn,
	"curl_debt_counter", _LLM_CurlCleanupDebtCounter, "curl_timer", _LLM_CurlCleanupRetryTimer)

_LOBD_StartsOnSentinels() {
	global _LOBD_Start
	for Key, Expected in Map("port", 0, "base_url", "http://localhost:0", "generation", 1,
		"owner_counter", 0, "debt_counter", 0, "keep_alive", "", "delete_timeout", 0, "poll", 0,
		"preflight_port", 0, "async_counter", 0, "pending", "", "last_sweep", 0, "ready", false,
		"retry_model", "", "repair_port", 0, "warmup_started", 0, "warmup_generation", 0,
		"warmup_http", 0, "warmup_pending", 0, "curl_debt_counter", 0, "curl_timer", 0)
		AssertEqual(Expected, _LOBD_Start[Key], "before the boot, " . Key)
}
Test("Ollama defaults: the client loads idle and without an address", _LOBD_StartsOnSentinels)

_LOBD_Budgets() {
	global LLM_OLLAMA_TIMEOUT, LLM_OLLAMA_MAX_INFLIGHT, _LLM_OLLAMA_ORPHAN_SWEEP_MS
	global _LLM_Ollama_WarmupRetryIntervalMs, LLM_OLLAMA_WARMUP_TIMEOUT, _LLM_OLLAMA_WARMUP_POLL_MS
	global _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES, _LLM_OLLAMA_STREAM_FLUSH_RETRY_MS
	global LLM_OLLAMA_STREAM_MAX_READ_BYTES, LLM_CURL_CLEANUP_RETRY_MS
	AssertEqual(180000, LLM_OLLAMA_TIMEOUT, "a cold CPU inference gets three minutes")
	AssertEqual(90000, LLM_OLLAMA_WARMUP_TIMEOUT, "a warmup gets half of that")
	AssertEqual(16, LLM_OLLAMA_MAX_INFLIGHT)
	AssertEqual(60000, _LLM_OLLAMA_ORPHAN_SWEEP_MS, "one orphan sweep a minute")
	AssertEqual(5000, _LLM_Ollama_WarmupRetryIntervalMs)
	AssertEqual(250, _LLM_OLLAMA_WARMUP_POLL_MS)
	AssertEqual(5, _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES)
	AssertEqual(40, _LLM_OLLAMA_STREAM_FLUSH_RETRY_MS)
	AssertEqual(131072, LLM_OLLAMA_STREAM_MAX_READ_BYTES, "one poll reads at most 128 KiB")
	AssertEqual(50, LLM_CURL_CLEANUP_RETRY_MS)
}
Test("Ollama defaults: the client's own budgets", _LOBD_Budgets)




; ===============================================
; ===============================================
; ======= 2/ Shared Registries ==================
; ===============================================
; ===============================================

_LOBD_TimingsReachTheirSettings(World) {
	global LLM_OLLAMA_POLL_MS, LLM_REMOTE_TIMEOUT_MS, LLM_REMOTE_POLL_MS, LLM_INSTALLED_CACHE_TTL_MS
	global LLM_DEPS_POLL_TIMEOUT_MS, LLM_REMOTE_READY_PING_DEADLINE_MS, LLM_OLLAMA_DELETE_TIMEOUT_MS
	Saved := [LLM_REMOTE_TIMEOUT_MS, LLM_REMOTE_POLL_MS, LLM_INSTALLED_CACHE_TTL_MS,
		LLM_DEPS_POLL_TIMEOUT_MS, LLM_REMOTE_READY_PING_DEADLINE_MS]
	World["timings"] := Map("llm/poll_interval_ms", 101, "llm/ollama_delete_timeout_ms", 102,
		"llm/request_timeout_ms", 103, "llm/installed_cache_ttl_ms", 104,
		"llm/dependency_bootstrap_timeout_ms", 105)
	try {
		LLMApiLoadTimings()
		AssertEqual(101, LLM_OLLAMA_POLL_MS)
		AssertEqual(101, LLM_REMOTE_POLL_MS)
		AssertEqual(102, LLM_OLLAMA_DELETE_TIMEOUT_MS)
		AssertEqual(103, LLM_REMOTE_TIMEOUT_MS)
		AssertEqual(103, LLM_REMOTE_READY_PING_DEADLINE_MS)
		AssertEqual(104, LLM_INSTALLED_CACHE_TTL_MS)
		AssertEqual(105, LLM_DEPS_POLL_TIMEOUT_MS)
	} finally {
		LLM_REMOTE_TIMEOUT_MS := Saved[1], LLM_REMOTE_POLL_MS := Saved[2]
		LLM_INSTALLED_CACHE_TTL_MS := Saved[3], LLM_DEPS_POLL_TIMEOUT_MS := Saved[4]
		LLM_REMOTE_READY_PING_DEADLINE_MS := Saved[5]
	}
}
Test("Ollama defaults: each timing comes from its shared registry entry",
	_LRL_With.Bind(_LOBD_TimingsReachTheirSettings))

_LOBD_WithDefaults(Body, World) {
	global LLM_Defaults
	Had := IsSet(LLM_Defaults), Saved := Had ? LLM_Defaults : 0
	try Body.Call(World)
	finally LLM_Defaults := Had ? Saved : unset
}

_LOBD_IncompleteDefaults(World) {
	global LLM_Defaults, LLM_OLLAMA_KEEP_ALIVE, LLM_OLLAMA_PORT
	LLM_OLLAMA_KEEP_ALIVE := "previous"
	Ports := []
	Accept := (Port) => (Ports.Push(Port), 1)
	Refuse(Why) {
		AssertEqual(false, LLM_Ollama_LoadDefaults(Accept), Why)
		AssertEqual(0, Ports.Length, Why . ": the client's port is not touched")
		AssertEqual("previous", LLM_OLLAMA_KEEP_ALIVE, Why . ": the keep-alive is not touched")
	}
	LLM_Defaults := unset
	Refuse("no registry")
	for Invalid in [0, "", ["llm_ollama_owned_port"]] {
		LLM_Defaults := Invalid
		Refuse("a registry that is not a map")
	}
	LLM_Defaults := Map("llm_ollama_keep_alive", "7m")
	Refuse("no port")
	LLM_Defaults := Map("llm_ollama_owned_port", 14000)
	Refuse("no keep-alive")
	LLM_Defaults := Map("llm_ollama_owned_port", 80, "llm_ollama_keep_alive", "7m")
	Refuse("a privileged port")
	LLM_Defaults := Map("llm_ollama_owned_port", 14000, "llm_ollama_keep_alive", 7)
	Refuse("a keep-alive without its unit")

	LLM_Defaults := Map("llm_ollama_owned_port", 14000, "llm_ollama_keep_alive", "7m")
	for Answer in [0, 2, "1", ""] {
		AssertEqual(false, LLM_Ollama_LoadDefaults(_LRL_Does(World, "port", Answer)),
			"a port setter must acknowledge with exactly true")
		AssertEqual("previous", LLM_OLLAMA_KEEP_ALIVE)
	}
	AssertEqual(true, LLM_Ollama_LoadDefaults(Accept))
	AssertEqual("14000", _LRL_Joined(Ports))
	AssertEqual("7m", LLM_OLLAMA_KEEP_ALIVE)
	AssertEqual(18434, LLM_OLLAMA_PORT, "an injected setter replaces the client's own")

	LLM_Defaults["llm_ollama_keep_alive"] := "9m"
	AssertEqual(true, LLM_Ollama_LoadDefaults())
	AssertEqual(14000, LLM_OLLAMA_PORT, "the client's own setter publishes the port")
	AssertEqual("9m", LLM_OLLAMA_KEEP_ALIVE)
}
Test("Ollama defaults: an incomplete registry changes nothing",
	_LRL_With.Bind(_LOBD_WithDefaults.Bind(_LOBD_IncompleteDefaults)))

_LOBD_PortChange(World) {
	global LLM_Defaults, LLM_OLLAMA_PORT, LLM_OLLAMA_BASE_URL
	LLM_Defaults := Map("llm_ollama_port", 11434)
	Owner := LLM_AuxBegin("tags")
	for Invalid in [1023, 65536, "port", 12.5, 11434] {
		AssertEqual(false, LLM_Ollama_SetPort(Invalid), "refused port " . Invalid)
		AssertEqual(18434, LLM_OLLAMA_PORT)
		AssertEqual("http://127.0.0.1:18434", LLM_OLLAMA_BASE_URL)
	}
	AssertEqual(true, LLM_Ollama_SetPort("18434"))
	AssertEqual("http://localhost:18434", LLM_OLLAMA_BASE_URL)
	AssertEqual(true, LLM_AuxIsCurrent(Owner), "the same port keeps the requests in flight")
	AssertEqual(41, LLM_AuxGeneration())
	AssertEqual(true, LLM_Ollama_SetPort(18435))
	AssertEqual(18435, LLM_OLLAMA_PORT)
	AssertEqual("http://localhost:18435", LLM_OLLAMA_BASE_URL)
	AssertEqual(false, LLM_AuxIsCurrent(Owner), "a new port retires the requests of the old one")
	AssertEqual(42, LLM_AuxGeneration())
}
Test("Ollama defaults: a new port retires the requests of the old address",
	_LRL_With.Bind(_LOBD_WithDefaults.Bind(_LOBD_PortChange)))
