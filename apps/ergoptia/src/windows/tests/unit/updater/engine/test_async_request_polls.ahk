; tests/unit/updater/engine/test_async_request_polls.ahk

; ==============================================================================
; MODULE: Running Request Answer Tests
; DESCRIPTION:
; How the answer of a running check is awaited and read: asked again a moment
; later while it is not there, given up after its time, and handed over once with
; the reason of a network failure when there is one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\answered_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk

; The application's own transport, holding the answer a test wrote.
class _UpdPol_Transport extends CurlAsyncRequest {
	__New(Answer) {
		this.Answer := Answer
		this.Status := Answer.Status
		this.ResponseText := Answer.HasOwnProp("Text") ? Answer.Text : ""
		this.ResponseEncodingValid := !Answer.HasOwnProp("Broken")
		this.ManagedTransport := true
		this.NativeReceipt := Answer.HasOwnProp("Receipt") ? Answer.Receipt : Map()
		this.Aborts := 0
		this.CleanupPending := false
	}

	WaitForResponse(TimeoutSeconds := 0) {
		if this.Answer.HasOwnProp("OnWait")
			this.Answer.OnWait.Call()
		return !this.Answer.HasOwnProp("Late")
	}

	GetResponseHeader(Name) {
		if !this.Answer.HasOwnProp("Headers") || !this.Answer.Headers.Has(Name)
			throw Error("no header")
		return this.Answer.Headers[Name]
	}

	Abort() => this.Aborts += 1

	__Delete() => 0
}

_UpdPol_List() => '[{"tag_name":"v1.0.0","assets":[{"name":"' . _Updater_ReleaseAssetName() . '"}]}]'

; Registers a request holding Answer and asks for it once with Poll.
_UpdPol_Ask(Poll, Answer, Polls := 0, Feed := false) {
	Heard := [], Timers := []
	Http := _UpdPol_Transport(Answer)
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	Owner := _Updater_RegisterAsyncRequestOwner(Http, "main",
		(Json, Asked, Terminal) => Heard.Push({Json: Json, Request: Asked, Terminal: Terminal}), "test://poll", Request)
	Owner.Record["polls"] := Polls
	if Feed
		Owner.Record["feed"] := true
	Result := "unset"
	Log := UpdaterLog_Of(() => UpdaterDouble_During(
		[SetTimer, (Fn, Period, *) => Timers.Push({Fn: Fn, Period: Period})], () => Result := Poll.Call(Owner.Id)))
	AssertFalse(_Updater_AsyncSendLeaseActive(), "its transport is free again")
	return {Result: Result, Log: Log, Heard: Heard, Timers: Timers, Http: Http, Owner: Owner, Request: Request}
}





; ===========================
; ===========================
; ======= 1/ Awaiting =======
; ===========================
; ===========================

_UpdPol_Waiting() {
	global UPDATER_ASYNC_MAX_POLLS
	for Poll, Words in Map(_Updater_PollAsync, "Async check exceeded its poll budget — aborting.",
		_Updater_PollReleasesListAsync, "Async releases-list exceeded poll budget — aborting.") {
		Asked := _UpdPol_Ask(Poll, {Status: 0, Late: true})
		AssertTrue(Asked.Result)
		AssertEqual("", Asked.Log)
		AssertEqual(1, Asked.Timers.Length)
		AssertEqual(-250, Asked.Timers[1].Period, "asked again a quarter of a second later")
		AssertEqual(ObjPtr(Asked.Timers[1].Fn), ObjPtr(Asked.Owner.Record["poll_fn"]), "and can be called off")
		AssertEqual(1, Asked.Owner.Record["polls"])
		AssertEqual(0, Asked.Heard.Length)
		Asked.Http.Answer := {Status: 200}
		Asked.Http.Status := 503
		Asked.Timers[1].Fn.Call()
		AssertEqual(1, Asked.Heard.Length, "the next reading hands the answer over")
		AssertFalse(Poll.Call(Asked.Owner.Id), "and there is none after it")
		Last := _UpdPol_Ask(Poll, {Status: 0, Late: true}, UPDATER_ASYNC_MAX_POLLS - 1)
		AssertEqual(1, Last.Timers.Length, "the last reading allowed")
		Asked := _UpdPol_Ask(Poll, {Status: 0, Late: true}, UPDATER_ASYNC_MAX_POLLS)
		AssertTrue(Asked.Result)
		AssertEqual("[WARNING] [Updater] " . Words . "`n", Asked.Log)
		AssertEqual(0, Asked.Timers.Length)
		AssertEqual(1, Asked.Http.Aborts, "a request that never answers is ended")
		AssertEqual("", Asked.Heard[1].Json)
		AssertEqual(0, Asked.Heard[1].Terminal)
		_Updater_CancelAsyncChecks()
	}
}
Test("Running request: an answer is awaited for a bounded time (async-request-answer)",
	() => UpdaterRequests_Fresh(_UpdPol_Waiting))

_UpdPol_Rearm() {
	global UPDATER_ASYNC_POLL_MS, _UpdaterAsyncRequests
	Fn := () => 0
	Timers := []
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	Owner := _Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, "test://poll", Request)
	Armed := "unset"
	Log(Id, Record, Delay, Timer := (Args*) => Timers.Push(Args)) => UpdaterLog_Of(() => UpdaterDouble_During([SetTimer, Timer],
		() => Armed := _Updater_RearmOwnedPoll(Id, Record, Fn, Delay)))
	for Refused in [[Owner.Id, Owner.Record, 0], [Owner.Id, Owner.Record, -5], [Owner.Id, Owner.Record.Clone(), 5],
		[9, Owner.Record, 5]] {
		AssertEqual("", Log(Refused[1], Refused[2], Refused[3]))
		AssertFalse(Armed, "case " . A_Index)
	}
	AssertEqual(0, Timers.Length)
	AssertEqual("", Log(Owner.Id, Owner.Record, 1))
	AssertTrue(Armed)
	AssertEqual(-1, Timers[1][2])
	NoTimer(*) {
		throw Error("no timer")
	}
	AssertEqual("[ERROR] [Updater] Could not arm async response poll: no timer.`n", Log(Owner.Id, Owner.Record, 5, NoTimer))
	AssertFalse(Armed)
	AssertEqual(0, Owner.Record["poll_fn"])
	Saved := UPDATER_ASYNC_POLL_MS
	try {
		UPDATER_ASYNC_POLL_MS := 0
		for Poll, Words in Map(_Updater_PollAsync, "Async poll handoff failed: Could not arm the next async response poll.",
			_Updater_PollReleasesListAsync,
			"Async releases-list poll handoff failed: Could not arm the next async releases-list response poll.") {
			Asked := _UpdPol_Ask(Poll, {Status: 0, Late: true})
			AssertFalse(Asked.Result)
			AssertEqual("[DEBUG] [Updater] " . Words . "`n", Asked.Log)
			AssertEqual(1, Asked.Heard.Length, "an answer nobody would read again is given up")
			AssertEqual(1, Asked.Http.Aborts)
		}
	} finally UPDATER_ASYNC_POLL_MS := Saved
}
Test("Running request: a reading that cannot be planned ends the request (async-request-answer)",
	() => UpdaterRequests_Fresh(_UpdPol_Rearm))





; =============================
; =============================
; ======= 2/ Reading it =======
; =============================
; =============================

_UpdPol_Read() {
	global _UpdaterFetchCache, UPDATER_GH_OWNER, UPDATER_GH_REPO
	Asked := _UpdPol_Ask(_Updater_PollAsync, {Status: 200, Text: _UpdPol_List(), Headers: Map("ETag", '"a"')})
	AssertTrue(Asked.Result)
	AssertEqual("", Asked.Log)
	AssertEqual("v1.0.0", Updater_ParseTagName(Asked.Heard[1].Json))
	AssertEqual(ObjPtr(Asked.Request), ObjPtr(Asked.Heard[1].Request))
	AssertEqual(0, Asked.Heard[1].Terminal)
	AssertEqual('"a"', _UpdaterFetchCache["main"].Etag)
	AssertEqual(0, Asked.Http.Aborts, "an answered request needs no ending")
	AssertFalse(_Updater_AsyncTerminalDeliveryActive())
	_UpdaterFetchCache := Map()
	_UpdPol_Ask(_Updater_PollAsync, {Status: 200, Text: _UpdPol_List()})
	AssertFalse(_UpdaterFetchCache.Has("main"), "a list without a validator is not kept")
	Limited := _UpdPol_Ask(_Updater_PollAsync, {Status: 403, Headers: Map("X-RateLimit-Remaining", "0")})
	AssertTrue(Limited.Request.RateLimited)
	Feed := '<feed><entry><link href="' . UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO
		. '/releases/tag/v3.0.0"/></entry></feed>'
	AssertEqual("v3.0.0", Updater_ParseTagName(_UpdPol_Ask(_Updater_PollAsync, {Status: 200, Text: Feed}, , true).Heard[1].Json))
	Listed := _UpdPol_Ask(_Updater_PollReleasesListAsync, {Status: 200, Text: "[ ]"})
	AssertEqual("[ ]", Listed.Heard[1].Json, "the whole list is handed over as it came")
	AssertEqual("", Listed.Log)
	AssertEqual(0, Listed.Http.Aborts)
	AssertEqual(ObjPtr(Listed.Request), ObjPtr(Listed.Heard[1].Request))
	AssertEqual(0, Listed.Heard[1].Terminal)
	Refused := _UpdPol_Ask(_Updater_PollReleasesListAsync, {Status: 404, Text: "[]"})
	AssertEqual("", Refused.Heard[1].Json)
	AssertEqual("[WARNING] [Updater] Releases-list HTTP 404 for 'test://poll'.`n", Refused.Log)
}
Test("Running request: its answer is read once (async-request-answer)",
	() => UpdaterListCache_With((Path) => UpdaterRequests_Fresh(_UpdPol_Read)))

_UpdPol_Unreadable() {
	Broken() {
		throw Error("the pipe closed")
	}
	for Poll, Words in Map(_Updater_PollAsync, ["Async check failed: ", "latest-release"],
		_Updater_PollReleasesListAsync, ["Async releases-list poll failed: ", "releases-list"]) {
		Asked := _UpdPol_Ask(Poll, {Status: 200, Text: "[]", Broken: true})
		AssertTrue(Asked.Result)
		AssertEqual("[DEBUG] [Updater] " . Words[1] . "The managed async " . Words[2]
			. " response bytes are not valid UTF-8..`n", Asked.Log)
		AssertEqual("", Asked.Heard[1].Json)
		AssertEqual(1, Asked.Http.Aborts)
		Asked := _UpdPol_Ask(Poll, {Status: 200, Text: "[]", OnWait: Broken})
		AssertEqual("[DEBUG] [Updater] " . Words[1] . "the pipe closed.`n", Asked.Log)
		AssertEqual("", Asked.Heard[1].Json)
		AssertFalse(Poll.Call(99), "an unknown request has no answer")
	}
	Owner := _Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, "test://poll",
		_Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false))
	AssertEqual("[DEBUG] [Updater] Async check failed: Async poll record has no transport.`n",
		UpdaterLog_Of(() => _Updater_PollAsync(Owner.Id)))
	Owner := _Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, "test://poll",
		_Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false))
	AssertEqual("[DEBUG] [Updater] Async releases-list poll failed: Async releases-list poll record has no transport.`n",
		UpdaterLog_Of(() => _Updater_PollReleasesListAsync(Owner.Id)))
	Asked := UpdaterDouble_During([_Updater_InterpretResponse, (*) => Broken()],
		() => _UpdPol_Ask(_Updater_PollAsync, {Status: 200, Text: "[]"}))
	AssertEqual("[DEBUG] [Updater] Async response read failed: the pipe closed.`n", Asked.Log)
	AssertEqual("", Asked.Heard[1].Json)
	AssertEqual(0, Asked.Http.Aborts)
}
Test("Running request: an answer that cannot be read is a failure (async-request-answer)",
	() => UpdaterRequests_Fresh(_UpdPol_Unreadable))

; How long a reading held the keyboard is measured, whatever came of it.
_UpdPol_Measured() {
	Slow := []
	Body() {
		for Answer in [{Status: 0, Late: true}, {Status: 200, Text: "{}"}, {Status: 200, Text: "{}", Broken: true}]
			_UpdPol_Ask(_Updater_PollAsync, Answer)
	}
	UpdaterDouble_During([HotPath_Now, () => 77, HotPath_LogIfSlow, (Arguments*) => Slow.Push(Arguments)], Body)
	AssertEqual(3, Slow.Length)
	for Index, Outcome in ["re-armed", "completed", "failed"]
		AssertEqual("Updater.Poll 77 " . Outcome, Slow[Index][1] . " " . Slow[Index][2] . " " . Slow[Index][3])
}
Test("Running request: the time each reading takes is measured (async-request-answer)",
	() => UpdaterRequests_Fresh(_UpdPol_Measured))

; A request in use or replaced meanwhile hands nothing over.
_UpdPol_Overtaken() {
	global _UpdaterAsyncRequests
	for Poll in [_Updater_PollAsync, _Updater_PollReleasesListAsync] {
		Asked := 0
		Replace() {
			for Id, Record in _UpdaterAsyncRequests.Clone()
				_UpdaterAsyncRequests[Id] := Record.Clone()
		}
		Asked := _UpdPol_Ask(Poll, {Status: 503, OnWait: Replace})
		AssertFalse(Asked.Result)
		AssertEqual(0, Asked.Heard.Length, "the one that took its place answers")
		AssertEqual(1, _UpdaterAsyncRequests.Count)
		_UpdaterAsyncRequests := Map()
		Asked := _UpdPol_Ask(Poll, {Status: 200, Text: "[]", OnWait: () => _Updater_CancelAsyncChecks("stop")})
		AssertFalse(Asked.Result)
		AssertEqual(1, Asked.Heard.Length)
		AssertEqual("stop", Asked.Heard[1].Terminal.Reason)
		Owner := _Updater_RegisterAsyncRequestOwner(_UpdPol_Transport({Status: 200, Text: "[]"}), "main", (*) => 0,
			"test://poll", _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false))
		_Updater_AcquireAsyncSendLease(Owner)
		AssertFalse(Poll.Call(Owner.Id), "a reading inside a reading does nothing")
		AssertTrue(_Updater_AsyncRequestOwned(Owner))
		_Updater_ReleaseAsyncSendLease(Owner)
		_UpdaterAsyncRequests := Map()
	}
}
Test("Running request: one that was overtaken hands nothing over (async-request-answer)",
	() => UpdaterRequests_Fresh(_UpdPol_Overtaken))





; ==========================================
; ==========================================
; ======= 3/ The reason of a failure =======
; ==========================================
; ==========================================

_UpdPol_Reason() {
	global _UpdaterChannelEpoch
	Report := Map("cause", "unreachable")
	Asked := []
	From(Http, IsCurrent) {
		Asked.Push(IsCurrent.Call())
		return Report
	}
	Body() {
		for Poll in [_Updater_PollAsync, _Updater_PollReleasesListAsync] {
			Failed := _UpdPol_Ask(Poll, {Status: 0})
			AssertEqual(ObjPtr(Report), ObjPtr(Failed.Request.NetworkFailureReport), "the window names the cause")
			AssertFalse(_UpdPol_Ask(Poll, {Status: 200, Text: _UpdPol_List()}).Request.HasProp("NetworkFailureReport"))
		}
		AssertEqual(2, Asked.Length)
		AssertTrue(Asked[1] && Asked[2])
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
		Owner := _Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, "test://poll", Request)
		AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_AttachManagedNetworkFailure(Owner))))
		Request.DeleteProp("NetworkFailureReport")
		_UpdaterChannelEpoch += 1
		AssertFalse(_Updater_AttachManagedNetworkFailure(Owner), "a request of the previous channel")
		_UpdaterChannelEpoch -= 1
		AssertEqual(3, Asked.Length)
		_Updater_TakeAsyncRequest(Owner.Id, Owner.Record)
		AssertFalse(_Updater_AttachManagedNetworkFailure(Owner), "an ended request")
		AssertFalse(Request.HasProp("NetworkFailureReport"))
	}
	UpdaterDouble_During([ManagedNetworkFailureWindows_FromTransport, From], Body)
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	Owner := _Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, "test://poll", Request)
	Overtake(Http, IsCurrent) {
		_UpdaterChannelEpoch += 1
		AssertFalse(IsCurrent.Call())
		return Report
	}
	AssertFalse(UpdaterDouble_During([ManagedNetworkFailureWindows_FromTransport, Overtake],
		() => _Updater_AttachManagedNetworkFailure(Owner)), "overtaken while the cause was read")
	_UpdaterChannelEpoch -= 1
	Lose(Http, IsCurrent) {
		_Updater_TakeAsyncRequest(Owner.Id, Owner.Record)
		AssertFalse(IsCurrent.Call())
		return Report
	}
	AssertFalse(UpdaterDouble_During([ManagedNetworkFailureWindows_FromTransport, Lose],
		() => _Updater_AttachManagedNetworkFailure(Owner)))
	AssertFalse(Request.HasProp("NetworkFailureReport"))
	AssertFalse(_Updater_AttachManagedNetworkFailure(_Updater_RegisterAsyncRequestOwner(0, "main", (*) => 0, "u", Request)),
		"a request without a transport has no cause")
}
Test("Running request: a network failure keeps its reason for the window (async-request-answer)",
	() => UpdaterRequests_Fresh(_UpdPol_Reason))
