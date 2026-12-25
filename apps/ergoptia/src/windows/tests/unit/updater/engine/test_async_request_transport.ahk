; tests/unit/updater/engine/test_async_request_transport.ahk

; ==============================================================================
; MODULE: Running Request Transport Tests
; DESCRIPTION:
; What a running check asks the network, for the release list and for the public
; feed, and that it stops asking at the very step where another request or a
; cancellation took its place.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\answered_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk

; A request that calls OnStep after each step of its preparation.
class _UpdTra_Stepped extends AnsweredUpdaterRequest {
	Steps := ""
	OnStep := (*) => 0

	_Step(Name) {
		this.Steps .= Name . " "
		this.OnStep.Call()
	}

	Open(Arguments*) {
		super.Open(Arguments*)
		this._Step("open")
	}

	SetRequestHeader(Name, Value) {
		super.SetRequestHeader(Name, Value)
		this._Step(Name)
	}

	SetTimeouts(Budgets*) {
		super.SetTimeouts(Budgets*)
		this._Step("budgets")
	}

	SetProxy(Proxy) => this.Proxy := Proxy
}

; A list request prepared with a transport of its caller.
_UpdTra_Prepared() {
	Request := _UpdTra_Stepped({Status: 200})
	return _Updater_PrepareLatestAsyncTransport(_UpdTra_Owner(), () => Request)
}

_UpdTra_Owner(Url := "test://transport") {
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	return _Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, Url, Request)
}





; ===============================
; ===============================
; ======= 1/ The question =======
; ===============================
; ===============================

; What one preparation asks, for a list whose previous answer was kept.
_UpdTra_Asks(Prepare, Accept) {
	global _UpdaterFetchCache
	_UpdaterFetchCache := Map("main", {Etag: '"a"', Json: "[]"})
	Owner := _UpdTra_Owner()
	Owner.Record["request"].NetworkFailureReport := Map()
	Request := _UpdTra_Stepped({Status: 200})
	AssertEqual(ObjPtr(Request), ObjPtr(ScriptedUpdaterRequest_Serve(Request, () => Prepare.Call(Owner))))
	AssertEqual(ObjPtr(Request), ObjPtr(Owner.Record["http"]))
	AssertFalse(Owner.Record["request"].HasProp("NetworkFailureReport"), "an earlier failure is not this one's")
	AssertEqual("GET", Request.Method)
	AssertEqual("test://transport", Request.Url)
	AssertTrue(Request.Async)
	AssertEqual(Accept, Request.Headers["Accept"])
	AssertTrue(RegExMatch(Request.Headers["User-Agent"], "^\S+-Updater/1\.0$"))
	AssertEqual(Prepare == _Updater_PrepareLatestAsyncTransport, Request.Headers.Has("If-None-Match"),
		"only the kept list has a validator")
	AssertEqual(4, Request.Timeouts.Length)
	AssertEqual(Owner.Record["network_start_tick"], Request.DeadlineStart)
	AssertEqual(80000, Request.DeadlineMs)
	AssertEqual(0, Request.SettingsReader)
	AssertTrue(Request.OwnerCurrent.Call())
	_Updater_TakeAsyncRequest(Owner.Id, Owner.Record)
	AssertFalse(Request.OwnerCurrent.Call(), "an ended request has no owner")
	Refusal := ""
	try Prepare.Call(_UpdTra_Owner(), () => 0)
	catch TypeError as Err
		Refusal := Err.Message
	AssertEqual("Async transport factory did not return an object", Refusal)
}

_UpdTra_Question() {
	global _UpdaterFetchCache
	Accepted := Map(_Updater_PrepareLatestAsyncTransport, "application/vnd.github+json",
		_Updater_PrepareReleasesListAsyncTransport, "application/vnd.github+json",
		_Updater_PrepareFeedAsyncTransport, "application/atom+xml")
	for Prepare, Accept in Accepted
		_UpdTra_Asks(Prepare, Accept)
	for Etag in ["", 7] {
		_UpdaterFetchCache["main"] := {Etag: Etag, Json: "[]"}
		Request := _UpdTra_Prepared()
		AssertFalse(Request.Headers.Has("If-None-Match"))
	}
	_UpdaterFetchCache["main"] := {Etag: '"a"', Json: "[]"}
	Request := _UpdTra_Prepared()
	AssertEqual('"a"', Request.Headers["If-None-Match"])
}
Test("Running request: it names itself and has an end (async-request-transport)",
	() => UpdaterRequests_Fresh(_UpdTra_Question))

; A transport given by its caller takes the route of the system.
_UpdTra_Route() {
	for Prepare in [_Updater_PrepareLatestAsyncTransport, _Updater_PrepareReleasesListAsyncTransport]
		for Proxy in ["http://proxy.test:8080", ""]
			_UpdTra_Through(Prepare, Proxy)
}

_UpdTra_Through(Prepare, Proxy) {
	Request := _UpdTra_Stepped({Status: 200})
	Asked := []
	Through(Url, *) {
		Asked.Push(Url)
		return Proxy
	}
	UpdaterDouble_During([SystemProxy_ForUrl, Through], () => Prepare.Call(_UpdTra_Owner(), () => Request))
	AssertEqual("test://transport", Asked[1])
	AssertEqual(Proxy != "", Request.HasProp("Proxy") ? true : false)
	if Proxy != ""
		AssertEqual(Proxy, Request.Proxy)
	AssertFalse(Request.HasProp("OwnerCurrent"))
}
Test("Running request: a given transport follows the system's proxy (async-request-transport)",
	() => UpdaterRequests_Fresh(_UpdTra_Route))





; ===================================
; ===================================
; ======= 2/ Losing its place =======
; ===================================
; ===================================

_UpdTra_Stops() {
	global _UpdaterFetchCache
	_UpdaterFetchCache := Map("main", {Etag: '"a"', Json: "[]"})
	Latest := ["", "open ", "open Accept ", "open Accept User-Agent ", "open Accept User-Agent budgets ",
		"open Accept User-Agent budgets If-None-Match "]
	for Prepare, Count in Map(_Updater_PrepareLatestAsyncTransport, 6, _Updater_PrepareReleasesListAsyncTransport, 5)
		loop Count
			_UpdTra_StopsAt(Prepare, A_Index - 1, Latest[A_Index])
}

; Another request takes the place after this many steps: nothing follows.
_UpdTra_StopsAt(Prepare, Steps, Expected) {
	global _UpdaterAsyncRequests
	Owner := _UpdTra_Owner()
	Lose() => _UpdaterAsyncRequests[Owner.Id] := Owner.Record.Clone()
	Request := _UpdTra_Stepped({Status: 200})
	Left := Steps
	Count(*) {
		Left -= 1
		if Left == 0
			Lose()
	}
	Request.OnStep := Count
	Factory() {
		if Steps == 0
			Lose()
		return Request
	}
	AssertEqual(0, Prepare.Call(Owner, Factory), Steps . " steps")
	AssertEqual(Expected, Request.Steps, Steps . " steps")
	AssertEqual(ObjPtr(Request), ObjPtr(Owner.Record["http"]), "its transport can still be ended")
}
Test("Running request: its preparation stops where its place was taken (async-request-transport)",
	() => UpdaterRequests_Fresh(_UpdTra_Stops))





; =============================
; =============================
; ======= 3/ The starts =======
; =============================
; =============================

_UpdTra_Starts() {
	Body(Path) {
		for Pair in [[_Updater_FetchLatestJsonAsync, Updater_ReleaseApiUrl()], [_Updater_FetchFeedJsonAsync, Updater_ReleaseFeedUrl()],
			[_Updater_FetchReleasesListJsonAsync, Updater_ReleaseApiUrl()]] {
			Heard := []
			OnJson := (Json, Request, Terminal) => Heard.Push([Json, Request, Terminal])
			Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
			Http := _UpdTra_Stepped({Status: 0})
			Start := Pair[1]
			Owner := ScriptedUpdaterRequest_Serve(Http, () => Start.Call("main", Request, OnJson))
			AssertEqual(Pair[2], Http.Url)
			AssertEqual(1, Http.Sends)
			AssertEqual(1, Heard.Length)
			AssertEqual("", Heard[1][1])
			AssertEqual(ObjPtr(Request), ObjPtr(Heard[1][2]))
			AssertFalse(_Updater_AsyncRequestOwned(Owner))
			AssertEqual(Pair[2], Owner.Record["url"], "its caller can follow it")
			AssertEqual(0, Start.Call("main", 0, OnJson), "no request, no check")
			AssertEqual(2, Heard.Length, "but an answer")
			AssertEqual("", Heard[2][1])
			AssertEqual(0, Heard[2][2])
			AssertEqual(0, Heard[2][3])
		}
	}
	UpdaterListCache_With(Body)
}
Test("Running request: each kind of check asks its own address and answers (async-request-transport)",
	() => UpdaterRequests_Fresh(_UpdTra_Starts))

; What the log says of a check that could not start or be answered.
_UpdTra_StartLogs() {
	Broken(*) {
		throw Error("no reader")
	}
	Log(Start) => UpdaterLog_Of(() => Start.Call("main", 0, Broken))
	for Start, Words in Map(_Updater_FetchLatestJsonAsync, "invalid async check ownership",
		_Updater_FetchFeedJsonAsync, "invalid feed check ownership",
		_Updater_FetchReleasesListJsonAsync, "invalid releases-list ownership")
		AssertContains(Log(Start), "[ERROR] [Updater] OnJson callback threw during " . Words . ": no reader.`n")
	Unsendable := _UpdTra_Stepped({Status: 200})
	Unsendable.DefineProp("Send", {Call: Broken})
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	for Start, Words in Map(_Updater_FetchLatestJsonAsync, "Async check dispatch",
		_Updater_FetchFeedJsonAsync, "Async feed check dispatch",
		_Updater_FetchReleasesListJsonAsync, "Async releases-list dispatch") {
		Text := _UpdTra_LogOfUnsent(Unsendable, Start, Request)
		AssertContains(Text, "[DEBUG] [Updater] " . Words . " Send failed: no reader.`n")
	}
}

_UpdTra_LogOfUnsent(Http, Start, Request) => UpdaterLog_Of(
	() => ScriptedUpdaterRequest_Serve(Http, () => Start.Call("main", Request, (*) => 0)))
Test("Running request: a check that cannot start is named in the log (async-request-transport)",
	() => UpdaterListCache_With((Path) => UpdaterRequests_Fresh(_UpdTra_StartLogs)))
