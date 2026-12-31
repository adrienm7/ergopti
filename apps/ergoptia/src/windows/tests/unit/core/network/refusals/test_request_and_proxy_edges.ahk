; tests/unit/core/network/refusals/test_request_and_proxy_edges.ahk

; ==============================================================================
; MODULE: Request And Proxy Edges
; DESCRIPTION:
; The edges of the request transport and of the proxy lookup: a call made twice or
; in the middle of another, a receipt that leaves a field out, settings that move
; between two readings. The worlds are those of the exchange and resolution tests:
; no process, no host.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ One request =======
; ==============================
; ==============================

_ReqEdge_Sending(Worker) {
	Request := _ReqEx_New(Worker)
	Nowhere := CurlAsyncRequest(), Nowhere.Open("GET", "")
	AssertEqual("CurlAsyncRequest.Open must succeed before Send.", _ReqRef_Words(() => Nowhere.Send()), "an opening without an address")
	Request.SetDeadline(A_TickCount, 1), Request.DefineProp("_Remaining", { Call: (*) => 700 })
	Request.Send()
	AssertEqual(1, Request.DeadlineTimeout, "a deadline given is kept, one millisecond included")
	Worker.Admit(Request)
	AssertEqual("", JsonParse(FileRead(Worker.Folder . "transport.json", "UTF-8"))["body"], "a request without a body sends none")
	Request.Abort()
	Answer := Request.Send()
	AssertTrue(Answer is Integer && Answer == 0, "an aborted request sends nothing more")

	; Sending again while the first sending has no child yet.
	Again := "", Inner := 0
	Inner := CurlAsyncRequest(Map("before_launch", (*) => Again := _ReqRef_Words(() => Inner.Send()), "spawn", (Args*) => Worker.Spawn(Inner, Args*)))
	Inner.Open("GET", "http://nowhere.invalid/"), Inner.Send()
	AssertEqual("CurlAsyncRequest.Send may run only once.", Again)
	Inner.Abort()

	Request := _ReqEx_New(Worker)
	Request.SetManagedRouting(() => Map("pac_url", "", "proxy", "", "bypass", "")), Request.Send()
	AssertEqual(0, Worker.Input["settings_override"]["AutoDetect"], "settings that do not say so detect nothing")
	Request.Abort()
	Request := _ReqEx_New(Worker), Request.DefineProp("_Remaining", { Call: (*) => 1 })
	Request._RetainManagedPauseRevocation(true)
	AssertTrue(Request.ManagedPauseRevoked, "a pause one millisecond before the deadline stopped it")
	_HTTP_CurlReleaseCleanupDebt(Request)
	AssertEqual("b", _HTTP_CurlParseHeaders("HTTP/1.1 200 OK`na:b")["headers"]["a"], "a header of one letter")
}
Test("request edges: a request is sent once, with what it was given (request-proxy-edges)", () => _ReqEx_In(_ReqEdge_Sending))

_ReqEdge_Answers(Worker) {
	Request := _ReqEx_Finish(Worker, 0, _ReqEx_Receipt(200), , , "HTTP/1.1 200 OK`r`nX-Name: caf" . Chr(0xE9) . "`r`n`r`n")
	AssertEqual("caf" . Chr(0xE9), Request.GetResponseHeader("x-name"), "every character of a header")
	NoVerdict := _ReqEx_Finish(Worker, 0, '{"schema_version":1,"child_quiesced":true,"status":200}')
	AssertEqual(0, NoVerdict.Status, "a receipt that does not say it went well did not")
	; A receipt of a child nobody waits for any more is not even read.
	Late := _ReqEx_New(Worker), Late.Send()
	Late.ManagedOwnerCurrent := (*) => false
	Worker.OnDone.Call(0, _ReqEx_Receipt(200), "")
	AssertTrue(Late.Completed && Late.Aborted)
	AssertEqual(0, Late.NativeReceipt.Count)
	Refused := _ReqEx_New(Worker), Refused.Send()
	Worker.OnDone.Call(1, '{"schema_version":1,"child_quiesced":true,"ok":true,"status":0}', "")
	AssertFalse(Refused.HasOwnProp("NativeDispatchRefused"), "a child that says it went well refused nothing")
}
Test("request edges: only a whole receipt someone waits for is an answer (request-proxy-edges)", () => _ReqEx_In(_ReqEdge_Answers))

; A child that lives past an abort, then ends: before its answer is read, then while it is.
_ReqEdge_AbortedCompletion(Worker) {
	global _HTTP_CURL_ABORT_DEBTS
	Read := 0, Stop := false
	New() {
		Request := 0
		Request := CurlAsyncRequest(Map("spawn", (Args*) => Worker.Spawn(Request, Args*),
			"before_response_publish", (Asked) => (Read += 1, Stop && Asked.Abort())))
		Request.Open("GET", "http://nowhere.invalid/"), Request.Send(), Worker.Admit(Request)
		return Request
	}
	Worker.TerminateResult := false
	Request := New(), Request.Abort()
	Worker.OnDone.Call(0, _ReqEx_Receipt(200), "")
	AssertEqual(0, Read, "the answer of an aborted request is not read")
	AssertEqual(0, _HTTP_CURL_ABORT_DEBTS.Count, "its child ended: nothing is owed")
	Stop := true
	Request := New()
	Worker.OnDone.Call(0, _ReqEx_Receipt(200), "")
	AssertEqual(1, Read)
	AssertTrue(Request.Completed && Request.Aborted, "an abort while the answer is read wins")
	AssertEqual(0, _HTTP_CURL_ABORT_DEBTS.Count, "and nothing is owed either")
}
Test("request edges: a child that ends after its abort settles it (request-proxy-edges)", () => _ReqEx_In(_ReqEdge_AbortedCompletion))

_ReqEdge_Port(*) {
	Results := [], Sent := []
	HTTPPost("http://h/`n", 0, "", (Result) => Results.Push(Result))
	AssertEqual("body= error=HTTP URL contains a control character. ok=0 status=0", _ReqRef_Route(Results[1]), "a refused post has the four fields of an answer")
	_ReqEx_WithSend((Request, *) => (Sent.Push(Request.ConnectTimeoutMs, Request.TotalTimeoutMs), false),
		() => HTTPPost("http://nowhere.invalid/", 0, "", (Result) => Results.Push(Result)))
	AssertEqual(60000, Sent[1], "thirty seconds to resolve, thirty to connect")
	AssertEqual(120000, Sent[2])
	AssertEqual("body= error=The managed HTTP request refused dispatch or completion. ok=0 status=0", _ReqRef_Route(Results[2]))
}
Test("request edges: a post keeps the port's shape and time limits (request-proxy-edges)", () => _ReqEx_In(_ReqEdge_Port))





; ===============================
; ===============================
; ======= 2/ Proxy lookup =======
; ===============================
; ===============================

_ReqEdge_Lists() {
	AssertEqual("http://b:2", SystemProxy_ParseProxyList("http=a:1;`thttps=b:2", "https"), "a tab before an entry")
	AssertTrue(_SystemProxy_StaticSchemeAbsent("https=b:2;`t;", "http"))
	AssertEqual("http://b:2", _SystemProxy_UsableNativeProxy("http=a:1;`thttps=b:2", "https"))
	AssertEqual("http://b:2", _SystemProxy_UsableNativeProxy("https=a:1;b:2", "http"), "an entry without a scheme does not take the one before it")
	AssertEqual("Native proxy failover selection is unsupported.", _ReqRef_Words(_SystemProxy_UsableNativeProxy, "socks=s:1", "http"),
		"a SOCKS relay is known, but not for this scheme")
	AssertTrue(_SystemProxy_NativeBypassIsUsable("a;;b"), "an empty entry")
	AssertTrue(_ProxSel_WithPolicy(_ProxSel_LoopbackJson('"0.0.0.0/32"', ""), () => _SystemProxy_IsLoopbackHost("0.0.0.0")), "the first address is one")
	Read(Item, Settings := _ProxRun_Settings("p:80", "", "", true)) => _ReqRef_Words(
		() => _SystemProxy_ParseNativeAnswers({ Urls: ["http://go.example/"], Config: Settings }, _ProxRun_Receipt(Item), &Metadata))
	Absent := _ProxRun_Native("no_auto_proxy", "ok", "false", "native_error", "12180", "access_type", "0", "stage", '"lookup"')
	AssertEqual("", Read(Absent), "a proven absence")
	AssertEqual("Native automatic proxy absence was not acknowledged.", Read(StrReplace(Absent, '"ok":false,', "")), "one that does not say it failed")
	AssertEqual("Native automatic proxy answer is malformed.", Read("1"))
	AssertEqual("Native automatic proxy error code is malformed.", Read(StrReplace(_ProxRun_Native("no_proxy"), '"native_error":0,', "")), "no error code")
	AssertEqual("Native automatic proxy access type is unsupported.", Read(_ProxRun_Native("named_proxy", "access_type", "3")), "a named proxy without a name")
}
Test("proxy edges: a blank, an absent field and an unknown kind are told apart (request-proxy-edges)", _ReqEdge_Lists)

_ReqEdge_Identity(World) {
	global _SYSTEM_PROXY_PAC_CACHE
	Seen := Map()
	for Row in [["ab", "", "c"], ["a", "b", "c"], ["a", "bc", ""], ["", "ab", "c"], ["b", "", "ca"]]
		Seen[_SystemProxy_RefreshCache(_ProxSel_Config(Row[1], Row[2], Row[3]))] := true
	Detecting := _ProxSel_Config("", "", "x", true), Named := _ProxSel_Config("", "", "1x", false)
	Seen[_SystemProxy_RefreshCache(Detecting)] := true, Seen[_SystemProxy_RefreshCache(Named)] := true
	AssertEqual(7, Seen.Count, "settings whose texts join alike are other settings")
	; The best answer known now is one of the settings in force.
	World.Resolve(["http://go.example/"]), World.Finish(0, "relay:1")
	World.Settings["bypass"] := "moved"
	AssertEqual("http://p:80", SystemProxy_ForUrl("http://go.example/", () => World.Reader(), (Args*) => World.Spawn(Args*)), "not that of the former ones")
	Automatic := _SystemProxy_OverrideRoute("http://go.example/")
	AssertTrue(Automatic is Integer && Automatic == 0, "no override: the system chooses")
	global _ProxyOverridePublished := "direct"
	Accepted := World.Resolve(["http://go.example/"])
	AssertTrue(Accepted is Integer && Accepted == 1, "an override accepts at once")
	AssertEqual("", World.Answers[World.Answers.Length]["http://go.example/"])
}
Test("proxy edges: an answer belongs to the exact settings it was given for (request-proxy-edges)",
	() => _ProxRun_In(_ProxRun_Settings(), _ReqEdge_Identity))

_ReqEdge_Newer(World) {
	global _SYSTEM_PROXY_PAC_PENDING
	World.Resolve(["http://go.example/"])
	Newer := { Waiters: [] }, _SYSTEM_PROXY_PAC_PENDING := Newer
	World.Finish(0, "DIRECT")
	AssertTrue(_SYSTEM_PROXY_PAC_PENDING == Newer, "a run that ends leaves the one after it")
}
Test("proxy edges: a run that ends clears only itself (request-proxy-edges)", () => _ProxRun_In(_ProxRun_Settings(), _ReqEdge_Newer))

; Strict lookups: the settings are read at each start and at each end.
_ReqEdge_Strict(World) {
	Partial := _ProxRun_Settings(), Partial.Delete("auto_detect"), World.Settings := Partial
	Spent := World.Resolve(["http://a.example/"], true, Map("start", A_TickCount - _PROXRUN_STRICT_MS))
	AssertTrue(Spent is Integer && Spent == 1, "a spent budget is answered, not refused")
	Budget := Map("start", A_TickCount)
	World.Resolve(["http://a.example/"], true, Budget)
	AssertEqual(0, JsonParse(World.Inputs[1])["auto_detect"], "settings that do not say so detect nothing")
	World.TerminateResult := false, _SystemProxy_PacDeadline(World.Spawned[1].run)
	World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy")))
	AssertFalse(World.Answers[2]["_proxy_resolved"], "what a child prints past its deadline is not trusted")

	Reads := 0
	Reader := () => (Reads += 1, Reads > 4 ? _ReqRef_Raise() : Partial.Clone())
	for Url in ["http://a.example/", "http://b.example/"]
		SystemProxy_ResolveAsync([Url], (Result) => World.Answer(Result), Reader, (Args*) => World.Spawn(Args*), true, Budget), World.Settle()
	Lines := CoreCapturedLog(() => World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy"))))
	AssertEqual(4, World.Answers.Length, "both callers are answered")
	AssertTrue(World.Answers[3]["_proxy_resolved"], "the first one under settings still in force")
	AssertFalse(World.Answers[4]["_proxy_resolved"], "the second one cannot be asked again")
	World.Resolve(["http://a.example/"], true, Budget), World.Settings := 0
	Lines.Push(CoreCapturedLog(() => World.Finish(0, _ProxRun_Receipt(_ProxRun_Native("no_proxy"))))*)
	AssertEqual(0, CoreCapturedLogCount(Lines, "connecting directly"), "a strict caller is never sent directly")
}
Test("proxy edges: a strict lookup never outlives its settings or its child (request-proxy-edges)",
	() => _ProxRun_In(_ProxRun_Settings(), _ReqEdge_Strict, true))

_ReqEdge_Automation() {
	AssertEqual("IWinHttpRequest", ComObjType(HTTPCreateWinHttpRequest(), "Name"), "the request object of Windows")
}
Test("request edges: the automation request is the one of Windows (request-proxy-edges)", _ReqEdge_Automation)

_ReqEdge_WaitGivesWay() {
	Asked := 0, Rests := []
	Request := { Aborted: false, WaitForResponse: (*) => (Asked += 1, Asked > 2), _ManagedIsLive: (*) => true, _Remaining: (*) => 5 }
	Sleep.DefineProp("Call", {call: (Self, Delay) => Rests.Push(Delay)})
	try Answer := _HTTP_ManagedWait(Request)
	finally Sleep.DeleteProp("Call")
	AssertEqual(1, Answer)
	AssertEqual(2, Rests.Length, "each question without an answer lets the other events in")
	AssertEqual(TimingsGet("adapters", "http_managed_wait_poll_ms"), Rests[1])
}
Test("request edges: waiting gives way between two questions (request-proxy-edges)", _ReqEdge_WaitGivesWay)

; Its own request refused again, a caller is told so once; what it throws then stops nobody.
_ReqEdge_AskedAgain() {
	Told := []
	Waiter(Name, Answer) => { Queued: true, Strict: false, Urls: 0, Reader: 0, Spawn: 0, Budget: 0, Result: Map("name", Name), Callback: Answer }
	Note(Result) => Told.Push(Result["name"] . " " . Result["_proxy_resolved"])
	Failing(Result) {
		Note(Result)
		throw Error("a caller that fails")
	}
	Lines := CoreCapturedLog(() => _SystemProxy_FinishPac({ Done: false, Strict: false, Urls: [], Capture: 0, ConfigIdentity: "", Handle: 0,
		Waiters: [Waiter("first", Failing), Waiter("second", Note)] }, 1, "", ""))
	AssertEqual("first 0|second 0", Told[1] . "|" . Told[2])
	AssertEqual(2, Told.Length)
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [HttpClient]", "System proxy callback threw"))
}
Test("proxy edges: a caller that fails keeps no other waiting (request-proxy-edges)", _ReqEdge_AskedAgain)

_ReqEdge_LockedSteps() {
	Path := A_Temp . "\ergopti_steps_" . A_ScriptHwnd . "_" . A_TickCount . ".txt"
	FileAppend("started 10:00:00.120`n", Path, "UTF-8-RAW")
	try {
		AssertEqual("started 10:00:00.120", _HTTP_CurlReadSteps(Path))
		Held := FileOpen(Path, "r-rwd")
		try AssertEqual("", _HTTP_CurlReadSteps(Path), "a file another program holds says nothing, and the failure of the request is kept")
		finally Held.Close()
	} finally FileDelete(Path)
}
Test("managed request: steps that cannot be read are left out (request-proxy-edges)", _ReqEdge_LockedSteps)
