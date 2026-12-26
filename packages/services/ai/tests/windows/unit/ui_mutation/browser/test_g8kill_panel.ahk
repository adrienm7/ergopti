; tests/unit/ai/ui_mutation/browser/test_g8kill_panel.ahk

; ==============================================================================
; MODULE: Local Server Panel Refusal And Claim Tests
; DESCRIPTION:
; Boot state, option refusals, the refusal paths of a view and of the prompts,
; currency changes that land between a check and its claim, and the report.
; ==============================================================================

#Requires AutoHotkey v2.0




; Read at include time, before any test replaces it.
global _G8K_BootInitBusy := _LLM_LocalServerPanelInitBusy





; ===============================
; ===============================
; ======= 1/ Construction =======
; ===============================
; ===============================

_G8K_BootInit(World) {
	global _LLM_LocalServerPanel, _LLM_LocalServerPanelInitBusy, _G8K_BootInitBusy
	_LLM_LocalServerPanel := 0
	_LLM_LocalServerPanelInitBusy := _G8K_BootInitBusy
	AssertTrue(LLM_Menu_LocalServersInit(false), "the first initialization after a boot succeeds")
	AssertTrue(_LLM_LocalServerPanel is LLM_LocalServerPanel)
}
Test("g8kill panel: the boot state admits the first initialization", _PNL_With.Bind(_G8K_BootInit))

_G8K_PortRefusalOrigin(World) {
	Options := World.PanelOptions.Clone()
	Options["format"] := 5
	Failure := 0
	try LLM_LocalServerPanel(Options)
	catch as Err
		Failure := Err
	AssertTrue(Failure is TypeError)
	AssertEqual("LLM_LocalServerPanel.Prototype.__New", Failure.What, "the refusal names the constructor")
}
Test("g8kill panel: a refused port is raised by the constructor itself", _PNL_With.Bind(_G8K_PortRefusalOrigin))

_G8K_InjectedScan(World) {
	Seen := {spawned: 0, done: 0}
	Spawn := (*) => (Seen.spawned += 1, {start: (*) => false, terminate: (*) => true})
	Options := World.PanelOptions.Clone()
	Options.Delete("native_owner")
	Options["port_scan"] := LocalServerPortScan(Map("spawn", Spawn))
	Panel := LLM_LocalServerPanel(Options)
	Panel.Native.Options["scan_ports"].Call([], (*) => Seen.done += 1)
	AssertEqual(1, Seen.spawned, "the sweep scans through the injected scan owner")
	AssertEqual(1, Seen.done, "and the scan settles its observer")
}
Test("g8kill panel: the injected port scan is the one the sweep runs", _PNL_With.Bind(_G8K_InjectedScan))





; ==========================================
; ==========================================
; ======= 2/ View And Label Refusals =======
; ==========================================
; ==========================================

_G8K_RefusedProjection(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	World.Native.Projection := false
	World.ClearLogs()
	AssertTrue(Panel._PrepareRows(Record) is Array)
	AssertEqual("", World.Logged("owner reported"), "a refused capture is no failure to report")
	AssertFalse(Panel.View is Map)
}
Test("g8kill panel: a refused view capture is quiet", _PNL_With.Bind(_G8K_RefusedProjection))

_G8K_SupersededDuringCapture(World) {
	Panel := World.Panel
	Panel._QueuePreparation()
	Record := Panel.Preparation
	World.Native.OnView := () => Panel.Generation += 1
	World.ClearLogs()
	World.Formats := []
	Panel._PrepareRows(Record)
	AssertEqual(0, World.Formats.Length, "a superseded preparation renders nothing")
	AssertEqual(0, World.Source.CurrentCalls)
	AssertFalse(Panel.View is Map)
	AssertEqual("", World.Logged("owner reported"))
}
Test("g8kill panel: a preparation superseded during its capture stops there", _PNL_With.Bind(_G8K_SupersededDuringCapture))

_G8K_SweepingWithoutDetection(World) {
	Rows := World.Panel._Render(World.Snapshot(Map("detected", [], "results", Map(), "sweeping", true)), true, 0)
	Found := false
	for Row in Rows
		if Row.Get("label", "") == "menu.llm.local_servers.searching|Beta, Alpha"
			Found := true
	AssertTrue(Found, "a running sweep with nothing detected names the searched servers")
}
Test("g8kill panel: a running sweep says what it searches", _PNL_With.Bind(_G8K_SweepingWithoutDetection))

_G8K_AssertLabelRefused(World, Kind) {
	World.Formats := []
	AssertEqual("Fallback", World.Panel.BackendLabel("Fallback"), Kind)
	AssertEqual(0, World.Formats.Length, "no rows are rendered for a changed " . Kind)
}

_G8K_LabelEarlyRefusals(World) {
	global _LLM_Menu_ApiPrivateAuthorityGeneration
	Panel := World.Panel
	Snapshot := World.Snapshot()
	Panel.LastSnapshot := Snapshot
	Panel.BackendLabel("Fallback")
	AssertTrue(World.Formats.Length > 0, "a current snapshot is rendered")
	World.MenuState["backend"] := "ollama"
	_G8K_AssertLabelRefused(World, "backend")
	World.MenuState["backend"] := "api"
	_LLM_Menu_ApiPrivateAuthorityGeneration := 8
	_G8K_AssertLabelRefused(World, "authority")
	_LLM_Menu_ApiPrivateAuthorityGeneration := 7
	Snapshot["menu_owner"] := Map()
	_G8K_AssertLabelRefused(World, "menu owner")
	Snapshot["menu_owner"] := World.MenuState
	World.MenuState["api_entry_id"] := "entry-2"
	_G8K_AssertLabelRefused(World, "entry")
}
Test("g8kill panel: a stale backend title is refused before any row is built", _PNL_With.Bind(_G8K_LabelEarlyRefusals))





; ==========================
; ==========================
; ======= 3/ Actions =======
; ==========================
; ==========================

_G8K_StaleAddress(World) {
	Owner := World.Owner()
	World.Panel.Generation += 1
	Targets := []
	World.Native.OnTarget := () => Targets.Push(1)
	AssertFalse(World.Panel._Address(Owner, "alpha"))
	AssertEqual(0, Targets.Length, "a stale row reads no configured address")
}
Test("g8kill panel: a stale address row reads nothing", _PNL_With.Bind(_G8K_StaleAddress))

/** Replaces the view right after the currency check, before the write claims it. */
_G8K_ViewReplacedBeforeClaim(Replacement, World) {
	Panel := World.Panel
	Owner := World.Owner()
	Armed := [true]
	Read(*) {
		if Armed.Length {
			Armed.Pop()
			Panel.View := Replacement is Map ? Replacement.Clone() : Replacement
		}
		return 55
	}
	World.Native.Controller.DefineProp("Generation", {Get: Read})
	Result := Panel._Apply(Owner, "alpha", Map("model", "m"), "m")
	AssertEqual(false, Result, "a view replaced before the claim is not written")
	AssertEqual(0, World.Native.Applied.Length)
	AssertEqual(false, Panel.Writing)
}
Test("g8kill panel: a newer view published before the claim refuses the write",
	_PNL_With.Bind(_G8K_ViewReplacedBeforeClaim.Bind(Map())))
Test("g8kill panel: a view retired before the claim refuses the write",
	_PNL_With.Bind(_G8K_ViewReplacedBeforeClaim.Bind(0)))

_G8K_RetireViewClaim(World) {
	Panel := World.Panel
	Owner := World.Owner()
	State := {value: Panel.Generation, writes: []}
	Write(This, Value) {
		State.writes.Push(A_IsCritical)
		State.value := Value
	}
	Panel.DefineProp("Generation", {Get: (*) => State.value, Set: Write})
	AssertTrue(Panel._Apply(Owner, "alpha", Map("model", "m"), "m"))
	AssertEqual(1, State.writes.Length)
	AssertTrue(State.writes[1] != 0, "the written view retires in one uninterruptible step")
}
Test("g8kill panel: a saved write retires its view under Critical", _PNL_With.Bind(_G8K_RetireViewClaim))

_G8K_ReportSweep(World, Supersede) {
	Panel := World.Panel
	World.Native.Receipts["alpha"] := {name: "receipt"}
	World.Native.ResultOf["alpha"] := _PNL_Verdict()
	Reads := {count: 0}
	Closed(*) {
		Reads.count += 1
		; The second currency check passes; the change lands before the claim.
		if Supersede && Reads.count == 2
			Panel.Generation += 1
		return false
	}
	World.Native.DefineProp("Closed", {Get: Closed})
	return Panel._ReportSweep("alpha", true)
}

_G8K_ReportSuperseded(World) {
	AssertEqual(false, _G8K_ReportSweep(World, true))
	AssertEqual(0, World.Notices.Length, "a report superseded before its claim is not shown")
}
Test("g8kill panel: a report superseded before its claim is dropped", _PNL_With.Bind(_G8K_ReportSuperseded))

_G8K_ReportCurrent(World) {
	AssertEqual(true, _G8K_ReportSweep(World, false))
	AssertEqual(1, World.Notices.Length)
}
Test("g8kill panel: a current report is shown once", _PNL_With.Bind(_G8K_ReportCurrent))

_G8K_ReportLevel(Status, Level, World) {
	Panel := World.Panel
	Panel.Options.Delete("notify")
	World.Native.Receipts["alpha"] := {name: "receipt"}
	World.Native.ResultOf["alpha"] := _PNL_Verdict(Status)
	Sent := []
	Scope := BrowserMutScope()
	Scope.Stub(NotifierSend, (Body, Options) => Sent.Push(Options))
	try AssertEqual(true, Panel._ReportSweep("alpha", true))
	finally Scope.Restore()
	AssertEqual(1, Sent.Length)
	AssertEqual(Level, Sent[1]["level"])
}
Test("g8kill panel: a found server reports at info level", _PNL_With.Bind(_G8K_ReportLevel.Bind("up", "info")))
Test("g8kill panel: a missing server reports at warning level", _PNL_With.Bind(_G8K_ReportLevel.Bind("down", "warning")))
