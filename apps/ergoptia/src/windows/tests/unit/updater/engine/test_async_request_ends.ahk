; tests/unit/updater/engine/test_async_request_ends.ahk

; ==============================================================================
; MODULE: Running Request End Tests
; DESCRIPTION:
; How a request ends when something goes wrong at the same time: a reader or a
; transport that breaks is named in the log with what was under way, an answer
; that arrives with a cancellation is not read, and a change of channel never
; believes everything is quiet before the last reader has heard.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\answered_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk

; A transport that remembers how long it was asked to wait.
class _UpdEnd_Transport extends AnsweredUpdaterRequest {
	Waited := "never"

	WaitForResponse(TimeoutSeconds := 0) {
		this.Waited := TimeoutSeconds
		return super.WaitForResponse(TimeoutSeconds)
	}
}

_UpdEnd_Broken(*) {
	throw Error("it broke")
}

_UpdEnd_Register(Http, OnJson := (*) => 0, Url := "test://end") {
	return _Updater_RegisterAsyncRequestOwner(Http, "main", OnJson, Url,
		_Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false))
}

; Reads one request with Poll and returns the log.
_UpdEnd_Read(Poll, Owner) => UpdaterLog_Of(() => UpdaterDouble_During([ManagedNetworkFailureWindows_FromTransport, (*) => 0],
	() => Poll.Call(Owner.Id)))





; ===================================
; ===================================
; ======= 1/ Named in the log =======
; ===================================
; ===================================

_UpdEnd_Names() {
	Reader(Words) => "[ERROR] [Updater] OnJson callback threw during " . Words . ": it broke.`n"
	Transport(Words) => "[ERROR] [Updater] Async transport Abort failed during " . Words . ": it broke.`n"
	for Row in [[_Updater_PollAsync, "async background completion", "async poll failure"],
		[_Updater_PollReleasesListAsync, "async releases-list completion", "async releases-list poll failure"]] {
		Http := _UpdEnd_Transport({Status: 200, Text: "[]"})
		AssertContains(_UpdEnd_Read(Row[1], _UpdEnd_Register(Http, _UpdEnd_Broken)), Reader(Row[2]))
		AssertEqual(0, Http.Waited, "an answer is looked for, never waited for")
		Http := _UpdEnd_Transport({Status: 200, OnWait: _UpdEnd_Broken})
		Http.DefineProp("Abort", {Call: _UpdEnd_Broken})
		AssertContains(_UpdEnd_Read(Row[1], _UpdEnd_Register(Http)), Transport(Row[3]))
	}
	Owner := _UpdEnd_Register(_UpdEnd_Transport({Status: 200}), _UpdEnd_Broken)
	AssertContains(UpdaterLog_Of(() => _Updater_CancelAsyncChecks("stop")), Reader("async cancellation"))
	Unsendable := _UpdEnd_Transport({Status: 200})
	Unsendable.DefineProp("Send", {Call: _UpdEnd_Broken})
	Owner := _UpdEnd_Register(Unsendable, _UpdEnd_Broken)
	AssertContains(UpdaterLog_Of(() => _Updater_SendOwnedAsyncRequest(Owner, (*) => true, "A check")), Reader("A check Send failure"))
}
Test("Request end: the log names what was under way when it broke (async-request-end)",
	() => UpdaterRequests_Fresh(_UpdEnd_Names))





; ==================================
; ==================================
; ======= 2/ Ended meanwhile =======
; ==================================
; ==================================

_UpdEnd_NotRead() {
	Heard := []
	Hear(Json, Request, Terminal) => Heard.Push(Json . "|" . (Terminal ? Terminal.Reason : ""))
	Stop(*) => _Updater_CancelAsyncChecks("stop")
	Read := 0
	Interpret(*) {
		Read += 1
		return "{}"
	}
	Owner := _UpdEnd_Register(_UpdEnd_Transport({Status: 200, Text: "[]", OnWait: Stop}), Hear)
	UpdaterDouble_During([_Updater_InterpretResponse, Interpret], () => _UpdEnd_Read(_Updater_PollAsync, Owner))
	AssertEqual(0, Read, "an answer nobody waits for changes nothing")
	Owner := _UpdEnd_Register(_UpdEnd_Transport({Status: 500, OnWait: Stop}), Hear)
	AssertEqual("[DEBUG] [Updater] Cancelled 1 in-flight async update request(s) (reason: stop).`n",
		_UpdEnd_Read(_Updater_PollReleasesListAsync, Owner), "nor is it a failure of the server")
	; A request cancelled while it leaves is heard once, broken or not.
	for Breaks in [false, true]
		_UpdEnd_CancelledLeaving(Hear, Breaks)
	AssertEqual(4, Heard.Length)
	for Answer in Heard
		AssertEqual("|stop", Answer)
}

_UpdEnd_CancelledLeaving(Hear, Breaks) {
	Http := _UpdEnd_Transport({Status: 200})
	Leave(*) {
		_Updater_CancelAsyncChecks("stop")
		if Breaks
			_UpdEnd_Broken()
	}
	Http.DefineProp("Send", {Call: Leave})
	Owner := _UpdEnd_Register(Http, Hear)
	Polled := 0
	AssertEqual(false, _Updater_SendOwnedAsyncRequest(Owner, (*) => (Polled += 1, true), "A check"))
	AssertEqual(0, Polled)
}
Test("Request end: an answer that comes with a cancellation is not read (async-request-end)",
	() => UpdaterRequests_Fresh(_UpdEnd_NotRead))

; The public feed is read as a feed, not as the list.
_UpdEnd_Feed() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	Heard := []
	Feed := '<feed><entry><link href="' . UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO
		. '/releases/tag/v3.0.0"/></entry></feed>'
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	ScriptedUpdaterRequest_Serve(_UpdEnd_Transport({Status: 200, Text: Feed}),
		() => _Updater_FetchFeedJsonAsync("main", Request, (Json, *) => Heard.Push(Json)))
	AssertEqual("v3.0.0", Updater_ParseTagName(Heard[1]))
}
Test("Request end: the public feed gives its release (async-request-end)", () => UpdaterRequests_Fresh(_UpdEnd_Feed))





; ============================================
; ============================================
; ======= 3/ Quiet only after the last =======
; ============================================
; ============================================

_UpdEnd_Counted() {
	global _UpdaterActiveAsyncTerminalDeliveryCount, _UpdaterAsyncRequests
	Counts := []
	Note(*) => Counts.Push(_UpdaterActiveAsyncTerminalDeliveryCount)
	Ending() {
		Http := _UpdEnd_Transport({Status: 200})
		Http.DefineProp("Abort", {Call: Note})
		return Http
	}
	_UpdEnd_Register(Ending()), _UpdEnd_Register(Ending())
	_Updater_CancelAsyncChecks("stop")
	AssertEqual("2 1", Counts[1] . " " . Counts[2], "both are owed their answer from the first on")
	AssertEqual(0, _UpdaterActiveAsyncTerminalDeliveryCount)
	Owner := _UpdEnd_Register(Ending())
	_UpdaterAsyncRequests := Map()
	_Updater_DeliverAsyncCancellationRecord(Owner.Record, _Updater_NewAsyncCancellation("stop"))
	AssertEqual(1, Counts[3], "even one that nobody had claimed")
	; A request refused by a change of channel is counted before anything else may run.
	_Updater_BeginAsyncAdmissionBoundary("channel switch")
	Freed := []
	Native := Func.Prototype.Call
	Free(This, Asked) {
		if Asked != "On"
			Freed.Push(_UpdaterActiveAsyncTerminalDeliveryCount)
		return Native.Call(This, Asked)
	}
	Critical.DefineProp("Call", {Call: Free})
	try _UpdEnd_Register(0)
	finally Critical.DeleteProp("Call")
	; The request was numbered first, then refused.
	AssertEqual("0 1", Freed[1] . " " . Freed[2])
}
Test("Request end: an answer still owed keeps the program from restarting (async-request-end)",
	() => UpdaterRequests_Fresh(_UpdEnd_Counted))





; ==============================
; ==============================
; ======= 4/ At the exit =======
; ==============================
; ==============================

_UpdEnd_Exit() {
	Ended := [], Cleaned := true
	Log() => UpdaterLog_Of(() => UpdaterDouble_During([_Updater_CancelSelfUpdateTransaction, (Arguments*) => Ended.Push(Arguments),
		_Updater_RetrySwapCleanupDebt, () => Cleaned], _Updater_AbortStagingOnExit))
	AssertEqual("", Log())
	AssertEqual(1, Ended.Length)
	AssertEqual("Update transaction aborted during ordinary process exit; its exact child owner was terminated.", Ended[1][1])
	AssertEqual(false, Ended[1][2], "nothing is shown by a program that ends")
	Cleaned := false
	AssertEqual("[ERROR] [Updater] Updater swap cleanup remained incomplete at process exit.`n", Log())
	AssertEqual(2, Ended.Length)
}
Test("Request end: the end of the program ends the update under way (async-request-end)", _UpdEnd_Exit)
