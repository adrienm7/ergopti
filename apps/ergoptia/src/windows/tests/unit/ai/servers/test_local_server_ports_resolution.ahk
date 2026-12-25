; tests/unit/ai/servers/test_local_server_ports_resolution.ahk

; ==============================================================================
; MODULE: Local Server Port Resolution Tests
; DESCRIPTION:
; How one server is resolved from the process list and its settings files, and
; how the listening ports of a running server are chosen.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Resolution ===============
; =====================================
; =====================================

_LSPB_Result(Result, Running, Port, Source, Detail, Url, Listeners) {
	AssertEqual("alpha", Result["id"])
	AssertEqual(Running, Result["running"], "running")
	AssertEqual(Port, Result["port"], "port")
	AssertEqual(Source, Result["source"], "source")
	AssertEqual(Detail, Result["detail"], "detail")
	AssertEqual(Url, Result["base_url"], "base_url")
	AssertEqual(Listeners, Result["needs_listeners"], "needs_listeners")
}

_LSPB_Resolve(Descriptor, Commands, Context) {
	Processes := []
	for Index, Command in Commands
		Processes.Push(Map("pid", 100 + Index, "command", Command))
	return LocalServerPortsResolve("alpha", Descriptor, "http://127.0.0.1:8000/v1", Processes, Context)
}

_LSPB_ResolveProcesses() {
	Descriptor := _LSPB_Descriptor(Map("config_files", [_LSPB_Config()]))
	Context := _LSPB_Context(Map("/home/u/.srv/s.json", '{"server":{"port":8181}}'))
	Result := _LSPB_Resolve(Descriptor, ["other --port 1"], Context)
	_LSPB_Result(Result, false, 8000, "", "no running process", "http://127.0.0.1:8000/v1", false)
	AssertEqual(0, Result["pids"].Length)
	Result := _LSPB_Resolve(Descriptor, ["srv", "other", "srv --port 9100", "srv --port 9200"], Context)
	_LSPB_Result(Result, true, 9100, "cli", "--port", "http://127.0.0.1:9100/v1", false)
	AssertEqual("101|103|104", _LSPB_Joined(Result["pids"]))
	Result := _LSPB_Resolve(Descriptor, ["srv"], Context)
	_LSPB_Result(Result, true, 8181, "config", "/home/u/.srv/s.json", "http://127.0.0.1:8181/v1", false)
}
Test("local server ports: a running server's port comes from its command before its settings", _LSPB_ResolveProcesses)

_LSPB_ConfigOrder() {
	Files := Map("/home/u/a/s.json", "nope", "/home/u/b/s.json", '{"server":{}}', "/home/u/c/s.json", '{"server":{"port":7}}',
		"/home/u/d/s.json", '{"server":{"port":8}}', "/home/u/l/s.json", '{"server":{"port":6}}')
	Linux := _LSPB_Config(Map("os", ["linux"], "dir", "~/l"))
	A := _LSPB_Config(Map("dir", "~/a")), B := _LSPB_Config(Map("os", ["macos", "windows"], "dir", "~/b"))
	C := _LSPB_Config(Map("dir", "~/c")), D := _LSPB_Config(Map("dir", "~/d"))
	Reads := []
	Result := _LSPB_Resolve(_LSPB_Descriptor(Map("config_files", [Linux, A, B, C, D])), ["srv"], _LSPB_Context(Files, Reads))
	_LSPB_Result(Result, true, 7, "config", "/home/u/c/s.json", "http://127.0.0.1:7/v1", false)
	AssertEqual("/home/u/a/s.json|/home/u/b/s.json|/home/u/c/s.json", _LSPB_Joined(Reads), "another system's file is not read")
	Result := _LSPB_Resolve(_LSPB_Descriptor(Map("config_files", [A, Linux, B])), ["srv"], _LSPB_Context(Files))
	_LSPB_Result(Result, true, 8000, "", "/home/u/a/s.json: malformed JSON; /home/u/b/s.json: no port",
		"http://127.0.0.1:8000/v1", true)
	Result := _LSPB_Resolve(_LSPB_Descriptor(), ["srv"], _LSPB_Context(Files))
	_LSPB_Result(Result, true, 8000, "", "", "http://127.0.0.1:8000/v1", true)
}
Test("local server ports: the first settings file of this system that names a port wins", _LSPB_ConfigOrder)

_LSPB_Unlisted() {
	Run := (Descriptor, Files) => LocalServerPortsResolveUnlisted("alpha", Descriptor,
		"http://127.0.0.1:8000/v1", _LSPB_Context(Files))
	Result := Run(_LSPB_Descriptor(), Map())
	_LSPB_Result(Result, true, 8000, "default", "process list unreadable", "http://127.0.0.1:8000/v1", false)
	AssertEqual(0, Result["pids"].Length)
	WithConfig := _LSPB_Descriptor(Map("config_files", [_LSPB_Config()]))
	_LSPB_Result(Run(WithConfig, Map()), true, 8000, "default",
		"process list unreadable; /home/u/.srv/s.json: no port", "http://127.0.0.1:8000/v1", false)
	_LSPB_Result(Run(WithConfig, Map("/home/u/.srv/s.json", '{"server":{"port":8181}}')), true, 8181, "config",
		"/home/u/.srv/s.json; process list unreadable", "http://127.0.0.1:8181/v1", false)
}
Test("local server ports: without a process list the settings port or the default is probed", _LSPB_Unlisted)





; =====================================
; =====================================
; ======= 2/ Listening Ports ==========
; =====================================
; =====================================

_LSPB_Pending(Detail := "") {
	return Map("id", "alpha", "running", true, "pids", [5, 6], "base_url", "http://127.0.0.1:8000/v1",
		"port", 8000, "source", "", "detail", Detail, "needs_listeners", true)
}

_LSPB_Row(Pid, Port, Host := "127.0.0.1") {
	return Map("pid", Pid, "host", Host, "port", Port)
}

_LSPB_Apply(Listeners, Port, Detail, Url) {
	Result := _LSPB_Pending()
	Returned := LocalServerPortsApplyListeners(Result, Listeners)
	Assert(Returned == Result, "the completed result is the one handed in")
	_LSPB_Result(Result, true, Port, "listening", Detail, Url, false)
}

_LSPB_Choose() {
	_LSPB_Apply([_LSPB_Row(5, 9100), _LSPB_Row(6, 9050), _LSPB_Row(7, 8000)], 9050,
		"listening on 9050,9100", "http://127.0.0.1:9050/v1")
	_LSPB_Apply([_LSPB_Row(5, 7000), _LSPB_Row(6, 8000), _LSPB_Row(6, 9000)], 8000,
		"listening on 7000,8000,9000", "http://127.0.0.1:8000/v1")
	_LSPB_Apply([_LSPB_Row(5, 9100, "[::1]"), _LSPB_Row(6, 9100, "::1"), _LSPB_Row(5, 9200)], 9100,
		"listening on 9100,9200", "http://[::1]:9100/v1")
	for Rows in [[_LSPB_Row(5, 9100, "[::1]"), _LSPB_Row(6, 9100)], [_LSPB_Row(5, 9100), _LSPB_Row(6, 9100, "::1")],
			[_LSPB_Row(5, 9100, "::")]]
		_LSPB_Apply(Rows, 9100, "listening on 9100", "http://127.0.0.1:9100/v1")
}
Test("local server ports: the listened default wins, else the lowest port, over IPv6 when alone", _LSPB_Choose)

_LSPB_NoListener() {
	for Row_ in [[[], "", "no listening port"], [[_LSPB_Row(7, 9)], "why", "no listening port; why"],
			[0, "", "listening ports unread"], [0, "why", "listening ports unread; why"]] {
		Result := _LSPB_Pending(Row_[2])
		Assert(LocalServerPortsApplyListeners(Result, Row_[1]) == Result)
		_LSPB_Result(Result, true, 8000, "default", Row_[3], "http://127.0.0.1:8000/v1", false)
	}
}
Test("local server ports: without a listening port the default is probed and explained", _LSPB_NoListener)

_LSPB_Settled() {
	Result := _LSPB_Pending("kept")
	Result["needs_listeners"] := false, Result["source"] := "config"
	Assert(LocalServerPortsApplyListeners(Result, [_LSPB_Row(5, 9100)]) == Result)
	_LSPB_Result(Result, true, 8000, "config", "kept", "http://127.0.0.1:8000/v1", false)
}
Test("local server ports: a settled result ignores the listening ports", _LSPB_Settled)
