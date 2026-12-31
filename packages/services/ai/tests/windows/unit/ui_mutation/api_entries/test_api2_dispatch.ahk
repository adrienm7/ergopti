; tests/unit/ai/ui_mutation/test_api2_dispatch.ahk

; ==============================================================================
; MODULE: API Entry Probe Dispatch Tests
; DESCRIPTION:
; What testing an API entry sends, and when it refuses: which entry is probed,
; the exact request handed to the remote layer, the request it owns, and what is
; retired, closed and told when the probe is refused, replaced or fails to start.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body(World) with the progress window and both request functions replaced
; by recorders. The progress state is published as the real window publishes it.
_AP2D_Run(Body) {
	AP2_Run(Wired)
	Wired(World) {
		World.Stub(_LLM_Menu_ApiTestProgressShow, Show)
		World.Stub(LLM_RemoteGenerate_Async, ObjBindMethod(World, "Send"))
		World.Stub(LLM_RemoteDecisions_Async, ObjBindMethod(World, "Send"))
		World.Stub(LLM_RemoteCancelAsync, (Id) => World.Cancelled.Push(Id))
		World.Stub(NotifyPausedRefusal, (Args*) => World.Notices.Push(Args))
		Body.Call(World)
		Show(EntryId, Name, Owner) {
			global _LLM_Menu_ApiTestProgress
			World.Shown.Push([EntryId, Name, Owner])
			State := Map("entry", EntryId, "name", Name, "req_id", 0, "owner", Owner)
			_LLM_Menu_ApiTestProgress := State
			return World.OnShow ? World.OnShow.Call(State) : true
		}
	}
}

; Asserts that the probe refused before owning, showing or sending anything.
_AP2D_AssertUntouched(World, Name) {
	global _LLM_AuxOwners, _LLM_Menu_ApiFailureEpoch
	AssertEqual(0, World.Sent.Length, Name . " sends nothing")
	AssertEqual(0, World.Shown.Length, Name . " opens no progress")
	AssertEqual(0, _LLM_AuxOwners.Count, Name . " owns no request")
	AssertEqual(5, _LLM_Menu_ApiFailureEpoch, Name . " withdraws no earlier failure")
}





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

_AP2D_PausedRefuses() {
	_AP2D_Run(Body)
	Body(World) {
		Suspend(true)
		try Dispatched := _LLM_Menu_TestActiveApiEntry(World.Notify)
		finally Suspend(false)
		AssertEqual(false, Dispatched)
		AssertEqual(1, World.Notices.Length, "the pause is told once")
		AP2_AssertList(["The API entry test"], World.Notices[1], "naming what waits")
		AssertEqual(0, World.Boxes.Length + World.Lines.Length)
		_AP2D_AssertUntouched(World, "a paused probe")
	}
}
Test("api2 dispatch: a paused driver refuses the probe and says so", _AP2D_PausedRefuses)

; Each case changes the private world; every refusal must read the same through
; the seam and in the message box.
_AP2D_Refusals() {
	global LLM_REMOTE_TEST_REQUEST, LLM_REMOTE_DECISIONS_TEST
	NoEntry := ["menu.llm.api_no_entry", "WARNING API test refused: no active entry selected."]
	Unsafe := ["menu.llm.api_no_entry", "ERROR API test refused: active entry failed field validation."]
	NoSpec := ["menu.llm.api_providers_unavailable",
		"ERROR API test refused: shared test-request spec unavailable."]
	NoQuestions := ["menu.llm.api_providers_unavailable",
		"ERROR API test refused: shared decisions probe unavailable."]
	Cases := [
		["no selected entry", NoEntry, (*) => _LLM_Menu.Delete("api_entry_id")],
		["an empty selection beside an entry without id", NoEntry, EmptyIds],
		["no entry list", NoEntry, (*) => _LLM_Menu.Delete("api_entries")],
		["an unreadable entry list", NoEntry, (*) => _LLM_Menu["api_entries"] := Map("Id", "prod")],
		["another letter case", NoEntry, (*) => _LLM_Menu["api_entry_id"] := "PROD"],
		["a control character", Unsafe, (*) => _LLM_Menu["api_entries"][1]["Token"] := "a`nb"],
		["an unreadable request", NoSpec, (*) => LLM_REMOTE_TEST_REQUEST := ""],
		["an empty request", NoSpec, (*) => LLM_REMOTE_TEST_REQUEST := Map()],
		["unreadable questions", NoQuestions, NoDecisions.Bind("")],
		["empty questions", NoQuestions, NoDecisions.Bind(Map())]
	]
	for Sample in Cases
		_AP2D_Run(Refuse.Bind(Sample[1], Sample[2][1], Sample[2][2], Sample[3]))

	EmptyIds() {
		_LLM_Menu["api_entry_id"] := ""
		_LLM_Menu["api_entries"] := [AP2_Entry("")]
	}
	NoDecisions(Questions) {
		_LLM_Menu["api_entries"][1]["Provider"] := "typesafe"
		LLM_REMOTE_DECISIONS_TEST := Questions
	}
	Refuse(Name, BodyKey, Line, Arrange, World) {
		Arrange.Call()
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify), Name)
		AssertEqual(1, World.Notices.Length, Name . " is told once")
		AssertEqual(false, World.Notices[1][1], Name . " is no success")
		AP2_AssertMap(Map("title", t("menu.llm.api_dialog_title"), "body", t(BodyKey)), World.Notices[1][2], Name)
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(), Name)
		AssertEqual(1, World.Boxes.Length, Name . " is boxed once")
		AP2_AssertList([t(BodyKey), WindowTitle(t("menu.llm.api_dialog_title")), "Iconx"], World.Boxes[1], Name)
		AP2_AssertList([Line, Line], World.Lines, Name . " is logged")
		_AP2D_AssertUntouched(World, Name)
	}
}
Test("api2 dispatch: each refusal shows its reason, logs it and touches nothing", _AP2D_Refusals)

_AP2D_OwnerRefusal() {
	_AP2D_Run(Body)
	Body(World) {
		World.Stub(LLM_AuxBegin, Refuse)
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AP2_AssertList(["ERROR API test owner acquisition failed: no owner."], World.Lines, "the log")
		_AP2D_AssertUntouched(World, "a probe without owner")
		Expected := StrReplace(t("menu.llm.api_unreachable_body"), "%s", "openai/model-prod")
		AssertEqual(1, World.Notices.Length, "the user is told once")
		AssertEqual(false, World.Notices[1][1], "it is no success")
		AP2_AssertMap(Map("title", t("menu.llm.api_unreachable_title"), "body", Expected), World.Notices[1][2],
			"the verdict")
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry())
		AP2_AssertList([Expected, WindowTitle(t("menu.llm.api_unreachable_title")), "Icon!"], World.Boxes[1], "the box")
	}
	Refuse(*) {
		throw Error("no owner")
	}
}
Test("api2 dispatch: a probe that cannot own its request sends nothing and says so", _AP2D_OwnerRefusal)





; ===================================
; ===================================
; ======= 3/ The request sent =======
; ===================================
; ===================================

_AP2D_SendsTheSharedProbe() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_AuxOwners, _LLM_Menu_ApiTestProgress, _LLM_Menu_ApiFailureEpoch
		global LLM_REMOTE_KIND_API_TEST, LLM_API_TEST_TIMEOUT_MS
		Failure := {CurrentFn: 0}
		ManagedNetworkTerminalFailure.Owners["api_test"] := Failure
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify))

		AssertEqual(1, World.Sent.Length, "one request")
		Args := World.Sent[1]
		AssertEqual(11, Args.Length)
		AP2_AssertMap(AP2_Entry(), Args[1], "the entry sent")
		AP2_AssertList(["Probe prompt", "Probe text", 0.25], [Args[2], Args[3], Args[4]], "the shared request")
		AP2_AssertList(["", 17, LLM_REMOTE_KIND_API_TEST, LLM_API_TEST_TIMEOUT_MS],
			[Args[7], Args[8], Args[9], Args[10]], "no tail, the shared budget, the probe's kind and time limit")

		Owner := _LLM_AuxOwners["api_test:prod"]
		AP2_AssertMap(Map("backend", "api", "endpoint", "https://prod.invalid/v1", "identity", "prod"),
			Map("backend", Owner["backend"], "endpoint", Owner["endpoint"], "identity", Owner["identity"]),
			"the owned request")
		AssertEqual(6, _LLM_Menu_ApiFailureEpoch, "a probe opens a new failure epoch")
		AssertEqual(6, Owner["api_failure_epoch"], "which its request carries")
		AssertEqual(9, Owner["api_failure_authority"], "with the entries it was read from")
		Args[1]["Model"] := "changed by the sender"
		AP2_AssertMap(AP2_Entry(), Owner["api_failure_snapshot"], "and its own copy of the entry")
		AssertFalse(ManagedNetworkTerminalFailure.Owners.Has("api_test"), "the previous failure page is withdrawn")

		AP2_AssertList(["prod", "openai/model-prod"], [World.Shown[1][1], World.Shown[1][2]], "the progress shown")
		AssertEqual(Owner, World.Shown[1][3], "belongs to the request")
		AssertEqual(41, _LLM_Menu_ApiTestProgress["req_id"], "and can cancel it")
		AssertTrue(LLM_AuxIsCurrent(Owner), "the request stays owned while it runs")
		AssertEqual(true, Args[11].Call(), "the request is wanted")
		_LLM_Menu_ApiTestProgress := Map()
		AssertEqual(false, Args[11].Call(), "until its progress is closed")
		AssertEqual(0, World.Cancelled.Length + World.Notices.Length + World.Boxes.Length)
		AP2_AssertList(["INFO API test dispatched for 'openai/model-prod' (model model-prod)."], World.Lines, "the log")
	}
}
Test("api2 dispatch: a probe sends the shared request for the active entry", _AP2D_SendsTheSharedProbe)

_AP2D_ChoosesTheEntry() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu
		_LLM_Menu["api_entries"] := [AP2_Entry("PROD"), AP2_Entry("other"), AP2_Entry(),
			AP2_Entry("prod", Map("Model", "second"))]
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AssertEqual("model-prod", World.Sent[1][1]["Model"], "the first entry of the active id")
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify, "other"))
		AssertEqual("model-other", World.Sent[2][1]["Model"], "a named entry before the active one")
		_LLM_Menu.Delete("api_entry_id")
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify, "other"), "a named entry needs no active one")
	}
}
Test("api2 dispatch: a named entry is probed, else the active one", _AP2D_ChoosesTheEntry)

_AP2D_MissingFieldsAreEmpty() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu, LLM_REMOTE_DECISIONS_TEST
		_LLM_Menu["api_entries"] := [Map("Id", "prod")]
		LLM_REMOTE_DECISIONS_TEST := Map()
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify),
			"missing decisions questions refuse only a decisions provider")
		AP2_AssertMap(Map("Id", "prod", "Name", "", "Provider", "", "BaseUrl", "", "Token", "", "Model", ""),
			World.Sent[1][1], "absent fields are sent empty")
	}
}
Test("api2 dispatch: absent entry fields are sent empty", _AP2D_MissingFieldsAreEmpty)

_AP2D_Callbacks() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_AuxOwners
		Done := []
		World.Stub(_LLM_Menu_OnApiTestDone, (Args*) => Done.Push(Args))
		Before := A_TickCount
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify))
		After := A_TickCount
		Owner := _LLM_AuxOwners["api_test:prod"]
		Info := Map("status", 402)
		World.Sent[1][5].Call("Reply", Map())
		World.Sent[1][6].Call(Info)
		World.Sent[1][6].Call()
		AssertEqual(3, Done.Length)
		for Index, Expected in [[true, "Reply"], [false, ""], [false, ""]] {
			Args := Done[Index]
			AP2_AssertList([Expected[1], Expected[2], "prod", "openai/model-prod"],
				[Args[1], Args[2], Args[3], Args[4]], "completion " . Index)
			AssertTrue(Args[5] >= Before && Args[5] <= After, "completion " . Index . " is timed from the click")
			AssertEqual(Owner, Args[6], "completion " . Index . " carries its request")
			AssertEqual(World.Notify, Args[7], "completion " . Index . " carries the seam")
		}
		AssertEqual(7, Done[1].Length, "a reply carries no failure")
		AssertEqual(Info, Done[2][8], "a failure carries its reason")
		AssertEqual("", Done[3][8], "or none")
	}
}
Test("api2 dispatch: the reply and the failure reach the verdict with their request", _AP2D_Callbacks)

_AP2D_DecisionsProbe() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu, _LLM_Menu_ApiTestProgress, LLM_REMOTE_KIND_API_TEST, LLM_API_TEST_TIMEOUT_MS
		Done := []
		World.Stub(_LLM_Menu_OnApiTestDone, (Args*) => Done.Push(Args))
		_LLM_Menu["api_entries"] := [AP2_Entry("prod", Map("Provider", "typesafe"))]
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify))
		Args := World.Sent[1]
		AssertEqual(8, Args.Length, "a decisions request, not a chat")
		AP2_AssertList(["typesafe", "decisions", "https://prod.invalid/v1", "token-prod", "model-prod"],
			[Args[1]["Provider"], Args[1]["Format"], Args[1]["BaseUrl"], Args[1]["Token"], Args[1]["Model"]],
			"the resolved entry")
		AssertEqual("Probe state", Args[2])
		AssertEqual("noul", Args[3]["ok"]["type"], "the shared questions")
		AP2_AssertList([LLM_REMOTE_KIND_API_TEST, LLM_API_TEST_TIMEOUT_MS], [Args[6], Args[7]], "kind and time limit")
		AssertEqual(true, Args[8].Call(), "the request is wanted")
		AssertEqual(41, _LLM_Menu_ApiTestProgress["req_id"])
		Args[4].Call(Map("ok", 1))
		Args[4].Call(Map("ok", 2), Map())
		Args[5].Call("refused")
		AP2_AssertList(['{"ok":1}', '{"ok":2}', ""], [Done[1][2], Done[2][2], Done[3][2]], "answers become the reply")
		AP2_AssertList([true, true, false], [Done[1][1], Done[2][1], Done[3][1]], "their outcome")
		AssertEqual("refused", Done[3][8])
	}
}
Test("api2 dispatch: a decisions provider is asked the shared questions", _AP2D_DecisionsProbe)





; ========================================================
; ========================================================
; ======= 4/ Withdrawn, replaced and failed probes =======
; ========================================================
; ========================================================

_AP2D_ProgressRefused() {
	_AP2D_Run(Body)
	Body(World) {
		World.OnShow := (*) => false
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AssertFalse(LLM_AuxIsCurrent(World.Shown[1][3]), "the request is retired")
		AssertEqual(0, World.Sent.Length + World.Notices.Length + World.Lines.Length, "nothing is sent or told")
	}
}
Test("api2 dispatch: a probe whose progress did not open is retired", _AP2D_ProgressRefused)

; The progress or the request can be withdrawn between the window and the send.
_AP2D_WithdrawnBeforeSending() {
	_AP2D_Run(Cancelled), _AP2D_Run(ForeignProgress), _AP2D_Run(ReplacedProgress)
	Refuse(World, Name) {
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify), Name)
		AssertEqual(0, World.Sent.Length, Name . " sends nothing")
		AssertEqual(0, World.Notices.Length + World.Boxes.Length, Name . " is not a verdict")
		AssertFalse(LLM_AuxIsCurrent(World.Shown[1][3]), Name . " retires the request")
	}
	Cancelled(World) {
		global _LLM_Menu_ApiTestProgress
		World.OnShow := (State) => LLM_AuxFinish(State["owner"])
		Refuse(World, "a retired request")
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count, "a retired request closes its progress")
	}
	ForeignProgress(World) {
		global _LLM_Menu_ApiTestProgress
		Other := _LAT_TestOwner("other")
		World.OnShow := (State) => (State["owner"] := Other, true)
		Refuse(World, "another request's progress")
		AssertEqual(Other, _LLM_Menu_ApiTestProgress["owner"], "another request keeps its progress")
		AssertTrue(LLM_AuxIsCurrent(Other), "and stays owned")
	}
	ReplacedProgress(World) {
		global _LLM_Menu_ApiTestProgress
		Newer := Map("entry", "newer")
		World.Unstub(LoggerInfo)
		World.Stub(LoggerInfo, (*) => _LLM_Menu_ApiTestProgress := Newer)
		Refuse(World, "a replaced progress")
		AssertEqual(Newer, _LLM_Menu_ApiTestProgress, "the newer progress stays")
	}
}
Test("api2 dispatch: a probe withdrawn before sending sends nothing", _AP2D_WithdrawnBeforeSending)

; A newer probe can open while the request is being sent: the older request is
; canceled when it has an id, and the newer progress never takes that id.
_AP2D_ReplacedWhileSending() {
	for Sample in [[1, true], [41, true], [0, false], [-5, false], ["none", false]]
		_AP2D_Run(Body.Bind(Sample[1], Sample[2]))
	_AP2D_Run(CancelFails)
	Body(RequestId, Cancels, World) {
		global _LLM_Menu_ApiTestProgress
		Newer := Map("entry", "newer")
		World.RequestId := RequestId
		World.OnSend := (*) => _LLM_Menu_ApiTestProgress := Newer
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify), "request " . RequestId)
		AP2_AssertList(Cancels ? [RequestId] : [], World.Cancelled, "canceled for request " . RequestId)
		AssertEqual(Newer, _LLM_Menu_ApiTestProgress, "the newer progress stays")
		AssertFalse(Newer.Has("req_id"), "without the older request's id")
		AssertEqual(0, World.Notices.Length)
	}
	CancelFails(World) {
		global _LLM_Menu_ApiTestProgress
		World.OnSend := (*) => _LLM_Menu_ApiTestProgress := Map()
		World.Unstub(LLM_RemoteCancelAsync)
		World.Stub(LLM_RemoteCancelAsync, _AP2D_Throw)
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AssertEqual(0, World.Notices.Length, "a refused cancellation is not a verdict on the entry")
		AssertEqual(1, World.Lines.Length, "nor a dispatch failure")
	}
}
Test("api2 dispatch: a probe replaced while sending is canceled by its id", _AP2D_ReplacedWhileSending)

_AP2D_Throw(*) {
	throw Error("transport refused")
}

_AP2D_SendFails() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu_ApiTestProgress
		World.OnSend := _AP2D_Throw
		Expected := StrReplace(t("menu.llm.api_unreachable_body"), "%s", "openai/model-prod")
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AssertFalse(LLM_AuxIsCurrent(World.Shown[1][3]), "the request is retired")
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count, "the progress is closed")
		AssertEqual(1, World.Notices.Length)
		AssertEqual(false, World.Notices[1][1])
		AP2_AssertMap(Map("title", t("menu.llm.api_unreachable_title"), "body", Expected), World.Notices[1][2],
			"the verdict")
		AssertEqual("ERROR API test dispatch failed: transport refused.", World.Lines[2])
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry())
		AP2_AssertList([Expected, WindowTitle(t("menu.llm.api_unreachable_title")), "Icon!"], World.Boxes[1], "the box")
	}
}
Test("api2 dispatch: a request that cannot start is told as a failure", _AP2D_SendFails)

_AP2D_SendFailsAfterReplacement() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu_ApiTestProgress
		Newer := Map("entry", "newer")
		World.OnSend := Replace
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AssertFalse(LLM_AuxIsCurrent(World.Shown[1][3]), "the request is retired")
		AssertEqual(Newer, _LLM_Menu_ApiTestProgress, "the newer progress stays")
		AssertEqual(0, World.Notices.Length, "a replaced probe has no verdict")
		AssertEqual(1, World.Lines.Length, "and logs no failure")
		Replace(*) {
			_LLM_Menu_ApiTestProgress := Newer
			_AP2D_Throw()
		}
	}
}
Test("api2 dispatch: a replaced probe that cannot start stays silent", _AP2D_SendFailsAfterReplacement)

_AP2D_UnresolvableDecisions() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu
		_LLM_Menu["api_entries"] := [AP2_Entry("prod", Map("Provider", "typesafe", "BaseUrl", "not an address"))]
		AssertEqual(false, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AssertEqual(0, World.Sent.Length, "an unusable entry sends nothing")
		AssertEqual(1, World.Notices.Length)
		AssertEqual("ERROR API test dispatch failed: the entry has no usable key, address or model.",
			World.Lines[World.Lines.Length])
	}
}
Test("api2 dispatch: a decisions entry that cannot be resolved is told as a failure", _AP2D_UnresolvableDecisions)

; A request that already finished while being sent leaves no progress behind.
_AP2D_FinishedWhileSending() {
	_AP2D_Run(Body)
	Body(World) {
		global _LLM_Menu_ApiTestProgress
		World.OnSend := (*) => LLM_AuxFinish(World.Shown[1][3])
		AssertEqual(true, _LLM_Menu_TestActiveApiEntry(World.Notify))
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count)
	}
}
Test("api2 dispatch: a request finished while sending leaves no progress", _AP2D_FinishedWhileSending)
