; tests/unit/ai/servers/test_ollama_managed_plan.ahk

; ==============================================================================
; MODULE: Managed Ollama Plan Tests
; DESCRIPTION:
; Builds the managed Ollama flow with its real constructor and checks everything
; it captures before any admission: the pinned release, each source and digest,
; the budgets, the download's arguments and the runtime's proxy. Then its entry
; point and its probes, refused before any process could start.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Real construction =======
; ====================================
; ====================================

/** Loads the boot timings and points the settings at a private file. */
_NBP_WithBoot(Body) {
	global _TimingsCache, ConfigurationFile, LLM_OLLAMA_BASE_URL, _LLM_Menu, _LLM_ManagedBootstrap, LLM_DEPS_POLL_TIMEOUT_MS
	global _LLM_Deps_Epoch, _LLM_Deps_State, _LLM_Deps_Checking, _LLM_Deps_FailureMessage
	HadDeadline := IsSet(LLM_DEPS_POLL_TIMEOUT_MS)
	Deadline := HadDeadline ? LLM_DEPS_POLL_TIMEOUT_MS : 0
	Saved := [_TimingsCache, ConfigurationFile, LLM_OLLAMA_BASE_URL, _LLM_Menu, _LLM_ManagedBootstrap,
		_LLM_Deps_Epoch, _LLM_Deps_State, _LLM_Deps_Checking, _LLM_Deps_FailureMessage]
	Path := A_Temp . "\managed-plan-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount . ".toml"
	Lines := []
	try {
		TimingsLoadShared()
		LLM_DEPS_POLL_TIMEOUT_MS := 7654321
		AssertTrue(FSWrite(Path, "[llm]`nenabled = false`n"))
		ConfigurationFile := Path
		LLM_OLLAMA_BASE_URL := "http://127.0.0.1:23456"
		_LLM_Menu := Map("backend", "ollama", "model", "menu-model", "enabled", false, "api_entry_id", "entry")
		_LLM_ManagedBootstrap := 0
		_LLM_Deps_Epoch := 7401
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call(Path, Lines)
	} finally {
		LoggerClearTestSink()
		LLM_DEPS_POLL_TIMEOUT_MS := HadDeadline ? Deadline : unset
		_TimingsCache := Saved[1], ConfigurationFile := Saved[2], LLM_OLLAMA_BASE_URL := Saved[3], _LLM_Menu := Saved[4]
		_LLM_ManagedBootstrap := Saved[5], _LLM_Deps_Epoch := Saved[6], _LLM_Deps_State := Saved[7]
		_LLM_Deps_Checking := Saved[8], _LLM_Deps_FailureMessage := Saved[9]
		if FileExist(Path)
			FileDelete(Path)
	}
}

_NBP_Digest(Path) {
	return CryptoSha256Bytes(FSReadBytesStrict(Path))
}

_NBP_Inventory(Names*) {
	global _VendorDir
	Text := ""
	for Name in Names
		Text .= Name . "`n" . _NBP_Digest(_VendorDir . "\" . Name) . "`n"
	return CryptoSha256(Text)
}

_NBP_Plan(Path, Lines) {
	global _SharedDir, _AppDir, _VendorDir
	Flow := OllamaManagedBootstrap("qwen3:0.6b", 7401, 0, 0)
	try {
		Asset := OllamaRuntime_HostArchitecture() == "arm64" ? "windows-arm64" : "windows-amd64"
		Release := JsonParse(FileRead(_SharedDir . "\ai\data\ollama_release.json", "UTF-8"))
		Defaults := JsonParse(FileRead(_SharedDir . "\updater\data\defaults.json", "UTF-8"))
		Directory := _AppDir . "\windows\ai\engine\ollama"
		Root := AppFoldersManagedOllamaRoot()
		Catalogue := _SharedDir . "\ai\data\ollama_release.json"
		Helper := Directory . "\ollama_managed_files.ps1", Acquisition := Directory . "\ollama_managed_acquisition.ps1"
		Policy := _SharedDir . "\core\network\data\proxy_policy.json", Updater := _SharedDir . "\updater\data\defaults.json"
		Serve := _SharedDir . "\ai\data\managed_ollama_environment.json"
		Plan := Flow.Plan.Clone()
		Space := Plan.Delete("free_space"), Download := Plan.Delete("download")
		_NFP_AssertMap(Map("version", Release["version"], "ManagedRoot", Root, "CataloguePath", Catalogue,
			"CatalogueSha256", _NBP_Digest(Catalogue), "AssetId", Asset, "helper", Helper, "helper_sha256", _NBP_Digest(Helper),
			"directory", Directory, "environment", Serve, "environment_sha256", _NBP_Digest(Serve), "port", 23456,
			"deadline_ms", 7654321, "pull_deadline_ms", TimingsGet("llm", "ollama_model_pull_timeout_ms")), Plan, "plan")
		_NFP_AssertMap(Map("asset_bytes", Release["assets"][Asset]["bytes"], "unpacked_bytes", Release["assets"][Asset]["unpacked_bytes"],
			"margin_bytes", TimingsGet("limits", "ollama_install_free_space_margin_bytes")), Space, "free space")
		_NFP_AssertMap(Map("ManagedRoot", Root, "CataloguePath", Catalogue, "CatalogueSha256", _NBP_Digest(Catalogue), "AssetId", Asset,
			"ReleaseHost", Identifiers.Hosts.GITHUB, "ManagedHelperPath", Helper, "ManagedHelperSha256", _NBP_Digest(Helper),
			"AcquisitionHelperPath", Acquisition, "AcquisitionHelperSha256", _NBP_Digest(Acquisition), "VendorDirectory", _VendorDir,
			"VendorSha256", _NBP_Inventory("ergopti_updater_download.ps1", "ergopti_network_routes.ps1", "ergopti_windows_proxy_config.ps1",
				"ergopti_native_proxy_ex.ps1", "ergopti_network_pac.ps1", "ergopti_winhttp_transport.ps1"),
			"ProxyPolicyPath", Policy, "ProxyPolicySha256", _NBP_Digest(Policy), "UpdaterDefaultsPath", Updater,
			"UpdaterDefaultsSha256", _NBP_Digest(Updater),
			"ConnectTimeoutMs", Defaults["release_sources"]["proxy_resolve_timeout_sec"] * 1000,
			"DeadlineMs", Defaults["archive_transfer"]["phase_timeout_ms"]["archive"],
			"ProgressIntervalMs", TimingsGet("llm", "install_progress_poll_ms")), Download, "download plan")
		; Every file whose change must withdraw an install.
		Watched := [Catalogue, Updater, Policy, Serve, _SharedDir . "\core\network\data\route_origins.json",
			_SharedDir . "\core\network\data\proxy_auth_relay.json", Helper, Acquisition, Directory . "\ollama_download_archive.ps1",
			Directory . "\ollama-runtime-launch.ps1", Directory . "\ollama-model-pull.ps1"]
		for Name in ["ergopti_updater_download.ps1", "ergopti_network_routes.ps1", "ergopti_windows_proxy_config.ps1",
				"ergopti_native_proxy_ex.ps1", "ergopti_network_pac.ps1", "ergopti_winhttp_transport.ps1", "ergopti_route_plan.ps1"]
			Watched.Push(_VendorDir . "\" . Name)
		AssertEqual(Watched.Length, Flow.Sources.Count)
		for Name in Watched
			AssertEqual(_NBP_Digest(Name), Flow.Sources[Name], "captured digest of " . Name)
		AssertEqual("qwen3:0.6b", Flow.Model)
		AssertEqual(7401, Flow.Epoch)
		AssertEqual(false, Flow.Silent)
		_NFP_AssertMap(Map("backend", "ollama", "model", "menu-model", "enabled", false, "api_entry_id", "entry"), Flow.MenuIntent, "captured menu")
		AssertEqual(Path, Flow.Source["path"])
		AssertEqual(LLM_AuxGeneration(), Flow.AuxGeneration)
		AssertTrue(RegExMatch(Flow.AuxPrefix, "^ollama_managed_[0-9a-f]{32}_$") > 0)
	} finally AssertEqual(true, Flow.Cancel(), "nothing started, nothing left to stop")
}
_NBP_PlanCase() {
	_NBP_WithBoot(_NBP_Plan)
}
Test("managed plan: the constructor captures the pinned release, its sources and budgets", _NBP_PlanCase)

_NBP_Ports(Path, Lines) {
	global _SharedDir, _AppDir, _VendorDir
	Flow := OllamaManagedBootstrap("", 7401, 0, 0)
	try {
		Directory := _AppDir . "\windows\ai\engine\ollama"
		Files := Flow.Files.Options
		AssertEqual(Directory . "\ollama_managed_files.ps1", Files["helper"])
		AssertEqual(Directory . "\ollama_download_archive.ps1", Files["download_helper"])
		AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Files["powershell"])
		AssertEqual(65536, Files["capture_bytes"])
		AssertTrue(Files["spawn"] == OllamaInstallFiles_Spawn)
		Runtime := Flow.Runtime.Options
		AssertEqual(Directory . "\ollama-runtime-launch.ps1", Runtime["launcher"])
		AssertEqual(Directory . "\ollama_managed_files.ps1", Runtime["helper"])
		AssertEqual(_NBP_Digest(Runtime["helper"]), Runtime["helper_sha256"])
		AssertEqual(_SharedDir . "\ai\data\managed_ollama_environment.json", Runtime["environment"])
		AssertEqual(_NBP_Digest(Runtime["environment"]), Runtime["environment_sha256"])
		Network := _SharedDir . "\core\network\data\", Updater := _SharedDir . "\updater\data\defaults.json"
		Expected := Map("VendorDirectory", _VendorDir,
			"VendorSha256", _NBP_Inventory("ergopti_route_plan.ps1", "ergopti_network_routes.ps1", "ergopti_windows_proxy_config.ps1",
				"ergopti_native_proxy_ex.ps1", "ergopti_network_pac.ps1"),
			"ProxyPolicyPath", Network . "proxy_policy.json", "ProxyPolicySha256", _NBP_Digest(Network . "proxy_policy.json"),
			"UpdaterDefaultsPath", Updater, "UpdaterDefaultsSha256", _NBP_Digest(Updater),
			"RouteOriginsPath", Network . "route_origins.json", "RouteOriginsSha256", _NBP_Digest(Network . "route_origins.json"),
			"ProxyRelayContractPath", Network . "proxy_auth_relay.json", "ProxyRelayContractSha256", _NBP_Digest(Network . "proxy_auth_relay.json"),
			"ProxyRelayDialMs", TimingsGet("adapters", "proxy_relay_dial_timeout_ms"),
			"ProxyRelayHandshakeMs", TimingsGet("adapters", "proxy_relay_handshake_timeout_ms"),
			"ProxyRelayIdleMs", TimingsGet("adapters", "proxy_relay_idle_timeout_ms"),
			"ProxyRelayProbeMs", TimingsGet("adapters", "proxy_relay_probe_timeout_ms"),
			"ProxyListProbeMs", TimingsGet("llm", "managed_proxy_probe_timeout_ms"))
		Relay := _VendorDir . "\ergopti-proxy-relay.exe"
		if FileExist(Relay)
			Expected["ProxyRelayPath"] := Relay, Expected["ProxyRelaySha256"] := _NBP_Digest(Relay)
		_NFP_AssertMap(Expected, Runtime["proxy"], "runtime proxy")
		; The provisional observers are gone: a native error reaches the flow's log.
		Flow.Files.Options["on_error"].Call("files fixture", Error("first"))
		Flow.Runtime.Options["on_error"].Call("runtime fixture", Error("second"))
		Found := 0
		for Line in Lines
			Found += InStr(Line, "Managed files fixture failed: first.") || InStr(Line, "Managed runtime fixture failed: second.") ? 1 : 0
		AssertEqual(2, Found)
		AssertEqual("Managed constructor observers cannot run before source capture completes.",
			_NFP_Caught(() => OllamaManagedBootstrap._UnstartedObserver(), "a provisional observer").Message)
	} finally AssertEqual(true, Flow.Cancel())
}
_NBP_PortsCase() {
	_NBP_WithBoot(_NBP_Ports)
}
Test("managed plan: the file and runtime ports receive the captured helpers and proxy", _NBP_PortsCase)

_NBP_Endpoints(Path, Lines) {
	global LLM_OLLAMA_BASE_URL
	for Url in ["", "https://127.0.0.1:23456", "http://127.0.0.1", "http://127.0.0.1:23456/", "http://192.168.0.2:23456",
			"http://127.0.0.1:port", "http://127x0.0.1:23456", "xhttp://localhost:23456"] {
		LLM_OLLAMA_BASE_URL := Url
		AssertEqual("Managed runtime requires the selected loopback Ollama endpoint.",
			_NFP_Caught(() => OllamaManagedBootstrap("", 7401, 0, 0), "endpoint " . A_Index).Message)
	}
	LLM_OLLAMA_BASE_URL := "http://localhost:34567"
	Flow := OllamaManagedBootstrap("", 7401, 0, 0, 0, true)
	try {
		AssertEqual(34567, Flow.Plan["port"])
		AssertEqual("http://localhost:34567", Flow.Endpoint)
		AssertEqual(true, Flow.Silent)
	} finally Flow.Cancel()
	AssertEqual("Managed model admission requires a canonical literal Ollama tag.",
		_NFP_Caught(() => OllamaManagedBootstrap("-bad tag", 7401, 0, 0), "an unsafe model").Message)
}
_NBP_EndpointsCase() {
	_NBP_WithBoot(_NBP_Endpoints)
}
Test("managed plan: only a loopback endpoint and a literal model build a flow", _NBP_EndpointsCase)





; ==============================
; ==============================
; ======= 2/ Entry point =======
; ==============================
; ==============================

_NBP_EntryRefusals(Path, Lines) {
	global _LLM_ManagedBootstrap, LLM_OLLAMA_BASE_URL, _LLM_Deps_FailureMessage, _LLM_Deps_State
	Told := []
	; A flow that still owns something is not replaced.
	Busy := {CanReplace: (*) => false}
	_LLM_ManagedBootstrap := Busy
	LLM_Deps_RunManagedInstaller("", 7401, , (Message) => Told.Push(Message))
	AssertEqual(1, Told.Length)
	AssertEqual(t("ollama.deps_failed"), Told[1])
	AssertEqual("failed", _LLM_Deps_State)
	AssertTrue(_LLM_ManagedBootstrap == Busy)
	; A flow that cannot be built is reported, not thrown.
	_LLM_ManagedBootstrap := {CanReplace: (*) => true}
	LLM_OLLAMA_BASE_URL := "http://example.invalid:1"
	LLM_Deps_RunManagedInstaller("", 7401, , (Message) => Told.Push(Message))
	AssertEqual(2, Told.Length)
	AssertEqual(t("ollama.runtime_repair_failed"), Told[2])
	Logged := 0
	for Line in Lines
		Logged += InStr(Line, "Managed bootstrap construction failed: Managed runtime requires the selected loopback Ollama endpoint.") && !InStr(Line, "endpoint..") ? 1 : 0
	AssertEqual(1, Logged)
}
_NBP_EntryRefusalsCase() {
	_NBP_WithBoot(_NBP_EntryRefusals)
}
Test("managed plan: an install that cannot be built or replaced is reported", _NBP_EntryRefusalsCase)

_NBP_EntryBegins(Path, Lines) {
	global _LLM_ManagedBootstrap
	; An epoch already replaced: the real file port refuses it before any process.
	Ready := (*) => 0, Failed := (*) => 0
	AssertEqual(false, LLM_Deps_RunManagedInstaller("qwen3:0.6b", 7400, Ready, Failed, true))
	Flow := _LLM_ManagedBootstrap
	AssertTrue(Flow is OllamaManagedBootstrap, "the new flow is published before it begins")
	AssertEqual("qwen3:0.6b", Flow.Model)
	AssertEqual(7400, Flow.Epoch)
	AssertEqual(true, Flow.Silent)
	AssertTrue(Flow.OnReady == Ready && Flow.OnFailed == Failed)
	AssertTrue(Flow.HasOwnProp("StartedTick"), "it did begin")
	AssertTrue(Flow.Cancelled)
	AssertTrue(Flow.CanReplace())
	AssertEqual(false, LLM_Deps_RunManagedInstaller("", 7400))
	AssertTrue(_LLM_ManagedBootstrap != Flow, "a settled flow is replaced")
	AssertEqual(0, _LLM_ManagedBootstrap.OnReady)
	AssertEqual(0, _LLM_ManagedBootstrap.OnFailed)
	AssertEqual(false, _LLM_ManagedBootstrap.Silent)
}
_NBP_EntryBeginsCase() {
	_NBP_WithBoot(_NBP_EntryBegins)
}
Test("managed plan: the entry point publishes its flow, then begins it", _NBP_EntryBeginsCase)





; ====================================
; ====================================
; ======= 3/ Production probes =======
; ====================================
; ====================================

/** Runs the flow's own probe calls; the origin check refuses them before curl. */
_NBP_Probes(Rig, Native) {
	global _LLM_AuxOwners
	Flow := Rig.Flow
	Seen := Map()
	for Name in ["_VersionReceived", "_ModelsReceived"]
		Flow.DefineProp(Name, {Call: _NBP_Received.Bind(Seen, Name)})
	Begun := []
	Flow.Runtime.Owned := true
	Flow.Target := Map("origin", "http://127.0.0.1:23456", "runtime_ticket", "r", "ticket", "t", "root_identity", "i",
		"version_identity", "v", "manifest_sha256", "m")
	Flow.Runtime.Record := Map("target", Flow.Target.Clone(), "accepted", true, "ready", true, "cancelled", false, "terminal", false,
		"ready_image_sha256", _NBF_IMAGE)
	Flow._ServerReady(Flow.Target, Map("ready_file_identity", "f"))
	AssertTrue(Seen.Has("_VersionReceived"), "the version is asked for")
	AssertEqual(false, Seen["_VersionReceived"]["ok"], "and refused, its flow being no longer the published one")
	Flow.Model := "qwen3:0.6b"
	Flow._Models()
	AssertTrue(Seen.Has("_ModelsReceived"))
	AssertEqual(false, Seen["_ModelsReceived"]["ok"])
	Seen.Delete("_ModelsReceived")
	Flow.DefineProp("_MenuPullModels", {Call: (Self, Operation, Receipt) => Seen["_MenuPullModels"] := Receipt})
	Operation := Map("tag", "another:1b", "failed", false, "started_tick", 0, "deadline_ms", 0x7FFFFFFFFFFF)
	Flow.MenuPull := Operation, Flow.Ready := true
	Flow._MenuPulled(Operation, 0)
	AssertTrue(Seen.Has("_MenuPullModels"), "a menu pull asks its own list")
	AssertEqual(false, Seen["_MenuPullModels"]["ok"])
	Flow.MenuPull := 0
}
_NBP_Received(Seen, Name, Flow, Receipt) {
	Seen[Name] := Receipt
}
Test("managed plan: a flow that is no longer published probes no server", _NBW_With.Bind(_NBP_Probes))

_NBP_ProbesRetired(Rig, Native) {
	; Canceling withdraws the flow's own probes and no other.
	Own := LLM_AuxBegin("nbw_managed_version"), Other := LLM_AuxBegin("nbp_other_version")
	try {
		AssertEqual(true, Rig.Flow.Cancel())
		AssertFalse(LLM_AuxIsCurrent(Own))
		AssertTrue(LLM_AuxIsCurrent(Other))
		AssertEqual(true, Rig.Flow.CanReplace())
	} finally {
		LLM_AuxFinish(Own)
		LLM_AuxFinish(Other)
	}
}
Test("managed plan: a canceled flow withdraws its own probes", _NBW_With.Bind(_NBP_ProbesRetired))

_NBP_NetworkKind(Rig) {
	Offline := Map("backend", "winhttp", "stage", "connect", "failure_provenance", "verified", "tls_verification", "enforced",
		"proxy_mode", "direct", "native_errno_domain", "win32", "native_errno", "12007")
	for Receipt in [0, Map(), Map("network_receipt", 0), Map("network_receipt", "offline"), Map("network_receipt", Map())]
		AssertEqual("", Rig.Flow._DownloadNetworkKind(Receipt), "network receipt " . A_Index)
	AssertEqual(0, Rig.Logged("could not be classified", "ERROR"))
	global _ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing
	Saved := [_ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing]
	try {
		_ManagedNetworkWindowsContract := 0, _ManagedNetworkWindowsPorts := 0, _ManagedNetworkWindowsInitializing := false
		AssertEqual("", Rig.Flow._DownloadNetworkKind(Map("network_receipt", Offline)), "without its policy nothing is guessed")
		AssertEqual(1, Rig.Logged("The runtime download's network receipt could not be classified:", "ERROR"))
		AssertTrue(ManagedNetworkFailureWindows_Init(), "the shared network policy loads")
		AssertEqual("offline", Rig.Flow._DownloadNetworkKind(Map("network_receipt", Offline)))
		; A missing network is told at INFO, any other failed download at ERROR.
		Rig.Reach("download")
		Rig.Finish(Map("ok", false, "network_receipt", Offline, "failure_evidence",
			"stage=connect reason=download System.InvalidOperationException hresult=0x80131509 All artifact routes were refused."), 1)
		Rig.AssertFailed("download", "ollama.install_error.network", "an offline download", "INFO")
		AssertEqual(1, Rig.Logged("Managed install failure of class network: stage=connect reason=download", "INFO"))
	} finally {
		_ManagedNetworkWindowsContract := Saved[1], _ManagedNetworkWindowsPorts := Saved[2]
		_ManagedNetworkWindowsInitializing := Saved[3]
	}
}
Test("managed plan: a download without a network is no fault", _NBF_With.Bind(_NBP_NetworkKind))
