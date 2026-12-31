; tests/unit/diagnostics/ui/field_check/test_network_check_calls.ahk

; ==============================================================================
; MODULE: Network Check Call Tests
; DESCRIPTION:
; What the network check asks the two transports for, how it waits for their answers
; and what an incomplete answer counts as.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ The Run =======
; ==========================
; ==========================

_NCC_Partial() {
	Kinds := Map("settings", () => Map("kinds", "none"), "override_routes", () => true)
	AssertEqual("skip:no_pac", _NCE_Step(_NCE_Run(Kinds), "pac_download"), "no address, whatever decides the route")
	Route := (Answer) => _NCE_Step(_NCE_Run(Map("route", (Url, Callback) => (Callback.Call(Answer), true))), "route_lookup")
	AssertEqual("fail:native_refused", Route(Map()))
	AssertEqual("pass:selected_direct", Route(Map("ok", true, "source", "override")))
	Request := (Answer) => _NCE_Run(Map("request", (Url, Callback) => Callback.Call(Answer)))
	AssertEqual("fail:failed", _NCE_Step(Request(Map()), "transfer"))
	Bare := Request(Map("ok", true))
	AssertEqual("pass:http_0", _NCE_Step(Bare, "transfer"))
	AssertEqual("skip:get_only", _NCE_Step(Bare, "digest"), "a request proves no digest")
}
Test("network calls: an answer that lacks a field (network-calls-partial)", _NCC_Partial)

_NCC_Second() {
	Run := NetworkCheckRun((*) => 0, Map("request", (*) => 0))
	_NetworkCheck_OnRoute(Run, "u", Map("ok", true))
	_NetworkCheck_OnRoute(Run, "u", Map("ok", false))
	AssertEqual(1, Run.Report["steps"].Length, "a second answer is passed over")
}
Test("network calls: a route is answered once (network-calls-second)", _NCC_Second)

_NCC_Shipped() {
	Asked := []
	_LXO_With(SystemProxy_ResolveCurlAsync, (Self, Args*) => Asked.Push(_CWL_Join(Args)),
		() => _NetworkCheck_DefaultDeps()["route"].Call("u", "c"))
	AssertEqual("u|c|", Asked[1])
	Deps := Map("settings", _NCE_Raise, "feed_url", () => "", "override_routes", _NCE_Raise)
	Finished := []
	_LXO_With(_NetworkCheck_DefaultDeps, (*) => Deps, () => AssertTrue(NetworkCheck_Run((Report) => Finished.Push(Report))))
	AssertEqual("fail:unreadable", _NCE_Step(Finished[1], "proxy_settings"), "the shipped collaborators when none is given")
	AssertContains(_ENR_Logged(), "[NetworkCheck] Network check started…")
	Deps := Map("settings", () => Map("pac_url", "u", "kinds", "pac"), "override_routes", _NCE_Raise)
	_NCE_Run(Deps)
	AssertContains(_ENR_Logged(), "Network check raised: private ")
}
Test("network calls: the shipped collaborators and what the run logs (network-calls-shipped)",
	_LEX_Isolated.Bind(_NCC_Shipped))

_NCC_Command() {
	Asked := [], Boxes := []
	Command(Started) => _HCPW_WithStubs([[NetworkCheck_Run, (Args*) => (Asked.Push(Args[1]), Started)],
		[Ui_MsgBox, (Args*) => Boxes.Push(_CWL_Join(Args))]], NetworkCheck_Command)
	Command(true)
	AssertTrue(Asked[1] == NetworkCheck_ShowReport)
	AssertEqual(0, Boxes.Length)
	Command(false)
	AssertEqual(t("field_check.busy") . "|" . t("menu.debug.field_check_network") . "|Icon!|", Boxes[1])
}
Test("network calls: the menu row says when a check is running (network-calls-command)", _NCC_Command)





; ==========================
; ==========================
; ======= 2/ The PAC =======
; ==========================
; ==========================

_NCC_Pac(Size) {
	Bytes := Buffer(Size, 0x20)
	StrPut("FindProxyForURL", Bytes, 15, "UTF-8")
	return Bytes
}
_NCC_Judged() {
	Maximum := NetworkCheck_PacMaxBytes()
	AssertEqual("ok", NetworkCheck_JudgePac(200, _NCC_Pac(Maximum)), "the largest script")
	_LXO_With(FSReadStrict, _CWRU_Throw.Bind("gone"), () => AssertEqual(Maximum, NetworkCheck_PacMaxBytes(), "read once"))
	AssertEqual("error", NetworkCheck_JudgePac(200, _NCC_Pac(Maximum + 1)))
	AssertEqual("error", NetworkCheck_JudgePac(404, _NCC_Pac(20)))
	AssertEqual("error", NetworkCheck_JudgePac(200, ""))
	AssertEqual(true, !!_NetworkCheck_IsStrictUtf8(_NCC_Pac(20), 20))
	Got := []
	for Size in [Maximum, Maximum + 2]
		_NetworkCheck_PollPac(_NCP_Whr(true, 200, Size, []), 0, (Status, Bytes) => Got.Push(Bytes.Size), { Poll: 0 })
	AssertEqual(Maximum . "|" . (Maximum + 1) . "|", _CWL_Join(Got))
}
Test("network calls: a script as large as allowed (network-calls-judged)", _NCC_Judged)

; Returns once two more polls would have come, had one been set to repeat.
_NCC_Later() {
	Reached := []
	SetTimer(() => Reached.Push(1), -2 * NETWORK_CHECK_POLL_MS - 50)
	AssertTrue(_CRWT_WaitUntil(() => Reached.Length > 0))
}
_NCC_PacObject(Heard, Waits) {
	Whr := _NCP_Whr(true, 200, 3, Heard)
	for Name in ["SetProxy", "SetTimeouts", "Open", "Send"]
		Whr.DefineProp(Name, { Call: ((Kept, Self, Args*) => Heard.Push(Kept . " " . _CWL_Join(Args))).Bind(Name) })
	Whr.DefineProp("WaitForResponse", { Call: (Self, Ms) => (Heard.Push("wait " . Ms), Waits.Length ? Waits.RemoveAt(1) : true) })
	return Whr
}
_NCC_Fetch() {
	Heard := [], Got := []
	_NetworkCheck_FetchPac("http://p", (Status, Bytes) => Got.Push(Status), () => _NCC_PacObject(Heard, [false]))
	AssertEqual("SetProxy 1||SetTimeouts 5000|5000|15000|15000||Open GET|http://p|1||Send |", _CWL_Join(Heard))
	Started := A_TickCount
	AssertTrue(_CRWT_WaitUntil(() => Got.Length > 0))
	AssertTrue(A_TickCount - Started >= 150, "two waits of a tenth of a second")
	_NCC_Later()
	AssertEqual("200|", _CWL_Join(Got), "an answer is given once")
	AssertEqual("wait 0|wait 0|", Heard[5] . "|" . Heard[6] . "|")
	AssertEqual(6, Heard.Length)
	Got.Length := 0
	_NetworkCheck_FetchPac("http://p", (Status, Bytes) => Got.Push(Status), () => _NCC_PacObject(Heard, []))
	AssertTrue(_CRWT_WaitUntil(() => Got.Length > 0))
	_NCC_Later()
	AssertEqual("200|", _CWL_Join(Got), "so is one that was there at the first look")
	AssertEqual(100, NETWORK_CHECK_POLL_MS)
}
Test("network calls: the script is asked for directly and waited for (network-calls-pac)", _NCC_Fetch)

_NCC_Deadline() {
	Got := [], Broken := _NCP_Whr(false, 200, 3, [])
	Broken.DefineProp("WaitForResponse", { Call: _NCP_Raise })
	_NetworkCheck_PollPac(Broken, 0, (Status, Bytes) => Got.Push(Status), { Poll: 0 })
	AssertEqual("0|", _CWL_Join(Got), "a wait that raises is no answer")
	loop 40
		_NetworkCheck_PollPac(_NCP_Whr(false, 200, 3, []), A_TickCount, (Status, Bytes) => Got.Push(Status), { Poll: (*) => 0 })
	AssertEqual(41, Got.Length, "the deadline itself is too late")
}
Test("network calls: a script that never comes (network-calls-deadline)", _NCC_Deadline)





; ==============================
; ==============================
; ======= 3/ The Request =======
; ==============================
; ==============================

_NCC_Methods(Heard, Body) {
	Proto := CurlAsyncRequest.Prototype, Saved := Map()
	Note(Name, Self, Args*) {
		Heard.Push(Name . " " . _CWL_Join(Args.Length > 1 && IsObject(Args[2]) ? [Args[1]] : Args))
		if Name = "SetManagedRouting"
			Heard.Push("active " . Args[2].Call())
		if Name = "Send"
			Self.Completed := true
		return true
	}
	for Name in ["Open", "SetRequestHeader", "SetTimeouts", "SetManagedRouting", "SetDeadline", "Send"] {
		Saved[Name] := Proto.GetOwnPropDesc(Name)
		Proto.DefineProp(Name, { Call: Note.Bind(Name) })
	}
	try Body.Call()
	finally {
		for Name, Desc in Saved
			Proto.DefineProp(Name, Desc)
	}
}
_NCC_Request() {
	Heard := [], Got := [], Before := A_TickCount
	_NCC_Methods(Heard, () => _NetworkCheck_Request("https://f", (Result) => Got.Push(Result)))
	AssertEqual(0, Got.Length, "a request sent is waited for")
	Deadline := StrSplit(Heard[6], [" ", "|"])
	AssertTrue(Deadline[2] >= Before && Deadline[2] <= A_TickCount, "its time runs from the call")
	Heard[6] := Deadline[1] . " " . Deadline[3]
	AssertEqual("SetTimeouts 5000|5000|20000|20000||Open GET|https://f|1||SetRequestHeader Accept|application/atom+xml||"
		. "SetManagedRouting 0||active 1|SetDeadline 20000|Send ||", _CWL_Join(Heard))
	Started := A_TickCount
	AssertTrue(_CRWT_WaitUntil(() => Got.Length > 0))
	AssertTrue(A_TickCount - Started >= 60, "asked again after a tenth of a second")
	_NCC_Later()
	AssertEqual(1, Got.Length, "an answer is given once")
	AssertEqual("|", Got[1]["stage"] . "|" . Got[1]["tls_status"])
}
Test("network calls: the request goes through the managed transport (network-calls-request)", _NCC_Request)
