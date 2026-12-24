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





; =================================
; =================================
; ======= 1/ Listed Servers =======
; =================================
; =================================

_LSVC_View(World, Id) {
	for View in World.Native.ServerViews()
		if View["id"] == Id
			return View
	throw Error("no view of " . Id)
}

_LSVC_AssertView(View, Status, Reason, Port, Source, Models) {
	AssertEqual(Status, View["status"])
	AssertEqual(Reason, View["reason"])
	AssertEqual(Port, View["port"])
	AssertEqual(Source, View["port_source"])
	AssertEqual(Models, View["models"] is Array ? View["models"].Length : View["models"])
}

_LSVC_ServerViews(World) {
	World.Order.Push("ghost")
	World.Native.Order.Push("ghost")
	Views := World.Native.ServerViews()
	AssertEqual(2, Views.Length, "a row without a server is left out")
	AssertEqual("alpha", Views[1]["id"])
	AssertEqual("Alpha", Views[1]["display_name"])
	AssertEqual("http://127.0.0.1:9001/v1", Views[1]["base_url"])
	_LSVC_AssertView(Views[1], "", "not_swept", 9001, "unscanned", 0)
	World.Native.Order.Pop()
	World.Native.PortScans := Map("alpha", _LSWC_Running("alpha", 8181), "beta", _LSWC_Stopped("beta", 9002))
	_LSVC_AssertView(_LSVC_View(World, "alpha"), "", "not_swept", 8181, "listening", 0)
	_LSVC_AssertView(_LSVC_View(World, "beta"), "", "not_running", 9002, "", 0)
	; A stopped server at the user's own address is judged by its answer.
	World.Entries["beta"] := _LSWC_Entry("Provider", "beta", "BaseUrl", "http://localhost/v1")
	_LSVC_AssertView(_LSVC_View(World, "beta"), "", "not_swept", 0, "user", 0)
	World.Sweep("m1", "m2")
	_LSVC_AssertView(_LSVC_View(World, "alpha"), "up", "", 8181, "listening", 2)
	_LSVC_AssertView(_LSVC_View(World, "beta"), "needs_key", "needs_key", 0, "user", 0)
	_LSVC_View(World, "alpha")["models"].Push("x")
	AssertEqual(2, _LSVC_View(World, "alpha")["models"].Length, "a view is a copy")
	World.Native.Rescan()
	World.Transport.Answer(3, 0)
	World.Transport.Probes[4]["settle"].Call(Map("ok", false, "status", 0, "body", "", "probe_error", true))
	_LSVC_AssertView(_LSVC_View(World, "alpha"), "down", "no_answer", 8181, "listening", 0)
	_LSVC_AssertView(_LSVC_View(World, "beta"), "unavailable", "unavailable", 0, "user", 0)
}
Test("local server view contract: each row tells where it was sought and what it answered", _LSWC_With.Bind(_LSVC_ServerViews))

; Alpha and beta share an address; the answer names beta.
_LSVC_SharedAddress(World) {
	World.Servers["beta"]["base_url"] := World.Servers["alpha"]["base_url"]
	World.Native.Rescan()
	Body := '{"data":[{"id":"m","owned_by":"b"}]}'
	for Record in World.Transport.Probes.Clone()
		Record["settle"].Call(Map("ok", true, "status", 200, "body", Body))
	AssertEqual("beta", World.Native.Detected()[1], "the row the answer names is kept")
	AssertEqual(1, World.Native.Detected().Length)
	AssertEqual("alpha", World.Native.Order[1])
	World.Native.Rescan()
	World.Transport.Records.Delete("beta")
	World.Transport.Probes[4]["settle"].Call(Map("ok", false, "status", 0, "body", ""))
	World.Transport.Probes[3]["settle"].Call(Map("ok", true, "status", 200, "body", Body))
	AssertEqual("Beta", _LSVC_View(World, "alpha")["display_name"], "a row is named after the server that answered")
}
Test("local server view contract: a shared address shows the server that answered", _LSWC_With.Bind(_LSVC_SharedAddress,
	"identities", Map("alpha", Map("group", ["alpha", "beta"], "rule", Map("model_field", "owned_by", "equals", "a")),
		"beta", Map("group", ["alpha", "beta"], "rule", Map("model_field", "owned_by", "equals", "b")))))





; ===================================
; ===================================
; ======= 2/ Accepted Results =======
; ===================================
; ===================================

_LSVC_Results(World) {
	AssertEqual(true, World.Call("IsStale"), "a fresh owner knows nothing")
	AssertEqual(0, World.Call("Result", "alpha"))
	AssertEqual(0, World.Call("Detected").Length)
	World.Native.Rescan()
	AssertEqual(false, World.Native.IsStale(), "a running search is not due")
	World.Native.Cancel()
	World.Sweep()
	AssertEqual(false, World.Call("IsStale"))
	Verdict := World.Call("Result", "alpha")
	AssertEqual("up", Verdict["status"])
	AssertEqual("http://127.0.0.1:9001/v1", Verdict["base_url"])
	Verdict["models"].Push("x")
	AssertEqual(2, World.Native.Result("alpha")["models"].Length, "a result is a copy")
	AssertEqual(0, World.Native.Result("ghost"))
	Detected := World.Call("Detected")
	AssertEqual(2, Detected.Length)
	AssertEqual("alpha", Detected[1])
	AssertEqual("beta", Detected[2])
	World.Now := 999
	AssertEqual(false, World.Native.IsStale())
	World.Now := 1000
	AssertEqual(true, World.Native.IsStale(), "results age")
	World.Now := 0
	World.Change("generation")
	AssertEqual(true, World.Native.IsStale(), "results of another generation are due")
	World.Native.Rescan()
	World.Transport.Answer(World.Transport.Probes.Length - 1, 0), World.Transport.Answer(World.Transport.Probes.Length, 200)
	Detected := World.Native.Detected()
	AssertEqual(1, Detected.Length, "a silent server is not detected")
	AssertEqual("beta", Detected[1])
	World.Change("source")
	AssertEqual(true, World.Native.IsStale())
	AssertEqual(0, World.Native.Detected().Length)
	AssertEqual(0, World.Native.Result("beta"))
}
Test("local server view contract: results are copies that age with their source", _LSWC_With.Bind(_LSVC_Results))

; One answer of a port during the first check of the accepted results.
_LSVC_ResultRefused(Port, Nth, Value, World) {
	World.Entries["alpha"] := _LSWC_Entry()
	World.Sweep()
	World.Answer(Port, Nth, Value)
	AssertEqual(0, World.Native.Result("alpha"))
	AssertEqual("up", World.Native.Result("alpha")["status"])
}
for Row in [["admit", 1, false], ["source", 1, false], ["entry", 1, 0], ["admit", 2, false], ["source", 2, false], ["source", 3, false]]
	Test("local server view contract: a result is withheld when " . Row[1] . " " . Row[2] . " refuses", _LSWC_With.Bind(_LSVC_ResultRefused.Bind(Row*)))

; The state changes at the last source check, after the copy was made.
_LSVC_ResultChanged(Kind, World) {
	World.Sweep()
	World.ArmChange("source", 4, Kind)
	AssertEqual(0, World.Native.Result("alpha"))
	AssertEqual(4, World.Count("source"))
}
for Kind in ["cache", "no_cache", "configuration", "closed"]
	Test("local server view contract: a " . Kind . " change at the last check withholds a result", _LSWC_With.Bind(_LSVC_ResultChanged.Bind(Kind)))





; ==============================
; ==============================
; ======= 3/ Publication =======
; ==============================
; ==============================

_LSVC_AssertUnpublished(World, Heard) {
	AssertEqual(0, World.Published.Length, "a refused sweep is not published")
	AssertEqual(0, Heard.Length, "nor announced")
	AssertFalse(World.Native.Cache is Map)
	AssertEqual(true, World.Native.IsStale())
}

; Beta answers last; the count starts at its answer: one check of the job, then
; the publication's two.
_LSVC_Publication(World, Prepare) {
	Heard := []
	World.Entries["alpha"] := _LSWC_Entry()
	World.Native.Rescan((Changed) => Heard.Push(Changed))
	World.Transport.Answer(1, 200, "m")
	World.Calls := Map()
	Prepare.Call()
	World.Transport.Answer(2, 200)
	return Heard
}

_LSVC_PublicationRefused(Port, Nth, Value, World) {
	Heard := _LSVC_Publication(World, ObjBindMethod(World, "Answer", Port, Nth, Value))
	_LSVC_AssertUnpublished(World, Heard)
	AssertEqual(false, World.Native.Controller.HasCheckedAt, "the shared results are withdrawn too")
}
for Row in [["admit", 3, false], ["source", 3, false], ["entry", 2, 0], ["admit", 4, false], ["source", 4, false]]
	Test("local server view contract: a sweep is not published when " . Row[1] . " " . Row[2] . " refuses", _LSWC_With.Bind(_LSVC_PublicationRefused.Bind(Row*)))

_LSVC_PublicationChanged(Kind, World) {
	Heard := _LSVC_Publication(World, ObjBindMethod(World, "ArmChange", "source", 4, Kind))
	AssertEqual(0, World.Published.Length)
	AssertEqual(0, Heard.Length)
	AssertFalse(World.Native.Cache is Map)
}
for Kind in ["closed", "paused", "configuration", "intent", "generation", "results"]
	Test("local server view contract: a " . Kind . " change at the last check stops the publication", _LSWC_With.Bind(_LSVC_PublicationChanged.Bind(Kind)))

; The observer of a rescan is only told of results that still hold.
_LSVC_DoneRefused(Nth, World) {
	Heard := _LSVC_Publication(World, ObjBindMethod(World, "Answer", "source", Nth, false))
	AssertEqual(1, World.Published.Length)
	AssertEqual(0, Heard.Length)
}
for Nth in [5, 7]
	Test("local server view contract: an observer is not told when source " . Nth . " refuses", _LSWC_With.Bind(_LSVC_DoneRefused.Bind(Nth)))

_LSVC_DoneChanged(Kind, World) {
	Heard := _LSVC_Publication(World, ObjBindMethod(World, "ArmChange", "source", 7, Kind))
	AssertEqual(1, World.Published.Length)
	AssertEqual(0, Heard.Length)
}
for Kind in ["generation", "intent", "closed", "paused"]
	Test("local server view contract: an observer is not told after a " . Kind . " change", _LSWC_With.Bind(_LSVC_DoneChanged.Bind(Kind)))

_LSVC_ForeignPublication(World) {
	World.Sweep()
	Native := World.Native, Cache := Native.Cache
	Native._Published(Map("alpha", 0), true)
	AssertTrue(Native.Cache == Cache, "results the search did not produce are ignored")
	AssertEqual(1, World.Published.Length)
	AssertEqual(false, Native.IsStale(), "and leave the accepted ones alone")
	Native._RejectPublication(Native.Controller.Generation - 1, Native.Controller.Results)
	AssertEqual(false, Native.IsStale(), "an older generation withdraws nothing")
	Native.Rescan()
	Native._Published(Native.Controller.Results, true)
	AssertEqual(true, Native.Controller.IsSweeping(), "a running search survives an older publication")
	AssertEqual(1, World.Published.Length)
	; A logical sweep no native sweep asked for.
	Native.Cancel()
	Native.Controller.Sweep([], (*) => true)
	AssertEqual(1, World.Published.Length)
	AssertEqual(false, Native.Controller.HasCheckedAt, "its results are withdrawn")
}
Test("local server view contract: only the running sweep's own results are published", _LSWC_With.Bind(_LSVC_ForeignPublication))

_LSVC_ModelGeneration(World) {
	World.Sweep()
	Receipt := World.Native.Capture("alpha")
	World.Sweep()
	AssertEqual(false, World.Published[2]["changed"])
	AssertEqual(true, World.Native.IsCurrent(Receipt), "an unchanged sweep keeps the captured rows")
	AssertEqual(false, World.Native.IsCurrent(Receipt, "m1"), "but not the models of the older sweep")
	World.Sweep("m2")
	AssertEqual(true, World.Published[3]["changed"])
	AssertEqual(false, World.Native.IsCurrent(Receipt), "changed models retire them")
}
Test("local server view contract: captured rows outlive an unchanged sweep only", _LSWC_With.Bind(_LSVC_ModelGeneration))





; ==================================
; ==================================
; ======= 4/ Single Receipts =======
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
; ======= 5/ Whole Views =======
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
; ======= 6/ Changing Rows =======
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
