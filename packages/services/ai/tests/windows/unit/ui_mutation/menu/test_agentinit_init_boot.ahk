; tests/unit/ai/ui_mutation/test_agentinit_init_boot.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: tray initialization
; DESCRIPTION:
; LLM_Menu_Init of ai/ui/menu/init.ahk, with every effect recorded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body(Fx, Log) with every effect of LLM_Menu_Init recorded in order.
_AII_Run(State, Loaded, InTray, Stage, Body) {
	global _LLM_Menu_Handle, _LLM_Menu_InTray, _TrayMenuStage, DRIVER_BASELINE_PRIORITY_CLASS
	HadHandle := IsSet(_LLM_Menu_Handle), HadInTray := IsSet(_LLM_Menu_InTray)
	HadClass := IsSet(DRIVER_BASELINE_PRIORITY_CLASS)
	SavedHandle := HadHandle ? _LLM_Menu_Handle : 0
	SavedInTray := HadInTray ? _LLM_Menu_InTray : 0
	SavedClass := HadClass ? DRIVER_BASELINE_PRIORITY_CLASS : 0
	SavedStage := _TrayMenuStage
	Fx := {Events: [], Child: Menu(), Old: Menu(), Added: [], Checked: [], Built: [], Fail: false}
	Scopes := []
	Port(Name, Callback) => Scopes.Push(_APDL_SetPort(Name, Callback))
	Build(This, BuildFn, ListId) {
		Fx.Events.Push("build")
		Fx.Built.Push([BuildFn, ListId])
		if Fx.Fail
			throw Error("build-x")
		return Fx.Child
	}
	try {
		_LLM_Menu_Handle := Fx.Old
		_LLM_Menu_InTray := InTray
		_TrayMenuStage := Stage
		DRIVER_BASELINE_PRIORITY_CLASS := "Private-class"
		Port(ProcessSetPriority, (This, Level, More*) => (Fx.Events.Push("priority:" . Level), Fx.Fail ? _MSC_Throw() : 0))
		Port(_LLM_Menu_SyncToFeatures, (This, Args*) => Fx.Events.Push("sync"))
		Port(LLM_Ollama_SetPort, (This, Number) => (Fx.Events.Push("port:" . Number), 1))
		Port(LLM_Menu_EnsureModelReady, (This, Args*) => Fx.Events.Push("model"))
		Port(_LLM_Menu_LoadApiEntries, (This, Args*) => Fx.Events.Push("entries"))
		Port(MenuDeferOrBuild, Build)
		Port(TrayMenuStage_Add, (This, Label, Target) => (Fx.Events.Push("add"), Fx.Added.Push([Label, Target])))
		Port(TrayMenuStage_Check, (This, Label) => (Fx.Events.Push("check"), Fx.Checked.Push(Label)))
		Port(MenuDispatcher_PruneMenu, (This, Target) => Fx.Events.Push(Target == Fx.Child ? "prune" : "prune-other"))
		Port(BootProfile_Mark, (This, Name) => Fx.Events.Push("mark:" . Name))
		Port(LLM_Menu_ActivateRuntime, (This, Args*) => Fx.Events.Push("activate"))
		_AIR_WithMenu(State, Loaded, _Inner)
	} finally {
		for Scope in Scopes
			_APDL_RestorePort(Scope)
		_LLM_Menu_Handle := HadHandle ? SavedHandle : unset
		_LLM_Menu_InTray := HadInTray ? SavedInTray : unset
		DRIVER_BASELINE_PRIORITY_CLASS := HadClass ? SavedClass : unset
		_TrayMenuStage := SavedStage
	}
	_Inner() {
		_AIA_CaptureLog(Body.Bind(Fx))
	}
}

_AII_Enabled(Enabled, Backend := "ollama") {
	State := _AIR_State()
	State["enabled"] := Enabled
	State["backend"] := Backend
	State["app_profile_overrides"] := Map("a.exe", "no-such-profile")
	return State
}





; =================================
; =================================
; ======= 2/ Initialization =======
; =================================
; =================================

_AII_FirstBoot() {
	State := _AII_Enabled(true)
	_AII_Run(State, false, false, false, _Body)
	_Body(Fx, Log) {
		global _LLM_Menu_Handle, _LLM_Menu_InTray, _LLM_Menu_Loaded
		LLM_Menu_Init(Map("model", "boot-model"))
		AssertEqual("priority:Private-class;sync;port:11435;model;entries;build;add;prune;check;"
			. "mark:MENU/initMenu: LLM IA submenu staged;activate;", _AIH_Joined(Fx.Events))
		AssertEqual("boot-model", State["model"], "the saved options are restored")
		AssertEqual(0, State["app_profile_overrides"].Count, "orphan overrides are pruned")
		AssertEqual(1, _AIA_CountLines(Log, "Removed orphan per-application profile override(s) during startup."))
		AssertTrue(Fx.Built[1][1] == LLM_Menu_BuildSubmenu)
		AssertEqual("llm_menu", Fx.Built[1][2])
		AssertTrue(_LLM_Menu_Handle == Fx.Child, "the built child becomes the published handle")
		AssertEqual(LLM_Menu_TrayTitle(), Fx.Added[1][1])
		AssertTrue(Fx.Added[1][2] == Fx.Child)
		AssertEqual(LLM_Menu_TrayTitle(), Fx.Checked[1])
		AssertEqual(1, _LLM_Menu_InTray ? 1 : 0)
		AssertEqual(1, _LLM_Menu_Loaded ? 1 : 0)
	}
}
Test("agentinit: the first boot restores, applies the port and publishes the IA submenu", _AII_FirstBoot)

_AII_OffWithoutActivation(Enabled, Backend) {
	State := _AII_Enabled(Enabled, Backend)
	_AII_Run(State, false, false, false, _Body)
	_Body(Fx, Log) {
		global _LLM_Menu_Loaded
		LLM_Menu_Init(Map(), false)
		Events := _AIH_Joined(Fx.Events)
		AssertEqual(0, InStr(Events, "model;"), "only an enabled Ollama readies a model")
		AssertEqual(0, InStr(Events, "activate;"), "rendering alone activates nothing")
		AssertEqual(Enabled ? 1 : 0, Fx.Checked.Length, "the row is ticked only when enabled")
		AssertEqual(1, _LLM_Menu_Loaded ? 1 : 0)
	}
}
Test("agentinit: a disabled boot readies no model and ticks nothing", _AII_OffWithoutActivation.Bind(false, "ollama"))
Test("agentinit: a remote backend readies no local model", _AII_OffWithoutActivation.Bind(true, "api"))

_AII_Rebuild(Stage, Adds) {
	State := _AII_Enabled(false)
	_AII_Run(State, true, true, Stage, _Body)
	_Body(Fx, Log) {
		LLM_Menu_Init(Map("model", "stale"))
		AssertEqual("m0", State["model"], "a rebuild never replays the boot snapshot")
		AssertEqual(1, State["app_profile_overrides"].Count, "a rebuild prunes nothing")
		AssertEqual(0, Fx.Built.Length)
		AssertEqual(Adds, Fx.Added.Length)
		if Adds {
			AssertEqual(LLM_Menu_TrayTitle(), Fx.Added[1][1])
			AssertTrue(Fx.Added[1][2] == Fx.Old, "the persistent submenu is attached again")
		}
	}
}
Test("agentinit: a full root rebuild reattaches the persistent IA submenu", _AII_Rebuild.Bind([], 1))
Test("agentinit: a later init outside staging adds nothing", _AII_Rebuild.Bind(false, 0))

_AII_BuildFailure() {
	State := _AII_Enabled(true)
	_AII_Run(State, false, false, false, _Body)
	_Body(Fx, Log) {
		global _LLM_Menu_InTray, _LLM_Menu_Loaded, _LLM_Menu_Handle
		Fx.Fail := true
		LLM_Menu_Init()
		AssertEqual(1, _AIA_CountLines(Log, "Inline IA submenu build failed, deferred population will recover: build-x."))
		AssertEqual(1, Fx.Added.Length, "the empty parent stays staged")
		AssertTrue(Fx.Added[1][2] == Fx.Old)
		AssertTrue(_LLM_Menu_Handle == Fx.Old)
		AssertEqual(LLM_Menu_TrayTitle(), Fx.Added[1][1])
		AssertEqual(0, _LLM_Menu_InTray ? 1 : 0)
		AssertEqual(0, Fx.Checked.Length)
		AssertEqual(1, _LLM_Menu_Loaded ? 1 : 0, "a failed build never fails the boot")
		AssertTrue(InStr(_AIH_Joined(Fx.Events), "activate;") > 0)
	}
}
Test("agentinit: a refused priority and a failed inline IA build keep the parent staged and the boot alive", _AII_BuildFailure)
