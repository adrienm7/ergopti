; tests/unit/shortcuts/engine/test_program_provider_metadata.ahk

; ==============================================================================
; MODULE: Program Provider Metadata Tests
; DESCRIPTION:
; What the provider catalogue, a page message, a path and a piece of native text
; must look like before discovery or a program uses them.
; ==============================================================================

#Requires AutoHotkey v2.0

_PPM_Test(Name, Body) {
	Test("program provider metadata: " . Name . " (program-provider-metadata)", Body)
}

_PPM_Provider(Id := "python", Mode := "script", Extensions := '["py"]',
		Commands := '{"ahk":["python3.exe"],"linux":["python3"],"hs":["py-3.x_1"]}', Prefix := '["-X"]') {
	return '{"id":"' . Id . '","mode":"' . Mode . '","extensions":' . Extensions
		. ',"commands":' . Commands . ',"prefix":' . Prefix . '}'
}

_PPM_Catalogue(Providers, Version := "1") => '{"version":' . Version . ',"providers":[' . Providers . ']}'

_PPM_Accepted() {
	Executable := _PPM_Provider("executable", "executable", "[]", '{"ahk":[],"linux":[],"hs":[]}', "[]")
	Elsewhere := _PPM_Provider("shell", "script", '["sh"]', '{"linux":["sh"]}', "[]")
	Result := ProgramProviderCatalogue(_PPM_Catalogue(_PPM_Provider() . "," . Elsewhere . "," . Executable))
	Assert(Result is Array, "a complete catalogue is admitted")
	AssertEqual(2, Result.Length, "only the providers this system has a command for")
	AssertEqual("python", Result[1]["id"])
	AssertEqual("executable", Result[2]["id"])
	for Version in ["1.0", "1e0"]
		Assert(ProgramProviderCatalogue(_PPM_Catalogue(_PPM_Provider(), Version)) is Array, Version)
	Text := _PPM_Catalogue(_PPM_Provider())
	Padding := ""
	loop 65536 - StrLen(Text)
		Padding .= " "
	Assert(ProgramProviderCatalogue(Text . Padding) is Array, "the size bound is inclusive")
	AssertEqual(false, ProgramProviderCatalogue(Text . Padding . " "), "one byte past the bound")
}
_PPM_Test("a complete catalogue gives this system's providers", _PPM_Accepted)

_PPM_Refused() {
	Good := _PPM_Provider()
	Vectors := [
		5, "", "not json", "[]", "5", '"text"', Chr(0xD800),
		'{"version":1,"providers":[' . Good . '],"extra":1}',
		'{"version":1}',
		'{"other":1,"providers":[' . Good . ']}',
		'{"version":1,"others":[' . Good . ']}',
		_PPM_Catalogue(Good, "2"),
		_PPM_Catalogue(Good, '"1"'),
		_PPM_Catalogue(Good, "true"),
		'{"version":1,"providers":5}',
		'{"version":1,"providers":{}}',
		_PPM_Catalogue(""),
		_PPM_Catalogue("5"),
		_PPM_Catalogue('"python"'),
		_PPM_Catalogue(SubStr(Good, 1, -1) . ',"extra":1}'),
		_PPM_Catalogue(StrReplace(Good, ',"prefix":["-X"]', "")),
		_PPM_Catalogue(StrReplace(Good, '"id"', '"name"')),
		_PPM_Catalogue(StrReplace(Good, '"mode"', '"kind"')),
		_PPM_Catalogue(StrReplace(Good, '"extensions"', '"suffixes"')),
		_PPM_Catalogue(StrReplace(Good, '"commands"', '"tools"')),
		_PPM_Catalogue(StrReplace(Good, '"prefix"', '"before"')),
		_PPM_Catalogue(Good . "," . _PPM_Provider("python", "script", '["pyw"]')),
		_PPM_Catalogue(Good . "," . _PPM_Provider("other", "script", '["py"]')),
		_PPM_Catalogue(_PPM_Provider("")),
		_PPM_Catalogue(_PPM_Provider("Python")),
		_PPM_Catalogue(_PPM_Provider("py3")),
		_PPM_Catalogue(_PPM_Provider("py on")),
		_PPM_Catalogue(_PPM_Provider("python", "library")),
		_PPM_Catalogue(_PPM_Provider("python", "script", "5")),
		_PPM_Catalogue(_PPM_Provider("python", "script", '["PY"]')),
		_PPM_Catalogue(_PPM_Provider("python", "script", '["1py"]')),
		_PPM_Catalogue(_PPM_Provider("python", "script", '["p.y"]')),
		_PPM_Catalogue(_PPM_Provider("python", "script", '[""]')),
		_PPM_Catalogue(_PPM_Provider("python", "script", '[5]')),
		_PPM_Catalogue(_PPM_Provider("python", "script", '["py","py"]')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , , "5")),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '["python3.exe"]')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '{"ahk":"python3.exe"}')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '{"ahk":[]}')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '{"windows":["python3.exe"]}')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '{"ahk":["a b"]}')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '{"ahk":["C:\\a.exe"]}')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '{"ahk":[""]}')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , '{"ahk":[5]}')),
		_PPM_Catalogue(_PPM_Provider("python", "script", , , "[5]"))
	]
	for Vector in Vectors
		AssertEqual(false, ProgramProviderCatalogue(Vector), "refused vector " . A_Index)
	for Platform in ["ahk", "linux", "hs"]
		Assert(ProgramProviderCatalogue(_PPM_Catalogue(_PPM_Provider("python", "script", ,
			'{"' . Platform . '":["A_z0.9-x"]}'))) is Array, Platform)
}
_PPM_Test("a malformed catalogue is refused whole", _PPM_Refused)

_PPM_RawStrings() {
	for Text in ["", "5", '{"a":"b\"c","d":["é","\ud83d\ude00"]}', 'x"a"y"b"']
		AssertEqual(true, ProgramProviderRawStrings(Text), Text)
	for Text in ['{"a\u0000":1}', '{"a":"b\u0000"}', '["ok","\ud800"]', '"unterminated', '"a" "\q"']
		AssertEqual(false, ProgramProviderRawStrings(Text), Text)
	AssertEqual(false, ProgramProviderRawStrings(Map()), "not a text at all")
}
_PPM_Test("every raw string must decode whole", _PPM_RawStrings)

_PPM_Clean() {
	for Text in ["", "a b", Chr(0xD7FF), Chr(0xE000), Chr(0x10000), Chr(0x10FFFF), "a" . Chr(0x1F600) . "b"]
		AssertEqual(true, ProgramProviderClean(Text), "clean vector " . A_Index)
	for Text in [Chr(0xD800), Chr(0xDBFF), Chr(0xDC00), Chr(0xDFFF), "a" . Chr(0xD800),
		Chr(0xD800) . "a", Chr(0xD800) . Chr(0xDBFF), Chr(0xD800) . Chr(0xE000), Chr(0xDBFF) . Chr(0xDBFF),
		Chr(0x10000) . Chr(0xDC00), JsonParse('"a\u0000b"'), JsonParse('"\u0000"')]
		AssertEqual(false, ProgramProviderClean(Text), "unclean vector " . A_Index)
	AssertEqual(false, ProgramProviderClean(5))
	AssertEqual(false, ProgramProviderClean(Map()))
}
_PPM_Test("native text holds no NUL and no half character", _PPM_Clean)

_PPM_Absolute() {
	Filler := ""
	loop 16381
		Filler .= "a"
	for Path in ["C:\", "c:/x", "Z:\a b", "\\server\share", "\\server\share\a\b", "C:\" . Filler]
		AssertEqual(true, !!ProgramProviderAbsolute(Path), SubStr(Path, 1, 40))
	for Path in [5, "", "C:", "C:x", "\x", "x", "xC:\", "1:\", "\\server", "\\server\", "\\\share",
		"\\?\C:\x", "\\.\pipe\x", "C:\" . Filler . "a", "C:\" . Chr(0xD800)]
		AssertEqual(false, !!ProgramProviderAbsolute(Path), Path is String ? SubStr(Path, 1, 40) : "number")
}
_PPM_Test("only a full drive or share path is absolute", _PPM_Absolute)

_PPM_ArrayJson() {
	AssertEqual("[]", ProgramProviderArrayJson([]))
	AssertEqual('["a"]', ProgramProviderArrayJson(["a"]))
	AssertEqual('["a","","b\"c"]', ProgramProviderArrayJson(["a", "", 'b"c']))
	AssertEqual('["x\ny"]', ProgramProviderArrayJson(["x`ny"]), "a line break stays one argument")
}
_PPM_Test("arguments are written as one JSON array", _PPM_ArrayJson)

_PPM_Message() {
	Good := ProgramProviderMessage('{"providerKey":"12:34","programArguments":["a","b"]}')
	Assert(Good is Map)
	AssertEqual("12:34", Good["key"])
	AssertEqual(2, Good["arguments"].Length)
	AssertEqual("b", Good["arguments"][2])
	for Text in [5, "", "not json", "[]",
		'{"programArguments":[]}', '{"providerKey":"1:2"}',
		'{"providerKey":5,"programArguments":[]}',
		'{"providerKey":"1:2x","programArguments":[]}', '{"providerKey":"x1:2","programArguments":[]}',
		'{"providerKey":":2","programArguments":[]}', '{"providerKey":"1:","programArguments":[]}',
		'{"providerKey":"12","programArguments":[]}',
		'{"providerKey":"1:2","programArguments":"a"}', '{"providerKey":"1:2","programArguments":{}}']
		AssertEqual(false, ProgramProviderMessage(Text), "vector " . A_Index)
}
_PPM_Test("a page message carries one choice key and its arguments", _PPM_Message)

_PPM_MessageBound() {
	Limit := ProgramProviderSession.MAX_ARGUMENT_BYTES * 6 + ProgramProviderSession.MAX_CATALOGUE_BYTES
	AssertEqual(6356992, Limit, "SETUP: six bytes an argument byte, plus the envelope")
	Text := '{"providerKey":"1:2","programArguments":[]}'
	Padding := Format("{:" . (Limit - StrLen(Text)) . "}", "")
	AssertEqual(Limit, StrLen(Padding) + StrLen(Text), "SETUP: the message is exactly at the bound")
	Assert(ProgramProviderMessage(Text . Padding) is Map, "the bound is inclusive")
	AssertEqual(false, ProgramProviderMessage(Text . Padding . " "))
}
_PPM_Test("a page message is bounded", _PPM_MessageBound)
