; tests/unit/ai/ui_mutation/test_api2_verdict.ahk

; ==============================================================================
; MODULE: API Entry Probe Verdict Tests
; DESCRIPTION:
; What a finished API entry probe shows and logs: where the verdict goes, its
; exact text for a reply, a refusal and a network failure, which completions are
; still allowed to speak, and which failures open the managed failure page.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ Surface and verdict text =======
; ===========================================
; ===========================================

_AP2V_SurfaceUsesTheSeam() {
	AP2_Run(Body)
	Body(World) {
		AssertEqual(true, _LLM_Menu_ApiTestSurface("Title", "Body", "Iconx", false, World.Notify))
		AssertEqual(1, World.Notices.Length, "the seam hears the verdict once")
		AssertEqual(false, World.Notices[1][1], "with its outcome")
		AP2_AssertMap(Map("title", "Title", "body", "Body"), World.Notices[1][2], "with its text")
		AssertEqual(true, _LLM_Menu_ApiTestSurface("Title", "Body", "Iconi", true, World.Notify))
		AssertEqual(true, World.Notices[2][1], "a success is told as one")
		AssertEqual(true, _LLM_Menu_ApiTestSurface("Title", "Body", "Iconx", false, Refuse),
			"a throwing seam still counts as told")
		AssertEqual(0, World.Boxes.Length, "a seam replaces the message box")
	}
	Refuse(*) {
		throw Error("seam refused")
	}
}
Test("api2 verdict: a seam receives the outcome and text instead of a message box", _AP2V_SurfaceUsesTheSeam)

_AP2V_SurfaceShowsABox() {
	AP2_Run(Body)
	Body(World) {
		AssertEqual(true, _LLM_Menu_ApiTestSurface("Title", "Body", "Icon!", false))
		AssertEqual(1, World.Boxes.Length, "one message box")
		AP2_AssertList(["Body", WindowTitle("Title"), "Icon!"], World.Boxes[1], "text, title and icon")
		TestMsgBoxResponder(Refuse)
		AssertEqual(true, _LLM_Menu_ApiTestSurface("Title", "Body", "Icon!", false),
			"a refused message box does not break the caller")
	}
	Refuse(*) {
		throw Error("box refused")
	}
}
Test("api2 verdict: without a seam the verdict is a message box", _AP2V_SurfaceShowsABox)

_AP2V_ReplyExcerpt() {
	AP2_Run(Body)
	Body(World) {
		Full := ""
		Loop 121
			Full .= Chr(97 + Mod(A_Index, 26))
		for Length in [1, 119, 120, 121] {
			Reply := SubStr(Full, 1, Length)
			Shown := Length == 121 ? SubStr(Full, 1, 120) . "..." : Reply
			AP2_AssertMap(Map("ok", true, "title", t("menu.llm.api_test_ok_title"),
				"body", Format(t("menu.llm.api_test_ok_body"), "Prod", 42, Shown)),
				_LLM_Menu_ApiTestTip(true, "Prod", 42, Reply), "a reply of " . Length . " characters")
		}
	}
}
Test("api2 verdict: a reply is quoted whole up to 120 characters, then cut", _AP2V_ReplyExcerpt)

_AP2V_NoReplyIsAFailure() {
	AP2_Run(Body)
	Body(World) {
		Expected := Map("ok", false, "title", t("menu.llm.api_unreachable_title"),
			"body", StrReplace(t("menu.llm.api_unreachable_body"), "%s", "Prod"))
		for Sample in [[false, "reply"], [true, ""], [true, 5], [false, ""]]
			AP2_AssertMap(Expected, _LLM_Menu_ApiTestTip(Sample[1], "Prod", 42, Sample[2]), "case " . A_Index)
	}
}
Test("api2 verdict: only a successful request with a text reply succeeds", _AP2V_NoReplyIsAFailure)

_AP2V_FailureLines() {
	AP2_RunWithNetworkPolicy(Body)
	Body(World) {
		First := StrReplace(t("menu.llm.api_unreachable_body"), "%s", "Prod")
		Network := "`n" . t("network.failure.certificate")
		Token := "`n" . t("menu.llm.api_token_exchange_failed")
		Certificate := AP2_Report("certificate", "error")
		for Sample in [
			[Map(), ""],
			["", ""],
			[Map("network_report", Certificate), Network],
			[Map("network_report", Map("cause", "invented", "message_key", "x", "kind", "error")), ""],
			[Map("reason", "token_exchange"), Token],
			[Map("reason", "TOKEN_EXCHANGE"), ""],
			[Map("status", 402, "message", "Pay"), "`n[402] Pay"],
			[Map("network_report", Certificate, "reason", "token_exchange", "status", 402, "message", "Pay"),
				Network . Token . "`n[402] Pay"]
		]
			AssertEqual(First . Sample[2], _LLM_Menu_ApiTestTip(false, "Prod", 42, "", Sample[1])["body"],
				"failure " . A_Index)
	}
}
Test("api2 verdict: a failure adds its network, key exchange and server lines in order", _AP2V_FailureLines)

_AP2V_ServerLine() {
	for Sample in [
		["", ""],
		["text", ""],
		[Map(), ""],
		[Map("status", 402), ""],
		[Map("status", 402, "message", " `t "), ""],
		[Map("status", 402, "message", 7), ""],
		[Map("message", " Quota "), "Quota"],
		[Map("status", 402, "message", " Quota "), "[402] Quota"],
		[Map("status", 402.0, "message", "Quota"), "[402] Quota"],
		[Map("status", 1, "message", "Quota"), "[1] Quota"],
		[Map("status", 0, "message", "Quota"), "Quota"],
		[Map("status", -1, "message", "Quota"), "Quota"],
		[Map("status", "402", "message", "Quota"), "Quota"]
	]
		AssertEqual(Sample[2], _LLM_Menu_ApiTestServerLine(Sample[1]), "case " . A_Index)
}
Test("api2 verdict: the server line needs a message and shows a positive status", _AP2V_ServerLine)

_AP2V_OfflineReport() {
	AP2_RunWithNetworkPolicy(Body)
	Body(World) {
		AssertTrue(_LLM_Menu_ApiTestOffline(Map("network_report", AP2_Report("offline", "offline"))),
			"a missing network is offline")
		AssertFalse(_LLM_Menu_ApiTestOffline(Map("network_report", AP2_Report("certificate", "error"))),
			"a bad certificate is a fault")
		AssertFalse(_LLM_Menu_ApiTestOffline(Map("network_report", AP2_Report("timeout", "unavailable"))),
			"a timeout is a fault")
		AssertFalse(_LLM_Menu_ApiTestOffline(Map()), "no report proves nothing")
		AssertFalse(_LLM_Menu_ApiTestOffline(""), "no information proves nothing")
	}
}
Test("api2 verdict: only a report of the offline kind reads as offline", _AP2V_OfflineReport)





; ==============================
; ==============================
; ======= 2/ Completions =======
; ==============================
; ==============================

; Records the managed failure pages asked for, without opening one.
_AP2V_RecordPages(World) {
	Pages := []
	World.Stub(_LLM_Menu_ShowApiManagedFailure, (Args*) => Pages.Push(Args))
	return Pages
}

_AP2V_Done(World, Owner, Ok := true, Text := "Reply", Info := "", NotifyFn := unset) {
	return _LLM_Menu_OnApiTestDone(Ok, Text, "prod", "Prod", 1000, Owner,
		IsSet(NotifyFn) ? NotifyFn : World.Notify, Info, 1250)
}

_AP2V_SuccessCompletes() {
	AP2_Run(Body)
	Body(World) {
		Pages := _AP2V_RecordPages(World)
		Owner := _LAT_TestOwner()
		AssertEqual(true, _AP2V_Done(World, Owner))
		AssertFalse(LLM_AuxIsCurrent(Owner), "the finished request is retired")
		AssertEqual(1, World.Notices.Length)
		AssertEqual(true, World.Notices[1][1])
		AP2_AssertMap(Map("title", t("menu.llm.api_test_ok_title"),
			"body", Format(t("menu.llm.api_test_ok_body"), "Prod", 250, "Reply")), World.Notices[1][2], "the verdict")
		AP2_AssertList(["INFO API test for 'Prod' succeeded in 250 ms (5 reply chars)."], World.Lines, "the log")
		AssertEqual(true, _AP2V_Done(World, _LAT_TestOwner(), , , , 0))
		AssertEqual("Iconi", World.Boxes[1][3], "a success is an information box")
		AssertEqual(0, Pages.Length, "a success opens no failure page")
	}
}
Test("api2 completion: a reply is shown, logged and retires its request", _AP2V_SuccessCompletes)

_AP2V_FaultCompletes() {
	AP2_Run(Body)
	Body(World) {
		Pages := _AP2V_RecordPages(World)
		Prefix := "ERROR API test for 'Prod' failed after 250 ms — check the token, URL and model."
		Info := Map("status", 402, "message", "Pay")
		Owner := _LAT_TestOwner()
		AssertEqual(true, _AP2V_Done(World, Owner, false, "", Info))
		AssertEqual(false, World.Notices[1][1])
		AssertEqual(t("menu.llm.api_unreachable_title"), World.Notices[1][2]["title"])
		AssertEqual(1, Pages.Length, "a fault asks for the managed failure page")
		AssertEqual(Owner, Pages[1][1], "for its own request")
		AssertEqual(Info, Pages[1][2], "with its failure")
		AssertEqual(World.Notify, Pages[1][3], "and its seam")
		AssertEqual(true, _AP2V_Done(World, _LAT_TestOwner(), false, "", "", 0))
		AssertEqual("Icon!", World.Boxes[1][3], "a fault is a warning box")
		AP2_AssertList([Prefix . " Server said: [402] Pay", Prefix], World.Lines, "the log quotes the server once")
	}
}
Test("api2 completion: a fault warns, logs the server's words and asks for the failure page", _AP2V_FaultCompletes)

_AP2V_OfflineCompletes() {
	AP2_RunWithNetworkPolicy(Body)
	Body(World) {
		Pages := _AP2V_RecordPages(World)
		Info := Map("network_report", AP2_Report("offline", "offline"))
		AssertEqual(true, _AP2V_Done(World, _LAT_TestOwner(), false, "", Info, 0))
		AssertEqual("Iconi", World.Boxes[1][3], "a missing network is an information box")
		AssertContains(World.Boxes[1][1], t("network.failure.offline"))
		AssertEqual(0, Pages.Length, "and opens no failure page")
		AP2_AssertList(["INFO API test for 'Prod' found no network after 250 ms (cause offline)."], World.Lines,
			"the log names the cause")
	}
}
Test("api2 completion: a missing network is calm in the box, the log and the page", _AP2V_OfflineCompletes)

; Nothing may be told for an entry that is absent, ambiguous or unreadable.
_AP2V_EntryMustBeUnique() {
	AP2_Run(Body)
	Body(World) {
		global _LLM_Menu
		for Name, State in Map(
			"no menu", 0,
			"no entry list", Map(),
			"an unreadable entry list", Map("api_entries", "prod"),
			"no such entry", Map("api_entries", [AP2_Entry("other")]),
			"another letter case", Map("api_entries", [AP2_Entry("PROD")]),
			"two such entries", Map("api_entries", [AP2_Entry(), AP2_Entry()])) {
			_LLM_Menu := State
			AssertEqual(false, _AP2V_Done(World, _LAT_TestOwner()), Name)
		}
		AssertEqual(0, World.Notices.Length + World.Lines.Length, "nothing is told")
		_LLM_Menu := Map("api_entries", [AP2_Entry("other"), AP2_Entry(), AP2_Entry("PROD")])
		AssertEqual(true, _AP2V_Done(World, _LAT_TestOwner()), "one such entry among others")
		AssertEqual(1, World.Notices.Length)
	}
}
Test("api2 completion: only one listed entry of that id may be told about", _AP2V_EntryMustBeUnique)

_AP2V_RetirementMustSucceed() {
	AP2_Run(Body)
	Body(World) {
		Owner := _LAT_TestOwner()
		World.Stub(LLM_AuxFinish, (*) => false)
		AssertEqual(false, _AP2V_Done(World, Owner), "a request that another completion retired")
		AssertEqual(0, World.Notices.Length + World.Lines.Length, "nothing is told")
	}
}
Test("api2 completion: a completion that cannot retire its request stays silent", _AP2V_RetirementMustSucceed)

_AP2V_PausedStaysSilent() {
	AP2_Run(Body)
	Body(World) {
		global _LLM_Menu_ApiTestProgress
		Owner := _LAT_TestOwner()
		_LLM_Menu_ApiTestProgress := Map("entry", "prod", "owner", Owner)
		Suspend(true)
		try Published := _AP2V_Done(World, Owner)
		finally Suspend(false)
		AssertEqual(false, Published)
		AssertEqual(0, World.Notices.Length + World.Lines.Length, "a paused driver tells nothing")
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count, "but its progress window is closed")
	}
}
Test("api2 completion: a paused driver closes the progress and tells nothing", _AP2V_PausedStaysSilent)

_AP2V_ProgressOwnership() {
	AP2_Run(Body)
	Body(World) {
		global _LLM_Menu_ApiTestProgress
		Owner := _LAT_TestOwner()
		_LLM_Menu_ApiTestProgress := Map("entry", "prod", "owner", Owner)
		AssertEqual(true, _AP2V_Done(World, Owner))
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count, "a completion closes its own progress")

		Stale := _LAT_TestOwner(), Newer := _LAT_TestOwner()
		_LLM_Menu_ApiTestProgress := Map("entry", "prod", "owner", Stale)
		AssertEqual(false, _AP2V_Done(World, Stale), "a superseded request")
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count, "still closes its own progress")

		Others := _LLM_Menu_ApiTestProgress := Map("entry", "prod", "owner", Newer)
		AssertEqual(false, _AP2V_Done(World, Stale))
		AssertEqual(Others, _LLM_Menu_ApiTestProgress, "but never a newer request's")

		for State in [0, Map(), Map("entry", "prod")] {
			_LLM_Menu_ApiTestProgress := State
			AssertEqual(true, _AP2V_Done(World, _LAT_TestOwner()), "a completion without its progress")
			AssertEqual(State, _LLM_Menu_ApiTestProgress, "leaves what is there")
		}
	}
}
Test("api2 completion: a completion closes only the progress it owns", _AP2V_ProgressOwnership)
