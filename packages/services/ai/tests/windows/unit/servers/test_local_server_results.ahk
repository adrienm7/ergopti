; tests/unit/ai/servers/test_local_server_results.ahk

; ==============================================================================
; MODULE: Local Server Result Tests
; DESCRIPTION:
; Checks the rows and results LocalServersOwner shows: where each server was sought,
; what it answered, and that a sweep is published whole, once, and only while its
; source, rows and generation hold.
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
