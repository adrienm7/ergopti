; tests/unit/ai/api/test_curl_terminal_receipts.ahk

; ==============================================================================
; MODULE: Curl Terminal Receipt Tests
; DESCRIPTION:
; A finished curl child leaves an exit code, an HTTP status and a body in three
; private files. These tests cover the command that writes them, the exact bytes
; that are accepted back, the size limit on both sides of its boundary, and what
; each Ollama request concludes from them.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Command ============================
; ===============================================
; ===============================================

_LCTR_OwnedCommand() {
	Launch := _LLM_CurlOwnedCommand('curl "100%"', "C:\a.status", "C:\a.exit")
	AssertEqual(2, Launch.Count)
	AssertEqual('"' . A_ComSpec . '" /D /V:ON /S /C "!_ERGOPTI_CURL_COMMAND! --write-out "%{http_code}"'
		. ' > "!_ERGOPTI_CURL_STATUS!" & set "_ergopti_ec=!errorlevel!" & > "!_ERGOPTI_CURL_EXIT!" echo !_ergopti_ec!'
		. ' & exit /b !_ergopti_ec!"', Launch["command_line"], "the exit file is written last")
	AssertEqual(3, Launch["environment"].Count)
	AssertEqual('curl "100%"', Launch["environment"]["_ERGOPTI_CURL_COMMAND"])
	AssertEqual("C:\a.status", Launch["environment"]["_ERGOPTI_CURL_STATUS"])
	AssertEqual("C:\a.exit", Launch["environment"]["_ERGOPTI_CURL_EXIT"])
}
Test("curl receipt: the command keeps every private value out of its own text", _LCTR_OwnedCommand)

_LCTR_SizeArgument() {
	Asked := []
	Version(Answer, Path) {
		Asked.Push(Path)
		return Answer
	}
	AssertEqual("--max-filesize 8388608 ", _LLM_CurlMaxFileSizeArg(, Version.Bind("8.24.0")))
	AssertEqual("--max-filesize 8388608 ", _LLM_CurlMaxFileSizeArg("D:\curl.exe", Version.Bind("8.24.0")))
	AssertEqual(A_WinDir . "\System32\curl.exe,D:\curl.exe", _LRL_Joined(Asked))
	_LRL_AssertRefused("Error", "cannot enforce the live response-size limit",
		_LLM_CurlMaxFileSizeArg.Bind("D:\curl.exe", Version.Bind("7.1.0")), "a curl without a live size limit")
}
Test("curl receipt: a curl that cannot limit its answer is refused", _LCTR_SizeArgument)




; ===============================================
; ===============================================
; ======= 2/ Reading ============================
; ===============================================
; ===============================================

_LCTR_Bytes(Values*) {
	Bytes := Buffer(Values.Length, 0)
	for Index, Value in Values
		NumPut("UChar", Value, Bytes, Index - 1)
	return Bytes
}

_LCTR_Read(Files, Seen, Path, Options) {
	Seen.Push(Path . "|" . Options)
	Content := Files[Path]
	if Content is Error
		throw Content
	return Content
}

_LCTR_ReadTerminal(Files, MaxBytes := 0, Size := unset, Seen := []) {
	SizeFn := (Path) => IsSet(Size) ? Size : Files[Path].Size
	return _LLM_CurlReadTerminal("status", "exit", "body", MaxBytes, _LCTR_Read.Bind(Files, Seen), SizeFn)
}

_LCTR_AssertResult(Result, Complete, ExitCode, Status, BodyRead, Oversize, Body, Label) {
	Expected := Map("complete", Complete, "exit", ExitCode, "status", Status, "body_read", BodyRead,
		"oversize", Oversize, "body", Body)
	AssertEqual(Expected.Count, Result.Count, Label . " field count")
	for Key, Value in Expected
		AssertEqual(Value, Result[Key], Label . " " . Key)
}

_LCTR_SmallFiles() {
	Files := Map("exit", "0`r`n", "status", "200", "body", _LCTR_Bytes(0x7B, 0x7D))
	Seen := []
	_LCTR_AssertResult(_LCTR_ReadTerminal(Files, 5, , Seen), true, 0, 200, true, false, "{}", "a complete answer")
	AssertEqual("exit|UTF-8-RAW,status|UTF-8-RAW,body|RAW m6", _LRL_Joined(Seen),
		"the exit code is read first, and one byte past the limit reveals a longer body")

	for Row in [["0", 0], [" 28`t`r`n", 28], ["-1", -1], ["12", 12]] {
		Files["exit"] := Row[1]
		Result := _LCTR_ReadTerminal(Files)
		AssertEqual(true, Result["complete"])
		AssertEqual(Row[2], Result["exit"])
	}
	for Unfinished in ["", "x", "1x", "1.5", "--1", Error("controlled missing file")] {
		Files["exit"] := Unfinished, Seen := []
		_LCTR_AssertResult(_LCTR_ReadTerminal(Files, , , Seen), false, -1, 0, false, false, "", "an unfinished child")
		AssertEqual(1, Seen.Length, "nothing else is read before the exit code")
	}
	Files["exit"] := "0"
	for Row in [["200`r`n", 200], ["000", 0], ["99", 0], ["1000", 0], ["2x0", 0], ["", 0],
		[Error("controlled missing file"), 0]] {
		Files["status"] := Row[1]
		_LCTR_AssertResult(_LCTR_ReadTerminal(Files), true, 0, Row[2], true, false, "{}", "a status file")
	}
}
Test("curl receipt: the exit file commits the answer", _LCTR_SmallFiles)

_LCTR_BodyLimit() {
	Files := Map("exit", "0", "status", "200", "body", _LCTR_Bytes(0x61, 0x62))
	for Row in [[3, true], [2, true], [1, false]] {
		Result := _LCTR_ReadTerminal(Files, Row[1])
		_LCTR_AssertResult(Result, true, 0, 200, Row[2], !Row[2], Row[2] ? "ab" : "", "two bytes under a limit of " . Row[1])
	}
	Seen := []
	_LCTR_ReadTerminal(Files, 1, , Seen)
	AssertEqual(2, Seen.Length, "a body known to be too long is not read")
	_LCTR_AssertResult(_LCTR_ReadTerminal(Files, 1, 1), true, 0, 200, false, true, "",
		"a body that grew after it was measured")
	_LCTR_AssertResult(_LCTR_ReadTerminal(Files, 2, 1), true, 0, 200, true, false, "ab", "a body at its limit")
	for NoLimit in [0, -5] {
		Seen := []
		_LCTR_AssertResult(_LCTR_ReadTerminal(Files, NoLimit, , Seen), true, 0, 200, true, false, "ab", "no own limit")
		AssertEqual("body|RAW m8388609", Seen[3], "the shared ceiling applies")
	}
	for Broken in ["ab", { Size: 2, Ptr: Files["body"].Ptr }, Error("controlled lock")] {
		_LCTR_AssertResult(_LCTR_ReadTerminal(Map("exit", "0", "status", "200", "body", Broken), 5, 2),
			true, 0, 200, false, false, "", "a body that is not raw bytes")
	}
}
Test("curl receipt: a body is bounded before and after it is read", _LCTR_BodyLimit)

_LCTR_BodyBytes() {
	for Row in [
		["empty", [], true, ""],
		["one byte", [0x61], true, "a"],
		["one invalid byte", [0xFF], false, ""],
		["invalid sequence", [0x61, 0xC3], false, ""],
		["accent", [0xC3, 0xA9], true, "é"],
		["four letters", [0x61, 0x62, 0x63, 0x64], true, "abcd"],
		["byte order mark alone", [0xEF, 0xBB, 0xBF], true, ""],
		["byte order mark and text", [0xEF, 0xBB, 0xBF, 0x61, 0x62], true, "ab"],
		["other first byte", [0xE1, 0xBB, 0xBF, 0x61], true, Chr(0x1EFF) . "a"],
		["other second byte", [0xEF, 0xBC, 0xBF, 0x61], true, Chr(0xFF3F) . "a"],
		["other third byte", [0xEF, 0xBB, 0xBE, 0x61], true, Chr(0xFEFE) . "a"]
	] {
		Files := Map("exit", "0", "status", "200", "body", _LCTR_Bytes(Row[2]*))
		_LCTR_AssertResult(_LCTR_ReadTerminal(Files), true, 0, 200, Row[3], false, Row[4], Row[1])
	}
	Body := _LCTR_ReadTerminal(Map("exit", "0", "status", "200", "body", _LCTR_Bytes(0x61, 0, 0x62)))["body"]
	AssertEqual(3, StrLen(Body), "a NUL stays visible to the JSON parser")
	AssertEqual(0x62, Ord(SubStr(Body, 3)))
}
Test("curl receipt: a body keeps its exact text", _LCTR_BodyBytes)

_LCTR_RealFiles() {
	Base := A_Temp . "\ergopti_curl_receipt_" . A_TickCount . "_" . Random(1, 1000000) . ".out"
	try {
		FileAppend('{"é":1}', Base, "UTF-8-RAW")
		FileAppend("204", Base . ".status", "UTF-8-RAW")
		_LCTR_AssertResult(_LLM_CurlReadTerminal(Base . ".status", Base . ".exit", Base),
			false, -1, 0, false, false, "", "a child that still writes")
		FileAppend("0`r`n", Base . ".exit", "UTF-8-RAW")
		_LCTR_AssertResult(_LLM_CurlReadTerminal(Base . ".status", Base . ".exit", Base),
			true, 0, 204, true, false, '{"é":1}', "three real files")
	} finally {
		for Suffix in ["", ".status", ".exit"]
			if FileExist(Base . Suffix)
				FileDelete(Base . Suffix)
	}
}
Test("curl receipt: the files are read from the disk by default", _LCTR_RealFiles)




; ===============================================
; ===============================================
; ======= 3/ Verdicts ===========================
; ===============================================
; ===============================================

; [exit, status, body read, accepted]: the success class on both sides of its bounds.
_LCTR_Statuses() {
	return [[0, 200, true, true], [0, 299, true, true], [0, 199, true, false], [0, 300, true, false],
		[0, 200, false, false], [1, 200, true, false], [-1, 200, true, false]]
}

_LCTR_Verdicts() {
	for Row in [[Map("complete", true), true], [Map("complete", false), false], [Map(), false],
		[Map("exit", 0), true], [Map("exit", -1), false], [Map("exit", -2), true], [Map("exit", 1), true],
		[Map("complete", false, "exit", 0), true], [Map("complete", true, "exit", -1), true], [0, false], ["", false]]
		AssertEqual(Row[2], _LLM_CurlTerminalComplete(Row[1]) ? true : false, "completion " . A_Index)
	Version := '{"version":"0.12.3"}'
	for Row in _LCTR_Statuses() {
		Label := "exit " . Row[1] . ", status " . Row[2] . ", body read " . Row[3]
		Result := Map("exit", Row[1], "status", Row[2], "body_read", Row[3])
		AssertEqual(Row[4], _LLM_CurlTerminalOk(Result) ? true : false, Label)
		AssertEqual(Row[4], _LLM_OllamaPingTerminalOk(Row[1], Row[2], Row[3], Version) ? true : false, "ping " . Label)
		AssertEqual(Row[4], _LLM_OllamaDeleteTerminalOk(Row[1], Row[2], Row[3], "") ? true : false, "delete " . Label)
	}
	AssertFalse(_LLM_CurlTerminalOk(0))
}
Test("curl receipt: success needs the exit code, the status class and the body", _LCTR_Verdicts)

_LCTR_VersionSchema() {
	for Body in ["", "not JSON", "[]", '["version"]', '"version"', "{}", '{"version":""}', '{"version":1}',
		'{"version":["0.1"]}', '{"Version":"0.1"}']
		AssertEqual(false, _LLM_OllamaPingTerminalOk(0, 200, true, Body) ? true : false, "another service: " . Body)
	AssertTrue(_LLM_OllamaPingTerminalOk(0, 200, true, '{"version":"0"}'), "a version is any text")
}
Test("Ollama receipt: only a named version proves an Ollama server", _LCTR_VersionSchema)

_LCTR_TagNames() {
	for Body in ["", "not JSON", "[]", "{}", '{"models":{}}', '{"models":"a"}', '{"models":[]}']
		AssertEqual("", _LRL_Joined(_LLM_Ollama_ParseTagNames(Body)), "no model list: " . Body)
	Rows := '"text",["name"],{},{"other":"x"},{"name":""},{"name":5},{"name":["a"]}'
	AssertEqual("a:latest,b:7b", _LRL_Joined(_LLM_Ollama_ParseTagNames(
		'{"models":[{"name":"a:latest"},' . Rows . ',{"name":"b:7b","size":1}]}')),
		"an unreadable row is skipped and its neighbours are kept")
}
Test("Ollama receipt: each readable model row gives one tag", _LCTR_TagNames)

_LCTR_FinishDelete(World) {
	Results := [], Logged := []
	Log(Level, Args*) {
		Logged.Push(Level)
		for Arg in Args
			Logged.Push(Arg)
	}
	Finish(ExitCode, Body, SuccessFn := Log.Bind("success")) {
		return _LLM_OllamaFinishDelete(Map("exit", ExitCode, "status", 200, "body_read", true, "body", Body),
			"model-a", (Ok) => Results.Push(Ok), SuccessFn, Log.Bind("warning"))
	}
	AssertTrue(Finish(0, ""))
	AssertEqual("success,LLM.ollama,Deleted Ollama model '{1}'.,model-a", _LRL_Joined(Logged))
	Logged := []
	AssertFalse(Finish(28, "busy"))
	AssertEqual("warning,LLM.ollama,Ollama delete '{1}' failed (exit={2}|status={3}|body_chars={4}).,model-a,28,200,4",
		StrReplace(_LRL_Joined(Logged), ", ", "|"), "the body's length is logged, never its text")
	AssertTrue(Finish(0, "", _LRL_Does(World, "log", Error("controlled log failure"))))
	AssertEqual("1,0,1", _LRL_Joined(Results), "a failed log line does not lose the answer")

	_LLM_OllamaFinishDelete(Map("exit", 0, "status", 200, "body_read", true, "body", ""), "model-a",
		_LRL_Does(World, "callback", Error("controlled callback failure")))
	AssertEqual(1, World["successes"].Length, "the default log is the success line")
	AssertEqual("on_result", World["errors"][1][3], "a failed callback is named in the log")
}
Test("Ollama receipt: a deletion is logged and answered once", _LRL_With.Bind(_LCTR_FinishDelete))

class _LCTR_Http {
	Calls := []

	SetRequestHeader(Name, Value) {
		this.Calls.Push(Name . "=" . Value)
	}

	Send(Payload) {
		this.Calls.Push(Payload)
		return "sent"
	}
}

_LCTR_SendsJson() {
	Http := _LCTR_Http()
	AssertEqual("sent", _LLM_Ollama_SendUtf8(Http, "{}"))
	AssertEqual("Content-Type=application/json; charset=utf-8,{}", _LRL_Joined(Http.Calls))
}
Test("Ollama request: a WinHTTP body is declared as UTF-8 JSON", _LCTR_SendsJson)




; ===============================================
; ===============================================
; ======= 4/ Readiness ==========================
; ===============================================
; ===============================================

; Repeats an observation until the clock did not move across it.
_LCTR_AllowedAfter(Elapsed) {
	global _LLM_Ollama_WarmupStartedTick
	loop 1000 {
		Now := A_TickCount
		_LLM_Ollama_WarmupStartedTick := Now - Elapsed
		Allowed := LLM_OllamaAllowInference()
		if A_TickCount == Now
			return Allowed
	}
	throw Error("the native clock moved across every observation")
}

_LCTR_Readiness(World) {
	global _LLM_Ollama_IsReady, _LLM_Ollama_WarmupStartedTick, _LLM_Deps_State
	_LLM_Deps_State := "pending", _LLM_Ollama_WarmupStartedTick := 0
	for Ready in [true, false] {
		_LLM_Ollama_IsReady := Ready
		AssertEqual(Ready, LLM_OllamaIsReady())
		AssertEqual(Ready, LLM_OllamaAllowInference(), "a warm model needs nothing else")
	}
	AssertEqual(false, _LCTR_AllowedAfter(20000), "an unreachable server is never asked")
	_LLM_Deps_State := "ready"
	_LLM_Ollama_WarmupStartedTick := 0
	AssertEqual(false, LLM_OllamaAllowInference(), "a warmup that never started cannot be overdue")
	AssertEqual(false, _LCTR_AllowedAfter(7999))
	AssertEqual(true, _LCTR_AllowedAfter(8000), "after eight seconds a slow answer beats none")
	AssertEqual(true, _LCTR_AllowedAfter(8001))
	if A_TickCount > 8001 {
		_LLM_Ollama_WarmupStartedTick := 1
		AssertEqual(true, LLM_OllamaAllowInference(), "a warmup may start on the first tick")
	}
}
Test("Ollama readiness: a cold model is asked only after its warmup is overdue", _LRL_With.Bind(_LCTR_Readiness))
