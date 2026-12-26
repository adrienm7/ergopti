; tests/unit/settings/engine/test_program_parameter_refusals.ahk

; ==============================================================================
; MODULE: Program Parameter Refusals
; DESCRIPTION:
; Which stored program descriptors run, which are refused, and the fixed stage
; name a refusal reports without quoting the user's paths or arguments.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Vectors =======
; ==========================
; ==========================

_PPR_Text(Executable, Arguments := "[]", Version := "1") {
	return '{"version":' . Version . ',"executable":"' . Executable
		. '","arguments":' . Arguments . '}'
}

_PPR_Accepted() {
	for Executable, Expected in Map("C:\\a.exe", "C:\a.exe", "z:/a.exe", "z:/a.exe",
		"\\\\host\\share\\a.exe", "\\host\share\a.exe") {
		Parsed := ProgramParameterParse(_PPR_Text(Executable))
		AssertEqual(Expected, Parsed["executable"])
		AssertEqual(2, Parsed.Count, "only the executable and its arguments")
	}
	Parsed := ProgramParameterParse(_PPR_Text("C:\\a.exe", '[ "1" , "2" ]', "1.0"))
	AssertEqual(2, Parsed["arguments"].Length)
	AssertEqual("2", Parsed["arguments"][2])
	Pair := Chr(0xD83D) . Chr(0xDE00)
	Parsed := ProgramParameterParse(_PPR_Text("C:\\a.exe", '["' . Pair . '"]'))
	AssertEqual(Pair, Parsed["arguments"][1])
	Reordered := '{"arguments":["x"],"executable":"C:\\a.exe","version":1}'
	AssertEqual("x", ProgramParameterParse(Reordered)["arguments"][1])
}
Test("program parameter: absolute programs with literal arguments are accepted (program-accepted)",
	_PPR_Accepted)

_PPR_Refused() {
	High := Chr(0xD800), Low := Chr(0xDC00)
	Vectors := [
		["object-open", "[]"],
		["member-key", "{}"],
		["member-key", '{"other":1}'],
		["member-key", '{"Version":1}'],
		["member-key", '{"version":1,"version":1}'],
		["member-colon", '{"version" 1}'],
		["version-token", '{"version":true}'],
		["version-token", '{"version":"1"}'],
		["version-value", _PPR_Text("C:\\a.exe", "[]", "2")],
		["member-separator", ""],
		["executable-string", _PPR_Text("")],
		["executable-string", '{"executable":7}'],
		["arguments-open", '{"arguments":{}}'],
		["argument-string", '{"arguments":[1]}'],
		["argument-string", '{"arguments":["a",]}'],
		["argument-string", '{"arguments":["' . High . '"]}'],
		["argument-string", '{"arguments":["' . High . 'a"]}'],
		["argument-string", '{"arguments":["' . Low . '"]}'],
		["argument-string", '{"arguments":["a\u0000b"]}'],
		["arguments-close", '{"arguments":["a" "b"]}'],
		["object-close-count", '{"version":1,"executable":"C:\\a.exe"}'],
		["object-close-count", SubStr(_PPR_Text("C:\\a.exe"), 1, -1)],
		["object-trailing", _PPR_Text("C:\\a.exe") . "}"],
		["executable-path", _PPR_Text("a.exe")],
		["executable-path", _PPR_Text("C:a.exe")],
		["executable-path", _PPR_Text("\\a.exe")],
		["executable-path", _PPR_Text("\\\\host\\a.exe")],
		["device-path", _PPR_Text("\\\\?\\C:\\a.exe")],
		["device-path", _PPR_Text("\\\\.\\pipe\\a")]]
	for Index, Vector in Vectors {
		if Vector[1] == "member-separator"
			continue
		AssertEqual(0, ProgramParameterParse(Vector[2]), "vector " . Index)
		_ProgramParameterParseWithStage(Vector[2], &Stage)
		AssertEqual(Vector[1], StrSplit(Stage, ":")[1], "vector " . Index)
	}
	AssertEqual(0, _ProgramParameterParseWithStage(5, &Stage))
	AssertEqual("input-type", Stage)
}
Test("program parameter: each malformed descriptor is refused at its stage (program-refused)",
	_PPR_Refused)

_PPR_Raise(Failure, *) {
	throw Failure
}

_PPR_NativeKinds() {
	Descriptor := '{"version":1}'
	for Kind, Failure in Map("Error", Error(), "IndexError", IndexError(),
		"TargetError", TargetError(), "other", ZeroDivisionError()) {
		Seams := _TXM_Seams()
		try {
			Seams.Stub(JsonParse, _PPR_Raise.Bind(Failure))
			AssertEqual(0, _ProgramParameterParseWithStage(Descriptor, &Stage))
		} finally Seams.Restore()
		AssertEqual("version-number:" . Kind, Stage)
	}
}
Test("program parameter: a decoder failure reports its stage and its native type only (program-kinds)",
	_PPR_NativeKinds)
