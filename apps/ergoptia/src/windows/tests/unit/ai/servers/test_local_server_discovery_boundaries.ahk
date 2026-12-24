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





; =======================================
; =======================================
; ======= 5/ Age And Invalidation =======
; =======================================
; =======================================

_LSDB_Age() {
	Fixture := _LSDB_Fixture([])
	Fixture.Controller.Sweep([], (*) => 0)
	for Case_ in [[100, false], [109, false], [110, true], [111, true]] {
		Fixture.Now := Case_[1]
		AssertEqual(Case_[2] ? 1 : 0, Fixture.Controller.IsStale() ? 1 : 0, "at " . Case_[1])
	}
	Fixture.Now := 100
	Fixture.OnClock := ObjBindMethod(Fixture.Controller, "Invalidate")
	AssertTrue(Fixture.Controller.IsStale(), "a cache invalidated while the clock is read is due")
	Fixture.Controller.Sweep([], (*) => 0)
	Fixture.Now := 500
	Fixture.OnClock := ObjBindMethod(Fixture, "Sweep", "a")
	AssertFalse(Fixture.Controller.IsStale(), "a sweep started while the clock is read is not duplicated")
}
Test("local discovery: the cache is due when it reaches its maximum age", _LSDB_Age)

_LSDB_Invalidation() {
	Fixture := _LSDB_Fixture(["a"])
	Fixture.Answers["a"] := _LSDB_Up()
	Fixture.Sweep("a")
	Fixture.Answers := Map()
	Fixture.Controller.Sweep(Fixture.Targets("a"), ObjBindMethod(Fixture, "Probe"), ObjBindMethod(Fixture, "Observe", "lost"))
	Generation := Fixture.Controller.Generation
	Fixture.Controller.Invalidate()
	AssertEqual(Generation + 1, Fixture.Controller.Generation)
	AssertFalse(Fixture.Controller.IsSweeping())
	AssertFalse(Fixture.Controller.HasCheckedAt)
	AssertEqual(0, Fixture.Controller.Waiters.Length)
	AssertEqual("up", Fixture.Controller.Result("a")["status"])
	AssertTrue(Fixture.Controller.SetOrder(["a"], 1))
	AssertEqual(0, Fixture.Controller.CheckedAt)
	AssertEqual(0, Fixture.Controller.Result("a"))
}
Test("local discovery: invalidation drops observers and keeps the cache", _LSDB_Invalidation)

_LSDB_CallerCritical() {
	Fixture := _LSDB_Fixture(["a", "b"])
	Previous := Critical(41)
	try {
		Expected := A_IsCritical
		Fixture.Returns["b"] := false
		Fixture.Controller.Sweep([], (*) => 0, ObjBindMethod(Fixture, "Observe", "empty"))
		AssertEqual(Expected, A_IsCritical, "empty sweep")
		Fixture.Sweep("a", "b")
		AssertEqual(Expected, A_IsCritical, "sweep")
		Fixture.Tickets["a"]["is_current"].Call()
		AssertEqual(Expected, A_IsCritical, "ticket")
		Fixture.Settles["a"].Call(_LSDB_Up())
		AssertEqual(Expected, A_IsCritical, "settlement")
		Fixture.Settles["a"].Call(_LSDB_Up())
		AssertEqual(Expected, A_IsCritical, "late settlement")
		Fixture.Controller.IsStale()
		AssertEqual(Expected, A_IsCritical, "age")
		Fixture.Controller.SetOrder(["a", "b"])
		AssertEqual(Expected, A_IsCritical, "unchanged order")
		Fixture.Controller.SetOrder(["a"])
		AssertEqual(Expected, A_IsCritical, "changed order")
		Fixture.Controller.IsStale()
		AssertEqual(Expected, A_IsCritical, "age without a cache")
		Fixture.Controller.Invalidate()
		AssertEqual(Expected, A_IsCritical, "invalidation")
		for Observed in Fixture.Critical
			AssertEqual(0, Observed, "no port runs inside Critical")
	} finally Critical(Previous)
}
Test("local discovery: every public call gives the caller back its Critical interval", _LSDB_CallerCritical)





; =====================================
; =====================================
; ======= 6/ Change Detection =========
; =====================================
; =====================================

_LSDB_Changes() {
	Fixture := _LSDB_Fixture(["a", "b"])
	Steps := [
		[Map("a", _LSDB_Up('"m","n"')), 1, "first verdict"],
		[Map("a", _LSDB_Up('"m","n"')), 0, "same verdict"],
		[Map("a", _LSDB_Up('"n","m"')), 1, "model order"],
		[Map("a", _LSDB_Up('"n","M"')), 1, "model case"],
		[Map("a", _LSDB_Up('"n"')), 1, "fewer models"],
		[Map("a", _LSDB_Up('"n","o"')), 1, "more models"],
		[Map("a", _LSDB_Up('"n","o"', "http://127.0.0.1:2/v1")), 1, "address"],
		[Map("a", _LSDB_Down()), 1, "status"],
		[Map("a", _LSDB_Down()), 0, "still down"],
		[Map("a", Map("status", 401)), 1, "needs a key"],
		[Map("a", _LSDB_Down(), "b", _LSDB_Down()), 1, "a new row"],
		[Map("a", _LSDB_Down()), 1, "a lost row"]]
	for Step in Steps
		AssertEqual(Step[2], Fixture.Changed(Step[1]), Step[3])
}
Test("local discovery: a publication says whether a catalogue verdict changed", _LSDB_Changes)

_LSDB_OutsideOrder() {
	Fixture := _LSDB_Fixture(["a"])
	AssertEqual(0, Fixture.Changed(Map("x", _LSDB_Up())), "a row outside the order is not a change")
	AssertEqual(0, Fixture.Controller.Detected().Length)
}
Test("local discovery: only the ordered rows count as changes", _LSDB_OutsideOrder)





; =====================================
; =====================================
; ======= 7/ Shared Addresses =========
; =====================================
; =====================================

_LSDB_Identities() {
	Identities := Map()
	for Row in [["a", 0], ["b", "vllm"], ["c", "other"]]
		Identities[Row[1]] := Map("group", ["a", "b", "c"],
			"rule", Row[2] ? Map("model_field", "owned_by", "equals", Row[2]) : 0)
	return Identities
}

_LSDB_Owned(Owner, Url := "http://127.0.0.1:1/v1") {
	return Map("ok", true, "status", 200, "body", '{"data":[{"id":"m","owned_by":"' . Owner . '"}]}', "url", Url)
}

_LSDB_Shared(Answers) {
	Fixture := _LSDB_Fixture(["a", "b", "c", "d"], Map("identities", _LSDB_Identities()))
	Fixture.Changed(Answers)
	return Fixture
}

; One row as "status/shadowed_by/server/models".
_LSDB_Row(Fixture, Id) {
	Verdict := Fixture.Controller.Result(Id)
	return Verdict["status"] . "/" . Verdict.Get("shadowed_by", "-") . "/" . Verdict.Get("server", "-")
		. "/" . Verdict["models"].Length
}

_LSDB_Merged() {
	Fixture := _LSDB_Shared(Map("a", _LSDB_Owned("x"), "b", _LSDB_Owned("x"), "c", Map("status", 401),
		"d", _LSDB_Owned("x")))
	AssertEqual("up/-/-/1", _LSDB_Row(Fixture, "a"), "the address's default row wins without a fingerprint")
	AssertEqual("down/a/-/0", _LSDB_Row(Fixture, "b"))
	AssertEqual("down/a/-/0", _LSDB_Row(Fixture, "c"))
	AssertEqual("http://127.0.0.1:1/v1", Fixture.Controller.Result("b")["base_url"])
	AssertEqual("up/-/-/1", _LSDB_Row(Fixture, "d"), "a row without an identity keeps its verdict")
	Fixture := _LSDB_Shared(Map("a", _LSDB_Owned("vllm"), "b", _LSDB_Owned("vllm")))
	AssertEqual("down/b/-/0", _LSDB_Row(Fixture, "a"), "the named row wins")
	AssertEqual("up/-/-/1", _LSDB_Row(Fixture, "b"), "the winner named itself")
	Fixture := _LSDB_Shared(Map("a", Map("status", 403), "b", _LSDB_Owned("other")))
	AssertEqual("needs_key/-/c/0", _LSDB_Row(Fixture, "a"), "a name outside the answers renames the default row")
	AssertEqual("down/a/-/0", _LSDB_Row(Fixture, "b"))
	Fixture := _LSDB_Shared(Map("a", _LSDB_Owned("vllm"), "b", _LSDB_Owned("other")))
	AssertEqual("down/b/-/0", _LSDB_Row(Fixture, "a"), "the first answering row's fingerprint decides")
	AssertEqual("up/-/-/1", _LSDB_Row(Fixture, "b"))
}
Test("local discovery: one row is kept per answering shared address", _LSDB_Merged)

_LSDB_Apart() {
	Fixture := _LSDB_Shared(Map("a", _LSDB_Owned("x"), "b", _LSDB_Owned("x", "http://127.0.0.1:2/v1")))
	AssertEqual("up/-/-/1", _LSDB_Row(Fixture, "a"))
	AssertEqual("up/-/-/1", _LSDB_Row(Fixture, "b"), "another address is another server")
	Fixture := _LSDB_Shared(Map("a", _LSDB_Down(), "b", _LSDB_Owned("x")))
	AssertEqual("down/-/-/0", _LSDB_Row(Fixture, "a"), "a silent row is not shadowed")
	AssertEqual("up/-/-/1", _LSDB_Row(Fixture, "b"))
}
Test("local discovery: rows that do not answer at one address stay apart", _LSDB_Apart)

_LSDB_IdentityChanges() {
	Fixture := _LSDB_Fixture(["a", "b"], Map("identities", _LSDB_Identities()))
	Both := Map("a", _LSDB_Owned("x"), "b", _LSDB_Owned("x"))
	AssertEqual(1, Fixture.Changed(Both))
	AssertEqual(0, Fixture.Changed(Both))
	AssertEqual(1, Fixture.Changed(Map("a", _LSDB_Owned("x"), "b", _LSDB_Down())), "a shadowed row that goes silent")
	AssertEqual(1, Fixture.Changed(Map("a", _LSDB_Owned("other"), "b", _LSDB_Down())), "another server name alone")
	AssertEqual(0, Fixture.Changed(Map("a", _LSDB_Owned("other"), "b", _LSDB_Down())))
}
Test("local discovery: shadowing and naming are changes of their own", _LSDB_IdentityChanges)
