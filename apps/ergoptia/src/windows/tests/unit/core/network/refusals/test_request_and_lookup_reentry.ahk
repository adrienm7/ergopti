; tests/unit/core/network/refusals/test_request_and_lookup_reentry.ahk

; ==============================================================================
; MODULE: Request And Lookup Reentry
; DESCRIPTION:
; What a request and a proxy lookup keep when something comes in the middle: a
; child that ends twice, an owner that aborts while it is asked, a folder still in
; use, settings that fail once. Each one ends once, asks nothing again and holds
; nothing afterwards. The worlds are those of the exchange and resolution tests:
; no process, no host.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk





; ==============================
; ==============================
; ======= 1/ One request =======
; ==============================
; ==============================

_ReqRee_FirstMoments() {
	Report := TestReportOfChild("fixtures\core\network\http_client_first_moments_body.ahk")
	AssertEqual("0", Report["active"], "nothing is sent yet")
	AssertEqual("_1.body", Report["first file"], "the first request of a process is its number one")
}
Test("request reentry: a driver that sent nothing has no active request (request-lookup-reentry)", _ReqRee_FirstMoments)

; Another shape than a table of settings, which answers like one.
class _ReqReeTable {
	__Item[Name] => ""
	Get(Name, Default := "") => Default
}
_ReqRee_Refusals(Worker) {
	Request := _ReqEx_New(Worker)
	Request.SetManagedRouting(() => _ReqReeTable())
	AssertEqual(0, Request.Send(), "only an exact table of settings routes a request")
	AssertEqual(0, Worker.Spawns)
	Request := _ReqEx_New(Worker), Request.Send()
	FileAppend('{"request_id":"' . Request.CleanupDebtId . '","state":"ready","tls_backend":"schannel","child_quiesced":true}',
		Worker.Folder . "admission.json", "UTF-8-RAW")
	Request._PollManagedAdmission()
	AssertTrue(Request.Aborted, "a child that does not say which schema it speaks is given nothing")
	AssertFalse(Request.ManagedPayloadPublished)
	Results := []
	_ReqEx_WithSend((Request, *) => (Request.Completed := true, Request.Aborted := true, true),
		() => HTTPPost("http://nowhere.invalid/", 0, "", (Result) => Results.Push(Result)))
	AssertEqual("The managed HTTP request refused dispatch or completion.", Results[1]["error"], "a post sent, then aborted, has no answer")
}
Test("request reentry: what is not exactly expected is refused (request-lookup-reentry)", () => _ReqEx_In(_ReqRee_Refusals))

; Nothing may come between the last question to the owner and what it allows.
_ReqRee_Uninterrupted(Worker) {
	Seen := [], Request := _ReqEx_New(Worker)
	Request.SetManagedRouting(0, (*) => (Seen.Push(A_IsCritical), true))
	Request.Send(), SetTimer(Request.ManagedAdmissionFn, 0)
	Critical("Off")
	try {
		Seen := [], Worker.Admit(Request), Admission := Seen
		FileAppend("ok", Request.BodyPath, "UTF-8-RAW"), FileAppend("HTTP/1.1 200 OK`r`n`r`n", Request.HeaderPath, "UTF-8-RAW")
		Seen := [], Worker.OnDone.Call(0, _ReqEx_Receipt(200), ""), Completion := Seen
	} finally
		Critical("On")
	AssertEqual("ok", Request.ResponseText)
	AssertEqual(0, Admission[1], "the first look lets the keys through")
	AssertTrue(Admission[Admission.Length] > 0, "the body is handed over in one piece with the last look")
	AssertEqual(0, Completion[1])
	AssertTrue(Completion[Completion.Length] > 0, "and so is the answer")
}
Test("request reentry: the last look at the owner and its effect are one step (request-lookup-reentry)", () => _ReqEx_In(_ReqRee_Uninterrupted))

_ReqRee_EndedOnce(Worker) {
	; The child ends again while its first end is being read.
	Again := true, Request := 0
	Request := CurlAsyncRequest(Map("spawn", (Args*) => Worker.Spawn(Request, Args*),
		"before_response_publish", (*) => Again ? (Again := false, Worker.OnDone.Call(1, "", "")) : 0))
	Request.Open("GET", "http://nowhere.invalid/"), Request.Send(), Worker.Admit(Request)
	AssertTrue(IsObject(Request.DeadlineFn), "a request under way has its deadline")
	FileAppend("late", Request.BodyPath, "UTF-8-RAW"), FileAppend("HTTP/1.1 200 OK`r`n`r`n", Request.HeaderPath, "UTF-8-RAW")
	Worker.OnDone.Call(0, _ReqEx_Receipt(200), "")
	AssertFalse(Again, "both ends came")
	AssertEqual(0, Request.Status, "the end published first stays")
	AssertFalse(Request.Aborted, "and the second one does not make it an abort")
	AssertEqual("", Request.ResponseText)
	AssertEqual(0, Request.DeadlineFn, "an ended request holds no deadline, which would hold the request")

	; Its owner aborts it while it is asked about the end of the child.
	Cleanups := 0, Clean := GetMethod(CurlAsyncRequest.Prototype, "_Cleanup")
	Request := _ReqEx_New(Worker), Request.Send()
	Request.DefineProp("_Cleanup", { Call: (Self) => (Cleanups += 1, Clean(Self)) })
	Request.ManagedOwnerCurrent := (*) => (Request.Abort(), true)
	Worker.OnDone.Call(0, _ReqEx_Receipt(200), "")
	AssertTrue(Request.Completed && Request.Aborted)
	AssertEqual(1, Cleanups, "its files are removed once")
}
Test("request reentry: a request ends once (request-lookup-reentry)", () => _ReqEx_In(_ReqRee_EndedOnce))

_ReqRee_FolderInUse(Worker) {
	global _HTTP_CURL_CLEANUP_DEBTS
	Request := _ReqEx_New(Worker), Request.Send()
	FileAppend("x", Worker.Folder . "scan.tmp")
	Request.Abort()
	AssertTrue(Request.CleanupPending, "a private folder that cannot go yet")
	AssertEqual(1, _HTTP_CURL_CLEANUP_DEBTS.Count, "keeps its request")
	FileDelete(Worker.Folder . "scan.tmp")
	_HTTP_CurlRetryDeferredCleanup()
	AssertEqual(0, _HTTP_CURL_CLEANUP_DEBTS.Count, "until it does")
	AssertEqual("", DirExist(Worker.Folder))
}
Test("request reentry: a private folder in use is removed later (request-lookup-reentry)", () => _ReqEx_In(_ReqRee_FolderInUse))





; ===============================
; ===============================
; ======= 2/ Proxy lookup =======
; ===============================
; ===============================

_ReqRee_Texts() {
	AssertFalse(SystemProxy_IsBypassed(";", ""), "an empty entry bypasses nothing, a host without a name included")
	for Word in ["relay", "mutated"]
		AssertEqual("http://" . Word, SystemProxy_ParseProxyList(Word, "http"), "a relay of one word")
	NoProxy := RegExReplace(_ProxRun_Native("no_proxy"), ',"proxy":""')
	AssertFalse(InStr(NoProxy, '"proxy":'), "the answer names no proxy at all")
	AssertEqual("Native automatic proxy answer is malformed.", _ReqRef_Words(() => _SystemProxy_ParseNativeAnswers(
		{ Urls: ["http://go.example/"], Config: _ProxRun_Settings() }, _ProxRun_Receipt(NoProxy), &Metadata)))
}
Test("lookup reentry: an empty entry and an absent field say nothing (request-lookup-reentry)", _ReqRee_Texts)

_ReqRee_Cohort(World) {
	Reads := 0, Url := "http://go.example/"
	World.DefineProp("Reader", { Call: (Self) => (Reads += 1, Self.Settings.Clone()) })
	World.Resolve([Url]), World.Finish(0, "kept:1")
	World.Resolve([Url, "http://b.example/"]), World.Finish(0, "DIRECT/")
	AssertTrue(World.Answers[2]["_proxy_resolved"])
	AssertEqual("http://kept:1", World.Answers[2][Url], "an answer already known, beside a new one")
	AssertEqual("", World.Answers[2]["http://b.example/"], "a direct answer, its slash aside")
	World.Resolve(["http://c.example/", "http://d.example/"]), World.Finish(0, "one:1`nftp://two")
	AssertFalse(World.Answers[3]["_proxy_resolved"])
	AssertEqual("http://p:80", World.Answers[3]["http://c.example/"], "a lookup refused in part gives nothing")
	First := _SystemProxy_RefreshCache(_ProxSel_Config("", "", "x", false))
	AssertTrue(First !== _SystemProxy_RefreshCache(_ProxSel_Config("", "", "0x", "")), "settings whose texts join alike are other settings")
	World.Settings := _ProxRun_Settings(, , ""), Reads := 0
	AssertEqual("http://p:80", SystemProxy_ForUrl(Url, () => World.Reader(), (Args*) => World.Spawn(Args*)))
	AssertEqual(1, Reads, "without a script the settings are read once")
}
Test("lookup reentry: known, new and refused answers do not mix (request-lookup-reentry)", () => _ProxRun_In(_ProxRun_Settings(), _ReqRee_Cohort))

; Two callers of one strict lookup, its settings read again at its end.
_ReqRee_SettingsFailOnce(World) {
	Receipt := _ReqRef_Pair(World), Reads := 0
	World.DefineProp("Reader", { Call: (Self) => (Reads += 1, Reads == 2 ? _ReqRef_Raise() : Self.Settings.Clone()) })
	World.Finish(0, Receipt)
	AssertEqual(2, World.Answers.Length, "both callers are answered")
	AssertFalse(World.Answers[2]["_proxy_resolved"], "the one whose settings could not be read has no answer")
	AssertEqual(1, World.Spawned.Length, "and nothing is asked again for it")
}
Test("lookup reentry: settings that fail once are not asked again (request-lookup-reentry)", () => _ProxRun_In(_ProxRun_Settings(), _ReqRee_SettingsFailOnce, true))

_ReqRee_SpentOnce(World) {
	global SYSTEM_PROXY_RESOLVE_TIMEOUT_MS
	Receipt := _ReqRef_Pair(World), Reads := 0
	World.DefineProp("Reader", { Call: (Self) => (Reads += 1, Self.Settings.Clone()) })
	SYSTEM_PROXY_RESOLVE_TIMEOUT_MS := 0
	World.Finish(0, Receipt)
	AssertEqual(2, World.Answers.Length)
	AssertEqual(2, Reads, "one look at the settings for each caller, and none more once the time is spent")
}
Test("lookup reentry: a spent budget starts nothing again (request-lookup-reentry)", () => _ProxRun_In(_ProxRun_Settings(), _ReqRee_SpentOnce, true))
