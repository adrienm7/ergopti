; tests/unit/ai/servers/test_local_server_view_contract.ahk

; ==============================================================================
; MODULE: Local Server View Contract Tests
; DESCRIPTION:
; Checks what the menu and the settings pages read from LocalServersOwner: the
; rows and their reasons, the accepted results, the receipts a row is captured
; with, and that each of them dies with the source, address, models or view it
; was read from. Every port can change the owner between two steps.
; The scripted ports load from test_local_server_sweep_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Single Receipts =======
; ==================================
; ==================================

_LSVC_Capture(World) {
	AssertEqual(false, World.Native.Capture("ghost"))
	Receipt := World.Call("Capture", "alpha")
	AssertTrue(IsObject(Receipt))
	AssertEqual(true, World.Call("IsCurrent", Receipt))
	AssertEqual(false, World.Native.IsCurrent(Receipt, "m1"), "a row captured before a sweep has no model")
	AssertEqual(false, World.Native.IsCurrent({}), "a receipt cannot be made up")
	AssertEqual(false, World.Native.IsCurrent(0))
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	AssertEqual(true, World.Native.IsCurrent(Receipt, "m1"))
	AssertEqual(true, World.Native.IsCurrent(Receipt, "m2"))
	AssertEqual(false, World.Native.IsCurrent(Receipt, "m3"))
	; An object at a recycled address does not inherit the row.
	Other := {}
	World.Native.Views[ObjPtr(Other)] := World.Native.Views[ObjPtr(Receipt)]
	AssertEqual(false, World.Native.IsCurrent(Other))
	World.Native.BeginView()
	AssertEqual(false, World.Native.IsCurrent(Receipt), "a new menu retires the rows of the last one")
	Receipt := World.Native.Capture("alpha")
	World.Servers.Delete("alpha")
	AssertEqual(false, World.Native.IsCurrent(Receipt), "a row without its server is not current")
}
Test("local server view contract: a captured row knows its models", _LSWC_With.Bind(_LSVC_Capture))

_LSVC_CaptureRefused(Swept, Port, Nth, Value, World) {
	World.Entries["alpha"] := _LSWC_Entry()
	if Swept
		World.Sweep()
	World.Answer(Port, Nth, Value)
	AssertEqual(false, World.Native.Capture("alpha"))
	AssertEqual(0, World.Native.Views.Count)
	if Port == "admit" && Nth == 1
		AssertEqual(0, World.Count("capture"), "a refused owner reads no source")
	AssertTrue(IsObject(World.Native.Capture("alpha")))
}
for Row in [[false, "admit", 1, false], [false, "capture", 1, 0], [false, "admit", 2, false], [false, "source", 1, false],
	[true, "admit", 4, false], [true, "source", 3, false], [true, "source", 4, false], [true, "entry", 1, _LSWC_Entry("Token", "other")]]
	Test("local server view contract: a row " . (Row[1] ? "with results" : "without results") . " is not captured when " . Row[2] . " " . Row[3] . " refuses",
		_LSWC_With.Bind(_LSVC_CaptureRefused.Bind(Row*)))

_LSVC_CaptureChanged(Kind, World) {
	World.ArmChange("source", 1, Kind)
	AssertEqual(false, World.Native.Capture("alpha"))
	AssertEqual(0, World.Native.Views.Count)
}
for Kind in ["closed", "view", "configuration", "models"]
	Test("local server view contract: a " . Kind . " change during a capture refuses it", _LSWC_With.Bind(_LSVC_CaptureChanged.Bind(Kind)))

; A row dies with any field of the entry it was captured from.
_LSVC_CurrentTarget(Changes, World) {
	World.Entries["alpha"] := _LSWC_Entry("Provider", "openai")
	Receipt := World.Native.Capture("alpha")
	AssertEqual(true, World.Native.IsCurrent(Receipt))
	World.Entries["alpha"].Set(Changes*)
	AssertEqual(false, World.Native.IsCurrent(Receipt))
}
for Changes in [["Id", "entry-2"], ["Provider", "openai_compat"], ["BaseUrl", "http://localhost:9001/v1"], ["Token", "K"]]
	Test("local server view contract: a row does not survive a new " . Changes[1], _LSWC_With.Bind(_LSVC_CurrentTarget.Bind(Changes)))

_LSVC_CurrentRefused(Model, Port, Nth, Value, World) {
	World.Entries["alpha"] := _LSWC_Entry()
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	World.Answer(Port, Nth, Value)
	AssertEqual(false, World.Native.IsCurrent(Receipt, Model))
	AssertEqual(true, World.Native.IsCurrent(Receipt, Model))
}
for Row in [["", "admit", 1, false], ["", "source", 1, false], ["", "entry", 1, 0], ["", "admit", 2, false], ["", "source", 2, false],
	["m1", "source", 2, false], ["m1", "source", 4, false], ["m1", "source", 5, false]]
	Test("local server view contract: a row " . (Row[1] == "" ? "" : "model ") . "is not current when " . Row[2] . " " . Row[3] . " refuses",
		_LSWC_With.Bind(_LSVC_CurrentRefused.Bind(Row*)))

; Changed before the check: the owner stops at its own state, before more reads.
_LSVC_CurrentLost(Kind, World) {
	Receipt := World.Native.Capture("alpha")
	World.Calls := Map()
	if Kind == "row"
		World.Arm("source", 1, () => World.Native.Views := Map())
	else
		World.ArmChange("source", 1, Kind)
	AssertEqual(false, World.Native.IsCurrent(Receipt))
	AssertEqual(1, World.Count("admit"), "a lost row is not checked further")
	AssertEqual(1, World.Count("source"))
}
for Kind in ["view", "configuration", "models", "closed", "row"]
	Test("local server view contract: a row lost to a " . Kind . " change is refused at once", _LSWC_With.Bind(_LSVC_CurrentLost.Bind(Kind)))

_LSVC_CurrentChanged(Kind, World) {
	Receipt := World.Native.Capture("alpha")
	switch Kind {
		case "row": World.Arm("source", 2, () => World.Native.Views := Map())
		case "copied row": World.Arm("source", 2, () => World.Native.Views[ObjPtr(Receipt)] := World.Native.Views[ObjPtr(Receipt)].Clone())
		default: World.ArmChange("source", 2, Kind)
	}
	AssertEqual(false, World.Native.IsCurrent(Receipt) ? true : false)
}
for Kind in ["view", "configuration", "models", "closed", "row", "copied row"]
	Test("local server view contract: a " . Kind . " change at the last check refuses a row", _LSWC_With.Bind(_LSVC_CurrentChanged.Bind(Kind)))

; The accepted result no longer lists the model as the row captured it.
_LSVC_AlterResult(World, Kind) {
	Results := World.Native.Cache["results"]
	switch Kind {
		case "absent": Results.Delete("alpha")
		case "status": Results["alpha"]["status"] := "down"
		case "address": Results["alpha"]["base_url"] := "http://127.0.0.1:1/v1"
		case "longer": Results["alpha"]["models"].Push("m3")
		case "reordered": Results["alpha"]["models"] := ["m1", "m0"]
	}
}

_LSVC_CurrentModels(Kind, World) {
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	_LSVC_AlterResult(World, Kind)
	AssertEqual(false, World.Native.IsCurrent(Receipt, "m1"))
	AssertEqual(true, World.Native.IsCurrent(Receipt), "the row itself needs no model")
}
for Kind in ["absent", "status", "address", "longer", "reordered"]
	Test("local server view contract: a model row refuses an " . Kind . " result", _LSWC_With.Bind(_LSVC_CurrentModels.Bind(Kind)))





; ==============================
; ==============================
; ======= 2/ Whole Views =======
; ==============================
; ==============================

_LSVC_CaptureView(World) {
	Err := _LSWC_Refusal(ObjBindMethod(World.Native, "CaptureView", {Generation: 1}))
	AssertEqual("TypeError", Type(Err))
	AssertContains(Err.Message, "requires the native batch entry owner")
	World.Native.Options["entries_bound"] := ObjBindMethod(World, "Batch")
	World.Entries["alpha"] := _LSWC_Entry()
	Source := {Generation: 1}
	; Nothing is known yet: the caller is told to search.
	Older := World.Native.Capture("alpha")
	View := World.Call("CaptureView", Source)
	AssertEqual(true, View["stale"])
	AssertEqual(2, View["order"].Length)
	AssertEqual("alpha", View["order"][1])
	AssertTrue(View["servers"] == World.Servers)
	AssertFalse(View.Has("receipts"), "a stale view gives no action")
	AssertEqual(true, World.Native.IsCurrent(Older), "and retires no row")
	; A running search shows an empty view.
	World.Native.Rescan()
	View := World.Native.CaptureView(Source)
	AssertEqual(false, View["stale"])
	AssertEqual(true, View["sweeping"])
	AssertEqual(0, View["results"].Count)
	AssertEqual(0, View["detected"].Length)
	AssertEqual(0, View["cache"])
	AssertEqual(false, World.Native.IsCurrent(Older), "a new view retires the older rows")
	AssertEqual(true, World.Native.IsCurrent(View["receipts"]["alpha"]))
	AssertEqual(false, World.Native.IsCurrent(View["receipts"]["alpha"], "m1"))
	World.Native.Cancel()
	World.Sweep()
	View := World.Native.CaptureView(Source)
	AssertEqual(false, View["stale"])
	AssertEqual(false, View["sweeping"])
	AssertEqual("alpha", View["order"][1])
	AssertEqual("beta", View["order"][2])
	AssertTrue(View["servers"] == World.Servers)
	AssertTrue(View["source"] == Source)
	AssertEqual("k", View["entries"]["entries"]["alpha"]["Token"])
	AssertEqual("m2", View["results"]["alpha"]["models"][2])
	AssertEqual("needs_key", View["results"]["beta"]["status"])
	AssertEqual(2, View["detected"].Length)
	AssertEqual("alpha", View["detected"][1])
	AssertEqual("beta", View["detected"][2])
	Native := World.Native
	AssertEqual(Native.ViewGeneration, View["view"])
	AssertEqual(Native.ConfigurationGeneration, View["configuration"])
	AssertEqual(Native.ModelGeneration, View["models"])
	AssertEqual(Native.RescanGeneration, View["rescan"])
	AssertEqual(Native.Controller.Generation, View["controller"])
	AssertTrue(View["cache"] == Native.Cache)
	AssertEqual(true, Native.IsCurrent(View["receipts"]["alpha"], "m2"))
	AssertEqual(true, Native.IsCurrent(View["receipts"]["beta"]))
	View["results"]["alpha"]["models"].Push("x"), View["order"].Push("x")
	AssertEqual(2, Native.Result("alpha")["models"].Length, "a view is a copy")
	AssertEqual(2, Native.Order.Length)
	World.Transport.Probes := []
	World.Native.Rescan()
	World.Transport.Answer(1, 0), World.Transport.Answer(2, 0)
	AssertEqual(0, World.Native.CaptureView(Source)["detected"].Length, "a silent server is not detected")
}
Test("local server view contract: a whole view carries the results and one receipt per row", _LSWC_With.Bind(_LSVC_CaptureView))

_LSVC_ViewWorld(World) {
	World.Native.Options["entries_bound"] := ObjBindMethod(World, "Batch")
	World.Entries["alpha"] := _LSWC_Entry()
	World.Sweep()
	return {Generation: World.Generation}
}

_LSVC_ViewAge(World) {
	Source := _LSVC_ViewWorld(World)
	World.Now := 1000
	AssertEqual(true, World.Native.CaptureView(Source)["stale"], "old results are due")
	Suspend(true)
	AssertEqual(false, World.Native.CaptureView(Source)["stale"], "a paused view does not age")
	World.Native.Cache["generation"] -= 1
	AssertEqual(true, World.Native.CaptureView(Source)["stale"], "even paused, another sweep's results are due")
	World.Native.Cache["generation"] += 1
	AssertEqual(false, World.Native.CaptureView(Source)["stale"])
	World.Change("configuration")
	AssertEqual(true, World.Native.CaptureView(Source)["stale"])
	Suspend(false)
	World.Now := 0
	World.Native.ConfigurationGeneration -= 1
	AssertEqual(false, World.Native.CaptureView(Source)["stale"])
	World.Entries["alpha"]["Token"] := "other"
	AssertEqual(true, World.Native.CaptureView(Source)["stale"], "results found with another key are due")
	World.Entries["alpha"]["Token"] := "k"
	World.Answer("batch", 2, 0)
	AssertEqual(true, World.Native.CaptureView(Source)["stale"], "so are results whose source is gone")
}
Test("local server view contract: a view is due for a search only for a reason", _LSWC_With.Bind(_LSVC_ViewAge))

_LSVC_ViewRefused(Port, Nth, Value, World) {
	Source := _LSVC_ViewWorld(World)
	Receipt := World.Native.Capture("alpha")
	World.Calls := Map()
	World.Answer(Port, Nth, Value)
	AssertEqual(false, World.Native.CaptureView(Source))
	if Port == "admit" && Nth == 1
		AssertEqual(0, World.Count("batch"), "a refused owner reads no entry")
	AssertEqual(true, World.Native.IsCurrent(Receipt), "a refused view retires no row")
}
for Row in [["admit", 1, false], ["batch", 1, 0], ["batch", 1, Map()], ["batch", 1, Map("source", {}, "entries", Map("alpha", 0, "beta", 0))],
	["admit", 2, false], ["source", 1, false], ["source", 2, false]]
	Test("local server view contract: a view is refused when " . Row[1] . " " . Row[2] . " answers " . Type(Row[3]) . " " . (Row[3] is Map ? Row[3].Count : Row[3]),
		_LSWC_With.Bind(_LSVC_ViewRefused.Bind(Row*)))

_LSVC_ViewChanged(Kind, World) {
	Source := _LSVC_ViewWorld(World)
	Views := World.Native.Views
	if Kind == "address"
		World.Arm("source", 2, () => World.Native.PortScans["beta"] := _LSWC_Running("beta", 8182))
	else
		World.ArmChange("source", 2, Kind)
	AssertEqual(false, World.Native.CaptureView(Source))
	AssertTrue(World.Native.Views == Views, "a refused view publishes no row")
}
for Kind in ["closed", "view", "configuration", "models", "intent", "generation", "cache", "active", "address"]
	Test("local server view contract: a " . Kind . " change at the last check refuses a view", _LSWC_With.Bind(_LSVC_ViewChanged.Bind(Kind)))

_LSVC_ViewEntries(World) {
	Source := _LSVC_ViewWorld(World)
	Batches := [["incomplete", 0], ["incomplete", Map("alpha", 0)], ["incomplete", Map("alpha", 0, "beta", 0, "gamma", 0)],
		["typed absence", Map("alpha", 0, "gamma", 0)], ["typed absence", Map("alpha", 1, "beta", 0)],
		["typed absence", Map("alpha", 0.0, "beta", 0)], ["typed absence", Map("alpha", "", "beta", 0)]]
	for Changes in [["Id", 5], ["Provider", "beta"], ["BaseUrl", 5], ["Token", 5], ["Model", 5]]
		Batches.Push(["outside its provider", Map("alpha", _LSWC_Entry(Changes*), "beta", 0)])
	for Index, Row in Batches {
		World.Answer("batch", 1, Map("source", Source, "entries", Row[2]))
		Err := _LSWC_Refusal(ObjBindMethod(World.Native, "CaptureView", Source))
		AssertEqual("TypeError", Type(Err), "refused batch " . Index)
		AssertContains(Err.Message, Row[1], "refused batch " . Index)
	}
}
Test("local server view contract: a malformed entry batch is refused", _LSWC_With.Bind(_LSVC_ViewEntries))





; ================================
; ================================
; ======= 3/ Changing Rows =======
; ================================
; ================================

; The native projection of the rows: order, servers and entries of one source.
_LSVC_Projection(World, Source, Order) {
	World.Projected := Order
	if World.HasOwnProp("Projection")
		return World.Projection
	return Map("source", Source, "order", World.NextOrder, "servers", World.NextServers, "entries", World.NextEntries)
}

_LSVC_RowsWorld(World) {
	World.NextOrder := ["alpha", "beta"], World.NextServers := Map(), World.NextEntries := Map("alpha", 0, "beta", 0)
	for Id, Server in World.Servers
		World.NextServers[Id] := Server.Clone()
	World.Native.Options["views_bound"] := _LSVC_Projection.Bind(World)
	World.Native.Options["entries_bound"] := ObjBindMethod(World, "Batch")
}

_LSVC_RowsRefused(World) {
	_LSVC_RowsWorld(World)
	Source := {Generation: 1}
	Refused := [0, Map(), Map("source", {}, "order", ["alpha"], "servers", Map()), Map("source", Source, "servers", Map()),
		Map("source", Source, "order", Map(), "servers", Map()), Map("source", Source, "order", ["alpha"]),
		Map("source", Source, "order", ["alpha"], "servers", [])]
	for Index, Projection in Refused {
		World.Projection := Projection
		AssertEqual(false, World.Native.CaptureView(Source), "refused projection " . Index)
		AssertEqual(false, World.Native.Rescan(), "refused projection " . Index)
	}
	AssertEqual(0, World.Transport.Probes.Length)
	AssertEqual(0, World.Errors.Length)
	AssertEqual(2, World.Projected.Length, "the catalogue's own order is handed over")
	World.DeleteProp("Projection")
	_LSWC_Interrupt(World, "_Call", 1, ObjBindMethod(World, "Change", "closed"))
	World.Arm("admit", 1, () => _LSWC_Interrupt(World, "_Call", 2, ObjBindMethod(World, "Change", "closed")))
	AssertEqual(false, World.Native.CaptureView(Source), "an owner closed while its rows are read keeps none")
}
Test("local server view contract: a malformed row projection is refused", _LSWC_With.Bind(_LSVC_RowsRefused))

_LSVC_RowsUnchanged(World) {
	_LSVC_RowsWorld(World)
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(true, World.Native.IsCurrent(Receipt, "m1"), "the same rows keep their receipts and results")
	View := World.Native.CaptureView({Generation: 1})
	AssertEqual(true, View["sweeping"])
	AssertEqual("m1", View["results"]["alpha"]["models"][1])
}
Test("local server view contract: the same rows change nothing", _LSWC_With.Bind(_LSVC_RowsUnchanged))

_LSVC_RowsChanged(Swept, Kind, World) {
	_LSVC_RowsWorld(World)
	if Swept
		World.Sweep()
	; A new key belongs to alpha alone: beta's row tells whether every row went.
	Receipt := World.Native.Capture(Kind == "key" ? "beta" : "alpha")
	switch Kind {
		case "shorter": World.NextOrder := ["alpha"], World.NextEntries := Map("alpha", 0)
		case "reordered": World.NextOrder := ["beta", "alpha"]
		case "key": World.Entries["alpha"] := World.NextEntries["alpha"] := _LSWC_Entry("Token", "other")
		default: World.NextServers["alpha"][Kind] := "http://127.0.0.1:1/other"
	}
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(false, World.Native.IsCurrent(Receipt), "the older rows are retired")
	AssertTrue(World.Native.Servers == World.NextServers)
	AssertTrue(World.Transport.Options["servers"] == World.NextServers, "requests are checked against the new rows")
	AssertEqual(World.NextOrder.Length, World.Native.Order.Length)
	AssertEqual(World.NextOrder[1], World.Native.Order[1])
	AssertEqual(World.NextOrder[1], World.Native.Controller.Order[1])
	AssertEqual(0, World.Native.CaptureView({Generation: 1})["results"].Count, "the older results are dropped")
}
for Swept in [false, true]
	for Kind in ["shorter", "reordered", "id", "entry_id", "provider", "label", "base_url", "auth"]
		Test("local server view contract: a " . Kind . " row change " . (Swept ? "drops the results" : "before any sweep"), _LSWC_With.Bind(_LSVC_RowsChanged.Bind(Swept, Kind)))
Test("local server view contract: a new key alone drops the results", _LSWC_With.Bind(_LSVC_RowsChanged.Bind(true, "key")))

; The owner starts before its catalogue is known.
_LSVC_RowsAppear() {
	World := _LSWC_World("servers", Map(), "order", ["alpha"])
	_LSVC_RowsWorld(World)
	World.NextOrder := ["alpha"], World.NextEntries := Map("alpha", 0)
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(1, World.Transport.Probes.Length)
	AssertEqual(0, World.Errors.Length)
}
Test("local server view contract: rows that were not known yet are adopted", _LSVC_RowsAppear)

_LSVC_RowsChangedWhileSearching(World) {
	_LSVC_RowsWorld(World)
	World.Native.Rescan()
	World.NextServers["alpha"]["label"] := "Renamed"
	View := World.Native.CaptureView({Generation: 1})
	AssertEqual(true, View["stale"], "a search of the older rows does not serve the new ones")
	AssertEqual("Renamed", View["servers"]["alpha"]["label"])
	World.Transport.Answer(1, 200, "m")
	AssertEqual(0, World.Published.Length)
}
Test("local server view contract: changed rows retire the running search", _LSWC_With.Bind(_LSVC_RowsChangedWhileSearching))
