; tests/unit/core/network/refusals/test_request_and_proxy_refusals.ahk

; ==============================================================================
; MODULE: Request And Proxy Refusals
; DESCRIPTION:
; What a caller of the request transport reads when something is refused: the exact
; words, who asked, and the state left behind. Then who is asked and answered while
; a request or a proxy lookup is replaced, spent or no longer wanted. The worlds
; are those of the exchange and resolution tests: no process, no host.
; ==============================================================================

#Requires AutoHotkey v2.0

; The message of what Fn throws, "" when it returns.
_ReqRef_Words(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Err.Message
	return ""
}





; =========================================
; =========================================
; ======= 1/ The words of a refusal =======
; =========================================
; =========================================

_ReqRef_Settings(Worker) {
	Request := _ReqEx_New(Worker)
	Control := "HTTP header contains a control character.", Proxy := "HTTP proxy must be an http, https or socks URL."
	Bound := "HTTP response bound must be a positive 32-bit integer.", Output := "HTTP output path must be a non-empty path without control characters."
	for Row in [["CurlAsyncRequest only supports asynchronous dispatch.", "Open", "GET", "http://h/", false],
			["Unsupported asynchronous HTTP method.", "Open", "PUT", "http://h/"], ["HTTP URL contains a control character.", "Open", "GET", "h`n"],
			[Control, "SetRequestHeader", "a`n", "v"], [Control, "SetRequestHeader", "a", "v`n"],
			["HTTP header name is not a token.", "SetRequestHeader", "a b", "v"], [Proxy, "SetProxy", "h:80"], [Output, "SetOutputFile", ""],
			[Bound, "SetMaxResponseBytes", 0],
			["A response read into memory cannot exceed the shared byte ceiling.", "SetMaxResponseBytes", 8388609]] {
		Words := Row.RemoveAt(1), Method := Row.RemoveAt(1)
		AssertEqual(Words, _ReqRef_Words(ObjBindMethod(Request, Method), Row*), Method . " refused, case " . A_Index)
	}
	AssertEqual("CurlAsyncRequest.Open must succeed before Send.", _ReqRef_Words(() => CurlAsyncRequest().Send()))
	Ported := CurlAsyncRequest(Map("spawn", 5))
	AssertEqual("CurlAsyncRequest dispatch port entry must be callable.", _ReqRef_Words(() => Ported._DispatchPortFn("spawn")))
	Request.Send()
	AssertEqual("CurlAsyncRequest.Send may run only once.", _ReqRef_Words(() => Request.Send()), "while the child runs")
	AssertEqual("The response bound must be set before dispatch.", _ReqRef_Words(() => Request.SetMaxResponseBytes(5)))
	AssertEqual("Managed routing must be configured before dispatch.", _ReqRef_Words(() => Request.SetManagedRouting()))
	Worker.OnDone.Call(1, "", "")
	AssertEqual("CurlAsyncRequest.Send may run only once.", _ReqRef_Words(() => Request.Send()), "once it ended")
}
Test("request refusals: each refused setting says which rule it broke", () => _ReqEx_In(_ReqRef_Settings))

; The refusals that carry the value refused name the function called and that value.
_ReqRef_Asker(Request, Method, Args*) {
	try Request.%Method%(Args*)
	catch as Err
		return Err.What . "|" . Err.Extra
	return ""
}
_ReqRef_Culprits(Worker) {
	Request := _ReqEx_New(Worker)
	AssertEqual("CurlAsyncRequest.Prototype.Open|PUT", _ReqRef_Asker(Request, "Open", "put", "http://h/"))
	AssertEqual("CurlAsyncRequest.Prototype.SetMaxResponseBytes|0", _ReqRef_Asker(Request, "SetMaxResponseBytes", 0))
	AssertEqual("CurlAsyncRequest.Prototype.SetMaxResponseBytes|8388609", _ReqRef_Asker(Request, "SetMaxResponseBytes", 8388609))
	AssertEqual("CurlAsyncRequest.Prototype._DispatchPortFn|spawn", _ReqRef_Asker(CurlAsyncRequest(Map("spawn", 5)), "_DispatchPortFn", "spawn"))
}
Test("request refusals: an error names the call and the value it refused", () => _ReqEx_In(_ReqRef_Culprits))

_ReqRef_ProxyWords() {
	Precedence := _SystemProxy_EnvironmentPrecedence.Bind("http"), Policy := (Text, Reader) => _ReqRef_Words(_ProxSel_WithPolicy, Text, Reader)
	AssertEqual("System proxy selection requires an absolute http(s) URL.", _ReqRef_Words(_SystemProxy_UrlParts, "ftp://h/"))
	AssertEqual("proxy_policy.json holds no environment_precedence.", Policy("{}", Precedence))
	AssertEqual("proxy_policy.json environment_precedence.https must be a non-empty list.",
		Policy('{"environment_precedence":{"http":["a"]}}', Precedence))
	AssertEqual("proxy_policy.json environment_precedence.http holds an invalid name.",
		Policy('{"environment_precedence":{"http":["a b"],"https":["a"]}}', Precedence))
	AssertEqual("proxy_policy.json holds no loopback rows.", Policy("{}", _SystemProxy_LoopbackPolicy))
	AssertEqual("proxy_policy.json holds an invalid IPv4 loopback range.", Policy(_ProxSel_LoopbackJson('"10.0.0.0/33"', ""), _SystemProxy_LoopbackPolicy))
	AssertEqual("proxy_policy.json holds an invalid IPv6 loopback address.", Policy(_ProxSel_LoopbackJson("", '"1:2"'), _SystemProxy_LoopbackPolicy))
	AssertEqual("The system proxy configuration cannot be used by curl.",
		_ReqRef_Words(SystemProxy_SelectStatic, _ProxSel_Config("ftp://p"), "http://h/", true))
	AssertEqual("Native proxy scheme is unsupported.", _ReqRef_Words(_SystemProxy_UsableNativeProxy, "ftp=f:1", "http"))
	AssertEqual("Native proxy endpoint is unsupported.", _ReqRef_Words(_SystemProxy_UsableNativeProxy, "a:0", "http"))
	AssertEqual("Native proxy failover selection is unsupported.", _ReqRef_Words(_SystemProxy_UsableNativeProxy, "a:1;b:2", "http"))
}
Test("proxy refusals: a damaged policy or proxy says what is wrong with it", _ReqRef_ProxyWords)

_ReqRef_NativeWords() {
	Settings := _ProxRun_Settings("p:80", "", "", true), Url := "http://go.example/"
	Read := (Text) => _ReqRef_Words(() => _SystemProxy_ParseNativeAnswers({ Urls: [Url], Config: Settings }, Text, &Metadata))
	One := (Fields*) => Read(_ProxRun_Receipt(_ProxRun_Native(Fields*)))
	Whole := _ProxRun_Native("no_proxy")
	AssertEqual("Native automatic proxy receipt is incomplete.", Read("[]"))
	AssertEqual("Native automatic proxy receipt is incomplete.", Read('{"status":"completed","results":[' . Whole . ']}'), "no version")
	AssertEqual("Native automatic proxy receipt is incomplete.", Read('{"version":1,"results":[' . Whole . ']}'), "no status")
	AssertEqual("Native automatic proxy answer is malformed.", One("no_proxy", "proxy", "0"))
	AssertEqual("Native automatic proxy error code is malformed.", One("no_proxy", "native_error", "-1"))
	AssertEqual("Native automatic proxy absence was not acknowledged.", One("no_auto_proxy"))
	AssertEqual("Native automatic proxy lookup failed.", One("no_proxy", "native_error", "5"))
	AssertEqual("Native automatic proxy access type is unsupported.", One("other"))
	AssertEqual("Native proxy bypass requires an unsupported representation.",
		One("named_proxy", "access_type", "3", "proxy", '"n:8"', "bypass", '"<-loopback>"'))
	Absent := ["no_auto_proxy", "ok", "false", "native_error", "12180", "access_type", "0", "stage", '"lookup"']
	Settings["proxy"] := "ftp://p"
	AssertEqual("The system proxy configuration cannot be used by curl.", One(Absent*), "no script, and a proxy no request can use")
	Settings.Delete("auto_detect")
	AssertEqual("Native automatic proxy absence was not acknowledged.", One(Absent*), "settings that never asked for detection")
	Settings["auto_detect"] := true
	for Missing in ["kind", "native_error", "ok", "access_type"]
		AssertTrue(Read(_ProxRun_Receipt(RegExReplace(Whole, '"' . Missing . '":[^,}]+,?'))) != "", "an answer without its " . Missing)
}
Test("proxy refusals: a native receipt says which part is refused", _ReqRef_NativeWords)





; ==============================
; ==============================
; ======= 2/ One request =======
; ==============================
; ==============================

_ReqRef_Fresh() {
	Request := CurlAsyncRequest(), Next := CurlAsyncRequest()
	Base := A_Temp . "\ergopti_http_" . ProcessExist() . "_"
	AssertTrue(RegExMatch(Request.BodyPath, "_(\d+)\.body$", &Number) > 0, "a numbered file")
	AssertEqual(Base . Number[1] . ".body", Request.BodyPath, "the body beside the private files the sweep knows")
	AssertEqual(Base . Number[1] . ".headers", Request.HeaderPath)
	AssertEqual(ProcessExist() . "_" . Number[1], Request.CleanupDebtId)
	AssertEqual(Base . (Number[1] + 1) . ".body", Next.BodyPath, "the next request has its own")
	for Name in ["ManagedTransport", "ManagedRouting", "ManagedPayloadPublished", "ManagedPauseRevoked", "SendStarted", "Completed",
			"Aborted", "CleanupPending", "ProxySelected", "Handle", "Status", "DeadlineStart", "DeadlineTimeout", "DispatchPort"]
		AssertEqual(0, Request.%Name%, "nothing yet: " . Name)
	for Name in ["Method", "Url", "Proxy", "OutputPath", "ResponseText", "ManagedTransportImage"]
		AssertEqual("", Request.%Name%, "nothing yet: " . Name)
	for Name in ["Headers", "NativeReceipt", "ResponseHeaders"]
		AssertEqual(0, Request.%Name%.Count, "nothing yet: " . Name)
	AssertTrue(Request.ResponseEncodingValid && Request.RevocationBestEffort)
	AssertFalse(Request.WaitForResponse())
	AssertEqual("v", _HTTP_CurlParseHeaders("HTTP/1.1 200 OK`nX-A:v")["headers"]["x-a"], "a header without its blank")
}
Test("managed request: a new request holds nothing and names its own files", _ReqRef_Fresh)

_ReqRef_OwnerAsked(Worker) {
	Asked := 0, Left := 700
	Fresh() {
		Request := _ReqEx_New(Worker)
		Request.SetManagedRouting(0, () => (Asked += 1, true))
		Request.DefineProp("_Remaining", { Call: (*) => Left })
		return Request
	}
	AssertTrue(Fresh()._ManagedIsLive())
	AssertEqual(1, Asked, "the owner of a live request is asked")
	for Field in ["Completed", "Aborted"] {
		Ended := Fresh(), Ended.%Field% := true
		AssertFalse(Ended._ManagedIsLive(), Field)
	}
	Left := 0
	AssertFalse(Fresh()._ManagedIsLive(), "no time left")
	AssertEqual(1, Asked, "an ended request asks nobody")
	Left := 1
	AssertTrue(Fresh()._ManagedIsLive(), "one millisecond is time left")
	AssertEqual(2, Asked)
	; Asking the owner may itself end the request or spend its time.
	Request := Fresh()
	Request.ManagedOwnerCurrent := () => (Left := 0, true)
	AssertFalse(Request._ManagedIsLive(), "its time went by meanwhile")
	Left := 1, Request.ManagedOwnerCurrent := () => (Request.Aborted := true)
	AssertFalse(Request._ManagedIsLive(), "its owner aborted it meanwhile")
	Request := Fresh(), Request.Send(), Request.Abort()
	AssertFalse(IsObject(Request.ManagedOwnerCurrent), "an ended request lets its owner go")
}
Test("managed request: its owner is asked only while it lives", () => _ReqEx_In(_ReqRef_OwnerAsked))

_ReqRef_Paused(Worker) {
	Asked := 0, Pausing := false
	Request := _ReqEx_New(Worker)
	Request.SetDeadline(A_TickCount, 60000)
	Request.SetManagedRouting(0, () => (Asked += 1, Pausing && Suspend(true), true))
	Results := []
	try {
		Pausing := true
		AssertFalse(Request._ManagedIsLive(), "a pause while the owner is asked")
		AssertTrue(Request.ManagedPauseRevoked, "is the cause of the refusal")
		Request.ManagedPauseRevoked := false
		AssertFalse(Request._ManagedIsLive(), "a pause already there")
		AssertTrue(Request.ManagedPauseRevoked, "is the cause too")
		AssertEqual(1, Asked, "and asks nobody")
		HTTPPost("http://h/`n", 0, "", (Result) => Results.Push(Result))
		AssertEqual(0, Results.Length, "a paused driver answers no refused post")
		AssertFalse(_HTTP_ManagedWait({ Aborted: false, AllowWhileSuspended: false, WaitForResponse: (*) => true, _Remaining: (*) => 5 }), "nor takes an answer")
	} finally
		Suspend(false)
	Edge := { Aborted: false, WaitForResponse: (*) => true, _Remaining: (*) => 1 }
	AssertEqual(1, _HTTP_ManagedWait(Edge), "one millisecond before the deadline is in time")
}
Test("managed request: a pause ends what waits and answers nobody", () => _ReqEx_In(_ReqRef_Paused))

; Runs Fn while the hotkeys are suspended by the boot's registration window, on the
; process's own window, as the boot opens it; the window is put back afterwards.
_ReqRef_InBootWindow(Fn) {
	Window := _BootHotkeyWindowState(), Saved := Window.Clone()
	Window["stage"] := "idle"
	try {
		BootHotkeyWindowOpen()
		AssertTrue(A_IsSuspended, "the boot suspends the hotkeys")
		Fn.Call()
	} finally {
		if BootHotkeyWindowIsOpen()
			BootHotkeyWindowClose()
		for Name, Value in Saved
			Window[Name] := Value
	}
}

; The start suspends the hotkeys while it registers them: nobody paused the driver.
_ReqRef_BootWindow(Worker) {
	Results := []
	Early := _ReqEx_New(Worker)
	AssertTrue(Early.Send(), "sent before the window opens")
	Late := 0
	During() {
		Early._PollManagedAdmission()
		AssertFalse(Early.Aborted, "the window ends no request under way")
		Late := _ReqEx_New(Worker)
		AssertTrue(Late.Send(), "a request sent meanwhile starts")
		AssertFalse(Late.ManagedPauseRevoked, "and no pause is its cause")
		HTTPPost("http://h/`n", 0, "", (Result) => Results.Push(Result))
		AssertEqual(1, Results.Length, "a refused post is answered")
		AssertTrue(_HTTP_ManagedWait({ Aborted: false, AllowWhileSuspended: false, WaitForResponse: (*) => true, _Remaining: (*) => 5 }), "an answer is taken")
	}
	_ReqRef_InBootWindow(During)
	AssertEqual(2, Worker.Spawns)
	AssertTrue(Early._ManagedIsLive() && Late._ManagedIsLive(), "both go on once the keys are served")
	; A pause after the window is the user's.
	Suspend(true)
	try AssertFalse(Late._ManagedIsLive(), "a pause still ends it")
	finally Suspend(false)
	AssertTrue(Late.ManagedPauseRevoked)
	Early.Abort(), Late.Abort()
}
Test("managed request: the start's own suspension is no pause (boot-window-requests)", () => _ReqEx_In(_ReqRef_BootWindow))

_ReqRef_ChildRow(Worker) {
	Given := []
	Request := 0
	Request := CurlAsyncRequest(Map("spawn", (Args*) => (Given := Args.Clone(), Worker.Spawn(Request, Args*))))
	Request.Open("GET", "http://nowhere.invalid/"), Request.Send()
	AssertEqual(6, Given.Length)
	AssertEqual(0, Given[4], "no stream is asked")
	AssertEqual(0, Given[5])
	AssertEqual(8192, Given[6], "the child prints one receipt of at most eight KiB")
	Request.Abort()
	; Its receipt may leave out what it did not reach.
	for Row in [['{"schema_version":1,"child_quiesced":true,"status":0}', 1], ['{"schema_version":1,"child_quiesced":true,"ok":false}', 0],
			['{"schema_version":1,"child_quiesced":true,"ok":false,"status":"0"}', 0],
			['{"schema_version":1,"child_quiesced":true,"ok":"0","status":0}', 0], ['{"child_quiesced":true,"ok":false,"status":0}', 0]] {
		Request := _ReqEx_New(Worker), Request.Send()
		Worker.OnDone.Call(1, Row[1], "")
		AssertEqual(Row[2], Request.HasOwnProp("NativeDispatchRefused"), "refused before dispatch: " . Row[1])
	}
}
Test("managed request: what its child is allowed to print", () => _ReqEx_In(_ReqRef_ChildRow))

; Ending the child can deliver its completion first: that one owns the clean-up.
_ReqRef_EndedMeanwhile(Worker) {
	global _HTTP_CURL_ABORT_DEBTS
	Request := _ReqEx_New(Worker), Request.Send()
	Worker.TerminateResult := false, Request.Abort()
	AssertEqual(1, _HTTP_CURL_ABORT_DEBTS.Count, "a child that lives is owed")
	Request.Handle := { terminate: (*) => (Request.Completed := true, false) }
	Answer := Request.Abort()
	AssertTrue(Answer is Integer && Answer == 1, "it ended while it was asked to")
	AssertEqual(0, _HTTP_CURL_ABORT_DEBTS.Count, "nothing is owed any more")
	_HTTP_CURL_ABORT_DEBTS[Request.CleanupDebtId] := Request
	AssertEqual(1, Request.Abort(), "an ended request")
	AssertEqual(0, _HTTP_CURL_ABORT_DEBTS.Count, "settles what it still owed")
}
Test("managed request: a child that ends while it is asked to owes nothing", () => _ReqEx_In(_ReqRef_EndedMeanwhile))





; ===========================
; ===========================
; ======= 3/ The port =======
; ===========================
; ===========================

_ReqRef_PostOwner(*) {
	global _HTTP_ACTIVE_REQUEST
	Lives := [], Newer := { Abort: (*) => 0 }, Results := []
	Refusing := (Request, *) => (Lives.Push(Request._ManagedIsLive()), HTTPCancel(), Lives.Push(Request._ManagedIsLive()), _HTTP_ACTIVE_REQUEST := Newer, false)
	_ReqEx_WithSend(Refusing, () => HTTPPost("http://nowhere.invalid/", 0, "", (Result) => Results.Push(Result)))
	AssertEqual(1, Lives[1], "the port wants the request it sends")
	AssertEqual(0, Lives[2], "and no longer after a cancellation")
	AssertTrue(_HTTP_ACTIVE_REQUEST == Newer, "a request replaced meanwhile leaves the newer one active")
	AssertEqual(0, Results.Length, "and answers nobody")
	_HTTP_ACTIVE_REQUEST := 0
	Lost := (Request, *) => (_HTTP_ACTIVE_REQUEST := 0, Lives.Push(Request._ManagedIsLive()), false)
	_ReqEx_WithSend(Lost, () => HTTPPost("http://nowhere.invalid/", 0, "", (Result) => Results.Push(Result)))
	AssertEqual(0, Lives[3], "a request no longer active is not wanted")
	AssertEqual("The managed HTTP request refused dispatch or completion.", Results[1]["error"])
	Lines := CoreCapturedLog(() => (HTTPPost("http://h/`n", 0, "", 0), _ReqEx_WithSend((*) => false, () => HTTPPost("http://h/", 0, "", 0))))
	AssertEqual(0, CoreCapturedLogCount(Lines, "[ERROR]"), "nobody to answer is no error")
	Names := ""
	for Name, Method in ADAPTER_HTTP_CLIENT
		Names .= Name . " " . Method.Name . " "
	AssertEqual("cancel HTTPCancel isActive HTTPIsActive post HTTPPost ", Names, "the methods of the port")
}
Test("http port: only the request in force owns the port", () => _ReqEx_In(_ReqRef_PostOwner))





; ================================
; ================================
; ======= 4/ Proxy lookups =======
; ================================
; ================================

; Two callers of one strict lookup; the second one queued.
_ReqRef_Pair(World) {
	Budget := Map("start", A_TickCount)
	World.Resolve(["http://a.example/"], true, Budget), World.Resolve(["http://b.example/"], true, Budget)
	return _ProxRun_Receipt(_ProxRun_Native("no_proxy"))
}
_ReqRef_SpentLookup(World) {
	global SYSTEM_PROXY_RESOLVE_TIMEOUT_MS
	Receipt := _ReqRef_Pair(World)
	SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := 0
	World.Finish(0, Receipt)
	AssertEqual(2, World.Answers.Length, "both callers are answered")
	AssertFalse(World.Answers[1]["_proxy_resolved"], "an answer past the budget is none")
	AssertFalse(World.Answers[2]["_proxy_resolved"], "nor for the one that waited")
	AssertEqual(1, World.Spawned.Length, "and no child starts on a spent budget")
}
Test("proxy resolution: a budget spent by the child resolves nothing", () => _ProxRun_In(_ProxRun_Settings(), _ReqRef_SpentLookup, true))

_ReqRef_LostSettings(World) {
	Receipt := _ReqRef_Pair(World)
	World.Settings := 0
	World.Finish(0, Receipt)
	AssertEqual(2, World.Answers.Length, "both callers are answered")
	AssertFalse(World.Answers[1]["_proxy_resolved"] || World.Answers[2]["_proxy_resolved"], "settings gone unreadable resolve nothing")
	AssertEqual(1, World.Spawned.Length, "and ask nothing again")
}
Test("proxy resolution: settings that become unreadable resolve nothing", () => _ProxRun_In(_ProxRun_Settings(), _ReqRef_LostSettings, true))

_ReqRef_Absences(World) {
	Lines := CoreCapturedLog(() => (SystemProxy_ParseProxyList("ftp=f:4", "http"), SystemProxy_ParseProxyList("", "http")))
	AssertEqual(0, Lines.Length, "a list without a proxy for the scheme is no fault")
	Partial := _ProxRun_Settings("", "", "http://pac.invalid/p")
	Partial.Delete("auto_detect")
	AssertFalse(SystemProxy_SelectStatic(_ProxSel_Config("", "", ""), "http://h/", true)["pac"])
	AssertEqual(_SystemProxy_RefreshCache(_ProxRun_Settings("", "", "http://pac.invalid/p")), _SystemProxy_RefreshCache(Partial),
		"settings that do not say so detect nothing")
	Partial["pac_url"] := ""
	AssertFalse(SystemProxy_SelectStatic(Partial, "http://h/", true)["pac"], "nor govern anything")
}
Test("proxy resolution: what the settings leave out is off", () => _ProxRun_In(_ProxRun_Settings(), _ReqRef_Absences))

; "name=value" of one route, in the order of its names.
_ReqRef_Route(Route) {
	Text := ""
	for Name, Value in Route
		Text .= Name . "=" . (IsObject(Value) ? "function" : Value) . " "
	return RTrim(Text)
}
_ReqRef_Routes(World) {
	global _ProxyOverridePublished
	Routes := [], Env := (Name) => ""
	Ask(Url) {
		Accepted := SystemProxy_ResolveCurlAsync(Url, (Route) => Routes.Push(_ReqRef_Route(Route)), () => World.Reader(), (Args*) => World.Spawn(Args*), Env)
		AssertTrue(Accepted is Integer && Accepted == 1, "accepted: " . Url)
		World.Settle()
		return Routes[Routes.Length]
	}
	AssertEqual("inherit=0 native_error=0 ok=1 proxy= source=loopback", Ask("http://127.0.0.1/"))
	AssertEqual("current=function inherit=0 native_error=0 ok=1 proxy=http://p:80 source=system_static", Ask("http://go.example/"))
	Env := (Name) => "http://e:1"
	AssertEqual("inherit=1 native_error=0 ok=1 proxy= source=environment", Ask("http://go.example/"))
	_ProxyOverridePublished := "http://o:9"
	AssertEqual("inherit=0 native_error=0 ok=1 proxy=http://o:9 source=override", Ask("http://go.example/"), "a chosen relay wins over an exported one")
	_ProxyOverridePublished := "direct"
	AssertEqual("inherit=0 native_error=0 ok=1 proxy= source=override", Ask("http://go.example/"))
	_ProxyOverridePublished := "invalid"
	AssertEqual("inherit=0 native_error=0 ok=0 proxy= source=override_refused", Ask("http://go.example/"))
	AssertEqual("The stored proxy override is refused.", _ReqRef_Words(SystemProxy_ForUrl, "http://go.example/"))
	_ProxyOverridePublished := ""
	Publish := (Resolved) => (_SystemProxy_PublishCurlSelection("u", (Route) => Routes.Push(_ReqRef_Route(Route)), 0, 0, Resolved), Routes[Routes.Length])
	AssertEqual("current=function inherit=0 native_error=0 ok=1 proxy=r source=system_direct", Publish(Map("u", "r", "_proxy_resolved", true)))
	AssertEqual("current=function inherit=0 native_error=0 ok=0 proxy=r source=native_refused", Publish(Map("u", "r")), "nothing says it is resolved")
	Unread := (*) => _ReqRef_Raise()
	AssertEqual("registry gone", _ReqRef_Words(_SystemProxy_CurlSelectionIsCurrent, "http://go.example/", Unread, (*) => "", ""),
		"a route whose settings cannot be read is not said to be current")
}
_ReqRef_Raise() {
	throw Error("registry gone")
}
Test("proxy route: every field of each kind of route", () => _ProxRun_In(_ProxRun_Settings("p:80", "", ""), _ReqRef_Routes, true))
