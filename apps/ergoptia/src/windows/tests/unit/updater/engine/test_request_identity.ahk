; tests/unit/updater/engine/test_request_identity.ahk

; ==============================================================================
; MODULE: Update Request Identity Tests
; DESCRIPTION:
; What a check carries from its birth to its answer, and when that answer may
; still reach the user: a pause, a stopped schedule or another channel in between
; drops an automatic check, never one the user asked for.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk

_UpdReq_Manual(Suspended := false) => _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, Suspended)
_UpdReq_Automatic(Suspended := false) => _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, Suspended)





; ============================
; ============================
; ======= 1/ Its birth =======
; ============================
; ============================

_UpdReq_Birth() {
	global _UpdaterPauseGeneration, _UpdaterBackgroundGeneration, _UpdaterChannelEpoch, UPDATER_CHANNEL
	_UpdaterPauseGeneration := 3, _UpdaterBackgroundGeneration := 4, _UpdaterChannelEpoch := 5, UPDATER_CHANNEL := "dev"
	Request := _Updater_NewRequestContext("manual")
	AssertEqual("manual", Request.Origin)
	AssertEqual(1, Request.RequestId, "the first request of this start")
	AssertEqual(2, _UpdReq_Automatic().RequestId)
	AssertEqual(3, Request.Generation)
	AssertEqual(4, Request.BackgroundGeneration)
	AssertEqual(5, Request.ChannelEpoch)
	AssertEqual("dev", Request.Channel)
	AssertEqual("main", _Updater_NewRequestContext("background", , "main").Channel)
	AssertEqual(0, Request.BornSuspended)
	AssertEqual(1, _UpdReq_Manual(5).BornSuspended, "born paused is yes or no")
	AssertEqual(0, Request.PauseTerminalState.Claimed)
	Suspend(1)
	AssertEqual(1, _Updater_NewRequestContext("manual").BornSuspended, "the pause of the moment is remembered")
	Suspend(0)
	Refusal := ""
	Refused() {
		try _Updater_NewRequestContext("other")
		catch ValueError as Err
			Refusal := Err.Message
	}
	AssertEqual("[ERROR] [Updater] Invalid async request origin 'other'.`n", UpdaterLog_Of(Refused))
	AssertEqual("Invalid updater request origin: other", Refusal)
	Lost() {
		throw Error("the page is gone")
	}
	Envelope := 0
	Log := UpdaterLog_Of(() => Envelope := _Updater_ReadManualBridgeMessage(Lost))
	AssertEqual("[ERROR] [Updater] Could not read changelog bridge message: the page is gone.`n", Log)
	AssertEqual("", Envelope.Message)
	AssertFalse(Envelope.Ok)
	AssertTrue(_Updater_ReadManualBridgeMessage(() => "x").Ok)
	AssertEqual("manual", _Updater_ReadManualBridgeMessage(() => "x").Request.Origin)
}
Test("Request identity: a request remembers the state it was born in (request-identity)",
	() => UpdaterRequests_Fresh(_UpdReq_Birth))

; Each field of a request, missing or with a value no request can have.
_UpdReq_Fields() {
	AssertTrue(_Updater_RequestContextValid(_UpdReq_Manual()))
	AssertTrue(_Updater_RequestContextValid(_UpdReq_Automatic(true)))
	Wrong := Map("RequestId", [0, "1", -1], "PauseTerminalState", [0, {}, {Claimed: "0"}, {Claimed: 2}, {Claimed: -1}],
		"Origin", ["other", "", {}], "BornSuspended", ["0", 2, -1], "Generation", [-1, "0"],
		"BackgroundGeneration", [-1, "0"], "Channel", ["beta", "", 7], "ChannelEpoch", [0, "1", -1])
	for Name, Values in Wrong {
		Request := _UpdReq_Manual()
		for Value in Values {
			Request.%Name% := Value
			AssertFalse(_Updater_RequestContextValid(Request), "wrong " . Name . ", case " . A_Index)
		}
		Request.DeleteProp(Name)
		AssertFalse(_Updater_RequestContextValid(Request), "without " . Name)
	}
	for Name, Value in Map("Generation", 0, "BackgroundGeneration", 0, "PauseTerminalState", {Claimed: 1}, "RequestId", 1,
		"ChannelEpoch", 1) {
		Request := _UpdReq_Manual()
		Request.%Name% := Value
		AssertTrue(_Updater_RequestContextValid(Request), "the first " . Name . " is a value")
	}
	for Value in [0, "", {}, Map()]
		AssertFalse(_Updater_RequestContextValid(Value))
}
Test("Request identity: a request with one missing or wrong field is none (request-identity)",
	() => UpdaterRequests_Fresh(_UpdReq_Fields))





; =============================
; =============================
; ======= 2/ Its answer =======
; =============================
; =============================

_UpdReq_Policy() {
	global _UpdaterPauseGeneration, _UpdaterBackgroundGeneration, _UpdaterChannelEpoch
	Manual := _UpdReq_Manual(), Automatic := _UpdReq_Automatic()
	AssertEqual("allow", _Updater_RequestPolicy(Automatic))
	AssertEqual("allow", _Updater_InstallRequestPolicy(Manual))
	Suspend(1)
	AssertEqual("drop", _Updater_RequestPolicy(Automatic), "a pause in force drops an automatic check")
	AssertEqual("allow", _Updater_RequestPolicy(Manual))
	AssertEqual("notify", _Updater_InstallRequestPolicy(Manual))
	AssertEqual("allow", _Updater_InstallRequestPolicy(Manual, false), "the caller's own reading wins")
	AssertEqual("allow", _Updater_RequestPolicy(Automatic, false))
	Suspend(0)
	_UpdaterBackgroundGeneration += 1
	AssertEqual("drop", _Updater_RequestPolicy(Automatic), "a stopped schedule drops its checks")
	AssertEqual("allow", _Updater_InstallRequestPolicy(Manual))
	Automatic := _UpdReq_Automatic()
	AssertEqual("allow", _Updater_InstallRequestPolicy(Automatic, false), "an automatic request keeps its own rule")
	_UpdaterPauseGeneration += 1
	AssertEqual("drop", _Updater_RequestPolicy(Automatic), "a pause since its birth drops it")
	AssertEqual("notify", _Updater_InstallRequestPolicy(Manual))
	AssertEqual("drop", _Updater_InstallRequestPolicy(_UpdReq_Manual(true), false))
	_UpdaterChannelEpoch += 1
	AssertEqual("drop", _Updater_RequestPolicy(Manual), "another channel drops every request")
	AssertEqual("drop", _Updater_InstallRequestPolicy(Manual))
}
Test("Request identity: an answer is allowed, dropped or told (request-identity)",
	() => UpdaterRequests_Fresh(_UpdReq_Policy))

_UpdReq_Publication() {
	global _UpdaterPauseGeneration, _UpdaterPendingManualPauseNoticeIds, _UpdaterPendingManualPauseNoticeCount
	Notices := UpdaterNotices()
	Allowed := "unset"
	Log(Request, Suspended := unset, Install := false) => UpdaterLog_Of(
		() => Allowed := _Updater_RequestMayPublish(Request, Suspended?, Notices, Install))
	AssertEqual("", Log(_UpdReq_Automatic()))
	AssertTrue(Allowed)
	AssertEqual("[ERROR] [Updater] Async completion discarded because request provenance is missing or malformed.`n", Log(0))
	AssertFalse(Allowed)
	AssertEqual("[DEBUG] [Updater] Update request from generation 1 discarded at a suspend boundary.`n",
		Log(_UpdReq_Automatic(), true))
	AssertFalse(Allowed)
	Suspend(1)
	Log(_UpdReq_Automatic(true))
	AssertFalse(Allowed, "the pause in force counts when nobody says otherwise")
	Suspend(0)
	Install := _UpdReq_Manual()
	Queued := "[WARNING] [Updater] Manual update request " . Install.RequestId
		. " from generation 1 cancelled at a later suspend boundary; visible terminal queued.`n"
	AssertEqual(Queued, Log(Install, true, true))
	AssertFalse(Allowed)
	AssertEqual(0, Notices.Seen.Length, "nothing is shown during the pause")
	AssertEqual(1, _UpdaterPendingManualPauseNoticeCount)
	AssertEqual(1, _UpdaterPendingManualPauseNoticeIds[Install.RequestId])
	AssertEqual("", Log(Install, true, true), "one request is told once")
	Second := _UpdReq_Manual()
	_UpdaterPauseGeneration += 1
	Text := Log(Second, false, true)
	AssertFalse(Allowed)
	AssertContains(Text, "[INFO] [Updater] Surfaced 2 manual update request(s) cancelled by suspend.`n")
	AssertEqual(2, Notices.Seen.Length, "after the pause both are told at once")
	AssertEqual("warning|" . t("updater.title_update") . "|" . t("script_control.paused"), Notices.Seen[1])
	AssertEqual("", Log(Second, true, true), "nor told again once it was shown")
	AssertEqual(0, _UpdaterPendingManualPauseNoticeCount)
	AssertEqual("", UpdaterLog_Of(() => _Updater_QueueManualPauseNotice(0)), "no request, no notice")
	AssertEqual(0, _UpdaterPendingManualPauseNoticeCount)
}
Test("Request identity: an answer that may not be shown leaves its trace (request-identity)",
	() => UpdaterRequests_Fresh(_UpdReq_Publication))





; ==================================
; ==================================
; ======= 3/ The new release =======
; ==================================
; ==================================

_UpdReq_Release() {
	global UPDATER_LATEST_RELEASE
	Published := "unset"
	Log(Request, Release, Suspended := unset) => UpdaterLog_Of(
		() => Published := _Updater_TryPublishRelease(Request, Release, Suspended?))
	New := {Tag: "v2.0.0"}
	AssertEqual("", Log(_UpdReq_Automatic(), New))
	AssertTrue(Published)
	AssertEqual(ObjPtr(New), ObjPtr(UPDATER_LATEST_RELEASE))
	AssertEqual("[ERROR] [Updater] Release publication refused malformed release data.`n", Log(_UpdReq_Manual(), {}))
	AssertFalse(Published)
	Other := {Tag: "v3.0.0"}
	AssertContains(Log(_UpdReq_Automatic(), Other, true), "discarded at a suspend boundary")
	AssertFalse(Published)
	Suspend(1)
	Log(_UpdReq_Automatic(), Other)
	AssertFalse(Published)
	Log(_UpdReq_Automatic(), Other, false)
	AssertTrue(Published, "the caller's own reading wins")
	Suspend(0)
	Log(0, New)
	AssertFalse(Published)
	AssertEqual(ObjPtr(Other), ObjPtr(UPDATER_LATEST_RELEASE), "a refused release changes nothing")
}
Test("Request identity: the menu's release comes from a live request (request-identity)",
	() => UpdaterRequests_Fresh(_UpdReq_Release))

_UpdReq_Announcement() {
	global UPDATER_LAST_NOTIFIED_TAG, _UpdaterPendingReleaseNotification, _UpdaterPauseGeneration
	Reserve(Request, Tag, Suspended := unset) => _Updater_TryReserveReleaseNotification(Request, Tag, Suspended?)
	Automatic := _UpdReq_Automatic()
	AssertEqual(0, Reserve(Automatic, ""), "a release without a name is not announced")
	UPDATER_LAST_NOTIFIED_TAG := "v1.0.0"
	AssertEqual("", UpdaterLog_Of(() => AssertEqual(0, Reserve(Automatic, ""))), "nor after another one")
	AssertEqual("", UpdaterLog_Of(() => AssertEqual(0, Reserve(0, "v2.0.0"))))
	AssertEqual(0, Reserve(_UpdReq_Manual(), "v2.0.0"), "the window already answers a manual check")
	AssertEqual(0, Reserve(Automatic, "v2.0.0", true))
	Log := UpdaterLog_Of(() => Reserve(Automatic, "v2.0.0", true))
	AssertContains(Log, "discarded at a suspend boundary")
	UPDATER_LAST_NOTIFIED_TAG := "2.0.0"
	AssertEqual("", UpdaterLog_Of(() => AssertEqual(0, Reserve(Automatic, "v2.0.0"))), "announced once already")
	First := Reserve(Automatic, "v3.0.0")
	AssertEqual("v3.0.0", First.Tag)
	AssertEqual(0, Reserve(Automatic, "v4.0.0"), "one announcement at a time")
	AssertFalse(_Updater_CommitReleaseNotification(0, Automatic))
	AssertFalse(_Updater_CommitReleaseNotification({Tag: "v3.0.0"}, Automatic), "another announcement is not this one")
	AssertFalse(_Updater_CommitReleaseNotification(First, Automatic, true))
	Suspend(1)
	AssertFalse(_Updater_CommitReleaseNotification(First, Automatic))
	Suspend(0)
	AssertEqual("2.0.0", UPDATER_LAST_NOTIFIED_TAG)
	AssertFalse(_Updater_ReleaseNotificationReservation(0))
	AssertFalse(_Updater_ReleaseNotificationReservation({}))
	AssertEqual(ObjPtr(First), ObjPtr(_UpdaterPendingReleaseNotification))
	AssertTrue(_Updater_CommitReleaseNotification(First, Automatic))
	AssertEqual("v3.0.0", UPDATER_LAST_NOTIFIED_TAG)
	AssertEqual(0, _UpdaterPendingReleaseNotification)
	AssertFalse(_Updater_CommitReleaseNotification(First, Automatic), "an announcement is kept once")
	AssertFalse(_Updater_ReleaseNotificationReservation(First))
	Second := Reserve(Automatic, "v4.0.0")
	AssertTrue(_Updater_ReleaseNotificationReservation(Second))
	AssertTrue(IsObject(Reserve(Automatic, "v4.0.0")), "an announcement that was not shown is offered again")
	AssertEqual("v3.0.0", UPDATER_LAST_NOTIFIED_TAG)
}
Test("Request identity: a new release is announced once (request-identity)",
	() => UpdaterRequests_Fresh(_UpdReq_Announcement))
