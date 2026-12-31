; tests/unit/ai/servers/test_local_server_addresses.ahk

; ==============================================================================
; MODULE: Local Server Address Tests
; DESCRIPTION:
; Checks the address and key LocalServersOwner gives each row, from its entry, the
; typed fields and the port scan, and how rescans wait for that scan.
; The scripted ports load from test_local_server_sweep_contract.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Target Of A Row =======
; ==================================
; ==================================

_LSWC_AssertTarget(Target, EntryId, Provider, BaseUrl, Token, Source) {
	AssertEqual(EntryId, Target["entry_id"])
	AssertEqual(Provider, Target["provider"])
	AssertEqual(BaseUrl, Target["base_url"])
	AssertEqual(Token, Target["token"])
	AssertEqual(Source, Target["port_source"])
}

_LSWC_Targets(World) {
	Default := "http://127.0.0.1:9001/v1", Mine := "http://127.0.0.1:7777/v1"
	AssertEqual(false, World.Native.Target("ghost"), "an unknown server has no target")
	AssertEqual(0, World.Count("entry"), "and no private entry is read for it")
	AssertEqual(false, World.Native._TargetFromEntry("ghost", 0, 0))
	Target := World.Call("Target", "alpha")
	AssertEqual("alpha", Target["id"])
	_LSWC_AssertTarget(Target, "", "alpha", Default, "", "unscanned")
	World.Entries["alpha"] := _LSWC_Entry()
	Target := World.Native.Target("alpha")
	AssertEqual("alpha", Target["id"])
	_LSWC_AssertTarget(Target, "entry-1", "alpha", Default, "k", "unscanned")
	World.Entries["alpha"] := _LSWC_Entry("BaseUrl", "")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Default, "k", "unscanned")
	World.Entries["alpha"] := _LSWC_Entry("BaseUrl", Mine)
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Mine, "k", "user")
	; A scan moves the default address, never the user's own.
	Scanned := "http://127.0.0.1:8181/v1"
	World.Native.PortScans["alpha"] := Map("running", true, "base_url", Scanned, "source", "config")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Mine, "k", "user")
	World.Entries["alpha"] := _LSWC_Entry()
	_LSWC_AssertTarget(World.Native.Target("alpha"), "entry-1", "alpha", Scanned, "k", "config")
	World.Entries.Delete("alpha")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Scanned, "", "config")
	World.Native.PortScans["alpha"]["running"] := false
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Default, "", "")
	; Fields typed before the entry exists.
	World.Native.Pending["alpha"] := Map("token", "typed")
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Default, "typed", "")
	World.Native.Pending["alpha"] := Map("base_url", Mine)
	Target := World.Native.Target("alpha")
	AssertEqual("alpha", Target["id"])
	_LSWC_AssertTarget(Target, "", "alpha", Mine, "", "user")
	World.Native.Pending["alpha"]["token"] := "typed"
	_LSWC_AssertTarget(World.Native.Target("alpha"), "", "alpha", Mine, "typed", "user")
}
Test("local server sweep contract: a row's target follows its entry, typed fields and scan", _LSWC_With.Bind(_LSWC_Targets))

_LSWC_ForeignEntries(World) {
	for Changes in [["Id", 5], ["Provider", "beta"], ["BaseUrl", 5], ["Token", 5], ["Model", 5]] {
		World.Entries["alpha"] := _LSWC_Entry(Changes*)
		Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Target", "alpha"))
		AssertEqual("TypeError", Type(Err), Changes[1])
		AssertContains(Err.Message, "must come from the validated native API owner", Changes[1])
	}
}
Test("local server sweep contract: a malformed native entry is refused", _LSWC_With.Bind(_LSWC_ForeignEntries))

; A configured view is bound to one entry, one provider and a loopback address.
_LSWC_ConfiguredView(World) {
	Id := "configured:mine"
	World.Servers[Id] := Map("id", Id, "entry_id", "mine", "provider", "openai", "label", "Mine", "base_url", "http://127.0.0.1:5/v1")
	Valid := ["Id", "mine", "Provider", "openai", "BaseUrl", "http://127.0.0.1:5/other"]
	World.Entries[Id] := _LSWC_Entry(Valid*)
	_LSWC_AssertTarget(World.Native.Target(Id), "mine", "openai", "http://127.0.0.1:5/other", "k", "user")
	for Changes in [["Id", "other"], ["Provider", "openai_compat"], ["BaseUrl", "https://example.com/v1"]] {
		World.Entries[Id] := _LSWC_Entry(Valid*)
		World.Entries[Id].Set(Changes*)
		AssertEqual("TypeError", Type(_LSWC_Refusal(ObjBindMethod(World.Native, "Target", Id))), Changes[1])
	}
	; A view that lost its entry or its provider is not the entry named 0.
	for Name in ["entry_id", "provider"] {
		World.Entries[Id] := _LSWC_Entry(Valid*), World.Servers[Id] := World.Servers[Id].Clone()
		World.Entries[Id][Name == "entry_id" ? "Id" : "Provider"] := "0"
		Kept := World.Servers[Id].Delete(Name)
		Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Target", Id))
		AssertEqual("TypeError", Type(Err), "a view without " . Name)
		AssertContains(Err.Message, "must come from the validated native API owner", Name)
		World.Servers[Id][Name] := Kept
	}
}
Test("local server sweep contract: a configured view accepts only its own loopback entry", _LSWC_With.Bind(_LSWC_ConfiguredView))

_LSWC_BoundEntry(World) {
	Seen := []
	Verdict := {Value: 0}
	World.Native.Options["entry_bound"] := (Id, Source) => (Seen.Push(Id, Source), Verdict.Value)
	Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Target", "alpha"))
	AssertEqual("TypeError", Type(Err))
	AssertContains(Err.Message, "requires an originating source")
	Source := {Generation: 1}
	AssertEqual("", World.Native.Target("alpha", Source)["entry_id"], "a typed absence is no entry")
	AssertEqual("alpha", Seen[1])
	AssertTrue(Seen[2] == Source, "the receipt reaches the port")
	Verdict.Value := _LSWC_Entry()
	AssertEqual("entry-1", World.Native.Target("alpha", Source)["entry_id"])
	AssertEqual(0, World.Count("entry"), "the unbound port is not read")
	for Value in [1, "0", "", 0.0] {
		Verdict.Value := Value
		Err := _LSWC_Refusal(ObjBindMethod(World.Native, "Target", "alpha", Source))
		AssertEqual("TypeError", Type(Err))
		AssertContains(Err.Message, "must be a Map or false")
	}
}
Test("local server sweep contract: a receipt-bound entry needs its source and a typed verdict", _LSWC_With.Bind(_LSWC_BoundEntry))





; ============================
; ============================
; ======= 2/ Port Scan =======
; ============================
; ============================

_LSWC_ScanWorld(World) {
	World.Native.Options["scan_ports"] := ObjBindMethod(World, "Scan")
	World.Native.Options["discovery"] := Map("alpha", Map("process_names", ["alpha"]))
}

_LSWC_Running(Id, Port, Source := "listening") {
	return Map("id", Id, "running", true, "pids", [1], "base_url", "http://127.0.0.1:" . Port . "/v1",
		"port", Port, "source", Source, "detail", "", "needs_listeners", false)
}

_LSWC_Stopped(Id, Port) {
	return Map("id", Id, "running", false, "pids", [], "base_url", "http://127.0.0.1:" . Port . "/v1",
		"port", Port, "source", "", "detail", "no running process", "needs_listeners", false)
}

_LSWC_ScanJoins(World) {
	global LLM_LOCAL_SERVER_SCANS
	_LSWC_ScanWorld(World)
	Heard := []
	AssertEqual(true, World.Call("Rescan", (*) => Heard.Push("first")))
	AssertEqual(true, World.Native.Rescan((*) => Heard.Push("second")))
	AssertEqual(1, World.Scans.Length, "a rescan asked during the scan joins it")
	AssertEqual(0, World.Count("capture"), "no server is probed before the scan answers")
	Entries := World.Scans[1]["entries"]
	AssertEqual(1, Entries.Length, "a server without a descriptor is not looked for")
	AssertEqual("alpha", Entries[1]["id"])
	AssertEqual("alpha", Entries[1]["descriptor"]["process_names"][1])
	AssertEqual("http://127.0.0.1:9001/v1", Entries[1]["base_url"])
	Results := Map("alpha", _LSWC_Running("alpha", 8181))
	World.Scans[1]["done"].Call(Results)
	AssertEqual(2, World.Count("capture"), "each waiting rescan runs, the newest last")
	Last := World.Transport.Probes[World.Transport.Probes.Length]
	AssertEqual("alpha", Last["id"], "a server that cannot be looked for is not probed")
	AssertEqual("http://127.0.0.1:8181/v1", Last["target"]["base_url"])
	World.Transport.Answer(World.Transport.Probes.Length, 200, "m")
	AssertEqual(1, Heard.Length)
	AssertEqual("second", Heard[1], "the newest intent wins")
	Missing := LLM_LOCAL_SERVER_SCANS["beta"]
	AssertEqual("beta", Missing["id"])
	AssertEqual(false, Missing["running"])
	AssertEqual(0, Missing["pids"].Length)
	AssertEqual("http://127.0.0.1:9002/v1", Missing["base_url"])
	AssertEqual(0, Missing["port"])
	AssertEqual("", Missing["source"])
	AssertEqual("no discovery descriptor in local_servers.json", Missing["detail"])
	AssertEqual(false, Missing["needs_listeners"])
	AssertEqual(8181, LLM_LOCAL_SERVER_SCANS["alpha"]["port"], "requests outside the owner follow the scan")
	World.Scans[1]["done"].Call(Results)
	AssertEqual(2, World.Count("capture"), "a repeated answer starts no sweep")
	AssertEqual(true, World.Native.Rescan())
	AssertEqual(2, World.Scans.Length, "the next rescan scans again")
}
Test("local server sweep contract: rescans wait for one scan and follow its addresses", _LSWC_With.Bind(_LSWC_ScanJoins))

_LSWC_ScanRefused(World) {
	_LSWC_ScanWorld(World)
	World.Admitted := false
	AssertEqual(false, World.Native.Rescan())
	World.Admitted := true
	World.Change("paused")
	AssertEqual(false, World.Native.Rescan())
	Suspend(false)
	AssertEqual(0, World.Scans.Length)
	World.Arm("scan", 1, _LSWC_ThrowNow)
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(1, World.Errors.Length)
	AssertEqual("scan", World.Errors[1]["kind"])
	AssertEqual("ValueError", Type(World.Errors[1]["detail"]))
	AssertEqual(true, World.Native.Rescan(), "a failed scan is not waited for")
	AssertEqual(2, World.Scans.Length)
	World.Change("closed")
	AssertEqual(false, World.Native.Rescan())
	AssertEqual(2, World.Scans.Length)
}
Test("local server sweep contract: a refused or failed scan holds nothing", _LSWC_With.Bind(_LSWC_ScanRefused))

; A stopped server keeps the address the user gave it, and only that one is probed.
_LSWC_ScanAndUserAddress(World) {
	World.Native.PortScans := Map("alpha", _LSWC_Stopped("alpha", 9001), "beta", _LSWC_Stopped("beta", 9002))
	World.Entries["alpha"] := _LSWC_Entry("BaseUrl", "http://127.0.0.1:7777/v1")
	Lines := _LSSC_Logged(ObjBindMethod(World.Native, "Rescan"))
	AssertEqual(1, World.Transport.Probes.Length)
	AssertEqual("http://127.0.0.1:7777/v1", World.Transport.Probes[1]["target"]["base_url"])
	_LSSC_AssertLogged(Lines, "'alpha' probed at http://127.0.0.1:7777/v1 (address set by the user).")
	_LSSC_AssertLogged(Lines, "'beta' is not probed: no running process.")
	World.Native.PortScans["beta"] := _LSWC_Running("beta", 8182, "cli")
	Lines := _LSSC_Logged(ObjBindMethod(World.Native, "Rescan"))
	_LSSC_AssertLogged(Lines, "'beta' probed at http://127.0.0.1:8182/v1 (port from cli).")
}
Test("local server sweep contract: a stopped server is probed only at the user's address", _LSWC_With.Bind(_LSWC_ScanAndUserAddress))

_LSWC_NothingRunning(World) {
	World.Native.PortScans := Map("alpha", _LSWC_Stopped("alpha", 9001), "beta", _LSWC_Stopped("beta", 9002))
	Heard := []
	loop 2
		AssertEqual(true, World.Native.Rescan((*) => Heard.Push(1)))
	AssertEqual(0, World.Transport.Probes.Length)
	AssertEqual(2, World.Published.Length, "an empty sweep is published at once, each time")
	AssertEqual(2, Heard.Length)
	AssertEqual(false, World.Native.IsStale())
	AssertEqual(0, World.Native.Detected().Length)
	AssertEqual(0, World.Native.Result("alpha"))
}
Test("local server sweep contract: no running server publishes an empty sweep", _LSWC_With.Bind(_LSWC_NothingRunning))
