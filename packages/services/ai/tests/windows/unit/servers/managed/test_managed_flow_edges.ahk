; tests/unit/ai/servers/managed/test_managed_flow_edges.ahk

; ==============================================================================
; MODULE: Managed Ollama Flow Edges (Windows)
; DESCRIPTION:
; What a managed install captures at its start, what each poll logs, and what
; it asks of the server once it runs. The rigs are those of
; test_ollama_managed_install_steps.ahk and test_ollama_managed_window.ahk.
;
; ROOT CAUSE ENCODED:
; A poll that logs what did not happen, or an answer adopted after its source
; changed, sends the reader of a support log after a fault nobody had.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Construction =======
; ===============================
; ===============================

; Runs Body with SetTimer recorded instead of armed: Timers holds [callback, period].
_MFE_WithTimers(Body) {
	Timers := []
	_LTSO_With([[SetTimer, (Self, Fn := 0, Period := 250, *) => Timers.Push([Fn, Period])]], () => Body.Call(Timers))
}

_MFE_PortSource() {
	Menu := Map("backend", "ollama", "model", "m", "enabled", false, "api_entry_id", ""), Aux := {Generation: 5}
	Rig := _NBF_Rig()
	try {
		Rig.Port["read_source"] := (*) => _NBC_Source("off")
		Rig.Port["menu_intent"] := (*) => Menu, Rig.Port["aux_generation"] := (*) => Aux.Generation
		Flow := OllamaManagedBootstrap("", 7301, 0, 0, Rig.Port)
		AssertEqual(true, Flow._Current(), "a flow is current for the source it was built from")
		AssertFalse(Flow.MenuIntent == Menu, "the captured intent is a copy")
		Aux.Generation := 6
		AssertEqual(false, Flow._Current(), "the auxiliary generation is captured too")
		AssertEqual("withdrawn", Flow._Currency(), "and its change is a withdrawal, not a held file")
		Aux.Generation := 5, Flow.Runtime.Owned := true, Flow.Target := Map("origin", "o"), Flow.StartedTick := 1000
		Flow.Timer.Call()
		AssertEqual(1, Rig.Runtime.Observes, "its timer runs its poll")
	} finally Rig.Close()
}
Test("managed flow edges: a flow captures its source, menu and generation", _MFE_PortSource)

_MFE_Native(Path, Lines) {
	global _LLM_Menu
	_LLM_Menu := Map()
	_LTSO_With([[OllamaRuntime_HostArchitecture, (*) => "arm64"],
		[FileExist, (Self, Name, *) => InStr(Name, "proxy-relay") ? "" : "A"]], _Body)
	_Body() {
		Flow := OllamaManagedBootstrap("", 7401, 0, 0)
		try {
			AssertEqual("windows-arm64", Flow.Plan["AssetId"], "an ARM computer gets its own build")
			AssertFalse(Flow.Runtime.Options["proxy"].Has("ProxyRelayPath"), "a kit without the relay names none")
			_NFP_AssertMap(Map("backend", "", "model", "", "enabled", false, "api_entry_id", ""), Flow.MenuIntent, "an empty menu")
			AssertEqual(true, Flow._IntentMatches(Flow.MenuIntent, Map("enabled", false)), "read back as it was captured")
			AssertEqual(false, Flow.Runtime.Options["on_retired"].Call(Map("managed_root", "r", "root_identity", "i", "ticket", "t",
				"runtime_ticket", "u", "ready_file_identity", "f", "ready_image_sha256", "s")), "the runtime's end reaches the flow")
			AssertEqual(true, Flow.RuntimeRetiring)
			Flow.RuntimeRetiring := false, Flow.RuntimeRetired := true
			Flow.Cancelled := true
			Flow.Timer.Call()
			AssertEqual(0, Flow.Timer, "the timer runs the poll, which settles a canceled flow")
		} finally Flow.Cancel()
	}
}
_MFE_NativeCase() {
	_MFE_WithTimers((Timers) => _NBP_WithBoot(_MFE_Native))
}
Test("managed flow edges: a real construction on ARM, without a relay or a menu", _MFE_NativeCase)

_MFE_ReadyFollowsMenu(Path, Lines) {
	global _LLM_Menu
	Flow := OllamaManagedBootstrap("", 7401, 0, 0)
	try {
		Flow.Ready := true
		AssertEqual("current", Flow._Currency())
		_LLM_Menu["model"] := "another-model"
		AssertEqual("withdrawn", Flow._Currency(), "another model chosen in the menu")
	} finally Flow.Cancel()
}
_MFE_ReadyFollowsMenuCase() {
	_NBP_WithBoot(_MFE_ReadyFollowsMenu)
}
Test("managed flow edges: a ready runtime is withdrawn when the menu changes", _MFE_ReadyFollowsMenuCase)

_MFE_BoundedReads(Path, Lines) {
	Reads := Map()
	Text(Name) => FileRead(Name, "UTF-8")
	_LTSO_With([[FSReadUtf8ExactBounded, (Self, Name, Bound, *) => (Reads[RegExReplace(Name, "^.*\\")] := Bound, Text(Name))]], _Body)
	_Body() {
		Flow := OllamaManagedBootstrap("", 7401, 0, 0)
		Flow.Cancel()
	}
	AssertEqual(65536, Reads["ollama_release.json"], "the release catalogue is read within 64 KiB")
	AssertEqual(65536, Reads["defaults.json"], "so are the download limits")
}
_MFE_BoundedReadsCase() {
	_NBP_WithBoot(_MFE_BoundedReads)
}
Test("managed flow edges: its two catalogues are read within their bound", _MFE_BoundedReadsCase)

_MFE_Ticket() {
	Rig := _NBF_Rig()
	Fill(Self, Pointer, *) {
		loop 16
			NumPut("UChar", A_Index * 16 - 1, Pointer, A_Index - 1)
		return 0
	}
	try {
		_LTSO_With([[PLC_CreateGuid, Fill]], () => AssertEqual("0f1f2f3f4f5f6f7f8f9fafbfcfdfefff", Rig.Flow._Ticket(),
			"every byte of the identifier, in order"))
		_LTSO_With([[PLC_CreateGuid, (*) => 5]], () => AssertEqual("Managed acquisition cannot allocate its unique ticket.",
			_NFP_Caught(() => Rig.Flow._Ticket(), "a refused identifier").Message))
	} finally Rig.Close()
}
Test("managed flow edges: a ticket is the whole identifier Windows gave", _MFE_Ticket)





; =====================================
; =====================================
; ======= 2/ Source and Handoff =======
; =====================================
; =====================================

_MFE_Withdrawn() {
	Rig := _NBF_Rig()
	try {
		AssertEqual(true, Rig.Flow._Current())
		AssertEqual(0, Rig.Logged("config.toml held by a save", "WARNING"), "a readable source is not a held one")
		Rig.Flow.DefineProp("_Currency", {Call: (*) => "busy"})
		AssertEqual(false, Rig.Flow._Current())
		AssertEqual(1, Rig.Logged("config.toml held by a save", "WARNING"))
	} finally Rig.Close()
}
Test("managed flow edges: only a held config.toml is told as held", _MFE_Withdrawn)

_MFE_HandoffRefused(Rig) {
	Flow := Rig.Flow, Off := _NBC_Source("off"), On := _NBC_Source("on")
	Rig.CurrentValue := false
	AssertEqual(0, Flow.PrepareEnableHandoff(Off, On), "a withdrawn flow hands nothing off")
	Rig.CurrentValue := true
	Source := Flow.Source, Flow.DeleteProp("Source")
	Flow.DefineProp("_Current", {Call: (*) => true})
	AssertEqual(0, Flow.PrepareEnableHandoff(Off, On), "nor does one that never read its settings")
	Flow.DeleteProp("_Current"), Flow.Source := Source
	AssertEqual(false, Flow.FinishEnableHandoff(0), "no handoff, nothing to finish")
	Token := Flow.PrepareEnableHandoff(Off, On)
	AssertTrue(Token is Map)
	Rig.Text := "on", Rig.Menu["enabled"] := true, Rig.CurrentValue := false
	AssertEqual(false, Flow.FinishEnableHandoff(Token), "a flow withdrawn meanwhile finishes nothing")
	AssertTrue(Flow.EnableHandoff == Token)
	Rig.CurrentValue := true
	AssertEqual(true, Flow.FinishEnableHandoff(Token))
}
Test("managed flow edges: a handoff needs the current flow at both ends", _NBC_WithSource.Bind(_MFE_HandoffRefused))

_MFE_HandoffNative(Rig, Native) {
	; The production flow reads the settings file and the menu themselves.
	global _LLM_Menu
	Flow := Rig.Flow
	Flow.Ready := true
	Before := _LLM_Menu_EnableReadSource()
	AssertTrue(FSWrite(Native.Path, "[llm]`nenabled = true`n"))
	Expected := _LLM_Menu_EnableReadSource()
	Token := Flow.PrepareEnableHandoff(Before, Expected)
	AssertTrue(Token is Map)
	_LLM_Menu["enabled"] := true
	AssertEqual(true, Flow.FinishEnableHandoff(Token), "the written settings and the new menu are read")
	AssertEqual(true, Flow.MenuIntent["enabled"])
}
Test("managed flow edges: a production handoff reads the real settings", _NBW_With.Bind(_MFE_HandoffNative))

_MFE_Probe(Rig) {
	Rig.MakeReady()
	Flow := Rig.Flow, Flow.AuxPrefix := "mfe_managed_"
	Origin := Flow.Target["origin"], Foreign := "http://127.0.0.1:9"
	Owner := LLM_AuxBegin(Flow.AuxPrefix . "version", Map("backend", "ollama", "endpoint", Origin))
	try {
		AssertEqual(true, Flow.OwnsProbe(Owner, Origin))
		Owner["endpoint"] := Foreign
		AssertEqual(false, Flow.OwnsProbe(Owner, Origin), "a probe sent elsewhere")
		AssertEqual(false, Flow.OwnsProbe(Owner, Foreign), "to a server the flow did not start")
	} finally LLM_AuxFinish(Owner)
}
Test("managed flow edges: a probe is its own at its own address alone", _NBF_With.Bind(_MFE_Probe))

_MFE_RecordGaps() {
	for Name in ["accepted", "ready", "cancelled", "terminal", "target"] {
		Rig := _NBF_Rig()
		try {
			Rig.Launch()
			Rig.Runtime.Record["ready"] := true
			AssertTrue(Rig.Flow.RuntimeIdentityReady())
			AssertEqual(false, Rig.Flow._RuntimeReadyRecord(0), "no server, no record")
			AssertTrue(Rig.Flow._RuntimeReadyRecord(Rig.Flow.Target) == Rig.Runtime.Record)
			Foreign := Rig.Flow.Target.Clone(), Foreign["ticket"] := "other"
			AssertEqual(false, Rig.Flow._RuntimeReadyRecord(Foreign), "another server's")
			Rig.Runtime.Record.Delete(Name)
			AssertEqual(false, Rig.Flow._RuntimeReadyRecord(Rig.Flow.Target), "without " . Name)
			AssertEqual(false, Rig.Flow.RuntimeIdentityReady(), "a record without " . Name)
		} finally Rig.Close()
	}
}
Test("managed flow edges: a record without one of its fields is not ready", _MFE_RecordGaps)





; ====================================
; ====================================
; ======= 3/ Polls and Answers =======
; ====================================
; ====================================

_MFE_TickLogs(Rig) {
	global _LLM_Deps_State, _LLM_Deps_Checking
	Rig.Launch()
	Rig.Flow._Tick()
	AssertEqual(0, Rig.Logged("config.toml is readable again", "SUCCESS"), "nothing was held, nothing is readable again")
	Rig.Now := 1000 + 9000
	Rig.Flow._Tick()
	AssertEqual(1, Rig.Logged("Managed bootstrap failed at bootstrap_timeout;", "ERROR"))
	AssertEqual(0, Rig.Logged("config.toml stayed held", "ERROR"), "a slow install is not blamed on a save")
	AssertEqual("failed", _LLM_Deps_State)
	Rig.Flow._Tick()
	AssertEqual("failed", _LLM_Deps_State, "a later poll leaves the failure to be read")
}
Test("managed flow edges: a poll logs no save that was not held", _NBF_With.Bind(_MFE_TickLogs))

_MFE_TickEnded() {
	global _LLM_Deps_State, _LLM_Deps_Checking
	; While _Fail still tells the failure, the poll waits (failure-poll-race).
	for Name in ["Cancelled", "Failed"] {
		Rig := _NBF_Rig()
		try {
			Rig.Launch()
			Rig.Flow.%Name% := true, _LLM_Deps_State := "checking"
			Rig.Flow._Tick()
			AssertTrue(Rig.Flow.Cancelled, Name)
			AssertEqual(1, Rig.Runtime.Stops, Name . ": its runtime is stopped")
			AssertEqual("checking", _LLM_Deps_State, Name . ": an ended flow is not a declined one")
			AssertEqual(true, _LLM_Deps_Checking)
		} finally Rig.Close()
	}
	; A menu pull whose runtime is withdrawn ends the flow at the next poll.
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		AssertEqual(true, Rig.Flow.PullModel("qwen3:0.6b"))
		Rig.CurrentValue := false, _LLM_Deps_State := "checking"
		Rig.Flow._Tick()
		AssertTrue(Rig.Flow.Cancelled)
		AssertEqual("checking", _LLM_Deps_State, "it is canceled, not declined")
	} finally Rig.Close()
}
Test("managed flow edges: a poll of an ended flow only settles it", _MFE_TickEnded)

; Ends the flow as another thread would, during its last check of the record.
_MFE_EndDuringCheck(Real, Name, Flow, Target) {
	Record := Real(Flow, Target)
	Flow.%Name% := true
	return Record
}

_MFE_ReadyOvertaken() {
	for Name in ["Cancelled", "Failed"] {
		Rig := _NBF_Rig()
		try {
			Rig.Launch()
			Flow := Rig.Flow, Real := OllamaManagedBootstrap.Prototype.GetOwnPropDesc("_RuntimeReadyRecord").Call
			Flow.DefineProp("_RuntimeReadyRecord", {Call: _MFE_EndDuringCheck.Bind(Real, Name)})
			AssertEqual(false, Rig.Answer(), Name)
			AssertEqual(false, Flow.ServerReady, Name . " during the last check: the server is not taken")
			AssertEqual(0, Rig.Versions.Length)
		} finally Rig.Close()
	}
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		Rig.Runtime.Record["ready"] := true
		Rig.Runtime.Starts[1]["ready"].Call(Rig.Runtime.Starts[1]["target"].Clone(), Map("ready_file_identity", "f"))
		AssertEqual(1, Rig.Versions.Length)
		AssertEqual(0, Rig.Logged("sign-in relay:", "INFO"), "a receipt that names no relay state logs none")
	} finally Rig.Close()
}
Test("managed flow edges: a server that answers an ended flow is not taken", _MFE_ReadyOvertaken)

_MFE_ProbeIdentity(Rig, Native) {
	Flow := Rig.Flow, Begun := [], Asked := []
	Flow.Runtime.Owned := true, Flow.Ready := true, Flow.Model := "qwen3:0.6b"
	Flow.Target := Map("origin", "http://127.0.0.1:23456")
	Flow.DefineProp("_RuntimeReadyRecord", {Call: (*) => Map("ready_image_sha256", "s")})
	Begin(Self, Kind, Values*) {
		Begun.Push([Kind, Values[1]])
		return Map("fixture", Begun.Length)
	}
	_LTSO_With([[LLM_AuxBegin, Begin], [LLM_OllamaIsRunning_Async, (Self, Values*) => (Asked.Push(Values), "running")],
		[LLM_OllamaListModels_Async, (Self, Values*) => (Asked.Push(Values), "models")]], _Body)
	_Body() {
		AssertEqual("running", Flow._ServerReady(Flow.Target, Map("ready_file_identity", "f")))
		AssertEqual("models", Flow._Models())
		Operation := Map("tag", "another:1b", "failed", false, "started_tick", 0, "deadline_ms", 0x7FFFFFFFFFFF)
		Flow.MenuPull := Operation
		AssertEqual("models", Flow._MenuPulled(Operation, 0))
	}
	Kinds := ["nbw_managed_version", "nbw_managed_models", "nbw_managed_models"], Models := ["", "qwen3:0.6b", "another:1b"]
	AssertEqual(3, Begun.Length)
	for Index, Row in Begun {
		AssertEqual(Kinds[Index], Row[1], "probe " . Index)
		Expected := Map("backend", "ollama", "endpoint", "http://127.0.0.1:23456")
		if Models[Index] != ""
			Expected["identity"] := Models[Index]
		_NFP_AssertMap(Expected, Row[2], "probe " . Index)
		AssertEqual(Index, Asked[Index][2]["fixture"], "each question carries its own probe")
		AssertEqual(true, Asked[Index][3])
	}
	Flow.MenuPull := 0
}
Test("managed flow edges: each question names the server and the model it asks about", _NBW_With.Bind(_MFE_ProbeIdentity))

_MFE_ModelsWithdrawn() {
	Rig := _NBF_Rig("qwen3:0.6b")
	try {
		Rig.Launch(), Rig.Answer(), Rig.Version()
		Rig.CurrentValue := false
		Rig.Models[1].Call(0)
		AssertTrue(Rig.Flow.Cancelled)
		AssertEqual(0, Rig.Logged("Managed bootstrap failed", "ERROR"), "a withdrawn flow has no list to judge")
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.Launch(), Rig.Answer()
		Rig.CurrentValue := false
		Rig.Flow._Complete()
		AssertTrue(Rig.Flow.Cancelled)
		AssertEqual(false, Rig.Flow.Ready), AssertEqual(0, Rig.Ready, "a withdrawn flow is never told ready")
		AssertEqual("inspect", Rig.Actions())
	} finally Rig.Close()
}
Test("managed flow edges: a withdrawn flow judges no answer", _MFE_ModelsWithdrawn)

_MFE_CompleteEdges() {
	Rig := _NBF_Rig()
	try {
		Rig.Launch(), Rig.Answer()
		Rig.Flow.Timer := 0
		AssertEqual(false, Rig.Flow._Complete(), "a runtime nobody can poll is not ready to use")
		AssertEqual(0, Rig.Ready)
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.Launch(), Rig.Answer()
		Rig.Flow.OnReady := 0
		AssertEqual(true, Rig.Flow._Complete(), "a flow may have nobody to tell")
	} finally Rig.Close()
}
Test("managed flow edges: a completion needs its poll and no listener", _MFE_CompleteEdges)

_MFE_CompleteSilently(Rig, Native) {
	Rig.Flow.DefineProp("_RetireEarlierVersions", {Call: (*) => 0})
	AssertEqual(true, Rig.Flow._Complete())
	SetTimer(Rig.Flow.Timer, 0)
	AssertEqual("", Native.Shown(), "a flow that opened no window closes none")
}
Test("managed flow edges: a completion without a window shows nothing", _NBW_With.Bind(_MFE_CompleteSilently))

_MFE_RetirementReceipt() {
	Rig := _NBF_Rig()
	try {
		Rig.MakeReady()
		Rig.Leaves := ["old"], Rig.Flow.LastReceipt := Map("ok", true, "removed", ["x"]), Rig.Flow.CleanupRunning := true
		AssertEqual(true, Rig.Flow._RetireEarlierVersions())
		AssertEqual(false, Rig.Files.Last()["done"].Call(Map("exit", 0)), "an ending without a receipt borrows no older one")
		AssertEqual(1, Rig.Logged("kept after removing 0; the next start retries: no receipt.", "ERROR"))
		Rig.Flow.Cancel()
		AssertEqual(1, Rig.Files.Cancels, "a removal can be interrupted, unlike a cleanup")
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.Leaves := ["old"]
		Rig.MakeReady()
		AssertEqual(false, Rig.Finish(Map("removed", ["a"])), "a receipt that says nothing of its success")
	} finally Rig.Close()
	Rig := _NBF_Rig()
	try {
		Rig.Reach("download")
		AssertEqual(0, Rig.Flow.LastReceipt, "each step starts without the receipt of the one before")
	} finally Rig.Close()
}
Test("managed flow edges: no step borrows the receipt of another", _MFE_RetirementReceipt)

_MFE_ExitReplaced(Rig) {
	Rig.MakeReady()
	Target := Rig.Flow.Target.Clone()
	Rig.Port["current"] := (*) => (Rig.Flow.Target := Rig.Flow.Target.Clone(), true)
	AssertEqual(false, Rig.Runtime.Starts[1]["exit"].Call(0, Target))
	AssertEqual(0, Rig.Failures.Length), AssertFalse(Rig.Flow.Failed, "the exit of a server replaced meanwhile fails nothing")
}
Test("managed flow edges: the exit of a replaced server is ignored", _NBF_With.Bind(_MFE_ExitReplaced))
