; tests/unit/core/network/adapters/test_managed_request_exchange.ahk

; ==============================================================================
; MODULE: Managed Request Exchange
; DESCRIPTION:
; Follows one asynchronous request through its whole life with the worker child
; replaced by the test: the configuration it accepts, the private files it gives
; the child, the answer it publishes, and what an abort, a refused answer or a
; locked file leaves. No process starts and no host is reached.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fs\captured_log.ahk

; The child of one request, as the test plays it.
class _ReqExWorker {
	__New() {
		this.Spawns := 0
		this.Input := 0
		this.Folder := ""
		this.Terminations := 0
		this.TerminateResult := true
		this.StartResult := true
	}

	Spawn(Request, Executable, Arguments, OnDone, *) {
		this.Spawns += 1
		this.Executable := Executable, this.Arguments := Arguments, this.OnDone := OnDone
		this.Input := JsonParse(FileRead(Request.ManagedCapture["TmpFile"], "UTF-8"))
		this.Folder := Request.ManagedCapture["CaptureDir"]
		return {start: (*) => this.StartResult, terminate: (*) => this.Terminate()}
	}

	Terminate() {
		this.Terminations += 1
		if this.TerminateResult == "throw"
			throw Error("access denied")
		return this.TerminateResult
	}

	; The capability receipt the child writes before it is given the body.
	Admit(Request, State := "ready") {
		FileAppend('{"schema_version":1,"request_id":"' . Request.CleanupDebtId . '","state":"' . State
			. '","tls_backend":"schannel","child_quiesced":true}', this.Folder . "admission.json", "UTF-8-RAW")
		Request._PollManagedAdmission()
	}
}

; A request to a name that resolves nowhere, over a played child.
_ReqEx_New(Worker, Method := "GET", Url := "http://nowhere.invalid/a?b") {
	Request := 0
	Request := CurlAsyncRequest(Map("spawn", (Args*) => Worker.Spawn(Request, Args*)))
	Request.Open(Method, Url)
	return Request
}

; Runs Body(Worker) with the process-wide request state put back after it. Timers
; are held, so only the calls of the body move the request.
_ReqEx_In(Body) {
	global _HTTP_CURL_CLEANUP_DEBTS, _HTTP_CURL_CLEANUP_TIMER, _HTTP_CURL_ABORT_DEBTS, _HTTP_CURL_ABORT_TIMER
	global _HTTP_ACTIVE_REQUEST, _HTTP_REQUEST_GENERATION, HTTP_CURL_MAX_HEADER_BYTES, HTTP_CURL_CLEANUP_RETRY_MS
	Saved := [_HTTP_CURL_CLEANUP_DEBTS, _HTTP_CURL_CLEANUP_TIMER, _HTTP_CURL_ABORT_DEBTS, _HTTP_CURL_ABORT_TIMER,
		_HTTP_ACTIVE_REQUEST, _HTTP_REQUEST_GENERATION, HTTP_CURL_MAX_HEADER_BYTES, HTTP_CURL_CLEANUP_RETRY_MS]
	PreviousCritical := Critical("On")
	try {
		_HTTP_CURL_CLEANUP_DEBTS := Map(), _HTTP_CURL_CLEANUP_TIMER := 0
		_HTTP_CURL_ABORT_DEBTS := Map(), _HTTP_CURL_ABORT_TIMER := 0
		_HTTP_ACTIVE_REQUEST := 0
		Body.Call(_ReqExWorker())
	} finally {
		SetTimer(_HTTP_CurlRetryDeferredCleanup, 0), SetTimer(_HTTP_CurlRetryDeferredAborts, 0)
		_HTTP_CURL_CLEANUP_DEBTS := Saved[1], _HTTP_CURL_CLEANUP_TIMER := Saved[2]
		_HTTP_CURL_ABORT_DEBTS := Saved[3], _HTTP_CURL_ABORT_TIMER := Saved[4]
		_HTTP_ACTIVE_REQUEST := Saved[5], _HTTP_REQUEST_GENERATION := Saved[6]
		HTTP_CURL_MAX_HEADER_BYTES := Saved[7], HTTP_CURL_CLEANUP_RETRY_MS := Saved[8]
		Critical(PreviousCritical)
	}
}

_ReqEx_Thrown(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Type(Err)
	return ""
}





; ================================
; ================================
; ======= 1/ Pure readings =======
; ================================
; ================================

_ReqEx_Versions() {
	for Row in [["8.4.0", "8.4.0"], ["8.4.1", "8.4.0"], ["8.10.0", "8.4.0"], ["9.0.0", "8.4.0"], [" 8.4.0-DEV", "8.4.0"],
			["8.4.0.1", "8.4.0"]]
		AssertTrue(_HTTP_CurlVersionAtLeast(Row[1], Row[2]), Row[1] . " reaches " . Row[2])
	for Row in [["8.3.9", "8.4.0"], ["7.99.99", "8.4.0"], ["8.4.0", "8.4.1"], ["8.4", "8.4.0"], ["", "8.4.0"],
			["v8.4.0", "8.4.0"], ["8.4.0", "8"]]
		AssertFalse(_HTTP_CurlVersionAtLeast(Row[1], Row[2]), Row[1] . " does not reach " . Row[2])
}
Test("managed request: versions compare part by part as numbers", _ReqEx_Versions)

_ReqEx_Headers() {
	Last := _HTTP_CurlParseHeaders("HTTP/1.1 302 Found`r`nLocation: /x`r`n`r`nHTTP/2 200`r`nContent-Type:  a:b `r`nX-Empty:`r`n: none`r`nnoise`r`n`r`n")
	AssertEqual(200, Last["status"], "the last answer of a redirected exchange")
	AssertTrue(Last["status"] is Integer)
	AssertEqual("a:b", Last["headers"]["content-type"], "the value after the first colon, trimmed")
	AssertEqual("", Last["headers"]["x-empty"])
	AssertEqual(2, Last["headers"].Count, "a line without a name is no header, nor are those of the redirection")
	AssertEqual(404, _HTTP_CurlParseHeaders("HTTP/1.0 404")["status"], "a status without its reason")
	for Text in ["", "Content-Type: x", "HTTP/1.1 20 OK", "HTTP/1.1 2000 OK"] {
		None := _HTTP_CurlParseHeaders(Text)
		AssertEqual(0, None["status"], "no status line: " . Text)
		AssertEqual(0, None["headers"].Count, "and no header: " . Text)
	}
}
Test("managed request: the last header block of an exchange is the answer's", _ReqEx_Headers)

_ReqEx_SmallReadings() {
	AssertEqual(40, _HTTP_CurlRemaining(100, 50, () => 110), "what is left")
	AssertEqual(1, _HTTP_CurlRemaining(100, 50, () => 149))
	AssertEqual(0, _HTTP_CurlRemaining(100, 50, () => 150), "nothing at the end")
	AssertEqual(0, _HTTP_CurlRemaining(100, 50, () => 500), "never below nothing")
	for Text in ["", "a b", Chr(0xA0), Chr(0x20AC)]
		AssertTrue(_HTTP_CurlScalarIsSafe(Text), "a printable text")
	for Code in [0, 1, 9, 10, 13, 31, 127, 128, 159]
		AssertFalse(_HTTP_CurlScalarIsSafe("a" . Chr(Code) . "b"), "the control character " . Code)
	AssertFalse(_HTTP_CurlScalarIsSafe(5), "a number")
	First := _HTTP_CurlNextRequestId()
	AssertEqual(First + 1, _HTTP_CurlNextRequestId(), "each request has its own number")
}
Test("managed request: the remaining time, the safe texts and the numbers", _ReqEx_SmallReadings)

_ReqEx_Utf8() {
	for Row in [["61", true], ["C3A9", true], ["EFBFBD", true], ["F09F9880", true], ["C3", false], ["80", false],
			["61FF", false], ["EDA080", false]] {
		Bytes := Buffer(StrLen(Row[1]) // 2)
		loop Bytes.Size
			NumPut("UChar", Integer("0x" . SubStr(Row[1], 2 * A_Index - 1, 2)), Bytes, A_Index - 1)
		AssertEqual(Row[2] ? 1 : 0, HTTPIsValidUtf8(Bytes, Bytes.Size), "the bytes " . Row[1])
	}
}
Test("managed request: strict UTF-8 is what Windows accepts without repair", _ReqEx_Utf8)

_ReqEx_Orphans() {
	Folder := A_Temp . "\ergopti_reqex_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	try {
		Dead := 2147483647
		Mine := DllCall("Kernel32\GetCurrentProcessId", "UInt")
		Kept := [Mine . "_1.body", Dead . "_1.txt", Dead . "_x.body", Dead . "_1.body.old", "0" . Dead . "_1.body",
			"0_1.body", "4294967296_1.body", "9999999999_1.headers"]
		for Name in Kept
			FileAppend("x", Folder . "\ergopti_http_" . Name)
		for Name in [Dead . "_1.body", Dead . "_2.headers", Dead . "_30.conf"]
			FileAppend("x", Folder . "\ergopti_http_" . Name)
		_HTTP_CurlSweepOrphans(Folder)
		for Name in Kept
			AssertTrue(FileExist(Folder . "\ergopti_http_" . Name) != "", "kept: " . Name)
		Count := 0
		Loop Files, Folder . "\*"
			Count += 1
		AssertEqual(8, Count, "the files of an ended process are gone")
	} finally
		DirDelete(Folder, true)
}
Test("managed request: only the exact files of an ended process are swept", _ReqEx_Orphans)





; ================================
; ================================
; ======= 2/ Configuration =======
; ================================
; ================================

_ReqEx_Configuration() {
	Request := CurlAsyncRequest()
	AssertEqual("ValueError", _ReqEx_Thrown(() => Request.Open("GET", "http://h/", false)), "a synchronous request")
	for Method in ["PUT", "", "HEAD"]
		AssertEqual("ValueError", _ReqEx_Thrown(ObjBindMethod(Request, "Open"), Method, "http://h/"), "the method <" . Method . ">")
	AssertEqual("ValueError", _ReqEx_Thrown(() => Request.Open("GET", "http://h/`n")), "a control character")
	AssertEqual("", Request.Method . Request.Url, "a refused opening sets nothing")
	for Method in ["get", "Post", "DELETE"] {
		Request.Open(Method, "http://h/" . A_Index)
		AssertEqual(["GET", "POST", "DELETE"][A_Index], Request.Method)
		AssertEqual("http://h/" . A_Index, Request.Url)
	}
	for Row in [["", "v"], ["a b", "v"], ["a:", "v"], ["a", "v`r"], ["a`t", "v"], ["a", 5], [5, "v"], [Chr(0xE9), "v"]]
		AssertEqual("ValueError", _ReqEx_Thrown(ObjBindMethod(Request, "SetRequestHeader"), Row[1], Row[2]), "header " . A_Index)
	AssertEqual(0, Request.Headers.Count, "a refused header is not kept")
	Request.SetRequestHeader("X-One", "v 1")
	AssertEqual("v 1", Request.Headers["X-One"])

	AssertFalse(Request.ProxySelected, "no proxy is chosen at first")
	for Proxy in ["h:80", "ftp://h", 5]
		AssertEqual("ValueError", _ReqEx_Thrown(ObjBindMethod(Request, "SetProxy"), Proxy), "the proxy " . Proxy)
	AssertFalse(Request.ProxySelected, "a refused proxy chooses nothing")
	for Proxy in ["", "http://h", "http://[::1]:80", "socks5h://u:p@h:1"] {
		Request.SetProxy(Proxy)
		AssertEqual(Proxy, Request.Proxy)
		AssertTrue(Request.ProxySelected, "direct is a choice too")
	}

	for Path in ["", 5, "C:\a`nb"]
		AssertEqual("ValueError", _ReqEx_Thrown(ObjBindMethod(Request, "SetOutputFile"), Path), "the output " . A_Index)
	AssertEqual("", Request.OutputPath)
}
Test("managed request: a refused setting changes nothing", _ReqEx_Configuration)

_ReqEx_Bounds() {
	Request := CurlAsyncRequest()
	AssertEqual(8388608, Request.MaxResponseBytes, "eight MiB by default")
	for Bytes in [0, -1, "5", 1.5, 0x80000000, 8388609]
		AssertEqual("ValueError", _ReqEx_Thrown(ObjBindMethod(Request, "SetMaxResponseBytes"), Bytes), "the bound " . Bytes)
	AssertEqual(8388608, Request.MaxResponseBytes, "a refused bound changes nothing")
	for Bytes in [1, 8388608] {
		Request.SetMaxResponseBytes(Bytes)
		AssertEqual(Bytes, Request.MaxResponseBytes)
	}
	Request.SetOutputFile("C:\out.bin")
	AssertEqual("C:\out.bin", Request.OutputPath)
	for Bytes in [8388609, 0x7FFFFFFF] {
		Request.SetMaxResponseBytes(Bytes)
		AssertEqual(Bytes, Request.MaxResponseBytes, "a file may be larger than a text in memory")
	}
	AssertEqual("ValueError", _ReqEx_Thrown(() => Request.SetMaxResponseBytes(0x80000000)), "but stays a 32-bit size")

	AssertEqual(5000, Request.ConnectTimeoutMs)
	AssertEqual(30000, Request.TotalTimeoutMs)
	Request.SetTimeouts(1, 20, 300, 4000)
	AssertEqual(21, Request.ConnectTimeoutMs, "resolving and connecting")
	AssertEqual(4321, Request.TotalTimeoutMs, "the whole exchange")
	Request.SetTimeouts(0, 0, 0, 0)
	AssertEqual(1, Request.ConnectTimeoutMs, "never without a limit")
	AssertEqual(1, Request.TotalTimeoutMs, "never without a limit")
	Request.SetTimeouts(-5, 2, 0, 0)
	AssertEqual(1, Request.ConnectTimeoutMs)
	AssertEqual(1, Request.TotalTimeoutMs)
	Request.SetDeadline(7, 9)
	AssertEqual(7, Request.DeadlineStart)
	AssertEqual(9, Request.DeadlineTimeout)
}
Test("managed request: response bounds and time limits", _ReqEx_Bounds)

_ReqEx_BeforeSend(Worker) {
	Request := CurlAsyncRequest(Map("spawn", (Args*) => Worker.Spawn(Request, Args*), "before_launch", 5))
	AssertEqual("Error", _ReqEx_Thrown(() => Request.Send()), "a request that was not opened")
	AssertFalse(Request.WaitForResponse(5), "nothing is complete")
	AssertEqual("", Request.GetResponseHeader("any"))
	AssertEqual("TypeError", _ReqEx_Thrown(() => Request._DispatchPortFn("before_launch")), "a port that is no function")
	AssertEqual(0, Request._DispatchPortFn("absent"))
	AssertEqual(0, CurlAsyncRequest()._DispatchPortFn("spawn"), "production has no port")
	Request.Open("GET", "http://nowhere.invalid/")
	AssertTrue(Request.Abort(), "a request can be aborted before it starts")
	Answer := Request.Send()
	AssertTrue(Answer is Integer && Answer == 0, "and then sends nothing")
	AssertEqual(0, Worker.Spawns)
}
Test("managed request: nothing starts before an opening or after an abort", () => _ReqEx_In(_ReqEx_BeforeSend))





; ======================================
; ======================================
; ======= 3/ A complete exchange =======
; ======================================
; ======================================

_ReqEx_Receipt(Status, Ok := "true", Quiesced := "true", Extra := "") {
	return '{"schema_version":1,"child_quiesced":' . Quiesced . ',"ok":' . Ok . ',"status":' . Status
		. ',"receipt":{"stage":"done"}' . Extra . '}'
}

_ReqEx_Exchange(Worker) {
	global _SharedDir, _VendorDir
	Request := _ReqEx_New(Worker, "POST")
	Request.SetRequestHeader("X-One", "1"), Request.SetRequestHeader("X-Two", 'a"b')
	Request.SetProxy("http://relay.invalid:8080")
	Sent := Request.Send('{"secret":1}')
	AssertTrue(Sent is Integer && Sent == 1, "the child started")
	AssertEqual("Error", _ReqEx_Thrown(() => Request.Send()), "a request is sent once")
	AssertEqual("Error", _ReqEx_Thrown(() => Request.SetMaxResponseBytes(5)), "its bound is fixed")
	AssertEqual("Error", _ReqEx_Thrown(() => Request.SetManagedRouting()), "and its route too")
	AssertEqual(1, Worker.Spawns)
	Count := Worker.Arguments.Length
	AssertEqual("-File", Worker.Arguments[Count - 3])
	AssertEqual(_VendorDir . "\ergopti_managed_http_worker.ps1", Worker.Arguments[Count - 2])
	AssertEqual("-InputPath", Worker.Arguments[Count - 1])
	AssertEqual(Worker.Folder . "request.json", Worker.Arguments[Count])

	Input := Worker.Input
	Expected := Map("schema_version", 1, "url", "http://nowhere.invalid/a?b", "method", "POST", "body", "",
		"request_id", Request.CleanupDebtId, "response_path", Request.BodyPath, "header_path", Request.HeaderPath, "progress_path", Worker.Folder . "progress.txt",
		"policy_path", _SharedDir . "\core\network\data\proxy_policy.json", "defaults_path", _SharedDir . "\updater\data\defaults.json",
		"route_path", _VendorDir . "\ergopti_network_routes.ps1", "max_response_bytes", 8388608, "max_header_bytes", 262144,
		"connect_timeout_ms", 5000, "user_agent", Identifiers.App.NAME, "revocation_best_effort", 1, "fixed_proxy", "http://relay.invalid:8080",
		"started_tick", Request.DeadlineStart, "deadline_ms", 30000)
	for Name, Value in Expected
		AssertEqual(Value, Input[Name], "the child's " . Name)
	AssertEqual(Expected.Count + 2, Input.Count, "and only the budget and an empty header list besides")
	AssertEqual(0, Input["headers"].Length, "the headers wait for the admission")
	AssertTrue(Input["budget_ms"] > 0 && Input["budget_ms"] <= 30000, "the time left")

	Request._PollManagedAdmission()
	AssertEqual("", FileExist(Worker.Folder . "transport.json"), "no body before the child is admitted")
	Worker.Admit(Request)
	Transport := JsonParse(FileRead(Worker.Folder . "transport.json", "UTF-8"))
	AssertEqual(1, Transport["schema_version"])
	AssertEqual(Request.CleanupDebtId, Transport["request_id"])
	AssertEqual('{"secret":1}', Transport["body"], "the admitted child receives the body")
	AssertEqual(2, Transport["headers"].Length)
	AssertEqual("X-One", Transport["headers"][1]["name"])
	AssertEqual("1", Transport["headers"][1]["value"])
	AssertEqual("X-Two", Transport["headers"][2]["name"])
	AssertEqual('a"b', Transport["headers"][2]["value"])
	AssertEqual("", FileExist(Worker.Folder . "transport.pending"), "published by one rename")
	AssertEqual("", Request.ManagedTransportImage, "and no longer held")

	FileAppend("caf" . Chr(0xE9), Request.BodyPath, "UTF-8-RAW")
	FileAppend("HTTP/1.1 201 Created`r`nX-Kind: Yes`r`n`r`n", Request.HeaderPath, "UTF-8-RAW")
	Worker.OnDone.Call(0, _ReqEx_Receipt(201), "")
	AssertTrue(Request.WaitForResponse(), "complete")
	AssertEqual(201, Request.Status)
	AssertEqual("caf" . Chr(0xE9), Request.ResponseText, "every character of the body")
	AssertTrue(Request.ResponseEncodingValid)
	AssertEqual("Yes", Request.GetResponseHeader("x-KIND"), "a header is asked in any case")
	AssertEqual("done", Request.NativeReceipt["stage"])
	AssertEqual(0, Request.Handle, "the child is released")
	AssertFalse(Request.HasOwnProp("NativeDispatchRefused"), "nothing was refused")
	AssertEqual("", FileExist(Request.BodyPath) . FileExist(Request.HeaderPath) . DirExist(Worker.Folder), "no private file stays")
	Worker.OnDone.Call(0, _ReqEx_Receipt(500), "")
	AssertEqual(201, Request.Status, "a second completion changes nothing")
	AssertTrue(Request.Abort(), "a complete request has nothing to abort")
	AssertFalse(Request.Aborted)
	AssertEqual(0, Worker.Terminations)
	AssertEqual("Error", _ReqEx_Thrown(() => Request.Send()), "nor to send again")
}
Test("managed request: a whole exchange over a played child", () => _ReqEx_In(_ReqEx_Exchange))

_ReqEx_Routes(Worker) {
	Request := _ReqEx_New(Worker)
	Request.SetProxy("http://user:pass@relay.invalid:8080")
	Request.RevocationBestEffort := false
	Request.Send()
	AssertEqual("override", Worker.Input["fixed_proxy"], "a relay with credentials is only named")
	AssertEqual(0, Worker.Input["revocation_best_effort"])
	Request.Abort()

	Request := _ReqEx_New(Worker)
	Request.SetProxy("http://relay.invalid:8080")
	Request.SetManagedRouting(() => Map("auto_detect", true, "pac_url", "http://pac.invalid/", "proxy", "p:1", "bypass", "b"))
	Request.Send()
	AssertFalse(Worker.Input.Has("fixed_proxy"), "a managed route ignores the fixed one")
	Settings := Worker.Input["settings_override"]
	for Name, Value in Map("Ok", 1, "Absent", 0, "NativeError", 0, "FailureOrigin", "", "AutoDetect", 1,
			"PacUrl", "http://pac.invalid/", "Proxy", "p:1", "Bypass", "b")
		AssertEqual(Value, Settings[Name], "the setting " . Name)
	Request.Abort()

	Request := _ReqEx_New(Worker)
	Request.SetManagedRouting(() => 5)
	Spawns := Worker.Spawns
	Answer := Request.Send()
	AssertTrue(Answer is Integer && Answer == 0, "settings that are no map refuse the request")
	AssertEqual(Spawns, Worker.Spawns, "before any child")
	AssertTrue(Request.NativeDispatchRefused, "and the refusal is known as one of this machine")

	Request := _ReqEx_New(Worker)
	Request.SetOutputFile(A_Temp . "\ergopti_reqex_out.bin")
	Request.Send()
	AssertFalse(Worker.Input.Has("fixed_proxy"), "no proxy was chosen")
	AssertFalse(Worker.Input.Has("settings_override"), "nor any setting")
	AssertEqual(A_Temp . "\ergopti_reqex_out.bin", Worker.Input["response_path"], "the caller's file")
	Worker.Admit(Request)
	FileAppend("HTTP/1.1 200 OK`r`n`r`n", Request.HeaderPath, "UTF-8-RAW")
	Worker.OnDone.Call(0, _ReqEx_Receipt(200), "")
	AssertEqual(200, Request.Status)
	AssertEqual("", Request.ResponseText, "a body written to a file is not read")
}
Test("managed request: the route and output the child is told", () => _ReqEx_In(_ReqEx_Routes))





; ==================================
; ==================================
; ======= 4/ Refused answers =======
; ==================================
; ==================================

; One exchange up to its completion, returned complete.
_ReqEx_Finish(Worker, ExitCode, Receipt, Stderr := "", Body := "ok", Headers := "HTTP/1.1 200 OK`r`n`r`n", MaxBytes := 0) {
	Request := _ReqEx_New(Worker)
	if MaxBytes
		Request.SetMaxResponseBytes(MaxBytes)
	Request.Send()
	Worker.Admit(Request)
	if Body is Buffer {
		File := FileOpen(Request.BodyPath, "w")
		File.RawWrite(Body)
		File.Close()
	} else
		FileAppend(Body, Request.BodyPath, "UTF-8-RAW")
	FileAppend(Headers, Request.HeaderPath, "UTF-8-RAW")
	Worker.OnDone.Call(ExitCode, Receipt, Stderr)
	AssertTrue(Request.Completed, "every completion ends the request")
	AssertEqual("", FileExist(Request.BodyPath) . FileExist(Request.HeaderPath), "and removes its files")
	return Request
}

_ReqEx_AcceptedStatuses(Worker) {
	for Status in [100, 200, 599]
		AssertEqual("ok", _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(Status)).ResponseText, "the status " . Status)
	AssertEqual(200, _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(404)).Status, "the published status is the header block's")
	Exact := _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(200), , "12345", , 5)
	AssertEqual("12345", Exact.ResponseText, "a body of exactly the bound")
	Empty := _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(204), , "")
	AssertEqual("", Empty.ResponseText)
	AssertTrue(Empty.ResponseEncodingValid, "an empty body is valid UTF-8")
	AssertEqual(200, Empty.Status)
}
Test("managed request: the answers at the edges are accepted", () => _ReqEx_In(_ReqEx_AcceptedStatuses))

_ReqEx_RefusedAnswers(Worker) {
	Good := _ReqEx_Receipt(200)
	for Row in [[1, Good, ""], [0, Good, "warning"], [0, _ReqEx_Receipt(200, "false"), ""], [0, _ReqEx_Receipt(99), ""],
			[0, _ReqEx_Receipt(600), ""], [0, _ReqEx_Receipt('"200"'), ""], [0, _ReqEx_Receipt(200, "true", "false"), ""],
			[0, _ReqEx_Receipt(200, "true", '"1"'), ""], [0, StrReplace(Good, '"schema_version":1', '"schema_version":2'), ""],
			[0, "[]", ""], [0, "", ""], [0, "not json", ""]] {
		Request := _ReqEx_Finish(Worker, Row[1], Row[2], Row[3])
		AssertEqual(0, Request.Status, "no status, case " . A_Index)
		AssertEqual("", Request.ResponseText, "no text, case " . A_Index)
		AssertEqual(0, Request.ResponseHeaders.Count, "no header, case " . A_Index)
		AssertFalse(Request.Aborted, "a refused answer is no abort, case " . A_Index)
		AssertFalse(Request.HasOwnProp("NativeDispatchRefused"), "a request that left is no refused dispatch, case " . A_Index)
	}
	AssertEqual(0, _ReqEx_Finish(Worker, 0, Good, , "123456", , 5).Status, "a body one byte above its bound")
}
Test("managed request: an incomplete or failed receipt publishes nothing", () => _ReqEx_In(_ReqEx_RefusedAnswers))

_ReqEx_BodyEncoding(Worker) {
	Broken := Buffer(2)
	NumPut("UChar", 0x61, "UChar", 0xFF, Broken)
	Request := _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(200), , Broken)
	AssertFalse(Request.ResponseEncodingValid, "a caller that needs exact text can refuse it")
	AssertEqual("a" . Chr(0xFFFD), Request.ResponseText, "the text shows the repair")
}
Test("managed request: a body that is not UTF-8 is marked", () => _ReqEx_In(_ReqEx_BodyEncoding))

_ReqEx_HeaderBound(Worker) {
	global HTTP_CURL_MAX_HEADER_BYTES
	Headers := "HTTP/1.1 200 OK`r`n`r`n"
	HTTP_CURL_MAX_HEADER_BYTES := StrLen(Headers)
	AssertEqual(200, _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(200)).Status, "headers of exactly the bound")
	HTTP_CURL_MAX_HEADER_BYTES := StrLen(Headers) - 1
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(_ReqEx_Finish(Worker, 0, _ReqEx_Receipt(200))))
	AssertEqual(0, Answers[1].Status, "one byte more refuses the answer")
	AssertEqual("", Answers[1].ResponseText)
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [HttpClient]", "response headers exceeded"), "and is logged")
}
Test("managed request: response headers above their bound refuse the answer", () => _ReqEx_In(_ReqEx_HeaderBound))

_ReqEx_ReceiptNotes(Worker) {
	Lines := CoreCapturedLog(() => _ReqEx_Finish(Worker, 0,
		_ReqEx_Receipt(200, "true", "true", ',"pac_fallback_stage":"native_pac_download"')))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [Network]", "unusable at native_pac_download"), "the fallback is said")
	Lines := CoreCapturedLog(() => _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(200)))
	AssertEqual(0, CoreCapturedLogCount(Lines, "[Network]"), "and only then")
	AssertEqual(0, CoreCapturedLogCount(Lines, "exception(s) of the Windows proxy settings"))
	Lines := CoreCapturedLog(() => _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(200, "true", "true", ',"exceptions_left_out":97')))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "97 exception(s) of the Windows proxy settings"),
		"the exceptions the worker could not read are said")

	; A child that refused before it was given the body never dispatched the request.
	for Row in [["false", 0, true], ["false", 500, false], ["true", 0, false]] {
		Request := _ReqEx_New(Worker)
		Request.Send()
		Worker.OnDone.Call(1, _ReqEx_Receipt(Row[2], Row[1]), "")
		AssertEqual(Row[3] ? 1 : 0, Request.HasOwnProp("NativeDispatchRefused"), "refused before dispatch, case " . A_Index)
	}
}
Test("managed request: what the receipt says besides the answer", () => _ReqEx_In(_ReqEx_ReceiptNotes))

_ReqEx_RefusedAdmissions(Worker) {
	for Row in [["state", "ready", "failed"], ["tls_backend", "schannel", "openssl"], ["schema_version", "1", "2"],
			["child_quiesced", "true", "false"]] {
		Request := _ReqEx_New(Worker)
		Request.Send()
		Ack := '{"schema_version":1,"request_id":"' . Request.CleanupDebtId
			. '","state":"ready","tls_backend":"schannel","child_quiesced":true}'
		Quote := InStr(Ack, '"' . Row[1] . '":"') ? '"' : ""
		FileAppend(StrReplace(Ack, '"' . Row[1] . '":' . Quote . Row[2] . Quote, '"' . Row[1] . '":' . Quote . Row[3] . Quote),
			Worker.Folder . "admission.json", "UTF-8-RAW")
		Before := Worker.Terminations
		Request._PollManagedAdmission()
		AssertTrue(Request.Aborted && Request.Completed, "an admission with another " . Row[1] . " ends the request")
		AssertTrue(Request.NativeDispatchRefused, "as a refusal of this machine")
		AssertEqual(Before + 1, Worker.Terminations, "with its child")
	}
	; An admission file above its private bound is not read.
	Request := _ReqEx_New(Worker)
	Request.Send()
	Ack := '{"schema_version":1,"request_id":"' . Request.CleanupDebtId . '","state":"ready","tls_backend":"schannel","child_quiesced":true}'
	FileAppend(Format("{:-8193}", Ack), Worker.Folder . "admission.json", "UTF-8-RAW")
	Request._PollManagedAdmission()
	AssertTrue(Request.Aborted, "8193 bytes")
	Request := _ReqEx_New(Worker)
	Request.Send()
	Ack := '{"schema_version":1,"request_id":"' . Request.CleanupDebtId . '","state":"ready","tls_backend":"schannel","child_quiesced":true}'
	FileAppend(Format("{:-8192}", Ack), Worker.Folder . "admission.json", "UTF-8-RAW")
	Request._PollManagedAdmission()
	AssertTrue(Request.ManagedPayloadPublished, "8192 bytes")
	Request.Abort()
}
Test("managed request: a child without the exact capabilities is given nothing",
	() => _ReqEx_In(_ReqEx_RefusedAdmissions))





; ==========================
; ==========================
; ======= 5/ Endings =======
; ==========================
; ==========================

_ReqEx_Aborts(Worker) {
	Request := _ReqEx_New(Worker)
	Request.Send()
	Answer := Request.Abort()
	AssertTrue(Answer is Integer && Answer == 1, "the child ended")
	AssertEqual(1, Worker.Terminations)
	AssertTrue(Request.Aborted && Request.Completed)
	AssertEqual(0, Request.Handle)
	AssertEqual("", DirExist(Worker.Folder), "its private files are gone")
	AssertTrue(Request.Abort(), "a second abort has nothing to end")
	AssertEqual(1, Worker.Terminations)
	Worker.OnDone.Call(0, _ReqEx_Receipt(200), "")
	AssertEqual(0, Request.Status, "a late answer is not published")
}
Test("managed request: an abort ends the child once", () => _ReqEx_In(_ReqEx_Aborts))

; Ended at its deadline, the child answers nothing: the steps it noted are all that says
; where it stood. Only its fixed words and their times are kept for the log.
_ReqEx_Steps(Worker) {
	for Row in [
		["started 10:00:00.120`nloaded 10:00:00.480`n", "started 10:00:00.120, loaded 10:00:00.480"],
		["http_send 23:59:59.999`n", "http_send 23:59:59.999"],
		["started 10:00:00.120`nhttps://host/?key=1 10:00:00.480`n", ""],
		["started 10:00:00.120 secret`n", ""],
		["", ""],
	] {
		Request := _ReqEx_New(Worker)
		Request.Send()
		AssertEqual(Worker.Folder . "progress.txt", Worker.Input["progress_path"], "the child knows where to note them")
		FileAppend(Row[1], Worker.Folder . "progress.txt", "UTF-8-RAW")
		AssertTrue(Request.Abort())
		AssertEqual(Row[2], Request.ManagedSteps)
		AssertEqual("", DirExist(Worker.Folder), "and the file is gone with the others")
	}
}
Test("managed request: a child ended at its deadline leaves the steps it noted", () => _ReqEx_In(_ReqEx_Steps))

_ReqEx_StepsUnread() {
	AssertEqual("", _HTTP_CurlReadSteps(A_Temp . "\no_steps_" . A_TickCount . ".txt"), "a child that noted nothing")
	AssertEqual("", _HTTP_CurlReadSteps(A_WinDir), "steps that cannot be read")
}
Test("managed request: steps missing or unreadable are no steps", _ReqEx_StepsUnread)

; The steps are read before their file goes: a folder that cannot go yet is tried again without them.
_ReqEx_StepsKept(Worker) {
	global _HTTP_CURL_CLEANUP_DEBTS
	Request := _ReqEx_New(Worker)
	Request.Send()
	FileAppend("started 10:00:00.120`n", Worker.Folder . "progress.txt", "UTF-8-RAW")
	FileAppend("x", Worker.Folder . "held.txt")
	AssertTrue(Request.Abort())
	AssertEqual("", FileExist(Worker.Folder . "progress.txt"))
	AssertEqual(1, _HTTP_CURL_CLEANUP_DEBTS.Count, "the folder is owed")
	FileDelete(Worker.Folder . "held.txt")
	_HTTP_CurlRetryDeferredCleanup()
	AssertEqual("", DirExist(Worker.Folder), "it goes at the next try")
	AssertEqual("started 10:00:00.120", Request.ManagedSteps, "and the steps stay known")
}
Test("managed request: a cleanup tried again keeps the steps already read", () => _ReqEx_In(_ReqEx_StepsKept))

_ReqEx_RefusedAborts(Worker) {
	global _HTTP_CURL_ABORT_DEBTS, _HTTP_CURL_ABORT_TIMER
	Request := _ReqEx_New(Worker)
	Request.Send()
	Handle := Request.Handle, Answers := []
	Worker.TerminateResult := false
	Lines := CoreCapturedLog(() => (Answers.Push(Request.Abort()), Answers.Push(Request.Abort())))
	AssertTrue(Answers[1] is Integer && Answers[1] == 0 && Answers[2] == 0, "a child that lives is no abort")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "termination was refused"), "said once")
	AssertFalse(Request.Completed)
	AssertTrue(Request.Handle == Handle, "the exact child stays owned")
	AssertTrue(_HTTP_CURL_ABORT_DEBTS[Request.CleanupDebtId] == Request, "and the request too")
	AssertTrue(IsObject(_HTTP_CURL_ABORT_TIMER), "with one retry ahead")
	Worker.TerminateResult := "throw"
	_HTTP_CurlRetryDeferredAborts()
	AssertEqual(3, Worker.Terminations, "the retry asks again")
	AssertEqual(1, _HTTP_CURL_ABORT_DEBTS.Count, "a termination that throws is refused too")
	Worker.TerminateResult := true
	_HTTP_CurlRetryDeferredAborts()
	AssertTrue(Request.Completed, "the child ended")
	AssertEqual(0, _HTTP_CURL_ABORT_DEBTS.Count, "nothing is owed")
	AssertEqual(0, _HTTP_CURL_ABORT_TIMER, "and nothing is ahead")
}
Test("managed request: a child that refuses to end stays owned until it does",
	() => _ReqEx_In(_ReqEx_RefusedAborts))

_ReqEx_StartRefused(Worker) {
	Worker.StartResult := false
	Request := _ReqEx_New(Worker)
	Answer := Request.Send()
	AssertTrue(Answer is Integer && Answer == 0, "a child that does not start")
	AssertTrue(Request.Aborted && Request.Completed && Request.NativeDispatchRefused, "ends the request as refused here")
	AssertEqual(1, Worker.Terminations, "its partial child is ended once")
	AssertEqual("", DirExist(Worker.Folder))
}
Test("managed request: a child that does not start refuses the request", () => _ReqEx_In(_ReqEx_StartRefused))

_ReqEx_Liveness(Worker) {
	Current := true
	Request := _ReqEx_New(Worker)
	Request.SetManagedRouting(0, () => Current)
	Request.SetDeadline(A_TickCount, 60000)
	AssertTrue(Request._ManagedIsLive(), "its owner still wants it")
	Current := "yes"
	AssertFalse(Request._ManagedIsLive(), "only true admits")
	Current := false
	Request.Send()
	AssertEqual(0, Worker.Spawns, "a request nobody wants starts no child")
	AssertTrue(Request.Aborted)
	AssertFalse(Request.HasOwnProp("NativeDispatchRefused"), "which is no refusal of this machine")
	AssertFalse(Request.ManagedPauseRevoked, "nor a pause")

	Throwing := _ReqEx_New(Worker)
	Throwing.SetManagedRouting(0, (*) => _ReqEx_Raise())
	Throwing.SetDeadline(A_TickCount, 60000)
	AssertFalse(Throwing._ManagedIsLive(), "an owner that throws does not admit")
	Spent := _ReqEx_New(Worker)
	Spent.SetDeadline(A_TickCount - 100, 100)
	AssertFalse(Spent._ManagedIsLive(), "a spent deadline")
	Answer := Spent.Send()
	AssertTrue(Spent.Aborted && Worker.Spawns == 0, "starts no child")
}
_ReqEx_Raise() {
	throw Error("owner gone")
}
Test("managed request: a request without a live owner or time starts nothing", () => _ReqEx_In(_ReqEx_Liveness))

_ReqEx_PauseRecord(Worker) {
	Request := _ReqEx_New(Worker)
	Request.SetDeadline(A_TickCount, 60000)
	Request._RetainManagedPauseRevocation(false)
	AssertFalse(Request.ManagedPauseRevoked, "no pause")
	Request._RetainManagedPauseRevocation(true)
	AssertTrue(Request.ManagedPauseRevoked, "a pause that stopped a live request")
	for Field in ["Completed", "Aborted"] {
		Ended := _ReqEx_New(Worker)
		Ended.SetDeadline(A_TickCount, 60000)
		Ended.%Field% := true
		Ended._RetainManagedPauseRevocation(true)
		AssertFalse(Ended.ManagedPauseRevoked, "a request already ended: " . Field)
	}
	Spent := _ReqEx_New(Worker)
	Spent.SetDeadline(A_TickCount - 100, 100)
	Spent._RetainManagedPauseRevocation(true)
	AssertFalse(Spent.ManagedPauseRevoked, "a deadline already spent")
}
Test("managed request: a pause is the cause only of a request it stopped", () => _ReqEx_In(_ReqEx_PauseRecord))

_ReqEx_Deadline(Worker) {
	Request := _ReqEx_New(Worker)
	Request.Send()
	Request._Deadline()
	AssertFalse(Request.Aborted, "a deadline ahead ends nothing")
	Request.SetDeadline(A_TickCount - 100, 100)
	Request._Deadline()
	AssertTrue(Request.Aborted && Request.Completed, "a spent one ends the request")
	AssertEqual(1, Worker.Terminations)
	Request._Deadline()
	AssertEqual(1, Worker.Terminations, "once")
}
Test("managed request: the deadline ends the request once spent", () => _ReqEx_In(_ReqEx_Deadline))

_ReqEx_LockedFile(Worker) {
	global _HTTP_CURL_CLEANUP_DEBTS, _HTTP_CURL_CLEANUP_TIMER
	Request := _ReqEx_New(Worker)
	Lock := FileOpen(Request.BodyPath, "w-rwd")
	try {
		Lines := CoreCapturedLog(() => (Request._Cleanup(), Request._Cleanup()))
		AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "Deferring curl artifact cleanup"), "said once")
		AssertTrue(Request.CleanupPending)
		AssertTrue(_HTTP_CURL_CLEANUP_DEBTS[Request.CleanupDebtId] == Request, "the request keeps its file")
		AssertTrue(IsObject(_HTTP_CURL_CLEANUP_TIMER), "with one retry ahead")
		_HTTP_CurlRetryDeferredCleanup()
		AssertEqual(1, _HTTP_CURL_CLEANUP_DEBTS.Count, "a file still locked stays owed")
	} finally
		Lock.Close()
	Lines := CoreCapturedLog(_HTTP_CurlRetryDeferredCleanup)
	AssertEqual("", FileExist(Request.BodyPath), "the released file is deleted")
	AssertEqual(0, _HTTP_CURL_CLEANUP_DEBTS.Count, "nothing is owed")
	AssertEqual(0, _HTTP_CURL_CLEANUP_TIMER, "nothing is ahead")
	AssertFalse(Request.CleanupPending)
	AssertEqual(1, CoreCapturedLogCount(Lines, "[INFO] [HttpClient]", "cleanup completed"), "and said")
	Answer := Request._Cleanup()
	AssertTrue(Answer is Integer && Answer == 1, "a clean request has nothing to do")
}
Test("managed request: a locked private file is deleted once released", () => _ReqEx_In(_ReqEx_LockedFile))





; ===========================
; ===========================
; ======= 6/ The port =======
; ===========================
; ===========================

; Plays CurlAsyncRequest.Send for HTTPPost, which builds its own request.
_ReqEx_WithSend(Fn, Body) {
	Original := CurlAsyncRequest.Prototype.GetOwnPropDesc("Send")
	try {
		CurlAsyncRequest.Prototype.DefineProp("Send", {call: Fn})
		return Body.Call()
	} finally
		CurlAsyncRequest.Prototype.DefineProp("Send", Original)
}

_ReqEx_Post(*) {
	Seen := [], Results := []
	Answer := (Status, Text) => ((Request, Payload := "") => (
		Seen.Push({method: Request.Method, url: Request.Url, headers: Request.Headers, body: Payload,
			deadline: Request.DeadlineTimeout, active: HTTPIsActive()}),
		Request.Status := Status, Request.ResponseText := Text, Request.Completed := true, true))
	Post := () => HTTPPost("http://nowhere.invalid/p", Map("X-A", "1"), "{}", (Result) => Results.Push(Result))
	for Row in [[200, 1, ""], [299, 1, ""], [199, 0, "HTTP 199"], [300, 0, "HTTP 300"], [404, 0, "HTTP 404"]] {
		_ReqEx_WithSend(Answer(Row[1], "text " . Row[1]), Post)
		Result := Results[A_Index]
		AssertEqual(Row[2], Result["ok"], "the success of " . Row[1])
		AssertEqual(Row[1], Result["status"])
		AssertEqual("text " . Row[1], Result["body"], "the body of " . Row[1])
		AssertEqual(Row[3], Result["error"], "the error of " . Row[1])
	}
	AssertEqual("POST", Seen[1].method)
	AssertEqual("http://nowhere.invalid/p", Seen[1].url)
	AssertEqual("1", Seen[1].headers["X-A"])
	AssertEqual("{}", Seen[1].body)
	AssertEqual(120000, Seen[1].deadline, "thirty seconds for each of the four phases")
	AssertEqual(1, Seen[1].active, "active while it is sent")
	AssertEqual(0, HTTPIsActive(), "and idle after")
}
Test("http port: a post answers its callback once with the exchange", () => _ReqEx_In(_ReqEx_Post))

_ReqEx_PostRefusals(*) {
	Results := []
	Refuse := (*) => 0
	_ReqEx_WithSend(Refuse, () => HTTPPost("http://nowhere.invalid/", 0, "", (Result) => Results.Push(Result)))
	AssertFalse(Results[1]["ok"])
	AssertEqual(0, Results[1]["status"])
	AssertTrue(Results[1]["error"] != "", "a refused dispatch says so")
	AssertEqual(0, HTTPIsActive())
	Lines := CoreCapturedLog(() => HTTPPost("http://secret.invalid/`n", 0, "", (Result) => Results.Push(Result)))
	AssertFalse(Results[2]["ok"], "a refused address")
	AssertEqual("HTTP URL contains a control character.", Results[2]["error"])
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "request refused before dispatch"))
	AssertEqual(0, CoreCapturedLogCount(Lines, "secret"), "without the address")
	Lines := CoreCapturedLog(() => HTTPPost("http://h/`n", 0, "", (*) => _ReqEx_Raise()))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [HttpClient]", "completion callback threw: owner gone"))
	Lines := CoreCapturedLog(() => _ReqEx_WithSend(Refuse, () => HTTPPost("http://h/", 0, "", (*) => _ReqEx_Raise())))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [HttpClient]", "completion callback threw: owner gone"))
	HTTPPost("http://h/`n", 0, "", 0)
	AssertEqual(2, Results.Length, "a call without a callback is allowed")
}
Test("http port: a refused post answers its callback and never throws", () => _ReqEx_In(_ReqEx_PostRefusals))

_ReqEx_Cancel(*) {
	global _HTTP_ACTIVE_REQUEST, _HTTP_REQUEST_GENERATION
	AssertEqual(0, HTTPIsActive())
	Before := _HTTP_REQUEST_GENERATION
	HTTPCancel()
	AssertEqual(Before + 1, _HTTP_REQUEST_GENERATION, "a cancellation outdates what waits")
	Aborts := []
	_HTTP_ACTIVE_REQUEST := {Abort: (*) => Aborts.Push(1)}
	AssertEqual(1, HTTPIsActive())
	HTTPCancel()
	AssertEqual(1, Aborts.Length, "the active request is aborted")
	AssertEqual(0, HTTPIsActive())
	_HTTP_ACTIVE_REQUEST := {Abort: (*) => _ReqEx_Raise()}
	HTTPCancel()
	AssertEqual(0, HTTPIsActive(), "an abort that throws still frees the port")

	; A post that starts during another one cancels it, and the first answers nobody.
	Results := [], Outer := []
	Second := (Request, *) => (Request.Status := 200, Request.Completed := true, true)
	First := (Request, *) => (Outer.Push(Request), _ReqEx_WithSend(Second,
		() => HTTPPost("http://nowhere.invalid/2", 0, "", (Result) => Results.Push("second"))), Request.Completed := true, true)
	Lines := CoreCapturedLog(() => _ReqEx_WithSend(First,
		() => HTTPPost("http://nowhere.invalid/1", 0, "", (Result) => Results.Push("first"))))
	AssertEqual(1, Results.Length)
	AssertEqual("second", Results[1], "only the newer call is answered")
	AssertTrue(Outer[1].Aborted, "the older request is aborted")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "reentrant call"))
}
Test("http port: a cancellation or a newer post ends the active one", () => _ReqEx_In(_ReqEx_Cancel))

_ReqEx_Wait(*) {
	Polls := 0, Aborts := 0
	Request := {Aborted: false, WaitForResponse: (*) => (Polls += 1, Polls > 2), _ManagedIsLive: (*) => true,
		_Remaining: (*) => 5, Abort: (*) => Aborts += 1}
	Answer := _HTTP_ManagedWait(Request)
	AssertTrue(Answer is Integer && Answer == 1, "a completed request")
	AssertEqual(3, Polls, "is polled until then")
	Request.Aborted := true
	AssertFalse(_HTTP_ManagedWait(Request), "an aborted one is no answer")
	Request.Aborted := false, Request._Remaining := (*) => 0
	AssertFalse(_HTTP_ManagedWait(Request), "nor one past its deadline")
	Request._ManagedIsLive := (*) => false, Request.WaitForResponse := (*) => false
	AssertFalse(_HTTP_ManagedWait(Request), "nor one its owner gave up")
	AssertEqual(1, Aborts, "which is aborted")
}
Test("http port: waiting ends with the answer, the deadline or the owner", () => _ReqEx_In(_ReqEx_Wait))
