; tests/unit/core/network/refusals/test_exact_inputs_and_refused_child.ahk

; ==============================================================================
; MODULE: Exact Inputs And A Refused Child
; DESCRIPTION:
; What the network modules read stays the same whatever the script reads files as,
; only the exact kind of value asked for is admitted, and a child that does not
; start is reported once, to the owner its request still had. The worlds are those
; of the exchange, failure and information tests: no process, no host.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ A refused child =======
; ==================================
; ==================================

_ExactIn_RefusedChild(Worker) {
	Asked := 0, Worker.StartResult := false
	Request := _ReqEx_New(Worker)
	Request.SetManagedRouting(0, (*) => (Asked += 1, true))
	AssertEqual(0, Request.Send(), "the child did not start")
	Whole := Asked
	AssertTrue(Request.NativeDispatchRefused, "a request still wanted says that this machine refused it")

	; The owner lets the request go just as its child is refused, then would take it again.
	Asked := 0, Worker.Terminations := 0
	Request := _ReqEx_New(Worker)
	Request.SetManagedRouting(0, (*) => (Asked += 1, Asked != Whole))
	AssertEqual(0, Request.Send())
	AssertEqual(Whole, Asked, "the owner is asked nothing about a request that is over")
	AssertFalse(Request.HasOwnProp("NativeDispatchRefused"), "a request already let go was refused by nobody")
	AssertTrue(Request.Aborted && Request.Completed)
	AssertEqual(1, Worker.Terminations, "its child is ended once")
}
Test("exact inputs: a child that does not start is reported to its owner only (network-exact-inputs)", () => _ReqEx_In(_ExactIn_RefusedChild))

_ExactIn_LoneStatus(*) {
	Lone(Worker) {
		Receipt := StrReplace(_ReqEx_Receipt(200), '{"stage":"done"}', "{}")
		Http := _ReqEx_Finish(Worker, 0, Receipt, , , "HTTP/1.1 001 Odd`r`n`r`n")
		AssertEqual(1, Http.Status, "the lowest status a server can write")
		Answer := ManagedNetworkFailureWindows_FromTransport(Http, _FailHost_Live)
		AssertTrue(Answer is Integer && Answer == 0, "a server that answered is no network failure")
	}
	_ReqEx_In(Lone)
}
Test("exact inputs: any status is an answer of the server (network-exact-inputs)", () => _FailHost_In(_ExactIn_LoneStatus))





; ===============================
; ===============================
; ======= 2/ Exact inputs =======
; ===============================
; ===============================

; Runs Body while this thread reads files as UTF-16 unless it says otherwise.
_ExactIn_ReadingUtf16(Body) {
	Saved := A_FileEncoding
	FileEncoding("UTF-16")
	try Body.Call()
	finally FileEncoding(Saved)
}

_ExactIn_Encoding(Worker) {
	Request := _ReqEx_New(Worker), Request.Send("body")
	_ExactIn_ReadingUtf16(() => Worker.Admit(Request))
	AssertFalse(Request.Aborted, "the child's receipt is UTF-8 whatever the script reads by default")
	AssertTrue(Request.ManagedPayloadPublished)
	FileAppend("started 10:00:00.120`n", Worker.Folder . "progress.txt", "UTF-8-RAW")
	_ExactIn_ReadingUtf16(() => Request.Abort())
	AssertEqual("started 10:00:00.120", Request.ManagedSteps, "so are the steps it noted")
	Started := 0
	_FailHost_In((*) => _ExactIn_ReadingUtf16(() => Started := ManagedNetworkFailureWindows_Init()), false)
	AssertEqual(1, Started, "and so is the shared failure policy")
}
Test("exact inputs: a file is read as UTF-8 whatever the script's encoding (network-exact-inputs)", () => _ReqEx_In(_ExactIn_Encoding))

; Another shape than a report, which answers like one.
class _ExactInReport {
	__New(Report) {
		this.Report := Report
	}
	Get(Name, Default := "") => this.Report.Get(Name, Default)
}
_ExactIn_Kinds(*) {
	Report := ManagedNetworkFailureWindows_Classify(Map(), _FailHost_Live)
	AssertEqual(Report["message_key"], ManagedNetworkFailureWindows_MessageKey(Report), "a canonical report has its text")
	AssertEqual("", ManagedNetworkFailureWindows_MessageKey(_ExactInReport(Report)), "what only answers like one has none")
	for Value in [5, 0, 1.5] {
		Answer := ProxyOverride_Unseal(Value)
		AssertTrue(Answer == Value && Type(Answer) == Type(Value), "what is no envelope comes back unchanged: " . Value)
	}
}
Test("exact inputs: only the exact kind of value is admitted (network-exact-inputs)", () => _FailHost_In(_ExactIn_Kinds))

_ExactIn_NeverRead() {
	global NI_WLAN_CACHE_AT, NI_WLAN_CACHE_TTL_MS
	Marker := Map("status", "marker"), Saved := NI_WLAN_CACHE_TTL_MS
	Body() {
		global NI_WLAN_CACHE_AT := 0
		return _NI_QueryWlan() == Marker
	}
	; A computer just started: less time has passed than a reading is held.
	NI_WLAN_CACHE_TTL_MS := A_TickCount * 2
	try AssertFalse(_NetInfo_With(Marker, Body), "a network never read is asked, however long a reading is held")
	finally NI_WLAN_CACHE_TTL_MS := Saved
}
Test("exact inputs: the first reading asks Windows (network-exact-inputs)", _ExactIn_NeverRead)
