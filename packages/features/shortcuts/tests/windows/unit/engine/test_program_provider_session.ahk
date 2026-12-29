; tests/unit/shortcuts/engine/test_program_provider_session.ahk

; ==============================================================================
; MODULE: Program Provider Session Tests
; DESCRIPTION:
; A provider list is discovered from the ports' own receipts, invalidated by any
; change, and resolved to a program only while every receipt still holds. The
; ports are stand-ins: nothing is listed, opened or run.
; ==============================================================================

#Requires AutoHotkey v2.0

_PPS_Test(Name, Body) {
	Test("program provider session: " . Name . " (program-provider-session)", Body)
}

_PPS_Provider(Id, Mode, Extensions, Commands, Prefix := "[]") {
	return '{"id":"' . Id . '","mode":"' . Mode . '","extensions":' . Extensions
		. ',"commands":{"ahk":' . Commands . '},"prefix":' . Prefix . '}'
}

_PPS_Catalogue() {
	return '{"version":1,"providers":['
		. _PPS_Provider("python", "script", '["py"]', '["python3.exe"]', '["-X","utf8"]') . ","
		. _PPS_Provider("powershell", "script", '["ps"]', '["pwsh.exe"]') . ","
		. _PPS_Provider("executable", "executable", '["exe"]', '[]') . ']}'
}

_PPS_File(Token, Readable := 1, Executable := 0) {
	return Map("kind", "file", "token", Token, "readable", Readable, "executable", Executable)
}

; A private folder and one interpreter. Step, when set, runs at each port call
; as Step(Port, Count) and may answer in the port's place.
class _PPS_World {
	__New(Names := 0) {
		this.Route := "C:\w"
		this.Tool := "C:\t\python3.exe"
		this.Names := IsObject(Names) ? Names : ["b.py", "a.exe", "c.txt"]
		this.Items := Map()
		this.Items.CaseSense := "On"
		this.Items["C:\w"] := Map("kind", "directory", "token", "dir")
		this.Items[this.Tool] := _PPS_File("tool", 1, 1)
		for Name in this.Names
			if Name is String
				this.Items["C:\w\" . Name] := _PPS_File("t:" . Name, 1, SubStr(Name, -4) == ".exe" ? 1 : 0)
		this.Truncated := false
		this.Target := Map("executable", this.Tool, "token", "tool")
		this.Listed := 0
		this.Retired := true
		this.Step := 0
		this.Counts := Map("route", 0, "identity", 0, "interpreter", 0, "list", 0, "retire", 0)
		this.Asked := []
		this.Session := ProgramProviderSession(_PPS_Catalogue(), Map(
			"route", (*) => this._Port("route", this.Route),
			"identity", (Path) => this._Port("identity", this.Items.Has(Path) ? this.Items[Path]
				: Map("kind", "missing", "token", "none")),
			"interpreter", (Commands, Id) => this._Interpreter(Commands, Id),
			"list", (Path, Limit) => this._List(Path, Limit),
			"retire", (*) => this._Port("retire", this.Retired)))
	}
	_Port(Name, Answer) {
		this.Counts[Name] += 1
		if IsObject(this.Step) {
			Other := this.Step.Call(Name, this.Counts[Name], Answer)
			if !(Other is String) || Other != "keep"
				return Other
		}
		return Answer
	}
	_Interpreter(Commands, Id) {
		this.Asked.Push(Id . ":" . Commands[1])
		return this._Port("interpreter", Id == "python" ? this.Target : 0)
	}
	_List(Path, Limit) {
		this.ListedAt := Path . "|" . Limit
		return this._Port("list", IsObject(this.Listed) ? this.Listed
			: Map("names", this.Names, "truncated", this.Truncated))
	}
}

_PPS_Labels(Packet) {
	Text := ""
	for Choice in Packet["choices"]
		Text .= Choice["label"] . "=" . Choice["provider"] . ";"
	return Text
}

_PPS_Construction() {
	Ports := Map()
	for Name in ["route", "identity", "interpreter", "list", "retire"]
		Ports[Name] := (*) => true
	AssertThrows(() => ProgramProviderSession("not json", Ports), "no catalogue")
	AssertThrows(() => ProgramProviderSession(_PPS_Catalogue(), {}), "no port table")
	for Name in ["route", "identity", "interpreter", "list", "retire"] {
		Partial := Ports.Clone()
		Partial.Delete(Name)
		Message := ""
		try ProgramProviderSession(_PPS_Catalogue(), Partial)
		catch TypeError as Err
			Message := Err.Message
		AssertContains(Message, "ownership ports", Name)
	}
	Session := ProgramProviderSession(_PPS_Catalogue(), Ports)
	AssertEqual(0, Session.Generation)
	AssertEqual(0, Session.Current)
	AssertEqual(false, Session.Busy)
	Ports["retire"] := (*) => false
	AssertEqual(true, Session.Invalidate(), "a session keeps the ports it was given")
}
_PPS_Test("a session needs a catalogue and every port", _PPS_Construction)

_PPS_Retirement() {
	World := _PPS_World()
	Session := World.Session
	Assert(Session.Discover() is Map)
	for Receipt in [true, false, "1", 2, "yes"] {
		World.Retired := Receipt
		Before := Session.Generation
		AssertEqual(A_Index == 1, !!Session.Invalidate(), "receipt " . A_Index)
		AssertEqual(Before + 1, Session.Generation)
		AssertEqual(0, Session.Current)
	}
	World.Step := (*) => _PPS_Raise()
	AssertEqual(false, Session.Invalidate())
}
_PPS_Raise() {
	throw Error("port refused")
}
_PPS_Test("invalidation withdraws the list and reports the retirement", _PPS_Retirement)

_PPS_Discovery() {
	World := _PPS_World(["z.py", "UP.PY", "a.exe", "noext", "plain.txt", "locked.py", "s.ps", "x.exe", "sub"])
	World.Items["C:\w\noext"]["executable"] := 1
	World.Items["C:\w\locked.py"]["readable"] := 0
	World.Items["C:\w\s.ps"]["executable"] := 1
	World.Items["C:\w\x.exe"]["executable"] := 0
	World.Items["C:\w\sub"] := Map("kind", "directory", "token", "sub")
	Packet := World.Session.Discover()
	Assert(Packet is Map)
	AssertEqual("UP.PY=python;a.exe=executable;noext=executable;z.py=python;", _PPS_Labels(Packet),
		"case-sensitive order; only what can run is offered")
	AssertEqual(false, Packet["truncated"])
	States := ""
	for State in Packet["providers"]
		States .= State["id"] . "=" . State["available"] . ";"
	AssertEqual("python=1;powershell=0;executable=1;", States)
	Asked := ""
	for Entry in World.Asked
		Asked .= Entry . ";"
	AssertEqual("python:python3.exe;powershell:pwsh.exe;", Asked, "a direct program needs no interpreter")
	AssertEqual("C:\w|256", World.ListedAt)
	Epoch := World.Session.Generation
	for Choice in Packet["choices"]
		AssertEqual(Epoch . ":" . A_Index, Choice["key"])
	AssertEqual(false, World.Session.Busy)
	World.Route := "C:\w\/\"
	World.Session.Discover()
	AssertEqual("C:\w|256", World.ListedAt, "trailing separators are not part of the folder")
	AssertEqual(Epoch + 1, World.Session.Generation)
}
_PPS_Test("discovery offers what can run, by name", _PPS_Discovery)

_PPS_Bounds() {
	Names := []
	loop 64
		Names.Push(Format("f{:03}.py", A_Index))
	Packet := _PPS_World(Names).Session.Discover()
	AssertEqual(64, Packet["choices"].Length)
	AssertEqual(false, Packet["truncated"])
	Names.Push("g.py")
	Packet := _PPS_World(Names).Session.Discover()
	AssertEqual(64, Packet["choices"].Length)
	AssertEqual(true, Packet["truncated"])
	AssertEqual("f064.py", Packet["choices"][64]["label"])
	World := _PPS_World()
	World.Truncated := true
	AssertEqual(true, World.Session.Discover()["truncated"], "a cut listing is said so")
	Names := []
	loop 256
		Names.Push(Format("n{:03}.txt", A_Index))
	Assert(_PPS_World(Names).Session.Discover() is Map, "the scan bound is inclusive")
	Names.Push("n257.txt")
	AssertEqual(false, _PPS_World(Names).Session.Discover())
	Long := ""
	loop 4093
		Long .= "a"
	Assert(_PPS_World([Long . ".py"]).Session.Discover() is Map, "a 4096 byte name")
	AssertEqual(false, _PPS_World([Long . "a.py"]).Session.Discover())
}
_PPS_Test("the scan, the list and a name are bounded", _PPS_Bounds)

_PPS_RefusedNames() {
	for Name in ["", ".", "..", "a\b", "a/b", "a:b", "a*b", "a?b", Chr(0xD800), 5]
		AssertEqual(false, _PPS_World(["ok.py", Name]).Session.Discover(), "name " . A_Index)
	AssertEqual(false, _PPS_World(["a.py", "a.py"]).Session.Discover(), "the same name twice")
	Assert(_PPS_World(["a.py", "A.py"]).Session.Discover() is Map, "two names that differ by case")
}
_PPS_Test("one unusable name refuses the whole listing", _PPS_RefusedNames)

_PPS_Answering(Port, Answer) {
	World := _PPS_World()
	World.Step := _PPS_AnswerPort.Bind(Port, Answer)
	Result := World.Session.Discover()
	AssertEqual(0, World.Session.Current, "a refused discovery leaves no list")
	AssertEqual(false, World.Session.Busy)
	return Result
}

_PPS_RefusedReceipts() {
	for Route in [5, "w", ""]
		AssertEqual(false, _PPS_Answering("route", Route))
	for Target in [1, "x", Map("executable", "w", "token", "tool"), Map("token", "tool"),
		Map("executable", "C:\t\python3.exe"), Map("executable", "C:\t\python3.exe", "token", "old")]
		AssertEqual(false, _PPS_Answering("interpreter", Target), "target " . A_Index)
	for Listed in [5, Map("truncated", false), Map("names", 5, "truncated", false), Map("names", []),
		Map("names", [], "truncated", 2), Map("names", [], "truncated", "0")]
		AssertEqual(false, _PPS_Answering("list", Listed), "listing " . A_Index)
	for Port in ["route", "identity", "interpreter", "list"]
		AssertEqual(false, _PPS_Answering(Port, Map()), Port)
	for Tool in [Map("kind", "directory", "token", "tool"), _PPS_File("tool", 1, 0), _PPS_File("new", 1, 1)] {
		World := _PPS_World()
		World.Items[World.Tool] := Tool
		AssertEqual(false, World.Session.Discover(), "interpreter identity " . A_Index)
	}
}
_PPS_Test("a doubtful port answer refuses discovery", _PPS_RefusedReceipts)

_PPS_IdentityShapes() {
	for Bad in [5, "x", Map(), Map("kind", "file"), Map("kind", "missing"), Map("token", "t"),
		Map("kind", "link", "token", "t"), Map("kind", "missing", "token", ""),
		Map("kind", "missing", "token", 5), Map("kind", "missing", "token", Chr(0xD800)),
		Map("kind", "file", "token", "t", "executable", 0), Map("kind", "file", "token", "t", "readable", 1),
		_PPS_File("t", 2, 0), _PPS_File("t", 0, 2), _PPS_File("t", "1", 0), _PPS_File("t", 1, "0")] {
		World := _PPS_World(["a.txt"])
		World.Items["C:\w\a.txt"] := Bad
		AssertEqual(false, World.Session.Discover(), "listed file, identity " . A_Index)
		World := _PPS_World([])
		World.Items["C:\w"] := Bad
		AssertEqual(false, World.Session.Discover(), "folder, identity " . A_Index)
	}
	for Good in [_PPS_File("t", 0, 0), _PPS_File("t", 1, 1), Map("kind", "other", "token", "t"),
		Map("kind", "missing", "token", "t")] {
		World := _PPS_World(["a.txt"])
		World.Items["C:\w\a.txt"] := Good
		Assert(World.Session.Discover() is Map, "good identity " . A_Index)
	}
}
_PPS_Test("an identity receipt is complete or refused", _PPS_IdentityShapes)

_PPS_FolderKinds() {
	World := _PPS_World()
	World.Items["C:\w"] := Map("kind", "missing", "token", "none")
	Packet := World.Session.Discover()
	Assert(Packet is Map, "no folder yet is an empty list")
	AssertEqual(0, Packet["choices"].Length)
	AssertEqual(false, Packet["truncated"])
	AssertEqual(3, Packet["providers"].Length)
	AssertEqual(0, World.Counts["list"])
	for Kind in ["other", "file"] {
		World := _PPS_World()
		World.Items["C:\w"] := Kind == "file" ? _PPS_File("dir") : Map("kind", Kind, "token", "dir")
		AssertEqual(false, World.Session.Discover(), Kind)
		AssertEqual(0, World.Counts["list"])
	}
}
_PPS_Test("an absent folder is empty and another thing is refused", _PPS_FolderKinds)

; Changes the route, the folder or the session inside one numbered port call.
_PPS_Overtake(World, Port, At, Change, Name, Count, Keep) {
	if Name == Port && Count == At {
		if Change == "route" {
			World.Route := "C:\elsewhere"
			; A route read that meets the change answers the new route.
			if Port == "route"
				return World.Route
		} else if Change == "invalidate"
			World.Session.Invalidate()
		else
			World.Items["C:\w"] := Map("kind", "directory", "token", "swapped")
	}
	return "keep"
}

_PPS_OvertakenDiscovery() {
	Clean := _PPS_World()
	Assert(Clean.Session.Discover() is Map)
	for Port in ["route", "identity", "interpreter", "list"] {
		loop Clean.Counts[Port] {
			At := A_Index
			for Change in ["route", "invalidate"] {
				; The first route read is what a change is measured against.
				if Change == "route" && Port == "route" && At == 1
					continue
				World := _PPS_World()
				World.Step := _PPS_Overtake.Bind(World, Port, At, Change)
				AssertEqual(false, World.Session.Discover(), Change . " in " . Port . " call " . At)
				AssertEqual(0, World.Session.Current)
			}
		}
	}
	World := _PPS_World()
	World.Step := _PPS_Overtake.Bind(World, "list", 1, "swap")
	AssertEqual(false, World.Session.Discover(), "the folder was replaced while listed")
	for Change in ["route", "invalidate"] {
		World := _PPS_World()
		World.Step := _PPS_Overtake.Bind(World, "interpreter", 1, Change)
		AssertEqual(false, World.Session.Discover())
		AssertEqual(0, World.Counts["list"], "nothing is listed for an overtaken request")
	}
}
_PPS_Test("a change during discovery refuses the list", _PPS_OvertakenDiscovery)

_PPS_Keys(Packet) {
	Keys := Map()
	for Choice in Packet["choices"]
		Keys[Choice["label"]] := Choice["key"]
	return Keys
}

_PPS_Resolution() {
	World := _PPS_World(["b.py", "a.exe"])
	Target := World.Target
	Keys := _PPS_Keys(World.Session.Discover())
	Target["token"] := "mutated after discovery"
	World.Target := Map("executable", World.Tool, "token", "tool")
	Script := World.Session.Resolve(Keys["b.py"], ["one", ""])
	AssertEqual('{"version":1,"executable":"C:\\t\\python3.exe","arguments":["-X","utf8","C:\\w\\b.py","one",""]}',
		Script, "the interpreter, its prefix, the script, then the arguments")
	AssertEqual("python:python3.exe", World.Asked[World.Asked.Length], "the interpreter is asked again")
	Direct := World.Session.Resolve(Keys["a.exe"], ["z"])
	AssertEqual('{"version":1,"executable":"C:\\w\\a.exe","arguments":["z"]}', Direct)
	AssertEqual(false, World.Session.Busy)
}
_PPS_Test("a choice resolves to its literal program", _PPS_Resolution)

_PPS_RefusedRequests() {
	World := _PPS_World(["b.py"])
	Session := World.Session
	AssertEqual(false, Session.Resolve("1:1", []), "nothing discovered")
	Key := Session.Discover()["choices"][1]["key"]
	Assert(Session.Resolve(Key, []) is String)
	for Bad in [5, "", "9:9", Map()]
		AssertEqual(false, Session.Resolve(Bad, []), "key " . A_Index)
	for Arguments in [5, "a", Map(), [5], ["ok", Chr(0xD800)]]
		AssertEqual(false, Session.Resolve(Key, Arguments), "arguments " . A_Index)
	Half := Format("{:" . (ProgramProviderSession.MAX_ARGUMENT_BYTES // 2 + 1) . "}", "")
	AssertEqual(false, Session.Resolve(Key, [Half, Half]), "the arguments are bounded together")
	Session.Invalidate()
	AssertEqual(false, Session.Resolve(Key, []), "a withdrawn list resolves nothing")
}
_PPS_Test("an unknown choice or unusable argument resolves nothing", _PPS_RefusedRequests)

; The fresh interpreter answer of a resolution must be the discovered one.
_PPS_AssertFresh(Answer, Where) {
	World := _PPS_World(["b.py"])
	Key := World.Session.Discover()["choices"][1]["key"]
	Asked := World.Counts["interpreter"]
	World.Step := _PPS_AnswerPort.Bind("interpreter", Answer)
	AssertEqual(false, World.Session.Resolve(Key, []), Where)
	AssertEqual(Asked + 1, World.Counts["interpreter"], "SETUP: the interpreter was asked again")
	AssertEqual(false, World.Session.Busy)
}
_PPS_AnswerPort(Port, Answer, Name, Count, Keep) => Name == Port ? Answer : "keep"

_PPS_FreshInterpreter() {
	for Answer in [0, 5, Map(), Map("executable", "C:\t\other.exe", "token", "tool"),
		Map("executable", "C:\t\python3.exe", "token", "newer")]
		_PPS_AssertFresh(Answer, "fresh interpreter " . A_Index)
}
_PPS_Test("a different interpreter at resolution is refused", _PPS_FreshInterpreter)

_PPS_Fault(Answer, Fault) {
	if Fault == "gone"
		return 0
	Bad := Answer.Clone()
	if Fault == "token"
		Bad["token"] := "swapped"
	else if Fault == "kind"
		Bad["kind"] := "other"
	else if Bad.Has(Fault)
		Bad[Fault] := 0
	return Bad
}

; Refused names the identity reads of a resolution at which a fault must refuse:
; folder, file, interpreter, file again, interpreter again, folder again.
_PPS_AssertFaults(Name, Reads, Fault, Refused) {
	loop Reads {
		At := A_Index
		World := _PPS_World([Name])
		Key := World.Session.Discover()["choices"][1]["key"]
		Base := World.Counts["identity"]
		World.Step := (Port, Count, Keep) => Port == "identity" && Count == Base + At
			? _PPS_Fault(Keep, Fault) : "keep"
		Result := World.Session.Resolve(Key, [])
		Expected := InStr(Refused, "," . At . ",") > 0
		if Expected
			AssertEqual(false, Result, Name . " " . Fault . " refuses at identity read " . At)
		else
			Assert(Result is String, Name . " " . Fault . " is admitted at identity read " . At)
		AssertEqual(Base + (Expected ? World.Counts["identity"] - Base : Reads), World.Counts["identity"],
			"SETUP: an admitted resolution reads " . Reads . " identities")
	}
}

_PPS_ResolutionReceipts() {
	for Fault in ["gone", "token"] {
		_PPS_AssertFaults("b.py", 6, Fault, ",1,2,3,4,5,6,")
		_PPS_AssertFaults("a.exe", 4, Fault, ",1,2,3,4,")
	}
	_PPS_AssertFaults("b.py", 6, "kind", ",1,2,4,6,")
	_PPS_AssertFaults("a.exe", 4, "kind", ",1,2,3,4,")
	_PPS_AssertFaults("b.py", 6, "readable", ",2,4,")
	_PPS_AssertFaults("a.exe", 4, "readable", ",")
	_PPS_AssertFaults("b.py", 6, "executable", ",3,5,")
	_PPS_AssertFaults("a.exe", 4, "executable", ",2,")
}
_PPS_Test("every identity is checked again while resolving", _PPS_ResolutionReceipts)

_PPS_ResolutionOvertaken() {
	for Name in ["b.py", "a.exe"] {
		Clean := _PPS_World([Name])
		Key := Clean.Session.Discover()["choices"][1]["key"]
		Base := Clean.Counts.Clone()
		Assert(Clean.Session.Resolve(Key, []) is String)
		for Port in ["route", "identity", "interpreter"] {
			loop Clean.Counts[Port] - Base[Port] {
				At := A_Index
				for Change in ["route", "invalidate"] {
					World := _PPS_World([Name])
					Key := World.Session.Discover()["choices"][1]["key"]
					World.Step := _PPS_Overtake.Bind(World, Port, World.Counts[Port] + At, Change)
					AssertEqual(false, World.Session.Resolve(Key, []), Name . " " . Change . " in " . Port)
				}
			}
		}
	}
}
_PPS_Test("a change during resolution refuses the program", _PPS_ResolutionOvertaken)

_PPS_Reentry() {
	World := _PPS_World(["b.py"])
	Key := World.Session.Discover()["choices"][1]["key"]
	Nested := []
	World.Step := (Name, Count, Keep) => (Name == "identity"
		? Nested.Push(World.Session.Discover(), World.Session.Resolve(Key, [])) : 0, "keep")
	Assert(World.Session.Resolve(Key, []) is String, "a nested request does not disturb this one")
	Assert(Nested.Length > 0)
	for Answer in Nested
		AssertEqual(false, Answer, "a port callback gets nothing while a request runs")
	Nested.Length := 0
	Assert(World.Session.Discover() is Map)
	for Answer in Nested
		AssertEqual(false, Answer)
}
_PPS_Test("one request runs at a time", _PPS_Reentry)
