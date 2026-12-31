; tests/unit/updater/engine/test_async_request_owner.ahk

; ==============================================================================
; MODULE: Running Request Ownership Tests
; DESCRIPTION:
; A check that runs on its own while the user types: how it is registered, asked
; and ended. Whoever started it hears back once, whatever happens, and nobody
; ends the request that took its place.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/answered_request.ahk
#Include %A_ScriptDir%/support/updater/fresh_requests.ahk
#Include %A_ScriptDir%/support/updater/function_double.ahk

; Records what the asker of a request hears.
class _UpdOwn_Heard {
	Answers := []

	Call(Json, Request, Terminal := 0) => this.Answers.Push({Json: Json, Request: Request, Terminal: Terminal,
		Quiet: _Updater_ChannelReloadQuiescent()})
}

_UpdOwn_Register(Http := 0, Heard := unset, Origin := UPDATER_REQUEST_ORIGIN_MANUAL) {
	return _Updater_RegisterAsyncRequestOwner(Http, "main", Heard ?? _UpdOwn_Heard(), "test://owner",
		_Updater_NewRequestContext(Origin, false))
}





; ===================================
; ===================================
; ======= 1/ Its registration =======
; ===================================
; ===================================

_UpdOwn_Registration() {
	global _UpdaterAsyncRequests, _UpdaterChannelEpoch
	Heard := _UpdOwn_Heard(), Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	Http := AnsweredUpdaterRequest({Status: 200})
	Before := A_TickCount
	Owner := 0
	AssertEqual("", UpdaterLog_Of(() => Owner := _Updater_RegisterAsyncRequestOwner(Http, "main", Heard, "test://a", Request)))
	Record := Owner.Record
	AssertEqual(1, Owner.Id)
	AssertEqual(ObjPtr(Http), ObjPtr(Record["http"]))
	AssertEqual("main", Record["channel"])
	AssertEqual("test://a", Record["url"])
	AssertEqual(ObjPtr(Request), ObjPtr(Record["request"]))
	AssertEqual(0, Record["polls"])
	AssertTrue(Record["network_start_tick"] >= Before && Record["network_start_tick"] <= A_TickCount)
	AssertEqual(2, _Updater_RegisterAsyncRequest(0, "main", Heard, "test://b", Request))
	Log(Channel, OnJson, Url, Asked) => UpdaterLog_Of(
		() => Owner := _Updater_RegisterAsyncRequestOwner(0, Channel, OnJson, Url, Asked))
	Malformed := "[ERROR] [Updater] Async request registration refused malformed transport ownership.`n"
	for Arguments in [[7, Heard, "u"], ["main", 0, "u"], ["main", Heard, 7]] {
		AssertEqual(Malformed, Log(Arguments[1], Arguments[2], Arguments[3], Request))
		AssertEqual(0, Owner)
	}
	AssertEqual("[ERROR] [Updater] Async request registration refused malformed provenance.`n", Log("main", Heard, "u", 0))
	AssertEqual(0, Owner)
	_UpdaterChannelEpoch += 1
	AssertEqual("", Log("main", Heard, "u", Request))
	AssertEqual(0, Owner, "a request of the previous channel does not start")
	AssertEqual(0, _Updater_RegisterAsyncRequest(0, "main", Heard, "u", Request))
	AssertEqual(2, _UpdaterAsyncRequests.Count)
	AssertEqual(0, Heard.Answers.Length)
	_Updater_BeginAsyncAdmissionBoundary("channel switch")
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	Log("main", Heard, "u", Request)
	AssertEqual(0, Owner.Id)
	AssertTrue(Owner.TerminalDelivered)
	AssertEqual(1, Heard.Answers.Length, "a request refused during a change of channel is answered")
	AssertEqual("channel switch", Heard.Answers[1].Terminal.Reason)
	AssertFalse(Heard.Answers[1].Quiet)
	AssertTrue(_Updater_AsyncTerminalIsCancelled(Heard.Answers[1].Terminal))
	AssertFalse(_Updater_AsyncTerminalDeliveryActive())
}
Test("Running request: it is registered before it starts (async-request-owner)",
	() => UpdaterRequests_Fresh(_UpdOwn_Registration))

_UpdOwn_Leases() {
	global _UpdaterActiveSendLeaseCount, _UpdaterAsyncRequests
	Owner := _UpdOwn_Register()
	for Stranger in [0, {}, {Id: Owner.Id}, {Id: Owner.Id, Record: 0}, {Id: Owner.Id, Record: Owner.Record.Clone()},
		{Id: 9, Record: Owner.Record}, {Record: Owner.Record}] {
		AssertFalse(_Updater_AsyncRequestOwned(Stranger), "case " . A_Index)
		AssertFalse(_Updater_AcquireAsyncSendLease(Stranger), "case " . A_Index)
	}
	AssertTrue(_Updater_AsyncRequestOwned(Owner))
	AssertFalse(_Updater_CommitAsyncSendLease(Owner), "not taken yet")
	AssertFalse(_Updater_ReleaseAsyncSendLease(Owner))
	AssertFalse(_Updater_AsyncSendLeaseActive())
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_AcquireAsyncSendLease(Owner))))
	AssertFalse(_Updater_AcquireAsyncSendLease(Owner), "one user of the transport at a time")
	AssertEqual(1, _UpdaterActiveSendLeaseCount)
	AssertTrue(_Updater_AsyncSendLeaseActive())
	AssertFalse(_Updater_ChannelReloadQuiescent())
	AssertTrue(_Updater_CommitAsyncSendLease(Owner))
	AssertEqual("", UpdaterLog_Of(() => AssertFalse(_Updater_ReleaseAsyncSendLease(Owner), "nobody canceled it")))
	AssertEqual(0, _UpdaterActiveSendLeaseCount)
	AssertTrue(_Updater_AcquireAsyncSendLease(Owner))
	_UpdaterActiveSendLeaseCount := 0
	_Updater_ReleaseAsyncSendLease(Owner)
	AssertEqual(0, _UpdaterActiveSendLeaseCount, "the count never goes below none")
	Other := _UpdOwn_Register()
	_Updater_AcquireAsyncSendLease(Owner), _Updater_AcquireAsyncSendLease(Other)
	_Updater_ReleaseAsyncSendLease(Owner)
	AssertEqual(1, _UpdaterActiveSendLeaseCount, "each use ends by itself")
	AssertEqual(false, _Updater_ReleaseAsyncSendLease(Owner))
	AssertEqual(1, _UpdaterActiveSendLeaseCount, "and once")
	_Updater_ReleaseAsyncSendLease(Other)
	_UpdaterAsyncRequests.Delete(Other.Id)
	AssertFalse(_Updater_ChannelReloadQuiescent(), "the request itself still runs")
	Copy := Owner.Record.Clone()
	AssertFalse(_Updater_TakeAsyncRequest(Owner.Id, Copy))
	AssertFalse(_Updater_TakeAsyncRequest(9, Owner.Record))
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_TakeAsyncRequest(Owner.Id, Owner.Record))))
	AssertEqual(0, _UpdaterAsyncRequests.Count)
	AssertTrue(_Updater_AsyncTerminalDeliveryActive(), "its answer is on its way")
	AssertFalse(_Updater_TakeAsyncRequest(Owner.Id, Owner.Record))
}
Test("Running request: one user of its transport at a time (async-request-owner)",
	() => UpdaterRequests_Fresh(_UpdOwn_Leases))





; ============================
; ============================
; ======= 2/ Asking it =======
; ============================
; ============================

; Sends a request through Prepare, or as it is, and says what came of it.
_UpdOwn_Send(Http, Poll, Prepare := 0) {
	Heard := _UpdOwn_Heard()
	Owner := _UpdOwn_Register(Http, Heard)
	Sent := "unset"
	Log := UpdaterLog_Of(() => Sent := _Updater_SendOwnedAsyncRequest(Owner, Poll, "A check", Prepare))
	return {Sent: Sent, Log: Log, Owner: Owner, Heard: Heard.Answers}
}

_UpdOwn_Asking() {
	global _UpdaterAsyncRequests
	Good := () => AnsweredUpdaterRequest({Status: 200})
	Polled := []
	Poll(Id) {
		Polled.Push(Id)
		return true
	}
	Http := Good()
	Result := _UpdOwn_Send(Http, Poll)
	AssertTrue(Result.Sent)
	AssertEqual("", Result.Log)
	AssertEqual(1, Http.Sends)
	AssertEqual(Result.Owner.Id, Polled[1])
	AssertFalse(_Updater_AsyncSendLeaseActive())
	Prepared := Good()
	Result := _UpdOwn_Send(0, Poll, (Owner) => Prepared)
	AssertTrue(Result.Sent)
	AssertEqual(ObjPtr(Prepared), ObjPtr(Result.Owner.Record["http"]))
	AssertFalse(_Updater_SendOwnedAsyncRequest({Id: 99, Record: Result.Owner.Record}, Poll, "A check"))
	_UpdaterAsyncRequests := Map()
	Broken(*) {
		throw Error("it broke")
	}
	Failed(Result, Log, Label) {
		AssertFalse(Result.Sent, Label)
		AssertEqual("[DEBUG] [Updater] " . Log . ".`n", Result.Log, Label)
		AssertEqual(1, Result.Heard.Length, Label)
		AssertEqual("", Result.Heard[1].Json, Label)
		AssertEqual(0, Result.Heard[1].Terminal, Label)
		AssertEqual(ObjPtr(Result.Owner.Record["request"]), ObjPtr(Result.Heard[1].Request), Label)
		AssertEqual(0, _UpdaterAsyncRequests.Count, Label)
		AssertFalse(_Updater_AsyncTerminalDeliveryActive(), Label)
	}
	Failed(_UpdOwn_Send(Good(), 0), "A check failed: Async request requires a poll callback", "nobody to read the answer")
	Failed(_UpdOwn_Send(0, Poll), "A check preparation failed: Async transport preparation did not return a transport", "none")
	Failed(_UpdOwn_Send(0, Poll, Broken), "A check preparation failed: it broke", "a preparation that breaks")
	Unsendable := Good()
	Unsendable.DefineProp("Send", {Call: Broken})
	Failed(_UpdOwn_Send(Unsendable, Poll), "A check Send failed: it broke", "a request that cannot leave")
	AssertTrue(Unsendable.Aborted)
	Failed(_UpdOwn_Send(Good(), Broken), "A check poll handoff failed: it broke", "a reader that breaks")
	Failed(_UpdOwn_Send(Good(), (*) => 0),
		"A check poll handoff failed: Poll callback returned an unsuccessful result", "a reader that refuses")
	AssertEqual(2, Polled.Length)
}
Test("Running request: it is sent once and a failure is heard once (async-request-owner)",
	() => UpdaterRequests_Fresh(_UpdOwn_Asking))

; A request whose place another one took while it was prepared or sent.
_UpdOwn_Replaced() {
	global _UpdaterAsyncRequests
	Replace(Owner) => _UpdaterAsyncRequests[Owner.Id] := Owner.Record.Clone()
	Http := AnsweredUpdaterRequest({Status: 200})
	Prepare(Owner) {
		Replace(Owner)
		return Http
	}
	Polled := 0
	Poll(*) {
		Polled += 1
		return true
	}
	Result := _UpdOwn_Send(0, Poll, Prepare)
	AssertFalse(Result.Sent)
	AssertEqual(0, Http.Sends, "a request that lost its place is not sent")
	Leaving := AnsweredUpdaterRequest({Status: 200})
	Owner := 0
	Leaving.DefineProp("Send", {Call: (*) => Replace(Owner)})
	Owner := _UpdOwn_Register(Leaving)
	AssertFalse(_Updater_SendOwnedAsyncRequest(Owner, Poll, "A check"))
	AssertEqual(0, Polled, "nor read")
	AssertFalse(_Updater_FailOwnedAsyncDispatch(Owner, "A check", Error("late")))
	AssertTrue(_UpdaterAsyncRequests.Has(Owner.Id), "the new one stays")
}
Test("Running request: one that lost its place does nothing more (async-request-owner)",
	() => UpdaterRequests_Fresh(_UpdOwn_Replaced))





; ============================
; ============================
; ======= 3/ Ending it =======
; ============================
; ============================

_UpdOwn_Cancelled() {
	global _UpdaterAsyncRequests, _UpdaterBackgroundGeneration, _UpdaterPauseGeneration, _UpdaterPendingReleaseNotification
	global _UpdaterDownloadRequest
	Heard := _UpdOwn_Heard()
	Http := AnsweredUpdaterRequest({Status: 200})
	Owner := _UpdOwn_Register(Http, Heard)
	Timers := []
	Late := () => 0
	Owner.Record["poll_fn"] := Late
	_UpdaterPendingReleaseNotification := {}
	Cancel(Reason?) => UpdaterDouble_During([SetTimer, (Fn, Period, *) => Timers.Push([Fn, Period])],
		() => UpdaterLog_Of(() => _Updater_CancelAsyncChecks(Reason?)))
	AssertEqual("[DEBUG] [Updater] Cancelled 1 in-flight async update request(s) (reason: stopped).`n", Cancel())
	AssertEqual(1, Heard.Answers.Length)
	AssertEqual("", Heard.Answers[1].Json)
	AssertEqual("", Heard.Answers[1].Terminal.Reason)
	AssertFalse(Heard.Answers[1].Quiet)
	AssertTrue(Http.Aborted)
	AssertEqual(ObjPtr(Late), ObjPtr(Timers[1][1]))
	AssertEqual(0, Timers[1][2], "its next reading is called off")
	AssertEqual(2, _UpdaterBackgroundGeneration, "the automatic checks born before are over")
	AssertEqual(1, _UpdaterPauseGeneration)
	AssertEqual(0, _UpdaterPendingReleaseNotification)
	AssertEqual("", Cancel(), "nothing runs any more")
	Manual := _UpdOwn_Register(, Heard), Automatic := _UpdOwn_Register(, Heard, UPDATER_REQUEST_ORIGIN_BACKGROUND)
	Install := _UpdOwn_Register(, Heard)
	_UpdaterDownloadRequest := Install.Record["request"]
	AssertEqual("[DEBUG] [Updater] Cancelled 1 in-flight async update request(s) (reason: suspend).`n", Cancel("suspend"))
	AssertEqual(2, _UpdaterPauseGeneration)
	AssertEqual(2, _UpdaterAsyncRequests.Count)
	AssertTrue(_Updater_AsyncRequestOwned(Manual), "a check the user asked for runs through the pause")
	AssertTrue(_Updater_AsyncRequestOwned(Install), "and so does an install")
	AssertFalse(_Updater_AsyncRequestOwned(Automatic))
	AssertEqual(2, Heard.Answers.Length)
	AssertEqual("suspend", Heard.Answers[2].Terminal.Reason)
	AssertEqual(1, Timers.Length)
}
Test("Running request: a canceled one is stopped and heard once (async-request-owner)",
	() => UpdaterRequests_Fresh(_UpdOwn_Cancelled))

_UpdOwn_CancelledInUse() {
	global _UpdaterActiveSendLeaseCount
	Heard := _UpdOwn_Heard()
	Http := AnsweredUpdaterRequest({Status: 200})
	Owner := _UpdOwn_Register(Http, Heard)
	_Updater_AcquireAsyncSendLease(Owner)
	_Updater_CancelAsyncChecks("channel switch")
	AssertEqual(0, Heard.Answers.Length, "a transport in use is not cut")
	AssertFalse(Http.Aborted)
	AssertFalse(_Updater_AsyncTerminalDeliveryActive())
	AssertFalse(_Updater_CommitAsyncSendLease(Owner), "but it may not send any more")
	AssertTrue(_Updater_ReleaseAsyncSendLease(Owner), "its user is told")
	AssertEqual("channel switch", Heard.Answers[1].Terminal.Reason)
	AssertTrue(Http.Aborted)
	AssertEqual(0, Owner.Record["cancel_terminal"])
	AssertEqual(0, _UpdaterActiveSendLeaseCount)
	Stuck := AnsweredUpdaterRequest({Status: 200})
	Broken(*) {
		throw Error("stuck")
	}
	Stuck.DefineProp("Abort", {Call: Broken})
	Record := _UpdOwn_Register(Stuck).Record
	AssertEqual("[ERROR] [Updater] Async transport Abort failed during a test: stuck.`n",
		UpdaterLog_Of(() => _Updater_AbortAsyncTransport(Record, "a test")))
	AssertContains(UpdaterLog_Of(() => _Updater_CancelAsyncChecks()), "Abort failed during async cancellation: stuck.")
}
Test("Running request: one in use is canceled when its use ends (async-request-owner)",
	() => UpdaterRequests_Fresh(_UpdOwn_CancelledInUse))
