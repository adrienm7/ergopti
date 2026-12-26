; tests/unit/ai/servers/test_local_server_menu_boundaries.ahk

; ==============================================================================
; MODULE: Local Server Menu Row Boundary Tests
; DESCRIPTION:
; The exact rows of the local servers menu: host and name shown, which rows are
; disabled or inert, what each action receives and which row is checked.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Fixture ==================
; =====================================
; =====================================

class _LSMB_Fixture {
	__New(Detected := [], Verdicts := Map()) {
		this.Seen := []
		this.Verdicts := Verdicts
		Seen := this.Seen
		this.Options := Map("order", ["one", "two"], "servers", Map("one", Map("label", "One"), "two", Map("label", "Two")),
			"detected", Detected, "result", ObjBindMethod(this, "Result"), "sweeping", false, "inert", false,
			"backend", "api", "active", 0, "tr", (Key) => Key, "format", (Key, Value) => Key . "|" . Value,
			"actions", Map("select", (Id, Model) => Seen.Push("select " . Id . " " . Model),
				"address", (Id) => Seen.Push("address " . Id), "key", (Id) => Seen.Push("key " . Id),
				"rescan", (*) => Seen.Push("rescan")))
	}

	Result(Id) {
		return this.Verdicts.Get(Id, 0)
	}

	Rows() {
		return LocalServerMenuRows(this.Options)
	}
}

_LSMB_Up(Models*) {
	return Map("status", "up", "base_url", "http://127.0.0.1:1/v1", "models", Models)
}

_LSMB_Labels(Rows) {
	Text := ""
	for Row in Rows
		Text .= (A_Index > 1 ? "/" : "") . Row.Get("label", "-")
	return Text
}

_LSMB_Run(Row) {
	Action := Row["action"]
	Action.Call()
}

_LSMB_Header() {
	return "-/" . MenuSectionTitle("menu.llm.local_servers.header")
}





; =====================================
; =====================================
; ======= 2/ Names And Hosts ==========
; =====================================
; =====================================

_LSMB_Host() {
	for Case_ in [["http://127.0.0.1:8000/v1", "127.0.0.1:8000"], ["HTTPS://Host", "Host"], ["a+b.c-9://x:1/y", "x:1"],
			["127.0.0.1:8000/v1", "127.0.0.1:8000/v1"], ["9http://x", "9http://x"], ["see http://x", "see http://x"],
			["http:///v1", "http:///v1"]]
		AssertEqual(Case_[2], LocalServerMenuHost(Case_[1]), Case_[1])
}
Test("local server menu: the host is the authority of a configured URL", _LSMB_Host)

_LSMB_LabelOf() {
	Servers := Map("one", Map("label", "One"), "two", Map("label", "Two"), "text", "row")
	for Case_ in [[Map("server", "two"), "Two"], [Map("server", ""), "One"], [Map(), "One"], [0, "One"],
			[Map("server", "ghost"), "One"], [Map("server", "text"), "One"], [Map("server", 4), "One"]]
		AssertEqual(Case_[2], LocalServerMenuLabelOf(Servers, "one", Case_[1]))
}
Test("local server menu: a verdict is named after the server that answered", _LSMB_LabelOf)





; =====================================
; =====================================
; ======= 3/ Status Rows ==============
; =====================================
; =====================================

_LSMB_Nothing() {
	Fixture := _LSMB_Fixture()
	Rows := Fixture.Rows()
	AssertEqual(_LSMB_Header() . "/menu.llm.local_servers.none_detected/menu.llm.local_servers.rescan"
		. "/menu.llm.local_servers.other_address", _LSMB_Labels(Rows))
	AssertTrue(Rows[1]["separator"])
	AssertTrue(Rows[2]["disabled"])
	AssertTrue(Rows[3]["disabled"])
	AssertFalse(Rows[4]["disabled"])
	_LSMB_Run(Rows[4])
	Others := Rows[5]["items"]
	AssertEqual("One/Two", _LSMB_Labels(Others))
	for Row in Others {
		AssertFalse(Row["disabled"])
		_LSMB_Run(Row)
	}
	AssertEqual("rescan", Fixture.Seen[1])
	AssertEqual("address one", Fixture.Seen[2])
	AssertEqual("address two", Fixture.Seen[3])
	Fixture.Options["sweeping"] := true
	Rows := Fixture.Rows()
	AssertEqual("menu.llm.local_servers.searching|One, Two", Rows[3]["label"])
	AssertTrue(Rows[3]["disabled"])
}
Test("local server menu: with no server the menu says so and offers both ways out", _LSMB_Nothing)

_LSMB_Failed() {
	Fixture := _LSMB_Fixture([], Map("one", Map("status", "down"), "two", Map("status", "unavailable")))
	Rows := Fixture.Rows()
	AssertEqual(_LSMB_Header() . "/healthcheck.status.failed/menu.llm.local_servers.rescan"
		. "/menu.llm.local_servers.other_address", _LSMB_Labels(Rows))
	AssertTrue(Rows[3]["disabled"])
	Fixture := _LSMB_Fixture([], Map("one", Map("status", "down"), "two", Map()))
	AssertEqual("menu.llm.local_servers.none_detected", Fixture.Rows()[3]["label"])
}
Test("local server menu: an unavailable probe is a failure, not an absence", _LSMB_Failed)





; =====================================
; =====================================
; ======= 4/ Server Rows ==============
; =====================================
; =====================================

_LSMB_Running() {
	Fixture := _LSMB_Fixture(["one", "two"], Map("one", _LSMB_Up("m1", "m2"),
		"two", Map("status", "needs_key", "base_url", "http://127.0.0.1:2/v1", "models", [], "server", "one")))
	Rows := Fixture.Rows()
	AssertEqual(_LSMB_Header() . "/One 🖥️ — 127.0.0.1:1/menu.llm.local_servers.needs_key|One 🖥️ — 127.0.0.1:2"
		. "/menu.llm.local_servers.rescan/menu.llm.local_servers.other_address", _LSMB_Labels(Rows))
	Up := Rows[3]["items"], Locked := Rows[4]["items"]
	AssertEqual("m1/m2/-/menu.llm.local_servers.address|127.0.0.1:1/menu.llm.local_servers.api_key", _LSMB_Labels(Up))
	AssertEqual("menu.llm.local_servers.api_key/-/menu.llm.local_servers.address|127.0.0.1:2", _LSMB_Labels(Locked))
	AssertTrue(Up[3]["separator"])
	AssertTrue(Locked[2]["separator"])
	for Row in [Up[1], Up[2], Up[4], Up[5], Locked[1], Locked[3]] {
		AssertFalse(Row["disabled"])
		_LSMB_Run(Row)
	}
	Expected := ["select one m1", "select one m2", "address one", "key one", "key two", "address two"]
	AssertEqual(Expected.Length, Fixture.Seen.Length)
	for Index, Line in Expected
		AssertEqual(Line, Fixture.Seen[Index])
}
Test("local server menu: each row acts on its own server and model", _LSMB_Running)

_LSMB_InertRows() {
	Fixture := _LSMB_Fixture(["one", "two"], Map("one", _LSMB_Up("m1"),
		"two", Map("status", "needs_key", "base_url", "http://127.0.0.1:2/v1", "models", [])))
	Fixture.Options["inert"] := true
	Rows := Fixture.Rows()
	Found := [Rows[3]["items"][1], Rows[3]["items"][3], Rows[3]["items"][4], Rows[4]["items"][1],
		Rows[4]["items"][3], Rows[5], Rows[6]["items"][1], Rows[6]["items"][2]]
	for Row in Found {
		AssertTrue(Row["disabled"])
		AssertFalse(Row.Has("action"))
	}
}
Test("local server menu: an inert view offers no action at all", _LSMB_InertRows)

_LSMB_NoModels() {
	Fixture := _LSMB_Fixture(["one"], Map("one", _LSMB_Up()))
	Items := Fixture.Rows()[3]["items"]
	AssertEqual("menu.llm.local_servers.no_models/-/menu.llm.local_servers.address|127.0.0.1:1"
		. "/menu.llm.local_servers.api_key", _LSMB_Labels(Items))
	AssertTrue(Items[1]["disabled"])
}
Test("local server menu: a running server without a model says so", _LSMB_NoModels)





; =====================================
; =====================================
; ======= 5/ Checked Rows =============
; =====================================
; =====================================

_LSMB_Checked(Changes) {
	Fixture := _LSMB_Fixture(["one"], Map("one", _LSMB_Up("m1", "m2")))
	for Key, Value in Changes
		Fixture.Options[Key] := Value
	Row := Fixture.Rows()[3]
	return (Row["checked"] ? "1" : "0") . (Row["items"][1]["checked"] ? "1" : "0") . (Row["items"][2]["checked"] ? "1" : "0")
}

_LSMB_Provider() {
	AssertEqual("101", _LSMB_Checked(Map("active", Map("provider", "one", "model", "m2"))))
	AssertEqual("100", _LSMB_Checked(Map("active", Map("provider", "one", "model", "M1"))))
	AssertEqual("100", _LSMB_Checked(Map("active", Map("provider", "one"))))
	AssertEqual("000", _LSMB_Checked(Map("active", Map("provider", "two", "model", "m1"))))
	AssertEqual("000", _LSMB_Checked(Map("active", Map("model", "m1"))))
	AssertEqual("000", _LSMB_Checked(Map("active", 0)))
	AssertEqual("000", _LSMB_Checked(Map("backend", "ollama", "active", Map("provider", "one", "model", "m1"))))
}
Test("local server menu: only the active API server and model are checked", _LSMB_Provider)

_LSMB_EntryPort() {
	Active := Map("id", "e1", "provider", "one", "model", "m1")
	AssertEqual("110", _LSMB_Checked(Map("active", Active, "entry_id", (Id) => Id == "one" ? "e1" : "")))
	AssertEqual("000", _LSMB_Checked(Map("active", Active, "entry_id", (Id) => "e2")))
	AssertEqual("000", _LSMB_Checked(Map("active", Active, "entry_id", (Id) => 0)))
	AssertEqual("000", _LSMB_Checked(Map("active", Map("id", "", "model", "m1"), "entry_id", (Id) => "")))
	AssertEqual("000", _LSMB_Checked(Map("active", Map("provider", "one", "model", "m1"), "entry_id", (Id) => "e1")))
	AssertEqual("000", _LSMB_Checked(Map("active", Map("id", 7), "entry_id", (Id) => 7)), "an entry id is text")
	Thrown := ""
	try _LSMB_Checked(Map("active", Active, "entry_id", "e1"))
	catch TypeError as Refusal
		Thrown := Refusal.Message
	AssertEqual("Local server checked-state entry port must be callable.", Thrown)
}
Test("local server menu: an entry port decides the checked row by exact entry", _LSMB_EntryPort)
