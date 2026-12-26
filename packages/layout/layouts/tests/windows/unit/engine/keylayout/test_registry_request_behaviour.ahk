; tests/unit/layouts/engine/keylayout/test_registry_request_behaviour.ahk

; ==============================================================================
; MODULE: Registry Request Behavior
; DESCRIPTION:
; What a download tells its subscriber when it cannot start, fails or is
; stopped, and what the request and its settled job keep afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include catalogue_behaviour_support.ahk





; ===========================
; ===========================
; ======= 1/ Settings =======
; ===========================
; ===========================

_RGQ_GithubOnce() {
	global _LayoutRegistryGithub
	Saved := _LayoutRegistryGithub
	_LayoutRegistryGithub := Map("owner", "cached-owner", "repo", "cached-repo")
	try {
		Url := LayoutRegistry_RawUrlIn("folder", "file")
		AssertContains(Url, "cached-owner")
		AssertContains(Url, "cached-repo")
	} finally _LayoutRegistryGithub := Saved
}
Test("layout registry request: the repository coordinates are read once", _RGQ_GithubOnce)

_RGQ_BadId() {
	Err := _CRB_Caught(() => LayoutRegistry_ReadLocal("../x", "unused\"))
	AssertEqual("ValueError", Type(Err))
	AssertEqual("Invalid registry layout id.", Err.Message)
	AssertEqual("../x", Err.Extra)
	AssertEqual("LayoutRegistry_ReadLocal", Err.What)
}
Test("layout registry request: an invalid installed id is named in the refusal", _RGQ_BadId)





; =================================
; =================================
; ======= 2/ Refused starts =======
; =================================
; =================================

; Starts https://r/x and returns [Job, Settled rows of Status, Etag, Error, Owner].
_RGQ_Start(Dir, Transport, Name := "x.download") {
	Settled := []
	Job := LayoutRegistry_Request("https://r/x", Dir . Name, Map(), 1000, 4096, Transport,
		(Status, Etag, Err, Owner) => Settled.Push([Status, Etag, Err, Owner]))
	return [Job, Settled]
}

_RGQ_AssertUnanswered(Settled, Message) {
	AssertEqual(1, Settled.Length)
	AssertEqual(0, Settled[1][1])
	AssertEqual("", Settled[1][2])
	AssertEqual(Message, Settled[1][3])
}

_RGQ_Occupied(Dir) {
	_CRB_Write(Dir . "x.download", "foreign")
	Sent := []
	Lines := _CRB_Logged(() => Sent.Push(_RGQ_Start(Dir, _CRB_Transport(_CRB_Request(), [], true))*))
	Settled := Sent[2]
	_RGQ_AssertUnanswered(Settled, "cannot download https://r/x: Cannot acquire the registry download stage "
		. FSResolveDirectoryPath(RTrim(Dir, "\")) . "\x.download")
	AssertEqual(0, Settled[1][4], "no owner when no stage was acquired")
	AssertEqual(0, Sent[1].Request, "and no request")
	AssertTrue(_CRB_HasLine(Lines, "Fetching https://r/x"))
}
Test("layout registry request: an occupied stage settles without an owner", () => _CRB_WithDir(_RGQ_Occupied))

_RGQ_NoRequest(Dir) {
	Broken() {
		throw Error("expected factory failure")
	}
	Transport := Map("managed", true, "request", Broken, "schedule", (Fn, Delay) => 0)
	_RGQ_AssertUnanswered(_RGQ_Start(Dir, Transport)[2], "cannot download https://r/x: expected factory failure")
}
Test("layout registry request: a request that cannot be built is told", () => _CRB_WithDir(_RGQ_NoRequest))

_RGQ_Debt(Dir) {
	Stale := {Retired: true, Delivering: false, Remove: (Self) => false}
	_LayoutRegistryDownloadOwners()[Stale] := true
	try _RGQ_AssertUnanswered(_RGQ_Start(Dir, _CRB_Transport(_CRB_Request(), [], true))[2],
		"cannot download https://r/x: A previous registry download still owns native cleanup.")
	finally _LayoutRegistryDownloadOwners().Delete(Stale)
	AssertFalse(FileExist(Dir . "x.download"))
}
Test("layout registry request: earlier cleanup debt refuses a new download", () => _CRB_WithDir(_RGQ_Debt))

_RGQ_DefaultTransport(Dir) {
	Request := _CRB_Request()
	Target := _LayoutRegistryDefaultTransport
	Target.DefineProp("Call", {Call: (Self) => _CRB_Transport(Request, [], true)})
	try Settled := _RGQ_Start(Dir, 0)[2]
	finally Target.DeleteProp("Call")
	AssertEqual(200, Settled[1][1], "an unnamed transport is the default one")
	AssertEqual("", Settled[1][3])
}
Test("layout registry request: no transport means the default one", () => _CRB_WithDir(_RGQ_DefaultTransport))

_RGQ_Undispatched(Dir) {
	Transport := Map("request", () => _CRB_Request(), "resolve_proxy", (Urls, Callback) => 0,
		"schedule", (Fn, Delay) => 0)
	Started := _RGQ_Start(Dir, Transport), Job := Started[1]
	AssertEqual(0, Job.Request, "a job waiting for its proxy holds no request")
	AssertEqual(0, Started[2].Length)
	_LayoutRegistrySettle(Job, 0, "", "abandoned")
	AssertFalse(FileExist(Dir . "x.download"))
}
Test("layout registry request: a job holds no request before dispatch", () => _CRB_WithDir(_RGQ_Undispatched))

_RGQ_LateDispatch() {
	Built := 0
	Factory() {
		Built += 1
		return _CRB_Request()
	}
	_LayoutRegistrySend({Settled: true, Request: 0, Transport: Map("request", Factory)})
	AssertEqual(0, Built, "a settled job dispatches nothing")
}
Test("layout registry request: a late proxy answer builds no request", _RGQ_LateDispatch)





; ===================================
; ===================================
; ======= 3/ Running requests =======
; ===================================
; ===================================

_RGQ_Routing(Dir) {
	Request := _CRB_Request(), Request.Ready := false, Waits := []
	Request.DefineProp("SetManagedRouting", {Call: (Self, Owner, IsCurrent) => (Self.Owner := Owner,
		Self.IsCurrent := IsCurrent)})
	Request.DefineProp("WaitForResponse", {Call: (Self, Seconds) => (Waits.Push(Seconds), Self.Ready)})
	Queue := [], Started := _RGQ_Start(Dir, _CRB_Transport(Request, Queue, true)), Job := Started[1]
	AssertEqual(0, Request.Owner, "no routing owner")
	AssertTrue(Request.IsCurrent.Call())
	Job.Request := {}
	AssertFalse(Request.IsCurrent.Call(), "a replaced request is no longer current")
	Job.Request := Request
	Request.Ready := true
	Queue.RemoveAt(1)[1].Call()
	AssertEqual(2, Waits.Length)
	for Seconds in Waits
		AssertEqual(0, Seconds, "the keyboard thread never waits")
}
Test("layout registry request: a live request is current and never awaited", () => _CRB_WithDir(_RGQ_Routing))

_RGQ_StatusFailure(Dir) {
	Request := _CRB_Request()
	Broken(Self) {
		throw Error("expected status failure")
	}
	Request.DefineProp("Status", {Get: Broken})
	_RGQ_AssertUnanswered(_RGQ_Start(Dir, _CRB_Transport(Request, []))[2],
		"cannot download https://r/x: expected status failure")
	AssertEqual(1, Request.Aborts)
}
Test("layout registry request: a response that cannot be read is told", () => _CRB_WithDir(_RGQ_StatusFailure))

_RGQ_Messages(Dir) {
	Silent := _CRB_Request(), Silent.Status := 0
	_RGQ_AssertUnanswered(_RGQ_Start(Dir, _CRB_Transport(Silent, []))[2],
		"no HTTP response for https://r/x (network, proxy or timeout)")
	Died := _CRB_Request(), Died.WaitError := "child died"
	_RGQ_AssertUnanswered(_RGQ_Start(Dir, _CRB_Transport(Died, []))[2],
		"download of https://r/x failed: child died")
	Slow := _CRB_Request(), Slow.Ready := false, Queue := []
	Settled := _RGQ_Start(Dir, _CRB_Transport(Slow, Queue))[2]
	; A thousand milliseconds are ten polls, then the grace: well under a hundred.
	while Queue.Length && A_Index < 100
		Queue.RemoveAt(1)[1].Call()
	_RGQ_AssertUnanswered(Settled, "download of https://r/x did not finish in time")
	Unscheduled := _CRB_Request(), Unscheduled.Ready := false
	NoTimer(Fn, Delay) {
		throw Error("expected timer failure")
	}
	Transport := _CRB_Transport(Unscheduled, [])
	Transport["schedule"] := NoTimer
	_RGQ_AssertUnanswered(_RGQ_Start(Dir, Transport)[2],
		"cannot schedule a poll for https://r/x: expected timer failure")
}
Test("layout registry request: each failure names the address and its cause", () => _CRB_WithDir(_RGQ_Messages))





; ===========================
; ===========================
; ======= 4/ Stopping =======
; ===========================
; ===========================

; Starts a request that stays pending, then hands Body its job, queue and rows.
_RGQ_WithPending(Dir, Body) {
	Request := _CRB_Request(), Request.Ready := false, Queue := []
	Started := _RGQ_Start(Dir, _CRB_Transport(Request, Queue))
	Queue.Length := 0
	Body.Call(Started[1], Request, Queue, Started[2])
}

_RGQ_FirstFailure(Job, Request, Queue, Settled) {
	Request.AbortAnswer := 0
	_LayoutRegistryRetire(Job, Request, "first failure")
	Request.AbortAnswer := 1
	_LayoutRegistryRetire(Job, Request, "second failure")
	_RGQ_AssertUnanswered(Settled, "first failure")
	Aborts := Request.Aborts
	_LayoutRegistryRetire(Job, Request, "after the end")
	AssertEqual(Aborts, Request.Aborts, "a settled job stops nothing")
	_LayoutRegistrySettle(Job, 200, "", "")
	AssertEqual(1, Settled.Length, "and never settles twice")
}
Test("layout registry request: the first failure is told once",
	() => _CRB_WithDir((Dir) => _RGQ_WithPending(Dir, _RGQ_FirstFailure)))

_RGQ_ThrowingAbort(Job, Request, Queue, Settled) {
	Broken(Self) {
		throw Error("expected abort failure")
	}
	Request.DefineProp("Abort", {Call: Broken})
	_LayoutRegistryRetire(Job, Request, "stopped")
	AssertEqual(0, Settled.Length, "an abort that failed proves nothing")
	AssertEqual(1, Queue.Length, "and is retried")
	Request.DefineProp("Abort", {Call: (Self) => 1})
	Queue.RemoveAt(1)[1].Call()
	_RGQ_AssertUnanswered(Settled, "stopped")
}
Test("layout registry request: a failed abort is retried",
	() => _CRB_WithDir((Dir) => _RGQ_WithPending(Dir, _RGQ_ThrowingAbort)))

_RGQ_SettledWhileAborting(Job, Request, Queue, Settled) {
	Finishes(Self) {
		_LayoutRegistrySettle(Job, 200, "tag", "")
		return 0
	}
	Request.DefineProp("Abort", {Call: Finishes})
	_LayoutRegistryRetire(Job, Request, "stopped")
	AssertEqual(1, Settled.Length)
	AssertEqual(200, Settled[1][1])
	AssertEqual(0, Queue.Length, "a job settled during its abort schedules nothing")
}
Test("layout registry request: a completion during the abort ends the job",
	() => _CRB_WithDir((Dir) => _RGQ_WithPending(Dir, _RGQ_SettledWhileAborting)))





; =================================
; =================================
; ======= 5/ Network report =======
; =================================
; =================================

_RGQ_NetworkKind() {
	AssertEqual("", LayoutRegistry_NetworkKind(0, () => true))
	Owner := {UnansweredRequest: {}}
	From := ManagedNetworkFailureWindows_FromTransport, Kind := ManagedNetworkFailureWindows_Kind
	From.DefineProp("Call", {Call: (Self, Request, IsCurrent) => "report"})
	Kind.DefineProp("Call", {Call: (Self, Report) => Report == "report" ? "offline" : "error"})
	try {
		AssertEqual("offline", LayoutRegistry_NetworkKind(Owner, () => true))
		AssertEqual(0, Owner.UnansweredRequest, "the receipt is read once")
		AssertEqual("", LayoutRegistry_NetworkKind(Owner, () => true))
	} finally {
		From.DeleteProp("Call")
		Kind.DeleteProp("Call")
	}
}
Test("layout registry request: an unanswered receipt is classified once", _RGQ_NetworkKind)
