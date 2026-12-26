; tests/unit/layouts/engine/keylayout/test_registry_transfer_behaviour.ahk

; ==============================================================================
; MODULE: Registry Transfer Behaviour
; DESCRIPTION:
; How long a transfer is polled, what ends it, and who owns its file from
; creation to removal. The test runs every scheduled poll by hand.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include catalogue_behaviour_support.ahk





; ============================
; ============================
; ======= 1/ Transfers =======
; ============================
; ============================

; Starts one transfer of https://r/x; Settled keeps [Status, Etag, Error, partial seen, Owner].
_CRB_Start(Dir, Request, Queue, Settled, Managed := false, TimeoutMs := unset) {
	TimeoutMs := IsSet(TimeoutMs) ? TimeoutMs : TEST_NATIVE_SETTLE_TIMEOUT_MS
	Partial := Dir . "x.download"
	return LayoutRegistry_Request("https://r/x", Partial, Map("User-Agent", "ua"), TimeoutMs, 4096,
		_CRB_Transport(Request, Queue, Managed),
		(Status, Etag, Err, Owner) => Settled.Push([Status, Etag, Err, FileExist(Partial) != "", Owner]))
}

_CRB_RequestSetup(Dir) {
	for Managed in [false, true] {
		Request := _CRB_Request(), Queue := [], Settled := []
		Job := _CRB_Start(Dir, Request, Queue, Settled, Managed)
		Expected := Managed ? ["routing", "deadline " . TEST_NATIVE_SETTLE_TIMEOUT_MS] : []
		Expected.Push("open GET https://r/x 1", "header User-Agent=ua")
		if !Managed
			Expected.Push("proxy proxy:1")
		Expected.Push("timeouts 0 " . TEST_NATIVE_SETTLE_TIMEOUT_MS . " 0 0", "bound 4096", "send")
		AssertEqual(Expected.Length, Request.Calls.Length)
		for Call in Expected
			AssertEqual(Call, Request.Calls[A_Index])
		if Managed {
			AssertEqual(Job.Started, Request.Started, "the budget starts with the request")
			AssertFalse(Request.IsCurrent.Call(), "a settled transfer no longer owns its request")
		}
		AssertEqual(0, Queue.Length, "an answer already there needs no poll")
		AssertEqual(1, Settled.Length)
		AssertEqual(200, Settled[1][1])
		AssertEqual('"tag"', Settled[1][2])
		AssertEqual("", Settled[1][3])
		AssertTrue(Settled[1][4], "the response is still there for its reader")
		AssertFalse(FileExist(Dir . "x.download"), "and gone after it")
		AssertEqual(0, Request.Aborts)
	}
}
Test("layout registry behaviour: a transfer sends one bounded request", () => _CRB_WithDir(_CRB_RequestSetup))

_CRB_NoAnswer(Dir) {
	for Managed in [false, true] {
		Request := _CRB_Request(), Request.Status := 0, Settled := []
		Unanswered := []
		LayoutRegistry_Request("https://r/x", Dir . "x.download", Map(), 1000, 4096, _CRB_Transport(Request, [], Managed),
			(Status, Etag, Err, Owner) => (Settled.Push([Status, Etag, Err]), Unanswered.Push(Owner.UnansweredRequest)))
		AssertEqual(0, Settled[1][1])
		AssertEqual("", Settled[1][2], "no answer has no ETag")
		AssertContains(Settled[1][3], "no HTTP response for https://r/x")
		AssertEqual(Managed ? Request : 0, Unanswered[1], "only a managed request leaves its receipt")
	}
	Answered := _CRB_Request(), Answered.Status := 404, Left := []
	LayoutRegistry_Request("https://r/x", Dir . "x.download", Map(), 1000, 4096, _CRB_Transport(Answered, [], true),
		(Status, Etag, Err, Owner) => Left.Push(Status, Owner.UnansweredRequest))
	AssertEqual(404, Left[1])
	AssertEqual(0, Left[2], "an HTTP refusal is an answer")
}
Test("layout registry behaviour: an unanswered transfer says so", () => _CRB_WithDir(_CRB_NoAnswer))

_CRB_PollBudget(Dir) {
	Request := _CRB_Request(), Request.Ready := false, Queue := [], Settled := []
	_CRB_Start(Dir, Request, Queue, Settled, false, 950)
	Polls := 0
	while Queue.Length {
		Poll := Queue.RemoveAt(1), Polls += 1
		AssertEqual(100, Poll[2], "ten polls a second")
		AssertEqual(0, Settled.Length, "still running at poll " . Polls)
		Assert(Polls < 100, "the transfer is never abandoned")
		Poll[1].Call()
	}
	; 950 ms is ten polls, rounded up, then twenty of grace; the first look is no poll.
	AssertEqual(31, Polls, "polls until the transfer is abandoned")
	AssertEqual(1, Request.Aborts)
	AssertEqual(1, Settled.Length)
	AssertEqual(0, Settled[1][1])
	AssertContains(Settled[1][3], "did not finish in time")
	AssertFalse(FileExist(Dir . "x.download"))
}
Test("layout registry behaviour: a silent transfer is abandoned after its budget and grace", () => _CRB_WithDir(_CRB_PollBudget))

_CRB_LateAnswer(Dir) {
	Request := _CRB_Request(), Request.Ready := false, Queue := [], Settled := []
	Job := _CRB_Start(Dir, Request, Queue, Settled)
	AssertEqual(1, Queue.Length)
	Late := Queue[1][1]
	Request.Ready := true
	Late.Call()
	AssertEqual(200, Settled[1][1])
	AssertEqual(0, Job.Request, "a settled transfer keeps no request")
	Waits := Request.Waits
	Late.Call()
	AssertEqual(1, Settled.Length, "a poll after the end settles nothing")
	AssertEqual(1, Request.Aborts, "it only stops the request")
	AssertEqual(Waits, Request.Waits)
}
Test("layout registry behaviour: a transfer settles once", () => _CRB_WithDir(_CRB_LateAnswer))

_CRB_Failures(Dir) {
	Refused := _CRB_Request(), Refused.Sent := false
	Broken := _CRB_Request(), Broken.WaitError := "child died"
	for Row in [[Refused, "cannot download https://r/x: ", "refused dispatch"], [Broken, "download of https://r/x failed: ", "child died"]] {
		Settled := []
		_CRB_Start(Dir, Row[1], [], Settled)
		AssertEqual(1, Settled.Length)
		AssertEqual(0, Settled[1][1])
		AssertContains(Settled[1][3], Row[2])
		AssertContains(Settled[1][3], Row[3])
		AssertEqual(1, Row[1].Aborts, "the request is stopped before its file is given up")
	}
	Stuck := _CRB_Request(), Stuck.WaitError := "child died", Stuck.AbortAnswer := 0, Queue := [], Settled := []
	_CRB_Start(Dir, Stuck, Queue, Settled)
	AssertEqual(0, Settled.Length, "a request that will not stop still owns its file")
	AssertEqual(1, Queue.Length)
	AssertEqual(100, Queue[1][2])
	AssertTrue(FileExist(Dir . "x.download"))
	Stuck.WaitError := "", Waits := Stuck.Waits
	Queue.RemoveAt(1)[1].Call()
	AssertEqual(Waits, Stuck.Waits, "a transfer being stopped is not read again")
	AssertEqual(0, Settled.Length)
	Stuck.AbortAnswer := 1
	Queue.RemoveAt(1)[1].Call()
	AssertEqual(3, Stuck.Aborts)
	AssertEqual(1, Settled.Length)
	AssertContains(Settled[1][3], "child died", "the first failure is the one told")
	AssertFalse(FileExist(Dir . "x.download"))
}
Test("layout registry behaviour: a failed transfer ends once its request has stopped", () => _CRB_WithDir(_CRB_Failures))

_CRB_StageCustody(Dir) {
	Path := Dir . "stage"
	_CRB_Write(Path, "foreign")
	_CRB_AssertRefused("Cannot acquire", () => _LayoutRegistryDownload(Path), "an occupied path")
	AssertEqual("foreign", _CRB_Read(Path), "another owner's file is untouched")
	FileDelete(Path)
	Owner := _LayoutRegistryDownload(Path)
	try {
		_CRB_Write(Path, "text")
		AssertFalse(Owner.Remove(), "a running transfer keeps its file")
		AssertTrue(FileExist(Path))
		Owner.Retired := true
		for Bound in [0, -1, "4", 4.0]
			AssertEqual("ValueError", Type(_CRB_Caught(ObjBindMethod(Owner, "ReadText", Bound))), "bound " . Bound)
		AssertEqual("text", Owner.ReadText(4), "exactly the bound")
		AssertFalse(Owner.ReadText(3))
		AssertEqual("text", Owner.ReadText(4), "a response can be read again")
		AssertTrue(Owner.Remove())
		AssertFalse(FileExist(Path))
		AssertTrue(Owner.Remove(), "removed stays removed")
		_CRB_AssertRefused("does not own", () => Owner.ReadText(4), "a removed response")
		_CRB_AssertRefused("does not own", () => Owner.Publish(Dir . "out"), "a removed response")
		AssertFalse(FileExist(Dir . "out"))
	} finally {
		Owner.Retired := true
		Owner.Remove()
	}
}
Test("layout registry behaviour: a stage belongs to one transfer from creation to removal", () => _CRB_WithDir(_CRB_StageCustody))

_CRB_RetirementRetry() {
	Calls := 0
	Make(Retry) => {Removed: false, ProbingRequest: false, Retired: false, RequestRetirement: Retry, Remove: (Self) => true}
	Count := () => Calls += 1
	Gone := Make(Count), Gone.Removed := true
	AssertTrue(_LayoutRegistryRetryDownloadRequest(Gone))
	Probing := Make(Count), Probing.ProbingRequest := true
	AssertFalse(_LayoutRegistryRetryDownloadRequest(Probing), "a retry already running is not joined")
	AssertTrue(Probing.ProbingRequest)
	AssertFalse(_LayoutRegistryRetryDownloadRequest(Make(0)), "nothing to retry")
	AssertEqual(0, Calls)
	Active := Make(Count)
	AssertFalse(_LayoutRegistryRetryDownloadRequest(Active), "a retry that did not retire the transfer")
	AssertEqual(1, Calls)
	AssertFalse(Active.ProbingRequest)
	Retiring := Make(0), Retiring.RequestRetirement := () => Retiring.Retired := true
	AssertTrue(_LayoutRegistryRetryDownloadRequest(Retiring))
	Failing := Make((*) => Error("x").Missing)
	AssertTrue(IsObject(_CRB_Caught(() => _LayoutRegistryRetryDownloadRequest(Failing))))
	AssertFalse(Failing.ProbingRequest, "a failed retry can be made again")
}
Test("layout registry behaviour: a refused retirement is retried one at a time", _CRB_RetirementRetry)
