; tests/unit/ai/servers/test_local_server_discovery_publication.ahk

; ==============================================================================
; MODULE: Local Server Discovery Publication Tests
; DESCRIPTION:
; What a publication keeps over time, through the controller of the boundary
; tests fixture: cache age, invalidation, the caller's Critical interval, change
; detection and the one row kept per shared address.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ Age And Invalidation =======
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
; ======= 2/ Change Detection =========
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
; ======= 3/ Shared Addresses =========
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
