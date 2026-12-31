; ai/engine/ollama/managed_bootstrap.ahk

; ==============================================================================
; MODULE: Windows Managed Ollama Bootstrap
; DESCRIPTION:
; Composes the existing exact native file and runtime owners. Installation,
; start and model-download consent remain independent from AI enable consent.
; Published versions and models survive cancellation; private creation journals
; and runtime receipts retire only through their native identity owners.
; ==============================================================================

#Requires AutoHotkey v2.0

; Exit code of ollama-model-pull.ps1 when the relay demands a Windows login
; (NTLM, Negotiate) the owned daemon cannot answer (Get-OllamaPullProxyLoginExitCode)
global LLM_OLLAMA_PULL_PROXY_LOGIN_EXIT := 3
; The local sign-in relay beside the other vendor helpers (ergopti-proxy-relay).
global LLM_OLLAMA_PROXY_RELAY_EXECUTABLE := "ergopti-proxy-relay.exe"
; Its build identity (tools/build/build_windows_proxy_relay.ps1), read for the expected digest.
global LLM_OLLAMA_PROXY_RELAY_MANIFEST := "ergopti-proxy-relay.json"

; The launcher's proxy dependencies under vendor/, in the order of its
; Get-OllamaRuntimeVendorNames: both sides hash name and digest in this order
global LLM_OLLAMA_RUNTIME_VENDOR_NAMES := ["ergopti_route_plan.ps1", "ergopti_network_routes.ps1",
	"ergopti_windows_proxy_config.ps1", "ergopti_native_proxy_ex.ps1", "ergopti_network_pac.ps1"]

#Include runtime_owner.ahk
#Include install_errors.ahk

global _LLM_ManagedBootstrap := 0
; The one observer of a menu pull's percentage (the model selector page):
; called with (Tag, Percent) at each new whole percentage, then (Tag, "") once
; the pull ended. 0 when no page observes it.
global LLM_PULL_PERCENT_LISTENER := 0
; The end of a pull's capture read for its percentage: a few progress frames.
global LLM_PULL_PERCENT_TAIL_BYTES := 4096
; The ceiling of a pull's capture. Ollama prints a progress frame every 100 ms,
; piped or not, and past the ceiling the shell runner reads no body and reports
; exit 63: this bound must hold hours of frames, or a long pull fails after it
; succeeded and its last line, the only one that names a failure, is lost.
global LLM_OLLAMA_PULL_CAPTURE_BYTES := 67108864
; What marks each class of a failed pull, first match wins: the closed vocabulary
; of macos/ai/engine/ollama/managed_ollama_pull.py ERROR_CLASSES. The transport classes
; come before "manifest": Ollama prefixes a failed fetch with "pull model manifest".
global LLM_OLLAMA_PULL_ERROR_CLASSES := [["digest mismatch", "digest_mismatch"], ["no space left", "no_space"],
	["not enough space on the disk", "no_space"],
	["permission denied", "permission_denied"], ["context canceled", "cancelled"],
	["max retries", "max_retries"], ["deadline exceeded", "timeout"], ["timeout", "timeout"],
	["certificate", "certificate"], ["tls", "certificate"], ["no such host", "dns"],
	["connection refused", "connection"], ["connection reset", "connection"], ["unexpected eof", "connection"],
	["too many requests", "rate_limited"], ["manifest", "manifest"], ["file does not exist", "not_found"]]

/** Dispatches explicit installation without an administrator/system fallback. */
LLM_Deps_RunManagedInstaller(Model, Epoch, OnReady?, OnFailed?, Silent := false) {
	global _LLM_ManagedBootstrap
	if IsObject(_LLM_ManagedBootstrap) && !_LLM_ManagedBootstrap.CanReplace()
		return _LLM_Deps_PublishFailure(t("ollama.deps_failed"), OnFailed?, Epoch)
	try {
		Flow := OllamaManagedBootstrap(Model, Epoch, IsSet(OnReady) ? OnReady : 0,
			IsSet(OnFailed) ? OnFailed : 0, 0, Silent)
		_LLM_ManagedBootstrap := Flow
		return Flow.Begin()
	} catch as Err {
		LoggerError("LLM.managed", "Managed bootstrap construction failed: {1}.", RTrim(Err.Message, "."))
		return _LLM_Deps_PublishFailure(t("ollama.runtime_repair_failed"), OnFailed?, Epoch)
	}
}

/** @returns {Boolean} Exact native owners and private file debts are settled. */
LLM_ManagedBootstrapCancel() {
	global _LLM_ManagedBootstrap
	return !IsObject(_LLM_ManagedBootstrap) || _LLM_ManagedBootstrap.Cancel()
}

/** The configured owned port or the exact live managed listener; never alias it. */
LLM_OllamaRequestOrigin() {
	global _LLM_ManagedBootstrap, LLM_OLLAMA_BASE_URL
	Flow := _LLM_ManagedBootstrap
	if !(Flow is OllamaManagedBootstrap) || !Flow.Runtime.HasOwner()
		return LLM_OLLAMA_BASE_URL
	if Flow.Ready && Flow._Current() && Flow.RuntimeIdentityReady()
		return Flow.Target["origin"]
	throw Error("The exact managed Ollama listener is not currently admitted.")
}

LLM_OllamaManagedOriginRequired() {
	global _LLM_ManagedBootstrap
	return _LLM_ManagedBootstrap is OllamaManagedBootstrap && _LLM_ManagedBootstrap.Runtime.HasOwner()
}

/** Captures currency before the origin reader can pump a replacement owner. */
LLM_OllamaCaptureOriginCustody(Reader := 0) {
	global _LLM_ManagedBootstrap, LLM_OLLAMA_BASE_URL
	Flow := _LLM_ManagedBootstrap, Configured := LLM_OLLAMA_BASE_URL
	AuxGeneration := LLM_AuxGeneration()
	Runtime := Flow is OllamaManagedBootstrap ? Flow.Runtime : 0
	Record := IsObject(Runtime) && Runtime.HasOwnProp("Record") ? Runtime.Record : 0
	Target := Flow is OllamaManagedBootstrap ? Flow.Target : 0
	RecordTarget := Record is Map ? Record.Get("target", 0) : 0
	Task := Record is Map ? Record.Get("task", 0) : 0
	Generation := IsObject(Runtime) && Runtime.HasOwnProp("Generation") ? Runtime.Generation : 0
	Tickets := Map()
	if Target is Map
		for Name in ["origin", "runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256"]
			Tickets[Name] := Target.Get(Name, "")
	Owned := IsObject(Runtime) && Runtime.HasOwner()
	if !(Owned is Integer) || (Owned != false && Owned != true)
		throw ValueError("Managed origin ownership must return an exact Boolean.")
	Origin := Owned && Tickets.Has("origin") ? Tickets["origin"] : Configured
	ReadFn := HasMethod(Reader, "Call") ? Reader : LLM_OllamaRequestOrigin
	if Reader != 0 && !HasMethod(Reader, "Call")
		throw TypeError("Origin reader must be callable.")
	if !Bound()
		throw Error("Origin ownership changed before its reader.")
	Observed := ReadFn.Call()
	if !Bound() || !(Observed is String) || !(Observed == Origin)
		throw Error("Origin reader replaced its captured ownership.")
	return Currency

	Bound() {
		global _LLM_ManagedBootstrap, LLM_OLLAMA_BASE_URL
		if AuxGeneration != LLM_AuxGeneration() || !(LLM_OLLAMA_BASE_URL == Configured) || !(Origin is String) || Origin == ""
			return false
		if !Owned {
			Active := _LLM_ManagedBootstrap
			ActiveRuntime := Active is OllamaManagedBootstrap ? Active.Runtime : 0
			ActiveOwned := IsObject(ActiveRuntime) && ActiveRuntime.HasOwner()
			return Active == _LLM_ManagedBootstrap && (!(Active is OllamaManagedBootstrap) || Active.Runtime == ActiveRuntime)
				&& ActiveOwned is Integer && ActiveOwned == false
				&& LLM_OLLAMA_BASE_URL == Configured && AuxGeneration == LLM_AuxGeneration()
		}
		if _LLM_ManagedBootstrap != Flow || !(Record is Map) || !(Target is Map) || !(RecordTarget is Map)
				|| Flow.Runtime != Runtime || Runtime.Record != Record || Flow.Target != Target
				|| Record.Get("target", 0) != RecordTarget || Record.Get("task", 0) != Task
				|| !Runtime.HasOwnProp("Generation") || !(Generation is Integer) || Generation <= 0 || Runtime.Generation != Generation
			return false
		for Name, Value in Tickets {
			if !(Value is String) || Value == ""
					|| !(Target.Get(Name, "") == Value) || !(RecordTarget.Get(Name, "") == Value)
				return false
		}
		return true
	}

	Currency(Action, Expected := "") {
		if Action == "owned"
			return Owned
		try Valid := Bound() && LLM_OllamaRequestOrigin() == Origin && Bound()
		catch
			Valid := false
		if Action == "current"
			return Valid && Expected is String && Expected == Origin
		if Action != "origin"
			throw ValueError("Unknown origin currency operation.")
		if !Valid
			throw Error("The original origin owner is no longer current.")
		return Origin
	}
}

/** A currency receipt reads its captured closure, never grants readiness. */
LLM_OllamaOriginCustodyCurrent(Custody, Origin) {
	try {
		Valid := Custody.Call("current", Origin)
		return Valid is Integer && Valid == true
	}
	catch
		return false
}

/** Retains the lexical receipt across native readers, cleanup and delivery callbacks. */
LLM_OllamaInvokeOriginCurrent(Custody, Origin, Callback, Name, Args*) {
	if !LLM_OllamaOriginCustodyCurrent(Custody, Origin)
		return false
	_LLM_InvokeCallback(Callback, Name, Args*)
	return true
}

LLM_OllamaOriginMatches(Origin) {
	try return Origin is String && StrCompare(Origin, LLM_OllamaRequestOrigin(), true) == 0
	catch
		return false
}

LLM_OllamaProbeOriginCurrent(Owner, Origin) {
	if !LLM_AuxIsCurrent(Owner)
		return false
	if LLM_ManagedBootstrapOriginIsCurrent(Owner, Origin)
		return true
	if Owner.Has("origin_custody")
		return LLM_OllamaOriginCustodyCurrent(Owner["origin_custody"], Origin)
	try return !LLM_OllamaManagedOriginRequired() && StrCompare(Origin, LLM_OllamaRequestOrigin(), true) == 0
	catch
		return false
}

/** Narrow override for probes of the exact app-owned native listener. */
LLM_ManagedBootstrapOriginIsCurrent(Owner, Origin) {
	global _LLM_ManagedBootstrap
	return _LLM_ManagedBootstrap is OllamaManagedBootstrap
		&& _LLM_ManagedBootstrap.OwnsProbe(Owner, Origin)
}

/** Resolves catalogue labels before the native literal-only model boundary. */
LLM_ManagedModelTag(Model) {
	Tag := LLM_ResolveOllamaTag(Model)
	if !(Tag is String) || (Tag != "" && !RegExMatch(Tag, "^[A-Za-z0-9_][A-Za-z0-9_./:-]*$"))
		throw ValueError("Managed model admission requires a canonical literal Ollama tag.")
	return Tag
}

/**
 * The last whole percentage an Ollama pull printed ("pulling 6a07…:  45% ▕██
 * ▏ 2.1 GB/4.7 GB"), as the macOS download window reads the same output.
 * @param {String} Text The tail of the pull's output.
 * @returns {Integer|String} 0-100, or "" when the text holds none.
 */
LLM_OllamaPullPercent(Text) {
	if !(Text is String)
		return ""
	Percent := "", Pos := 1
	while (Pos := RegExMatch(Text, "(?<![\d.])(\d{1,3})%", &Match, Pos)) {
		if (Integer(Match[1]) <= 100)
			Percent := Integer(Match[1])
		Pos += Match.Len
	}
	return Percent
}

/**
 * The percentage of the runtime archive download from the last transfer line
 * ollama_download_archive.ps1 printed ({"phase":"transfer","bytes":N,"total":T}),
 * held at 99 until the verified receipt arrives.
 * @param {String} Text The tail of the helper's output.
 * @returns {Integer|String} 0-99, or "" when the text holds no complete line.
 */
LLM_OllamaArchivePercent(Text) {
	if !(Text is String)
		return ""
	Percent := "", Pos := 1
	while (Pos := RegExMatch(Text, '\{"phase":"transfer","bytes":(\d+),"total":(\d+)\}', &Match, Pos)) {
		Total := Integer(Match[2])
		if Total <= 0
			throw ValueError("A runtime download transfer line names no total.")
		Percent := Min(99, Floor(Integer(Match[1]) * 100 / Total))
		Pos += Match.Len
	}
	return Percent
}

/**
 * Names why a pull failed from its captured output. Only the CLI's closing
 * "Error:" line counts: a progress frame says "pulling manifest" on every pull.
 * @param {String} Text The pull's output.
 * @returns {String} A class of the closed vocabulary, "other", or "" without an error line.
 */
LLM_OllamaPullErrorClass(Text) {
	global LLM_OLLAMA_PULL_ERROR_CLASSES
	if !(Text is String) || !(Position := InStr(Text, "Error:", true, -1))
		return ""
	; Neither the mark nor the line end can complete a class.
	Message := SubStr(Text, Position)
	if RegExMatch(Message, "[\r\n]", &LineEnd)
		Message := SubStr(Message, 1, LineEnd.Pos)
	for Row in LLM_OLLAMA_PULL_ERROR_CLASSES {
		if InStr(Message, Row[1])
			return Row[2]
	}
	return "other"
}

/**
 * The message of a pull refused at its login exit code: the relay's own refusal
 * when it names one, else the proxy that demands a Windows login no installed
 * relay can answer.
 * @param {String} Text The pull's output.
 * @param {String} ContractPath proxy_auth_relay.json, whose refusals name each message.
 * @returns {String} A locale key.
 */
LLM_OllamaPullRefusalKey(Text, ContractPath := "") {
	global _SharedDir
	if !(Text is String) || !RegExMatch(Text, "Managed model pull refused: proxy_relay ([a-z_]+)", &Found)
		return "network.failure.proxy_windows_login"
	if ContractPath == ""
		ContractPath := _SharedDir . "\core\network\data\proxy_auth_relay.json"
	Refusals := JsonParse(FSReadUtf8ExactBounded(ContractPath, 8192))["refusals"]
	return Refusals.Has(Found[1]) ? Refusals[Found[1]] : Refusals["relay_unavailable"]
}

/**
 * The digest the bundled relay must have, from its manifest. A binary without a
 * readable manifest is an invalid install, not an absent relay.
 * @param {String} ManifestPath ergopti-proxy-relay.json beside the binary.
 * @returns {String} The lowercase SHA-256 of the binary.
 */
LLM_OllamaProxyRelayDigest(ManifestPath) {
	Text := FSReadUtf8ExactBounded(ManifestPath, 4096)
	if !(Text is String)
		throw ValueError("The bundled proxy relay has no readable manifest.")
	Digest := JsonParse(Text).Get("exe_sha256", "")
	if !(Digest is String) || !RegExMatch(Digest, "^[0-9a-f]{64}$")
		throw ValueError("The bundled proxy relay manifest names no digest.")
	return Digest
}

/** One source-bound managed bootstrap, retaining physical debt independently. */
class OllamaManagedBootstrap {
	/** Captures every native source before admission; no installation occurs here. */
	__New(Model, Epoch, OnReady, OnFailed, Port := 0, Silent := false) {
		global _SharedDir, _StaticDir, _VendorDir, LLM_OLLAMA_BASE_URL, LLM_DEPS_POLL_TIMEOUT_MS, _LLM_Menu
		this.Port := Port
		; Restarting the installed runtime for an AI already on: no window and no
		; question. It never installs or downloads; the first READY ends the mode.
		this.Silent := Silent
		this.Model := Model
		this.Epoch := Epoch
		this.OnReady := OnReady
		this.OnFailed := OnFailed
		this.Endpoint := LLM_OLLAMA_BASE_URL
		this.Cancelled := false
		this.Failed := false
		this.Telling := false
		this.Ready := false
		this.ServerReady := false
		this.UiShown := false
		this.Pulled := false
		this.Debts := Map()
		this.LastReceipt := 0
		this.EnableHandoff := 0
		this.CleanupRunning := false
		this.PullTask := 0
		this.PullDigestRetried := false
		; Clock reading of the first-model pull's dispatch, or 0: from then on the
		; pull's own ceiling bounds the flow, not the install budget.
		this.PullStartedTick := 0
		this.MenuPull := 0
		this.RuntimeRetired := false
		this.RuntimeRetiring := false
		this.Target := 0
		this.Timer := 0
		; Clock reading of the first poll that found config.toml held by a save, or 0.
		this.SourceBusySince := 0
		this.Sources := Map()
		if Port is Map {
			this.Plan := Port["plan"].Clone()
			this.Files := Port["files"]
			this.Runtime := Port["runtime"]
			if Port.Has("read_source") {
				this.Source := Port["read_source"].Call()
				this.MenuIntent := Port["menu_intent"].Call().Clone()
				this.AuxGeneration := Port["aux_generation"].Call()
			}
			this.Timer := ObjBindMethod(this, "_Tick")
			return
		}
		if !RegExMatch(this.Endpoint, "^http://(?:localhost|127\.0\.0\.1):([0-9]+)$", &Match)
			throw ValueError("Managed runtime requires the selected loopback Ollama endpoint.")
		this.Model := LLM_ManagedModelTag(Model)
		this.Source := _LLM_Menu_EnableReadSource()
		this.MenuIntent := Map("backend", _LLM_Menu.Get("backend", ""),
			"model", _LLM_Menu.Get("model", ""), "enabled", _LLM_Menu.Get("enabled", false),
			"api_entry_id", _LLM_Menu.Get("api_entry_id", ""))
		this.AuxGeneration := LLM_AuxGeneration()
		this.AuxPrefix := "ollama_managed_" . this._Ticket() . "_"
		NativeArchitecture := OllamaRuntime_HostArchitecture()
		Asset := NativeArchitecture == "arm64" ? "windows-arm64" : "windows-amd64"
		Root := AppFoldersManagedOllamaRoot()
		Directory := _AppDir . "\windows\ai\engine\ollama"
		Catalogue := _SharedDir . "\ai\data\ollama_release.json"
		Updater := _SharedDir . "\updater\data\defaults.json"
		Policy := _SharedDir . "\core\network\data\proxy_policy.json"
		ServeEnvironment := _SharedDir . "\ai\data\managed_ollama_environment.json"
		RouteOrigins := _SharedDir . "\core\network\data\route_origins.json"
		RelayContract := _SharedDir . "\core\network\data\proxy_auth_relay.json"
		Helper := Directory . "\ollama_managed_files.ps1"
		Acquisition := Directory . "\ollama_managed_acquisition.ps1"
		Vendor := _VendorDir
		for Path in [Catalogue, Updater, Policy, ServeEnvironment, RouteOrigins, RelayContract, Helper, Acquisition,
			Directory . "\ollama_download_archive.ps1", Directory . "\ollama-runtime-launch.ps1",
			Directory . "\ollama-model-pull.ps1"]
			this.Sources[Path] := this._Hash(Path)
		Inventory := ""
		for Name in ["ergopti_updater_download.ps1", "ergopti_network_routes.ps1",
			"ergopti_windows_proxy_config.ps1", "ergopti_native_proxy_ex.ps1",
			"ergopti_network_pac.ps1", "ergopti_winhttp_transport.ps1"] {
			Path := Vendor . "\" . Name
			this.Sources[Path] := this._Hash(Path)
			Inventory .= Name . "`n" . this.Sources[Path] . "`n"
		}
		; The launcher's proxy dependencies, in the order its
		; Get-OllamaRuntimeVendorNames lists them (one digest over name and hash)
		RuntimeInventory := ""
		for Name in LLM_OLLAMA_RUNTIME_VENDOR_NAMES {
			Path := Vendor . "\" . Name
			if !this.Sources.Has(Path)
				this.Sources[Path] := this._Hash(Path)
			RuntimeInventory .= Name . "`n" . this.Sources[Path] . "`n"
		}
		Release := JsonParse(FSReadUtf8ExactBounded(Catalogue, 65536))
		Defaults := JsonParse(FSReadUtf8ExactBounded(Updater, 65536))
		DownloadMs := Defaults["archive_transfer"]["phase_timeout_ms"]["archive"]
		ConnectMs := Defaults["release_sources"]["proxy_resolve_timeout_sec"] * 1000
		this.Plan := Map("version", Release["version"], "ManagedRoot", Root, "CataloguePath", Catalogue,
			"CatalogueSha256", this.Sources[Catalogue], "AssetId", Asset,
			"helper", Helper, "helper_sha256", this.Sources[Helper], "directory", Directory,
			"environment", ServeEnvironment, "environment_sha256", this.Sources[ServeEnvironment],
			"port", Integer(Match[1]), "deadline_ms", LLM_DEPS_POLL_TIMEOUT_MS,
			"pull_deadline_ms", TimingsGet("llm", "ollama_model_pull_timeout_ms"),
			; The free-space rule of install_errors.ahk, checked before the download (OLL-04, OLL-14)
			"free_space", Map("asset_bytes", Release["assets"][Asset]["bytes"],
				"unpacked_bytes", Release["assets"][Asset]["unpacked_bytes"],
				"margin_bytes", TimingsGet("limits", "ollama_install_free_space_margin_bytes")),
			"download", Map("ManagedRoot", Root, "CataloguePath", Catalogue,
				"CatalogueSha256", this.Sources[Catalogue], "AssetId", Asset,
				"ReleaseHost", Identifiers.Hosts.GITHUB,
				"ManagedHelperPath", Helper, "ManagedHelperSha256", this.Sources[Helper],
				"AcquisitionHelperPath", Acquisition, "AcquisitionHelperSha256", this.Sources[Acquisition],
				"VendorDirectory", Vendor, "VendorSha256", CryptoSha256(Inventory),
				"ProxyPolicyPath", Policy, "ProxyPolicySha256", this.Sources[Policy],
				"UpdaterDefaultsPath", Updater, "UpdaterDefaultsSha256", this.Sources[Updater],
				"ConnectTimeoutMs", ConnectMs, "DeadlineMs", DownloadMs,
				"ProgressIntervalMs", TimingsGet("llm", "install_progress_poll_ms")))
		this.Files := OllamaInstallFilesPort(Map("helper", Helper,
			"download_helper", Directory . "\ollama_download_archive.ps1",
			"powershell", A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe",
			"capture_bytes", 65536, "spawn", OllamaInstallFiles_Spawn,
			"on_physical", OllamaManagedBootstrap._UnstartedObserver,
			"on_error", OllamaManagedBootstrap._UnstartedObserver))
		RuntimeProxy := Map("VendorDirectory", Vendor, "VendorSha256", CryptoSha256(RuntimeInventory),
			"ProxyPolicyPath", Policy, "ProxyPolicySha256", this.Sources[Policy],
			"UpdaterDefaultsPath", Updater, "UpdaterDefaultsSha256", this.Sources[Updater],
			"RouteOriginsPath", RouteOrigins, "RouteOriginsSha256", this.Sources[RouteOrigins],
			"ProxyRelayContractPath", RelayContract, "ProxyRelayContractSha256", this.Sources[RelayContract],
			"ProxyRelayDialMs", TimingsGet("adapters", "proxy_relay_dial_timeout_ms"),
			"ProxyRelayHandshakeMs", TimingsGet("adapters", "proxy_relay_handshake_timeout_ms"),
			"ProxyRelayIdleMs", TimingsGet("adapters", "proxy_relay_idle_timeout_ms"),
			"ProxyRelayProbeMs", TimingsGet("adapters", "proxy_relay_probe_timeout_ms"),
			"ProxyListProbeMs", TimingsGet("llm", "managed_proxy_probe_timeout_ms"))
		; Absent only in a checkout without the binary ({ergoptia.docs}/design/proxy-auth-relay.md).
		; The expected digest is the manifest's: hashing the file here would admit
		; whatever sits at this path. The launcher compares and holds the image.
		Relay := Vendor . "\" . LLM_OLLAMA_PROXY_RELAY_EXECUTABLE
		if FileExist(Relay) {
			RuntimeProxy["ProxyRelayPath"] := Relay
			RuntimeProxy["ProxyRelaySha256"] := LLM_OllamaProxyRelayDigest(Vendor . "\" . LLM_OLLAMA_PROXY_RELAY_MANIFEST)
		}
		this.Runtime := OllamaRuntimeOwner(Map("launcher", Directory . "\ollama-runtime-launch.ps1",
			"helper", Helper, "helper_sha256", this.Sources[Helper],
			"environment", ServeEnvironment, "environment_sha256", this.Sources[ServeEnvironment],
			"proxy", RuntimeProxy,
			"on_retired", OllamaManagedBootstrap._UnstartedObserver))
		this._PublishConstructionObservers()
	}

	; Before constructor success there is no native task or physical receipt.
	; An unreachable callback keeps new ports acyclic through fallible capture.
	static _UnstartedObserver(*) {
		throw Error("Managed constructor observers cannot run before source capture completes.")
	}

	_PublishConstructionObservers() {
		; Prepare every fallible binding before any instance points back to this
		; flow. Failure releases these local references with the constructor frame.
		Physical := ObjBindMethod(this, "_Physical")
		ErrorObserver := ObjBindMethod(this, "_Error")
		Retired := ObjBindMethod(this, "_RuntimeRetired")
		Polling := ObjBindMethod(this, "_Tick")
		PreviousCritical := Critical("On")
		try {
			; Existing slots of the freshly constructed native ports, RAM only.
			this.Files.Options["on_physical"] := Physical
			this.Files.Options["on_error"] := ErrorObserver
			this.Runtime.Options["on_retired"] := Retired
			this.Runtime.Options["on_error"] := ErrorObserver
			this.Timer := Polling
		} finally Critical(PreviousCritical)
	}

	/** Starts a read-only inspection; no missing runtime is installed implicitly. */
	Begin() {
		this.StartedTick := this._Now()
		return this._Run("inspect", this._BaseRequest(), ObjBindMethod(this, "_Inspected"))
	}

	_BaseRequest() {
		return Map("ManagedRoot", this.Plan["ManagedRoot"], "CataloguePath", this.Plan["CataloguePath"],
			"CatalogueSha256", this.Plan["CatalogueSha256"], "AssetId", this.Plan["AssetId"])
	}

	_Run(Action, Request, Result) {
		; A helper still busy has a receipt its callback has not read yet: a timer can
		; ask for the next step in between.
		if !this.Files.HasOwner()
			this.LastReceipt := 0
		this.CleanupRunning := Action == "cleanup_partial" || Action == "retire_runtime"
		Authority := Map("authorize", ObjBindMethod(this, "_Authorize"),
			"is_current", ObjBindMethod(this, "_Authorize"))
		if !this._True(this.Files.Run(Action, Request, Authority, Result)) {
			this._Fail("file_dispatch")
			return false
		}
		return true
	}

	_Authorize(Action, Request) {
		if Action == "cleanup_partial" || Action == "retire_runtime"
			return Request.Get("ManagedRoot", "") == this.Plan["ManagedRoot"]
		return this._Current()
	}

	_Current() {
		State := this._Currency()
		; Only the poll can wait for the next tick; a callback step fails closed.
		if State == "busy"
			LoggerWarn("LLM.managed", "Managed source revalidation met config.toml held by a save; this step stops.")
		return State == "current"
	}

	; "current", "withdrawn", or "busy". Busy means only that a settings save holds
	; config.toml exclusively (ERROR_SHARING_VIOLATION, between its rename and its
	; close): the bytes are not readable yet, which proves no withdrawal.
	_Currency() {
		global _LLM_Deps_Epoch, LLM_OLLAMA_BASE_URL, _LLM_Menu
		if this.Cancelled || this.Failed || A_IsSuspended || (this.Epoch != _LLM_Deps_Epoch && !this.Ready)
				|| this.Endpoint != LLM_OLLAMA_BASE_URL
			return "withdrawn"
		if this.Port is Map {
			if !this._True(this.Port["current"].Call())
				return "withdrawn"
			if !this.Port.Has("read_source")
				return "current"
			if !this._ReadSource(this.Port["read_source"], &Source)
				return "busy"
			return this._ConfigCurrent(Source, this.Port["menu_intent"].Call(), this.Port["aux_generation"].Call())
				? "current" : "withdrawn"
		}
		try {
			; READY outlives ordinary saves: a running daemon only follows the AI
			; intent, and hashing every source each tick would tax the session.
			if this.Ready
				return this._ReadyIntentCurrent(_LLM_Menu, LLM_AuxGeneration()) ? "current" : "withdrawn"
			if !this._ReadSource(_LLM_Menu_EnableReadSource, &Source)
				return "busy"
			if !this._ConfigCurrent(Source, _LLM_Menu, LLM_AuxGeneration())
				return "withdrawn"
			for Path, Digest in this.Sources
				if this._Hash(Path) != Digest
					return "withdrawn"
		} catch as Err {
			this._Error("source_revalidation", Err)
			return "withdrawn"
		}
		return "current"
	}

	; Every other read failure propagates to the caller's fail-fast path.
	_ReadSource(Reader, &Source) {
		global SR_ERROR_SHARING_VIOLATION
		try Source := Reader.Call()
		catch OSError as Err {
			if Err.Number != SR_ERROR_SHARING_VIOLATION
				throw Err
			return false
		}
		return true
	}

	OwnsProbe(Owner, Origin) {
		if !(Owner is Map) || !this.HasOwnProp("AuxPrefix") || !LLM_AuxIsCurrent(Owner)
				|| (Owner.Get("kind", "") != this.AuxPrefix . "version" && Owner.Get("kind", "") != this.AuxPrefix . "models")
				|| !(this.Target is Map) || Origin != this.Target["origin"] || Owner.Get("endpoint", "") != Origin
				|| !this.ServerReady || !this.Runtime.HasOwner() || !this._Current()
			return false
		return this.RuntimeIdentityReady()
	}

	RuntimeIdentityReady() {
		if !(this.Target is Map) || !this.Runtime.HasOwner() || !(this._RuntimeReadyRecord(this.Target) is Map)
			return false
		return this.Runtime.IdentityReady()
	}

	; This pure state predicate can also guard the short readiness publication.
	_RuntimeReadyRecord(Target) {
		if !(Target is Map) || !(this.Target is Map)
			return false
		Record := this.Runtime.Record
		if !(Record is Map) || !this._True(Record.Get("accepted", false)) || !this._True(Record.Get("ready", false))
				|| !(Record.Get("cancelled", "") is Integer) || Record["cancelled"] != false
				|| !(Record.Get("terminal", "") is Integer) || Record["terminal"] != false || !(Record.Get("target", 0) is Map)
			return false
		for Name in ["origin", "runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256"]
			if Record["target"].Get(Name, "") != Target[Name] || Target[Name] != this.Target[Name]
				return false
		return Record
	}

	/** Exact borrowed enable writer successor; no arbitrary source recapture. */
	PrepareEnableHandoff(Source, Expected) {
		if !this.Ready || !this._Current() || !this.HasOwnProp("Source")
				|| !(this.MenuIntent["enabled"] is Integer) || this.MenuIntent["enabled"] != false
				|| !_LLM_Menu_EnableSourceMatches(this.Source, Source)
				|| !(Expected is Map) || !(Expected.Get("bytes", 0) is Buffer)
				|| Expected.Get("path", "") != Source["path"] || IsObject(this.EnableHandoff)
			return 0
		MenuIntent := this.MenuIntent.Clone()
		MenuIntent["enabled"] := true
		Token := Map("source", Expected, "menu", MenuIntent, "generation", this.AuxGeneration)
		this.EnableHandoff := Token
		return Token
	}

	FinishEnableHandoff(Token) {
		if !(Token is Map) || Token != this.EnableHandoff || !this._Current()
			return false
		if this.Port is Map
			Source := this.Port["read_source"].Call(), MenuIntent := this.Port["menu_intent"].Call()
		else {
			global _LLM_Menu
			Source := _LLM_Menu_EnableReadSource(), MenuIntent := _LLM_Menu
		}
		if !_LLM_Menu_EnableSourceMatches(Token["source"], Source) || !this._IntentMatches(Token["menu"], MenuIntent)
			return false
		this.Source := Token["source"]
		this.MenuIntent := Token["menu"]
		this.EnableHandoff := 0
		return true
	}

	AbortEnableHandoff(Token) {
		if IsObject(this.EnableHandoff) && Token == this.EnableHandoff
			this.EnableHandoff := 0
	}

	_ConfigCurrent(Source, Menu, Generation) {
		if Generation != this.AuxGeneration
			return false
		if _LLM_Menu_EnableSourceMatches(this.Source, Source) && this._IntentMatches(this.MenuIntent, Menu)
			return true
		Token := this.EnableHandoff
		return Token is Map && _LLM_Menu_EnableSourceMatches(Token["source"], Source)
			&& (this._IntentMatches(this.MenuIntent, Menu) || this._IntentMatches(Token["menu"], Menu))
	}

	_ReadyIntentCurrent(Menu, Generation) {
		if Generation != this.AuxGeneration
			return false
		Token := this.EnableHandoff
		return this._IntentMatches(this.MenuIntent, Menu)
			|| (Token is Map && this._IntentMatches(Token["menu"], Menu))
	}

	_IntentMatches(Expected, Current) {
		for Name, Value in Expected {
			; Absent reads as empty, as it does when the intent is captured.
			Held := Current.Get(Name, "")
			if Type(Held) != Type(Value) || Held != Value
				return false
		}
		return true
	}

	_Hash(Path) {
		return CryptoSha256Bytes(FSReadBytesStrict(Path))
	}

	_Consent(Kind, Model := "") {
		if !this._Current()
			return false
		if this.Silent
			return Kind == "start"
		if this.Port is Map
			Accepted := this.Port["consent"].Call(Kind, Model)
		else {
			if Kind == "install"
				Title := t("ollama.native_offer_title"), Body := StrReplace(t("ollama.native_offer_body"), "%s", this.Plan["version"])
			else if Kind == "start"
				Title := t("ollama.runtime_start"), Body := StrReplace(t("llm.unreachable.start"), "{1}", "Ollama") . "?"
			else
				Title := t("llm.local_model.missing_title"), Body := StrReplace(t("llm.local_model.missing_body"), "{1}", Model)
			Accepted := _LLM_LocalModelConfirm(Title, Body)
		}
		return Accepted is Integer && Accepted == true && this._Current()
	}

	_Inspected(Terminal) {
		Receipt := this.LastReceipt
		if !this._Success(Terminal, Receipt)
			return this._Fail("inspection")
		if Receipt["phase"] == "published"
			return this._PrepareStart(Receipt)
		if Receipt["phase"] != "missing"
			return this._Fail("inspection_receipt")
		if !this._Consent("install")
			return this._Declined()
		if !this._HasRoomForDownload()
			return false
		Request := this.Plan["download"].Clone()
		Request["TicketId"] := this._Ticket()
		Request["StartedTick"] := this._Now()
		if !(this.Port is Map)
			Request["DeadlineMs"] := Min(Request["DeadlineMs"], this.Plan["deadline_ms"] - (Request["StartedTick"] - this.StartedTick))
		this._Ui("ollama.install_subtitle")
		if !this._Run("download", Request, ObjBindMethod(this, "_Downloaded"))
			return false
		if this.UiShown
			this._PollArchivePercent(Request["TicketId"], -1)
		return true
	}

	/**
	 * Reads the running runtime download's transfer lines from its helper's
	 * output and fills the install window's bar with each higher percentage,
	 * until the download ends. The window used to show its step text alone for
	 * the whole archive.
	 * @param {String} Ticket The download's ticket.
	 * @param {Integer} Told The percentage last shown, -1 before any.
	 * @returns {Boolean} True while the download still runs.
	 */
	_PollArchivePercent(Ticket, Told) {
		global LLM_PULL_PERCENT_TAIL_BYTES, _LLM_Deps_Epoch
		if this.Cancelled || this.Failed || this.Epoch != _LLM_Deps_Epoch
			return false
		Tail := "", Percent := ""
		try {
			Tail := this.Files.OutputTail("download", Ticket, LLM_PULL_PERCENT_TAIL_BYTES)
			Percent := LLM_OllamaArchivePercent(Tail)
		} catch as Err
			LoggerWarn("LLM.managed", "The runtime download's progress could not be read: {1}.", Err.Message)
		if !(Tail is String)
			return false
		; Paused, the window is told nothing.
		if (!A_IsSuspended && Percent != "" && Percent > Told && this.UiShown) {
			Told := Percent
			this._ShowPullPercent(Percent)
		}
		this._RearmPercentPoll(TimingsGet("llm", "install_progress_poll_ms"), "_PollArchivePercent", Ticket, Told)
		return true
	}

	_Downloaded(Terminal) {
		Receipt := this.LastReceipt
		if !this._Success(Terminal, Receipt) || Receipt["phase"] != "downloaded" {
			; A missing network is no fault (maintainer report 2026-12-18): the
			; transfer's own receipt proves it, never the evidence text.
			Level := this._DownloadNetworkKind(Receipt) == "offline" ? "info" : "error"
			return this._Fail("download", this._InstallFailureKey(Receipt, Level), , Level)
		}
		if Receipt.Get("pac_fallback_stage", "") != ""
			LoggerWarn("LLM.managed", "Automatic proxy configuration unusable at {1}; the download went direct.",
				Receipt["pac_fallback_stage"])
		; The transfer lines stop at 99 %: only the verified archive fills the bar.
		if this.UiShown
			this._ShowPullPercent(100)
		Request := this._BaseRequest()
		Request["TicketId"] := this._Ticket()
		Request["ArchivePath"] := Receipt["archive"]
		this._Ui("ollama.deps_step_installing")
		return this._Run("prepare", Request, ObjBindMethod(this, "_Prepared"))
	}

	_Prepared(Terminal) {
		Receipt := this.LastReceipt
		if !this._Success(Terminal, Receipt) || Receipt["phase"] != "prepared"
			return this._Fail("preparation", this._InstallFailureKey(Receipt))
		this.Prepared := Receipt.Clone()
		Request := Map("ManagedRoot", this.Plan["ManagedRoot"], "TicketId", Receipt["ticket"],
			"StageIdentity", Receipt["stage_identity"], "ManifestSha256", Receipt["manifest_sha256"])
		return this._Run("publish", Request, ObjBindMethod(this, "_Published"))
	}

	_Published(Terminal) {
		Receipt := this.LastReceipt
		if !this._Success(Terminal, Receipt) || Receipt["phase"] != "published"
			return this._Fail("publication", this._InstallFailureKey(Receipt))
		Receipt["root_identity"] := this.Prepared["root_identity"]
		Receipt["manifest_sha256"] := this.Prepared["manifest_sha256"]
		this.Published := Receipt.Clone()
		return this._Drain(ObjBindMethod(this, "_StartPublished"))
	}

	_StartPublished(*) {
		return this._PrepareStart(this.Published)
	}

	_PrepareStart(Receipt) {
		if !this._Consent("start")
			return this._Declined()
		Target := Map("managed_root", this.Plan["ManagedRoot"],
			"version_path", Receipt["version_path"], "executable", Receipt["executable"],
			"root_identity", Receipt["root_identity"], "version_identity", Receipt["version_identity"],
			"ticket", Receipt["ticket"], "manifest_sha256", Receipt["manifest_sha256"],
			"runtime_ticket", this._Ticket(), "port", this.Plan["port"],
			"origin", "http://127.0.0.1:" . this.Plan["port"],
			"models_dir", this.Plan["ManagedRoot"] . "\models",
			"started_tick", this._Now(), "deadline_ms", this.Plan["deadline_ms"] - (this._Now() - this.StartedTick))
		this._Ui("ollama.deps_step_starting")
		this.Target := Target
		Authority := Map("authorize", (*) => this._Current(), "is_current", (*) => this._Current())
		if !this._True(this.Runtime.Start(Target, Authority, ObjBindMethod(this, "_ServerReady"), ObjBindMethod(this, "_ServerExited")))
			return this._Fail("runtime_start")
		return this._ArmPolling()
	}

	_Tick() {
		if this.Cancelled || this.Failed
			return this._Withdraw()
		if this.MenuPull is Map && !this._MenuPullCurrent(this.MenuPull)
			return this.Cancel()
		if !this.Ready && this._DeadlineExpired() {
			if this.SourceBusySince {
				LoggerError("LLM.managed", "config.toml stayed held by a save until the managed deadline.")
				this.SourceBusySince := 0
			}
			return this._Fail(this.PullStartedTick ? "model_pull_timeout" : "bootstrap_timeout")
		}
		State := this._Currency()
		if State == "busy" {
			; The deadline above still bounds the wait; the next tick reads again.
			if !this.SourceBusySince {
				this.SourceBusySince := Max(this._Now(), 1)
				LoggerStart("LLM.managed", "config.toml is held by a settings save; the managed poll reads it again next tick.")
			}
			return true
		}
		if this.SourceBusySince {
			LoggerSuccess("LLM.managed", "config.toml is readable again after {1} ms.", this._Now() - this.SourceBusySince)
			this.SourceBusySince := 0
		}
		if State != "current"
			return this._Declined()
		if this.Ready
			return true
		if !(this.Port is Map) && this.UiShown && !OllamaWV_IsAlive()
			return this._Declined()
		if IsObject(this.Target) && !this.ServerReady
			this.Runtime.ObserveReady()
	}

	/**
	 * The install budget bounds the flow up to its first-model pull; the pull,
	 * which can outlast it on a slow line, then has its own ceiling.
	 * @returns {Boolean}
	 */
	_DeadlineExpired() {
		Now := this._Now()
		if this.PullStartedTick
			return Now < this.PullStartedTick || Now - this.PullStartedTick >= this.Plan["pull_deadline_ms"]
		return Now < this.StartedTick || Now - this.StartedTick >= this.Plan["deadline_ms"]
	}

	_ServerReady(Target, Receipt) {
		if !this._Current()
			return this._Withdraw()
		PreviousCritical := Critical("On")
		try {
			Record := this._RuntimeReadyRecord(Target)
			if this.Cancelled || this.Failed || !(Record is Map)
				return false
			this.ServerReady := true
			this.Target["ready_file_identity"] := Receipt["ready_file_identity"]
			this.Target["ready_image_sha256"] := Record["ready_image_sha256"]
		} finally Critical(PreviousCritical)
		; A closed value, never a proxy or a token: what the network check would report.
		RelayState := Receipt.Get("proxy_relay", "not_applicable")
		if RelayState == "relay_not_installed"
			LoggerWarn("LLM.managed", "The proxy demands a Windows sign-in and the local relay is not installed: pulls are refused.")
		else if RelayState != "not_applicable"
			LoggerInfo("LLM.managed", "Managed Ollama proxy sign-in relay: {1}.", RelayState)
		if this.Port is Map
			return this.Port["version"].Call(ObjBindMethod(this, "_VersionReceived"))
		Owner := LLM_AuxBegin(this.AuxPrefix . "version", Map("backend", "ollama", "endpoint", this.Target["origin"]))
		return LLM_OllamaIsRunning_Async(ObjBindMethod(this, "_VersionReceived"), Owner, true)
	}

	_VersionReceived(Receipt) {
		if !this._Current()
			return this._Withdraw()
		if !LLM_EnableReceipt(Receipt)["admitted"]
			return this._Fail("version_receipt")
		Version := JsonParse(Receipt["body"])
		if Version["version"] != this.Plan["version"]
			return this._Fail("configured_version")
		return this._Models()
	}

	_Models() {
		if this.Model == ""
			return this._Complete()
		if this.Port is Map
			return this.Port["models"].Call(ObjBindMethod(this, "_ModelsReceived"))
		Owner := LLM_AuxBegin(this.AuxPrefix . "models", Map("backend", "ollama",
			"endpoint", this.Target["origin"], "identity", this.Model))
		return LLM_OllamaListModels_Async(ObjBindMethod(this, "_ModelsReceived"), Owner, true)
	}

	_ModelsReceived(Receipt) {
		if !this._Current()
			return this._Withdraw()
		if !(Receipt is Map) || !this._True(Receipt.Get("ok", false)) || !(Receipt.Get("names", 0) is Map)
			return this._Fail("models_receipt")
		if Receipt["names"].Has(LLM_LocalModelNormalize(this.Model))
			return this._Complete()
		if this.Pulled
			return this._Fail("model_missing_after_pull")
		; The local model offer names a missing model on first use, not at login.
		if this.Silent
			return this._Complete()
		if !this._Consent("model", this.Model)
			return this._Declined()
		this.Pulled := true
		this.PullStartedTick := Max(this._Now(), 1)
		this._Ui("ollama.downloading")
		if this.Port is Map
			return this.Port["pull"].Call(this.Target.Clone(), this.Model, ObjBindMethod(this, "_PullResult"))
		return this._BootstrapPull()
	}

	/**
	 * An explicit menu download borrows this exact ready runtime, never PATH.
	 * A repair pulls an installed model Ollama could not load, so it asks no
	 * download consent: the model was consented to when first installed.
	 */
	PullModel(Model, OnDone := 0, CurrentFn := 0, Repair := false) {
		if !this.Ready || !this._Current() || !this.RuntimeIdentityReady() || IsObject(this.PullTask) || this.MenuPull is Map
			return false
		try Tag := LLM_ManagedModelTag(Model)
		catch
			return false
		if Tag == ""
			return false
		; A READY flow can outlive its bootstrap clock. The new request owns one
		; captured budget through consent, native retirement and fresh model tags:
		; the pull's own ceiling, since a large model outlasts the install budget.
		Operation := Map("tag", Tag, "callback", OnDone, "started_tick", this._Now(),
			"deadline_ms", this.Plan["pull_deadline_ms"], "failed", false, "source_current", CurrentFn)
		this.MenuPull := Operation
		if !this._MenuPullCurrent(Operation)
			return false
		LoggerTrace("LLM.managed", "Starting bounded managed menu model download.")
		try {
			if !Repair && !this._Consent("model", Tag) {
				this._MenuPullRetire(Operation)
				return false
			}
			if !this._MenuPullCurrent(Operation)
				return false
			this._MenuPullWindowOpen(Operation)
			return this._MenuPullDispatch(Operation)
		} catch as Err {
			this._MenuPullFail(Operation)
			throw Err
		}
	}

	/**
	 * Shows a menu or repair pull in the progress window when the model page is
	 * not open to show it: from the missing-model offer or a repair, the pull of
	 * a model of several gigabytes otherwise ran with nothing on screen until it
	 * ended (field report 2026-12-16, the class of the silent macOS engine install).
	 * @param {Map} Operation The menu pull.
	 * @returns {Boolean} True when the window shows this pull.
	 */
	_MenuPullWindowOpen(Operation) {
		global LLM_PULL_PERCENT_LISTENER
		if HasMethod(LLM_PULL_PERCENT_LISTENER, "Call")
			return false
		Operation["window"] := this._True(this._MenuPullWindow("open", Operation))
		LoggerInfo("LLM.managed", "Managed menu model download shown in the progress window: {1}.",
			Operation["window"] ? "yes" : "no")
		return Operation["window"]
	}

	/**
	 * The one window effect of a menu pull, apart so a test observes it.
	 * @param {String} Action open, progress, done or fail.
	 * @param {Map} Operation The menu pull.
	 * @param {Any} Value The percentage or the failure message.
	 * @returns {Boolean} True when the effect was applied.
	 */
	_MenuPullWindow(Action, Operation, Value := "") {
		if this.Port is Map
			return false
		switch Action {
			case "open":
				; Cancel only hides the window: the pull goes on and its end is still reported.
				OllamaWV_Show("ollama_install", t("ollama.download_subtitle"), (*) => OllamaWV_Close())
				OllamaWV_SetStep(t("ollama.downloading"))
				OllamaWV_SetDetail(Operation["tag"])
			case "progress":
				OllamaWV_SetProgress(Value)
			case "done":
				OllamaWV_Done(true, this._Message("ollama.model_pull_done", Operation["tag"]))
			case "fail":
				OllamaWV_SetError(Value)
			default:
				throw ValueError("Unknown menu pull window action: " . Action)
		}
		return true
	}

	/** Starts the operation's pull, its first or its retry, and observes its percentage. */
	_MenuPullDispatch(Operation) {
		Done := ObjBindMethod(this, "_MenuPulled", Operation)
		Accepted := this.Port is Map
			? this.Port["pull"].Call(this.Target.Clone(), Operation["tag"], Done) : this._NativePull(Operation["tag"], Done)
		if !this._True(Accepted) && this.MenuPull == Operation
			return this._MenuPullFail(Operation)
		if this._True(Accepted) && !(this.Port is Map) && this.PullTask is Map
			this._PollMenuPullPercent(Operation, this.PullTask, -1)
		return this._True(Accepted)
	}

	/**
	 * Reads the running menu pull's percentage from its capture and tells the
	 * page each higher whole one, then "" once the pull ended. The CLI prints one
	 * line per layer and the small layers after the weights start from 0 %: a
	 * lower percentage is never told, or the page went back to 0 near the end.
	 * @param {Map} Operation The menu pull.
	 * @param {Map} PullOwner Its native task owner.
	 * @param {Integer} Told The percentage last told, -1 before any.
	 */
	_PollMenuPullPercent(Operation, PullOwner, Told) {
		global LLM_PULL_PERCENT_LISTENER, LLM_PULL_PERCENT_TAIL_BYTES
		Listener := LLM_PULL_PERCENT_LISTENER
		if (this.MenuPull != Operation || this.PullTask != PullOwner || !IsObject(PullOwner.Get("task", 0))) {
			if HasMethod(Listener, "Call")
				try Listener.Call(Operation["tag"], "")
				catch as Err
					LoggerWarn("LLM.managed", "Pull percentage observer raised: {1}.", Err.Message)
			return false
		}
		Percent := ""
		try Percent := LLM_OllamaPullPercent(PullOwner["task"].outputTail(LLM_PULL_PERCENT_TAIL_BYTES))
		; Paused, the page is told nothing; the pull itself keeps running.
		if (!A_IsSuspended && Percent != "" && Percent > Told) {
			Told := Percent
			if HasMethod(Listener, "Call")
				try Listener.Call(Operation["tag"], Percent)
				catch as Err
					LoggerWarn("LLM.managed", "Pull percentage observer raised: {1}.", Err.Message)
			if Operation.Get("window", false)
				this._MenuPullWindow("progress", Operation, Percent)
		}
		this._RearmPercentPoll(TimingsGet("llm", "pull_progress_poll_ms"), "_PollMenuPullPercent", Operation, PullOwner, Told)
		return true
	}

	/**
	 * Polls a running download's percentage again after one poll interval: the
	 * menu and first-use pulls share pull_progress_poll_ms, the runtime archive
	 * install_progress_poll_ms.
	 * Each caller reads its own [llm] key, so the registry liveness gate sees it.
	 * @param {Integer} DelayMs The poll's cadence.
	 * @param {String} Method The poller to call again.
	 * @param {Any} Args Its arguments.
	 */
	_RearmPercentPoll(DelayMs, Method, Args*) {
		SetTimer(ObjBindMethod(this, Method, Args*), -DelayMs)
	}

	/** A menu operation cannot borrow another request or reset its deadline. */
	_MenuPullCurrent(Operation) {
		if !(Operation is Map) || this.MenuPull != Operation || Operation["failed"]
			return false
		SourceCurrent := Operation.Get("source_current", 0)
		try {
			if HasMethod(SourceCurrent, "Call") && !this._True(SourceCurrent.Call()) {
				this._MenuPullRetire(Operation)
				return false
			}
		} catch {
			this._MenuPullRetire(Operation)
			return false
		}
		; A source callback may pump a modal or replace the exact operation.
		if this.MenuPull != Operation || Operation["failed"]
			return false
		Now := this._Now()
		if Now < Operation["started_tick"] || Now - Operation["started_tick"] >= Operation["deadline_ms"]
			return this._MenuPullFail(Operation)
		return this.Ready && this._Current() && this.RuntimeIdentityReady()
	}

	_MenuPullRetire(Operation) {
		if this.MenuPull != Operation
			return false
		this.MenuPull := 0
		LoggerDone("LLM.managed", "Managed menu model download settled logically; native task custody remains independent.")
		return true
	}

	_MenuPullFail(Operation, MessageKey := "ollama.runtime_repair_failed", Level := "error") {
		if !(Operation is Map) || this.MenuPull != Operation || Operation["failed"]
			return false
		Operation["failed"] := true
		; A missing network is no fault (maintainer report 2026-12-18): INFO keeps
		; the errors file for real failures, the window still names the cause.
		LogFailure := Level == "info" ? LoggerInfo : LoggerError
		LogFailure("LLM.managed", "Managed menu model download failed ({1}); cancelling its retained owners.", MessageKey)
		try {
			this._Ui(MessageKey, Operation["tag"])
			if !(this.Port is Map) && this.UiShown && !A_IsSuspended
				OllamaWV_SetError(this._Message(MessageKey, Operation["tag"]))
			else if Operation.Get("window", false)
				this._MenuPullWindow("fail", Operation, this._Message(MessageKey, Operation["tag"]))
		} finally this.Cancel()
		return false
	}

	_MenuPulled(Operation, ExitCode, Stdout := "", *) {
		global LLM_OLLAMA_PULL_PROXY_LOGIN_EXIT
		if !this._MenuPullCurrent(Operation)
			return false
		if (ExitCode is Integer) && ExitCode == LLM_OLLAMA_PULL_PROXY_LOGIN_EXIT
			return this._MenuPullFail(Operation, LLM_OllamaPullRefusalKey(Stdout))
		if !(ExitCode is Integer) || ExitCode != 0 {
			ErrorClass := LLM_OllamaPullErrorClass(Stdout)
			if ErrorClass != "digest_mismatch" {
				; A full disk names its cause, as the runtime install does (OLL-14);
				; a missing network names it at INFO, being no fault.
				InstallClass := LLM_OllamaPullInstallClass(ErrorClass)
				Level := InstallClass != "" ? LLM_OllamaPullInstallLevel(InstallClass) : "error"
				LogExit := Level == "info" ? LoggerInfo : LoggerError
				LogExit("LLM.managed", "Managed menu model download exited {1} (class '{2}').", ExitCode, ErrorClass)
				if InstallClass != ""
					return this._MenuPullFail(Operation, LLM_OllamaPullInstallKey(InstallClass), Level)
				return this._MenuPullFail(Operation)
			}
			if Operation.Get("digest_retried", false)
				return this._MenuPullFail(Operation, "ollama.digest_mismatch")
			Operation["digest_retried"] := true
			this._LogDigestRetry()
			return this._MenuPullDispatch(Operation)
		}
		Done := ObjBindMethod(this, "_MenuPullModels", Operation)
		if this.Port is Map
			return this.Port["models"].Call(Done)
		Owner := LLM_AuxBegin(this.AuxPrefix . "models", Map("backend", "ollama",
			"endpoint", this.Target["origin"], "identity", Operation["tag"]))
		return LLM_OllamaListModels_Async(Done, Owner, true)
	}

	_MenuPullModels(Operation, Receipt) {
		if !this._MenuPullCurrent(Operation)
			return false
		if !(Receipt is Map) || !this._True(Receipt.Get("ok", false)) || !(Receipt.Get("names", 0) is Map)
			return this._MenuPullFail(Operation)
		if Receipt["names"].Has(LLM_LocalModelNormalize(Operation["tag"])) {
			OnDone := Operation["callback"]
			if Operation.Get("window", false)
				this._MenuPullWindow("done", Operation)
			this._MenuPullRetire(Operation)
			if HasMethod(OnDone, "Call")
				OnDone.Call()
			return true
		}
		return this._MenuPullFail(Operation)
	}

	/**
	 * Starts the first-use pull and shows its percentage in the bootstrap window.
	 * The window used to keep its bar empty for the whole pull: only a menu pull
	 * read the percentage, and told it to the model selector page alone.
	 * @returns {Boolean} True when the pull started.
	 */
	_BootstrapPull() {
		if !this._True(this._NativePull())
			return false
		if this.UiShown && this.PullTask is Map
			this._PollBootstrapPullPercent(this.PullTask, -1)
		return true
	}

	/**
	 * Reads the running first-use pull's percentage from its capture and fills
	 * the bootstrap window's bar with each higher whole one, until the pull ends:
	 * a later layer's line starting from 0 % never takes the bar back.
	 * @param {Map} PullOwner The pull's native task owner.
	 * @param {Integer} Told The percentage last shown, -1 before any.
	 * @returns {Boolean} True while the pull still runs.
	 */
	_PollBootstrapPullPercent(PullOwner, Told) {
		global LLM_PULL_PERCENT_TAIL_BYTES, _LLM_Deps_Epoch
		if this.PullTask != PullOwner || !IsObject(PullOwner.Get("task", 0))
				|| this.Cancelled || this.Failed || this.Epoch != _LLM_Deps_Epoch
			return false
		Percent := ""
		try Percent := LLM_OllamaPullPercent(PullOwner["task"].outputTail(LLM_PULL_PERCENT_TAIL_BYTES))
		catch as Err
			LoggerWarn("LLM.managed", "The model pull's percentage could not be read: {1}.", Err.Message)
		; Paused, the window is told nothing; the pull itself keeps running.
		if (!A_IsSuspended && Percent != "" && Percent > Told && this.UiShown) {
			Told := Percent
			this._ShowPullPercent(Percent)
		}
		this._RearmPercentPoll(TimingsGet("llm", "pull_progress_poll_ms"), "_PollBootstrapPullPercent", PullOwner, Told)
		return true
	}

	; The one window effect of a download's percentage (the runtime archive or the
	; first model pull), apart so a test observes it.
	_ShowPullPercent(Percent) {
		OllamaWV_SetProgress(Percent)
	}

	_NativePull(Model := unset, OnDone := 0, SpawnFn := 0) {
		; Capture logical custody before a native boundary can cancel or retire it.
		MenuOperation := HasMethod(OnDone, "Call") && this.MenuPull is Map ? this.MenuPull : 0
		if !IsSet(Model)
			Model := this.Model
		Target := this.Target
		Args := ShellRunner_WinPsArgv(["-NoLogo", "-NoProfile", "-NonInteractive"], "-File",
			this.Plan["directory"] . "\ollama-model-pull.ps1", "-ManagedHelperPath", this.Plan["helper"],
			"-ManagedHelperSha256", this.Plan["helper_sha256"], "-ManagedRoot", Target["managed_root"],
			"-RuntimeLauncherPath", this.Plan["directory"] . "\ollama-runtime-launch.ps1",
			"-RuntimeLauncherSha256", this.Sources[this.Plan["directory"] . "\ollama-runtime-launch.ps1"],
			"-ServeEnvironmentPath", this.Plan["environment"], "-ServeEnvironmentSha256", this.Plan["environment_sha256"],
			"-ReadyFileIdentity", Target["ready_file_identity"], "-ReadyImageSha256", Target["ready_image_sha256"],
			"-RootIdentity", Target["root_identity"], "-PublishedPath", Target["version_path"],
			"-StageIdentity", Target["version_identity"], "-TicketId", Target["ticket"],
			"-ManifestSha256", Target["manifest_sha256"], "-RuntimeTicket", Target["runtime_ticket"],
			"-Port", String(Target["port"]), "-Model", Model)
		Owner := Map("task", 0, "building", true, "accepted", false, "terminal", 0, "callback", OnDone)
		this.PullTask := Owner
		Accepted := false
		try {
			Factory := HasMethod(SpawnFn, "Call") ? SpawnFn : ProxyOverride_SpawnWorker
			Task := Factory.Call(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe",
				Args, ObjBindMethod(this, "_Pulled", Owner), , , LLM_OLLAMA_PULL_CAPTURE_BYTES, true, true)
			Owner["task"] := Task
			Accepted := this._Current() && this._True(Task.start()) && this._Current()
			Owner["accepted"] := Accepted
		} catch as Err {
			this._Error("model_dispatch", Err)
		} finally {
			Owner["building"] := false
			if Owner["terminal"] is Map
				this._Pulled(Owner, Owner["terminal"]["exit"], Owner["terminal"]["stdout"])
		}
		if Accepted
			return true
		; A post-READY menu dispatch cannot re-notify the completed bootstrap.
		; Retain the captured operation even when native completion retired it.
		if MenuOperation is Map {
			try return this._MenuPullFail(MenuOperation)
			finally this.Cancel()
		}
		return this._Fail("model_dispatch")
	}

	_Pulled(Owner, ExitCode, Stdout := "", Stderr := "") {
		; Canonical tree completion occurs after exact native quiescence. A stale
		; task callback must never clear a successor's task or publish its model.
		if this.PullTask != Owner
			return false
		if Owner["building"] {
			Owner["terminal"] := Map("exit", ExitCode, "stdout", Stdout)
			return false
		}
		Owner["task"] := 0
		this.PullTask := 0
		if Owner["accepted"] && HasMethod(Owner.Get("callback", 0), "Call")
			return Owner["callback"].Call(ExitCode, Stdout)
		return Owner["accepted"] ? this._PullResult(ExitCode, Stdout) : this._Withdraw()
	}

	_PullResult(ExitCode, Stdout := "", Stderr := "") {
		global LLM_OLLAMA_PULL_PROXY_LOGIN_EXIT
		if !this._Current()
			return this._Withdraw()
		if (ExitCode is Integer) && ExitCode == LLM_OLLAMA_PULL_PROXY_LOGIN_EXIT
			return this._Fail("model_pull_proxy_login", LLM_OllamaPullRefusalKey(Stdout))
		if !(ExitCode is Integer) || ExitCode != 0 {
			ErrorClass := LLM_OllamaPullErrorClass(Stdout)
			if ErrorClass != "digest_mismatch" {
				; A full disk names its cause, as the runtime install does (OLL-14);
				; a missing network names it at INFO, being no fault.
				InstallClass := LLM_OllamaPullInstallClass(ErrorClass)
				if InstallClass != ""
					return this._Fail("model_pull_" . ErrorClass, LLM_OllamaPullInstallKey(InstallClass), this.Model,
						LLM_OllamaPullInstallLevel(InstallClass))
				return this._Fail(ErrorClass == "" ? "model_pull" : "model_pull_" . ErrorClass)
			}
			if this.PullDigestRetried
				return this._Fail("model_pull_digest_mismatch", "ollama.digest_mismatch", this.Model)
			this.PullDigestRetried := true
			this._LogDigestRetry()
			if this.Port is Map
				return this.Port["pull"].Call(this.Target.Clone(), this.Model, ObjBindMethod(this, "_PullResult"))
			return this._BootstrapPull()
		}
		return this._Models()
	}

	; Ollama deletes a layer whose sha256 does not match before it reports the
	; mismatch, so one more pull downloads it afresh (macOS field run of 2026-10-31).
	_LogDigestRetry() {
		LoggerWarn("LLM.managed", "The model pull failed its digest check; Ollama removed the layer, so it is pulled once more.")
	}

	_Complete() {
		global _LLM_Deps_State, _LLM_Deps_Checking
		if !this._Current()
			return this._Withdraw()
		this.Ready := true
		this.Silent := false
		if !this._ArmPolling()
			return false
		if !(this.Port is Map) && this.UiShown
			OllamaWV_Done(true, t("ollama.deps_step_ready"))
		_LLM_Deps_State := "ready"
		_LLM_Deps_Checking := false
		if HasMethod(this.OnReady, "Call")
			this.OnReady.Call()
		this.OnReady := 0
		this._RetireEarlierVersions()
		return true
	}

	/**
	 * OLL-07: a new pin publishes beside the previous version (about 1.4 GB),
	 * which macOS replaces. Once the pinned version answered as the running
	 * daemon, the helper removes every other version its own receipt proves
	 * Ergopti's; the version in use is never a candidate. A refusal is logged
	 * and the next start, which lists the leaves again, retries it.
	 * @returns {Boolean} A retirement was dispatched.
	 */
	_RetireEarlierVersions() {
		try Earlier := this._EarlierVersionLeaves()
		catch as Err {
			LoggerError("LLM.managed", "The managed Ollama versions could not be listed; the next start retries: {1}.", Err.Message)
			return false
		}
		if !Earlier.Length
			return false
		if this.Files.HasOwner() {
			LoggerWarn("LLM.managed", "{1} earlier Ollama runtime version(s) kept: the file helper is busy; the next start retries.", Earlier.Length)
			return false
		}
		LoggerStart("LLM.managed", "Removing {1} earlier Ollama runtime version(s)…", Earlier.Length)
		this.LastReceipt := 0
		this.CleanupRunning := false
		Request := this._BaseRequest()
		Request["TicketId"] := this._Ticket()
		Authority := Map("authorize", ObjBindMethod(this, "_Authorize"),
			"is_current", ObjBindMethod(this, "_Authorize"))
		; A file helper action, not a program: _Run would fail the running flow.
		Action := "retire_versions"
		try Accepted := this._True(this.Files.Run(Action, Request, Authority,
			ObjBindMethod(this, "_EarlierVersionsRetired")))
		catch as Err
			Accepted := false
		if !Accepted
			LoggerError("LLM.managed", "The earlier Ollama runtime versions were not removed: the helper refused the dispatch; the next start retries.")
		return Accepted
	}

	; Leaf names under versions other than the one this flow started. The helper
	; proves ownership; this listing only spares a helper launch at each start.
	_EarlierVersionLeaves() {
		if this.Port is Map
			return this.Port.Has("version_leaves") ? this.Port["version_leaves"].Call() : []
		SplitPath(this.Target["version_path"], &Current, &Versions)
		Earlier := []
		Loop Files Versions . "\*", "DF"
			if A_LoopFileName != Current
				Earlier.Push(A_LoopFileName)
		return Earlier
	}

	_EarlierVersionsRetired(Terminal) {
		Receipt := this.LastReceipt
		Removed := Receipt is Map && Receipt.Get("removed", 0) is Array ? Receipt["removed"].Length : 0
		if (Terminal.Get("exit", "") is Integer) && Terminal["exit"] == 0 && Receipt is Map
				&& this._True(Receipt.Get("ok", false)) {
			LoggerSuccess("LLM.managed", "Removed {1} earlier Ollama runtime version(s).", Removed)
			return true
		}
		Reason := Receipt is Map ? Receipt.Get("error", "no receipt") : "no receipt"
		LoggerError("LLM.managed", "Earlier Ollama runtime versions kept after removing {1}; the next start retries: {2}.",
			Removed, Reason)
		return false
	}

	_ServerExited(ExitCode, Target) {
		; Runtime terminal delivery deliberately has no live task. Revalidate the
		; bootstrap's source and captured target, not runtime READY currentness.
		Captured := this.Target
		if !(Target is Map) || !(Captured is Map)
			return false
		for Name in ["origin", "runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256"]
			if !(Target.Get(Name, 0) is String) || !(Target[Name] == Captured[Name])
				return false
		if !this._Current() {
			this._Withdraw()
			return false
		}
		if this.Target != Captured
			return false
		return this._Fail("runtime_exit")
	}

	/** Adopts exact terminal file evidence before any logical continuation. */
	_Physical(Action, Request, Terminal) {
		if Terminal.Get("kind", "") == "undispatched" && Terminal.Get("dispatched", true) == false
			return true
		if !this._True(Terminal.Get("exit_observed", false)) || !this._True(Terminal.Get("output_observed", false))
			return false
		try {
			Lines := StrSplit(Trim(Terminal.Get("stdout", "")), "`n", "`r")
			Receipt := JsonParse(Lines[Lines.Length])
			if !(Receipt is Map) || !(Receipt.Get("ok", "") is Integer)
					|| (Receipt["ok"] != true && Receipt["ok"] != false)
				return false
			if Action != "inspect" && Receipt.Get("ticket", "") != Request["TicketId"]
				return false
			this.LastReceipt := Receipt
			this.CleanupRunning := false
			if Action == "cleanup_partial" && Terminal.Get("exit", -1) == 0 && Receipt["ok"] {
				if this.Debts.Has(Request["TicketId"])
					this.Debts.Delete(Request["TicketId"])
			}
			if Action == "retire_runtime" && Terminal.Get("exit", -1) == 0 && Receipt["ok"]
				this.RuntimeRetired := true
			Creation := Receipt.Has("creation_receipt") ? Receipt["creation_receipt"] : Receipt
			if Creation is Map && Creation.Has("creation_wal_identity") && Creation.Has("creation_wal_sha256") {
				Debt := Map("ManagedRoot", this.Plan["ManagedRoot"], "TicketId", Creation["ticket"],
					"CreationWalIdentity", Creation["creation_wal_identity"], "CreationWalSha256", Creation["creation_wal_sha256"])
				this.Debts[Creation["ticket"]] := Debt
			}
			if this.Cancelled
				SetTimer(ObjBindMethod(this, "Cancel"), -1)
			return true
		} catch as Err {
			this._Error("file_receipt", Err)
			return false
		}
	}

	_Success(Terminal, Receipt) {
		return (Terminal.Get("exit", "") is Integer) && Terminal["exit"] == 0 && Receipt is Map && this._True(Receipt.Get("ok", false)) && this._Current()
	}

	_Drain(OnDone) {
		if this.Files.HasOwner()
			return false
		for Ticket, Debt in this.Debts
			return this._Run("cleanup_partial", Debt, ObjBindMethod(this, "_Drained", Ticket, OnDone))
		return OnDone.Call()
	}

	_Drained(Ticket, OnDone, Terminal) {
		if Terminal.Get("exit", -1) != 0 || !this._True(this.LastReceipt.Get("ok", false))
			return this._Fail("private_cleanup")
		if this.Debts.Has(Ticket)
			this.Debts.Delete(Ticket)
		return this._Drain(OnDone)
	}

	_RuntimeRetired(Target) {
		if this.RuntimeRetired
			return true
		if !this.RuntimeRetiring && !this.Files.HasOwner() {
			this.RuntimeRetiring := true
			Request := Map("ManagedRoot", Target["managed_root"], "RootIdentity", Target["root_identity"],
				"TicketId", Target["ticket"], "RuntimeTicket", Target["runtime_ticket"],
				"ReadyFileIdentity", Target["ready_file_identity"], "ReadyImageSha256", Target["ready_image_sha256"])
			SetTimer(() => this._Run("retire_runtime", Request, ObjBindMethod(this, "_ReceiptRetired")), -1)
		}
		return false
	}

	_ReceiptRetired(Terminal) {
		this.RuntimeRetiring := false
		if Terminal.Get("exit", -1) == 0 && this._True(this.LastReceipt.Get("ok", false)) {
			this.RuntimeRetired := true
			this.Cancel()
		} else
			this._Error("runtime_receipt_cleanup", Error("Exact runtime receipt retirement was refused."))
	}

	; Native readiness can cancel inline before the original arming caller returns.
	_ArmPolling() {
		PreviousCritical := Critical("On")
		try {
			if this.Cancelled || this.Failed || !IsObject(this.Timer)
				return false
			SetTimer(this.Timer, TimingsGet("llm", "managed_session_poll_ms"))
			return true
		} finally Critical(PreviousCritical)
	}

	; Keep the existing callback while native/file debt still needs this owner.
	; CanReplace has already settled the yielding auxiliary cleanup check.
	_RetirePolling() {
		PreviousCritical := Critical("On")
		try {
			if !this.Cancelled || this.Files.HasOwner() || this.Runtime.HasOwner()
					|| IsObject(this.PullTask) || this.Debts.Count
				return false
			if this.Files is OllamaInstallFilesPort && !this.Files.RetireCallbacks(&FileObservers)
				return false
			if this.Runtime is OllamaRuntimeOwner && !this.Runtime.RetireCallbacks(&RuntimeObservers)
				return false
			this.Timer := 0
			return true
		} finally Critical(PreviousCritical)
	}

	/** Invalidates logic first; retained native/file owners block all successors. */
	Cancel(*) {
		global _LLM_ManagedBootstrap, _LLM_Deps_State
		this.Cancelled := true
		if this.SourceBusySince {
			LoggerWarn("LLM.managed", "The managed flow ended while config.toml was still held by a save.")
			this.SourceBusySince := 0
		}
		if this.MenuPull is Map
			this._MenuPullRetire(this.MenuPull)
		if this.Ready && IsObject(_LLM_ManagedBootstrap) && _LLM_ManagedBootstrap == this
				&& _LLM_Deps_State == "ready"
			_LLM_Deps_State := "pending"
		this.Ready := false
		if IsObject(this.Timer)
			SetTimer(this.Timer, 0)
		if !(this.Port is Map) {
			LLM_AuxRetirePrefix(this.AuxPrefix)
			LLM_AuxRetryCleanupDebt()
		}
		if IsObject(this.PullTask) {
			Owner := this.PullTask
			Task := Owner["task"]
			PullStopped := !IsObject(Task) || this._True(Task.requestTerminate())
			; STARTING cancellation retains the construction record until its
			; stack ends. Strict canonical ACK proves native tree/handle closure.
			if PullStopped && !Owner["building"] && this.PullTask == Owner
				this.PullTask := 0
		}
		if this.Files.HasOwner() && !this.CleanupRunning
			this.Files.Cancel()
		this.Runtime.Stop()
		; Cleans the private files still owed, once the file helper is free.
		this._Drain(() => true)
		; Each owner that refused to stop is still held, and counted here.
		return this.CanReplace() && this._RetirePolling()
	}

	/**
	 * Cancels for a step that finds the flow no longer current. A failure being
	 * told is left to finish: _Fail cancels right after, and a cancellation from
	 * the poll or a late answer in between left the user without the reason.
	 */
	_Withdraw() {
		return this.Telling ? false : this.Cancel()
	}

	/** Keeps model files and the pinned version; earlier ones retire once it runs. */
	CanReplace() {
		return !this.Files.HasOwner() && !this.Runtime.HasOwner() && !IsObject(this.PullTask) && this.Debts.Count == 0
			&& (this.Port is Map || LLM_AuxRetryCleanupDebt())
	}

	_Declined() {
		global _LLM_Deps_Checking, _LLM_Deps_State, _LLM_Deps_Epoch
		if this.Telling
			return false
		if this.Epoch == _LLM_Deps_Epoch {
			_LLM_Deps_Checking := false
			_LLM_Deps_State := "pending"
		}
		return this.Cancel()
	}

	/**
	 * Refuses the download when the managed root's volume cannot hold the pinned
	 * archive, its unpacked runtime and the registry margin (OLL-04, OLL-14);
	 * fails the flow with the disk words.
	 * @returns {Boolean} True when the download may start.
	 */
	_HasRoomForDownload() {
		Space := this.Plan["free_space"]
		Root := this.Plan["ManagedRoot"]
		try Free := this.Port is Map ? this.Port["free_bytes"].Call(Root) : LLM_OllamaInstallFreeBytes(Root)
		catch as Err {
			LoggerError("LLM.managed", "The managed root's free space is unreadable: {1}.", Err.Message)
			this._Fail("free_space_unreadable", LLM_OllamaInstallErrorKey(LLM_OllamaInstallErrors()["unmatched"]))
			return false
		}
		if LLM_OllamaInstallFits(Space["asset_bytes"], Space["unpacked_bytes"], Space["margin_bytes"], Free)
			return true
		LoggerError("LLM.managed", "The managed root's volume has {1} free bytes; the runtime needs {2}.",
			Free, Space["asset_bytes"] + Space["unpacked_bytes"] + Space["margin_bytes"])
		this._Fail("free_space", LLM_OllamaInstallErrorKey("disk_full"))
		return false
	}

	/**
	 * The message of a failed install step, from the class of its helper's
	 * evidence (OLL-05); a step without evidence is of the unknown class.
	 * @param {Map|Integer} Receipt The step's last receipt, 0 when none was read.
	 * @returns {String} A locale key.
	 */
	_InstallFailureKey(Receipt, Level := "error") {
		Evidence := Receipt is Map ? Receipt.Get("failure_evidence", "") : ""
		if !(Evidence is String) || Evidence == ""
			Evidence := "receipt_without_evidence"
		ErrorClass := LLM_OllamaInstallErrorClass(Evidence)
		LogFailure := Level == "info" ? LoggerInfo : LoggerError
		LogFailure("LLM.managed", "Managed install failure of class {1}: {2}.", ErrorClass, Evidence)
		return LLM_OllamaInstallErrorKey(ErrorClass)
	}

	/**
	 * The presentation kind of a failed download's managed-network receipt: the
	 * typed WinHTTP or .NET fields ollama_managed_acquisition.ps1 kept from the
	 * transfer, classified by the canonical contract. "" without a receipt.
	 * @param {Map|Integer} Receipt The download step's last receipt.
	 * @returns {String} "offline", "unavailable", "error" or "".
	 */
	_DownloadNetworkKind(Receipt) {
		Native := Receipt is Map ? Receipt.Get("network_receipt", 0) : 0
		if !(Native is Map) || Native.Count == 0
			return ""
		try return ManagedNetworkFailureWindows_Kind(ManagedNetworkFailureWindows_Classify(Native, () => this._Current()))
		catch as Err {
			LoggerError("LLM.managed", "The runtime download's network receipt could not be classified: {1}.", Err.Message)
			return ""
		}
	}

	_Fail(Phase, MessageKey := "ollama.runtime_repair_failed", Model := "", Level := "error") {
		this._Ui(MessageKey, Model)
		; UI can call the real cancellation path. Claim only current failure
		; state under Critical; native cleanup and file-backed logs stay out.
		PreviousCritical := Critical("On")
		try {
			Claimed := !this.Failed && this._FailureCurrent()
			if Claimed
				this.Failed := true, this.Telling := true
		} finally Critical(PreviousCritical)
		if Claimed {
			; A missing network is no fault (maintainer report 2026-12-18): INFO.
			LogFailure := Level == "info" ? LoggerInfo : LoggerError
			; Whatever the log or a listener raises, no failed flow is left open.
			try {
				try {
					LogFailure("LLM.managed", "Managed bootstrap failed at {1}; retained owners remain explicit.", Phase)
					; The log and the window can both yield to a cancellation.
					if this._FailureCurrent() && !(this.Port is Map) && this.UiShown
						OllamaWV_SetError(this._Message(MessageKey, Model))
					Told := this._FailureCurrent()
				} finally this.Telling := false
				if Told {
					if HasMethod(this.OnFailed, "Call")
						_LLM_Deps_PublishFailure(this._Message(MessageKey, Model), this.OnFailed, this.Epoch, , Level)
					else
						_LLM_Deps_PublishFailure(this._Message(MessageKey, Model), , this.Epoch, , Level)
				}
			} finally this.Cancel()
		} else
			this.Cancel()
		return false
	}

	; Whether a failure still has someone to tell: neither a canceled or paused
	; flow nor one a newer check replaced.
	_FailureCurrent() {
		global _LLM_Deps_Epoch
		return !this.Cancelled && !A_IsSuspended && this.Epoch == _LLM_Deps_Epoch
	}

	_Retry(*) {
		global _LLM_Deps_Epoch
		if this.Epoch != _LLM_Deps_Epoch || !this.CanReplace() || A_IsSuspended
			return false
		Ready := this.OnReady
		Failed := this.OnFailed
		if !HasMethod(Ready, "Call")
			Ready := unset
		if !HasMethod(Failed, "Call")
			Failed := unset
		return LLM_Deps_CheckAndInstall(this.Model, Ready?, Failed?, true)
	}

	; A message that names the model carries it in its %s.
	_Message(Key, Model := "") {
		return StrReplace(t(Key), "%s", Model)
	}

	_Ui(Key, Model := "") {
		if this.Port is Map || this.Silent || !this._Current()
			return
		if !this.UiShown {
			OllamaWV_Show("ollama_install", t("ollama.install_subtitle"), (*) => LLM_Deps_Cancel(), ObjBindMethod(this, "_Retry"))
			this.UiShown := true
			if !this._ArmPolling()
				return
		}
		OllamaWV_SetStep(this._Message(Key, Model))
	}

	_Error(Kind, Err) {
		LoggerError("LLM.managed", "Managed {1} failed: {2}.", Kind, RTrim(Err.Message, "."))
	}

	_Ticket() {
		Guid := Buffer(16, 0)
		if PLC_CreateGuid(Guid.Ptr, "HRESULT") != 0
			throw Error("Managed acquisition cannot allocate its unique ticket.")
		Result := ""
		loop Guid.Size
			Result .= Format("{:02x}", NumGet(Guid, A_Index - 1, "UChar"))
		return Result
	}

	_True(Value) {
		return Value is Integer && Value == true
	}

	_Now() {
		return this.Port is Map ? this.Port["clock"].Call() : OllamaRuntime_Now()
	}
}
