; tests/unit/shortcuts/engine/test_program_provider_receipts.ahk

; ==============================================================================
; MODULE: Program Provider Boundary Tests
; DESCRIPTION:
; Byte bounds counted as UTF-8, shapes that only look complete, and a withdrawn
; request reading nothing further. The ports are the session tests' stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

_PPR_Test(Name, Body) {
	Test("program provider bounds: " . Name . " (program-provider-bounds)", Body)
}

_PPR_Repeat(Text, Count) {
	Result := ""
	VarSetStrCapacity(&Result, Count * StrLen(Text))
	loop Count
		Result .= Text
	return Result
}

_PPR_Utf8Bounds() {
	Wide := Chr(0xE9)
	AssertEqual(false, ProgramProviderCatalogue(_PPM_Catalogue(_PPM_Provider("python", "script", , ,
		'["' . _PPR_Repeat(Wide, 33000) . '"]'))), "the catalogue bound counts bytes")
	AssertTrue(ProgramProviderAbsolute("C:\" . _PPR_Repeat(Wide, 8190)))
	AssertFalse(ProgramProviderAbsolute("C:\" . _PPR_Repeat(Wide, 8191)), "the path bound counts bytes")
	Assert(_PPS_World([_PPR_Repeat(Wide, 2046) . ".py"]).Session.Discover() is Map)
	AssertEqual(false, _PPS_World([_PPR_Repeat(Wide, 2047) . ".py"]).Session.Discover(),
		"the name bound counts bytes")
	Big := '{"providerKey":"1:2","programArguments":[],"x":"' . _PPR_Repeat(Wide, 3178500) . '"}'
	AssertEqual(false, ProgramProviderMessage(Big), "the message bound counts bytes")
}
_PPR_Test("every size bound is counted in UTF-8 bytes", _PPR_Utf8Bounds)

_PPR_ArgumentBound() {
	World := _PPS_World(["a.exe"])
	Key := World.Session.Discover()["choices"][1]["key"]
	Limit := ProgramProviderSession.MAX_ARGUMENT_BYTES
	Assert(World.Session.Resolve(Key, [_PPR_Repeat("a", Limit)]) is String, "the argument bound is inclusive")
	AssertEqual(false, World.Session.Resolve(Key, [_PPR_Repeat("a", Limit + 1)]))
	AssertEqual(false, World.Session.Resolve(Key, [_PPR_Repeat(Chr(0xE9), Limit // 2 + 1)]),
		"the argument bound counts bytes")
}
_PPR_Test("the arguments may fill their bound exactly", _PPR_ArgumentBound)

_PPR_Shapes() {
	for Vector in [_PPM_Provider("python", "script", "{}"), _PPM_Provider("python", "script", , , "{}"),
		_PPM_Provider("executable", "executable", "[]", "[]"),
		_PPM_Provider("python\u0000x"), _PPM_Provider("python", "script", , , '["a\u0000b"]')]
		AssertEqual(false, ProgramProviderCatalogue(_PPM_Catalogue(Vector)), "vector " . A_Index)
	for Raw in ['x"', '"' . Chr(0xD800) . '"']
		AssertEqual(false, ProgramProviderRawStrings(Raw), "raw " . A_Index)
	AssertEqual(false, ProgramProviderClean(Chr(0xDC00) . Chr(0xDC00)), "two low halves are no character")
	Ports := Map()
	for Name in ["route", "identity", "interpreter", "list", "retire"]
		Ports[Name] := (*) => true
	Message := ""
	try ProgramProviderSession("not json", Ports)
	catch TypeError as Err
		Message := Err.Message
	AssertContains(Message, "valid catalogue")
}
_PPR_Test("a container of the wrong kind is refused", _PPR_Shapes)

_PPR_Targets() {
	World := _PPS_World(["b.py"])
	World.Items["w"] := _PPS_File("tool", 1, 1)
	World.Target := Map("executable", "w", "token", "tool")
	AssertEqual(false, World.Session.Discover(), "a relative interpreter is refused though it exists")
	World := _PPS_World(["b.py"])
	World.Items[World.Tool] := Map("kind", "other", "token", "tool", "executable", 1)
	AssertEqual(false, World.Session.Discover(), "an interpreter that is no file")
	World := _PPS_World(["b.py"])
	World.Route := "C:\w\/\"
	Packet := World.Session.Discover()
	Assert(Packet is Map)
	AssertEqual(1, Packet["choices"].Length, "trailing separators are not part of the folder")
	AssertEqual("C:\w|256", World.ListedAt)
}
_PPR_Test("an interpreter must be an absolute file", _PPR_Targets)

; The direct-program provider is chosen by its mode wherever it is declared.
_PPR_DeclarationOrder() {
	World := _PPS_World(["tool"])
	World.Items["C:\w\tool"]["executable"] := 1
	Catalogue := _PPM_Catalogue(_PPM_Provider("executable", "executable", "[]", '{"ahk":[]}', "[]")
		. "," . _PPM_Provider())
	Session := ProgramProviderSession(Catalogue, World.Session.Ports)
	Packet := Session.Discover()
	Assert(Packet is Map)
	AssertEqual("tool=executable;", _PPS_Labels(Packet))
}
_PPR_Test("a program without a known suffix runs directly", _PPR_DeclarationOrder)

; Invalidates or reroutes inside one port call, then counts later identity reads.
_PPR_ReadsAfter(World, Port, At, Change) {
	Seen := [-1]
	Step(Name, Count, Keep) {
		if Name != Port || Count != At
			return "keep"
		Seen[1] := World.Counts["identity"]
		if Change == "invalidate"
			World.Session.Invalidate()
		else
			World.Route := "C:\elsewhere"
		return Change == "route" && Port == "route" ? World.Route : "keep"
	}
	World.Step := Step
	return Seen
}

_PPR_WithdrawnReadsNothing() {
	for Change in ["invalidate", "route"]
		_PPR_AssertWithdrawn(Change)
}
_PPR_AssertWithdrawn(Change) {
	World := _PPS_World(["b.py"])
	Seen := _PPR_ReadsAfter(World, "interpreter", 1, Change)
	AssertEqual(false, World.Session.Discover())
	AssertEqual(Seen[1] + 1, World.Counts["identity"], "after the interpreter no folder is read for a withdrawn discovery: " . Change)
	World := _PPS_World(["b.py"])
	Key := World.Session.Discover()["choices"][1]["key"]
	Seen := _PPR_ReadsAfter(World, "identity", World.Counts["identity"] + 5, Change)
	AssertEqual(false, World.Session.Resolve(Key, []))
	AssertEqual(Seen[1], World.Counts["identity"], "no folder is read for a withdrawn choice: " . Change)
	World := _PPS_World([])
	World.Items["C:\w"] := Map("kind", "missing", "token", "none")
	; The interpreter's identity is read first, the folder's second.
	Seen := _PPR_ReadsAfter(World, "identity", 2, Change)
	AssertEqual(false, World.Session.Discover(), "an absent folder does not rescue a withdrawn request: " . Change)
}
_PPR_Test("a withdrawn request reads nothing further", _PPR_WithdrawnReadsNothing)
