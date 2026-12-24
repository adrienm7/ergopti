; tests/unit/ai/servers/test_local_server_ports_boundaries.ahk

; ==============================================================================
; MODULE: Local Server Port Policy Boundary Tests
; DESCRIPTION:
; Boundary tables for the pure port-discovery policy: which catalogue discovery
; objects are refused and why, how process, lsof, ss and Windows listener rows
; are read, which command lines and settings files name a port, and how the
; listening ports of a running server are chosen.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Helpers ==================
; =====================================
; =====================================

_LSPB_Joined(Values) {
	Text := ""
	for Index, Value in Values
		Text .= (Index > 1 ? "|" : "") . Value
	return Text
}

_LSPB_Config(Changes := 0, Removed := "") {
	Config := Map("os", ["windows"], "dir", "~/.srv", "file", "s.json", "port_key", "server.port")
	if Changes is Map
		for Key, Value in Changes
			Config[Key] := Value
	if Removed != ""
		Config.Delete(Removed)
	return Config
}

_LSPB_Raw(Changes := 0) {
	Raw := Map("process_names", ["srv"])
	if Changes is Map
		for Key, Value in Changes
			Raw[Key] := Value
	return Raw
}

; The refusal a caller sees: no descriptor, and a reason naming the server.
_LSPB_Refused(Raw, Problem, Label) {
	Verdict := LocalServerPortsDescriptor("alpha", Raw)
	AssertEqual(0, Verdict["descriptor"], Label)
	AssertEqual(Problem, Verdict["problem"], Label)
}

_LSPB_Thrown(Callback, Label) {
	try Callback()
	catch ValueError as Refusal
		return Refusal
	throw Error(Label . " must be refused")
}

_LSPB_Descriptor(Changes := 0) {
	Descriptor := Map("process_names", ["srv"], "command_lines", [], "port_flags", ["--port", "-p"],
		"address_flags", ["--address"], "config_files", [])
	if Changes is Map
		for Key, Value in Changes
			Descriptor[Key] := Value
	return Descriptor
}

; A read_file seam over a literal file system; it records every path asked for.
_LSPB_Context(Files, Reads := 0, Os := "windows") {
	return Map("os", Os, "home", "/home/u", "decode_json", JsonParse,
		"read_file", _LSPB_Read.Bind(Files, Reads))
}

_LSPB_Read(Files, Reads, Path) {
	if Reads is Array
		Reads.Push(Path)
	return Files.Has(Path) ? Files[Path] : 0
}

_LSPB_Rows(Rows) {
	Text := ""
	for Row in Rows
		Text .= Row["pid"] . "@" . Row["host"] . "#" . Row["port"] . ";"
	return Text
}





; ======================================
; ======================================
; ======= 2/ Descriptor Refusals =======
; ======================================
; ======================================

_LSPB_DescriptorShape() {
	for Value in [0, "x", []]
		_LSPB_Refused(Value, "server 'alpha' has no discovery object", "not an object")
	for Key in ["process_names", "command_lines", "port_flags", "address_flags"] {
		for Value in ["srv", 4, Map(), [""], [4], ["ok", ""]]
			_LSPB_Refused(_LSPB_Raw(Map(Key, Value)), "server 'alpha' discovery." . Key . " is not a list of strings", Key)
	}
	_LSPB_Refused(Map(), "server 'alpha' declares no process name nor command line", "nothing to match")
	_LSPB_Refused(Map("process_names", [], "command_lines", [], "port_flags", ["--port"]),
		"server 'alpha' declares no process name nor command line", "empty lists")
	Verdict := LocalServerPortsDescriptor("alpha", Map("command_lines", ["srv.py"]))
	AssertEqual("", Verdict["problem"], "a command line alone is enough")
	AssertEqual("srv.py", Verdict["descriptor"]["command_lines"][1])
	AssertEqual(0, Verdict["descriptor"]["process_names"].Length)
	AssertEqual(0, Verdict["descriptor"]["config_files"].Length)
	Verdict := LocalServerPortsDescriptor("alpha", _LSPB_Raw(Map("port_flags", ["-p"], "address_flags", ["-a"])))
	AssertEqual("srv", Verdict["descriptor"]["process_names"][1])
	AssertEqual("-p", Verdict["descriptor"]["port_flags"][1])
	AssertEqual("-a", Verdict["descriptor"]["address_flags"][1])
	_LSPB_Refused(_LSPB_Raw(Map("config_files", Map())), "server 'alpha' discovery.config_files is not a list", "object")
}
Test("local server ports: a malformed discovery object is refused with its reason", _LSPB_DescriptorShape)

_LSPB_ConfigRefusals() {
	Table := [
		["not an object", "x"],
		["no os", _LSPB_Config(0, "os")],
		["os not a list", _LSPB_Config(Map("os", "windows"))],
		["empty os", _LSPB_Config(Map("os", []))],
		["empty os name", _LSPB_Config(Map("os", [""]))],
		["unknown os", _LSPB_Config(Map("os", ["bsd"]))],
		["capitalised os", _LSPB_Config(Map("os", ["Windows"]))],
		["one unknown os among known", _LSPB_Config(Map("os", ["linux", "bsd"]))],
		["no dir", _LSPB_Config(0, "dir")],
		["numeric dir", _LSPB_Config(Map("dir", 4))],
		["empty dir", _LSPB_Config(Map("dir", ""))],
		["no file", _LSPB_Config(0, "file")],
		["numeric file", _LSPB_Config(Map("file", 4))],
		["empty file", _LSPB_Config(Map("file", ""))],
		["no port key", _LSPB_Config(0, "port_key")],
		["numeric port key", _LSPB_Config(Map("port_key", 4))],
		["empty port key", _LSPB_Config(Map("port_key", ""))],
		["port key starting with a dot", _LSPB_Config(Map("port_key", ".port"))],
		["port key with a space", _LSPB_Config(Map("port_key", "server port"))],
		["port key with a dash", _LSPB_Config(Map("port_key", "server-port"))],
		["empty dir_file", _LSPB_Config(Map("dir_file", ""))],
		["numeric dir_file", _LSPB_Config(Map("dir_file", 4))],
		["empty key_key", _LSPB_Config(Map("key_key", ""))],
		["numeric key_key", _LSPB_Config(Map("key_key", 4))],
		["key_key with a space", _LSPB_Config(Map("key_key", "api key"))],
		["key_key starting with a dot", _LSPB_Config(Map("key_key", ".key"))]]
	for Row_ in Table
		_LSPB_Refused(_LSPB_Raw(Map("config_files", [_LSPB_Config(), Row_[2]])),
			"server 'alpha' discovery.config_files[2] is malformed", Row_[1])
}
Test("local server ports: each malformed settings file declaration is refused by its position", _LSPB_ConfigRefusals)

_LSPB_ConfigAccepted() {
	Configs := [
		_LSPB_Config(Map("os", ["macos"])),
		_LSPB_Config(Map("os", ["linux"])),
		_LSPB_Config(Map("os", ["windows"])),
		_LSPB_Config(Map("os", ["macos", "linux", "windows"], "port_key", "p")),
		_LSPB_Config(Map("dir_file", "~/.pointer", "key_key", "auth.api_key"))]
	Verdict := LocalServerPortsDescriptor("alpha", _LSPB_Raw(Map("config_files", Configs)))
	AssertEqual("", Verdict["problem"])
	AssertEqual(5, Verdict["descriptor"]["config_files"].Length)
	for Index, Config in Configs
		AssertTrue(Verdict["descriptor"]["config_files"][Index] == Config, "declarations keep their order")
}
Test("local server ports: every well-formed settings file declaration is kept", _LSPB_ConfigAccepted)





; =====================================
; =====================================
; ======= 3/ Machine Readings =========
; =====================================
; =====================================

_LSPB_Processes() {
	Rows := LocalServerPortsParseProcesses("  12   C:\a b\srv.exe --x  `r`n13 srv`n14 `nabc 15`n16`n`n 0 idle")
	AssertEqual(3, Rows.Length, "a row needs a pid and a command")
	AssertEqual(12, Rows[1]["pid"])
	Assert(Rows[1]["pid"] is Integer, "pids are integers")
	AssertEqual("C:\a b\srv.exe --x", Rows[1]["command"])
	AssertEqual(13, Rows[2]["pid"])
	AssertEqual("srv", Rows[2]["command"])
	AssertEqual(0, Rows[3]["pid"])
	AssertEqual("idle", Rows[3]["command"])
}
Test("local server ports: process rows are trimmed pid and command pairs", _LSPB_Processes)

_LSPB_Listeners() {
	Text := " 7 127.0.0.1 1 `r`n8 [::1] 65535`n9 0.0.0.0 0`n10 0.0.0.0 65536`n11 0.0.0.0`n12 0.0.0.0 80 extra`nx 0.0.0.0 80"
	Rows := LocalServerPortsParseListeners(Text)
	AssertEqual("7@127.0.0.1#1;8@[::1]#65535;", _LSPB_Rows(Rows))
	Assert(Rows[1]["pid"] is Integer && Rows[1]["port"] is Integer, "typed rows")
}
Test("local server ports: Windows listener rows keep only real TCP ports", _LSPB_Listeners)

_LSPB_Lsof() {
	Text := "n127.0.0.1:1111`np41`nn127.0.0.1:1`nn*:65535 (LISTEN)`nn127.0.0.1:0`nn127.0.0.1:65536`nnnot-an-address`nn`n"
		. "f12`npjunk`nP99`nN127.0.0.1:2222`nn[::1]:8000`r`np0`nn127.0.0.1:3333`np42`nnlocalhost:4444"
	AssertEqual("41@127.0.0.1#1;41@*#65535;41@[::1]#8000;42@localhost#4444;",
		_LSPB_Rows(LocalServerPortsParseLsof(Text)))
}
Test("local server ports: lsof rows belong to the last valid process", _LSPB_Lsof)

_LSPB_Ss() {
	Text := 'LISTEN 0 128 127.0.0.1:8000 0.0.0.0:* users:(("a",pid=5,fd=3),("b",pid=6,fd=4))`n'
		. 'LISTEN 0 128 [::1]:1 pid=7`n'
		. 'LISTEN 0 128 *:65535 pid=8`n'
		. 'LISTEN 0 128 127.0.0.1:0 pid=9`n'
		. 'LISTEN 0 128 127.0.0.1:65536 pid=10`n'
		. 'LISTEN 0 128 no-port pid=11`n'
		. 'LISTEN 0 pid=12`n'
		. 'LISTEN 0 128 127.0.0.1:9000 0.0.0.0:*`n'
		. '`n'
		. 'LISTEN pid=13 128 127.0.0.1:9001'
	AssertEqual("5@127.0.0.1#8000;6@127.0.0.1#8000;7@[::1]#1;8@*#65535;13@127.0.0.1#9001;",
		_LSPB_Rows(LocalServerPortsParseSs(Text)))
}
Test("local server ports: ss rows are read from the fourth column and every owner", _LSPB_Ss)





; =====================================
; =====================================
; ======= 4/ Command Lines ============
; =====================================
; =====================================

_LSPB_Matches() {
	Descriptor := _LSPB_Descriptor(Map("command_lines", ["serve.py", "-m mod"]))
	for Command in ["srv", "srv --port 1", "/usr/bin/srv", "C:\a\srv.exe", "SRV.EXE -v", "xsrv /opt/srv",
			"srvx \srv", "python /x/SERVE.py --a", "python -m mod"]
		AssertTrue(LocalServerPortsMatches(Descriptor, Command), Command)
	for Command in ["", "xsrv", "srvx", "/srv/other", "run srv", "srv.exe.bak", "xsrv.exe", "serve", "python -mmod"]
		AssertFalse(LocalServerPortsMatches(Descriptor, Command), Command)
}
Test("local server ports: a process name matches only a whole executable name", _LSPB_Matches)

_LSPB_Valid() {
	for Row_ in [[1, 1], [65535, 65535], [65536, 0], [0, 0], [-1, 0], ["1", 1], ["65535", 65535], ["65536", 0],
			["0", 0], ["00080", 80], ["000080", 0], ["80a", 0], ["a80", 0], [" 80", 0], ["", 0], [80.0, 0],
			[Map(), 0]] {
		Port := _LocalServerPortsValid(Row_[1])
		AssertEqual(Row_[2], Port, _DescribeValue(Row_[1]))
		Assert(Port is Integer, "a port is an integer: " . _DescribeValue(Row_[1]))
	}
}
Test("local server ports: only integers from 1 to 65535 are ports", _LSPB_Valid)

_LSPB_Command() {
	Descriptor := _LSPB_Descriptor()
	Table := [
		["srv --port 8181", 8181, "--port"],
		["srv -p 8182", 8182, "-p"],
		["srv --port=8183", 8183, "--port"],
		["srv -p=8184", 8184, "-p"],
		["srv --address 127.0.0.1:9000", 9000, "--address"],
		["srv --address=[::]:9001", 9001, "--address"],
		["srv --address :9002", 9002, "--address"],
		["srv --port 0 --port 65535", 65535, "--port"],
		["srv --port x --address h:1", 1, "--address"],
		["srv --address h:2 --port 3", 2, "--address"]]
	for Row_ in Table {
		Found := _LocalServerPortsFromCommand(Descriptor, Row_[1])
		Assert(Found is Map, Row_[1])
		AssertEqual(Row_[2], Found["port"], Row_[1])
		AssertEqual(Row_[3], Found["flag"], Row_[1])
	}
	for Command in ["srv", "srv --port", "srv 8181", "srv --port=0", "srv --port=65536", "srv --portx 8181",
			"srv --porting=8181", "srv x--port=8181", "srv --PORT 8181", "srv --PORT=8181", "srv --address 9000",
			"srv --address=host", "srv --address h:9000x", "srv --port= 8181", "--port:8181 --port"]
		AssertEqual(0, _LocalServerPortsFromCommand(Descriptor, Command), Command)
}
Test("local server ports: a command line names its port through a declared flag", _LSPB_Command)





; =====================================
; =====================================
; ======= 5/ Settings Files ===========
; =====================================
; =====================================

_LSPB_Expand() {
	for Row_ in [["~", "/h"], ["~/a/b", "/h/a/b"], ["~/", "/h/"], ["~a", "~a"], ["/x/~", "/x/~"], ["/x", "/x"]]
		AssertEqual(Row_[2], _LocalServerPortsExpand(Row_[1], "/h"), Row_[1])
}
Test("local server ports: only a leading home shortcut is expanded", _LSPB_Expand)

_LSPB_Setting(Text, Port, Problem, Label) {
	Read := _LocalServerPortsFromConfig(_LSPB_Config(), _LSPB_Context(Map("/home/u/.srv/s.json", Text)))
	AssertEqual(Port, Read["port"], Label)
	AssertEqual(Problem, Read["problem"], Label)
	AssertEqual("/home/u/.srv/s.json", Read["path"], Label)
}

_LSPB_Settings() {
	_LSPB_Setting('{"server":{"port":8181}}', 8181, "", "a number")
	_LSPB_Setting('{"server":{"port":"8182"}}', 8182, "", "a numeric string")
	_LSPB_Setting('not json', 0, "malformed JSON", "unparsable")
	_LSPB_Setting('[1]', 0, "malformed JSON", "not an object")
	_LSPB_Setting('4', 0, "malformed JSON", "a scalar")
	_LSPB_Setting('{}', 0, "", "absent section")
	_LSPB_Setting('{"server":{}}', 0, "", "absent key")
	_LSPB_Setting('{"server":{"port":""}}', 0, "", "empty value")
	_LSPB_Setting('{"server":4}', 0, "", "a scalar section")
	_LSPB_Setting('{"server":{"port":0}}', 0, "server.port is not a TCP port", "zero")
	_LSPB_Setting('{"server":{"port":65536}}', 0, "server.port is not a TCP port", "too large")
	_LSPB_Setting('{"server":{"port":"http"}}', 0, "server.port is not a TCP port", "a word")
	Missing := _LocalServerPortsFromConfig(_LSPB_Config(), _LSPB_Context(Map()))
	AssertEqual(0, Missing["port"])
	AssertEqual("", Missing["problem"], "an absent file is not a fault")
	AssertEqual("/home/u/.srv/s.json", Missing["path"])
}
Test("local server ports: a settings file yields its port or says why not", _LSPB_Settings)

_LSPB_Moved() {
	Config := _LSPB_Config(Map("dir", "/default/", "dir_file", "~/.pointer"))
	for Row_ in [["  ~/moved/  `r`n", "/home/u/moved/s.json"], ["/abs`t`n", "/abs/s.json"],
			["", "/default/s.json"], [" `t`r`n", "/default/s.json"], [0, "/default/s.json"]] {
		Files := Map()
		if Row_[1] is String
			Files["/home/u/.pointer"] := Row_[1]
		Reads := []
		Read := _LocalServerPortsFromConfig(Config, _LSPB_Context(Files, Reads))
		AssertEqual(Row_[2], Read["path"])
		AssertEqual("/home/u/.pointer|" . Row_[2], _LSPB_Joined(Reads), "the pointer is read before the settings")
	}
}
Test("local server ports: a pointer file moves the settings folder", _LSPB_Moved)

_LSPB_WithPort() {
	for Row_ in [["http://127.0.0.1:8000/v1", "http://127.0.0.1:9/v1"], ["https://localhost/v1", "https://localhost:9/v1"],
			["http://[::1]:8000/v1", "http://[::1]:9/v1"], ["http://host:1", "http://host:9"]]
		AssertEqual(Row_[2], LocalServerPortsWithPort(Row_[1], 9), Row_[1])
	AssertEqual("http://[::1]:9/v1", LocalServerPortsWithPort("http://127.0.0.1:8000/v1", 9, "[::1]"))
	for Url in ["ftp://h:1/v1", "http:///v1", "x http://h:1", ""] {
		Refusal := _LSPB_Thrown(LocalServerPortsWithPort.Bind(Url, 9), Url)
		AssertEqual("Catalogue base_url has no host.", Refusal.Message)
		AssertEqual("LocalServerPortsWithPort", Refusal.What, "the refusal names its owner")
		AssertEqual(Url, Refusal.Extra)
	}
}
Test("local server ports: a catalogue URL takes the discovered port", _LSPB_WithPort)

_LSPB_DefaultPort() {
	for Row_ in [["http://127.0.0.1:1/v1", 1], ["https://h:65535", 65535]] {
		Port := LocalServerPortsDefaultPort(Row_[1])
		AssertEqual(Row_[2], Port, Row_[1])
		Assert(Port is Integer)
	}
	for Url in ["http://h/v1", "http://h:0/v1", "http://h:65536/v1", "h:80", "x http://h:80", "http://h/a:80"] {
		Refusal := _LSPB_Thrown(LocalServerPortsDefaultPort.Bind(Url), Url)
		AssertEqual("Catalogue base_url names no port.", Refusal.Message)
		AssertEqual("LocalServerPortsDefaultPort", Refusal.What, "the refusal names its owner")
		AssertEqual(Url, Refusal.Extra)
	}
}
Test("local server ports: a catalogue URL must name its default port", _LSPB_DefaultPort)





; =====================================
; =====================================
; ======= 6/ Resolution ===============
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
; ======= 7/ Listening Ports ==========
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





; ======================================
; ======================================
; ======= 8/ Line And Word Edges =======
; ======================================
; ======================================

_LSPB_LineEdges() {
	AssertEqual("7@127.0.0.1#1;", _LSPB_Rows(LocalServerPortsParseLsof("p7`r`nn127.0.0.1:1`r`n")),
		"a carriage return does not hide the process")
	AssertEqual("3@127.0.0.1#5;", _LSPB_Rows(LocalServerPortsParseSs("L 0 128 127.0.0.1:5 pid=3")),
		"the first column counts even when one character long")
	AssertEqual("4@127.0.0.1#5;", _LSPB_Rows(LocalServerPortsParseSs("pid=4 0 128 127.0.0.1:5")),
		"the owner is found anywhere on the line")
	Found := _LocalServerPortsFromCommand(_LSPB_Descriptor(), "--port 7")
	Assert(Found is Map, "the first word of a command is read whole")
	AssertEqual(7, Found["port"])
}
Test("local server ports: rows and command lines are read from their first character", _LSPB_LineEdges)
