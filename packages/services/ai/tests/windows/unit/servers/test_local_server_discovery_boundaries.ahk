; tests/unit/ai/servers/test_local_server_discovery_boundaries.ahk

; ==============================================================================
; MODULE: Local Server Discovery Controller Boundary Tests
; DESCRIPTION:
; Drives the logical controller through its public methods with recorded probes
; and a fake clock: refused arguments, response classification, the order of
; effects of a sweep, cache age, change detection and shared-address rows.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Fixture ==================
; =====================================
; =====================================

class _LSDB_Fixture {
	__New(Order, Extra := 0) {
		this.Now := 100
		this.Age := 10
		this.Log := []
		this.Settles := Map()
		this.Tickets := Map()
		this.Critical := []
		this.Published := []
		this.Errors := []
		this.Answers := Map()
		this.Returns := Map()
		this.OnClock := 0
		Options := Map("order", Order, "clock", ObjBindMethod(this, "Clock"),
			"max_age", ObjBindMethod(this, "MaxAge"), "on_publish", ObjBindMethod(this, "Publish"),
			"on_error", ObjBindMethod(this, "Report"))
		if Extra is Map
			for Key, Value in Extra
				Options[Key] := Value
		this.Options := Options
		this.Controller := LocalServerDiscoveryController(Options)
	}

	Clock() {
		this.Critical.Push(A_IsCritical)
		this.Log.Push("clock")
		if HasMethod(this.OnClock, "Call") {
			Hook := this.OnClock, this.OnClock := 0
			Hook.Call()
		}
		return this.Now
	}

	MaxAge() {
		this.Critical.Push(A_IsCritical)
		return this.Age
	}

	Publish(Results, Changed) {
		this.Critical.Push(A_IsCritical)
		this.Log.Push("publish " . (Changed ? 1 : 0))
		this.Published.Push(Results)
	}

	Report(Kind, Detail, Id) {
		this.Critical.Push(A_IsCritical)
		this.Log.Push("error " . Kind . " " . Id)
		this.Errors.Push(Detail)
	}

	Probe(Target, Settle, Ticket) {
		this.Critical.Push(A_IsCritical)
		Id := Target["id"]
		this.Log.Push("probe " . Id)
		this.Settles[Id] := Settle
		this.Tickets[Id] := Ticket
		if this.Answers.Has(Id)
			Settle.Call(this.Answers[Id])
		return this.Returns.Get(Id, true)
	}

	Observe(Name, Changed) {
		this.Critical.Push(A_IsCritical)
		this.Log.Push(Name . " " . (Changed ? 1 : 0))
	}

	Targets(Ids*) {
		Targets := []
		for Id in Ids
			Targets.Push(Map("id", Id, "base_url", "http://127.0.0.1:1/v1"))
		return Targets
	}

	Sweep(Ids*) {
		return this.Controller.Sweep(this.Targets(Ids*), ObjBindMethod(this, "Probe"))
	}

	; A complete sweep whose answers are given by id; returns the changed flag.
	Changed(Answers) {
		Targets := []
		this.Answers := Map()
		for Id, Answer in Answers {
			Targets.Push(Map("id", Id, "base_url", Answer.Get("url", "http://127.0.0.1:1/v1")))
			this.Answers[Id] := Answer
		}
		Seen := Map()
		AssertTrue(this.Controller.Sweep(Targets, ObjBindMethod(this, "Probe"), (Changed) => Seen["changed"] := Changed))
		this.Answers := Map()
		return Seen["changed"] ? 1 : 0
	}

	Trace() {
		Text := ""
		for Line in this.Log
			Text .= (A_Index > 1 ? "|" : "") . Line
		this.Log := []
		return Text
	}
}

_LSDB_Up(Models := '"m"', Url := "http://127.0.0.1:1/v1") {
	return Map("ok", true, "status", 200, "body", '{"data":[' . _LSDB_Rows(Models) . ']}', "url", Url)
}

_LSDB_Rows(Models) {
	Rows := ""
	for Model in StrSplit(Models, ",")
		Rows .= (A_Index > 1 ? "," : "") . '{"id":' . Model . '}'
	return Rows
}

_LSDB_Down() {
	return Map("ok", true, "status", 500)
}

_LSDB_Joined(Values) {
	Text := ""
	for Index, Value in Values
		Text .= (Index > 1 ? "|" : "") . Value
	return Text
}

_LSDB_Build(Options) {
	return LocalServerDiscoveryController(Options)
}

_LSDB_Refusal(Callback) {
	try Callback()
	catch Error as Refusal
		return Type(Refusal) . ": " . Refusal.Message
	return "accepted"
}





; ====================================
; ====================================
; ======= 2/ Refused Arguments =======
; ====================================
; ====================================

_LSDB_Construction() {
	Port := (*) => 0
	Good := Map("order", ["a"], "clock", Port, "max_age", Port)
	Wanted := "TypeError: Local discovery requires order, clock and cache age ports."
	AssertEqual(Wanted, _LSDB_Refusal(_LSDB_Build.Bind(0)))
	for Change in [["order", 0], ["order", Map()], ["order", "a"], ["clock", 0], ["clock", "x"], ["max_age", 0], ["max_age", 4]] {
		Options := Good.Clone()
		Options[Change[1]] := Change[2]
		AssertEqual(Wanted, _LSDB_Refusal(_LSDB_Build.Bind(Options)), Change[1])
	}
	for Key in ["order", "clock", "max_age"] {
		Options := Good.Clone()
		Options.Delete(Key)
		AssertEqual(Wanted, _LSDB_Refusal(_LSDB_Build.Bind(Options)), "missing " . Key)
	}
	for Value in [0, [], "x"] {
		Options := Good.Clone()
		Options["identities"] := Value
		AssertEqual("TypeError: Local discovery identities must be a Map.",
			_LSDB_Refusal(_LSDB_Build.Bind(Options)))
	}
	Options := Good.Clone()
	Options["identities"] := Map()
	Controller := LocalServerDiscoveryController(Options)
	AssertEqual(0, Controller.Generation)
	AssertFalse(Controller.IsSweeping())
	AssertFalse(Controller.HasCheckedAt)
	AssertEqual(0, Controller.CheckedAt)
	AssertEqual(0, Controller.Waiters.Length)
	AssertEqual(0, Controller.Results.Count)
	AssertEqual(0, Controller.Result("a"))
	AssertEqual(0, Controller.Detected().Length)
	AssertTrue(Controller.IsStale(), "a controller that never searched is stale")
	Controller.Options["clock"] := _LSDB_Boom
	AssertTrue(Controller.IsStale(), "which no clock has to tell")
	Options["order"].Push("b")
	Options["clock"] := 0
	AssertEqual(1, Controller.Order.Length, "the order is the controller's own copy")
	Assert(HasMethod(Controller.Options["clock"], "Call"), "the ports are the controller's own copy")
}
Test("local discovery: construction refuses missing or mistyped ports", _LSDB_Construction)

_LSDB_SweepArguments() {
	Fixture := _LSDB_Fixture(["a"])
	Probe := ObjBindMethod(Fixture, "Probe")
	Controller := Fixture.Controller
	Wanted := "TypeError: Local discovery sweep requires targets and a probe."
	for Targets in [0, Map(), "a"]
		AssertEqual(Wanted, _LSDB_Refusal(ObjBindMethod(Controller, "Sweep", Targets, Probe)))
	for Refused in [0, "x"]
		AssertEqual(Wanted, _LSDB_Refusal(ObjBindMethod(Controller, "Sweep", [], Refused)))
	AssertEqual("TypeError: Local discovery observer must be callable.",
		_LSDB_Refusal(ObjBindMethod(Controller, "Sweep", [], Probe, "x")))
	AssertEqual("TypeError: Local discovery target must be a map.",
		_LSDB_Refusal(ObjBindMethod(Controller, "Sweep", [Fixture.Targets("a")[1], "b"], Probe)))
	AssertEqual(0, Controller.Generation, "a refused sweep changes nothing")
	AssertFalse(Controller.IsSweeping())
	AssertEqual("", Fixture.Trace())
}
Test("local discovery: a sweep with a bad argument changes nothing", _LSDB_SweepArguments)

_LSDB_OrderArguments() {
	Fixture := _LSDB_Fixture(["a", "b"])
	Controller := Fixture.Controller
	Typed := "TypeError: Local discovery order requires an array and a typed refresh flag."
	for Args in [[0], [Map()], [["a"], "1"], [["a"], 2], [["a"], -1], [["a"], 1.5]]
		AssertEqual(Typed, _LSDB_Refusal(ObjBindMethod(Controller, "SetOrder", Args*)))
	for Order in [[4], [""], ["a", "a"], ["a", 0]]
		AssertEqual("ValueError: Local discovery order requires unique nonempty identities.",
			_LSDB_Refusal(ObjBindMethod(Controller, "SetOrder", Order)))
	AssertEqual(0, Controller.Generation)
	AssertEqual("a|b", _LSDB_Joined(Controller.Order))
	AssertFalse(Controller.SetOrder(["a", "b"]))
	AssertFalse(Controller.SetOrder(["a", "b"], 0))
	AssertTrue(Controller.SetOrder(["a", "b"], 1))
	for Order in [["b", "a"], ["b"], ["b", "a"], ["B", "a"], ["B", "b"], []] {
		AssertTrue(Controller.SetOrder(Order), "a different membership or order is a change")
		AssertEqual(_LSDB_Joined(Order), _LSDB_Joined(Controller.Order))
	}
}
Test("local discovery: the order accepts only unique identities and reports a change", _LSDB_OrderArguments)





; =====================================
; =====================================
; ======= 3/ Classification ===========
; =====================================
; =====================================

_LSDB_Classify() {
	Unreachable := Map("ok", false, "status", 0, "probe_error", true)
	Cases := [[0, "down"], ["x", "down"],
		[Map("status", 401), "needs_key"], [Map("ok", false, "status", 403), "needs_key"],
		[Map("ok", false, "status", 402), "down"], [Map("ok", false, "status", 404), "down"], [Unreachable, "unavailable"],
		[Map("ok", true, "status", 0, "probe_error", true), "down"],
		[Map("ok", "0", "status", 0, "probe_error", true), "down"],
		[Map("ok", false, "probe_error", true), "down"],
		[Map("ok", false, "status", "0", "probe_error", true), "down"],
		[Map("ok", false, "status", 500, "probe_error", true), "down"],
		[Map("ok", false, "status", 0), "down"],
		[Map("ok", false, "status", 0, "probe_error", "1"), "down"],
		[Map("ok", false, "status", 0, "probe_error", false), "down"],
		[_LSDB_Up('"x","y"'), "up"]]
	for Case_ in Cases {
		Verdict := LocalServerDiscoveryController.Classify(Case_[1])
		AssertEqual(Case_[2], Verdict["status"], _DescribeValue(Case_[1]))
		AssertEqual(Case_[2] == "up" ? "x|y" : "", _LSDB_Joined(Verdict["models"]))
	}
}
Test("local discovery: each probe response has one status", _LSDB_Classify)





; =====================================
; =====================================
; ======= 4/ Sweep Effects ============
; =====================================
; =====================================

_LSDB_Order() {
	Fixture := _LSDB_Fixture(["a", "b", "c", "d"])
	Targets := Fixture.Targets("a", "b", "c", "d")
	AssertTrue(Fixture.Controller.Sweep(Targets, ObjBindMethod(Fixture, "Probe"), ObjBindMethod(Fixture, "Observe", "done")))
	AssertEqual("probe a|probe b|probe c|probe d", Fixture.Trace())
	AssertTrue(Fixture.Controller.IsSweeping())
	AssertFalse(Fixture.Controller.IsStale(), "a running sweep is not due again")
	AssertEqual("", Fixture.Trace(), "a running sweep reads no clock")
	Fixture.Settles["d"].Call(_LSDB_Down())
	Fixture.Settles["c"].Call(Map("status", 401))
	Fixture.Settles["b"].Call(Map("ok", false, "status", 0, "probe_error", true))
	Fixture.Settles["b"].Call(_LSDB_Up())
	Fixture.Settles["c"].Call()
	AssertEqual("", Fixture.Trace(), "nothing publishes while a probe is pending")
	AssertEqual(0, Fixture.Controller.Result("d"))
	Fixture.Settles["a"].Call(_LSDB_Up())
	AssertEqual("clock|publish 1|done 1", Fixture.Trace())
	AssertFalse(Fixture.Controller.IsSweeping())
	AssertEqual("a|c", _LSDB_Joined(Fixture.Controller.Detected()), "answering servers in catalogue order")
	AssertEqual("unavailable", Fixture.Controller.Result("b")["status"], "a second settlement is ignored")
	AssertEqual("http://127.0.0.1:1/v1", Fixture.Controller.Result("a")["base_url"])
	AssertEqual(100, Fixture.Controller.CheckedAt)
	Fixture.Settles["a"].Call(_LSDB_Down())
	AssertEqual("", Fixture.Trace())
	AssertEqual("up", Fixture.Controller.Result("a")["status"])
}
Test("local discovery: a sweep publishes once, after its last answer, then tells observers", _LSDB_Order)

_LSDB_Empty() {
	Fixture := _LSDB_Fixture([])
	AssertTrue(Fixture.Controller.Sweep([], (*) => 0, ObjBindMethod(Fixture, "Observe", "done")))
	AssertEqual("clock|publish 0|done 0", Fixture.Trace())
	AssertTrue(Fixture.Controller.HasCheckedAt)
	AssertEqual(1, Fixture.Controller.Generation)
	AssertTrue(Fixture.Controller.Sweep([], (*) => 0))
	AssertEqual("clock|publish 0", Fixture.Trace(), "an observer hears one sweep only")
}
Test("local discovery: an empty sweep completes at once", _LSDB_Empty)

_LSDB_Refusals() {
	Fixture := _LSDB_Fixture(["a", "b", "c", "d", "e"])
	Fixture.Returns := Map("a", false, "b", 2, "c", "1", "d", 1)
	Targets := Fixture.Targets("a", "b", "c", "d", "e")
	Fixture.Controller.Sweep(Targets, ObjBindMethod(Fixture, "Probe"))
	AssertEqual("probe a|error probe a|probe b|error probe b|probe c|error probe c|probe d|probe e", Fixture.Trace())
	AssertEqual("the probe was refused", Fixture.Errors[1])
	AssertFalse(Fixture.Tickets["a"]["is_current"].Call(), "a refused probe is already settled")
	AssertTrue(Fixture.Tickets["d"]["is_current"].Call())
	Fixture.Settles["d"].Call(_LSDB_Up())
	Fixture.Settles["e"].Call(_LSDB_Up())
	AssertEqual("down", Fixture.Controller.Result("a")["status"])
	AssertEqual("d|e", _LSDB_Joined(Fixture.Controller.Detected()))
}
Test("local discovery: a probe not acknowledged with true is reported and settled down", _LSDB_Refusals)

_LSDB_Boom(*) {
	throw Error("boom")
}

_LSDB_Failures() {
	Fixture := _LSDB_Fixture(["a"], Map("on_publish", _LSDB_Boom))
	AssertTrue(Fixture.Controller.Sweep(Fixture.Targets("a"), _LSDB_Boom, _LSDB_Boom))
	AssertEqual("error probe a|clock|error publication |error observer ", Fixture.Trace())
	for Detail in Fixture.Errors
		AssertEqual("boom", Detail.Message)
	AssertEqual("down", Fixture.Controller.Result("a")["status"])
	Fixture.Controller.Sweep(Fixture.Targets("a"), ObjBindMethod(Fixture, "Probe"), _LSDB_Boom)
	Fixture.Controller.Sweep(Fixture.Targets("a"), ObjBindMethod(Fixture, "Probe"), ObjBindMethod(Fixture, "Observe", "next"))
	Fixture.Trace()
	Fixture.Settles["a"].Call(_LSDB_Down())
	AssertEqual("clock|error publication |error observer |next 0", Fixture.Trace(), "one failing observer does not silence the next")
	for Silent in [0, 5] {
		Bare := LocalServerDiscoveryController(Map("order", ["a"], "clock", (*) => 1, "max_age", (*) => 1,
			"on_publish", Silent, "on_error", Silent))
		Bare.Sweep([Map("id", "a", "base_url", "u")], _LSDB_Boom, _LSDB_Boom)
		AssertEqual("down", Bare.Result("a")["status"], "observer ports are optional")
	}
}
Test("local discovery: a failing port is reported and the sweep still completes", _LSDB_Failures)

_LSDB_Restart(Fixture) {
	Fixture.Sweep("z")
}

_LSDB_Superseded() {
	Fixture := _LSDB_Fixture(["a", "b"])
	Probe := (Target, Settle, Ticket) => (Fixture.Log.Push("first " . Target["id"]), Fixture.Sweep("z"), true)
	AssertTrue(Fixture.Controller.Sweep(Fixture.Targets("a", "b"), Probe), "a superseded sweep was accepted")
	AssertEqual("first a|probe z", Fixture.Trace())
}
Test("local discovery: a superseded sweep stops dispatching and stays accepted", _LSDB_Superseded)

; The answer of a sweep that ended meanwhile is dropped, whenever the sweep ended.
_LSDB_Stale() {
	Classify := LocalServerDiscoveryController.GetOwnPropDesc("Classify")
	for Name, End in Map("a new generation", (Fixture) => Fixture.Controller.Invalidate(),
			"the same answer read twice", (Fixture) => Fixture.Settles["a"].Call(_LSDB_Down())) {
		Fixture := _LSDB_Fixture(["a"])
		Fixture.Sweep("a"), Fixture.Trace()
		LocalServerDiscoveryController.DefineProp("Classify", {Call: _LSDB_During.Bind(Classify, End, Fixture)})
		Fixture.Settles["a"].Call(_LSDB_Up())
		LocalServerDiscoveryController.DefineProp("Classify", Classify)
		AssertEqual(A_Index == 1 ? "" : "clock|publish 1", Fixture.Trace(), Name)
		if A_Index == 2
			AssertEqual("down", Fixture.Controller.Result("a")["status"], "the first answer stands")
	}
}
_LSDB_During(Classify, End, Fixture, Owner, Response) {
	Owner.DefineProp("Classify", Classify)
	End.Call(Fixture)
	return Owner.Classify(Response)
}
Test("local discovery: an answer read across the end of its sweep is dropped", _LSDB_Stale)

_LSDB_FinishedStale() {
	Fixture := _LSDB_Fixture(["a"])
	Fixture.Sweep("a"), Fixture.Trace()
	Fixture.Controller._Finish(Map("generation", Fixture.Controller.Generation - 1, "fresh", Map(), "identified", Map()))
	AssertEqual("", Fixture.Trace(), "an older sweep reads no clock and publishes nothing")
	Seen := []
	Fixture.Controller.DefineProp("_SettleNonCritical", {Call: (*) => Seen.Push(A_IsCritical)})
	Previous := Critical("On")
	try Fixture.Controller._Settle(0, 0)
	finally {
		Kept := A_IsCritical
		Critical(Previous)
	}
	AssertEqual(0, Seen[1], "an answer is read by an interruptible thread")
	AssertTrue(Kept, "and the caller's own state comes back")
}
Test("local discovery: an ended sweep publishes nothing", _LSDB_FinishedStale)

_LSDB_Unpublished() {
	Errors := []
	Bare := LocalServerDiscoveryController(Map("order", ["a"], "clock", (*) => 1, "max_age", (*) => 1,
		"on_error", (Kind, *) => Errors.Push(Kind)))
	Bare.Sweep([Map("id", "a", "base_url", "u")], (Target, Settle, Ticket) => (Settle.Call(_LSDB_Down()), true))
	AssertEqual("down", Bare.Result("a")["status"])
	AssertEqual(0, Errors.Length, "no publication port is no fault")
}
Test("local discovery: a sweep without a publication port reports nothing", _LSDB_Unpublished)
