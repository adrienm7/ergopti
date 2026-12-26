; tests/unit/ai/ui_mutation/test_panel_construction.ahk

; ==============================================================================
; MODULE: Local Server Panel Construction Mutation Tests
; DESCRIPTION:
; The catalogue and port refusals of the panel constructor, its default owners
; and their wiring, the initialization owner and the menu entry points.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Constructor Refusals =======
; =======================================
; =======================================

/** Asserts the exact error a construction raises; returns it. */
_PNL_Refused(Body, Message, ErrorClass := Error) {
	Failure := 0
	try Body.Call()
	catch as Err
		Failure := Err
	AssertTrue(Failure is Error, "expected a refusal: " . Message)
	AssertEqual(Message, Failure.Message)
	AssertTrue(Failure is ErrorClass, "wrong error class for " . Message)
	return Failure
}

_PNL_Construct(Options) => LLM_LocalServerPanel(Options)

_PNL_CatalogueRefusals(World) {
	global LLM_LOCAL_API_SERVERS, LLM_API_PROVIDER_ORDER
	Build := (*) => LLM_LocalServerPanel(World.PanelOptions)
	Unavailable := "The local AI server catalogue is unavailable."
	LLM_LOCAL_API_SERVERS := 0
	_PNL_Refused(Build, Unavailable)
	LLM_LOCAL_API_SERVERS := Map()
	_PNL_Refused(Build, Unavailable)
	LLM_LOCAL_API_SERVERS := _PNL_Catalogue()
	LLM_API_PROVIDER_ORDER := Map("alpha", 1, "beta", 2)
	_PNL_Refused(Build, Unavailable)
	LLM_API_PROVIDER_ORDER := ["alpha"]
	_PNL_Refused(Build, "The local AI server catalogue ordering is incomplete.")
}
Test("panel mutation: an unavailable or incomplete catalogue is refused", _PNL_With.Bind(_PNL_CatalogueRefusals))

_PNL_OptionRefusals(World) {
	_PNL_Refused((*) => LLM_LocalServerPanel("options"), "Local server panel options must be a Map.", TypeError)
	for Name in ["format", "notify", "build", "timer"] {
		Options := World.PanelOptions.Clone()
		Options[Name] := "not callable"
		Failure := _PNL_Refused(_PNL_Construct.Bind(Options),
			"Local server panel observer port must be callable.", TypeError)
		AssertEqual(Name, Failure.Extra, "the refusal names the port")
	}
	Cases := [["port_scan", "scan", "Local server panel port scan must be a LocalServerPortScan."],
		["source_owner", 5, "Local server panel requires the native private source owner."],
		["source_owner", "x", "Local server panel requires the native private source owner."],
		["models_owner", 5, "Local server panel requires the owned native models transport."],
		["native_owner", 5, "Local server panel requires the owned native controller."]]
	for Item in Cases {
		Options := World.PanelOptions.Clone()
		Options[Item[1]] := Item[2]
		_PNL_Refused(_PNL_Construct.Bind(Options), Item[3], TypeError)
	}
}
Test("panel mutation: each option is type checked with its own refusal", _PNL_With.Bind(_PNL_OptionRefusals))

_PNL_InitialState(World) {
	global LLM_LOCAL_API_SERVERS
	Panel := World.Panel
	AssertEqual(2, Panel.Order.Length)
	AssertEqual("beta", Panel.Order[1], "the panel follows the provider order, not the catalogue keys")
	AssertEqual("alpha", Panel.Order[2])
	AssertTrue(Panel.Servers == LLM_LOCAL_API_SERVERS)
	for Name in ["ResumeIntent", "Repair", "Discovery", "Preparation", "PreparedRows", "PreparedOwner",
		"PreparedRecord", "DiscoveryGeneration", "RepairGeneration", "Generation", "View", "LastSnapshot"] {
		AssertFalse(IsObject(Panel.%Name%), Name . " starts empty")
		AssertEqual(0, Panel.%Name%, Name . " starts at zero")
	}
	AssertFalse(Panel.Writing)
	AssertEqual(0, Panel.RepairRecords.Count)
	AssertTrue(Panel.Source == World.Source)
	AssertTrue(Panel.Models == World.Models)
	AssertTrue(Panel.Native == World.Native)
	Given := World.PanelOptions
	Given["build"] := (*) => 99
	Panel._Build("after-construction")
	AssertEqual("after-construction", World.Builds[World.Builds.Length], "the panel keeps its own option copy")
}
Test("panel mutation: a new panel starts with the ordered catalogue and empty state", _PNL_With.Bind(_PNL_InitialState))

_PNL_NativeWiring(World) {
	Options := World.PanelOptions.Clone()
	Options.Delete("native_owner")
	Options["source_owner"] := World.Source
	Panel := LLM_LocalServerPanel(Options)
	AssertEqual("LocalServersOwner", Type(Panel.Native), "the default controller is the native one")
	Ports := Panel.Native.Options
	AssertEqual("beta", Ports["order"][1])
	AssertEqual("alpha", Ports["order"][2])
	AssertTrue(Ports["servers"] == Panel.Servers)
	AssertTrue(Ports["models_owner"] == World.Models)
	AssertEqual(TimingsGet("llm", "poll_interval_ms"), Ports["poll_ms"])
	AssertEqual(TimingsGet("llm", "local_server_detection_max_age_ms"), Ports["max_age"].Call())
	Before := DllCall("Kernel32\GetTickCount64", "UInt64")
	Now := Ports["clock"].Call()
	AssertTrue(Now >= Before && Now <= DllCall("Kernel32\GetTickCount64", "UInt64"), "the clock is the 64-bit tick count")
	global LLM_LOCAL_SERVER_DISCOVERY, LLM_LOCAL_SERVER_IDENTITIES
	AssertTrue(Ports["discovery"] == LLM_LOCAL_SERVER_DISCOVERY)
	AssertTrue(Ports["identities"] == LLM_LOCAL_SERVER_IDENTITIES)
	Ports["on_publish"].Call(Map(), true)
	AssertEqual("local_servers_published", World.Builds[World.Builds.Length])
	World.ClearLogs()
	Ports["on_error"].Call("probe", "private-detail-sentinel", "alpha")
	Line := World.Logged("Local server alpha owner reported 'probe'.")
	AssertTrue(Line != "", "the transport error names the known provider and kind")
	AssertContains(Line, "[WARNING]")
	AssertFalse(InStr(Line, "private-detail-sentinel"), "the private detail never reaches the log")
	Panel._Error("probe", "d", "unknown-provider")
	AssertTrue(World.Logged("Local server  owner reported 'probe'.") != "", "an unknown provider is not echoed")
	AssertFalse(World.Logged("unknown-provider") != "")
	Panel._Error("bare", "d")
	AssertTrue(World.Logged("Local server  owner reported 'bare'.") != "")
}
Test("panel mutation: the default controller receives the source ports and the panel observers",
	_PNL_With.Bind(_PNL_NativeWiring))

_PNL_ScanPortWiring(World) {
	Scan := LocalServerPortScan(Map("spawn", (*) => 0))
	Options := World.PanelOptions.Clone()
	Options.Delete("native_owner")
	Options["port_scan"] := Scan
	Panel := LLM_LocalServerPanel(Options)
	Callable := Panel.Native.Options["scan_ports"]
	AssertTrue(HasMethod(Callable, "Call"))
	AssertThrows(() => Callable.Call("no entries", 0), "the bound call reaches the scan's own argument check")
	Options.Delete("port_scan")
	Fresh := LLM_LocalServerPanel(Options)
	AssertTrue(HasMethod(Fresh.Native.Options["scan_ports"], "Call"), "a panel without a scan port makes its own")
}
Test("panel mutation: the sweep scans ports through the panel's scan owner", _PNL_With.Bind(_PNL_ScanPortWiring))

_PNL_DefaultModelsAndSource(World) {
	Options := World.PanelOptions.Clone()
	Options.Delete("models_owner")
	Options.Delete("native_owner")
	Options.Delete("source_owner")
	Panel := LLM_LocalServerPanel(Options)
	AssertEqual("LocalServerModelsOwner", Type(Panel.Models))
	AssertEqual("LLM_Menu_ApiPrivateSourceOwner", Type(Panel.Source))
	Models := Panel.Models.Options
	AssertEqual(TimingsGet("llm", "local_server_probe_timeout_ms"), Models["timeout_ms"])
	AssertEqual(TimingsGet("llm", "poll_interval_ms"), Models["poll_ms"])
	AssertTrue(Models["servers"] == Panel.Servers)
	AssertTrue(HasMethod(Models["on_error"], "Call"))
	Models["on_error"].Call("http", "d", "beta")
	AssertTrue(World.Logged("Local server beta owner reported 'http'.") != "", "the models owner reports to the panel")
	AssertTrue(Panel.Native.Models == Panel.Models)
}
Test("panel mutation: omitted owners are the native source, models transport and controller",
	_PNL_With.Bind(_PNL_DefaultModelsAndSource))

_PNL_FormatAndBuildDefaults(World) {
	Panel := World.Panel
	AssertEqual("llm.local_servers.found_body|3", Panel._Format("llm.local_servers.found_body", 3),
		"a format port receives the key and values")
	Panel.Options.Delete("format")
	AssertEqual(Format(t("llm.local_servers.found_body"), 3), Panel._Format("llm.local_servers.found_body", 3))
	Panel.Options.Delete("build")
	Panel._Build("direct-reason")
	AssertEqual("direct-reason", World.Direct[World.Direct.Length], "without a port the menu build is requested")
	Panel._Published(Map(), false)
	AssertEqual("local_servers_published", World.Direct[World.Direct.Length])
}
Test("panel mutation: formatting and build requests default to the driver's own owners",
	_PNL_With.Bind(_PNL_FormatAndBuildDefaults))





; =======================================
; =======================================
; ======= 2/ Initialization Owner =======
; =======================================
; =======================================

_PNL_InitRefusals(World) {
	global _LLM_Menu_Loaded, _LLM_Menu_RuntimeActivated, _LLM_LocalServerPanel, LLM_LOCAL_API_SERVERS
	global _LLM_LocalServerPanelInitBusy
	_LLM_LocalServerPanel := 0
	for State in [[false, true], [true, false], [false, false]] {
		_LLM_Menu_Loaded := State[1], _LLM_Menu_RuntimeActivated := State[2]
		AssertFalse(LLM_Menu_LocalServersInit())
		AssertFalse(_LLM_LocalServerPanel is LLM_LocalServerPanel)
	}
	_LLM_Menu_Loaded := unset, _LLM_Menu_RuntimeActivated := true
	AssertFalse(LLM_Menu_LocalServersInit(), "an unset restore flag refuses")
	_LLM_Menu_Loaded := true, _LLM_Menu_RuntimeActivated := unset
	AssertFalse(LLM_Menu_LocalServersInit(), "an unset activation flag refuses")
	_LLM_Menu_RuntimeActivated := true
	AssertEqual(0, World.Logs.Length, "an unready runtime refuses silently")
	for Catalogue in [0, Map()] {
		World.ClearLogs()
		LLM_LOCAL_API_SERVERS := Catalogue
		AssertFalse(LLM_Menu_LocalServersInit())
		AssertTrue(World.Logged("refused an unavailable catalogue.") != "", "an empty catalogue is reported")
		AssertFalse(_LLM_LocalServerPanel is LLM_LocalServerPanel)
		AssertFalse(_LLM_LocalServerPanelInitBusy)
	}
	LLM_LOCAL_API_SERVERS := _PNL_Catalogue()
	_LLM_LocalServerPanelInitBusy := true
	AssertFalse(LLM_Menu_LocalServersInit(), "a reentrant initialization is refused")
	AssertFalse(_LLM_LocalServerPanel is LLM_LocalServerPanel)
	AssertTrue(_LLM_LocalServerPanelInitBusy, "the refused call leaves the owner's flag")
	AssertEqual(0, World.Direct.Length)
}
Test("panel mutation: initialization refuses every unready state without creating a panel",
	_PNL_With.Bind(_PNL_InitRefusals))

_PNL_InitSucceedsOnce(World) {
	global _LLM_LocalServerPanel, _LLM_LocalServerPanelInitBusy, _LLM_Menu_Loaded
	_LLM_LocalServerPanel := 0
	World.ClearLogs()
	AssertTrue(_PNL_UnderCritical(() => LLM_Menu_LocalServersInit()))
	Panel := _LLM_LocalServerPanel
	AssertTrue(Panel is LLM_LocalServerPanel)
	AssertFalse(_LLM_LocalServerPanelInitBusy, "the busy flag is released")
	AssertTrue(World.Logged("Initializing local server menu ownership") != "")
	AssertTrue(World.Logged("Local server menu owner initialized.") != "")
	AssertEqual(1, World.Direct.Length)
	AssertEqual("local_servers_initialized", World.Direct[1])
	World.ClearLogs()
	AssertTrue(LLM_Menu_LocalServersInit(), "an initialized owner is acknowledged")
	AssertTrue(_LLM_LocalServerPanel == Panel, "no second owner")
	AssertEqual(1, World.Direct.Length, "no second build")
	AssertEqual("", World.Logged("Initializing"))
	_LLM_LocalServerPanel := 0
	AssertTrue(LLM_Menu_LocalServersInit(false))
	AssertEqual(1, World.Direct.Length, "no build is asked when the caller refuses it")
}
Test("panel mutation: initialization creates one owner and requests one build", _PNL_With.Bind(_PNL_InitSucceedsOnce))

_PNL_InitFailureReleasesBusy(World) {
	global _LLM_LocalServerPanel, _LLM_LocalServerPanelInitBusy, LLM_API_PROVIDER_ORDER
	_LLM_LocalServerPanel := 0
	LLM_API_PROVIDER_ORDER := ["alpha"]
	AssertThrows(() => LLM_Menu_LocalServersInit())
	AssertFalse(_LLM_LocalServerPanelInitBusy, "a failed construction releases the busy flag")
	AssertFalse(_LLM_LocalServerPanel is LLM_LocalServerPanel)
	AssertEqual(0, World.Direct.Length)
}
Test("panel mutation: a failed initialization releases its claim", _PNL_With.Bind(_PNL_InitFailureReleasesBusy))





; ====================================
; ====================================
; ======= 3/ Menu Entry Points =======
; ====================================
; ====================================

class _PNL_EntryPanel extends LLM_LocalServerPanel {
	__New() {
		this.Calls := []
		this.Answer := {name: "entry-answer"}
	}

	Rows() => this._Seen("Rows")
	Pause() => this._Seen("Pause")
	ResumeRequested() => this._Seen("ResumeRequested")
	ResumeFinished(Transition) => this._Seen("ResumeFinished", Transition)
	ShutdownRefused(Attempt) => this._Seen("ShutdownRefused", Attempt)
	Retire(Shutdown) => this._Seen("Retire", Shutdown)
	BackendLabel(Fallback) => this._Seen("BackendLabel", Fallback)

	_Seen(Name, Argument := "") {
		this.Calls.Push([Name, Argument])
		return this.Answer
	}
}

_PNL_EntryPoints(World) {
	global _LLM_LocalServerPanel
	Panel := _PNL_EntryPanel()
	_LLM_LocalServerPanel := Panel
	Cases := [[LLM_Menu_LocalServersRows, "Rows", ""], [LLM_Menu_LocalServersLiveRows, "Rows", ""],
		[LLM_Menu_LocalServersBackendLabel.Bind("fallback"), "BackendLabel", "fallback"],
		[LLM_Menu_LocalServersOnSuspend, "Pause", ""],
		[LLM_Menu_LocalServersResumeFinished.Bind("transition-token"), "ResumeFinished", "transition-token"],
		[LLM_Menu_LocalServersShutdownRefused.Bind(5), "ShutdownRefused", 5],
		[LLM_Menu_LocalServersPrepareShutdown, "Retire", false]]
	for Item in Cases {
		Panel.Calls := []
		AssertTrue(Item[1].Call() == Panel.Answer, Item[2] . " returns the panel's own answer")
		AssertEqual(1, Panel.Calls.Length, Item[2])
		AssertEqual(Item[2], Panel.Calls[1][1])
		AssertEqual(Item[3], Panel.Calls[1][2], Item[2] . " receives its argument")
	}
}
Test("panel mutation: every menu entry point delegates to the live panel", _PNL_With.Bind(_PNL_EntryPoints))

_PNL_EntryPointsWithoutPanel(World) {
	global _LLM_LocalServerPanel
	for Absent in ["unset", "zero"] {
		if Absent == "unset"
			_LLM_LocalServerPanel := unset
		else
			_LLM_LocalServerPanel := 0
		Rows := LLM_Menu_LocalServersRows()
		AssertEqual(3, Rows.Length, "the status rows stand in for the absent panel")
		AssertEqual(t("menu.llm.unavailable"), Rows[3]["label"])
		AssertEqual(0, LLM_Menu_LocalServersLiveRows().Length, "the page lists no server")
		AssertEqual("fallback", LLM_Menu_LocalServersBackendLabel("fallback"))
		AssertTrue(LLM_Menu_LocalServersOnSuspend())
		AssertTrue(LLM_Menu_LocalServersResumeFinished(0))
		AssertTrue(LLM_Menu_LocalServersShutdownRefused(3))
		AssertTrue(LLM_Menu_LocalServersPrepareShutdown())
	}
}
Test("panel mutation: without a panel the entry points answer their absent values",
	_PNL_With.Bind(_PNL_EntryPointsWithoutPanel))

_PNL_OnResume(World) {
	global _LLM_LocalServerPanel, _LLM_Menu_Loaded
	Panel := _PNL_EntryPanel()
	_LLM_LocalServerPanel := Panel
	Suspend(true)
	AssertFalse(LLM_Menu_LocalServersOnResume(), "a suspended driver does not resume")
	AssertEqual(0, Panel.Calls.Length)
	Suspend(false)
	_LLM_Menu_Loaded := false
	AssertFalse(LLM_Menu_LocalServersOnResume(), "an unready initialization refuses")
	AssertEqual(0, Panel.Calls.Length)
	_LLM_Menu_Loaded := true
	AssertTrue(LLM_Menu_LocalServersOnResume() == Panel.Answer)
	AssertEqual("ResumeRequested", Panel.Calls[1][1])
	_LLM_LocalServerPanel := 0
	AssertFalse(LLM_Menu_LocalServersOnResume() == Panel.Answer)
	AssertTrue(_LLM_LocalServerPanel is LLM_LocalServerPanel, "the resume initializes the owner")
	AssertEqual(0, World.Direct.Length, "without asking for a build")
}
Test("panel mutation: resume initializes without a build and asks only when not suspended",
	_PNL_With.Bind(_PNL_OnResume))
